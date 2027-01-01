/**
 * 竖屏连刷（StoryPage）后台听视频会话控制器（#706）：
 * - 统一收口竖屏播放页离开返回应用内（2.1 播控条挂起/续听）与直接上滑退系统后台（2.2 纯音频续听/回前台恢复视频）的完整生命周期；
 * - 从巨石宿主 `StoryPage.ets` 抽离状态追踪与媒体流切换编排，严守纯规则仲裁（`PlayerAudioModeRules.ets`）与先停旧后交接顺序。
 */

import { Toast } from '../../common/Toast';
import { PlayStreamBundle, VideoCardItem } from '../../common/Types';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { AudioHandoffOptions, AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { AvPlayerController } from '../../core/player/AvPlayerController';
import { LocalMpdServer } from '../../core/player/DashMpdBuilder';
import { NetUtil } from '../../core/net/NetUtil';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL,
  AudioHandoffQueueResult,
  AutoBgListenFgRestoreDecision,
  AutoBgListenLeaveAction,
  AutoBgListenSystemBgAction,
  PlayerBgListenSessionState,
  playerCanHandoffToMusicPage,
  playerResolveAutoBgListenOnForeground,
  playerResolveAutoBgListenOnLeave,
  playerResolveAutoBgListenOnSystemBg,
  playerShouldSkipAutoBgListenForReturn,
  storyBuildAudioHandoffQueue
} from '../player/PlayerAudioModeRules';
import { StoryPlayerSlot } from './StorySlideAndHelpers';

export interface StoryBgListenHost {
  isPageDisposed: () => boolean;
  isPopCommitted: () => boolean;
  isPageActive: () => boolean;
  isAppBackgrounded: () => boolean;
  isFromPlayerDetail: () => boolean;
  isUiPlaying: () => boolean;
  getPlayError: () => string;
  getCurrentMs: () => number;
  getDurationMs: () => number;
  getCurrentCid: () => number;
  getCurrentIndex: () => number;
  getItems: () => VideoCardItem[];
  getCurrentItem: () => VideoCardItem | null;
  getActiveSlot: () => StoryPlayerSlot | null;
  resolveItemBvid: (item: VideoCardItem) => string;
  resolveStoryQuality: () => number;
  resolveEffectiveSurfaceId: (slot: StoryPlayerSlot) => string;
  resolveOwnerFace: (item: VideoCardItem) => string;
  resolveViewCount: (item: VideoCardItem) => number;
  onSyncRestoredPosition: (posMs: number, wantAutoPlay: boolean) => void;
  onPrepareLeaveForAudioHandoff: () => void;
  silenceAllSlotsStopping: () => void;
  commitLeavePopWithoutSilence: (hadPushInFlight: boolean) => void;
}

export class StoryBgListenController {
  private readonly host: StoryBgListenHost;
  private readonly state: PlayerBgListenSessionState = new PlayerBgListenSessionState();
  private activeSystemBgSlotId: string = '';

  constructor(host: StoryBgListenHost) {
    this.host = host;
  }

  isSystemBgActive(): boolean {
    return this.state.systemBg;
  }

  isRestoringVideo(): boolean {
    return this.state.restoringVideo;
  }

  reset(): void {
    this.state.reset();
    this.activeSystemBgSlotId = '';
  }

  clearRestoringVideo(): void {
    this.state.restoringVideo = false;
  }

  consumeRestoreStateEvent(nativeState: string, isPureAudioStream: boolean, wantPlay: boolean): boolean {
    return this.state.consumeRestoreStateEvent(nativeState, isPureAudioStream, wantPlay);
  }

