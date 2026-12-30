/**
 * 动态详情页与动态卡片正文/单图布局稳定性纯逻辑策略（零 SDK 依赖，支持 Node 单测直跑）：
 * - 统一规范动态正文与标题尾部换行/空白行，消除 B 站 `/feed/all` 返回 `major.opus.summary.text` 尾随 `\n`
 *   而 `/detail` 不带尾随 `\n` 导致的进页后正文高度骤缩与下方图片/互动栏整体上跳（#814 / #773）；
 * - 缓存服务端动态图片原始宽高比并计算动态详情单图首帧占位高度，杜绝冷加载或跨接口回包时图片高度从 0 跳变，
 *   且在竖图触及最大高度上限时严格保持 100% 宽度不发生宽度收窄。
 */

export const DYNAMIC_IMAGE_RATIO_MIN: number = 0.2;
export const DYNAMIC_IMAGE_RATIO_MAX: number = 5.0;
export const DYNAMIC_IMAGE_RATIO_CACHE_MAX: number = 512;

const DYNAMIC_IMAGE_RATIO_CACHE: Map<string, number> = new Map<string, number>();

/**
 * 规范化动态正文与标题文本：
 * - 将 `\r\n` / `\r` 统一为 `\n`；
 * - 仅裁剪文本末尾多余的 ASCII 空格、制表符与换行符（保留段内空行、行首缩进及 `\u200b` 等富文本定位字符），
 *   使 `feed/all`、`feed/space`、`opus/feed/space` 与 `detail` 在首帧与回包合并后渲染完全一致的行数。
 */
export function normalizeDynamicBodyText(raw: string): string {
  if (raw === '') {
    return '';
  }
  const unified: string = raw.indexOf('\r') >= 0 ? raw.replace(/\r\n?/g, '\n') : raw;
  return unified.replace(/[ \t\n]+$/, '');
}

/**
 * 从 B 站动态接口原始图片元数据提取有效宽高比（`width / height`）：
 * - 非有限值或非正数返回 `0`（表示无尺寸元数据，交由组件回退自适应高度）；
 * - 极端异常长宽比裁剪至 `[0.2, 5.0]` 防止畸形布局。
 */
export function extractDynamicImageRatio(rawWidth: number, rawHeight: number): number {
  if (!Number.isFinite(rawWidth) || !Number.isFinite(rawHeight) || rawWidth <= 0 || rawHeight <= 0) {
    return 0;
  }
  const ratio: number = rawWidth / rawHeight;
  if (!Number.isFinite(ratio) || ratio <= 0) {
    return 0;
  }
  return Math.max(DYNAMIC_IMAGE_RATIO_MIN, Math.min(DYNAMIC_IMAGE_RATIO_MAX, ratio));
}

/** 记录已规范化图片链接对应的服务端自然宽高比（有界容量防内存增长） */
export function rememberDynamicImageRatio(url: string, rawWidth: number, rawHeight: number): number {
  const cleanUrl: string = url.trim();
  if (cleanUrl === '') {
    return 0;
  }
  const ratio: number = extractDynamicImageRatio(rawWidth, rawHeight);
  if (ratio <= 0) {
    return 0;
  }
  if (DYNAMIC_IMAGE_RATIO_CACHE.has(cleanUrl)) {
    DYNAMIC_IMAGE_RATIO_CACHE.delete(cleanUrl);
  } else if (DYNAMIC_IMAGE_RATIO_CACHE.size >= DYNAMIC_IMAGE_RATIO_CACHE_MAX) {
    const oldest = DYNAMIC_IMAGE_RATIO_CACHE.keys().next();
    if (!oldest.done && oldest.value !== undefined) {
      DYNAMIC_IMAGE_RATIO_CACHE.delete(oldest.value);
    }
  }
  DYNAMIC_IMAGE_RATIO_CACHE.set(cleanUrl, ratio);
  return ratio;
}

/** 查询已记录的动态图片自然宽高比，未命中返回 `0` */
export function lookupDynamicImageRatio(url: string): number {
  const cleanUrl: string = url.trim();
  if (cleanUrl === '') {
    return 0;
  }
  const hit: number | undefined = DYNAMIC_IMAGE_RATIO_CACHE.get(cleanUrl);
  return (hit !== undefined && Number.isFinite(hit) && hit > 0) ? hit : 0;
}

export function clearDynamicImageRatioCacheForTests(): void {
  DYNAMIC_IMAGE_RATIO_CACHE.clear();
}

/**
 * 计算动态详情页正文区（或转发原动态卡片内部）的可用图片内容宽度（vp），
 * 与 `DynamicDetailPage` 的 `ListItem` 限宽、`pagePad`、卡片内边距与转发框内边距严格对齐。
 */
export function computeDynamicDetailBodyContentWidthVp(
  winWidthVp: number,
  pagePadVp: number,
  readingMaxWidthVp: number,
  showCardChrome: boolean,
  inRepost: boolean
): number {
  const safeWin: number = Number.isFinite(winWidthVp) && winWidthVp > 0 ? winWidthVp : 390;
  const safePad: number = Number.isFinite(pagePadVp) && pagePadVp >= 0 ? pagePadVp : 14;
  const outerW: number = (Number.isFinite(readingMaxWidthVp) && readingMaxWidthVp > 0)
    ? Math.min(safeWin, readingMaxWidthVp)
    : safeWin;
  const cardPadH: number = showCardChrome ? 32 : 0;
  const repostPadH: number = inRepost ? 24 : 0;
  return Math.max(120, outerW - safePad * 2 - cardPadH - repostPadH);
}

/**
 * 解析动态详情单图首帧固定高度（vp）：
 * - 返回 `> 0` 时直接作用于单 `Image` 节点的 `.height(...)`，配合 `.width('100%')` 与 `ImageFit.Cover`
 *   实现横图等比占位、竖图满宽封顶（`<= maxHeightVp`），零冷加载跳变且零分支切换重挂载；
 * - 返回 `0` 时调用方传入 `undefined`，平滑回退至原有 `.constraintSize({ maxHeight })` 自适应行为。
 */
export function resolveDynamicSingleImageHeightVp(
  naturalRatio: number,
  containerWidthVp: number,
  maxHeightVp: number
): number {
  if (
    !Number.isFinite(naturalRatio) || naturalRatio <= 0 ||
    !Number.isFinite(containerWidthVp) || containerWidthVp <= 0 ||
    !Number.isFinite(maxHeightVp) || maxHeightVp <= 0
  ) {
    return 0;
  }
  const safeRatio: number = Math.max(DYNAMIC_IMAGE_RATIO_MIN, Math.min(DYNAMIC_IMAGE_RATIO_MAX, naturalRatio));
  const rawHeight: number = containerWidthVp / safeRatio;
  if (!Number.isFinite(rawHeight) || rawHeight <= 0) {
    return 0;
  }
  return Math.max(1, Math.min(maxHeightVp, Math.round(rawHeight * 10) / 10));
}
