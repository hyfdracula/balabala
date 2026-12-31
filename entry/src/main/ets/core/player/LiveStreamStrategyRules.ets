/**
 * 直播流协议识别、HarmonyOS AVPlayer PlaybackStrategy 构造、CDN 节点分级与转场延后纯逻辑规则。
 *
 * 实测根因（HarmonyOS NEXT API 26 HiStreamer）：
 * 1. HTTP-FLV 直播传 `preferredBufferDurationForPlaying > 0` 与 `thresholdForAutoQuickPlay` 会令
 *    `HiPlayer::SetFlvObs()` 在 `Pipeline::Preroll()` 启动解封装前死等 30s 水位线，触发看门狗反复重建；
 * 2. HLS fMP4 直播传 `preferredBufferDuration: 12` 与 `preferredBufferDurationForPlaying: 1.0` 会使
 *    `HlsSegmentManager::InitCacheWithDuration` 将缓存上限压窄到 2.45MB（不足 3 个 1s 蓝光分片）并卡死在
 *    `CacheBufferFullLoop` / `Source InitPlugin`；
 * 3. `gotcha` 302 冷流跳转节点与 `gotcha101` 不可达节点慢于直连区域边缘节点（如 `cn-*-*.bilivideo.com`）。
 *
 * 此外 #865 复测发现：API 26 HTTP-FLV 直播虽能起播，但 SetFlvObs 无时长水位线导致初始缓存不足 1s，
 * 约 1~2s 即触发 HiPlayer BUFFERING_START PAUSE 停顿数秒；HLS fMP4 在缺省策略下可稳定持续播放。
 * 因此本模块按协议分别产出安全策略，并由 BiliLiveApi 将 HLS fMP4 / HLS TS 作为主线与优先备用，HTTP-FLV 退居末位。
 */

export type LiveStreamProtocolKind = 'flv' | 'hls_fmp4' | 'hls_ts' | 'unknown';

export interface LivePlaybackStrategyInput {
  url: string;
  compactBufferMode: boolean;
  pureAudioStream: boolean;
  isCellular: boolean;
  smoothPriority: string;
  bufferDurationSec: number;
}

export interface LivePlaybackStrategyPlan {
  protocol: LiveStreamProtocolKind;
  /** undefined 表示缺省交给 HiStreamer 使用协议原生默认大缓存（避免 HLS 触发 1~4MB 窄缓存限制） */
  preferredBufferDuration?: number;
  /** 直播模式缺省交由 HiStreamer 自适应起播水位（强网 0.3s 秒开 / 弱网 5s 抗抖），彻底规避 SetFlvObs 30s 死锁 */
  preferredBufferDurationForPlaying?: number;
  /** 仅点播或经验证安全的场景使用，直播缺省避免触发非 FLV 报错及 API 26 SetFlvObs 阻塞 */
  thresholdForAutoQuickPlay?: number;
  showFirstFrameOnPrepare: boolean;
  preferredHdr: boolean;
}

export interface LiveHostTierInput {
  url: string;
  host: string;
  blacklisted: boolean;
  slow: boolean;
  pcdn: boolean;
  directCellMode: boolean;
  directWhitelist: boolean;
}

export interface LiveSecondaryDeferInput {
  navPushTransitionActive: boolean;
  adoptedHandoff: boolean;
  keepWs: boolean;
}

/** 识别直播流 URL 协议类型（基于路径部分，忽略 query 签名参数） */
export function detectLiveStreamProtocol(url: string): LiveStreamProtocolKind {
  const raw: string = url.trim().toLowerCase();
  if (raw === '') {
    return 'unknown';
  }
  const qIdx: number = raw.indexOf('?');
  const pathPart: string = qIdx >= 0 ? raw.slice(0, qIdx) : raw;
  if (pathPart.endsWith('.flv') || pathPart.indexOf('.flv/') >= 0) {
    return 'flv';
  }
  if (pathPart.endsWith('.m3u8')) {
    if (pathPart.endsWith('/index.m3u8') || pathPart.indexOf('fmp4') >= 0) {
      return 'hls_fmp4';
    }
    return 'hls_ts';
  }
  return 'unknown';
}

/** 识别是否属于多跳转 / 冷流重定向型 CDN 域名（仍可用作备选，但应排在直连区域边缘节点之后） */
export function isLiveRedirectGotchaHost(host: string): boolean {
  const h: string = host.trim().toLowerCase();
  if (h === '') {
    return false;
  }
  return h.indexOf('gotcha') >= 0 || h.indexOf('smtcdns.net') >= 0;
}

