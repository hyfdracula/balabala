/**
 * DASH 本机代理滑动预读缓存策略、AVPlayer 缓冲水位线与 CDN 故障判定纯逻辑模块（零 HarmonyOS SDK 依赖）：
 * 1. 统一计算 AVPlayer 点播 DASH 的环形缓冲容量（preferredBufferDuration）与起播/复播水位线
 *    （preferredBufferDurationForPlaying），消除未显式设置复播水位线时 HiStreamer 退回 5~15 秒
 *    默认重缓冲窗口导致的拖动进度条加载慢问题；
 * 2. 规划音/视频滑动预读窗口（chunk 尺寸、预读深度、并发 worker 数、向后保留窗口与冷跳对冲延迟），
 *    适配 HiStreamer 逐 sidx 分片串行拉流特征并规避单节点长包限速；
 * 3. 提供纯逻辑的区间命中、缺失预读切片计算、越界淘汰、远跳取消、前台会话仲裁与代理报错 CDN 降权门控，供单测完备验证。
 */

export const GLOBAL_ROLLING_CACHE_WIFI_BYTES: number = 16 * 1024 * 1024;
export const GLOBAL_ROLLING_CACHE_CELL_BYTES: number = 8 * 1024 * 1024;
export const MAX_ROLLING_DEMAND_BYTES: number = 8 * 1024 * 1024;
export const MPD_MIN_BUFFER_TIME_TAG: string = 'PT0.5S';
export const PREWARM_TRICKLE_MIN_KBPS: number = 64;
export const PROXY_MID_STALL_DELIVERY_GRACE_MS: number = 2800;
export const COMPACT_PRELOAD_PROTECT_MS: number = 2500;

export interface DashBufferStrategyInput {
  trackId: number;
  width: number;
  height: number;
  bandwidth: number;
  bufferDurationSec: number;
  compactBufferMode: boolean;
  smoothPriority: string;
  isCellular: boolean;
}

export interface DashBufferStrategy {
  preferredBufferDuration: number;
  preferredBufferDurationForPlaying: number;
  isHighResTrack: boolean;
}

export interface RollingCachePlanInput {
  isAudio: boolean;
  isCellular: boolean;
  smoothPriority: string;
  dataSaverReadMode: boolean;
  compactBufferMode: boolean;
  qualityId: number;
  width: number;
  height: number;
  bandwidth: number;
  playbackSpeed: number;
  btrEnabled: boolean;
}

export interface SpeculativePreloadInput {
  isCellular: boolean;
  dataSaverReadMode: boolean;
  cellularWarn: boolean;
}

/**
 * 是否跳过触摸/翻页等「用户未确认播放」的预测性预加载（#846）：
 * - 蜂窝移动网络默认直接跳过，避免跳过卡片、长按预览、连续翻条时先下载首段视频/音轨；
 * - 用户开启省流量阅读模式或移动网络流量提醒后，在 Wi-Fi 下同样跳过预测性预加载。
 */
export function shouldSkipSpeculativePreload(input: SpeculativePreloadInput): boolean {
  return input.isCellular || input.dataSaverReadMode || input.cellularWarn;
}

// 连刷只为紧邻下一条解析地址。蜂窝网络仍遵守 #846，不预取音视频字节。
export function storyNextPreloadMode(input: SpeculativePreloadInput): 'skip' | 'address' | 'prepare' {
  if (input.dataSaverReadMode || input.cellularWarn) {
    return 'skip';
  }
  return shouldSkipSpeculativePreload(input) ? 'address' : 'prepare';
}

export interface RollingCachePlan {
  enabled: boolean;
  chunkBytes: number;
  readAheadBytes: number;
  maxTrackBytes: number;
  keepBehindBytes: number;
  maxConcurrentWorkers: number;
  hedgeDelayMs: number;
  rotateMultiCdn: boolean;
}

