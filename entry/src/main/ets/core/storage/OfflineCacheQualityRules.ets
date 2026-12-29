/**
 * 离线缓存清晰度选择、跟随播放清晰度与 DASH 轨道封装兼容性纯逻辑规则模块（零 HarmonyOS SDK 依赖，可直接 Node 单测）：
 * - 解除历史 1080P (qn=80) 截断，完整支持 360P..8K / 1080P+ / 1080P60 / 4K / HDR 真彩 / 杜比视界离线缓存；
 * - 统一收口设置页「默认缓存清晰度（0=跟随播放清晰度）」与播放页下载面板默认落点解析；
 * - 按 HarmonyOS OH_AVMuxer MP4 封装约束过滤视频（AVC/HEVC，排除 AV1）与音频（AAC/MP3，排除 FLAC/E-AC-3），
 *   并严格保持杜比视界 `126 -> 125 (HDR 真彩) -> 120 (4K SDR)` 降级顺序。
 */

import { PlayStreamBundle, VideoStreamTrack } from '../../common/Types';
import { isDolbyVisionQuality, isDolbyVisionTrack, isHdrQuality, qualityBadgeText } from '../api/BiliApiJson';
import {
  DOLBY_VISION_MODE_COMPAT,
  DOLBY_VISION_MODE_DOWNGRADE,
  isDolbyVisionTrackPlayable
} from '../player/DolbyVisionPolicy';
import { PlaybackTransport } from '../player/PlaybackTransport';

/** 离线缓存支持的全部清晰度档位（高到低排列） */
export const OFFLINE_CACHE_QUALITY_ORDER: number[] = [127, 126, 125, 120, 116, 112, 80, 74, 64, 32, 16];

/** 尚未获取当前视频流元信息时，下载浮层兜底展示的清晰度胶囊列表 */
export const DEFAULT_OFFLINE_QUALITY_CHIPS: number[] = [120, 116, 112, 80, 64, 32, 16];

export interface OfflineCacheSettingOption {
  id: string;
  label: string;
  desc: string;
}

/** 设置页「默认缓存清晰度」选项列表（0 保持与历史配置兼容，语义明确为跟随当前播放清晰度） */
export const OFFLINE_CACHE_SETTING_OPTIONS: OfflineCacheSettingOption[] = [
  { id: '0', label: '跟随播放清晰度', desc: '按播放页当前或默认清晰度缓存（含 4K / HDR / 1080P60）' },
  { id: '127', label: '8K 超高清', desc: '最高分辨率（需大会员与片源支持，体积很大）' },
  { id: '126', label: '杜比视界', desc: '高动态画质（不兼容片源自动降级 HDR 真彩 / 4K）' },
  { id: '125', label: 'HDR 真彩', desc: '10bit 高动态范围广色域（需大会员与片源支持）' },
  { id: '120', label: '4K 超清', desc: '超高清画质（需登录与大会员支持）' },
  { id: '116', label: '1080P 60帧', desc: '高帧率流畅画质' },
  { id: '112', label: '1080P+ 高码率', desc: '高码率高清画质' },
  { id: '80', label: '1080P 高清', desc: '标准高清，适合 Wi-Fi 缓存' },
  { id: '64', label: '720P 高清', desc: '体积适中，兼顾清晰与空间' },
  { id: '32', label: '480P 清晰', desc: '省空间画质' },
  { id: '16', label: '360P 流畅', desc: '最省存储空间' }
];

export interface InitialDownloadQualityInput {
  defaultCacheQuality: number;
  currentQuality: number;
  preferredSessionQuality: number;
  availableQualities: number[];
}

export interface OfflineDashSelectOptions {
  preferVideoCodec: string;
  preferAudioQuality: number;
  hdrPlayEnabled: boolean;
  dvSupported: boolean;
  hdrSupported: boolean;
  dolbyVisionMode?: string;
  /** 当杜比视界封装失败降级重试时，设为 true 以排除 dvh1/126 轨沿 126 -> 125 -> 120 顺延 */
  excludeDolbyVision?: boolean;
}

