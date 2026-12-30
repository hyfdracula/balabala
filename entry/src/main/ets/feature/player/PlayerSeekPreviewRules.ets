/**
 * 播放页与 Story 竖屏连刷共用的进度条缩略图跟手预览、5 秒步进与上滑取消淡出纯逻辑核心（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 统一规范 `seekPreviewStyle`（进度条上方跟手缩略图 vs 画面居中经典预览）与 `slideSeekStepSec`（1s 连续 / 5s 步进 / 10s 步进）；
 * - 统一提供横向滑动步进量化（含短视频自动退化 1s 与首尾端点精确可达），不改变直接拖 Slider 的精细跟手体验；
 * - 统一提供上滑取消迟滞状态机（横滑画面与直接拖动进度条共用）；
 * - 统一计算各端（直板半屏/全屏、阔折叠、三折叠、平板分栏、Story 竖屏）进度条轨道范围与缩略图卡片防越界坐标。
 */

export type SeekPreviewStyle = 'follow_bar' | 'center';

export const SEEK_PREVIEW_STYLE_FOLLOW_BAR: SeekPreviewStyle = 'follow_bar';
export const SEEK_PREVIEW_STYLE_CENTER: SeekPreviewStyle = 'center';
export const SEEK_PREVIEW_STYLE_DEFAULT: SeekPreviewStyle = SEEK_PREVIEW_STYLE_FOLLOW_BAR;

export const SLIDE_SEEK_STEP_SEC_OPTIONS: number[] = [1, 5, 10];
export const SLIDE_SEEK_STEP_SEC_DEFAULT: number = 1;

/** 上滑取消跳转进入取消态阈值（vp）与回拉解除滞回阈值（vp），防手指悬停边界抖动 */
export const SEEK_CANCEL_ARM_VP: number = 48;
export const SEEK_CANCEL_RELEASE_VP: number = 34;

/** 松手取消后「已取消跳转」取消态停留与淡出总时长（ms） */
export const SEEK_CANCEL_FADE_HOLD_MS: number = 50;
export const SEEK_CANCEL_FADE_ANIM_MS: number = 240;
export const SEEK_CANCEL_FADE_TOTAL_MS: number = 320;

export function normalizeSeekPreviewStyle(raw: string | undefined): SeekPreviewStyle {
  if (raw === SEEK_PREVIEW_STYLE_CENTER) {
    return SEEK_PREVIEW_STYLE_CENTER;
  }
  return SEEK_PREVIEW_STYLE_FOLLOW_BAR;
}

export function normalizeSlideSeekStepSec(raw: number | undefined): number {
  if (raw === undefined || !Number.isFinite(raw)) {
    return SLIDE_SEEK_STEP_SEC_DEFAULT;
  }
  const rounded: number = Math.round(raw);
  if (rounded === 5 || rounded === 10) {
    return rounded;
  }
  return 1;
}

export function seekPreviewStyleShortLabel(raw: string | undefined): string {
  return normalizeSeekPreviewStyle(raw) === SEEK_PREVIEW_STYLE_CENTER
    ? '画面居中（经典）'
    : '进度条上方跟手';
}

export function seekPreviewStyleOptionLabel(style: SeekPreviewStyle): string {
  return style === SEEK_PREVIEW_STYLE_CENTER
    ? '画面居中预览（经典）'
    : '进度条上方跟手缩略图（默认）';
}

export function seekPreviewStyleOptionDesc(style: SeekPreviewStyle): string {
  return style === SEEK_PREVIEW_STYLE_CENTER
    ? '保持原有画面正中预览卡片；同样支持上滑取消淡出与无帧降级时间码'
    : '缩略图浮卡紧贴进度条上方随手指水平移动，叠加目标时间码实时刷新，上滑取消时淡出';
}

export function seekPreviewStyleToastText(raw: string | undefined): string {
  return normalizeSeekPreviewStyle(raw) === SEEK_PREVIEW_STYLE_CENTER
    ? '已切换为经典画面居中进度预览'
    : '已开启进度条上方跟手缩略图预览';
}

