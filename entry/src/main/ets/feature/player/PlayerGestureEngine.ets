import {
  SCREEN_BRIGHTNESS_MAX,
  SCREEN_BRIGHTNESS_MIN
} from '../../common/ScreenBrightnessRules';
import {
  SEEK_CANCEL_FADE_HOLD_MS,
  SEEK_CANCEL_FADE_TOTAL_MS
} from './PlayerSeekPreviewRules';
import {
  formatVideoScale,
  LONG_SLIDE_SPEEDS,
  VIDEO_SCALE_MAX,
  VIDEO_SCALE_MIN,
  VIDEO_SCALE_SNAP_EPS
} from './PlayerModels';

export type PlayerDragMode =
  '' | 'pending' | 'seek' | 'fullscreen' | 'brightness' | 'volume' | 'pan' | 'vr_look' | 'portrait_expand';

export interface PanClassifyInput {
  startX: number;
  startY: number;
  offsetX: number;
  offsetY: number;
  stageW: number;
  stageH: number;
  allowPending: boolean;
  isLive: boolean;
  durationMs: number;
  slideSeekOn: boolean;
  centerSwipeFullscreen: string;
  allowCenterSwipeDownToPortrait?: boolean;
  allowCenterSwipeDownPortraitExpand?: boolean;
  verticalGestureMode: string;
  smartGripInvertActive: boolean;
  smartGripThumbLeft: boolean;
  leftSlideBrightness: boolean;
  rightSlideVolume: boolean;
}

export interface LongPressVerticalResult {
  armed: boolean;
  dragOffsetY: number;
}

export type SpeedLockHintMode = 'pill_keep' | 'pill_auto_hide' | 'toast_only';

/** 顶部倍速锁定恢复胶囊开启自动隐藏后的统一延迟（毫秒，PlayerPage 与 StoryPage 共用）。 */
export const SPEED_LOCK_PILL_AUTO_HIDE_MS: number = 900;

export function normalizeSpeedLockHintMode(
  raw: string | undefined,
  legacyAutoHide: boolean = false
): SpeedLockHintMode {
  if (raw === 'pill_keep' || raw === 'pill_auto_hide' || raw === 'toast_only') {
    return raw;
  }
  return legacyAutoHide ? 'pill_auto_hide' : 'pill_keep';
}

export interface LongPressEndInput {
  swipeUnlockMode: boolean;
  unlockArmed: boolean;
  lockArmed: boolean;
  slideUpLockEnabled: boolean;
  playbackSpeed: number;
  speedBeforeBoost: number;
  /** 倍速锁定提示样式（默认 'pill_keep' 保持顶部常驻恢复胶囊；'toast_only' 关闭顶部框仅留底部轻提示）。 */
  hintMode?: SpeedLockHintMode;
  /** 本次长按起手前是否已处于倍速锁定态（用于在无顶部胶囊时取消锁定仍给予单一轻提示）。 */
  wasLocked?: boolean;
  /** 本次长按期间是否左右滑动修改过倍速档位。 */
  speedChangedDuringHold?: boolean;
}

export interface LongPressEndOutcome {
  shouldSoftHaptic: boolean;
  action: 'unlock' | 'keep_locked' | 'lock' | 'restore';
  nextSpeed: number;
  keepSpeedLocked: boolean;
  showSpeedLockPill: boolean;
  pillAutoHide: boolean;
  /** Non-empty only when no dedicated pill already communicates the state (prevents duplicate toasts). */
  toastMessage: string;
}

export interface ClampedVerticalDragStep {
  value: number;
  nextAnchorVal: number;
  nextAnchorOffsetY: number;
  clampedLow: boolean;
  clampedHigh: boolean;
}

export interface ClampedLongPressSpeedStep {
  nextIdx: number;
  nextAnchorX: number;
  clampedLow: boolean;
  clampedHigh: boolean;
}

export interface BrightnessStepResult {
  brightness: number;
  pct: number;
  hudText: string;
  nextAnchorVal: number;
  nextAnchorOffsetY: number;
}

export const BRIGHTNESS_HAPTIC_MIN: number = SCREEN_BRIGHTNESS_MIN;
export const BRIGHTNESS_HAPTIC_MAX: number = SCREEN_BRIGHTNESS_MAX;
export const BRIGHTNESS_HAPTIC_EDGE_LOW: number = 0.004;
export const BRIGHTNESS_HAPTIC_EDGE_HIGH: number = 0.996;
export const BRIGHTNESS_HAPTIC_HYSTERESIS: number = 0.018;

export interface BrightnessHapticEvalResult {
  shouldTick: boolean;
  nextStep: number;
  nextVal: number;
}

/**
 * 将 [0.0, 1.0] 连续亮度映射到 17 个触感刻度（0 最低端点 / 1..15 均匀刻度 / 16 最高端点），
 * 对齐系统 15 级媒体音量手感且端点可独立确认。
 */
export function playerResolveBrightnessHapticStep(bright: number): number {
  const safe: number = Number.isFinite(bright) ? bright : 0.5;
  const clamped: number = Math.max(BRIGHTNESS_HAPTIC_MIN, Math.min(BRIGHTNESS_HAPTIC_MAX, safe));
  if (clamped <= BRIGHTNESS_HAPTIC_EDGE_LOW) {
    return 0;
  }
  if (clamped >= BRIGHTNESS_HAPTIC_EDGE_HIGH) {
    return 16;
  }
  const norm: number = (clamped - BRIGHTNESS_HAPTIC_EDGE_LOW) /
    (BRIGHTNESS_HAPTIC_EDGE_HIGH - BRIGHTNESS_HAPTIC_EDGE_LOW);
  return 1 + Math.min(14, Math.floor(norm * 15));
}

/**
 * 纯函数亮度触感判定（含边界防抖滞回与端点零连震）：
 * - 首次采样（lastStep < 0）仅建基线不误震；
 * - 同刻度内移动或贴边持续拖动不重复震动；
 * - 非端点跨刻度需距上次震动点位移 >= 0.018，防止手指停在刻度线微颤连震；
 * - 抵达 0 / 16 端点豁免滞回立即给一次端点确认；
 * - 仅当总震动开关与亮度震感开关同时开启时返回 shouldTick = true。
 */
export function playerEvalBrightnessHaptic(
  bright: number,
  lastStep: number,
  lastVal: number,
  hapticsEnabled: boolean,
  brightnessHapticsEnabled: boolean
): BrightnessHapticEvalResult {
  const safe: number = Number.isFinite(bright) ? bright : 0.5;
  const clamped: number = Math.max(BRIGHTNESS_HAPTIC_MIN, Math.min(BRIGHTNESS_HAPTIC_MAX, safe));
  const step: number = playerResolveBrightnessHapticStep(clamped);
  if (lastStep < 0) {
    return { shouldTick: false, nextStep: step, nextVal: clamped };
  }
  if (step === lastStep) {
    return { shouldTick: false, nextStep: lastStep, nextVal: lastVal };
  }
  const isEdge: boolean = step === 0 || step === 16;
  if (!isEdge && Math.abs(clamped - lastVal) < BRIGHTNESS_HAPTIC_HYSTERESIS) {
    return { shouldTick: false, nextStep: lastStep, nextVal: lastVal };
  }
  return {
    shouldTick: hapticsEnabled && brightnessHapticsEnabled,
    nextStep: step,
    nextVal: clamped
  };
}

/**
 * 播放页与直播间共用的亮度刻度触感跟踪器（零 SDK 依赖，统一 begin / update / reset 契约）。
 */
export class BrightnessHapticTracker {
  private lastStep: number = -1;
  private lastVal: number = 0.5;

  begin(startBright: number): void {
    const safe: number = Number.isFinite(startBright) ? startBright : 0.5;
    const clamped: number = Math.max(BRIGHTNESS_HAPTIC_MIN, Math.min(BRIGHTNESS_HAPTIC_MAX, safe));
    this.lastStep = playerResolveBrightnessHapticStep(clamped);
    this.lastVal = clamped;
  }

  update(bright: number, hapticsEnabled: boolean, brightnessHapticsEnabled: boolean): boolean {
    const res: BrightnessHapticEvalResult = playerEvalBrightnessHaptic(
      bright,
      this.lastStep,
      this.lastVal,
      hapticsEnabled,
      brightnessHapticsEnabled
    );
    this.lastStep = res.nextStep;
    this.lastVal = res.nextVal;
    return res.shouldTick;
  }

  reset(): void {
    this.lastStep = -1;
    this.lastVal = 0.5;
  }

  getLastStep(): number {
    return this.lastStep;
  }
}

export const SEEK_HAPTIC_MIN_STEP_MS: number = 1000;
export const SEEK_HAPTIC_TARGET_STEPS_PER_SPAN: number = 24;
export const SEEK_HAPTIC_HYSTERESIS_RATIO: number = 0.35;
export const SEEK_HAPTIC_MIN_HYSTERESIS_MS: number = 250;
export const SEEK_HAPTIC_MIN_INTERVAL_MS: number = 36;
export const SEEK_HAPTIC_EDGE_MAX_EPS_MS: number = 50;

