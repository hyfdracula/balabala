/**
 * Story 竖屏连刷手势规则纯函数：
 * 长按倍速的上下滑锁定 / 松手结算与播放页共用 `PlayerGestureEngine` 同一套规则（两处行为保持一致），
 * 这里只放 Story 独有的参数与判断，并由单测锁死。
 */
import { normalizeLongPressBoostSpeed } from '../player/LongPressBoostPolicy';

/** Story 长按左右滑调速：档位更少，每档 52vp 步距、±36vp 跨档迟滞。 */
export const STORY_SPEED_STEP_VP: number = 52;
export const STORY_SPEED_HYSTERESIS_VP: number = 36;
/** Story 长按默认提速倍率。 */
export const STORY_DEFAULT_BOOST_SPEED: number = 2.0;
/** 横滑调进度时上滑超过该距离即进入「松手取消跳转」。 */
export const STORY_PAN_SEEK_CANCEL_VP: number = 48;
/** Story 横滑调进度满参考宽度最大跨度（60 秒，短视频按总时长封顶）。 */
export const STORY_PAN_SEEK_MAX_SPAN_MS: number = 60000;

export function storyPanSeekSpanMs(durationMs: number): number {
  if (!Number.isFinite(durationMs) || durationMs <= 0) {
    return 0;
  }
  return Math.min(durationMs, STORY_PAN_SEEK_MAX_SPAN_MS);
}

export interface TwoFingerSample {
  x0: number;
  y0: number;
  x1: number;
  y1: number;
}

/**
 * 规范化 Story 长按倍速设置值：合法区间 (0.5, 8.0] 直接使用，异常值回退默认 2.0x。
 */
export function storyResolveLongPressBoostSpeed(configuredSpeed: number): number {
  return normalizeLongPressBoostSpeed(configuredSpeed);
}

/**
 * 长按开始时的起始倍速：
 * - 已处于上滑锁定状态时保持当前锁定倍速；
 * - 当前已手动调高过倍速时保持；
 * - 否则跟随全局「长按倍速」设置（默认 2x）。
 */
export function storyLongPressStartSpeed(
  wasLocked: boolean,
  playbackSpeed: number,
  speedBeforeBoost: number,
  defaultBoost: number = STORY_DEFAULT_BOOST_SPEED
): number {
  if (wasLocked) {
    return playbackSpeed;
  }
  const safeBoost: number = storyResolveLongPressBoostSpeed(defaultBoost);
  return playbackSpeed > speedBeforeBoost ? playbackSpeed : safeBoost;
}

/** 在档位表中精确查找倍速所在档；找不到时回落到默认档（2x 所在位置）。 */
export function storyFindSpeedIdx(speeds: number[], speed: number, fallbackIdx: number = 2): number {
  for (let i = 0; i < speeds.length; i++) {
    if (speeds[i] === speed) {
      return i;
    }
  }
  return Math.max(0, Math.min(speeds.length - 1, fallbackIdx));
}

/**
 * 双指长按切换纯净沉浸：按住期间任一手指漂移超过 maxMoveVp，或双指间距变化达到捏合阈值，
 * 即判定为捏合 / 滑屏意图，取消本次长按计时。
 */
export function storyTwoFingerHoldBroken(
  anchor: TwoFingerSample,
  cur: TwoFingerSample,
  maxMoveVp: number,
  maxPinchDeltaVp: number
): boolean {
  const dx0: number = cur.x0 - anchor.x0;
  const dy0: number = cur.y0 - anchor.y0;
  const dx1: number = cur.x1 - anchor.x1;
  const dy1: number = cur.y1 - anchor.y1;
  const maxMoveSq: number = maxMoveVp * maxMoveVp;
  const anchorDist: number = Math.hypot(anchor.x1 - anchor.x0, anchor.y1 - anchor.y0);
  const curDist: number = Math.hypot(cur.x1 - cur.x0, cur.y1 - cur.y0);
  return (dx0 * dx0 + dy0 * dy0) > maxMoveSq ||
    (dx1 * dx1 + dy1 * dy1) > maxMoveSq ||
    Math.abs(curDist - anchorDist) >= maxPinchDeltaVp;
}

/**
 * Story 横滑调进度偏移量：滑满一个参考宽度（至少 520vp）最多跳 60 秒，短视频以总时长封顶；
 * 采用低起步加速曲线，小幅滑动可精细微调。
 */
