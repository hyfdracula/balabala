/**
 * 悬浮顶栏下拉刷新指示器纯逻辑策略（零 HarmonyOS SDK 依赖，可直接由 Node 回归单测覆盖）：
 * - 在全站 BarStyle.STACK 透明悬浮顶栏架构下，Refresh 根容器位于 y = 0（屏幕顶端），
 *   原生默认加载圆圈会高挂于状态栏/顶栏胶囊背后，远离被拉下的内容卡片；
 * - 将指示器锚定在 Scroll 顶部留白（FloatingBarSpec.contentTopPad）的底端，随 Scroll
 *   与首行卡片 1:1 同帧同矩阵下移，既完整保留上滑时卡片穿透液态玻璃顶栏的折射效果，
 *   又让刷新圆圈在拖拽、深拉、悬停刷新与回弹全周期始终紧贴被拉下的卡片上方。
 */

/** 与 ArkUI RefreshStatus 枚举数值严格对齐，便于纯逻辑层零 SDK 依赖消费 */
export const PULL_REFRESH_STATUS_INACTIVE: number = 0;
export const PULL_REFRESH_STATUS_DRAG: number = 1;
export const PULL_REFRESH_STATUS_OVER_DRAG: number = 2;
export const PULL_REFRESH_STATUS_REFRESH: number = 3;
export const PULL_REFRESH_STATUS_DONE: number = 4;

/** 默认触发刷新的下拉阈值（vp），与 ArkUI Refresh 默认 64vp 手感保持一致 */
export const PULL_REFRESH_TRIGGER_OFFSET_VP: number = 64;

/** 刷新圆圈直径与容器槽高度（vp） */
export const PULL_REFRESH_INDICATOR_SIZE_VP: number = 32;
export const PULL_REFRESH_INDICATOR_BOX_HEIGHT_VP: number = 36;
export const PULL_REFRESH_INDICATOR_BOTTOM_PAD_VP: number = 2;

/** 淡入与可见门限：前 6vp 仍隐于顶栏胶囊背后，6vp..34vp 随露出顶栏底沿平滑浮现 */
export const PULL_REFRESH_VISIBLE_EPSILON_VP: number = 0.5;
export const PULL_REFRESH_FADE_START_VP: number = 6;
export const PULL_REFRESH_FADE_END_VP: number = 34;

/** 下拉缩放范围：起手轻盈缩至 0.58，拉至触发阈值平滑成长至 1.0，松手刷新零跳变 */
export const PULL_REFRESH_MIN_SCALE: number = 0.58;
export const PULL_REFRESH_MAX_SCALE: number = 1.0;

/** 拖拽未达阈值时的最高透明度，达阈值/刷新中拉满 1.0 强化就绪反馈 */
export const PULL_REFRESH_DRAG_MAX_OPACITY: number = 0.84;

/** 高频 onOffsetChange 派发过滤死区（vp） */
export const PULL_REFRESH_OFFSET_DISPATCH_EPSILON_VP: number = 0.5;

export interface PullRefreshVisualState {
  /** 是否应挂载指示器节点（静止态为 false，实现零空闲节点与零后台动画开销） */
  mounted: boolean;
  /** 不透明度 [0, 1] */
  opacity: number;
  /** 缩放系数 [PULL_REFRESH_MIN_SCALE, 1.0] */
  scale: number;
  /** 归一化下拉进度 [0, 1] */
  progress: number;
  /** 是否达到可释放刷新态或处于刷新态 */
  ready: boolean;
}

export interface PullRefreshIndicatorBounds {
  /** 圆圈上沿在屏幕坐标系中的 Y（vp） */
  indicatorTopVp: number;
  /** 圆圈下沿在屏幕坐标系中的 Y（vp） */
  indicatorBottomVp: number;
  /** 首行视频卡片顶边在屏幕坐标系中的 Y（vp） */
  cardTopVp: number;
  /** 圆圈下沿到首行卡片顶边的垂直间距（vp） */
  gapToCardVp: number;
  /** 圆圈上沿相对顶栏底边的净空（vp，正数表示完全位于顶栏下方） */
  clearanceBelowTopBarVp: number;
}

