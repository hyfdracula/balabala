/**
 * 播放页相关推荐卡片入场绽放状态机策略（零 SDK 依赖，可单测）：
 * - 精准区分简介页（`PlayerIntroTabView`）与独立推荐页（`PlayerRelatedTabView`）的入场目标，
 *   防止切往「推荐」Tab 时连带把正在滑出/冻结中的简介页相关推荐复位回 `scale = 0.72`；
 * - 对齐首页 `HomeFeedCanvas` 生命周期：仅在目标列表处于顶部视口时触发短时绽放，
 *   播毕或用户开始滚动（`> 16vp`）后立刻撤销 `enableBloom` 回归零动画静态态，
 *   彻底消除 `LazyForEach.cachedCount` 冻结节点在延迟解冻或复用时残留缩放态的可能。
 */

export type RelatedBloomTarget = '' | 'intro' | 'related' | 'both';

export const RELATED_BLOOM_SCROLL_SETTLE_VP: number = 16;
export const RELATED_BLOOM_BASE_SETTLE_MS: number = 1150;
export const RELATED_BLOOM_MIN_SETTLE_MS: number = 620;

/** 首次加载或切视频后相关推荐数据到达时，计算应触发入场绽放的目标面板 */
export function resolveRelatedLoadBloomTarget(
  isFullscreen: boolean,
  isDualColumn: boolean,
  activeTab: string,
  dualRightTab: string,
  introScrollOffsetY: number,
  relatedTabScrollOffsetY: number
): RelatedBloomTarget {
  if (isFullscreen) {
    return '';
  }
  const safeIntroY: number = Number.isFinite(introScrollOffsetY) ? introScrollOffsetY : 0;
  const safeRelY: number = Number.isFinite(relatedTabScrollOffsetY) ? relatedTabScrollOffsetY : 0;
  const introAtTop: boolean = safeIntroY <= RELATED_BLOOM_SCROLL_SETTLE_VP;
  const relAtTop: boolean = safeRelY <= RELATED_BLOOM_SCROLL_SETTLE_VP;
  if (isDualColumn) {
    const rightIsRelated: boolean = dualRightTab === 'related' && relAtTop;
    if (introAtTop && rightIsRelated) {
      return 'both';
    }
    if (introAtTop) {
      return 'intro';
    }
    if (rightIsRelated) {
      return 'related';
    }
    return '';
  }
  if (activeTab === 'intro') {
    return introAtTop ? 'intro' : '';
  }
  if (activeTab === 'related') {
    return relAtTop ? 'related' : '';
  }
  return '';
}

/** 主动切入「推荐」Tab 时，仅对独立推荐页触发绽放，绝不重置简介页卡片 */
export function resolveRelatedTabSwitchBloomTarget(
  isFullscreen: boolean,
  relatedTabScrollOffsetY: number
): RelatedBloomTarget {
  if (isFullscreen) {
    return '';
  }
  const safeRelY: number = Number.isFinite(relatedTabScrollOffsetY) ? relatedTabScrollOffsetY : 0;
  return safeRelY <= RELATED_BLOOM_SCROLL_SETTLE_VP ? 'related' : '';
}

/** 判断指定面板当前是否应开启入场绽放通道 */
export function isRelatedBloomTargetActiveFor(
  target: RelatedBloomTarget,
  surface: 'intro' | 'related'
): boolean {
  if (target === 'both') {
    return true;
  }
  return target === surface;
}

/** 判断滚动事件是否应立即收束对应面板的绽放态 */
export function shouldSettleRelatedBloomOnScroll(
  target: RelatedBloomTarget,
  surface: 'intro' | 'related',
  yOffset: number
): boolean {
  if (!isRelatedBloomTargetActiveFor(target, surface)) {
    return false;
  }
  return Number.isFinite(yOffset) && yOffset > RELATED_BLOOM_SCROLL_SETTLE_VP;
}

/** 从当前绽放目标中移除指定面板（双栏并行绽放时仅收束被滚动的一侧） */
export function clearRelatedBloomSurface(
  target: RelatedBloomTarget,
  surface: 'intro' | 'related'
): RelatedBloomTarget {
  if (target === '' || !isRelatedBloomTargetActiveFor(target, surface)) {
    return target;
  }
  if (target === 'both') {
    return surface === 'intro' ? 'related' : 'intro';
  }
  return '';
}

/** 按全局动效速度倍率计算自动撤销绽放通道的兜底时长（与 HomeFeedCanvas 对齐） */
export function resolveRelatedBloomSettleMs(speedFactor: number): number {
  const factor: number = (Number.isFinite(speedFactor) && speedFactor > 0) ? speedFactor : 1.0;
  const scaled: number = Math.round(RELATED_BLOOM_BASE_SETTLE_MS * factor);
  return scaled < RELATED_BLOOM_MIN_SETTLE_MS ? RELATED_BLOOM_MIN_SETTLE_MS : scaled;
}