export interface RollingBlockMeta {
  id: number;
  start: number;
  end: number;
  receivedBytes: number;
  done: boolean;
  failed: boolean;
  aborted: boolean;
  activeReaders: number;
  lastAccessTs: number;
}

export interface ByteSpan {
  start: number;
  end: number;
}

export type ChunkSpeedVerdict = 'fast' | 'normal' | 'slow';

export interface ChunkSpeedInput {
  bytes: number;
  elapsedMs: number;
  isCellular: boolean;
  demandKbps: number;
  workerCount: number;
}

export interface ProxyErrorPenaltyInput {
  hasUpstreamError: boolean;
  ramHits: number;
  firstFrameEmitted: boolean;
  errorMsg: string;
}

export interface MidStallProxyGraceInput {
  isProxyMode: boolean;
  graceExtended: boolean;
  proxyDead: boolean;
  proxyErr: boolean;
  lastDeliveryAgeMs: number;
  activeFetches: number;
}

interface EvictCandidate {
  idx: number;
  tier: number;
  ts: number;
  bytes: number;
}

export function isHighResDashTrack(trackId: number, width: number, height: number, bandwidth: number): boolean {
  return trackId >= 112 || Math.min(width, height) >= 1440 || Math.max(width, height) >= 2560 || bandwidth >= 4500000;
}

export function isUltraHighResDashTrack(trackId: number, width: number, height: number, bandwidth: number): boolean {
  return trackId >= 120 || Math.min(width, height) >= 1800 || Math.max(width, height) >= 3000 || bandwidth >= 8000000;
}

/**
 * 计算鸿蒙 AVPlayer DASH 播放策略：
 * - preferredBufferDuration（1~20，单位近似 N*1MB）：Wi-Fi 常规播放页默认给满 20MB（华为官方推荐上限），
 *   最大限度吸收 CDN 抖动与高码率场景峰值，减少播中欠载卡顿；
 * - preferredBufferDurationForPlaying（0.2~1.5s）：显式锚定起播/拖动复播水线，
 *   彻底杜绝未设置该字段时 HiStreamer 在拖动进度条瞬时低速期回落至 5~15 秒默认重缓冲水线的问题。
 */
export function resolveDashPlaybackBufferStrategy(input: DashBufferStrategyInput): DashBufferStrategy {
  const highRes: boolean = isHighResDashTrack(input.trackId, input.width, input.height, input.bandwidth);
  const safeSec: number = Number.isFinite(input.bufferDurationSec)
    ? Math.max(2, Math.min(20, Math.floor(input.bufferDurationSec)))
    : 5;

  let bufDur: number = 18;
  if (input.compactBufferMode) {
    bufDur = input.isCellular ? (highRes ? 6 : 4) : (highRes ? 16 : (input.trackId >= 80 ? 12 : 6));
  } else if (input.smoothPriority === 'on') {
    bufDur = Math.min(14, Math.max(8, safeSec * 2));
  } else if (highRes) {
    bufDur = 20;
  } else if (!input.isCellular) {
    if (input.trackId >= 80) {
      bufDur = safeSec <= 3 ? 16 : 20;
    } else if (input.trackId >= 64) {
      bufDur = safeSec <= 3 ? 14 : 20;
    } else {
      bufDur = Math.min(20, Math.max(12, safeSec * 2));
    }
  } else {
    if (input.trackId >= 80) {
      bufDur = Math.min(20, Math.max(15, safeSec * 3));
    } else {
      bufDur = Math.min(20, Math.max(12, safeSec * 2));
    }
  }
  bufDur = Math.max(1, Math.min(20, Math.floor(bufDur)));

  let playWaterline: number = 0.5;
  if (input.compactBufferMode) {
    playWaterline = highRes ? 0.5 : 0.25;
  } else if (input.smoothPriority === 'on') {
    playWaterline = 0.4;
  } else if (safeSec >= 15) {
    playWaterline = highRes ? 1.2 : 0.8;
  } else if (input.isCellular) {
    playWaterline = highRes ? 1.0 : 0.6;
  } else {
    playWaterline = highRes ? 0.75 : 0.45;
  }

  return {
    preferredBufferDuration: bufDur,
    preferredBufferDurationForPlaying: playWaterline,
    isHighResTrack: highRes
  };
}

