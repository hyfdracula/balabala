import { AudioTrackItem, VideoStreamTrack } from '../../common/Types';
import { isResumePositionCompleted } from '../storage/WatchProgressHelper';

const VIRGIN_HDR_MODE_MARKER: number = -1;

/**
 * 纯音频 / 听视频冷启动与长时暂停续播决策纯逻辑模块（零 HarmonyOS SDK 依赖，支持 Node 单测直跑）：
 * - 统一处理 B 站签名流 URL 过期判定（解析 deadline 参数 + 时长兜底），杜绝跨天/长时暂停后在失效直链上死循环；
 * - 统一构建纯音频多级容错候选队列（剩余 CDN 节点 -> 原始未改写签名链 -> 通用 AAC 降档 30280/30232/30216 -> durl 兜底）；
 * - 统一收口音频起播缓冲期防连点误打断仲裁、番剧/离线降级解析、冷启热池 AVPlayer 复用与超长队列滑动窗口持久化。
 */

export const AUDIO_STREAM_DEFAULT_MAX_AGE_MS: number = 45 * 60 * 1000;
export const AUDIO_STREAM_EXPIRY_SAFETY_SEC: number = 120;
export const AUDIO_LOAD_INFLIGHT_GUARD_MS: number = 6000;
export const AUDIO_QUEUE_SNAPSHOT_MAX_ITEMS: number = 100;

export type AudioSmartToggleAction =
  | 'pause'
  | 'noop_loading'
  | 'reload_track'
  | 'replay_from_start'
  | 'play';

export interface AudioSmartToggleInput {
  uiPlaying: boolean;
  loadInFlight: boolean;
  loadAgeMs: number;
  nativeState: string;
  hasLiveController: boolean;
  streamLikelyExpired: boolean;
}

export interface PureAudioCandidate {
  url: string;
  trackId: number;
  stageTag: string;
}

export interface PureAudioRecoveryRefreshInput {
  isLocalRecovery: boolean;
  hasRefreshCallback: boolean;
  liveStreamMode: boolean;
  hadUpstreamErr: boolean;
  midRecoveryCount: number;
  pureAudioStream: boolean;
  reason: string;
  hasActiveSourceBundle: boolean;
  streamLikelyExpired: boolean;
  remainingPureAudioFallbacks: number;
}

export type AudioTrackFetchKind = 'local' | 'live' | 'bangumi' | 'ugc' | 'invalid';

export interface AudioQueueWindowSlice {
  queue: AudioTrackItem[];
  index: number;
}

/** 从 B 站流地址查询串提取签名截止时间戳（秒级 Unix Epoch），未携带时返回 0 */
export function extractMediaUrlDeadlineSec(url: string): number {
  if (url === '') {
    return 0;
  }
  const m: RegExpMatchArray | null = url.match(/[?&]deadline=(\d{9,12})(?:&|$)/i);
  if (m === null || m.length < 2) {
    return 0;
  }
  const val: number = Number(m[1]);
  return Number.isFinite(val) && val > 1000000000 ? Math.floor(val) : 0;
}

/** 判断远程媒体流 URL 是否已过期或临近失效（本地文件永不过期） */
export function isMediaUrlLikelyExpired(
  url: string,
  fetchedAtMs: number,
  nowMs: number,
  maxAgeMs: number = AUDIO_STREAM_DEFAULT_MAX_AGE_MS,
  safetyMarginSec: number = AUDIO_STREAM_EXPIRY_SAFETY_SEC
): boolean {
  const trimmed: string = url.trim();
  if (trimmed === '' || trimmed.startsWith('file://') || trimmed.startsWith('/')) {
    return false;
  }
  const deadlineSec: number = extractMediaUrlDeadlineSec(trimmed);
  if (deadlineSec > 0) {
    const nowSec: number = Math.floor(nowMs / 1000);
    if (nowSec >= deadlineSec - Math.max(0, Math.floor(safetyMarginSec))) {
      return true;
    }
  }
  if (fetchedAtMs > 0 && maxAgeMs > 0 && nowMs >= fetchedAtMs) {
    if ((nowMs - fetchedAtMs) >= maxAgeMs) {
      return true;
    }
  }
  return false;
}

/**
 * 独立音频引擎（悬浮球 / 底部条 / 听音乐页 / 听 Tab）冷启动与稳态播控意图仲裁：
 * 1. UI 正在播放时始终优先响应暂停（兼容 #356/#396）；
 * 2. 冷启动拉流/装填进行中（6s 保护窗内且底层未报错）忽略重复点击，防连点打断在途请求或提前把按钮翻成播放态；
 * 3. 无活控制器、底层处于 idle/error/released 或当前签名流已过期时，直接走 reload_track 刷新最新音频流续播；
 * 4. 完播态（completed）未过期时明确返回 replay_from_start，归零重播；其余暂停/准备态直接 play。
 */