export function storyPanSeekDeltaMs(dx: number, stageW: number, durationMs: number): number {
  if (durationMs <= 0 || dx === 0) {
    return 0;
  }
  const refW: number = Math.max(520, stageW);
  const spanMs: number = storyPanSeekSpanMs(durationMs);
  const absU: number = Math.abs(dx) / refW;
  const curvedU: number = 0.48 * absU + 0.52 * absU * Math.min(1.0, absU);
  return (dx >= 0 ? 1 : -1) * curvedU * spanMs;
}

export function storyPanSeekTargetMs(startMs: number, dx: number, stageW: number, durationMs: number): number {
  return Math.max(0, Math.min(durationMs, startMs + storyPanSeekDeltaMs(dx, stageW, durationMs)));
}

export function storyPanSeekCancelArmed(offsetY: number): boolean {
  return offsetY <= -STORY_PAN_SEEK_CANCEL_VP;
}

export interface StoryKeepScreenOnInput {
  keepScreenOnEnabled?: boolean;
  pageDisposed: boolean;
  pageActive: boolean;
  appBackgrounded: boolean;
  playError: string;
  isPlaying: boolean;
  isBuffering: boolean;
}

/**
 * Story 竖屏连刷屏幕常亮策略：跟随「播放时保持屏幕常亮」全局开关，暂停/报错/退后台时自动释放。
 */
export function storyShouldKeepScreenOn(input: StoryKeepScreenOnInput): boolean {
  if (input.keepScreenOnEnabled === false || input.pageDisposed || !input.pageActive ||
    input.appBackgrounded || input.playError !== '') {
    return false;
  }
  return input.isPlaying || input.isBuffering;
}

/** Story 两侧竖滑调亮度/音量默认开关（保留中间主体区上下滑切视频习惯，两侧补齐亮度/音量直滑）。 */
export const STORY_SIDE_VERT_GESTURE_DEFAULT: boolean = true;
/** 两侧亮/音触发带宽度占屏宽比例（直板 390vp 约 86vp，中间留出 56% 宽域供上下滑切视频）。 */
export const STORY_SIDE_ZONE_RATIO: number = 0.22;
/** 两侧亮/音触发带最小宽度（窄屏按屏宽 28% 收敛确保中间区 >= 44%）。 */
export const STORY_SIDE_ZONE_MIN_VP: number = 64;
/** 两侧亮/音触发带最大宽度（平板/折叠展开态封顶，防止侵占中央刷视频区域）。 */
export const STORY_SIDE_ZONE_MAX_VP: number = 124;
/** 屏幕最外沿防误触死区封顶（严格 <= 20vp，避开系统侧滑返回边缘）。 */
export const STORY_SIDE_EDGE_DEADZONE_MAX_VP: number = 12;

export type StorySideVerticalKind = '' | 'brightness' | 'volume';
export type StoryStagePanIntent = '' | 'seek' | 'vr' | 'brightness' | 'volume';
export type StoryBrightnessHideReason = 'disappear' | 'background' | 'nav_hide';

export interface StorySideVerticalZoneInput {
  startX: number;
  startY: number;
  stageW: number;
  stageH: number;
  topInset: number;
  bottomInset: number;
  storySideVerticalGesture: boolean;
  verticalGestureMode: string;
  leftSlideBrightness: boolean;
  rightSlideVolume: boolean;
  smartGripInvertActive: boolean;
  smartGripThumbLeft: boolean;
  screenLocked: boolean;
  vrDragLocked: boolean;
  actionRailTouchActive: boolean;
  anySheetOpen: boolean;
  twoFingerBlocked: boolean;
  heroBlocked: boolean;
}

export interface StoryStagePanClassifyInput {
  offsetX: number;
  offsetY: number;
  sideKind: StorySideVerticalKind;
  activeSlideVrOn: boolean;
  slideSeekOn: boolean;
  durationMs: number;
}

export interface StoryBrightnessRestoreDecision {
  restoreSystem: boolean;
  clearCustomFlag: boolean;
}

