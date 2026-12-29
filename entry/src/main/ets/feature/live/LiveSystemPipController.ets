import { Haptics } from '../../common/Haptics';
import { SafeArea } from '../../common/SafeArea';
import { Toast } from '../../common/Toast';
import { DanmakuHitBridge } from '../../core/danmaku/DanmakuOverlay';
import { DanmakuPrefsSnapshot } from '../../core/danmaku/DanmakuPrefsModel';
import { shouldEnablePipDanmaku } from '../../core/danmaku/PipDanmakuRules';
import { SystemPipDanmakuController } from '../../core/danmaku/SystemPipDanmakuController';
import { AvPlayerController } from '../../core/player/AvPlayerController';
import {
  ManualSystemPipAction,
  resolveManualSystemPipAction,
  resolvePlayerEnteringPipOnShown,
  resolveSystemPipForegroundAction,
  shouldArmAutoSystemPipForHost,
  shouldExecuteScheduledForegroundPipStop,
  SYSTEM_PIP_FG_AUTO_STOP_DELAY_MS,
  SYSTEM_PIP_REARM_AFTER_FG_STOP_DELAY_MS,
  SystemPipForegroundAction
} from '../../core/player/SystemPipLifecycleRules';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { PlayerSessionScope } from '../player/PlayerSessionScope';
import { liveShouldArmAutoSystemPip } from './LiveBgListenRules';

export interface LiveSystemPipHost {
  getAvCtrl: () => AvPlayerController | null;
  getXController: () => XComponentController;
  getSessionScope: () => PlayerSessionScope;
  getNavigationId: () => string;
  isPageActive: () => boolean;
  isPageDisposed: () => boolean;
  isPopCommitted: () => boolean;
  isExitingToMiniWindow: () => boolean;
  isAppBackgrounded: () => boolean;
  isAudioOnlyMode: () => boolean;
  isDirectColorSurface: () => boolean;
  isPlaying: () => boolean;
  isDanmakuOn: () => boolean;
  getDmPrefs: () => DanmakuPrefsSnapshot;
  isFullscreenTransitionBusy: () => boolean;
  hasSurface: () => boolean;
  queryLiveSurfaceId: () => string;
  canOpenInAppPip: () => boolean;
  getCurrentWindowBg: () => string;
  onSyncUiPlaying: (playing: boolean) => void;
  onAutoSystemPipEnabledChange: (enabled: boolean) => void;
  reconcileAfterPipSettled: () => void;
  syncKeepScreenOn: (force: boolean) => void;
  syncGravitySensorWatch: () => void;
  stopGravitySensorWatch: () => void;
  tryAbortPendingExitFsInBg: () => void;
  unmountVolPanel: () => void;
  scheduleVolPanelWarmup: (delayMs: number) => void;
  openInAppMiniWindow: (customToast: string) => Promise<void>;
}

/**
 * 直播间系统画中画（PiPWindow）生命周期与画中画弹幕协调器：
 * - 统一收口退后台自动登记（setAutoStartEnabled）、工具箱手动拉起、前台回桌面图标自动收拢（#593）、
 *   旋转/全屏过渡延迟登记、离页/切应用内小窗安全卸载与 SystemPipDanmakuController 直播小窗弹幕叠加层，
 *   保持 LivePlayerPage 宿主精简。
 */
export class LiveSystemPipController {
  private readonly host: LiveSystemPipHost;
  private readonly pipDmCtrl: SystemPipDanmakuController = new SystemPipDanmakuController();
  private disposed: boolean = false;
  private enteringPip: boolean = false;
  private deferredSyncAfterTransition: boolean = false;

  constructor(host: LiveSystemPipHost) {
    this.host = host;
  }

  getPipDanmakuBridge(): DanmakuHitBridge {
    return this.pipDmCtrl.getBridge();
  }

  private shouldEnableSystemPipDanmaku(): boolean {
    return shouldEnablePipDanmaku({
      danmakuOn: this.host.isDanmakuOn(),
      pipHideDanmaku: PrefsStore.settings().pipHideDanmaku,
      audioOnlyMode: this.host.isAudioOnlyMode(),
      isLive: true
    });
  }

  syncDanmakuConfig(): void {
    const enabled: boolean = this.shouldEnableSystemPipDanmaku();
    this.pipDmCtrl.configure(
      true,
      enabled,
      this.host.isPlaying(),
      this.host.getDmPrefs()
    );
  }

  setPlayingForDanmaku(playing: boolean): void {
    this.pipDmCtrl.setPlaying(playing);
  }