export function slideSeekStepShortLabel(raw: number | undefined): string {
  const step: number = normalizeSlideSeekStepSec(raw);
  if (step === 5) {
    return '5 秒步进';
  }
  if (step === 10) {
    return '10 秒步进';
  }
  return '1 秒（连续）';
}

export function slideSeekStepOptionLabel(stepSec: number): string {
  const step: number = normalizeSlideSeekStepSec(stepSec);
  if (step === 5) {
    return '5 秒（快捷步进）';
  }
  if (step === 10) {
    return '10 秒（大步快进）';
  }
  return '1 秒（精细连续 · 默认）';
}

export function slideSeekStepOptionDesc(stepSec: number): string {
  const step: number = normalizeSlideSeekStepSec(stepSec);
  if (step === 5) {
    return '横向滑动画面按 5 秒整档快进/快退（直接拖进度条仍保持精细连续）';
  }
  if (step === 10) {
    return '长视频横滑按 10 秒整档快速跳过（直接拖进度条仍保持精细连续）';
  }
  return '保留原有逐秒平滑横滑手感，小幅滑动精确到秒';
}

export function slideSeekStepToastText(raw: number | undefined): string {
  const step: number = normalizeSlideSeekStepSec(raw);
  if (step === 5) {
    return '横向滑动快进已设为 5 秒步进';
  }
  if (step === 10) {
    return '横向滑动快进已设为 10 秒步进';
  }
  return '横向滑动快进已恢复 1 秒精细连续';
}

export interface SlideSeekTargetResult {
  targetMs: number;
  appliedDeltaMs: number;
  effectiveStepSec: number;
}

/**
 * 将横向滑动产生的原始增量 `rawDeltaMs` 按配置步进（1s / 5s / 10s）结算为目标播放时间：
 * - 以起手位置 `startMs` 为对称锚点量化相对步进（`+5s / +10s / -5s`），零偏移不跳动；
 * - 触及 `0` 或 `durationMs` 边界时直接吸附至精确端点，确保始终能拉到片头与片尾；
 * - 当视频总时长不超过单步步长（如 4s 超短视频）时自动退化为 1s 连续，避免无法微调。
 */
export function playerApplySlideSeekStepMs(
  startMs: number,
  rawDeltaMs: number,
  durationMs: number,
  stepSec: number
): SlideSeekTargetResult {
  const safeDur: number = Number.isFinite(durationMs) && durationMs > 0 ? durationMs : 0;
  if (safeDur <= 0) {
    return { targetMs: 0, appliedDeltaMs: 0, effectiveStepSec: 1 };
  }
  const safeStart: number = Number.isFinite(startMs)
    ? Math.max(0, Math.min(safeDur, startMs))
    : 0;
  const safeDelta: number = Number.isFinite(rawDeltaMs) ? rawDeltaMs : 0;
  const normStep: number = normalizeSlideSeekStepSec(stepSec);
  const stepMs: number = normStep * 1000;

  if (normStep <= 1 || safeDur <= stepMs) {
    const targetMs: number = Math.max(0, Math.min(safeDur, safeStart + safeDelta));
    return {
      targetMs,
      appliedDeltaMs: targetMs - safeStart,
      effectiveStepSec: 1
    };
  }

  const rawTarget: number = safeStart + safeDelta;
  let targetMs: number = safeStart;
  if (rawTarget <= 0) {
    targetMs = 0;
  } else if (rawTarget >= safeDur) {
    targetMs = safeDur;
  } else {
    const steps: number = Math.round(safeDelta / stepMs);
    const quantizedDelta: number = steps === 0 ? 0 : (steps * stepMs);
    targetMs = Math.max(0, Math.min(safeDur, safeStart + quantizedDelta));
  }
  const appliedDeltaMs: number = targetMs - safeStart;
  return {
    targetMs,
    appliedDeltaMs: appliedDeltaMs === 0 ? 0 : appliedDeltaMs,
    effectiveStepSec: normStep
  };
}

/** 格式化横向滑动相对步进角标（如 `+5s` / `-10s`；无变化时返回空串）。 */
export function formatSeekDeltaBadgeText(appliedDeltaMs: number): string {
  if (!Number.isFinite(appliedDeltaMs)) {
    return '';
  }
  const sec: number = Math.round(appliedDeltaMs / 1000);
  if (sec > 0) {
    return '+' + String(sec) + 's';
  }
  if (sec < 0) {
    return String(sec) + 's';
  }
  return '';
}