/**
 * 规划单条音/视频轨的本机滑动预读缓存窗口：
 * - Wi-Fi 视频采用 640KB 有界分片 + 多镜像并发预读（落在 B 站 UPOS 单请求高速突发窗内，规避 >750KB 限速墙）；
 * - Wi-Fi 音频采用 1MB 合并预读块（一次请求覆盖 ~10 个 100KB 音频 sidx 分片 / ~40 秒音频，消除高频小包往返）；
 * - 蜂窝省流模式或「流畅优先=开启」自动关闭后台多块预读，严守省流与低内存约束。
 */
export function resolveRollingCachePlan(input: RollingCachePlanInput): RollingCachePlan {
  if (input.smoothPriority === 'on' || (input.isCellular && input.dataSaverReadMode)) {
    return {
      enabled: false,
      chunkBytes: 0,
      readAheadBytes: 0,
      maxTrackBytes: 0,
      keepBehindBytes: 0,
      maxConcurrentWorkers: 0,
      hedgeDelayMs: 0,
      rotateMultiCdn: false
    };
  }
  if (input.isAudio) {
    if (input.isCellular || input.compactBufferMode) {
      return {
        enabled: true,
        chunkBytes: input.isCellular && input.compactBufferMode ? 128 * 1024 : 512 * 1024,
        readAheadBytes: input.isCellular && input.compactBufferMode ? 128 * 1024 : 512 * 1024,
        maxTrackBytes: 1024 * 1024,
        keepBehindBytes: 128 * 1024,
        maxConcurrentWorkers: 1,
        hedgeDelayMs: input.isCellular ? 1800 : 1200,
        rotateMultiCdn: false
      };
    }
    return {
      enabled: true,
      chunkBytes: 1024 * 1024,
      readAheadBytes: 1024 * 1024,
      maxTrackBytes: 2 * 1024 * 1024,
      keepBehindBytes: 256 * 1024,
      maxConcurrentWorkers: 1,
      hedgeDelayMs: 800,
      rotateMultiCdn: false
    };
  }

  const highRes: boolean = isHighResDashTrack(input.qualityId, input.width, input.height, input.bandwidth);
  const uhd: boolean = isUltraHighResDashTrack(input.qualityId, input.width, input.height, input.bandwidth);
  const speedNow: number = Number.isFinite(input.playbackSpeed) && input.playbackSpeed > 0 ? input.playbackSpeed : 1.0;

  if (input.isCellular) {
    return {
      enabled: true,
      chunkBytes: 512 * 1024,
      readAheadBytes: input.compactBufferMode ? 512 * 1024 : 1536 * 1024,
      maxTrackBytes: 3 * 1024 * 1024,
      keepBehindBytes: 512 * 1024,
      maxConcurrentWorkers: input.btrEnabled ? 2 : 1,
      hedgeDelayMs: 1600,
      rotateMultiCdn: input.btrEnabled
    };
  }

  if (input.compactBufferMode) {
    const compactWorkers: number = (uhd || highRes || speedNow >= 1.5 || input.btrEnabled) ? 3 : 2;
    return {
      enabled: true,
      chunkBytes: 640 * 1024,
      readAheadBytes: highRes ? 4 * 1024 * 1024 : 3 * 1024 * 1024,
      maxTrackBytes: highRes ? 6 * 1024 * 1024 : 5 * 1024 * 1024,
      keepBehindBytes: 1024 * 1024,
      maxConcurrentWorkers: compactWorkers,
      hedgeDelayMs: 800,
      rotateMultiCdn: true
    };
  }

  const workers: number = (uhd || highRes || speedNow >= 1.5 || input.btrEnabled) ? 3 : 2;
  const readAheadBytes: number = (uhd || highRes || speedNow >= 1.5)
    ? 8 * 1024 * 1024
    : 6 * 1024 * 1024;
  const maxTrackBytes: number = (uhd || highRes || speedNow >= 1.5)
    ? 10 * 1024 * 1024
    : 8 * 1024 * 1024;

  return {
    enabled: true,
    chunkBytes: 640 * 1024,
    readAheadBytes: readAheadBytes,
    maxTrackBytes: maxTrackBytes,
    keepBehindBytes: 2 * 1024 * 1024,
    maxConcurrentWorkers: workers,
    hedgeDelayMs: 800,
    rotateMultiCdn: true
  };
}

