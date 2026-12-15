/**
 * 动态页左右滑动切换 UP 主策略与手势物理纯逻辑（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - direct（默认，延续 #271 既有默认行为）：去阻尼 1:1 轻滑过阈值即刻切换，边界保留提示；
 * - damped（原版阻尼预览）：保留弹性阻尼与边缘「上一位 / 下一位」液态玻璃图标浮标，松手切换、拉回取消；
 * - follow（#351 官方风格卡片跟手接续）：当前与相邻 UP 动态页左右紧贴接续、1:1 随手指连续平移，松手按位移与速度回弹吸附或回弹复位。
 */
export type DynamicSwipeMode = 'direct' | 'damped' | 'follow';

export const DYN_SWIPE_DIRECT: DynamicSwipeMode = 'direct';
export const DYN_SWIPE_DAMPED: DynamicSwipeMode = 'damped';
export const DYN_SWIPE_FOLLOW: DynamicSwipeMode = 'follow';

export interface DynamicSwipeDragEval {
  dragOffsetX: number;
  dragDirection: number; // 1 = 左滑切下一位 UP, -1 = 右滑切上一位 UP, 0 = 中性
  targetIdx: number; // -1 表示边界不可切或中性
  armed: boolean; // 仅 damped 模式在达到松手切换阈值时置 true
  shouldCommitImmediately: boolean; // 仅 direct 模式滑过阈值立即切页
  commitFromDragX: number;
  showNeighborPane: boolean; // 仅 follow 模式且存在相邻 UP 时置 true
  neighborOffsetX: number;
  showEdgeOverlay: boolean; // damped 模式有效拖拽，或 direct/follow 处于边界时显示
  paneOpacity: number;
  shouldLoadMoreUps: boolean;
  shouldPrefetchTarget: boolean;
}

export interface DynamicSwipeReleaseDecision {
  commit: boolean;
  targetIdx: number;
  dir: number;
  finalDragOffsetX: number;
  snapDurationMs: number;
  legacyFromDragX: number;
}

/**
 * 归一化动态左右滑切换模式，向后兼容旧版布尔开关 `dynSwipeDirectSwitch`：
 * - 显式合法枚举优先保留；
 * - 缺省或非法值时，旧版 `true -> direct`、`false -> damped`，绝不重置老用户既有偏好。
 */
export function normalizeDynamicSwipeMode(
  rawMode: string | undefined | null,
  legacyDirectSwitch: boolean = true
): DynamicSwipeMode {
  if (rawMode === DYN_SWIPE_DIRECT || rawMode === DYN_SWIPE_DAMPED || rawMode === DYN_SWIPE_FOLLOW) {
    return rawMode;
  }
  return legacyDirectSwitch ? DYN_SWIPE_DIRECT : DYN_SWIPE_DAMPED;
}

export function dynamicSwipeModeShortLabel(mode: DynamicSwipeMode): string {
  if (mode === DYN_SWIPE_FOLLOW) {
    return '卡片跟手';
  }
  if (mode === DYN_SWIPE_DAMPED) {
    return '阻尼预览';
  }
  return '直接切换';
}

export function dynamicSwipeModeSubtitle(mode: DynamicSwipeMode): string {
  if (mode === DYN_SWIPE_FOLLOW) {
    return '相邻 UP 动态卡片左右紧贴接续，1:1 随手指滑动并在松手后回弹吸附';
  }
  if (mode === DYN_SWIPE_DAMPED) {
    return '保留阻尼手感与边缘「上一位/下一位」预览浮标，松手切换、拉回可取消';
  }
  return '去阻尼轻滑过阈值即刻切换至相邻 UP，无需松手确认';
}

export function dynamicSwipeModeToastFeedback(mode: DynamicSwipeMode): string {
  if (mode === DYN_SWIPE_FOLLOW) {
    return '已切换为「卡片跟手接续滑动」';
  }
  if (mode === DYN_SWIPE_DAMPED) {
    return '已切换为「阻尼预览与松手切换」';
  }
  return '已切换为「去阻尼直接切换」';
}

export function resolveDynamicSwipeTarget(selectedUpIdx: number, upCount: number, dir: number): number {
  const safeCount: number = upCount > 0 ? Math.floor(upCount) : 0;
  const safeIdx: number = Math.max(0, Math.min(safeCount, Math.floor(selectedUpIdx)));
  if (dir > 0) {
    return safeIdx < safeCount ? (safeIdx + 1) : -1;
  }
  if (dir < 0) {
    return safeIdx > 0 ? (safeIdx - 1) : -1;
  }
  return -1;
}

export function resolveFollowPageStrideVp(measuredStackW: number, winWidthVp: number): number {
  if (Number.isFinite(measuredStackW) && measuredStackW > 120) {
    return measuredStackW;
  }
  if (Number.isFinite(winWidthVp) && winWidthVp > 120) {
    return winWidthVp;
  }
  return 390;
}

