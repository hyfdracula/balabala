/**
 * 我的收藏页横向滑动切页纯逻辑仲裁与进度计算（零 SDK 依赖，供 FavoritesPage 与 Node 回归单测共用）
 *
 * 覆盖：
 * 1. 4 个分类页签（收藏夹 / 订阅 / 追番 / 追剧）ID 与索引双向归一化；
 * 2. 边缘防误触（左右 24vp 留给系统侧滑返回）与方向倾角仲裁（横向位移需 >= 1.3 * 纵向位移）；
 * 3. Swiper 拖拽进度归一化钳制（供 SlidingSegment 胶囊跟手滑动）；
 * 4. 跨页编程跳转防中间帧闪跳与滑动后短暂误触点击拦截。
 */

export const FAV_TAB_IDS: readonly string[] = ['folder', 'collected', 'bangumi', 'cinema'];
export const FAV_SWIPE_EDGE_GUARD_VP: number = 24;
export const FAV_SWIPE_DIR_RATIO: number = 1.3;
export const FAV_SWIPE_DRAG_EPSILON: number = 0.004;
export const FAV_SWIPE_CLICK_GUARD_MS: number = 180;

export function resolveFavTabIndex(tabId: string): number {
  for (let i = 0; i < FAV_TAB_IDS.length; i++) {
    if (FAV_TAB_IDS[i] === tabId) {
      return i;
    }
  }
  return 0;
}

export function resolveFavTabId(index: number): string {
  if (!Number.isFinite(index)) {
    return FAV_TAB_IDS[0];
  }
  const safeIdx: number = Math.max(0, Math.min(FAV_TAB_IDS.length - 1, Math.floor(index)));
  return FAV_TAB_IDS[safeIdx];
}

export function shouldRejectFavSwipePan(
  startX: number | null,
  winWidthVp: number,
  offsetX: number,
  offsetY: number,
  sheetOpen: boolean
): boolean {
  if (sheetOpen) {
    return true;
  }
  const safeWidth: number = (Number.isFinite(winWidthVp) && winWidthVp > 100) ? winWidthVp : 390;
  if (startX !== null && Number.isFinite(startX)) {
    if (startX < FAV_SWIPE_EDGE_GUARD_VP || startX > (safeWidth - FAV_SWIPE_EDGE_GUARD_VP)) {
      return true;
    }
  }
  const absX: number = Number.isFinite(offsetX) ? Math.abs(offsetX) : 0;
  const absY: number = Number.isFinite(offsetY) ? Math.abs(offsetY) : 0;
  if ((absX > 0 || absY > 0) && absX < absY * FAV_SWIPE_DIR_RATIO) {
    return true;
  }
  return false;
}

export function computeFavDragProgress(
  currentIndex: number,
  currentOffset: number,
  containerWidthVp: number,
  tabCount: number = FAV_TAB_IDS.length
): number {
  const maxIdx: number = Math.max(0, Math.floor(tabCount) - 1);
  if (maxIdx <= 0 || !Number.isFinite(currentIndex)) {
    return 0;
  }
  const safeIdx: number = Math.max(0, Math.min(maxIdx, currentIndex));
  if (!Number.isFinite(currentOffset)) {
    return safeIdx;
  }
  const safeWidth: number = (Number.isFinite(containerWidthVp) && containerWidthVp > 100) ? containerWidthVp : 390;
  const rawProg: number = safeIdx - (currentOffset / safeWidth);
  return Math.max(0, Math.min(maxIdx, rawProg));
}

export function shouldAcceptFavSwiperTarget(programmaticTargetIdx: number, candidateIdx: number): boolean {
  if (programmaticTargetIdx < 0) {
    return true;
  }
  return candidateIdx === programmaticTargetIdx;
}

export function shouldUseFastFavTabAnimation(fromIdx: number, targetIdx: number): boolean {
  if (!Number.isFinite(fromIdx) || !Number.isFinite(targetIdx)) {
    return false;
  }
  return Math.abs(targetIdx - fromIdx) > 1;
}

export function isFavSwipeClickBlocked(swiperDragging: boolean, lastSwipeEndAt: number, nowMs: number): boolean {
  if (swiperDragging) {
    return true;
  }
  if (!Number.isFinite(lastSwipeEndAt) || !Number.isFinite(nowMs) || lastSwipeEndAt <= 0 || nowMs < lastSwipeEndAt) {
    return false;
  }
  return (nowMs - lastSwipeEndAt) < FAV_SWIPE_CLICK_GUARD_MS;
}