/** 识别已知高发不可解析或冷流超时的异常 gotcha 节点（仅降权至兜底队列，不硬删除） */
export function isLiveKnownDegradedHost(host: string): boolean {
  const h: string = host.trim().toLowerCase();
  if (h === '') {
    return false;
  }
  return h.indexOf('gotcha101') >= 0 || h.indexOf('akamaized.net') >= 0 ||
    h.indexOf('mirrorakam') >= 0 || h.indexOf('ov-gotcha') >= 0 ||
    h.indexOf('-ov.') >= 0 || h.startsWith('cn-hk-');
}

/**
 * 计算直播 CDN 节点优先级层级（数值越小越优先）：
 * - 0: 健康直连官方边缘节点（如 cn-bj-fx-01-01.bilivideo.com）
 * - 1: 常规 gotcha 302 边缘节点（或定向流量白名单内的慢/中继节点）
 * - 2: 慢节点 / 跨境节点 / 已知异常 gotcha101
 * - 3: PCDN 或定向流量非白名单节点
 * - 4: 黑名单失败节点
 */
export function resolveLiveHostTier(input: LiveHostTierInput): number {
  if (input.blacklisted) {
    return 4;
  }
  const degraded: boolean = input.slow || isLiveKnownDegradedHost(input.host);
  const redirectGotcha: boolean = isLiveRedirectGotchaHost(input.host);
  if (input.directCellMode) {
    if (input.directWhitelist) {
      if (degraded) {
        return 2;
      }
      return redirectGotcha ? 1 : 0;
    }
    return 3;
  }
  if (input.pcdn) {
    return 3;
  }
  if (degraded) {
    return 2;
  }
  if (redirectGotcha) {
    return 1;
  }
  return 0;
}

/** 按协议构造安全、零死锁的直播 PlaybackStrategy 方案 */
export function resolveLivePlaybackStrategy(input: LivePlaybackStrategyInput): LivePlaybackStrategyPlan {
  const protocol: LiveStreamProtocolKind = detectLiveStreamProtocol(input.url);
  const showFirstFrame: boolean = !input.pureAudioStream;
  if (protocol === 'hls_fmp4' || protocol === 'hls_ts') {
    // HLS 直播省略 preferredBufferDuration / preferredBufferDurationForPlaying / thresholdForAutoQuickPlay，
    // 防止 HlsSegmentManager 启用 userDefinedDuration 窄缓存（1~4MB）并阻塞在 CacheBufferFullLoop
    return {
      protocol: protocol,
      preferredBufferDuration: undefined,
      preferredBufferDurationForPlaying: undefined,
      thresholdForAutoQuickPlay: undefined,
      showFirstFrameOnPrepare: showFirstFrame,
      preferredHdr: false
    };
  }
  const safePrefBuf: number = Number.isFinite(input.bufferDurationSec) ? input.bufferDurationSec : 5;
  let flvBufSec: number = 6;
  if (input.compactBufferMode) {
    flvBufSec = 4;
  } else if (input.isCellular) {
    flvBufSec = Math.min(10, Math.max(6, Math.round(safePrefBuf)));
  } else if (input.smoothPriority === 'on') {
    flvBufSec = 6;
  } else {
    flvBufSec = Math.min(8, Math.max(5, Math.round(safePrefBuf)));
  }
  // HTTP-FLV 直播省略 preferredBufferDurationForPlaying 与 thresholdForAutoQuickPlay：
  // 1) 彻底绕开 HarmonyOS API 26 HiPlayer::SetFlvObs() 在 Preroll 前死等 30s 水位线；
  // 2) preferredBufferDuration 保持 4~10s 即可触发 HttpMediaDownloader 满额 4MB 环形缓冲，
  //    同时避免 SampleQueueController 将播放缓冲阈值拉到 12~18s 引发假性 BUFFERING_START 抖动。
  return {
    protocol: protocol,
    preferredBufferDuration: flvBufSec,
    preferredBufferDurationForPlaying: undefined,
    thresholdForAutoQuickPlay: undefined,
    showFirstFrameOnPrepare: showFirstFrame,
    preferredHdr: false
  };
}

/** 计算直播起播准备阶段看门狗超时（ms）：FLV 起播更快设 5.5s，HLS 设 6.5s，末位兜底设 7.5s 防止永久转圈 */
export function resolveLivePrepareWatchdogMs(url: string, isFinalCandidate: boolean): number {
  if (isFinalCandidate) {
    return 7500;
  }
  const proto: LiveStreamProtocolKind = detectLiveStreamProtocol(url);
  if (proto === 'flv') {
    return 5500;
  }
  return 6500;
}

/** 判断进入直播间时是否应将非视频首帧必需的次级任务（弹幕 WS、历史弹幕、房间元信息、表情预取、观看历史写盘）延后至入场转场落地后执行 */
export function shouldDeferLiveSecondaryWork(input: LiveSecondaryDeferInput): boolean {
  if (input.adoptedHandoff || input.keepWs) {
    return false;
  }
  return input.navPushTransitionActive;
}