function clampNumber(v: number, min: number, max: number): number {
  if (!Number.isFinite(v)) {
    return min;
  }
  if (v < min) {
    return min;
  }
  if (v > max) {
    return max;
  }
  return v;
}

/** 归一化 Refresh 回调的下拉位移（屏蔽 NaN/负值） */
export function normalizePullRefreshOffsetVp(rawOffsetVp: number): number {
  if (!Number.isFinite(rawOffsetVp) || rawOffsetVp <= 0) {
    return 0;
  }
  return rawOffsetVp;
}

/**
 * 解析当前下拉/刷新阶段下，紧跟卡片的刷新圆圈视觉状态：
 * - 静止态（Inactive + offset <= 0.5 + !refreshing）：完全卸载（mounted=false），零开销；
 * - 拖拽态（Drag）：6vp..34vp 平滑淡入至 0.84，0..64vp 平滑放大 0.58 -> 0.96；
 * - 过阈值态（OverDrag）：opacity=1.0、scale=1.0、ready=true；
 * - 刷新态（Refresh 或 refreshing=true 且非 Done）：无论手拉还是程序式触发，均保持饱满显示；
 * - 收起态（Done）：随 offset 从 34vp 回落至 0vp 平滑淡出并轻微收缩，回顶即刻卸载。
 */
export function resolvePullRefreshVisualState(
  rawOffsetVp: number,
  status: number,
  refreshing: boolean,
  triggerOffsetVp: number = PULL_REFRESH_TRIGGER_OFFSET_VP
): PullRefreshVisualState {
  const offsetVp: number = normalizePullRefreshOffsetVp(rawOffsetVp);
  const safeTrigger: number = (Number.isFinite(triggerOffsetVp) && triggerOffsetVp > 8)
    ? triggerOffsetVp
    : PULL_REFRESH_TRIGGER_OFFSET_VP;

  const isDone: boolean = status === PULL_REFRESH_STATUS_DONE;
  const isRefreshActive: boolean = !isDone && (refreshing || status === PULL_REFRESH_STATUS_REFRESH);
  const isOverDrag: boolean = status === PULL_REFRESH_STATUS_OVER_DRAG || offsetVp >= safeTrigger;

  if (isRefreshActive) {
    return {
      mounted: true,
      opacity: 1,
      scale: PULL_REFRESH_MAX_SCALE,
      progress: 1,
      ready: true
    };
  }

  if (offsetVp <= PULL_REFRESH_VISIBLE_EPSILON_VP) {
    return {
      mounted: false,
      opacity: 0,
      scale: PULL_REFRESH_MIN_SCALE,
      progress: 0,
      ready: false
    };
  }

  const progress: number = clampNumber(offsetVp / safeTrigger, 0, 1);
  const fadeSpan: number = Math.max(1, PULL_REFRESH_FADE_END_VP - PULL_REFRESH_FADE_START_VP);
  const fadeT: number = clampNumber((offsetVp - PULL_REFRESH_FADE_START_VP) / fadeSpan, 0, 1);

  if (isDone) {
    return {
      mounted: true,
      opacity: Number(fadeT.toFixed(3)),
      scale: Number((PULL_REFRESH_MIN_SCALE + (PULL_REFRESH_MAX_SCALE - PULL_REFRESH_MIN_SCALE) * (0.45 + 0.55 * fadeT)).toFixed(3)),
      progress: Number(progress.toFixed(3)),
      ready: false
    };
  }

  const ready: boolean = isOverDrag;
  const maxOp: number = ready ? 1 : PULL_REFRESH_DRAG_MAX_OPACITY;
  const opacity: number = ready ? 1 : Number((fadeT * maxOp).toFixed(3));
  const scale: number = ready
    ? PULL_REFRESH_MAX_SCALE
    : Number((PULL_REFRESH_MIN_SCALE + (0.96 - PULL_REFRESH_MIN_SCALE) * progress).toFixed(3));

  return {
    mounted: true,
    opacity: opacity,
    scale: scale,
    progress: Number(progress.toFixed(3)),
    ready: ready
  };
}

