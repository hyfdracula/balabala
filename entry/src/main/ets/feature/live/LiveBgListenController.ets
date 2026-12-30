/**
 * 直播间（LivePlayerPage）后台听直播会话控制器（#794）：
 * - 统一收口直播间离开返回应用内（AudioMiniBar 播控条挂起/续听）与直接上滑退系统后台（纯音频续听/回前台恢复画面）的完整生命周期；
 * - 从宿主 `LivePlayerPage.ets` 抽离状态追踪与交接编排，严格复用 `LiveBgListenRules.ets` 纯规则与先静音停旧后交接顺序。
 */

import { Toast } from '../../common/Toast';
import { VideoCardItem } from '../../common/Types';
import { AudioHandoffOptions, AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { AvPlayerController } from '../../core/player/AvPlayerController';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL,
  AutoBgListenLeaveAction,
  PlayerBgListenSessionState
} from '../player/PlayerAudioModeRules';
import {
  LiveAutoBgListenFgRestoreDecision,
  LiveAutoBgListenSystemBgAction,
  liveBuildAudioHandoffCard,
  liveResolveAutoBgListenOnForeground,
  liveResolveAutoBgListenOnLeave,
  liveResolveAutoBgListenOnSystemBg
} from './LiveBgListenRules';

export interface LiveBgListenHost {
  getAvCtrl: () => AvPlayerController | null;
  isPageDisposed: () => boolean;
  isPopCommitted: () => boolean;
  isExitingToMiniWindow: () => boolean;
  isAppBackgrounded: () => boolean;
  isAudioOnlyMode: () => boolean;
  isSystemPipInFlight: () => boolean;
  isRemoteCasting: () => boolean;
  isUiPlaying: () => boolean;
  isAwaitingManualStart: () => boolean;
  isFirstFrameReady: () => boolean;
  getPlayError: () => string;
  getRoomId: () => number;
  getRoomTitle: () => string;
  getRoomCover: () => string;
  getAnchorName: () => string;
  getAnchorMid: () => number;
  getAnchorFace: () => string;
  getAreaName: () => string;
  onApplyAutoAudioOnly: (enabled: boolean, wantAutoPlayOnRestore: boolean) => void;
  onCommitLeaveForAudioHandoff: (clearToHome: boolean, preserveLandscape: boolean) => void;
  silenceCurrentPlayerForHandoff: (clearToHome: boolean) => void;
}

export class LiveBgListenController {
  private readonly host: LiveBgListenHost;
  private readonly state: PlayerBgListenSessionState = new PlayerBgListenSessionState();

  constructor(host: LiveBgListenHost) {
    this.host = host;
  }

  isSystemBgActive(): boolean {
    return this.state.systemBg;
  }

  reset(): void {
    this.state.reset();
  }