/**
 * 统一判定横滑或进度条拖动上滑取消态（含迟滞区间防止临界抖动）：
 * - `offsetY <= -armThresholdVp` 进入取消态；
 * - 已进入取消态后须回拉至 `offsetY > -releaseThresholdVp` 才恢复正常跳转。
 */
export function evalSeekCancelArmed(
  offsetY: number,
  currentlyArmed: boolean,
  cancelUpEnabled: boolean,
  armThresholdVp: number = SEEK_CANCEL_ARM_VP,
  releaseThresholdVp: number = SEEK_CANCEL_RELEASE_VP
): boolean {
  if (!cancelUpEnabled || !Number.isFinite(offsetY)) {
    return false;
  }
  const safeArm: number = Number.isFinite(armThresholdVp) && armThresholdVp > 0
    ? armThresholdVp
    : SEEK_CANCEL_ARM_VP;
  const safeRelease: number = Number.isFinite(releaseThresholdVp) && releaseThresholdVp > 0
    ? Math.min(safeArm, releaseThresholdVp)
    : Math.min(safeArm, SEEK_CANCEL_RELEASE_VP);
  if (currentlyArmed) {
    return offsetY <= -safeRelease;
  }
  return offsetY <= -safeArm;
}

export interface SeekPreviewShotBox {
  width: number;
  height: number;
}

/**
 * 按当前视频舞台尺寸与雪碧图单格宽高比自适应计算缩略图预览框尺寸（vp）：
 * - 常规全屏 / 大屏：宽约 160vp（高上限 96vp）；
 * - 常规半屏：宽约 128vp（高上限 76vp）；
 * - 超矮舞台（如高界面缩放 / 小窗 / 分屏 < 190vp）：按可用净高收缩，绝不顶撞顶栏或被裁切。
 */
export function computeSeekPreviewShotBox(
  stageW: number,
  stageH: number,
  isFullscreen: boolean,
  imgXSize: number,
  imgYSize: number
): SeekPreviewShotBox {
  const safeStageW: number = Number.isFinite(stageW) && stageW > 0 ? stageW : 390;
  const safeStageH: number = Number.isFinite(stageH) && stageH > 0 ? stageH : 220;
  const rawRatio: number = (Number.isFinite(imgXSize) && imgXSize > 0 && Number.isFinite(imgYSize) && imgYSize > 0)
    ? (imgXSize / imgYSize)
    : (16 / 9);
  const ratio: number = Math.max(0.5, Math.min(2.5, rawRatio));

  const large: boolean = isFullscreen || safeStageH >= 300;
  const stageMaxW: number = Math.max(84, Math.floor(safeStageW * 0.48));
  let maxW: number = Math.min(stageMaxW, large ? 160 : (safeStageH < 260 ? 114 : 128));
  let maxH: number = large ? 92 : (safeStageH < 260 ? 64 : 74);

  // 矮舞台纵向保护：为顶部栏与底部进度条留出足够呼吸空间
  if (safeStageH < 200) {
    maxH = Math.min(maxH, Math.max(44, Math.floor(safeStageH * 0.32)));
    maxW = Math.min(maxW, Math.round(maxH * ratio));
  }

  const hAtMaxW: number = Math.round(maxW / ratio);
  if (hAtMaxW <= maxH) {
    return {
      width: Math.max(56, maxW),
      height: Math.max(42, hAtMaxW)
    };
  }
  return {
    width: Math.max(48, Math.round(maxH * ratio)),
    height: Math.max(42, maxH)
  };
}

