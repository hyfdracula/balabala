/**
 * 播放页暂停态评论区上下滑动平滑收起/展开视频舞台纯逻辑引擎（对齐官方 B 站跟手缩放过渡）：
 * - 零 HarmonyOS SDK / ArkUI 依赖，支持 Node 秒级单测覆盖跟手拖拽、嵌套滚动无缝接力、视觉插值与速度结算；
 * - 将原有离散二值 `videoCollapsed` 突变升级为连续进度 `progress ∈ [0, 1]`（0 = 完整舞台，1 = 48vp 紧凑顶栏），
 *   同时保持竖屏视频下拉放大（normalH <-> expandedH）、播放中常驻不收起与手动按钮切换全部既有契约兼容。
 */

/** 设置开关「评论区上下滑动收起/展开视频」默认值（默认开启，保持既有体验） */
export const PLAYER_COMMENT_SWIPE_COLLAPSE_DEFAULT: boolean = true;

/** 设置开关「评论区滑动松手支持半展开停靠」默认值（默认开启，对齐官方客户端手感；关闭恢复仅全展开/全收起两态吸附） */
export const PLAYER_COMMENT_SWIPE_FREE_DOCK_DEFAULT: boolean = true;

/** 视频收起态紧凑顶栏高度（vp），与 `PlayerLayoutGeometry.COLLAPSED_STAGE_HEIGHT_VP` 严格一致 */
export const VIDEO_COLLAPSE_STAGE_HEIGHT_VP: number = 48;

/** 启用平滑收起/展开所需的最小可伸缩行程（vp） */
export const VIDEO_COLLAPSE_MIN_SPAN_VP: number = 48;

/** 评论列表触控进入收起/展开拖拽的纵向死区（vp） */
export const VIDEO_COLLAPSE_DRAG_DEADZONE_VP: number = 6;

/** 松手提交收起或展开的位移比例阈值（占可伸缩行程比例，两态吸附模式专用） */
export const VIDEO_COLLAPSE_COMMIT_PROGRESS: number = 0.30;

/** 松手提交收起或展开的最小位移阈值（vp，两态吸附模式专用） */
export const VIDEO_COLLAPSE_MIN_COMMIT_DELTA_VP: number = 32;

/** 轻拂提交所需的纵向速度阈值（vp/s） */
export const VIDEO_COLLAPSE_FLING_VELOCITY_VP: number = 420;

/** 轻拂提交所需的最小有效位移（vp），防止误抖 */
export const VIDEO_COLLAPSE_FLING_MIN_DELTA_VP: number = 14;

/** 半展开自由停靠模式下触发温和惯性滑行的最小抬手速度（vp/s）；低于该值松手原地稳停 */
export const VIDEO_COLLAPSE_COAST_MIN_VELOCITY_VP: number = 60;

/** 半展开自由停靠模式下温和惯性滑行的时间常数（s），让轻推松手有柔和衰减滑停而非硬刹 */
export const VIDEO_COLLAPSE_COAST_TIME_SEC: number = 0.09;

/** 半展开自由停靠模式下贴近顶/底端点的自动贴边吸附上限（vp），避免边缘留出极窄缝隙 */
export const VIDEO_COLLAPSE_EDGE_SNAP_MAX_VP: number = 20;

/** 半展开自由停靠模式下贴边吸附占总可伸缩行程的比例上限 */
export const VIDEO_COLLAPSE_EDGE_SNAP_RATIO: number = 0.11;

/** 紧凑收起顶栏在半展开/收起态达到该进度后允许响应点击（此时顶栏已清晰浮现） */
export const VIDEO_COLLAPSE_COLLAPSED_BAR_INTERACTIVE_PROGRESS: number = 0.68;

export function normalizeCommentSwipeFreeDock(raw: boolean | undefined | null): boolean {
  if (typeof raw === 'boolean') {
    return raw;
  }
  return PLAYER_COMMENT_SWIPE_FREE_DOCK_DEFAULT;
}

/** 拖拽松手后抑制列表惯性余滑的保护窗（ms） */
export const VIDEO_COLLAPSE_POST_DRAG_FLING_GUARD_MS: number = 180;

/** 抬手前手指停顿超过该时长（ms）则清零历史速度，防止停稳后松手被旧速度带偏 */
export const VIDEO_COLLAPSE_VELOCITY_STALE_MS: number = 120;

/** 评论列表视为位于顶部的容差（vp） */
export const VIDEO_COLLAPSE_LIST_TOP_EPSILON_VP: number = 2;

/** 视频 GPU 等比缩放下限（兼容折叠屏宽屏高舞台），杜绝 0 或负缩放 */
export const VIDEO_COLLAPSE_MIN_VIDEO_SCALE: number = 0.14;

/** 超过边界该溢出距离（vp）时在同一次手指滑动中立即无缝交接给评论列表滚动 */
export const VIDEO_COLLAPSE_HANDOFF_OVERSHOOT_VP: number = 4;

export interface VideoCollapseBoundsInput {
  normalH: number;
  isFullscreen: boolean;
  isWideSplit: boolean;
  isLive: boolean;
  /** 是否允许评论区上下滑动跟手收起/展开视频（默认 true；false 时禁用滑动缩放，仍保留手动按钮切换） */
  enabled?: boolean;
  /** 可选：收起态紧凑顶栏总高度（vp，默认 48；隐藏状态栏且存在顶边居中挖孔时可叠加挖孔避让顶距） */
  collapsedH?: number;
}

export interface VideoCollapseBounds {
  eligible: boolean;
  normalH: number;
  collapsedH: number;
  spanVp: number;
}

export interface VideoCollapseVisuals {
  progress: number;
  stageH: number;
  videoScale: number;
  videoOpacity: number;
  controlsOpacity: number;
  controlsScale: number;
  centerOrbScale: number;
  collapsedBarOpacity: number;
  collapsedBarOffsetY: number;
  collapsedBarInteractive: boolean;
  controlsInteractive: boolean;
}

export interface VideoCollapseDragFinishResult {
  targetCollapsed: boolean;
  changed: boolean;
}

export type VideoCollapseRestState = 'expanded' | 'half_docked' | 'collapsed';

export interface VideoCollapseReleasePlan {
  restState: VideoCollapseRestState;
  targetProgress: number;
  targetCollapsed: boolean;
  targetStageH: number;
  docked: boolean;
  changed: boolean;
  shouldAnimate: boolean;
}

export interface VideoCollapseTouchEndPlanOutcome {
  wasDragging: boolean;
  plan: VideoCollapseReleasePlan;
  velocityY: number;
}

export type VideoCollapseTouchMoveKind = 'none' | 'drag' | 'handoff_collapsed' | 'handoff_expanded';

export interface VideoCollapseTouchMoveInput {
  windowX: number;
  windowY: number;
  nowMs: number;
  bounds: VideoCollapseBounds;
  currentProgress: number;
  listFromTop: number;
  canCollapse: boolean;
  canExpandCollapsed: boolean;
  blockedByOtherState: boolean;
}

export interface VideoCollapseTouchMoveOutcome {
  kind: VideoCollapseTouchMoveKind;
  justStarted: boolean;
  progress: number;
  stageH: number;
  shouldTickHaptic: boolean;
}

export interface VideoCollapseTouchEndOutcome {
  wasDragging: boolean;
  targetCollapsed: boolean;
  changed: boolean;
  velocityY: number;
}

export interface VideoCollapseScrollBlockInput {
  eligible: boolean;
  currentProgress: number;
  scrollOffset: number;
  isUserDrag: boolean;
  listFromTop: number;
  canCollapse: boolean;
  canExpandCollapsed: boolean;
  nowMs: number;
}

export interface VideoCollapseNonTouchScrollResult {
  consumed: boolean;
  nextProgress: number;
  stageH: number;
  reachedCollapsed: boolean;
  reachedExpanded: boolean;
}

export interface VideoCollapseCompositorInput {
  compositing: boolean;
  bounds: VideoCollapseBounds;
  availH: number;
  progress: number;
  /** 展开态面板顶部拉手（竖屏放大/横屏下拉进 Story）当前已挂载高度（vp），默认 0 */
  topHandleH?: number;
  /** 从收起态展开为完整态后面板顶部拉手的目标高度（vp），默认 0 */
  expandTargetTopHandleH?: number;
}

export interface VideoCollapseCompositorPose {
  active: boolean;
  progress: number;
  visualStageH: number;
  stageLayoutH: number;
  panelLayoutH: number;
  panelMarginTop: number;
  panelTranslateY: number;
  panelContentTranslateY: number;
  fabTranslateY: number;
  videoScale: number;
  videoTranslateY: number;
  videoOpacity: number;
  controlsOpacity: number;
  controlsScale: number;
  centerOrbScale: number;
  bottomOverlayTranslateY: number;
  centerOverlayTranslateY: number;
  collapsedBarOpacity: number;
  collapsedBarOffsetY: number;
  collapsedBarInteractive: boolean;
  controlsInteractive: boolean;
}

export interface VideoCollapseSettleCurveSpec {
  useSpring: boolean;
  normalizedVelocity: number;
  stiffness: number;
  damping: number;
  durationMs: number;
  fallbackMs: number;
}

function clampUnit(v: number): number {
  if (!Number.isFinite(v)) {
    return 0;
  }
  if (v < 0) {
    return 0;
  }
  if (v > 1) {
    return 1;
  }
  return v;
}

