import { Haptics } from '../../common/Haptics';
import { SafeArea } from '../../common/SafeArea';
import {
  SCREEN_BRIGHTNESS_MAX_PCT,
  SCREEN_BRIGHTNESS_MIN_PCT
} from '../../common/ScreenBrightnessRules';
import { AvPlayerController } from '../../core/player/AvPlayerController';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  BRIGHTNESS_HAPTIC_MAX,
  BRIGHTNESS_HAPTIC_MIN,
  BrightnessHapticTracker,
  BrightnessStepResult,
  PlayerGestureHudModel,
  playerComputeBrightnessStep
} from '../player/PlayerGestureEngine';
import { PlayerSessionScope } from '../player/PlayerSessionScope';
import { PlayerSystemVolumeController } from '../player/PlayerSystemVolumeController';
import { PlayerVolumePanelModel } from '../player/PlayerVolumePanelHost';
import {
  PlayerVolumeState,
  VOL_PANEL_COLD_RETRY_DELAY_MS,
  VolPanelWarmPolicyInput
} from '../player/PlayerVolumeRules';
import {
  StoryBrightnessRestoreDecision,
  storyResolveBrightnessRestoreAction
} from './StoryGestureRules';

/**
 * Story 竖屏连刷「更多操作」亮度/音量快捷滑条响应式模型：
 * - 独立 `@Observed` 类物理隔离滑条状态刷新，避免在 `StoryPage` 新增零散 `@State`。
 */
@Observed
export class StoryMediaQuickModel {
  brightnessPct: number = 50;
  hasCustomBrightness: boolean = false;
  volumePct: number = 50;
  isMuted: boolean = false;

  syncBrightness(level: number, hasCustom: boolean): void {
    const safe: number = Number.isFinite(level)
      ? Math.max(BRIGHTNESS_HAPTIC_MIN, Math.min(BRIGHTNESS_HAPTIC_MAX, level))
      : 0.5;
    const pct: number = Math.max(
      SCREEN_BRIGHTNESS_MIN_PCT,
      Math.min(SCREEN_BRIGHTNESS_MAX_PCT, Math.round(safe * 100))
    );
    if (this.brightnessPct !== pct) {
      this.brightnessPct = pct;
    }
    if (this.hasCustomBrightness !== hasCustom) {
      this.hasCustomBrightness = hasCustom;
    }
  }

  syncVolume(ratio: number): void {
    const safe: number = Number.isFinite(ratio) ? Math.max(0.0, Math.min(1.0, ratio)) : 0.5;
    const pct: number = Math.max(0, Math.min(100, Math.round(safe * 100)));
    const muted: boolean = pct <= 0;
    if (this.volumePct !== pct) {
      this.volumePct = pct;
    }
    if (this.isMuted !== muted) {
      this.isMuted = muted;
    }
  }
}

export interface StoryMediaControlHost {
  getPanelModel: () => PlayerVolumePanelModel;
  getHudModel: () => PlayerGestureHudModel;
  getQuickModel: () => StoryMediaQuickModel;
  getActiveCtrl: () => AvPlayerController | null;
  isPageDisposed: () => boolean;
  isPageActive: () => boolean;
  isAppBackgrounded: () => boolean;
  isPopCommitted: () => boolean;
  isTransitionBusy: () => boolean;
  isDraggingVolume: () => boolean;
  getStageH: () => number;
}

/**
 * Story 竖屏连刷亮度与无极系统音量统一控制器：
 * - 直接组合复用全仓唯一的 `PlayerSystemVolumeController` + `PlayerSessionScope` + `BrightnessHapticTracker`，
 *   完整继承按需挂载 / 380ms 同步后即刻卸载 `AVVolumePanel`（绝不抢占物理音量键原生系统条）与冷挂载中段校验推齐；
 * - 支持两侧竖滑手势与「更多操作」滑条双通道实时联动，滑块切换自动同步流内精细增益；
 * - 全部定时器与 AudioKit `streamVolumeChange` 监听均在 `release()` 成对释放，离页/退后台安全还原系统亮度。
 */