export interface SeekPreviewTrackInput {
  stageW: number;
  controlsVisible: boolean;
  hideProgressBar: boolean;
  useTwoRowBottomBar: boolean;
  fsBottomRowOrder: string; // 'progress_top' | 'actions_top'
  isFullscreen: boolean;
  isPortraitFullscreen: boolean;
  portraitFsProgressPos: string; // 'bottom' | 'safe'
  bottomInset: number;
  leftPadVp: number;
  rightPadVp: number;
  bottomPadVp: number;
  sliderRowHeight: number;
  row2Height: number;
  bottomColumnSpace: number;
  hasChapters: boolean;
  chapterHostHeight: number;
  chapterBottomGap: number;
  hasHighEnergy: boolean;
  highEnergyWaveHeight: number;
  classicLeftChromeVp: number;
  classicRightChromeVp: number;
  timeTextWidthVp: number;
}

export interface SeekPreviewTrackBounds {
  trackLeftVp: number;
  trackRightVp: number;
  anchorBottomVp: number;
}

/**
 * 计算普通播放页在所有布局形态下进度条轨道的水平起止范围与浮卡底边锚定高度（距舞台底边 vp）：
 * - 覆盖双行底栏（`progress_top` / `actions_top`）、经典单行底栏、隐藏控制栏时的细进度条以及全屏安全区。
 */
export function computePlayerSeekPreviewTrack(input: SeekPreviewTrackInput): SeekPreviewTrackBounds {
  const safeW: number = Number.isFinite(input.stageW) && input.stageW > 0 ? input.stageW : 390;
  const safeLeftPad: number = Number.isFinite(input.leftPadVp) && input.leftPadVp >= 0 ? input.leftPadVp : 12;
  const safeRightPad: number = Number.isFinite(input.rightPadVp) && input.rightPadVp >= 0 ? input.rightPadVp : 12;
  const safeBotPad: number = Number.isFinite(input.bottomPadVp) && input.bottomPadVp >= 0 ? input.bottomPadVp : 8;
  const safeSliderH: number = Number.isFinite(input.sliderRowHeight) && input.sliderRowHeight > 0 ? input.sliderRowHeight : 28;
  const safeRow2H: number = Number.isFinite(input.row2Height) && input.row2Height > 0 ? input.row2Height : 36;
  const safeColGap: number = Number.isFinite(input.bottomColumnSpace) && input.bottomColumnSpace >= 0 ? input.bottomColumnSpace : 4;
  const safeTimeW: number = Number.isFinite(input.timeTextWidthVp) && input.timeTextWidthVp > 0 ? input.timeTextWidthVp : 46;
  const safeBotInset: number = Number.isFinite(input.bottomInset) && input.bottomInset > 0 ? input.bottomInset : 0;

  if (!input.controlsVisible || input.hideProgressBar) {
    const edgeInset: number = Math.max(12, Math.min(28, safeLeftPad));
    const safeEdgeRight: number = Math.max(12, Math.min(28, safeRightPad));
    const thinBaseY: number = (input.isFullscreen && input.isPortraitFullscreen && input.portraitFsProgressPos === 'safe')
      ? (safeBotInset + 14)
      : (input.isFullscreen && input.isPortraitFullscreen ? Math.max(14, safeBotInset * 0.45 + 10) : 14);
    const trackL: number = Math.min(safeW * 0.25, edgeInset);
    const trackR: number = Math.max(trackL + 40, safeW - safeEdgeRight);
    return {
      trackLeftVp: trackL,
      trackRightVp: trackR,
      anchorBottomVp: thinBaseY
    };
  }

  let trackL: number = safeLeftPad + safeTimeW;
  let trackR: number = safeW - safeRightPad - safeTimeW;
  if (!input.useTwoRowBottomBar) {
    const leftChrome: number = Number.isFinite(input.classicLeftChromeVp) && input.classicLeftChromeVp > 0
      ? input.classicLeftChromeVp : 38;
    const rightChrome: number = Number.isFinite(input.classicRightChromeVp) && input.classicRightChromeVp > 0
      ? input.classicRightChromeVp : 38;
    trackL = safeLeftPad + leftChrome + safeTimeW;
    trackR = safeW - safeRightPad - rightChrome - safeTimeW;
  }
  if (trackR - trackL < 48) {
    trackL = Math.max(12, safeW * 0.14);
    trackR = Math.max(trackL + 48, safeW - trackL);
  }

  let barHeightVp: number = safeBotPad + safeSliderH;
  if (input.useTwoRowBottomBar) {
    barHeightVp = safeBotPad + safeRow2H + safeColGap + safeSliderH;
  }
  if (input.hasHighEnergy && Number.isFinite(input.highEnergyWaveHeight) && input.highEnergyWaveHeight > 0) {
    barHeightVp += Math.min(14, Math.round(input.highEnergyWaveHeight * 0.35));
  }
  if (input.hasChapters && Number.isFinite(input.chapterHostHeight) && input.chapterHostHeight > 0) {
    const chapGap: number = Number.isFinite(input.chapterBottomGap) && input.chapterBottomGap > 0 ? input.chapterBottomGap : 2;
    barHeightVp += input.chapterHostHeight + chapGap;
  }

  return {
    trackLeftVp: trackL,
    trackRightVp: trackR,
    anchorBottomVp: Math.max(24, barHeightVp - (input.useTwoRowBottomBar ? 4 : 0))
  };
}