/** 夹紧视频收起连续进度至 [0, 1]（0 = 完全展开，1 = 完全收起至 48vp 顶栏）。 */
export function clampVideoCollapseProgress(progress: number): number {
  return clampUnit(progress);
}

/** 解析当前布局形态下视频舞台收起/展开的安全高度区间。 */
export function resolveVideoCollapseBounds(input: VideoCollapseBoundsInput): VideoCollapseBounds {
  const safeCollapsedH: number = (input.collapsedH !== undefined &&
    Number.isFinite(input.collapsedH) &&
    input.collapsedH >= VIDEO_COLLAPSE_STAGE_HEIGHT_VP)
    ? Math.round(input.collapsedH)
    : VIDEO_COLLAPSE_STAGE_HEIGHT_VP;
  const safeNormalH: number = Number.isFinite(input.normalH) && input.normalH > safeCollapsedH
    ? Math.round(input.normalH)
    : safeCollapsedH;
  const spanVp: number = Math.max(0, safeNormalH - safeCollapsedH);
  if (input.enabled === false || input.isFullscreen || input.isWideSplit || input.isLive || spanVp < VIDEO_COLLAPSE_MIN_SPAN_VP) {
    return {
      eligible: false,
      normalH: safeNormalH,
      collapsedH: safeCollapsedH,
      spanVp: 0
    };
  }
  return {
    eligible: true,
    normalH: safeNormalH,
    collapsedH: safeCollapsedH,
    spanVp: spanVp
  };
}

/**
 * 判定评论区惯性飞滑回顶或触发 `onReachStart` 时是否应自动展开已收起的视频舞台：
 * 仅在开启「评论区上下滑动收起/展开视频」且无活跃触控/冷却冲突时触发，关闭手势后滚动评论绝不意外改变视频大小。
 */
export function shouldAutoExpandCollapsedOnCommentScroll(
  swipeCollapseEnabled: boolean,
  videoCollapsed: boolean,
  scrolledDownAfterCollapse: boolean,
  touchActive: boolean,
  inPostDragFlingGuard: boolean,
  inCooldown: boolean
): boolean {
  return swipeCollapseEnabled &&
    videoCollapsed &&
    scrolledDownAfterCollapse &&
    !touchActive &&
    !inPostDragFlingGuard &&
    !inCooldown;
}

/** 根据完整舞台高度与连续收起进度计算实时舞台高度（vp）。 */
export function resolveVideoCollapseStageHeight(
  normalH: number,
  progress: number,
  collapsedH: number = VIDEO_COLLAPSE_STAGE_HEIGHT_VP
): number {
  const safeCollapsed: number = Number.isFinite(collapsedH) && collapsedH > 0 ? collapsedH : VIDEO_COLLAPSE_STAGE_HEIGHT_VP;
  const safeNormal: number = Number.isFinite(normalH) && normalH > safeCollapsed ? Math.round(normalH) : safeCollapsed;
  const p: number = clampUnit(progress);
  if (p <= 0) {
    return safeNormal;
  }
  if (p >= 1) {
    return safeCollapsed;
  }
  const raw: number = Math.round(safeNormal - (safeNormal - safeCollapsed) * p);
  return Math.max(safeCollapsed, Math.min(safeNormal, raw));
}

/**
 * 根据连续收起进度 `progress ∈ [0, 1]` 同步解算全部视觉层参数：
 * - 舞台高度 `stageH` 从 `normalH` 线性收敛至 `48vp`；
 * - 视频 GPU 等比缩放 `videoScale = stageH / normalH`，在任意动画曲线与跟手帧上与舞台高度严格亚像素对齐，零裁切零重建 Surface；
 * - 常规播控/中央播放钮/弹幕/字幕在 `p ∈ [0, 0.24]` 提前轻微内收并柔化淡出，杜绝舞台变矮时顶底控条擦边裁切或挤压重叠；
 * - 视频画面在 `p ∈ [0, 0.50]` 保持满亮度清晰微缩，随后在 `p ∈ [0.50, 0.96]` 平滑融入暗底；
 * - 紧凑收起顶栏在 `p ∈ [0.52, 1.00]` 配合轻微纵向位移平滑淡入，彻底消除纯黑帘幕突变。
 */
export function resolveVideoCollapseVisuals(
  normalH: number,
  progress: number,
  collapsedH: number = VIDEO_COLLAPSE_STAGE_HEIGHT_VP
): VideoCollapseVisuals {
  const safeCollapsed: number = Number.isFinite(collapsedH) && collapsedH > 0 ? collapsedH : VIDEO_COLLAPSE_STAGE_HEIGHT_VP;
  const safeNormal: number = Number.isFinite(normalH) && normalH > safeCollapsed ? Math.round(normalH) : safeCollapsed;
  const p: number = clampUnit(progress);
  const stageH: number = resolveVideoCollapseStageHeight(safeNormal, p, safeCollapsed);
  const rawScale: number = safeNormal > 0 ? (stageH / safeNormal) : 1;
  const videoScale: number = Math.max(VIDEO_COLLAPSE_MIN_VIDEO_SCALE, Math.min(1, rawScale));
  const videoOpacity: number = p <= 0.50 ? 1 : clampUnit(1 - (p - 0.50) / 0.46);
  const controlsFadeT: number = clampUnit(p / 0.24);
  const controlsOpacity: number = 1 - controlsFadeT;
  const controlsScale: number = 1 - 0.04 * controlsFadeT;
  const centerOrbScale: number = 1 - 0.14 * controlsFadeT;
  const collapsedBarOpacity: number = p <= 0.52 ? 0 : clampUnit((p - 0.52) / 0.48);
  const collapsedBarOffsetY: number = collapsedBarOpacity >= 1 ? 0 : (-6 * (1 - collapsedBarOpacity));
  return {
    progress: p,
    stageH: stageH,
    videoScale: videoScale,
    videoOpacity: videoOpacity,
    controlsOpacity: controlsOpacity,
    controlsScale: controlsScale,
    centerOrbScale: centerOrbScale,
    collapsedBarOpacity: collapsedBarOpacity,
    collapsedBarOffsetY: collapsedBarOffsetY,
    collapsedBarInteractive: p >= VIDEO_COLLAPSE_COLLAPSED_BAR_INTERACTIVE_PROGRESS,
    controlsInteractive: p <= 0.08
  };
}

/**
 * 判定视频舞台在非全屏/非宽屏分栏/非直播且已停靠半展开位置时，单击舞台是否应直接平滑展开回完整高度：
 * - 避免半展开态播控已淡出不可见时单击画面无反馈；
 * - 完整展开（p <= 0.001）与完全收起（videoCollapsed = true）交回原有播控/紧凑顶栏路径。
 */
export function shouldExpandHalfDockedOnStageTap(
  isFullscreen: boolean,
  isWideSplit: boolean,
  isLive: boolean,
  videoCollapsed: boolean,
  videoCollapseProgress: number
): boolean {
  if (isFullscreen || isWideSplit || isLive || videoCollapsed) {
    return false;
  }
  const p: number = clampUnit(videoCollapseProgress);
  return p > 0.001 && p < 0.999;
}

/**
 * 计算信息面板顶部拉手条（竖屏放大/横屏进 Story 16vp 拉手）在不同收起阶段的安全高度：
 * - 合成态锁定 `compTopHandleH` 杜绝 120Hz 拖拽期重排；
 * - 静息半展开态按 `fullHandleH * (1 - p)` 与合成期 `panelContentTranslateY` 亚像素严丝合缝，
 *   提交与二次起手全程 0.00vp 跳变，且底部面板 `layoutWeight(1)` 完整铺满至屏幕底边零留白。
 */
export function resolveVideoCollapsePanelHandleHeight(
  compositing: boolean,
  compTopHandleH: number,
  fullHandleH: number,
  videoCollapsed: boolean,
  progress: number
): number {
  if (compositing) {
    return Number.isFinite(compTopHandleH) && compTopHandleH > 0 ? compTopHandleH : 0;
  }
  if (videoCollapsed || !Number.isFinite(fullHandleH) || fullHandleH <= 0) {
    return 0;
  }
  const p: number = clampUnit(progress);
  if (p <= 0.001) {
    return fullHandleH;
  }
  if (p >= 0.999) {
    return 0;
  }
  return Math.max(0, Math.round(fullHandleH * (1 - p) * 100) / 100);
}

/**
 * 松手统一结算（兼顾半展开自由停靠与传统两态吸附）：
 * - `freeDockEnabled = false`：完整保留既有两态吸附契约（`targetProgress` 恒为 0 或 1）；
 * - `freeDockEnabled = true`（默认，对齐官方 B 站暂停态手感）：
 *   1) 快速轻拂（`|velocityY| >= 420 vp/s` 且位移 `>= 14vp`）仍平滑一键全收起或全展开，不破坏高频单手快滑效率；
 *   2) 慢速拖动松手（`|velocityY| <= 60 vp/s`）原地稳停并按整 vp 量化（保证合成层与静息布局 0.00vp 亚像素一致）；
 *   3) 温和推滑松手（`60 < |velocityY| < 420 vp/s`）按自然阻尼滑行一小段后柔和停靠；
 *   4) 落点距顶/底端点不超过 `min(20vp, 11% * spanVp)` 时自动贴边吸合，杜绝边缘留出尴尬窄缝。
 */
