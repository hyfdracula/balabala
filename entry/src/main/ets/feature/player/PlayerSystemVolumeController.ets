import { audio } from '@kit.AudioKit';
import { Haptics } from '../../common/Haptics';
import { Toast } from '../../common/Toast';
import { AvPlayerController } from '../../core/player/AvPlayerController';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { ClampedVerticalDragStep, playerComputeClampedVerticalStep } from './PlayerGestureEngine';
import { PlayerSessionScope } from './PlayerSessionScope';
import { PlayerVolumePanelModel } from './PlayerVolumePanelHost';
import {
  playerCanMountVolPanelNow,
  playerComputeVolumeDragSpan,
  playerResolveVolPanelPostSessionUnmountMs,
  playerResolveVolPanelVerifyRetryMs,
  playerShouldConfirmVolPanelWarmTimer,
  playerShouldKeepVolPanelWarm,
  playerShouldPushPanelLevelNow,
  PlayerVolumeState,
  VOL_MAX_SYNC_RETRY_ATTEMPTS,
  VOL_PANEL_COLD_RETRY_DELAY_MS,
  VOL_PANEL_DRAG_LAG_NUDGE_MS,
  VOL_PANEL_NUDGE_PULSE_MS,
  VOL_WARMUP_READY_MS,
  VolPanelWarmPolicyInput,
  VolumeApplyOutcome,
  VolumeStreamOutcome,
  VolumeVerifyOutcome
} from './PlayerVolumeRules';

export interface PlayerSystemVolumeHost {
  getSessionScope: () => PlayerSessionScope;
  getPanelModel: () => PlayerVolumePanelModel;
  getAvCtrl: () => AvPlayerController | null;
  buildWarmPolicyInput: (sysVolReady: boolean) => VolPanelWarmPolicyInput;
  isPageDisposed: () => boolean;
  isPageActive: () => boolean;
  isAppBackgrounded: () => boolean;
  isTransitionBusy: () => boolean;
  isDraggingVolume: () => boolean;
  getStageH: () => number;
  isFullscreen: () => boolean;
  onVolumeHudRatio: (ratio: number) => void;
  onVolumeRatioSync?: (ratio: number) => void;
}

/**
 * 鸿蒙系统媒体音量（AudioVolumeManager + AVVolumePanel）与播放器流内无极增益统一控制器：
 * - 纯规则与状态机由 PlayerVolumeRules.PlayerVolumeState 承载，本类负责 AudioKit 订阅、
 *   AVVolumePanel 按需挂载与同步后及时卸载（闲置期绝不常驻以免抢占物理音量键原生系统条）、
 *   冷挂载与中段丢包校验推齐、物理音量键外部对齐与键盘音量快捷键闭环；
 * - 全部定时器收口至宿主 PlayerSessionScope，离页 release() 完整注销 streamVolumeChange 监听并卸载面板。
 */
export class PlayerSystemVolumeController {
  readonly state: PlayerVolumeState = new PlayerVolumeState();
  private readonly host: PlayerSystemVolumeHost;
  private volManager: audio.AudioVolumeManager | null = null;
  private sysVolCb: ((ev: audio.StreamVolumeEvent) => void) | null = null;
  private volPanelKeyboardSession: boolean = false;
  private nudgePulseActive: boolean = false;
  private preMuteVolRatio: number = 0.7;
  private isKeyboardMuted: boolean = false;

  constructor(host: PlayerSystemVolumeHost) {
    this.host = host;
  }

  private notifyVolumeRatioSync(ratio: number): void {
    if (this.host.onVolumeRatioSync !== undefined) {
      this.host.onVolumeRatioSync(ratio);
    }
  }

  clearSyncTimers(): void {
    this.nudgePulseActive = false;
    const scope: PlayerSessionScope = this.host.getSessionScope();
    scope.cancelPage('vol.syncRetry');
    scope.cancelPage('vol.syncNudge');
  }

  clearHideTimer(): void {
    this.host.getSessionScope().cancelPage('vol.panelHide');
  }

  clearAllTimers(): void {
    this.clearSyncTimers();
    this.clearHideTimer();
    const scope: PlayerSessionScope = this.host.getSessionScope();
    scope.cancelPage('vol.warmup');
    scope.cancelPage('vol.warmReady');
  }

  canKeepPanelWarm(requireSlideGesture: boolean): boolean {
    const input: VolPanelWarmPolicyInput = this.host.buildWarmPolicyInput(this.state.sysVolReady);
    return requireSlideGesture ? playerShouldKeepVolPanelWarm(input) : playerCanMountVolPanelNow(input);
  }

