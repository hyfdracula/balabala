/**
 * 播放页暂停态评论区上下滑动平滑收起/展开视频舞台纯逻辑引擎（对齐官方 B 站跟手缩放过渡）：
 * - 零 HarmonyOS SDK / ArkUI 依赖，支持 Node 秒级单测覆盖跟手拖拽、嵌套滚动无缝接力、视觉插值与速度结算；
 * - 将原有离散二值 `videoCollapsed` 突变升级为连续进度 `progress ∈ [0, 1]`（0 = 完整舞台，1 = 48vp 紧凑顶栏），
 *   同时保持竖屏视频下拉放大（normalH <-> expandedH）、播放中常驻不收起与手动按钮切换全部既有契约兼容。
 */

/** 设置开关「评论区上下滑动收起/展开视频」默认值（默认开启，保持既有体验） */
export const PLAYER_COMMENT_SWIPE_COLLAPSE_DEFAULT: boolean = true;

/** 视频收起态紧凑顶栏高度（vp），与 `PlayerLayoutGeometry.COLLAPSED_STAGE_HEIGHT_VP` 严格一致 */
export const VIDEO_COLLAPSE_STAGE_HEIGHT_VP: number = 48;

/** 启用平滑收起/展开所需的最小可伸缩行程（vp） */
export const VIDEO_COLLAPSE_MIN_SPAN_VP: number = 48;

/** 评论列表触控进入收起/展开拖拽的纵向死区（vp） */
export const VIDEO_COLLAPSE_DRAG_DEADZONE_VP: number = 6;

/** 松手提交收起或展开的位移比例阈值（占可伸缩行程比例） */
export const VIDEO_COLLAPSE_COMMIT_PROGRESS: number = 0.30;

/** 松手提交收起或展开的最小位移阈值（vp） */
export const VIDEO_COLLAPSE_MIN_COMMIT_DELTA_VP: number = 32;

/** 轻拂提交所需的纵向速度阈值（vp/s） */
export const VIDEO_COLLAPSE_FLING_VELOCITY_VP: number = 420;

/** 轻拂提交所需的最小有效位移（vp），防止误抖 */
export const VIDEO_COLLAPSE_FLING_MIN_DELTA_VP: number = 14;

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
}

export interface VideoCollapseCompositorPose {
  active: boolean;
  progress: number;
  visualStageH: number;
  stageLayoutH: number;
  panelLayoutH: number;
  panelMarginTop: number;
  panelTranslateY: number;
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
  const safeNormalH: number = Number.isFinite(input.normalH) && input.normalH > VIDEO_COLLAPSE_STAGE_HEIGHT_VP
    ? Math.round(input.normalH)
    : VIDEO_COLLAPSE_STAGE_HEIGHT_VP;
  const spanVp: number = Math.max(0, safeNormalH - VIDEO_COLLAPSE_STAGE_HEIGHT_VP);
  if (input.enabled === false || input.isFullscreen || input.isWideSplit || input.isLive || spanVp < VIDEO_COLLAPSE_MIN_SPAN_VP) {
    return {
      eligible: false,
      normalH: safeNormalH,
      collapsedH: VIDEO_COLLAPSE_STAGE_HEIGHT_VP,
      spanVp: 0
    };
  }
  return {
    eligible: true,
    normalH: safeNormalH,
    collapsedH: VIDEO_COLLAPSE_STAGE_HEIGHT_VP,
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
    collapsedBarInteractive: p >= 0.82,
    controlsInteractive: p <= 0.08
  };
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
 * - 拖拽与收尾动画全程仅驱动 GPU `translateY`（面板 / 悬浮发评键 / 播放列表条 / 底部与居中控条 / 视频画布）、`scale` 与 `opacity`，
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
    collapsedBarInteractive: p >= 0.82,
    controlsInteractive: p <= 0.08
  };
}

/**
 * 播放页视频收起/展开纯 GPU 合成宿主状态控制器（零 SDK 依赖，独立于大宿主 `PlayerPage` 维护并可完整单测）：
 * - 集中冻结拖拽/落位期几何快照、动画代次防串台与单次触控会话缓存（避免 120~240Hz TouchMove 反复求值 `layoutVp()` 与 `currentOffset()` IPC）；
 * - 按帧缓存 `VideoCollapseCompositorPose`，单帧内 20+ 属性读取 O(1) 零分配命中，静息展开/收起态零 `layoutVp()` 依赖。
 */
