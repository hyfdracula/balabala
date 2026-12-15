/**
 * SlidingSegment 横向可滚动分段栏的纯几何滚屏算法（零 SDK / 零循环依赖）：
 * - 统一供播放页信息标签栏、首页/听单/排行/直播子分区栏、UP 空间排序栏等所有 scrollable SlidingSegment 复用；
 * - 可直接由 Node 回归测试套件加载验证，锁死“已在可视安全区内的标签绝不跳移至正中”契约。
 */

export interface SegmentScrollTargetInput {
  itemX: number;
  itemW: number;
  viewportW: number;
  contentW: number;
  trackPad: number;
  currentScrollX: number;
}

export const SEG_EDGE_LEFT_FADE_W: number = 18;
export const SEG_EDGE_RIGHT_FADE_W: number = 26;
export const SEG_EDGE_HINT_THRESHOLD: number = 3;

/**
 * 计算横向可滚动分段栏点击/切换选中项时的最小显露滚动目标（vp）：
 * - 返回 null 表示无需滚动（内容未溢出、尚无有效布局尺寸，或目标按钮已完整位于当前可视安全区内）；
 * - 避免无条件将点击项强行滚至胶囊正中（导致播放页点击已在可视区内的「推荐」等标签时异常弹至标签正中并裁切左侧「简介」）；
 * - 仅当目标按钮被左/右边界或渐隐指示遮挡时，按最小必要距离平滑显露并严格钳位至 [0, maxScroll]。
 */
export function computeSegmentScrollTarget(input: SegmentScrollTargetInput): number | null {
  if (!Number.isFinite(input.viewportW) || !Number.isFinite(input.contentW) ||
    !Number.isFinite(input.itemX) || !Number.isFinite(input.itemW) ||
    input.viewportW <= 20 || input.contentW <= 0 || input.itemW <= 0) {
    return null;
  }
  const pad: number = Number.isFinite(input.trackPad) && input.trackPad >= 0 ? input.trackPad : 0;
  const innerViewW: number = Math.max(0, input.viewportW - pad * 2);
  if (innerViewW <= 10) {
    return null;
  }
  const maxScroll: number = Math.max(0, input.contentW - innerViewW);
  const rawCur: number = Number.isFinite(input.currentScrollX) ? input.currentScrollX : 0;
  if (maxScroll <= 1) {
    return rawCur > 1 ? 0 : null;
  }
  const curScroll: number = Math.max(0, Math.min(maxScroll, rawCur));
  const itemLeft: number = Math.max(0, input.itemX);
  const itemRight: number = Math.min(input.contentW, itemLeft + input.itemW);

  const leftInnerFade: number = Math.max(0, SEG_EDGE_LEFT_FADE_W - pad);
  const rightInnerFade: number = Math.max(0, SEG_EDGE_RIGHT_FADE_W - pad);
  const maxSafeMargin: number = Math.max(0, Math.min(28, (innerViewW - input.itemW) * 0.35));
  const leftActive: boolean = curScroll > SEG_EDGE_HINT_THRESHOLD;
  const rightActive: boolean = (maxScroll - curScroll) > SEG_EDGE_HINT_THRESHOLD;
  const leftMargin: number = leftActive ? Math.min(maxSafeMargin, leftInnerFade) : 0;
  const rightMargin: number = rightActive ? Math.min(maxSafeMargin, rightInnerFade) : 0;

  const visibleLeft: number = curScroll + leftMargin;
  const visibleRight: number = curScroll + innerViewW - rightMargin;

  if (itemLeft >= visibleLeft - 0.5 && itemRight <= visibleRight + 0.5) {
    return null;
  }

  let target: number = curScroll;
  if (itemLeft < visibleLeft - 0.5) {
    const revealLeft: number = Math.min(maxSafeMargin, leftInnerFade + 4);
    target = itemLeft - revealLeft;
  } else {
    const revealRight: number = Math.min(maxSafeMargin, rightInnerFade + 4);
    const revealLeft: number = Math.min(maxSafeMargin, leftInnerFade + 4);
    const rightAligned: number = itemRight - innerViewW + revealRight;
    const leftAnchoredMax: number = Math.max(0, itemLeft - revealLeft);
    target = Math.min(rightAligned, leftAnchoredMax);
  }

  const clamped: number = Math.max(0, Math.min(maxScroll, target));
  if (Math.abs(clamped - curScroll) <= 1) {
    return null;
  }
  return clamped;
}
