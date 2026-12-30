import { AppSettings, defaultAppSettings } from './PrefsStore';
import { PINCH_FULLSCREEN_MODE_DEFAULT } from '../../feature/player/PlayerPinchFullscreenRules';

export function applyDanmakuPresetTo(cfg: AppSettings, preset: string): void {
  if (preset === 'minimal') {
    cfg.danmakuFontScale = 0.75;
    cfg.danmakuOpacity = 0.72;
    cfg.danmakuArea = 0.25;
    cfg.danmakuSpeed = 1.0;
    cfg.danmakuLineHeight = 1.2;
    cfg.danmakuStrokeStyle = 'shadow';
    cfg.danmakuStrokeWidth = 1.2;
    cfg.danmakuFontWeight = 'normal';
    cfg.danmakuTopMargin = 2;
    cfg.danmakuDensity = 'sparse';
    cfg.danmakuUniformWhite = true;
    cfg.danmakuAdaptiveSize = true;
    cfg.danmakuBottomAvoidSub = true;
  } else if (preset === 'lively') {
    cfg.danmakuFontScale = 1.05;
    cfg.danmakuOpacity = 0.95;
    cfg.danmakuArea = 0.75;
    cfg.danmakuSpeed = 1.1;
    cfg.danmakuLineHeight = 1.25;
    cfg.danmakuStrokeStyle = 'both';
    cfg.danmakuStrokeWidth = 1.6;
    cfg.danmakuFontWeight = 'bold';
    cfg.danmakuTopMargin = 2;
    cfg.danmakuDensity = 'dense';
    cfg.danmakuUniformWhite = false;
    cfg.danmakuAdaptiveSize = true;
    cfg.danmakuBottomAvoidSub = true;
  } else {
    // 'clean' / 默认标准清爽
    cfg.danmakuFontScale = 0.9;
    cfg.danmakuOpacity = 0.85;
    cfg.danmakuArea = 0.35;
    cfg.danmakuSpeed = 1.0;
    cfg.danmakuLineHeight = 1.28;
    cfg.danmakuStrokeStyle = 'outline';
    cfg.danmakuStrokeWidth = 1.4;
    cfg.danmakuFontWeight = 'medium';
    cfg.danmakuTopMargin = 2;
    cfg.danmakuDensity = 'balanced';
    cfg.danmakuUniformWhite = false;
    cfg.danmakuAdaptiveSize = true;
    cfg.danmakuBottomAvoidSub = true;
  }
}

export function detectDanmakuPreset(cfg: AppSettings): string {
  const eq = (a: number, b: number): boolean => Math.abs(a - b) < 0.015;
  if (
    eq(cfg.danmakuFontScale, 0.75) &&
    eq(cfg.danmakuOpacity, 0.72) &&
    eq(cfg.danmakuArea, 0.25) &&
    eq(cfg.danmakuSpeed, 1.0) &&
    eq(cfg.danmakuLineHeight, 1.2) &&
    cfg.danmakuStrokeStyle === 'shadow' &&
    eq(cfg.danmakuStrokeWidth, 1.2) &&
    cfg.danmakuFontWeight === 'normal' &&
    cfg.danmakuTopMargin === 2 &&
    cfg.danmakuDensity === 'sparse' &&
    cfg.danmakuUniformWhite === true &&
    cfg.danmakuAdaptiveSize === true &&
    cfg.danmakuBottomAvoidSub === true
  ) {
    return 'minimal';
  }
  if (
    eq(cfg.danmakuFontScale, 1.05) &&
    eq(cfg.danmakuOpacity, 0.95) &&
    eq(cfg.danmakuArea, 0.75) &&
    eq(cfg.danmakuSpeed, 1.1) &&
    eq(cfg.danmakuLineHeight, 1.25) &&
    cfg.danmakuStrokeStyle === 'both' &&
    eq(cfg.danmakuStrokeWidth, 1.6) &&
    cfg.danmakuFontWeight === 'bold' &&
    cfg.danmakuTopMargin === 2 &&
    cfg.danmakuDensity === 'dense' &&
    cfg.danmakuUniformWhite === false &&
    cfg.danmakuAdaptiveSize === true &&
    cfg.danmakuBottomAvoidSub === true
  ) {
    return 'lively';
  }
  if (
    eq(cfg.danmakuFontScale, 0.9) &&
    eq(cfg.danmakuOpacity, 0.85) &&
    eq(cfg.danmakuArea, 0.35) &&
    eq(cfg.danmakuSpeed, 1.0) &&
    eq(cfg.danmakuLineHeight, 1.28) &&
    cfg.danmakuStrokeStyle === 'outline' &&
    eq(cfg.danmakuStrokeWidth, 1.4) &&
    cfg.danmakuFontWeight === 'medium' &&
    cfg.danmakuTopMargin === 2 &&
    cfg.danmakuDensity === 'balanced' &&
    cfg.danmakuUniformWhite === false &&
    cfg.danmakuAdaptiveSize === true &&
    cfg.danmakuBottomAvoidSub === true
  ) {
    return 'clean';
  }
  return '';
}

