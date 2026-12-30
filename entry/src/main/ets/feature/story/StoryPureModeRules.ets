/**
 * Story 竖屏连刷「纯净沉浸模式体验优化」纯逻辑规则模块（零 HarmonyOS SDK / PrefsStore 依赖，支持 Node 单测直跑）：
 * - 开关纯净模式静默无弹窗提示块（依赖画面控件隐显与轻触觉震动完成即时反馈，避免打断沉浸观感）；
 * - 纯净模式下参考 B 站原生竖屏模式保留底部极简可拖动进度条，与全局「播放进度条显示」(`hidePlayerProgressBar` /
 *   `hiddenBottomProgress`) 及「竖屏全屏进度条位置」(`portraitFsProgressPos`) 保持契约统一；
 * - 统一计算底部进度条多端几何布局（直板手机 / 物理大圆角内缩 / Pura X 超短外屏 / 折叠屏 / 平板 / 多窗）、
 *   弹幕/字幕/空降胶囊底部避让预留高度与时间轴刷新节流间隔。
 */

export interface StoryPureProgressBarVisibilityInput {
  isCurrentSlide: boolean;
  pureImmersiveMode: boolean;
  screenLocked: boolean;
  hidePlayerProgressBar: boolean;
  hiddenBottomProgress: boolean;
  heroPopFrozen: boolean;
  durationMs: number;
}

export interface StoryPureProgressBarLayoutInput {
  stageW: number;
  stageH: number;
  bottomInset: number;
  screenCornerBL: number;
  screenCornerBR: number;
  isMultiWindow: boolean;
  portraitFsProgressPos: string;
  compactViewport: boolean;
  ultraShortViewport: boolean;
}

export interface StoryPureProgressBarLayout {
  barHeightVp: number;
  bottomPadVp: number;
  leftPadVp: number;
  rightPadVp: number;
  idleTrackThicknessVp: number;
  draggingTrackThicknessVp: number;
  idleThumbSizeVp: number;
  draggingThumbSizeVp: number;
  occupiedBottomVp: number;
}

/**
 * 解析 Story 开关纯净沉浸模式时的 Toast 提示文案：
 * - 无论进入还是退出纯净模式均返回空字符串（不弹出提示块），避免遮挡与打断观感；
 * - 保留签名参数以供上层单一入口收口（触觉反馈与控件显隐即构成即时反馈）。
 */
export function storyResolvePureModeToggleToast(
  _entering: boolean,
  _storyTapMode: string,
  _storyTwoFingerImmersive: boolean
): string {
  return '';
}

/**
 * 判定 Story 纯净沉浸模式下是否应展示底部极简进度条：
 * - 仅当前滑块处于纯净模式、未防误触锁屏、未处于退场冻结、媒体总时长有效时生效；
 * - 遵循全局「播放进度条显示」三档契约：
 *   - `always`（默认，`hidePlayerProgressBar=false && hiddenBottomProgress=true`）-> 保留底部极简进度条；
 *   - `controls_only`（`hiddenBottomProgress=false`）或 `hidden`（`hidePlayerProgressBar=true`）-> 隐藏，尊重老用户全无进度条偏好。
 */
export function storyShouldShowPureProgressBar(input: StoryPureProgressBarVisibilityInput): boolean {
  if (!input.isCurrentSlide || !input.pureImmersiveMode || input.screenLocked || input.heroPopFrozen) {
    return false;
  }
  if (input.hidePlayerProgressBar || !input.hiddenBottomProgress) {
    return false;
  }
  return Number.isFinite(input.durationMs) && input.durationMs > 0;
}

/**
 * 根据屏幕底部物理圆角半径与进度条轨道距底边高度计算防裁切水平内缩距离（vp，对齐 SafeArea.cornerHorizontalInsetVp）：
 * - 自由多窗或无圆角时返回 0；
 * - 受舞台宽度 14% 与 48vp 双上限夹紧，防止极窄外屏过度压缩进度条有效拖动长度。
 */
export function storyComputePureProgressCornerInsetVp(
  cornerRadiusVp: number,
  distanceFromBottomVp: number,
  stageW: number,
  isMultiWindow: boolean
): number {
  if (isMultiWindow || !Number.isFinite(cornerRadiusVp) || cornerRadiusVp <= 0) {
    return 0;
  }
  const safeW: number = Number.isFinite(stageW) && stageW > 100 ? stageW : 390;
  const h: number = Math.max(0, Number.isFinite(distanceFromBottomVp) ? distanceFromBottomVp : 0);
  if (h >= cornerRadiusVp) {
    return 0;
  }
  let raw: number = 0;
  if (h <= 0.5) {
    raw = Math.ceil(cornerRadiusVp) + 2;
  } else {
    const dy: number = cornerRadiusVp - h;
    const circleInset: number = cornerRadiusVp - Math.sqrt(Math.max(0, cornerRadiusVp * cornerRadiusVp - dy * dy));
    raw = Math.min(Math.ceil(cornerRadiusVp) + 2, Math.ceil(circleInset * 1.15) + 2);
  }
  const maxInset: number = Math.min(48, Math.max(0, Math.floor(safeW * 0.14)));
  return Math.min(maxInset, raw);
}