/**
 * 高频 onOffsetChange 派发节流判定：
 * - 位移本身由 Scroll 渲染层 1:1 跟随，JS 仅驱动 [0, triggerOffset] 内的渐显/缩放；
 * - 当新旧位移均已超过 triggerOffset 时，视觉态已锁定在 (opacity=1, scale=1, ready=true)，
 *   无需在深拉阶段继续每帧触发 ArkUI 状态重算；
 * - 跨越归零门限或超过 0.5vp 变化时始终立即放行。
 */
export function shouldDispatchPullRefreshOffset(
  prevOffsetVp: number,
  nextOffsetVp: number,
  triggerOffsetVp: number = PULL_REFRESH_TRIGGER_OFFSET_VP
): boolean {
  const prev: number = normalizePullRefreshOffsetVp(prevOffsetVp);
  const next: number = normalizePullRefreshOffsetVp(nextOffsetVp);
  const safeTrigger: number = (Number.isFinite(triggerOffsetVp) && triggerOffsetVp > 8)
    ? triggerOffsetVp
    : PULL_REFRESH_TRIGGER_OFFSET_VP;

  const prevZero: boolean = prev <= PULL_REFRESH_VISIBLE_EPSILON_VP;
  const nextZero: boolean = next <= PULL_REFRESH_VISIBLE_EPSILON_VP;
  if (prevZero !== nextZero) {
    return true;
  }
  if (prevZero && nextZero) {
    return false;
  }
  if (prev >= safeTrigger && next >= safeTrigger) {
    return false;
  }
  return Math.abs(next - prev) >= PULL_REFRESH_OFFSET_DISPATCH_EPSILON_VP ||
    (prev < safeTrigger && next >= safeTrigger) ||
    (prev >= safeTrigger && next < safeTrigger);
}

/**
 * 计算紧跟卡片的刷新圆圈在屏幕坐标系中的精确纵向范围（供回归单测与多端几何校准）：
 * - Scroll 顶部留白高 contentTopPadVp，Column 间距 columnSpaceVp（首页为 10vp）；
 * - 指示器容器高 PULL_REFRESH_INDICATOR_BOX_HEIGHT_VP（36vp）紧贴留白底边，内部 32vp 圆圈上下各留 2vp；
 * - 因此无论下拉多深（offsetVp >= 0），圆圈下沿到首行卡片顶边的间距始终恒定为
 *   columnSpaceVp + PULL_REFRESH_INDICATOR_BOTTOM_PAD_VP + (36 - 32)/2 = columnSpaceVp + 4vp，
 *   实现与卡片的物理级紧跟。
 */
export function computeCardAttachedIndicatorBounds(
  contentTopPadVp: number,
  topBarBottomVp: number,
  pullOffsetVp: number,
  columnSpaceVp: number = 10
): PullRefreshIndicatorBounds {
  const safeTopPad: number = Number.isFinite(contentTopPadVp) && contentTopPadVp > 0 ? contentTopPadVp : 0;
  const safeBarBottom: number = Number.isFinite(topBarBottomVp) && topBarBottomVp > 0 ? topBarBottomVp : 0;
  const safePull: number = normalizePullRefreshOffsetVp(pullOffsetVp);
  const safeSpace: number = Number.isFinite(columnSpaceVp) && columnSpaceVp >= 0 ? columnSpaceVp : 0;

  const innerInset: number = (PULL_REFRESH_INDICATOR_BOX_HEIGHT_VP - PULL_REFRESH_INDICATOR_SIZE_VP) / 2;
  const bottomMarginInSpacer: number = PULL_REFRESH_INDICATOR_BOTTOM_PAD_VP + innerInset;
  const indicatorBottomVp: number = safeTopPad - bottomMarginInSpacer + safePull;
  const indicatorTopVp: number = indicatorBottomVp - PULL_REFRESH_INDICATOR_SIZE_VP;
  const cardTopVp: number = safeTopPad + safeSpace + safePull;

  return {
    indicatorTopVp: indicatorTopVp,
    indicatorBottomVp: indicatorBottomVp,
    cardTopVp: cardTopVp,
    gapToCardVp: cardTopVp - indicatorBottomVp,
    clearanceBelowTopBarVp: indicatorTopVp - safeBarBottom
  };
}
