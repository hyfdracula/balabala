/**
 * 语音转写（ASR）音轨压缩与上传策略纯逻辑模块（零 HarmonyOS SDK 依赖，可直接跑 Node 单测）。
 *
 * - 默认上传上限 50MB（匹配硅基流动 /v1/audio/transcriptions 官方 50MB 限额与常规兼容接口），
 *   对明确限制 25MB 的 OpenAI 官方端点（api.openai.com）自动收敛至 24MB 预留 multipart 表单开销；
 * - 统一 64kbps 自动压码判定、下载体积上限、动态传输超时、可重试 HTTP 状态码与压缩结果验收策略。
 */

export const ASR_MAX_UPLOAD_BYTES_DEFAULT: number = 50 * 1024 * 1024;
export const ASR_MAX_UPLOAD_BYTES_OPENAI: number = 24 * 1024 * 1024;
export const ASR_FALLBACK_413_LIMIT_BYTES: number = 24 * 1024 * 1024;
export const ASR_MAX_SOURCE_DOWNLOAD_BYTES: number = 160 * 1024 * 1024;
export const ASR_TARGET_BITRATE_BPS: number = 64000;
/** 已有标准 AAC 音轨有效码率不高于 74kbps 且未超上传上限时跳过二次有损重编码，避免画质/音质代际劣化与无谓耗时 */
export const ASR_SKIP_COMPRESS_BITRATE_BPS: number = 74000;
export const ASR_MIN_VALID_TRANSCODE_BYTES: number = 256;

export interface AsrAudioSourceCandidate {
  url: string;
  trackId: number;
  bandwidthBps: number;
  codecs: string;
}

export interface AsrCompressionDecisionInput {
  fileBytes: number;
  durationSec: number;
  declaredBandwidthBps: number;
  trackId: number;
  codecs: string;
  uploadLimitBytes: number;
  isContainerWithVideo?: boolean;
}

export interface AsrCompressionDecision {
  shouldTranscode: boolean;
  reason: string;
  targetBitrateBps: number;
  estimatedBitrateBps: number;
}

export interface AsrDownloadTimeout {
  connectMs: number;
  transferMs: number;
  inactivityMs: number;
}

export interface AsrUploadTimeout {
  connectMs: number;
  transferMs: number;
}