/**
 * 计算 Story 纯净模式底部极简进度条的精确几何参数：
 * - 常规态紧贴底部手势安全区上方轻盈排布，留足 22~24vp 可拖动触控带而不触发系统底边上滑返回桌面；
 * - 支持「竖屏全屏进度条位置 = 避让安全区 (`safe`)」向上抬升至完整 `bottomInset` 之上；
 * - 左右内边距自动兼顾物理大圆角避让与常规呼吸留白，适配直板/折叠/Pura X 外屏/平板。
 */
export function storyComputePureProgressBarLayout(input: StoryPureProgressBarLayoutInput): StoryPureProgressBarLayout {
  const safeW: number = Number.isFinite(input.stageW) && input.stageW > 100 ? input.stageW : 390;
  const safeBottom: number = Number.isFinite(input.bottomInset) && input.bottomInset > 0
    ? Math.min(60, input.bottomInset)
    : 0;
  const barHeightVp: number = input.ultraShortViewport ? 22 : 24;
  const safeMode: boolean = input.portraitFsProgressPos === 'safe';

  let bottomPadVp: number = 0;
  if (input.ultraShortViewport) {
    bottomPadVp = safeMode ? Math.max(6, Math.round(safeBottom + 2)) : Math.max(4, Math.round(safeBottom * 0.5));
  } else if (input.compactViewport) {
    bottomPadVp = safeMode ? Math.max(8, Math.round(safeBottom + 2)) : Math.max(6, Math.round(safeBottom * 0.6));
  } else {
    bottomPadVp = safeMode ? Math.max(12, Math.round(safeBottom + 4)) : Math.max(10, Math.round(safeBottom * 0.7));
  }

  const trackCenterFromBottom: number = bottomPadVp + barHeightVp * 0.5;
  const baseSidePad: number = input.ultraShortViewport ? 12 : 16;
  const cornerL: number = storyComputePureProgressCornerInsetVp(
    input.screenCornerBL,
    trackCenterFromBottom,
    safeW,
    input.isMultiWindow
  );
  const cornerR: number = storyComputePureProgressCornerInsetVp(
    input.screenCornerBR,
    trackCenterFromBottom,
    safeW,
    input.isMultiWindow
  );
  const leftPadVp: number = Math.max(baseSidePad, cornerL);
  const rightPadVp: number = Math.max(baseSidePad, cornerR);

  return {
    barHeightVp: barHeightVp,
    bottomPadVp: bottomPadVp,
    leftPadVp: leftPadVp,
    rightPadVp: rightPadVp,
    idleTrackThicknessVp: 2.5,
    draggingTrackThicknessVp: 4.0,
    idleThumbSizeVp: 8,
    draggingThumbSizeVp: 12,
    occupiedBottomVp: bottomPadVp + barHeightVp
  };
}

/**
 * 计算当纯净模式底部进度条展示时，其他叠层（字幕 / 底部弹幕 / 空降胶囊）应避让的底部占位高度（vp）：
 * 进度条隐藏时返回 0，保持原有避让值不变。
 */
export function storyComputePureProgressReserveVp(
  progressBarVisible: boolean,
  layoutInput: StoryPureProgressBarLayoutInput
): number {
  if (!progressBarVisible) {
    return 0;
  }
  return storyComputePureProgressBarLayout(layoutInput).occupiedBottomVp;
}

/**
 * 计算 Story 播放进度 `@State currentMs` 刷新的最小节流间隔（ms）：
 * - 长按倍速期间保持 500ms（2Hz）节流护航高帧率倍速画面；
 * - 纯净模式且底部进度条隐藏时保持 500ms（2Hz）省电节流；
 * - 纯净模式展示底部进度条或正常模式时返回 0（随原生 10Hz 进度回调平滑推进，短视频不卡顿跳格）。
 */
export function storyComputeTimeSyncMinGapMs(
  pureImmersiveMode: boolean,
  pureProgressBarVisible: boolean,
  longPressBoosting: boolean
): number {
  if (longPressBoosting) {
    return 500;
  }
  if (pureImmersiveMode && !pureProgressBarVisible) {
    return 500;
  }
  return 0;
}