export function resolveVideoCollapseReleasePlan(
  bounds: VideoCollapseBounds,
  currentProgress: number,
  startProgress: number,
  velocityY: number,
  wasCollapsed: boolean,
  freeDockEnabled: boolean,
  cancelled: boolean = false
): VideoCollapseReleasePlan {
  if (!bounds.eligible || bounds.spanVp <= 0) {
    return {
      restState: 'expanded',
      targetProgress: 0,
      targetCollapsed: false,
      targetStageH: bounds.normalH,
      docked: false,
      changed: wasCollapsed,
      shouldAnimate: false
    };
  }
  const curP: number = clampUnit(currentProgress);
  const startP: number = clampUnit(startProgress);
  if (cancelled) {
    if (freeDockEnabled && startP > 0.001 && startP < 0.999) {
      const restoreH: number = Math.max(
        bounds.collapsedH + 1,
        Math.min(bounds.normalH - 1, Math.round(bounds.normalH - bounds.spanVp * startP))
      );
      const restoreP: number = clampUnit((bounds.normalH - restoreH) / bounds.spanVp);
      return {
        restState: 'half_docked',
        targetProgress: restoreP,
        targetCollapsed: false,
        targetStageH: restoreH,
        docked: true,
        changed: false,
        shouldAnimate: Math.abs(restoreP - curP) >= 0.002
      };
    }
    const restoreP: number = wasCollapsed ? 1 : 0;
    return {
      restState: wasCollapsed ? 'collapsed' : 'expanded',
      targetProgress: restoreP,
      targetCollapsed: wasCollapsed,
      targetStageH: wasCollapsed ? bounds.collapsedH : bounds.normalH,
      docked: false,
      changed: false,
      shouldAnimate: Math.abs(restoreP - curP) >= 0.001
    };
  }
  if (!freeDockEnabled) {
    const fin: VideoCollapseDragFinishResult = resolveVideoCollapseDragFinish(
      bounds,
      curP,
      startP,
      velocityY,
      wasCollapsed
    );
    const targetP: number = fin.targetCollapsed ? 1 : 0;
    return {
      restState: fin.targetCollapsed ? 'collapsed' : 'expanded',
      targetProgress: targetP,
      targetCollapsed: fin.targetCollapsed,
      targetStageH: fin.targetCollapsed ? bounds.collapsedH : bounds.normalH,
      docked: false,
      changed: fin.changed,
      shouldAnimate: Math.abs(targetP - curP) >= 0.001
    };
  }

  const curH: number = bounds.normalH - bounds.spanVp * curP;
  const startH: number = bounds.normalH - bounds.spanVp * startP;
  const deltaH: number = curH - startH;
  const safeVel: number = Number.isFinite(velocityY) ? velocityY : 0;

  if (safeVel <= -VIDEO_COLLAPSE_FLING_VELOCITY_VP && deltaH <= -VIDEO_COLLAPSE_FLING_MIN_DELTA_VP) {
    return {
      restState: 'collapsed',
      targetProgress: 1,
      targetCollapsed: true,
      targetStageH: bounds.collapsedH,
      docked: false,
      changed: !wasCollapsed || startP < 0.999,
      shouldAnimate: (1 - curP) >= 0.001
    };
  }
  if (safeVel >= VIDEO_COLLAPSE_FLING_VELOCITY_VP && deltaH >= VIDEO_COLLAPSE_FLING_MIN_DELTA_VP) {
    return {
      restState: 'expanded',
      targetProgress: 0,
      targetCollapsed: false,
      targetStageH: bounds.normalH,
      docked: false,
      changed: wasCollapsed || startP > 0.001,
      shouldAnimate: curP >= 0.001
    };
  }

  const absVel: number = Math.abs(safeVel);
  let coastP: number = 0;
  if (absVel > VIDEO_COLLAPSE_COAST_MIN_VELOCITY_VP) {
    const effVel: number = (safeVel > 0 ? 1 : -1) * (absVel - VIDEO_COLLAPSE_COAST_MIN_VELOCITY_VP);
    coastP = (-effVel * VIDEO_COLLAPSE_COAST_TIME_SEC) / bounds.spanVp;
  }
  const projectedP: number = clampUnit(curP + coastP);
  const edgeSnapVp: number = Math.min(
    VIDEO_COLLAPSE_EDGE_SNAP_MAX_VP,
    Math.round(bounds.spanVp * VIDEO_COLLAPSE_EDGE_SNAP_RATIO)
  );
  const edgeSnapP: number = bounds.spanVp > 0 ? (edgeSnapVp / bounds.spanVp) : VIDEO_COLLAPSE_EDGE_SNAP_RATIO;

  if (projectedP <= edgeSnapP) {
    return {
      restState: 'expanded',
      targetProgress: 0,
      targetCollapsed: false,
      targetStageH: bounds.normalH,
      docked: false,
      changed: wasCollapsed || startP > 0.001,
      shouldAnimate: curP >= 0.001
    };
  }
  if (projectedP >= (1 - edgeSnapP)) {
    return {
      restState: 'collapsed',
      targetProgress: 1,
      targetCollapsed: true,
      targetStageH: bounds.collapsedH,
      docked: false,
      changed: !wasCollapsed || startP < 0.999,
      shouldAnimate: (1 - curP) >= 0.001
    };
  }

  const rawDockH: number = Math.round(bounds.normalH - bounds.spanVp * projectedP);
  const dockH: number = Math.max(bounds.collapsedH + 1, Math.min(bounds.normalH - 1, rawDockH));
  const dockP: number = clampUnit((bounds.normalH - dockH) / bounds.spanVp);
  return {
    restState: 'half_docked',
    targetProgress: dockP,
    targetCollapsed: false,
    targetStageH: dockH,
    docked: true,
    changed: Math.abs(dockP - startP) >= 0.001,
    shouldAnimate: Math.abs(dockP - curP) >= 0.005
  };
}

/** 孤立合成态（拦截中途动画未拖动即抬手、滚动停止或滚轮停顿）的统一收尾落位决策。 */
export function resolveVideoCollapseOrphanSettlePlan(
  bounds: VideoCollapseBounds,
  currentProgress: number,
  freeDockEnabled: boolean
): VideoCollapseReleasePlan {
  const curP: number = clampUnit(currentProgress);
  if (!freeDockEnabled) {
    const collapsed: boolean = curP >= 0.5;
    const targetP: number = collapsed ? 1 : 0;
    return {
      restState: collapsed ? 'collapsed' : 'expanded',
      targetProgress: targetP,
      targetCollapsed: collapsed,
      targetStageH: collapsed ? bounds.collapsedH : bounds.normalH,
      docked: false,
      changed: true,
      shouldAnimate: Math.abs(targetP - curP) >= 0.001
    };
  }
  return resolveVideoCollapseReleasePlan(bounds, curP, curP, 0, curP >= 0.999, true, false);
}

/** 松手结算：综合位移比例与纵向轻拂速度决定最终落位（收起 48vp 或完整展开 normalH）。 */
export function resolveVideoCollapseDragFinish(
  bounds: VideoCollapseBounds,
  currentProgress: number,
  startProgress: number,
  velocityY: number,
  wasCollapsed: boolean
): VideoCollapseDragFinishResult {
  if (!bounds.eligible || bounds.spanVp <= 0) {
    return {
      targetCollapsed: false,
      changed: wasCollapsed
    };
  }
  const curP: number = clampUnit(currentProgress);
  const startP: number = clampUnit(startProgress);
  const curH: number = resolveVideoCollapseStageHeight(bounds.normalH, curP, bounds.collapsedH);
  const startH: number = resolveVideoCollapseStageHeight(bounds.normalH, startP, bounds.collapsedH);
  const deltaH: number = curH - startH;
  const safeVel: number = Number.isFinite(velocityY) ? velocityY : 0;
  const commitDist: number = Math.max(
    VIDEO_COLLAPSE_MIN_COMMIT_DELTA_VP,
    Math.round(bounds.spanVp * VIDEO_COLLAPSE_COMMIT_PROGRESS)
  );

  let targetCollapsed: boolean = wasCollapsed;
  if (safeVel <= -VIDEO_COLLAPSE_FLING_VELOCITY_VP && deltaH <= -VIDEO_COLLAPSE_FLING_MIN_DELTA_VP) {
    targetCollapsed = true;
  } else if (safeVel >= VIDEO_COLLAPSE_FLING_VELOCITY_VP && deltaH >= VIDEO_COLLAPSE_FLING_MIN_DELTA_VP) {
    targetCollapsed = false;
  } else if (!wasCollapsed) {
    targetCollapsed = (bounds.normalH - curH) >= commitDist;
  } else {
    targetCollapsed = (curH - bounds.collapsedH) < commitDist;
  }

  return {
    targetCollapsed: targetCollapsed,
    changed: targetCollapsed !== wasCollapsed
  };
}

/**
 * 按剩余进度行程与松手速度自适应计算收尾平滑过渡基准时长（ms，随后交由 Motion.scaleDuration 适配三档动画速度）：
 * 完整切换（按钮/飞滑回顶）给足舒展行程（~250ms），半程拖拽松手收尾更干脆（~130~210ms），消除拖尾迟滞感。
 */