export interface OfflineDashTrackSelection {
  video: VideoStreamTrack;
  audio: VideoStreamTrack | null;
  actualQn: number;
  estimatedVideoBytes: number;
  estimatedAudioBytes: number;
}

/** 校验清晰度编号是否属于有效的视频离线缓存档位 */
export function isValidOfflineCacheQuality(qn: number): boolean {
  return Number.isFinite(qn) && OFFLINE_CACHE_QUALITY_ORDER.indexOf(Math.floor(qn)) >= 0;
}

/** 归一化存储的 defaultCacheQuality：0 表示跟随播放清晰度，合法画质保留，异常值归零 */
export function normalizeDefaultCacheQuality(raw: number): number {
  if (!Number.isFinite(raw)) {
    return 0;
  }
  const n: number = Math.floor(raw);
  if (n <= 0) {
    return 0;
  }
  return isValidOfflineCacheQuality(n) ? n : 0;
}

/** 设置页「默认缓存清晰度」行右侧短文案 */
export function formatDefaultCacheQualitySettingValue(defaultCacheQuality: number): string {
  const norm: number = normalizeDefaultCacheQuality(defaultCacheQuality);
  if (norm <= 0) {
    return '跟随清晰度';
  }
  return qualityBadgeText(norm);
}

/**
 * 判断视频编码是否支持通过 HarmonyOS OH_AVMuxer 封装进标准 MP4：
 * - 允许 AVC (H.264) 与 HEVC (H.265，含 10-bit HDR10 / HLG / HDR Vivid / 兼容层 hvc1)；
 * - 允许显式可播的 HEVC-based 杜比视界（dvh1/dvhe，后续若系统解封装拒收则自动降级 126 -> 125 -> 120）；
 * - 明确排除 AV1（av01/av1/dav1），因系统 MP4 AVMuxer 不支持 AV1 封装。
 */
export function isMp4MuxableVideoCodec(codecs: string): boolean {
  const low: string = codecs.toLowerCase().trim();
  if (low === '') {
    return true;
  }
  if (low.startsWith('av01') || low.startsWith('av1') || low.startsWith('dav1')) {
    return false;
  }
  return low.startsWith('avc') ||
    low.startsWith('hev') ||
    low.startsWith('hvc') ||
    low.startsWith('dvh1') ||
    low.startsWith('dvhe');
}

export function isMp4MuxableVideoTrack(track: VideoStreamTrack): boolean {
  if (track.baseUrl === '' || track.id <= 0 || track.id >= 30000) {
    return false;
  }
  return isMp4MuxableVideoCodec(track.codecs);
}

/**
 * 判断音频轨是否支持通过 HarmonyOS OH_AVMuxer 封装进标准 MP4：
 * - 允许 AAC (mp4a.* / 30280 / 30232 / 30216) 与 MPEG MP3；
 * - 明确排除 Hi-Res FLAC (30251) 与杜比全景声 E-AC-3 (30250)，避免 MP4 封装失败或图库无声。
 */
export function isMp4MuxableAudioTrack(track: VideoStreamTrack): boolean {
  if (track.baseUrl === '') {
    return false;
  }
  if (track.id === 30251 || track.id === 30250) {
    return false;
  }
  const low: string = track.codecs.toLowerCase().trim();
  if (low.indexOf('flac') >= 0 || low.startsWith('ec-3') || low.startsWith('ac-3') || low.indexOf('opus') >= 0) {
    return false;
  }
  if (low === '') {
    return track.id === 30280 || track.id === 30232 || track.id === 30216 || track.id < 30250;
  }
  return low.startsWith('mp4a') || low.indexOf('aac') >= 0 || low.indexOf('mp3') >= 0 || low.indexOf('mpeg') >= 0;
}

function sortQualitiesDesc(raw: number[]): number[] {
  const seen: Set<number> = new Set<number>();
  const valid: number[] = [];
  for (let i = 0; i < raw.length; i++) {
    const q: number = Math.floor(raw[i]);
    if (isValidOfflineCacheQuality(q) && !seen.has(q)) {
      seen.add(q);
      valid.push(q);
    }
  }
  valid.sort((a: number, b: number) => b - a);
  return valid;
}

