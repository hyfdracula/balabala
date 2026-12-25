/**
 * 竖屏视频页面下拉放大视频区域（对标官方 B 站竖屏详情页交互）纯逻辑引擎：
 * - 零 HarmonyOS SDK / ArkUI 依赖，可直接在 Node 回归单测覆盖多端几何、手势仲裁、速度提交与滚动锁闭；
 * - 严格保持默认进入态仍为既有 16:9 舞台高度，仅在竖屏/方形视频非全屏单栏状态下支持下拉平滑放大与上滑平滑恢复。
 */

/** 设置开关「竖屏视频下拉放大舞台」默认值（默认开启，不改动进页初始 16:9 布局与既有手势） */
export const PORTRAIT_VIDEO_PULL_EXPAND_DEFAULT: boolean = true;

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
  const rawH: number = Math.round(clampedStart + safeDy);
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
  if (!input.isExpanded && dy > 0 && input.activeListFromTop <= 4) {
    return 'expand';
  }
  if (input.isExpanded && dy < 0) {
    return 'collapse';
  }
  return 'none';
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
    inVideoCollapseCooldown: boolean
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
        inVideoCollapseCooldown: inVideoCollapseCooldown
      });
      if (action === 'none') {
        this.lockedMode = 'scroll';
        return { captured: false, justStarted: false, stageH: -1, progress: 0, shouldTickHaptic: false };
      }
      this.lockedMode = 'drag';
      this.dragAnchorY = this.startY + (action === 'expand' ? PORTRAIT_EXPAND_DRAG_DEADZONE_VP : -PORTRAIT_EXPAND_DRAG_DEADZONE_VP);
      this.lastHitMin = !isExpanded;
      this.lastHitMax = isExpanded;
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
    const velY: number = this.velocityY;
    this.touchActive = false;
    this.lockedMode = '';
    this.currentDragH = -1;
    this.velocityY = 0;
    this.lastHitMin = false;
    this.lastHitMax = false;
    if (!wasDragging) {
      return { wasDragging: false, targetExpanded: wasExpanded, changed: false };
    }
    this.lastDragEndedAt = nowMs;
    if (cancelled) {
      return { wasDragging: true, targetExpanded: wasExpanded, changed: false };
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
      changed: fin.changed
    };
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
