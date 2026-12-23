/**
 * 弹幕全链路防失灵纯逻辑规则模块（零鸿蒙 SDK 依赖，可直接在 Node 回归单测中验证）：
 * - 负责 `seg.so` 响应体结构校验、WBI 刷新重试与游客兜底决策，杜绝将 HTML/JSON 风控错页误缓存为空分片；
 * - 负责 CID 纠偏/切换时的分片集合重置判定、短回退/短循环 ID 去重重置判定；
 * - 负责 `DisplaySync` 帧存活看门狗退避重建策略，以及直播 WebSocket 断线换签与回前台自愈决策。
 */

export type DanmakuPayloadVerdict =
  | 'empty_valid'
  | 'protobuf'
  | 'json_error'
  | 'invalid_payload'
  | 'http_error';

export type DanmakuTimeJumpAction = 'normal' | 'clear_all' | 'rewind_reset_ids';

export type DanmakuSyncWatchdogAction = 'ok' | 'restart' | 'recreate' | 'give_up';

export const LIVE_WS_MAX_RETRIES: number = 8;
export const LIVE_WS_TOKEN_REFRESH_AGE_MS: number = 10 * 60 * 1000;

/**
 * 校验弹幕分片 HTTP 响应头与二进制体：
 * - HTTP 304 明确表示该 6 分钟分片确无弹幕，返回 `empty_valid`；
 * - Content-Type 为 JSON / HTML / XML / 纯文本，或载荷首非空白字节为 `{` / `<` 时，明确判为错页而非有效弹幕；
 * - 非空二进制体还需校验首字段 Protobuf varint tag 的线类型（合法仅 0/1/2/5 且 fieldNum > 0），
 *   彻底杜绝 CDN/WAF 返回 200 非 Protobuf 文本时被 `skipField` 静默跳至末尾并永久缓存为空分片。
 */
export function classifyDanmakuSegmentPayload(
  statusCode: number,
  contentType: string,
  bytes: Uint8Array | null
): DanmakuPayloadVerdict {
  if (statusCode === 304) {
    return 'empty_valid';
  }
  if (statusCode < 200 || statusCode >= 300 || bytes === null) {
    return 'http_error';
  }
  const ctLow: string = contentType.trim().toLowerCase();
  const isJsonCt: boolean = ctLow.indexOf('application/json') >= 0 || ctLow.indexOf('+json') >= 0;
  const isTextOrHtmlCt: boolean = ctLow.indexOf('text/html') >= 0 ||
    ctLow.indexOf('text/plain') >= 0 ||
    ctLow.indexOf('application/xml') >= 0 ||
    ctLow.indexOf('text/xml') >= 0;

  if (bytes.byteLength === 0) {
    if (isJsonCt || isTextOrHtmlCt) {
      return 'invalid_payload';
    }
    return 'empty_valid';
  }

  let firstNonWs: number = -1;
  const scanLimit: number = Math.min(bytes.byteLength, 24);
  for (let i = 0; i < scanLimit; i++) {
    const b: number = bytes[i];
    if (b === 0x20 || b === 0x09 || b === 0x0a || b === 0x0d) {
      continue;
    }
    firstNonWs = b;
    break;
  }

  if (isJsonCt || firstNonWs === 0x7b) {
    return 'json_error';
  }
  if (isTextOrHtmlCt || firstNonWs === 0x3c) {
    return 'invalid_payload';
  }

  // 校验首个 Protobuf tag（wireType 合法值为 0/1/2/5，且 fieldNum >= 1）
  let pos: number = 0;
  let tagLo: number = 0;
  let shift: number = 0;
  let terminated: boolean = false;
  while (pos < bytes.byteLength && pos < 10) {
    const b: number = bytes[pos++];
    if (shift < 28) {
      tagLo |= (b & 0x7f) << shift;
    }
    if ((b & 0x80) === 0) {
      terminated = true;
      break;
    }
    shift += 7;
  }
  if (!terminated) {
    return 'invalid_payload';
  }
  const wireType: number = tagLo & 0x07;
  const fieldNum: number = tagLo >>> 3;
  const validWire: boolean = wireType === 0 || wireType === 1 || wireType === 2 || wireType === 5;
  if (!validWire || fieldNum <= 0) {
    return 'invalid_payload';
  }
  return 'protobuf';
}

/** 判定 WBI 弹幕请求失败后是否应强刷 WBI 密钥并重走 WBI 接口（而非直接放弃 WBI）。 */
export function shouldRetryDanmakuWithWbiRefresh(
  statusCode: number,
  verdict: DanmakuPayloadVerdict
): boolean {
  if (verdict === 'json_error' || verdict === 'invalid_payload') {
    return true;
  }
  return statusCode === 412 || statusCode === 403 || statusCode === 400;
}