export function resolveVideoCollapseSettleBaseMs(
  fromProgress: number,
  toProgress: number,
  velocityY: number = 0,
  fullDurationMs: number = 250
): number {
  const safeFull: number = Number.isFinite(fullDurationMs) && fullDurationMs > 80 ? fullDurationMs : 250;
  const dist: number = Math.abs(clampUnit(toProgress) - clampUnit(fromProgress));
  const absVel: number = Number.isFinite(velocityY) ? Math.abs(velocityY) : 0;
  const velBoost: number = absVel > VIDEO_COLLAPSE_FLING_VELOCITY_VP
    ? Math.min(0.22, ((absVel - VIDEO_COLLAPSE_FLING_VELOCITY_VP) / 1600) * 0.22)
    : 0;
  const raw: number = Math.round(safeFull * (0.48 + 0.52 * dist) * (1 - velBoost));
  return Math.max(115, Math.min(safeFull, raw));
}

/** 落位兜底提交超时（ms）：防系统打断漏发 animateTo onFinish 导致纯 GPU 合成态残留。 */
export function resolveVideoCollapseSettleFallbackMs(scaledBaseMs: number): number {
  const safeMs: number = Number.isFinite(scaledBaseMs) && scaledBaseMs > 80 ? scaledBaseMs : 250;
  return Math.round(safeMs + 160);
}

/** 根据收起连续进度计算控条/弹幕透明度（供姿态解算与隐藏裁剪复用，确保口径严格一致）。 */
export function resolveVideoCollapseControlsOpacity(progress: number): number {
  return 1 - clampUnit(clampUnit(progress) / 0.24);
}

/** 根据收起连续进度计算收起态紧凑顶栏透明度（供姿态解算与隐藏裁剪复用）。 */
export function resolveVideoCollapseCollapsedBarOpacity(progress: number): number {
  const p: number = clampUnit(progress);
  return p <= 0.52 ? 0 : clampUnit((p - 0.52) / 0.48);
}

/**
 * 解析松手收尾动画曲线参数：
 * - 带明显惯性初速度的轻拂松手使用临界阻尼 `interpolatingSpring`（归一化初速度继承指尖速度，零速度断层、零回弹过冲）；
 * - 零速度/按钮切换/慢速停稳松手保持 `smoothDecel` 确定时长曲线。
 */
export function resolveVideoCollapseSettleCurveSpec(
  fromProgress: number,
  toProgress: number,
  velocityY: number,
  spanVp: number,
  scaledDurationMs: number,
  animationSpeed: string = 'balanced'
): VideoCollapseSettleCurveSpec {
  const safeDur: number = Number.isFinite(scaledDurationMs) && scaledDurationMs > 80 ? Math.round(scaledDurationMs) : 250;
  const fromP: number = clampUnit(fromProgress);
  const toP: number = clampUnit(toProgress);
  const deltaP: number = toP - fromP;
  const safeSpan: number = Number.isFinite(spanVp) && spanVp > 1 ? spanVp : 0;
  const safeVelY: number = Number.isFinite(velocityY) ? velocityY : 0;
  const remainingVp: number = Math.abs(deltaP) * safeSpan;
  if (Math.abs(safeVelY) >= 80 && remainingVp >= 12 && Math.abs(deltaP) > 0.001) {
    // 上滑 velocityY < 0 对应 progress 增加（deltaP > 0）；下滑 velocityY > 0 对应 progress 减小（deltaP < 0）
    const progressVel: number = -safeVelY / safeSpan;
    const rawNorm: number = progressVel / deltaP;
    const normVel: number = Number.isFinite(rawNorm) ? Math.max(0, Math.min(18, rawNorm)) : 0;
    const stiffness: number = animationSpeed === 'fast'
      ? 680
      : (animationSpeed === 'elegant' ? 230 : 420);
    const damping: number = Math.round(2 * Math.sqrt(stiffness) * 0.98 * 10) / 10;
    const fallbackMs: number = animationSpeed === 'fast'
      ? 380
      : (animationSpeed === 'elegant' ? 760 : 540);
    return {
      useSpring: true,
      normalizedVelocity: normVel,
      stiffness: stiffness,
      damping: damping,
      durationMs: safeDur,
      fallbackMs: fallbackMs
    };
  }
  return {
    useSpring: false,
    normalizedVelocity: 0,
    stiffness: 0,
    damping: 0,
    durationMs: safeDur,
    fallbackMs: resolveVideoCollapseSettleFallbackMs(safeDur)
  };
}

/**
 * 120Hz DisplaySync 拖拽帧合批器（零 SDK 依赖，支持独立单测）：
 * - 240Hz~300Hz 高频触控采样期间将单 VSync 内多次 TouchMove 合并为 1 次最新目标进度，
 *   避免同一帧内多次写入 `@State` 触发冗余 ArkUI 脏标与重绘；
 * - 端点（0 / 1）与显著变化恒保留，绝不吞掉起手与边界落位帧。
 */
export class VideoCollapseFrameCoalescer {
  private pending: boolean = false;
  private pendingProgress: number = 0;
  private lastCommitted: number = Number.NaN;

  reset(initialProgress?: number): void {
    this.pending = false;
    if (initialProgress !== undefined && Number.isFinite(initialProgress)) {
      const clamped: number = clampUnit(initialProgress);
      this.pendingProgress = clamped;
      this.lastCommitted = clamped;
    } else {
      this.pendingProgress = 0;
      this.lastCommitted = Number.NaN;
    }
  }

  markCommitted(progress: number): void {
    const clamped: number = clampUnit(progress);
    this.lastCommitted = clamped;
    this.pending = false;
    this.pendingProgress = clamped;
  }

  queue(progress: number): boolean {
    const clamped: number = clampUnit(progress);
    this.pendingProgress = clamped;
    if (!Number.isFinite(this.lastCommitted) ||
      Math.abs(clamped - this.lastCommitted) >= 0.0002 ||
      ((clamped === 0 || clamped === 1) && clamped !== this.lastCommitted)) {
      this.pending = true;
      return true;
    }
    this.pending = false;
    return false;
  }

  hasPending(): boolean {
    return this.pending;
  }

  drain(): number | null {
    if (!this.pending) {
      return null;
    }
    const next: number = this.pendingProgress;
    this.pending = false;
    if (Number.isFinite(this.lastCommitted) &&
      Math.abs(next - this.lastCommitted) < 0.0002 &&
      next !== 0 && next !== 1) {
      return null;
    }
    this.lastCommitted = next;
    return next;
  }
}

const EMPTY_COLLAPSE_BOUNDS: VideoCollapseBounds = {
  eligible: false,
  normalH: 220,
  collapsedH: VIDEO_COLLAPSE_STAGE_HEIGHT_VP,
  spanVp: 0
};

const IDLE_EXPANDED_COLLAPSE_POSE: VideoCollapseCompositorPose = {
  active: false,
  progress: 0,
  visualStageH: 220,
  stageLayoutH: 0,
  panelLayoutH: 0,
  panelMarginTop: 0,
  panelTranslateY: 0,
  panelContentTranslateY: 0,
  fabTranslateY: 0,
  videoScale: 1,
  videoTranslateY: 0,
  videoOpacity: 1,
  controlsOpacity: 1,
  controlsScale: 1,
  centerOrbScale: 1,
  bottomOverlayTranslateY: 0,
  centerOverlayTranslateY: 0,
  collapsedBarOpacity: 0,
  collapsedBarOffsetY: -6,
  collapsedBarInteractive: false,
  controlsInteractive: true
};

/**
 * 纯 GPU 零重排视频收起/展开合成姿态解算器（拖拽期与落位动画期专用）：
 * - 舞台容器锁定为完整 `normalH`，底部信息面板锁定为全展开态最大高度 `availH - 48vp` 并以 `marginTop = -spanVp` 锚定在 `48vp` 线，
 *   两者主轴高度总和严格等于 `availH`（零溢出、零重排、收起至底不露底白、展开回落不裁视频）；
 * - 顶部拉手（16vp）在收起/展开收尾时通过 `panelContentTranslateY` 纯 GPU 平滑吸收，彻底消除提交瞬间评论区整屏 16vp 跳变与 List 尺寸重测；
 * - 拖拽与收尾动画全程仅驱动 GPU `translateY`（面板 / 面板正文 / 悬浮发评键 / 播放列表条 / 底部与居中控条 / 视频画布）、`scale` 与 `opacity`，
 *   彻底消除每帧 `Flex -> Swiper -> List -> Tabs` 全树重排、`layoutVp()` 百节点响应式风暴与重型控制条首帧挂载卡顿。
 */