export function dampedSwipeCommitThresholdVp(strideVp: number): number {
  const safeW: number = resolveFollowPageStrideVp(strideVp, 390);
  return Math.min(82, Math.max(54, safeW * 0.17));
}

export function directSwipeCommitThresholdVp(strideVp: number): number {
  const safeW: number = resolveFollowPageStrideVp(strideVp, 390);
  return Math.min(54, Math.max(34, safeW * 0.11));
}

export function followSwipeCommitThresholdVp(strideVp: number): number {
  const safeW: number = resolveFollowPageStrideVp(strideVp, 390);
  return Math.min(156, Math.max(84, safeW * 0.27));
}

export function computeFollowNeighborOffsetX(dragOffsetX: number, dir: number, strideVp: number): number {
  const safeStride: number = resolveFollowPageStrideVp(strideVp, 390);
  if (dir > 0) {
    return dragOffsetX + safeStride;
  }
  if (dir < 0) {
    return dragOffsetX - safeStride;
  }
  return safeStride;
}

export function computeFollowNeighborTopY(
  scrollY: number,
  contentTopPadVp: number,
  feedStackTopY: number
): number {
  const safeScrollY: number = Number.isFinite(scrollY) && scrollY > 0 ? scrollY : 0;
  if (safeScrollY <= 8) {
    return 0;
  }
  const safeTopPad: number = Number.isFinite(contentTopPadVp) && contentTopPadVp > 0 ? contentTopPadVp : 0;
  const safeStackY: number = Number.isFinite(feedStackTopY) && feedStackTopY > 0 ? feedStackTopY : 0;
  return Math.max(0, safeScrollY + safeTopPad - safeStackY);
}

export function computeFollowPreviewItemLimit(resolvedCols: number): number {
  const safeCols: number = resolvedCols > 1 ? Math.floor(resolvedCols) : 1;
  if (safeCols <= 1) {
    return 5;
  }
  return Math.min(12, safeCols * 3);
}

/**
 * 评估拖拽过程中的实时位移、相邻页坐标、浮标显隐、预加载与直接切换触发时机。
 */
export function evaluateDynamicSwipeDrag(
  mode: DynamicSwipeMode,
  rawX: number,
  selectedUpIdx: number,
  upCount: number,
  strideVp: number,
  upHasMore: boolean,
  loadingMoreUps: boolean
): DynamicSwipeDragEval {
  const safeX: number = Number.isFinite(rawX) ? rawX : 0;
  const safeStride: number = resolveFollowPageStrideVp(strideVp, 390);
  const absX: number = Math.abs(safeX);
  if (absX < 3) {
    return {
      dragOffsetX: 0,
      dragDirection: 0,
      targetIdx: -1,
      armed: false,
      shouldCommitImmediately: false,
      commitFromDragX: 0,
      showNeighborPane: false,
      neighborOffsetX: safeStride,
      showEdgeOverlay: false,
      paneOpacity: 1,
      shouldLoadMoreUps: false,
      shouldPrefetchTarget: false
    };
  }

  const dir: number = safeX < 0 ? 1 : -1;
  const targetIdx: number = resolveDynamicSwipeTarget(selectedUpIdx, upCount, dir);
  const nearEndLoadMore: boolean = dir > 0 && upHasMore && !loadingMoreUps &&
    (targetIdx < 0 || targetIdx >= Math.max(1, upCount - 3));

  if (targetIdx < 0) {
    const rubberMax: number = mode === DYN_SWIPE_FOLLOW ? 44 : (mode === DYN_SWIPE_DIRECT ? 28 : 34);
    const rubberGain: number = mode === DYN_SWIPE_FOLLOW ? 0.24 : 0.22;
    const rubber: number = Math.min(rubberMax, absX * rubberGain);
    const signedRubber: number = safeX < 0 ? -rubber : rubber;
    return {
      dragOffsetX: signedRubber,
      dragDirection: dir,
      targetIdx: -1,
      armed: false,
      shouldCommitImmediately: false,
      commitFromDragX: 0,
      showNeighborPane: false,
      neighborOffsetX: dir > 0 ? safeStride : -safeStride,
      showEdgeOverlay: Math.abs(signedRubber) >= 12,
      paneOpacity: 1,
      shouldLoadMoreUps: nearEndLoadMore,
      shouldPrefetchTarget: false
    };
  }

  if (mode === DYN_SWIPE_DIRECT) {
    const hit: boolean = absX >= directSwipeCommitThresholdVp(safeStride);
    return {
      dragOffsetX: safeX,
      dragDirection: dir,
      targetIdx: targetIdx,
      armed: false,
      shouldCommitImmediately: hit,
      commitFromDragX: Math.max(-96, Math.min(96, safeX)),
      showNeighborPane: false,
      neighborOffsetX: computeFollowNeighborOffsetX(safeX, dir, safeStride),
      showEdgeOverlay: false,
      paneOpacity: 1,
      shouldLoadMoreUps: nearEndLoadMore,
      shouldPrefetchTarget: false
    };
  }

  if (mode === DYN_SWIPE_FOLLOW) {
    const clampedAbs: number = Math.min(safeStride, absX);
    const dragX: number = safeX < 0 ? -clampedAbs : clampedAbs;
    return {
      dragOffsetX: dragX,
      dragDirection: dir,
      targetIdx: targetIdx,
      armed: false,
      shouldCommitImmediately: false,
      commitFromDragX: 0,
      showNeighborPane: true,
      neighborOffsetX: computeFollowNeighborOffsetX(dragX, dir, safeStride),
      showEdgeOverlay: false,
      paneOpacity: 1,
      shouldLoadMoreUps: nearEndLoadMore,
      shouldPrefetchTarget: absX >= 6
    };
  }

  // DYN_SWIPE_DAMPED：保留原版弹性阻尼与边缘液态玻璃预览浮标
  const damped: number = absX <= 120
    ? (absX * 0.78)
    : (93.6 + Math.min(64, (absX - 120) * 0.34));
  const dragX: number = safeX < 0 ? -damped : damped;
  return {
    dragOffsetX: dragX,
    dragDirection: dir,
    targetIdx: targetIdx,
    armed: absX >= dampedSwipeCommitThresholdVp(safeStride),
    shouldCommitImmediately: false,
    commitFromDragX: 0,
    showNeighborPane: false,
    neighborOffsetX: computeFollowNeighborOffsetX(dragX, dir, safeStride),
    showEdgeOverlay: Math.abs(dragX) >= 12,
    paneOpacity: Math.max(0.74, 1 - Math.abs(dragX) / 480),
    shouldLoadMoreUps: nearEndLoadMore,
    shouldPrefetchTarget: false
  };
}

