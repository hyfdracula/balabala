/**
 * 竖屏视频页面半屏展开与纯 GPU 拖拽缩放引擎（对标官方 B 站竖屏详情页交互）：
 * - 零 HarmonyOS SDK / ArkUI 依赖，可直接在 Node 回归单测覆盖多端几何、默认半屏展开判定、手势仲裁、速度提交、纯 GPU 合成变换与滚动锁闭；
 * - 支持竖屏/方形视频非全屏单栏进入默认半屏展开（可通过设置独立开关回退 16:9 初始态），并在拖拽与弹簧落位全程采用零重排纯 GPU 变换消除掉帧。
 */

/** 设置开关「竖屏视频下拉放大舞台」默认值（默认开启） */
export const PORTRAIT_VIDEO_PULL_EXPAND_DEFAULT: boolean = true;

/** 设置开关「竖屏视频默认展开半屏」默认值（默认开启，对齐官方进入即半屏展开，关闭可回退 16:9 初始高度） */
export const PORTRAIT_VIDEO_DEFAULT_EXPAND_DEFAULT: boolean = true;

/** 有效放大净增最小阈值（vp）：若受短屏或窗口高度限制增幅不足该值，不启用下拉放大 */
export const PORTRAIT_EXPAND_MIN_GAIN_VP: number = 64;

/** 放大态底部信息区保底可读高度（vp）：确保页签栏、UP 主行、标题与核心互动条完整可见 */
export const PORTRAIT_EXPAND_MIN_PANEL_HEIGHT_VP: number = 232;

/** 放大态舞台相对可用视口高度（winH - topInset）的上限比例（对齐官方约 63%~65% 屏占比） */
export const PORTRAIT_EXPAND_MAX_AVAIL_RATIO: number = 0.64;

/** 放大态舞台高宽比上限（4:3 竖向画幅 ≈ 1.333，对齐官方实测 1.332） */
export const PORTRAIT_EXPAND_MAX_ASPECT_HEIGHT_RATIO: number = 4 / 3;

/** 面板顶部轻量化拉手条高度（vp） */
export const PORTRAIT_EXPAND_HANDLE_HEIGHT_VP: number = 16;

/** 松手提交放大/恢复的进度阈值（占可伸缩行程比例） */
export const PORTRAIT_EXPAND_COMMIT_PROGRESS: number = 0.28;

/** 松手提交放大/恢复的最小位移阈值（vp） */
export const PORTRAIT_EXPAND_MIN_COMMIT_DELTA_VP: number = 36;

/** 轻拂提交所需的纵向速度阈值（vp/s） */
export const PORTRAIT_EXPAND_FLING_VELOCITY_VP: number = 480;

/** 轻拂提交所需的最小有效位移（vp），防止误抖 */
export const PORTRAIT_EXPAND_FLING_MIN_DELTA_VP: number = 16;

/** 面板触控进入下拉/上滑拖拽的纵向死区（vp） */
export const PORTRAIT_EXPAND_DRAG_DEADZONE_VP: number = 8;

/** 拖拽松手后抑制列表惯性余滑的保护窗（ms） */
export const PORTRAIT_EXPAND_POST_DRAG_FLING_GUARD_MS: number = 150;

/** 放大/恢复状态刚切换后阻止同手势连锁触发评论收起至 48vp 的冷却窗（ms） */
export const PORTRAIT_EXPAND_COMMENT_COLLAPSE_COOLDOWN_MS: number = 380;

/** 抬手前手指停顿超过该时长（ms）则清零历史速度，防止停稳后松手被旧速度误判轻拂 */
export const PORTRAIT_EXPAND_VELOCITY_STALE_MS: number = 120;

export interface PortraitStageExpandInput {
  winW: number;
  winH: number;
  topInset: number;
  normalH: number;
  isFullscreen: boolean;
  isWideSplit: boolean;
  isBottomDual: boolean;
  isLive: boolean;
  videoW: number;
  videoH: number;
  enabled?: boolean;
  audioOnlyMode?: boolean;
}

export interface PortraitStageExpandBounds {
  eligible: boolean;
  normalH: number;
  expandedH: number;
  spanVp: number;
}

export interface PortraitExpandDragStepResult {
  stageH: number;
  progress: number;
  hitMinBound: boolean;
  hitMaxBound: boolean;
}

export interface PortraitExpandDragFinishResult {
  targetExpanded: boolean;
  changed: boolean;
}

export type PanelPullCaptureAction = 'expand' | 'collapse' | 'none';

export interface PanelPullCaptureInput {
  eligible: boolean;
  videoCollapsed: boolean;
  isExpanded: boolean;
  activeListFromTop: number;
  deltaX: number;
  deltaY: number;
  anySheetOpen: boolean;
  heroActive: boolean;
  commentTextSelecting: boolean;
  windowRotating: boolean;
  orientationTransitioning: boolean;
  inVideoCollapseCooldown: boolean;
  allowBidirectionalWhileCompositing?: boolean;
}

export interface PortraitAutoExpandInput {
  eligible: boolean;
  defaultExpandEnabled: boolean;
  alreadyAppliedInSession: boolean;
  userTouchedInSession: boolean;
  videoCollapsed: boolean;
  hasCommentJump: boolean;
  /** 手动播放首帧前是否锁定标准 16:9 封面舞台，待真正出帧后再平滑展开半屏（#778） */
  holdDefaultStageForManualCover?: boolean;
}

export interface PortraitCompositorRenderBox {
  w: number;
  h: number;
}

export interface PortraitExpandCompositorInput {
  compositing: boolean;
  bounds: PortraitStageExpandBounds;
  availH: number;
  stageW: number;
  visualStageH: number;
  anchorBoxW: number;
  anchorBoxH: number;
  videoW: number;
  videoH: number;
  aspectMode: string;
}

export interface PortraitExpandCompositorPose {
  active: boolean;
  visualStageH: number;
  stageLayoutH: number;
  panelLayoutH: number;
  panelMarginTop: number;
  panelTranslateY: number;
  fabTranslateY: number;
  videoScaleX: number;
  videoScaleY: number;
  videoTranslateY: number;
  bottomOverlayTranslateY: number;
  centerOverlayTranslateY: number;
  progress: number;
}

export interface ComposedPortraitVideoTransform {
  scaleX: number;
  scaleY: number;
  translateX: number;
  translateY: number;
}

export interface PortraitAnchoredVideoTransformInput {
  bounds: PortraitStageExpandBounds;
  stageW: number;
  visualStageH: number;
  videoW: number;
  videoH: number;
  aspectMode: string;
  videoScale: number;
  videoMirrored: boolean;
  videoPanX: number;
  videoPanY: number;
  anchorBoxW?: number;
  anchorBoxH?: number;
}

export interface PortraitAnchoredVideoTransform {
  anchored: boolean;
  layoutW: number;
  layoutH: number;
  scaleX: number;
  scaleY: number;
  translateX: number;
  translateY: number;
}

export interface CenterVideoExpandInput {
  eligible: boolean;
  isFullscreen: boolean;
  videoCollapsed: boolean;
  isExpanded: boolean;
  centerSwipeFullscreen: string;
}

export interface PanelScrollBlockInput {
  eligible: boolean;
  videoCollapsed: boolean;
  isExpanded: boolean;
  scrollOffset: number;
  isUserDrag: boolean;
  activeListFromTop: number;
  nowMs: number;
}

export interface PanelTouchMoveOutcome {
  captured: boolean;
  justStarted: boolean;
  stageH: number;
  progress: number;
  shouldTickHaptic: boolean;
}

export interface PanelTouchEndOutcome {
  wasDragging: boolean;
  targetExpanded: boolean;
  changed: boolean;
  velocityY?: number;
}

export interface PortraitExpandCoverPose {
  scale: number;
  translateY: number;
}

export interface PortraitExpandSettleCurveSpec {
  useSpring: boolean;
  normalizedVelocity: number;
  stiffness: number;
  damping: number;
  durationMs: number;
  fallbackMs: number;
}

/**
 * 判定当前视频是否适合在竖屏单栏播放页下拉放大舞台：
 * - 覆盖 9:16、3:4、4:5、2:3 等所有竖屏视频以及 1:1 方形视频（相对 16:9 舞台均有显著放大收益）；
 * - 严格排除 16:9 / 16:10 / 4:3 等横屏视频及未就绪默认占位 16x9，零干扰横屏观影体验。
 */