export interface StorySeekPreviewTrackInput {
  stageW: number;
  bottomInset: number;
  compactViewport: boolean;
  ultraShortViewport: boolean;
  botRowHeight: number;
  sendDmWidthVp: number;
  timeTextWidthVp: number;
  pureImmersive: boolean;
  hideProgressBar: boolean;
}

/** 计算 Story 竖屏连刷底部进度条的轨道范围与缩略图浮卡底边锚定高度（距舞台底边 vp）。 */
export function computeStorySeekPreviewTrack(input: StorySeekPreviewTrackInput): SeekPreviewTrackBounds {
  const safeW: number = Number.isFinite(input.stageW) && input.stageW > 0 ? input.stageW : 390;
  const safeInset: number = Number.isFinite(input.bottomInset) && input.bottomInset > 0 ? input.bottomInset : 20;
  const padLeft: number = input.ultraShortViewport ? 12 : 14;
  const padRight: number = input.ultraShortViewport ? 10 : 12;
  const padBottom: number = input.compactViewport ? Math.max(6, safeInset + 4) : (safeInset + 8);
  const rowH: number = Number.isFinite(input.botRowHeight) && input.botRowHeight > 0 ? input.botRowHeight : 36;

  if (input.pureImmersive || input.hideProgressBar) {
    return {
      trackLeftVp: Math.max(16, padLeft),
      trackRightVp: Math.max(64, safeW - padRight),
      anchorBottomVp: padBottom + 16
    };
  }

  const dmW: number = Number.isFinite(input.sendDmWidthVp) && input.sendDmWidthVp > 0 ? input.sendDmWidthVp : 72;
  const timeW: number = Number.isFinite(input.timeTextWidthVp) && input.timeTextWidthVp > 0 ? input.timeTextWidthVp : 42;
  let trackL: number = padLeft + dmW + timeW + 14;
  let trackR: number = safeW - padRight - timeW - 8;
  if (trackR - trackL < 56) {
    trackL = Math.max(14, safeW * 0.16);
    trackR = Math.max(trackL + 56, safeW - 14);
  }
  return {
    trackLeftVp: trackL,
    trackRightVp: trackR,
    anchorBottomVp: padBottom + rowH + 10
  };
}

export interface SeekPreviewPlacementInput {
  stageW: number;
  stageH: number;
  progressRatio: number;
  hasThumbnail: boolean;
  isCancelState: boolean;
  shotBoxW: number;
  shotBoxH: number;
  hasDeltaBadge: boolean;
  hasExtraBadge: boolean;
  hasCancelHint: boolean;
  trackLeftVp: number;
  trackRightVp: number;
  anchorBottomVp: number;
  topSafeVp: number;
  sideMarginVp?: number;
}

export interface SeekPreviewPlacementResult {
  cardW: number;
  cardH: number;
  leftX: number;
  bottomOffsetVp: number;
  pointerOffsetX: number;
  anchorX: number;
}

/**
 * 计算跟手缩略图/时间码浮卡在舞台中的精确位置（纯几何夹紧，杜绝左右裁切与顶栏遮挡）：
 * - 水平锚点随 `progressRatio` 在 `[trackLeftVp, trackRightVp]` 线性跟随手指，浮卡整体被夹紧于舞台安全边距内；
 * - 底部小指示针 `pointerOffsetX` 仍精确指向手指对应进度位置；
 * - 垂直位置优先贴近进度条上方 `anchorBottomVp`，若舞台偏矮则向下压紧并在 `topSafeVp` 下留白。
 */