  private resolveCustomUi(): SystemPipDanmakuController | null {
    this.syncDanmakuConfig();
    return this.shouldEnableSystemPipDanmaku() ? this.pipDmCtrl : null;
  }

  isEnteringPip(): boolean {
    return this.enteringPip;
  }

  markExited(): void {
    this.enteringPip = false;
    this.deferredSyncAfterTransition = false;
    this.pipDmCtrl.onPipStopped();
  }

  isInFlight(): boolean {
    const ctrl: AvPlayerController | null = this.host.getAvCtrl();
    return this.enteringPip || (ctrl !== null && ctrl.hasLiveOrTransitioningPiP());
  }

  resetForAppear(): void {
    this.disposed = false;
    this.enteringPip = false;
    this.deferredSyncAfterTransition = false;
  }

  cancelPendingTimers(): void {
    const scope: PlayerSessionScope = this.host.getSessionScope();
    scope.cancelPage('pip.fgAutoStop');
    scope.cancelPage('pip.rearmAfterFgStop');
    scope.cancelPage('pip.settledReconcile');
  }

  resetForDispose(): void {
    this.disposed = true;
    this.cancelPendingTimers();
    this.enteringPip = false;
    this.deferredSyncAfterTransition = false;
    this.pipDmCtrl.dispose();
  }

  private scheduleSettledReconcile(): void {
    this.host.getSessionScope().schedulePage('pip.settledReconcile', 220, () => {
      if (!this.host.isPageDisposed() && this.host.isPageActive() && !this.host.isAppBackgrounded() &&
        !AvPlayerController.isAppInBackground() && !this.host.isPopCommitted() && !this.isInFlight()) {
        this.host.reconcileAfterPipSettled();
      }
    });
  }

  bindAvCtrl(ctrl: AvPlayerController | null): void {
    if (ctrl === null) {
      return;
    }
    ctrl.setPipVisibilityListener((visible: boolean) => {
      if (!this.host.isPageDisposed()) {
        this.pipDmCtrl.setPipVisible(visible);
      }
    });
    ctrl.setPipStateListener((active: boolean, _reason: string) => {
      if (this.host.isPageDisposed()) {
        return;
      }
      const cur: AvPlayerController | null = this.host.getAvCtrl();
      const inFlight: boolean = active || (cur !== null && cur.hasLiveOrTransitioningPiP());
      this.enteringPip = inFlight;
      if (active) {
        this.syncDanmakuConfig();
        this.pipDmCtrl.setPipVisible(true);
        this.host.stopGravitySensorWatch();
        this.host.tryAbortPendingExitFsInBg();
      } else {
        this.host.getSessionScope().cancelPage('pip.fgAutoStop');
        SafeArea.syncWindowBackground(this.host.getCurrentWindowBg(), false);
        const pipSettled: boolean = cur === null || !cur.hasLiveOrTransitioningPiP();
        if (pipSettled) {
          this.enteringPip = false;
          this.pipDmCtrl.onPipStopped();
          SafeArea.scheduleSettledInsetsRefresh();
          if (this.host.isPageActive() && !this.host.isAppBackgrounded() &&
            !AvPlayerController.isAppInBackground() && !this.host.isPopCommitted()) {
            const liveSid: string = this.host.queryLiveSurfaceId();
            if (liveSid !== '' && cur !== null) {
              cur.updateSurface(liveSid, true);
            }
            this.host.reconcileAfterPipSettled();
            this.host.syncKeepScreenOn(true);
            this.host.syncGravitySensorWatch();
            this.syncAuto();
            this.scheduleSettledReconcile();
          }
        }
      }
    });
  }

  shouldArmAuto(): boolean {
    const ctrl: AvPlayerController | null = this.host.getAvCtrl();
    const cfg: AppSettings = PrefsStore.settings();
    if (!liveShouldArmAutoSystemPip(cfg.autoSystemPipOnBackground, cfg.liveAutoBgListenOnLeave)) {
      return false;
    }
    return shouldArmAutoSystemPipForHost({
      autoSystemPipOnBackground: cfg.autoSystemPipOnBackground,
      hostActive: this.host.isPageActive(),
      hostDisposed: this.host.isPageDisposed(),
      popCommitted: this.host.isPopCommitted(),
      openingInAppPip: this.host.isExitingToMiniWindow(),
      audioOnlyMode: this.host.isAudioOnlyMode(),
      vrModeActive: false,
      directColorSurface: this.host.isDirectColorSurface(),
      hasAvCtrl: ctrl !== null && !ctrl.isDisposed(),
      hasSurface: this.host.hasSurface(),
      isPlaying: this.host.isPlaying()
    });
  }