/** 计算 Story 左侧/右侧亮音滑动触发带外边界宽度（vp），同时保证中间 Swiper 区域至少保留 44% 屏宽。 */
export function storyComputeSideZoneWidthVp(stageW: number): number {
  if (!Number.isFinite(stageW) || stageW <= 0) {
    return 0;
  }
  const maxByCenterBudget: number = stageW * 0.28;
  const preferred: number = Math.max(STORY_SIDE_ZONE_MIN_VP, Math.min(STORY_SIDE_ZONE_MAX_VP, stageW * STORY_SIDE_ZONE_RATIO));
  return Math.min(preferred, maxByCenterBudget);
}

/** 计算 Story 左右侧边系统返回防误触死区（严格 <= 12vp <= 20vp 工程上限）。 */
export function storySideEdgeDeadzoneVp(stageW: number): number {
  if (!Number.isFinite(stageW) || stageW <= 0) {
    return 0;
  }
  return Math.min(STORY_SIDE_EDGE_DEADZONE_MAX_VP, stageW * 0.035);
}

/**
 * 判断触点落点是否处于 Story 左侧/右侧亮度与音量竖滑触发带：
 * - 中间主体区（默认 >= 56% 屏宽）始终返回 '' 完整交由原生垂直 Swiper 切视频；
 * - 顶部栏与底部信息/进度条安全带内返回 '' 防误触；
 * - 完整对齐全局 verticalGestureMode / leftSlideBrightness / rightSlideVolume / 智感握姿自适应规则。
 */
export function storyClassifySideVerticalZone(input: StorySideVerticalZoneInput): StorySideVerticalKind {
  if (!input.storySideVerticalGesture ||
    input.verticalGestureMode === 'off' ||
    input.screenLocked ||
    input.vrDragLocked ||
    input.actionRailTouchActive ||
    input.anySheetOpen ||
    input.twoFingerBlocked ||
    input.heroBlocked) {
    return '';
  }
  if (!Number.isFinite(input.stageW) || input.stageW < 180 ||
    !Number.isFinite(input.stageH) || input.stageH < 180 ||
    !Number.isFinite(input.startX) || !Number.isFinite(input.startY)) {
    return '';
  }

  const edgeX: number = storySideEdgeDeadzoneVp(input.stageW);
  if (input.startX < edgeX || input.startX > input.stageW - edgeX) {
    return '';
  }

  const safeTopInset: number = Number.isFinite(input.topInset) && input.topInset > 0 ? input.topInset : 0;
  const safeBottomInset: number = Number.isFinite(input.bottomInset) && input.bottomInset > 0 ? input.bottomInset : 0;
  const topGuard: number = Math.min(input.stageH * 0.25, Math.max(safeTopInset + 48, 64));
  const bottomGuard: number = Math.min(input.stageH * 0.28, Math.max(safeBottomInset + 88, 108));
  if (input.startY < topGuard || input.startY > input.stageH - bottomGuard) {
    return '';
  }

  const sideW: number = storyComputeSideZoneWidthVp(input.stageW);
  const inLeft: boolean = input.startX < sideW;
  const inRight: boolean = input.startX > input.stageW - sideW;
  if (!inLeft && !inRight) {
    return '';
  }

  let wantBright: boolean = input.verticalGestureMode === 'left_bright_right_vol' ? inLeft : !inLeft;
  if (input.smartGripInvertActive) {
    wantBright = input.smartGripThumbLeft ? !inLeft : inLeft;
  }
  if (wantBright && input.leftSlideBrightness) {
    return 'brightness';
  }
  if (!wantBright && input.rightSlideVolume) {
    return 'volume';
  }
  return '';
}

/**
 * Story 单指舞台滑动意图仲裁（横滑调进度 / 全景拖曳 / 侧边竖滑亮度或音量）：
 * - 横向主导（|dx| >= |dy| * 0.85）优先判为全景拖曳或进度微调；
 * - 纵向主导仅在触点处于有效侧边亮音区时返回 brightness / volume，其余返回 '' 交由垂直 Swiper。
 */
export function storyClassifyStagePanIntent(input: StoryStagePanClassifyInput): StoryStagePanIntent {
  const absX: number = Number.isFinite(input.offsetX) ? Math.abs(input.offsetX) : 0;
  const absY: number = Number.isFinite(input.offsetY) ? Math.abs(input.offsetY) : 0;
  if (absX >= absY * 0.85) {
    if (input.activeSlideVrOn) {
      return 'vr';
    }
    if (input.slideSeekOn && Number.isFinite(input.durationMs) && input.durationMs > 0) {
      return 'seek';
    }
    return '';
  }
  return input.sideKind;
}