export function computeSeekPreviewPlacement(input: SeekPreviewPlacementInput): SeekPreviewPlacementResult {
  const safeW: number = Number.isFinite(input.stageW) && input.stageW > 0 ? input.stageW : 390;
  const safeH: number = Number.isFinite(input.stageH) && input.stageH > 0 ? input.stageH : 220;
  const ratio: number = Number.isFinite(input.progressRatio)
    ? Math.max(0, Math.min(1, input.progressRatio))
    : 0;
  const sideMargin: number = (input.sideMarginVp !== undefined && Number.isFinite(input.sideMarginVp) && input.sideMarginVp >= 0)
    ? input.sideMarginVp
    : 10;
  const maxCardW: number = Math.max(120, safeW - sideMargin * 2);

  let cardW: number = 148;
  let cardH: number = 40;

  if (input.isCancelState) {
    if (input.hasThumbnail) {
      const boxW: number = Number.isFinite(input.shotBoxW) && input.shotBoxW > 0 ? input.shotBoxW : 128;
      const boxH: number = Number.isFinite(input.shotBoxH) && input.shotBoxH > 0 ? input.shotBoxH : 72;
      cardW = Math.min(maxCardW, Math.max(146, boxW + 10));
      cardH = boxH + 10;
    } else {
      cardW = Math.min(maxCardW, 186);
      cardH = 40;
    }
  } else if (input.hasThumbnail) {
    const boxW: number = Number.isFinite(input.shotBoxW) && input.shotBoxW > 0 ? input.shotBoxW : 128;
    const boxH: number = Number.isFinite(input.shotBoxH) && input.shotBoxH > 0 ? input.shotBoxH : 72;
    const minThumbCardW: number = input.hasDeltaBadge ? 156 : 136;
    cardW = Math.min(maxCardW, Math.max(minThumbCardW, boxW + 8));
    cardH = boxH + 8 + (input.hasExtraBadge ? 24 : 0) + (input.hasCancelHint ? 18 : 0);
  } else {
    cardW = Math.min(maxCardW, input.hasExtraBadge ? 196 : (input.hasDeltaBadge ? 176 : 146));
    cardH = 38 + (input.hasExtraBadge ? 22 : 0) + (input.hasCancelHint ? 16 : 0);
  }

  const rawTrackL: number = Number.isFinite(input.trackLeftVp) ? input.trackLeftVp : sideMargin;
  const rawTrackR: number = Number.isFinite(input.trackRightVp) ? input.trackRightVp : (safeW - sideMargin);
  const trackL: number = Math.max(sideMargin, Math.min(safeW - sideMargin, rawTrackL));
  const trackR: number = Math.max(trackL, Math.min(safeW - sideMargin, rawTrackR));
  const anchorX: number = trackL + (trackR - trackL) * ratio;

  const maxLeftX: number = Math.max(sideMargin, safeW - sideMargin - cardW);
  const leftX: number = Math.max(sideMargin, Math.min(maxLeftX, anchorX - cardW * 0.5));

  const pointerPad: number = Math.min(16, cardW * 0.25);
  const pointerOffsetX: number = Math.max(
    pointerPad,
    Math.min(cardW - pointerPad, anchorX - leftX)
  );

  const safeTop: number = Number.isFinite(input.topSafeVp) && input.topSafeVp >= 0 ? input.topSafeVp : 8;
  const desiredBottom: number = Number.isFinite(input.anchorBottomVp) && input.anchorBottomVp >= 0
    ? input.anchorBottomVp
    : 14;
  const maxBottom: number = Math.max(6, safeH - safeTop - cardH - 4);
  const bottomOffsetVp: number = Math.max(6, Math.min(desiredBottom, maxBottom));

  return {
    cardW,
    cardH,
    leftX,
    bottomOffsetVp,
    pointerOffsetX,
    anchorX
  };
}