  mountPanelAt(step: number): boolean {
    const panel: PlayerVolumePanelModel = this.host.getPanelModel();
    const wasMounted: boolean = panel.mounted;
    if (!wasMounted) {
      this.state.panelConfirmedReady = false;
      panel.mountAt(step);
      this.host.getSessionScope().schedulePage('vol.warmReady', VOL_WARMUP_READY_MS, () => {
        if (!this.host.isPageDisposed() && this.host.getPanelModel().mounted &&
          playerShouldConfirmVolPanelWarmTimer(this.state.confirmedSysVol, this.state.targetSysVolStep)) {
          this.state.panelConfirmedReady = true;
        }
      });
    } else {
      panel.setLevel(step);
    }
    return wasMounted;
  }

  unmountPanel(): void {
    this.clearAllTimers();
    this.state.panelConfirmedReady = false;
    this.volPanelKeyboardSession = false;
    this.host.getPanelModel().unmount();
  }

  scheduleIdleUnmount(synced: boolean): void {
    if (!this.host.getPanelModel().mounted || this.host.isDraggingVolume() || this.canKeepPanelWarm(true)) {
      return;
    }
    const delayMs: number = playerResolveVolPanelPostSessionUnmountMs(synced, this.volPanelKeyboardSession);
    this.host.getSessionScope().schedulePage('vol.panelHide', delayMs, () => {
      if (!this.host.isDraggingVolume() && !this.canKeepPanelWarm(true)) {
        this.unmountPanel();
      }
    });
  }

  ensureWarmIfEligible(): void {
    if (!this.state.sysVolReady) {
      return;
    }
    const idleNow: boolean = !this.host.isDraggingVolume() && !this.host.getSessionScope().hasPageTimer('vol.panelHide');
    const cur: number = this.readFreshSystemVolume();
    if (idleNow && this.state.reconcileFreshStep(cur)) {
      this.state.syncExternal(cur);
      const ctrl: AvPlayerController | null = this.host.getAvCtrl();
      if (ctrl !== null) {
        ctrl.setVolume(1.0);
      }
    }
    if (!this.canKeepPanelWarm(true)) {
      if (idleNow && this.host.getPanelModel().mounted) {
        this.unmountPanel();
      }
      this.notifyVolumeRatioSync(this.state.currentRatio());
      return;
    }
    this.mountPanelAt(cur);
    this.notifyVolumeRatioSync(this.state.currentRatio());
  }

  scheduleWarmup(delayMs: number): void {
    if (this.host.isPageDisposed()) {
      return;
    }
    this.host.getSessionScope().schedulePage('vol.warmup', delayMs, () => {
      if (this.host.isPageDisposed() || !this.host.isPageActive() || this.host.isAppBackgrounded()) {
        return;
      }
      if (this.host.isTransitionBusy()) {
        this.scheduleWarmup(240);
        return;
      }
      if (!this.state.sysVolReady) {
        this.initSystemVolume();
      }
      this.ensureWarmIfEligible();
    });
  }

