/**
 * 播放页无弹幕视频帧截图纯逻辑规则模块（零鸿蒙 SDK 依赖，可直接在 Node 回归单测中全量验证）：
 * - 统一校验截图前置条件（非纯音频、首帧已就绪、有效 Surface、防并发重入）；
 * - 按视频原始分辨率（videoW x videoH）校正 Surface 回读帧的纵横比：
 *   1. 若硬件解码器存在 16/32 像素宏块对齐填充（如 1920x1088 vs 1920x1080），直接无损裁剪回精确原始尺寸；
 *   2. 若显示比例相对原始视频比例偏差超 1.5%（如拉伸/4:3/1:1/VPE 视口表面），仅做不放大轴向缩放以精确还原原始视频比例；
 *   3. 360° 全景模式下保留当前视角渲染画面比例；
 * - 生成符合鸿蒙媒体库 PhotoCreationConfig 合法性约束的文件标题（零非法字符、零 Emoji、受控长度）。
 */

export type FrameAspectAction = 'keep' | 'crop' | 'scale';

export interface VideoFrameAspectPlan {
  action: FrameAspectAction;
  targetW: number;
  targetH: number;
  cropW: number;
  cropH: number;
  scaleX: number;
  scaleY: number;
}

export interface VideoFrameCaptureGuardInput {
  pageDisposed: boolean;
  inFlight: boolean;
  audioOnlyMode: boolean;
  dataSaverHold: boolean;
  cellularConfirmHold: boolean;
  firstFrameReady: boolean;
  surfaceId: string;
}

export interface VideoFrameCaptureGuardResult {
  canCapture: boolean;
  silent: boolean;
  reason: string;
}

export const FRAME_ASPECT_TOLERANCE: number = 0.015;
export const FRAME_MACROBLOCK_PAD_MAX_PX: number = 32;
export const FRAME_TITLE_MAX_CHARS: number = 48;

export function resolveVideoFrameCaptureGuard(input: VideoFrameCaptureGuardInput): VideoFrameCaptureGuardResult {
  if (input.pageDisposed || input.inFlight) {
    return { canCapture: false, silent: true, reason: '' };
  }
  if (input.audioOnlyMode) {
    return { canCapture: false, silent: false, reason: '当前为纯音频模式，请先返回视频画面后再截图' };
  }
  if (input.dataSaverHold || input.cellularConfirmHold) {
    return { canCapture: false, silent: false, reason: '视频尚未开始播放，暂无法截图' };
  }
  if (!input.firstFrameReady || input.surfaceId.trim() === '') {
    return { canCapture: false, silent: false, reason: '视频画面尚未就绪，请稍候再试' };
  }
  return { canCapture: true, silent: false, reason: '' };
}

/**
 * 计算 Surface 捕获位图到视频原始比例的规范化方案：
 * - 始终不放大任意轴（scaleX <= 1, scaleY <= 1），既避免插值糊边又杜绝 4K 位图超 128MiB 上限；
 * - 优先识别硬解宏块填充（raw >= video 且超出 <= 32px）做无损 crop，再按比例误差 > 1.5% 做等质单轴收缩。
 */