const SEEK_HAPTIC_STEP_LADDER_MS: number[] = [
  1000, 2000, 3000, 5000, 10000, 15000, 30000, 60000, 120000, 300000
];

export interface SeekHapticEvalResult {
  shouldTick: boolean;
  nextStep: number;
  nextValMs: number;
  nextTickTs: number;
}

/**
 * 解析画面横向滑动调节进度满参考宽度对应的快进/快退总跨度（毫秒）：
 * 与 `playerComputeSlideSeekDeltaMs` 共用单一真相源，保证手势位移与触感刻度步距严格同源。
 */
export function playerResolveSlideSeekSpanMs(durationMs: number, rangeCfg: string): number {
  if (!Number.isFinite(durationMs) || durationMs <= 0) {
    return 0;
  }
  if (rangeCfg === '30') {
    return 30000;
  }
  if (rangeCfg === '60') {
    return 60000;
  }
  if (rangeCfg === '90') {
    return 90000;
  }
  if (rangeCfg === '180') {
    return 180000;
  }
  const durSec: number = durationMs / 1000;
  const adaptiveSec: number = Math.min(durSec * 0.6, 20 + Math.sqrt(durSec) * 2.0);
  return Math.min(durationMs, Math.max(15000, Math.round(adaptiveSec * 1000)));
}

/**
 * 将本次滑动有效跨度（横滑为 `panSpanMs`，进度条拖动为 `durationMs`）映射为规整时间刻度（1s / 2s / 3s / 5s / 10s...）：
 * - 短视频 / 精细档位最小 1s 对齐秒数跳变；
 * - 中长视频每满行程约 18~28 个刻度，与亮度/音量 ~12~22vp/刻度 的手感保持一致；
 * - 超长视频（如 10h）按整分钟平滑缩放，避免进度条微移过密震动。
 */
export function playerResolveSeekHapticStepMs(durationMs: number, spanMs: number): number {
  const safeDur: number = Number.isFinite(durationMs) && durationMs > 0 ? durationMs : 0;
  if (safeDur <= 0) {
    return SEEK_HAPTIC_MIN_STEP_MS;
  }
  const safeSpan: number = Number.isFinite(spanMs) && spanMs > 0
    ? Math.min(safeDur, spanMs)
    : safeDur;
  const rawStepMs: number = safeSpan / SEEK_HAPTIC_TARGET_STEPS_PER_SPAN;
  if (rawStepMs <= SEEK_HAPTIC_MIN_STEP_MS) {
    return SEEK_HAPTIC_MIN_STEP_MS;
  }
  const maxLadder: number = SEEK_HAPTIC_STEP_LADDER_MS[SEEK_HAPTIC_STEP_LADDER_MS.length - 1];
  if (rawStepMs >= maxLadder) {
    return Math.max(maxLadder, Math.floor(rawStepMs / 60000) * 60000);
  }
  let chosen: number = SEEK_HAPTIC_MIN_STEP_MS;
  for (let i = 0; i < SEEK_HAPTIC_STEP_LADDER_MS.length; i++) {
    if (SEEK_HAPTIC_STEP_LADDER_MS[i] <= rawStepMs) {
      chosen = SEEK_HAPTIC_STEP_LADDER_MS[i];
    } else {
      break;
    }
  }
  return chosen;
}

function playerResolveSeekHapticEdgeEpsMs(durationMs: number): number {
  if (!Number.isFinite(durationMs) || durationMs <= 0) {
    return 0;
  }
  return Math.min(SEEK_HAPTIC_EDGE_MAX_EPS_MS, durationMs * 0.02);
}

export function playerResolveSeekHapticEndBucket(durationMs: number, stepMs: number): number {
  const safeDur: number = Number.isFinite(durationMs) && durationMs > 0 ? durationMs : 0;
  const safeStep: number = Number.isFinite(stepMs) && stepMs >= SEEK_HAPTIC_MIN_STEP_MS
    ? stepMs
    : SEEK_HAPTIC_MIN_STEP_MS;
  return 2 + Math.floor(safeDur / safeStep);
}

/**
 * 将 [0, durationMs] 连续播放进度单调映射到触感刻度：
 * 0 = 起点 00:00 端点 / 1..N = 规整时间刻度桶 / endBucket = 片尾端点。
 */
export function playerResolveSeekHapticStep(targetMs: number, durationMs: number, stepMs: number): number {
  const safeDur: number = Number.isFinite(durationMs) && durationMs > 0 ? durationMs : 0;
  if (safeDur <= 0) {
    return 0;
  }
  const safeStep: number = Number.isFinite(stepMs) && stepMs >= SEEK_HAPTIC_MIN_STEP_MS
    ? stepMs
    : SEEK_HAPTIC_MIN_STEP_MS;
  const safeTarget: number = Number.isFinite(targetMs) ? targetMs : 0;
  const clamped: number = Math.max(0, Math.min(safeDur, safeTarget));
  const edgeEps: number = playerResolveSeekHapticEdgeEpsMs(safeDur);
  if (clamped <= edgeEps) {
    return 0;
  }
  const endBucket: number = playerResolveSeekHapticEndBucket(safeDur, safeStep);
  if (clamped >= safeDur - edgeEps) {
    return endBucket;
  }
  return 1 + Math.floor(clamped / safeStep);
}

/**
 * 纯函数播放进度滑动触感判定（含防抖滞回、高速甩滑限流、端点独立确认与零连震）：
 * - 首次采样（lastStep < 0）仅建基线不起手误震；
 * - 同刻度内微移或持续贴边拖动（00:00 / 片尾）不重复震动；
 * - 非端点跨刻度需满足位移 >= max(250ms, 0.35 * stepMs)，杜绝停在边界微颤连震；
 * - 非端点高速甩滑限流 >= 36ms，避免短时间密集脉冲糊成连震或堵塞马达 IPC；
 * - 抵达 00:00 / 片尾端点豁免滞回与限流，立即给一次清晰端点确认；
 * - 仅当总震动开关与进度调节震感开关同时开启时返回 shouldTick = true。
 */
export function playerEvalSeekHaptic(
  targetMs: number,
  durationMs: number,
  stepMs: number,
  lastStep: number,
  lastValMs: number,
  lastTickTs: number,
  nowMs: number,
  hapticsEnabled: boolean,
  seekHapticsEnabled: boolean
): SeekHapticEvalResult {
  const safeDur: number = Number.isFinite(durationMs) && durationMs > 0 ? durationMs : 0;
  if (safeDur <= 0) {
    return { shouldTick: false, nextStep: lastStep, nextValMs: lastValMs, nextTickTs: lastTickTs };
  }
  const safeStep: number = Number.isFinite(stepMs) && stepMs >= SEEK_HAPTIC_MIN_STEP_MS
    ? stepMs
    : SEEK_HAPTIC_MIN_STEP_MS;
  const safeTarget: number = Number.isFinite(targetMs) ? targetMs : 0;
  const clamped: number = Math.max(0, Math.min(safeDur, safeTarget));
  const step: number = playerResolveSeekHapticStep(clamped, safeDur, safeStep);
  const safeNow: number = Number.isFinite(nowMs) ? nowMs : 0;

  if (lastStep < 0) {
    return { shouldTick: false, nextStep: step, nextValMs: clamped, nextTickTs: lastTickTs };
  }
  if (step === lastStep) {
    return { shouldTick: false, nextStep: lastStep, nextValMs: lastValMs, nextTickTs: lastTickTs };
  }

  const endBucket: number = playerResolveSeekHapticEndBucket(safeDur, safeStep);
  const isEdge: boolean = step === 0 || step === endBucket;
  const hysteresisMs: number = Math.max(
    SEEK_HAPTIC_MIN_HYSTERESIS_MS,
    Math.round(safeStep * SEEK_HAPTIC_HYSTERESIS_RATIO)
  );

  if (!isEdge && Math.abs(clamped - lastValMs) < hysteresisMs) {
    return { shouldTick: false, nextStep: lastStep, nextValMs: lastValMs, nextTickTs: lastTickTs };
  }

  const canTick: boolean = hapticsEnabled && seekHapticsEnabled;
  if (canTick && !isEdge && lastTickTs >= 0 && safeNow >= lastTickTs &&
    (safeNow - lastTickTs) < SEEK_HAPTIC_MIN_INTERVAL_MS) {
    return { shouldTick: false, nextStep: lastStep, nextValMs: lastValMs, nextTickTs: lastTickTs };
  }

  return {
    shouldTick: canTick,
    nextStep: step,
    nextValMs: clamped,
    nextTickTs: canTick ? safeNow : lastTickTs
  };
}