  /** 直播间直接上滑切入系统后台（或自动系统画中画 900ms 超时降级）：按独立「后台听直播模式」切入纯音频续听 */
  enterSystemBackground(ignoreArmedPip: boolean = false): boolean {
    this.state.restoringVideo = false;
    const ctrl: AvPlayerController | null = this.host.getAvCtrl();
    if (ctrl === null || ctrl.isDisposed()) {
      return false;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const pipNow: boolean = this.host.isSystemPipInFlight() ||
      ctrl.isPipActive() ||
      (!ignoreArmedPip && ctrl.isAutoPiPArmed());
    const hasMedia: boolean = ctrl.hasLiveMediaSource() || this.host.isUiPlaying() || this.host.isFirstFrameReady();
    const wasPlaying: boolean = !ctrl.isUserPaused() &&
      (this.host.isUiPlaying() || ctrl.isActivelyPlayingOrResuming() || ctrl.wasPlayingBeforeBackground());
    const action: LiveAutoBgListenSystemBgAction = liveResolveAutoBgListenOnSystemBg({
      liveAutoBgListenOnLeave: cfg.liveAutoBgListenOnLeave,
      liveBgPlayEnabled: cfg.liveBgPlay,
      alreadyAudioOnly: this.host.isAudioOnlyMode(),
      autoBgListenSystemBgActive: this.state.systemBg,
      pipActiveOrArmed: pipNow,
      remoteCastActive: this.host.isRemoteCasting(),
      pageDisposedOrPopped: this.host.isPageDisposed() || this.host.isPopCommitted() || this.host.isExitingToMiniWindow(),
      hasPlayError: this.host.getPlayError() !== '',
      hasLiveMediaReady: hasMedia,
      wasPlaying: wasPlaying,
      awaitingManualStart: this.host.isAwaitingManualStart(),
      externalAudioPlaying: AudioPlayerManager.shared().isActivelyPlaying()
    });
    if (action === 'none') {
      return false;
    }
    this.state.systemBg = true;
    this.state.streamSwitched = false;
    this.state.wasPlayingBeforeBg = wasPlaying;
    ctrl.setBackgroundPlayPolicy(AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL);
    if (action === 'suspend_audio_paused') {
      ctrl.prepareForPausedBgListenStandby(wasPlaying);
      return false;
    }
    ctrl.setAudioOnlyActive(true);
    this.host.onApplyAutoAudioOnly(true, false);
    if (action === 'keep_audio_playing') {
      ctrl.prepareForBackgroundPlay();
      return true;
    }
    return false;
  }

  /** 未开「后台播放直播」退后台暂停待命期间，用户在系统播控/锁屏/耳机手动点播放时按需切入纯音频续听直播（#767 / #794） */
  resumeManualBgListenFromSession(): boolean {
    if (
      this.host.isPageDisposed() ||
      this.host.isPopCommitted() ||
      this.host.isExitingToMiniWindow() ||
      this.host.getPlayError() !== '' ||
      this.host.isRemoteCasting()
    ) {
      return false;
    }
    const ctrl: AvPlayerController | null = this.host.getAvCtrl();
    const cfg: AppSettings = PrefsStore.settings();
    if (ctrl === null || ctrl.isDisposed() || !cfg.liveAutoBgListenOnLeave || ctrl.isPipActive()) {
      return false;
    }
    if (!this.state.systemBg) {
      if (this.host.isAudioOnlyMode() || !AvPlayerController.isAppInBackground()) {
        return false;
      }
      this.state.systemBg = true;
      this.state.wasPlayingBeforeBg = true;
    }
    const hasMedia: boolean = ctrl.hasLiveMediaSource() || this.host.isUiPlaying() || this.host.isFirstFrameReady();
    if (!hasMedia) {
      return false;
    }
    this.state.restoringVideo = false;
    this.state.streamSwitched = false;
    ctrl.setBackgroundPlayPolicy(AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL);
    ctrl.setAudioOnlyActive(true);
    this.host.onApplyAutoAudioOnly(true, false);
    ctrl.prepareForBackgroundPlay();
    return false;
  }

  /** 系统后台自动听直播切回前台时恢复直播画面（严禁篡改用户手动开启的页内听直播） */
  restoreVideoOnForegroundIfNeeded(): boolean {
    if (
      this.host.isPageDisposed() ||
      this.host.isPopCommitted() ||
      this.host.isExitingToMiniWindow() ||
      this.host.isAppBackgrounded() ||
      AvPlayerController.isAppInBackground()
    ) {
      return false;
    }
    if (!this.state.systemBg) {
      return false;
    }
    const ctrl: AvPlayerController | null = this.host.getAvCtrl();
    const cfg: AppSettings = PrefsStore.settings();
    const avSt: string = ctrl !== null && !ctrl.isDisposed() ? ctrl.getState() : 'idle';
    const curPlaying: boolean = ctrl !== null && !ctrl.isDisposed() &&
      (ctrl.isEffectiveUiPlaying() || ctrl.isActivelyPlayingOrResuming() ||
        avSt === 'playing' || (avSt === 'idle' && ctrl.isAutoPlayNextPrepare()));
    const decision: LiveAutoBgListenFgRestoreDecision = liveResolveAutoBgListenOnForeground({
      autoBgListenSystemBgActive: this.state.systemBg,
      liveBgPlayEnabled: cfg.liveBgPlay,
      autoResumeOnForeground: cfg.autoResumeOnForeground,
      wasPlayingBeforeBg: this.state.wasPlayingBeforeBg,
      currentlyPlayingInBg: curPlaying,
      userPausedInBg: ctrl !== null && !ctrl.isDisposed() && ctrl.isUserPaused(),
      bgInterruptedByAudioFocus: ctrl !== null && !ctrl.isDisposed() && ctrl.isBgInterruptedByAudioFocus()
    });
    if (!decision.shouldRestoreVideo) {
      return false;
    }
    const hadAutoAudioOnly: boolean = this.host.isAudioOnlyMode();
    this.reset();
    if (ctrl !== null && !ctrl.isDisposed()) {
      ctrl.setAudioOnlyActive(false);
      if (hadAutoAudioOnly) {
        ctrl.markPendingSurfaceRestoreIfNeeded(decision.wantAutoPlay);
      }
    }
    this.host.onApplyAutoAudioOnly(false, decision.wantAutoPlay);
    return true;
  }

  /** 离开直播间返回应用内时移交全局「听」引擎（先静音停旧控制器，再交接听直播播控条，杜绝会话竞态） */
  tryHandoffOnLeave(clearToHome: boolean, preserveLandscape: boolean = false): boolean {
    const cfg: AppSettings = PrefsStore.settings();
    const rid: number = this.host.getRoomId();
    const ctrl: AvPlayerController | null = this.host.getAvCtrl();
    const hasMedia: boolean = ctrl !== null && !ctrl.isDisposed() &&
      (ctrl.hasLiveMediaSource() || this.host.isUiPlaying() || this.host.isFirstFrameReady());
    const wasPlaying: boolean = ctrl !== null && !ctrl.isDisposed() && !ctrl.isUserPaused() &&
      (this.host.isUiPlaying() || ctrl.isActivelyPlayingOrResuming());
    const action: AutoBgListenLeaveAction = liveResolveAutoBgListenOnLeave({
      liveAutoBgListenOnLeave: cfg.liveAutoBgListenOnLeave,
      liveBgPlayEnabled: cfg.liveBgPlay,
      roomId: rid,
      remoteCastActive: this.host.isRemoteCasting(),
      hasPlayError: this.host.getPlayError() !== '',
      wasPlaying: wasPlaying,
      awaitingManualStart: this.host.isAwaitingManualStart(),
      hasLiveMediaReady: hasMedia,
      externalAudioPlaying: AudioPlayerManager.shared().isActivelyPlaying()
    });
    if (action === 'none') {
      return false;
    }
    const preloadedUrls: string[] = (ctrl !== null && !ctrl.isDisposed()) ? ctrl.getLiveCandidates() : [];
    const card: VideoCardItem = liveBuildAudioHandoffCard({
      roomId: rid,
      title: this.host.getRoomTitle(),
      cover: this.host.getRoomCover(),
      ownerName: this.host.getAnchorName(),
      ownerMid: this.host.getAnchorMid(),
      ownerFace: this.host.getAnchorFace(),
      areaName: this.host.getAreaName()
    });
    const autoPlay: boolean = action === 'handoff_playing';
    this.reset();
    this.host.silenceCurrentPlayerForHandoff(clearToHome);
    if (autoPlay) {
      AvPlayerController.extendBackgroundSwitchGrace(4500);
    }
    const opts: AudioHandoffOptions = {
      autoPlay: autoPlay,
      videoReturnMode: true,
      expandMiniBar: true,
      durationMs: 0,
      preloadedLiveUrls: preloadedUrls.length > 0 ? preloadedUrls : undefined
    };
    void AudioPlayerManager.shared().handoffFromVideoPlayer(card, 0, undefined, 0, null, opts);
    this.host.onCommitLeaveForAudioHandoff(clearToHome, preserveLandscape);
    Toast.playerOk(autoPlay
      ? '已切换后台听直播，点击播控可恢复画面'
      : '已挂起后台听直播（暂停态），点击即可播放或恢复画面');
    return true;
  }
}