/**
 * 评估单个视频分片实测吞吐等级（fast / normal / slow）：
 * - Wi-Fi 下将限速软降权阈值由 220KB/s 提高至 380KB/s（或单 worker 需求的 1.05x），
 *   及时淘汰限速镜像节点，防止拖动进度条反复锁定在 250~350KB/s 慢节点；
 * - 蜂窝维持 140KB/s / 450KB/s 宽松阈值，避免移动网络下过度轮换。
 */
export function evaluateChunkThroughput(input: ChunkSpeedInput): ChunkSpeedVerdict {
  if (input.bytes < 196608 || input.elapsedMs < 150) {
    return 'normal';
  }
  const kbps: number = (input.bytes / 1024) / (input.elapsedMs / 1000);
  const safeWorkers: number = Math.max(1, Math.floor(input.workerCount));
  const perWorkerDemand: number = Math.max(0, input.demandKbps) / safeWorkers;
  if (input.isCellular) {
    if (kbps >= 450) {
      return 'fast';
    }
    return kbps < 140 ? 'slow' : 'normal';
  }
  const fastThreshold: number = Math.max(900, Math.min(3600, Math.round(perWorkerDemand * 1.4)));
  if (kbps >= fastThreshold) {
    return 'fast';
  }
  const slowThreshold: number = Math.max(380, Math.min(2400, Math.round(perWorkerDemand * 1.05)));
  return kbps < slowThreshold ? 'slow' : 'normal';
}

/**
 * 判定首段预热/滑动块实时跟流等待是否陷入低速滴流僵局：
 * - 0 字节推进立即跳出；
 * - Wi-Fi 下等待 >= 1000ms 且增量吞吐低于 64KB/s 时主动跳出换源，杜绝单节点滴流锁死 9~10 秒。
 */
export function shouldBreakSlowPrewarmWait(
  deltaBytes: number,
  waitElapsedMs: number,
  isCellular: boolean
): boolean {
  if (deltaBytes <= 0) {
    return true;
  }
  if (isCellular || waitElapsedMs < 1000) {
    return false;
  }
  const kbps: number = (deltaBytes / 1024) / (waitElapsedMs / 1000);
  return kbps < PREWARM_TRICKLE_MIN_KBPS;
}

/**
 * 判定代理模式报错时是否应惩罚当前 CDN 节点：
 * - 仅在存在上游错误、尚未通过代理吐出任何字节（或已播首帧后中途报错）、或报错文案明确指向网络/IO/HTTP 超时时降权；
 * - 彻底避免 4K HEVC/格式不支持等纯解码器 prepare 失败误将 4~6 个健康国内云镜像拉黑 3 分钟。
 */
export function shouldPenalizeCdnOnProxyError(input: ProxyErrorPenaltyInput): boolean {
  if (input.hasUpstreamError) {
    return true;
  }
  const low: string = input.errorMsg.toLowerCase();
  const isNetworkHint: boolean = low.indexOf('io ') >= 0 ||
    low.indexOf('io error') >= 0 ||
    low.indexOf('timeout') >= 0 ||
    low.indexOf('network') >= 0 ||
    low.indexOf('connect') >= 0 ||
    low.indexOf('socket') >= 0 ||
    low.indexOf('dns') >= 0 ||
    low.indexOf('403') >= 0 ||
    low.indexOf('404') >= 0 ||
    low.indexOf('502') >= 0 ||
    low.indexOf('503') >= 0 ||
    low.indexOf('http') >= 0 ||
    low.indexOf('eof') >= 0;
  if (isNetworkHint) {
    return true;
  }
  if (input.firstFrameEmitted) {
    return true;
  }
  return input.ramHits <= 0;
}