/**
 * 播放页 / Story / 音频页 / 投屏面板共用的进度滑动刻度触感跟踪器（零 SDK 依赖，统一 begin / update / reanchor / reset 契约）。
 */
export class SeekHapticTracker {
  private durationMs: number = 0;
  private stepMs: number = SEEK_HAPTIC_MIN_STEP_MS;
  private lastStep: number = -1;
  private lastValMs: number = 0;
  private lastTickTs: number = -1;

  begin(startMs: number, durationMs: number, spanMs: number): void {
    const safeDur: number = Number.isFinite(durationMs) && durationMs > 0 ? durationMs : 0;
    this.durationMs = safeDur;
    if (safeDur <= 0) {
      this.reset();
      return;
    }
    this.stepMs = playerResolveSeekHapticStepMs(safeDur, spanMs);
    const safeStart: number = Number.isFinite(startMs) ? startMs : 0;
    const clamped: number = Math.max(0, Math.min(safeDur, safeStart));
    this.lastStep = playerResolveSeekHapticStep(clamped, safeDur, this.stepMs);
    this.lastValMs = clamped;
    this.lastTickTs = -1;
  }

  reanchor(currentMs: number, nowMs: number): void {
    if (this.durationMs <= 0) {
      return;
    }
    const safeCur: number = Number.isFinite(currentMs) ? currentMs : 0;
    const clamped: number = Math.max(0, Math.min(this.durationMs, safeCur));
    this.lastStep = playerResolveSeekHapticStep(clamped, this.durationMs, this.stepMs);
    this.lastValMs = clamped;
    this.lastTickTs = Number.isFinite(nowMs) ? nowMs : -1;
  }

  update(
    targetMs: number,
    nowMs: number,
    hapticsEnabled: boolean,
    seekHapticsEnabled: boolean
  ): boolean {
    const res: SeekHapticEvalResult = playerEvalSeekHaptic(
      targetMs,
      this.durationMs,
      this.stepMs,
      this.lastStep,
      this.lastValMs,
      this.lastTickTs,
      nowMs,
      hapticsEnabled,
      seekHapticsEnabled
    );
    this.lastStep = res.nextStep;
    this.lastValMs = res.nextValMs;
    this.lastTickTs = res.nextTickTs;
    return res.shouldTick;
  }

  reset(): void {
    this.durationMs = 0;
    this.stepMs = SEEK_HAPTIC_MIN_STEP_MS;
    this.lastStep = -1;
    this.lastValMs = 0;
    this.lastTickTs = -1;
  }

  getLastStep(): number {
    return this.lastStep;
  }

  getStepMs(): number {
    return this.stepMs;
  }
}

export interface ZoomHudMetrics {
  norm: number;
  barWidth: number;
  barStartX: number;
}

/**
 * 边缘防误触死区封顶 <= 20vp（严禁按屏宽百分比在横屏/平板产生 70vp+ 巨大死区）。
 */
export function playerEdgeMarginVp(stageW: number, stageH: number): number[] {
  const safeW: number = Math.max(0, stageW);
  const safeH: number = Math.max(0, stageH);
  return [Math.min(20, safeW * 0.05), Math.min(20, safeH * 0.06)];
}

export function playerIsInEdgeDeadzone(
  startX: number,
  startY: number,
  stageW: number,
  stageH: number
): boolean {
  const margins: number[] = playerEdgeMarginVp(stageW, stageH);
  const edgeX: number = margins[0];
  const edgeY: number = margins[1];
  return startX < edgeX || startX > stageW - edgeX || startY < edgeY || startY > stageH - edgeY;
}

/**
 * 纯函数手势方向仲裁：横滑快进 / 中区竖滑进退全屏 / 左右竖滑亮度与音量 / 待定。
 */
export function playerClassifyPanIntent(input: PanClassifyInput): PlayerDragMode {
  const absX: number = Math.abs(input.offsetX);
  const absY: number = Math.abs(input.offsetY);
  const canSeek: boolean = input.slideSeekOn && !input.isLive && input.durationMs > 0;

  // 拇指自然横滑略带弧度：给水平进度拖动适度宽容度，避免轻微斜滑误判锁死
  if (absX >= absY * 0.85) {
    if (canSeek) {
      return 'seek';
    }
    return input.allowPending ? 'pending' : '';
  }

  // 中区 1/3 竖滑：竖屏未放大态下拉优先放大视频舞台（仅限 up_enter 空操作方向），其余保持进退全屏
  if (input.startX >= input.stageW * 0.34 && input.startX <= input.stageW * 0.66) {
    if (input.allowCenterSwipeDownPortraitExpand === true && input.offsetY > 0) {
      return 'portrait_expand';
    }
    if (input.centerSwipeFullscreen !== 'off' || (input.allowCenterSwipeDownToPortrait === true && input.offsetY > 0)) {
      return 'fullscreen';
    }
  }

  if (input.verticalGestureMode === 'off') {
    return input.allowPending && canSeek ? 'pending' : '';
  }

  const isLeft: boolean = input.startX < input.stageW * 0.5;
  let wantBright: boolean = input.verticalGestureMode === 'left_bright_right_vol' ? isLeft : !isLeft;
  if (input.smartGripInvertActive) {
    wantBright = input.smartGripThumbLeft ? !isLeft : isLeft;
  }

  if (wantBright && input.leftSlideBrightness) {
    return 'brightness';
  }
  if (!wantBright && input.rightSlideVolume) {
    return 'volume';
  }
  return input.allowPending && canSeek ? 'pending' : '';
}

/**
 * 长按左右滑调速：带迟滞死区，杜绝手指微颤高频抖动。
 * - 播放页默认每档 48vp 步距、±34vp 跨档；
 * - Story 竖屏连刷档位更少，使用 52vp 步距、±36vp 跨档。
 */
export function playerComputeLongPressSpeedStep(
  dx: number,
  baseIdx: number,
  currentIdx: number,
  speeds: number[] = LONG_SLIDE_SPEEDS,
  stepVp: number = 48,
  hysteresisVp: number = 34
): number {
  if (speeds.length === 0) {
    return 0;
  }
  const safeCurrent: number = Number.isFinite(currentIdx) ? Math.round(currentIdx) : 0;
  let nextIdx: number = Math.max(0, Math.min(speeds.length - 1, safeCurrent));
  if (!Number.isFinite(dx)) {
    return nextIdx;
  }
  const safeStepVp: number = Number.isFinite(stepVp) && stepVp > 0 ? stepVp : 48;
  const safeHysteresisVp: number = Number.isFinite(hysteresisVp) && hysteresisVp > 0 ? hysteresisVp : 34;
  const safeBaseIdx: number = Number.isFinite(baseIdx)
    ? Math.max(0, Math.min(speeds.length - 1, Math.round(baseIdx)))
    : 0;
  while (nextIdx < speeds.length - 1 && dx >= (nextIdx - safeBaseIdx) * safeStepVp + safeHysteresisVp) {
    nextIdx += 1;
  }
  while (nextIdx > 0 && dx <= (nextIdx - safeBaseIdx) * safeStepVp - safeHysteresisVp) {
    nextIdx -= 1;
  }
  return nextIdx;
}

/**
 * 有界长按左右滑调速步进计算（PlayerPage 与 StoryPage 共用，对齐 #436 音量/亮度边界重锚策略）：
 * - 正常区间内保持原锚点 anchorX 与起始档位 baseIdx 不变，避免多帧浮点累计误差并保持 speedChangedDuringHold 语义；
 * - 抵达最低档（0）继续左滑越过该档位中心，或抵达最高档（maxIdx）继续右滑越过该档位中心时，
 *   立即将边界档位中心重锚至当前触点 x（仅更新 nextAnchorX，不改动 baseIdx），
 *   消除滑到端点后继续外滑再反向滑动需先消耗空行程的死区问题，同时保留反向跨档的防误触迟滞。
 */
