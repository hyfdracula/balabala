/**
 * 竖向流（Story）评论区左右滑动切换「按热度 / 按时间」排序纯逻辑仲裁模块
 * （零鸿蒙 SDK 依赖，供 StoryCommentSheet 与 Node 回归单测共用）
 *
 * 覆盖：
 * 1. 按热度（3 <-> 索引 0）与按时间（2 <-> 索引 1）双向归一化映射；
 * 2. 手势冲突仲裁：楼中楼面板开合拦截、系统双侧边缘返回保留（<= 20vp）、
 *    纵滑滚动/下滑关抽屉倾角保护（横向位移/速度须 >= 1.35 * 纵向）；
 * 3. Swiper 拖拽进度归一化（驱动顶栏滑块跟手移动）与向相邻排序拖拽时的按需预拉；
 * 4. 顶栏双胶囊跟手插值几何、编程切页防中间帧闪跳与滑动后短暂误触防抖。
 */

export const STORY_COMMENT_SORT_HOT: number = 3;
export const STORY_COMMENT_SORT_TIME: number = 2;
export const STORY_COMMENT_SORT_MODES: readonly number[] = [STORY_COMMENT_SORT_HOT, STORY_COMMENT_SORT_TIME];

export const STORY_CMT_SWIPE_EDGE_GUARD_VP: number = 20;
export const STORY_CMT_SWIPE_DIR_RATIO: number = 1.35;
export const STORY_CMT_SWIPE_DRAG_EPSILON: number = 0.004;
export const STORY_CMT_SWIPE_CLICK_GUARD_MS: number = 180;
export const STORY_CMT_SWIPE_PREFETCH_THRESHOLD_VP: number = 6;

export interface StorySortPillRect {
  x: number;
  w: number;
  h: number;
}

export function storyNormalizeCommentSortMode(mode: number): number {
  return mode === STORY_COMMENT_SORT_TIME ? STORY_COMMENT_SORT_TIME : STORY_COMMENT_SORT_HOT;
}

export function storySortModeToIndex(mode: number): number {
  return mode === STORY_COMMENT_SORT_TIME ? 1 : 0;
}

export function storyIndexToSortMode(index: number): number {
  if (!Number.isFinite(index)) {
    return STORY_COMMENT_SORT_HOT;
  }
  return Math.floor(index) >= 1 ? STORY_COMMENT_SORT_TIME : STORY_COMMENT_SORT_HOT;
}

/**
 * 仲裁 Story 主评论区 Swiper 的内置横向拖拽手势：
 * - 楼中楼展开/退场过渡中一律拒绝，确保不与楼中楼面板冲突；
 * - 物理屏幕左右 20vp 边缘留给鸿蒙系统侧滑返回（使用窗口宽度而非半模态宽度，平板居中弹窗内部不误杀）；
 * - 纵向或斜向滑动（含初帧 offset 为 0 时的速度判定）一律让渡给评论列表纵滑与半模态下滑关闭。
 */
export function shouldRejectStoryCommentSortSwipe(
  startX: number | null,
  winWidthVp: number,
  offsetX: number,
  offsetY: number,
  velocityX: number,
  velocityY: number,
  subPanelBlocked: boolean
): boolean {
  if (subPanelBlocked) {
    return true;
  }
  const safeWidth: number = (Number.isFinite(winWidthVp) && winWidthVp > 100) ? winWidthVp : 390;
  if (startX !== null && Number.isFinite(startX)) {
    if (startX < STORY_CMT_SWIPE_EDGE_GUARD_VP || startX > (safeWidth - STORY_CMT_SWIPE_EDGE_GUARD_VP)) {
      return true;
    }
  }
  const absX: number = Number.isFinite(offsetX) ? Math.abs(offsetX) : 0;
  const absY: number = Number.isFinite(offsetY) ? Math.abs(offsetY) : 0;
  if (absX > 0 || absY > 0) {
    if (absX < absY * STORY_CMT_SWIPE_DIR_RATIO) {
      return true;
    }
    return false;
  }
  const absVx: number = Number.isFinite(velocityX) ? Math.abs(velocityX) : 0;
  const absVy: number = Number.isFinite(velocityY) ? Math.abs(velocityY) : 0;
  if ((absVx > 0 || absVy > 0) && absVx < absVy * STORY_CMT_SWIPE_DIR_RATIO) {
    return true;
  }
  return false;
}