export class StoryMediaControlController {
  private readonly host: StoryMediaControlHost;
  private readonly volScope: PlayerSessionScope = new PlayerSessionScope();
  private readonly volCtrl: PlayerSystemVolumeController;
  readonly volState: PlayerVolumeState;
  private readonly brightHaptics: BrightnessHapticTracker = new BrightnessHapticTracker();

  private brightnessVal: number = 0.5;
  private hasCustomBrightness: boolean = false;
  private gestureStartBright: number = 0.5;
  private brightPanStartOffsetY: number = 0;
  private preMuteVolRatio: number = 0.5;
  private sliderDraggingVolume: boolean = false;

  constructor(host: StoryMediaControlHost) {
    this.host = host;
    this.volCtrl = new PlayerSystemVolumeController({
      getSessionScope: (): PlayerSessionScope => this.volScope,
      getPanelModel: (): PlayerVolumePanelModel => this.host.getPanelModel(),
      getAvCtrl: (): AvPlayerController | null => this.host.getActiveCtrl(),
      buildWarmPolicyInput: (sysVolReady: boolean): VolPanelWarmPolicyInput => this.buildWarmPolicyInput(sysVolReady),
      isPageDisposed: (): boolean => this.host.isPageDisposed(),
      isPageActive: (): boolean => this.host.isPageActive(),
      isAppBackgrounded: (): boolean => this.host.isAppBackgrounded(),
      isTransitionBusy: (): boolean => this.host.isTransitionBusy(),
      isDraggingVolume: (): boolean => this.isVolumeInteractionActive(),
      getStageH: (): number => this.host.getStageH(),
      isFullscreen: (): boolean => true,
      onVolumeHudRatio: (ratio: number): void => {
        this.host.getHudModel().setVolumeHud(ratio);
      },
      onVolumeRatioSync: (ratio: number): void => {
        if (ratio > 0.01) {
          this.preMuteVolRatio = ratio;
        }
        this.host.getQuickModel().syncVolume(ratio);
      }
    });
    this.volState = this.volCtrl.state;
  }

  private isVolumeInteractionActive(): boolean {
    return this.host.isDraggingVolume() || this.sliderDraggingVolume;
  }

  private buildWarmPolicyInput(sysVolReady: boolean): VolPanelWarmPolicyInput {
    const cfg: AppSettings = PrefsStore.settings();
    return {
      pageDisposed: this.host.isPageDisposed(),
      pageActive: this.host.isPageActive(),
      appBackgrounded: this.host.isAppBackgrounded(),
      popCommitted: this.host.isPopCommitted(),
      enteringPip: false,
      openingInAppPip: false,
      exitingToMiniWindow: false,
      sysVolReady: sysVolReady,
      verticalGestureMode: cfg.storySideVerticalGesture ? cfg.verticalGestureMode : 'off',
      rightSlideVolume: cfg.storySideVerticalGesture && cfg.rightSlideVolume
    };
  }

  initSystemVolume(): void {
    this.volCtrl.initSystemVolume();
  }

  ensureVolPanelWarmIfEligible(): void {
    this.volCtrl.ensureWarmIfEligible();
  }

  scheduleWarmup(delayMs: number = 220): void {
    this.volCtrl.scheduleWarmup(delayMs);
  }

  /** 返回当前活跃滑块应同步的播放器流内精细增益（滑块切换与起播时调用）。 */
  currentPlayerGain(): number {
    const gain: number = this.volState.lastFineVolGain;
    return Number.isFinite(gain) ? Math.max(0.0, Math.min(1.0, gain)) : 1.0;
  }

  syncActiveSlotVolume(ctrl: AvPlayerController | null): void {
    if (ctrl === null) {
      return;
    }
    this.volCtrl.syncNewAvCtrl(ctrl);
  }

  // ---- 手势通道：左侧/右侧竖滑亮度与音量 ----