export function playerComputeClampedLongPressSpeedStep(
  x: number,
  anchorX: number,
  baseIdx: number,
  currentIdx: number,
  speeds: number[] = LONG_SLIDE_SPEEDS,
  stepVp: number = 48,
  hysteresisVp: number = 34,
  slideSpeedEnabled: boolean = true
): ClampedLongPressSpeedStep {
  const safeAnchorX: number = Number.isFinite(anchorX) ? anchorX : 0;
  const safeX: number = Number.isFinite(x) ? x : safeAnchorX;
  const maxIdx: number = speeds.length - 1;
  if (maxIdx <= 0) {
    return {
      nextIdx: 0,
      nextAnchorX: safeAnchorX,
      clampedLow: false,
      clampedHigh: false
    };
  }
  const safeStepVp: number = Number.isFinite(stepVp) && stepVp > 0 ? stepVp : 48;
  const safeHysteresisVp: number = Number.isFinite(hysteresisVp) && hysteresisVp > 0 ? hysteresisVp : 34;
  const safeBaseIdx: number = Number.isFinite(baseIdx)
    ? Math.max(0, Math.min(maxIdx, Math.round(baseIdx)))
    : 0;
  const safeCurrentIdx: number = Number.isFinite(currentIdx)
    ? Math.max(0, Math.min(maxIdx, Math.round(currentIdx)))
    : safeBaseIdx;
  if (!slideSpeedEnabled) {
    return {
      nextIdx: safeCurrentIdx,
      nextAnchorX: safeAnchorX,
      clampedLow: false,
      clampedHigh: false
    };
  }

  const dx: number = safeX - safeAnchorX;
  const nextIdx: number = playerComputeLongPressSpeedStep(
    dx,
    safeBaseIdx,
    safeCurrentIdx,
    speeds,
    safeStepVp,
    safeHysteresisVp
  );
  const minCenterDx: number = (0 - safeBaseIdx) * safeStepVp;
  const maxCenterDx: number = (maxIdx - safeBaseIdx) * safeStepVp;

  if (nextIdx === 0 && dx <= minCenterDx) {
    return {
      nextIdx: 0,
      nextAnchorX: safeX - minCenterDx,
      clampedLow: true,
      clampedHigh: false
    };
  }
  if (nextIdx === maxIdx && dx >= maxCenterDx) {
    return {
      nextIdx: maxIdx,
      nextAnchorX: safeX - maxCenterDx,
      clampedLow: false,
      clampedHigh: true
    };
  }
  return {
    nextIdx,
    nextAnchorX: safeAnchorX,
    clampedLow: false,
    clampedHigh: false
  };
}

/**
 * 长按倍速顶部 HUD 底部操作提示文案（PlayerSpeedHudOverlay 与 StorySpeedHudOverlay 共用）：
 * - 关闭「长按左右滑动实时调速」时自动移除「左右调速 · 」前缀，避免界面提示与实际手势脱节。
 */
export function playerFormatLongPressHudHint(
  isSwipeUnlockActive: boolean,
  unlockMode: string,
  armed: boolean,
  slideSpeedEnabled: boolean
): string {
  if (isSwipeUnlockActive) {
    if (armed) {
      return '已触发解锁区';
    }
    const unlockLabel: string = unlockMode === 'slide_down' ? '下滑取消锁定' : '上滑取消锁定';
    return slideSpeedEnabled ? ('左右调速 · ' + unlockLabel) : unlockLabel;
  }
  if (armed) {
    return '已触发锁定区';
  }
  return slideSpeedEnabled ? '左右调速 · 上滑锁定' : '上滑锁定';
}

/**
 * 长按倍速 HUD 在原生玻璃 Tabs 作用域内的宿主高度（PlayerSpeedHudOverlay 与 StorySpeedHudOverlay 共用）：
 * - 随「左右滑调速档位条」与「上滑锁定提示行」显隐自适应高度，避免隐藏行后在玻璃容器内垂直偏下。
 */
export function playerComputeLongPressHudHostHeight(
  slideSpeedEnabled: boolean,
  slideUpLockEnabled: boolean
): number {
  if (slideSpeedEnabled && slideUpLockEnabled) {
    return 94;
  }
  if (slideSpeedEnabled || slideUpLockEnabled) {
    return 72;
  }
  return 48;
}

/**
 * 长按进入自「已上滑锁定倍速」态时，是否启用滑动取消锁定模式（PlayerPage / StoryPage / HUD 浮层共用）：
 * - 关闭「长按上滑锁定倍速」开关后同步停用滑动取消模式，防止已锁定倍速陷入无法松手恢复的滞留态。
 */
export function playerIsSwipeUnlockActive(
  longPressEnteredFromLocked: boolean,
  slideUpLockEnabled: boolean,
  unlockMode: string
): boolean {
  return longPressEnteredFromLocked &&
    slideUpLockEnabled &&
    (unlockMode === 'slide_up' || unlockMode === 'slide_down');
}

/** 长按期间纵向微小手颤死区（vp）：指尖稳按不触发上下锁速拖曳位移，消除 120Hz 浮层空刷与隐式动画打断。 */
export const LONG_PRESS_VERTICAL_DRAG_DEADZONE_VP: number = 8;

function quantizeLongPressVerticalDragOffset(directionalDy: number): number {
  if (!Number.isFinite(directionalDy) || directionalDy < LONG_PRESS_VERTICAL_DRAG_DEADZONE_VP) {
    return 0;
  }
  const raw: number = (directionalDy - LONG_PRESS_VERTICAL_DRAG_DEADZONE_VP) * 0.25;
  return Math.min(12, Math.max(0, Math.round(raw)));
}

/**
 * 长按期间上下滑触发倍速锁定 / 取消锁定的纯计算：
 * - 关闭「长按上滑锁定倍速」开关时直接返回未触发且零纵向位移，彻底阻止锁定预览、触感与误锁；
 * - 引入 8vp 纵向防手颤死区与 1vp 整像素量化，消除 120Hz 真机触控微抖引起的顶部长按浮层高频重绘。
 */
export function playerComputeLongPressVerticalArm(
  dy: number,
  isSwipeUnlockActive: boolean,
  unlockMode: string,
  slideUpLockEnabled: boolean = true
): LongPressVerticalResult {
  if (!slideUpLockEnabled) {
    return { armed: false, dragOffsetY: 0 };
  }
  const safeDy: number = Number.isFinite(dy) ? dy : 0;
  if (isSwipeUnlockActive) {
    const isDown: boolean = unlockMode === 'slide_down';
    const armed: boolean = isDown ? safeDy >= 44 : -safeDy >= 44;
    const offset: number = isDown
      ? quantizeLongPressVerticalDragOffset(safeDy)
      : -quantizeLongPressVerticalDragOffset(-safeDy);
    return { armed, dragOffsetY: offset === 0 ? 0 : offset };
  }
  const upOffset: number = quantizeLongPressVerticalDragOffset(-safeDy);
  return {
    armed: -safeDy >= 44,
    dragOffsetY: upOffset > 0 ? -upOffset : 0
  };
}

/**
 * 长按倍速松手结算（单一反馈源铁律）：
 * - 'pill_keep' / 'pill_auto_hide'：顶部「锁定 Xx · 恢复」胶囊即为唯一提示，绝不额外再弹 Toast 造成双提示重叠；
 * - 'toast_only'：关闭顶部恢复胶囊，仅由单条底部轻提示告知已锁定倍速（与点击选倍速提示风格一致）；
 * - 解锁恢复原速时顶部胶囊已消失，由单条 Toast 告知已恢复原速。
 */
export function playerResolveLongPressEndOutcome(input: LongPressEndInput): LongPressEndOutcome {
  const mode: SpeedLockHintMode = normalizeSpeedLockHintMode(input.hintMode, false);
  const pillEnabled: boolean = mode !== 'toast_only';
  const pillAutoHide: boolean = mode === 'pill_auto_hide';

  if (input.swipeUnlockMode && input.slideUpLockEnabled) {
    if (input.unlockArmed) {
      return {
        action: 'unlock',
        shouldSoftHaptic: true,
        nextSpeed: input.speedBeforeBoost,
        keepSpeedLocked: false,
        showSpeedLockPill: false,
        pillAutoHide: false,
        toastMessage: '已取消倍速锁定，恢复 ' + input.speedBeforeBoost + 'x'
      };
    }
    return {
      action: 'keep_locked',
      shouldSoftHaptic: false,
      nextSpeed: input.playbackSpeed,
      keepSpeedLocked: true,
      showSpeedLockPill: pillEnabled,
      pillAutoHide: pillAutoHide,
      toastMessage: (!pillEnabled && input.speedChangedDuringHold === true)
        ? ('已锁定 ' + input.playbackSpeed + 'x 倍速')
        : ''
    };
  }
  if (input.lockArmed && input.slideUpLockEnabled) {
    return {
      action: 'lock',
      shouldSoftHaptic: false,
      nextSpeed: input.playbackSpeed,
      keepSpeedLocked: true,
      showSpeedLockPill: pillEnabled,
      pillAutoHide: pillAutoHide,
      toastMessage: pillEnabled ? '' : ('已锁定 ' + input.playbackSpeed + 'x 倍速')
    };
  }
  return {
    action: 'restore',
    shouldSoftHaptic: input.playbackSpeed !== input.speedBeforeBoost,
    nextSpeed: input.speedBeforeBoost,
    keepSpeedLocked: false,
    showSpeedLockPill: false,
    pillAutoHide: false,
    toastMessage: (input.wasLocked === true && !pillEnabled)
      ? ('已恢复 ' + input.speedBeforeBoost + 'x 倍速')
      : ''
  };
}