/**
 * 计算播放页下载弹窗应展示的可选清晰度列表（高到低）：
 * - 优先基于当前 streamBundle 真实可下载的 MP4 兼容 DASH 轨道提取清晰度（不虚标大会员无轨档位）；
 * - 若当前为多 P / 合集且用户预设了更高默认缓存清晰度，则保留该目标档位以便其他高画质分 P 命中；
 * - 若当前尚无流信息（如离线进入或起播未完成），返回默认全档位列表并纳入用户预设清晰度。
 */
export function buildDownloadSheetQualityOptions(
  bundle: PlayStreamBundle | null,
  defaultCacheQuality: number,
  currentQuality: number,
  preferredSessionQuality: number,
  isMultiItemCollection: boolean = false,
  dvSupported: boolean = false,
  dolbyVisionMode: string = DOLBY_VISION_MODE_COMPAT
): number[] {
  const normDefault: number = normalizeDefaultCacheQuality(defaultCacheQuality);
  const normCurrent: number = isValidOfflineCacheQuality(currentQuality) ? Math.floor(currentQuality) : 0;
  const normPref: number = isValidOfflineCacheQuality(preferredSessionQuality) ? Math.floor(preferredSessionQuality) : 0;

  if (bundle !== null && bundle.dashVideos.length > 0) {
    const fromTracks: number[] = [];
    for (let i = 0; i < bundle.dashVideos.length; i++) {
      const t: VideoStreamTrack = bundle.dashVideos[i];
      if (!isMp4MuxableVideoTrack(t)) {
        continue;
      }
      if (isDolbyVisionTrack(t) && !isDolbyVisionTrackPlayable(t, dvSupported, dolbyVisionMode)) {
        continue;
      }
      fromTracks.push(t.id);
    }
    if (fromTracks.length > 0) {
      if (isMultiItemCollection && normDefault > 0) {
        fromTracks.push(normDefault);
      }
      return sortQualitiesDesc(fromTracks);
    }
  }

  if (bundle !== null && bundle.acceptQuality.length > 0) {
    const fromAccept: number[] = [];
    for (let i = 0; i < bundle.acceptQuality.length; i++) {
      const q: number = bundle.acceptQuality[i];
      if (isDolbyVisionQuality(q) && !dvSupported && dolbyVisionMode === DOLBY_VISION_MODE_DOWNGRADE) {
        continue;
      }
      fromAccept.push(q);
    }
    if (fromAccept.length > 0) {
      return sortQualitiesDesc(fromAccept);
    }
  }

  const fallback: number[] = DEFAULT_OFFLINE_QUALITY_CHIPS.slice();
  if (normDefault > 0) {
    fallback.push(normDefault);
  }
  if (normCurrent > 0) {
    fallback.push(normCurrent);
  }
  if (normPref > 0) {
    fallback.push(normPref);
  }
  return sortQualitiesDesc(fallback);
}

/**
 * 解析下载弹窗打开时或点击缓存时的默认目标清晰度：
 * - defaultCacheQuality > 0：优先使用用户指定的默认缓存清晰度；
 * - defaultCacheQuality === 0（跟随播放清晰度）：优先使用播放页当前清晰度，其次会话默认清晰度（如 4K 120），兜底 80；
 * - 若已知当前视频可用清晰度列表，则落位至精确命中或不超过目标的最高可用清晰度（绝不硬截断到 80）。
 */
export function resolveInitialDownloadQuality(input: InitialDownloadQualityInput): number {
  const normDefault: number = normalizeDefaultCacheQuality(input.defaultCacheQuality);
  const normCurrent: number = isValidOfflineCacheQuality(input.currentQuality) ? Math.floor(input.currentQuality) : 0;
  const normPreferred: number = isValidOfflineCacheQuality(input.preferredSessionQuality)
    ? Math.floor(input.preferredSessionQuality)
    : 0;

  let desired: number = normDefault > 0
    ? normDefault
    : (normCurrent > 0 ? normCurrent : (normPreferred > 0 ? normPreferred : 80));

  const avail: number[] = sortQualitiesDesc(input.availableQualities);
  if (avail.length === 0) {
    return desired;
  }
  if (avail.indexOf(desired) >= 0) {
    return desired;
  }

  // 寻找不超过 desired 的最高可用档位（例如目标 4K 120，片源最高 1080P60 116 -> 落位 116）
  for (let i = 0; i < avail.length; i++) {
    if (avail[i] <= desired) {
      return avail[i];
    }
  }
  // 全部档位均高于 desired 时，选最低档位
  return avail[avail.length - 1];
}

