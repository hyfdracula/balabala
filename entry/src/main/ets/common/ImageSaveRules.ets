/**
 * 远程图片批量原图保存纯逻辑规则（零 @kit.* 运行时依赖，供 Node 回归单测与 ImageSaveHelper / Index 共用）：
 * - 严格按 B 站图床原图语义归一化与去重，保留多图动态原始顺序；
 * - 统一管理鸿蒙 SaveButton 1 分钟临时授权窗口、长按防重触发窗口、showAssetsCreationDialog 100 张/批分块上限、
 *   以及进度/结果文案，确保单张与批量保存行为可预测且无重复落盘。
 */

/** showAssetsCreationDialog 单次系统弹窗最多支持 100 张媒体资源 */
export const IMAGE_BATCH_MAX_PER_DIALOG: number = 100;

/** DocumentViewPicker.save 单次多文件保存分块上限（避开单次 IPC 数组过大） */
export const IMAGE_PICKER_BATCH_MAX: number = 50;

/**
 * 图片默认保存位置模式（新旧体验并存，默认保持 system gallery 不变）：
 * - gallery：系统相册（默认，沿用 SaveButton 安全控件免弹窗写入系统图库）；
 * - ask_folder：每次选择位置（调用系统 DocumentViewPicker 自选任意目录与文件名，记住上次目录）；
 * - download_dir：下载目录直存（使用鸿蒙零权限 DocumentPickerMode.DOWNLOAD 持久化目录 Download/<包名>/）。
 */
export type ImageSaveLocationMode = 'gallery' | 'ask_folder' | 'download_dir';

export const IMAGE_SAVE_LOCATION_GALLERY: ImageSaveLocationMode = 'gallery';
export const IMAGE_SAVE_LOCATION_ASK_FOLDER: ImageSaveLocationMode = 'ask_folder';
export const IMAGE_SAVE_LOCATION_DOWNLOAD_DIR: ImageSaveLocationMode = 'download_dir';

/** 归一化图片保存位置枚举，非法/空值一律回退默认系统相册 */
export function normalizeImageSaveLocationMode(raw: string | undefined | null): ImageSaveLocationMode {
  if (raw === IMAGE_SAVE_LOCATION_ASK_FOLDER || raw === IMAGE_SAVE_LOCATION_DOWNLOAD_DIR) {
    return raw;
  }
  return IMAGE_SAVE_LOCATION_GALLERY;
}

/** 设置页与搜索列表展示的简短状态标签 */
export function imageSaveLocationShortLabel(mode: ImageSaveLocationMode): string {
  if (mode === IMAGE_SAVE_LOCATION_ASK_FOLDER) {
    return '每次选择位置';
  }
  if (mode === IMAGE_SAVE_LOCATION_DOWNLOAD_DIR) {
    return '下载目录';
  }
  return '系统相册';
}

/** 设置页与搜索列表副标题说明（显式告知用户文件管理器目录与图库隔离特性） */
export function imageSaveLocationSubtitle(mode: ImageSaveLocationMode): string {
  if (mode === IMAGE_SAVE_LOCATION_ASK_FOLDER) {
    return '每次保存图片与无弹幕截图调用系统文件选择器自选文件夹（文件目录不显示在系统图库）';
  }
  if (mode === IMAGE_SAVE_LOCATION_DOWNLOAD_DIR) {
    return '免重复选目录直存文件管理「下载」应用专属文件夹（文件目录不显示在系统图库）';
  }
  return '默认保存至系统相册（长按大图也可随时点「另存位置」自选文件夹）';
}

/** 切换图片保存位置后的明确轻提示 */
export function imageSaveLocationToastFeedback(mode: ImageSaveLocationMode): string {
  if (mode === IMAGE_SAVE_LOCATION_ASK_FOLDER) {
    return '已设为保存图片时每次自选文件夹';
  }
  if (mode === IMAGE_SAVE_LOCATION_DOWNLOAD_DIR) {
    return '已设为默认保存图片至下载目录（文件管理 → 下载）';
  }
  return '已设为默认保存图片至系统相册';
}