export function decideAudioToggleWithLoadState(input: AudioSmartToggleInput): AudioSmartToggleAction {
  if (input.uiPlaying) {
    return 'pause';
  }
  const st: string = input.nativeState;
  const inFreshLoadWindow: boolean = input.loadInFlight &&
    input.loadAgeMs >= 0 &&
    input.loadAgeMs < AUDIO_LOAD_INFLIGHT_GUARD_MS &&
    st !== 'error' &&
    st !== 'released';
  if (inFreshLoadWindow) {
    return 'noop_loading';
  }
  if (!input.hasLiveController) {
    return 'reload_track';
  }
  if (st === 'idle' || st === 'error' || st === 'released') {
    return 'reload_track';
  }
  if (input.streamLikelyExpired) {
    return 'reload_track';
  }
  if (st === 'completed') {
    return 'replay_from_start';
  }
  return 'play';
}

/**
 * 判定纯音频/点播播中恢复（recoverPlaybackAt）是否应直接向业务层请求刷新带签名流地址（onRefreshStream）：
 * - 解决纯音频流在跨天/长时暂停后 URL 过期时，userTriggered 重置 midRecoveryCount=1 导致永远跳过 API 刷新并死循环重试旧链的根因；
 * - 当纯音频 URL 已过期，或纯音频无剩余兜底候选且因恢复/起播/断流失败进入自愈时，立即刷新 API 最新流地址。
 */
export function shouldRefreshStreamFromApiOnRecover(input: PureAudioRecoveryRefreshInput): boolean {
  if (input.isLocalRecovery || !input.hasRefreshCallback) {
    return false;
  }
  if (input.liveStreamMode || input.hadUpstreamErr || input.midRecoveryCount >= 2 || !input.hasActiveSourceBundle) {
    return true;
  }
  if (!input.pureAudioStream) {
    return false;
  }
  if (input.streamLikelyExpired) {
    return true;
  }
  if (input.reason.indexOf('premature') >= 0 && input.midRecoveryCount >= 1) {
    return true;
  }
  if (input.remainingPureAudioFallbacks <= 0 && (
    input.reason.indexOf('resume') >= 0 ||
    input.reason.indexOf('expired') >= 0 ||
    input.reason.indexOf('prepare') >= 0 ||
    input.reason.indexOf('stopped') >= 0 ||
    input.reason.indexOf('eof') >= 0 ||
    input.reason.indexOf('all-candidates') >= 0 ||
    input.reason.indexOf('bad-state') >= 0 ||
    input.reason.indexOf('stuck') >= 0 ||
    input.reason.indexOf('frozen') >= 0 ||
    input.reason.indexOf('stall') >= 0 ||
    input.reason.indexOf('error') >= 0
  )) {
    return true;
  }
  return false;
}

/**
 * 构建纯音频直连播放的多级容错候选队列（不含已尝试的 primaryUrl）：
 * 1. 当前所选音轨剩余 CDN 候选（含被镜像改写压后的原始签名 baseUrl 与 backupUrls，防冷启单节点 403 断链）；
 * 2. 其余兼容 AAC 音轨降档（严格按 30280 192K -> 30232 132K -> 30216 64K 顺延，解决 Hi-Res FLAC / 杜比轨部分设备解码失败）；
 * 3. 流包内置 durlFallbackUrl 兜底（最终由外层 fallbackDirectResolver 兜底 MP4）。
 */
export function buildPureAudioCandidateQueue(
  dashAudios: VideoStreamTrack[],
  pickedTrackId: number,
  primaryUrl: string,
  primaryOrderedUrls: string[],
  durlFallbackUrl: string
): PureAudioCandidate[] {
  const out: PureAudioCandidate[] = [];
  const seen: Set<string> = new Set<string>();
  if (primaryUrl !== '') {
    seen.add(primaryUrl);
  }
  const pushCand = (rawUrl: string, trackId: number, stageTag: string): void => {
    const u: string = rawUrl.trim();
    if (u === '' || seen.has(u)) {
      return;
    }
    seen.add(u);
    out.push({ url: u, trackId: trackId, stageTag: stageTag });
  };

  // 1. 当前音轨排序后的其余 CDN 候选
  for (let i = 0; i < primaryOrderedUrls.length; i++) {
    pushCand(primaryOrderedUrls[i], pickedTrackId, 'cdn_alt');
  }
  // 2. 强制保底当前音轨的原始未改写签名 URL 与 backupUrls（防镜像域改写 403）
  for (let i = 0; i < dashAudios.length; i++) {
    const t: VideoStreamTrack = dashAudios[i];
    if (t.id !== pickedTrackId) {
      continue;
    }
    pushCand(t.baseUrl, t.id, 'origin_url');
    if (t.backupUrls !== undefined) {
      for (let j = 0; j < t.backupUrls.length; j++) {
        pushCand(t.backupUrls[j], t.id, 'origin_backup');
      }
    }
  }
  // 3. 兼容标准 AAC 音轨降档（30280 -> 30232 -> 30216），确保 Hi-Res / 杜比异常时无感降级可播
  const aacTierOrder: number[] = [30280, 30232, 30216];
  for (let ti = 0; ti < aacTierOrder.length; ti++) {
    const qn: number = aacTierOrder[ti];
    if (qn === pickedTrackId) {
      continue;
    }
    for (let i = 0; i < dashAudios.length; i++) {
      const t: VideoStreamTrack = dashAudios[i];
      if (t.id !== qn) {
        continue;
      }
      pushCand(t.baseUrl, t.id, 'aac_downgrade_' + String(qn));
      if (t.backupUrls !== undefined && t.backupUrls.length > 0) {
        pushCand(t.backupUrls[0], t.id, 'aac_downgrade_bak_' + String(qn));
      }
      break;
    }
  }
  // 4. durl 直链兜底
  pushCand(durlFallbackUrl, 0, 'durl_fallback');
  return out;
}

