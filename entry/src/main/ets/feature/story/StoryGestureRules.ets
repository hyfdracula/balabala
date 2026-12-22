/**
 * Story 竖屏连刷手势规则纯函数：
 * 长按倍速的上下滑锁定 / 松手结算与播放页共用 `PlayerGestureEngine` 同一套规则（两处行为保持一致），
 * 这里只放 Story 独有的参数与判断，并由单测锁死。
 */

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
 * 长按开始时的起始倍速：
 * - 已处于上滑锁定状态时保持当前锁定倍速；
 * - 当前已手动调高过倍速时保持；
 * - 否则使用默认 2x。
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
  return playbackSpeed > speedBeforeBoost ? playbackSpeed : defaultBoost;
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