  /** 竖屏连刷直接上滑切入系统后台：遵循「后台播放」开关（开启则直切纯音频续听，关闭则暂停待命由系统播控手动控制，#706 / #767） */
  private switchCellularAudioIfStillBackground(active: StoryPlayerSlot, bundle: PlayStreamBundle): void {
    if (!AvPlayerController.isAppInBackground() || this.host.isPageDisposed() || this.host.isPopCommitted()) { return; }
    if (!this.host.isPageActive() || this.host.getActiveSlot() !== active || this.activeSystemBgSlotId !== active.itemId) { return; }
    if (active.ctrl.isDisposed() || active.ctrl.isUserPaused() || active.ctrl.getState() !== 'playing') { return; }
    if (active.ctrl.isPipActive() || !PrefsStore.settings().bgPlay || !NetUtil.isCellular()) { return; }
    if (active.ctrl.getActiveStreamBundle() !== bundle) { return; }
    this.state.streamSwitched = true;
    AvPlayerController.extendBackgroundSwitchGrace(8500);
    const livePos: number = active.ctrl.getCurrentPosMs();
    const pos: number = livePos > 0 ? livePos : this.host.getCurrentMs();
    const qn: number = this.host.resolveStoryQuality();
    const bv: string = active.bvid;
    const cid: number = active.cid;
    const mp4Resolver = (bv !== '' && cid > 0)
      ? (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(bv, cid, Math.min(qn, 64))
      : undefined;
    void active.ctrl.playBundle(bundle, qn, bundle.durlFallbackUrl, pos, true, true, false, false, mp4Resolver, true);
  }

  enterSystemBackground(): void {
    this.state.restoringVideo = false;
    const active: StoryPlayerSlot | null = this.host.getActiveSlot();
    if (active === null || active.ctrl.isDisposed()) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const bundle: PlayStreamBundle | null = active.ctrl.getActiveStreamBundle();
    const hasDashAudio: boolean = bundle !== null && bundle.dashAudios.length > 0;
    const hasMedia: boolean = bundle !== null && (hasDashAudio || bundle.durlFallbackUrl !== '');
    const wasPlaying: boolean = !active.ctrl.isUserPaused() &&
      (this.host.isUiPlaying() || active.ctrl.isActivelyPlayingOrResuming() || active.ctrl.wasPlayingBeforeBackground());
    const action: AutoBgListenSystemBgAction = playerResolveAutoBgListenOnSystemBg({
      autoBgListenOnLeave: cfg.autoBgListenOnLeave,
      bgPlayEnabled: cfg.bgPlay,
      isLive: false,
      alreadyAudioOnly: false,
      autoBgListenSystemBgActive: this.state.systemBg,
      pipActiveOrArmed: false,
      remoteCastActive: false,
      pageDisposedOrPopped: this.host.isPageDisposed() || this.host.isPopCommitted(),
      holdOrError: this.host.getPlayError() !== '',
      hasMediaSource: hasMedia,
      hasSeparateAudioStream: hasDashAudio,
      wasPlaying: wasPlaying,
      cellularBackgroundAudioSwitch: NetUtil.isCellular()
    });
    if (action === 'none') {
      return;
    }
    this.state.systemBg = true;
    this.state.wasPlayingBeforeBg = wasPlaying;
    this.activeSystemBgSlotId = active.itemId;
    active.ctrl.setBackgroundPlayPolicy(AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL);
    active.ctrl.setAvSessionEnabled(true);
    if (action === 'switch_audio_playing' && bundle !== null && hasDashAudio) {
      active.wantPlay = true;
      active.ctrl.setAudioOnlyActive(true);
      active.ctrl.prepareForBackgroundPlay();
      this.state.deferCellularSwitch(() => {
        this.switchCellularAudioIfStillBackground(active, bundle);
      });
      return;
    }
    this.state.streamSwitched = false;
    if (action === 'keep_audio_playing') {
      active.wantPlay = true;
      active.ctrl.setAudioOnlyActive(true);
      active.ctrl.prepareForBackgroundPlay();
      return;
    }
    active.ctrl.prepareForPausedBgListenStandby(wasPlaying);
  }

  /** 未开总后台播放退后台暂停待命期间，用户在系统播控/锁屏/耳机手动点播放时按需切入纯音频续听（#767） */
  resumeManualBgListenFromSession(slotItemId: string): boolean {
    if (this.host.isPageDisposed() || this.host.isPopCommitted() || !this.host.isPageActive() ||
      this.host.getPlayError() !== '') {
      return false;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.autoBgListenOnLeave) {
      return false;
    }
    if (!this.state.systemBg) {
      if (!AvPlayerController.isAppInBackground()) {
        return false;
      }
      this.state.systemBg = true;
      this.state.wasPlayingBeforeBg = true;
    }
    const active: StoryPlayerSlot | null = this.host.getActiveSlot();
    if (active === null || active.ctrl.isDisposed() || active.itemId !== slotItemId) {
      return false;
    }
    const bundle: PlayStreamBundle | null = active.ctrl.getActiveStreamBundle();
    const hasDashAudio: boolean = bundle !== null && bundle.dashAudios.length > 0;
    const hasMedia: boolean = bundle !== null && (hasDashAudio || bundle.durlFallbackUrl !== '');
    if (!hasMedia) {
      return false;
    }
    this.state.restoringVideo = false;
    this.activeSystemBgSlotId = active.itemId;
    active.ctrl.setBackgroundPlayPolicy(AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL);
    active.ctrl.setAvSessionEnabled(true);
    if (!this.state.streamSwitched && bundle !== null && hasDashAudio) {
      this.state.streamSwitched = true;
      active.wantPlay = true;
      AvPlayerController.extendBackgroundSwitchGrace(8500);
      active.ctrl.prepareForBackgroundPlay();
      const livePos: number = active.ctrl.getCurrentPosMs();
      const pos: number = livePos > 0 ? livePos : this.host.getCurrentMs();
      const qn: number = this.host.resolveStoryQuality();
      const bv: string = active.bvid;
      const cid: number = active.cid;
      const mp4Resolver = (bv !== '' && cid > 0)
        ? (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(bv, cid, Math.min(qn, 64))
        : undefined;
      void active.ctrl.playBundle(bundle, qn, bundle.durlFallbackUrl, pos, true, true, false, false, mp4Resolver, true);
      return true;
    }
    active.wantPlay = true;
    active.ctrl.setAudioOnlyActive(true);
    active.ctrl.prepareForBackgroundPlay();
    return false;
  }

  /** 系统后台自动听视频回到前台时恢复视频画面；返回 true 表示已主动重建视频流，调用方跳过冗余 handleForegroundReturn */
  restoreVideoOnForegroundIfNeeded(): boolean {
    if (this.host.isPageDisposed() || this.host.isPopCommitted() ||
      this.host.isAppBackgrounded() || AvPlayerController.isAppInBackground()) {
      return false;
    }
    if (this.state.restoringVideo) {
      return true;
    }
    if (!this.state.systemBg) {
      return false;
    }
    const active: StoryPlayerSlot | null = this.host.getActiveSlot();
    if (active === null || active.ctrl.isDisposed()) {
      this.reset();
      return false;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const bundle: PlayStreamBundle | null = active.ctrl.getActiveStreamBundle();
    const hasMedia: boolean = bundle !== null && (bundle.dashVideos.length > 0 || bundle.durlFallbackUrl !== '');
    const avSt: string = active.ctrl.getState();
    const curPlaying: boolean = active.ctrl.isEffectiveUiPlaying() || active.ctrl.isActivelyPlayingOrResuming() ||
      avSt === 'playing' || (avSt === 'idle' && active.ctrl.isAutoPlayNextPrepare());
    const switchedToPureAudio: boolean = (this.activeSystemBgSlotId === active.itemId && this.state.streamSwitched) ||
      active.ctrl.isPureAudioStream();
    const decision: AutoBgListenFgRestoreDecision = playerResolveAutoBgListenOnForeground({
      autoBgListenSystemBgActive: this.state.systemBg,
      streamWasSwitchedToAudio: switchedToPureAudio,
      bgPlayEnabled: cfg.bgPlay,
      autoResumeOnForeground: cfg.autoResumeOnForeground,
      wasPlayingBeforeBg: this.state.wasPlayingBeforeBg,
      currentlyPlayingInBg: curPlaying,
      userPausedInBg: active.ctrl.isUserPaused(),
      completedInBg: avSt === 'completed',
      hasMediaSource: hasMedia,
      bgInterruptedByAudioFocus: active.ctrl.isBgInterruptedByAudioFocus()
    });
    if (!decision.shouldRestoreVideo) {
      return false;
    }
    this.reset();
    active.ctrl.setAudioOnlyActive(false);
    if (!decision.rebuildVideoStream || bundle === null) {
      return false;
    }
    const livePos: number = active.ctrl.getCurrentPosMs();
    const pos: number = livePos > 0 ? livePos : this.host.getCurrentMs();
    active.currentMs = pos;
    active.wantPlay = decision.wantAutoPlay;
    active.firstFrameReady = false;
    this.state.restoringVideo = true;
    this.host.onSyncRestoredPosition(pos, decision.wantAutoPlay);
    const liveSid: string = this.host.resolveEffectiveSurfaceId(active);
    if (liveSid !== '') {
      active.ctrl.updateSurface(liveSid, true);
    }
    LocalMpdServer.shared().recycleMediaSession();
    const qn: number = this.host.resolveStoryQuality();
    const bv: string = active.bvid;
    const cid: number = active.cid;
    const mp4Resolver = (bv !== '' && cid > 0)
      ? (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(bv, cid, Math.min(qn, 64))
      : undefined;
    void active.ctrl.playBundle(
      bundle,
      qn,
      bundle.durlFallbackUrl,
      pos,
      decision.wantAutoPlay,
      false,
      false,
      true,
      mp4Resolver,
      true
    );
    return true;
  }

  /** 离开竖屏连刷返回非播放页时移交全局「听」引擎（先静音停播旧槽位，再交接播控条，避免会话竞态） */
  tryHandoffOnLeave(hadPushInFlight: boolean): boolean {
    if (playerShouldSkipAutoBgListenForReturn(false, this.host.isFromPlayerDetail(), false)) {
      return false;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const it: VideoCardItem | null = this.host.getCurrentItem();
    if (it === null) {
      return false;
    }
    const bv: string = this.host.resolveItemBvid(it);
    const active: StoryPlayerSlot | null = this.host.getActiveSlot();
    const bundle: PlayStreamBundle | null = active !== null ? active.ctrl.getActiveStreamBundle() : null;
    const hasPreloaded: boolean = bundle !== null && (bundle.dashAudios.length > 0 || bundle.durlFallbackUrl !== '');
    const canMusic: boolean = playerCanHandoffToMusicPage(false, bv, hasPreloaded);
    const wasPlaying: boolean = active !== null && !active.ctrl.isUserPaused() &&
      (this.host.isUiPlaying() || active.ctrl.isActivelyPlayingOrResuming());
    const completedNow: boolean = active !== null && active.ctrl.getState() === 'completed';
    const curCid: number = this.host.getCurrentCid();
    const resolvedCid: number = curCid > 0 ? curCid : (active !== null && active.cid > 0 ? active.cid : it.cid);
    const action: AutoBgListenLeaveAction = playerResolveAutoBgListenOnLeave({
      autoBgListenOnLeave: cfg.autoBgListenOnLeave,
      bgPlayEnabled: cfg.bgPlay,
      isLive: false,
      canHandoff: canMusic,
      remoteCastActive: false,
      dataSaverOrCellularHold: false,
      hasPlayError: this.host.getPlayError() !== '',
      wasPlaying: wasPlaying,
      completedAtEnd: completedNow,
      hasLoadedProgressOrMedia: hasPreloaded || resolvedCid > 0 || this.host.getCurrentMs() > 0
    });
    if (action === 'none') {
      return false;
    }
    const queueRes: AudioHandoffQueueResult = storyBuildAudioHandoffQueue(
      this.host.getItems(),
      this.host.getCurrentIndex(),
      bv,
      resolvedCid,
      this.host.resolveOwnerFace(it),
      this.host.resolveViewCount(it)
    );
    if (queueRes.cards.length === 0) {
      return false;
    }
    const autoPlay: boolean = action === 'handoff_playing';
    const livePos: number = active !== null ? active.ctrl.getCurrentPosMs() : 0;
    const pos: number = livePos > 0 ? livePos : this.host.getCurrentMs();
    const hostDurMs: number = this.host.getDurationMs();
    const durMs: number = active !== null && active.durationMs > 0
      ? active.durationMs
      : (hostDurMs > 0 ? hostDurMs : it.duration * 1000);
    this.reset();
    this.host.onPrepareLeaveForAudioHandoff();
    this.host.silenceAllSlotsStopping();
    if (autoPlay) {
      AvPlayerController.extendBackgroundSwitchGrace(4500);
    }
    const opts: AudioHandoffOptions = {
      autoPlay: autoPlay,
      videoReturnMode: true,
      expandMiniBar: true,
      durationMs: durMs
    };
    void AudioPlayerManager.shared().handoffFromVideoPlayer(
      queueRes.cards[queueRes.index],
      pos,
      queueRes.cards,
      queueRes.index,
      bundle,
      opts
    );
    Toast.playerOk(autoPlay
      ? '已切换后台听视频，点击播控可恢复画面'
      : '已挂起后台听视频（暂停态），点击即可播放或恢复画面');
    this.host.commitLeavePopWithoutSilence(hadPushInFlight);
    return true;
  }
}