/**
 * 评估松手（或手势取消）时的切换 / 回弹决策与跟手吸附时长。
 */
export function evaluateDynamicSwipeRelease(
  mode: DynamicSwipeMode,
  rawX: number,
  velocityX: number,
  curDragX: number,
  prevDir: number,
  selectedUpIdx: number,
  upCount: number,
  strideVp: number,
  cancelled: boolean
): DynamicSwipeReleaseDecision {
  const safeX: number = Number.isFinite(rawX) ? rawX : 0;
  const safeVx: number = Number.isFinite(velocityX) ? velocityX : 0;
  const safeCurDrag: number = Number.isFinite(curDragX) ? curDragX : 0;
  const safeStride: number = resolveFollowPageStrideVp(strideVp, 390);
  const dir: number = safeX < -4 ? 1 : (safeX > 4 ? -1 : prevDir);
  const targetIdx: number = resolveDynamicSwipeTarget(selectedUpIdx, upCount, dir);
  const reversedFlick: boolean = (dir > 0 && safeVx > 260) || (dir < 0 && safeVx < -260);

  let commitDist: number = dampedSwipeCommitThresholdVp(safeStride);
  let minFlickVx: number = 300;
  let minFlickDist: number = 20;
  if (mode === DYN_SWIPE_DIRECT) {
    commitDist = directSwipeCommitThresholdVp(safeStride);
    minFlickVx = 260;
    minFlickDist = 16;
  } else if (mode === DYN_SWIPE_FOLLOW) {
    commitDist = followSwipeCommitThresholdVp(safeStride);
    minFlickVx = 320;
    minFlickDist = 22;
  }

  const distHit: boolean = Math.abs(safeX) >= commitDist && !reversedFlick;
  const sameDirFlick: boolean = (dir > 0 && safeVx <= -minFlickVx && safeX <= -minFlickDist) ||
    (dir < 0 && safeVx >= minFlickVx && safeX >= minFlickDist);
  const commit: boolean = !cancelled && targetIdx >= 0 && (distHit || sameDirFlick);

  const finalDragOffsetX: number = (mode === DYN_SWIPE_FOLLOW && commit)
    ? (dir > 0 ? -safeStride : safeStride)
    : 0;

  const remainingVp: number = Math.abs(finalDragOffsetX - safeCurDrag);
  const remFrac: number = Math.min(1, remainingVp / Math.max(120, safeStride));
  const velBoost: number = Math.min(85, Math.abs(safeVx) / 22);
  const snapDurationMs: number = Math.round(Math.max(140, Math.min(290, 155 + remFrac * 135 - velBoost)));

  return {
    commit: commit,
    targetIdx: commit ? targetIdx : -1,
    dir: dir,
    finalDragOffsetX: finalDragOffsetX,
    snapDurationMs: snapDurationMs,
    legacyFromDragX: Math.max(-96, Math.min(96, safeCurDrag))
  };
}