  beginBrightnessDrag(offsetY: number): void {
    const fallbackBright: number = this.hasCustomBrightness ? this.brightnessVal : 0.5;
    this.brightnessVal = Math.max(
      BRIGHTNESS_HAPTIC_MIN,
      Math.min(BRIGHTNESS_HAPTIC_MAX, SafeArea.getScreenBrightness(fallbackBright))
    );
    this.gestureStartBright = this.brightnessVal;
    this.brightPanStartOffsetY = offsetY;
    this.brightHaptics.begin(this.brightnessVal);
    this.host.getHudModel().setBrightnessHud(this.brightnessVal);
    this.host.getQuickModel().syncBrightness(this.brightnessVal, this.hasCustomBrightness);
  }

  updateBrightnessDrag(offsetY: number): void {
    const stageH: number = this.host.getStageH();
    const bStep: BrightnessStepResult = playerComputeBrightnessStep(
      this.gestureStartBright,
      offsetY,
      this.brightPanStartOffsetY,
      stageH,
      true
    );
    this.gestureStartBright = bStep.nextAnchorVal;
    this.brightPanStartOffsetY = bStep.nextAnchorOffsetY;
    this.brightnessVal = bStep.brightness;
    this.hasCustomBrightness = true;
    void SafeArea.setScreenBrightness(bStep.brightness);
    const cfg: AppSettings = PrefsStore.settings();
    if (this.brightHaptics.update(bStep.brightness, cfg.haptics, cfg.brightnessHaptics)) {
      Haptics.tick();
    }
    this.host.getHudModel().setBrightnessHud(bStep.brightness);
    this.host.getQuickModel().syncBrightness(bStep.brightness, true);
  }

  endBrightnessDrag(): void {
    this.brightHaptics.reset();
    this.host.getHudModel().clearCenterBarHud();
  }

  beginVolumeDrag(offsetY: number): void {
    this.volCtrl.beginSlideGesture(offsetY);
  }

  updateVolumeDrag(offsetY: number): void {
    this.volCtrl.updateSlideGesture(offsetY);
  }

  endVolumeDrag(verifyNow: boolean = true): void {
    this.volCtrl.finishPanelSession(verifyNow, false);
    this.volCtrl.resetGestureHaptics();
    this.host.getHudModel().clearCenterBarHud();
  }

  // ---- 更多操作抽屉滑条通道（零冲突直达入口） ----

  refreshQuickModel(preparePanelForSheet: boolean = false): void {
    if (!this.volState.sysVolReady) {
      this.volCtrl.initSystemVolume();
    }
    if (this.volState.sysVolReady) {
      const curStep: number = this.volCtrl.readFreshSystemVolume();
      if (this.volState.reconcileFreshStep(curStep)) {
        this.volState.syncExternal(curStep);
        const ctrl: AvPlayerController | null = this.host.getActiveCtrl();
        if (ctrl !== null) {
          ctrl.setVolume(1.0);
        }
      }
      if (preparePanelForSheet && this.volCtrl.canKeepPanelWarm(false)) {
        this.volCtrl.clearHideTimer();
        this.volCtrl.mountPanelAt(curStep);
      }
    }
    const fallbackBright: number = this.hasCustomBrightness ? this.brightnessVal : 0.5;
    this.brightnessVal = Math.max(
      BRIGHTNESS_HAPTIC_MIN,
      Math.min(BRIGHTNESS_HAPTIC_MAX, SafeArea.getScreenBrightness(fallbackBright))
    );
    this.host.getQuickModel().syncBrightness(this.brightnessVal, this.hasCustomBrightness);
    this.host.getQuickModel().syncVolume(this.volState.currentRatio());
  }

  onMoreSheetClosed(): void {
    this.sliderDraggingVolume = false;
    this.brightHaptics.reset();
    this.volCtrl.resetGestureHaptics();
    this.volCtrl.finishPanelSession(false, false);
  }