/**
 * 有界竖向滑动步进计算（音量 / 亮度共用）：
 * - 正常区间 (minVal, maxVal) 内保持原锚点 (anchorVal, anchorOffsetY) 不变，避免多帧浮点累计误差；
 * - 触达或越过下界 minVal / 上界 maxVal 时，立即将锚点重锚至当前手势偏移 (minVal | maxVal, offsetY)，
 *   消除触底/触顶继续拖动后再反向滑动需先消耗空行程的死区问题，反向起滑首像素即刻生效。
 */
export function playerComputeClampedVerticalStep(
  anchorVal: number,
  offsetY: number,
  anchorOffsetY: number,
  dragSpan: number,
  minVal: number,
  maxVal: number
): ClampedVerticalDragStep {
  const safeMin: number = Number.isFinite(minVal) ? minVal : 0.0;
  const safeMax: number = Number.isFinite(maxVal) && maxVal >= safeMin ? maxVal : safeMin;
  const safeAnchorOffset: number = Number.isFinite(anchorOffsetY) ? anchorOffsetY : 0;
  const safeOffsetY: number = Number.isFinite(offsetY) ? offsetY : safeAnchorOffset;
  const rawAnchor: number = Number.isFinite(anchorVal) ? anchorVal : safeMin;
  const clampedAnchor: number = Math.max(safeMin, Math.min(safeMax, rawAnchor));
  const safeSpan: number = Number.isFinite(dragSpan) && dragSpan > 1 ? dragSpan : 1;

  const raw: number = clampedAnchor - (safeOffsetY - safeAnchorOffset) / safeSpan;
  if (raw <= safeMin) {
    return {
      value: safeMin,
      nextAnchorVal: safeMin,
      nextAnchorOffsetY: safeOffsetY,
      clampedLow: true,
      clampedHigh: false
    };
  }
  if (raw >= safeMax) {
    return {
      value: safeMax,
      nextAnchorVal: safeMax,
      nextAnchorOffsetY: safeOffsetY,
      clampedLow: false,
      clampedHigh: true
    };
  }
  return {
    value: raw,
    nextAnchorVal: clampedAnchor,
    nextAnchorOffsetY: safeAnchorOffset,
    clampedLow: false,
    clampedHigh: false
  };
}

export function playerComputeBrightnessStep(
  startBright: number,
  offsetY: number,
  startOffsetY: number,
  stageH: number,
  isFullscreen: boolean
): BrightnessStepResult {
  const dragSpan: number = isFullscreen
    ? Math.max(220, Math.min(300, stageH * 0.66))
    : Math.max(165, Math.min(220, stageH * 0.85));
  const step: ClampedVerticalDragStep = playerComputeClampedVerticalStep(
    startBright,
    offsetY,
    startOffsetY,
    dragSpan,
    BRIGHTNESS_HAPTIC_MIN,
    BRIGHTNESS_HAPTIC_MAX
  );
  const pct: number = Math.round(step.value * 100);
  return {
    brightness: step.value,
    pct,
    hudText: '亮度 ' + pct + '%',
    nextAnchorVal: step.nextAnchorVal,
    nextAnchorOffsetY: step.nextAnchorOffsetY
  };
}

export function playerComputeZoomHudMetrics(videoScale: number): ZoomHudMetrics {
  const safeScale: number = Math.max(VIDEO_SCALE_MIN, Math.min(VIDEO_SCALE_MAX, videoScale));
  const raw: number = (Math.log(safeScale) / Math.LN2) / 2.0;
  const norm: number = Math.max(-1, Math.min(1, raw));
  const barWidth: number = Math.round(Math.abs(norm) * 52);
  const barStartX: number = norm < 0 ? 52 - barWidth : 52;
  return { norm, barWidth, barStartX };
}

/** 双指缩放松手后的短时单指防误触窗口（毫秒，避免先后抬指误触发亮音/单击） */
export const VIDEO_ZOOM_POST_PINCH_GUARD_MS: number = 150;

/** 双指缩放进行中无持续更新时的 HUD 兜底自动隐藏超时（毫秒，防止外设/系统手势打断漏发结束回调导致悬浮条滞留） */
export const VIDEO_ZOOM_HUD_IDLE_WATCHDOG_MS: number = 2200;

/** 双指捏合会话无持续更新时的残留锁态自愈超时（毫秒，略长于 HUD 兜底并自动调用 finishPinchZoom 解除 isPinching） */
export const VIDEO_ZOOM_PINCH_IDLE_WATCHDOG_MS: number = 2600;

/** 双指缩放松手或切换倍率后的缩放提示淡出延迟（毫秒，留足阅读「画面缩放」说明与还原指引的时间） */
export const VIDEO_ZOOM_HUD_SETTLE_HIDE_MS: number = 1100;

export interface ZoomHudCopy {
  scaleText: string;
  captionText: string;
  a11yText: string;
}

/**
 * 统一构造点播页与直播间共享的画面缩放 HUD 文案（SSOT）：
 * - 明确标示「画面缩放」语义（避免仅有放大镜图标与 4.0x 引发误解为搜索或倍速）；
 * - 缩放态根据当前还原模式给出可操作的复位指引，1.0x 态提示已还原默认比例。
 */
export function playerFormatZoomHudCopy(videoScale: number, pinchZoomMode: string): ZoomHudCopy {
  const safeScale: number = Number.isFinite(videoScale)
    ? Math.max(VIDEO_SCALE_MIN, Math.min(VIDEO_SCALE_MAX, videoScale))
    : 1.0;
  const scaleText: string = formatVideoScale(safeScale);
  const zoomed: boolean = playerIsVideoZoomed(safeScale);
  const captionText: string = zoomed
    ? (pinchZoomMode === 'piliplus' ? '画面缩放 · 点上方按钮可还原' : '画面缩放 · 轻触屏幕可还原')
    : '画面缩放 · 已还原默认比例';
  const a11yText: string = zoomed
    ? ('画面缩放 ' + scaleText + '，' + (pinchZoomMode === 'piliplus' ? '点击上方还原按钮恢复默认' : '轻触屏幕显示还原按钮'))
    : '画面缩放 1.0x，已还原默认比例';
  return { scaleText, captionText, a11yText };
}

/** 播放页 / 直播间工具箱「画面缩放」右侧状态副标题：真实反映当前缩放状态与双指手势开关状态。 */
export function playerFormatToolboxZoomSubtitle(
  isVideoZoomed: boolean,
  videoScale: number,
  pinchZoomOn: boolean
): string {
  if (isVideoZoomed) {
    return formatVideoScale(videoScale) + ' · 单指拖动可平移';
  }
  return pinchZoomOn ? '支持双指捏合 / 0.25x~4x' : '双指手势已关 · 可点选倍率';
}

/** 播放页 / 直播间工具箱「双指缩放手势」快捷开关胶囊文案。 */
export function playerFormatPinchZoomToggleLabel(pinchZoomOn: boolean): string {
  return pinchZoomOn ? '已开启（默认）' : '已关闭';
}

/** 播放页 / 直播间工具箱切换「双指缩放手势」后的轻提示文案。 */
export function playerFormatPinchZoomToggleToast(pinchZoomOn: boolean): string {
  return pinchZoomOn
    ? '已开启双指画面缩放手势（0.25x~4x）'
    : '已关闭双指画面缩放手势（仍可在此手动调节或还原）';
}

/** 活跃双指捏合期间若检测到 3 指及以上触点（如三指下滑截屏/误触手掌），立即收敛捏合防误缩放。 */
export function playerShouldCancelPinchForTouchCount(touchCount: number, isPinching: boolean): boolean {
  return isPinching && Number.isFinite(touchCount) && touchCount >= 3;
}

export interface VideoPanBounds {
  maxX: number;
  maxY: number;
}

export interface VideoPanPoint {
  x: number;
  y: number;
}

export interface VideoPinchStepInput {
  baseScale: number;
  basePanX: number;
  basePanY: number;
  gestureScale: number;
  renderW: number;
  renderH: number;
  stageW: number;
  stageH: number;
  prevHitEdge: boolean;
  prevSide: number;
}

export interface VideoPinchStepResult {
  valid: boolean;
  scale: number;
  panX: number;
  panY: number;
  hitEdge: boolean;
  nextSide: number;
  shouldTickHaptic: boolean;
}

export interface VideoPinchFinishResult {
  scale: number;
  panX: number;
  panY: number;
  snappedToDefault: boolean;
  shouldTickHaptic: boolean;
}

export interface VideoScalePresetResult {
  scale: number;
  panX: number;
  panY: number;
  action: 'reset' | 'recenter' | 'scale';
}

export function playerIsVideoZoomed(scale: number): boolean {
  return Number.isFinite(scale) && Math.abs(scale - 1.0) > VIDEO_SCALE_SNAP_EPS;
}

export function playerCanPinchZoom(
  screenLocked: boolean,
  audioOnlyMode: boolean,
  pinchZoomOn: boolean,
  blockedByHold: boolean = false
): boolean {
  return !screenLocked && !audioOnlyMode && !blockedByHold && pinchZoomOn;
}