export function isPortraitExpandableVideo(videoW: number, videoH: number): boolean {
  if (!Number.isFinite(videoW) || !Number.isFinite(videoH) || videoW <= 0 || videoH <= 0) {
    return false;
  }
  return videoH >= videoW * 0.98;
}

/**
 * 纯函数计算竖屏视频下拉放大舞台的可用性与安全上下界：
 * - 非全屏、非大屏左右分栏、非下方双栏、非直播、非听视频且开关开启时才启用；
 * - 目标高度取 `min(视频满宽自然高, 宽 * 4/3, 可用高 * 0.64, 可用高 - 232vp)`，
 *   兼顾 9:16 竖屏最大化观赏、1:1/4:5 视频无上下黑边撑满，以及小屏/分屏底部面板最低可读空间。
 */
export function resolvePortraitStageExpandBounds(input: PortraitStageExpandInput): PortraitStageExpandBounds {
  const safeNormalH: number = Number.isFinite(input.normalH) && input.normalH > 80
    ? Math.round(input.normalH)
    : 220;
  if (input.enabled === false ||
    input.isFullscreen ||
    input.isWideSplit ||
    input.isBottomDual ||
    input.isLive ||
    input.audioOnlyMode === true ||
    !isPortraitExpandableVideo(input.videoW, input.videoH)) {
    return {
      eligible: false,
      normalH: safeNormalH,
      expandedH: safeNormalH,
      spanVp: 0
    };
  }
  const safeW: number = Number.isFinite(input.winW) && input.winW > 100 ? input.winW : 390;
  const safeH: number = Number.isFinite(input.winH) && input.winH > 100 ? input.winH : 844;
  const safeTop: number = Number.isFinite(input.topInset) && input.topInset >= 0 ? input.topInset : 0;
  const availH: number = Math.max(200, safeH - safeTop);
  const naturalH: number = Math.round(safeW * (input.videoH / input.videoW));
  const aspectCapH: number = Math.round(safeW * PORTRAIT_EXPAND_MAX_ASPECT_HEIGHT_RATIO);
  const ratioCapH: number = Math.round(availH * PORTRAIT_EXPAND_MAX_AVAIL_RATIO);
  const panelGuardH: number = Math.floor(availH - PORTRAIT_EXPAND_MIN_PANEL_HEIGHT_VP);
  const targetH: number = Math.min(naturalH, aspectCapH, ratioCapH, panelGuardH);
  const spanVp: number = targetH - safeNormalH;
  if (spanVp < PORTRAIT_EXPAND_MIN_GAIN_VP) {
    return {
      eligible: false,
      normalH: safeNormalH,
      expandedH: safeNormalH,
      spanVp: 0
    };
  }
  return {
    eligible: true,
    normalH: safeNormalH,
    expandedH: targetH,
    spanVp: spanVp
  };
}

/** 根据当前可用边界、放大状态与实时拖拽高度，解算竖屏非收起态舞台精确高度（vp）。 */
export function resolvePortraitStageEffectiveHeight(
  bounds: PortraitStageExpandBounds,
  expanded: boolean,
  dragHeightVp: number
): number {
  if (!bounds.eligible) {
    return bounds.normalH;
  }
  if (Number.isFinite(dragHeightVp) && dragHeightVp > 0) {
    return Math.max(bounds.normalH, Math.min(bounds.expandedH, Math.round(dragHeightVp)));
  }
  return expanded ? bounds.expandedH : bounds.normalH;
}

/** 计算当前舞台高度对应的展开进度 [0, 1]，用于拉手箭头平滑旋转与动效衔接。 */
export function resolvePortraitExpandProgress(
  bounds: PortraitStageExpandBounds,
  currentStageH: number
): number {
  if (!bounds.eligible || bounds.spanVp <= 0 || !Number.isFinite(currentStageH)) {
    return 0;
  }
  const raw: number = (currentStageH - bounds.normalH) / bounds.spanVp;
  return Math.max(0, Math.min(1, raw));
}

/** 单帧拖拽高度解算（严格夹紧在 [normalH, expandedH] 安全区间并返回边界触底标记）。 */
export function resolvePortraitExpandDragStep(
  bounds: PortraitStageExpandBounds,
  startH: number,
  deltaY: number
): PortraitExpandDragStepResult {
  if (!bounds.eligible || bounds.spanVp <= 0) {
    return {
      stageH: bounds.normalH,
      progress: 0,
      hitMinBound: true,
      hitMaxBound: true
    };
  }
  const clampedStart: number = Number.isFinite(startH)
    ? Math.max(bounds.normalH, Math.min(bounds.expandedH, startH))
    : bounds.normalH;
  const safeDy: number = Number.isFinite(deltaY) ? deltaY : 0;
  // 0.5vp 亚像素量化：整数输入保持精确整数，同时消除高刷屏慢速拖拽时 1vp（~3px）阶梯微抖
  const rawH: number = Math.round((clampedStart + safeDy) * 2) / 2;
  const stageH: number = Math.max(bounds.normalH, Math.min(bounds.expandedH, rawH));
  return {
    stageH: stageH,
    progress: resolvePortraitExpandProgress(bounds, stageH),
    hitMinBound: rawH <= bounds.normalH,
    hitMaxBound: rawH >= bounds.expandedH
  };
}

/** 松手结算：综合位移比例与纵向轻拂速度决定最终落位（放大态或默认 16:9 态）。 */
export function resolvePortraitExpandDragFinish(
  bounds: PortraitStageExpandBounds,
  currentH: number,
  startH: number,
  velocityY: number,
  wasExpanded: boolean
): PortraitExpandDragFinishResult {
  if (!bounds.eligible || bounds.spanVp <= 0) {
    return {
      targetExpanded: false,
      changed: wasExpanded
    };
  }
  const safeCur: number = Number.isFinite(currentH)
    ? Math.max(bounds.normalH, Math.min(bounds.expandedH, currentH))
    : (wasExpanded ? bounds.expandedH : bounds.normalH);
  const safeStart: number = Number.isFinite(startH)
    ? Math.max(bounds.normalH, Math.min(bounds.expandedH, startH))
    : (wasExpanded ? bounds.expandedH : bounds.normalH);
  const safeVel: number = Number.isFinite(velocityY) ? velocityY : 0;
  const deltaH: number = safeCur - safeStart;
  const commitDist: number = Math.max(
    PORTRAIT_EXPAND_MIN_COMMIT_DELTA_VP,
    Math.round(bounds.spanVp * PORTRAIT_EXPAND_COMMIT_PROGRESS)
  );

  let targetExpanded: boolean = wasExpanded;
  if (safeVel >= PORTRAIT_EXPAND_FLING_VELOCITY_VP && deltaH >= PORTRAIT_EXPAND_FLING_MIN_DELTA_VP) {
    targetExpanded = true;
  } else if (safeVel <= -PORTRAIT_EXPAND_FLING_VELOCITY_VP && deltaH <= -PORTRAIT_EXPAND_FLING_MIN_DELTA_VP) {
    targetExpanded = false;
  } else if (!wasExpanded) {
    targetExpanded = (safeCur - bounds.normalH) >= commitDist;
  } else {
    targetExpanded = (bounds.expandedH - safeCur) < commitDist;
  }

  return {
    targetExpanded: targetExpanded,
    changed: targetExpanded !== wasExpanded
  };
}

/**
 * 底部信息区（简介 / 评论 / 推荐 / AI）触控方向仲裁：
 * - 横向滑动（切页签 / 横滑合集分 P）严格放行，绝不抢占；
 * - 默认 16:9 态且列表在顶部时向下拉 -> 捕获放大视频；
 * - 已放大态下向上滑 -> 优先捕获平滑收回视频至 16:9，再恢复列表常规浏览；
 * - 列表已向下滚动后在默认态下拉回顶 -> 放行正常滚动回顶，不中途误抢放大。
 */
