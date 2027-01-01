import {
  canonicalImageOrigKey,
  normalizeBatchImageUrls
} from './ImageSaveRules';

/**
 * 远程图片系统分享纯逻辑规则模块（零 @kit.* 运行时依赖，供 ImageShareHelper / Index 与 Node 回归单测共用）：
 * - 统一管理持久化分享缓存目录、批量分享上限、格式兼容转码策略与 图片后缀映射；
 * - 复用 B 站原图规范键稳定去重与顺序保持，避免重复下载并保证微信/QQ/华为分享等三方目标应用稳定识别。
 */

/** 持久化分享图片沙箱子目录（优先落盘 filesDir，防分享面板弹出后目标应用异步读取报 ENOENT） */
export const IMAGE_SHARE_CACHE_SUBDIR: string = 'share_images';

/** 持久化分享目录保留最近图片上限（LRU 淘汰旧文件，始终保护当次批次不被误删） */
export const IMAGE_SHARE_CACHE_MAX_FILES: number = 30;

/** 单次批量系统分享最大图片数（兼顾 9 图动态 / 20 图图文专栏与 ShareKit 200KB 描述上限） */
export const IMAGE_SHARE_MAX_BATCH_COUNT: number = 20;

/** 批量原图拉取并发上限（与相册批量保存一致，平衡速度与内存峰值） */
export const IMAGE_SHARE_DOWNLOAD_CONCURRENCY: number = 3;

/** 长按「分享」按钮直接分享全部原图的触发时长 */
export const IMAGE_SHARE_LONG_PRESS_DURATION_MS: number = 420;

/** 长按「分享」按钮触发后抑制紧随抬手 click 事件的时间窗口 */
export const IMAGE_SHARE_LONG_PRESS_SUPPRESS_CLICK_MS: number = 1200;

/** 本地 file:// 图片直读字节上限（32MB，防异常超大文件撑爆堆内存） */
export const IMAGE_SHARE_LOCAL_MAX_BYTES: number = 32 * 1024 * 1024;

/** 持久化目录缓存命中探测扩展名优先级（与直通兼容格式严格对齐） */
export const IMAGE_SHARE_CACHE_EXT_CANDIDATES: string[] = ['jpg', 'png', 'gif'];

export interface ShareImageFormatPlan {
  ext: string;
  needTranscodeToJpeg: boolean;
}

export interface ShareBatchUrlPlan {
  urls: string[];
  truncatedCount: number;
}

/**
 * 判断图片扩展名是否可直接交由 ShareKit 分享，或需转码为高兼容 JPEG：
 * - jpg / png / gif 三大通用格式原样直通（保留 PNG 透明通道与 GIF 动图动画）；
 * - webp / avif / heic / bmp 等三方社交应用兼容度参差格式统一转为高质量 JPG，确保微信/QQ 等稳定出现并正常预览。
 */
export function resolveShareImageFormatPlan(detectedExt: string): ShareImageFormatPlan {
  const clean: string = detectedExt.trim().toLowerCase().replace(/^\.+/, '');
  if (clean === 'jpg' || clean === 'jpeg') {
    return { ext: 'jpg', needTranscodeToJpeg: false };
  }
  if (clean === 'png') {
    return { ext: 'png', needTranscodeToJpeg: false };
  }
  if (clean === 'gif') {
    return { ext: 'gif', needTranscodeToJpeg: false };
  }
  return { ext: 'jpg', needTranscodeToJpeg: true };
}

/** 将内部图片扩展名映射为 标题和文件名共用的标准带点后缀 */
export function resolveShareImageDotExt(ext: string): string {
  const clean: string = ext.trim().toLowerCase().replace(/^\.+/, '');
  if (clean === 'jpg' || clean === 'jpeg') {
    return '.jpg';
  }
  if (clean === 'png') {
    return '.png';
  }
  if (clean === 'gif') {
    return '.gif';
  }
  if (clean === 'webp') {
    return '.webp';
  }
  if (clean === 'bmp') {
    return '.bmp';
  }
  if (clean === 'heic' || clean === 'heif') {
    return '.heic';
  }
  return '';
}

/** 判断图片源是否为本地沙箱文件 URI 或绝对路径 */
export function isLocalImageSourceUrl(rawUrl: string): boolean {
  if (rawUrl === undefined || rawUrl === null) {
    return false;
  }
  const trimmed: string = rawUrl.trim();
  if (trimmed === '') {
    return false;
  }
  return trimmed.startsWith('file://') || (trimmed.startsWith('/') && !trimmed.startsWith('//'));
}

/** 归一化、按原图键去重并按批量上限截断待分享多图列表，保留原始顺序 */
export function normalizeShareBatchImageUrls(
  rawUrls: string[],
  maxCount: number = IMAGE_SHARE_MAX_BATCH_COUNT
): ShareBatchUrlPlan {
  const deduped: string[] = normalizeBatchImageUrls(rawUrls);
  const safeMax: number = Number.isFinite(maxCount) && maxCount >= 1
    ? Math.floor(maxCount)
    : IMAGE_SHARE_MAX_BATCH_COUNT;
  if (deduped.length <= safeMax) {
    return {
      urls: deduped,
      truncatedCount: 0
    };
  }
  return {
    urls: deduped.slice(0, safeMax),
    truncatedCount: deduped.length - safeMax
  };
}

/** 是否满足多图批量分享条件（去重后至少 2 张有效图片） */
export function canBatchShareImages(rawUrls: string[]): boolean {
  return normalizeShareBatchImageUrls(rawUrls).urls.length > 1;
}