/**
 * Swiper 内置垂直拖拽识别器是否应主动让权（返回 true -> GestureJudgeResult.REJECT）：
 * - 触点位于有效侧边亮音带时立即让权，防止 Swiper 抢占首帧产生上下回弹抖动；
 * - 处于长按倍速、横滑进度、全景拖曳或双指操作期间同步让权；
 * - 横向主导拖拽主动让权给横滑进度/全景拖曳；
 * - 中间主体区纵向拖拽返回 false，100% 保持原生垂直 Swiper 丝滑切视频。
 */
export function storyShouldSwiperYieldToSideGesture(
  sideKind: StorySideVerticalKind,
  offsetX: number,
  offsetY: number,
  otherGestureBusy: boolean
): boolean {
  if (otherGestureBusy || sideKind !== '') {
    return true;
  }
  const absX: number = Number.isFinite(offsetX) ? Math.abs(offsetX) : 0;
  const absY: number = Number.isFinite(offsetY) ? Math.abs(offsetY) : 0;
  return absX >= 6 && absX > absY * 1.15;
}

/**
 * 舞台子层 PanGesture(PanDirection.All) 在 onGestureRecognizerJudgeBegin 中是否接管本次拖拽：
 * - 纵向主导且不在侧边亮音带时必须返回 false（REJECT），确保中心区上下滑切视频零延迟进入 Swiper；
 * - 横向主导仅在具备横滑能力（全景或有效时长且开启滑动进度）时接管。
 */
export function storyShouldChildPanAccept(
  sideKind: StorySideVerticalKind,
  offsetX: number,
  offsetY: number,
  canHorizontalPan: boolean
): boolean {
  const absX: number = Number.isFinite(offsetX) ? Math.abs(offsetX) : 0;
  const absY: number = Number.isFinite(offsetY) ? Math.abs(offsetY) : 0;
  if (absX === 0 && absY === 0) {
    return sideKind !== '' || canHorizontalPan;
  }
  if (absX >= absY * 0.85) {
    return canHorizontalPan;
  }
  return sideKind !== '';
}

/**
 * Story 离页 / 退后台 / 跳转二级页时的屏幕亮度恢复策略：
 * - 仅在本次 Story 会话实际修改过自定义亮度时才调用 setScreenBrightness(-1)，避免误清父级播放页亮度；
 * - 离页与退后台清除自定义标记，回到前台重新跟随系统亮度；
 * - 临时跳详情/UP 主页时先恢复系统亮度但保留记录，返回 Story 后平滑恢复。
 */
export function storyResolveBrightnessRestoreAction(
  hasCustomBrightness: boolean,
  reason: StoryBrightnessHideReason
): StoryBrightnessRestoreDecision {
  if (!hasCustomBrightness) {
    return { restoreSystem: false, clearCustomFlag: false };
  }
  if (reason === 'nav_hide') {
    return { restoreSystem: true, clearCustomFlag: false };
  }
  return { restoreSystem: true, clearCustomFlag: true };
}

/** 生成 Story 更多操作抽屉底部手势提示文案（准确反映当前手势开关与左右分配）。 */
export function storyBuildSideGestureHintText(
  storySideVerticalGesture: boolean,
  verticalGestureMode: string,
  leftSlideBrightness: boolean,
  rightSlideVolume: boolean,
  smartGripInvertActive: boolean,
  smartGripThumbLeft: boolean
): string {
  if (!storySideVerticalGesture || verticalGestureMode === 'off' || (!leftSlideBrightness && !rightSlideVolume)) {
    return '可在「设置 → 手势操控」开启 Story 两侧竖滑手势';
  }
  let leftIsBright: boolean = verticalGestureMode === 'left_bright_right_vol';
  if (smartGripInvertActive) {
    leftIsBright = !smartGripThumbLeft;
  }
  const parts: string[] = [];
  if (leftIsBright) {
    if (leftSlideBrightness) {
      parts.push('左侧竖滑调亮度');
    }
    if (rightSlideVolume) {
      parts.push('右侧竖滑调音量');
    }
  } else {
    if (rightSlideVolume) {
      parts.push('左侧竖滑调音量');
    }
    if (leftSlideBrightness) {
      parts.push('右侧竖滑调亮度');
    }
  }
  parts.push('中间上下滑切视频');
  return parts.join(' · ');
}