  syncAuto(): void {
    const ctrl: AvPlayerController | null = this.host.getAvCtrl();
    if (ctrl === null || ctrl.isDisposed()) {
      return;
    }
    const enable: boolean = this.shouldArmAuto();
    if (enable && ctrl.hasLiveOrTransitioningPiP()) {
      return;
    }
    if (enable && this.host.isFullscreenTransitionBusy()) {
      this.deferredSyncAfterTransition = true;
      return;
    }
    this.deferredSyncAfterTransition = false;
    const customUi: SystemPipDanmakuController | null = enable ? this.resolveCustomUi() : null;
    void ctrl.setAutoPiPEnabled(enable, enable ? this.host.getXController() : null, this.host.getNavigationId(), customUi);
  }

  flushDeferredAfterTransition(): void {
    if (this.deferredSyncAfterTransition && !this.host.isFullscreenTransitionBusy()) {
      this.deferredSyncAfterTransition = false;
      this.syncAuto();
    }
  }

  toggleAutoSetting(): void {
    Haptics.tick();
    const cfg: AppSettings = PrefsStore.settings();
    cfg.autoSystemPipOnBackground = !cfg.autoSystemPipOnBackground;
    this.host.onAutoSystemPipEnabledChange(cfg.autoSystemPipOnBackground);
    PrefsStore.saveSettings(cfg);
    if (!cfg.autoSystemPipOnBackground) {
      AvPlayerController.disarmAnyAutoPiPNow();
      AvPlayerController.syncBackgroundPlaySetting();
    }
    this.syncAuto();
    Toast.playerInfo(cfg.autoSystemPipOnBackground
      ? (cfg.liveAutoBgListenOnLeave
        ? '已开启退后台自动系统画中画（当前已开启「后台听直播模式」，直播退后台优先纯音频听直播）'
        : '已开启退后台自动系统画中画（需系统智慧多窗允许）')
      : '已关闭退后台自动系统画中画');
  }

  triggerManualPiP(): void {
    Haptics.tap();
    const ctrl: AvPlayerController | null = this.host.getAvCtrl();
    if (ctrl === null || ctrl.isDisposed()) {
      return;
    }
    const liveSid: string = this.host.queryLiveSurfaceId();
    const action: ManualSystemPipAction = resolveManualSystemPipAction({
      audioOnlyMode: this.host.isAudioOnlyMode(),
      directColorSurface: this.host.isDirectColorSurface(),
      hasSurface: liveSid !== '',
      inAppPipEnabled: PrefsStore.settings().inAppPipEnabled,
      canOpenInAppPip: this.host.canOpenInAppPip()
    });
    if (action === 'toast_audio_only') {
      Toast.info('当前处于听直播模式，请先恢复画面再开启系统画中画');
      return;
    }
    if (action === 'fallback_inapp_pip') {
      void this.host.openInAppMiniWindow('当前全彩增强暂不支持系统画中画，已切入应用内小窗');
      return;
    }
    if (action === 'toast_vpe_unsupported') {
      Toast.info('VPE 全彩增强暂不支持系统画中画，可改用系统 AI-HDR 或使用应用内小窗');
      return;
    }
    if (action === 'toast_surface_not_ready') {
      Toast.info('直播画面尚未就绪，请稍后再试');
      return;
    }
    this.enteringPip = true;
    this.host.unmountVolPanel();
    this.host.stopGravitySensorWatch();
    const customUi: SystemPipDanmakuController | null = this.resolveCustomUi();
    void ctrl.startPiP(this.host.getXController(), this.host.getNavigationId(), customUi).then((ok: boolean) => {
      if (this.host.isPageDisposed()) {
        return;
      }
      if (!ok) {
        this.enteringPip = false;
        this.pipDmCtrl.onPipStopped();
        this.host.scheduleVolPanelWarmup(220);
        SafeArea.syncWindowBackground(this.host.getCurrentWindowBg(), false);
        if (PrefsStore.settings().inAppPipEnabled && this.host.canOpenInAppPip()) {
          void this.host.openInAppMiniWindow('当前窗口暂不支持系统画中画，已切入应用内小窗');
        } else {
          this.host.syncGravitySensorWatch();
          Toast.info('当前设备或窗口模式暂不支持系统画中画');
        }
      }
    });
  }

  onShown(): void {
    const ctrl: AvPlayerController | null = this.host.getAvCtrl();
    this.enteringPip = ctrl !== null && resolvePlayerEnteringPipOnShown(
      ctrl.isPipActive(),
      ctrl.isPipRestoring(),
      ctrl.isPipStopping()
    );
  }