export class VideoCollapseHostState {
  compBounds: VideoCollapseBounds = EMPTY_COLLAPSE_BOUNDS;
  compAvailH: number = 804;
  animSeq: number = 0;
  activeTouchBounds: VideoCollapseBounds | null = null;
  activeTouchCanCollapse: boolean = false;
  activeTouchCanExpand: boolean = false;
  lastTouchListFromTop: number = 0;

  private memoProgress: number = Number.NaN;
  private memoBoundsRef: VideoCollapseBounds = EMPTY_COLLAPSE_BOUNDS;
  private memoAvailH: number = -1;
  private memoPose: VideoCollapseCompositorPose = IDLE_EXPANDED_COLLAPSE_POSE;
  private collapsedNormalH: number = 220;
  private collapsedIdlePose: VideoCollapseCompositorPose | null = null;

  captureCompositor(
    alreadyCompositing: boolean,
    bounds: VideoCollapseBounds,
    totalH: number,
    topInset: number
  ): number {
    this.animSeq += 1;
    if (!alreadyCompositing) {
      this.compBounds = bounds;
      const safeTotalH: number = Number.isFinite(totalH) && totalH > 100 ? totalH : 844;
      const safeTop: number = Number.isFinite(topInset) && topInset >= 0 ? topInset : 0;
      this.compAvailH = Math.max(bounds.normalH + 120, safeTotalH - safeTop);
      this.collapsedNormalH = bounds.normalH > VIDEO_COLLAPSE_STAGE_HEIGHT_VP ? bounds.normalH : 220;
      this.collapsedIdlePose = null;
      this.memoProgress = Number.NaN;
    }
    return this.animSeq;
  }

  nextAnimSeq(): number {
    this.animSeq += 1;
    return this.animSeq;
  }

  panelLayoutHeight(): number {
    const safeCollapsed: number = this.compBounds.collapsedH > 0
      ? this.compBounds.collapsedH
      : VIDEO_COLLAPSE_STAGE_HEIGHT_VP;
    return Math.max(120, Math.round(this.compAvailH - safeCollapsed));
  }

  poseFor(
    compositing: boolean,
    videoCollapsed: boolean,
    progress: number
  ): VideoCollapseCompositorPose {
    if (!compositing) {
      if (!videoCollapsed) {
        return IDLE_EXPANDED_COLLAPSE_POSE;
      }
      if (this.collapsedIdlePose === null) {
        const safeNormal: number = this.collapsedNormalH > VIDEO_COLLAPSE_STAGE_HEIGHT_VP
          ? this.collapsedNormalH
          : 220;
        const scale: number = Math.max(
          VIDEO_COLLAPSE_MIN_VIDEO_SCALE,
          Math.min(1, VIDEO_COLLAPSE_STAGE_HEIGHT_VP / safeNormal)
        );
        this.collapsedIdlePose = {
          active: false,
          progress: 1,
          visualStageH: VIDEO_COLLAPSE_STAGE_HEIGHT_VP,
          stageLayoutH: 0,
          panelLayoutH: 0,
          panelMarginTop: 0,
          panelTranslateY: 0,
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
      this.memoProgress === progress) {
      return this.memoPose;
    }
    const pose: VideoCollapseCompositorPose = resolveVideoCollapseCompositorPose({
      compositing: true,
      bounds: this.compBounds,
      availH: this.compAvailH,
      progress: progress
    });
    this.memoBoundsRef = this.compBounds;
    this.memoAvailH = this.compAvailH;
    this.memoProgress = progress;
    this.memoPose = pose;
    return pose;
  }

  resetTouchSession(): void {
    this.activeTouchBounds = null;
    this.activeTouchCanCollapse = false;
    this.activeTouchCanExpand = false;
    this.lastTouchListFromTop = 0;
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
    const curStageH: number = resolveVideoCollapseStageHeight(bounds.normalH, p, bounds.collapsedH);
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

    // 0.5vp 亚像素量化：整数输入保持精确整数，同时消除高刷屏慢速拖拽时 1vp（~3px）阶梯微抖
    const quantizedH: number = Math.round(rawStageH * 2) / 2;
    const clampedH: number = Math.max(bounds.collapsedH, Math.min(bounds.normalH, quantizedH));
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