/**
 * 播中卡顿看门狗在代理模式下是否应给一次宽限期：
 * - 若本机代理近期（<=2.8s）确有字节持续投递或正在活跃拉取且无上游异常/断链，
 *   延长 1 次看门狗而非立刻销毁重建 AVPlayer，消除偶发慢片触发的不必要整机重载。
 */
export function shouldExtendMidStallGraceForProxy(input: MidStallProxyGraceInput): boolean {
  if (!input.isProxyMode || input.graceExtended || input.proxyDead || input.proxyErr) {
    return false;
  }
  if (input.lastDeliveryAgeMs >= 0 && input.lastDeliveryAgeMs <= PROXY_MID_STALL_DELIVERY_GRACE_MS) {
    return true;
  }
  return input.activeFetches > 0 && input.lastDeliveryAgeMs >= 0 && input.lastDeliveryAgeMs <= 4000;
}

/**
 * 在已有滑动块列表中查找覆盖指定字节偏移 cursor 的最优有效块：
 * - 优先命中已经收到 cursor 字节的块（0ms 直出），其次命中正在下载覆盖 cursor 的在途块（流式跟读）。
 */
export function findCoveringBlockIndex(blocks: RollingBlockMeta[], cursor: number): number {
  let inFlightIdx: number = -1;
  for (let i = 0; i < blocks.length; i++) {
    const b: RollingBlockMeta = blocks[i];
    if (b.failed || b.aborted) {
      continue;
    }
    if (cursor < b.start || cursor > b.end) {
      continue;
    }
    const rel: number = cursor - b.start;
    if (b.receivedBytes > rel) {
      return i;
    }
    if (!b.done && inFlightIdx < 0) {
      inFlightIdx = i;
    }
  }
  return inFlightIdx;
}

/**
 * 计算目标区间 [windowStart..windowEnd] 内尚未被任何有效块覆盖的缺失子区间（按 chunkBytes 切块），
 * 供需求补块与后台滑动预读共用，严格保证零重叠重复拉流。
 */
export function computeMissingReadAheadSpans(
  blocks: RollingBlockMeta[],
  windowStart: number,
  windowEnd: number,
  chunkBytes: number,
  maxSpans: number
): ByteSpan[] {
  const out: ByteSpan[] = [];
  if (windowEnd < windowStart || chunkBytes <= 0 || maxSpans <= 0) {
    return out;
  }
  const active: ByteSpan[] = [];
  for (let i = 0; i < blocks.length; i++) {
    const b: RollingBlockMeta = blocks[i];
    if (b.failed || b.aborted) {
      continue;
    }
    const coveredEnd: number = b.done
      ? (b.receivedBytes > 0 ? Math.min(b.end, b.start + b.receivedBytes - 1) : -1)
      : b.end;
    if (coveredEnd < b.start || coveredEnd < windowStart || b.start > windowEnd) {
      continue;
    }
    active.push({ start: Math.max(windowStart, b.start), end: Math.min(windowEnd, coveredEnd) });
  }
  active.sort((a: ByteSpan, b: ByteSpan) => a.start - b.start);

  const merged: ByteSpan[] = [];
  for (let i = 0; i < active.length; i++) {
    const cur: ByteSpan = active[i];
    if (merged.length === 0 || cur.start > merged[merged.length - 1].end + 1) {
      merged.push({ start: cur.start, end: cur.end });
    } else if (cur.end > merged[merged.length - 1].end) {
      merged[merged.length - 1].end = cur.end;
    }
  }

  let cursor: number = windowStart;
  let mi: number = 0;
  while (cursor <= windowEnd && out.length < maxSpans) {
    while (mi < merged.length && merged[mi].end < cursor) {
      mi += 1;
    }
    if (mi < merged.length && merged[mi].start <= cursor) {
      cursor = merged[mi].end + 1;
      continue;
    }
    const gapEnd: number = (mi < merged.length)
      ? Math.min(windowEnd, merged[mi].start - 1)
      : windowEnd;
    while (cursor <= gapEnd && out.length < maxSpans) {
      const spanEnd: number = Math.min(gapEnd, cursor + chunkBytes - 1);
      out.push({ start: cursor, end: spanEnd });
      cursor = spanEnd + 1;
    }
  }
  return out;
}