export function shouldCapturePanelPullGesture(input: PanelPullCaptureInput): PanelPullCaptureAction {
  if (!input.eligible ||
    input.videoCollapsed ||
    input.anySheetOpen ||
    input.heroActive ||
    input.commentTextSelecting ||
    input.windowRotating ||
    input.orientationTransitioning ||
    input.inVideoCollapseCooldown) {
    return 'none';
  }
  const dx: number = Number.isFinite(input.deltaX) ? input.deltaX : 0;
  const dy: number = Number.isFinite(input.deltaY) ? input.deltaY : 0;
  const absX: number = Math.abs(dx);
  const absY: number = Math.abs(dy);
  if (absY < PORTRAIT_EXPAND_DRAG_DEADZONE_VP) {
    return 'none';
  }
  if (absY <= absX * 1.25) {
    return 'none';
  }
  if (input.allowBidirectionalWhileCompositing === true && input.activeListFromTop <= 4) {
    return dy > 0 ? 'expand' : 'collapse';
  }
  if (!input.isExpanded && dy > 0 && input.activeListFromTop <= 4) {
    return 'expand';
  }
  if (input.isExpanded && dy < 0) {
    return 'collapse';
  }
  return 'none';
}

/**
 * 判定当前竖屏/方形视频会话是否应在进入或首次获知画幅尺寸时默认展开至半屏：
 * - 需同时满足舞台具备展开资格（非全屏/非分栏/非双栏/非直播/非纯音频/下拉放大开关已开）且「默认展开半屏」开关已开；
 * - 单视频会话仅自动展开一次，且用户手动收起/展开或显式定位到某条通知评论（commentJump）时绝不强行抢回展开态。
 */
export function resolvePortraitAutoExpandOnEnter(input: PortraitAutoExpandInput): boolean {
  return input.eligible &&
    input.defaultExpandEnabled &&
    !input.alreadyAppliedInSession &&
    !input.userTouchedInSession &&
    !input.videoCollapsed &&
    !input.hasCommentJump &&
    input.holdDefaultStageForManualCover !== true;
}

/**
 * 纯函数计算指定舞台尺寸下的视频内容渲染框（与 `computeVideoRenderBox` 公式严格一致，零 SDK 依赖），
 * 供纯 GPU 合成变换解算拖拽缩放倍率，杜绝拖拽期逐帧改写 XComponent / ColorSurfaceView 布局宽高。
 */
export function computePortraitCompositorRenderBox(
  stageW: number,
  stageH: number,
  videoW: number,
  videoH: number,
  aspectMode: string
): PortraitCompositorRenderBox {
  const sw: number = Number.isFinite(stageW) && stageW > 1 ? stageW : 390;
  const sh: number = Number.isFinite(stageH) && stageH > 1 ? stageH : 220;
  if (aspectMode === 'stretch') {
    return { w: sw, h: sh };
  }
  let targetRatio: number = (Number.isFinite(videoW) && videoW > 0 && Number.isFinite(videoH) && videoH > 0)
    ? (videoW / videoH)
    : (16 / 9);
  if (aspectMode === '16:9') {
    targetRatio = 16 / 9;
  } else if (aspectMode === '4:3') {
    targetRatio = 4 / 3;
  } else if (aspectMode === '1:1') {
    targetRatio = 1.0;
  }
  const stageRatio: number = sw / sh;
  if (aspectMode === 'fill') {
    if (targetRatio > stageRatio) {
      return { w: Math.ceil(sh * targetRatio), h: sh };
    }
    return { w: sw, h: Math.ceil(sw / targetRatio) };
  }
  if (targetRatio > stageRatio) {
    return { w: sw, h: Math.max(1, Math.round(sw / targetRatio)) };
  }
  return { w: Math.max(1, Math.round(sh * targetRatio)), h: sh };
}

/**
 * 纯 GPU 零重排合成姿态解算器（拖拽期与松手弹簧落位期专用）：
 * - 舞台容器锁定为 `expandedH`，底部信息面板锁定为 `availH - normalH` 并以 `marginTop = -spanVp` 锚定在 16:9 线，
 *   两者主轴高度总和恰好等于 `availH`（零溢出、零重排、拖拽上滑不露底白、拖拽下滑不裁视频）；
 * - 拖拽与弹簧全程仅驱动 GPU `translateY`（面板 / 底部控条 / 居中控件 / 悬浮发评键）与 GPU `scale/translateY`（视频 Surface），
 *   彻底消除每帧 `Flex -> Swiper -> List -> Tabs` 全树重排、`XComponent/VPE` Surface 重建与 80+ 节点响应式风暴。
 */
export function resolvePortraitExpandCompositorPose(
  input: PortraitExpandCompositorInput
): PortraitExpandCompositorPose {
  if (!input.compositing || !input.bounds.eligible || input.bounds.spanVp <= 0) {
    return {
      active: false,
      visualStageH: input.bounds.normalH,
      stageLayoutH: 0,
      panelLayoutH: 0,
      panelMarginTop: 0,
      panelTranslateY: 0,
      fabTranslateY: 0,
      videoScaleX: 1,
      videoScaleY: 1,
      videoTranslateY: 0,
      bottomOverlayTranslateY: 0,
      centerOverlayTranslateY: 0,
      progress: 0
    };
  }
  const rawVis: number = Number.isFinite(input.visualStageH) && input.visualStageH > 0
    ? input.visualStageH
    : input.bounds.normalH;
  const clampedH: number = Math.max(input.bounds.normalH, Math.min(input.bounds.expandedH, rawVis));
  const safeAvailH: number = Number.isFinite(input.availH) && input.availH > input.bounds.normalH
    ? input.availH
    : (input.bounds.expandedH + PORTRAIT_EXPAND_MIN_PANEL_HEIGHT_VP);
  const panelLayoutH: number = Math.max(
    PORTRAIT_EXPAND_MIN_PANEL_HEIGHT_VP,
    Math.round(safeAvailH - input.bounds.normalH)
  );
  const panelShiftY: number = clampedH - input.bounds.normalH;
  const bottomOverlayTy: number = clampedH - input.bounds.expandedH;
  const centerOverlayTy: number = bottomOverlayTy * 0.5;
  const curBox: PortraitCompositorRenderBox = computePortraitCompositorRenderBox(
    input.stageW,
    clampedH,
    input.videoW,
    input.videoH,
    input.aspectMode
  );
  const safeAnchorW: number = Number.isFinite(input.anchorBoxW) && input.anchorBoxW > 1 ? input.anchorBoxW : curBox.w;
  const safeAnchorH: number = Number.isFinite(input.anchorBoxH) && input.anchorBoxH > 1 ? input.anchorBoxH : curBox.h;
  const videoScaleX: number = Math.max(0.1, Math.min(4.0, curBox.w / safeAnchorW));
  const videoScaleY: number = Math.max(0.1, Math.min(4.0, curBox.h / safeAnchorH));
  return {
    active: true,
    visualStageH: clampedH,
    stageLayoutH: input.bounds.expandedH,
    panelLayoutH: panelLayoutH,
    panelMarginTop: -input.bounds.spanVp,
    panelTranslateY: panelShiftY,
    fabTranslateY: panelShiftY === 0 ? 0 : -panelShiftY,
    videoScaleX: videoScaleX,
    videoScaleY: videoScaleY,
    videoTranslateY: centerOverlayTy === 0 ? 0 : centerOverlayTy,
    bottomOverlayTranslateY: bottomOverlayTy === 0 ? 0 : bottomOverlayTy,
    centerOverlayTranslateY: centerOverlayTy === 0 ? 0 : centerOverlayTy,
    progress: resolvePortraitExpandProgress(input.bounds, clampedH)
  };
}

/** 合成用户双指缩放/镜像/平移与竖屏展开纯 GPU 合成变换，确保放大/镜像态下拖拽仍严丝合缝。 */
export function composePortraitVideoTransform(
  videoScale: number,
  videoMirrored: boolean,
  videoPanX: number,
  videoPanY: number,
  pose: PortraitExpandCompositorPose
): ComposedPortraitVideoTransform {
  const safeScale: number = Number.isFinite(videoScale) && videoScale > 0 ? videoScale : 1;
  const safePanX: number = Number.isFinite(videoPanX) ? videoPanX : 0;
  const safePanY: number = Number.isFinite(videoPanY) ? videoPanY : 0;
  const signX: number = videoMirrored ? -1 : 1;
  if (!pose.active) {
    return {
      scaleX: signX * safeScale,
      scaleY: safeScale,
      translateX: safePanX,
      translateY: safePanY
    };
  }
  return {
    scaleX: signX * safeScale * pose.videoScaleX,
    scaleY: safeScale * pose.videoScaleY,
    translateX: safePanX * pose.videoScaleX,
    translateY: safePanY * pose.videoScaleY + pose.videoTranslateY
  };
}