export function extractAsrEndpointHost(rawUrl: string): string {
  const clean: string = rawUrl.trim().toLowerCase();
  const m: RegExpExecArray | null = /^https?:\/\/([^\/:?#]+)/.exec(clean);
  return m !== null && m[1] !== undefined ? m[1] : '';
}

/**
 * 解析当前转写端点对应的安全上传上限：
 * - 硅基流动（默认）、阿里云百炼、自定义网关/自部署端点统一支持 50MB；
 * - OpenAI 官方端点（api.openai.com）服务端硬限制 25MB，自动预留 multipart 表单头尾开销取 24MB。
 */
export function resolveAsrMaxUploadBytes(baseUrl: string): number {
  const host: string = extractAsrEndpointHost(baseUrl);
  if (host === 'api.openai.com') {
    return ASR_MAX_UPLOAD_BYTES_OPENAI;
  }
  return ASR_MAX_UPLOAD_BYTES_DEFAULT;
}

export function formatAsrLimitMb(limitBytes: number): number {
  if (!Number.isFinite(limitBytes) || limitBytes <= 0) {
    return 50;
  }
  return Math.max(1, Math.round(limitBytes / (1024 * 1024)));
}

export function isSpecialAsrAudioTrack(trackId: number, codecs: string): boolean {
  const low: string = codecs.trim().toLowerCase();
  return trackId === 30250 ||
    trackId === 30251 ||
    low.indexOf('ec-3') >= 0 ||
    low.indexOf('ac-3') >= 0 ||
    low.indexOf('flac') >= 0;
}

/**
 * 估算音轨有效码率（bps）：优先用实测文件体积与视频时长推导，其次采用 DASH 声明带宽。
 */
export function estimateEffectiveAudioBitrateBps(
  fileBytes: number,
  durationSec: number,
  declaredBandwidthBps: number
): number {
  if (fileBytes > 0 && durationSec >= 5) {
    return Math.round((fileBytes * 8) / durationSec);
  }
  if (declaredBandwidthBps > 0) {
    return Math.round(declaredBandwidthBps);
  }
  return 0;
}

/**
 * 判定下载的原始音频是否需要在上传前自动压码至 64kbps AAC（.m4a）：
 * - 超出上传上限、包含视频流、或为杜比/FLAC 等非常规编码 -> 必须转码压缩（并在上限内干净封装）；
 * - 有效码率高于 74kbps（如 132K / 192K） -> 自动压码至 64kbps 缩短上传耗时并扩大可转写时长；
 * - 已经为标准低码率（<= 74kbps，如 B 站 30216 64K AAC）且未超上限 -> 跳过二次有损重编码。
 */
export function decideAsrAudioCompression(input: AsrCompressionDecisionInput): AsrCompressionDecision {
  if (input.fileBytes <= 0) {
    return {
      shouldTranscode: false,
      reason: 'empty',
      targetBitrateBps: ASR_TARGET_BITRATE_BPS,
      estimatedBitrateBps: 0
    };
  }
  const effBitrate: number = estimateEffectiveAudioBitrateBps(
    input.fileBytes,
    input.durationSec,
    input.declaredBandwidthBps
  );
  if (input.isContainerWithVideo === true) {
    return {
      shouldTranscode: true,
      reason: 'extract_audio_from_video',
      targetBitrateBps: ASR_TARGET_BITRATE_BPS,
      estimatedBitrateBps: effBitrate
    };
  }
  if (input.fileBytes > input.uploadLimitBytes) {
    return {
      shouldTranscode: true,
      reason: 'exceeds_upload_limit',
      targetBitrateBps: ASR_TARGET_BITRATE_BPS,
      estimatedBitrateBps: effBitrate
    };
  }
  if (isSpecialAsrAudioTrack(input.trackId, input.codecs)) {
    return {
      shouldTranscode: true,
      reason: 'special_codec',
      targetBitrateBps: ASR_TARGET_BITRATE_BPS,
      estimatedBitrateBps: effBitrate
    };
  }
  if (effBitrate > ASR_SKIP_COMPRESS_BITRATE_BPS) {
    return {
      shouldTranscode: true,
      reason: 'bitrate_above_64k',
      targetBitrateBps: ASR_TARGET_BITRATE_BPS,
      estimatedBitrateBps: effBitrate
    };
  }
  if (effBitrate <= 0 && input.fileBytes > 512 * 1024) {
    return {
      shouldTranscode: true,
      reason: 'unknown_bitrate',
      targetBitrateBps: ASR_TARGET_BITRATE_BPS,
      estimatedBitrateBps: 0
    };
  }
  return {
    shouldTranscode: false,
    reason: 'already_64k_or_lower',
    targetBitrateBps: ASR_TARGET_BITRATE_BPS,
    estimatedBitrateBps: effBitrate
  };
}

/**
 * 计算原始音轨拉取的磁盘缓存上限：
 * - 已经是 64K 档（<= 68kbps）时仅略高于上传上限（+4MB），避免无意义拉取超大文件；
 * - 高码率/未知码率/无损轨允许拉取最多 160MB 到临时文件，再经本地 64kbps 压码收束至 50MB 内。
 */
export function resolveAsrSourceDownloadCapBytes(
  uploadLimitBytes: number,
  declaredBandwidthBps: number,
  trackId: number,
  codecs: string
): number {
  const safeUpload: number = Math.max(1024 * 1024, uploadLimitBytes);
  if (!isSpecialAsrAudioTrack(trackId, codecs) &&
    trackId === 30216 &&
    declaredBandwidthBps > 0 &&
    declaredBandwidthBps <= 68000) {
    return safeUpload + 4 * 1024 * 1024;
  }
  return Math.max(safeUpload, ASR_MAX_SOURCE_DOWNLOAD_BYTES);
}

/**
 * 验收本地 64kbps 转码输出是否应替换原文件：
 * - 原文件超上传上限时，只要转码产出合法且 <= 上限即采用；
 * - 原文件未超上限时，仅在体积真实缩减至少 5% 时采用（避免无收益的二次有损重编码）。
 */
export function shouldAcceptTranscodedOutput(
  srcBytes: number,
  dstBytes: number,
  uploadLimitBytes: number
): boolean {
  if (dstBytes < ASR_MIN_VALID_TRANSCODE_BYTES || dstBytes > uploadLimitBytes) {
    return false;
  }
  if (srcBytes > uploadLimitBytes) {
    return true;
  }
  return dstBytes < Math.floor(srcBytes * 0.95);
}

/** 下载阶段超时：3 分钟总时长 + 30 秒无数据活跃检测，避免 50MB~160MB 长音轨误判超时或死等 */
export function computeAsrDownloadTimeoutMs(downloadCapBytes: number): AsrDownloadTimeout {
  const mb: number = Math.max(1, downloadCapBytes / (1024 * 1024));
  const transferMs: number = Math.max(90000, Math.min(240000, Math.round(60000 + mb * 1000)));
  return {
    connectMs: 15000,
    transferMs: transferMs,
    inactivityMs: 30000
  };
}

/** 上传与云端推理超时：随体积在 120s ~ 300s 间线性放宽，不设短 inactivityMs 以兼容云端长音频推理静音等待 */
export function computeAsrUploadTimeoutMs(uploadBytes: number): AsrUploadTimeout {
  const mb: number = Math.max(0, uploadBytes / (1024 * 1024));
  const extraMs: number = Math.max(0, mb - 10) * 4500;
  const transferMs: number = Math.max(120000, Math.min(300000, Math.round(120000 + extraMs)));
  return {
    connectMs: 15000,
    transferMs: transferMs
  };
}

/** 可安全自动重试的瞬态网络/限流/网关错误（认证 401/403、参数 400、404 不盲目重试） */
export function isRetryableAsrHttpStatus(statusCode: number): boolean {
  return statusCode === 0 ||
    statusCode === 408 ||
    statusCode === 429 ||
    statusCode === 502 ||
    statusCode === 503 ||
    statusCode === 504;
}

/** 估算截断场景下实际送检音频时长（秒），避免纯文本模型按原视频全长拉宽导致时间轴严重漂移 */
export function computeEffectiveAsrDurationSec(
  totalDurationSec: number,
  encodedDurationMs: number,
  rawKeptBytes: number,
  rawTotalBytes: number
): number {
  if (encodedDurationMs > 0) {
    const sec: number = Math.max(1, Math.round(encodedDurationMs / 1000));
    if (totalDurationSec > 0) {
      return Math.min(totalDurationSec, sec);
    }
    return sec;
  }
  if (totalDurationSec > 0 && rawTotalBytes > 0 && rawKeptBytes > 0 && rawKeptBytes < rawTotalBytes) {
    return Math.max(1, Math.round(totalDurationSec * (rawKeptBytes / rawTotalBytes)));
  }
  return totalDurationSec > 0 ? totalDurationSec : 0;
}

export function formatAsrCompleteToast(
  cueCount: number,
  truncated: boolean,
  estimatedTs: boolean,
  limitMb: number,
  mountOnScreen: boolean,
  compressedTo64k: boolean
): string {
  const safeMb: number = limitMb > 0 ? Math.round(limitMb) : 50;
  const compressTag: string = compressedTo64k ? '，已自动压码 64k' : '';
  if (truncated && estimatedTs) {
    return '转写完成（长音频已截断前 ' + String(safeMb) + 'MB' + compressTag + '，时间轴为估算，建议换用 Whisper 模型）';
  }
  if (truncated) {
    return '转写完成（共 ' + String(cueCount) + ' 段，长音频仅转写前 ' + String(safeMb) + 'MB' + compressTag + '）';
  }
  if (estimatedTs) {
    return '转写完成（共 ' + String(cueCount) + ' 段' + compressTag + '，时间轴按语速估算，建议换用 Whisper 模型）';
  }
  return mountOnScreen
    ? ('语音转写完成，已挂载字幕（' + String(cueCount) + ' 段' + compressTag + '）')
    : ('语音转写完成（' + String(cueCount) + ' 段' + compressTag + '）');
}