/**
 * 为后台滑动预读规划整块切片（消除音频 120KB 尾部碎块与高频小包往返）：
 * - 当缺失子区间仅因撞到 windowEnd 而不足完整 chunkBytes（且未到文件尾 EOF）：
 *   1. 若前方已连续缓冲 >= readAheadBytes / 2，直接跳过碎块等待播放推进再拉整块；
 *   2. 若前方余量不足一半，则将其补齐为完整 chunkBytes（严守不越过 totalSize-1 且不与后续已有块重叠）。
 */
export function planReadAheadSpans(
  blocks: RollingBlockMeta[],
  anchorOffset: number,
  totalSize: number,
  chunkBytes: number,
  readAheadBytes: number,
  maxSpans: number
): ByteSpan[] {
  if (totalSize <= 0 || anchorOffset < 0 || anchorOffset >= totalSize || chunkBytes <= 0 || readAheadBytes <= 0 || maxSpans <= 0) {
    return [];
  }
  const windowEnd: number = Math.min(totalSize - 1, anchorOffset + readAheadBytes - 1);
  const raw: ByteSpan[] = computeMissingReadAheadSpans(blocks, anchorOffset, windowEnd, chunkBytes, maxSpans);
  if (raw.length === 0) {
    return raw;
  }
  const halfAhead: number = Math.floor(readAheadBytes / 2);
  const out: ByteSpan[] = [];
  for (let i = 0; i < raw.length; i++) {
    const sp: ByteSpan = raw[i];
    const spLen: number = sp.end - sp.start + 1;
    const isWindowClippedSliver: boolean = spLen < chunkBytes && sp.end === windowEnd && sp.end < (totalSize - 1);
    if (!isWindowClippedSliver) {
      out.push(sp);
      continue;
    }
    if ((sp.start - anchorOffset) >= halfAhead) {
      continue;
    }
    let extEnd: number = Math.min(totalSize - 1, sp.start + chunkBytes - 1);
    for (let j = 0; j < blocks.length; j++) {
      const b: RollingBlockMeta = blocks[j];
      if (b.failed || b.aborted) {
        continue;
      }
      if (b.start > sp.end && b.start <= extEnd) {
        extEnd = b.start - 1;
      }
    }
    if (extEnd >= sp.start) {
      out.push({ start: sp.start, end: extEnd });
    }
  }
  return out;
}

/**
 * 判定后台滑动预读是否允许继续派发：
 * - 仅允许当前最前台活跃会话（topSessionId === sid）且近期 15 秒内确有向播放器投递字节时继续预读；
 * - 彻底杜绝退居导航栈后方的暂停会话（如 StoryPage 跳转 PlayerPage 后）持续后台拉流与自淘汰循环。
 */
export function shouldAllowRollingReadAhead(
  sid: number,
  topSessionId: number,
  lastDeliveryAgeMs: number,
  evictedOnCurrentTarget: boolean
): boolean {
  if (sid <= 0 || sid !== topSessionId || evictedOnCurrentTarget) {
    return false;
  }
  return lastDeliveryAgeMs >= 0 && lastDeliveryAgeMs <= 15000;
}

