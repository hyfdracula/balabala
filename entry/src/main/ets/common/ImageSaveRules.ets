/**
 * 远程图片批量原图保存纯逻辑规则（零 @kit.* 运行时依赖，供 Node 回归单测与 ImageSaveHelper / Index 共用）：
 * - 严格按 B 站图床原图语义归一化与去重，保留多图动态原始顺序；
 * - 统一管理鸿蒙 SaveButton 1 分钟临时授权窗口、长按防重触发窗口、showAssetsCreationDialog 100 张/批分块上限、
 *   以及进度/结果文案，确保单张与批量保存行为可预测且无重复落盘。
 */

/** showAssetsCreationDialog 单次系统弹窗最多支持 100 张媒体资源 */
export const IMAGE_BATCH_MAX_PER_DIALOG: number = 100;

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

/** 生成批量保存结束后的结果提示文案 */
export function buildBatchImageSaveSummary(
  savedCount: number,
  failedCount: number,
  totalCount: number,
  canceled: boolean
): string {
  const safeSaved: number = Math.max(0, Math.floor(savedCount));
  const safeFailed: number = Math.max(0, Math.floor(failedCount));
  const safeTotal: number = Math.max(safeSaved + safeFailed, Math.floor(totalCount));
  if (safeSaved > 0 && safeFailed <= 0) {
    if (safeSaved === 1 && safeTotal <= 1) {
      return '已保存至系统相册';
    }
    if (safeSaved >= safeTotal && safeTotal > 1) {
      return '已保存全部 ' + String(safeSaved) + ' 张原图至系统相册';
    }
    return '已保存 ' + String(safeSaved) + ' 张原图至系统相册';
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