export function computeStoryCommentSortDragProgress(
  currentIndex: number,
  currentOffset: number,
  containerWidthVp: number
): number {
  if (!Number.isFinite(currentIndex)) {
    return 0;
  }
  const safeIdx: number = Math.max(0, Math.min(1, currentIndex));
  if (!Number.isFinite(currentOffset)) {
    return safeIdx;
  }
  const safeWidth: number = (Number.isFinite(containerWidthVp) && containerWidthVp > 100) ? containerWidthVp : 390;
  const rawProg: number = safeIdx - (currentOffset / safeWidth);
  return Math.max(0, Math.min(1, rawProg));
}

/**
 * 在用户拖动超过 6vp 时预判即将滑入的目标排序（返回 3/2），便于提前触发按需加载；
 * 未越过阈值或向边界外回弹时返回 0。
 */
export function resolveStoryCommentDragPrefetchSort(currentIndex: number, currentOffset: number): number {
  if (!Number.isFinite(currentIndex) || !Number.isFinite(currentOffset)) {
    return 0;
  }
  const idx: number = Math.floor(currentIndex);
  if (idx === 0 && currentOffset < -STORY_CMT_SWIPE_PREFETCH_THRESHOLD_VP) {
    return STORY_COMMENT_SORT_TIME;
  }
  if (idx === 1 && currentOffset > STORY_CMT_SWIPE_PREFETCH_THRESHOLD_VP) {
    return STORY_COMMENT_SORT_HOT;
  }
  return 0;
}

export function storyVisualSortMode(committedMode: number, dragProgress: number): number {
  if (Number.isFinite(dragProgress) && dragProgress >= 0) {
    return dragProgress >= 0.5 ? STORY_COMMENT_SORT_TIME : STORY_COMMENT_SORT_HOT;
  }
  return storyNormalizeCommentSortMode(committedMode);
}

export function computeStorySortPillRect(
  hotX: number,
  hotW: number,
  hotH: number,
  timeX: number,
  timeW: number,
  timeH: number,
  committedMode: number,
  dragProgress: number
): StorySortPillRect {
  const frac: number = (Number.isFinite(dragProgress) && dragProgress >= 0)
    ? Math.max(0, Math.min(1, dragProgress))
    : storySortModeToIndex(committedMode);
  return {
    x: hotX + (timeX - hotX) * frac,
    w: hotW + (timeW - hotW) * frac,
    h: hotH + (timeH - hotH) * frac
  };
}

export function shouldAcceptStoryCommentSortTarget(programmaticTargetIdx: number, candidateIdx: number): boolean {
  if (programmaticTargetIdx < 0) {
    return true;
  }
  return candidateIdx === programmaticTargetIdx;
}

export function isStoryCommentSwipeClickBlocked(
  swiperDragging: boolean,
  lastSwipeEndAt: number,
  nowMs: number
): boolean {
  if (swiperDragging) {
    return true;
  }
  if (!Number.isFinite(lastSwipeEndAt) || !Number.isFinite(nowMs) || lastSwipeEndAt <= 0 || nowMs < lastSwipeEndAt) {
    return false;
  }
  return (nowMs - lastSwipeEndAt) < STORY_CMT_SWIPE_CLICK_GUARD_MS;
}

/**
 * 判断指定排序分页槽位是否需要触发首屏按需加载：
 * - 评论区关闭或目标 oid 为空时不发冗余请求；
 * - 已完成首屏加载且非空错误态时复用既有分页与列表锚点，避免切回丢失浏览位置。
 */
export function shouldStorySortPaneLazyLoad(
  loaded: boolean,
  loading: boolean,
  loadError: string,
  itemCount: number,
  commentClosed: boolean,
  oid: string
): boolean {
  if (oid === '' || commentClosed || loading) {
    return false;
  }
  if (!loaded) {
    return true;
  }
  return loadError !== '' && itemCount === 0;
}
