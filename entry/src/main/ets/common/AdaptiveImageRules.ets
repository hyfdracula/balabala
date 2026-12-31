/**
 * 全站图片缩略图自适应比例纯逻辑规则（零 HarmonyOS SDK 导入，支持 Node 秒级单测）：
 * - 统一记录/查询图片自然宽高比（动态九宫格、评论区配图、专栏评论、UP 空间动态共用一份有界 LRU 缓存）；
 * - 提供按真实宽高比在限定盒内等比收敛的缩略图尺寸计算，杜绝固定 1:1 盒体 + 固定 sourceSize 导致的压缩变形；
 * - 提供多图瀑布流列分配，按原图比例计算每张卡片高度（ImageFit.Cover 仅在盒体与原图比例一致时裁切，不会拉伸）。
 */

export interface AdaptiveThumbBox {
  width: number;
  height: number;
  ratio: number;
}

export const ADAPTIVE_IMAGE_RATIO_MIN: number = 0.2;
export const ADAPTIVE_IMAGE_RATIO_MAX: number = 5.0;
export const ADAPTIVE_IMAGE_RATIO_CACHE_MAX: number = 512;

const ADAPTIVE_RATIO_CACHE: Map<string, number> = new Map<string, number>();

/** 规范化原图宽高比：非法尺寸返回 0，极端宽高比收敛到 [0.2, 5.0]。 */
export function normalizeAdaptiveImageRatio(rawWidth: number, rawHeight: number): number {
  if (!Number.isFinite(rawWidth) || !Number.isFinite(rawHeight) || rawWidth <= 0 || rawHeight <= 0) {
    return 0;
  }
  const ratio: number = rawWidth / rawHeight;
  if (!Number.isFinite(ratio) || ratio <= 0) {
    return 0;
  }
  return Math.max(ADAPTIVE_IMAGE_RATIO_MIN, Math.min(ADAPTIVE_IMAGE_RATIO_MAX, ratio));
}

/** 记录图片链接对应的自然宽高比（有界 LRU，防内存增长）。 */
export function rememberAdaptiveImageRatio(url: string, rawWidth: number, rawHeight: number): number {
  const cleanUrl: string = url.trim();
  if (cleanUrl === '') {
    return 0;
  }
  const ratio: number = normalizeAdaptiveImageRatio(rawWidth, rawHeight);
  if (ratio <= 0) {
    return 0;
  }
  if (ADAPTIVE_RATIO_CACHE.has(cleanUrl)) {
    ADAPTIVE_RATIO_CACHE.delete(cleanUrl);
  } else if (ADAPTIVE_RATIO_CACHE.size >= ADAPTIVE_IMAGE_RATIO_CACHE_MAX) {
    const oldest: IteratorResult<string> = ADAPTIVE_RATIO_CACHE.keys().next();
    if (!oldest.done && oldest.value !== undefined) {
      ADAPTIVE_RATIO_CACHE.delete(oldest.value);
    }
  }
  ADAPTIVE_RATIO_CACHE.set(cleanUrl, ratio);
  return ratio;
}

/** 查询图片自然宽高比，未命中返回 0。 */
export function lookupAdaptiveImageRatio(url: string): number {
  const cleanUrl: string = url.trim();
  if (cleanUrl === '') {
    return 0;
  }
  const hit: number | undefined = ADAPTIVE_RATIO_CACHE.get(cleanUrl);
  return (hit !== undefined && Number.isFinite(hit) && hit > 0) ? hit : 0;
}

/** 按原图宽高比在指定最大宽高盒内计算完整显示所需尺寸（不裁剪、不拉伸）。 */
export function resolveAdaptiveThumbBox(
  ratio: number,
  maxWidthVp: number,
  maxHeightVp: number,
  fallbackRatio: number = 1
): AdaptiveThumbBox {
  const safeMaxW: number = Number.isFinite(maxWidthVp) && maxWidthVp > 0 ? maxWidthVp : 120;
  const safeMaxH: number = Number.isFinite(maxHeightVp) && maxHeightVp > 0 ? maxHeightVp : 80;
  let safeRatio: number = Number.isFinite(ratio) && ratio > 0 ? ratio : fallbackRatio;
  if (!Number.isFinite(safeRatio) || safeRatio <= 0) {
    safeRatio = 1;
  }
  safeRatio = Math.max(ADAPTIVE_IMAGE_RATIO_MIN, Math.min(ADAPTIVE_IMAGE_RATIO_MAX, safeRatio));
  const boxRatio: number = safeMaxW / safeMaxH;
  let width: number;
  let height: number;
  if (safeRatio >= boxRatio) {
    width = safeMaxW;
    height = safeMaxW / safeRatio;
  } else {
    height = safeMaxH;
    width = safeMaxH * safeRatio;
  }
  width = Math.max(8, Math.round(width * 10) / 10);
  height = Math.max(8, Math.round(height * 10) / 10);
  return { width: width, height: height, ratio: safeRatio };
}

/**
 * 将图片按原图比例分配到若干瀑布流列（按列轮转，保证任意数量图片都不产生 1:1 强行裁切）：
 * - `maxShown > 0` 时只展示前 `maxShown` 张（其余由 +N 角标提示）；
 * - 有效列数不超过实际展示张数，避免单图/两图时出现空洞列；
 * - 返回每个列内图片的原始连续索引，调用方可直接按扁平索引绑定 Hero 节点与点击事件。
 */
export function buildMasonryColumnIndices(count: number, columns: number, maxShown: number = 0): number[][] {
  const safeCount: number = Number.isFinite(count) && count > 0 ? Math.floor(count) : 0;
  if (safeCount <= 0) {
    return [];
  }
  const total: number = maxShown > 0 ? Math.min(safeCount, Math.floor(maxShown)) : safeCount;
  const desiredCols: number = Number.isFinite(columns) && columns > 0 ? Math.floor(columns) : 1;
  const effCols: number = Math.max(1, Math.min(desiredCols, total));
  const out: number[][] = [];
  for (let c = 0; c < effCols; c++) {
    const col: number[] = [];
    for (let i = c; i < total; i += effCols) {
      col.push(i);
    }
    out.push(col);
  }
  return out;
}

/** 仅测试使用：清空宽高比缓存。 */
export function clearAdaptiveImageRatioCacheForTests(): void {
  ADAPTIVE_RATIO_CACHE.clear();
}
