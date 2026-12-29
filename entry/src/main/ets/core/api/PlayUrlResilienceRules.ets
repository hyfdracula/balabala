/**
 * B 站视频播放地址（playurl）解析容灾、退避重试与多通道回退纯逻辑（零 HarmonyOS SDK 依赖，可 Node 单测）：
 * - 区分明确业务终态错误（如 -404 失效 cid / 已删稿件、-10403 地区版权限制、-62002 不可见）与可自愈瞬时/风控抖动
 *   （-352 / -412 / HTTP 412 风控、-509 / -799 / HTTP 429 限频、5xx / -500 / -504 回源抖动、rcp statusCode=0 连接重置）；
 * - 确保明确业务终态零冗余等待，直接交由上层 VideoCidRules 权威 cid 自愈或离线兜底；
 * - 确保瞬时/风控抖动在单次会话内自动完成「WBI 密钥刷新 -> 退避重试 -> 经典 /x/player/playurl 回退 -> 精简 fnval=16 -> 游客风控保底」，
 *   消除偶发弹窗「未能解析到可播放地址」且需用户手动多次点击重试的问题。
 */

export interface PlayUrlFailureSignal {
  ok: boolean;
  statusCode: number;
  code: number;
  hasData: boolean;
}

/** 明确属于稿件/权限终态的业务错误码：无需退避重试或切换非 WBI 通道，应立即返空交由权威 cid 纠偏或错误提示 */
export function isDefinitivePlayUrlBusinessError(code: number): boolean {
  return code === -404 ||
    code === -10403 ||
    code === -62002 ||
    code === -62004 ||
    code === 62002 ||
    code === 62004 ||
    code === -101;
}

/** B 站风控拦截错误判定（兼容 HTTP 412 与 HTTP 200 下的 JSON code -352 / -412） */
export function isPlayUrlRiskControlError(code: number, statusCode: number): boolean {
  return code === -352 || code === -412 || statusCode === 412;
}

/** BiliHttp.getWbiJson 应触发强制刷新 WBI 密钥并重试的错误集合（补齐长期漏判的 JSON code -412） */
export function isWbiRefreshableError(code: number, statusCode: number): boolean {
  return code === -352 ||
    code === -412 ||
    code === -403 ||
    code === -400 ||
    statusCode === 412;
}

/** 瞬时可重试错误判定（限频 -509/-799/429、网关/回源 5xx/-500/-504、以及 rcp 传输层 EOF/超时 statusCode=0） */
export function isPlayUrlTransientRetryableError(code: number, statusCode: number): boolean {
  if (isDefinitivePlayUrlBusinessError(code)) {
    return false;
  }
  if (code === -509 || code === -799 || code === -500 || code === -502 || code === -503 || code === -504) {
    return true;
  }
  if (statusCode === 429 || (statusCode >= 500 && statusCode <= 599)) {
    return true;
  }
  if (statusCode === 0) {
    return true;
  }
  return false;
}

/** 判断 `/x/player/wbi/playurl`（或 PGC playurl）首轮失败后是否值得退避重试一次（断网或明确终态立即跳过） */
export function shouldRetryPlayUrlOnWbi(signal: PlayUrlFailureSignal, networkConnected: boolean): boolean {
  if (!networkConnected) {
    return false;
  }
  if (signal.ok && signal.hasData) {
    return false;
  }
  if (isDefinitivePlayUrlBusinessError(signal.code)) {
    return false;
  }
  return isPlayUrlTransientRetryableError(signal.code, signal.statusCode);
}

/** 判断 WBI playurl 失败后是否应回退至经典非 WBI `/x/player/playurl`（保留登录态与完整清晰度） */
export function shouldFallbackToClassicPlayUrl(signal: PlayUrlFailureSignal, networkConnected: boolean): boolean {
  if (!networkConnected) {
    return false;
  }
  if (signal.ok && signal.hasData) {
    return false;
  }
  return !isDefinitivePlayUrlBusinessError(signal.code);
}

/**
 * 判断是否需要进一步降级为精简标准 DASH 参数（`qn<=80, fnval=16`）：
 * - 针对部分超长直播回放/特殊稿件在请求高阶 `qn`（HDR 125 / 杜比 126 / 4K 120 / 8K 127）或全量 `fnval=4048` 时
 *   偶发返回空 `dash` 壳或 `-400` 参数拒绝的场景。
 */
export function shouldFallbackToSimplifiedClassicDash(
  requestedQn: number,
  hasPlayableMedia: boolean,
  lastCode: number,
  lastStatusCode: number,
  networkConnected: boolean
): boolean {
  if (!networkConnected || hasPlayableMedia) {
    return false;
  }
  if (isDefinitivePlayUrlBusinessError(lastCode) || isPlayUrlRiskControlError(lastCode, lastStatusCode)) {
    return false;
  }
  return requestedQn > 80 || lastCode === -400 || lastCode === 0;
}

/**
 * 登录态命中账号级风控拦截（-352 / -412 / HTTP 412）时，是否允许剥离登录 Cookie 以 buvid 游客态回退拉流：
 * - 对齐弹幕 `DanmakuResilienceRules` 策略，防止登录态临时风控把公开视频/直播回放彻底锁死在报错页。
 */
export function shouldFallbackToGuestClassicPlayUrl(
  hasLoginCookie: boolean,
  code: number,
  statusCode: number,
  networkConnected: boolean
): boolean {
  if (!networkConnected || !hasLoginCookie) {
    return false;
  }
  return isPlayUrlRiskControlError(code, statusCode);
}

/** 按失败类型计算有界退避延迟（避免 0ms 连续撞击同一限频/风控时间窗） */
export function resolvePlayUrlRetryDelayMs(code: number, statusCode: number): number {
  if (code === -509 || code === -799 || statusCode === 429) {
    return 360;
  }
  if (isPlayUrlRiskControlError(code, statusCode)) {
    return 240;
  }
  if (statusCode === 0 || statusCode >= 500 || code === -500 || code === -504) {
    return 280;
  }
  return 180;
}

/** 校验解析出的 PlayStreamBundle 是否真实包含至少一条可播媒体轨（视频/音频/单流直链），杜绝空流壳绕过容灾 */
export function hasPlayableStreamBundleMedia(
  dashVideoCount: number,
  dashAudioCount: number,
  durlFallbackUrl: string
): boolean {
  return dashVideoCount > 0 || dashAudioCount > 0 || durlFallbackUrl.trim() !== '';
}

/**
 * 判断 `PlayerPage.applyLoadedDetail` 拿到权威详情并更新 `cid` 后，是否应自动清错并重拉播放会话：
 * - 除旧快照换源失效（`replacedAnyStaleCid`）外，还必须覆盖「列表入口缺失 `cid=0`（如 UP 主直播回放系列）晚到补齐」场景，
 *   避免详情/选集/时长已全部渲染却仍滞留「未能解析到可播放地址」弹窗。
 */
export function shouldAutoRecoverPlayErrorOnDetailCid(
  playError: string,
  isBangumi: boolean,
  detailBvid: string,
  currentBvid: string,
  prevCid: number,
  nextCid: number,
  replacedAnyStaleCid: boolean
): boolean {
  if (playError === '' || isBangumi || detailBvid === '' || detailBvid !== currentBvid) {
    return false;
  }
  if (!Number.isFinite(nextCid) || nextCid <= 0 || nextCid === prevCid) {
    return false;
  }
  return replacedAnyStaleCid || prevCid <= 0;
}