/**
 * 判定新注册的本地代理会话是否应接管前台滑动预读主控权（跨单 #508 x #483 与 StoryPage 预加载仲裁）：
 * - 独立音频侧路代理（publishStandaloneAudioProxy）绝不抢占活跃视频的滑动预读主控权，也不中止视频预读块；
 * - 常规播放页会话（compactBufferMode=false）立即接管主控权并中止后台暂停会话（如 StoryPage -> PlayerPage）；
 * - StoryPage 紧凑预加载会话（compactBufferMode=true）若当前前台视频 2.5s 内仍在持续投递，则不抢占主控权，
 *   防止预加载下一条滑块（idx+1）把正在播放的当前滑块（idx）的滑动预读杀停。
 */
export function shouldPromoteRollingForegroundSession(
  isStandaloneAudio: boolean,
  isCompactMode: boolean,
  currentForegroundSid: number,
  currentForegroundDeliveryAgeMs: number
): boolean {
  if (isStandaloneAudio) {
    return false;
  }
  if (currentForegroundSid <= 0) {
    return true;
  }
  if (!isCompactMode) {
    return true;
  }
  return currentForegroundDeliveryAgeMs < 0 || currentForegroundDeliveryAgeMs > COMPACT_PRELOAD_PROTECT_MS;
}

/**
 * 判断某个在途预读块在用户大幅拖动进度条后是否已远离新读取窗口（应立即 0ms 中止释放上行带宽）。
 */
export function shouldAbortDistantBlock(
  blockStart: number,
  blockEnd: number,
  demandStart: number,
  keepBehindBytes: number,
  readAheadBytes: number
): boolean {
  const minKeep: number = Math.max(0, demandStart - Math.max(0, keepBehindBytes));
  const maxKeep: number = demandStart + Math.max(0, readAheadBytes);
  return blockEnd < minKeep || blockStart > maxKeep;
}

/**
 * 在超出单轨预算时挑选应淘汰的块索引（返回按淘汰优先级排序的索引数组）：
 * - 绝不淘汰仍有活跃读者（activeReaders > 0）的块；
 * - 优先淘汰已失效块，其次淘汰落在 [anchorOffset - keepBehind .. anchorOffset + readAhead] 之外的远距块，
 *   最后按最久未访问（LRU）淘汰已完成块。
 */
export function selectEvictionBlockIndexes(
  blocks: RollingBlockMeta[],
  anchorOffset: number,
  keepBehindBytes: number,
  readAheadBytes: number,
  maxBytes: number
): number[] {
  let totalBytes: number = 0;
  for (let i = 0; i < blocks.length; i++) {
    totalBytes += Math.max(0, blocks[i].receivedBytes);
  }
  if (totalBytes <= maxBytes) {
    return [];
  }
  const minKeep: number = Math.max(0, anchorOffset - Math.max(0, keepBehindBytes));
  const maxKeep: number = anchorOffset + Math.max(0, readAheadBytes);

  const cands: EvictCandidate[] = [];
  for (let i = 0; i < blocks.length; i++) {
    const b: RollingBlockMeta = blocks[i];
    if (b.activeReaders > 0) {
      continue;
    }
    const bytes: number = Math.max(0, b.receivedBytes);
    const outside: boolean = b.end < minKeep || b.start > maxKeep;
    let tier: number = 3;
    if (b.failed || b.aborted) {
      tier = 0;
    } else if (outside && b.done) {
      tier = 1;
    } else if (outside) {
      tier = 2;
    } else if (b.done) {
      tier = 3;
    } else {
      continue;
    }
    cands.push({ idx: i, tier: tier, ts: b.lastAccessTs, bytes: bytes });
  }
  cands.sort((a: EvictCandidate, b: EvictCandidate) => {
    if (a.tier !== b.tier) {
      return a.tier - b.tier;
    }
    return a.ts - b.ts;
  });

  const victims: number[] = [];
  let remaining: number = totalBytes;
  for (let i = 0; i < cands.length && remaining > maxBytes; i++) {
    victims.push(cands[i].idx);
    remaining -= cands[i].bytes;
  }
  return victims;
}