/**
 * 计算竖屏可展开视频常驻锚定画框（固定锁定为展开态 `bounds.expandedH` 的全高清渲染框）：
 * - 在展开态、默认 16:9 态、跟手拖拽态与弹簧落位态全程保持 `XComponent`/`ColorSurfaceView` 物理宽高恒定，
 *   配合顶边锚定容器（`Alignment.Top`）杜绝落位与起手瞬间的 Native Surface 尺寸重配、HWC 图层闪切与上采样模糊。
 */
export function resolvePortraitAnchoredVideoBox(
  bounds: PortraitStageExpandBounds,
  stageW: number,
  videoW: number,
  videoH: number,
  aspectMode: string
): PortraitCompositorRenderBox | null {
  if (!bounds.eligible || bounds.spanVp <= 0 || bounds.expandedH <= 0) {
    return null;
  }
  return computePortraitCompositorRenderBox(stageW, bounds.expandedH, videoW, videoH, aspectMode);
}

/**
 * 统一解算顶边锚定（`Alignment.Top`）竖屏视频 Surface 在任意视觉舞台高度 `visualStageH ∈ [normalH, expandedH]`
 * 下的纯 GPU 变换（闲置展开 / 闲置 16:9 / 拖拽 / 弹簧落位共用同一连续公式）：
 * - 起手与落位边界前后 `layoutW/layoutH/scaleX/scaleY/translateX/translateY` 严格逐位相等（零跳变、零 Surface 重设）；
 * - `translateY = videoPanY + (visualStageH - anchorBox.h) * 0.5` 仅依赖视觉高度与锚定框高，彻底解耦 `Stage.height` 变化。
 */
export function resolvePortraitAnchoredVideoTransform(
  input: PortraitAnchoredVideoTransformInput
): PortraitAnchoredVideoTransform {
  const safeScale: number = Number.isFinite(input.videoScale) && input.videoScale > 0 ? input.videoScale : 1;
  const safePanX: number = Number.isFinite(input.videoPanX) ? input.videoPanX : 0;
  const safePanY: number = Number.isFinite(input.videoPanY) ? input.videoPanY : 0;
  const signX: number = input.videoMirrored ? -1 : 1;
  const anchorBox: PortraitCompositorRenderBox | null =
    (input.anchorBoxW !== undefined && input.anchorBoxH !== undefined &&
      Number.isFinite(input.anchorBoxW) && input.anchorBoxW > 1 &&
      Number.isFinite(input.anchorBoxH) && input.anchorBoxH > 1)
      ? { w: input.anchorBoxW, h: input.anchorBoxH }
      : resolvePortraitAnchoredVideoBox(input.bounds, input.stageW, input.videoW, input.videoH, input.aspectMode);
  if (!input.bounds.eligible || input.bounds.spanVp <= 0 || anchorBox === null) {
    const fallbackBox: PortraitCompositorRenderBox = computePortraitCompositorRenderBox(
      input.stageW,
      input.visualStageH,
      input.videoW,
      input.videoH,
      input.aspectMode
    );
    return {
      anchored: false,
      layoutW: fallbackBox.w,
      layoutH: fallbackBox.h,
      scaleX: signX * safeScale,
      scaleY: safeScale,
      translateX: safePanX,
      translateY: safePanY
    };
  }
  const rawVis: number = Number.isFinite(input.visualStageH) && input.visualStageH > 0
    ? input.visualStageH
    : input.bounds.normalH;
  const clampedH: number = Math.max(input.bounds.normalH, Math.min(input.bounds.expandedH, rawVis));
  const curBox: PortraitCompositorRenderBox = computePortraitCompositorRenderBox(
    input.stageW,
    clampedH,
    input.videoW,
    input.videoH,
    input.aspectMode
  );
  const ratioX: number = Math.max(0.1, Math.min(4.0, curBox.w / anchorBox.w));
  const ratioY: number = Math.max(0.1, Math.min(4.0, curBox.h / anchorBox.h));
  const centerShiftY: number = (clampedH - anchorBox.h) * 0.5;
  const translateY: number = centerShiftY === 0 ? safePanY : (safePanY + centerShiftY);
  return {
    anchored: true,
    layoutW: anchorBox.w,
    layoutH: anchorBox.h,
    scaleX: signX * safeScale * ratioX,
    scaleY: safeScale * ratioY,
    translateX: safePanX,
    translateY: translateY
  };
}

/** 弹簧落位前判定已处于目标高度的容差（vp），避免拖至端点松手后仍发起零位移 animateTo 导致长时间锁滚与延迟提交 */
export const PORTRAIT_EXPAND_SETTLE_EPSILON_VP: number = 0.5;

export interface ExplicitVideoTransformAnimInput {
  reduceMotion: boolean;
  windowRotating: boolean;
  orientationTransitioning: boolean;
  portraitExpandCompositing: boolean;
  navPushTransitionActive: boolean;
  videoCollapseCompositing?: boolean;
  fsCommentCompositing?: boolean;
}

/**
 * 判定离散视频缩放/复位/镜像变换是否应播放显式弹簧动画（#692 x #705 x #698）：
 * - 严禁对 `XComponent`/`ColorSurfaceView` 挂载隐式 `.animation(...)`，改由本纯规则显式门控，
 *   同时在竖屏半屏合成（`portraitExpandCompositing`）、视频收起/展开合成（`videoCollapseCompositing`）
 *   与横屏评论抽屉合成（`fsCommentCompositing`）期禁用，彻底杜绝布局提交瞬间触发额外缩放回弹闪屏。
 */
export function shouldAnimateExplicitVideoTransform(input: ExplicitVideoTransformAnimInput): boolean {
  return !input.reduceMotion &&
    !input.windowRotating &&
    !input.orientationTransitioning &&
    !input.portraitExpandCompositing &&
    input.videoCollapseCompositing !== true &&
    input.fsCommentCompositing !== true &&
    !input.navPushTransitionActive;
}

/**
 * 判定竖屏拖拽松手时当前合成高度是否已抵达目标端点，可直接 0ms 原子提交而无需发起零位移弹簧（#705）。
 */
export function shouldCommitPortraitExpandImmediately(
  compositing: boolean,
  currentDragH: number,
  targetH: number
): boolean {
  if (!compositing || !Number.isFinite(currentDragH) || currentDragH <= 0 || !Number.isFinite(targetH)) {
    return false;
  }
  return Math.abs(targetH - currentDragH) < PORTRAIT_EXPAND_SETTLE_EPSILON_VP;
}

export type PortraitExpandSettleMode =
  | 'animate_from_idle'
  | 'animate_from_compositing'
  | 'commit_immediate'
  | 'abort_immediate';

export interface PortraitExpandSettlePlanInput {
  eligible: boolean;
  spanVp: number;
  normalH: number;
  expandedH: number;
  targetExpanded: boolean;
  compositing: boolean;
  currentVisualH: number;
  animate: boolean;
  windowRotating: boolean;
  orientationTransitioning: boolean;
  reduceMotion: boolean;
}

export interface PortraitExpandSettlePlan {
  mode: PortraitExpandSettleMode;
  targetExpanded: boolean;
  startH: number;
  targetH: number;
}

/**
 * 统一决策竖屏展开/恢复的落位路径（零 SDK 依赖，可独立单测）：
 * - 当已处于纯 GPU 合成态且拖拽已抵达目标端点（|targetH - currentVisualH| < 0.5vp）时，
 *   返回 `commit_immediate` 立即零延迟原子提交，避免零位移 animateTo 空等 680ms 兜底定时器锁滚；
 * - 需过渡时区分空闲起手（先 0ms 锁定合成锚框再 animateTo）与拖拽中接续（直接从当前合成高度 animateTo 至目标）。
 */