  onBrightnessSliderChange(pctValue: number, mode: SliderChangeMode): void {
    const rawLevel: number = Number.isFinite(pctValue) ? pctValue / 100 : this.brightnessVal;
    const level: number = Math.max(BRIGHTNESS_HAPTIC_MIN, Math.min(BRIGHTNESS_HAPTIC_MAX, rawLevel));
    if (mode === SliderChangeMode.Begin) {
      this.brightHaptics.begin(this.brightnessVal);
    }
    this.brightnessVal = level;
    this.hasCustomBrightness = true;
    void SafeArea.setScreenBrightness(level);
    const cfg: AppSettings = PrefsStore.settings();
    if (this.brightHaptics.update(level, cfg.haptics, cfg.brightnessHaptics)) {
      Haptics.tick();
    }
    this.host.getQuickModel().syncBrightness(level, true);
    if (mode === SliderChangeMode.End) {
      this.brightHaptics.reset();
    }
  }

  resetBrightnessToAuto(): void {
    this.hasCustomBrightness = false;
    this.brightHaptics.reset();
    void SafeArea.setScreenBrightness(-1);
    const fallbackSys: number = Math.max(
      BRIGHTNESS_HAPTIC_MIN,
      Math.min(BRIGHTNESS_HAPTIC_MAX, SafeArea.getScreenBrightness(0.5))
    );
    this.brightnessVal = fallbackSys;
    this.host.getQuickModel().syncBrightness(fallbackSys, false);
  }

  onVolumeSliderChange(pctValue: number, mode: SliderChangeMode): void {
    const ratio: number = Math.max(0.0, Math.min(1.0, pctValue / 100));
    if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Click) {
      this.volCtrl.clearSyncTimers();
      this.volCtrl.clearHideTimer();
      if (!this.volState.sysVolReady) {
        this.volCtrl.initSystemVolume();
      }
      if (this.volState.sysVolReady && this.volCtrl.canKeepPanelWarm(false)) {
        const curStep: number = this.volCtrl.readFreshSystemVolume();
        this.volState.beginGesture(curStep, 0);
        const wasMounted: boolean = this.volCtrl.mountPanelAt(curStep);
        if (!wasMounted || !this.volState.panelConfirmedReady) {
          this.volCtrl.scheduleVerifySync(VOL_PANEL_COLD_RETRY_DELAY_MS);
        }
      } else {
        this.volState.beginGesture(0, 0);
      }
      this.sliderDraggingVolume = mode === SliderChangeMode.Begin;
    }
    this.volCtrl.applySteplessVolume(ratio, true, false);
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      this.sliderDraggingVolume = false;
      this.volCtrl.resetGestureHaptics();
      this.volCtrl.finishPanelSession(true, false);
    }
  }

  toggleMuteFromSheet(): void {
    const cur: number = this.volState.currentRatio();
    const target: number = cur <= 0.005 ? Math.max(0.3, this.preMuteVolRatio) : 0.0;
    this.onVolumeSliderChange(Math.round(target * 100), SliderChangeMode.Click);
  }

  // ---- 生命周期闭环 ----

  onShown(): void {
    if (this.hasCustomBrightness) {
      void SafeArea.setScreenBrightness(this.brightnessVal);
    }
    this.volCtrl.scheduleWarmup(220);
  }

  onHidden(isAppBackground: boolean): void {
    this.cancelTransient();
    this.volCtrl.unmountPanel();
    const dec: StoryBrightnessRestoreDecision = storyResolveBrightnessRestoreAction(
      this.hasCustomBrightness,
      isAppBackground ? 'background' : 'nav_hide'
    );
    if (dec.restoreSystem) {
      void SafeArea.setScreenBrightness(-1);
    }
    if (dec.clearCustomFlag) {
      this.hasCustomBrightness = false;
    }
  }

  onPlaybackSettingsChanged(): void {
    this.volCtrl.ensureWarmIfEligible();
  }

  cancelTransient(): void {
    this.sliderDraggingVolume = false;
    this.brightHaptics.reset();
    this.volCtrl.cancelActiveDrag();
    this.host.getHudModel().clearCenterBarHud();
  }

  release(): void {
    this.cancelTransient();
    this.volCtrl.release();
    this.volScope.dispose();
    const dec: StoryBrightnessRestoreDecision = storyResolveBrightnessRestoreAction(
      this.hasCustomBrightness,
      'disappear'
    );
    if (dec.restoreSystem) {
      void SafeArea.setScreenBrightness(-1);
    }
    this.hasCustomBrightness = false;
  }
}