/**
 * 为多镜像并发预读块执行健康节点轮转排序：
 * - 严格保持 healthy -> slow -> degraded 分层优先级；
 * - 仅在 rotateMultiCdn=true 且健康节点 >= 2 时按 blockSeq 轮转健康镜像首位，分散单节点令牌桶限速压力。
 */
export function pickRoundRobinCandidates(
  healthy: string[],
  slow: string[],
  degraded: string[],
  blockSeq: number,
  rotateMultiCdn: boolean
): string[] {
  if (rotateMultiCdn && healthy.length > 1) {
    const shift: number = Math.abs(Math.floor(blockSeq)) % healthy.length;
    if (shift > 0) {
      return healthy.slice(shift).concat(healthy.slice(0, shift)).concat(slow).concat(degraded);
    }
  }
  return healthy.concat(slow).concat(degraded);
}

/**
 * 全局滑动缓存超限时（Wi-Fi 16MB / 蜂窝 8MB）计算候选块的淘汰优先级层级（值越小越先淘汰）：
 * - 0：后台非前台会话块（最先释放）；
 * - 1：音轨块（即便当前写入的是音轨，也严禁为了音频块淘汰活跃前台视频轨的预读缓存）；
 * - 2：前台会话非当前视频轨块；
 * - 3：前台会话当前视频轨块（最高保护优先级，防止长按倍速冷启音频突发洗空视频滑动预读）。
 */
export function resolveGlobalRollingEvictionTier(
  isForegroundSession: boolean,
  isAudioTrack: boolean,
  isCurrentTarget: boolean
): number {
  if (!isForegroundSession) {
    return 0;
  }
  if (isAudioTrack) {
    return 1;
  }
  return isCurrentTarget ? 3 : 2;
}

/**
 * 判定当前触发全局淘汰的写入方是否允许淘汰指定候选层级：
 * - 音轨写入（`requesterIsAudio === true`）严禁淘汰前台活跃视频轨（tier >= 2），
 *   彻底杜绝保调侧路或音频分片突发把高倍速视频预读窗口挤空导致画面卡顿。
 */
export function canEvictGlobalRollingTier(
  requesterIsAudio: boolean,
  candidateTier: number
): boolean {
  if (requesterIsAudio && candidateTier >= 2) {
    return false;
  }
  return true;
}

/**
 * 判定 `/seg/:sid/a_proxy.m4s` 保调侧路音频请求是否应跳过滑动预读直接走有界流式代理：
 * - 原生 `OH_AVSource` 自带 4MB `HttpSource` 内部读缓存，且冷启探头后会立刻 seek 取消首段 2MB 请求；
 * - 跳过 `tryServeViaRollingCache` 可避免在主线程生成僵尸 1MB 音轨块、干扰 AVPlayer 自身的 `a.m4s` 滑动块，
 *   并让 seek 断连时通过有界代理立即取消上游 RCP 请求，消除长按起手瞬间的音频流量风暴。
 */
export function shouldBypassRollingCacheForSidecarAudio(isSidecarAudioProxy: boolean): boolean {
  return isSidecarAudioProxy;
}

/**
 * 判定倍速变化时是否应立即主动唤醒活跃视频轨的滑动预读扩容（6MB/2 worker -> 8MB/3 worker）：
 * - 仅在进入高倍速（>= 1.5x）且相对之前提速时触发，避免慢速或重复下发同倍速引发无谓扫描。
 */
export function shouldProactivelyPumpVideoReadAheadOnSpeedChange(
  prevSpeed: number,
  nextSpeed: number,
  isStandaloneAudio: boolean
): boolean {
  if (isStandaloneAudio) {
    return false;
  }
  const safePrev: number = Number.isFinite(prevSpeed) && prevSpeed > 0 ? prevSpeed : 1.0;
  const safeNext: number = Number.isFinite(nextSpeed) && nextSpeed > 0 ? nextSpeed : 1.0;
  return safeNext >= 1.5 && safeNext > safePrev + 0.05;
}