export function resolvePortraitExpandSettlePlan(
  input: PortraitExpandSettlePlanInput
): PortraitExpandSettlePlan {
  const safeNormalH: number = Number.isFinite(input.normalH) && input.normalH > 80
    ? input.normalH
    : 220;
  const safeExpandedH: number = Number.isFinite(input.expandedH) && input.expandedH >= safeNormalH
    ? input.expandedH
    : safeNormalH;
  const targetExpanded: boolean = input.targetExpanded && input.eligible;
  if (!input.eligible || input.spanVp <= 0 || safeExpandedH <= safeNormalH) {
    return {
      mode: 'abort_immediate',
      targetExpanded: false,
      startH: safeNormalH,
      targetH: safeNormalH
    };
  }
  const targetH: number = targetExpanded ? safeExpandedH : safeNormalH;
  const fallbackStartH: number = targetExpanded ? safeNormalH : safeExpandedH;
  const rawStartH: number = Number.isFinite(input.currentVisualH) && input.currentVisualH > 0
    ? input.currentVisualH
    : fallbackStartH;
  const startH: number = Math.max(safeNormalH, Math.min(safeExpandedH, rawStartH));
  const canAnimate: boolean = input.animate &&
    !input.windowRotating &&
    !input.orientationTransitioning &&
    !input.reduceMotion;
  if (!canAnimate) {
    return {
      mode: 'abort_immediate',
      targetExpanded: targetExpanded,
      startH: startH,
      targetH: targetH
    };
  }
  if (Math.abs(targetH - startH) < PORTRAIT_EXPAND_SETTLE_EPSILON_VP) {
    return {
      mode: input.compositing ? 'commit_immediate' : 'abort_immediate',
      targetExpanded: targetExpanded,
      startH: startH,
      targetH: targetH
    };
  }
  return {
    mode: input.compositing ? 'animate_from_compositing' : 'animate_from_idle',
    targetExpanded: targetExpanded,
    startH: startH,
    targetH: targetH
  };
}

/** 弹簧落位兜底提交超时（ms）：覆盖优雅/均衡/快速三档物理弹簧尾段，防系统打断漏发 onFinish 导致合成态残留。 */
export function resolvePortraitExpandSettleFallbackMs(
  isFlagship: boolean,
  scaledBaseMs: number
): number {
  const safeMs: number = Number.isFinite(scaledBaseMs) && scaledBaseMs > 80 ? scaledBaseMs : 250;
  return Math.round(isFlagship ? (safeMs * 1.85 + 220) : (safeMs + 140));
}

/**
 * 按剩余位移比例与松手速度自适应计算竖屏展开/恢复的落位基准时长（ms），
 * 随后经 `Motion.scaleDuration` 适配优雅/均衡/快速三档速度，消除半程松手拖尾迟滞感。
 */
export function resolvePortraitExpandSettleBaseMs(
  fromH: number,
  toH: number,
  spanVp: number,
  velocityY: number = 0,
  fullDurationMs: number = 250
): number {
  const safeFull: number = Number.isFinite(fullDurationMs) && fullDurationMs > 80 ? fullDurationMs : 250;
  const safeSpan: number = Number.isFinite(spanVp) && spanVp > 1 ? spanVp : 1;
  const distRatio: number = (Number.isFinite(fromH) && Number.isFinite(toH))
    ? Math.max(0, Math.min(1, Math.abs(toH - fromH) / safeSpan))
    : 1;
  const absVel: number = Number.isFinite(velocityY) ? Math.abs(velocityY) : 0;
  const velBoost: number = absVel > PORTRAIT_EXPAND_FLING_VELOCITY_VP
    ? Math.min(0.22, ((absVel - PORTRAIT_EXPAND_FLING_VELOCITY_VP) / 1600) * 0.22)
    : 0;
  const raw: number = Math.round(safeFull * (0.48 + 0.52 * distRatio) * (1 - velBoost));
  return Math.max(115, Math.min(safeFull, raw));
}

/**
 * 解析竖屏半屏展开/恢复的临界阻尼落位曲线规格（零过冲 + 继承手指抬手速度）：
 * - 取代原欠阻尼 `sheetSpring(0.88)`（会在 `expandedH` 底部过冲扯出浅色亮缝或在 `normalH` 过冲盖压底边），
 *   采用 `dampingRatio = 0.99` 临界阻尼 `interpolatingSpring` 确保 0.00vp 过冲；
 * - 拖拽轻拂松手（`|velocityY| >= 80 vp/s` 且剩余行程 `>= 10vp`）无缝继承指尖释放速度，零速度断层；
 * - 经典档位零速点按保持 `smoothDecel` 确定时长曲线。
 */
export function resolvePortraitExpandSettleCurveSpec(
  fromH: number,
  toH: number,
  velocityY: number,
  spanVp: number,
  scaledDurationMs: number,
  animationSpeed: string = 'balanced',
  isFlagship: boolean = true
): PortraitExpandSettleCurveSpec {
  const safeDur: number = Number.isFinite(scaledDurationMs) && scaledDurationMs > 80
    ? Math.round(scaledDurationMs)
    : 250;
  const deltaH: number = (Number.isFinite(fromH) && Number.isFinite(toH)) ? (toH - fromH) : 0;
  const safeSpan: number = Number.isFinite(spanVp) && spanVp > 1 ? spanVp : 0;
  const safeVelY: number = Number.isFinite(velocityY) ? velocityY : 0;
  const remainingVp: number = Math.abs(deltaH);
  const stiffness: number = animationSpeed === 'fast'
    ? 660
    : (animationSpeed === 'elegant' ? 220 : 410);
  const damping: number = Math.round(2 * Math.sqrt(stiffness) * 0.99 * 10) / 10;
  const springFallbackMs: number = animationSpeed === 'fast'
    ? 380
    : (animationSpeed === 'elegant' ? 760 : 540);
  const hasFlickVel: boolean = Math.abs(safeVelY) >= 80 && remainingVp >= 10 && safeSpan > 1;
  if (hasFlickVel) {
    // 向下拖拽 velocityY > 0 对应 stageH 增大（deltaH > 0）；向上拖拽 velocityY < 0 对应 stageH 减小（deltaH < 0）
    const rawNorm: number = deltaH !== 0 ? (safeVelY / deltaH) : 0;
    const normVel: number = Number.isFinite(rawNorm) ? Math.max(0, Math.min(18, rawNorm)) : 0;
    return {
      useSpring: true,
      normalizedVelocity: normVel,
      stiffness: stiffness,
      damping: damping,
      durationMs: safeDur,
      fallbackMs: springFallbackMs
    };
  }
  if (isFlagship) {
    return {
      useSpring: true,
      normalizedVelocity: 0,
      stiffness: stiffness,
      damping: damping,
      durationMs: safeDur,
      fallbackMs: springFallbackMs
    };
  }
  return {
    useSpring: false,
    normalizedVelocity: 0,
    stiffness: 0,
    damping: 0,
    durationMs: safeDur,
    fallbackMs: resolvePortraitExpandSettleFallbackMs(false, safeDur)
  };
}

/**
 * 解算竖屏半屏展开合成态下首帧前封面图（`ImageFit.Contain`）的纯 GPU 居中缩放与位移：
 * - 同时兼容 16:9 横版封面（保持 scale = 1.0 仅随舞台视觉中心平顺移动）、16:10 封面与 9:16/3:4/1:1 竖版封面
 *   （随 `visualStageH` 等比缩放），根治未开播/暂停首帧态拖拽或点按拉手时 `ImageFit.Cover` 瞬间 2.38x 放大裁切与落位硬跳。
 */
export function resolvePortraitExpandCoverPose(
  compositing: boolean,
  bounds: PortraitStageExpandBounds,
  stageW: number,
  visualStageH: number,
  coverW: number,
  coverH: number
): PortraitExpandCoverPose {
  if (!compositing || !bounds.eligible || bounds.spanVp <= 0) {
    return { scale: 1, translateY: 0 };
  }
  const rawVis: number = Number.isFinite(visualStageH) && visualStageH > 0
    ? visualStageH
    : bounds.normalH;
  const clampedH: number = Math.max(bounds.normalH, Math.min(bounds.expandedH, rawVis));
  const ty: number = (clampedH - bounds.expandedH) * 0.5;
  if (!Number.isFinite(coverW) || !Number.isFinite(coverH) || coverW <= 0 || coverH <= 0) {
    return { scale: 1, translateY: ty === 0 ? 0 : ty };
  }
  const anchorBox: PortraitCompositorRenderBox = computePortraitCompositorRenderBox(
    stageW,
    bounds.expandedH,
    coverW,
    coverH,
    'fit'
  );
  const curBox: PortraitCompositorRenderBox = computePortraitCompositorRenderBox(
    stageW,
    clampedH,
    coverW,
    coverH,
    'fit'
  );
  const safeAnchorH: number = anchorBox.h > 1 ? anchorBox.h : 1;
  const scale: number = Math.max(0.1, Math.min(4.0, curBox.h / safeAnchorH));
  return {
    scale: scale,
    translateY: ty === 0 ? 0 : ty
  };
}