/** 判定登录态拉取弹幕连续受风控/异常阻断时，是否应回退游客态（仅带 buvid3/buvid4）保底拉取。 */
export function shouldAttemptGuestDanmakuFallback(
  hasLoginCookie: boolean,
  lastStatus: number,
  lastVerdict: DanmakuPayloadVerdict
): boolean {
  if (!hasLoginCookie) {
    return false;
  }
  if (lastVerdict === 'json_error' || lastVerdict === 'invalid_payload') {
    return true;
  }
  return lastStatus === 412 || lastStatus === 403 || lastStatus === 401 || lastStatus === 400;
}

/** 判定权威详情/CID 纠偏导致当前播放 CID 变化时，是否必须清空旧 CID 的弹幕与分片加载态。 */
export function shouldResetDanmakuOnCidChange(prevCid: number, nextCid: number): boolean {
  return prevCid > 0 && nextCid > 0 && prevCid !== nextCid;
}

/**
 * 判定点播弹幕渲染时钟跳变类型：
 * - 跨越超过阈值（>=2.5s 且按倍速放大）：全量清屏并重置去重与游标；
 * - 小幅回退或短视频原生循环（回退 >500ms）：重置已生成 ID 与 Pakku 滑窗并回拨游标，避免重复播放同一段时弹幕被 `spawnedIds` 永久拦截；
 * - 正常推进：维持现有游标。
 */
export function decideDanmakuTimeJump(
  curMs: number,
  lastVideoMs: number,
  playbackSpeed: number
): DanmakuTimeJumpAction {
  const safeSpeed: number = Number.isFinite(playbackSpeed) && playbackSpeed > 0 ? playbackSpeed : 1.0;
  const jumpThreshold: number = Math.max(2500, Math.round(2400 * Math.max(1.0, safeSpeed)));
  if (Math.abs(curMs - lastVideoMs) > jumpThreshold) {
    return 'clear_all';
  }
  if (curMs < lastVideoMs - 500) {
    return 'rewind_reset_ids';
  }
  return 'normal';
}

/**
 * `DisplaySync` 帧回调存活看门狗决策：
 * - 当 `start()` 已调用但超过检查窗口仍为 0 帧（典型诱因：异步回调丢失 UIContext 或前后台切换 VSync 脱钩），
 *   先执行 2 次 `stop() + runScopedTask(start)` 轻量重绑，仍无回调则销毁并重建 `DisplaySync` 实例自愈。
 */
export function evaluateDanmakuSyncWatchdog(
  wantRun: boolean,
  syncRunning: boolean,
  framesSinceStart: number,
  restartAttempts: number,
  maxRestarts: number = 4
): DanmakuSyncWatchdogAction {
  if (!wantRun || !syncRunning || framesSinceStart > 0) {
    return 'ok';
  }
  if (restartAttempts < 2) {
    return 'restart';
  }
  if (restartAttempts < maxRestarts) {
    return 'recreate';
  }
  return 'give_up';
}

/** 判定直播弹幕 WebSocket 重连时是否需要重新请求 `getDanmuInfo` 刷新过期 token。 */
export function shouldLiveWsRefreshTokenOnReconnect(
  authFailed: boolean,
  retryCount: number,
  tokenAgeMs: number,
  maxTokenAgeMs: number = LIVE_WS_TOKEN_REFRESH_AGE_MS
): boolean {
  if (authFailed) {
    return true;
  }
  if (retryCount >= 2) {
    return true;
  }
  return Number.isFinite(tokenAgeMs) && tokenAgeMs >= maxTokenAgeMs;
}

/** 计算直播弹幕 WebSocket 有界指数退避重连间隔（ms）。 */
export function computeLiveWsReconnectDelayMs(retryCount: number): number {
  const step: number = Math.max(1, Math.floor(retryCount));
  if (step === 1) {
    return 600;
  }
  if (step === 2) {
    return 1200;
  }
  if (step === 3) {
    return 2400;
  }
  if (step === 4) {
    return 4000;
  }
  if (step === 5) {
    return 6000;
  }
  return 8000;
}

/** 判定直播间回前台 / `onShown` 时是否应自动唤醒已断开的实时弹幕 WebSocket。 */
export function shouldReviveLiveWsOnForeground(
  pageActive: boolean,
  pageDisposed: boolean,
  roomId: number,
  wsConnectedOrConnecting: boolean
): boolean {
  return pageActive && !pageDisposed && roomId > 0 && !wsConnectedOrConnecting;
}
