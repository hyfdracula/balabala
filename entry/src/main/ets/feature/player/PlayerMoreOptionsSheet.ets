import { DafeiyuCommentBanner } from '../../common/DafeiyuCommentBanner';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import {
  formatPlayerToastHintsStatusLabel,
  PLAYER_TOAST_HINTS_DEFAULT
} from '../../common/PlaybackToastPolicy';
import {
  formatShowControlsOnAutoPlayStatusLabel,
  PLAYER_SHOW_CONTROLS_ON_AUTO_PLAY_DEFAULT
} from './PlayerControlsVisibilityPolicy';
import {
  formatPlayerHideStatusBarStatusLabel,
  formatPlayerHideStatusBarToast,
  PLAYER_HIDE_STATUS_BAR_DEFAULT
} from './PlayerStatusBarPolicy';
import {
  formatPlayerShowCoverStatusLabel,
  formatPlayerShowCoverToast,
  PLAYER_SHOW_COVER_DEFAULT
} from './PlayerCoverDisplayPolicy';
import { StorageKeys } from '../../common/StorageKeys';
import { SubtitleAiBadge } from '../../common/SubtitleAiBadge';
import {
  isAiGeneratedSubtitleTrack,
  subtitleTrackA11yLabel,
  subtitleTrackDisplayBaseLabel
} from '../../common/SubtitleTrackRules';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { SubtitleTrackMeta } from '../../common/Types';
import { VideoNotInterestedPanel } from '../../common/VideoNotInterestedPanel';
import { VideoNotInterestedReason } from '../../common/VideoNotInterestedPolicy';
import {
  isSdrColorModeSelectable,
  normalizeSdrFullColorMode,
  SDR_FULL_COLOR_MODES,
  SDR_FULL_COLOR_OFF,
  SdrColorCapabilities,
  SdrColorStatusTone,
  sdrFullColorShortLabel,
  sdrFullColorToolboxExplainNote,
  sdrFullColorToolboxHintTone,
  sdrFullColorToolboxStatusHint,
  shouldShowPlayerToolboxSdrColor
} from '../../core/player/VideoColorRules';
import {
  LIVE_AUDIO_BOOST_DEFAULT,
  LIVE_AUDIO_BOOST_MODES,
  LIVE_AUDIO_BOOST_OFF,
  LiveAudioBoostMode,
  liveAudioBoostDesc,
  liveAudioBoostShortLabel,
  liveAudioBoostToolboxStatus,
  normalizeLiveAudioBoostMode
} from '../../core/player/LiveAudioLoudnessRules';
import {
  VR_PROJ_DUAL_EYE,
  VR_PROJ_PLANET,
  VR_PROJ_SPHERE,
  vrProjectionLabel
} from '../../core/player/VrController';
import { SleepTimerManager } from '../../core/player/SleepTimerManager';
import {
  SLEEP_TIMER_EXTEND_MINUTES,
  formatSleepBadgeText,
  isCustomSleepMinutes,
  resolveSleepPresets,
  sleepPresetLabel
} from '../../core/player/SleepTimerRules';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { formatDanmakuPositionSummary } from '../../core/danmaku/DanmakuTopAvoidRules';
import {
  formatAspectToolboxStatusHint,
  PLAYER_NON_FS_FILL_ADAPTIVE_DEFAULT,
  resolveAspectToolboxSelectedMode
} from './PlayerAspectFillRules';
import { PlayerActionBarView } from './PlayerActionBar';
import { normalizePlayerActionBarConfig } from './PlayerActionBarConfig';
import { formatClearPlayStackTileLabel } from './PlayerBackStackRules';
import {
  CTRL_SCALE_PCT_DEFAULT,
  CTRL_SCALE_PCT_MAX,
  CTRL_SCALE_PCT_MIN,
  CTRL_SCALE_QUICK_STEPS,
  FS_CTRL_SCALE_FOLLOW,
  PlayerControlLayoutConfig,
  PlayerLayoutPresetSpec,
  buildPlayerLayoutPreset,
  clonePlayerControlLayout,
  controlScaleQuickLabel,
  defaultPlayerControlLayout,
  detectPlayerLayoutPreset,
  resolveEffectiveControlScalePct
} from './PlayerControlLayout';
import {
  ASPECT_MODES,
  AUTO_ROTATE_MODES,
  FULLSCREEN_CLOCK_MODES,
  LOOP_MODES,
  PROGRESS_BAR_MODES,
  SPEED_LIST,
  VIDEO_SCALE_PRESETS,
  aspectLabelOf,
  autoRotateModeLabel,
  formatVideoScale,
  fullscreenClockModeLabel,
  fullscreenStatusItemsSummary,
  loopModeLabel,
  playLoopModeHintText,
  progressBarModeLabel
} from './PlayerModels';
import {
  SUBTITLE_CTRL_BTN_MODES,
  SUBTITLE_CTRL_BTN_TAP_MODES,
  normalizeSubtitleBtnMode,
  normalizeSubtitleBtnTapMode,
  subtitleCtrlBtnModeShortLabel,
  subtitleCtrlBtnTapModeShortLabel
} from './PlayerSubtitleSheet';
import { PlayerMoreToolTile } from './PlayerWidgets';
import {
  LONG_PRESS_HUD_AUTO_HIDE_MODES,
  LONG_PRESS_HUD_AUTO_HIDE_OFF,
  LONG_PRESS_HUD_SCALE_QUICK_STEPS,
  LongPressHudAutoHideMode,
  formatLongPressHudSummary,
  longPressHudAutoHideModeShortLabel,
  longPressHudScaleQuickLabel,
  normalizeLongPressHudAutoHideMode,
  normalizeLongPressHudScalePct
} from './PlayerLongPressHudPolicy';
import {
  PINCH_FULLSCREEN_MODES,
  PinchFullscreenMode,
  formatPinchFullscreenPillLabel,
  formatPinchFullscreenShortLabel,
  formatPinchFullscreenToast,
  normalizePinchFullscreenMode
} from './PlayerPinchFullscreenRules';
import {
  playerFormatPinchZoomToggleLabel,
  playerFormatPinchZoomToggleToast,
  playerFormatToolboxZoomSubtitle
} from './PlayerGestureEngine';
import {
  PLAYER_INFO_BOX_STYLE_OPTIONS,
  PLAYER_PANEL_TOP_ROUNDED_DEFAULT,
  PlayerInfoBoxStyle,
  PlayerInfoBoxStyleOption,
  formatPlayerPanelTopRoundedStatusLabel,
  formatPlayerPanelTopRoundedToast,
  normalizePlayerInfoBoxStyle,
  playerInfoBoxStyleToastText
} from './PlayerInfoBoxStylePolicy';
import {
  OFFLINE_PLAY_EXPAND_LIST_DEFAULT,
  resolveOfflineMenuViewAction
} from './PlayerOfflineListPolicy';
import {
  VOLUME_SLIDE_SENSITIVITY_MODES,
  VOLUME_SLIDE_SENSITIVITY_STANDARD,
  VolumeSlideSensitivity,
  normalizeVolumeSlideSensitivity,
  volumeSlideSensitivityDesc,
  volumeSlideSensitivityShortLabel,
  volumeSlideSensitivityToastText
} from './PlayerVolumeRules';
import {
  CENTER_SWIPE_FS_MODES,
  formatCenterSwipeFsPillLabel,
  formatCenterSwipeFsShortLabel,
  formatCenterSwipeFsToast,
  isStoryAutoModeActive,
  resolveStoryAutoModeToggleUpdate,
  StoryAutoModeToggleUpdate
} from '../settings/SettingsSearchRules';

/** 播放页更多工具箱浮层（画面比例/缩放、快捷磁贴、大肥鱼净化、VR、双语字幕、自动旋转、循环与定时关闭） */
@Component
export struct PlayerMoreOptionsSheetView {
  @Prop isLive: boolean = false;
  @Prop isFullscreen: boolean = false;
  @Prop isWideSplit: boolean = false;
  @Prop isPortraitFullscreen: boolean = false;
  @Prop canSwitchFsOrientation: boolean = false;
  @Prop verticalLandscapeFsBtn: boolean = true;
  @Prop playerFsOrientSwitchBtn: boolean = false;
  @Prop canEnterStory: boolean = false;
  @Prop playerSwipeDownStory: boolean = true;
  @Prop playerLandscapeStoryBtn: boolean = true;
  @Prop currentQualityLabel: string = '1080P';
  @Prop liveAudioBoostMode: string = LIVE_AUDIO_BOOST_DEFAULT;
  @Prop liveLoudnessGainDb: number = 0;
  @Prop isHdrActive: boolean = false;
  @Prop sdrFullColorMode: string = SDR_FULL_COLOR_OFF;
  @Prop sdrFullColorEffective: string = SDR_FULL_COLOR_OFF;
  @Prop sdrFullColorSystemAiHdrEnabled: boolean | null = null;
  @Prop aiHdrSupported: boolean = false;
  @Prop vpeHardwareSupported: boolean = false;
  @Prop playbackSpeed: number = 1.0;
  @Prop videoW: number = 0;
  @Prop videoH: number = 0;
  @Prop aspectMode: string = 'contain';
  @Prop effectiveAspectMode: string = '';
  @Prop nonFsFillAdaptive: boolean = PLAYER_NON_FS_FILL_ADAPTIVE_DEFAULT;
  @Prop audioOnlyMode: boolean = false;
  @Prop screenLocked: boolean = false;
  @Prop keepScreenOn: boolean = true;
  @Prop vrModeActive: boolean = false;
  @Prop isVideoZoomed: boolean = false;
  @Prop videoScale: number = 1.0;
  @Prop isCasting: boolean = false;
  @Prop videoMirrored: boolean = false;
  @Prop sponsorTileLabel: string = '标记空降';
  @Prop sponsorTileActive: boolean = false;
  @Prop aiSummaryActive: boolean = false;
  @Prop dafeiyuTileLabel: string = '大肥鱼';
  @Prop aiCommentFilterMode: string = 'off';
  @Prop autoSystemPipEnabled: boolean = false;
  @Prop commentOid: string = '';
  @Prop dafeiyuToolboxToggleTick: number = 0;
  @Prop vrFovDeg: number = 75;
  @Prop vrProjectionMode: number = VR_PROJ_SPHERE;
  @Prop vrGyroOn: boolean = false;
  @Prop subtitleTracks: SubtitleTrackMeta[] = [];
  @Prop hasSubtitleCues: boolean = false;
  @Prop subtitleOn: boolean = false;
  @Prop activeSubIdx: number = -1;
  @Prop secondarySubIdx: number = -1;
  @Prop subtitleBottomOffsetFs: number = 9;
  @Prop playerSubtitleBtnMode: string = 'all';
  @Prop playerSubtitleBtnTapMode: string = 'toggle';
  @Prop centerPlayBtn: boolean = true;
  @Prop asrConfigured: boolean = false;
  @Prop asrLoading: boolean = false;
  @Prop asrStatusHint: string = '';
  @Prop hasAsrTrack: boolean = false;
  @Prop autoRotateMode: string = 'off';
  @Prop autoRotateLargeScreenFs: boolean = false;
  @Prop autoRotateReturnComments: boolean = false;
  @Prop fullscreenAutoRotate: boolean = false;
  @Prop progressBarMode: string = 'always';
  @Prop fullscreenClockMode: string = 'off';
  @Prop fullscreenClockShowTime: boolean = true;
  @Prop fullscreenClockShowBattery: boolean = false;
  @Prop fullscreenClockShowNetwork: boolean = false;
  @Prop fullscreenStatusSide: string = 'top_right';
  @Prop playLoopMode: string = 'list';
  @Prop autoPlayNext: boolean = true;
  @Prop portraitFsNoAutoNextRelated: boolean = false;
  @Prop pauseAutoNextOnComments: boolean = true;
  @Prop sleepRemainSec: number = 0;
  @Prop sleepModeMin: number = 0;
  @Prop sleepCustomEditorOpen: boolean = false;
  @Prop sleepCustomInput: string = '';
  @Prop bottomInset: number = 0;
  @Prop liked: boolean = false;
  @Prop coined: boolean = false;
  @Prop coinedCount: number = 0;
  @Prop coinCharging: boolean = false;
  @Prop faved: boolean = false;
  @Prop watchLater: boolean = false;
  @Prop tripleCharging: boolean = false;
  @Prop likeCount: number = 0;
  @Prop coinCount: number = 0;
  @Prop favoriteCount: number = 0;
  @Prop shareCount: number = 0;
  @Prop showNotInterested: boolean = false;
  @Prop notInterestedMarked: boolean = false;
  @Prop notInterestedAutoNext: boolean = true;
  @Prop @Watch('onCurrentVideoKeyChange') currentVideoKey: string = '';
  @Prop currentVideoTitle: string = '';
  @Prop currentOwnerName: string = '';
  @Prop currentOwnerMid: number = 0;
  @Prop currentZoneName: string = '';
  @Prop showBackHomeTile: boolean = false;
  @Prop playStackClearCount: number = 0;
  @Prop isPlayingOffline: boolean = false;
  @Prop offlineListPanelActive: boolean = false;
  @Prop offlineCacheCount: number = 0;