function fnv1aHex32(input: string, seed: number): string {
  let h: number = seed >>> 0;
  for (let i = 0; i < input.length; i++) {
    h ^= input.charCodeAt(i);
    h = Math.imul(h, 0x01000193);
  }
  return (h >>> 0).toString(16).padStart(8, '0');
}

/** 生成纯 ASCII 确定性缓存文件主干名（双通道 64 位 FNV-1a，零特殊字符且支持重复分享秒级复用） */
export function buildShareImageCacheStem(rawUrl: string): string {
  const canonical: string = canonicalImageOrigKey(rawUrl);
  const seedKey: string = canonical !== '' ? canonical : 'empty';
  let rev: string = '';
  for (let i = seedKey.length - 1; i >= 0; i--) {
    rev += seedKey.charAt(i);
  }
  const hi: string = fnv1aHex32(seedKey, 0x811c9dc5);
  const lo: string = fnv1aHex32(rev + '#' + String(seedKey.length), 0x050c5d1f);
  return 'bili_img_' + hi + lo;
}

/** 构造安全 ASCII 分享缓存文件名 */
export function buildShareImageFilename(rawUrl: string, ext: string): string {
  const suffix: string = resolveShareImageDotExt(ext);
  return suffix === '' ? '' : buildShareImageCacheStem(rawUrl) + suffix;
}

/** 部分接收端将分享标题直接用作文件名，海报与原图使用相同的后缀规则。 */
export function buildShareImageTitle(name: string, ext: string): string {
  const suffix: string = resolveShareImageDotExt(ext);
  const stem: string = name.trim().replace(/[\\/:*?"<>|\x00-\x1f]/g, '_');
  return suffix === '' ? '' : (stem === '' ? '哔哩哔哩图片' : stem) + suffix;
}

export function buildShareImageRecordTitle(index: number, total: number, ext: string): string {
  const safeTotal: number = Number.isFinite(total) && total > 1 ? Math.floor(total) : 1;
  if (safeTotal <= 1) {
    return buildShareImageTitle('哔哩哔哩图片', ext);
  }
  const safeIdx: number = Number.isFinite(index)
    ? Math.max(0, Math.min(safeTotal - 1, Math.floor(index)))
    : 0;
  return buildShareImageTitle('哔哩哔哩图片_' + String(safeIdx + 1) + '_' + String(safeTotal), ext);
}

/** 生成图片分享准备阶段的悬浮状态提示文案 */
export function formatShareImageProgressText(
  phase: 'download' | 'open',
  completed: number,
  total: number
): string {
  if (phase === 'open') {
    return '正在拉起系统分享...';
  }
  const safeTotal: number = Math.max(1, Math.floor(total));
  if (safeTotal <= 1) {
    return '正在准备分享原图...';
  }
  const safeDone: number = Math.max(0, Math.min(safeTotal, Math.floor(completed)));
  return '正在准备分享原图 ' + String(safeDone) + '/' + String(safeTotal) + '...';
}

/** 生成图片分享结束后的提示文案（全部成功且未截断时返回空串，避免遮挡系统分享面板） */
export function buildShareImageResultMessage(
  sharedCount: number,
  failedCount: number,
  totalCount: number,
  panelFailed: boolean,
  truncatedCount: number = 0
): string {
  const safeShared: number = Math.max(0, Math.floor(sharedCount));
  const safeFailed: number = Math.max(0, Math.floor(failedCount));
  const safeTruncated: number = Math.max(0, Math.floor(truncatedCount));
  if (panelFailed) {
    return '拉起系统分享失败，请稍后重试';
  }
  if (safeShared <= 0) {
    return totalCount > 1 ? '图片下载失败，请检查网络后重试' : '图片下载失败，请检查网络后重试';
  }
  if (safeFailed > 0 && safeTruncated > 0) {
    return '已分享 ' + String(safeShared) + ' 张原图，' + String(safeFailed) +
      ' 张加载失败（单次最多 ' + String(IMAGE_SHARE_MAX_BATCH_COUNT) + ' 张）';
  }
  if (safeFailed > 0) {
    return '已分享 ' + String(safeShared) + ' 张原图，' + String(safeFailed) + ' 张加载失败';
  }
  if (safeTruncated > 0) {
    return '单次最多分享 ' + String(IMAGE_SHARE_MAX_BATCH_COUNT) + ' 张，已选取前 ' + String(safeShared) + ' 张原图';
  }
  return '';
}

/** 判断是否应忽略「分享」按钮点击回调（正在执行中，或刚刚触发了长按分享全部原图） */
export function shouldSuppressShareButtonClick(
  lastLongPressAtMs: number,
  nowMs: number,
  busyNow: boolean
): boolean {
  if (busyNow) {
    return true;
  }
  if (!Number.isFinite(lastLongPressAtMs) || !Number.isFinite(nowMs) || lastLongPressAtMs <= 0) {
    return false;
  }
  const elapsed: number = nowMs - lastLongPressAtMs;
  return elapsed >= 0 && elapsed < IMAGE_SHARE_LONG_PRESS_SUPPRESS_CLICK_MS;
}

/** 判定当前大图浏览器是否允许启动分享任务（防止与关闭动画、保存任务或并发分享互斥冲突） */
export function canTriggerBigImageShare(
  closing: boolean,
  saving: boolean,
  sharing: boolean
): boolean {
  return !closing && !saving && !sharing;
}