/**
 * 120Hz DisplaySync 拖拽舞台高度合批器（零 SDK 依赖，支持独立单测）：
 * 将单 VSync 内多次高频 TouchMove 合并为 1 次最新高度提交，同时始终保留端点精确值（`minH`/`maxH`）。
 */
export class PortraitExpandFrameCoalescer {
  private pending: boolean = false;
  private pendingH: number = 0;
  private lastCommitted: number = Number.NaN;
  private minBound: number = 0;
  private maxBound: number = 0;

  reset(initialH?: number, minH?: number, maxH?: number): void {
    this.pending = false;
    this.minBound = (minH !== undefined && Number.isFinite(minH)) ? minH : 0;
    this.maxBound = (maxH !== undefined && Number.isFinite(maxH)) ? maxH : 0;
    if (initialH !== undefined && Number.isFinite(initialH) && initialH > 0) {
      this.pendingH = initialH;
      this.lastCommitted = initialH;
    } else {
      this.pendingH = 0;
      this.lastCommitted = Number.NaN;
    }
  }

  private isEndpoint(h: number): boolean {
    return (this.minBound > 0 && Math.abs(h - this.minBound) < 0.01) ||
      (this.maxBound > 0 && Math.abs(h - this.maxBound) < 0.01);
  }

  queue(stageH: number): boolean {
    if (!Number.isFinite(stageH) || stageH <= 0) {
      return false;
    }
    this.pendingH = stageH;
    if (!Number.isFinite(this.lastCommitted) ||
      Math.abs(stageH - this.lastCommitted) >= 0.25 ||
      (this.isEndpoint(stageH) && stageH !== this.lastCommitted)) {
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
    const next: number = this.pendingH;
    this.pending = false;
    if (Number.isFinite(this.lastCommitted) &&
      Math.abs(next - this.lastCommitted) < 0.25 &&
      !this.isEndpoint(next)) {
      return null;
    }
    this.lastCommitted = next;
    return next;
  }
}

const EMPTY_EXPAND_BOUNDS: PortraitStageExpandBounds = {
  eligible: false,
  normalH: 220,
  expandedH: 220,
  spanVp: 0
};

const INACTIVE_COMPOSITOR_POSE: PortraitExpandCompositorPose = {
  active: false,
  visualStageH: 220,
  stageLayoutH: 0,
  panelLayoutH: 0,
  panelMarginTop: 0,
  panelTranslateY: 0,
  fabTranslateY: 0,
  videoScaleX: 1,
  videoScaleY: 1,
  videoTranslateY: 0,
  bottomOverlayTranslateY: 0,
  centerOverlayTranslateY: 0,
  progress: 0
};

/**
 * 播放页竖屏半屏展开宿主状态与纯 GPU 合成快照控制器（零 SDK 依赖，独立于大宿主 `PlayerPage` 维护并可完整单测）：
 * - 集中管理单视频会话自动展开一次标志、用户手动介入保护、Hero 转场延迟展开队列与动画代次防串台；
 * - 冻结拖拽/弹簧期舞台与面板几何快照并按帧缓存 `PortraitExpandCompositorPose`，消除单帧多次属性求值的重复分配。
 */
export class PortraitExpandHostState {
  compBounds: PortraitStageExpandBounds = EMPTY_EXPAND_BOUNDS;
  compAnchorBox: PortraitCompositorRenderBox = { w: 390, h: 220 };
  compStageW: number = 390;
  compAvailH: number = 844;
  animSeq: number = 0;
  autoExpandApplied: boolean = false;
  userTouched: boolean = false;
  pendingAutoExpandAfterHero: boolean = false;
  activePanelDragBounds: PortraitStageExpandBounds | null = null;

  private cachedBounds: PortraitStageExpandBounds = EMPTY_EXPAND_BOUNDS;
  private memoVisualH: number = Number.NaN;
  private memoVideoW: number = -1;
  private memoVideoH: number = -1;
  private memoAspect: string = '';
  private memoBoundsRef: PortraitStageExpandBounds = EMPTY_EXPAND_BOUNDS;
  private memoPose: PortraitExpandCompositorPose = INACTIVE_COMPOSITOR_POSE;
  private memoATBounds: PortraitStageExpandBounds = EMPTY_EXPAND_BOUNDS;
  private memoATStageW: number = -1;
  private memoATVisH: number = Number.NaN;
  private memoATVideoW: number = -1;
  private memoATVideoH: number = -1;
  private memoATAspect: string = '';
  private memoATScale: number = Number.NaN;
  private memoATMirrored: boolean = false;
  private memoATPanX: number = Number.NaN;
  private memoATPanY: number = Number.NaN;
  private memoATAnchorW: number = -1;
  private memoATAnchorH: number = -1;
  private memoATResult: ComposedPortraitVideoTransform = { scaleX: 1, scaleY: 1, translateX: 0, translateY: 0 };
  private settleActive: boolean = false;
  private settleStartMs: number = 0;
  private settleDurationMs: number = 220;
  private settleFromH: number = 220;
  private settleTargetH: number = 220;

  stableBounds(next: PortraitStageExpandBounds): PortraitStageExpandBounds {
    const c: PortraitStageExpandBounds = this.cachedBounds;
    if (c.eligible !== next.eligible || c.normalH !== next.normalH || c.expandedH !== next.expandedH || c.spanVp !== next.spanVp) {
      this.cachedBounds = next;
    }
    return this.cachedBounds;
  }

  captureCompositor(
    alreadyCompositing: boolean,
    bounds: PortraitStageExpandBounds,
    stageW: number,
    totalH: number,
    topInset: number,
    anchorBox: PortraitCompositorRenderBox
  ): number {
    this.animSeq += 1;
    if (!alreadyCompositing) {
      this.compBounds = bounds;
      this.compStageW = stageW > 100 ? stageW : 390;
      const safeTotalH: number = totalH > 100 ? totalH : 844;
      const safeTop: number = topInset >= 0 ? topInset : 0;
      this.compAvailH = Math.max(bounds.expandedH + PORTRAIT_EXPAND_MIN_PANEL_HEIGHT_VP, safeTotalH - safeTop);
      this.compAnchorBox = { w: anchorBox.w, h: anchorBox.h };
      this.memoVisualH = Number.NaN;
    }
    return this.animSeq;
  }

  nextAnimSeq(): number {
    this.animSeq += 1;
    return this.animSeq;
  }

  markSettleStart(nowMs: number, durationMs: number, fromH: number, targetH: number): void {
    this.settleActive = true;
    this.settleStartMs = nowMs;
    this.settleDurationMs = Number.isFinite(durationMs) && durationMs > 40 ? durationMs : 220;
    this.settleFromH = Number.isFinite(fromH) && fromH > 0 ? fromH : this.compBounds.normalH;
    this.settleTargetH = Number.isFinite(targetH) && targetH > 0 ? targetH : this.compBounds.normalH;
  }

  clearSettleTracking(): void {
    this.settleActive = false;
  }

  /**
   * 估算在途落位弹簧/减速动画当前视觉舞台高度，供用户半途按住面板或拉手接管拖拽时无缝停驻，
   * 消除此前直接读终态 `portraitExpandDragH` 导致瞬间跳至目标端点的闪断。
   */
  estimateInFlightHeight(nowMs: number): number {
    const minH: number = this.compBounds.normalH;
    const maxH: number = this.compBounds.expandedH >= minH ? this.compBounds.expandedH : minH;
    if (!this.settleActive || this.settleDurationMs <= 0) {
      return Math.max(minH, Math.min(maxH, this.settleTargetH));
    }
    const elapsed: number = nowMs - this.settleStartMs;
    if (elapsed <= 0) {
      return Math.max(minH, Math.min(maxH, this.settleFromH));
    }
    if (elapsed >= this.settleDurationMs) {
      return Math.max(minH, Math.min(maxH, this.settleTargetH));
    }
    const t: number = elapsed / this.settleDurationMs;
    const inv: number = 1 - t;
    const eased: number = 1 - inv * inv * inv;
    const est: number = this.settleFromH + (this.settleTargetH - this.settleFromH) * eased;
    return Math.max(minH, Math.min(maxH, Math.round(est * 2) / 2));
  }