export function resetDanmakuDefaultsTo(cfg: AppSettings): void {
  const def: AppSettings = defaultAppSettings();
  cfg.danmakuOn = def.danmakuOn;
  cfg.danmakuOpacity = def.danmakuOpacity;
  cfg.danmakuFontScale = def.danmakuFontScale;
  cfg.storyDanmakuFontScale = def.storyDanmakuFontScale;
  cfg.danmakuArea = def.danmakuArea;
  cfg.danmakuSpeed = def.danmakuSpeed;
  cfg.danmakuLineHeight = def.danmakuLineHeight;
  cfg.danmakuStrokeStyle = def.danmakuStrokeStyle;
  cfg.danmakuStrokeWidth = def.danmakuStrokeWidth;
  cfg.danmakuFontWeight = def.danmakuFontWeight;
  cfg.danmakuFontFamily = def.danmakuFontFamily;
  cfg.danmakuTopMargin = def.danmakuTopMargin;
  cfg.danmakuAvoidTopControls = def.danmakuAvoidTopControls;
  cfg.danmakuDensity = def.danmakuDensity;
  cfg.danmakuMinWeight = def.danmakuMinWeight;
  cfg.danmakuAdaptiveSize = def.danmakuAdaptiveSize;
  cfg.danmakuUniformWhite = def.danmakuUniformWhite;
  cfg.danmakuBottomAvoidSub = def.danmakuBottomAvoidSub;
  cfg.danmakuLiveShowUser = def.danmakuLiveShowUser;
  cfg.danmakuLiveArea = def.danmakuLiveArea;
  cfg.danmakuLiveChatFontSize = def.danmakuLiveChatFontSize;
  cfg.danmakuLiveShowMedal = def.danmakuLiveShowMedal;
  cfg.danmakuLiveShowScBanner = def.danmakuLiveShowScBanner;
  cfg.danmakuBlockScroll = def.danmakuBlockScroll;
  cfg.danmakuBlockTop = def.danmakuBlockTop;
  cfg.danmakuBlockBottom = def.danmakuBlockBottom;
  cfg.danmakuBlockColor = def.danmakuBlockColor;
  cfg.danmakuMergeDup = def.danmakuMergeDup;
  cfg.danmakuMergeScaleOn = def.danmakuMergeScaleOn;
  cfg.danmakuMergeThreshold = def.danmakuMergeThreshold;
  cfg.danmakuMergeRate = def.danmakuMergeRate;
  cfg.pipHideDanmaku = def.pipHideDanmaku;
}

export function gesturePresetDisplayName(preset: string): string {
  if (preset === 'piliplus') {
    return 'PiliPlus 全能';
  }
  if (preset === 'pilinara') {
    return 'PiliNara 防误触精修';
  }
  if (preset === 'bilipai') {
    return 'BiliPai 现代跟手';
  }
  if (preset === 'biliyou') {
    return 'BiliYou 精准长视频';
  }
  if (preset === 'youtube') {
    return 'YouTube 风格';
  }
  if (preset === 'onehand') {
    return '单手智感握持';
  }
  if (preset === 'speed3x') {
    return '极速刷片 3x';
  }
  if (preset === 'minimal') {
    return '极简防误触';
  }
  if (preset === 'custom') {
    return '自定义';
  }
  return 'Bilibili 经典';
}