  onOpenQualitySheet: () => void = () => {};
  onSetLiveAudioBoostMode: (mode: string) => void = () => {};
  onApplySpeed: (sp: number) => void = () => {};
  onSetSdrFullColorMode: (mode: string) => void = () => {};
  onApplyAspectMode: (mode: string) => void = () => {};
  onApplyVideoScalePreset: (scale: number) => void = () => {};
  onOpenCast: () => void = () => {};
  onOpenSleepTimer: () => void = () => {};
  onToggleAudioOnly: () => void = () => {};
  onOpenMusicPlayer: () => void = () => {};
  onToggleVrMode: () => void = () => {};
  onToggleMirror: () => void = () => {};
  onToggleScreenLock: () => void = () => {};
  onToggleKeepScreenOn: () => void = () => {};
  onOpenDmSettings: () => void = () => {};
  onOpenLiveAnchorSpace: () => void = () => {};
  onOpenDanmakuList: () => void = () => {};
  onOpenNoteSheet: () => void = () => {};
  onOpenAiSummary: () => void = () => {};
  onOpenSponsorSubmit: () => void = () => {};
  onToggleDafeiyuToolbox: () => void = () => {};
  onOpenInAppMiniWindow: () => void = () => {};
  onTriggerPiP: () => void = () => {};
  onToggleAutoSystemPip: () => void = () => {};
  onOpenShareSheet: () => void = () => {};
  onCopyLink: () => void = () => {};
  onOpenCoverPreview: () => void = () => {};
  onCaptureVideoFrame: () => void = () => {};
  onOpenLayoutCustom: () => void = () => {};
  onSwitchFullscreenOrientation: () => void = () => {};
  onToggleVerticalLandscapeFsBtn: () => void = () => {};
  onTogglePlayerFsOrientSwitchBtn: () => void = () => {};
  onOpenStory: () => void = () => {};
  onToggleSwipeDownStory: () => void = () => {};
  onToggleLandscapeStoryBtn: () => void = () => {};
  onOpenActionBarCustom: () => void = () => {};
  onStartTripleCharge: (holdMs: number) => void = () => {};
  onStopTripleCharge: () => void = () => {};
  onLike: () => void = () => {};
  onOpenCoinSheet: () => void = () => {};
  onStartCoinCharge: () => void = () => {};
  onStopCoinCharge: () => void = () => {};
  onOpenFavSheet: () => void = () => {};
  onLongPressFavSheet: () => void = () => {};
  onTriple: () => void = () => {};
  onAddWatchLater: () => void = () => {};
  onBatchBlockAiMids: (mids: number[]) => void = () => {};
  onOpenDafeiyuSettings: () => void = () => {};
  onSetVrProjection: (pm: number) => void = () => {};
  onToggleVrGyro: () => void = () => {};
  onRecenterVrView: () => void = () => {};
  onExportSubtitles: (fmt: 'srt' | 'vtt') => void = () => {};
  onSelectSubtitleTrack: (idx: number) => void = () => {};
  onSelectSecondarySubtitleTrack: (idx: number) => void = () => {};
  onTriggerAsr: (forceRefresh: boolean) => void = () => {};
  onOpenAsrSettings: () => void = () => {};
  onOpenSubtitleStyleSheet: () => void = () => {};
  onSetPlayerSubtitleBtnMode: (mode: string) => void = () => {};
  onSetPlayerSubtitleBtnTapMode: (mode: string) => void = () => {};
  onToggleCenterPlayBtn: () => void = () => {};
  onSetAutoRotateMode: (rm: string) => void = () => {};
  onToggleAutoRotateLargeScreenFs: () => void = () => {};
  onToggleAutoRotateReturnComments: () => void = () => {};
  onToggleFullscreenAutoRotate: () => void = () => {};
  onToggleHideProgressBar: () => void = () => {};
  onSetProgressBarMode: (pm: string) => void = () => {};
  onSetFullscreenClockMode: (cm: string) => void = () => {};
  onToggleFullscreenStatusItem: (item: 'time' | 'battery' | 'network') => void = () => {};
  onSetFullscreenStatusSide: (side: 'top_right' | 'top_left') => void = () => {};
  onSetLoopMode: (lm: string) => void = () => {};
  onToggleAutoPlayNext: (enabled: boolean) => void = () => {};
  onTogglePortraitFsNoAutoNextRelated: (enabled: boolean) => void = () => {};
  onTogglePauseAutoNextOnComments: (enabled: boolean) => void = () => {};
  onSelectSleepPreset: (sm: number) => void = () => {};
  onToggleSleepCustomEditor: () => void = () => {};
  onAdjustCustomSleepDraft: (delta: number) => void = () => {};
  onSleepCustomInputChange: (val: string) => void = () => {};
  onApplyCustomSleepTimer: () => void = () => {};
  onToggleNotInterestedAutoNext: (enabled: boolean) => void = () => {};
  onSubmitNotInterested: (reason: VideoNotInterestedReason) => void = () => {};
  onBackHome: () => void = () => {};
  onClearPlayStack: () => void = () => {};
  onToggleOfflinePanelView: () => void = () => {};
  onToggleOfflineExpandSetting: (enabled: boolean) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('danmakuRev') danmakuRev: number = 0;
  @StorageLink('playbackRev') playbackRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_ACTION_BAR_KEY) actionBarKey: string = '';
  @StorageLink(StorageKeys.PLAYER_TOAST_HINTS_ON) playerToastHintsOn: boolean = PLAYER_TOAST_HINTS_DEFAULT;
  @StorageLink(StorageKeys.SHOW_CONTROLS_ON_AUTO_PLAY) showControlsOnAutoPlay: boolean = PLAYER_SHOW_CONTROLS_ON_AUTO_PLAY_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_SHOW_COVER) playerShowCover: boolean = PLAYER_SHOW_COVER_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_HIDE_STATUS_BAR) playerHideStatusBar: boolean = PLAYER_HIDE_STATUS_BAR_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.PLAYER_PANEL_TOP_ROUNDED) playerPanelTopRounded: boolean = PLAYER_PANEL_TOP_ROUNDED_DEFAULT;
  @StorageLink(StorageKeys.OFFLINE_PLAY_EXPAND_LIST) offlinePlayExpandList: boolean = OFFLINE_PLAY_EXPAND_LIST_DEFAULT;
  @State private notInterestedOpen: boolean = false;

  private currentPlayerLayout(): PlayerControlLayoutConfig {
    const revGuard: number = this.playbackRev;
    return revGuard >= 0 ? PrefsStore.settings().playerLayout : PrefsStore.settings().playerLayout;
  }

  private currentDanmakuQuickStatus(): string {
    const revGuard: number = this.danmakuRev;
    const cfg: AppSettings = revGuard >= 0 ? PrefsStore.settings() : PrefsStore.settings();
    return formatDanmakuPositionSummary(
      cfg.danmakuOn,
      cfg.danmakuArea,
      cfg.danmakuAvoidTopControls,
      this.isLive,
      cfg.danmakuLiveArea
    );
  }

  private isDanmakuQuickActive(): boolean {
    const revGuard: number = this.danmakuRev;
    return revGuard >= 0 ? PrefsStore.settings().danmakuOn : PrefsStore.settings().danmakuOn;
  }

  private isFsScaleIndependent(): boolean {
    return this.isFullscreen && this.currentPlayerLayout().fsControlScalePct >= 0;
  }

  private activeControlScalePct(): number {
    return resolveEffectiveControlScalePct(this.currentPlayerLayout(), this.isFullscreen);
  }

  private setActiveControlScalePct(pct: number): void {
    const clamped: number = Math.max(CTRL_SCALE_PCT_MIN, Math.min(CTRL_SCALE_PCT_MAX, Math.round(pct)));
    this.mutatePlayerLayout((c: AppSettings) => {
      if (this.isFullscreen && c.playerLayout.fsControlScalePct >= 0) {
        c.playerLayout.fsControlScalePct = clamped;
      } else {
        c.playerLayout.controlScalePct = clamped;
      }
    });
  }

  private isMinimalPresetActive(): boolean {
    const revGuard: number = this.playbackRev;
    const cfg: AppSettings = revGuard >= 0 ? PrefsStore.settings() : PrefsStore.settings();
    return detectPlayerLayoutPreset(cfg.playerLayout, cfg.playerControlBarStyle) === 'minimal';
  }

  private mutatePlayerLayout(mutator: (c: AppSettings) => void): void {
    const next: AppSettings = PrefsStore.settings();
    next.playerLayout = clonePlayerControlLayout(next.playerLayout);
    mutator(next);
    PrefsStore.saveSettings(next);
  }

  private currentCenterSwipeFsMode(): string {
    const revGuard: number = this.playbackRev;
    return revGuard >= 0 ? PrefsStore.settings().centerSwipeFullscreen : PrefsStore.settings().centerSwipeFullscreen;
  }

  private currentStoryAutoModeActive(): boolean {
    const revGuard: number = this.playbackRev;
    const cfg: AppSettings = revGuard >= 0 ? PrefsStore.settings() : PrefsStore.settings();
    return isStoryAutoModeActive(cfg.storyAutoVertical, cfg.storyAutoAllVideos);
  }

  private applyCenterSwipeFsMode(mode: string): void {
    const next: AppSettings = PrefsStore.settings();
    next.centerSwipeFullscreen = mode;
    next.gesturePreset = 'custom';
    PrefsStore.saveSettings(next);
    Haptics.tick();
    Toast.playerInfo(formatCenterSwipeFsToast(mode));
  }

  private currentPinchFullscreenMode(): PinchFullscreenMode {
    const revGuard: number = this.playbackRev;
    return normalizePinchFullscreenMode(revGuard >= 0 ? PrefsStore.settings().pinchFullscreenMode : PrefsStore.settings().pinchFullscreenMode);
  }

  private applyPinchFullscreenMode(mode: PinchFullscreenMode): void {
    const next: AppSettings = PrefsStore.settings();
    next.pinchFullscreenMode = normalizePinchFullscreenMode(mode);
    PrefsStore.saveSettings(next);
    Haptics.tick();
    Toast.playerInfo(formatPinchFullscreenToast(next.pinchFullscreenMode));
  }

  private currentPinchZoomOn(): boolean {
    const revGuard: number = this.playbackRev;
    return revGuard >= 0 ? PrefsStore.settings().pinchZoomOn : PrefsStore.settings().pinchZoomOn;
  }

  private togglePinchZoomOn(): void {
    const next: AppSettings = PrefsStore.settings();
    const nextOn: boolean = !next.pinchZoomOn;
    next.pinchZoomOn = nextOn;
    next.gesturePreset = 'custom';
    PrefsStore.saveSettings(next);
    Haptics.toggle(nextOn);
    Toast.playerInfo(playerFormatPinchZoomToggleToast(nextOn));
  }

  private currentVolumeSlideSensitivity(): VolumeSlideSensitivity {
    const revGuard: number = this.playbackRev;
    const raw: string = revGuard >= 0
      ? PrefsStore.settings().volumeSlideSensitivity
      : PrefsStore.settings().volumeSlideSensitivity;
    return normalizeVolumeSlideSensitivity(raw);
  }

  private isRightSlideVolumeEnabled(): boolean {
    const revGuard: number = this.playbackRev;
    const cfg: AppSettings = revGuard >= 0 ? PrefsStore.settings() : PrefsStore.settings();
    return cfg.verticalGestureMode !== 'off' && cfg.rightSlideVolume;
  }

  private applyVolumeSlideSensitivity(mode: VolumeSlideSensitivity): void {
    const normalized: VolumeSlideSensitivity = normalizeVolumeSlideSensitivity(mode);
    const next: AppSettings = PrefsStore.settings();
    if (next.volumeSlideSensitivity !== normalized) {
      next.volumeSlideSensitivity = normalized;
      PrefsStore.saveSettings(next);
    }
    Haptics.tick();
    Toast.playerInfo(volumeSlideSensitivityToastText(normalized));
  }

  private currentLongPressHudCfg(): AppSettings {
    const revGuard: number = this.playbackRev;
    return revGuard >= 0 ? PrefsStore.settings() : PrefsStore.settings();
  }

  private mutateLongPressHud(mutator: (c: AppSettings) => void): void {
    const next: AppSettings = PrefsStore.settings();
    mutator(next);
    PrefsStore.saveSettings(next);
  }

  private toggleStoryAutoMode(): void {
    const cur: AppSettings = PrefsStore.settings();
    const nextOn: boolean = !isStoryAutoModeActive(cur.storyAutoVertical, cur.storyAutoAllVideos);
    const upd: StoryAutoModeToggleUpdate = resolveStoryAutoModeToggleUpdate(
      cur.storyAutoVertical,
      cur.storyAutoAllVideos,
      nextOn
    );
    cur.storyAutoVertical = upd.storyAutoVertical;
    cur.storyAutoAllVideos = upd.storyAutoAllVideos;
    PrefsStore.saveSettings(cur);
    Haptics.toggle(nextOn);
    Toast.ok(upd.toastText);
  }

  private onCurrentVideoKeyChange(): void {
    this.notInterestedOpen = false;
  }

  private hasEnabledActionBarItems(): boolean {
    const keyGuard: string = this.actionBarKey;
    return keyGuard.length >= 0 && normalizePlayerActionBarConfig(PrefsStore.settings().playerActionBar).items.length > 0;
  }

  private isScalePresetActive(preset: number): boolean {
    return Math.abs(this.videoScale - preset) <= (preset < 1.0 ? 0.03 : 0.05);
  }

  private scalePresetLabel(preset: number): string {
    if (Math.abs(preset - 0.5) < 0.005) {
      return '0.5x';
    }
    return formatVideoScale(preset);
  }

  private isCustomSleepActive(): boolean {
    return isCustomSleepMinutes(this.sleepModeMin, this.isLive);
  }

  private sdrColorCaps(): SdrColorCapabilities {
    return {
      aiHdrSupported: this.aiHdrSupported,
      vpeHardwareSupported: this.vpeHardwareSupported
    };
  }

  private sdrColorStatusHintColor(): string {
    const tone: SdrColorStatusTone = sdrFullColorToolboxHintTone(
      this.sdrFullColorMode,
      this.sdrFullColorEffective,
      this.isHdrActive
    );
    if (tone === 'active') {
      return Tokens.accent;
    }
    if (tone === 'warn') {
      return Tokens.warn;
    }
    return Tokens.dim;
  }

  private sdrColorStatusHintBold(): boolean {
    return sdrFullColorToolboxHintTone(
      this.sdrFullColorMode,
      this.sdrFullColorEffective,
      this.isHdrActive
    ) === 'warn';
  }

  private sdrColorExplainNote(): string {
    return sdrFullColorToolboxExplainNote(
      this.sdrFullColorMode,
      this.sdrFullColorEffective,
      this.isHdrActive,
      this.sdrColorCaps(),
      this.videoW,
      this.videoH,
      this.isLive,
      this.sdrFullColorSystemAiHdrEnabled
    );
  }

  build() {
    Column({ space: 16 }) {
      if (this.notInterestedOpen && this.showNotInterested) {
        VideoNotInterestedPanel({
          idPrefix: this.isLive ? 'live_ni' : 'player_ni',
          isLive: this.isLive,
          videoTitle: this.currentVideoTitle,
          ownerName: this.currentOwnerName,
          ownerMid: this.currentOwnerMid,
          zoneName: this.currentZoneName,
          alreadyMarked: this.notInterestedMarked,
          autoNextEnabled: this.notInterestedAutoNext,
          showBackHeader: true,
          isStoryMode: false,
          onBack: () => {
            this.notInterestedOpen = false;
          },
          onToggleAutoNext: (enabled: boolean) => {
            this.onToggleNotInterestedAutoNext(enabled);
          },
          onSelectReason: (reason: VideoNotInterestedReason) => {
            this.notInterestedOpen = false;
            this.onSubmitNotInterested(reason);
          }
        })
      } else {
      // 0.0 离线缓存播放视图快捷切换与默认开关（仅播放离线缓存时展示，零打扰在线视频与直播）
      if (!this.isLive && this.isPlayingOffline) {
        Column({ space: 0 }) {
          if (resolveOfflineMenuViewAction(
            this.isLive,
            this.isPlayingOffline,
            this.offlineListPanelActive,
            this.offlineCacheCount
          ) !== 'none') {
            Row({ space: 10 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(this.offlineListPanelActive
                  ? $r('sys.symbol.doc_text')
                  : $r('sys.symbol.list_bullet'))
                  .fontSize(16)
                  .fontColor([Tokens.accent])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(Tokens.accentSoft)
              .flexShrink(0)

              Column({ space: 2 }) {
                Text(this.offlineListPanelActive ? '进入视频详情页' : '展开全部离线视频')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.fg)
                  .maxLines(1)
                Text(this.offlineListPanelActive
                  ? '查看当前视频简介、评论区、相关推荐与互动'
                  : ('在播放器下方直接展开全部 ' + String(this.offlineCacheCount) + ' 个离线缓存自由切换'))
                  .fontSize(11)
                  .fontColor(Tokens.dim)
                  .maxLines(2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Row({ space: 2 }) {
                Text(this.offlineListPanelActive ? '详情页' : '离线列表')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.accentInk)
                  .maxLines(1)
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(11)
                  .fontColor([Tokens.accentInk])
              }
              .padding({ left: 10, right: 8, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .alignItems(VerticalAlign.Center)
              .flexShrink(0)
            }
            .id('player_more_offline_view_switch_btn')
            .accessibilityText(this.offlineListPanelActive ? '进入视频详情页' : '展开全部离线视频')
            .width('100%')
            .padding({ left: 12, right: 12, top: 11, bottom: 11 })
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
            .onClick(() => {
              this.onToggleOfflinePanelView();
            })

            Row()
              .width('100%')
              .height(0.5)
              .backgroundColor(Tokens.lineSoft)
          }

          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text('离线播放默认展开全部离线视频')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text('开启后播放离线缓存默认在下方展示全部离线列表，视频详情页从三点菜单进入')
                .fontSize(11)
                .fontColor(Tokens.dim)
                .lineHeight(15)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Toggle({ type: ToggleType.Switch, isOn: this.offlinePlayExpandList })
              .id('player_more_offline_expand_default_toggle')
              .selectedColor(Tokens.accent)
              .onChange((v: boolean) => {
                if (v === this.offlinePlayExpandList) {
                  return;
                }
                this.onToggleOfflineExpandSetting(v);
              })
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .alignItems(VerticalAlign.Center)
        }
        .id('player_more_offline_panel_card')
        .width('100%')
        .borderRadius(Tokens.rCard)
        .backgroundColor(Tokens.surface)
        .border({ width: 0.5, color: Tokens.accentTintBorder })
        .clip(true)
      }

      // 0. 画质清晰度、定时关闭与播放倍速快捷区（零滚动首屏直达分辨率、定时停止与倍速调节）
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.play_video'))
              .fontSize(15)
              .fontColor([this.isHdrActive ? '#D97706' : Tokens.accent])
              .flexShrink(0)
            Text('画质')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .flexShrink(0)
            Blank()
            Row({ space: 2 }) {
              Text(this.currentQualityLabel)
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.isHdrActive ? '#D97706' : Tokens.accent)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(11.5)
                .fontColor([Tokens.dim2])
                .flexShrink(0)
            }
            .padding({ left: 8, right: 6, top: 4.5, bottom: 4.5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
            .alignItems(VerticalAlign.Center)
            .constraintSize({ maxWidth: '58%' })
          }
          .layoutWeight(1)
          .padding({ left: 11, right: 8, top: 9, bottom: 9 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(Tokens.surface)
          .border({ width: 0.5, color: Tokens.lineSoft })
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            this.onOpenQualitySheet();
          })

          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.timer'))
              .fontSize(15)
              .fontColor([this.sleepModeMin !== 0 ? Tokens.accent : Tokens.fg])
              .flexShrink(0)
            Text('定时关闭')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .flexShrink(0)
            Blank()
            Row({ space: 2 }) {
              Text(this.sleepModeMin !== 0
                ? formatSleepBadgeText(this.sleepModeMin, this.sleepRemainSec, false)
                : '未开启')
                .fontSize(Tokens.fsCaption)
                .fontWeight(this.sleepModeMin !== 0 ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.sleepModeMin !== 0 ? Tokens.accentInk : Tokens.dim)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.sleepModeMin === 0) {
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(11.5)
                  .fontColor([Tokens.dim2])
                  .flexShrink(0)
              }
            }
            .padding({ left: 8, right: this.sleepModeMin !== 0 ? 8 : 6, top: 4.5, bottom: 4.5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.sleepModeMin !== 0 ? Tokens.accent : Tokens.surface2)
            .alignItems(VerticalAlign.Center)
            .constraintSize({ maxWidth: '54%' })
          }
          .id(this.isLive ? 'live_more_sleep_quick_card' : 'player_more_sleep_quick_card')
          .layoutWeight(1)
          .padding({ left: 11, right: 8, top: 9, bottom: 9 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(Tokens.surface)
          .border({ width: 0.5, color: this.sleepModeMin !== 0 ? Tokens.accentSoft : Tokens.lineSoft })
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            this.onOpenSleepTimer();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.message_fill'))
            .fontSize(15)
            .fontColor([this.isDanmakuQuickActive() ? Tokens.accent : Tokens.dim])
            .flexShrink(0)
          Text('弹幕设置')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .maxLines(1)
            .flexShrink(0)
          Text('区域 / 位置 / 样式 / 屏蔽')
            .fontSize(11)
            .fontColor(Tokens.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Row({ space: 2 }) {
            Text(this.currentDanmakuQuickStatus())
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.isDanmakuQuickActive() ? Tokens.accent : Tokens.dim)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(11.5)
              .fontColor([Tokens.dim2])
              .flexShrink(0)
          }
          .padding({ left: 8, right: 6, top: 4.5, bottom: 4.5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
        }
        .id(this.isLive ? 'live_more_dm_quick_card' : 'player_more_dm_quick_card')
        .accessibilityText('弹幕设置')
        .width('100%')
        .padding({ left: 11, right: 8, top: 9, bottom: 9 })
        .borderRadius(Tokens.rCard)
        .backgroundColor(Tokens.surface)
        .border({ width: 0.5, color: Tokens.lineSoft })
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
        .onClick(() => {
          this.onOpenDmSettings();
        })

        if (!this.isLive) {
          Column({ space: 7 }) {
            Row() {
              Text('播放倍速').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
              Blank()
              Text(this.playbackSpeed + 'x')
                .fontSize(11)
                .fontColor(Math.abs(this.playbackSpeed - 1.0) > 0.01 ? Tokens.accent : Tokens.dim)
            }.width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(SPEED_LIST, (sp: number) => {
                Text(sp + 'x')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(Math.abs(this.playbackSpeed - sp) < 0.01 ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(Math.abs(this.playbackSpeed - sp) < 0.01 ? Tokens.accentInk : Tokens.fg)
                  .padding({ left: 12, right: 12, top: 6.5, bottom: 6.5 })
                  .margin({ right: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Math.abs(this.playbackSpeed - sp) < 0.01 ? Tokens.accent : Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.onApplySpeed(sp);
                  })
              }, (sp: number) => 'msp_' + sp + '_' + (Math.abs(this.playbackSpeed - sp) < 0.01 ? '1' : '0'))
            }.width('100%')
          }.width('100%')
        } else {
          Column({ space: 7 }) {
            Row({ space: 6 }) {
              Text('直播音量增强').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
              Blank()
              Text(liveAudioBoostToolboxStatus(this.liveAudioBoostMode, this.liveLoudnessGainDb))
                .id('live_more_audio_boost_status')
                .fontSize(11)
                .fontColor(normalizeLiveAudioBoostMode(this.liveAudioBoostMode) !== LIVE_AUDIO_BOOST_OFF
                  ? Tokens.accent : Tokens.dim)
            }.width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(LIVE_AUDIO_BOOST_MODES, (m: LiveAudioBoostMode) => {
                Text(liveAudioBoostShortLabel(m))
                  .id('live_more_audio_boost_' + m)
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(normalizeLiveAudioBoostMode(this.liveAudioBoostMode) === m
                    ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(normalizeLiveAudioBoostMode(this.liveAudioBoostMode) === m
                    ? Tokens.accentInk : Tokens.fg)
                  .padding({ left: 12, right: 12, top: 6.5, bottom: 6.5 })
                  .margin({ right: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(normalizeLiveAudioBoostMode(this.liveAudioBoostMode) === m
                    ? Tokens.accent : Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.onSetLiveAudioBoostMode(m);
                  })
              }, (m: LiveAudioBoostMode) => 'lab_' + m + '_' +
                (normalizeLiveAudioBoostMode(this.liveAudioBoostMode) === m ? '1' : '0'))
            }.width('100%')
            Text(liveAudioBoostDesc(this.liveAudioBoostMode))
              .fontSize(11)
              .fontColor(Tokens.dim)
              .lineHeight(15)
          }.width('100%')
        }

        if (this.isRightSlideVolumeEnabled()) {
          Column({ space: 7 }) {
            Row({ space: 6 }) {
              Text('滑动调音灵敏度').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
              Blank()
              Text(volumeSlideSensitivityShortLabel(this.currentVolumeSlideSensitivity()))
                .id((this.isLive ? 'live_more_' : 'player_more_') + 'vol_slide_sens_status')
                .fontSize(11)
                .fontColor(this.currentVolumeSlideSensitivity() !== VOLUME_SLIDE_SENSITIVITY_STANDARD
                  ? Tokens.accent : Tokens.dim)
            }.width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(VOLUME_SLIDE_SENSITIVITY_MODES, (m: VolumeSlideSensitivity) => {
                Text(volumeSlideSensitivityShortLabel(m))
                  .id((this.isLive ? 'live_more_' : 'player_more_') + 'vol_slide_sens_' + m)
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(this.currentVolumeSlideSensitivity() === m ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.currentVolumeSlideSensitivity() === m ? Tokens.accentInk : Tokens.fg)
                  .padding({ left: 12, right: 12, top: 6.5, bottom: 6.5 })
                  .margin({ right: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.currentVolumeSlideSensitivity() === m ? Tokens.accent : Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.applyVolumeSlideSensitivity(m);
                  })
              }, (m: VolumeSlideSensitivity) => 'vss_' + m)
            }.width('100%')
            Text(volumeSlideSensitivityDesc(this.currentVolumeSlideSensitivity()))
              .fontSize(11)
              .fontColor(Tokens.dim)
              .lineHeight(15)
          }
          .id((this.isLive ? 'live_more_' : 'player_more_') + 'vol_slide_sens_row')
          .width('100%')
        }
      }.width('100%')

      // 0.5 快捷三连互动栏（复用用户自定义显示项、顺序与防误触间距，兼容竖屏小窗与全屏两种形态）
      if (!this.isLive) {
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            Text('三连互动')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
            Blank()
            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
                .fontSize(11.5)
                .fontColor([Tokens.accent])
              Text('自定义')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
            }
            .id('player_more_action_bar_custom_btn')
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tap();
              this.onOpenActionBarCustom();
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.hasEnabledActionBarItems()) {
            PlayerActionBarView({
              idPrefix: 'player_more_action',
              liked: this.liked,
              coined: this.coined,
              coinedCount: this.coinedCount,
              coinCharging: this.coinCharging,
              faved: this.faved,
              watchLater: this.watchLater,
              tripleCharging: this.tripleCharging,
              likeCount: this.likeCount,
              coinCount: this.coinCount,
              favoriteCount: this.favoriteCount,
              shareCount: this.shareCount,
              availableWidthVp: 332,
              isCompactSplit: false,
              embeddedInSheet: true,
              onStartTripleCharge: (holdMs: number) => {
                this.onStartTripleCharge(holdMs);
              },
              onStopTripleCharge: () => {
                this.onStopTripleCharge();
              },
              onLike: () => {
                this.onLike();
              },
              onOpenCoinSheet: () => {
                this.onOpenCoinSheet();
              },
              onStartCoinCharge: () => {
                this.onStartCoinCharge();
              },
              onStopCoinCharge: () => {
                this.onStopCoinCharge();
              },
              onOpenFavSheet: () => {
                this.onOpenFavSheet();
              },
              onLongPressFavSheet: () => {
                this.onLongPressFavSheet();
              },
              onTriple: () => {
                this.onTriple();
              },
              onOpenShareSheet: () => {
                this.onOpenShareSheet();
              },
              onAddWatchLater: () => {
                this.onAddWatchLater();
              }
            })
          } else {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.eye_slash'))
                .fontSize(14)
                .fontColor([Tokens.dim2])
              Text('已隐藏全部互动按钮，点右上角「自定义」可随时恢复')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(Tokens.rCard)
            .backgroundColor(Tokens.surface2)
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              Haptics.tap();
              this.onOpenActionBarCustom();
            })
          }
        }
        .width('100%')
      }

      // 1. 画面比例（6 档无拉伸适配）
      Column({ space: 8 }) {
        Row() {
          Text('画面比例').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
          Blank()
          Text(formatAspectToolboxStatusHint(
            this.videoW,
            this.videoH,
            this.aspectMode,
            this.isFullscreen,
            this.isWideSplit,
            this.nonFsFillAdaptive,
            this.audioOnlyMode,
            this.effectiveAspectMode !== '' ? this.effectiveAspectMode : undefined
          )).fontSize(11).fontColor(Tokens.dim)
        }.width('100%')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(ASPECT_MODES, (m: string) => {
            Text(aspectLabelOf(m))
              .id('player_more_aspect_' + m)
              .fontSize(Tokens.fsCaption)
              .fontWeight(resolveAspectToolboxSelectedMode(this.aspectMode, this.effectiveAspectMode !== '' ? this.effectiveAspectMode : undefined, this.isFullscreen) === m ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(resolveAspectToolboxSelectedMode(this.aspectMode, this.effectiveAspectMode !== '' ? this.effectiveAspectMode : undefined, this.isFullscreen) === m ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(resolveAspectToolboxSelectedMode(this.aspectMode, this.effectiveAspectMode !== '' ? this.effectiveAspectMode : undefined, this.isFullscreen) === m ? Tokens.accent : Tokens.surface2)
              .onClick(() => {
                this.onApplyAspectMode(m);
              })
          }, (m: string) => m + '_' + (resolveAspectToolboxSelectedMode(this.aspectMode, this.effectiveAspectMode !== '' ? this.effectiveAspectMode : undefined, this.isFullscreen) === m ? '1' : '0'))
        }.width('100%')
      }.width('100%')

      // 1.1 SDR 全彩增强快捷切换（仅在当前设备支持至少一项硬件管线，或存在跨设备同步的非关闭配置时显示）
      if (!this.audioOnlyMode && !this.vrModeActive) {
        if (shouldShowPlayerToolboxSdrColor(this.sdrFullColorMode, this.sdrColorCaps())) {
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Text('SDR 全彩增强')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .flexShrink(0)
              Text(sdrFullColorToolboxStatusHint(
                this.sdrFullColorMode,
                this.sdrFullColorEffective,
                this.isHdrActive,
                this.sdrColorCaps(),
                this.videoW,
                this.videoH
              ))
                .id('player_more_sdr_color_status')
                .fontSize(11)
                .fontWeight(this.sdrColorStatusHintBold() ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.sdrColorStatusHintColor())
                .textAlign(TextAlign.End)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(SDR_FULL_COLOR_MODES, (cm: string) => {
                Text(isSdrColorModeSelectable(cm, this.sdrColorCaps())
                  ? sdrFullColorShortLabel(cm)
                  : (sdrFullColorShortLabel(cm) + ' · 不支持'))
                  .id('player_more_sdr_color_' + cm)
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(normalizeSdrFullColorMode(this.sdrFullColorMode) === cm ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(normalizeSdrFullColorMode(this.sdrFullColorMode) === cm
                    ? (isSdrColorModeSelectable(cm, this.sdrColorCaps()) ? Tokens.accentInk : Tokens.fg)
                    : (isSdrColorModeSelectable(cm, this.sdrColorCaps()) ? Tokens.fg : Tokens.dim2))
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .margin({ right: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(normalizeSdrFullColorMode(this.sdrFullColorMode) === cm
                    ? (isSdrColorModeSelectable(cm, this.sdrColorCaps()) ? Tokens.accent : Tokens.surface2)
                    : Tokens.surface2)
                  .opacity(isSdrColorModeSelectable(cm, this.sdrColorCaps()) ? 1.0 : 0.56)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.onSetSdrFullColorMode(cm);
                  })
              }, (cm: string) => 'sdrfc_' + cm)
            }.width('100%')
            if (this.sdrColorExplainNote() !== '') {
              Text(this.sdrColorExplainNote())
                .id('player_more_sdr_color_note')
                .fontSize(11)
                .fontColor(Tokens.dim)
                .lineHeight(15.5)
                .width('100%')
            }
          }.width('100%')
        }

        // 1.2 画面缩放（支持 0.25x 缩小至 4.0x 放大一键切换，缩放后均支持单指拖动平移，并提供一键还原与防误触手势开关）
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            Text('画面缩放').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
            Blank()
            Text(playerFormatToolboxZoomSubtitle(this.isVideoZoomed, this.videoScale, this.currentPinchZoomOn()))
              .id(this.isLive ? 'live_more_zoom_status' : 'player_more_zoom_status')
              .fontSize(11)
              .fontColor(this.isVideoZoomed ? Tokens.accent : Tokens.dim)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: '52%' })
            if (this.isVideoZoomed) {
              Text('还原 1.0x')
                .id(this.isLive ? 'live_more_zoom_reset_btn' : 'player_more_zoom_reset_btn')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.accentInk)
                .padding({ left: 8, right: 8, top: 3.5, bottom: 3.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accent)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.onApplyVideoScalePreset(1.0);
                })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(VIDEO_SCALE_PRESETS, (sc: number) => {
              Text(this.scalePresetLabel(sc))
                .fontSize(Tokens.fsCaption)
                .fontWeight(this.isScalePresetActive(sc) ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.isScalePresetActive(sc) ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.isScalePresetActive(sc) ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.onApplyVideoScalePreset(sc);
                })
            }, (sc: number) => 'vsc_' + sc + '_' + (this.isScalePresetActive(sc) ? '1' : '0'))
          }.width('100%')
          Row({ space: 8 }) {
            Text('双指捏合缩放画面')
              .fontSize(11.5)
              .fontColor(Tokens.dim)
            Blank()
            Text(playerFormatPinchZoomToggleLabel(this.currentPinchZoomOn()))
              .id(this.isLive ? 'live_more_pinch_zoom_toggle' : 'player_more_pinch_zoom_toggle')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.currentPinchZoomOn() ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 11, right: 11, top: 5.5, bottom: 5.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.currentPinchZoomOn() ? Tokens.accent : Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.togglePinchZoomOn();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }.width('100%')
      }

      // 2. 快捷功能格（独立 @Component 确保点击切换高亮态实时刷新）
      Column() {
        Flex({ wrap: FlexWrap.Wrap }) {
          PlayerMoreToolTile({
            sym: $r('sys.symbol.TV_tv'),
            label: this.isCasting ? '投屏中' : '投屏电视',
            active: this.isCasting,
            onTap: () => {
              this.onOpenCast();
            }
          })
          PlayerMoreToolTile({
            sym: $r('sys.symbol.timer'),
            label: this.sleepModeMin !== 0 ? formatSleepBadgeText(this.sleepModeMin, this.sleepRemainSec, false) : '定时关闭',
            active: this.sleepModeMin !== 0,
            onTap: () => {
              this.onOpenSleepTimer();
            }
          })
          .id(this.isLive ? 'live_more_sleep_timer_tile' : 'player_more_sleep_timer_tile')
          PlayerMoreToolTile({
            sym: $r('sys.symbol.headphones'),
            label: this.audioOnlyMode ? '返回画面' : (this.isLive ? '听直播' : '听视频'),
            active: this.audioOnlyMode,
            onTap: () => {
              this.onToggleAudioOnly();
            }
          })
          .id(this.isLive ? 'live_more_audio_only_tile' : 'player_more_audio_only_tile')
          if (!this.isLive) {
            PlayerMoreToolTile({
              sym: $r('sys.symbol.music_fill'),
              label: '转听音乐',
              active: false,
              onTap: () => {
                this.onOpenMusicPlayer();
              }
            })
            .id('player_more_music_tile')
          }
          if (!this.isLive && this.canEnterStory) {
            PlayerMoreToolTile({
              sym: $r('sys.symbol.rectangle_portrait_on_rectangle_portrait'),
              label: '竖屏刷',
              active: false,
              onTap: () => {
                this.onOpenStory();
              }
            })
            .id('player_more_story_tile')
          }
          PlayerMoreToolTile({
            sym: $r('sys.symbol.arrow_clockwise'),
            label: this.vrModeActive ? '退出全景' : '360°全景',
            active: this.vrModeActive,
            onTap: () => {
              this.onToggleVrMode();
            }
          })
          PlayerMoreToolTile({
            sym: $r('sys.symbol.arrow_left_arrow_right'),
            label: '镜像翻转',
            active: this.videoMirrored,
            onTap: () => {
              this.onToggleMirror();
            }
          })
          if (!this.audioOnlyMode) {
            PlayerMoreToolTile({
              sym: $r('sys.symbol.camera'),
              label: '无弹幕截图',
              active: false,
              onTap: () => {
                this.onCaptureVideoFrame();
              }
            })
            .id(this.isLive ? 'live_more_screenshot_tile' : 'player_more_screenshot_tile')
          }
          PlayerMoreToolTile({
            sym: this.screenLocked ? $r('sys.symbol.lock_fill') : $r('sys.symbol.lock_open'),
            label: this.screenLocked ? '解除锁屏' : '锁定屏幕',
            active: this.screenLocked,
            onTap: () => {
              this.onToggleScreenLock();
            }
          })
          .id(this.isLive ? 'live_more_lock_tile' : 'player_more_lock_tile')
          PlayerMoreToolTile({
            sym: $r('sys.symbol.message_fill'),
            label: '弹幕设置',
            active: false,
            onTap: () => {
              this.onOpenDmSettings();
            }
          })
          .id(this.isLive ? 'live_more_dm_settings_tile' : 'player_more_dm_settings_tile')
          PlayerMoreToolTile({
            sym: $r('sys.symbol.slider_horizontal_2'),
            label: '大小与位置',
            active: this.activeControlScalePct() !== CTRL_SCALE_PCT_DEFAULT ||
              this.currentPlayerLayout().controlChromeStyle === 'minimal',
            onTap: () => {
              this.onOpenLayoutCustom();
            }
          })
          .id(this.isLive ? 'live_more_layout_tile' : 'player_more_layout_tile')
          if (!this.isLive && this.isFullscreen && this.canSwitchFsOrientation) {
            PlayerMoreToolTile({
              sym: $r('sys.symbol.rectangle_portrait_rotate'),
              label: this.isPortraitFullscreen ? '切横屏全屏' : '切竖屏全屏',
              active: this.isPortraitFullscreen,
              onTap: () => {
                this.onSwitchFullscreenOrientation();
              }
            })
            .id('player_more_fs_orient_tile')
          }
          if (this.isLive) {
            PlayerMoreToolTile({
              sym: $r('sys.symbol.person'),
              label: '主播主页',
              active: false,
              onTap: () => {
                this.onOpenLiveAnchorSpace();
              }
            })
          } else {
            PlayerMoreToolTile({
              sym: $r('sys.symbol.eye_slash'),
              label: this.progressBarMode === 'hidden'
                ? '已隐进度条'
                : (this.progressBarMode === 'controls_only' ? '已隐底条' : '隐藏进度条'),
              active: this.progressBarMode !== 'always',
              onTap: () => {
                this.onToggleHideProgressBar();
              }
            })
            PlayerMoreToolTile({
              sym: $r('sys.symbol.message'),
              label: '弹幕列表',
              active: false,
              onTap: () => {
                this.onOpenDanmakuList();
              }
            })
            PlayerMoreToolTile({
              sym: $r('sys.symbol.wand_and_stars'),
              label: 'AI 总结',
              active: this.aiSummaryActive,
              onTap: () => {
                this.onOpenAiSummary();
              }
            })
            PlayerMoreToolTile({
              sym: $r('sys.symbol.square_and_pencil'),
              label: '记笔记',
              active: false,
              onTap: () => {
                this.onOpenNoteSheet();
              }
            })
            PlayerMoreToolTile({
              sym: $r('sys.symbol.paperplane_fill'),
              label: this.sponsorTileLabel,
              active: this.sponsorTileActive,
              onTap: () => {
                this.onOpenSponsorSubmit();
              }
            })
            PlayerMoreToolTile({
              sym: $r('sys.symbol.funnel'),
              label: this.dafeiyuTileLabel,
              active: this.aiCommentFilterMode !== 'off',
              onTap: () => {
                this.onToggleDafeiyuToolbox();
              }
            })
          }
          PlayerMoreToolTile({
            sym: $r('sys.symbol.picture_on_square'),
            label: '应用内小窗',
            active: false,
            onTap: () => {
              this.onOpenInAppMiniWindow();
            }
          })
          .id(this.isLive ? 'live_more_inapp_pip_tile' : 'player_more_inapp_pip_tile')
          PlayerMoreToolTile({
            sym: $r('sys.symbol.picture_on_square'),
            label: '系统画中画',
            active: false,
            onTap: () => {
              this.onTriggerPiP();
            }
          })
          .id(this.isLive ? 'live_more_system_pip_tile' : 'player_more_system_pip_tile')
          PlayerMoreToolTile({
            sym: $r('sys.symbol.rectangle_on_rectangle'),
            label: this.autoSystemPipEnabled ? '自动画中画' : '退后台浮窗',
            active: this.autoSystemPipEnabled,
            onTap: () => {
              this.onToggleAutoSystemPip();
            }
          })
          .id(this.isLive ? 'live_more_auto_system_pip_tile' : 'player_more_auto_system_pip_tile')
          PlayerMoreToolTile({
            sym: $r('sys.symbol.arrowshape_turn_up_right'),
            label: '转发分享',
            active: false,
            onTap: () => {
              this.onOpenShareSheet();
            }
          })
          PlayerMoreToolTile({
            sym: $r('sys.symbol.link'),
            label: '复制链接',
            active: false,
            onTap: () => {
              this.onCopyLink();
            }
          })
          PlayerMoreToolTile({
            sym: $r('sys.symbol.picture_on_square'),
            label: '看高清封面',
            active: false,
            onTap: () => {
              this.onOpenCoverPreview();
            }
          })
          if (this.showNotInterested) {
            PlayerMoreToolTile({
              sym: $r('sys.symbol.hand_thumbsdown'),
              label: '不感兴趣',
              active: this.notInterestedMarked,
              onTap: () => {
                Haptics.tap();
                this.notInterestedOpen = true;
              }
            })
              .id(this.isLive ? 'live_more_not_interested_btn' : 'player_more_not_interested_btn')
          }
          if (this.showBackHomeTile) {
            PlayerMoreToolTile({
              sym: $r('sys.symbol.house'),
              label: '返回首页',
              active: false,
              onTap: () => {
                this.onBackHome();
              }
            })
              .id(this.isLive ? 'live_more_back_home_tile' : 'player_more_back_home_tile')
          }
          if (!this.isLive && this.playStackClearCount > 0) {
            PlayerMoreToolTile({
              sym: $r('sys.symbol.trash'),
              label: formatClearPlayStackTileLabel(this.playStackClearCount),
              active: true,
              onTap: () => {
                this.onClearPlayStack();
              }
            })
              .id('player_more_clear_stack_tile')
          }
        }.width('100%')
      }.width('100%')

      // 2.2 大肥鱼评论净化（由评论区顶部统一收纳至播放工具箱，节约评论区空间）
      if (!this.isLive) {
        Column({ space: 8 }) {
          Row() {
            Text('大肥鱼评论净化').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
            Blank()
            Text(this.aiCommentFilterMode === 'off'
              ? '已关闭'
              : (this.aiCommentFilterMode === 'hide'
                ? '直接隐藏'
                : (this.aiCommentFilterMode === 'tag' ? '仅标 AI 标签' : '折叠疑似')))
              .fontSize(11)
              .fontColor(this.aiCommentFilterMode === 'off' ? Tokens.dim : Tokens.accent)
          }.width('100%')
          DafeiyuCommentBanner({
            oid: this.commentOid,
            commentType: 1,
            inSheet: true,
            alwaysVisible: true,
            expandToggleTick: this.dafeiyuToolboxToggleTick,
            onBatchBlock: (mids: number[]) => {
              this.onBatchBlockAiMids(mids);
            },
            onOpenFullSettings: () => {
              this.onOpenDafeiyuSettings();
            }
          })
        }.width('100%')
      }

      // 2.5 360° 全景 / VR 投影与陀螺仪控制（全景模式下展示）
      if (this.vrModeActive) {
        Column({ space: 8 }) {
          Row() {
            Text('360° 全景视角').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
            Blank()
            Text('视场角 ' + Math.round(this.vrFovDeg) + '°').fontSize(11).fontColor(Tokens.dim)
          }.width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach([VR_PROJ_SPHERE, VR_PROJ_PLANET, VR_PROJ_DUAL_EYE], (pm: number) => {
              Text(vrProjectionLabel(pm))
                .fontSize(Tokens.fsCaption)
                .fontWeight(this.vrProjectionMode === pm ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.vrProjectionMode === pm ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.vrProjectionMode === pm ? Tokens.accent : Tokens.surface2)
                .onClick(() => {
                  this.onSetVrProjection(pm);
                })
            }, (pm: number) => 'vrp_' + pm + '_' + (this.vrProjectionMode === pm ? '1' : '0'))
            Text(this.vrGyroOn ? '陀螺仪：开' : '陀螺仪：关')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.vrGyroOn ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.vrGyroOn ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.vrGyroOn ? Tokens.accent : Tokens.surface2)
              .onClick(() => {
                this.onToggleVrGyro();
              })
            Text('视角回正')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface2)
              .onClick(() => {
                this.onRecenterVrView();
              })
          }.width('100%')
        }.width('100%')
      }

      // 3. CC / AI 外挂双语字幕切换、自备语音转写兜底、位置/样式自定义与 SRT / VTT 导出（点播视频始终展示，兼容 0 官方轨）
      if (!this.isLive) {
        Column({ space: 8 }) {
          Row({ space: 6 }) {
            Text('CC / AI 字幕').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
            Blank()
            if (this.hasSubtitleCues) {
              Text('SRT')
                .fontSize(11)
                .fontColor(Tokens.accent)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
                .onClick(() => {
                  this.onExportSubtitles('srt');
                })
              Text('VTT')
                .fontSize(11)
                .fontColor(Tokens.accent)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
                .onClick(() => {
                  this.onExportSubtitles('vtt');
                })
            }
            Text('位置与样式 (' + this.subtitleBottomOffsetFs + '%)')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .padding({ left: 9, right: 9, top: 3.5, bottom: 3.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.onOpenSubtitleStyleSheet();
              })
          }.width('100%')

          if (this.asrLoading) {
            Row({ space: 8 }) {
              LoadingProgress().width(14).height(14).color(Tokens.accent)
              Text(this.asrStatusHint !== '' ? this.asrStatusHint : '正在调用语音转写接口生成字幕...')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.accent)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 10, right: 10, top: 7, bottom: 7 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.accentSoft)
          }

          Flex({ wrap: FlexWrap.Wrap }) {
            if (this.subtitleTracks.length > 0) {
              Text('关闭字幕')
                .fontSize(Tokens.fsCaption)
                .fontColor((!this.subtitleOn || this.activeSubIdx < 0) ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor((!this.subtitleOn || this.activeSubIdx < 0) ? Tokens.accent : Tokens.surface2)
                .onClick(() => {
                  this.onSelectSubtitleTrack(-1);
                })
              ForEach(this.subtitleTracks, (tr: SubtitleTrackMeta, tIdx: number) => {
                Row({ space: 5 }) {
                  Text('主 · ' + subtitleTrackDisplayBaseLabel(tr))
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(this.subtitleOn && this.activeSubIdx === tIdx ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.subtitleOn && this.activeSubIdx === tIdx ? Tokens.accentInk : Tokens.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: 210 })
                  if (isAiGeneratedSubtitleTrack(tr)) {
                    SubtitleAiBadge({
                      onAccentBg: this.subtitleOn && this.activeSubIdx === tIdx,
                      compact: false,
                      badgeId: 'player_more_sub1_ai_badge_' + tIdx
                    })
                  }
                }
                .accessibilityText(subtitleTrackA11yLabel(tr, '主字幕 ', this.subtitleOn && this.activeSubIdx === tIdx))
                .padding({ left: 12, right: isAiGeneratedSubtitleTrack(tr) ? 9 : 12, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.subtitleOn && this.activeSubIdx === tIdx ? Tokens.accent : Tokens.surface2)
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  this.onSelectSubtitleTrack(tIdx);
                })
              }, (tr: SubtitleTrackMeta, tIdx: number) =>
                'sub1_' + tr.id + '_' + tr.lan + '_' + tr.lanDoc + '_' + (isAiGeneratedSubtitleTrack(tr) ? 'ai' : 'cc') + '_' +
                (this.subtitleOn && this.activeSubIdx === tIdx ? '1' : '0')
              )
            }

            if (!this.asrLoading) {
              if (this.asrConfigured) {
                Row({ space: 4 }) {
                  SymbolGlyph(this.hasAsrTrack ? $r('sys.symbol.arrow_clockwise') : $r('sys.symbol.wand_and_stars'))
                    .fontSize(12)
                    .fontColor([Tokens.accent])
                  Text(this.hasAsrTrack
                    ? '重新语音转写'
                    : (this.subtitleTracks.length > 0 ? '改用语音转写' : '语音转写字幕'))
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                }
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  this.onTriggerAsr(this.hasAsrTrack);
                })
              } else {
                Row({ space: 4 }) {
                  SymbolGlyph($r('sys.symbol.gearshape'))
                    .fontSize(12)
                    .fontColor([Tokens.dim])
                  Text('配置语音转写 API')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim)
                }
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  this.onOpenAsrSettings();
                })
              }
            }
          }.width('100%')

          if (this.subtitleTracks.length === 0 && !this.asrLoading) {
            Text(this.asrConfigured
              ? '当前视频暂无官方字幕，点击「语音转写字幕」可调用自备 API 转写并挂载到画面'
              : '当前视频暂无官方字幕，可在设置开启自备语音转写 API 生成兜底字幕')
              .fontSize(11)
              .fontColor(Tokens.dim2)
              .lineHeight(16)
              .width('100%')
          }

          if (this.subtitleTracks.length > 1 && this.subtitleOn && this.activeSubIdx >= 0) {
            Text('副字幕轨（双语同屏对照）').fontSize(11.5).fontColor(Tokens.dim).width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              Text('关闭副轨')
                .fontSize(11.5)
                .fontColor(this.secondarySubIdx < 0 ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.secondarySubIdx < 0 ? Tokens.accent : Tokens.surface2)
                .onClick(() => {
                  this.onSelectSecondarySubtitleTrack(-1);
                })
              ForEach(this.subtitleTracks, (tr: SubtitleTrackMeta, tIdx: number) => {
                if (tIdx !== this.activeSubIdx) {
                  Row({ space: 4 }) {
                    Text('副 · ' + subtitleTrackDisplayBaseLabel(tr))
                      .fontSize(11.5)
                      .fontWeight(this.secondarySubIdx === tIdx ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(this.secondarySubIdx === tIdx ? Tokens.accentInk : Tokens.fg)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .constraintSize({ maxWidth: 200 })
                    if (isAiGeneratedSubtitleTrack(tr)) {
                      SubtitleAiBadge({
                        onAccentBg: this.secondarySubIdx === tIdx,
                        compact: true,
                        badgeId: 'player_more_sub2_ai_badge_' + tIdx
                      })
                    }
                  }
                  .accessibilityText(subtitleTrackA11yLabel(tr, '副字幕 ', this.secondarySubIdx === tIdx))
                  .padding({ left: 10, right: isAiGeneratedSubtitleTrack(tr) ? 8 : 10, top: 6, bottom: 6 })
                  .margin({ right: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.secondarySubIdx === tIdx ? Tokens.accent : Tokens.surface2)
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    this.onSelectSecondarySubtitleTrack(tIdx);
                  })
                }
              }, (tr: SubtitleTrackMeta, tIdx: number) =>
                'sub2_' + tr.id + '_' + tr.lan + '_' + tr.lanDoc + '_' + (isAiGeneratedSubtitleTrack(tr) ? 'ai' : 'cc') + '_' +
                this.activeSubIdx + '_' + (this.secondarySubIdx === tIdx ? '1' : '0')
              )
            }.width('100%')
          }
        }.width('100%')
      }

      // 3.5 播放控件自定义（按键大小/无底框极简 + AI 字幕按钮显示范围 + 暂停中央图标开关）
      Column({ space: 8 }) {
        Row() {
          Text('播放控件显示').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
          Blank()
          Text('即时生效').fontSize(11).fontColor(Tokens.dim)
        }.width('100%')

        // 播放按键大小与极简无底框快调（点播半屏/全屏与直播全屏通用，支持滑块自由调节与仅全屏独立开关）
        Column({ space: 6 }) {
          Row() {
            Text(this.isFullscreen ? '全屏按键大小与外观' : '播放按键大小与外观')
              .fontSize(11.5)
              .fontColor(Tokens.dim)
            Blank()
            Text(this.activeControlScalePct() + '%' +
              (this.isFsScaleIndependent() ? ' · 仅全屏' : '') +
              (this.currentPlayerLayout().controlChromeStyle === 'minimal' ? ' · 无底框极简' : ' · 胶囊底框'))
              .fontSize(11)
              .fontColor((this.activeControlScalePct() !== CTRL_SCALE_PCT_DEFAULT ||
                this.isFsScaleIndependent() ||
                this.currentPlayerLayout().controlChromeStyle === 'minimal') ? Tokens.accent : Tokens.dim)
          }.width('100%')

          Row({ space: 8 }) {
            Text(CTRL_SCALE_PCT_MIN + '%')
              .fontSize(10.5)
              .fontColor(Tokens.dim2)
            Slider({
              value: this.activeControlScalePct(),
              min: CTRL_SCALE_PCT_MIN,
              max: CTRL_SCALE_PCT_MAX,
              step: 1
            })
              .id(this.isLive ? 'live_more_ctrl_scale_slider' : 'player_more_ctrl_scale_slider')
              .layoutWeight(1)
              .height(28)
              .selectedColor(Tokens.accent)
              .onChange((v: number) => {
                this.setActiveControlScalePct(v);
              })
            Text(CTRL_SCALE_PCT_MAX + '%')
              .fontSize(10.5)
              .fontColor(Tokens.dim2)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(CTRL_SCALE_QUICK_STEPS, (pct: number) => {
              Text(controlScaleQuickLabel(pct))
                .id((this.isLive ? 'live_more_ctrl_scale_' : 'player_more_ctrl_scale_') + pct)
                .fontSize(Tokens.fsCaption)
                .fontWeight(this.activeControlScalePct() === pct ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.activeControlScalePct() === pct ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 11, right: 11, top: 6, bottom: 6 })
                .margin({ right: 8, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.activeControlScalePct() === pct ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.setActiveControlScalePct(pct);
                  Toast.playerInfo((this.isFsScaleIndependent() ? '全屏按键大小已设为 ' : '播放按键大小已设为 ') + pct + '%');
                })
            }, (pct: number) => 'mctrlsc_' + pct)

            if (this.isFullscreen) {
              Text(this.isFsScaleIndependent() ? '仅全屏独立：开' : '仅全屏独立')
                .id(this.isLive ? 'live_more_ctrl_scale_scope_btn' : 'player_more_ctrl_scale_scope_btn')
                .fontSize(Tokens.fsCaption)
                .fontWeight(this.isFsScaleIndependent() ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.isFsScaleIndependent() ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 11, right: 11, top: 6, bottom: 6 })
                .margin({ right: 8, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.isFsScaleIndependent() ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  const nextIndep: boolean = !this.isFsScaleIndependent();
                  Haptics.toggle(nextIndep);
                  this.mutatePlayerLayout((c: AppSettings) => {
                    c.playerLayout.fsControlScalePct = nextIndep
                      ? c.playerLayout.controlScalePct
                      : FS_CTRL_SCALE_FOLLOW;
                  });
                  Toast.playerInfo(nextIndep ? '已开启全屏独立大小（不影响半屏）' : '已恢复全局同步按键大小');
                })

              Text('实时画内微调')
                .id(this.isLive ? 'live_more_ctrl_quick_btn' : 'player_more_ctrl_quick_btn')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
                .padding({ left: 11, right: 11, top: 6, bottom: 6 })
                .margin({ right: 8, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tap();
                  this.onOpenLayoutCustom();
                })
            }

            Text(this.currentPlayerLayout().controlChromeStyle === 'minimal' ? '无底框极简：开' : '无底框极简')
              .id(this.isLive ? 'live_more_ctrl_chrome_toggle' : 'player_more_ctrl_chrome_toggle')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.currentPlayerLayout().controlChromeStyle === 'minimal' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.currentPlayerLayout().controlChromeStyle === 'minimal' ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 11, right: 11, top: 6, bottom: 6 })
              .margin({ right: 8, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.currentPlayerLayout().controlChromeStyle === 'minimal' ? Tokens.accent : Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                const nextMinimal: boolean = this.currentPlayerLayout().controlChromeStyle !== 'minimal';
                Haptics.toggle(nextMinimal);
                this.mutatePlayerLayout((c: AppSettings) => {
                  c.playerLayout.controlChromeStyle = nextMinimal ? 'minimal' : 'pill';
                });
                Toast.playerInfo(nextMinimal ? '已切换无底框极简按键' : '已恢复胶囊底框按键');
              })

            if (!this.isLive) {
              Text(this.isMinimalPresetActive() ? '极简播放页：开' : '一键极简播放')
                .id('player_more_minimal_preset_btn')
                .fontSize(Tokens.fsCaption)
                .fontWeight(this.isMinimalPresetActive() ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.isMinimalPresetActive() ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 11, right: 11, top: 6, bottom: 6 })
                .margin({ right: 8, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.isMinimalPresetActive() ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  const turnOn: boolean = !this.isMinimalPresetActive();
                  Haptics.toggle(turnOn);
                  if (turnOn) {
                    const spec: PlayerLayoutPresetSpec = buildPlayerLayoutPreset('minimal');
                    this.mutatePlayerLayout((c: AppSettings) => {
                      c.playerControlBarStyle = spec.controlBarStyle;
                      c.playerLayout = clonePlayerControlLayout(spec.layout);
                    });
                    Toast.playerOk('已切换「极简播放」：80% 无底框轻量按键并精简顶底栏');
                  } else {
                    this.mutatePlayerLayout((c: AppSettings) => {
                      c.playerControlBarStyle = 'clean';
                      c.playerLayout = defaultPlayerControlLayout();
                    });
                    Toast.playerInfo('已恢复默认均衡播放布局');
                  }
                })
            }
          }.width('100%')
        }.width('100%')

        if (!this.isLive) {
          Column({ space: 6 }) {
            Text('AI 字幕控件按钮')
              .fontSize(11.5)
              .fontColor(Tokens.dim)
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(SUBTITLE_CTRL_BTN_MODES, (m: string) => {
                Text(subtitleCtrlBtnModeShortLabel(m))
                  .id('player_more_sub_btn_mode_' + m)
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(normalizeSubtitleBtnMode(this.playerSubtitleBtnMode) === m ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(normalizeSubtitleBtnMode(this.playerSubtitleBtnMode) === m ? Tokens.accentInk : Tokens.fg)
                  .padding({ left: 12, right: 12, top: 6.5, bottom: 6.5 })
                  .margin({ right: 8, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(normalizeSubtitleBtnMode(this.playerSubtitleBtnMode) === m ? Tokens.accent : Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.onSetPlayerSubtitleBtnMode(m);
                  })
              }, (m: string) => 'msbm_' + m)
            }.width('100%')

            Row({ space: 8 }) {
              Text('AI 字幕按钮点击方式')
                .fontSize(11.5)
                .fontColor(Tokens.dim)
              Blank()
              Row({ space: 6 }) {
                ForEach(SUBTITLE_CTRL_BTN_TAP_MODES, (tm: string) => {
                  Text(subtitleCtrlBtnTapModeShortLabel(tm))
                    .id('player_more_sub_btn_tap_' + tm)
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(normalizeSubtitleBtnTapMode(this.playerSubtitleBtnTapMode) === tm ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(normalizeSubtitleBtnTapMode(this.playerSubtitleBtnTapMode) === tm ? Tokens.accentInk : Tokens.fg)
                    .padding({ left: 10, right: 10, top: 5.5, bottom: 5.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(normalizeSubtitleBtnTapMode(this.playerSubtitleBtnTapMode) === tm ? Tokens.accent : Tokens.surface2)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      this.onSetPlayerSubtitleBtnTapMode(tm);
                    })
                }, (tm: string) => 'msbt_' + tm)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }.width('100%')
        }

        Row({ space: 8 }) {
          Text('信息区与卡片样式')
            .fontSize(12)
            .fontColor(Tokens.dim)
          Blank()
          Row({ space: 6 }) {
            ForEach(PLAYER_INFO_BOX_STYLE_OPTIONS, (opt: PlayerInfoBoxStyleOption) => {
              Text(opt.shortLabel)
                .id((this.isLive ? 'live_more_info_box_style_' : 'player_more_info_box_style_') + opt.id)
                .fontSize(Tokens.fsCaption)
                .fontWeight(normalizePlayerInfoBoxStyle(this.playerInfoBoxStyle) === opt.id ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(normalizePlayerInfoBoxStyle(this.playerInfoBoxStyle) === opt.id ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 10, right: 10, top: 5.5, bottom: 5.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(normalizePlayerInfoBoxStyle(this.playerInfoBoxStyle) === opt.id ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  const nextStyle: PlayerInfoBoxStyle = normalizePlayerInfoBoxStyle(opt.id);
                  if (normalizePlayerInfoBoxStyle(this.playerInfoBoxStyle) === nextStyle) {
                    return;
                  }
                  Haptics.tick();
                  const s: AppSettings = PrefsStore.settings();
                  s.playerInfoBoxStyle = nextStyle;
                  PrefsStore.saveSettings(s);
                  Toast.playerOk(playerInfoBoxStyleToastText(nextStyle));
                })
            }, (opt: PlayerInfoBoxStyleOption) => 'mibs_' + opt.id)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (!this.isLive) {
          Row({ space: 8 }) {
            Text('信息面板顶部圆角')
              .fontSize(12)
              .fontColor(Tokens.dim)
            Blank()
            Text(formatPlayerPanelTopRoundedStatusLabel(this.playerPanelTopRounded))
              .id('player_more_panel_top_rounded_toggle')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.playerPanelTopRounded ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.playerPanelTopRounded ? Tokens.accent : Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                const nextOn: boolean = !this.playerPanelTopRounded;
                Haptics.toggle(nextOn);
                const nextCfg: AppSettings = PrefsStore.settings();
                nextCfg.playerPanelTopRounded = nextOn;
                PrefsStore.saveSettings(nextCfg);
                Toast.playerOk(formatPlayerPanelTopRoundedToast(nextOn));
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }

        Row({ space: 8 }) {
          Text('暂停时中央暂停图标')
            .fontSize(12)
            .fontColor(Tokens.dim)
          Blank()
          Text(this.centerPlayBtn ? '显示（默认）' : '已隐藏')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.centerPlayBtn ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.centerPlayBtn ? Tokens.accent : Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.onToggleCenterPlayBtn();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 8 }) {
          Text('播放时保持屏幕常亮')
            .fontSize(12)
            .fontColor(Tokens.dim)
          Blank()
          Text(this.keepScreenOn ? '已开启（默认）' : '已关闭')
            .id(this.isLive ? 'live_more_keep_screen_on_toggle' : 'player_more_keep_screen_on_toggle')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.keepScreenOn ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.keepScreenOn ? Tokens.accent : Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.onToggleKeepScreenOn();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 8 }) {
          Text('播放时提示信息')
            .fontSize(12)
            .fontColor(Tokens.dim)
          Blank()
          Text(formatPlayerToastHintsStatusLabel(this.playerToastHintsOn))
            .id(this.isLive ? 'live_more_toast_hints_toggle' : 'player_more_toast_hints_toggle')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.playerToastHintsOn ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.playerToastHintsOn ? Tokens.accent : Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              const nextOn: boolean = !this.playerToastHintsOn;
              Haptics.toggle(nextOn);
              PrefsStore.setPlayerToastHintsOn(nextOn);
              if (nextOn) {
                Toast.ok('已开启播放时提示信息');
              } else {
                Toast.dismiss();
              }
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 8 }) {
          Text('起播自动弹出控件')
            .fontSize(12)
            .fontColor(Tokens.dim)
          Blank()
          Text(formatShowControlsOnAutoPlayStatusLabel(this.showControlsOnAutoPlay))
            .id(this.isLive ? 'live_more_show_controls_on_autoplay_toggle' : 'player_more_show_controls_on_autoplay_toggle')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.showControlsOnAutoPlay ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.showControlsOnAutoPlay ? Tokens.accent : Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              const nextOn: boolean = !this.showControlsOnAutoPlay;
              Haptics.toggle(nextOn);
              PrefsStore.setShowControlsOnAutoPlay(nextOn);
              Toast.ok(nextOn ? '已开启自动播放时弹出播放控件' : '已关闭起播自动弹出控件，自动与手动起播均保持纯净画面');
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 8 }) {
          Text('播放页封面')
            .fontSize(12)
            .fontColor(Tokens.dim)
          Blank()
          Text(formatPlayerShowCoverStatusLabel(this.playerShowCover))
            .id(this.isLive ? 'live_more_show_cover_toggle' : 'player_more_show_cover_toggle')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.playerShowCover ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.playerShowCover ? Tokens.accent : Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              const nextOn: boolean = !this.playerShowCover;
              Haptics.toggle(nextOn);
              PrefsStore.setPlayerShowCover(nextOn);
              Toast.ok(formatPlayerShowCoverToast(nextOn, true));
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 8 }) {
          Text('隐藏顶部状态栏')
            .fontSize(12)
            .fontColor(Tokens.dim)
          Blank()
          Text(formatPlayerHideStatusBarStatusLabel(this.playerHideStatusBar))
            .id(this.isLive ? 'live_more_hide_status_bar_toggle' : 'player_more_hide_status_bar_toggle')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.playerHideStatusBar ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.playerHideStatusBar ? Tokens.accent : Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              const nextOn: boolean = !this.playerHideStatusBar;
              Haptics.toggle(nextOn);
              const nextCfg: AppSettings = PrefsStore.settings();
              nextCfg.playerHideStatusBar = nextOn;
              PrefsStore.saveSettings(nextCfg);
              Toast.ok(formatPlayerHideStatusBarToast(nextOn, true));
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (!this.isLive) {
          Row({ space: 8 }) {
            Text('半屏下拉进入竖屏')
              .fontSize(12)
              .fontColor(Tokens.dim)
            Blank()
            Text(this.playerSwipeDownStory ? '已开启（默认）' : '已关闭')
              .id('player_more_swipe_down_story_toggle')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.playerSwipeDownStory ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.playerSwipeDownStory ? Tokens.accent : Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.onToggleSwipeDownStory();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row({ space: 8 }) {
            Text('横屏视频「竖屏刷」按钮')
              .fontSize(12)
              .fontColor(Tokens.dim)
            Blank()
            Text(this.playerLandscapeStoryBtn ? '已开启（默认）' : '已隐藏')
              .id('player_more_landscape_story_btn_toggle')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.playerLandscapeStoryBtn ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.playerLandscapeStoryBtn ? Tokens.accent : Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.onToggleLandscapeStoryBtn();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row({ space: 8 }) {
            Text('竖屏横屏视频全屏按钮')
              .fontSize(12)
              .fontColor(Tokens.dim)
            Blank()
            Text(this.verticalLandscapeFsBtn ? '已开启（默认）' : '已隐藏')
              .id('player_more_vertical_fs_btn_toggle')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.verticalLandscapeFsBtn ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.verticalLandscapeFsBtn ? Tokens.accent : Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.onToggleVerticalLandscapeFsBtn();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row({ space: 8 }) {
            Text('横竖屏全屏切换按钮')
              .fontSize(12)
              .fontColor(Tokens.dim)
            Blank()
            Text(this.playerFsOrientSwitchBtn ? '已开启' : '关闭（默认）')
              .id('player_more_fs_orient_btn_toggle')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.playerFsOrientSwitchBtn ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.playerFsOrientSwitchBtn ? Tokens.accent : Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.onTogglePlayerFsOrientSwitchBtn();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row({ space: 8 }) {
            Text('竖屏自动进竖屏模式')
              .fontSize(12)
              .fontColor(Tokens.dim)
            Blank()
            Text(this.currentStoryAutoModeActive() ? '已开启' : '已关闭')
              .id('player_more_story_auto_vertical_toggle')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.currentStoryAutoModeActive() ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.currentStoryAutoModeActive() ? Tokens.accent : Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.toggleStoryAutoMode();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }.width('100%')

      // 3.9 中区上滑 / 下拉进退全屏快捷切换（支持一键开启下拉全屏）
      if (!this.isLive) {
        Column({ space: 8 }) {
          Row() {
            Text('下拉 / 上滑进退全屏').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
            Blank()
            Text(formatCenterSwipeFsShortLabel(this.currentCenterSwipeFsMode()))
              .fontSize(11)
              .fontColor(Tokens.dim)
          }.width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(CENTER_SWIPE_FS_MODES, (mode: string) => {
              Text(formatCenterSwipeFsPillLabel(mode))
                .id('player_more_center_swipe_fs_' + mode)
                .fontSize(Tokens.fsCaption)
                .fontWeight(this.currentCenterSwipeFsMode() === mode ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.currentCenterSwipeFsMode() === mode ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.currentCenterSwipeFsMode() === mode ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.applyCenterSwipeFsMode(mode);
                })
            }, (mode: string) => 'csfs_' + mode)
          }.width('100%')
        }
        .id('player_more_center_swipe_fs_row')
        .width('100%')
      }

      if (!this.isLive && this.currentLongPressHudCfg().longPressBoostOn) {
        Column({ space: 8 }) {
          Row() {
            Text('长按倍速浮层').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
            Blank()
            Text(formatLongPressHudSummary(
              this.currentLongPressHudCfg().longPressHudScalePct,
              this.currentLongPressHudCfg().longPressHudShowSpeeds,
              this.currentLongPressHudCfg().longPressHudShowHint,
              this.currentLongPressHudCfg().longPressHudAutoHideMode,
              this.currentLongPressHudCfg().longPressHudAutoHideMs
            ))
              .fontSize(11)
              .fontColor(Tokens.dim)
          }.width('100%')

          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(LONG_PRESS_HUD_SCALE_QUICK_STEPS, (pct: number) => {
              Text(longPressHudScaleQuickLabel(pct))
                .id('player_more_lp_hud_scale_' + pct)
                .fontSize(Tokens.fsCaption)
                .fontWeight(normalizeLongPressHudScalePct(this.currentLongPressHudCfg().longPressHudScalePct) === pct ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(normalizeLongPressHudScalePct(this.currentLongPressHudCfg().longPressHudScalePct) === pct ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 11, right: 11, top: 6.5, bottom: 6.5 })
                .margin({ right: 8, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(normalizeLongPressHudScalePct(this.currentLongPressHudCfg().longPressHudScalePct) === pct ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.mutateLongPressHud((c: AppSettings) => {
                    c.longPressHudScalePct = pct;
                  });
                })
            }, (pct: number) => 'mlphs_' + pct)

            Text(this.currentLongPressHudCfg().longPressHudShowSpeeds ? '档位栏：显' : '档位栏：隐')
              .id('player_more_lp_hud_speeds')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.currentLongPressHudCfg().longPressHudShowSpeeds ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.currentLongPressHudCfg().longPressHudShowSpeeds ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 11, right: 11, top: 6.5, bottom: 6.5 })
              .margin({ right: 8, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.currentLongPressHudCfg().longPressHudShowSpeeds ? Tokens.accent : Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tick();
                this.mutateLongPressHud((c: AppSettings) => {
                  c.longPressHudShowSpeeds = !c.longPressHudShowSpeeds;
                });
              })

            Text(this.currentLongPressHudCfg().longPressHudShowHint ? '操作提示：显' : '操作提示：隐')
              .id('player_more_lp_hud_hint')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.currentLongPressHudCfg().longPressHudShowHint ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.currentLongPressHudCfg().longPressHudShowHint ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 11, right: 11, top: 6.5, bottom: 6.5 })
              .margin({ right: 8, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.currentLongPressHudCfg().longPressHudShowHint ? Tokens.accent : Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tick();
                this.mutateLongPressHud((c: AppSettings) => {
                  c.longPressHudShowHint = !c.longPressHudShowHint;
                });
              })

            ForEach(LONG_PRESS_HUD_AUTO_HIDE_MODES, (mode: LongPressHudAutoHideMode) => {
              Text(mode === LONG_PRESS_HUD_AUTO_HIDE_OFF
                ? '浮层常驻'
                : longPressHudAutoHideModeShortLabel(mode))
                .id('player_more_lp_hud_hide_' + mode)
                .fontSize(Tokens.fsCaption)
                .fontWeight(normalizeLongPressHudAutoHideMode(this.currentLongPressHudCfg().longPressHudAutoHideMode) === mode ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(normalizeLongPressHudAutoHideMode(this.currentLongPressHudCfg().longPressHudAutoHideMode) === mode ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 11, right: 11, top: 6.5, bottom: 6.5 })
                .margin({ right: 8, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(normalizeLongPressHudAutoHideMode(this.currentLongPressHudCfg().longPressHudAutoHideMode) === mode ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.mutateLongPressHud((c: AppSettings) => {
                    c.longPressHudAutoHideMode = mode;
                  });
                })
            }, (mode: LongPressHudAutoHideMode) => 'mlphh_' + mode)
          }.width('100%')
        }
        .id('player_more_long_press_hud_row')
        .width('100%')
      }

      // 3.95 双指放大进退全屏快捷切换（平板 / 大屏默认开启，支持全设备与关闭切换）
      Column({ space: 8 }) {
        Row() {
          Text('双指放大进退全屏').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
          Blank()
          Text(formatPinchFullscreenShortLabel(this.currentPinchFullscreenMode()))
            .fontSize(11)
            .fontColor(Tokens.dim)
        }.width('100%')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(PINCH_FULLSCREEN_MODES, (mode: PinchFullscreenMode) => {
            Text(formatPinchFullscreenPillLabel(mode))
              .id((this.isLive ? 'live_more_pinch_fs_' : 'player_more_pinch_fs_') + mode)
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.currentPinchFullscreenMode() === mode ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.currentPinchFullscreenMode() === mode ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.currentPinchFullscreenMode() === mode ? Tokens.accent : Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.applyPinchFullscreenMode(mode);
              })
          }, (mode: PinchFullscreenMode) => 'pmpf_' + mode)
        }.width('100%')
      }
      .id(this.isLive ? 'live_more_pinch_fs_row' : 'player_more_pinch_fs_row')
      .width('100%')

      // 4. 横屏视频/直播旋转自动全屏
      Column({ space: 8 }) {
        Row() {
          Text('横屏旋转自动全屏').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
          Blank()
          Text(this.isLive ? '仅横屏直播生效' : '仅横屏视频生效').fontSize(11).fontColor(Tokens.dim)
        }.width('100%')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(AUTO_ROTATE_MODES, (rm: string) => {
            Text(autoRotateModeLabel(rm))
              .id((this.isLive ? 'live_more_auto_rotate_' : 'player_more_auto_rotate_') + rm)
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.autoRotateMode === rm ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.autoRotateMode === rm ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.autoRotateMode === rm ? Tokens.accent : Tokens.surface2)
              .onClick(() => {
                this.onSetAutoRotateMode(rm);
              })
          }, (rm: string) => 'rot_' + rm + '_' + (this.autoRotateMode === rm ? '1' : '0'))
          if (this.autoRotateMode !== 'off') {
            Text(this.autoRotateLargeScreenFs ? '大屏旋转自动全屏：开' : '大屏旋转自动全屏：关')
              .id(this.isLive ? 'live_more_auto_rotate_large_fs' : 'player_more_auto_rotate_large_fs')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.autoRotateLargeScreenFs ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.autoRotateLargeScreenFs ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.autoRotateLargeScreenFs ? Tokens.accent : Tokens.surface2)
              .onClick(() => {
                this.onToggleAutoRotateLargeScreenFs();
              })
            if (!this.isLive) {
              Text(this.autoRotateReturnComments ? '退全屏回评论区：开' : '退全屏回评论区：关')
                .id('player_more_auto_rotate_return_comments')
                .fontSize(Tokens.fsCaption)
                .fontWeight(this.autoRotateReturnComments ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.autoRotateReturnComments ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.autoRotateReturnComments ? Tokens.accent : Tokens.surface2)
                .onClick(() => {
                  this.onToggleAutoRotateReturnComments();
                })
            }
          }
        }.width('100%')
      }.width('100%')

      if (!this.isLive) {
        Row({ space: 12 }) {
          Column({ space: 4 }) {
            Text('全屏内旋转').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
            Text('手机全屏时忽略系统旋转锁定，转竖也不退出')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          Text(this.fullscreenAutoRotate ? '已开启' : '已关闭')
            .id('player_more_fullscreen_auto_rotate')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.fullscreenAutoRotate ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.fullscreenAutoRotate ? Tokens.accent : Tokens.surface2)
            .onClick(() => { this.onToggleFullscreenAutoRotate(); })
        }.width('100%')
      }

      // 4.5 播放进度条显示（常显底条 / 仅控条显示 / 完全隐藏）
      if (!this.isLive) {
        Column({ space: 8 }) {
          Row() {
            Text('播放进度条').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
            Blank()
            Text(this.progressBarMode === 'hidden'
              ? '隐藏底条与控制栏进度条'
              : (this.progressBarMode === 'controls_only' ? '隐藏底部常驻细进度线' : '隐藏控条时保留底边细线'))
              .fontSize(11)
              .fontColor(this.progressBarMode !== 'always' ? Tokens.accent : Tokens.dim)
          }.width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(PROGRESS_BAR_MODES, (pm: string) => {
              Text(progressBarModeLabel(pm))
                .fontSize(Tokens.fsCaption)
                .fontWeight(this.progressBarMode === pm ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.progressBarMode === pm ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.progressBarMode === pm ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.onSetProgressBarMode(pm);
                })
            }, (pm: string) => 'pbm_' + pm + '_' + (this.progressBarMode === pm ? '1' : '0'))
          }.width('100%')
        }.width('100%')
      }

      // 4.6 全屏状态信息（关闭 / 仅控条显示 / 全屏常驻 + 时间/电量/网络自由组合）
      Column({ space: 8 }) {
        Row() {
          Text('全屏状态信息').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
          Blank()
          Text(this.fullscreenClockMode === 'always'
            ? ('常驻 · ' + fullscreenStatusItemsSummary(
              this.fullscreenClockShowTime,
              this.fullscreenClockShowBattery,
              this.fullscreenClockShowNetwork
            ))
            : (this.fullscreenClockMode === 'controls_only'
              ? ('仅控条 · ' + fullscreenStatusItemsSummary(
                this.fullscreenClockShowTime,
                this.fullscreenClockShowBattery,
                this.fullscreenClockShowNetwork
              ))
              : '默认关闭，保持原界面'))
            .fontSize(11)
            .fontColor(this.fullscreenClockMode !== 'off' ? Tokens.accent : Tokens.dim)
        }.width('100%')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(FULLSCREEN_CLOCK_MODES, (cm: string) => {
            Text(fullscreenClockModeLabel(cm))
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.fullscreenClockMode === cm ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.fullscreenClockMode === cm ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.fullscreenClockMode === cm ? Tokens.accent : Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.onSetFullscreenClockMode(cm);
              })
          }, (cm: string) => 'fcm_' + cm + '_' + (this.fullscreenClockMode === cm ? '1' : '0'))
        }.width('100%')

        if (this.fullscreenClockMode !== 'off') {
          Column({ space: 6 }) {
            Row() {
              Text('显示内容（可自由组合）')
                .fontSize(11.5)
                .fontColor(Tokens.dim)
              Blank()
              Text('至少保留一项')
                .fontSize(10.5)
                .fontColor(Tokens.dim2)
            }.width('100%')

            Flex({ wrap: FlexWrap.Wrap }) {
              Row({ space: 5 }) {
                SymbolGlyph($r('sys.symbol.clock'))
                  .fontSize(13)
                  .fontColor([this.fullscreenClockShowTime ? Tokens.accentInk : Tokens.dim])
                Text('系统时间')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(this.fullscreenClockShowTime ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.fullscreenClockShowTime ? Tokens.accentInk : Tokens.fg)
              }
              .padding({ left: 11, right: 11, top: 6.5, bottom: 6.5 })
              .margin({ right: 8, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.fullscreenClockShowTime ? Tokens.accent : Tokens.surface2)
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.onToggleFullscreenStatusItem('time');
              })

              Row({ space: 5 }) {
                SymbolGlyph($r('sys.symbol.battery_80percent'))
                  .fontSize(14)
                  .fontColor([this.fullscreenClockShowBattery ? Tokens.accentInk : Tokens.dim])
                Text('电池电量')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(this.fullscreenClockShowBattery ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.fullscreenClockShowBattery ? Tokens.accentInk : Tokens.fg)
              }
              .padding({ left: 11, right: 11, top: 6.5, bottom: 6.5 })
              .margin({ right: 8, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.fullscreenClockShowBattery ? Tokens.accent : Tokens.surface2)
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.onToggleFullscreenStatusItem('battery');
              })

              Row({ space: 5 }) {
                SymbolGlyph($r('sys.symbol.wifi'))
                  .fontSize(13)
                  .fontColor([this.fullscreenClockShowNetwork ? Tokens.accentInk : Tokens.dim])
                Text('网络状态')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(this.fullscreenClockShowNetwork ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.fullscreenClockShowNetwork ? Tokens.accentInk : Tokens.fg)
              }
              .padding({ left: 11, right: 11, top: 6.5, bottom: 6.5 })
              .margin({ right: 8, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.fullscreenClockShowNetwork ? Tokens.accent : Tokens.surface2)
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.onToggleFullscreenStatusItem('network');
              })
            }.width('100%')

            Row() {
              Text('显示位置')
                .fontSize(11.5)
                .fontColor(Tokens.dim)
              Blank()
              Text(this.fullscreenStatusSide === 'top_left'
                ? '左上角'
                : (this.fullscreenStatusSide === 'custom' ? '自定义位置' : '右上角（默认）'))
                .fontSize(10.5)
                .fontColor(this.fullscreenStatusSide === 'top_left' ? Tokens.accent : Tokens.dim2)
            }.width('100%').margin({ top: 4 })

            Flex({ wrap: FlexWrap.Wrap }) {
              Text('右上角（默认）')
                .id('more_fs_status_side_top_right')
                .fontSize(Tokens.fsCaption)
                .fontWeight(this.fullscreenStatusSide === 'top_right' ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.fullscreenStatusSide === 'top_right' ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 11, right: 11, top: 6.5, bottom: 6.5 })
                .margin({ right: 8, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.fullscreenStatusSide === 'top_right' ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.onSetFullscreenStatusSide('top_right');
                })

              Text('左上角')
                .id('more_fs_status_side_top_left')
                .fontSize(Tokens.fsCaption)
                .fontWeight(this.fullscreenStatusSide === 'top_left' ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.fullscreenStatusSide === 'top_left' ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 11, right: 11, top: 6.5, bottom: 6.5 })
                .margin({ right: 8, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.fullscreenStatusSide === 'top_left' ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.onSetFullscreenStatusSide('top_left');
                })
            }.width('100%')
          }.width('100%')
        }
      }.width('100%')

      // 5. 播放循环模式
      Column({ space: 8 }) {
        Text('播完行为 / 循环模式').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg).width('100%')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(LOOP_MODES, (lm: string) => {
            Text(loopModeLabel(lm))
              .id('more_loop_mode_' + lm)
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.playLoopMode === lm ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.playLoopMode === lm ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.playLoopMode === lm ? Tokens.accent : Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.onSetLoopMode(lm);
              })
          }, (lm: string) => lm + '_' + (this.playLoopMode === lm ? '1' : '0'))
        }.width('100%')

        Text(playLoopModeHintText(this.playLoopMode))
          .id('more_loop_mode_hint')
          .fontSize(11)
          .fontColor(Tokens.dim2)
          .lineHeight(15)
          .width('100%')

        Flex({ wrap: FlexWrap.Wrap }) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.forward_end_fill'))
              .fontSize(12)
              .fontColor([this.autoPlayNext ? Tokens.accentInk : Tokens.dim])
            Text(this.autoPlayNext ? '自动连播推荐：开' : '自动连播推荐：关')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.autoPlayNext ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.autoPlayNext ? Tokens.accentInk : Tokens.fg)
          }
          .id('more_auto_play_next_toggle')
          .padding({ left: 11, right: 11, top: 6.5, bottom: 6.5 })
          .margin({ right: 8, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.autoPlayNext ? Tokens.accent : Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.onToggleAutoPlayNext(!this.autoPlayNext);
          })

          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.rectangle_portrait_on_rectangle_portrait'))
              .fontSize(12)
              .fontColor([this.portraitFsNoAutoNextRelated ? Tokens.accentInk : Tokens.dim])
            Text(this.portraitFsNoAutoNextRelated ? '竖屏全屏不播推荐：开' : '竖屏全屏不播推荐：关')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.portraitFsNoAutoNextRelated ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.portraitFsNoAutoNextRelated ? Tokens.accentInk : Tokens.fg)
          }
          .id('more_portrait_fs_no_auto_next_toggle')
          .padding({ left: 11, right: 11, top: 6.5, bottom: 6.5 })
          .margin({ right: 8, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.portraitFsNoAutoNextRelated ? Tokens.accent : Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.onTogglePortraitFsNoAutoNextRelated(!this.portraitFsNoAutoNextRelated);
          })

          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.message_fill'))
              .fontSize(12)
              .fontColor([this.pauseAutoNextOnComments ? Tokens.accentInk : Tokens.dim])
            Text(this.pauseAutoNextOnComments ? '看评论暂缓连播：开' : '看评论暂缓连播：关')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.pauseAutoNextOnComments ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.pauseAutoNextOnComments ? Tokens.accentInk : Tokens.fg)
          }
          .id('more_pause_auto_next_comments_toggle')
          .padding({ left: 11, right: 11, top: 6.5, bottom: 6.5 })
          .margin({ right: 8, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pauseAutoNextOnComments ? Tokens.accent : Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.onTogglePauseAutoNextOnComments(!this.pauseAutoNextOnComments);
          })
        }.width('100%')
      }.width('100%')

      // 6. 定时关闭
      Column({ space: 8 }) {
        Row({ space: 8 }) {
          Text('定时关闭').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
          Blank()
          if (this.sleepRemainSec > 0) {
            Text('剩余 ' + Format.duration(this.sleepRemainSec)).fontSize(11).fontColor(Tokens.accent)
            Text('+' + String(SLEEP_TIMER_EXTEND_MINUTES) + '分')
              .id(this.isLive ? 'live_more_sleep_extend_btn' : 'player_more_sleep_extend_btn')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                SleepTimerManager.shared().extendByMinutes(SLEEP_TIMER_EXTEND_MINUTES, false);
              })
          }
        }.width('100%').alignItems(VerticalAlign.Center)
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(resolveSleepPresets(this.isLive), (sm: number) => {
            Text(sleepPresetLabel(sm, false))
              .id((this.isLive ? 'live_more_sleep_' : 'player_more_sleep_') + String(sm))
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.sleepModeMin === sm ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.sleepModeMin === sm ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.sleepModeMin === sm ? Tokens.accent : Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.onSelectSleepPreset(sm);
              })
          }, (sm: number) => 'slp_m_' + String(sm))
          Text(this.isCustomSleepActive() ? ('自定义 · ' + this.sleepModeMin + ' 分钟') : '自定义')
            .id(this.isLive ? 'live_more_sleep_custom_btn' : 'player_more_sleep_custom_btn')
            .fontSize(Tokens.fsCaption)
            .fontWeight((this.sleepCustomEditorOpen || this.isCustomSleepActive()) ? FontWeight.Medium : FontWeight.Normal)
            .fontColor((this.sleepCustomEditorOpen || this.isCustomSleepActive()) ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .margin({ right: 8, bottom: 8 })
            .borderRadius(Tokens.rPill)
            .backgroundColor((this.sleepCustomEditorOpen || this.isCustomSleepActive()) ? Tokens.accent : Tokens.surface2)
            .onClick(() => {
              this.onToggleSleepCustomEditor();
            })
        }.width('100%')

        if (this.sleepCustomEditorOpen) {
          Row({ space: 8 }) {
            Text('-15')
              .id(this.isLive ? 'live_more_sleep_custom_minus' : 'player_more_sleep_custom_minus')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .onClick(() => {
                this.onAdjustCustomSleepDraft(-15);
              })
            TextInput({ text: this.sleepCustomInput, placeholder: '1~1440 分钟' })
              .id(this.isLive ? 'live_more_sleep_custom_input' : 'player_more_sleep_custom_input')
              .type(InputType.Number)
              .maxLength(4)
              .enterKeyType(EnterKeyType.Done)
              .layoutWeight(1)
              .height(36)
              .fontSize(Tokens.fsBody)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .backgroundColor(Tokens.surface2)
              .borderRadius(Tokens.rMd)
              .padding({ left: 12, right: 12 })
              .onChange((v: string) => {
                this.onSleepCustomInputChange(v.replace(/[^\d]/g, ''));
              })
              .onSubmit(() => {
                this.onApplyCustomSleepTimer();
              })
            Text('+15')
              .id(this.isLive ? 'live_more_sleep_custom_plus' : 'player_more_sleep_custom_plus')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .onClick(() => {
                this.onAdjustCustomSleepDraft(15);
              })
            Text('确定')
              .id(this.isLive ? 'live_more_sleep_custom_apply' : 'player_more_sleep_custom_apply')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .onClick(() => {
                this.onApplyCustomSleepTimer();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }.width('100%')
      }
    }
    .width('100%')
    .height('auto')
    .padding({ left: 18, right: 18, top: 6, bottom: Math.max(24, this.bottomInset + 14) })
  }
}