/**
 * 计算缩放后画面允许单指平移的最大半幅（vp）：
 * - 放大（>1.0x）：允许平移至画面四边边缘不露黑边；
 * - 缩小（<1.0x）：允许在舞台边界内自由移动缩小后的画面；
 * - 接近 1.0x（吸附区内）：严格归零。
 */
export function playerMaxVideoPanBounds(
  renderW: number,
  renderH: number,
  stageW: number,
  stageH: number,
  scale: number
): VideoPanBounds {
  if (!playerIsVideoZoomed(scale)) {
    return { maxX: 0, maxY: 0 };
  }
  const safeScale: number = Math.max(VIDEO_SCALE_MIN, Math.min(VIDEO_SCALE_MAX, scale));
  const safeRenderW: number = Number.isFinite(renderW) && renderW > 0 ? renderW : 0;
  const safeRenderH: number = Number.isFinite(renderH) && renderH > 0 ? renderH : 0;
  const safeStageW: number = Number.isFinite(stageW) && stageW > 0 ? stageW : 0;
  const safeStageH: number = Number.isFinite(stageH) && stageH > 0 ? stageH : 0;
  return {
    maxX: Math.abs(safeRenderW * safeScale - safeStageW) * 0.5,
    maxY: Math.abs(safeRenderH * safeScale - safeStageH) * 0.5
  };
}

export function playerClampVideoPan(
  panX: number,
  panY: number,
  renderW: number,
  renderH: number,
  stageW: number,
  stageH: number,
  scale: number
): VideoPanPoint {
  if (!playerIsVideoZoomed(scale)) {
    return { x: 0, y: 0 };
  }
  const bounds: VideoPanBounds = playerMaxVideoPanBounds(renderW, renderH, stageW, stageH, scale);
  const safeX: number = Number.isFinite(panX) ? panX : 0;
  const safeY: number = Number.isFinite(panY) ? panY : 0;
  return {
    x: Math.max(-bounds.maxX, Math.min(bounds.maxX, safeX)),
    y: Math.max(-bounds.maxY, Math.min(bounds.maxY, safeY))
  };
}

/**
 * 双指捏合帧步进计算（与点播页 PlayerPage 对齐，供直播间与点播页共享 SSOT）：
 * - 支持 0.25x ~ 4.0x 全区间缩放、触边与跨越 1.0x 触感反馈、以及缩放过程中的平移同步收敛。
 */
export function playerComputePinchZoomStep(input: VideoPinchStepInput): VideoPinchStepResult {
  const safeBaseScale: number = Number.isFinite(input.baseScale)
    ? Math.max(VIDEO_SCALE_MIN, Math.min(VIDEO_SCALE_MAX, input.baseScale))
    : 1.0;
  const safeBasePanX: number = Number.isFinite(input.basePanX) ? input.basePanX : 0;
  const safeBasePanY: number = Number.isFinite(input.basePanY) ? input.basePanY : 0;
  if (!Number.isFinite(input.gestureScale) || input.gestureScale <= 0) {
    return {
      valid: false,
      scale: safeBaseScale,
      panX: safeBasePanX,
      panY: safeBasePanY,
      hitEdge: input.prevHitEdge,
      nextSide: input.prevSide,
      shouldTickHaptic: false
    };
  }
  const rawS: number = safeBaseScale * input.gestureScale;
  const nextS: number = Math.max(VIDEO_SCALE_MIN, Math.min(VIDEO_SCALE_MAX, rawS));
  const atEdge: boolean = rawS <= VIDEO_SCALE_MIN || rawS >= VIDEO_SCALE_MAX;
  let shouldTick: boolean = false;
  let nextHitEdge: boolean = input.prevHitEdge;
  if (atEdge && !input.prevHitEdge) {
    nextHitEdge = true;
    shouldTick = true;
  } else if (!atEdge) {
    nextHitEdge = false;
  }
  const curSide: number = nextS < 1.0 ? -1 : (nextS > 1.0 ? 1 : 0);
  if (input.prevSide !== 0 && curSide !== input.prevSide) {
    shouldTick = true;
  }
  const nextSide: number = curSide !== 0 ? curSide : input.prevSide;

  let nextPanX: number = 0;
  let nextPanY: number = 0;
  if (playerIsVideoZoomed(nextS)) {
    const rawPanX: number = nextS < 1.0
      ? safeBasePanX
      : safeBasePanX * (nextS / Math.max(VIDEO_SCALE_MIN, safeBaseScale));
    const rawPanY: number = nextS < 1.0
      ? safeBasePanY
      : safeBasePanY * (nextS / Math.max(VIDEO_SCALE_MIN, safeBaseScale));
    const clampedPan: VideoPanPoint = playerClampVideoPan(
      rawPanX,
      rawPanY,
      input.renderW,
      input.renderH,
      input.stageW,
      input.stageH,
      nextS
    );
    nextPanX = clampedPan.x;
    nextPanY = clampedPan.y;
  }
  return {
    valid: true,
    scale: nextS,
    panX: nextPanX,
    panY: nextPanY,
    hitEdge: nextHitEdge,
    nextSide: nextSide,
    shouldTickHaptic: shouldTick
  };
}

/** 双指捏合松手结算：处于 1.0x 吸附区内自动回正并清零平移，其余情况约束平移不越界。 */
export function playerFinishPinchZoom(
  scale: number,
  panX: number,
  panY: number,
  renderW: number,
  renderH: number,
  stageW: number,
  stageH: number
): VideoPinchFinishResult {
  const safeScale: number = Number.isFinite(scale)
    ? Math.max(VIDEO_SCALE_MIN, Math.min(VIDEO_SCALE_MAX, scale))
    : 1.0;
  if (!playerIsVideoZoomed(safeScale)) {
    return {
      scale: 1.0,
      panX: 0,
      panY: 0,
      snappedToDefault: true,
      shouldTickHaptic: safeScale !== 1.0
    };
  }
  const clamped: VideoPanPoint = playerClampVideoPan(panX, panY, renderW, renderH, stageW, stageH, safeScale);
  return {
    scale: safeScale,
    panX: clamped.x,
    panY: clamped.y,
    snappedToDefault: false,
    shouldTickHaptic: false
  };
}

/** 工具箱画面缩放预设结算（0.25x ~ 4.0x）：点 1.0x 还原、重按已激活档位且已平移时居中复位、其余切换倍率并约束平移。 */
export function playerResolveVideoScalePreset(
  targetScale: number,
  currentScale: number,
  currentPanX: number,
  currentPanY: number,
  renderW: number,
  renderH: number,
  stageW: number,
  stageH: number
): VideoScalePresetResult {
  const safeTarget: number = Number.isFinite(targetScale)
    ? Math.max(VIDEO_SCALE_MIN, Math.min(VIDEO_SCALE_MAX, targetScale))
    : 1.0;
  if (!playerIsVideoZoomed(safeTarget)) {
    return { scale: 1.0, panX: 0, panY: 0, action: 'reset' };
  }
  const tol: number = safeTarget < 1.0 ? 0.03 : 0.05;
  const alreadyActive: boolean = Number.isFinite(currentScale) && Math.abs(currentScale - safeTarget) <= tol;
  const safePanX: number = Number.isFinite(currentPanX) ? currentPanX : 0;
  const safePanY: number = Number.isFinite(currentPanY) ? currentPanY : 0;
  if (alreadyActive && (Math.abs(safePanX) > 1 || Math.abs(safePanY) > 1)) {
    return { scale: safeTarget, panX: 0, panY: 0, action: 'recenter' };
  }
  const clamped: VideoPanPoint = playerClampVideoPan(
    safePanX,
    safePanY,
    renderW,
    renderH,
    stageW,
    stageH,
    safeTarget
  );
  return { scale: safeTarget, panX: clamped.x, panY: clamped.y, action: 'scale' };
}

/** 一键还原缩放胶囊可见性判定：PiliPlus 模式常驻，自由模式随控制栏显隐。 */
export function playerShouldShowZoomResetPill(
  videoScale: number,
  screenLocked: boolean,
  audioOnlyMode: boolean,
  isPinching: boolean,
  pinchZoomMode: string,
  controlsVisible: boolean,
  longPressBoosting: boolean = false
): boolean {
  return playerIsVideoZoomed(videoScale) &&
    !screenLocked &&
    !audioOnlyMode &&
    !isPinching &&
    !longPressBoosting &&
    (pinchZoomMode === 'piliplus' || controlsVisible);
}

export function playerFindNearestLongSlideSpeedIdx(
  targetSpeed: number,
  speeds: number[] = LONG_SLIDE_SPEEDS
): number {
  let baseIdx: number = Math.min(4, Math.max(0, speeds.length - 1));
  let bestDiff: number = 99;
  for (let i = 0; i < speeds.length; i++) {
    const diff: number = Math.abs(speeds[i] - targetSpeed);
    if (diff < bestDiff) {
      bestDiff = diff;
      baseIdx = i;
    }
  }
  return baseIdx;
}