  initSystemVolume(): void {
    if (this.volManager !== null) {
      return;
    }
    try {
      const vm: audio.AudioVolumeManager = audio.getAudioManager().getVolumeManager();
      this.volManager = vm;
      const minStep: number = vm.getMinVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC);
      const maxStep: number = vm.getMaxVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC);
      const cur: number = vm.getVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC);
      const clampedCur: number = this.state.initSystem(minStep, maxStep, cur);
      this.host.getPanelModel().setLevel(clampedCur);
      this.notifyVolumeRatioSync(this.state.currentRatio());
      this.sysVolCb = (ev: audio.StreamVolumeEvent) => {
        if (this.host.isPageDisposed()) {
          return;
        }
        const out: VolumeStreamOutcome = this.state.handleStreamEvent(
          ev.volume,
          ev.updateUi === true,
          this.host.isDraggingVolume(),
          Date.now()
        );
        if (out.clearSyncRetry) {
          this.clearSyncTimers();
          if (this.host.getPanelModel().mounted && !this.host.isDraggingVolume()) {
            this.scheduleIdleUnmount(true);
          }
        }
        if (out.syncPanelLevel) {
          this.host.getPanelModel().setLevel(out.panelLevel);
        }
        const ctrl: AvPlayerController | null = this.host.getAvCtrl();
        if (out.applyPlayerGain && ctrl !== null) {
          ctrl.setVolume(out.playerGain);
        }
        this.notifyVolumeRatioSync(this.state.currentRatio());
      };
      vm.on('streamVolumeChange', audio.StreamUsage.STREAM_USAGE_MUSIC, this.sysVolCb);
    } catch (_e) {
      this.state.sysVolReady = false;
    }
  }

  readFreshSystemVolume(): number {
    if (this.volManager !== null) {
      try {
        return this.state.clampStep(this.volManager.getVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC));
      } catch (_e) {
      }
    }
    return this.host.getPanelModel().level;
  }

  private runVerifyCheck(delayMs: number): void {
    this.host.getSessionScope().schedulePage('vol.syncRetry', delayMs, () => {
      const panel: PlayerVolumePanelModel = this.host.getPanelModel();
      if (this.host.isPageDisposed() || !panel.mounted || !this.state.sysVolReady) {
        return;
      }
      const res: VolumeVerifyOutcome = this.state.evaluateVerifyCheck(
        panel.mounted,
        this.readFreshSystemVolume(),
        this.host.isDraggingVolume(),
        Date.now(),
        VOL_MAX_SYNC_RETRY_ATTEMPTS
      );
      const ctrl: AvPlayerController | null = this.host.getAvCtrl();
      if (res.applyPlayerGain && ctrl !== null) {
        ctrl.setVolume(res.playerGain);
      }
      if (res.decision === 'already_synced' || res.decision === 'stop') {
        if (!this.host.isDraggingVolume() &&
          (res.decision === 'already_synced' || !this.host.getSessionScope().hasPageTimer('vol.panelHide'))) {
          this.scheduleIdleUnmount(true);
        }
        return;
      }
      if (res.decision === 'retry_later') {
        this.runVerifyCheck(90);
        return;
      }
      // 冷挂载窗口或跨进程偶发丢包：保持 24ms 脉宽跨过单帧 VSync 防止拖动高频覆写吞掉跳变，再推齐最新实时目标档位
      this.nudgePulseActive = true;
      panel.setLevel(res.actualSysVol);
      this.host.getSessionScope().schedulePage('vol.syncNudge', VOL_PANEL_NUDGE_PULSE_MS, () => {
        this.nudgePulseActive = false;
        const latestPanel: PlayerVolumePanelModel = this.host.getPanelModel();
        if (this.host.isPageDisposed() || !latestPanel.mounted) {
          return;
        }
        latestPanel.setLevel(this.state.targetSysVolStep);
        this.state.volSyncRetryAttempts += 1;
        if (this.state.volSyncRetryAttempts < VOL_MAX_SYNC_RETRY_ATTEMPTS) {
          this.runVerifyCheck(playerResolveVolPanelVerifyRetryMs(this.state.panelConfirmedReady));
        }
      });
    });
  }

  scheduleVerifySync(delayMs: number = 120): void {
    if (!this.state.sysVolReady || !this.host.getPanelModel().mounted) {
      return;
    }
    this.state.volSyncRetryAttempts = 0;
    this.runVerifyCheck(delayMs);
  }

  finishPanelSession(verifyNow: boolean, isKeyboardSession: boolean = false): void {
    if (!this.host.getPanelModel().mounted) {
      return;
    }
    this.volPanelKeyboardSession = isKeyboardSession;
    const syncedNow: boolean = this.state.panelConfirmedReady &&
      this.state.confirmedSysVol === this.state.targetSysVolStep;
    if (verifyNow) {
      this.scheduleVerifySync(this.state.panelConfirmedReady ? 120 : VOL_PANEL_COLD_RETRY_DELAY_MS);
    }
    this.scheduleIdleUnmount(syncedNow);
  }

  beginSlideGesture(offsetY: number): number {
    this.volPanelKeyboardSession = false;
    this.clearSyncTimers();
    this.clearHideTimer();
    if (!this.state.sysVolReady) {
      this.initSystemVolume();
    }
    const curVol: number = this.state.sysVolReady ? this.readFreshSystemVolume() : 0;
    const startStep: number = this.state.beginGesture(curVol, offsetY);
    if (this.state.sysVolReady && this.canKeepPanelWarm(false)) {
      const wasMounted: boolean = this.mountPanelAt(startStep);
      if (!wasMounted || !this.state.panelConfirmedReady) {
        this.scheduleVerifySync(VOL_PANEL_COLD_RETRY_DELAY_MS);
      }
    }
    this.host.onVolumeHudRatio(this.state.volStartRatio);
    this.notifyVolumeRatioSync(this.state.volStartRatio);
    return this.state.volStartRatio;
  }

  updateSlideGesture(offsetY: number): void {
    const dragSpan: number = playerComputeVolumeDragSpan(
      this.host.getStageH(),
      this.host.isFullscreen(),
      PrefsStore.settings().volumeSlideSensitivity
    );
    const vStep: ClampedVerticalDragStep = playerComputeClampedVerticalStep(
      this.state.volStartRatio,
      offsetY,
      this.state.volPanStartOffsetY,
      dragSpan,
      0.0,
      1.0
    );
    this.state.reanchorGesture(vStep.nextAnchorVal, vStep.nextAnchorOffsetY);
    this.applySteplessVolume(vStep.value, true, true);
  }

  cancelActiveDrag(): void {
    this.state.resetGestureHaptics();
    if (this.host.getPanelModel().mounted) {
      if (this.canKeepPanelWarm(true)) {
        this.clearSyncTimers();
      } else {
        this.unmountPanel();
      }
    }
  }

  resetGestureHaptics(): void {
    this.state.resetGestureHaptics();
  }

  applySteplessVolume(ratio: number, allowHaptics: boolean, notifyHud: boolean = true): void {
    const panel: PlayerVolumePanelModel = this.host.getPanelModel();
    const effAllowHaptics: boolean = allowHaptics && PrefsStore.settings().haptics;
    const out: VolumeApplyOutcome = this.state.applyRatio(ratio, Date.now(), effAllowHaptics, panel.mounted);
    if (notifyHud) {
      this.host.onVolumeHudRatio(out.clampedRatio);
    }
    this.notifyVolumeRatioSync(out.clampedRatio);
    const ctrl: AvPlayerController | null = this.host.getAvCtrl();
    if (out.applyPlayerGain && ctrl !== null) {
      ctrl.setVolume(out.playerGain);
    }
    if (out.useSystemPanel) {
      if (playerShouldPushPanelLevelNow(this.nudgePulseActive)) {
        panel.setLevel(out.targetPanelLevel);
      }
      if (out.needsSyncVerify && !this.host.getSessionScope().hasPageTimer('vol.syncRetry')) {
        this.scheduleVerifySync(out.needsColdSyncRetry ? 100 : VOL_PANEL_DRAG_LAG_NUDGE_MS);
      }
    }
    if (out.triggerHaptic) {
      Haptics.tick();
    }
  }

  prepareKeyboardSync(): void {
    this.clearHideTimer();
    this.volPanelKeyboardSession = true;
    if (!this.state.sysVolReady) {
      this.initSystemVolume();
    }
    if (this.state.sysVolReady && this.canKeepPanelWarm(false)) {
      const curVol: number = this.readFreshSystemVolume();
      const reconciled: boolean = this.state.prepareKeyboardStep(curVol, Date.now());
      if (!this.host.getPanelModel().mounted || reconciled) {
        this.mountPanelAt(curVol);
      }
    }
  }

  finishKeyboardSync(): void {
    if (!this.state.sysVolReady) {
      return;
    }
    this.finishPanelSession(true, true);
  }

  toggleKeyboardMute(): void {
    this.prepareKeyboardSync();
    const curRatio: number = this.state.currentRatio();
    if (curRatio > 0.01) {
      this.preMuteVolRatio = Math.max(0.15, curRatio);
      this.isKeyboardMuted = true;
      this.applySteplessVolume(0.0, false, false);
      Toast.playerInfo('已静音');
    } else {
      this.isKeyboardMuted = false;
      const restore: number = Math.max(0.2, Math.min(1.0, this.preMuteVolRatio));
      this.applySteplessVolume(restore, false, false);
      Toast.playerInfo('已恢复音量 ' + Math.round(restore * 100) + '%');
    }
    this.finishKeyboardSync();
  }

  adjustKeyboardVolume(delta: number): void {
    this.prepareKeyboardSync();
    const base: number = this.state.currentRatio();
    const next: number = Math.max(0.0, Math.min(1.0, base + delta));
    this.isKeyboardMuted = next <= 0.005;
    if (next > 0.01) {
      this.preMuteVolRatio = next;
    }
    this.applySteplessVolume(next, false, false);
    this.finishKeyboardSync();
    Toast.playerInfo('音量 ' + Math.round(next * 100) + '%');
  }

  syncNewAvCtrl(ctrl: AvPlayerController): void {
    if (this.state.hasSteplessVol || this.state.lastFineVolGain !== 1.0) {
      ctrl.setVolume(this.state.lastFineVolGain);
    }
  }

  prepareAvCtrlForPipHandoff(ctrl: AvPlayerController): void {
    if (this.state.sysVolReady && this.state.hasSteplessVol) {
      ctrl.setVolume(1.0);
    }
  }

  release(): void {
    this.unmountPanel();
    if (this.volManager !== null && this.sysVolCb !== null) {
      try {
        this.volManager.off('streamVolumeChange', this.sysVolCb);
      } catch (_e) {
      }
    }
    this.sysVolCb = null;
    this.volManager = null;
  }
}