export function resolveVideoCollapseCompositorPose(
  input: VideoCollapseCompositorInput
): VideoCollapseCompositorPose {
  const bounds: VideoCollapseBounds = input.bounds;
  if (!input.compositing || !bounds.eligible || bounds.spanVp <= 0) {
    return IDLE_EXPANDED_COLLAPSE_POSE;
  }
  const safeCollapsed: number = Number.isFinite(bounds.collapsedH) && bounds.collapsedH > 0
    ? bounds.collapsedH
    : VIDEO_COLLAPSE_STAGE_HEIGHT_VP;
  const safeNormal: number = Number.isFinite(bounds.normalH) && bounds.normalH > safeCollapsed
    ? Math.round(bounds.normalH)
    : (safeCollapsed + VIDEO_COLLAPSE_MIN_SPAN_VP);
  const spanVp: number = safeNormal - safeCollapsed;
  const p: number = clampUnit(input.progress);
  const visualStageH: number = p <= 0
    ? safeNormal
    : (p >= 1 ? safeCollapsed : (safeNormal - spanVp * p));
  const safeAvailH: number = Number.isFinite(input.availH) && input.availH > safeNormal
    ? input.availH
    : (safeNormal + 360);
  const panelLayoutH: number = Math.max(120, Math.round(safeAvailH - safeCollapsed));
  const panelShiftY: number = visualStageH - safeCollapsed;
  const topHandleH: number = (input.topHandleH !== undefined && Number.isFinite(input.topHandleH) && input.topHandleH > 0)
    ? input.topHandleH
    : 0;
  const expandHandleH: number = (input.expandTargetTopHandleH !== undefined &&
    Number.isFinite(input.expandTargetTopHandleH) && input.expandTargetTopHandleH > 0)
    ? input.expandTargetTopHandleH
    : 0;
  const fullHandleH: number = Math.max(topHandleH, expandHandleH);
  let contentTy: number = 0;
  if (fullHandleH > 0) {
    contentTy = fullHandleH * (1 - p) - topHandleH;
  }
  const bottomOverlayTy: number = visualStageH - safeNormal;
  const centerOverlayTy: number = bottomOverlayTy * 0.5;
  const rawScale: number = safeNormal > 0 ? (visualStageH / safeNormal) : 1;
  const videoScale: number = Math.max(VIDEO_COLLAPSE_MIN_VIDEO_SCALE, Math.min(1, rawScale));
  const videoOpacity: number = p <= 0.50 ? 1 : clampUnit(1 - (p - 0.50) / 0.46);
  const controlsFadeT: number = clampUnit(p / 0.24);
  const controlsOpacity: number = 1 - controlsFadeT;
  const controlsScale: number = 1 - 0.04 * controlsFadeT;
  const centerOrbScale: number = 1 - 0.14 * controlsFadeT;
  const collapsedBarOpacity: number = p <= 0.52 ? 0 : clampUnit((p - 0.52) / 0.48);
  const collapsedBarOffsetY: number = collapsedBarOpacity >= 1 ? 0 : (-6 * (1 - collapsedBarOpacity));
  return {
    active: true,
    progress: p,
    visualStageH: visualStageH,
    stageLayoutH: safeNormal,
    panelLayoutH: panelLayoutH,
    panelMarginTop: -spanVp,
    panelTranslateY: panelShiftY === 0 ? 0 : panelShiftY,
    panelContentTranslateY: contentTy === 0 ? 0 : contentTy,
    fabTranslateY: panelShiftY === 0 ? 0 : -panelShiftY,
    videoScale: videoScale,
    videoTranslateY: centerOverlayTy === 0 ? 0 : centerOverlayTy,
    videoOpacity: videoOpacity,
    controlsOpacity: controlsOpacity,
    controlsScale: controlsScale,
    centerOrbScale: centerOrbScale,
    bottomOverlayTranslateY: bottomOverlayTy === 0 ? 0 : bottomOverlayTy,
    centerOverlayTranslateY: centerOverlayTy === 0 ? 0 : centerOverlayTy,
    collapsedBarOpacity: collapsedBarOpacity,
    collapsedBarOffsetY: collapsedBarOffsetY,
    collapsedBarInteractive: p >= VIDEO_COLLAPSE_COLLAPSED_BAR_INTERACTIVE_PROGRESS,
    controlsInteractive: p <= 0.08
  };
}

/**
 * 播放页视频收起/展开纯 GPU 合成宿主状态控制器（零 SDK 依赖，独立于大宿主 `PlayerPage` 维护并可完整单测）：
 * - 集中冻结拖拽/落位期几何快照、顶部拉手补偿高度、弹幕安全边距、动画代次防串台与单次触控会话缓存
 *   （彻底避免 120~240Hz TouchMove 反复求值 `layoutVp()`、`parseCutoutSnapshot()` 与 `currentOffset()` IPC）；
 * - 记录在途落位动画参数用于半途触控截获估算与不可见玻璃控条安全裁剪（`Visibility.Hidden`），
 *   按帧缓存 `VideoCollapseCompositorPose`，单帧内 20+ 属性读取 O(1) 零分配命中。
 */
export class VideoCollapseHostState {
  compBounds: VideoCollapseBounds = EMPTY_COLLAPSE_BOUNDS;
  compAvailH: number = 804;
  compTopHandleH: number = 0;
  compExpandTargetTopHandleH: number = 0;
  compDanmakuTopSafePad: number = 0;
  animSeq: number = 0;
  activeTouchBounds: VideoCollapseBounds | null = null;
  activeTouchCanCollapse: boolean = false;
  activeTouchCanExpand: boolean = false;
  lastTouchListFromTop: number = 0;
  lastTouchListFromTopTs: number = 0;

  settleActive: boolean = false;
  settleStartMs: number = 0;
  settleDurationMs: number = 250;
  settleFromProgress: number = 0;
  settleTargetProgress: number = 0;
  settleStartControlsOpacity: number = 1;
  settleTargetControlsOpacity: number = 1;
  settleStartCollapsedOpacity: number = 0;
  settleTargetCollapsedOpacity: number = 0;
  compCollapsedBarTopPad: number = 0;
  restingDockedProgress: number = 0;

  private memoProgress: number = Number.NaN;
  private memoBoundsRef: VideoCollapseBounds = EMPTY_COLLAPSE_BOUNDS;
  private memoAvailH: number = -1;
  private memoTopHandleH: number = -1;
  private memoExpandHandleH: number = -1;
  private memoPose: VideoCollapseCompositorPose = IDLE_EXPANDED_COLLAPSE_POSE;
  private collapsedNormalH: number = 220;
  private collapsedIdlePose: VideoCollapseCompositorPose | null = null;
  private dockedMemoProgress: number = Number.NaN;
  private dockedMemoNormalH: number = -1;
  private dockedMemoCollapsedH: number = -1;
  private dockedIdlePose: VideoCollapseCompositorPose | null = null;

  captureCompositor(
    alreadyCompositing: boolean,
    bounds: VideoCollapseBounds,
    totalH: number,
    topInset: number,
    topHandleH: number = 0,
    expandTargetTopHandleH: number = 0,
    danmakuTopSafePad: number = 0,
    collapsedBarTopPad: number = 0
  ): number {
    this.animSeq += 1;
    if (!alreadyCompositing) {
      this.compBounds = bounds;
      const safeTotalH: number = Number.isFinite(totalH) && totalH > 100 ? totalH : 844;
      const safeTop: number = Number.isFinite(topInset) && topInset >= 0 ? topInset : 0;
      this.compAvailH = Math.max(bounds.normalH + 120, safeTotalH - safeTop);
      this.compTopHandleH = Number.isFinite(topHandleH) && topHandleH > 0 ? topHandleH : 0;
      this.compExpandTargetTopHandleH = (Number.isFinite(expandTargetTopHandleH) &&
        expandTargetTopHandleH > this.compTopHandleH)
        ? expandTargetTopHandleH
        : 0;
      this.compDanmakuTopSafePad = Number.isFinite(danmakuTopSafePad) && danmakuTopSafePad > 0
        ? danmakuTopSafePad
        : 0;
      this.compCollapsedBarTopPad = Number.isFinite(collapsedBarTopPad) && collapsedBarTopPad > 0
        ? collapsedBarTopPad
        : 0;
      this.collapsedNormalH = bounds.normalH > VIDEO_COLLAPSE_STAGE_HEIGHT_VP ? bounds.normalH : 220;
      this.collapsedIdlePose = null;
      this.dockedIdlePose = null;
      this.dockedMemoProgress = Number.NaN;
      this.memoProgress = Number.NaN;
    }
    return this.animSeq;
  }

  /** 窗口尺寸/折叠态变化但仍处于静息半展开或收起态时同步最新安全边界，确保缩放比例实时对齐。 */
  syncRestingBounds(bounds: VideoCollapseBounds): void {
    if (!bounds.eligible || bounds.spanVp <= 0) {
      return;
    }
    this.compBounds = bounds;
    this.collapsedNormalH = bounds.normalH > VIDEO_COLLAPSE_STAGE_HEIGHT_VP ? bounds.normalH : 220;
    this.collapsedIdlePose = null;
    this.dockedIdlePose = null;
    this.dockedMemoProgress = Number.NaN;
    this.memoProgress = Number.NaN;
  }

  syncRestingProgress(finalCollapsed: boolean, finalProgress: number): void {
    const p: number = clampUnit(finalProgress);
    this.restingDockedProgress = (!finalCollapsed && p > 0.001 && p < 0.999) ? p : 0;
  }

  resolveToggleExpandedDisplay(videoCollapsed: boolean): boolean {
    if (videoCollapsed) {
      return true;
    }
    if (this.settleActive) {
      return this.settleTargetProgress >= 0.5;
    }
    return this.restingDockedProgress >= 0.5;
  }

  nextAnimSeq(): number {
    this.animSeq += 1;
    return this.animSeq;
  }

  markSettleStart(nowMs: number, durationMs: number, fromProgress: number, targetProgress: number): void {
    const safeFrom: number = clampUnit(fromProgress);
    const safeTarget: number = clampUnit(targetProgress);
    this.settleActive = true;
    this.settleStartMs = nowMs;
    this.settleDurationMs = Number.isFinite(durationMs) && durationMs > 40 ? durationMs : 220;
    this.settleFromProgress = safeFrom;
    this.settleTargetProgress = safeTarget;
    this.settleStartControlsOpacity = resolveVideoCollapseControlsOpacity(safeFrom);
    this.settleTargetControlsOpacity = resolveVideoCollapseControlsOpacity(safeTarget);
    this.settleStartCollapsedOpacity = resolveVideoCollapseCollapsedBarOpacity(safeFrom);
    this.settleTargetCollapsedOpacity = resolveVideoCollapseCollapsedBarOpacity(safeTarget);
  }