/**
 * 独立的播放页手势与浮层 HUD 响应式模型（ArkUI V1 `@Observed` + `@ObjectLink`）：
 * - 将原散落在 `PlayerPage.ets` 的 18 个 HUD `@State` 与 4 个自动隐藏定时器彻底物理隔离；
 * - 拖动亮度/音量/进度/长按倍速时仅重绘浮层子组件，不触发 2 万行 `PlayerPage` 整树重排。
 */
@Observed
export class PlayerGestureHudModel {
  // 亮度 / 音量中心胶囊 HUD
  gestureHudText: string = '';
  gestureHudKind: string = ''; // 'volume' | 'brightness' | ''
  gestureHudPct: number = 0;
  gestureHudRatio: number = 0;

  // 双指缩放与全景 FOV HUD
  zoomHudVisible: boolean = false;
  vrFovHudVisible: boolean = false;

  // 长按倍速与上滑锁定胶囊 HUD
  longPressBoosting: boolean = false;
  /** 长按倍速期间浮层是否可见（与 `longPressBoosting` 解耦，支持按设定时长自动淡出并在调速/锁速时即时唤醒）。 */
  longPressHudVisible: boolean = false;
  keyboardSpeedBoosting: boolean = false;
  speedLockedBySlide: boolean = false;
  speedLockPillVisible: boolean = false;
  longPressLockArmed: boolean = false;
  longPressEnteredFromLocked: boolean = false;
  longPressUnlockArmed: boolean = false;
  longPressDragOffsetY: number = 0;

  // 快进取消 / 取消态淡出 / 三区双击累加 / 中区竖滑进退全屏 HUD
  seekCancelArmed: boolean = false;
  seekCancelFading: boolean = false;
  seekCancelFadeOpacity: number = 1.0;
  seekCancelFadeText: string = '';
  dblSeekSide: string = ''; // 'left' | 'right' | ''
  dblSeekAccumSec: number = 0;
  fsSwipeHudText: string = '';
  fsSwipeHudIsDown: boolean = false;
  fsSwipeHudIconKind: string = ''; // '' (竖滑箭头) | 'pinch_enter' | 'pinch_exit'
  fsSwipeArmed: boolean = false;

  // 内部自动隐藏定时器（统一在 disposeTimers 释放，防泄漏与竞态）
  private zoomHudHideTimer: number = -1;
  private longPressHudHideTimer: number = -1;
  private speedLockPillHideTimer: number = -1;
  private dblSeekResetTimer: number = -1;
  private vrFovHudTimer: number = -1;
  private seekCancelFadeStepTimer: number = -1;
  private seekCancelFadeEndTimer: number = -1;

  setBrightnessHud(brightness: number): void {
    const safe: number = Number.isFinite(brightness) ? brightness : 0.5;
    const clamped: number = Math.max(BRIGHTNESS_HAPTIC_MIN, Math.min(BRIGHTNESS_HAPTIC_MAX, safe));
    const pct: number = Math.round(clamped * 100);
    const nextText: string = '亮度 ' + pct + '%';
    if (this.gestureHudKind !== 'brightness') {
      this.gestureHudKind = 'brightness';
    }
    if (Math.abs(this.gestureHudRatio - clamped) >= 0.002 || this.gestureHudPct !== pct || this.gestureHudText !== nextText) {
      this.gestureHudRatio = clamped;
    }
    if (this.gestureHudPct !== pct) {
      this.gestureHudPct = pct;
    }
    if (this.gestureHudText !== nextText) {
      this.gestureHudText = nextText;
    }
  }

  setVolumeHud(ratio: number): void {
    const clamped: number = Math.max(0.0, Math.min(1.0, ratio));
    const pct: number = Math.round(clamped * 100);
    const nextText: string = '音量 ' + pct + '%';
    if (this.gestureHudKind !== 'volume') {
      this.gestureHudKind = 'volume';
    }
    if (Math.abs(this.gestureHudRatio - clamped) >= 0.002 || this.gestureHudPct !== pct || this.gestureHudText !== nextText) {
      this.gestureHudRatio = clamped;
    }
    if (this.gestureHudPct !== pct) {
      this.gestureHudPct = pct;
    }
    if (this.gestureHudText !== nextText) {
      this.gestureHudText = nextText;
    }
  }

  clearCenterBarHud(): void {
    this.gestureHudKind = '';
    this.gestureHudText = '';
  }

  clearFsSwipeHud(): void {
    this.fsSwipeArmed = false;
    this.fsSwipeHudText = '';
    this.fsSwipeHudIconKind = '';
  }

  clearZoomHudTimer(): void {
    if (this.zoomHudHideTimer >= 0) {
      clearTimeout(this.zoomHudHideTimer);
      this.zoomHudHideTimer = -1;
    }
  }

  showZoomHud(autoHideDelayMs: number = 0): void {
    this.clearZoomHudTimer();
    this.zoomHudVisible = true;
    if (autoHideDelayMs > 0) {
      this.scheduleHideZoomHud(autoHideDelayMs);
    }
  }

  scheduleHideZoomHud(delayMs: number = VIDEO_ZOOM_HUD_SETTLE_HIDE_MS): void {
    this.clearZoomHudTimer();
    this.zoomHudHideTimer = setTimeout(() => {
      this.zoomHudHideTimer = -1;
      this.zoomHudVisible = false;
    }, delayMs);
  }

  hideZoomHudNow(): void {
    this.clearZoomHudTimer();
    this.zoomHudVisible = false;
  }

  clearSpeedLockPillHideTimer(): void {
    if (this.speedLockPillHideTimer >= 0) {
      clearTimeout(this.speedLockPillHideTimer);
      this.speedLockPillHideTimer = -1;
    }
  }

  scheduleSpeedLockPillAutoHide(autoHide: boolean, delayMs: number = SPEED_LOCK_PILL_AUTO_HIDE_MS): void {
    this.clearSpeedLockPillHideTimer();
    this.speedLockPillVisible = true;
    if (autoHide) {
      this.speedLockPillHideTimer = setTimeout(() => {
        this.speedLockPillHideTimer = -1;
        this.speedLockPillVisible = false;
      }, delayMs);
    }
  }

  hideSpeedLockPillOnly(): void {
    this.clearSpeedLockPillHideTimer();
    this.speedLockPillVisible = false;
  }

  isSpeedLockedPillShowing(autoHide: boolean, hintMode?: string): boolean {
    if (!this.speedLockedBySlide) {
      return false;
    }
    const resolved: SpeedLockHintMode = normalizeSpeedLockHintMode(hintMode, autoHide);
    if (resolved === 'toast_only') {
      return false;
    }
    if (resolved === 'pill_auto_hide') {
      return this.speedLockPillVisible;
    }
    return true;
  }

  clearSpeedLockState(): void {
    this.clearSpeedLockPillHideTimer();
    this.speedLockedBySlide = false;
    this.speedLockPillVisible = false;
    this.longPressLockArmed = false;
    this.longPressEnteredFromLocked = false;
    this.longPressUnlockArmed = false;
    this.longPressDragOffsetY = 0;
  }

  clearLongPressHudHideTimer(): void {
    if (this.longPressHudHideTimer >= 0) {
      clearTimeout(this.longPressHudHideTimer);
      this.longPressHudHideTimer = -1;
    }
  }

  scheduleLongPressHudAutoHide(delayMs: number): void {
    this.clearLongPressHudHideTimer();
    if (!this.longPressBoosting || this.keyboardSpeedBoosting || !Number.isFinite(delayMs) || delayMs <= 0) {
      return;
    }
    if (this.longPressLockArmed || this.longPressUnlockArmed) {
      return;
    }
    this.longPressHudHideTimer = setTimeout(() => {
      this.longPressHudHideTimer = -1;
      if (this.longPressBoosting && !this.keyboardSpeedBoosting && !this.longPressLockArmed && !this.longPressUnlockArmed) {
        this.longPressHudVisible = false;
      }
    }, Math.round(delayMs));
  }

  /** 长按期间切换倍速或解除锁区时立即唤醒浮层，并在存在自动隐藏策略时重新计时。 */
  wakeLongPressHud(autoHideDelayMs: number = 0): void {
    if (!this.longPressBoosting || this.keyboardSpeedBoosting) {
      return;
    }
    this.longPressHudVisible = true;
    if (this.longPressLockArmed || this.longPressUnlockArmed) {
      this.clearLongPressHudHideTimer();
      return;
    }
    if (Number.isFinite(autoHideDelayMs) && autoHideDelayMs > 0) {
      this.scheduleLongPressHudAutoHide(autoHideDelayMs);
    } else {
      this.clearLongPressHudHideTimer();
    }
  }