  onForegroundResume(): SystemPipForegroundAction {
    const ctrl: AvPlayerController | null = this.host.getAvCtrl();
    if (ctrl === null) {
      this.enteringPip = false;
      return 'none';
    }
    const action: SystemPipForegroundAction = resolveSystemPipForegroundAction({
      hostAlive: true,
      appInBackground: AvPlayerController.isAppInBackground(),
      pipActive: ctrl.isPipActive(),
      pipRestoring: ctrl.isPipRestoring(),
      pipStopping: ctrl.isPipStopping(),
      lifecycleState: ctrl.getPipLifecycleState()
    });
    if (action === 'schedule_auto_stop') {
      this.enteringPip = true;
      this.host.getSessionScope().schedulePage('pip.fgAutoStop', SYSTEM_PIP_FG_AUTO_STOP_DELAY_MS, () => {
        void this.executeForegroundAutoStop();
      });
    } else if (action === 'defer_until_pip_settled') {
      this.host.getSessionScope().cancelPage('pip.fgAutoStop');
    } else {
      this.host.getSessionScope().cancelPage('pip.fgAutoStop');
      this.enteringPip = false;
    }
    return action;
  }

  private async executeForegroundAutoStop(): Promise<void> {
    const ctrl: AvPlayerController | null = this.host.getAvCtrl();
    if (ctrl === null || !shouldExecuteScheduledForegroundPipStop({
      hostAlive: this.host.isPageActive() && !this.host.isPageDisposed() &&
        !this.host.isPopCommitted() && !this.host.isExitingToMiniWindow(),
      appInBackground: this.host.isAppBackgrounded() || AvPlayerController.isAppInBackground(),
      pipActive: ctrl.isPipActive(),
      pipRestoring: ctrl.isPipRestoring(),
      pipStopping: ctrl.isPipStopping(),
      lifecycleState: ctrl.getPipLifecycleState()
    })) {
      return;
    }
    await ctrl.stopPiP('live_fg_return');
    this.pipDmCtrl.onPipStopped();
    if (this.disposed || this.host.isPageDisposed() || !this.host.isPageActive() || this.host.isAppBackgrounded() ||
      this.host.isPopCommitted() || this.host.isExitingToMiniWindow() || this.host.getAvCtrl() !== ctrl) {
      return;
    }
    this.enteringPip = false;
    const liveSid: string = this.host.queryLiveSurfaceId();
    if (liveSid !== '') {
      ctrl.updateSurface(liveSid, true);
    }
    this.host.onSyncUiPlaying(ctrl.isEffectiveUiPlaying());
    ctrl.reconcileUiStateNow();
    void ctrl.handleForegroundReturn(liveSid);
    this.host.reconcileAfterPipSettled();
    this.scheduleSettledReconcile();
    SafeArea.syncWindowBackground(this.host.getCurrentWindowBg(), false);
    SafeArea.scheduleSettledInsetsRefresh();
    this.host.syncKeepScreenOn(true);
    this.host.syncGravitySensorWatch();
    this.host.getSessionScope().schedulePage('pip.rearmAfterFgStop', SYSTEM_PIP_REARM_AFTER_FG_STOP_DELAY_MS, () => {
      if (!this.host.isPageDisposed() && this.host.isPageActive() && !this.host.isAppBackgrounded() &&
        !this.host.isPopCommitted() && !this.host.isExitingToMiniWindow()) {
        this.syncAuto();
      }
    });
  }

  async teardownForExit(reasonTag: string, detachListener: boolean = false): Promise<void> {
    this.cancelPendingTimers();
    const ctrl: AvPlayerController | null = this.host.getAvCtrl();
    if (ctrl !== null) {
      if (detachListener) {
        ctrl.setPipStateListener(null);
        ctrl.setPipVisibilityListener(null);
      }
      await ctrl.teardownPiPForExit(reasonTag);
    }
    this.pipDmCtrl.onPipStopped();
    if (this.disposed || this.host.isPageDisposed()) {
      return;
    }
    this.enteringPip = false;
  }

  onHiddenByNavigation(willDisappearOrPopped: boolean): void {
    this.cancelPendingTimers();
    const ctrl: AvPlayerController | null = this.host.getAvCtrl();
    if (ctrl === null) {
      return;
    }
    if (!this.enteringPip) {
      void ctrl.teardownStandbyPiP();
    } else if (willDisappearOrPopped && !this.host.isExitingToMiniWindow() && ctrl.hasLiveOrTransitioningPiP()) {
      void ctrl.stopPiP('live_hidden_exit');
      this.pipDmCtrl.onPipStopped();
    }
  }
}