/**
 * 在播放页原地切集或流元数据更新导致候选清晰度变化时，将当前选中档位对齐至有效候选（防止浮层出现无任何高亮项）：
 * - 若原选中档位仍在候选内，直接保持；
 * - 否则回落至不超过原选中档位的最高可用档位（全部更高时取最低档）。
 */
export function reconcileSelectedDownloadQuality(selectedQn: number, availableQualities: number[]): number {
  const avail: number[] = sortQualitiesDesc(availableQualities);
  const safeSelected: number = isValidOfflineCacheQuality(selectedQn) ? Math.floor(selectedQn) : 80;
  if (avail.length === 0) {
    return safeSelected;
  }
  if (avail.indexOf(safeSelected) >= 0) {
    return safeSelected;
  }
  for (let i = 0; i < avail.length; i++) {
    if (avail[i] <= safeSelected) {
      return avail[i];
    }
  }
  return avail[avail.length - 1];
}

/**
 * 按码率与时长粗略估算单条 DASH 轨道字节数（用于下载开始前与两阶段总进度映射）。
 */
export function estimateDashTrackBytes(track: VideoStreamTrack | null, durationMs: number): number {
  if (track === null || track.bandwidth <= 0 || durationMs <= 0) {
    return 0;
  }
  return Math.max(0, Math.floor((track.bandwidth / 8) * (durationMs / 1000)));
}

/**
 * 从 PlayStreamBundle 中为离线缓存选择可被 HarmonyOS OH_AVMuxer 无损封装进 MP4 的最佳视频轨与音频轨：
 * - 过滤 AV1 视频轨与 FLAC / E-AC-3 音频轨；
 * - 严格保持杜比视界 `126 -> 125 (HDR 真彩) -> 120 (4K SDR)` 降级顺序；
 * - 缓存时默认尊重用户明确选择的清晰度（不把显式选定的 120 4K SDR 自动篡改成 125 HDR）。
 */