  /** 仅当纵向量化位移真实变化时才写入 `@Observed` 字段，避免 120Hz TouchMove 对未变化的 `dragOffsetY` 反复触发子组件刷新。 */
  setLongPressDragOffsetY(nextOffsetY: number): boolean {
    const clean: number = Number.isFinite(nextOffsetY) ? (nextOffsetY === 0 ? 0 : nextOffsetY) : 0;
    if (this.longPressDragOffsetY === clean) {
      return false;
    }
    this.longPressDragOffsetY = clean;
    return true;
  }

  /** 进入上滑锁定/下滑解锁确认区期间保持浮层常显，防止松手前提示消失。 */
  holdLongPressHudVisible(): void {
    if (!this.longPressBoosting) {
      return;
    }
    this.clearLongPressHudHideTimer();
    this.longPressHudVisible = true;
  }

  beginLongPress(wasLocked: boolean, autoHideDelayMs: number = 0): void {
    this.clearSpeedLockPillHideTimer();
    this.clearLongPressHudHideTimer();
    this.longPressBoosting = true;
    this.longPressHudVisible = true;
    this.keyboardSpeedBoosting = false;
    this.longPressEnteredFromLocked = wasLocked;
    this.longPressLockArmed = false;
    this.longPressUnlockArmed = false;
    this.longPressDragOffsetY = 0;
    this.speedLockPillVisible = false;
    this.speedLockedBySlide = false;
    if (Number.isFinite(autoHideDelayMs) && autoHideDelayMs > 0) {
      this.scheduleLongPressHudAutoHide(autoHideDelayMs);
    }
  }

  beginKeyboardSpeedBoost(wasLocked: boolean): void {
    this.clearSpeedLockPillHideTimer();
    this.clearLongPressHudHideTimer();
    this.longPressBoosting = true;
    this.longPressHudVisible = true;
    this.keyboardSpeedBoosting = true;
    this.longPressEnteredFromLocked = wasLocked;
    this.longPressLockArmed = false;
    this.longPressUnlockArmed = false;
    this.longPressDragOffsetY = 0;
    this.speedLockPillVisible = false;
    this.speedLockedBySlide = false;
  }

  clearLongPressActiveFlags(): void {
    this.clearLongPressHudHideTimer();
    this.longPressBoosting = false;
    this.longPressHudVisible = false;
    this.keyboardSpeedBoosting = false;
    this.longPressLockArmed = false;
    this.longPressUnlockArmed = false;
    this.longPressEnteredFromLocked = false;
    this.longPressDragOffsetY = 0;
  }

  /** 彻底复位长按倍速与上滑锁定全部标志及定时器（切视频重置倍速或手动恢复原速时调用）。 */
  resetSpeedLockAll(): void {
    this.clearLongPressActiveFlags();
    this.clearSpeedLockState();
  }

  clearDblSeekTimer(): void {
    if (this.dblSeekResetTimer >= 0) {
      clearTimeout(this.dblSeekResetTimer);
      this.dblSeekResetTimer = -1;
    }
  }

  triggerStackDoubleSeek(side: string, seekSec: number): void {
    this.clearDblSeekTimer();
    if (this.dblSeekSide === side) {
      this.dblSeekAccumSec += seekSec;
    } else {
      this.dblSeekSide = side;
      this.dblSeekAccumSec = seekSec;
    }
    this.dblSeekResetTimer = setTimeout(() => {
      this.dblSeekResetTimer = -1;
      this.dblSeekSide = '';
      this.dblSeekAccumSec = 0;
    }, 850);
  }

  clearVrFovHudTimer(): void {
    if (this.vrFovHudTimer >= 0) {
      clearTimeout(this.vrFovHudTimer);
      this.vrFovHudTimer = -1;
    }
  }

  showVrFovHud(keepOpen: boolean): void {
    this.clearVrFovHudTimer();
    this.vrFovHudVisible = true;
    if (!keepOpen) {
      this.vrFovHudTimer = setTimeout(() => {
        this.vrFovHudTimer = -1;
        this.vrFovHudVisible = false;
      }, 900);
    }
  }

  hideVrFovHudNow(): void {
    this.clearVrFovHudTimer();
    this.vrFovHudVisible = false;
  }

  clearSeekCancelFadeTimers(): void {
    if (this.seekCancelFadeStepTimer >= 0) {
      clearTimeout(this.seekCancelFadeStepTimer);
      this.seekCancelFadeStepTimer = -1;
    }
    if (this.seekCancelFadeEndTimer >= 0) {
      clearTimeout(this.seekCancelFadeEndTimer);
      this.seekCancelFadeEndTimer = -1;
    }
  }

  /** 立即终止上滑取消淡出态并还原不透明度（新一次拖动开始、旋转或切后台时调用）。 */
  clearSeekCancelFadeOut(): void {
    this.clearSeekCancelFadeTimers();
    this.seekCancelFading = false;
    this.seekCancelFadeOpacity = 1.0;
    this.seekCancelFadeText = '';
  }

  /** 上滑取消跳转松手后展示短暂取消态并平滑淡出（无额外重复 Toast，不拦截后续手势）。 */
  triggerSeekCancelFadeOut(
    label: string = '已取消跳转',
    holdMs: number = SEEK_CANCEL_FADE_HOLD_MS,
    totalMs: number = SEEK_CANCEL_FADE_TOTAL_MS
  ): void {
    this.clearSeekCancelFadeTimers();
    this.seekCancelArmed = false;
    this.seekCancelFadeText = label;
    this.seekCancelFadeOpacity = 1.0;
    this.seekCancelFading = true;
    const safeHold: number = Number.isFinite(holdMs) && holdMs >= 0 ? Math.round(holdMs) : SEEK_CANCEL_FADE_HOLD_MS;
    const safeTotal: number = Number.isFinite(totalMs) && totalMs > safeHold
      ? Math.round(totalMs)
      : Math.max(safeHold + 120, SEEK_CANCEL_FADE_TOTAL_MS);
    this.seekCancelFadeStepTimer = setTimeout(() => {
      this.seekCancelFadeStepTimer = -1;
      if (this.seekCancelFading) {
        this.seekCancelFadeOpacity = 0.0;
      }
    }, safeHold);
    this.seekCancelFadeEndTimer = setTimeout(() => {
      this.seekCancelFadeEndTimer = -1;
      this.seekCancelFading = false;
      this.seekCancelFadeOpacity = 1.0;
      this.seekCancelFadeText = '';
    }, safeTotal);
  }

  /** 清理瞬态拖拽与浮层 HUD（切后台、旋转、捏合抢占、视频切换统一调用）。 */
  resetTransientOverlays(): void {
    this.seekCancelArmed = false;
    this.clearSeekCancelFadeOut();
    this.clearFsSwipeHud();
    this.clearCenterBarHud();
    this.hideZoomHudNow();
  }

  /** 释放全部内部定时器，必须在 `aboutToDisappear` 中调用。 */
  disposeTimers(): void {
    this.clearZoomHudTimer();
    this.clearLongPressHudHideTimer();
    this.clearSpeedLockPillHideTimer();
    this.clearDblSeekTimer();
    this.clearVrFovHudTimer();
    this.clearSeekCancelFadeTimers();
  }
}

export interface PlayPauseControlsOutcome {
  isPausing: boolean;
  silentPause: boolean;
  controlsAction: 'hide' | 'show' | 'keep';
  clearControlTimers: boolean;
  scheduleAutoHide: boolean;
}

/**
 * 统一决策双击画面与键盘播放/暂停快捷键（Space / K / 媒体播放暂停键）的控制栏显隐与静默暂停态：
 * - 开启「双击暂停不呼出控制栏」（`silentPauseEnabled === true`）时：
 *   - 暂停：立即收起或保持隐藏控制栏并清理待触发定时器，同时标记 `silentPause = true` 抑制中央播放键与侧边按钮；
 *   - 续播：不主动呼出控制栏（保持原显隐态），仅当控制栏本就可见时续期自动隐藏定时器；
 * - 未开启时：暂停与续播均呼出控制栏并重启自动隐藏定时器。
 */
export function resolvePlayPauseControlsOutcome(
  isCurrentlyPlaying: boolean,
  silentPauseEnabled: boolean,
  controlsCurrentlyVisible: boolean
): PlayPauseControlsOutcome {
  if (silentPauseEnabled) {
    if (isCurrentlyPlaying) {
      return {
        isPausing: true,
        silentPause: true,
        controlsAction: 'hide',
        clearControlTimers: true,
        scheduleAutoHide: false
      };
    }
    return {
      isPausing: false,
      silentPause: false,
      controlsAction: 'keep',
      clearControlTimers: false,
      scheduleAutoHide: controlsCurrentlyVisible
    };
  }
  return {
    isPausing: isCurrentlyPlaying,
    silentPause: false,
    controlsAction: 'show',
    clearControlTimers: false,
    scheduleAutoHide: true
  };
}