  clearSettleTracking(): void {
    this.settleActive = false;
  }

  /**
   * 估算在途落位动画当前视觉进度，供用户半途按住面板接手拖拽时无缝衔接，杜绝跳变至终态目标值。
   */
  estimateInFlightProgress(nowMs: number): number {
    if (!this.settleActive || this.settleDurationMs <= 0) {
      return this.settleTargetProgress;
    }
    const elapsed: number = nowMs - this.settleStartMs;
    if (elapsed <= 0) {
      return this.settleFromProgress;
    }
    if (elapsed >= this.settleDurationMs) {
      return this.settleTargetProgress;
    }
    const t: number = elapsed / this.settleDurationMs;
    const inv: number = 1 - t;
    // 三次缓出与 smoothDecel / 临界阻尼弹簧中前段行程高度一致
    const eased: number = 1 - inv * inv * inv;
    return clampUnit(this.settleFromProgress + (this.settleTargetProgress - this.settleFromProgress) * eased);
  }

  /**
   * 判定播控玻璃层/弹幕/字幕在纯 GPU 合成态下是否可安全置为 `Visibility.Hidden` 跳过 Rosen 实时模糊：
   * - 实时拖拽期仅当 `controlsOpacity <= 0.001` 时裁剪；
   * - `animateTo` 落位期仅当起点与终点透明度均为 0 时裁剪，绝不截断 `1 -> 0` / `0 -> 1` 渐隐渐显过渡。
   */
  shouldHideControls(compositing: boolean, dragging: boolean, settling: boolean, progress: number): boolean {
    if (!compositing) {
      const p: number = clampUnit(progress);
      return p > 0.001 && resolveVideoCollapseControlsOpacity(p) <= 0.001;
    }
    if (dragging && !settling) {
      return resolveVideoCollapseControlsOpacity(progress) <= 0.001;
    }
    if (settling && this.settleActive) {
      return this.settleStartControlsOpacity <= 0.001 && this.settleTargetControlsOpacity <= 0.001;
    }
    return false;
  }

  /**
   * 判定收起态紧凑顶栏在纯 GPU 合成态或静息半展开态下是否可安全置为 `Visibility.Hidden`：
   * - 拖拽前半程（p <= 0.52）、半展开未显顶栏区间或回弹至展开且起终透明度均为 0 时裁剪，不截断淡入/淡出动画。
   */
  shouldHideCollapsedBar(compositing: boolean, dragging: boolean, settling: boolean, progress: number): boolean {
    if (!compositing) {
      const p: number = clampUnit(progress);
      return p > 0.001 && resolveVideoCollapseCollapsedBarOpacity(p) <= 0.001;
    }
    if (dragging && !settling) {
      return resolveVideoCollapseCollapsedBarOpacity(progress) <= 0.001;
    }
    if (settling && this.settleActive) {
      return this.settleStartCollapsedOpacity <= 0.001 && this.settleTargetCollapsedOpacity <= 0.001;
    }
    return false;
  }

  recordTouchListFromTop(fromTop: number, nowMs: number): void {
    this.lastTouchListFromTop = Number.isFinite(fromTop) ? fromTop : 0;
    this.lastTouchListFromTopTs = nowMs;
  }

  hasFreshListFromTop(nowMs: number, maxAgeMs: number = 8): boolean {
    return this.lastTouchListFromTopTs > 0 &&
      nowMs >= this.lastTouchListFromTopTs &&
      (nowMs - this.lastTouchListFromTopTs) <= maxAgeMs;
  }

  panelLayoutHeight(): number {
    const safeCollapsed: number = this.compBounds.collapsedH > 0
      ? this.compBounds.collapsedH
      : VIDEO_COLLAPSE_STAGE_HEIGHT_VP;
    return Math.max(120, Math.round(this.compAvailH - safeCollapsed));
  }

  panelColumnLayoutHeight(): number | undefined {
    if (this.compTopHandleH <= 0) {
      return undefined;
    }
    return this.panelLayoutHeight() + this.compTopHandleH;
  }

  poseFor(
    compositing: boolean,
    videoCollapsed: boolean,
    progress: number
  ): VideoCollapseCompositorPose {
    if (!compositing) {
      const safeCollapsed: number = this.compBounds.collapsedH >= VIDEO_COLLAPSE_STAGE_HEIGHT_VP
        ? this.compBounds.collapsedH
        : VIDEO_COLLAPSE_STAGE_HEIGHT_VP;
      const safeNormal: number = this.collapsedNormalH > safeCollapsed
        ? this.collapsedNormalH
        : Math.max(220, safeCollapsed + VIDEO_COLLAPSE_MIN_SPAN_VP);
      if (!videoCollapsed) {
        const p: number = clampUnit(progress);
        if (p <= 0.001) {
          return IDLE_EXPANDED_COLLAPSE_POSE;
        }
        if (p < 0.999) {
          if (this.dockedIdlePose !== null &&
            this.dockedMemoProgress === p &&
            this.dockedMemoNormalH === safeNormal &&
            this.dockedMemoCollapsedH === safeCollapsed) {
            return this.dockedIdlePose;
          }
          const vis: VideoCollapseVisuals = resolveVideoCollapseVisuals(safeNormal, p, safeCollapsed);
          const dockedPose: VideoCollapseCompositorPose = {
            active: false,
            progress: vis.progress,
            visualStageH: vis.stageH,
            stageLayoutH: 0,
            panelLayoutH: 0,
            panelMarginTop: 0,
            panelTranslateY: 0,
            panelContentTranslateY: 0,
            fabTranslateY: 0,
            videoScale: vis.videoScale,
            videoTranslateY: 0,
            videoOpacity: vis.videoOpacity,
            controlsOpacity: vis.controlsOpacity,
            controlsScale: vis.controlsScale,
            centerOrbScale: vis.centerOrbScale,
            bottomOverlayTranslateY: 0,
            centerOverlayTranslateY: 0,
            collapsedBarOpacity: vis.collapsedBarOpacity,
            collapsedBarOffsetY: vis.collapsedBarOffsetY,
            collapsedBarInteractive: vis.collapsedBarInteractive,
            controlsInteractive: vis.controlsInteractive
          };
          this.dockedMemoProgress = p;
          this.dockedMemoNormalH = safeNormal;
          this.dockedMemoCollapsedH = safeCollapsed;
          this.dockedIdlePose = dockedPose;
          return dockedPose;
        }
      }
      if (this.collapsedIdlePose === null) {
        const scale: number = Math.max(
          VIDEO_COLLAPSE_MIN_VIDEO_SCALE,
          Math.min(1, safeCollapsed / safeNormal)
        );
        this.collapsedIdlePose = {
          active: false,
          progress: 1,
          visualStageH: safeCollapsed,
          stageLayoutH: 0,
          panelLayoutH: 0,
          panelMarginTop: 0,
          panelTranslateY: 0,
          panelContentTranslateY: 0,
          fabTranslateY: 0,
          videoScale: scale,
          videoTranslateY: 0,
          videoOpacity: 0,
          controlsOpacity: 0,
          controlsScale: 0.96,
          centerOrbScale: 0.86,
          bottomOverlayTranslateY: 0,
          centerOverlayTranslateY: 0,
          collapsedBarOpacity: 1,
          collapsedBarOffsetY: 0,
          collapsedBarInteractive: true,
          controlsInteractive: false
        };
      }
      return this.collapsedIdlePose;
    }
    if (!this.compBounds.eligible || this.compBounds.spanVp <= 0) {
      return IDLE_EXPANDED_COLLAPSE_POSE;
    }
    if (this.memoBoundsRef === this.compBounds &&
      this.memoAvailH === this.compAvailH &&
      this.memoTopHandleH === this.compTopHandleH &&
      this.memoExpandHandleH === this.compExpandTargetTopHandleH &&
      this.memoProgress === progress) {
      return this.memoPose;
    }
    const pose: VideoCollapseCompositorPose = resolveVideoCollapseCompositorPose({
      compositing: true,
      bounds: this.compBounds,
      availH: this.compAvailH,
      progress: progress,
      topHandleH: this.compTopHandleH,
      expandTargetTopHandleH: this.compExpandTargetTopHandleH
    });
    this.memoBoundsRef = this.compBounds;
    this.memoAvailH = this.compAvailH;
    this.memoTopHandleH = this.compTopHandleH;
    this.memoExpandHandleH = this.compExpandTargetTopHandleH;
    this.memoProgress = progress;
    this.memoPose = pose;
    return pose;
  }

  resetTouchSession(): void {
    this.activeTouchBounds = null;
    this.activeTouchCanCollapse = false;
    this.activeTouchCanExpand = false;
    this.lastTouchListFromTop = 0;
    this.lastTouchListFromTopTs = 0;
  }
}

type CollapseTrackerMode = 'idle' | 'undecided' | 'horizontal' | 'dragging' | 'list_scrolling';