  poseFor(
    compositing: boolean,
    visualStageH: number,
    videoW: number,
    videoH: number,
    aspectMode: string
  ): PortraitExpandCompositorPose {
    if (!compositing || !this.compBounds.eligible || this.compBounds.spanVp <= 0) {
      return INACTIVE_COMPOSITOR_POSE;
    }
    if (this.memoBoundsRef === this.compBounds &&
      this.memoVisualH === visualStageH &&
      this.memoVideoW === videoW &&
      this.memoVideoH === videoH &&
      this.memoAspect === aspectMode) {
      return this.memoPose;
    }
    const pose: PortraitExpandCompositorPose = resolvePortraitExpandCompositorPose({
      compositing: true,
      bounds: this.compBounds,
      availH: this.compAvailH,
      stageW: this.compStageW,
      visualStageH: visualStageH,
      anchorBoxW: this.compAnchorBox.w,
      anchorBoxH: this.compAnchorBox.h,
      videoW: videoW,
      videoH: videoH,
      aspectMode: aspectMode
    });
    this.memoBoundsRef = this.compBounds;
    this.memoVisualH = visualStageH;
    this.memoVideoW = videoW;
    this.memoVideoH = videoH;
    this.memoAspect = aspectMode;
    this.memoPose = pose;
    return pose;
  }

  anchoredTransformFor(
    bounds: PortraitStageExpandBounds,
    stageW: number,
    visualStageH: number,
    videoW: number,
    videoH: number,
    aspectMode: string,
    videoScale: number,
    videoMirrored: boolean,
    videoPanX: number,
    videoPanY: number,
    anchorW: number,
    anchorH: number
  ): ComposedPortraitVideoTransform {
    if (this.memoATBounds === bounds &&
      this.memoATStageW === stageW &&
      this.memoATVisH === visualStageH &&
      this.memoATVideoW === videoW &&
      this.memoATVideoH === videoH &&
      this.memoATAspect === aspectMode &&
      this.memoATScale === videoScale &&
      this.memoATMirrored === videoMirrored &&
      this.memoATPanX === videoPanX &&
      this.memoATPanY === videoPanY &&
      this.memoATAnchorW === anchorW &&
      this.memoATAnchorH === anchorH) {
      return this.memoATResult;
    }
    const res: PortraitAnchoredVideoTransform = resolvePortraitAnchoredVideoTransform({
      bounds: bounds,
      stageW: stageW,
      visualStageH: visualStageH,
      videoW: videoW,
      videoH: videoH,
      aspectMode: aspectMode,
      videoScale: videoScale,
      videoMirrored: videoMirrored,
      videoPanX: videoPanX,
      videoPanY: videoPanY,
      anchorBoxW: anchorW > 1 ? anchorW : undefined,
      anchorBoxH: anchorH > 1 ? anchorH : undefined
    });
    const out: ComposedPortraitVideoTransform = {
      scaleX: res.scaleX,
      scaleY: res.scaleY,
      translateX: res.translateX,
      translateY: res.translateY
    };
    this.memoATBounds = bounds;
    this.memoATStageW = stageW;
    this.memoATVisH = visualStageH;
    this.memoATVideoW = videoW;
    this.memoATVideoH = videoH;
    this.memoATAspect = aspectMode;
    this.memoATScale = videoScale;
    this.memoATMirrored = videoMirrored;
    this.memoATPanX = videoPanX;
    this.memoATPanY = videoPanY;
    this.memoATAnchorW = anchorW;
    this.memoATAnchorH = anchorH;
    this.memoATResult = out;
    return out;
  }

  panelLayoutHeight(): number {
    return Math.max(PORTRAIT_EXPAND_MIN_PANEL_HEIGHT_VP, Math.round(this.compAvailH - this.compBounds.normalH));
  }

  resetSession(): void {
    this.autoExpandApplied = false;
    this.userTouched = false;
    this.pendingAutoExpandAfterHero = false;
    this.activePanelDragBounds = null;
    this.settleActive = false;
  }
}

/**
 * 视频画面中区 1/3 向下滑是否应衔接为「下拉放大竖屏舞台」：
 * 仅在默认 `up_enter`（中区上滑进全屏，此时中区下滑原本为空操作）且处于未放大竖屏态时激活，
 * 绝不与 PiliPlus `down_enter` / `down_enter_up_exit`（中区下滑进全屏）或 `off` 冲突。
 */
export function canCenterVideoSwipeExpandPortraitStage(input: CenterVideoExpandInput): boolean {
  return input.eligible &&
    !input.isFullscreen &&
    !input.videoCollapsed &&
    !input.isExpanded &&
    input.centerSwipeFullscreen === 'up_enter';
}

/**
 * 底部信息区下拉放大 / 上滑恢复的瞬态触控跟踪器（零 SDK 依赖，可独立单测）：
 * 集中收敛坐标、速度、方向锁、边界触感与冷却窗，避免在 2 万行 PlayerPage 中散落大量私有拖拽字段。
 */
export class PortraitExpandDragTracker {
  private touchActive: boolean = false;
  private startX: number = 0;
  private startY: number = 0;
  private startFromTop: number = 0;
  private startStageH: number = 0;
  private dragAnchorY: number = 0;
  private lastY: number = 0;
  private lastTs: number = 0;
  private velocityY: number = 0;
  private lockedMode: '' | 'drag' | 'scroll' = '';
  private currentDragH: number = -1;
  private lastHitMin: boolean = false;
  private lastHitMax: boolean = false;
  private lastDragEndedAt: number = 0;
  private lastStateChangedAt: number = 0;
  private stageStartH: number = 220;
  private stageStartOffsetY: number = 0;
  private stageLastHitMin: boolean = false;
  private stageLastHitMax: boolean = false;

  beginVideoStageDrag(currentStageH: number, offsetY: number): void {
    this.resetDrag();
    this.stageStartH = Number.isFinite(currentStageH) ? currentStageH : 220;
    this.stageStartOffsetY = Number.isFinite(offsetY) ? offsetY : 0;
    this.stageLastHitMin = true;
    this.stageLastHitMax = false;
    this.currentDragH = this.stageStartH;
  }

  updateVideoStageDrag(bounds: PortraitStageExpandBounds, offsetY: number): PanelTouchMoveOutcome {
    const step: PortraitExpandDragStepResult = resolvePortraitExpandDragStep(
      bounds,
      this.stageStartH,
      (Number.isFinite(offsetY) ? offsetY : this.stageStartOffsetY) - this.stageStartOffsetY
    );
    const shouldTickHaptic: boolean =
      (step.hitMinBound && !this.stageLastHitMin) ||
      (step.hitMaxBound && !this.stageLastHitMax);
    this.stageLastHitMin = step.hitMinBound;
    this.stageLastHitMax = step.hitMaxBound;
    this.currentDragH = step.stageH;
    return {
      captured: true,
      justStarted: false,
      stageH: step.stageH,
      progress: step.progress,
      shouldTickHaptic: shouldTickHaptic
    };
  }

  finishVideoStageDrag(
    bounds: PortraitStageExpandBounds,
    velocityY: number,
    nowMs: number
  ): PortraitExpandDragFinishResult {
    const curH: number = this.currentDragH > 0 ? this.currentDragH : this.stageStartH;
    const fin: PortraitExpandDragFinishResult = resolvePortraitExpandDragFinish(
      bounds,
      curH,
      this.stageStartH,
      velocityY,
      false
    );
    this.currentDragH = -1;
    this.lastDragEndedAt = nowMs;
    if (fin.changed) {
      this.lastStateChangedAt = nowMs;
    }
    return fin;
  }

  isDragging(): boolean {
    return this.lockedMode === 'drag';
  }

  getCurrentDragH(): number {
    return this.currentDragH;
  }

  markStateChanged(nowMs: number): void {
    this.lastStateChangedAt = nowMs;
  }