/**
 * 判定纯音频切流时是否真有必要销毁当前原生 AVPlayer 重建：
 * - 冷启动从热池刚取出的全新 virgin 空闲实例（AVPLAYER_HDR_MODE_VIRGIN && idle && !hadFatalError）从未绑定过视频画布，
 *   无需因 prevPureAudio(false) !== willPureAudio(true) 立即销毁重建并排队等 pendingOldRelease。
 */
export function shouldRebuildPlayerForPureAudioSwitch(
  forceRebuild: boolean,
  prevPureAudio: boolean,
  willPureAudio: boolean,
  lastHdrMode: number,
  nativeState: string,
  hadFatalError: boolean
): boolean {
  if (forceRebuild || hadFatalError) {
    return true;
  }
  if (prevPureAudio === willPureAudio) {
    return false;
  }
  const isUnusedVirgin: boolean = lastHdrMode === VIRGIN_HDR_MODE_MARKER && nativeState === 'idle';
  return !isUnusedVirgin;
}

/**
 * 判定音频单曲加载分支：
 * - 番剧优先凭 isBangumi + (epId / seasonId / cid) 进入番剧解析链路，修复冷启动无 bvid 时被误判「无法解析音频信息」；
 * - 离线文件不可读时调用方可清除 localFilePath 后二次调用本函数自动回退在线流。
 */
export function resolveAudioTrackFetchKind(track: AudioTrackItem): AudioTrackFetchKind {
  const localPath: string = track.localFilePath !== undefined ? track.localFilePath.trim() : '';
  if (localPath !== '') {
    return 'local';
  }
  if (track.isLive === true && (track.roomId ?? 0) > 0) {
    return 'live';
  }
  if (track.isBangumi === true && ((track.epId ?? 0) > 0 || (track.seasonId ?? 0) > 0 || track.cid > 0)) {
    return 'bangumi';
  }
  if (track.bvid.trim() !== '') {
    return 'ugc';
  }
  return 'invalid';
}

/** 校验并归一化冷启动/续播起始毫秒位置：贴近或越过片尾（昨天听完）统一归零重播 */
export function resolveAudioColdStartResumePosMs(
  rawPosMs: number,
  durationMs: number,
  isLive: boolean
): number {
  if (isLive || !Number.isFinite(rawPosMs) || rawPosMs <= 0) {
    return 0;
  }
  const cleanPos: number = Math.floor(rawPosMs);
  if (Number.isFinite(durationMs) && durationMs > 0 && isResumePositionCompleted(cleanPos, durationMs, false)) {
    return 0;
  }
  return cleanPos;
}

/**
 * 持久化超长音频队列（>100 项，如多集选集/大合集/收藏夹）时以当前播放曲目为中心截取滑动窗口，
 * 保证当前在听曲目（含 index >= 100）永不被 slice(0, 100) 截丢导致冷启动错播其他分集。
 */
export function sliceAudioQueueWindow(
  queue: AudioTrackItem[],
  index: number,
  maxItems: number = AUDIO_QUEUE_SNAPSHOT_MAX_ITEMS
): AudioQueueWindowSlice {
  const total: number = queue.length;
  if (total === 0) {
    return { queue: [], index: 0 };
  }
  const safeCap: number = Math.max(1, Math.floor(maxItems));
  const clampedIdx: number = Math.max(0, Math.min(total - 1, Math.floor(index)));
  if (total <= safeCap) {
    return { queue: queue.slice(), index: clampedIdx };
  }
  const halfBefore: number = Math.floor(safeCap / 3);
  let start: number = Math.max(0, clampedIdx - halfBefore);
  if (start + safeCap > total) {
    start = Math.max(0, total - safeCap);
  }
  return {
    queue: queue.slice(start, start + safeCap),
    index: clampedIdx - start
  };
}