export function applyGesturePresetTo(cfg: AppSettings, preset: string): void {
  const wasMinimal: boolean = cfg.gesturePreset === 'minimal';
  cfg.gesturePreset = preset;
  if (preset !== 'minimal' && wasMinimal) {
    cfg.pinchFullscreenMode = PINCH_FULLSCREEN_MODE_DEFAULT;
  }
  if (preset === 'bili') {
    cfg.doubleTapAction = 'play_pause';
    cfg.doubleTapSeekSec = 10;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = 'full';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'up_enter';
    cfg.swipeFullscreenOnRelease = true;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 500;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = true;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'free';
    cfg.smartGripInvertVert = false;
  } else if (preset === 'piliplus') {
    cfg.doubleTapAction = 'seek_10';
    cfg.doubleTapSeekSec = 10;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = '90';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'down_enter';
    cfg.swipeFullscreenOnRelease = true;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 400;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = true;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'piliplus';
    cfg.smartGripInvertVert = false;
  } else if (preset === 'pilinara') {
    cfg.doubleTapAction = 'seek_10';
    cfg.doubleTapSeekSec = 10;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = '90';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'up_enter';
    cfg.swipeFullscreenOnRelease = true;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 450;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = true;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'piliplus';
    cfg.smartGripInvertVert = false;
  } else if (preset === 'bilipai') {
    cfg.doubleTapAction = 'play_pause';
    cfg.doubleTapSeekSec = 10;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = '90';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'up_enter';
    cfg.swipeFullscreenOnRelease = false;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 350;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = true;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'free';
    cfg.smartGripInvertVert = false;
  } else if (preset === 'biliyou') {
    cfg.doubleTapAction = 'seek_10';
    cfg.doubleTapSeekSec = 10;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = '60';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'off';
    cfg.swipeFullscreenOnRelease = true;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 450;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = false;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'free';
    cfg.smartGripInvertVert = false;
  } else if (preset === 'youtube') {
    cfg.doubleTapAction = 'seek_10';
    cfg.doubleTapSeekSec = 10;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = '90';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'up_enter';
    cfg.swipeFullscreenOnRelease = false;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 300;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = true;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'piliplus';
    cfg.smartGripInvertVert = false;
  } else if (preset === 'onehand') {
    cfg.doubleTapAction = 'seek_10';
    cfg.doubleTapSeekSec = 10;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = '90';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'up_enter';
    cfg.swipeFullscreenOnRelease = true;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 350;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = true;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'piliplus';
    cfg.smartGripOn = true;
    cfg.smartGripInvertVert = true;
  } else if (preset === 'speed3x') {
    cfg.doubleTapAction = 'seek_10';
    cfg.doubleTapSeekSec = 15;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = '90';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'up_enter';
    cfg.swipeFullscreenOnRelease = true;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 3.0;
    cfg.longPressDelayMs = 300;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = true;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'piliplus';
    cfg.smartGripInvertVert = false;
  } else if (preset === 'minimal') {
    cfg.doubleTapAction = 'play_pause';
    cfg.doubleTapStackSeek = false;
    cfg.slideSeekOn = false;
    cfg.slideSeekCancelUp = false;
    cfg.verticalGestureMode = 'off';
    cfg.leftSlideBrightness = false;
    cfg.rightSlideVolume = false;
    cfg.centerSwipeFullscreen = 'off';
    cfg.swipeFullscreenOnRelease = true;
    cfg.centerPlayBtn = false;
    cfg.hiddenBottomProgress = false;
    cfg.longPressBoostOn = false;
    cfg.longPressSlideUpLock = false;
    cfg.longPressSlideSpeed = false;
    cfg.pinchZoomOn = false;
    cfg.pinchFullscreenMode = 'off';
    cfg.smartGripInvertVert = false;
  }
}