/**
 * 评论区暂停态跟手收起/展开嵌套滚动跟踪器（零 SDK 依赖，可独立全链路单测）：
 * - 单次不抬手滑动支持完整闭环：上滑 1:1 收起视频 -> 触底 48vp 无缝交接给评论列表滚动 ->
 *   反向回滑至顶部 -> 无缝接管 1:1 展开视频，全程零卡顿、零列表跳动、零横向切页冲突；
 * - 同步支持 2in1/平板滚轮与触摸板等无 Touch 事件的非触控滚动平滑驱动。
 */
export class VideoCollapseDragTracker {
  private touchActive: boolean = false;
  private mode: CollapseTrackerMode = 'idle';
  private startX: number = 0;
  private startY: number = 0;
  private lastY: number = 0;
  private lastTs: number = 0;
  private velocityY: number = 0;
  private dragAnchorY: number = 0;
  private dragStartStageH: number = 0;
  private dragStartProgress: number = 0;
  private currentProgress: number = 0;
  private lastHitExpanded: boolean = true;
  private lastHitCollapsed: boolean = false;
  private lastDragEndedAt: number = 0;

  isTouchActive(): boolean {
    return this.touchActive;
  }

  isDragging(): boolean {
    return this.mode === 'dragging';
  }

  isHorizontalLocked(): boolean {
    return this.mode === 'horizontal';
  }

  /**
   * 判定本次 TouchMove 是否需要跨桥查询 `scroller.currentOffset()`：
   * - 未触摸、已锁横向切页，或已进入 `dragging`（列表滚动已被 `onWillScroll` 锁死，偏移恒定）时均无需查询，
   *   彻底消除 120~240Hz 拖拽期每帧跨桥 IPC 开销。
   */
  needsListFromTopForTouchMove(): boolean {
    return this.touchActive && (this.mode === 'undecided' || this.mode === 'list_scrolling');
  }

  /**
   * 拖拽进行中、纯 GPU 合成落位中或余滑保护窗内的 O(1) 零 IPC 快路径锁滚判定，
   * 避免高频 `onWillScroll` 反复查询 `scroller.currentOffset()` 与 `layoutVp()`。
   */
  shouldFastBlockListScroll(compositing: boolean, nowMs: number): boolean {
    return this.mode === 'dragging' || compositing || this.isInPostDragFlingGuard(nowMs);
  }

  isInPostDragFlingGuard(nowMs: number): boolean {
    return this.lastDragEndedAt > 0 &&
      nowMs >= this.lastDragEndedAt &&
      (nowMs - this.lastDragEndedAt) < VIDEO_COLLAPSE_POST_DRAG_FLING_GUARD_MS;
  }

  onTouchDown(
    windowX: number,
    windowY: number,
    currentProgress: number,
    nowMs: number
  ): void {
    const p: number = clampUnit(currentProgress);
    this.touchActive = true;
    this.mode = 'undecided';
    this.startX = Number.isFinite(windowX) ? windowX : 0;
    this.startY = Number.isFinite(windowY) ? windowY : 0;
    this.lastY = this.startY;
    this.lastTs = nowMs;
    this.velocityY = 0;
    this.dragAnchorY = this.startY;
    this.dragStartStageH = 0;
    this.dragStartProgress = p;
    this.currentProgress = p;
    this.lastHitExpanded = p <= 0.001;
    this.lastHitCollapsed = p >= 0.999;
  }

  onTouchMove(input: VideoCollapseTouchMoveInput): VideoCollapseTouchMoveOutcome {
    const bounds: VideoCollapseBounds = input.bounds;
    const p: number = clampUnit(input.currentProgress);
    const curStageH: number = (bounds.eligible && bounds.spanVp > 0)
      ? (p <= 0 ? bounds.normalH : (p >= 1 ? bounds.collapsedH : (bounds.normalH - bounds.spanVp * p)))
      : resolveVideoCollapseStageHeight(bounds.normalH, p, bounds.collapsedH);
    const noop: VideoCollapseTouchMoveOutcome = {
      kind: 'none',
      justStarted: false,
      progress: p,
      stageH: curStageH,
      shouldTickHaptic: false
    };
    if (!this.touchActive ||
      this.mode === 'horizontal' ||
      !bounds.eligible ||
      bounds.spanVp <= 0 ||
      input.blockedByOtherState) {
      return noop;
    }

    const curX: number = Number.isFinite(input.windowX) ? input.windowX : this.startX;
    const curY: number = Number.isFinite(input.windowY) ? input.windowY : this.startY;
    const stepDy: number = curY - this.lastY;
    const dtMs: number = input.nowMs - this.lastTs;
    if (dtMs > 0 && dtMs <= 250) {
      const instVel: number = (stepDy * 1000) / dtMs;
      this.velocityY = this.velocityY === 0 ? instVel : (this.velocityY * 0.35 + instVel * 0.65);
    }
    this.lastY = curY;
    this.lastTs = input.nowMs;
    this.currentProgress = p;

    let justStarted: boolean = false;
    if (this.mode === 'undecided') {
      const dx: number = curX - this.startX;
      const dy: number = curY - this.startY;
      const absX: number = Math.abs(dx);
      const absY: number = Math.abs(dy);
      if (absX < VIDEO_COLLAPSE_DRAG_DEADZONE_VP && absY < VIDEO_COLLAPSE_DRAG_DEADZONE_VP) {
        return noop;
      }
      if (absY <= absX * 1.25) {
        this.mode = 'horizontal';
        return noop;
      }
      if (dy < 0 && input.canCollapse && p < 0.999) {
        this.mode = 'dragging';
        this.dragStartStageH = curStageH;
        this.dragStartProgress = p;
        this.dragAnchorY = this.startY - VIDEO_COLLAPSE_DRAG_DEADZONE_VP;
        this.lastHitExpanded = p <= 0.001;
        this.lastHitCollapsed = p >= 0.999;
        justStarted = true;
      } else if (dy > 0 && input.canExpandCollapsed && p > 0.001 &&
        input.listFromTop <= VIDEO_COLLAPSE_LIST_TOP_EPSILON_VP) {
        this.mode = 'dragging';
        this.dragStartStageH = curStageH;
        this.dragStartProgress = p;
        this.dragAnchorY = this.startY + VIDEO_COLLAPSE_DRAG_DEADZONE_VP;
        this.lastHitExpanded = p <= 0.001;
        this.lastHitCollapsed = p >= 0.999;
        justStarted = true;
      } else {
        this.mode = 'list_scrolling';
        return noop;
      }
    } else if (this.mode === 'list_scrolling') {
      // 同一次不抬手滑动中的无缝反向接管：
      // 1) 列表滚回顶部且手指继续下滑 -> 立即 1:1 展开视频；
      // 2) 暂停态中段由下滑改为上滑且视频尚未收起 -> 立即 1:1 收起视频。
      if (input.canExpandCollapsed && p > 0.001 &&
        input.listFromTop <= VIDEO_COLLAPSE_LIST_TOP_EPSILON_VP && stepDy > 0.5) {
        this.mode = 'dragging';
        this.dragStartStageH = curStageH;
        this.dragStartProgress = p;
        this.dragAnchorY = curY - stepDy;
        this.lastHitExpanded = p <= 0.001;
        this.lastHitCollapsed = p >= 0.999;
        justStarted = true;
      } else if (input.canCollapse && p < 0.999 && stepDy < -0.5) {
        this.mode = 'dragging';
        this.dragStartStageH = curStageH;
        this.dragStartProgress = p;
        this.dragAnchorY = curY - stepDy;
        this.lastHitExpanded = p <= 0.001;
        this.lastHitCollapsed = p >= 0.999;
        justStarted = true;
      } else {
        return noop;
      }
    }

    const rawStageH: number = this.dragStartStageH + (curY - this.dragAnchorY);
    const hitCollapsed: boolean = rawStageH <= bounds.collapsedH;
    const hitExpanded: boolean = rawStageH >= bounds.normalH;

    // 已完全收起至 48vp 且手指继续向上推：同手势无缝交接给评论列表继续向下浏览
    if (stepDy < 0 && (rawStageH <= bounds.collapsedH - VIDEO_COLLAPSE_HANDOFF_OVERSHOOT_VP ||
      (hitCollapsed && this.lastHitCollapsed))) {
      const tick: boolean = !this.lastHitCollapsed;
      this.lastHitCollapsed = true;
      this.lastHitExpanded = false;
      this.currentProgress = 1;
      this.mode = 'list_scrolling';
      return {
        kind: 'handoff_collapsed',
        justStarted: justStarted,
        progress: 1,
        stageH: bounds.collapsedH,
        shouldTickHaptic: tick
      };
    }

    // 列表不在顶部时中途反向拉满至 normalH 并继续向下拉：无缝交接回评论列表继续向上回顶
    if (stepDy > 0 && input.listFromTop > VIDEO_COLLAPSE_LIST_TOP_EPSILON_VP &&
      (rawStageH >= bounds.normalH + VIDEO_COLLAPSE_HANDOFF_OVERSHOOT_VP ||
        (hitExpanded && this.lastHitExpanded))) {
      const tick: boolean = !this.lastHitExpanded;
      this.lastHitExpanded = true;
      this.lastHitCollapsed = false;
      this.currentProgress = 0;
      this.mode = 'list_scrolling';
      return {
        kind: 'handoff_expanded',
        justStarted: justStarted,
        progress: 0,
        stageH: bounds.normalH,
        shouldTickHaptic: tick
      };
    }

    // 0.01vp 亚像素高精度：整数输入保持精确整数，同时消除 120Hz 高刷高 DPI 屏慢速拖拽时 0.5vp（~1.75px）阶梯拍频微抖
    const smoothH: number = Math.round(rawStageH * 100) / 100;
    const clampedH: number = Math.max(bounds.collapsedH, Math.min(bounds.normalH, smoothH));
    const nextProgress: number = clampUnit((bounds.normalH - clampedH) / bounds.spanVp);
    const shouldTickHaptic: boolean =
      (hitCollapsed && !this.lastHitCollapsed) ||
      (hitExpanded && !this.lastHitExpanded);
    this.lastHitCollapsed = hitCollapsed;
    this.lastHitExpanded = hitExpanded;
    this.currentProgress = nextProgress;

    return {
      kind: 'drag',
      justStarted: justStarted,
      progress: nextProgress,
      stageH: clampedH,
      shouldTickHaptic: shouldTickHaptic
    };
  }