  isInPostDragFlingGuard(nowMs: number): boolean {
    return this.lastDragEndedAt > 0 &&
      nowMs >= this.lastDragEndedAt &&
      (nowMs - this.lastDragEndedAt) < PORTRAIT_EXPAND_POST_DRAG_FLING_GUARD_MS;
  }

  isInCommentCollapseCooldown(nowMs: number): boolean {
    return this.lastStateChangedAt > 0 &&
      nowMs >= this.lastStateChangedAt &&
      (nowMs - this.lastStateChangedAt) < PORTRAIT_EXPAND_COMMENT_COLLAPSE_COOLDOWN_MS;
  }

  onTouchDown(windowX: number, windowY: number, activeListFromTop: number, currentStageH: number, nowMs: number): void {
    this.touchActive = true;
    this.startX = Number.isFinite(windowX) ? windowX : 0;
    this.startY = Number.isFinite(windowY) ? windowY : 0;
    this.startFromTop = Number.isFinite(activeListFromTop) ? activeListFromTop : 0;
    this.startStageH = Number.isFinite(currentStageH) ? currentStageH : 0;
    this.dragAnchorY = this.startY;
    this.lastY = this.startY;
    this.lastTs = nowMs;
    this.velocityY = 0;
    this.lockedMode = '';
    this.currentDragH = -1;
    this.lastHitMin = false;
    this.lastHitMax = false;
  }

  onTouchMove(
    windowX: number,
    windowY: number,
    nowMs: number,
    bounds: PortraitStageExpandBounds,
    isExpanded: boolean,
    videoCollapsed: boolean,
    anySheetOpen: boolean,
    heroActive: boolean,
    commentTextSelecting: boolean,
    windowRotating: boolean,
    orientationTransitioning: boolean,
    inVideoCollapseCooldown: boolean,
    allowBidirectionalWhileCompositing: boolean = false
  ): PanelTouchMoveOutcome {
    if (!this.touchActive || this.lockedMode === 'scroll') {
      return { captured: false, justStarted: false, stageH: -1, progress: 0, shouldTickHaptic: false };
    }
    const curX: number = Number.isFinite(windowX) ? windowX : this.startX;
    const curY: number = Number.isFinite(windowY) ? windowY : this.startY;
    const dtMs: number = nowMs - this.lastTs;
    if (dtMs > 0 && dtMs <= 250) {
      const instVel: number = ((curY - this.lastY) * 1000) / dtMs;
      this.velocityY = this.velocityY === 0 ? instVel : (this.velocityY * 0.35 + instVel * 0.65);
    }
    this.lastY = curY;
    this.lastTs = nowMs;

    let justStarted: boolean = false;
    if (this.lockedMode === '') {
      const dx: number = curX - this.startX;
      const dy: number = curY - this.startY;
      const absX: number = Math.abs(dx);
      const absY: number = Math.abs(dy);
      if (absX < PORTRAIT_EXPAND_DRAG_DEADZONE_VP && absY < PORTRAIT_EXPAND_DRAG_DEADZONE_VP) {
        return { captured: false, justStarted: false, stageH: -1, progress: 0, shouldTickHaptic: false };
      }
      const action: PanelPullCaptureAction = shouldCapturePanelPullGesture({
        eligible: bounds.eligible,
        videoCollapsed: videoCollapsed,
        isExpanded: isExpanded,
        activeListFromTop: this.startFromTop,
        deltaX: dx,
        deltaY: dy,
        anySheetOpen: anySheetOpen,
        heroActive: heroActive,
        commentTextSelecting: commentTextSelecting,
        windowRotating: windowRotating,
        orientationTransitioning: orientationTransitioning,
        inVideoCollapseCooldown: inVideoCollapseCooldown,
        allowBidirectionalWhileCompositing: allowBidirectionalWhileCompositing
      });
      if (action === 'none') {
        this.lockedMode = 'scroll';
        return { captured: false, justStarted: false, stageH: -1, progress: 0, shouldTickHaptic: false };
      }
      this.lockedMode = 'drag';
      this.dragAnchorY = this.startY + (action === 'expand' ? PORTRAIT_EXPAND_DRAG_DEADZONE_VP : -PORTRAIT_EXPAND_DRAG_DEADZONE_VP);
      this.lastHitMin = this.startStageH <= bounds.normalH + 0.5;
      this.lastHitMax = this.startStageH >= bounds.expandedH - 0.5;
      justStarted = true;
    }

    const step: PortraitExpandDragStepResult = resolvePortraitExpandDragStep(
      bounds,
      this.startStageH,
      curY - this.dragAnchorY
    );
    const shouldTickHaptic: boolean =
      (step.hitMinBound && !this.lastHitMin) ||
      (step.hitMaxBound && !this.lastHitMax);
    this.lastHitMin = step.hitMinBound;
    this.lastHitMax = step.hitMaxBound;
    this.currentDragH = step.stageH;
    return {
      captured: true,
      justStarted: justStarted,
      stageH: step.stageH,
      progress: step.progress,
      shouldTickHaptic: shouldTickHaptic
    };
  }

  onTouchEnd(
    bounds: PortraitStageExpandBounds,
    wasExpanded: boolean,
    cancelled: boolean,
    nowMs: number
  ): PanelTouchEndOutcome {
    const wasDragging: boolean = this.lockedMode === 'drag';
    const curH: number = this.currentDragH > 0 ? this.currentDragH : this.startStageH;
    const startH: number = this.startStageH;
    const velY: number = (this.lastTs > 0 && nowMs >= this.lastTs && (nowMs - this.lastTs) > PORTRAIT_EXPAND_VELOCITY_STALE_MS)
      ? 0
      : this.velocityY;
    this.touchActive = false;
    this.lockedMode = '';
    this.currentDragH = -1;
    this.velocityY = 0;
    this.lastHitMin = false;
    this.lastHitMax = false;
    if (!wasDragging) {
      return { wasDragging: false, targetExpanded: wasExpanded, changed: false, velocityY: 0 };
    }
    this.lastDragEndedAt = nowMs;
    if (cancelled) {
      return { wasDragging: true, targetExpanded: wasExpanded, changed: false, velocityY: 0 };
    }
    const fin: PortraitExpandDragFinishResult = resolvePortraitExpandDragFinish(
      bounds,
      curH,
      startH,
      velY,
      wasExpanded
    );
    if (fin.changed) {
      this.lastStateChangedAt = nowMs;
    }
    return {
      wasDragging: true,
      targetExpanded: fin.targetExpanded,
      changed: fin.changed,
      velocityY: velY
    };
  }

  /**
   * 拖拽进行中、纯 GPU 合成落位中或余滑保护窗内的 O(1) 零 IPC 快路径锁滚判定，
   * 避免高频 `onWillScroll` 反复查询 `scroller.currentOffset()` 与 `layoutVp()`。
   */
  shouldFastBlockListScroll(compositing: boolean, nowMs: number): boolean {
    return this.lockedMode === 'drag' || compositing || this.isInPostDragFlingGuard(nowMs);
  }

  /**
   * 判定底部可滚列表的 `onWillScroll` 是否应消费 0 位移（`{ offsetRemain: 0 }`）：
   * - 舞台拖拽进行中及松手后 150ms 余滑保护窗内恒锁定列表，杜绝拖拽同时回弹/惯性串动；
   * - 死区前首几像素拖拽（顶边下拉准备放大 / 放大态上滑准备收回）预先抑制列表越界回弹，保证 1:1 零抖动跟手。
   */
  shouldBlockListScroll(input: PanelScrollBlockInput): boolean {
    if (this.lockedMode === 'drag' || this.isInPostDragFlingGuard(input.nowMs)) {
      return true;
    }
    if (!input.eligible || input.videoCollapsed || !input.isUserDrag) {
      return false;
    }
    if (!input.isExpanded && input.scrollOffset < -0.25 && input.activeListFromTop <= 2) {
      return true;
    }
    if (input.isExpanded && input.scrollOffset > 0.25) {
      return true;
    }
    return false;
  }

  resetDrag(): void {
    this.touchActive = false;
    this.lockedMode = '';
    this.currentDragH = -1;
    this.velocityY = 0;
    this.lastHitMin = false;
    this.lastHitMax = false;
  }

  resetAll(): void {
    this.resetDrag();
    this.lastDragEndedAt = 0;
    this.lastStateChangedAt = 0;
  }
}