export function selectOfflineDashTracks(
  bundle: PlayStreamBundle | null,
  targetQn: number,
  opts: OfflineDashSelectOptions
): OfflineDashTrackSelection | null {
  if (bundle === null || bundle.dashVideos.length === 0) {
    return null;
  }
  const muxableVideos: VideoStreamTrack[] = [];
  for (let i = 0; i < bundle.dashVideos.length; i++) {
    const t: VideoStreamTrack = bundle.dashVideos[i];
    if (!isMp4MuxableVideoTrack(t)) {
      continue;
    }
    if (opts.excludeDolbyVision === true && (t.id === 126 || isDolbyVisionTrack(t))) {
      continue;
    }
    muxableVideos.push(t);
  }
  if (muxableVideos.length === 0) {
    return null;
  }

  const safeTargetQn: number = isValidOfflineCacheQuality(targetQn) ? Math.floor(targetQn) : 80;
  const dvMode: string = opts.excludeDolbyVision === true
    ? DOLBY_VISION_MODE_DOWNGRADE
    : (opts.dolbyVisionMode ?? DOLBY_VISION_MODE_COMPAT);
  const effectiveHdrEnabled: boolean = opts.hdrPlayEnabled || isHdrQuality(safeTargetQn);

  const pickedVideo: VideoStreamTrack = PlaybackTransport.pickBestVideoTrack(
    muxableVideos,
    safeTargetQn,
    opts.preferVideoCodec,
    false, // 离线缓存按精确目标画质落位，不擅自把 4K SDR (120) 改成 HDR (125)
    effectiveHdrEnabled,
    false,
    opts.excludeDolbyVision === true ? false : opts.dvSupported,
    opts.hdrSupported,
    dvMode
  );

  // 同清晰度下若有标准 hvc1/hev1 轨，优先避免把 dvh1 封装进通用 MP4 引发部分外部播放器不识别
  let finalVideo: VideoStreamTrack = pickedVideo;
  if (pickedVideo.codecs.toLowerCase().trim().startsWith('dvh')) {
    for (let i = 0; i < muxableVideos.length; i++) {
      const cand: VideoStreamTrack = muxableVideos[i];
      const lowC: string = cand.codecs.toLowerCase().trim();
      if (cand.id === pickedVideo.id && (lowC.startsWith('hvc') || lowC.startsWith('hev'))) {
        finalVideo = cand;
        break;
      }
    }
  }

  const muxableAudios: VideoStreamTrack[] = [];
  for (let i = 0; i < bundle.dashAudios.length; i++) {
    if (isMp4MuxableAudioTrack(bundle.dashAudios[i])) {
      muxableAudios.push(bundle.dashAudios[i]);
    }
  }
  const pickedAudio: VideoStreamTrack | null = muxableAudios.length > 0
    ? PlaybackTransport.pickBestAudioTrack(muxableAudios, opts.preferAudioQuality > 0 ? opts.preferAudioQuality : 30280)
    : null;

  return {
    video: finalVideo,
    audio: pickedAudio,
    actualQn: finalVideo.id > 0 ? finalVideo.id : safeTargetQn,
    estimatedVideoBytes: estimateDashTrackBytes(finalVideo, bundle.durationMs),
    estimatedAudioBytes: estimateDashTrackBytes(pickedAudio, bundle.durationMs)
  };
}

/**
 * 将 DASH 分轨下载 + 原生 MP4 封装三阶段进度平滑映射至 0..99：
 * - 视频下载：0..84%
 * - 音频下载：84..94%
 * - 原生无损封装：96%
 */
export function computeDashDownloadPercent(
  phase: 'video' | 'audio' | 'mux',
  written: number,
  total: number,
  hasAudio: boolean
): number {
  if (phase === 'mux') {
    return 96;
  }
  const ratio: number = total > 0 ? Math.max(0, Math.min(1, written / total)) : 0;
  if (phase === 'video') {
    const cap: number = hasAudio ? 84 : 94;
    return Math.max(0, Math.min(cap, Math.floor(ratio * cap)));
  }
  return Math.max(84, Math.min(94, 84 + Math.floor(ratio * 10)));
}

/**
 * 并行下载 DASH 音视频双轨时的合并总进度映射（0..94%，随后进入 96% 无损封装）：
 * - 按实际已收总字节 (videoWritten + audioWritten) / (videoTotal + audioTotal) 平滑推进，消除 84% 串行音频断崖；
 * - 总字节尚未完全探测完成时自动按单轨权重平滑过渡，绝不出现进度回跳。
 */
export function computeCombinedDashDownloadPercent(
  videoWritten: number,
  videoTotal: number,
  audioWritten: number,
  audioTotal: number,
  hasAudio: boolean
): number {
  const safeVW: number = Number.isFinite(videoWritten) && videoWritten > 0 ? videoWritten : 0;
  const safeVT: number = Number.isFinite(videoTotal) && videoTotal > 0 ? videoTotal : 0;
  if (!hasAudio) {
    return computeDashDownloadPercent('video', safeVW, safeVT, false);
  }
  const safeAW: number = Number.isFinite(audioWritten) && audioWritten > 0 ? audioWritten : 0;
  const safeAT: number = Number.isFinite(audioTotal) && audioTotal > 0 ? audioTotal : 0;
  const effVT: number = Math.max(safeVT, safeVW);
  const effAT: number = Math.max(safeAT, safeAW);
  const combinedTotal: number = effVT + effAT;
  if (combinedTotal <= 0) {
    return 0;
  }
  const ratio: number = Math.max(0, Math.min(1, (safeVW + safeAW) / combinedTotal));
  return Math.max(0, Math.min(94, Math.floor(ratio * 94)));
}