/** 全屏大图右下角主保存按钮文案（严格控制在 4 个汉字内，兼容窄屏与横屏避让预算） */
export function bigImagePrimarySaveBtnLabel(mode: ImageSaveLocationMode): string {
  if (mode === IMAGE_SAVE_LOCATION_ASK_FOLDER) {
    return '选择位置';
  }
  if (mode === IMAGE_SAVE_LOCATION_DOWNLOAD_DIR) {
    return '存至下载';
  }
  return '保存图片';
}

/** 规范化图片扩展名，确保后缀合法且无点号 */
export function normalizeImageFileExt(rawExt: string | undefined | null): string {
  if (rawExt === undefined || rawExt === null) {
    return 'jpg';
  }
  let clean: string = rawExt.trim().toLowerCase();
  while (clean.startsWith('.')) {
    clean = clean.substring(1);
  }
  if (clean === 'jpeg') {
    return 'jpg';
  }
  if (clean === 'jpg' || clean === 'png' || clean === 'gif' ||
    clean === 'webp' || clean === 'bmp' || clean === 'heic') {
    return clean;
  }
  return 'jpg';
}

/** 清理文件名主体中的非法路径字符并限制最大长度 */
export function sanitizeImageFileNameBase(
  raw: string | undefined | null,
  fallback: string = 'BalaBala'
): string {
  const safeFallback: string = fallback.trim() !== '' ? fallback.trim() : 'BalaBala';
  if (raw === undefined || raw === null) {
    return safeFallback;
  }
  const cleaned: string = raw
    .replace(/[\\/:*?"<>|\r\n\t]/g, '_')
    .replace(/\s+/g, ' ')
    .trim()
    .replace(/^\.+|\.+$/g, '')
    .trim();
  if (cleaned === '') {
    return safeFallback;
  }
  return cleaned.length > 64 ? cleaned.substring(0, 64).trim() : cleaned;
}

function pad2Num(n: number): string {
  const v: number = Math.max(0, Math.floor(n));
  return v < 10 ? ('0' + String(v)) : String(v);
}

/**
 * 生成安全、人类可读且批量不冲突的图片保存文件名：
 * - 单张：`BalaBala_20261227_201500.jpg`
 * - 多张：`BalaBala_20261227_201500_01.jpg`、`..._02.png`
 */
export function buildImageSaveFileName(
  rawExt: string,
  nowMs: number,
  batchIndex?: number,
  batchTotal?: number,
  basePrefix: string = 'BalaBala'
): string {
  const ext: string = normalizeImageFileExt(rawExt);
  const safeTs: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : 1700000000000;
  const d: Date = new Date(safeTs);
  const stamp: string = String(d.getFullYear()) +
    pad2Num(d.getMonth() + 1) +
    pad2Num(d.getDate()) + '_' +
    pad2Num(d.getHours()) +
    pad2Num(d.getMinutes()) +
    pad2Num(d.getSeconds());
  const prefix: string = sanitizeImageFileNameBase(basePrefix, 'BalaBala');
  const total: number = batchTotal !== undefined && Number.isFinite(batchTotal) ? Math.floor(batchTotal) : 1;
  if (total > 1 && batchIndex !== undefined && Number.isFinite(batchIndex) && batchIndex >= 0) {
    const seq: string = pad2Num(Math.floor(batchIndex) + 1);
    return prefix + '_' + stamp + '_' + seq + '.' + ext;
  }
  return prefix + '_' + stamp + '.' + ext;
}

/** 为单张图片构造 DocumentSaveOptions.fileSuffixChoices 描述项 */
export function buildImageSuffixChoices(rawExt: string): string[] {
  const ext: string = normalizeImageFileExt(rawExt);
  if (ext === 'png') {
    return ['PNG 图片|.png'];
  }
  if (ext === 'gif') {
    return ['GIF 动图|.gif'];
  }
  if (ext === 'webp') {
    return ['WebP 图片|.webp'];
  }
  if (ext === 'bmp') {
    return ['BMP 图片|.bmp'];
  }
  if (ext === 'heic') {
    return ['HEIC 图片|.heic'];
  }
  return ['JPG 图片|.jpg'];
}

/**
 * 从 DocumentViewPicker 返回的文件 URI 中提取父目录 URI，用于下次打开选择器时记住目录（defaultFilePathUri）：
 * - 仅接受 `file://docs/` 文档域 URI 且至少位于 `currentUser` 下级目录，防止误存根路径或非法串。
 */
export function extractParentDirUri(rawUri: string | undefined | null): string {
  if (rawUri === undefined || rawUri === null) {
    return '';
  }
  let clean: string = rawUri.trim();
  if (clean === '') {
    return '';
  }
  const qIdx: number = clean.indexOf('?');
  if (qIdx >= 0) {
    clean = clean.substring(0, qIdx);
  }
  const hIdx: number = clean.indexOf('#');
  if (hIdx >= 0) {
    clean = clean.substring(0, hIdx);
  }
  if (!clean.startsWith('file://docs/')) {
    return '';
  }
  while (clean.endsWith('/')) {
    clean = clean.substring(0, clean.length - 1);
  }
  const lastSlash: number = clean.lastIndexOf('/');
  if (lastSlash <= 'file://docs/'.length) {
    return '';
  }
  const parent: string = clean.substring(0, lastSlash);
  const relPath: string = parent.substring('file://docs/'.length);
  const segs: string[] = relPath.split('/').filter((s: string) => s.length > 0);
  if (segs.length < 3) {
    return '';
  }
  return parent;
}

/** 安全拼接目录 URI 与子文件名（避免双斜杠） */
export function joinDirUri(dirUri: string | undefined | null, childName: string): string {
  if (dirUri === undefined || dirUri === null) {
    return '';
  }
  let base: string = dirUri.trim();
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  let child: string = childName.trim();
  while (child.startsWith('/')) {
    child = child.substring(1);
  }
  if (base === '' || child === '') {
    return '';
  }
  return base + '/' + child;
}

/** 从文件或目录 URI 中提取人类可读文件夹名用于保存成功轻提示 */
export function extractReadableFolderName(rawUri: string | undefined | null, isFileUri: boolean = true): string {
  const dirUri: string = isFileUri
    ? extractParentDirUri(rawUri)
    : (rawUri !== undefined && rawUri !== null ? rawUri.trim().replace(/\/+$/, '') : '');
  if (dirUri === '') {
    return '';
  }
  const lastSlash: number = dirUri.lastIndexOf('/');
  const rawTail: string = lastSlash >= 0 ? dirUri.substring(lastSlash + 1) : dirUri;
  if (rawTail === '' || rawTail === 'currentUser') {
    return '';
  }
  let decoded: string = rawTail;
  try {
    decoded = decodeURIComponent(rawTail);
  } catch (_e) {
    decoded = rawTail;
  }
  const trimmed: string = decoded.trim();
  if (trimmed === '' || trimmed === 'currentUser') {
    return '';
  }
  if (trimmed === 'Download') {
    return '下载';
  }
  if (trimmed === 'Documents') {
    return '文档';
  }
  if (trimmed === 'Pictures') {
    return '图片';
  }
  return trimmed.length > 24 ? (trimmed.substring(0, 23) + '...') : trimmed;
}

/** 识别 DocumentViewPicker 用户主动取消异常文案 */
export function isImagePickerCancelError(errMsg: string | undefined | null): boolean {
  if (errMsg === undefined || errMsg === null) {
    return false;
  }
  return errMsg.toLowerCase().indexOf('cancel') >= 0;
}

/** 生成单张图片保存至非相册目标目录的成功轻提示 */
export function buildSingleImageSaveSuccessMessage(targetLabel: string, folderName: string = ''): string {
  const cleanTarget: string = targetLabel.trim() !== '' ? targetLabel.trim() : '所选文件夹';
  const cleanFolder: string = folderName.trim();
  if (cleanFolder !== '' && cleanTarget === '所选文件夹') {
    return '已保存至「' + cleanFolder + '」文件夹';
  }
  return '已保存至' + cleanTarget;
}

/** 批量拉取原图并发度（兼顾 9 图速度与内存峰值控制） */
export const IMAGE_BATCH_DOWNLOAD_CONCURRENCY: number = 3;

/** 鸿蒙 API 20+ SaveButton 临时授权有效期 60s，保守按 50s 判定窗口防止边界竞态 */
export const IMAGE_SAVE_AUTH_WINDOW_MS: number = 50000;

/** 长按「保存图片」按钮直接保存全部原图的触发时长 */
export const IMAGE_SAVE_LONG_PRESS_DURATION_MS: number = 420;

/** 长按大图画布唤起保存菜单的触发时长 */
export const IMAGE_CANVAS_LONG_PRESS_DURATION_MS: number = 460;

/** 长按保存按钮触发后抑制紧随抬手 click 事件的时间窗口 */
export const IMAGE_SAVE_LONG_PRESS_SUPPRESS_CLICK_MS: number = 1200;

/**
 * 计算用于多图去重的规范原图键：
 * - 统一将 // 与 http:// 规范化为 https://；
 * - 对 B 站 BFS 图床链接剥离末尾 @720w.webp 等缩略参数，避免同一张图因不同裁剪后缀被重复保存。
 */
export function canonicalImageOrigKey(rawUrl: string): string {
  if (rawUrl === undefined || rawUrl === null) {
    return '';
  }
  let u: string = rawUrl.trim();
  if (u === '') {
    return '';
  }
  if (u.startsWith('//')) {
    u = 'https:' + u;
  } else if (u.startsWith('http://')) {
    u = 'https://' + u.substring(7);
  }
  if (u.indexOf('hdslb.com') >= 0 || u.indexOf('biliimg.com') >= 0) {
    const atIdx: number = u.lastIndexOf('@');
    const slashIdx: number = u.lastIndexOf('/');
    if (atIdx > slashIdx) {
      return u.substring(0, atIdx);
    }
  }
  return u;
}

/** 过滤空链并按原图规范键稳定去重，保留多图动态原始顺序 */
export function normalizeBatchImageUrls(rawUrls: string[]): string[] {
  const out: string[] = [];
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < rawUrls.length; i++) {
    const raw: string = rawUrls[i];
    if (raw === undefined || raw === null) {
      continue;
    }
    const trimmed: string = raw.trim();
    if (trimmed === '') {
      continue;
    }
    const key: string = canonicalImageOrigKey(trimmed);
    if (key === '' || seen.has(key)) {
      continue;
    }
    seen.add(key);
    out.push(trimmed);
  }
  return out;
}

/** 是否满足「保存全部原图」多图条件（去重后至少 2 张有效图片） */
export function canBatchSaveImages(rawUrls: string[]): boolean {
  return normalizeBatchImageUrls(rawUrls).length > 1;
}

/** 判断 SaveButton 临时授权窗口是否仍在有效期内 */
export function isImageSaveAuthWindowValid(grantedAtMs: number, nowMs: number): boolean {
  if (!Number.isFinite(grantedAtMs) || !Number.isFinite(nowMs) || grantedAtMs <= 0) {
    return false;
  }
  const elapsed: number = nowMs - grantedAtMs;
  return elapsed >= 0 && elapsed <= IMAGE_SAVE_AUTH_WINDOW_MS;
}

/** 判断是否应忽略 SaveButton 点击回调（正在保存中，或刚刚触发了长按批量保存） */
export function shouldSuppressSaveButtonClick(
  lastLongPressAtMs: number,
  nowMs: number,
  savingNow: boolean
): boolean {
  if (savingNow) {
    return true;
  }
  if (!Number.isFinite(lastLongPressAtMs) || !Number.isFinite(nowMs) || lastLongPressAtMs <= 0) {
    return false;
  }
  const elapsed: number = nowMs - lastLongPressAtMs;
  return elapsed >= 0 && elapsed < IMAGE_SAVE_LONG_PRESS_SUPPRESS_CLICK_MS;
}

/** 判断是否为媒体库权限不足/临时授权失效错误码（201 / 13900012） */
export function isImageSavePermissionDeniedCode(code: number): boolean {
  return code === 201 || code === 13900012;
}

/** 校验媒体库返回的目标 URI 是否有效（排除空串及 -3006/-2004 等负值错误码） */
export function isValidPhotoAssetUri(uri: string): boolean {
  const trimmed: string = uri.trim();
  if (trimmed === '' || trimmed.startsWith('-')) {
    return false;
  }
  return trimmed.startsWith('file://') || trimmed.startsWith('datashare://');
}

/** 按单次弹窗上限切分批量图片条目 */
export function chunkImageBatch<T>(
  items: T[],
  chunkSize: number = IMAGE_BATCH_MAX_PER_DIALOG
): T[][] {
  const safeSize: number = Number.isFinite(chunkSize) && chunkSize >= 1
    ? Math.floor(chunkSize)
    : IMAGE_BATCH_MAX_PER_DIALOG;
  const out: T[][] = [];
  for (let i = 0; i < items.length; i += safeSize) {
    out.push(items.slice(i, i + safeSize));
  }
  return out;
}

/** 生成批量保存过程中的顶部/底部进度提示文案 */
export function formatBatchImageProgressText(
  phase: 'download' | 'save',
  completed: number,
  total: number
): string {
  const safeTotal: number = Math.max(1, Math.floor(total));
  const safeDone: number = Math.max(0, Math.min(safeTotal, Math.floor(completed)));
  if (phase === 'download') {
    return '正在下载原图 ' + String(safeDone) + '/' + String(safeTotal) + '...';
  }
  if (safeDone <= 0) {
    return '正在保存全部 ' + String(safeTotal) + ' 张原图...';
  }
  return '正在保存原图 ' + String(safeDone) + '/' + String(safeTotal) + '...';
}

/** 生成批量保存结束后的结果提示文案（默认面向系统相册，兼容原有单测契约） */
export function buildBatchImageSaveSummary(
  savedCount: number,
  failedCount: number,
  totalCount: number,
  canceled: boolean
): string {
  return buildBatchImageSaveSummaryForTarget(savedCount, failedCount, totalCount, canceled, '系统相册');
}

/** 生成面向指定目标位置（系统相册 / 所选文件夹 / 下载目录）的批量保存结果提示文案 */
export function buildBatchImageSaveSummaryForTarget(
  savedCount: number,
  failedCount: number,
  totalCount: number,
  canceled: boolean,
  targetLabel: string
): string {
  const safeTarget: string = targetLabel.trim() !== '' ? targetLabel.trim() : '系统相册';
  const safeSaved: number = Math.max(0, Math.floor(savedCount));
  const safeFailed: number = Math.max(0, Math.floor(failedCount));
  const safeTotal: number = Math.max(safeSaved + safeFailed, Math.floor(totalCount));
  if (safeSaved > 0 && safeFailed <= 0) {
    if (safeSaved === 1 && safeTotal <= 1) {
      return '已保存至' + safeTarget;
    }
    if (safeSaved >= safeTotal && safeTotal > 1) {
      return '已保存全部 ' + String(safeSaved) + ' 张原图至' + safeTarget;
    }
    return '已保存 ' + String(safeSaved) + ' 张原图至' + safeTarget;
  }
  if (safeSaved > 0 && safeFailed > 0) {
    return '已保存 ' + String(safeSaved) + ' 张原图，' + String(safeFailed) + ' 张保存失败';
  }
  if (canceled) {
    return '已取消保存';
  }
  return '保存原图失败，请检查网络后重试';
}

/** 大图画布长按手势防误触仲裁（缩放/拖动/滑动期间及其冷却期内禁止触发） */
export function canTriggerBigImageCanvasLongPress(
  disabled: boolean,
  isPinching: boolean,
  isPanning: boolean,
  touchMovedTooFar: boolean,
  panOrPinchInTouch: boolean,
  nowMs: number,
  lastPinchEndAt: number,
  lastPanEndAt: number
): boolean {
  if (disabled || isPinching || isPanning || touchMovedTooFar || panOrPinchInTouch) {
    return false;
  }
  if (lastPinchEndAt > 0 && (nowMs - lastPinchEndAt) >= 0 && (nowMs - lastPinchEndAt) < 420) {
    return false;
  }
  if (lastPanEndAt > 0 && (nowMs - lastPanEndAt) >= 0 && (nowMs - lastPanEndAt) < 420) {
    return false;
  }
  return true;
}