  onTouchEnd(
    bounds: VideoCollapseBounds,
    wasCollapsed: boolean,
    cancelled: boolean,
    nowMs: number
  ): VideoCollapseTouchEndOutcome {
    const wasDragging: boolean = this.mode === 'dragging';
    const curP: number = this.currentProgress;
    const startP: number = this.dragStartProgress;
    const staleVel: boolean = this.lastTs > 0 && nowMs >= this.lastTs &&
      (nowMs - this.lastTs) > VIDEO_COLLAPSE_VELOCITY_STALE_MS;
    const velY: number = staleVel ? 0 : this.velocityY;
    this.touchActive = false;
    this.mode = 'idle';
    this.velocityY = 0;
    this.lastHitExpanded = false;
    this.lastHitCollapsed = false;
    if (!wasDragging) {
      return {
        wasDragging: false,
        targetCollapsed: wasCollapsed,
        changed: false,
        velocityY: 0
      };
    }
    this.lastDragEndedAt = nowMs;
    if (cancelled) {
      return {
        wasDragging: true,
        targetCollapsed: wasCollapsed,
        changed: false,
        velocityY: 0
      };
    }
    const fin: VideoCollapseDragFinishResult = resolveVideoCollapseDragFinish(
      bounds,
      curP,
      startP,
      velY,
      wasCollapsed
    );
    return {
      wasDragging: true,
      targetCollapsed: fin.targetCollapsed,
      changed: fin.changed,
      velocityY: velY
    };
  }

  /**
   * 触控抬手统一结算（支持半展开自由停靠与传统两态吸附双模式）：
   * 返回连续 `VideoCollapseReleasePlan`，完整保留停顿测速归零与松手余滑保护窗契约。
   */
  onTouchEndRelease(
    bounds: VideoCollapseBounds,
    wasCollapsed: boolean,
    cancelled: boolean,
    nowMs: number,
    freeDockEnabled: boolean
  ): VideoCollapseTouchEndPlanOutcome {
    const wasDragging: boolean = this.mode === 'dragging';
    const curP: number = this.currentProgress;
    const startP: number = this.dragStartProgress;
    const staleVel: boolean = this.lastTs > 0 && nowMs >= this.lastTs &&
      (nowMs - this.lastTs) > VIDEO_COLLAPSE_VELOCITY_STALE_MS;
    const velY: number = staleVel ? 0 : this.velocityY;
    this.touchActive = false;
    this.mode = 'idle';
    this.velocityY = 0;
    this.lastHitExpanded = false;
    this.lastHitCollapsed = false;
    if (!wasDragging) {
      const idleP: number = wasCollapsed ? 1 : clampUnit(curP);
      const idleDocked: boolean = !wasCollapsed && idleP > 0.001 && idleP < 0.999;
      return {
        wasDragging: false,
        plan: {
          restState: wasCollapsed ? 'collapsed' : (idleDocked ? 'half_docked' : 'expanded'),
          targetProgress: idleP,
          targetCollapsed: wasCollapsed,
          targetStageH: resolveVideoCollapseStageHeight(bounds.normalH, idleP, bounds.collapsedH),
          docked: idleDocked,
          changed: false,
          shouldAnimate: false
        },
        velocityY: 0
      };
    }
    this.lastDragEndedAt = nowMs;
    const plan: VideoCollapseReleasePlan = resolveVideoCollapseReleasePlan(
      bounds,
      curP,
      startP,
      velY,
      wasCollapsed,
      freeDockEnabled,
      cancelled
    );
    return {
      wasDragging: true,
      plan: plan,
      velocityY: cancelled ? 0 : velY
    };
  }

  /**
   * 判定评论 `List.onWillScroll` 是否应返回 `{ offsetRemain: 0 }` 锁住列表滚动：
   * - 正在拖拽视频舞台或处于松手余滑保护窗内恒锁定，彻底杜绝舞台缩放与列表错位抖动；
   * - 死区前首几像素提前抑制同向滚动/顶部弹簧越界，确保 1:1 零抖动起手；
   * - 列表滚回顶部跨越 `fromTop <= 2` 瞬间拦截顶部越界回弹，保障无缝接管展开。
   */
  shouldBlockListScroll(input: VideoCollapseScrollBlockInput): boolean {
    if (this.mode === 'dragging' || this.isInPostDragFlingGuard(input.nowMs)) {
      return true;
    }
    if (!input.eligible || !input.isUserDrag || this.mode === 'horizontal') {
      return false;
    }
    const p: number = clampUnit(input.currentProgress);
    if (this.mode === 'undecided') {
      if (input.canCollapse && p < 0.999 && input.scrollOffset > 0.25) {
        return true;
      }
      if (input.canExpandCollapsed && p > 0.001 && input.scrollOffset < -0.25 &&
        input.listFromTop <= VIDEO_COLLAPSE_LIST_TOP_EPSILON_VP) {
        return true;
      }
    } else if (this.mode === 'list_scrolling') {
      if (input.canExpandCollapsed && p > 0.001 && input.scrollOffset < -0.25 &&
        input.listFromTop <= VIDEO_COLLAPSE_LIST_TOP_EPSILON_VP) {
        return true;
      }
    }
    return false;
  }

  /**
   * 非触控滚动输入（2in1/平板滚轮、触摸板双指或滚动条）平滑推进连续进度，
   * 在舞台行程内优先消费滚动偏移，到达边界后自然放行给评论列表。
   */
  stepNonTouchScroll(
    bounds: VideoCollapseBounds,
    currentProgress: number,
    scrollOffset: number,
    listFromTop: number,
    canCollapse: boolean,
    canExpandCollapsed: boolean
  ): VideoCollapseNonTouchScrollResult {
    const p: number = clampUnit(currentProgress);
    const curStageH: number = resolveVideoCollapseStageHeight(bounds.normalH, p, bounds.collapsedH);
    if (this.touchActive || !bounds.eligible || bounds.spanVp <= 0 || !Number.isFinite(scrollOffset)) {
      return {
        consumed: false,
        nextProgress: p,
        stageH: curStageH,
        reachedCollapsed: false,
        reachedExpanded: false
      };
    }
    if (scrollOffset > 0.25 && canCollapse && p < 0.999) {
      const nextP: number = clampUnit(p + scrollOffset / bounds.spanVp);
      const nextH: number = resolveVideoCollapseStageHeight(bounds.normalH, nextP, bounds.collapsedH);
      return {
        consumed: true,
        nextProgress: nextP,
        stageH: nextH,
        reachedCollapsed: nextP >= 0.999,
        reachedExpanded: false
      };
    }
    if (scrollOffset < -0.25 && canExpandCollapsed && p > 0.001 &&
      listFromTop <= VIDEO_COLLAPSE_LIST_TOP_EPSILON_VP) {
      const nextP: number = clampUnit(p + scrollOffset / bounds.spanVp);
      const nextH: number = resolveVideoCollapseStageHeight(bounds.normalH, nextP, bounds.collapsedH);
      return {
        consumed: true,
        nextProgress: nextP,
        stageH: nextH,
        reachedCollapsed: false,
        reachedExpanded: nextP <= 0.001
      };
    }
    return {
      consumed: false,
      nextProgress: p,
      stageH: curStageH,
      reachedCollapsed: false,
      reachedExpanded: false
    };
  }

  resetDrag(): void {
    this.touchActive = false;
    this.mode = 'idle';
    this.velocityY = 0;
    this.lastHitExpanded = false;
    this.lastHitCollapsed = false;
  }

  resetAll(): void {
    this.resetDrag();
    this.lastDragEndedAt = 0;
  }
}

/**
 * 严禁对包含可滚动 `List`（评论区/简介相关推荐）的 `Swiper` 开启 `.renderGroup(true)`：
 * `hitrace` 实测开启后 `List predict v2` 与排序点击态会在单次收起/展开动画中触发 5~13 次全屏离屏 FBO 重建（单帧 103~164ms）。
 */
export function shouldEnableVideoCollapsePanelRenderGroup(): boolean {
  return false;
}

/**
 * 视频舞台处于 GPU 伸缩合成（评论区收起/展开、竖屏下拉放大）或已完全收起为 48vp 顶栏期间，
 * 暂停 10Hz `currentMs` UI 进度刷新，消除动画中途由进度条触发的多余子树重绘。
 */
export function shouldPausePlayerProgressUiDuringStageMotion(
  stageGpuCompositing: boolean,
  videoCollapsed: boolean
): boolean {
  return stageGpuCompositing || videoCollapsed;
}