export function computeVideoFrameAspectPlan(
  rawW: number,
  rawH: number,
  videoW: number,
  videoH: number,
  vrModeActive: boolean = false
): VideoFrameAspectPlan {
  const safeRawW: number = Number.isFinite(rawW) && rawW > 0 ? Math.round(rawW) : 0;
  const safeRawH: number = Number.isFinite(rawH) && rawH > 0 ? Math.round(rawH) : 0;
  const keepPlan: VideoFrameAspectPlan = {
    action: 'keep',
    targetW: safeRawW,
    targetH: safeRawH,
    cropW: 0,
    cropH: 0,
    scaleX: 1,
    scaleY: 1
  };
  if (safeRawW < 2 || safeRawH < 2 || vrModeActive) {
    return keepPlan;
  }
  const hasAuthoritativeVideoDims: boolean = Number.isFinite(videoW) && Number.isFinite(videoH) &&
    videoW >= 2 && videoH >= 2;
  if (!hasAuthoritativeVideoDims) {
    return keepPlan;
  }
  const srcW: number = Math.round(videoW);
  const srcH: number = Math.round(videoH);

  // 1. 硬件解码器对齐填充检测（如 1920x1088 vs 1920x1080）：直接左上角无损裁剪至精确原始分辨率
  const isRealPixelVideoDims: boolean = srcW >= 64 && srcH >= 64;
  if (isRealPixelVideoDims) {
    const dw: number = safeRawW - srcW;
    const dh: number = safeRawH - srcH;
    if (dw >= 0 && dh >= 0 && (dw > 0 || dh > 0) &&
      dw <= FRAME_MACROBLOCK_PAD_MAX_PX && dh <= FRAME_MACROBLOCK_PAD_MAX_PX) {
      return {
        action: 'crop',
        targetW: srcW,
        targetH: srcH,
        cropW: srcW,
        cropH: srcH,
        scaleX: 1,
        scaleY: 1
      };
    }
  }

  // 2. 比例一致性判定：与原始视频比例偏差 <= 1.5% 时保留原生清晰像素零重采样
  const rawRatio: number = safeRawW / safeRawH;
  const targetRatio: number = srcW / srcH;
  if (!Number.isFinite(rawRatio) || !Number.isFinite(targetRatio) || targetRatio <= 0) {
    return keepPlan;
  }
  const relDiff: number = Math.abs(rawRatio - targetRatio) / targetRatio;
  if (relDiff <= FRAME_ASPECT_TOLERANCE) {
    return keepPlan;
  }

  // 3. 比例不一致（如强行拉伸 / 4:3 / 1:1 / VPE 视口表面）：收缩偏长轴还原精确原始视频比例（严禁放大像素）
  if (rawRatio > targetRatio) {
    const targetW: number = Math.max(2, Math.min(safeRawW, Math.round(safeRawH * targetRatio)));
    if (targetW === safeRawW) {
      return keepPlan;
    }
    return {
      action: 'scale',
      targetW: targetW,
      targetH: safeRawH,
      cropW: 0,
      cropH: 0,
      scaleX: targetW / safeRawW,
      scaleY: 1
    };
  }
  const targetH: number = Math.max(2, Math.min(safeRawH, Math.round(safeRawW / targetRatio)));
  if (targetH === safeRawH) {
    return keepPlan;
  }
  return {
    action: 'scale',
    targetW: safeRawW,
    targetH: targetH,
    cropW: 0,
    cropH: 0,
    scaleX: 1,
    scaleY: targetH / safeRawH
  };
}

export function formatVideoFrameResolution(width: number, height: number): string {
  const w: number = Number.isFinite(width) && width > 0 ? Math.round(width) : 0;
  const h: number = Number.isFinite(height) && height > 0 ? Math.round(height) : 0;
  if (w <= 0 || h <= 0) {
    return '';
  }
  return String(w) + 'x' + String(h);
}

/**
 * 构建符合鸿蒙 PhotoCreationConfig.title 规范的截图文件名（不含扩展名）：
 * - 剔除非法路径字符、Emoji/代理对、连续点与常见后缀；
 * - 附带播放时间戳或短标识，避免连续连拍重名覆盖。
 */
export function buildVideoScreenshotTitle(
  rawTitle: string,
  mediaId: string,
  positionMs: number = 0,
  nowMs: number = 0
): string {
  const cleanPiece = (input: string): string => {
    let s: string = input.replace(/[\uD800-\uDFFF]/g, '');
    s = s.replace(/[\u2600-\u27BF]/g, '');
    s = s.replace(/[\x00-\x1F\x7F]/g, ' ');
    s = s.replace(/[\\/:*?"'`<>|{}\[\]]/g, '_');
    while (s.indexOf('..') >= 0) {
      s = s.replace(/\.\./g, '_');
    }
    s = s.replace(/\s+/g, ' ').trim();
    s = s.replace(/\.(jpg|jpeg|png|webp|gif|bmp|heic)$/i, '');
    s = s.replace(/^[._\s]+|[._\s]+$/g, '');
    return s;
  };

  let base: string = cleanPiece(rawTitle);
  if (base.length > FRAME_TITLE_MAX_CHARS) {
    base = base.slice(0, FRAME_TITLE_MAX_CHARS).replace(/[._\s]+$/g, '');
  }
  const cleanId: string = cleanPiece(mediaId).replace(/[^A-Za-z0-9_-]/g, '').slice(0, 20);

  const parts: string[] = ['BalaBala'];
  if (base !== '') {
    parts.push(base);
  } else if (cleanId !== '') {
    parts.push(cleanId);
  }
  if (Number.isFinite(positionMs) && positionMs > 0) {
    const totalSec: number = Math.floor(positionMs / 1000);
    const mm: number = Math.floor(totalSec / 60);
    const ss: number = totalSec % 60;
    parts.push(String(mm) + 'm' + (ss < 10 ? ('0' + String(ss)) : String(ss)) + 's');
  }
  if (Number.isFinite(nowMs) && nowMs > 0) {
    const suffix: string = String(Math.floor(nowMs) % 100000);
    parts.push(suffix);
  }
  let combined: string = parts.join('_');
  while (combined.indexOf('..') >= 0) {
    combined = combined.replace(/\.\./g, '_');
  }
  combined = combined.replace(/^[._\s]+|[._\s]+$/g, '');
  return combined !== '' ? combined : 'BalaBala_Frame';
}
