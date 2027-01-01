import { avSession } from '@kit.AVSessionKit';
import { Adaptive, isCompactHeight } from '../../common/Adaptive';
import {
  shouldAllowAutoRotateOnExitToNonPlayer,
  shouldHoldPortraitForPlayerRotationPolicy
} from '../../common/AppOrientationPolicy';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { InAppPipHandoff, InAppPipManager } from '../../common/InAppPip';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import {
  GLASS_REGION_SHEET,
  GLASS_SHEET_ON_DEFAULT,
  GLASS_STRENGTH_DEFAULT,
  Mat,
  PLAYER_GLASS_TIER_DEFAULT,
  PlayerGlassTier
} from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { DeviceGravityOrient, parseCutoutSnapshot, SafeArea } from '../../common/SafeArea';
import { SleepTimerSheetHost, SleepTimerTopPill } from '../../common/SleepTimerSheet';
import { SmartGrip } from '../../common/SmartGrip';
import { playerAudioBarExtraVp } from '../../common/SafeAreaReservePolicy';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  AccountProfile,
  FansMedalItem,
  InAppPipPayload,
  LiveDanmakuMsg,
  LiveEmoteItem,
  LiveEmotePackage,
  LivePlayInfo,
  LiveQualityOption,
  LiveReplyTarget,
  LiveSuperChatMsg,
  PlayerRouteParam,
  SavedAccountEntry,
  UpSpaceRouteParam,
  VideoCardItem,
  WebRouteParam
} from '../../common/Types';
import {
  buildLiveFeedbackCard,
  VideoNotInterestedReason
} from '../../common/VideoNotInterestedPolicy';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { resolveNavPageChoreography } from '../../common/PageTransitionPolicy';
import { applyVideoNotInterested, setNotInterestedAutoNextPref } from '../home/VideoCardLayoutHelper';
import {
  playerDetectEnteredFromLandscape,
  playerResolveLandscapeFsBackAction,
  playerShouldEnterLandscapeFsOnAppear,
  playerShouldPreserveLandscapeOnPageExit
} from '../player/PlayerLandscapeDeskRules';
import { shouldDeferPlayerPopSideEffects } from '../player/PlayerHeroTransitionPolicy';
import {
  INTRO_TITLE_LONG_PRESS_DURATION_MS,
  resolveIntroTitleCopyText,
  resolveIntroTitleCopyToast,
  shouldEnableIntroTitleCopy
} from '../player/PlayerIntroDescCopyRules';
import { BiliAuthApi } from '../../core/api/BiliAuthApi';
import { BiliEmoteApi } from '../../core/api/BiliEmoteApi';
import { BiliLiveApi } from '../../core/api/BiliLiveApi';
import {
  BiliUpSpaceApi,
  BiliUserApi,
  LiveRoomBrief,
  OwnerCardStats,
  RelationActionResult,
  UpCollectionItem,
  UpCollectionsPage
} from '../../core/api/BiliUserApi';
import { CastManager, CastMediaRequest, CastStateSnapshot } from '../../core/cast/CastManager';
import {
  liveAudioBoostFixedGainDb,
  liveAudioBoostToastText,
  normalizeLiveAudioBoostMode
} from '../../core/player/LiveAudioLoudnessRules';
import { shouldDeferLiveSecondaryWork } from '../../core/player/LiveStreamStrategyRules';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { CastDevice } from '../../core/cast/DlnaCastClient';
import { DanmakuHitBridge, DanmakuOverlay } from '../../core/danmaku/DanmakuOverlay';
import {
  resolveLiveDanmakuBottomAvoid,
  resolveLiveDanmakuTopControlsAvoid
} from '../../core/danmaku/DanmakuTopAvoidRules';
import {
  DanmakuPrefsSnapshot,
  danmakuEffectiveArea,
  danmakuPrefsEqual,
  danmakuPrefsFromSettings,
  danmakuWithBlockedHash,
  danmakuWithBlockedWord,
  danmakuWritePrefsToSettings
} from '../../core/danmaku/DanmakuPrefsModel';
import { DanmakuQuickPanel, danmakuColorHexOf } from '../../core/danmaku/DanmakuSettingsPanel';
import { shouldReviveLiveWsOnForeground } from '../../core/danmaku/DanmakuResilienceRules';
import { LiveEmoteApi } from '../../core/live/LiveEmoteApi';
import { LiveEmoteUsageStore } from '../../core/live/LiveEmoteUsageStore';
import {
  collectLiveMentionCandidates,
  extractInlineEmoteUrlMap,
  hasConfirmedLiveDanmakuByIdStr,
  isLiveEmoteLocked,
  isLiveSelfEchoMatch,
  LiveRecentSentMark,
  LiveSendDanmakuOutcome,
  mergeLiveDanmakusWithSelfDedup,
  PreparedLiveSendPayload,
  prepareLiveSendWithMention,
  resolveLiveDanmakuRowKey,
  resolveLiveEmoteLockHint,
  sanitizeLiveReplayDmid,
  stripTrailingLiveMentionQuery
} from '../../core/live/LiveEmoteProtocol';
import { LiveGiftSentNotice } from '../../core/live/LiveGiftProtocol';
import { LiveWsClient } from '../../core/live/LiveWsClient';
import { LiveFsGiftButton, LiveGiftSheetView } from './LiveGiftSheet';
import { LiveBgListenController } from './LiveBgListenController';
import { liveResolveBgPlayPolicy } from './LiveBgListenRules';
import {
  AV_BG_PLAY_POLICY_DEFAULT,
  playerShouldDeferAudioInterruptOnEntry
} from '../player/PlayerAudioModeRules';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AvPlayerController, computeVideoRenderBox, PlayerCallbacks, resolveEffectiveVideoAspectMode, VideoRenderBox } from '../../core/player/AvPlayerController';
import {
  isLiveHiddenAppBackground,
  SystemPipForegroundAction
} from '../../core/player/SystemPipLifecycleRules';
import { LiveSystemPipController } from './LiveSystemPipController';
import { SleepTimerManager } from '../../core/player/SleepTimerManager';
import { adjustSleepDraftMinutes, isCustomSleepMinutes, parseSleepCustomMinutes } from '../../core/player/SleepTimerRules';
import { ColorSurfaceView } from '../../core/player/ColorSurfaceView';
import {
  applyOpaqueVideoSurfaceConfig,
  ColorStageSyncOutcome,
  createDefaultColorPlan,
  EffectiveColorPlan,
  formatSdrColorApplyToast,
  formatSdrColorFallbackToast,
  getCachedSystemAiHdrEnabled,
  getSdrColorCapabilities,
  isAiHdrHardwareSupported,
  isSdrColorModeSelectable,
  isVpeSdr2HdrHardwareSupported,
  normalizeSdrFullColorMode,
  probeSystemAiHdrEnabled,
  refreshSystemAiHdrOnForeground,
  SDR_FULL_COLOR_OFF,
  SdrColorCapabilities,
  sdrColorModeUnavailableReason,
  shouldBypassVideoStageBlurForHdr,
  subscribeColorCapabilityChange,
  VideoColorStageHost
} from '../../core/player/VideoColorController';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { PlayerCastSheetView } from '../player/PlayerCastSheet';
import { PlayerDanmakuComposeSheetView } from '../player/PlayerDanmakuSheets';
import {
  FsStatusItemFlags,
  fsStatusItemCount,
  PlayerFsClockFloatingBadge,
  PlayerFsStatusModel,
  fsStatusResolveFlags,
  fsStatusShouldRunTimer
} from '../player/PlayerFsStatus';
import {
  formatAspectModeAppliedToast,
  resolveFullscreenFillEffectiveAspectMode,
  resolveNonFullscreenEffectiveAspectMode
} from '../player/PlayerAspectFillRules';
import {
  computePlayerPanelMetrics,
  FsClockCornerEdges,
  geoBasePortraitStageHeight,
  geoDanmakuTopSafePad,
  geoEffectiveStageH,
  geoEffectiveStageW,
  geoIsLandscapeFullscreen,
  geoIsPortraitFullscreen,
  geoIsPortraitVideo,
  geoIsWideSplitLayout,
  geoLiveFsClockFloatingEdges,
  geoPlayerStageTopSpacerHeight,
  geoPortraitStageHeight,
  geoResolveSplitDragStep,
  geoSplitStageWidth,
  geoZoomResetPillTopY,
  normalizeWideSplitRatio,
  PlayerPanelMetrics,
  playerPanelMetricsEqual,
  PlayerViewport,
  SplitDragStepResult
} from '../player/PlayerLayoutGeometry';
import {
  aspectLabelOf,
  autoRotateModeLabel,
  formatVideoScale,
  fullscreenStatusItemsSummary,
  normalizeFullscreenClockMode,
  resolveAutoRotateMode
} from '../player/PlayerModels';
import { playerResolveEffectivePortraitFs } from '../player/PlayerFsOrientSwitchRules';
import { shouldHidePlayerStatusBarScope } from '../player/PlayerStatusBarPolicy';
import {
  AUTO_ROTATE_FOLD_SUPPRESS_MS,
  AUTO_ROTATE_MANUAL_SUPPRESS_MS,
  PlayerAutoRotateModePatch,
  PlayerForegroundPipReconcileAction,
  PlayerGravityAutoFsDecision,
  PlayerModalCloseAutoFsDecision,
  PlayerPendingExitTimeoutAction,
  PlayerPendingManualOrient,
  PlayerPendingOrientDeferMode,
  PlayerWindowAutoFsDecision,
  playerCanAutoRotateFullscreen,
  playerShouldEnterLargeScreenDirectFullscreen,
  playerResolveManualFsGravitySuppressTarget,
  playerShouldEnterAutoFullscreenOnAppear,
  playerShouldWatchGravityRotation,
  resolveAutoRotateModePatch,
  resolvePlayerAutoFullscreenAfterModalClose,
  resolvePlayerForegroundPipReconcile,
  resolvePlayerGravityAutoFullscreen,
  resolvePlayerPendingExitTimeoutAction,
  resolvePlayerPendingOrientDeferMode,
  resolvePlayerWindowAutoFullscreen
} from '../player/PlayerAutoRotateRules';
import {
  playerResolveDefaultAspectMode,
  playerResolveLiveStageCoverFit,
  playerScalePresetLabel
} from '../player/PlayerPureHelpers';
import {
  ManualPlayDispatchAction,
  ManualStartControlsOutcome,
  PlayerSessionAutoPlayPrediction,
  predictPlayerSessionAutoPlay,
  resolveControlsOutcomeOnManualStart,
  resolveControlsVisibleOnSessionStart,
  resolveManualPlayDispatchAction,
  shouldAwaitManualStartOnResolvedLoad,
  shouldAwaitManualStartOnSessionStart,
  shouldRevealControlsOnSessionBlocked,
  shouldShowLiveManualStartCenterPlayOrb,
  shouldSingleTapStageStartPlayback
} from '../player/PlayerControlsVisibilityPolicy';
import {
  shouldRenderLiveStageCover
} from '../player/PlayerCoverDisplayPolicy';
import {
  applyFsStatusQuickSide,
  LiveControlMetrics,
  PlayerControlLayoutConfig,
  resolveFsBottomPad,
  resolveFsBottomSidePad,
  resolveFsClockFloatEdgePad,
  resolveFsStatusQuickSide,
  resolveFsTopSidePad,
  resolveLiveControlMetrics,
  resolveLiveFsTopPad
} from '../player/PlayerControlLayout';
import { PlayerSplitResizeHandle } from '../player/PlayerSplitDivider';
import { liveShouldKeepScreenOn, playerShouldShowSplitResizeHandle } from '../player/PlayerWatchRules';
import { LivePanelDataStore } from '../player/PlayerPanelDataStore';
import {
  LivePipSessionSnapshot,
  NavPushGuardHooks,
  NavPushTransitionGuard,
  PlayerPipSessionStore,
  shouldRefreshLivePipMeta
} from '../player/PlayerPipSessionStore';
import { PlayerLivePanelView, PlayerLiveSuperChatBanner } from '../player/PlayerLiveView';
import { resolvePlayerPanelUsesSurfaceBg } from '../player/PlayerInfoBoxStylePolicy';
import { PlayerFansMedalSheetView, PlayerQualitySheetView } from '../player/PlayerMediaSheets';
import { PlayerMoreOptionsSheetView } from '../player/PlayerMoreOptionsSheet';
import { PlayerLayoutQuickOverlay } from '../player/PlayerLayoutQuickOverlay';
import {
  normalizePlayerTopBarTitle,
  resolveLiveTopTitlePads,
  resolvePlayerTopBarHorizontalPads
} from '../player/PlayerTopBarLayoutRules';
import { VideoFrameCaptureHelper } from '../../core/player/VideoFrameCaptureHelper';
import { PlayerSessionScope } from '../player/PlayerSessionScope';
import {
  BRIGHTNESS_HAPTIC_MAX,
  BRIGHTNESS_HAPTIC_MIN,
  BrightnessHapticTracker,
  ClampedVerticalDragStep,
  playerCanPinchZoom,
  playerClampVideoPan,
  playerClassifyPanIntent,
  playerComputeClampedVerticalStep,
  playerComputePinchZoomStep,
  playerComputeZoomHudMetrics,
  playerFinishPinchZoom,
  playerFormatZoomHudCopy,
  playerIsInEdgeDeadzone,
  playerIsVideoZoomed,
  playerResolveVideoScalePreset,
  playerShouldCancelPinchForTouchCount,
  playerShouldShowZoomResetPill,
  VIDEO_ZOOM_HUD_IDLE_WATCHDOG_MS,
  VIDEO_ZOOM_HUD_SETTLE_HIDE_MS,
  VIDEO_ZOOM_PINCH_IDLE_WATCHDOG_MS,
  VIDEO_ZOOM_POST_PINCH_GUARD_MS,
  VideoPanPoint,
  VideoPinchFinishResult,
  VideoPinchStepResult,
  VideoScalePresetResult,
  ZoomHudCopy,
  ZoomHudMetrics
} from '../player/PlayerGestureEngine';
import { PlayerSystemVolumeController } from '../player/PlayerSystemVolumeController';
import {
  PinchFullscreenGateInput,
  PinchFullscreenHudIcon,
  PinchFullscreenSessionState,
  PinchSessionBranch,
  PinchSessionFinishOutcome,
  PinchSessionStepOutcome,
  beginPinchSession,
  canAcceptPinchGesture,
  createPinchFullscreenSessionState,
  finishPinchSession,
  isPinchFullscreenActiveBranch,
  resetPinchFullscreenSession,
  stepPinchSession
} from '../player/PlayerPinchFullscreenRules';
import { PlayerVolumePanelHost, PlayerVolumePanelModel } from '../player/PlayerVolumePanelHost';
import {
  playerShouldLivePanWaitPending,
  VolPanelWarmPolicyInput
} from '../player/PlayerVolumeRules';
import {
  buildLiveSelfGiftChatMsg,
  buildLiveSelfStickerDanmakuBundle,
  buildLiveSelfTextDanmakuBundle,
  buildLiveUserSpaceRoute,
  buildLiveWatchHistoryCard,
  buildLiveWsOverlayDanmakuItem,
  computeLiveAnchorSubtitle,
  isLiveDanmakuBlocked,
  LiveSelfSenderIdentity,
  LiveSelfStickerDanmakuBundle,
  LiveSelfTextDanmakuBundle,
  mergeLiveSuperChat,
  normalizeLiveReplyTargetInput,
  pruneExpiredLiveSuperChats,
  resolveLiveMediaViewportHeight,
  resolveLiveQualityBadge,
  resolveLiveQualityOptions,
  resolveLiveSelfSenderIdentity,
  resolveLiveUserProfileUnavailableHint,
  resolveLiveWideSplitMediaTopInset
} from './LivePlayerHelpers';

/**
 * 独立直播间播放页（从 PlayerPage.ets 彻底解耦）：
 * - 独立承载直播流起播/断流自愈/画质切换、WebSocket 弹幕/SC/人气、粉丝牌、弹幕设置与主播主页跳转；
 * - 复用 AvPlayerController、DanmakuOverlay、PlayerLivePanelView、PlayerLiveSuperChatBanner、
 *   PlayerQualitySheetView、PlayerFansMedalSheetView、PlayerMoreOptionsSheetView、PlayerCastSheetView 与 PlayerSessionScope；
 * - 零点播状态残留（无进度条/倍速/分P/评论区/AI总结/空降助手状态），避免与点播页互相牵连回归。
 */
@Component
export struct LivePlayerPage {
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('player');
  @Prop param: PlayerRouteParam = {
    bvid: '',
    aid: 0,
    cid: 0,
    title: '',
    cover: '',
    ownerName: '',
    ownerMid: 0,
    ownerFace: '',
    duration: 0,
    isLive: true,
    roomId: 0
  };
  @Consume('stack') stack: NavPathStack;

  @StorageLink('topInset') @Watch('onSystemInsetsChange') topInset: number = 40;
  @StorageProp(StorageKeys.AUDIO_ACTIVE) audioActive: boolean = false;
  @StorageProp(StorageKeys.AUDIO_VIDEO_RETURN_MODE) audioVideoReturnMode: boolean = false;
  @StorageProp(StorageKeys.AUDIO_MINI_RIGHT_MODE) audioMiniRightMode: boolean = false;
  @StorageLink('bottomInset') @Watch('onSystemInsetsChange') bottomInset: number = 20;
  @StorageLink(StorageKeys.CUTOUT_BOUNDS_VP) @Watch('onCutoutBoundsChange') cutoutBoundsVp: string = SafeArea.getCutoutBoundsVp();
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_SHEET_ON) glassSheetOn: boolean = GLASS_SHEET_ON_DEFAULT;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  @StorageLink('playerControlsImmersive') playerControlsImmersive: boolean = PrefsStore.settings().playerControlsImmersive;
  @StorageLink('playerWideSplitRatio') @Watch('onWideSplitRatioChange') playerWideSplitRatio: number = PrefsStore.settings().playerWideSplitRatio;
  @StorageLink(StorageKeys.PLAYER_SPLIT_DRAG_RESIZE_ON) @Watch('onSplitDragResizeSettingChange') playerSplitDragResizeOn: boolean = PrefsStore.settings().playerSplitDragResizeOn;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.PLAYER_WIN_WIDTH_VP) winWidthVp: number = Adaptive.currentWidthVp();
  @StorageLink(StorageKeys.PLAYER_WIN_HEIGHT_VP) winHeightVp: number = Adaptive.currentHeightVp();
  @StorageLink('playerWinMetricsRev') @Watch('onWinSizeChange') winMetricsRev: number = 0;
  @StorageLink('foldChangeRev') @Watch('onFoldChange') foldChangeRev: number = 0;
  @StorageLink('windowRotating') @Watch('onWindowRotatingChange') windowRotating: boolean = false;
  @StorageLink('danmakuRev') @Watch('onDanmakuSettingsRev') danmakuRev: number = 0;
  @StorageLink('playbackRev') @Watch('onPlaybackSettingsRev') playbackRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_NON_FS_FILL_ADAPTIVE) @Watch('onNonFsFillAdaptiveChange') playerNonFsFillAdaptive: boolean = PrefsStore.settings().playerNonFsFillAdaptive;
  @StorageLink(StorageKeys.PLAYER_HIDE_STATUS_BAR) @Watch('onHideStatusBarSettingChange') playerHideStatusBar: boolean = PrefsStore.settings().playerHideStatusBar;
  @StorageLink(StorageKeys.PLAYER_SHOW_COVER) playerShowCover: boolean = PrefsStore.settings().playerShowCover;
  @StorageLink(StorageKeys.PLAYER_LANDSCAPE_FS_FILL_KEEP_FIT) @Watch('onLandscapeFsFillKeepFitChange') playerLandscapeFsFillKeepFit: boolean = PrefsStore.settings().playerLandscapeFsFillKeepFit;
  @StorageLink('smartGripOn') smartGripOn: boolean = false;
  @StorageLink('smartGripSide') smartGripSide: string = 'right';
  @StorageLink('dislikedVideosTick') dislikedVideosTick: number = 0;
  @StorageLink('appForegroundResumeTick') @Watch('onAppForegroundResume') appForegroundResumeTick: number = 0;
  @StorageLink(StorageKeys.APP_IN_BACKGROUND) @Watch('onAppBgStateChange') appInBackground: boolean = false;
  @StorageLink(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP) titleBtnRightReserveVp: number = 0;
  @StorageLink(StorageKeys.FREE_WINDOW_FS_EXTERNAL_EXIT_TICK) @Watch('onExternalFreeWindowFsExit') freeWinFsExtExitTick: number = 0;

  @State @Watch('onKeepScreenOnDepChange') private isPlaying: boolean = false;
  @State @Watch('onKeepScreenOnDepChange') private isBuffering: boolean = true;
  @State private firstFrameReady: boolean = false;
  @State @Watch('onKeepScreenOnDepChange') private playError: string = '';
  @State private videoW: number = 16;
  @State private videoH: number = 9;
  @State private stageW: number = Adaptive.currentWidthVp();
  @State private stageH: number = geoPortraitStageHeight(Adaptive.currentWidthVp(), Adaptive.currentHeightVp(), 40);
  @State private splitDragStageW: number = -1;
  @State private isFullscreen: boolean = false;
  @State private isOrientationTransitioning: boolean = false;
  @State private autoRotateMode: string = resolveAutoRotateMode(PrefsStore.settings());
  @State private autoRotateLargeScreenFs: boolean = PrefsStore.settings().autoRotateLargeScreenFullscreen;
  @State private livePanelMetrics: PlayerPanelMetrics = computePlayerPanelMetrics({
    winW: Adaptive.currentWidthVp(),
    winH: Adaptive.currentHeightVp(),
    topInset: 40,
    bottomInset: 20,
    isLive: true,
    videoW: 16,
    videoH: 9,
    largeScreen: SafeArea.isLargeScreenFormFactor(),
    carDisplayActive: SafeArea.isCarLargeScreenActive(),
    dualSettingOn: false,
    hasCommentsTab: false,
    wideSplitRatio: PrefsStore.settings().playerWideSplitRatio,
    hideStatusBar: PrefsStore.settings().playerHideStatusBar,
    cutout: parseCutoutSnapshot(SafeArea.getCutoutBoundsVp())
  });
  @State private controlsVisible: boolean = true;
  @State private screenLocked: boolean = false;
  @State @Watch('onKeepScreenOnDepChange') private audioOnlyMode: boolean = false;
  @State private liveAudioBoostMode: string = normalizeLiveAudioBoostMode(PrefsStore.settings().liveAudioBoostMode);
  @State private liveLoudnessGainDb: number = liveAudioBoostFixedGainDb(
    normalizeLiveAudioBoostMode(PrefsStore.settings().liveAudioBoostMode)
  );
  @State private videoMirrored: boolean = false;
  @State private autoSystemPipEnabled: boolean = PrefsStore.settings().autoSystemPipOnBackground;
  @State private aspectMode: string = playerResolveDefaultAspectMode(false);
  @State private videoScale: number = 1.0;
  @State private videoPanX: number = 0;
  @State private videoPanY: number = 0;
  @State private isPinching: boolean = false;
  @State private isZoomInteracting: boolean = false;
  @State private zoomHudVisible: boolean = false;
  @State private pinchFsHudText: string = '';
  @State private pinchFsArmed: boolean = false;
  @State private pinchFsIconKind: PinchFullscreenHudIcon = '';

  // 弹幕状态
  @State private danmakuOn: boolean = PrefsStore.settings().danmakuOn;
  @State private dmPrefs: DanmakuPrefsSnapshot = danmakuPrefsFromSettings(PrefsStore.settings());
  @State private dmSendMode: number = 1;
  @State private dmSendColorDec: number = 16777215;
  @State private dmDraft: string = '';

  // 直播间专属状态
  @State private liveQualities: LiveQualityOption[] = [];
  @State private currentLiveQn: number = PrefsStore.settings().liveQuality > 0 ? PrefsStore.settings().liveQuality : 150;
  @State private liveWsConnected: boolean = false;
  @State private liveWsStatus: string = '正在连接弹幕...';
  @State private livePopularity: number = 0;
  private liveDanmakus: LiveDanmakuMsg[] = [];
  @State private liveDanmakuRev: number = 0;
  @State private liveSuperChats: LiveSuperChatMsg[] = [];
  @State private liveScBannerDismissedId: string = '';
  @State private liveChatAutoScroll: boolean = true;
  @State private liveChatUnread: number = 0;
  @State private liveChatDraft: string = '';
  @State private liveColorBarOpen: boolean = false;
  @State private liveEmoteOpen: boolean = false;
  @State private liveMentionOpen: boolean = false;
  @State private liveReplyTarget: LiveReplyTarget | null = null;
  @State private liveInputFocusTick: number = 0;
  @State private liveRealRoomId: number = 0;
  @State private liveEmoteRev: number = 0;
  @State private pickedLiveMsg: LiveDanmakuMsg | null = null;
  @State private liveAnchorMid: number = 0;
  @State private liveAnchorName: string = '';
  @State private liveAnchorFace: string = '';
  @State private liveAnchorOfficialVerify: number = -1;
  @State private liveRoomTitle: string = '';
  @State private liveRoomCover: string = '';
  @State private liveAreaName: string = '';
  @State private ownerFans: number = -1;
  @State private ownerFollowed: boolean = false;
  @State private ownerHasLiveReplay: boolean = false;
  @State private fansMedals: FansMedalItem[] = [];

  // 半模态开关
  @State private qualitySheetOpen: boolean = false;
  @State private moreSheetOpen: boolean = false;
  @State private dmSettingsSheetOpen: boolean = false;
  @State private dmComposeSheetOpen: boolean = false;
  @State private medalSheetOpen: boolean = false;
  @State private giftSheetOpen: boolean = false;
  @State private castSheetOpen: boolean = false;
  @State private layoutAdjustOpen: boolean = false;
  @State private castSessionReady: boolean = false;
  @State private castManualIp: string = '';
  @State private castState: CastStateSnapshot = CastManager.shared().snapshot();

  // 全屏状态胶囊与手势提示
  @State private fsStatusModel: PlayerFsStatusModel = new PlayerFsStatusModel();
  @State private volPanel: PlayerVolumePanelModel = new PlayerVolumePanelModel();
  @State private hudLabel: string = '';
  @State private hudVisible: boolean = false;

  // 睡眠定时（接入全站统一 SleepTimerManager，切入悬浮小窗或退后台不断开）
  @StorageLink(StorageKeys.SLEEP_TIMER_MODE) sleepModeMin: number = 0;
  @StorageLink(StorageKeys.SLEEP_TIMER_REMAIN_SEC) sleepRemainSec: number = 0;
  @State private sleepTimerSheetOpen: boolean = false;
  @State private sleepCustomEditorOpen: boolean = false;
  @State private sleepCustomInput: string = '30';
  private sleepStopUnsub: (() => void) | null = null;
  @State private colorPlan: EffectiveColorPlan = createDefaultColorPlan();

  private xController: XComponentController = new XComponentController();
  private dmHitBridge: DanmakuHitBridge = new DanmakuHitBridge();
  private liveChatScroller: Scroller = new Scroller();
  private readonly livePanelData: LivePanelDataStore = new LivePanelDataStore();
  private avCtrl: AvPlayerController | null = null;
  private liveWs: LiveWsClient | null = null;
  private readonly sessionScope: PlayerSessionScope = new PlayerSessionScope();
  private readonly darkBarToken: string = SafeArea.newDarkToken('live_player_bar');
  private readonly statusBarHiddenToken: string = SafeArea.newDarkToken('live_player_sbh');
  private readonly wideGamutToken: string = SafeArea.newDarkToken('live_player_hdr');
  private readonly keepScreenOnToken: string = SafeArea.newDarkToken('live_player_kso');
  private readonly playerOrientToken: string = SafeArea.newDarkToken('live_player_orient');
  private readonly shortcutToken: string = KeyboardShortcuts.allocId('live_player_keys');
  private readonly colorHost: VideoColorStageHost = new VideoColorStageHost(PrefsStore.settings().sdrFullColorMode);
  private colorCapUnsub: () => void = () => {};

  @State private navPushTransitionActive: boolean = false;
  @State private liveDanmakuMounted: boolean = true;
  private pendingSecondaryRoomId: number = 0;
  private pendingSecondarySeq: number = -1;
  private pendingSecondaryRestoredSnap: boolean = false;
  private pendingSecondaryKeepWs: boolean = false;
  private pendingHistoryRecordRoomId: number = 0;
  private pendingHistoryRecordStatus: number = 0;
  private pendingHistoryRecordSeq: number = -1;
  private pageDisposed: boolean = false;
  private pageActive: boolean = true;
  @State private awaitingManualStart: boolean = false;
  private manualStartRequestedSeq: number = -1;
  private liveLoadInFlightSeq: number = -1;
  private readonly navPushGuard: NavPushTransitionGuard = new NavPushTransitionGuard();
  private initialOnShownCompleted: boolean = false;
  private deferredPostPushShownSync: boolean = false;
  private popCommitted: boolean = false;
  private livePopDeferTeardown: boolean = false;
  private livePopCleanupDone: boolean = false;
  private exitingToMiniWindow: boolean = false;
  private ownStackIndex: number = -1;
  private willHideNavPending: boolean = false;
  private willDisappearPending: boolean = false;
  private userOverrodeAspectInVideo: boolean = false;
  @State private userOverrodeAspectInFullscreen: boolean = false;
  private lastWinLandscape: boolean = false;
  private enteredFromLandscape: boolean = false;
  private lastLargeScreen: boolean = false;
  private lastFoldDisplayMode: number = 0;
  private lastFoldState: string = 'folded';
  private pendingFoldModeReconcile: boolean = false;
  private foldTransitionSuppressUntil: number = 0;
  private pendingManualOrient: PlayerPendingManualOrient = '';
  private autoRotateSuppressUntil: number = 0;
  private gravitySuppressedTarget: PlayerPendingManualOrient = '';
  private pendingEnterFsToLandscape: boolean = false;
  private pendingExitFsToPortrait: boolean = false;
  private modalBlockedOrientFlip: boolean = false;
  private surfaceId: string = '';
  private capturingVideoFrame: boolean = false;
  private sessionSeq: number = 0;
  private liveMetaLoadedRoomId: number = 0;
  private liveAreaId: number = 0;
  private liveParentAreaId: number = 0;
  private liveHistoryLoadedRoomId: number = 0;
  private liveEmotesPrefetchedRoomId: number = 0;
  private liveEosReconnectCount: number = 0;
  private liveDanmakuBatch: LiveDanmakuMsg[] = [];
  private liveScDismissedIds: Set<string> = new Set<string>();
  private liveChatLastEndIdx: number = -1;
  private liveChatScrollingUp: boolean = false;
  private lastLiveChatSmoothScrollMs: number = 0;
  private lastLivePopUpdateTs: number = 0;
  private lastLiveSentMark: LiveRecentSentMark = {
    text: '',
    emoticonUnique: '',
    idStr: '',
    sentAtMs: 0
  };
  private sessionSelfUid: number = 0;
  private sessionSelfUname: string = '';
  private sessionSelfMedalName: string = '';
  private sessionSelfMedalLevel: number = 0;
  private selfProfileWarmStarted: boolean = false;
  private ownerStatsSeq: number = 0;
  private gestureStartY: number = 0;
  private gestureStartX: number = 0;
  private gestureKind: string = '';
  private gestureBaseVal: number = 0.5;
  private pinchBaseScale: number = 1.0;
  private pinchBasePanX: number = 0;
  private pinchBasePanY: number = 0;
  private pinchHitEdge: boolean = false;
  private pinchLastSide: number = 0;
  private lastPinchEndMs: number = 0;
  private readonly pinchFsState: PinchFullscreenSessionState = createPinchFullscreenSessionState();
  private panDownX: number = 0;
  private panDownY: number = 0;
  private panDownValid: boolean = false;
  private panBaseX: number = 0;
  private panBaseY: number = 0;
  private panStartOffsetX: number = 0;
  private panStartOffsetY: number = 0;
  private panPendingStartX: number = 0;
  private panPendingStartY: number = 0;
  private brightnessVal: number = 0.5;
  private readonly brightHaptics: BrightnessHapticTracker = new BrightnessHapticTracker();
  private readonly volCtrl: PlayerSystemVolumeController = new PlayerSystemVolumeController({
    getSessionScope: (): PlayerSessionScope => this.sessionScope,
    getPanelModel: (): PlayerVolumePanelModel => this.volPanel,
    getAvCtrl: (): AvPlayerController | null => this.avCtrl,
    buildWarmPolicyInput: (sysVolReady: boolean): VolPanelWarmPolicyInput => {
      const cfg: AppSettings = PrefsStore.settings();
      return {
        pageDisposed: this.pageDisposed,
        pageActive: this.pageActive,
        appBackgrounded: this.appInBackground || AvPlayerController.isAppInBackground(),
        popCommitted: this.popCommitted,
        enteringPip: this.isSystemPipInFlight(),
        openingInAppPip: this.exitingToMiniWindow,
        exitingToMiniWindow: this.exitingToMiniWindow,
        sysVolReady: sysVolReady,
        verticalGestureMode: cfg.verticalGestureMode,
        rightSlideVolume: cfg.rightSlideVolume
      };
    },
    isPageDisposed: (): boolean => this.pageDisposed,
    isPageActive: (): boolean => this.pageActive,
    isAppBackgrounded: (): boolean => this.appInBackground || AvPlayerController.isAppInBackground(),
    isTransitionBusy: (): boolean => this.isFullscreenTransitionBusy() || this.navPushTransitionActive,
    isDraggingVolume: (): boolean => this.gestureKind === 'vol',
    getStageH: (): number => this.effectiveStageH(),
    isFullscreen: (): boolean => this.isFullscreen,
    onVolumeHudRatio: (ratio: number): void => {
      this.showHudTip('音量 ' + Math.round(ratio * 100) + '%', this.gestureKind === 'vol' ? 0 : 950);
    }
  });
  private readonly pipCtrl: LiveSystemPipController = new LiveSystemPipController({
    getAvCtrl: (): AvPlayerController | null => this.avCtrl,
    getXController: (): XComponentController => this.xController,
    getSessionScope: (): PlayerSessionScope => this.sessionScope,
    getNavigationId: (): string => 'balabala_nav_root',
    isPageActive: (): boolean => this.pageActive,
    isPageDisposed: (): boolean => this.pageDisposed,
    isPopCommitted: (): boolean => this.popCommitted,
    isExitingToMiniWindow: (): boolean => this.exitingToMiniWindow,
    isAppBackgrounded: (): boolean => this.appInBackground,
    isAudioOnlyMode: (): boolean => this.audioOnlyMode,
    isDirectColorSurface: (): boolean => this.colorHost.isDirect(),
    isPlaying: (): boolean => this.isPlaying,
    isDanmakuOn: (): boolean => this.danmakuOn,
    getDmPrefs: (): DanmakuPrefsSnapshot => this.dmPrefs,
    isFullscreenTransitionBusy: (): boolean => this.isFullscreenTransitionBusy() || this.navPushTransitionActive,
    hasSurface: (): boolean => this.surfaceId !== '',
    queryLiveSurfaceId: (): string => this.queryLiveSurfaceId(),
    canOpenInAppPip: (): boolean => this.currentRoomId() > 0 && !this.popCommitted && !this.pageDisposed,
    getCurrentWindowBg: (): string => this.isFullscreen ? '#000000' : this.livePanelSurfaceBg(),
    onSyncUiPlaying: (playing: boolean): void => {
      this.isPlaying = playing;
      this.pipCtrl.setPlayingForDanmaku(playing);
      if (!playing) {
        this.isBuffering = false;
      }
    },
    onAutoSystemPipEnabledChange: (enabled: boolean): void => {
      this.autoSystemPipEnabled = enabled;
    },
    reconcileAfterPipSettled: (): void => {
      this.reconcileForegroundLayout(false);
      this.syncStageDimensions();
      if (!this.isFullscreen && !this.isFullscreenTransitionBusy()) {
        this.refreshLivePanelMetrics(false);
      }
    },
    syncKeepScreenOn: (force: boolean): void => {
      this.syncKeepScreenOn(force);
    },
    syncGravitySensorWatch: (): void => {
      this.syncGravitySensorWatch();
    },
    stopGravitySensorWatch: (): void => {
      SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    },
    tryAbortPendingExitFsInBg: (): void => {
      this.tryAbortPendingExitFsInBg();
    },
    unmountVolPanel: (): void => {
      this.volCtrl.unmountPanel();
    },
    scheduleVolPanelWarmup: (delayMs: number): void => {
      this.volCtrl.scheduleWarmup(delayMs);
    },
    openInAppMiniWindow: (customToast: string): Promise<void> => this.openInAppMiniWindow(customToast)
  });
  private readonly bgListenCtrl: LiveBgListenController = new LiveBgListenController({
    getAvCtrl: (): AvPlayerController | null => this.avCtrl,
    isPageDisposed: (): boolean => this.pageDisposed,
    isPopCommitted: (): boolean => this.popCommitted,
    isExitingToMiniWindow: (): boolean => this.exitingToMiniWindow,
    isAppBackgrounded: (): boolean => this.appInBackground || AvPlayerController.isAppInBackground(),
    isAudioOnlyMode: (): boolean => this.audioOnlyMode,
    isSystemPipInFlight: (): boolean => this.isSystemPipInFlight(),
    isRemoteCasting: (): boolean => this.castState.protocol !== 'none',
    isUiPlaying: (): boolean => this.isPlaying,
    isAwaitingManualStart: (): boolean => this.awaitingManualStart,
    isFirstFrameReady: (): boolean => this.firstFrameReady,
    getPlayError: (): string => this.playError,
    getRoomId: (): number => this.currentRoomId(),
    getRoomTitle: (): string => this.resolvedRoomTitle(),
    getRoomCover: (): string => this.resolvedRoomCover(),
    getAnchorName: (): string => this.resolvedAnchorName(),
    getAnchorMid: (): number => this.resolvedAnchorMid(),
    getAnchorFace: (): string => this.resolvedAnchorFace(),
    getAreaName: (): string => this.liveAreaName,
    onApplyAutoAudioOnly: (enabled: boolean, _wantAutoPlayOnRestore: boolean): void => {
      this.audioOnlyMode = enabled;
      this.syncAvCtrlBgPlayPolicy();
      this.syncColorDisplayState();
      this.colorHost.setPausedIfActive(enabled || this.appInBackground);
      if (enabled) {
        SafeArea.leaveWideGamut(this.wideGamutToken);
        SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
      } else {
        this.syncKeepScreenOn(true);
      }
      this.pipCtrl.syncDanmakuConfig();
      this.syncAutoSystemPiP();
    },
    silenceCurrentPlayerForHandoff: (clearToHome: boolean): void => {
      this.popCommitted = true;
      this.livePopDeferTeardown = !clearToHome;
      this.livePopCleanupDone = false;
      this.pageActive = false;
      Motion.beginTransitionPriority('live_pop', 480);
      this.pipCtrl.cancelPendingTimers();
      this.resetTransientGestureState();
      this.volCtrl.unmountPanel();
      SafeArea.stopGravityRotationWatch(this.playerOrientToken);
      if (this.avCtrl !== null && !this.avCtrl.isDisposed()) {
        this.avCtrl.setPipAutoFallbackListener(null);
        this.avCtrl.setManualBgListenResumeListener(null);
        this.avCtrl.silenceAndPauseNow(true, true, false);
      }
      void this.pipCtrl.teardownForExit(clearToHome ? 'live_handoff_home' : 'live_handoff_back');
    },
    onCommitLeaveForAudioHandoff: (clearToHome: boolean, _preserveLandscape: boolean): void => {
      if (clearToHome) {
        AppStorage.setOrCreate('shellTab', 0);
        AppStorage.setOrCreate('dockHidden', false);
        if (this.stack.size() > 1) {
          this.stack.clear(true);
        } else {
          this.stack.pop();
        }
        return;
      }
      this.stack.pop();
    }
  });
  private castUnsub: (() => void) | null = null;

  private currentRoomId(): number {
    if (this.liveRealRoomId > 0) {
      return this.liveRealRoomId;
    }
    return (this.param.roomId !== undefined && this.param.roomId > 0) ? Math.floor(this.param.roomId) : 0;
  }

  private resolvedAnchorMid(): number {
    if (this.liveAnchorMid > 0) {
      return this.liveAnchorMid;
    }
    return this.param.ownerMid > 0 ? Math.floor(this.param.ownerMid) : 0;
  }

  private resolvedAnchorName(): string {
    if (this.liveAnchorName !== '') {
      return this.liveAnchorName;
    }
    if (this.param.ownerName !== '') {
      return this.param.ownerName;
    }
    const mid: number = this.resolvedAnchorMid();
    return mid > 0 ? ('UID ' + mid) : '直播主播';
  }

  private resolvedAnchorFace(): string {
    return this.liveAnchorFace !== '' ? this.liveAnchorFace : this.param.ownerFace;
  }

  private resolvedRoomTitle(): string {
    return this.liveRoomTitle !== '' ? this.liveRoomTitle : this.param.title;
  }

  private resolvedRoomCover(): string {
    return this.liveRoomCover !== '' ? this.liveRoomCover : this.param.cover;
  }

  private viewportSnapshot(): PlayerViewport {
    return {
      winW: this.winWidthVp,
      winH: this.winHeightVp,
      stageW: this.stageW,
      stageH: this.stageH,
      panelWinW: this.winWidthVp,
      panelWinH: this.winHeightVp,
      topInset: this.topInset,
      isFullscreen: this.isFullscreen,
      isLive: true,
      videoW: this.videoW,
      videoH: this.videoH,
      largeScreen: SafeArea.isLargeScreenFormFactor(),
      carDisplayActive: SafeArea.isCarLargeScreenActive(),
      wideSplitRatio: this.playerWideSplitRatio,
      dragStageWidthVp: this.splitDragStageW,
      audioOnlyMode: this.audioOnlyMode,
      aspectMode: this.aspectMode,
      nonFsFillAdaptiveEnabled: this.playerNonFsFillAdaptive,
      hideStatusBar: this.playerHideStatusBar
    };
  }

  private syncLiveStatusBarHiddenScope(): void {
    const active: boolean = shouldHidePlayerStatusBarScope({
      settingEnabled: this.playerHideStatusBar,
      pageActive: this.pageActive,
      pageDisposed: this.pageDisposed,
      popCommitted: this.popCommitted,
      appBackgrounded: this.appInBackground,
      enteringPip: this.pipCtrl.isEnteringPip(),
      openingInAppPip: false,
      exitingToMiniWindow: this.exitingToMiniWindow
    });
    if (active) {
      SafeArea.enterStatusBarHidden(this.statusBarHiddenToken);
    } else {
      SafeArea.leaveStatusBarHidden(this.statusBarHiddenToken);
    }
  }

  private onHideStatusBarSettingChange(): void {
    if (this.pageDisposed) {
      return;
    }
    this.syncLiveStatusBarHiddenScope();
    if (!this.isFullscreen && !this.isFullscreenTransitionBusy()) {
      this.syncStageDimensions();
      this.refreshLivePanelMetrics(false);
    }
  }

  private onCutoutBoundsChange(): void {
    if (this.pageDisposed || !this.pageActive || !this.playerHideStatusBar || this.isFullscreen ||
      this.isFullscreenTransitionBusy()) {
      return;
    }
    this.refreshLivePanelMetrics(false);
  }

  private onWideSplitRatioChange(): void {
    if (this.pageDisposed || this.isFullscreen || !this.isWideSplitLayout()) {
      return;
    }
    const nextW: number = this.splitStageWidth();
    if (Math.abs(nextW - this.stageW) >= 1) {
      this.stageW = nextW;
    }
    this.refreshLivePanelMetrics(false);
  }

  private commitSplitResize(finalRatio: number, snappedToDefault: boolean): void {
    this.splitDragStageW = -1;
    const nextRatio: number = snappedToDefault ? 0 : normalizeWideSplitRatio(finalRatio);
    this.playerWideSplitRatio = nextRatio;
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.playerWideSplitRatio !== nextRatio) {
      cfg.playerWideSplitRatio = nextRatio;
      PrefsStore.saveSettings(cfg);
    }
    const nextW: number = this.splitStageWidth();
    if (Math.abs(nextW - this.stageW) >= 1) {
      this.stageW = nextW;
    }
    this.refreshLivePanelMetrics(false);
  }

  private resetSplitResizeToDefault(): void {
    Haptics.soft();
    this.splitDragStageW = -1;
    this.playerWideSplitRatio = 0;
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.playerWideSplitRatio !== 0) {
      cfg.playerWideSplitRatio = 0;
      PrefsStore.saveSettings(cfg);
    }
    const nextW: number = this.splitStageWidth();
    if (Math.abs(nextW - this.stageW) >= 1) {
      this.stageW = nextW;
    }
    this.refreshLivePanelMetrics(false);
    Toast.playerInfo('已恢复默认分栏比例');
  }

  private onSplitDragResizeSettingChange(): void {
    if (this.playerSplitDragResizeOn || this.splitDragStageW <= 0) {
      return;
    }
    this.splitDragStageW = -1;
    if (!this.pageDisposed && !this.isFullscreen) {
      const nextW: number = this.splitStageWidth();
      if (Math.abs(nextW - this.stageW) >= 1) {
        this.stageW = nextW;
      }
      this.refreshLivePanelMetrics(false);
    }
  }

  private shouldShowSplitResizeHandle(): boolean {
    return playerShouldShowSplitResizeHandle({
      isFullscreen: this.isFullscreen,
      isWideSplit: this.isWideSplitLayout(),
      heroActive: false,
      screenLocked: this.screenLocked,
      windowRotating: this.windowRotating,
      orientationTransitioning: this.isOrientationTransitioning,
      subSheetOpen: false,
      dragResizeEnabled: this.playerSplitDragResizeOn
    });
  }

  private livePanelSurfaceBg(): string {
    return resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark) ? this.pal.surface : this.pal.bg;
  }

  private isWideSplitLayout(): boolean {
    return geoIsWideSplitLayout(this.viewportSnapshot());
  }

  private isLandscapeFullscreen(): boolean {
    return geoIsLandscapeFullscreen(this.viewportSnapshot());
  }

  private isPortraitFullscreen(): boolean {
    return geoIsPortraitFullscreen(this.viewportSnapshot());
  }

  private portraitStageHeight(): number {
    return geoBasePortraitStageHeight(this.viewportSnapshot());
  }

  private splitStageWidth(): number {
    return geoSplitStageWidth(this.viewportSnapshot());
  }

  /** 同步计算当前舞台逻辑宽度（锚定实时 playerWinWidthVp，消除旋转首帧及全屏/分栏切换滞后） */
  private effectiveStageW(): number {
    return geoEffectiveStageW(this.viewportSnapshot());
  }

  /** 同步计算当前舞台逻辑高度（与舞台容器尺寸表达式严格对齐，避免旋转或无旋转全屏沿用旧 stageH） */
  private effectiveStageH(): number {
    return geoEffectiveStageH(this.viewportSnapshot());
  }

  /** 直播间顶栏与媒体视口共用的顶部安全退让基线（取系统顶栏与物理居中刘海较大值） */
  private liveTopSafeInsetVp(): number {
    const safeTop: number = Number.isFinite(this.topInset) && this.topInset > 0 ? this.topInset : 0;
    return Math.max(safeTop, this.danmakuTopSafePad());
  }

  /** 直播间顶部控制栏统一距顶内边距（兼容半屏、平板/折叠宽屏左右分栏、竖屏全屏与横屏全屏，#749） */
  private liveTopControlsBarPadTop(): number {
    return resolveLiveFsTopPad(
      this.isFullscreen,
      this.isLandscapeFullscreen(),
      this.liveTopSafeInsetVp(),
      this.liveLayout(),
      this.isWideSplitLayout(),
      this.playerHideStatusBar
    );
  }

  /** 宽屏左右分栏非全屏态左侧视频视口顶部黑衬高度（使 9:16 等高画面避让平板系统顶栏与三点句柄，#749） */
  private liveWideSplitMediaTopInset(): number {
    return resolveLiveWideSplitMediaTopInset(
      this.isFullscreen,
      this.isWideSplitLayout(),
      this.topInset,
      this.danmakuTopSafePad(),
      this.effectiveStageH(),
      this.playerHideStatusBar
    );
  }

  /** 直播间媒体画布实际渲染视口高度（扣除宽屏分栏顶部黑衬） */
  private effectiveMediaViewportH(): number {
    return resolveLiveMediaViewportHeight(this.effectiveStageH(), this.liveWideSplitMediaTopInset());
  }

  private syncStageDimensions(): void {
    const nextW: number = this.effectiveStageW();
    const nextH: number = this.effectiveStageH();
    if (Math.abs(nextW - this.stageW) >= 1) {
      this.stageW = nextW;
    }
    if (Math.abs(nextH - this.stageH) >= 1) {
      this.stageH = nextH;
    }
    this.clampVideoPan();
  }

  private effectiveRenderAspectMode(): string {
    const mediaH: number = this.effectiveMediaViewportH();
    const nonFsMode: string = resolveNonFullscreenEffectiveAspectMode({
      aspectMode: this.aspectMode,
      isFullscreen: this.isFullscreen,
      videoW: this.videoW,
      videoH: this.videoH,
      adaptiveFillEnabled: this.playerNonFsFillAdaptive
    });
    const fsFillMode: string = resolveFullscreenFillEffectiveAspectMode({
      aspectMode: nonFsMode,
      stageW: this.effectiveStageW(),
      stageH: mediaH,
      videoW: this.videoW,
      videoH: this.videoH,
      isFullscreen: this.isFullscreen,
      fullStage: this.isFullscreen,
      landscapeFsFillKeepFit: this.playerLandscapeFsFillKeepFit,
      manualFullscreenFill: this.userOverrodeAspectInFullscreen
    });
    return resolveEffectiveVideoAspectMode(
      fsFillMode,
      this.effectiveStageW(),
      mediaH,
      this.videoW,
      this.videoH,
      this.isFullscreen
    );
  }

  private onNonFsFillAdaptiveChange(): void {
    if (this.pageDisposed || this.isFullscreen || this.windowRotating || this.isOrientationTransitioning) {
      return;
    }
    this.syncStageDimensions();
    this.refreshLivePanelMetrics(false);
  }

  private onLandscapeFsFillKeepFitChange(): void {
    if (this.playerLandscapeFsFillKeepFit) {
      this.userOverrodeAspectInFullscreen = false;
    }
    this.clampVideoPan();
  }

  private renderVideoBox(): VideoRenderBox {
    const mediaTopInset: number = this.liveWideSplitMediaTopInset();
    if (mediaTopInset > 0) {
      return computeVideoRenderBox(
        this.effectiveStageW(),
        resolveLiveMediaViewportHeight(this.effectiveStageH(), mediaTopInset),
        this.videoW,
        this.videoH,
        this.effectiveRenderAspectMode()
      );
    }
    return computeVideoRenderBox(this.effectiveStageW(), this.effectiveStageH(), this.videoW, this.videoH, this.effectiveRenderAspectMode());
  }

  private isVideoZoomed(): boolean {
    return playerIsVideoZoomed(this.videoScale);
  }

  private zoomMetrics(): ZoomHudMetrics {
    return playerComputeZoomHudMetrics(this.videoScale);
  }

  private clampVideoPan(scale: number = this.videoScale): void {
    const box: VideoRenderBox = this.renderVideoBox();
    const next: VideoPanPoint = playerClampVideoPan(
      this.videoPanX,
      this.videoPanY,
      box.w,
      box.h,
      this.effectiveStageW(),
      this.effectiveMediaViewportH(),
      scale
    );
    if (next.x !== this.videoPanX) {
      this.videoPanX = next.x;
    }
    if (next.y !== this.videoPanY) {
      this.videoPanY = next.y;
    }
  }

  private showZoomHud(autoHideDelayMs: number = 0): void {
    this.sessionScope.cancelPage('live_hud');
    this.hudVisible = false;
    this.sessionScope.cancelPage('live_zoom_hud');
    this.zoomHudVisible = true;
    if (autoHideDelayMs > 0) {
      this.scheduleHideZoomHud(autoHideDelayMs);
    }
  }

  private scheduleHideZoomHud(delayMs: number = VIDEO_ZOOM_HUD_SETTLE_HIDE_MS): void {
    this.sessionScope.schedulePage('live_zoom_hud', delayMs, () => {
      if (!this.pageDisposed) {
        this.zoomHudVisible = false;
      }
    });
  }

  private hideZoomHudNow(): void {
    this.sessionScope.cancelPage('live_zoom_hud');
    this.zoomHudVisible = false;
  }

  private armPinchIdleWatchdog(): void {
    this.sessionScope.schedulePage('live_pinch_idle', VIDEO_ZOOM_PINCH_IDLE_WATCHDOG_MS, () => {
      if (!this.pageDisposed && this.isPinching) {
        this.finishPinchZoom(false);
      }
    });
  }

  private clearPinchIdleWatchdog(): void {
    this.sessionScope.cancelPage('live_pinch_idle');
  }

  private liveZoomCopy(): ZoomHudCopy {
    const mode: string = this.playbackRev >= 0 ? PrefsStore.settings().pinchZoomMode : 'free';
    return playerFormatZoomHudCopy(this.videoScale, mode);
  }

  private clearLivePinchFsHud(): void {
    this.pinchFsHudText = '';
    this.pinchFsArmed = false;
    this.pinchFsIconKind = '';
  }

  private buildPinchFsGateInput(cfg: AppSettings): PinchFullscreenGateInput {
    return {
      mode: cfg.pinchFullscreenMode,
      isLargeScreen: SafeArea.isLargeScreenFormFactor(),
      isFullscreen: this.isFullscreen,
      videoScale: this.videoScale,
      screenLocked: this.screenLocked,
      audioOnlyMode: this.audioOnlyMode,
      vrModeActive: false,
      blockedByHold: false,
      videoCollapsed: false,
      isTransitionBusy: this.isFullscreenTransitionBusy()
    };
  }

  private resetVideoZoom(flashHud: boolean = false): void {
    this.clearPinchIdleWatchdog();
    this.isPinching = false;
    this.isZoomInteracting = false;
    resetPinchFullscreenSession(this.pinchFsState);
    this.clearLivePinchFsHud();
    this.videoScale = 1.0;
    this.videoPanX = 0;
    this.videoPanY = 0;
    if (flashHud) {
      this.showZoomHud(VIDEO_ZOOM_HUD_SETTLE_HIDE_MS);
    } else {
      this.hideZoomHudNow();
    }
  }

  private applyVideoScalePreset(target: number): void {
    const box: VideoRenderBox = this.renderVideoBox();
    const res: VideoScalePresetResult = playerResolveVideoScalePreset(
      target,
      this.videoScale,
      this.videoPanX,
      this.videoPanY,
      box.w,
      box.h,
      this.effectiveStageW(),
      this.effectiveMediaViewportH()
    );
    if (res.action === 'reset') {
      Haptics.soft();
      this.resetVideoZoom(true);
      Toast.playerInfo('已还原 1.0x 画面');
      return;
    }
    this.isPinching = false;
    this.isZoomInteracting = false;
    this.videoScale = res.scale;
    this.videoPanX = res.panX;
    this.videoPanY = res.panY;
    if (res.action === 'recenter') {
      Haptics.soft();
      Toast.playerInfo('已居中复位画面位置');
    } else {
      Haptics.tick();
      Toast.playerInfo('已缩放至 ' + playerScalePresetLabel(res.scale) + '，可单指拖动平移');
    }
    this.showZoomHud(VIDEO_ZOOM_HUD_SETTLE_HIDE_MS);
  }

  private cancelDragForPinch(): void {
    this.gestureKind = '';
    this.brightHaptics.reset();
    this.volCtrl.cancelActiveDrag();
    this.sessionScope.cancelPage('live_hud');
    this.hudVisible = false;
  }

  private finishPinchZoom(commitPinchFs: boolean = true): void {
    this.clearPinchIdleWatchdog();
    if (!this.isPinching) {
      return;
    }
    this.isPinching = false;
    this.isZoomInteracting = false;
    this.lastPinchEndMs = Date.now();
    const pfFinish: PinchSessionFinishOutcome = finishPinchSession(this.pinchFsState, commitPinchFs);
    if (pfFinish.clearFsHud) {
      this.clearLivePinchFsHud();
    }
    if (pfFinish.resetPreviewScale) {
      this.videoScale = 1.0;
      this.videoPanX = 0;
      this.videoPanY = 0;
      this.hideZoomHudNow();
      if (pfFinish.action === 'enter_fullscreen' && !this.isFullscreen) {
        this.toggleFullscreen(true);
      } else if (pfFinish.action === 'exit_fullscreen' && this.isFullscreen) {
        this.toggleFullscreen(false);
      }
      return;
    }
    if (pfFinish.action === 'noop') {
      this.hideZoomHudNow();
      return;
    }
    const box: VideoRenderBox = this.renderVideoBox();
    const res: VideoPinchFinishResult = playerFinishPinchZoom(
      this.videoScale,
      this.videoPanX,
      this.videoPanY,
      box.w,
      box.h,
      this.effectiveStageW(),
      this.effectiveMediaViewportH()
    );
    if (res.shouldTickHaptic) {
      Haptics.tick();
    }
    this.videoScale = res.scale;
    this.videoPanX = res.panX;
    this.videoPanY = res.panY;
    this.scheduleHideZoomHud(VIDEO_ZOOM_HUD_SETTLE_HIDE_MS);
  }

  /** 统一清理中断/旋转/切后台/锁屏残留的瞬态手势与缩放锁态，防止拖屏或双指缩放卡死 */
  private resetTransientGestureState(): void {
    this.clearPinchIdleWatchdog();
    this.cancelDragForPinch();
    const wasPinchFs: boolean = isPinchFullscreenActiveBranch(this.pinchFsState.branch);
    resetPinchFullscreenSession(this.pinchFsState);
    this.clearLivePinchFsHud();
    if (this.isPinching) {
      this.isPinching = false;
      this.isZoomInteracting = false;
      if (wasPinchFs) {
        this.videoScale = 1.0;
        this.videoPanX = 0;
        this.videoPanY = 0;
      } else {
        this.clampVideoPan();
      }
    } else if (this.isZoomInteracting) {
      this.isZoomInteracting = false;
      if (wasPinchFs) {
        this.videoScale = 1.0;
        this.videoPanX = 0;
        this.videoPanY = 0;
      }
    }
    this.hideZoomHudNow();
    this.panDownValid = false;
  }

  private resolvePanStartPoint(ev: GestureEvent, curStageW: number, curStageH: number): number[] {
    if (this.panDownValid && Number.isFinite(this.panDownX) && Number.isFinite(this.panDownY)) {
      return [this.panDownX, this.panDownY];
    }
    if (ev.fingerList !== undefined) {
      for (let i = 0; i < ev.fingerList.length; i++) {
        const f: FingerInfo | undefined = ev.fingerList[i];
        if (f !== undefined && Number.isFinite(f.localX) && Number.isFinite(f.localY)) {
          return [f.localX, f.localY];
        }
      }
    }
    return [curStageW * 0.5, curStageH * 0.5];
  }

  private beginLiveVerticalGesture(startX: number, startY: number, offsetY: number, curStageW: number, curStageH: number): void {
    this.gestureStartX = startX;
    this.gestureStartY = offsetY;
    const cfg: AppSettings = PrefsStore.settings();
    const intent: string = playerClassifyPanIntent({
      startX: startX,
      startY: startY,
      offsetX: 0,
      offsetY: 10,
      stageW: curStageW,
      stageH: curStageH,
      allowPending: false,
      isLive: true,
      durationMs: 0,
      slideSeekOn: false,
      centerSwipeFullscreen: 'off',
      allowCenterSwipeDownToPortrait: false,
      allowCenterSwipeDownPortraitExpand: false,
      verticalGestureMode: cfg.verticalGestureMode,
      smartGripInvertActive: cfg.smartGripOn && cfg.smartGripInvertVert,
      smartGripThumbLeft: SmartGrip.isLeft(this.smartGripOn, this.smartGripSide),
      leftSlideBrightness: cfg.leftSlideBrightness,
      rightSlideVolume: cfg.rightSlideVolume
    });
    if (intent === 'brightness') {
      this.gestureKind = 'bright';
      this.brightnessVal = Math.max(
        BRIGHTNESS_HAPTIC_MIN,
        Math.min(BRIGHTNESS_HAPTIC_MAX, SafeArea.getScreenBrightness(this.brightnessVal))
      );
      this.gestureBaseVal = this.brightnessVal;
      this.brightHaptics.begin(this.brightnessVal);
      this.showHudTip('亮度 ' + Math.round(this.brightnessVal * 100) + '%', 0);
      return;
    }
    if (intent === 'volume') {
      this.gestureKind = 'vol';
      this.volCtrl.beginSlideGesture(offsetY);
      return;
    }
    this.gestureKind = '';
  }

  private shouldShowZoomResetPill(): boolean {
    const mode: string = this.playbackRev >= 0 ? PrefsStore.settings().pinchZoomMode : 'free';
    return playerShouldShowZoomResetPill(
      this.videoScale,
      this.screenLocked,
      this.audioOnlyMode,
      this.isPinching,
      mode,
      this.controlsVisible,
      false
    );
  }

  private isControlsImmersiveActive(): boolean {
    if (shouldBypassVideoStageBlurForHdr(this.colorPlan.effectiveMode === 'native_hdr', this.colorPlan.effectiveMode)) {
      return false;
    }
    return this.glassStrength >= 0 && this.playerGlassTier.length > 0 && this.playerControlsImmersive && this.hdsOn && this.materialQuality !== 'smooth';
  }

  private isFullscreenTransitionBusy(): boolean {
    return this.pendingEnterFsToLandscape || this.pendingExitFsToPortrait ||
      this.isOrientationTransitioning || this.windowRotating;
  }

  private refreshLivePanelMetrics(force: boolean = false): void {
    if (!force && (this.isFullscreen || this.isFullscreenTransitionBusy())) {
      return;
    }
    const next: PlayerPanelMetrics = computePlayerPanelMetrics({
      winW: this.winWidthVp > 100 ? this.winWidthVp : 390,
      winH: this.winHeightVp > 100 ? this.winHeightVp : 844,
      topInset: this.topInset,
      bottomInset: this.bottomInset,
      isLive: true,
      videoW: this.videoW,
      videoH: this.videoH,
      largeScreen: SafeArea.isLargeScreenFormFactor(),
      carDisplayActive: SafeArea.isCarLargeScreenActive(),
      dualSettingOn: false,
      hasCommentsTab: false,
      wideSplitRatio: this.playerWideSplitRatio,
      dragStageWidthVp: this.splitDragStageW,
      aspectMode: this.aspectMode,
      nonFsFillAdaptiveEnabled: this.playerNonFsFillAdaptive,
      hideStatusBar: this.playerHideStatusBar,
      cutout: parseCutoutSnapshot(this.cutoutBoundsVp)
    });
    if (!playerPanelMetricsEqual(this.livePanelMetrics, next)) {
      this.livePanelMetrics = next;
    }
  }

  private onSystemInsetsChange(): void {
    if (this.pageDisposed || !this.pageActive || this.isFullscreen || this.isFullscreenTransitionBusy()) {
      return;
    }
    this.refreshLivePanelMetrics(false);
    this.clampVideoPan();
  }

  private onWindowRotatingChange(): void {
    if (this.pageDisposed || !this.pageActive) {
      return;
    }
    if (this.windowRotating) {
      this.resetTransientGestureState();
      this.brightHaptics.reset();
      this.volCtrl.resetGestureHaptics();
      this.beginOrientationTransition(480);
      return;
    }
    this.syncStageDimensions();
    if (!this.isFullscreen && !this.pendingEnterFsToLandscape && !this.pendingExitFsToPortrait) {
      this.refreshLivePanelMetrics(false);
    }
  }

  private onWinSizeChange(): void {
    if (this.pageDisposed || !this.pageActive || this.exitingToMiniWindow || this.isSystemPipInFlight() ||
      this.popCommitted || this.appInBackground || AvPlayerController.isAppInBackground()) {
      return;
    }
    if (this.splitDragStageW > 0) {
      this.splitDragStageW = -1;
    }
    const isNowLandscapeMetric: boolean = this.winWidthVp > this.winHeightVp && this.winHeightVp > 0;
    if (isNowLandscapeMetric !== this.lastWinLandscape) {
      if (this.hasBlockingModalForAutoRotate()) {
        this.modalBlockedOrientFlip = true;
      }
      this.beginOrientationTransition(320);
    }
    if (this.pendingEnterFsToLandscape && this.winWidthVp > 0 && this.winHeightVp > 0 && this.winWidthVp > this.winHeightVp) {
      this.finishPendingEnterFullscreen();
      return;
    }
    if (this.pendingExitFsToPortrait && this.winWidthVp > 0 && this.winHeightVp > 0 && this.winWidthVp <= this.winHeightVp) {
      this.finishPendingExitFullscreen();
      return;
    }
    this.reconcileFoldOrientation(false);
    this.syncAutoFullscreenFromWindow(false);
    this.syncStageDimensions();
    if (!this.isFullscreen && !this.isFullscreenTransitionBusy()) {
      this.refreshLivePanelMetrics(false);
    }
  }

  private onFoldChange(): void {
    if (this.pageDisposed || !this.pageActive || this.exitingToMiniWindow || this.isSystemPipInFlight() || this.popCommitted) {
      return;
    }
    if (this.splitDragStageW > 0) {
      this.splitDragStageW = -1;
    }
    this.reconcileFoldOrientation(false);
    this.syncColorDisplayState();
    this.syncStageDimensions();
    if (!this.isFullscreen) {
      this.refreshLivePanelMetrics(false);
    }
  }

  private onDanmakuSettingsRev(): void {
    const cfg: AppSettings = PrefsStore.settings();
    if (this.danmakuOn !== cfg.danmakuOn) {
      this.danmakuOn = cfg.danmakuOn;
    }
    const nextPrefs: DanmakuPrefsSnapshot = danmakuPrefsFromSettings(cfg);
    if (!danmakuPrefsEqual(this.dmPrefs, nextPrefs)) {
      this.dmPrefs = nextPrefs;
    }
    this.pipCtrl.syncDanmakuConfig();
    this.syncAutoSystemPiP();
  }

  private onPlaybackSettingsRev(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.autoSystemPipEnabled = cfg.autoSystemPipOnBackground;
    this.syncAutoRotatePrefsState(cfg);
    if (this.pageActive && !this.pageDisposed && !this.popCommitted) {
      void SafeArea.syncPlayerAutoRotatePolicy(
        cfg.autoRotatePlayer,
        this.isFullscreen,
        this.isEffectivePortraitLiveForOrientation()
      );
      this.syncGravitySensorWatch();
      if (cfg.autoRotatePlayer) {
        this.syncAutoFullscreenFromWindow(true);
      }
    }
    this.syncFsStatusTimer();
    this.syncKeepScreenOn(true);
    if (!this.userOverrodeAspectInVideo) {
      const defAspect: string = playerResolveDefaultAspectMode(geoIsPortraitVideo(this.videoW, this.videoH));
      if (this.aspectMode !== defAspect) {
        this.aspectMode = defAspect;
        if (!this.isFullscreen && !this.windowRotating && !this.isOrientationTransitioning) {
          this.syncStageDimensions();
          this.refreshLivePanelMetrics(false);
        }
      }
    }
    this.colorHost.resetFailuresIfPrefChanged(cfg.sdrFullColorMode);
    this.syncColorDisplayState();
    this.syncAvCtrlBgPlayPolicy();
    this.syncAutoSystemPiP();
    const nextBoostMode: string = normalizeLiveAudioBoostMode(cfg.liveAudioBoostMode);
    if (this.liveAudioBoostMode !== nextBoostMode) {
      this.liveAudioBoostMode = nextBoostMode;
    }
    this.avCtrl?.syncLiveAudioBoostFromPrefs();
    this.volCtrl.ensureWarmIfEligible();
  }

  private syncAvCtrlBgPlayPolicy(): void {
    if (this.avCtrl === null || this.avCtrl.isDisposed()) {
      return;
    }
    this.avCtrl.setBackgroundPlayPolicy(liveResolveBgPlayPolicy(
      this.audioOnlyMode,
      this.bgListenCtrl.isSystemBgActive()
    ));
  }

  private bindLivePipAutoFallback(ctrl: AvPlayerController | null): void {
    if (ctrl === null) {
      return;
    }
    ctrl.setPipAutoFallbackListener((): boolean => {
      if (this.pageDisposed || this.popCommitted || this.exitingToMiniWindow || !this.pageActive) {
        return false;
      }
      return this.bgListenCtrl.enterSystemBackground(true);
    });
    ctrl.setManualBgListenResumeListener((): boolean => {
      if (this.pageDisposed || this.popCommitted || this.exitingToMiniWindow || !this.pageActive) {
        return false;
      }
      return this.bgListenCtrl.resumeManualBgListenFromSession();
    });
  }

  private setLiveAudioOnlyMode(enabled: boolean, showToast: boolean = true): void {
    this.bgListenCtrl.reset();
    this.audioOnlyMode = enabled;
    if (enabled && this.avCtrl !== null && this.avCtrl.hasLiveOrTransitioningPiP()) {
      void this.avCtrl.teardownPiPForExit('live_audio_only');
    }
    if (this.avCtrl !== null && !this.avCtrl.isDisposed()) {
      this.avCtrl.setAudioOnlyActive(enabled);
      this.syncAvCtrlBgPlayPolicy();
      void this.avCtrl.enableBackgroundAudio(enabled);
    }
    this.syncColorDisplayState();
    this.syncKeepScreenOn(false);
    this.pipCtrl.syncDanmakuConfig();
    this.syncAutoSystemPiP();
    if (showToast) {
      Toast.playerInfo(enabled ? '已切至听直播模式' : '已恢复直播画面');
    }
  }

  private onAppBgStateChange(): void {
    this.syncKeepScreenOn(!this.appInBackground);
    this.syncGravitySensorWatch();
    if (this.appInBackground) {
      this.volCtrl.unmountPanel();
      if (this.pageActive && !this.pageDisposed && !this.popCommitted && !this.exitingToMiniWindow) {
        this.bgListenCtrl.enterSystemBackground();
      }
    } else if (this.pageActive && !this.pageDisposed && !this.popCommitted) {
      if (this.bgListenCtrl.isSystemBgActive()) {
        this.bgListenCtrl.restoreVideoOnForegroundIfNeeded();
      }
      this.volCtrl.scheduleWarmup(220);
    }
  }

  private ensureLiveWsAliveOnResume(): void {
    const rid: number = this.currentRoomId();
    const alive: boolean = this.liveWs !== null && this.liveWs.isConnectedOrConnecting();
    if (shouldReviveLiveWsOnForeground(this.pageActive, this.pageDisposed, rid, alive)) {
      this.connectLiveWs(rid);
    }
  }

  private isStillTopDestination(): boolean {
    if (this.ownStackIndex < 0) {
      return false;
    }
    const names: string[] = this.stack.getAllPathName();
    return names.length === this.ownStackIndex + 1 && names[this.ownStackIndex] === 'player';
  }

  private isSystemPipInFlight(): boolean {
    return this.pipCtrl.isInFlight();
  }

  private syncAutoSystemPiP(): void {
    this.pipCtrl.syncAuto();
  }

  private reconcileForegroundLayout(refreshWindowForce: boolean): void {
    const bgNow: boolean = this.appInBackground || AvPlayerController.isAppInBackground();
    if (!this.pageActive || this.pageDisposed || this.popCommitted || bgNow) {
      return;
    }
    Adaptive.refreshFromWindow(refreshWindowForce);
    const pipNow: boolean = this.exitingToMiniWindow || this.isSystemPipInFlight();
    if (!pipNow) {
      this.reconcileFoldOrientation(true);
    }
    const fgCfg: AppSettings = PrefsStore.settings();
    const isPortLive: boolean = this.isEffectivePortraitLiveForOrientation();
    const wNow: number = Adaptive.currentWidthVp() > 0 ? Adaptive.currentWidthVp() : this.winWidthVp;
    const hNow: number = Adaptive.currentHeightVp() > 0 ? Adaptive.currentHeightVp() : this.winHeightVp;
    const fgAct: PlayerForegroundPipReconcileAction = resolvePlayerForegroundPipReconcile({
      pageActive: this.pageActive, pageDisposed: this.pageDisposed,
      appBackgrounded: bgNow, pipInFlight: pipNow, popCommitted: this.popCommitted,
      hasBlockingModal: this.hasBlockingModalForAutoRotate(),
      winW: wNow, winH: hNow, isFullscreen: this.isFullscreen,
      isLargeScreen: SafeArea.isLargeScreenFormFactor(), isMultiWindow: SafeArea.isCurrentMultiWindow(),
      isPortraitVideo: isPortLive, autoRotatePlayer: fgCfg.autoRotatePlayer,
      pendingExitFullscreenOnFgReturn: false, isPlaying: this.isPlaying
    });
    if (fgAct === 'enter_fullscreen_preserve') {
      this.pendingManualOrient = '';
      this.autoRotateSuppressUntil = 0;
      this.lastWinLandscape = true;
      this.applyFullscreenState(true, true, false, false);
    } else if (fgAct === 'restore_portrait_policy') {
      void SafeArea.syncPlayerAutoRotatePolicy(fgCfg.autoRotatePlayer, false, isPortLive);
    } else if (fgAct === 'sync_fullscreen_chrome') {
      if (wNow > 0 && hNow > 0) {
        this.lastWinLandscape = wNow > hNow;
      }
      SafeArea.syncWindowBackground('#000000', false);
      SafeArea.syncImmersiveBarsNow();
      SafeArea.refreshCutout();
      void SafeArea.syncLandscapeMultiWindowForPlayer(true, this.resolveEffectivePortraitFs(false, true));
    } else if (!pipNow) {
      void SafeArea.syncPlayerAutoRotatePolicy(fgCfg.autoRotatePlayer, this.isFullscreen, isPortLive);
      void SafeArea.syncLandscapeMultiWindowForPlayer(this.isFullscreen, this.resolveEffectivePortraitFs(false, this.isFullscreen));
      this.syncAutoFullscreenFromWindow(true);
    }
  }

  private onAppForegroundResume(): void {
    if (!this.pageActive || this.pageDisposed || this.exitingToMiniWindow || this.popCommitted) {
      return;
    }
    this.resetTransientGestureState();
    this.ensureLiveWsAliveOnResume();
    refreshSystemAiHdrOnForeground(PrefsStore.settings().sdrFullColorMode);
    this.bgListenCtrl.restoreVideoOnForegroundIfNeeded();
    this.syncColorDisplayState();
    const fgPipAction: SystemPipForegroundAction = this.pipCtrl.onForegroundResume();
    if (this.avCtrl !== null) {
      const liveSid: string = this.queryLiveSurfaceId();
      const effectivePlaying: boolean = this.avCtrl.isEffectiveUiPlaying();
      this.isPlaying = effectivePlaying;
      this.pipCtrl.setPlayingForDanmaku(effectivePlaying);
      if (!effectivePlaying) {
        this.isBuffering = false;
      }
      this.avCtrl.reconcileUiStateNow();
      void this.avCtrl.handleForegroundReturn(liveSid);
    }
    SafeArea.syncWindowBackground(this.isFullscreen ? '#000000' : this.livePanelSurfaceBg(), false);
    this.reconcileForegroundLayout(false);
    this.syncLiveStatusBarHiddenScope();
    SafeArea.syncImmersiveBarsNow();
    if (fgPipAction === 'none') {
      this.syncGravitySensorWatch();
      this.syncAutoSystemPiP();
    }
    this.syncStageDimensions();
    if (!this.isFullscreen && !this.isFullscreenTransitionBusy()) {
      this.refreshLivePanelMetrics(false);
    }
    this.colorHost.setPausedIfActive(this.audioOnlyMode);
    if (this.colorHost.wantWideGamut()) {
      SafeArea.enterWideGamut(this.wideGamutToken);
    }
    this.syncKeepScreenOn(true);
    this.syncFsStatusTimer();
    this.volCtrl.scheduleWarmup(220);
  }

  private shouldSingleTapLiveStageStartPlaybackNow(): boolean {
    return shouldSingleTapStageStartPlayback({
      awaitingManualStart: this.awaitingManualStart,
      screenLocked: this.screenLocked,
      isUiPlaying: this.isPlaying,
      playError: this.playError
    });
  }

  private handleLiveUserPlayPause(): void {
    if (this.avCtrl === null) {
      return;
    }
    const wantPlay: boolean = !this.isPlaying;
    if (wantPlay) {
      AudioPlayerManager.shared().pauseForVideoPlayerEntry();
      const wasAwaitingManualStart: boolean = this.awaitingManualStart;
      const manualStartCtrl: ManualStartControlsOutcome = resolveControlsOutcomeOnManualStart(
        wasAwaitingManualStart,
        PrefsStore.settings().showControlsOnAutoPlay,
        this.controlsVisible
      );
      this.awaitingManualStart = false;
      this.manualStartRequestedSeq = this.sessionSeq;
      this.playError = '';
      if (manualStartCtrl.shouldHideControls) {
        this.sessionScope.cancelPage('live_hide_ctrl');
        this.clearFsControlsRevealTimer();
        if (this.controlsVisible) {
          this.controlsVisible = false;
          this.syncFsStatusTimer();
        }
      }
      const loadInFlight: boolean = this.liveLoadInFlightSeq === this.sessionSeq;
      const nativeAccepted: boolean = loadInFlight ? this.avCtrl.promoteToAutoPlay() : this.avCtrl.play();
      const action: ManualPlayDispatchAction = resolveManualPlayDispatchAction(loadInFlight, nativeAccepted);
      if (action === 'promote_inflight_load') {
        this.isBuffering = true;
        if (manualStartCtrl.shouldScheduleAutoHide) {
          this.scheduleHideControls();
        }
      } else if (action === 'adopt_playing') {
        if (!this.isPlaying && !this.firstFrameReady && !this.audioOnlyMode) {
          this.isBuffering = true;
        }
        if (manualStartCtrl.shouldScheduleAutoHide) {
          this.scheduleHideControls();
        }
      } else if (action === 'reload_with_force_autoplay') {
        const rid: number = this.currentRoomId();
        if (rid > 0) {
          void this.startLivePlayback(rid, true, true, true);
        }
      }
    } else {
      this.awaitingManualStart = false;
      this.isPlaying = false;
      this.isBuffering = false;
      this.avCtrl.pause();
      this.pipCtrl.setPlayingForDanmaku(false);
      this.syncAutoSystemPiP();
    }
  }

  private syncColorDisplayState(): void {
    const outcome: ColorStageSyncOutcome = this.colorHost.syncPlan({
      rawMode: PrefsStore.settings().sdrFullColorMode,
      nativeHdrActive: this.avCtrl !== null && this.avCtrl.isHdrActive(),
      vrActive: false,
      audioOnly: this.audioOnlyMode,
      videoW: this.videoW,
      videoH: this.videoH,
      directSurfaceId: this.surfaceId,
      avCtrl: this.avCtrl,
      teardownStandbyPipOnNonDirect: true
    });
    if (outcome.planChanged) {
      this.colorPlan = outcome.plan;
    }
    if (outcome.surfaceKindChanged) {
      this.syncAutoSystemPiP();
    }
    if (outcome.plan.wantWideGamut && this.pageActive && !this.pageDisposed) {
      SafeArea.enterWideGamut(this.wideGamutToken);
    } else {
      SafeArea.leaveWideGamut(this.wideGamutToken);
    }
  }

  private handleColorPipelineFallback(kind: 'vpe'): void {
    if (this.pageDisposed) {
      return;
    }
    this.colorHost.markFailed(kind);
    this.syncColorDisplayState();
    Toast.playerInfo(formatSdrColorFallbackToast(kind, this.colorPlan.effectiveMode));
  }

  private applySdrFullColorMode(mode: string): void {
    const normalized: string = normalizeSdrFullColorMode(mode);
    Haptics.tick();
    const caps: SdrColorCapabilities = getSdrColorCapabilities();
    if (!isSdrColorModeSelectable(normalized, caps)) {
      Toast.playerInfo(sdrColorModeUnavailableReason(normalized, caps));
      return;
    }
    this.colorHost.resetFailures();
    const nextCfg: AppSettings = PrefsStore.settings();
    nextCfg.sdrFullColorMode = normalized;
    PrefsStore.saveSettings(nextCfg);
    if (normalized !== SDR_FULL_COLOR_OFF) {
      void probeSystemAiHdrEnabled(true);
    }
    this.syncColorDisplayState();
    Toast.playerInfo(formatSdrColorApplyToast(normalized, this.colorPlan.effectiveMode,
      this.colorPlan.effectiveMode === 'native_hdr'));
  }

  private onKeepScreenOnDepChange(): void {
    this.syncKeepScreenOn(false);
  }

  private syncKeepScreenOn(force: boolean = false): void {
    const wantOn: boolean = liveShouldKeepScreenOn({
      keepScreenOnEnabled: PrefsStore.settings().keepScreenOn,
      pageDisposed: this.pageDisposed,
      pageActive: this.pageActive,
      appBackgrounded: this.appInBackground,
      audioOnlyMode: this.audioOnlyMode,
      playError: this.playError,
      isPlaying: this.isPlaying,
      isBuffering: this.isBuffering,
      isFullscreen: this.isFullscreen
    });
    if (wantOn) {
      SafeArea.enterKeepScreenOn(this.keepScreenOnToken, force);
    } else {
      SafeArea.leaveKeepScreenOn(this.keepScreenOnToken, force);
    }
  }

  private fsStatusFlags(): FsStatusItemFlags {
    const cfg: AppSettings = PrefsStore.settings();
    return fsStatusResolveFlags(cfg.fullscreenClockShowTime, cfg.fullscreenClockShowBattery, cfg.fullscreenClockShowNetwork);
  }

  private liveLayout(): PlayerControlLayoutConfig {
    return this.playbackRev >= 0 ? PrefsStore.settings().playerLayout : PrefsStore.settings().playerLayout;
  }

  private lm(): LiveControlMetrics {
    return resolveLiveControlMetrics(this.liveLayout(), this.isFullscreen);
  }

  private lBg(legacyBg: string = '#66000000'): ResourceColor {
    return this.lm().minimalChrome ? Color.Transparent : legacyBg;
  }

  private lSymSh(): ShadowOptions {
    return this.lm().minimalChrome ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow();
  }

  private lTxtSh(): ShadowOptions {
    return this.lm().minimalChrome ? Mat.videoMinimalTextShadow() : Mat.videoNoShadow();
  }

  private liveFullscreenClockMode(): string {
    return this.playbackRev >= 0 ? normalizeFullscreenClockMode(PrefsStore.settings().fullscreenClockMode) : 'off';
  }

  private fsClockFloatingPosition(): Edges {
    const layout: PlayerControlLayoutConfig = this.playbackRev >= 0
      ? PrefsStore.settings().playerLayout
      : PrefsStore.settings().playerLayout;
    const isLandscape: boolean = this.isLandscapeFullscreen();
    const raw: FsClockCornerEdges = geoLiveFsClockFloatingEdges({
      vp: this.viewportSnapshot(),
      foldable: SafeArea.isFoldableDevice(),
      cutout: parseCutoutSnapshot(this.cutoutBoundsVp),
      itemCount: fsStatusItemCount(this.fsStatusFlags()),
      wideBar: isLandscape,
      corner: layout.fsClockFloatPos,
      controlsVisible: this.controlsVisible && !this.screenLocked,
      liveTopPadVp: resolveLiveFsTopPad(true, isLandscape, this.topInset, layout),
      edgePadVp: resolveFsClockFloatEdgePad(isLandscape, layout),
      baseSideVp: isLandscape ? resolveFsTopSidePad(true, layout) : 12,
      bottomInsetVp: this.bottomInset,
      topBarHeightVp: this.lm().btnSize
    });
    const out: Edges = {};
    if (raw.top !== undefined) {
      out.top = raw.top;
    }
    if (raw.bottom !== undefined) {
      out.bottom = raw.bottom;
    }
    if (raw.left !== undefined) {
      out.left = raw.left;
    }
    if (raw.right !== undefined) {
      out.right = raw.right;
    }
    return out;
  }

  private setLiveFullscreenClockMode(mode: string): void {
    const normalized: string = normalizeFullscreenClockMode(mode);
    const cfg: AppSettings = PrefsStore.settings();
    if (normalizeFullscreenClockMode(cfg.fullscreenClockMode) === normalized) {
      return;
    }
    Haptics.tick();
    cfg.fullscreenClockMode = normalized;
    PrefsStore.saveSettings(cfg);
    this.syncFsStatusTimer();
    const flags: FsStatusItemFlags = this.fsStatusFlags();
    const desc: string = fullscreenStatusItemsSummary(flags.time, flags.battery, flags.network);
    if (normalized === 'always') {
      Toast.playerOk('已开启全屏常驻显示（' + desc + '）');
    } else if (normalized === 'controls_only') {
      Toast.playerOk('已开启全屏控条显示（' + desc + '）');
    } else {
      Toast.playerOk('已关闭全屏状态信息显示');
    }
  }

  private toggleLiveFullscreenStatusItem(item: 'time' | 'battery' | 'network'): void {
    const flags: FsStatusItemFlags = this.fsStatusFlags();
    let nextTime: boolean = flags.time;
    let nextBat: boolean = flags.battery;
    let nextNet: boolean = flags.network;
    if (item === 'time') {
      nextTime = !flags.time;
    } else if (item === 'battery') {
      nextBat = !flags.battery;
    } else {
      nextNet = !flags.network;
    }
    if (!nextTime && !nextBat && !nextNet) {
      Haptics.tick();
      Toast.info('至少保留一项显示内容，如需隐藏请选择「关闭」');
      return;
    }
    Haptics.tick();
    const cfg: AppSettings = PrefsStore.settings();
    cfg.fullscreenClockShowTime = nextTime;
    cfg.fullscreenClockShowBattery = nextBat;
    cfg.fullscreenClockShowNetwork = nextNet;
    PrefsStore.saveSettings(cfg);
    this.syncFsStatusTimer();
    Toast.playerOk('已更新全屏显示：' + fullscreenStatusItemsSummary(nextTime, nextBat, nextNet));
  }

  private setLiveFullscreenStatusSide(side: 'top_right' | 'top_left'): void {
    Haptics.tick();
    const cfg: AppSettings = PrefsStore.settings();
    cfg.playerLayout = applyFsStatusQuickSide(cfg.playerLayout, side);
    PrefsStore.saveSettings(cfg);
    Toast.playerOk(side === 'top_left'
      ? '已将全屏时间与状态切至左上角'
      : '已恢复全屏时间与状态在右上角显示');
  }

  /** 直播弹幕画布安全顶距（平板横屏全屏 / 宽屏分栏 / 竖屏全屏避让状态栏与顶部摄像头刘海/挖孔） */
  private danmakuTopSafePad(): number {
    return geoDanmakuTopSafePad({
      vp: this.viewportSnapshot(),
      cutout: parseCutoutSnapshot(this.cutoutBoundsVp)
    });
  }

  /** 直播顶栏控件可见时的弹幕画布顶部动态避让高度（vp），防密集弹幕与顶栏工具重叠 */
  private danmakuTopControlsAvoidVp(): number {
    return resolveLiveDanmakuTopControlsAvoid({
      enabled: this.dmPrefs.avoidTopControls,
      controlsVisible: this.controlsVisible && !this.screenLocked,
      stageH: this.effectiveStageH(),
      danmakuTopSafePadVp: this.danmakuTopSafePad(),
      topBarPadTopVp: this.liveTopControlsBarPadTop(),
      topBarBtnSizeVp: this.lm().btnSize
    });
  }

  private danmakuBottomAvoidVp(): number {
    return resolveLiveDanmakuBottomAvoid(
      this.controlsVisible && !this.screenLocked,
      this.isFullscreen || this.isWideSplitLayout(),
      this.isLandscapeFullscreen(),
      this.bottomInset,
      this.lm().btnSize
    );
  }

  private syncFsStatusTimer(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const enabled: boolean = this.isFullscreen && cfg.fullscreenClockMode !== 'off';
    const shouldRun: boolean = fsStatusShouldRunTimer({
      mode: cfg.fullscreenClockMode,
      isFullscreen: this.isFullscreen,
      pageDisposed: this.pageDisposed,
      pageActive: this.pageActive,
      appBackgrounded: AvPlayerController.isAppInBackground(),
      controlsVisible: this.controlsVisible,
      screenLocked: this.screenLocked,
      videoCollapsedActive: false
    });
    const flags: FsStatusItemFlags = this.fsStatusFlags();
    this.fsStatusModel.sync(flags, enabled, shouldRun, false);
  }

  private showHudTip(text: string, autoHideMs: number = 950): void {
    this.hideZoomHudNow();
    this.hudLabel = text;
    this.hudVisible = true;
    if (autoHideMs > 0) {
      this.scheduleHideHudTip(autoHideMs);
    } else {
      this.sessionScope.cancelPage('live_hud');
    }
  }

  private scheduleHideHudTip(delayMs: number = 650): void {
    this.sessionScope.schedulePage('live_hud', delayMs, () => {
      if (!this.pageDisposed) {
        this.hudVisible = false;
      }
    });
  }

  private scheduleHideControls(): void {
    this.sessionScope.cancelPage('live_hide_ctrl');
    if (!this.controlsVisible || !this.isPlaying) {
      return;
    }
    const delayMs: number = this.screenLocked
      ? 3200
      : (PrefsStore.settings().extendControlsDuration ? 12000 : 4500);
    this.sessionScope.schedulePage('live_hide_ctrl', delayMs, () => {
      if (!this.pageDisposed && this.isPlaying && !this.hasAnySheetOpen()) {
        this.controlsVisible = false;
        this.syncFsStatusTimer();
      }
    });
  }

  private toggleScreenLock(): void {
    this.resetTransientGestureState();
    this.brightHaptics.reset();
    this.volCtrl.resetGestureHaptics();
    Haptics.toggle(!this.screenLocked);
    this.screenLocked = !this.screenLocked;
    this.controlsVisible = true;
    const cfg: AppSettings = PrefsStore.settings();
    if (this.isFullscreen) {
      void SafeArea.setPlayerScreenLockOrientation(
        this.screenLocked,
        cfg.autoRotatePlayer,
        this.isPortraitFullscreen()
      );
    }
    if (!this.screenLocked) {
      this.gravitySuppressedTarget = this.isFullscreen && !this.isPortraitFullscreen() ? 'portrait' : '';
      SafeArea.resetGravityStableState(this.playerOrientToken);
    }
    this.showHudTip(this.screenLocked ? '已锁定画面' : '已解锁画面');
    this.scheduleHideControls();
  }

  private hasAnySheetOpen(): boolean {
    return this.qualitySheetOpen || this.moreSheetOpen || this.sleepTimerSheetOpen ||
      this.dmSettingsSheetOpen || this.dmComposeSheetOpen || this.medalSheetOpen ||
      this.giftSheetOpen || this.castSheetOpen || this.layoutAdjustOpen;
  }

  private hasBlockingModalForAutoRotate(): boolean {
    const openImg: string | undefined = AppStorage.get<string>('bigImg');
    if (openImg !== undefined && openImg !== '') {
      return true;
    }
    return this.hasAnySheetOpen() || this.sessionScope.hasPageTimer('live_sheet_handoff');
  }

  private reconcileAfterBlockingModalClosed(): void {
    if (this.pageDisposed || !this.pageActive || this.exitingToMiniWindow || this.popCommitted ||
      this.appInBackground || AvPlayerController.isAppInBackground()) {
      return;
    }
    if (this.hasBlockingModalForAutoRotate()) {
      return;
    }
    SafeArea.resetGravityStableState(this.playerOrientToken);
    const decision: PlayerModalCloseAutoFsDecision = resolvePlayerAutoFullscreenAfterModalClose({
      winW: this.winWidthVp,
      winH: this.winHeightVp,
      nowMs: Date.now(),
      isFullscreen: this.isFullscreen,
      screenLocked: this.screenLocked,
      isLargeScreen: SafeArea.isLargeScreenFormFactor(),
      canAutoRotate: this.canAutoRotateFullscreen(),
      hasBlockingModal: false,
      isPortraitFsPreferred: this.resolveEffectivePortraitFs(false, true),
      modalBlockedOrientFlip: this.modalBlockedOrientFlip,
      lastWinLandscape: this.lastWinLandscape,
      pendingManualOrient: this.pendingManualOrient,
      autoRotateSuppressUntil: this.autoRotateSuppressUntil,
      foldTransitionSuppressUntil: this.foldTransitionSuppressUntil
    });
    if (decision.clearModalBlockedFlip) {
      this.modalBlockedOrientFlip = false;
    }
    this.lastWinLandscape = decision.nextLastWinLandscape;
    if (decision.action === 'enter') {
      this.applyFullscreenState(true, true, false, false);
    } else if (decision.action === 'exit') {
      this.applyFullscreenState(false, true, false, false);
    }
  }

  private syncAutoRotatePrefsState(cfg: AppSettings): void {
    const nextMode: string = resolveAutoRotateMode(cfg);
    if (this.autoRotateMode !== nextMode) {
      this.autoRotateMode = nextMode;
    }
    if (this.autoRotateLargeScreenFs !== cfg.autoRotateLargeScreenFullscreen) {
      this.autoRotateLargeScreenFs = cfg.autoRotateLargeScreenFullscreen;
    }
  }

  private resolveEffectivePortraitFs(fromRotation: boolean, targetFullscreen: boolean): boolean {
    return playerResolveEffectivePortraitFs({
      fromRotation: fromRotation,
      targetFullscreen: targetFullscreen,
      sessionOverride: 'none',
      cfgFullscreenOrientation: PrefsStore.settings().fullscreenOrientation,
      isPortraitVideo: geoIsPortraitVideo(this.videoW, this.videoH)
    });
  }

  private isEffectivePortraitLiveForOrientation(): boolean {
    return shouldHoldPortraitForPlayerRotationPolicy(
      PrefsStore.settings().lockNonPlayerPortrait,
      geoIsPortraitVideo(this.videoW, this.videoH),
      this.isFullscreen,
      this.videoW,
      this.videoH
    );
  }

  private canAutoRotateFullscreen(): boolean {
    const cfg: AppSettings = PrefsStore.settings();
    return playerCanAutoRotateFullscreen({
      autoRotatePlayer: cfg.autoRotatePlayer,
      isPortraitVideo: this.isEffectivePortraitLiveForOrientation(),
      isMultiWindow: SafeArea.isCurrentMultiWindow(),
      isLargeScreen: SafeArea.isLargeScreenFormFactor(),
      autoRotateLargeScreenFullscreen: cfg.autoRotateLargeScreenFullscreen
    });
  }

  private setAutoRotateMode(mode: string): void {
    Haptics.tick();
    const cfg: AppSettings = PrefsStore.settings();
    const patch: PlayerAutoRotateModePatch = resolveAutoRotateModePatch(mode, cfg.autoRotateIgnoreSysLock);
    cfg.autoRotatePlayer = patch.autoRotatePlayer;
    cfg.autoRotateIgnoreSysLock = patch.autoRotateIgnoreSysLock;
    this.autoRotateMode = patch.resolvedMode;
    this.gravitySuppressedTarget = '';
    PrefsStore.saveSettings(cfg);
    void SafeArea.syncPlayerAutoRotatePolicy(
      cfg.autoRotatePlayer,
      this.isFullscreen,
      this.isEffectivePortraitLiveForOrientation()
    );
    this.syncGravitySensorWatch();
    SafeArea.resetGravityStableState(this.playerOrientToken);
    Toast.playerInfo('横屏自动全屏：' + autoRotateModeLabel(this.autoRotateMode));
  }

  private toggleAutoRotateLargeScreenFs(): void {
    Haptics.tick();
    const cfg: AppSettings = PrefsStore.settings();
    cfg.autoRotateLargeScreenFullscreen = !cfg.autoRotateLargeScreenFullscreen;
    if (cfg.autoRotateLargeScreenFullscreen && !cfg.autoRotatePlayer) {
      cfg.autoRotatePlayer = true;
    }
    this.syncAutoRotatePrefsState(cfg);
    this.gravitySuppressedTarget = '';
    PrefsStore.saveSettings(cfg);
    this.syncGravitySensorWatch();
    SafeArea.resetGravityStableState(this.playerOrientToken);
    Toast.playerInfo(cfg.autoRotateLargeScreenFullscreen
      ? '大屏/折叠屏展开态：横置旋转自动全屏已开启'
      : '大屏/折叠屏展开态：已恢复横屏左右分栏');
  }

  private syncGravitySensorWatch(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const shouldWatch: boolean = playerShouldWatchGravityRotation({
      pageActive: this.pageActive,
      pageDisposed: this.pageDisposed,
      appBackgrounded: this.appInBackground || AvPlayerController.isAppInBackground(),
      exitingOrPip: this.exitingToMiniWindow || this.isSystemPipInFlight(),
      popCommitted: this.popCommitted,
      autoRotateIgnoreSysLock: cfg.autoRotateIgnoreSysLock,
      canAutoRotate: this.canAutoRotateFullscreen()
    });
    if (shouldWatch) {
      SafeArea.startGravityRotationWatch(this.playerOrientToken, (orient: DeviceGravityOrient) => {
        this.handleGravityOrientation(orient);
      });
    } else {
      SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    }
  }

  private handleGravityOrientation(orient: DeviceGravityOrient): void {
    if (!this.pageActive || this.pageDisposed || this.appInBackground ||
      AvPlayerController.isAppInBackground() || this.exitingToMiniWindow ||
      this.isSystemPipInFlight() || this.popCommitted) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const decision: PlayerGravityAutoFsDecision = resolvePlayerGravityAutoFullscreen({
      orient: orient,
      nowMs: Date.now(),
      autoRotateIgnoreSysLock: cfg.autoRotateIgnoreSysLock,
      canAutoRotate: this.canAutoRotateFullscreen(),
      isFullscreen: this.isFullscreen,
      screenLocked: this.screenLocked,
      isPortraitFullscreen: this.isPortraitFullscreen(),
      isSystemRotationLocked: SafeArea.isSystemRotationLocked(),
      hasBlockingModal: this.hasBlockingModalForAutoRotate(),
      gravitySuppressedTarget: this.gravitySuppressedTarget,
      autoRotateSuppressUntil: this.autoRotateSuppressUntil,
      foldTransitionSuppressUntil: this.foldTransitionSuppressUntil
    });
    this.gravitySuppressedTarget = decision.nextGravitySuppressedTarget;
    if (decision.action === 'stop_watch') {
      SafeArea.stopGravityRotationWatch(this.playerOrientToken);
      return;
    }
    if (decision.action === 'enter') {
      this.applyFullscreenState(true, true, true, decision.landscapeInverted);
    } else if (decision.action === 'exit') {
      this.applyFullscreenState(false, true, true, false);
    } else if (decision.action === 'set_landscape_side') {
      void SafeArea.setLandscapeSide(decision.landscapeInverted, cfg.autoRotateLargeScreenFullscreen);
    }
  }

  private reconcileFoldOrientation(fromLifecycle: boolean): void {
    const nowLarge: boolean = SafeArea.isLargeScreenFormFactor();
    const nowMode: number = AppStorage.get<number>('foldDisplayMode') ?? 0;
    const nowFold: string = AppStorage.get<string>('foldState') ?? 'folded';
    const largeChanged: boolean = nowLarge !== this.lastLargeScreen;
    const modeChanged: boolean = nowMode > 0 && this.lastFoldDisplayMode > 0 && nowMode !== this.lastFoldDisplayMode;
    const foldChanged: boolean = nowFold !== this.lastFoldState;

    this.lastLargeScreen = nowLarge;
    if (nowMode > 0) {
      this.lastFoldDisplayMode = nowMode;
    }
    this.lastFoldState = nowFold;

    const shouldFlushDeferred: boolean = this.pendingFoldModeReconcile &&
      (nowLarge || nowFold === 'expanded' || nowFold === 'folded');
    if (!largeChanged && !modeChanged && !foldChanged && !shouldFlushDeferred) {
      return;
    }
    if (!fromLifecycle) {
      this.foldTransitionSuppressUntil = Date.now() + AUTO_ROTATE_FOLD_SUPPRESS_MS;
    }
    if (this.winWidthVp > 0 && this.winHeightVp > 0) {
      this.lastWinLandscape = this.winWidthVp > this.winHeightVp;
    }
    if (modeChanged && !largeChanged && nowMode === 1 && !nowLarge && nowFold !== 'expanded') {
      this.pendingFoldModeReconcile = true;
      return;
    }
    this.pendingFoldModeReconcile = false;

    const cfg: AppSettings = PrefsStore.settings();
    const isPortFs: boolean = this.resolveEffectivePortraitFs(false, this.isFullscreen);
    if (nowLarge) {
      this.pendingManualOrient = '';
      this.autoRotateSuppressUntil = 0;
    } else if (this.isFullscreen) {
      this.pendingManualOrient = isPortFs ? 'portrait' : 'landscape';
      this.autoRotateSuppressUntil = Date.now() + AUTO_ROTATE_FOLD_SUPPRESS_MS;
    } else {
      this.pendingManualOrient = '';
    }
    void SafeArea.reconcilePlayerOrientationOnFoldChange(
      this.isFullscreen,
      isPortFs,
      cfg.autoRotatePlayer,
      this.screenLocked
    );
    this.syncGravitySensorWatch();
  }

  private clearFsControlsRevealTimer(): void {
    this.sessionScope.cancelPage('live_fs_controls_reveal');
  }

  private scheduleFsControlsReveal(delayMs: number): void {
    this.sessionScope.schedulePage('live_fs_controls_reveal', delayMs, () => {
      if (this.pageDisposed || !this.pageActive || this.pendingEnterFsToLandscape || this.pendingExitFsToPortrait) {
        return;
      }
      this.controlsVisible = true;
      this.syncFsStatusTimer();
      this.scheduleHideControls();
    });
  }

  private clearPendingEnterFullscreen(): void {
    this.pendingEnterFsToLandscape = false;
    this.sessionScope.cancelPage('live_fs_pending_enter');
  }

  private clearPendingExitFullscreen(): void {
    this.pendingExitFsToPortrait = false;
    this.sessionScope.cancelPage('live_fs_pending_exit');
  }

  private clearPendingFullscreenTimers(): void {
    this.clearPendingEnterFullscreen();
    this.clearPendingExitFullscreen();
    this.clearFsControlsRevealTimer();
  }

  private clearOrientationTransitionTimer(): void {
    this.isOrientationTransitioning = false;
    Motion.endTransitionPriority('live_player_fs');
    this.sessionScope.cancelPage('live_fs_orient_settle');
  }

  private beginOrientationTransition(durationMs: number = 380): void {
    this.isOrientationTransitioning = true;
    Motion.beginTransitionPriority('live_player_fs', durationMs + 160);
    this.sessionScope.schedulePage('live_fs_orient_settle', durationMs, () => {
      this.isOrientationTransitioning = false;
      Motion.endTransitionPriority('live_player_fs');
      if (!this.pageDisposed) {
        this.syncStageDimensions();
        if (!this.isFullscreen && !this.pendingEnterFsToLandscape && !this.pendingExitFsToPortrait) {
          this.refreshLivePanelMetrics(false);
        }
        this.pipCtrl.flushDeferredAfterTransition();
      }
    });
  }

  private finishPendingEnterFullscreen(): void {
    if (!this.pendingEnterFsToLandscape) {
      return;
    }
    this.clearPendingEnterFullscreen();
    if (this.pageDisposed || this.isFullscreen) {
      return;
    }
    Adaptive.refreshFromWindow(false);
    this.beginOrientationTransition(280);
    this.modalBlockedOrientFlip = false;
    this.pendingManualOrient = '';
    this.autoRotateSuppressUntil = 0;
    const effW: number = Adaptive.currentWidthVp();
    const effH: number = Adaptive.currentHeightVp();
    if (effW > 0 && effH > 0) {
      this.lastWinLandscape = effW > effH;
    }
    this.isFullscreen = true;
    this.syncStageDimensions();
    AppStorage.setOrCreate('playerFullscreenActive', true);
    SafeArea.refreshCutout();
    this.syncKeepScreenOn(false);
    this.syncFsStatusTimer();
    this.scheduleFsControlsReveal(220);
  }

  private tryAbortPendingExitFsInBg(): boolean {
    if (!this.pendingExitFsToPortrait) {
      return false;
    }
    Adaptive.refreshFromWindow(false);
    const wNow: number = Adaptive.currentWidthVp() > 0 ? Adaptive.currentWidthVp() : this.winWidthVp;
    const hNow: number = Adaptive.currentHeightVp() > 0 ? Adaptive.currentHeightVp() : this.winHeightVp;
    const act: PlayerPendingExitTimeoutAction = resolvePlayerPendingExitTimeoutAction({
      winW: wNow, winH: hNow,
      inBackgroundOrPip: this.appInBackground || AvPlayerController.isAppInBackground() ||
        this.exitingToMiniWindow || this.isSystemPipInFlight(),
      isLargeScreen: SafeArea.isLargeScreenFormFactor(), isMultiWindow: SafeArea.isCurrentMultiWindow(),
      pendingPopToStory: false
    });
    if (act !== 'abort_keep_fullscreen') {
      return false;
    }
    this.clearPendingExitFullscreen();
    this.pendingManualOrient = '';
    this.autoRotateSuppressUntil = 0;
    this.lastWinLandscape = wNow > hNow;
    if (!this.pageDisposed && this.isFullscreen) {
      void SafeArea.setFullscreenPlayer(true, this.resolveEffectivePortraitFs(false, true), true, PrefsStore.settings().autoRotatePlayer);
    }
    return true;
  }

  private finishPendingExitFullscreen(fromTimeout: boolean = false): void {
    if (!this.pendingExitFsToPortrait) {
      return;
    }
    if (fromTimeout && this.tryAbortPendingExitFsInBg()) {
      return;
    }
    this.clearPendingExitFullscreen();
    if (this.pageDisposed || !this.isFullscreen) {
      return;
    }
    Adaptive.refreshFromWindow(false);
    this.beginOrientationTransition(280);
    this.modalBlockedOrientFlip = false;
    this.pendingManualOrient = '';
    this.autoRotateSuppressUntil = 0;
    const effW: number = Adaptive.currentWidthVp();
    const effH: number = Adaptive.currentHeightVp();
    if (effW > 0 && effH > 0) {
      this.lastWinLandscape = effW > effH;
    }
    this.isFullscreen = false;
    this.screenLocked = false;
    this.layoutAdjustOpen = false;
    this.resetVideoZoom(false);
    this.syncStageDimensions();
    AppStorage.setOrCreate('playerFullscreenActive', false);
    this.refreshLivePanelMetrics(true);
    this.flushLiveDanmakuBatch();
    this.syncKeepScreenOn(false);
    this.syncFsStatusTimer();
    this.scheduleFsControlsReveal(220);
  }

  private syncAutoFullscreenFromWindow(isInitial: boolean): void {
    if (!this.pageActive || this.pageDisposed || this.exitingToMiniWindow || this.isSystemPipInFlight() ||
      this.popCommitted || this.appInBackground || AvPlayerController.isAppInBackground()) {
      return;
    }
    const decision: PlayerWindowAutoFsDecision = resolvePlayerWindowAutoFullscreen({
      winW: this.winWidthVp,
      winH: this.winHeightVp,
      isInitial: isInitial,
      nowMs: Date.now(),
      isFullscreen: this.isFullscreen,
      screenLocked: this.screenLocked,
      isLargeScreen: SafeArea.isLargeScreenFormFactor(),
      canAutoRotate: this.canAutoRotateFullscreen(),
      hasBlockingModal: this.hasBlockingModalForAutoRotate(),
      lastWinLandscape: this.lastWinLandscape,
      pendingManualOrient: this.pendingManualOrient,
      autoRotateSuppressUntil: this.autoRotateSuppressUntil,
      foldTransitionSuppressUntil: this.foldTransitionSuppressUntil
    });
    this.lastWinLandscape = decision.nextLastWinLandscape;
    this.pendingManualOrient = decision.nextPendingManualOrient;
    this.autoRotateSuppressUntil = decision.nextAutoRotateSuppressUntil;
    if (decision.action === 'enter') {
      this.applyFullscreenState(true, true, false, false);
    } else if (decision.action === 'exit') {
      this.applyFullscreenState(false, true, false, false);
    }
  }

  private toggleControls(): void {
    this.controlsVisible = !this.controlsVisible;
    this.syncFsStatusTimer();
    if (this.controlsVisible) {
      this.scheduleHideControls();
    } else {
      this.sessionScope.cancelPage('live_hide_ctrl');
    }
  }

  private onExternalFreeWindowFsExit(): void {
    if (this.pageDisposed || !this.pageActive || !this.isFullscreen || this.freeWinFsExtExitTick <= 0) {
      return;
    }
    this.applyFullscreenState(false, false);
  }

  private applyFullscreenState(
    targetFullscreen: boolean,
    fromRotation: boolean,
    viaGravity: boolean = false,
    landscapeInverted: boolean = false
  ): void {
    this.clearPendingFullscreenTimers();
    this.modalBlockedOrientFlip = false;
    if (this.isFullscreen === targetFullscreen) {
      return;
    }
    this.resetTransientGestureState();
    this.brightHaptics.reset();
    this.volCtrl.resetGestureHaptics();
    if (this.splitDragStageW > 0) {
      this.splitDragStageW = -1;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const isPortFs: boolean = this.resolveEffectivePortraitFs(fromRotation, targetFullscreen);
    const preserveOrient: boolean = fromRotation && !viaGravity;
    const isLargeNow: boolean = SafeArea.isLargeScreenFormFactor();
    const isMultiWin: boolean = SafeArea.isCurrentMultiWindow();
    const deferMode: PlayerPendingOrientDeferMode = resolvePlayerPendingOrientDeferMode({
      targetFullscreen: targetFullscreen,
      preserveOrientation: preserveOrient,
      isPortraitFullscreen: isPortFs,
      isCurrentlyLandscape: this.winWidthVp > this.winHeightVp,
      willEnterLandscape: SafeArea.willEnterLandscapeOnFullscreen(isPortFs),
      willRestorePortrait: SafeArea.willRestorePortraitOnExitFullscreen()
    });

    // 从竖屏切横屏全屏（含手动点按与重力感应）：待 windowSizeChange 送达横屏尺寸同帧提交全屏态，避免旋转前竖屏闪黑
    if (deferMode === 'wait_landscape') {
      if (!fromRotation) {
        Haptics.tap();
        this.gravitySuppressedTarget = playerResolveManualFsGravitySuppressTarget({
          targetFullscreen: true,
          isLargeScreen: isLargeNow,
          autoRotateLargeScreenFullscreen: cfg.autoRotateLargeScreenFullscreen,
          isMultiWindow: isMultiWin,
          isPortraitFs: isPortFs
        });
      } else if (viaGravity) {
        this.gravitySuppressedTarget = '';
      }
      this.beginOrientationTransition(420);
      this.pendingEnterFsToLandscape = true;
      this.pendingManualOrient = 'landscape';
      this.autoRotateSuppressUntil = Date.now() + AUTO_ROTATE_MANUAL_SUPPRESS_MS;
      this.sessionScope.cancelPage('live_hide_ctrl');
      this.controlsVisible = false;
      void SafeArea.setFullscreenPlayer(true, isPortFs, false, cfg.autoRotatePlayer, landscapeInverted);
      this.sessionScope.schedulePage('live_fs_pending_enter', 700, () => {
        this.finishPendingEnterFullscreen();
      });
      return;
    }

    // 从横屏全屏退出回竖屏（含手动点按与重力感应）：待窗口真正完成旋回竖屏后再展开聊天室，避免横屏先闪出聊天室或 WMS 吞旋转导致横屏残留聊天室
    if (deferMode === 'wait_portrait') {
      if (!fromRotation) {
        Haptics.tap();
        this.gravitySuppressedTarget = playerResolveManualFsGravitySuppressTarget({
          targetFullscreen: false,
          isLargeScreen: isLargeNow,
          autoRotateLargeScreenFullscreen: cfg.autoRotateLargeScreenFullscreen,
          isMultiWindow: isMultiWin,
          isPortraitFs: isPortFs
        });
      } else if (viaGravity) {
        this.gravitySuppressedTarget = '';
      }
      this.beginOrientationTransition(420);
      this.pendingExitFsToPortrait = true;
      this.pendingManualOrient = 'portrait';
      this.autoRotateSuppressUntil = Date.now() + AUTO_ROTATE_MANUAL_SUPPRESS_MS;
      this.screenLocked = false;
      this.sessionScope.cancelPage('live_hide_ctrl');
      this.controlsVisible = false;
      void SafeArea.setFullscreenPlayer(false, isPortFs, false, cfg.autoRotatePlayer, false);
      this.sessionScope.schedulePage('live_fs_pending_exit', 700, () => {
        this.finishPendingExitFullscreen(true);
      });
      return;
    }

    this.beginOrientationTransition(320);
    this.isFullscreen = targetFullscreen;
    if (!targetFullscreen) {
      this.screenLocked = false;
      this.resetVideoZoom(false);
    }
    this.syncStageDimensions();
    AppStorage.setOrCreate('playerFullscreenActive', targetFullscreen);
    if (targetFullscreen) {
      SafeArea.refreshCutout();
    } else {
      this.refreshLivePanelMetrics(true);
      this.flushLiveDanmakuBatch();
    }
    if (!fromRotation) {
      Haptics.tap();
      this.controlsVisible = true;
      this.gravitySuppressedTarget = playerResolveManualFsGravitySuppressTarget({
        targetFullscreen: targetFullscreen,
        isLargeScreen: isLargeNow,
        autoRotateLargeScreenFullscreen: cfg.autoRotateLargeScreenFullscreen,
        isMultiWindow: isMultiWin,
        isPortraitFs: isPortFs
      });
    } else if (viaGravity) {
      this.gravitySuppressedTarget = '';
    }
    if (!targetFullscreen && fromRotation) {
      this.controlsVisible = true;
    }
    if (!preserveOrient) {
      const willForceOrient: boolean = !isMultiWin && (
        !isLargeNow ||
        (targetFullscreen && !isPortFs && !(this.winWidthVp > this.winHeightVp) && !SafeArea.isCurrentNearSquare())
      );
      if (willForceOrient) {
        this.pendingManualOrient = targetFullscreen ? (isPortFs ? 'portrait' : 'landscape') : 'portrait';
        this.autoRotateSuppressUntil = Date.now() + AUTO_ROTATE_MANUAL_SUPPRESS_MS;
      } else {
        this.pendingManualOrient = '';
        this.autoRotateSuppressUntil = 0;
      }
    }
    void SafeArea.setFullscreenPlayer(
      this.isFullscreen,
      isPortFs,
      preserveOrient,
      cfg.autoRotatePlayer,
      landscapeInverted
    );
    this.syncKeepScreenOn(false);
    this.syncFsStatusTimer();
    this.scheduleHideControls();
  }

  private toggleFullscreen(targetFs?: boolean): void {
    const nextFs: boolean = targetFs !== undefined ? targetFs : !this.isFullscreen;
    if (nextFs === this.isFullscreen) {
      return;
    }
    this.applyFullscreenState(nextFs, false, false, false);
  }

  private buildPlayerCallbacks(): PlayerCallbacks {
    return {
      onStateChange: (state: string) => {
        if (this.pageDisposed) {
          return;
        }
        const playing: boolean = state === 'playing';
        this.isPlaying = playing;
        this.pipCtrl.setPlayingForDanmaku(playing);
        if (playing) {
          this.awaitingManualStart = false;
          this.isBuffering = false;
          this.playError = '';
          this.liveEosReconnectCount = 0;
          this.scheduleHideControls();
        }
        this.syncKeepScreenOn();
        this.syncAutoSystemPiP();
      },
      onTimeUpdate: (_timeMs: number) => {},
      onDuration: (_durMs: number) => {},
      onBuffering: (buf: boolean) => {
        if (!this.pageDisposed) {
          this.isBuffering = buf && !this.awaitingManualStart;
          this.syncKeepScreenOn();
        }
      },
      onFirstFrame: () => {
        if (!this.pageDisposed) {
          if (this.isPlaying) {
            this.awaitingManualStart = false;
          }
          this.firstFrameReady = true;
          this.isBuffering = false;
        }
      },
      onHdrStateChange: (_isHdr: boolean) => {
        if (!this.pageDisposed) {
          this.syncColorDisplayState();
        }
      },
      onVideoSize: (w: number, h: number) => {
        if (!this.pageDisposed && w > 0 && h > 0) {
          this.updateLiveVideoDimensions(w, h);
        }
      },
      onCompleted: () => {
        if (this.pageDisposed) {
          return;
        }
        const rid: number = this.currentRoomId();
        if (rid > 0 && this.liveEosReconnectCount < 3) {
          this.liveEosReconnectCount += 1;
          Toast.playerInfo('直播流波动，正在自动重连...');
          void this.startLivePlayback(rid, true, true, true);
        } else {
          this.awaitingManualStart = false;
          this.isPlaying = false;
          this.isBuffering = false;
          this.playError = '直播已结束或连接中断';
          this.controlsVisible = true;
          this.pipCtrl.setPlayingForDanmaku(false);
          this.syncAutoSystemPiP();
        }
      },
      onError: (msg: string) => {
        if (!this.pageDisposed) {
          this.awaitingManualStart = false;
          this.isBuffering = false;
          this.isPlaying = false;
          this.playError = msg !== '' ? msg : '直播加载失败，点击重试';
          this.controlsVisible = true;
          this.pipCtrl.setPlayingForDanmaku(false);
          this.syncAutoSystemPiP();
        }
      },
      onLiveLoudnessGainChange: (gainDb: number) => {
        if (!this.pageDisposed && Math.abs(this.liveLoudnessGainDb - gainDb) >= 0.05) {
          this.liveLoudnessGainDb = gainDb;
        }
      },
      onCastDeviceChange: (state: avSession.ConnectionState, device: avSession.OutputDeviceInfo) => {
        const sess: avSession.AVSession | null = this.avCtrl !== null ? this.avCtrl.getAvSession() : null;
        if (sess !== null) {
          void CastManager.shared().handleSystemOutputDeviceChange(sess, state, device, this.buildCastRequest());
        }
      },
      onRefreshStream: async (_resumeMs: number): Promise<boolean> => {
        const rid: number = this.currentRoomId();
        const ctrl: AvPlayerController | null = this.avCtrl;
        const seq: number = this.sessionSeq;
        if (this.pageDisposed || rid <= 0 || ctrl === null) {
          return false;
        }
        const targetQn: number = this.currentLiveQn > 0 ? this.currentLiveQn : PrefsStore.settings().liveQuality;
        const refreshedInfo: LivePlayInfo = await BiliLiveApi.fetchLivePlayInfo(rid, targetQn);
        if (this.pageDisposed || seq !== this.sessionSeq || this.avCtrl !== ctrl || refreshedInfo.candidates.length === 0) {
          return false;
        }
        if (refreshedInfo.qualities.length > 0) {
          this.liveQualities = refreshedInfo.qualities;
        }
        if (refreshedInfo.currentQn > 0) {
          this.currentLiveQn = refreshedInfo.currentQn;
        }
        const freshUrls: string[] = [];
        for (let i = 0; i < refreshedInfo.candidates.length; i++) {
          freshUrls.push(refreshedInfo.candidates[i].url);
        }
        await ctrl.loadLiveStream(freshUrls, true, true);
        return true;
      }
    };
  }

  private commitLiveDanmakus(next: LiveDanmakuMsg[]): void {
    this.liveDanmakus = next;
    this.liveDanmakuRev = this.livePanelData.syncLiveDanmakus(next);
  }

  private queryLiveSurfaceId(): string {
    if (!this.colorHost.isDirect()) {
      return this.colorHost.effectiveSurfaceId('');
    }
    try {
      const q: string = this.xController.getXComponentSurfaceId();
      if (q !== '') {
        this.surfaceId = q;
      }
    } catch (_se) {
    }
    return this.surfaceId;
  }

  private async captureCurrentLiveFrame(fromMoreSheet: boolean = false): Promise<void> {
    const snapSid: string = this.colorHost.snapDisplaySurfaceId(this.surfaceId);
    const fallbackSid: string = this.queryLiveSurfaceId();
    const primarySid: string = snapSid !== '' ? snapSid : fallbackSid;
    await VideoFrameCaptureHelper.runCaptureFlow({
      guard: {
        pageDisposed: this.pageDisposed,
        inFlight: this.capturingVideoFrame,
        audioOnlyMode: this.audioOnlyMode,
        dataSaverHold: false,
        cellularConfirmHold: false,
        firstFrameReady: this.firstFrameReady,
        surfaceId: primarySid
      },
      request: {
        surfaceId: primarySid,
        fallbackSurfaceId: fallbackSid,
        videoW: this.videoW,
        videoH: this.videoH,
        videoMirrored: this.videoMirrored,
        vrModeActive: false,
        title: this.resolvedRoomTitle() !== '' ? this.resolvedRoomTitle() : ('直播间_' + String(this.currentRoomId())),
        mediaId: this.currentRoomId() > 0 ? ('live_' + String(this.currentRoomId())) : 'live',
        positionMs: 0
      },
      isPageDisposed: (): boolean => this.pageDisposed,
      setInFlight: (busy: boolean) => {
        this.capturingVideoFrame = busy;
      },
      onBeforeCapture: () => {
        this.sessionScope.cancelPage('live_hide_ctrl');
      },
      emptyFrameMessage: '截取当前直播画面失败，请稍后重试',
      emptyFrameIsInfo: false,
      dismissSheetBeforeSave: fromMoreSheet && this.moreSheetOpen,
      onDismissSheet: () => {
        this.moreSheetOpen = false;
      },
      scheduleDelayedSave: (delayMs: number, run: () => void) => {
        this.sessionScope.schedulePage('live_capture_sheet_dismiss', delayMs, run);
      }
    });
  }

  private ensureAvCtrl(): AvPlayerController {
    if (this.avCtrl !== null && !this.avCtrl.isDisposed()) {
      const sid: string = this.queryLiveSurfaceId();
      if (sid !== '') {
        this.avCtrl.updateSurface(sid);
      }
      return this.avCtrl;
    }
    if (this.avCtrl !== null) {
      const old: AvPlayerController = this.avCtrl;
      this.avCtrl = null;
      old.setPipAutoFallbackListener(null);
      old.setManualBgListenResumeListener(null);
      void old.release();
    }
    const fresh: AvPlayerController = new AvPlayerController(this.buildPlayerCallbacks());
    fresh.setLiveStreamMode(true);
    this.avCtrl = fresh;
    this.syncAvCtrlBgPlayPolicy();
    this.pipCtrl.bindAvCtrl(fresh);
    this.bindLivePipAutoFallback(fresh);
    this.volCtrl.syncNewAvCtrl(fresh);
    const sid: string = this.queryLiveSurfaceId();
    if (sid !== '') {
      void fresh.init(sid);
    } else {
      void fresh.ensureCreated();
    }
    return fresh;
  }

  private async loadLiveRoomMeta(roomId: number, seq: number, force: boolean = false): Promise<LiveRoomBrief | null> {
    if (roomId <= 0) {
      return null;
    }
    if (!force && this.liveMetaLoadedRoomId === roomId &&
      this.liveAnchorMid > 0 && this.liveAnchorName !== '' && this.liveAnchorFace !== '') {
      return null;
    }
    const brief: LiveRoomBrief | null = await BiliUserApi.fetchLiveRoomBrief(roomId);
    if (this.pageDisposed || seq !== this.sessionSeq) {
      return null;
    }
    if (brief !== null) {
      this.liveMetaLoadedRoomId = brief.roomId > 0 ? brief.roomId : roomId;
      if (brief.roomId > 0 && this.liveRealRoomId <= 0) {
        this.liveRealRoomId = brief.roomId;
        this.prefetchLiveRoomEmotes(brief.roomId);
      }
      if (brief.ownerMid > 0) {
        this.liveAnchorMid = Math.floor(brief.ownerMid);
      }
      if (brief.ownerName !== '') {
        this.liveAnchorName = brief.ownerName;
      }
      if (brief.ownerFace !== '') {
        this.liveAnchorFace = brief.ownerFace;
      }
      if (brief.ownerOfficialVerify !== undefined && brief.ownerOfficialVerify >= 0) {
        this.liveAnchorOfficialVerify = brief.ownerOfficialVerify;
      }
      if (brief.title !== '') {
        this.liveRoomTitle = brief.title;
      }
      if (brief.cover !== '') {
        this.liveRoomCover = brief.cover;
      }
      if (brief.areaName !== '') {
        this.liveAreaName = brief.areaName;
      }
      if (brief.areaId !== undefined && brief.areaId > 0) {
        this.liveAreaId = brief.areaId;
      }
      if (brief.parentAreaId !== undefined && brief.parentAreaId > 0) {
        this.liveParentAreaId = brief.parentAreaId;
      }
    }
    const mid: number = this.resolvedAnchorMid();
    if (mid > 0) {
      this.loadOwnerMeta(mid);
    }
    if (this.avCtrl !== null) {
      this.avCtrl.setMetadata(this.resolvedRoomTitle(), this.resolvedAnchorName(), this.resolvedRoomCover(), 0);
    }
    return brief;
  }

  private loadOwnerMeta(mid: number): void {
    const seq: number = ++this.ownerStatsSeq;
    void BiliUpSpaceApi.fetchOwnerCardStats(mid).then((stats: OwnerCardStats | null) => {
      if (this.pageDisposed || seq !== this.ownerStatsSeq || stats === null) {
        return;
      }
      this.ownerFans = stats.fans;
      this.ownerFollowed = stats.following;
      if (stats.officialVerify !== undefined && stats.officialVerify >= 0) {
        this.liveAnchorOfficialVerify = stats.officialVerify;
      }
    });
    void BiliUpSpaceApi.fetchUpCollectionsSummary(mid).then((res: UpCollectionsPage) => {
      if (this.pageDisposed || seq !== this.ownerStatsSeq) {
        return;
      }
      let hasReplay: boolean = false;
      for (let i = 0; i < res.items.length; i++) {
        const it: UpCollectionItem = res.items[i];
        if (it.title.indexOf('直播回放') >= 0 || it.title.indexOf('回放') >= 0) {
          hasReplay = true;
          break;
        }
      }
      this.ownerHasLiveReplay = hasReplay;
    });
  }

  private async recordLiveWatchHistory(
    roomId: number,
    liveStatus: number,
    prefetchedMetaTask: Promise<LiveRoomBrief | null> | null
  ): Promise<void> {
    if (roomId <= 0 || PrefsStore.settings().incognitoMode) {
      return;
    }
    void BiliUserApi.reportLiveRoomEntry(roomId);
    let brief: LiveRoomBrief | null = prefetchedMetaTask !== null ? await prefetchedMetaTask : null;
    if (this.pageDisposed) {
      return;
    }
    if (brief === null && (this.resolvedRoomTitle() === '' || this.resolvedAnchorMid() <= 0)) {
      brief = await BiliUserApi.fetchLiveRoomBrief(roomId);
      if (this.pageDisposed) {
        return;
      }
    }
    const title: string = (brief !== null && brief.title !== '') ? brief.title : this.resolvedRoomTitle();
    const cover: string = (brief !== null && brief.cover !== '') ? brief.cover : this.resolvedRoomCover();
    const ownerName: string = (brief !== null && brief.ownerName !== '') ? brief.ownerName : this.resolvedAnchorName();
    const ownerMid: number = (brief !== null && brief.ownerMid > 0) ? brief.ownerMid : this.resolvedAnchorMid();
    const ownerFace: string = (brief !== null && brief.ownerFace !== '') ? brief.ownerFace : this.resolvedAnchorFace();
    const areaName: string = (brief !== null && brief.areaName !== '') ? brief.areaName : (this.liveAreaName !== '' ? this.liveAreaName : '直播');
    const resolvedStatus: number = brief !== null ? brief.liveStatus : liveStatus;
    PrefsStore.pushLocalHistory(buildLiveWatchHistoryCard(
      roomId,
      title,
      cover,
      ownerName,
      ownerMid,
      ownerFace,
      areaName,
      resolvedStatus,
      Math.floor(Date.now() / 1000)
    ));
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    AppStorage.setOrCreate('mineHistoryTick', Date.now());
  }

  private captureLivePipSnapshot(key: string, roomId: number): LivePipSessionSnapshot {
    const dismissed: string[] = [];
    this.liveScDismissedIds.forEach((id: string) => {
      dismissed.push(id);
    });
    return {
      key: key,
      savedAt: Date.now(),
      roomId: roomId,
      liveRealRoomId: this.liveRealRoomId,
      liveMetaLoadedRoomId: this.liveMetaLoadedRoomId,
      liveAnchorMid: this.liveAnchorMid,
      liveAnchorName: this.liveAnchorName,
      liveAnchorFace: this.liveAnchorFace,
      liveRoomTitle: this.liveRoomTitle,
      liveRoomCover: this.liveRoomCover,
      liveAreaName: this.liveAreaName,
      liveAreaId: this.liveAreaId > 0 ? this.liveAreaId : undefined,
      liveParentAreaId: this.liveParentAreaId > 0 ? this.liveParentAreaId : undefined,
      ownerFans: this.ownerFans,
      ownerFollowed: this.ownerFollowed,
      ownerHasLiveReplay: this.ownerHasLiveReplay,
      liveQualities: this.liveQualities.slice(),
      currentLiveQn: this.currentLiveQn,
      livePopularity: this.livePopularity,
      liveDanmakus: this.liveDanmakus.slice(),
      liveSuperChats: this.liveSuperChats.slice(),
      liveScBannerDismissedId: this.liveScBannerDismissedId,
      liveScDismissedIds: dismissed,
      danmakuOn: this.danmakuOn,
      aspectMode: this.aspectMode,
      userOverrodeAspectInFullscreen: this.userOverrodeAspectInFullscreen,
      videoMirrored: this.videoMirrored,
      audioOnlyMode: this.audioOnlyMode
    };
  }

  private applyRestoredLivePipSnapshot(snap: LivePipSessionSnapshot): void {
    if (snap.liveRealRoomId > 0) {
      this.liveRealRoomId = snap.liveRealRoomId;
    }
    this.liveMetaLoadedRoomId = snap.liveMetaLoadedRoomId;
    this.liveAnchorMid = snap.liveAnchorMid;
    this.liveAnchorName = snap.liveAnchorName;
    this.liveAnchorFace = snap.liveAnchorFace;
    this.liveRoomTitle = snap.liveRoomTitle;
    this.liveRoomCover = snap.liveRoomCover;
    this.liveAreaName = snap.liveAreaName;
    if (snap.liveAreaId !== undefined && snap.liveAreaId > 0) {
      this.liveAreaId = snap.liveAreaId;
    }
    if (snap.liveParentAreaId !== undefined && snap.liveParentAreaId > 0) {
      this.liveParentAreaId = snap.liveParentAreaId;
    }
    this.ownerFans = snap.ownerFans;
    this.ownerFollowed = snap.ownerFollowed;
    this.ownerHasLiveReplay = snap.ownerHasLiveReplay;
    this.liveQualities = snap.liveQualities.slice();
    if (snap.currentLiveQn > 0) {
      this.currentLiveQn = snap.currentLiveQn;
    }
    this.livePopularity = snap.livePopularity;
    this.commitLiveDanmakus(snap.liveDanmakus.slice());
    this.liveSuperChats = pruneExpiredLiveSuperChats(snap.liveSuperChats, Date.now());
    this.liveScBannerDismissedId = snap.liveScBannerDismissedId;
    this.liveScDismissedIds.clear();
    for (let i = 0; i < snap.liveScDismissedIds.length; i++) {
      this.liveScDismissedIds.add(snap.liveScDismissedIds[i]);
    }
    this.danmakuOn = snap.danmakuOn;
    if (snap.aspectMode !== '') {
      this.aspectMode = snap.aspectMode;
      this.userOverrodeAspectInVideo = true;
      this.userOverrodeAspectInFullscreen = snap.userOverrodeAspectInFullscreen === true;
    }
    this.videoMirrored = snap.videoMirrored;
    this.audioOnlyMode = snap.audioOnlyMode;
    this.syncColorDisplayState();
  }

  private async startLivePlayback(
    roomId: number,
    forceRebuild: boolean = false,
    keepWs: boolean = false,
    forceAutoPlay: boolean = false
  ): Promise<void> {
    if (roomId <= 0) {
      this.awaitingManualStart = false;
      this.isBuffering = false;
      this.playError = '无效的直播间号';
      this.controlsVisible = true;
      return;
    }
    const seq: number = this.sessionScope.nextSession();
    this.sessionSeq = seq;
    this.manualStartRequestedSeq = -1;
    this.liveLoadInFlightSeq = seq;
    try {
      await this.startLivePlaybackImpl(seq, roomId, forceRebuild, keepWs, forceAutoPlay);
    } finally {
      if (this.liveLoadInFlightSeq === seq) {
        this.liveLoadInFlightSeq = -1;
      }
    }
  }

  private async startLivePlaybackImpl(
    seq: number,
    roomId: number,
    forceRebuild: boolean = false,
    keepWs: boolean = false,
    forceAutoPlay: boolean = false
  ): Promise<void> {
    let adoptedHandoff: InAppPipHandoff | null = null;
    let restoredLiveSnap: LivePipSessionSnapshot | null = null;
    if (!forceRebuild && this.avCtrl === null) {
      const pipKey: string = InAppPipManager.makeMediaKey('', 0, roomId, 0);
      adoptedHandoff = InAppPipManager.claimExpandHandoff(pipKey);
      if (adoptedHandoff !== null || this.param.fromInAppPip === true) {
        restoredLiveSnap = PlayerPipSessionStore.takeLiveSnapshot(pipKey);
        if (restoredLiveSnap !== null) {
          this.applyRestoredLivePipSnapshot(restoredLiveSnap);
        }
      }
      if (adoptedHandoff !== null) {
        this.awaitingManualStart = false;
        this.avCtrl = adoptedHandoff.ctrl;
        this.avCtrl.setLiveStreamMode(true);
        this.syncAvCtrlBgPlayPolicy();
        this.avCtrl.rebindCallbacks(this.buildPlayerCallbacks());
        this.syncColorDisplayState();
        this.pipCtrl.bindAvCtrl(this.avCtrl);
        this.bindLivePipAutoFallback(this.avCtrl);
        this.avCtrl.syncLiveAudioBoostFromPrefs();
        this.liveLoudnessGainDb = this.avCtrl.getActiveLoudnessGainDb();
        const sid: string = this.queryLiveSurfaceId();
        if (sid !== '') {
          this.avCtrl.updateSurface(sid, true);
        }
        const vw: number = adoptedHandoff.ctrl.getVideoWidth();
        const vh: number = adoptedHandoff.ctrl.getVideoHeight();
        if (vw > 0 && vh > 0) {
          this.updateLiveVideoDimensions(vw, vh);
        }
        this.firstFrameReady = true;
        this.isBuffering = false;
        this.isPlaying = this.avCtrl.getState() === 'playing';
        this.pipCtrl.setPlayingForDanmaku(this.isPlaying);
        this.syncAutoSystemPiP();
        const adoptedCtrlVisible: boolean = resolveControlsVisibleOnSessionStart({
          showControlsOnAutoPlay: PrefsStore.settings().showControlsOnAutoPlay,
          willAutoPlay: this.isPlaying
        });
        this.controlsVisible = adoptedCtrlVisible;
        if (adoptedCtrlVisible) {
          this.scheduleHideControls();
        } else {
          this.sessionScope.cancelPage('live_hide_ctrl');
        }
      }
      if (InAppPipManager.isActive()) {
        InAppPipManager.close();
      }
    }
    if (adoptedHandoff === null) {
      const liveStartCfg: AppSettings = PrefsStore.settings();
      const liveStartPred: PlayerSessionAutoPlayPrediction = predictPlayerSessionAutoPlay({
        adoptedLive: false,
        adoptedIsPlaying: false,
        forceAutoPlay: forceAutoPlay,
        autoPlayOnEnter: liveStartCfg.liveAutoPlayOnEnter,
        autoPlayWifiOnly: false,
        isCellular: false,
        isOffline: false,
        isBangumi: false,
        isLive: true,
        bypassNetworkHold: false,
        dataSaverReadMode: false,
        cellularWarn: false
      });
      this.awaitingManualStart = shouldAwaitManualStartOnSessionStart(liveStartPred, false);
      if (!keepWs) {
        const nextLiveCtrlVisible: boolean = resolveControlsVisibleOnSessionStart({
          showControlsOnAutoPlay: liveStartCfg.showControlsOnAutoPlay,
          willAutoPlay: liveStartPred.willAutoPlay,
          awaitingManualStart: this.awaitingManualStart
        });
        this.controlsVisible = nextLiveCtrlVisible;
        if (nextLiveCtrlVisible) {
          this.scheduleHideControls();
        } else {
          this.sessionScope.cancelPage('live_hide_ctrl');
        }
      }
      this.ensureAvCtrl();
      this.isBuffering = !this.awaitingManualStart;
      this.firstFrameReady = false;
      this.avCtrl?.abortCurrentLoad();
    }
    this.playError = '';
    this.liveEosReconnectCount = 0;

    const deferSecondary: boolean = shouldDeferLiveSecondaryWork({
      navPushTransitionActive: this.navPushTransitionActive,
      adoptedHandoff: adoptedHandoff !== null,
      keepWs: keepWs
    });
    if (!keepWs || this.liveWs === null) {
      if (restoredLiveSnap === null) {
        this.liveRealRoomId = roomId;
        this.clearLiveDanmakuBatch();
        this.commitLiveDanmakus([]);
        this.liveSuperChats = [];
        this.liveChatAutoScroll = true;
        this.liveChatUnread = 0;
        this.liveChatLastEndIdx = -1;
        this.liveChatScrollingUp = false;
        this.pickedLiveMsg = null;
        this.liveReplyTarget = null;
        this.liveMentionOpen = false;
        this.liveScBannerDismissedId = '';
        this.liveScDismissedIds.clear();
        this.sessionScope.cancelSession('live_sc_expire');
        this.liveHistoryLoadedRoomId = 0;
        this.liveEmotesPrefetchedRoomId = 0;
        this.lastLiveSentMark = { text: '', emoticonUnique: '', idStr: '', sentAtMs: 0 };
        this.sessionSelfUid = 0;
        this.sessionSelfUname = '';
        this.sessionSelfMedalName = '';
        this.sessionSelfMedalLevel = 0;
        this.dmHitBridge.clearLive();
      } else {
        this.clearLiveDanmakuBatch();
        this.liveChatAutoScroll = true;
        this.liveChatUnread = 0;
        this.liveChatScrollingUp = false;
        this.pickedLiveMsg = null;
        this.liveReplyTarget = null;
        this.liveMentionOpen = false;
        this.scheduleNextLiveScExpire();
        if (this.liveDanmakus.length > 0 && !this.isFullscreen) {
          this.scheduleLiveChatScrollToBottom(false, true);
        }
      }
      if (!deferSecondary) {
        this.ensureSelfProfileWarm();
        const wsRoomId: number = this.liveRealRoomId > 0 ? this.liveRealRoomId : roomId;
        this.connectLiveWs(wsRoomId);
        if (this.liveDanmakus.length === 0) {
          void this.loadLiveHistory(wsRoomId);
        }
      }
    }

    const hasAnchorMeta: boolean = this.liveAnchorMid > 0 && this.liveAnchorName !== '' && this.liveAnchorFace !== '';
    const needMetaRefresh: boolean = restoredLiveSnap !== null
      ? shouldRefreshLivePipMeta(hasAnchorMeta, restoredLiveSnap.savedAt, Date.now())
      : (!keepWs || !hasAnchorMeta);
    let metaTask: Promise<LiveRoomBrief | null> | null = null;
    if (deferSecondary) {
      this.pendingSecondaryRoomId = roomId;
      this.pendingSecondarySeq = seq;
      this.pendingSecondaryRestoredSnap = restoredLiveSnap !== null;
      this.pendingSecondaryKeepWs = keepWs;
    } else {
      this.pendingSecondaryRoomId = 0;
      this.pendingSecondarySeq = -1;
      metaTask = needMetaRefresh ? this.loadLiveRoomMeta(roomId, seq, restoredLiveSnap !== null) : null;
    }

    const targetQn: number = this.currentLiveQn > 0 ? this.currentLiveQn : PrefsStore.settings().liveQuality;
    if (adoptedHandoff !== null && restoredLiveSnap !== null && this.liveQualities.length > 0) {
      this.avCtrl?.setMetadata(this.resolvedRoomTitle(), this.resolvedAnchorName(), this.resolvedRoomCover(), 0);
      return;
    }
    const preloadedTask: Promise<LivePlayInfo> | null = !forceRebuild
      ? PlayPreloadCache.takeLive(roomId, targetQn)
      : null;
    let liveInfo: LivePlayInfo = preloadedTask !== null
      ? await preloadedTask
      : await BiliLiveApi.fetchLivePlayInfo(roomId, targetQn);
    if (preloadedTask !== null && liveInfo.candidates.length === 0 && !this.pageDisposed && seq === this.sessionSeq) {
      liveInfo = await BiliLiveApi.fetchLivePlayInfo(roomId, targetQn);
    }
    if (this.pageDisposed || seq !== this.sessionSeq) {
      return;
    }
    const stillInNavPush: boolean = this.navPushTransitionActive && !keepWs && adoptedHandoff === null;
    if (liveInfo.roomId > 0) {
      this.liveRealRoomId = liveInfo.roomId;
      if (!stillInNavPush) {
        this.prefetchLiveRoomEmotes(liveInfo.roomId);
      }
    }
    if ((liveInfo.ownerMid ?? 0) > 0 && this.liveAnchorMid <= 0) {
      this.liveAnchorMid = Math.floor(liveInfo.ownerMid!);
      if (!stillInNavPush) {
        this.loadOwnerMeta(this.liveAnchorMid);
      }
    }
    const effectiveRoomId: number = this.liveRealRoomId > 0 ? this.liveRealRoomId : roomId;
    if (!keepWs && effectiveRoomId > 0) {
      if (stillInNavPush) {
        this.pendingHistoryRecordRoomId = effectiveRoomId;
        this.pendingHistoryRecordStatus = liveInfo.liveStatus;
        this.pendingHistoryRecordSeq = seq;
      } else {
        void this.recordLiveWatchHistory(effectiveRoomId, liveInfo.liveStatus, metaTask);
      }
    }
    if (liveInfo.qualities.length > 0) {
      this.liveQualities = liveInfo.qualities;
    }
    if (liveInfo.currentQn > 0) {
      this.currentLiveQn = liveInfo.currentQn;
    }
    if (adoptedHandoff !== null) {
      this.avCtrl?.setMetadata(this.resolvedRoomTitle(), this.resolvedAnchorName(), this.resolvedRoomCover(), 0);
      return;
    }
    const urls: string[] = [];
    for (let i = 0; i < liveInfo.candidates.length; i++) {
      urls.push(liveInfo.candidates[i].url);
    }
    if (urls.length === 0) {
      this.awaitingManualStart = false;
      this.isBuffering = false;
      this.playError = liveInfo.errorMsg !== '' ? liveInfo.errorMsg : '当前直播间未开播或流地址不可用';
      this.controlsVisible = true;
      return;
    }
    if (this.avCtrl !== null) {
      this.avCtrl.setMetadata(this.resolvedRoomTitle(), this.resolvedAnchorName(), this.resolvedRoomCover(), 0);
      const allowLiveAutoPlay: boolean = forceAutoPlay ||
        this.manualStartRequestedSeq === seq ||
        PrefsStore.settings().liveAutoPlayOnEnter;
      this.awaitingManualStart = shouldAwaitManualStartOnResolvedLoad(allowLiveAutoPlay, false, false, this.playError);
      if (!allowLiveAutoPlay) {
        this.isBuffering = false;
        if (shouldRevealControlsOnSessionBlocked(
          this.playError, false, false, allowLiveAutoPlay, PrefsStore.settings().showControlsOnAutoPlay
        ) && !this.controlsVisible) {
          this.controlsVisible = true;
        }
      }
      await this.avCtrl.loadLiveStream(urls, allowLiveAutoPlay, forceRebuild);
    }
  }

  private async switchLiveQuality(qn: number): Promise<void> {
    this.qualitySheetOpen = false;
    const rid: number = this.currentRoomId();
    if (rid <= 0 || qn <= 0) {
      return;
    }
    this.currentLiveQn = qn;
    this.colorHost.resetVpeFailure();
    this.syncColorDisplayState();
    Haptics.tick();
    Toast.playerInfo('切换直播画质：' + resolveLiveQualityBadge(this.liveQualities, this.currentLiveQn));
    await this.startLivePlayback(rid, true, true, true);
  }

  private async loadLiveHistory(roomId: number): Promise<void> {
    if (roomId <= 0 || this.liveHistoryLoadedRoomId === roomId) {
      return;
    }
    this.liveHistoryLoadedRoomId = roomId;
    const hist: LiveDanmakuMsg[] = await BiliUserApi.fetchLiveHistoryDanmaku(roomId);
    if (this.pageDisposed || hist.length === 0) {
      return;
    }
    const filtered: LiveDanmakuMsg[] = [];
    const myMid: number = this.resolveCurrentSelfMid();
    for (let i = 0; i < hist.length; i++) {
      const item: LiveDanmakuMsg = hist[i];
      if (myMid > 0 && item.uid > 0 && item.uid === myMid) {
        item.isSelf = true;
        this.recordSessionSelfIdentity(item.uid, item.uname, '', 0, false, false);
      }
      if (!isLiveDanmakuBlocked(item, this.dmPrefs.blockedWords, this.dmPrefs.blockedHashes)) {
        filtered.push(item);
      }
    }
    if (filtered.length === 0) {
      return;
    }
    if (this.liveDanmakus.length === 0) {
      this.commitLiveDanmakus(filtered);
      if (this.liveChatAutoScroll && !this.isFullscreen) {
        this.scheduleLiveChatScrollToBottom(false, true);
      }
    }
  }

  private clearLiveDanmakuBatch(): void {
    this.sessionScope.cancelSession('live_dm_flush');
    this.liveDanmakuBatch = [];
  }

  private clearLiveChatScrollTimers(): void {
    this.sessionScope.cancelSession('live_chat_scroll_1');
    this.sessionScope.cancelSession('live_chat_scroll_2');
  }

  private isLiveChatScrollerAtEndSafe(): boolean {
    if (this.liveDanmakus.length <= 1) {
      return true;
    }
    try {
      return this.liveChatScroller.isAtEnd();
    } catch (_e) {
      return false;
    }
  }

  private isLiveChatAtBottom(): boolean {
    const total: number = this.liveDanmakus.length;
    if (total <= 1) {
      return true;
    }
    if (this.isLiveChatScrollerAtEndSafe()) {
      return true;
    }
    return this.liveChatLastEndIdx >= total - 1;
  }

  private resumeLiveChatAutoScroll(): void {
    this.liveChatScrollingUp = false;
    if (!this.liveChatAutoScroll) {
      this.liveChatAutoScroll = true;
    }
    if (this.liveChatUnread > 0) {
      this.liveChatUnread = 0;
    }
  }

  private performLiveChatScrollToBottom(smooth: boolean): void {
    const total: number = this.liveDanmakus.length;
    if (this.pageDisposed || this.isFullscreen || !this.liveChatAutoScroll || total <= 0) {
      return;
    }
    try {
      if (smooth) {
        this.lastLiveChatSmoothScrollMs = Date.now();
        this.liveChatScroller.scrollToIndex(total - 1, true, ScrollAlign.END);
      } else {
        this.liveChatScroller.scrollToIndex(total - 1, false, ScrollAlign.END);
        this.liveChatScroller.scrollEdge(Edge.Bottom);
      }
    } catch (_e) {
    }
  }

  private scheduleLiveChatScrollToBottom(smooth: boolean, ensureFollowUp: boolean = false): void {
    this.clearLiveChatScrollTimers();
    this.sessionScope.scheduleSession('live_chat_scroll_1', 18, () => {
      this.performLiveChatScrollToBottom(smooth);
    });
    if (ensureFollowUp) {
      this.sessionScope.scheduleSession('live_chat_scroll_2', 96, () => {
        this.performLiveChatScrollToBottom(false);
      });
    }
  }

  private scrollLiveChatToBottom(): void {
    this.resumeLiveChatAutoScroll();
    this.scheduleLiveChatScrollToBottom(false, true);
  }

  private scheduleNextLiveScExpire(): void {
    this.sessionScope.cancelSession('live_sc_expire');
    if (this.pageDisposed || this.liveSuperChats.length === 0) {
      return;
    }
    const now: number = Date.now();
    let earliest: number = Number.MAX_SAFE_INTEGER;
    for (let i = 0; i < this.liveSuperChats.length; i++) {
      const exp: number | undefined = this.liveSuperChats[i].expiresAtMs;
      if (exp !== undefined && exp < earliest) {
        earliest = exp;
      }
    }
    if (earliest === Number.MAX_SAFE_INTEGER) {
      return;
    }
    const delayMs: number = Math.max(80, earliest - now + 40);
    this.sessionScope.scheduleSession('live_sc_expire', delayMs, () => {
      if (this.pageDisposed) {
        return;
      }
      const next: LiveSuperChatMsg[] = pruneExpiredLiveSuperChats(this.liveSuperChats, Date.now());
      if (next.length !== this.liveSuperChats.length) {
        this.liveSuperChats = next;
      }
      this.scheduleNextLiveScExpire();
    });
  }

  private dismissLiveSuperChat(scId: string): void {
    this.liveScBannerDismissedId = scId;
    this.liveScDismissedIds.add(scId);
    const next: LiveSuperChatMsg[] = [];
    for (let i = 0; i < this.liveSuperChats.length; i++) {
      if (this.liveSuperChats[i].id !== scId) {
        next.push(this.liveSuperChats[i]);
      }
    }
    this.liveSuperChats = next;
    this.scheduleNextLiveScExpire();
  }

  private scheduleLiveDanmakuFlush(): void {
    if (this.sessionScope.hasSessionTimer('live_dm_flush')) {
      return;
    }
    this.sessionScope.scheduleSession('live_dm_flush', 180, () => {
      this.flushLiveDanmakuBatch();
    });
  }

  private prefetchLiveRoomEmotes(roomId: number): void {
    if (roomId <= 0 || this.pageDisposed || !BiliHttp.hasLoginCookie() || this.liveEmotesPrefetchedRoomId === roomId) {
      return;
    }
    this.liveEmotesPrefetchedRoomId = roomId;
    void LiveEmoteApi.fetchRoomEmoticons(roomId, false).then((res) => {
      if (!this.pageDisposed && res.ok && res.packages.length > 0) {
        this.liveEmoteRev += 1;
      }
    });
  }

  private resolveCurrentSelfMid(): number {
    const cookieMid: number = BiliHttp.cookieMid();
    if (cookieMid > 0) {
      return cookieMid;
    }
    const cached: AccountProfile | null = PrefsStore.loadCachedProfile();
    if (cached !== null && cached.isLogin && cached.mid > 0) {
      return Math.floor(cached.mid);
    }
    return 0;
  }

  private resolveSelfSenderIdentity(res?: LiveSendDanmakuOutcome): LiveSelfSenderIdentity {
    const cookieMid: number = BiliHttp.cookieMid();
    const cached: AccountProfile | null = PrefsStore.loadCachedProfile();
    const saved: SavedAccountEntry[] = PrefsStore.loadSavedAccounts();
    return resolveLiveSelfSenderIdentity({
      responseUname: res !== undefined ? res.senderUname : undefined,
      responseUid: res !== undefined ? res.senderUid : undefined,
      responseMedalName: res !== undefined ? res.medalName : undefined,
      responseMedalLevel: res !== undefined ? res.medalLevel : undefined,
      cookieMid: cookieMid,
      cachedProfile: cached,
      savedAccounts: saved,
      sessionUid: this.sessionSelfUid,
      sessionUname: this.sessionSelfUname,
      sessionMedalName: this.sessionSelfMedalName,
      sessionMedalLevel: this.sessionSelfMedalLevel
    });
  }

  private recordSessionSelfIdentity(
    uid: number,
    uname: string,
    medalName: string,
    medalLevel: number,
    updateMedal: boolean,
    clearMedalIfEmpty: boolean
  ): void {
    const myMid: number = this.resolveCurrentSelfMid();
    const effectiveUid: number = uid > 0 ? Math.floor(uid) : myMid;
    if (myMid > 0 && effectiveUid > 0 && effectiveUid !== myMid) {
      return;
    }
    if (effectiveUid > 0) {
      if (this.sessionSelfUid > 0 && this.sessionSelfUid !== effectiveUid) {
        this.sessionSelfUname = '';
        this.sessionSelfMedalName = '';
        this.sessionSelfMedalLevel = 0;
      }
      this.sessionSelfUid = effectiveUid;
    }
    const cleanName: string = uname.trim();
    if (cleanName !== '' && cleanName !== '我' && cleanName !== '观众' && cleanName !== '点击登录 B 站账号') {
      this.sessionSelfUname = cleanName;
    }
    if (updateMedal) {
      const cleanMedal: string = medalName.trim();
      const cleanLevel: number = Number.isFinite(medalLevel) ? Math.floor(medalLevel) : 0;
      if (cleanMedal !== '' && cleanLevel > 0) {
        this.sessionSelfMedalName = cleanMedal;
        this.sessionSelfMedalLevel = cleanLevel;
      } else if (clearMedalIfEmpty) {
        this.sessionSelfMedalName = '';
        this.sessionSelfMedalLevel = 0;
      }
    }
  }

  private ensureSelfProfileWarm(): void {
    if (!BiliHttp.hasLoginCookie() || this.selfProfileWarmStarted) {
      return;
    }
    const probe: LiveSelfSenderIdentity = this.resolveSelfSenderIdentity();
    if (probe.uname !== '' && probe.uname !== '我') {
      return;
    }
    this.selfProfileWarmStarted = true;
    void BiliAuthApi.fetchProfileWithStatus();
  }

  private appendLocalLiveChatMsg(localMsg: LiveDanmakuMsg): void {
    const merged: LiveDanmakuMsg[] = mergeLiveDanmakusWithSelfDedup(this.liveDanmakus, [localMsg], 180);
    this.commitLiveDanmakus(merged);
    if (!this.isFullscreen) {
      if (!this.liveChatAutoScroll) {
        this.scrollLiveChatToBottom();
      } else {
        this.scheduleLiveChatScrollToBottom(false, true);
      }
    }
  }

  private flushLiveDanmakuBatch(): void {
    this.sessionScope.cancelSession('live_dm_flush');
    if (this.pageDisposed || this.liveDanmakuBatch.length === 0) {
      return;
    }
    const incoming: LiveDanmakuMsg[] = this.liveDanmakuBatch.slice();
    this.liveDanmakuBatch = [];
    const wasEmpty: boolean = this.liveDanmakus.length === 0;
    const prevLen: number = this.liveDanmakus.length;
    const merged: LiveDanmakuMsg[] = mergeLiveDanmakusWithSelfDedup(this.liveDanmakus, incoming, 180);
    const trimmedHead: boolean = prevLen + incoming.length > 180;
    this.commitLiveDanmakus(merged);
    if (this.pickedLiveMsg !== null && this.pickedLiveMsg.id.startsWith('self_live_')) {
      const pickedRowKey: string = resolveLiveDanmakuRowKey(this.pickedLiveMsg.id);
      for (let i = merged.length - 1; i >= Math.max(0, merged.length - 30); i--) {
        if (resolveLiveDanmakuRowKey(merged[i].id) === pickedRowKey && merged[i].id !== this.pickedLiveMsg.id) {
          this.pickedLiveMsg = merged[i];
          break;
        }
      }
    }
    if (this.liveChatAutoScroll && !this.isFullscreen) {
      const now: number = Date.now();
      const useSmooth: boolean = !wasEmpty && !trimmedHead && incoming.length <= 2 &&
        (now - this.lastLiveChatSmoothScrollMs) >= 360;
      // 滑窗裁剪已由 ArrayDataSource 增量删头插尾完成（无全量 reload），稳态仅需单次滚动贴底
      this.scheduleLiveChatScrollToBottom(useSmooth, wasEmpty);
    } else {
      const netAdded: number = trimmedHead ? incoming.length : Math.max(0, merged.length - prevLen);
      this.liveChatUnread += netAdded;
    }
  }

  private connectLiveWs(roomId: number): void {
    if (this.liveWs !== null) {
      this.liveWs.disconnect();
      this.liveWs = null;
    }
    this.liveWsConnected = false;
    this.liveWsStatus = '正在连接实时弹幕...';
    const ws: LiveWsClient = new LiveWsClient({
      onRoomResolved: (realId: number) => {
        if (realId > 0) {
          this.liveRealRoomId = realId;
          this.prefetchLiveRoomEmotes(realId);
          if (this.liveDanmakus.length === 0) {
            void this.loadLiveHistory(realId);
          }
        }
      },
      onDanmaku: (msg: LiveDanmakuMsg) => {
        if (this.pageDisposed || isLiveDanmakuBlocked(msg, this.dmPrefs.blockedWords, this.dmPrefs.blockedHashes)) {
          return;
        }
        const myMid: number = this.resolveCurrentSelfMid();
        const isEchoSelf: boolean = isLiveSelfEchoMatch(msg, this.lastLiveSentMark, Date.now(), myMid);
        const isSelfByUid: boolean = myMid > 0 && msg.uid > 0 && msg.uid === myMid;
        if (isEchoSelf || isSelfByUid) {
          msg.isSelf = true;
          this.recordSessionSelfIdentity(msg.uid, msg.uname, msg.medalName, msg.medalLevel, true, isEchoSelf);
        }
        if (!isEchoSelf) {
          const skipStickerOverlay: boolean = msg.sticker !== undefined && msg.sticker.inPlayerArea === 0;
          if (!skipStickerOverlay) {
            const rid: number = this.currentRoomId();
            const inlineUrls: Record<string, string> | undefined = msg.sticker === undefined
              ? extractInlineEmoteUrlMap(
                msg.content,
                msg.inlineEmotes,
                LiveEmoteApi.getRoomInlineUrls(rid),
                (tok: string): string => BiliEmoteApi.lookupUrl(tok)
              )
              : undefined;
            this.dmHitBridge.pushLive(buildLiveWsOverlayDanmakuItem(msg, inlineUrls));
          }
        }
        this.liveDanmakuBatch.push(msg);
        if (this.liveDanmakuBatch.length > 120) {
          this.liveDanmakuBatch.splice(0, this.liveDanmakuBatch.length - 120);
        }
        if (!this.isFullscreen) {
          this.scheduleLiveDanmakuFlush();
        }
      },
      onSuperChat: (sc: LiveSuperChatMsg) => {
        if (this.pageDisposed) {
          return;
        }
        const nextSc: LiveSuperChatMsg[] = mergeLiveSuperChat(this.liveSuperChats, sc, Date.now(), this.liveScDismissedIds);
        if (nextSc !== this.liveSuperChats) {
          this.liveSuperChats = nextSc;
          if (this.liveScBannerDismissedId === sc.id) {
            this.liveScBannerDismissedId = '';
          }
          this.scheduleNextLiveScExpire();
        }
      },
      onPopularity: (pop: number) => {
        if (pop > 0 && !this.pageDisposed) {
          const now: number = Date.now();
          if (this.livePopularity === 0 || (now - this.lastLivePopUpdateTs) >= 1500) {
            this.lastLivePopUpdateTs = now;
            this.livePopularity = pop;
          }
        }
      },
      onStatus: (connected: boolean, info: string) => {
        if (!this.pageDisposed) {
          this.liveWsConnected = connected;
          this.liveWsStatus = info;
        }
      }
    });
    this.liveWs = ws;
    void ws.connect(roomId);
  }

  private buildLiveMentionCandidates(): LiveReplyTarget[] {
    return collectLiveMentionCandidates(
      this.liveDanmakus,
      this.liveSuperChats,
      this.resolvedAnchorMid(),
      this.resolvedAnchorName(),
      this.resolvedAnchorFace(),
      this.resolveCurrentSelfMid(),
      24
    );
  }

  private selectLiveReplyTarget(
    target: LiveReplyTarget,
    fromInlineQuery: boolean = false,
    isFullscreenCompose: boolean = false
  ): void {
    const cleanTarget: LiveReplyTarget | null = normalizeLiveReplyTargetInput(target);
    if (cleanTarget === null) {
      Toast.info(BiliHttp.hasLoginCookie() ? '该观众为匿名状态，暂不支持 @' : '登录后即可 @ 直播间其他用户');
      return;
    }
    this.liveReplyTarget = cleanTarget;
    this.pickedLiveMsg = null;
    this.liveMentionOpen = false;
    this.liveEmoteOpen = false;
    this.liveColorBarOpen = false;
    if (fromInlineQuery) {
      if (isFullscreenCompose) {
        this.dmDraft = stripTrailingLiveMentionQuery(this.dmDraft);
      } else {
        this.liveChatDraft = stripTrailingLiveMentionQuery(this.liveChatDraft);
      }
    }
    if (!isFullscreenCompose) {
      this.liveInputFocusTick += 1;
    }
  }

  private sendLiveDanmakuNow(overrideText?: string, closeCompose: boolean = false): void {
    const rid: number = this.currentRoomId();
    const rawMsg: string = (overrideText !== undefined ? overrideText : this.liveChatDraft).trim();
    if (rid <= 0 || rawMsg === '') {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可发送直播弹幕');
      return;
    }
    const prepared: PreparedLiveSendPayload = prepareLiveSendWithMention(
      rawMsg,
      this.liveReplyTarget,
      this.buildLiveMentionCandidates()
    );
    const msg: string = prepared.msg;
    const replyTarget: LiveReplyTarget | null = prepared.replyTarget;
    if (msg === '') {
      return;
    }
    Haptics.confirm();
    const sendColor: number = this.dmSendColorDec;
    const sendMode: number = this.dmSendMode === 5 ? 5 : 1;
    void BiliUserApi.sendLiveDanmakuDetailed(rid, msg, sendColor, sendMode, 0, undefined, replyTarget).then((res: LiveSendDanmakuOutcome) => {
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        if (overrideText === undefined) {
          this.liveChatDraft = '';
        } else {
          this.dmDraft = '';
        }
        if (closeCompose) {
          this.dmComposeSheetOpen = false;
        }
        this.liveEmoteOpen = false;
        this.liveColorBarOpen = false;
        this.liveMentionOpen = false;
        this.liveReplyTarget = null;
        LiveEmoteUsageStore.recordSentMessageInlineEmotes(rid, msg, res.inlineEmotes);
        const nowMs: number = Date.now();
        this.lastLiveSentMark = { text: msg, emoticonUnique: '', idStr: res.idStr, sentAtMs: nowMs };
        const inlineUrls: Record<string, string> | undefined = extractInlineEmoteUrlMap(
          msg,
          res.inlineEmotes,
          LiveEmoteApi.getRoomInlineUrls(rid),
          (tok: string): string => BiliEmoteApi.lookupUrl(tok)
        );
        const selfIdentity: LiveSelfSenderIdentity = this.resolveSelfSenderIdentity(res);
        if (res.senderUname !== undefined || res.medalName !== undefined) {
          this.recordSessionSelfIdentity(
            res.senderUid ?? selfIdentity.uid,
            res.senderUname ?? '',
            res.medalName ?? '',
            res.medalLevel ?? 0,
            res.medalName !== undefined,
            false
          );
        }
        const built: LiveSelfTextDanmakuBundle = buildLiveSelfTextDanmakuBundle(
          msg,
          danmakuColorHexOf(sendColor),
          sendMode,
          nowMs,
          res,
          selfIdentity,
          replyTarget,
          inlineUrls
        );
        if (!hasConfirmedLiveDanmakuByIdStr(this.liveDanmakus, this.liveDanmakuBatch, res.idStr)) {
          this.dmHitBridge.pushLocal(built.overlay);
        }
        this.appendLocalLiveChatMsg(built.chatMsg);
        Haptics.success();
        Toast.ok(built.replyDisplayUname !== '' ? ('已 @' + built.replyDisplayUname + ' 发送弹幕') : '直播弹幕已发送');
      } else {
        Toast.err(res.errorMsg !== '' ? res.errorMsg : '发送直播弹幕失败');
      }
    });
  }

  private sendLiveStickerNow(item: LiveEmoteItem, pkg: LiveEmotePackage, closeCompose: boolean = false): void {
    const rid: number = this.currentRoomId();
    if (rid <= 0) {
      Toast.info('直播间信息尚未就绪');
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可发送直播表情');
      return;
    }
    if (isLiveEmoteLocked(item, pkg)) {
      Haptics.soft();
      Toast.info(resolveLiveEmoteLockHint(item, pkg));
      return;
    }
    const unique: string = item.emoticonUnique.trim();
    if (unique === '') {
      Toast.err('该表情标识缺失，暂无法发送');
      return;
    }
    Haptics.confirm();
    const sendColor: number = this.dmSendColorDec;
    const sendMode: number = this.dmSendMode === 5 ? 5 : 1;
    void BiliUserApi.sendLiveDanmakuDetailed(rid, unique, sendColor, sendMode, 1, '[object Object]').then((res: LiveSendDanmakuOutcome) => {
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        if (closeCompose) {
          this.dmComposeSheetOpen = false;
        }
        this.liveEmoteOpen = false;
        this.liveColorBarOpen = false;
        this.liveMentionOpen = false;
        LiveEmoteUsageStore.recordStickerUse(item);
        const nowMs: number = Date.now();
        this.lastLiveSentMark = { text: item.emoji, emoticonUnique: unique, idStr: res.idStr, sentAtMs: nowMs };
        const selfIdentity: LiveSelfSenderIdentity = this.resolveSelfSenderIdentity(res);
        if (res.senderUname !== undefined || res.medalName !== undefined) {
          this.recordSessionSelfIdentity(
            res.senderUid ?? selfIdentity.uid,
            res.senderUname ?? '',
            res.medalName ?? '',
            res.medalLevel ?? 0,
            res.medalName !== undefined,
            false
          );
        }
        const built: LiveSelfStickerDanmakuBundle = buildLiveSelfStickerDanmakuBundle(
          item,
          unique,
          danmakuColorHexOf(sendColor),
          sendMode,
          nowMs,
          res,
          selfIdentity
        );
        if (item.inPlayerArea !== 0 &&
          !hasConfirmedLiveDanmakuByIdStr(this.liveDanmakus, this.liveDanmakuBatch, res.idStr)) {
          this.dmHitBridge.pushLocal(built.overlay);
        }
        this.appendLocalLiveChatMsg(built.chatMsg);
        Haptics.success();
        Toast.ok('直播表情已发送');
      } else {
        Toast.err(res.errorMsg !== '' ? res.errorMsg : '发送直播表情失败');
      }
    });
  }

  private saveDanmakuPrefs(): void {
    const cfg: AppSettings = PrefsStore.settings();
    danmakuWritePrefsToSettings(cfg, this.danmakuOn, this.dmPrefs);
    PrefsStore.saveSettings(cfg);
  }

  private toggleDanmakuQuick(): void {
    Haptics.tick();
    this.danmakuOn = !this.danmakuOn;
    this.saveDanmakuPrefs();
    this.pipCtrl.syncDanmakuConfig();
    this.syncAutoSystemPiP();
    Toast.playerInfo(this.danmakuOn ? '弹幕已开启' : '弹幕已关闭');
  }

  private toggleOwnerFollow(): void {
    const mid: number = this.resolvedAnchorMid();
    if (mid <= 0) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可关注主播');
      return;
    }
    const nextFollow: boolean = !this.ownerFollowed;
    this.ownerFollowed = nextFollow;
    Haptics.tap();
    void BiliUpSpaceApi.modifyRelationDetailed(mid, nextFollow ? 1 : 2, 11).then((res: RelationActionResult) => {
      if (this.pageDisposed) {
        return;
      }
      if (!res.ok) {
        this.ownerFollowed = !nextFollow;
        Toast.err(res.message !== '' ? res.message : (nextFollow ? '关注失败' : '取消关注失败'));
      } else {
        Toast.ok(nextFollow ? '已关注主播' : '已取消关注');
      }
    });
  }

  private exitFullscreenBeforeSubRoute(): void {
    if (this.isFullscreen || this.pendingEnterFsToLandscape || this.pendingExitFsToPortrait) {
      this.clearPendingFullscreenTimers();
      this.modalBlockedOrientFlip = false;
      this.isFullscreen = false;
      this.screenLocked = false;
      this.resetVideoZoom(false);
      AppStorage.setOrCreate('playerFullscreenActive', false);
      this.syncStageDimensions();
      this.refreshLivePanelMetrics(true);
      this.syncKeepScreenOn(false);
      this.syncFsStatusTimer();
      this.exitFullscreenForPageLeave(PrefsStore.settings().autoRotatePlayer);
    }
  }

  private openUserSpace(
    mid: number,
    name: string,
    face: string = '',
    preferLiveReplay: boolean = false
  ): void {
    const upParam: UpSpaceRouteParam | null = buildLiveUserSpaceRoute(mid, name, face, preferLiveReplay);
    if (upParam === null) {
      Haptics.soft();
      Toast.info(resolveLiveUserProfileUnavailableHint(BiliHttp.hasLoginCookie()));
      return;
    }
    Haptics.tap();
    this.moreSheetOpen = false;
    this.dmComposeSheetOpen = false;
    this.medalSheetOpen = false;
    this.giftSheetOpen = false;
    this.dmSettingsSheetOpen = false;
    this.qualitySheetOpen = false;
    this.castSheetOpen = false;
    this.pickedLiveMsg = null;
    this.liveMentionOpen = false;
    this.exitFullscreenBeforeSubRoute();
    this.stack.pushPathByName('up_space', upParam);
  }

  private openAnchorSpace(preferLiveReplay: boolean = false): void {
    const mid: number = this.resolvedAnchorMid();
    if (mid <= 0) {
      Toast.info('正在加载主播信息，请稍候重试');
      const rid: number = this.currentRoomId();
      if (rid > 0) {
        void this.loadLiveRoomMeta(rid, this.sessionSeq, true);
      }
      return;
    }
    this.openUserSpace(mid, this.resolvedAnchorName(), this.resolvedAnchorFace(), preferLiveReplay);
  }

  private openGiftSheet(): void {
    const rid: number = this.currentRoomId();
    if (rid <= 0) {
      Toast.info('正在加载直播间信息，请稍候');
      return;
    }
    this.liveColorBarOpen = false;
    this.liveEmoteOpen = false;
    this.liveMentionOpen = false;
    this.pickedLiveMsg = null;
    this.sessionScope.cancelPage('live_hide_ctrl');
    this.giftSheetOpen = true;
    if (this.resolvedAnchorMid() <= 0) {
      void this.loadLiveRoomMeta(rid, this.sessionSeq, true);
    }
  }

  private handleLiveGiftSent(notice: LiveGiftSentNotice): void {
    if (this.pageDisposed) {
      return;
    }
    this.appendLocalLiveChatMsg(buildLiveSelfGiftChatMsg(notice, this.resolveSelfSenderIdentity(), Date.now()));
  }

  private openLoginFromGiftSheet(): void {
    this.giftSheetOpen = false;
    this.exitFullscreenBeforeSubRoute();
    this.stack.pushPathByName('login', null);
  }

  private openWebUrlFromGiftSheet(url: string, title: string): void {
    const clean: string = url.trim();
    if (clean === '') {
      return;
    }
    this.giftSheetOpen = false;
    this.exitFullscreenBeforeSubRoute();
    const webParam: WebRouteParam = {
      url: clean,
      title: title
    };
    this.stack.pushPathByName('web_view', webParam);
  }

  private openFansMedalSheet(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可管理直播粉丝牌');
      return;
    }
    Haptics.tap();
    this.medalSheetOpen = true;
    void BiliUserApi.fetchMyFansMedals().then((list: FansMedalItem[]) => {
      if (!this.pageDisposed) {
        this.fansMedals = list;
      }
    });
  }

  private buildCastRequest(): CastMediaRequest {
    const rid: number = this.currentRoomId();
    return {
      bvid: '',
      aid: rid,
      cid: 0,
      title: this.resolvedRoomTitle() !== '' ? this.resolvedRoomTitle() : ('直播间 ' + rid),
      cover: this.resolvedRoomCover(),
      durationSec: 0,
      startSec: 0,
      qn: this.currentLiveQn,
      danmaku: this.danmakuOn,
      isLive: true,
      roomId: rid,
      epId: 0,
      seasonId: 0,
      fallbackDirectUrl: ''
    };
  }

  private openCastSheet(): void {
    Haptics.tap();
    this.castSheetOpen = true;
    void CastManager.shared().scanDevices();
    if (this.avCtrl !== null) {
      this.castSessionReady = this.avCtrl.getAvSession() !== null && this.avCtrl.getAvSessionType() === 'video';
      void this.avCtrl.ensureSessionReady(true).then(() => {
        if (!this.pageDisposed) {
          this.castSessionReady = true;
        }
      });
    } else {
      this.castSessionReady = true;
    }
  }

  private async openInAppMiniWindow(customToast: string = ''): Promise<void> {
    const rid: number = this.currentRoomId();
    if (rid <= 0 || this.popCommitted || this.pageDisposed) {
      return;
    }
    this.exitingToMiniWindow = true;
    this.popCommitted = true;
    this.pageActive = false;
    this.bgListenCtrl.reset();
    this.pipCtrl.cancelPendingTimers();
    this.resetTransientGestureState();
    this.volCtrl.unmountPanel();
    this.clearPendingFullscreenTimers();
    SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    Haptics.tap();
    const payload: InAppPipPayload = {
      bvid: '',
      aid: rid,
      cid: 0,
      title: this.resolvedRoomTitle(),
      cover: this.resolvedRoomCover(),
      ownerName: this.resolvedAnchorName(),
      ownerMid: this.resolvedAnchorMid(),
      ownerFace: this.resolvedAnchorFace(),
      duration: 0,
      startMs: 0,
      quality: this.currentLiveQn,
      isLive: true,
      roomId: rid,
      videoWidth: this.videoW,
      videoHeight: this.videoH
    };
    const snapKey: string = InAppPipManager.makeMediaKey('', 0, rid, 0);
    PlayerPipSessionStore.saveLiveSnapshot(this.captureLivePipSnapshot(snapKey, rid));
    if (this.avCtrl !== null) {
      this.avCtrl.setPipStateListener(null);
      this.avCtrl.setPipVisibilityListener(null);
      this.avCtrl.setPipAutoFallbackListener(null);
      this.avCtrl.setManualBgListenResumeListener(null);
      await this.avCtrl.teardownPiPForExit('live_open_inapp_pip');
      this.pipCtrl.markExited();
      if (this.pageDisposed) {
        return;
      }
    }
    let handoffCtrl: AvPlayerController | null = null;
    if (!this.audioOnlyMode && this.avCtrl !== null && this.avCtrl.canSeamlessHandoff()) {
      handoffCtrl = this.avCtrl;
      this.avCtrl = null;
      handoffCtrl.setBackgroundPlayPolicy(AV_BG_PLAY_POLICY_DEFAULT);
      this.volCtrl.prepareAvCtrlForPipHandoff(handoffCtrl);
      handoffCtrl.detachCallbacks();
    } else if (this.avCtrl !== null) {
      const old: AvPlayerController = this.avCtrl;
      this.avCtrl = null;
      old.silenceAndPauseNow(true);
      await old.release();
    }
    this.colorPlan = this.colorHost.detachForHandoff(handoffCtrl);
    SafeArea.leaveWideGamut(this.wideGamutToken);
    Motion.beginTransitionPriority('live_pop', 480);
    InAppPipManager.open(payload, handoffCtrl, null, false, false);
    Toast.playerOk(customToast !== '' ? customToast : '已切入应用内悬浮小窗');
    if (!this.pageDisposed) {
      this.stack.pop();
    }
  }

  private selectSleepMinutes(mins: number): void {
    SleepTimerManager.shared().setTimer(mins, true, false, false);
  }

  private handleBackAction(): boolean {
    if (this.pendingEnterFsToLandscape || this.pendingExitFsToPortrait) {
      return true;
    }
    if (this.layoutAdjustOpen) {
      this.layoutAdjustOpen = false;
      this.scheduleHideControls();
      return true;
    }
    if (this.castSheetOpen) {
      this.castSheetOpen = false;
      return true;
    }
    if (this.medalSheetOpen) {
      this.medalSheetOpen = false;
      return true;
    }
    if (this.giftSheetOpen) {
      this.giftSheetOpen = false;
      return true;
    }
    if (this.dmComposeSheetOpen) {
      this.dmComposeSheetOpen = false;
      return true;
    }
    if (this.dmSettingsSheetOpen) {
      this.dmSettingsSheetOpen = false;
      return true;
    }
    if (this.qualitySheetOpen) {
      this.qualitySheetOpen = false;
      return true;
    }
    if (this.moreSheetOpen) {
      this.moreSheetOpen = false;
      return true;
    }
    if (this.sleepTimerSheetOpen) {
      this.sleepTimerSheetOpen = false;
      return true;
    }
    if (this.screenLocked) {
      this.controlsVisible = true;
      this.scheduleHideControls();
      Toast.playerInfo('画面已锁定，请先点击锁图标解锁');
      return true;
    }
    if (this.isFullscreen) {
      const fsBackAction: string = playerResolveLandscapeFsBackAction({
        isFullscreen: this.isFullscreen,
        fsCommentDrawerOpen: false,
        enteredFromLandscape: this.enteredFromLandscape,
        winW: this.winWidthVp,
        winH: this.winHeightVp,
        isLargeScreen: SafeArea.isLargeScreenFormFactor(),
        isMultiWindow: SafeArea.isCurrentMultiWindow(),
        fromStoryLandscapeFs: false
      });
      if (fsBackAction === 'pop_preserve_landscape') {
        if (this.bgListenCtrl.tryHandoffOnLeave(false, true)) {
          return true;
        }
        this.popCommitted = true;
        this.livePopDeferTeardown = true;
        this.livePopCleanupDone = false;
        this.pageActive = false;
        Motion.beginTransitionPriority('live_pop', 480);
        if (this.avCtrl !== null && !this.avCtrl.isDisposed()) {
          this.avCtrl.silenceAndPauseNow(true, true, true);
        }
        void this.pipCtrl.teardownForExit('live_back_preserve_land');
        this.stack.pop();
        return true;
      }
      this.toggleFullscreen(false);
      return true;
    }
    if (this.bgListenCtrl.tryHandoffOnLeave(false, false)) {
      return true;
    }
    this.popCommitted = true;
    this.livePopDeferTeardown = true;
    this.livePopCleanupDone = false;
    this.pageActive = false;
    Motion.beginTransitionPriority('live_pop', 480);
    if (this.avCtrl !== null && !this.avCtrl.isDisposed()) {
      this.avCtrl.silenceAndPauseNow(true, true, true);
    }
    void this.pipCtrl.teardownForExit('live_back');
    this.volCtrl.unmountPanel();
    this.stack.pop();
    return true;
  }

  private handleBackHomeAction(): void {
    if (this.popCommitted || this.pageDisposed || this.pendingEnterFsToLandscape || this.pendingExitFsToPortrait) {
      return;
    }
    Haptics.soft();
    this.moreSheetOpen = false;
    this.layoutAdjustOpen = false;
    this.castSheetOpen = false;
    this.medalSheetOpen = false;
    this.giftSheetOpen = false;
    this.dmComposeSheetOpen = false;
    this.dmSettingsSheetOpen = false;
    this.qualitySheetOpen = false;
    this.sleepTimerSheetOpen = false;
    this.clearPendingFullscreenTimers();
    if (this.isFullscreen) {
      this.isFullscreen = false;
      this.screenLocked = false;
      void SafeArea.setFullscreenPlayer(false, false, false, false);
    }
    if (this.bgListenCtrl.tryHandoffOnLeave(true, false)) {
      return;
    }
    this.popCommitted = true;
    this.pageActive = false;
    Motion.beginTransitionPriority('live_pop', 480);
    SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    void this.pipCtrl.teardownForExit('live_back_home');
    this.volCtrl.unmountPanel();
    AppStorage.setOrCreate('shellTab', 0);
    AppStorage.setOrCreate('dockHidden', false);
    if (this.stack.size() > 1) {
      this.stack.clear(true);
    } else {
      this.stack.pop();
    }
  }

  private cleanupDeferredLivePopSideEffects(): void {
    Motion.endTransitionPriority('live_pop');
    if (!this.popCommitted || this.livePopCleanupDone) {
      return;
    }
    this.livePopCleanupDone = true;
    this.livePopDeferTeardown = false;
    if (this.liveWs !== null) {
      this.liveWs.disconnect();
      this.liveWs = null;
    }
    if (!this.exitingToMiniWindow && this.avCtrl !== null) {
      const ctrl: AvPlayerController = this.avCtrl;
      this.avCtrl = null;
      ctrl.setPipStateListener(null);
      ctrl.setPipVisibilityListener(null);
      ctrl.setPipAutoFallbackListener(null);
      ctrl.setManualBgListenResumeListener(null);
      if (!ctrl.isDisposed()) {
        ctrl.silenceAndPauseNow(true);
      }
      PlayerSessionScope.scheduleDetached(24, () => {
        void ctrl.release();
      });
    }
    AppStorage.setOrCreate('playerRouteActive', false);
    AppStorage.setOrCreate('playerFullscreenActive', false);
    SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    SafeArea.leavePlayerOrientationScope(this.playerOrientToken);
    if (!SafeArea.isPlayerOrientationManaged()) {
      PlayerSessionScope.scheduleDetached(48, () => {
        HomeRcmdCache.onPlayerRouteExited();
      });
    }
    if (this.isFullscreen) {
      this.exitFullscreenForPageLeave(true);
    } else {
      void SafeArea.releasePlayerPortraitLock();
    }
    SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
    SafeArea.leaveWideGamut(this.wideGamutToken);
    SafeArea.leaveStatusBarHidden(this.statusBarHiddenToken);
    SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
  }

  private teardownLiveResources(): void {
    Motion.endTransitionPriority('live_pop');
    this.bgListenCtrl.reset();
    this.pipCtrl.resetForDispose();
    this.dmHitBridge.setMirror(null);
    this.clearPendingFullscreenTimers();
    this.clearOrientationTransitionTimer();
    this.modalBlockedOrientFlip = false;
    this.volCtrl.release();
    SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    this.sessionScope.dispose();
    this.fsStatusModel.release();
    this.colorCapUnsub();
    this.colorCapUnsub = () => {};
    this.colorHost.dispose();
    if (!this.livePopCleanupDone) {
      SafeArea.leaveWideGamut(this.wideGamutToken);
    }
    this.liveDanmakuBatch = [];
    this.commitLiveDanmakus([]);
    this.liveSuperChats = [];
    this.liveReplyTarget = null;
    this.liveMentionOpen = false;
    this.liveEmotesPrefetchedRoomId = 0;
    this.lastLiveSentMark = { text: '', emoticonUnique: '', idStr: '', sentAtMs: 0 };
    this.dmHitBridge.clearLive();
    this.livePanelData.clear();
    if (this.castUnsub !== null) {
      this.castUnsub();
      this.castUnsub = null;
    }
    if (this.liveWs !== null) {
      this.liveWs.disconnect();
      this.liveWs = null;
    }
    if (!this.exitingToMiniWindow && this.avCtrl !== null) {
      const ctrl: AvPlayerController = this.avCtrl;
      this.avCtrl = null;
      ctrl.setPipStateListener(null);
      ctrl.setPipVisibilityListener(null);
      ctrl.setPipAutoFallbackListener(null);
      ctrl.setManualBgListenResumeListener(null);
      if (!ctrl.isDisposed()) {
        ctrl.silenceAndPauseNow(true);
      }
      PlayerSessionScope.scheduleDetached(24, () => {
        void ctrl.release();
      });
    }
    KeyboardShortcuts.unregisterPlayerActionHandler(this.shortcutToken);
    KeyboardShortcuts.unregisterBackHandler(this.shortcutToken);
    KeyboardShortcuts.setPlayerFunctionShortcutReady(false);
    void SafeArea.setScreenBrightness(-1);
    AppStorage.setOrCreate('playerRouteActive', false);
    AppStorage.setOrCreate('playerFullscreenActive', false);
    if (!this.livePopCleanupDone) {
      SafeArea.leavePlayerOrientationScope(this.playerOrientToken);
      if (!SafeArea.isPlayerOrientationManaged()) {
        HomeRcmdCache.onPlayerRouteExited();
      }
      if (this.isFullscreen) {
        this.exitFullscreenForPageLeave(true);
      } else {
        void SafeArea.releasePlayerPortraitLock();
      }
      SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
      SafeArea.leaveStatusBarHidden(this.statusBarHiddenToken);
      SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
    }
  }

  private exitFullscreenForPageLeave(restoreAutoRotate: boolean): void {
    const cfg: AppSettings = PrefsStore.settings();
    const keepLand: boolean = playerShouldPreserveLandscapeOnPageExit({
      winW: this.winWidthVp,
      winH: this.winHeightVp,
      enteredFromLandscape: this.enteredFromLandscape,
      isLargeScreen: SafeArea.isLargeScreenFormFactor(),
      isMultiWindow: SafeArea.isCurrentMultiWindow(),
      isSystemRotationLocked: SafeArea.isSystemRotationLocked(),
      autoRotatePlayer: cfg.autoRotatePlayer,
      lockNonPlayerPortrait: cfg.lockNonPlayerPortrait
    });
    if (keepLand) {
      void SafeArea.exitFullscreenPreserveOrientation();
    } else {
      const allowAutoRotate: boolean = shouldAllowAutoRotateOnExitToNonPlayer(
        cfg.lockNonPlayerPortrait,
        restoreAutoRotate
      );
      void SafeArea.setFullscreenPlayer(false, false, false, allowAutoRotate);
    }
  }

  private updateLiveVideoDimensions(w: number, h: number): void {
    if (w <= 0 || h <= 0) {
      return;
    }
    const wasPortrait: boolean = geoIsPortraitVideo(this.videoW, this.videoH);
    const wasEffectivePortrait: boolean = this.isEffectivePortraitLiveForOrientation();
    this.videoW = w;
    this.videoH = h;
    if (this.avCtrl !== null) {
      this.avCtrl.syncPipContentSize(w, h);
    }
    const nowPortrait: boolean = geoIsPortraitVideo(w, h);
    const nowEffectivePortrait: boolean = this.isEffectivePortraitLiveForOrientation();
    if (!this.userOverrodeAspectInVideo) {
      const defAspect: string = playerResolveDefaultAspectMode(nowPortrait);
      if (this.aspectMode !== defAspect) {
        this.aspectMode = defAspect;
      }
    }
    this.syncColorDisplayState();
    if (!this.isFullscreen && !this.windowRotating && !this.isOrientationTransitioning) {
      this.syncStageDimensions();
      this.refreshLivePanelMetrics(false);
    } else {
      this.clampVideoPan();
    }
    if ((wasPortrait !== nowPortrait || wasEffectivePortrait !== nowEffectivePortrait) &&
      this.pageActive && !this.pageDisposed && !this.popCommitted) {
      const cfg: AppSettings = PrefsStore.settings();
      void SafeArea.syncPlayerAutoRotatePolicy(cfg.autoRotatePlayer, this.isFullscreen, nowEffectivePortrait);
      if (this.isFullscreen) {
        void SafeArea.syncLandscapeMultiWindowForPlayer(true, this.resolveEffectivePortraitFs(false, true));
      }
      this.syncGravitySensorWatch();
    }
  }

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.pageActive = true;
    this.pipCtrl.resetForAppear();
    this.dmHitBridge.setMirror(this.pipCtrl.getPipDanmakuBridge());
    this.userOverrodeAspectInVideo = false;
    this.userOverrodeAspectInFullscreen = false;
    const cfg: AppSettings = PrefsStore.settings();
    const forceAutoPlayFromBgListen: boolean = this.param.fromBgListen === true && this.param.bgListenWasPlaying === true;
    const livePred: PlayerSessionAutoPlayPrediction = predictPlayerSessionAutoPlay({
      adoptedLive: false,
      adoptedIsPlaying: false,
      forceAutoPlay: forceAutoPlayFromBgListen,
      autoPlayOnEnter: cfg.liveAutoPlayOnEnter,
      autoPlayWifiOnly: false,
      isCellular: false,
      isOffline: false,
      isBangumi: false,
      isLive: true,
      bypassNetworkHold: false,
      dataSaverReadMode: false,
      cellularWarn: false
    });
    const deferAudioInterruptOnEntry: boolean = playerShouldDeferAudioInterruptOnEntry({
      adoptedLive: this.param.fromInAppPip === true || InAppPipManager.hasExpandHandoff(),
      fromInAppPip: this.param.fromInAppPip === true,
      fromBgListen: this.param.fromBgListen === true,
      willAutoPlay: livePred.willAutoPlay,
      hasActiveAudioSession: AudioPlayerManager.shared().hasActiveSession()
    });
    if (!deferAudioInterruptOnEntry) {
      AudioPlayerManager.shared().pauseForVideoPlayerEntry();
      if (this.param.fromInAppPip !== true && !InAppPipManager.hasExpandHandoff()) {
        AvPlayerController.silenceActiveOwnerOnNewPlayerEntry(null);
      }
    } else if (this.param.fromInAppPip !== true && !InAppPipManager.hasExpandHandoff()) {
      AvPlayerController.silenceActiveOwnerOnNewPlayerEntry(AudioPlayerManager.shared().getActiveController());
    }
    HeroTransition.clearPendingPlayerSource();
    this.autoSystemPipEnabled = cfg.autoSystemPipOnBackground;
    this.syncAutoRotatePrefsState(cfg);
    this.liveAnchorMid = this.param.ownerMid > 0 ? Math.floor(this.param.ownerMid) : 0;
    this.liveAnchorName = this.param.ownerName;
    this.liveAnchorFace = this.param.ownerFace;
    this.liveRoomTitle = this.param.title;
    this.liveRoomCover = this.param.cover;
    if (this.param.videoWidth !== undefined && this.param.videoWidth > 0 &&
      this.param.videoHeight !== undefined && this.param.videoHeight > 0) {
      this.videoW = this.param.videoWidth;
      this.videoH = this.param.videoHeight;
    }
    this.aspectMode = playerResolveDefaultAspectMode(geoIsPortraitVideo(this.videoW, this.videoH));
    SafeArea.enterDarkSurface(this.darkBarToken);
    this.syncLiveStatusBarHiddenScope();
    SafeArea.enterPlayerOrientationScope(this.playerOrientToken);
    this.lastLargeScreen = SafeArea.isLargeScreenFormFactor();
    this.lastFoldDisplayMode = AppStorage.get<number>('foldDisplayMode') ?? 0;
    this.lastFoldState = AppStorage.get<string>('foldState') ?? 'folded';
    this.pendingFoldModeReconcile = false;
    this.foldTransitionSuppressUntil = 0;
    this.pendingManualOrient = '';
    this.autoRotateSuppressUntil = 0;
    this.gravitySuppressedTarget = '';
    this.modalBlockedOrientFlip = false;
    const initWinW: number = Adaptive.currentWidthVp();
    const initWinH: number = Adaptive.currentHeightVp();
    this.lastWinLandscape = initWinW > initWinH && initWinH > 0;
    this.enteredFromLandscape = playerDetectEnteredFromLandscape(
      initWinW,
      initWinH,
      this.lastLargeScreen,
      SafeArea.isCurrentMultiWindow()
    );
    const largeScreenDirectFs: boolean = playerShouldEnterLargeScreenDirectFullscreen({
      enabled: cfg.largeScreenDirectFullscreen,
      restoringSession: this.param.fromInAppPip === true || this.param.fromBgListen === true || InAppPipManager.hasExpandHandoff(),
      isLargeScreen: this.lastLargeScreen,
      isMultiWindow: SafeArea.isCurrentMultiWindow(),
      hasCommentJump: false,
      audioOnlyMode: this.audioOnlyMode
    });
    this.armNavPushTransitionIfNeeded();
    if (playerShouldEnterLandscapeFsOnAppear({
      enteredFromLandscape: this.enteredFromLandscape,
      canAutoRotate: this.canAutoRotateFullscreen(),
      isFullscreen: this.isFullscreen,
      isLargeScreen: this.lastLargeScreen,
      isMultiWindow: SafeArea.isCurrentMultiWindow()
    }) || playerShouldEnterAutoFullscreenOnAppear({
      canAutoRotate: this.canAutoRotateFullscreen(),
      isNowLandscape: this.lastWinLandscape,
      isFullscreen: this.isFullscreen,
      isLargeScreen: this.lastLargeScreen
    }) || largeScreenDirectFs) {
      this.isFullscreen = true;
      AppStorage.setOrCreate('playerFullscreenActive', true);
      void SafeArea.setFullscreenPlayer(true, false, true, cfg.autoRotatePlayer, false);
      SafeArea.refreshCutout();
    } else if (!this.isFullscreen && !this.navPushTransitionActive) {
      void SafeArea.syncPlayerAutoRotatePolicy(
        cfg.autoRotatePlayer,
        this.isFullscreen,
        this.isEffectivePortraitLiveForOrientation()
      );
    }
    if (!this.navPushTransitionActive) {
      this.syncGravitySensorWatch();
    } else {
      this.deferredPostPushShownSync = true;
    }
    this.syncStageDimensions();
    this.refreshLivePanelMetrics(true);
    this.colorHost.setOnRuntimeError((kind: 'vpe') => {
      this.handleColorPipelineFallback(kind);
    });
    this.colorCapUnsub = subscribeColorCapabilityChange(() => {
      if (!this.pageDisposed) {
        this.syncColorDisplayState();
      }
    });
    this.syncColorDisplayState();
    AppStorage.setOrCreate('playerRouteActive', true);
    this.castUnsub = CastManager.shared().subscribe((snap: CastStateSnapshot) => {
      if (!this.pageDisposed) {
        this.castState = snap;
      }
    });
    this.sleepStopUnsub = SleepTimerManager.shared().registerStopHandler('live_' + this.playerOrientToken, () => {
      if (this.pageDisposed) {
        return;
      }
      if (this.avCtrl !== null) {
        this.avCtrl.pause();
      }
      this.isPlaying = false;
      this.isBuffering = false;
      this.controlsVisible = true;
      this.syncKeepScreenOn(false);
    });
    KeyboardShortcuts.setPlayerFunctionShortcutReady(true);
    KeyboardShortcuts.registerBackHandler(this.shortcutToken, (): boolean => {
      if (this.pageDisposed || !this.pageActive) {
        return false;
      }
      return this.handleBackAction();
    });
    KeyboardShortcuts.registerPlayerActionHandler(this.shortcutToken, (action: string): boolean => {
      if (this.pageDisposed || !this.pageActive ||
        AppStorage.get<boolean>(StorageKeys.AUDIO_PLAYER_SHEET_OPEN) === true) {
        return false;
      }
      if (action === 'play_pause' && this.avCtrl !== null) {
        this.handleLiveUserPlayPause();
        return true;
      }
      if (action === 'fullscreen') {
        this.toggleFullscreen();
        return true;
      }
      if (action === 'danmaku') {
        this.toggleDanmakuQuick();
        return true;
      }
      if (action === 'mute') {
        this.volCtrl.toggleKeyboardMute();
        return true;
      }
      if (action === 'vol_up') {
        this.volCtrl.adjustKeyboardVolume(0.1);
        return true;
      }
      if (action === 'vol_down') {
        this.volCtrl.adjustKeyboardVolume(-0.1);
        return true;
      }
      return false;
    });
    if (!this.navPushTransitionActive) {
      this.volCtrl.scheduleWarmup(260);
    }
    this.awaitingManualStart = shouldAwaitManualStartOnSessionStart(livePred, false);
    const initLiveCtrlVisible: boolean = resolveControlsVisibleOnSessionStart({
      showControlsOnAutoPlay: cfg.showControlsOnAutoPlay,
      willAutoPlay: livePred.willAutoPlay,
      awaitingManualStart: this.awaitingManualStart
    });
    this.controlsVisible = initLiveCtrlVisible;
    if (!initLiveCtrlVisible) {
      this.sessionScope.cancelPage('live_hide_ctrl');
    }
    const rid: number = this.currentRoomId();
    if (rid > 0) {
      void this.startLivePlayback(rid, false, false, forceAutoPlayFromBgListen);
    }
  }

  private buildNavPushGuardHooks(): NavPushGuardHooks {
    return {
      bindLifecycle: (onStart: (isPush: boolean) => void, onEnd: (isPush: boolean) => void): void => {
        this.pageTrans.setTransitionLifecycle(onStart, onEnd);
      },
      scheduleGuard: (delayMs: number, fn: () => void): void => {
        this.sessionScope.schedulePage('live_nav_push_guard', delayMs, fn);
      },
      cancelGuard: (): void => {
        this.sessionScope.cancelPage('live_nav_push_guard');
      },
      onActiveChange: (active: boolean): void => {
        if (this.navPushTransitionActive !== active) {
          this.navPushTransitionActive = active;
        }
      },
      onSettled: (): void => {
        this.onLiveNavPushSettled();
      },
      onPopSettled: (): void => {
        if (this.popCommitted && !this.pageDisposed && !this.isStillTopDestination()) {
          this.cleanupDeferredLivePopSideEffects();
        }
      },
      isDisposedOrPopped: (): boolean => this.pageDisposed || this.popCommitted
    };
  }

  private armNavPushTransitionIfNeeded(): void {
    const fsBusy: boolean = this.pendingEnterFsToLandscape || this.pendingExitFsToPortrait ||
      this.isOrientationTransitioning || this.windowRotating;
    const navSpec = resolveNavPageChoreography(this.animationSpeed, AppStorage.get<string>('motionMode'), true);
    const armed: boolean = this.navPushGuard.arm(
      { heroActive: false, windowRotating: AppStorage.get<boolean>('windowRotating') === true, isFullscreenTransitionBusy: fsBusy },
      navSpec.push.nominalMs,
      this.buildNavPushGuardHooks()
    );
    if (armed) {
      this.liveDanmakuMounted = false;
    }
  }

  private flushDeferredLiveSecondaryWork(): void {
    if (this.pageDisposed || this.popCommitted) {
      return;
    }
    const seq: number = this.pendingSecondarySeq;
    const rid: number = this.pendingSecondaryRoomId;
    const keepWs: boolean = this.pendingSecondaryKeepWs;
    const restored: boolean = this.pendingSecondaryRestoredSnap;
    this.pendingSecondaryRoomId = 0;
    this.pendingSecondarySeq = -1;
    this.pendingSecondaryRestoredSnap = false;
    this.pendingSecondaryKeepWs = false;
    let metaTask: Promise<LiveRoomBrief | null> | null = null;
    if (rid > 0 && seq === this.sessionSeq) {
      if (!keepWs || this.liveWs === null) {
        this.ensureSelfProfileWarm();
        const wsRoomId: number = this.liveRealRoomId > 0 ? this.liveRealRoomId : rid;
        this.connectLiveWs(wsRoomId);
        if (this.liveDanmakus.length === 0) {
          void this.loadLiveHistory(wsRoomId);
        }
      }
      const hasAnchorMeta: boolean = this.liveAnchorMid > 0 && this.liveAnchorName !== '' && this.liveAnchorFace !== '';
      if (!keepWs || !hasAnchorMeta) {
        metaTask = this.loadLiveRoomMeta(rid, seq, restored);
      }
      const realId: number = this.liveRealRoomId > 0 ? this.liveRealRoomId : rid;
      this.prefetchLiveRoomEmotes(realId);
      if (this.liveAnchorMid > 0 && this.ownerFans < 0) {
        this.loadOwnerMeta(this.liveAnchorMid);
      }
    }
    const histRid: number = this.pendingHistoryRecordRoomId;
    const histStatus: number = this.pendingHistoryRecordStatus;
    const histSeq: number = this.pendingHistoryRecordSeq;
    this.pendingHistoryRecordRoomId = 0;
    this.pendingHistoryRecordSeq = -1;
    if (histRid > 0 && histSeq === this.sessionSeq) {
      void this.recordLiveWatchHistory(histRid, histStatus, metaTask);
    }
  }

  private onLiveNavPushSettled(): void {
    if (this.pageDisposed || this.popCommitted || !this.pageActive) {
      return;
    }
    const needPostSync: boolean = this.deferredPostPushShownSync;
    this.deferredPostPushShownSync = false;
    this.sessionScope.schedulePage('live_nav_post_sync', 24, () => {
      if (this.pageDisposed || this.popCommitted || !this.pageActive) {
        return;
      }
      if (!this.liveDanmakuMounted) {
        this.liveDanmakuMounted = true;
      }
      this.flushDeferredLiveSecondaryWork();
      if (needPostSync) {
        Adaptive.refreshFromWindow(false);
        SafeArea.scheduleSettledInsetsRefresh();
        if (!this.isFullscreen) {
          void SafeArea.syncPlayerAutoRotatePolicy(
            PrefsStore.settings().autoRotatePlayer,
            this.isFullscreen,
            this.isEffectivePortraitLiveForOrientation()
          );
        }
        this.syncGravitySensorWatch();
        this.pipCtrl.flushDeferredAfterTransition();
        this.syncAutoSystemPiP();
        if (!this.appInBackground && !AvPlayerController.isAppInBackground()) {
          this.volCtrl.scheduleWarmup(220);
        }
      }
    });
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.pageActive = false;
    this.awaitingManualStart = false;
    this.manualStartRequestedSeq = -1;
    this.liveLoadInFlightSeq = -1;
    if (this.sleepStopUnsub !== null) {
      this.sleepStopUnsub();
      this.sleepStopUnsub = null;
    }
    this.pageTrans.unbind();
    this.capturingVideoFrame = false;
    this.splitDragStageW = -1;
    this.resetTransientGestureState();
    this.brightHaptics.reset();
    this.volCtrl.resetGestureHaptics();
    this.teardownLiveResources();
  }

  @Builder
  qualitySheet() {
    PlayerQualitySheetView({
      isLive: true,
      liveOptions: resolveLiveQualityOptions(this.liveQualities),
      currentLiveQn: this.currentLiveQn,
      acceptQuality: [80],
      currentQuality: 80,
      hasDashVideos: false,
      hasTrackForQnFn: () => false,
      onSelectLiveQn: (qn: number) => {
        void this.switchLiveQuality(qn);
      },
      onSelectVodQn: () => {}
    })
  }

  @Builder
  dmSettingsSheet() {
    DanmakuQuickPanel({
      isLive: true,
      isStory: false,
      bottomInset: this.bottomInset,
      onSettingsChanged: () => {
        this.onDanmakuSettingsRev();
      }
    })
  }

  @Builder
  dmComposeSheet() {
    PlayerDanmakuComposeSheetView({
      isLive: true,
      liveRoomId: this.currentRoomId(),
      danmakuOn: this.danmakuOn,
      dmSendMode: this.dmSendMode,
      dmSendFontSize: 25,
      dmSendColorDec: this.dmSendColorDec,
      dmDraft: this.dmDraft,
      liveReplyMid: this.liveReplyTarget !== null ? this.liveReplyTarget.mid : 0,
      liveReplyUname: this.liveReplyTarget !== null ? this.liveReplyTarget.uname : '',
      liveMentionCandidates: this.buildLiveMentionCandidates(),
      onOpenSettings: () => {
        this.dmComposeSheetOpen = false;
        this.handoffToSheet(() => {
          this.dmSettingsSheetOpen = true;
        });
      },
      onToggleDanmaku: (on: boolean) => {
        this.danmakuOn = on;
        this.saveDanmakuPrefs();
        this.pipCtrl.syncDanmakuConfig();
        this.syncAutoSystemPiP();
      },
      onSelectMode: (m: number) => {
        this.dmSendMode = m;
      },
      onSelectColor: (c: number) => {
        this.dmSendColorDec = c;
      },
      onDraftChange: (v: string) => {
        this.dmDraft = v;
      },
      onSend: () => {
        this.sendLiveDanmakuNow(this.dmDraft, true);
      },
      onSendLiveSticker: (item: LiveEmoteItem, pkg: LiveEmotePackage) => {
        this.sendLiveStickerNow(item, pkg, true);
      },
      onLiveEmotesLoaded: () => {
        this.liveEmoteRev += 1;
      },
      onSelectLiveReply: (target: LiveReplyTarget, fromInlineQuery: boolean) => {
        this.selectLiveReplyTarget(target, fromInlineQuery, true);
      },
      onClearLiveReply: () => {
        this.liveReplyTarget = null;
      },
      onOpenLiveUserSpace: (target: LiveReplyTarget) => {
        this.openUserSpace(target.mid, target.uname, target.face ?? '');
      }
    })
  }

  @Builder
  giftSheet() {
    LiveGiftSheetView({
      roomId: this.currentRoomId(),
      areaId: this.liveAreaId,
      parentAreaId: this.liveParentAreaId,
      anchorMid: this.resolvedAnchorMid(),
      anchorName: PrefsStore.formatUpName(this.resolvedAnchorMid(), this.resolvedAnchorName()),
      isFullscreen: this.isFullscreen,
      isLandscape: this.isLandscapeFullscreen() || (this.winWidthVp > this.winHeightVp && this.winHeightVp < 540),
      onGiftSent: (notice: LiveGiftSentNotice) => {
        this.handleLiveGiftSent(notice);
      },
      onOpenLogin: () => {
        this.openLoginFromGiftSheet();
      },
      onOpenWebUrl: (url: string, title: string) => {
        this.openWebUrlFromGiftSheet(url, title);
      }
    })
  }

  @Builder
  fansMedalSheet() {
    PlayerFansMedalSheetView({
      fansMedals: this.fansMedals,
      onWearMedal: (medalId: number, medalName: string) => {
        if (medalId === 0) {
          Haptics.soft();
          void BiliUserApi.wearFansMedal(0).then((ok: boolean) => {
            if (ok) {
              this.sessionSelfMedalName = '';
              this.sessionSelfMedalLevel = 0;
              Toast.ok('已卸下粉丝勋章');
              this.medalSheetOpen = false;
            } else {
              Toast.err('操作失败');
            }
          });
        } else {
          Haptics.confirm();
          void BiliUserApi.wearFansMedal(medalId).then((ok: boolean) => {
            if (ok) {
              this.sessionSelfMedalName = '';
              this.sessionSelfMedalLevel = 0;
              Toast.ok('已佩戴「' + medalName + '」');
              this.medalSheetOpen = false;
            } else {
              Toast.err('佩戴失败');
            }
          });
        }
      }
    })
  }

  @Builder
  castSheet() {
    PlayerCastSheetView({
      castState: this.castState,
      castSessionReady: this.castSessionReady,
      castManualIp: this.castManualIp,
      onManualIpChange: (v: string) => {
        this.castManualIp = v;
      },
      onExitRemoteCast: () => {
        Haptics.soft();
        this.avCtrl?.setRemoteCastActive(false);
        void CastManager.shared().stopCasting();
      },
      onSelectDevice: (dev: CastDevice) => {
        if (this.castState.connectingDeviceId !== '') {
          return;
        }
        Haptics.confirm();
        this.avCtrl?.pause();
        void CastManager.shared().castToDevice(dev, this.buildCastRequest()).then((ok: boolean) => {
          if (ok) {
            this.avCtrl?.setRemoteCastActive(true);
            Haptics.success();
            Toast.ok('已投屏到 ' + dev.name);
          } else {
            const errTip: string = CastManager.shared().snapshot().statusText;
            Toast.err(errTip !== '' ? errTip : '投屏失败');
          }
        });
      }
    })
  }

  @Builder
  moreOptionsSheet() {
    PlayerMoreOptionsSheetView({
      isLive: true,
      isFullscreen: this.isFullscreen,
      isWideSplit: this.isWideSplitLayout(),
      currentQualityLabel: resolveLiveQualityBadge(this.liveQualities, this.currentLiveQn),
      liveAudioBoostMode: this.liveAudioBoostMode,
      liveLoudnessGainDb: this.liveLoudnessGainDb,
      isHdrActive: this.colorPlan.effectiveMode === 'native_hdr',
      sdrFullColorMode: this.playbackRev >= 0 ? PrefsStore.settings().sdrFullColorMode : SDR_FULL_COLOR_OFF,
      sdrFullColorEffective: this.colorPlan.effectiveMode,
      sdrFullColorSystemAiHdrEnabled: getCachedSystemAiHdrEnabled(),
      aiHdrSupported: isAiHdrHardwareSupported(),
      vpeHardwareSupported: isVpeSdr2HdrHardwareSupported(),
      playbackSpeed: 1.0,
      videoW: this.videoW,
      videoH: this.videoH,
      aspectMode: this.aspectMode,
      effectiveAspectMode: this.effectiveRenderAspectMode(),
      nonFsFillAdaptive: this.playerNonFsFillAdaptive,
      audioOnlyMode: this.audioOnlyMode,
      screenLocked: this.screenLocked,
      keepScreenOn: this.playbackRev >= 0 ? PrefsStore.settings().keepScreenOn : true,
      vrModeActive: false,
      isVideoZoomed: this.isVideoZoomed(),
      videoScale: this.videoScale,
      isCasting: this.castState.protocol !== 'none',
      videoMirrored: this.videoMirrored,
      autoSystemPipEnabled: this.autoSystemPipEnabled,
      autoRotateMode: this.autoRotateMode,
      autoRotateLargeScreenFs: this.autoRotateLargeScreenFs,
      fullscreenClockMode: this.liveFullscreenClockMode(),
      fullscreenClockShowTime: this.playbackRev >= 0 ? this.fsStatusFlags().time : true,
      fullscreenClockShowBattery: this.playbackRev >= 0 ? this.fsStatusFlags().battery : false,
      fullscreenClockShowNetwork: this.playbackRev >= 0 ? this.fsStatusFlags().network : false,
      fullscreenStatusSide: this.playbackRev >= 0 ? resolveFsStatusQuickSide(PrefsStore.settings().playerLayout) : 'top_right',
      sleepRemainSec: this.sleepRemainSec,
      sleepModeMin: this.sleepModeMin,
      sleepCustomEditorOpen: this.sleepCustomEditorOpen,
      sleepCustomInput: this.sleepCustomInput,
      bottomInset: this.bottomInset,
      showNotInterested: this.currentRoomId() > 0,
      notInterestedMarked: this.isCurrentLiveDisliked(),
      notInterestedAutoNext: this.playbackRev >= 0 ? PrefsStore.settings().notInterestedAutoNext : true,
      currentVideoKey: 'live_' + String(this.currentRoomId()),
      currentVideoTitle: this.resolvedRoomTitle(),
      currentOwnerName: this.resolvedAnchorName(),
      currentOwnerMid: this.resolvedAnchorMid(),
      currentZoneName: '',
      showBackHomeTile: true,
      onOpenQualitySheet: () => {
        Haptics.tap();
        this.moreSheetOpen = false;
        this.handoffToSheet(() => {
          this.qualitySheetOpen = true;
        });
      },
      onSetLiveAudioBoostMode: (mode: string) => {
        const nextMode: string = normalizeLiveAudioBoostMode(mode);
        Haptics.tick();
        this.liveAudioBoostMode = nextMode;
        const cfg: AppSettings = PrefsStore.settings();
        if (cfg.liveAudioBoostMode !== nextMode) {
          cfg.liveAudioBoostMode = nextMode;
          PrefsStore.saveSettings(cfg);
        }
        if (this.avCtrl !== null) {
          this.avCtrl.setLiveAudioBoostMode(nextMode);
          this.liveLoudnessGainDb = this.avCtrl.getActiveLoudnessGainDb();
        } else {
          this.liveLoudnessGainDb = liveAudioBoostFixedGainDb(normalizeLiveAudioBoostMode(nextMode));
        }
        Toast.playerInfo(liveAudioBoostToastText(nextMode));
      },
      onApplyAspectMode: (m: string) => {
        Haptics.tick();
        this.userOverrodeAspectInVideo = true;
        this.userOverrodeAspectInFullscreen = this.isFullscreen && m === 'fill';
        this.aspectMode = m;
        this.resetVideoZoom(false);
        if (!this.isFullscreen && !this.windowRotating && !this.isOrientationTransitioning) {
          this.syncStageDimensions();
          this.refreshLivePanelMetrics(false);
        }
        const cfg: AppSettings = PrefsStore.settings();
        if (cfg.lockAspectRatio) {
          if (geoIsPortraitVideo(this.videoW, this.videoH)) {
            cfg.portraitAspectRatio = m;
          } else {
            cfg.landscapeAspectRatio = m;
            cfg.savedAspectRatio = m;
          }
          PrefsStore.saveSettings(cfg);
        }
        Toast.playerInfo(formatAspectModeAppliedToast(
          m,
          aspectLabelOf(m),
          this.isFullscreen,
          this.isWideSplitLayout(),
          this.videoW,
          this.videoH,
          this.playerNonFsFillAdaptive,
          this.effectiveRenderAspectMode(),
          this.playerLandscapeFsFillKeepFit
        ));
      },
      onSetSdrFullColorMode: (mode: string) => {
        this.applySdrFullColorMode(mode);
      },
      onApplyVideoScalePreset: (sc: number) => {
        this.applyVideoScalePreset(sc);
      },
      onOpenCast: () => {
        this.moreSheetOpen = false;
        this.handoffToSheet(() => {
          this.openCastSheet();
        });
      },
      onOpenSleepTimer: () => {
        Haptics.tap();
        this.moreSheetOpen = false;
        this.handoffToSheet(() => {
          this.sleepTimerSheetOpen = true;
        });
      },
      onToggleAudioOnly: () => {
        Haptics.tap();
        this.moreSheetOpen = false;
        this.resetTransientGestureState();
        this.setLiveAudioOnlyMode(!this.audioOnlyMode, true);
      },
      onToggleMirror: () => {
        Haptics.tick();
        this.videoMirrored = !this.videoMirrored;
        Toast.playerInfo(this.videoMirrored ? '已开启画面水平镜像' : '已关闭画面镜像');
      },
      onToggleScreenLock: () => {
        this.moreSheetOpen = false;
        this.toggleScreenLock();
      },
      onToggleKeepScreenOn: () => {
        const nextOn: boolean = !PrefsStore.settings().keepScreenOn;
        Haptics.toggle(nextOn);
        PrefsStore.setKeepScreenOn(nextOn);
        this.syncKeepScreenOn(true);
        Toast.playerOk(nextOn ? '已开启播放时保持屏幕常亮' : '已关闭播放常亮，将按系统时间息屏');
      },
      onOpenDmSettings: () => {
        this.moreSheetOpen = false;
        this.handoffToSheet(() => {
          this.dmSettingsSheetOpen = true;
        });
      },
      onOpenLiveAnchorSpace: () => {
        this.openAnchorSpace(false);
      },
      onOpenInAppMiniWindow: () => {
        this.moreSheetOpen = false;
        void this.openInAppMiniWindow();
      },
      onTriggerPiP: () => {
        this.moreSheetOpen = false;
        this.pipCtrl.triggerManualPiP();
      },
      onToggleAutoSystemPip: () => {
        this.pipCtrl.toggleAutoSetting();
      },
      onCopyLink: () => {
        const rid: number = this.currentRoomId();
        if (rid > 0 && Format.copyText('https://live.bilibili.com/' + rid)) {
          Haptics.success();
          Toast.ok('已复制直播间链接');
        }
      },
      onCaptureVideoFrame: () => {
        void this.captureCurrentLiveFrame(true);
      },
      onSetAutoRotateMode: (rm: string) => {
        this.setAutoRotateMode(rm);
      },
      onToggleAutoRotateLargeScreenFs: () => {
        this.toggleAutoRotateLargeScreenFs();
      },
      onSetFullscreenClockMode: (cm: string) => {
        this.setLiveFullscreenClockMode(cm);
      },
      onToggleFullscreenStatusItem: (item: 'time' | 'battery' | 'network') => {
        this.toggleLiveFullscreenStatusItem(item);
      },
      onSetFullscreenStatusSide: (side: 'top_right' | 'top_left') => {
        this.setLiveFullscreenStatusSide(side);
      },
      onSelectSleepPreset: (sm: number) => {
        this.sleepCustomEditorOpen = false;
        this.selectSleepMinutes(sm);
      },
      onToggleSleepCustomEditor: () => {
        Haptics.tap();
        this.sleepCustomEditorOpen = !this.sleepCustomEditorOpen;
        if (this.sleepCustomEditorOpen) {
          if (isCustomSleepMinutes(this.sleepModeMin, true)) {
            this.sleepCustomInput = String(this.sleepModeMin);
          } else if (this.sleepCustomInput.trim() === '') {
            this.sleepCustomInput = '45';
          }
        }
      },
      onAdjustCustomSleepDraft: (delta: number) => {
        this.sleepCustomInput = String(adjustSleepDraftMinutes(this.sleepCustomInput, delta, 45));
        Haptics.tick();
      },
      onSleepCustomInputChange: (val: string) => {
        this.sleepCustomInput = val;
      },
      onApplyCustomSleepTimer: () => {
        const mins: number = parseSleepCustomMinutes(this.sleepCustomInput);
        if (mins < 0) {
          Toast.info('请输入 1 ~ 1440 分钟的整数');
          return;
        }
        this.sleepCustomEditorOpen = false;
        this.selectSleepMinutes(mins);
      },
      onToggleNotInterestedAutoNext: (enabled: boolean) => {
        setNotInterestedAutoNextPref(enabled);
      },
      onSubmitNotInterested: (reason: VideoNotInterestedReason) => {
        this.handleCurrentLiveNotInterested(reason);
      },
      onBackHome: () => {
        this.handleBackHomeAction();
      },
      onOpenLayoutCustom: () => {
        this.moreSheetOpen = false;
        if (this.isFullscreen || this.isWideSplitLayout()) {
          this.controlsVisible = true;
          this.sessionScope.cancelPage('live_hide_ctrl');
          this.layoutAdjustOpen = true;
        } else {
          this.stack.pushPathByName('settings_player_layout', null);
        }
      }
    })
  }

  private isCurrentLiveDisliked(): boolean {
    const _tick: number = this.dislikedVideosTick;
    if (_tick < 0) {
      return false;
    }
    const card: VideoCardItem | null = buildLiveFeedbackCard(
      this.currentRoomId(),
      this.resolvedRoomTitle(),
      this.resolvedRoomCover(),
      this.resolvedAnchorMid(),
      this.resolvedAnchorName(),
      this.resolvedAnchorFace()
    );
    return card !== null && PrefsStore.isDislikedVideo(card);
  }

  private handleCurrentLiveNotInterested(reason: VideoNotInterestedReason): void {
    this.moreSheetOpen = false;
    const card: VideoCardItem | null = buildLiveFeedbackCard(
      this.currentRoomId(),
      this.resolvedRoomTitle(),
      this.resolvedRoomCover(),
      this.resolvedAnchorMid(),
      this.resolvedAnchorName(),
      this.resolvedAnchorFace()
    );
    if (card === null) {
      Toast.info('当前直播间信息未就绪');
      return;
    }
    const msg: string = applyVideoNotInterested(card, reason);
    Haptics.soft();
    Toast.ok(msg);
    if (PrefsStore.settings().notInterestedAutoNext) {
      void this.pipCtrl.teardownForExit('live_not_interested');
      if (this.avCtrl !== null) {
        this.avCtrl.pause();
      }
      if (this.isFullscreen) {
        this.toggleFullscreen();
        this.sessionScope.schedulePage('live_not_interested_exit', 380, () => {
          if (!this.pageDisposed) {
            this.stack.pop();
          }
        });
      } else {
        this.sessionScope.schedulePage('live_not_interested_exit', 220, () => {
          if (!this.pageDisposed) {
            this.stack.pop();
          }
        });
      }
    }
  }

  private handoffToSheet(openFn: () => void): void {
    this.sessionScope.schedulePage('live_sheet_handoff', 260, () => {
      if (!this.pageDisposed) {
        openFn();
      }
    });
  }

  private liveSheetOpts(
    height: SheetSize | Length,
    onDisappear: () => void,
    titleText?: string
  ): SheetOptions {
    const _themeGuard: boolean = this.themeDark || this.pal.isDark || this.materialQuality !== '' || this.glassSheetOn;
    const hasTitle: boolean = titleText !== undefined && titleText !== '';
    const opts: SheetOptions = Mat.sheetOpts(
      _themeGuard ? this.hdsOn : this.hdsOn,
      height,
      onDisappear,
      hasTitle,
      true,
      this.isFullscreen,
      this.glassStrength,
      this.pal,
      GLASS_REGION_SHEET
    );
    opts.preferType = SheetType.BOTTOM;
    if (hasTitle && titleText !== undefined) {
      opts.title = { title: titleText };
    }
    return opts;
  }

  private onTapLiveRefresh(): void {
    Haptics.tap();
    const rid: number = this.currentRoomId();
    if (rid > 0) {
      void this.startLivePlayback(rid, true, true, true);
    }
  }

  @Builder
  stageControlsOverlay() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Top }) {
        // 底部控制栏（独立锚定底边）
        Stack({ alignContent: Alignment.Bottom }) {
          Row({ space: this.lm().botRowSpace }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph(this.isPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                .fontSize(this.lm().playIcon).fontColor(['#FFFFFF']).symbolShadow(this.lSymSh())
                .symbolEffect(Motion.replaceEffect(), this.isPlaying ? 1 : 0)
            }
            .id('live_play_pause_btn').accessibilityText(this.isPlaying ? '暂停' : '播放')
            .width(this.lm().btnSize).height(this.lm().btnSize).borderRadius(this.lm().btnSize / 2)
            .backgroundColor(this.lBg()).clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.88 })
            .responseRegion({ x: -6, y: -6, width: this.lm().btnSize + 12, height: this.lm().btnSize + 12 })
            .onClick(() => { Haptics.tap(); this.handleLiveUserPlayPause(); })

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(this.lm().refreshIcon).fontColor(['#FFFFFF']).symbolShadow(this.lSymSh())
            }
            .id('live_refresh_btn').accessibilityText('刷新直播流')
            .width(this.lm().refreshSize).height(this.lm().refreshSize).borderRadius(this.lm().refreshSize / 2)
            .backgroundColor(this.lBg())
            .onClick(() => this.onTapLiveRefresh())

            Row({ space: 5 }) {
              Row().width(this.lm().liveDotSize).height(this.lm().liveDotSize).borderRadius(this.lm().liveDotSize / 2).backgroundColor(this.liveWsConnected ? '#22C55E' : '#F59E0B')
              Text(this.livePopularity > 0 ? ('LIVE · ' + Format.count(this.livePopularity) + '人气') : 'LIVE')
                .fontSize(this.lm().liveBadgeFont).fontWeight(FontWeight.Medium).fontColor('#FFFFFF').textShadow(this.lTxtSh()).maxLines(1)
            }
            .padding({ left: this.lm().pillPadH, right: this.lm().pillPadH, top: this.lm().pillPadV, bottom: this.lm().pillPadV })
            .borderRadius(Tokens.rPill).backgroundColor(this.lBg()).alignItems(VerticalAlign.Center)

            if (this.isFullscreen) {
              Row({ space: 6 }) {
                Text('发个友善的直播弹幕...').fontSize(this.lm().pillFont).fontColor('#CCFFFFFF').textShadow(this.lTxtSh()).maxLines(1)
              }
              .id('live_fs_dm_compose_btn').height(this.lm().dmInputHeight).padding({ left: 12, right: 12 })
              .borderRadius(this.lm().dmInputHeight / 2).backgroundColor(this.lm().minimalChrome ? '#33000000' : '#59000000')
              .layoutWeight(1).alignItems(VerticalAlign.Center)
              .onClick(() => { Haptics.tap(); this.dmComposeSheetOpen = true; })

              LiveFsGiftButton({ btnSize: this.lm().btnSize, iconSize: this.lm().lockIcon, minimal: this.lm().minimalChrome, onTap: () => this.openGiftSheet() }).id('live_fs_gift_btn')
            } else {
              Blank()
            }

            if (this.isFullscreen) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(this.screenLocked ? $r('sys.symbol.lock_fill') : $r('sys.symbol.lock_open'))
                  .fontSize(this.lm().lockIcon).fontColor(['#FFFFFF']).symbolShadow(this.lSymSh())
              }
              .id('live_lock_btn').accessibilityText(this.screenLocked ? '解锁屏幕' : '锁定屏幕')
              .width(this.lm().btnSize).height(this.lm().btnSize).borderRadius(this.lm().btnSize / 2)
              .backgroundColor(this.lBg())
              .onClick(() => { this.toggleScreenLock(); })
            }

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph(this.isFullscreen ? $r('sys.symbol.arrow_down_right_and_arrow_up_left') : $r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                .fontSize(this.lm().fsIcon).fontColor(['#FFFFFF']).symbolShadow(this.lSymSh())
            }
            .id('player_fs_toggle_btn_live').accessibilityText(this.isFullscreen ? '退出全屏' : '进入全屏')
            .width(this.lm().btnSize).height(this.lm().btnSize).borderRadius(this.lm().btnSize / 2)
            .backgroundColor(this.lBg())
            .responseRegion({ x: -6, y: -6, width: this.lm().btnSize + 12, height: this.lm().btnSize + 12 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => { this.toggleFullscreen(); })
          }
          .width('100%')
          .padding({
            left: resolveFsBottomSidePad(this.isFullscreen, this.isLandscapeFullscreen(), SafeArea.isCurrentMultiWindow(), 0, this.liveLayout()),
            right: resolveFsBottomSidePad(this.isFullscreen, this.isLandscapeFullscreen(), SafeArea.isCurrentMultiWindow(), 0, this.liveLayout()),
            top: 8,
            bottom: (this.isFullscreen || this.isWideSplitLayout())
              ? resolveFsBottomPad(this.isPortraitFullscreen() || this.isWideSplitLayout(), this.isLandscapeFullscreen(), this.bottomInset, this.liveLayout())
              : 10
          })
          .linearGradient({
            angle: 180,
            colors: [['#00000000', 0.0], ['#99000000', 1.0]]
          })
          .alignItems(VerticalAlign.Center)
          .hitTestBehavior(HitTestMode.Transparent)
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)

        // 顶部控制栏（独立锚定舞台顶边且居于顶层）
        Row({ space: this.lm().topRowSpace }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(this.lm().backIcon).fontColor(['#FFFFFF']).symbolShadow(this.lSymSh())
          }
          .id('live_player_back_btn').accessibilityText('返回')
          .width(this.lm().btnSize).height(this.lm().btnSize).borderRadius(this.lm().btnSize / 2)
          .backgroundColor(this.lBg())
          .responseRegion({ x: -6, y: -6, width: this.lm().btnSize + 12, height: this.lm().btnSize + 12 })
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => { this.handleBackAction(); })

          if (this.isFullscreen) {
            Row() {
              Text(normalizePlayerTopBarTitle(this.resolvedRoomTitle() !== '' ? this.resolvedRoomTitle() : ('直播间 ' + this.currentRoomId())))
                .id('live_fs_room_title_text')
                .width('100%')
                .fontSize(this.lm().titleFont).fontWeight(FontWeight.Medium).fontColor('#FFFFFF').textShadow(this.lTxtSh())
                .textAlign(TextAlign.Start)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).ellipsisMode(EllipsisMode.END)
                .wordBreak(WordBreak.BREAK_ALL).clip(true)
                .parallelGesture(
                  LongPressGesture({ repeat: false, duration: INTRO_TITLE_LONG_PRESS_DURATION_MS })
                    .onAction(() => {
                      const rawTitle: string = this.resolvedRoomTitle();
                      if (!shouldEnableIntroTitleCopy(rawTitle)) {
                        return;
                      }
                      const cleanTitle: string = resolveIntroTitleCopyText(rawTitle);
                      if (cleanTitle !== '' && Format.copyText(cleanTitle)) {
                        Haptics.success();
                        Toast.ok(resolveIntroTitleCopyToast(true));
                      }
                    })
                )
            }
            .layoutWeight(1)
            .constraintSize({ minWidth: 0 })
            .padding({
              left: resolveLiveTopTitlePads(this.lm().topRowSpace).left,
              right: resolveLiveTopTitlePads(this.lm().topRowSpace).right
            })
            .alignItems(VerticalAlign.Center)
            .clip(true)

            Row({ space: 5 }) {
              if (this.resolvedAnchorFace() !== '') {
                Image(this.resolvedAnchorFace())
                  .width(this.lm().anchorAvatarSize)
                  .height(this.lm().anchorAvatarSize)
                  .borderRadius(this.lm().anchorAvatarSize / 2)
                  .objectFit(ImageFit.Cover)
              }
              Text(this.resolvedAnchorName())
                .fontSize(this.lm().liveBadgeFont).fontWeight(FontWeight.Medium).fontColor('#FFFFFF').textShadow(this.lTxtSh())
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: 110 })
              SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(this.lm().chevronIcon).fontColor(['#CCFFFFFF']).symbolShadow(this.lSymSh())
            }
            .id('live_fs_anchor_pill').accessibilityText('进入主播个人主页')
            .padding({ left: 6, right: this.lm().pillPadH, top: this.lm().pillPadV, bottom: this.lm().pillPadV })
            .borderRadius(Tokens.rPill).backgroundColor(this.lBg()).alignItems(VerticalAlign.Center)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => { this.openAnchorSpace(false); })
          } else {
            Blank()
          }

          Row({ space: 0 }) {
            Text(this.danmakuOn ? '弹' : '弹关')
              .id('live_top_dm_toggle_btn').fontSize(this.lm().pillFont).fontWeight(FontWeight.Medium)
              .fontColor(this.danmakuOn ? this.pal.accent : '#CCFFFFFF').textShadow(this.lTxtSh())
              .padding({ left: this.lm().pillPadH, right: Math.max(4, this.lm().pillPadH - 3), top: this.lm().pillPadV, bottom: this.lm().pillPadV })
              .onClick(() => { this.toggleDanmakuQuick(); })
            Row().width(0.5).height(this.lm().dmDividerH).backgroundColor('#4DFFFFFF')
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.gearshape')).fontSize(this.lm().dmGearIcon).fontColor(['#E6FFFFFF']).symbolShadow(this.lSymSh())
            }
            .id('live_top_dm_settings_btn').width(this.lm().dmGearSize).height(this.lm().dmGearSize)
            .onClick(() => { Haptics.tap(); this.dmSettingsSheetOpen = true; })
          }
          .borderRadius(Tokens.rPill).backgroundColor(this.lBg()).alignItems(VerticalAlign.Center).flexShrink(0)

          Text(resolveLiveQualityBadge(this.liveQualities, this.currentLiveQn))
            .id('live_quality_btn').fontSize(this.lm().pillFont).fontWeight(FontWeight.Medium).fontColor('#FFFFFF').textShadow(this.lTxtSh())
            .padding({ left: this.lm().pillPadH, right: this.lm().pillPadH, top: this.lm().pillPadV, bottom: this.lm().pillPadV })
            .borderRadius(Tokens.rPill).backgroundColor(this.lBg()).flexShrink(0)
            .onClick(() => { Haptics.tap(); this.qualitySheetOpen = true; })

          if (!this.audioOnlyMode && this.liveLayout().screenshotBtnPos !== 'hidden') {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.camera')).fontSize(this.lm().moreIcon).fontColor(['#FFFFFF']).symbolShadow(this.lSymSh())
            }
            .id('live_top_screenshot_btn').accessibilityText('截取无弹幕直播画面')
            .width(this.lm().btnSize).height(this.lm().btnSize).borderRadius(this.lm().btnSize / 2)
            .backgroundColor(this.lBg())
            .responseRegion({ x: -4, y: -4, width: this.lm().btnSize + 8, height: this.lm().btnSize + 8 })
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => { void this.captureCurrentLiveFrame(false); })
          }

          if (this.sleepModeMin !== 0) {
            SleepTimerTopPill({
              pillId: 'live_top_sleep_pill',
              fontSize: this.lm().pillFont,
              padH: this.lm().pillPadH,
              padV: this.lm().pillPadV,
              inScope: false,
              immersiveActive: false,
              themeDark: this.themeDark,
              materialQuality: this.materialQuality,
              minimalChrome: this.lm().minimalChrome,
              onTap: () => {
                this.sleepTimerSheetOpen = true;
              }
            })
          }

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.dot_grid_2x2')).fontSize(this.lm().moreIcon).fontColor(['#FFFFFF']).symbolShadow(this.lSymSh())
          }
          .id('live_player_more_btn').accessibilityText('更多工具箱')
          .width(this.lm().btnSize).height(this.lm().btnSize).borderRadius(this.lm().btnSize / 2)
          .backgroundColor(this.lBg())
          .responseRegion({ x: -6, y: -6, width: this.lm().btnSize + 12, height: this.lm().btnSize + 12 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => { Haptics.tap(); this.moreSheetOpen = true; })
        }
        .width('100%')
        .padding({
          left: resolvePlayerTopBarHorizontalPads({
            isLandscapeFs: this.isLandscapeFullscreen(),
            multiWindow: SafeArea.isCurrentMultiWindow(),
            layout: this.liveLayout(),
            winW: this.winWidthVp,
            winH: this.winHeightVp,
            topPadVp: this.liveTopControlsBarPadTop(),
            topRowH: this.lm().btnSize,
            cutout: parseCutoutSnapshot(this.cutoutBoundsVp)
          }).left,
          right: resolvePlayerTopBarHorizontalPads({
            isLandscapeFs: this.isLandscapeFullscreen(),
            multiWindow: SafeArea.isCurrentMultiWindow(),
            layout: this.liveLayout(),
            winW: this.winWidthVp,
            winH: this.winHeightVp,
            topPadVp: this.liveTopControlsBarPadTop(),
            topRowH: this.lm().btnSize,
            cutout: parseCutoutSnapshot(this.cutoutBoundsVp)
          }).right +
            ((!this.isFullscreen && !this.isWideSplitLayout()) ? this.titleBtnRightReserveVp : 0),
          top: this.liveTopControlsBarPadTop(),
          bottom: 8
        })
        .linearGradient({
          angle: 180,
          colors: [['#99000000', 0.0], ['#00000000', 1.0]]
        })
        .alignItems(VerticalAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  liveZoomHud() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Column({ space: 5 }) {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(16)
            .fontColor(['#FFFFFF'])

          Stack({ alignContent: Alignment.Center }) {
            Row()
              .width(104)
              .height(4)
              .borderRadius(2)
              .backgroundColor('#6BFFFFFF')
              .border({ width: 0.5, color: '#33000000' })
            Row()
              .width(1.5)
              .height(8)
              .borderRadius(1)
              .backgroundColor('#C4FFFFFF')
            if (this.zoomMetrics().barWidth > 0) {
              Row()
                .width(this.zoomMetrics().barWidth)
                .height(4)
                .borderRadius(2)
                .backgroundColor(this.pal.accent)
                .position({ x: this.zoomMetrics().barStartX, y: 2 })
            }
          }
          .width(104)
          .height(8)

          Text(this.liveZoomCopy().scaleText)
            .fontSize(this.isFullscreen ? 14 : 13)
            .maxFontScale(1.15)
            .maxLines(1)
            .fontWeight(FontWeight.Bold)
            .fontColor(!this.isVideoZoomed() ? this.pal.accent : '#FFFFFF')
            .textShadow({ radius: 2.5, color: '#CC000000', offsetX: 0, offsetY: 1 })
            .width(46)
            .textAlign(TextAlign.End)
        }
        .alignItems(VerticalAlign.Center)

        Text(this.liveZoomCopy().captionText)
          .id('live_zoom_hud_caption')
          .fontSize(10.5)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(FontWeight.Medium)
          .fontColor(!this.isVideoZoomed() ? this.pal.accent : '#D9FFFFFF')
          .textShadow({ radius: 2.5, color: '#CC000000', offsetX: 0, offsetY: 1 })
      }
      .id('live_zoom_hud')
      .accessibilityText(this.liveZoomCopy().a11yText)
      .padding({ left: 15, right: 15, top: 9, bottom: 8 })
      .borderRadius(18)
      .backgroundColor('#DB000000')
      .border({ width: 0.5, color: '#38FFFFFF' })
      .alignItems(HorizontalAlign.Center)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  liveZoomResetPill() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Row({ space: 5 }) {
        SymbolGlyph($r('sys.symbol.arrow_clockwise'))
          .fontSize(this.lm().zoomResetIcon)
          .maxFontScale(1.15)
          .fontColor(['#FFFFFF'])
          .symbolShadow(this.lSymSh())
        Text(formatVideoScale(this.videoScale) + ' · 还原')
          .fontSize(this.lm().zoomResetFont)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
          .textShadow(this.lTxtSh())
      }
      .id('live_zoom_reset_pill')
      .accessibilityText('还原画面缩放')
      .padding({
        left: this.lm().zoomResetPadH,
        right: this.lm().zoomResetPadH + 1,
        top: this.lm().zoomResetPadV,
        bottom: this.lm().zoomResetPadV
      })
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.lBg('#B8000000'))
      .border(this.lm().minimalChrome ? { width: 0, color: Color.Transparent } : { width: 0.5, color: '#38FFFFFF' })
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .onClick(() => {
        Haptics.soft();
        this.resetVideoZoom(true);
        if (this.controlsVisible) {
          this.scheduleHideControls();
        }
      })
    }
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        // 状态栏黑色顶衬（竖屏避让系统状态栏不遮挡直播画面；全屏/宽屏左右分栏/隐藏顶部状态栏时无缝收拢为 0）
        Row()
          .width('100%')
          .height(geoPlayerStageTopSpacerHeight(this.viewportSnapshot()))
          .backgroundColor('#000000')

        Flex({
          direction: this.isWideSplitLayout() ? FlexDirection.Row : FlexDirection.Column,
          alignItems: ItemAlign.Stretch
        }) {
        // 1. 直播视频舞台
        Stack({ alignContent: Alignment.Center }) {
          // 直播媒体视口承托层（单树保活：宽屏左右分栏非全屏态顶部预留系统状态栏黑衬，避免 9:16 竖屏直播画面及封面与平板系统顶栏重合，#749）
          Column() {
            Row()
              .width('100%')
              .height(this.liveWideSplitMediaTopInset())
              .backgroundColor(this.audioOnlyMode ? '#121318' : '#000000')
            Stack({ alignContent: Alignment.Center }) {
              if (!this.audioOnlyMode) {
                if (this.colorPlan.surfaceKind === 'vpe') {
                  ColorSurfaceView({
                    surfaceKey: 'live_color_vpe',
                    colorCtrl: this.colorHost.ctrl,
                    surfaceKind: 'vpe',
                    hdrBrightnessVal: this.colorPlan.hdrBrightness,
                    hdrTypeVal: this.colorPlan.hdrType,
                    onVideoSurfaceReady: (vSid: string, dSid: string) => {
                      this.colorHost.onVideoSurfaceReady(vSid, dSid);
                      if (this.colorHost.isDirect()) {
                        return;
                      }
                      this.colorHost.setPausedIfActive(this.audioOnlyMode || this.appInBackground);
                      if (this.avCtrl !== null && !this.avCtrl.isDisposed() && vSid !== '') {
                        this.avCtrl.updateSurface(vSid);
                      }
                    },
                    onVideoSurfaceDestroyed: (vSid: string) => {
                      this.colorHost.onVideoSurfaceDestroyed(vSid, this.avCtrl);
                    },
                    onColorInitFailed: (kind: 'vpe') => {
                      this.handleColorPipelineFallback(kind);
                    }
                  })
                    .scale({ x: this.videoMirrored ? -this.videoScale : this.videoScale, y: this.videoScale })
                    .translate({ x: this.videoPanX, y: this.videoPanY })
                    .animation((this.isZoomInteracting || this.isOrientationTransitioning || this.windowRotating || this.navPushTransitionActive) ? null : Motion.flagshipSpring(0, this.animationSpeed))
                    .width(this.renderVideoBox().w)
                    .height(this.renderVideoBox().h)
                } else {
                  XComponent({
                    id: 'live_video_surface',
                    type: XComponentType.SURFACE,
                    controller: this.xController
                  })
                    .scale({
                      x: this.videoMirrored ? -this.videoScale : this.videoScale,
                      y: this.videoScale
                    })
                    .translate({ x: this.videoPanX, y: this.videoPanY })
                    .animation((this.isZoomInteracting || this.isOrientationTransitioning || this.windowRotating || this.navPushTransitionActive) ? null : Motion.flagshipSpring(0, this.animationSpeed))
                    .width(this.renderVideoBox().w)
                    .height(this.renderVideoBox().h)
                    .backgroundColor('#000000')
                    .hdrBrightness(this.colorPlan.hdrBrightness, this.colorPlan.hdrType)
                    .onLoad(() => {
                      applyOpaqueVideoSurfaceConfig(this.xController);
                      this.surfaceId = this.xController.getXComponentSurfaceId();
                      if (this.colorPlan.surfaceKind === 'direct' && this.avCtrl !== null && !this.avCtrl.isDisposed() && this.surfaceId !== '') {
                        this.avCtrl.updateSurface(this.surfaceId);
                      }
                      this.syncAutoSystemPiP();
                    })
                    .onDestroy(() => {
                      const oldSid: string = this.surfaceId;
                      this.surfaceId = '';
                      if (this.avCtrl !== null) {
                        this.avCtrl.markSurfaceDetached(oldSid);
                        if (!this.isSystemPipInFlight()) {
                          this.syncAutoSystemPiP();
                        }
                      }
                    })
                }
              } else {
                Column({ space: 10 }) {
                  if (this.resolvedAnchorFace() !== '') {
                    VerifiedAvatarView({
                      srcUrl: this.resolvedAnchorFace(),
                      avatarSize: 64,
                      officialVerify: this.liveAnchorOfficialVerify,
                      onDarkSurface: true
                    })
                  }
                  Text('听直播中 · ' + this.resolvedAnchorName())
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#E6FFFFFF')
                  Text('恢复画面')
                    .fontSize(12)
                    .fontColor(this.pal.accent)
                    .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#26FFFFFF')
                    .onClick(() => {
                      this.setLiveAudioOnlyMode(false, false);
                    })
                }
                .width('100%')
                .height('100%')
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)
                .backgroundColor('#121318')
              }

              // 直播首帧前封面（关闭「播放页显示封面」后跳过房间封面直显直播首帧）
              if (shouldRenderLiveStageCover({
                playerShowCover: this.playerShowCover,
                firstFrameReady: this.firstFrameReady,
                audioOnlyMode: this.audioOnlyMode,
                hasRoomCover: this.resolvedRoomCover() !== ''
              })) {
                Image(this.resolvedRoomCover())
                  .width('100%')
                  .height('100%')
                  .objectFit(playerResolveLiveStageCoverFit(
                    this.effectiveStageW(),
                    this.effectiveMediaViewportH(),
                    this.isFullscreen,
                    this.isWideSplitLayout()
                  ))
                  .opacity(0.45)
                  .hitTestBehavior(HitTestMode.None)
              }
            }
            .width('100%')
            .layoutWeight(1)
            .clip(true)
          }
          .width('100%')
          .height('100%')

          // 原生 60Hz 直播飘屏弹幕画布（入场推页转场期间延后挂载 Canvas，关闭弹幕或纯音频听直播时卸载图层，减少首帧 GPU/Skia 合成负载）
          if (this.liveDanmakuMounted && this.danmakuOn && !this.audioOnlyMode) {
            DanmakuOverlay({
              isLive: true,
              isPlaying: this.isPlaying || this.liveWsConnected,
              pausedForTransition: this.navPushTransitionActive || this.isOrientationTransitioning || this.windowRotating || this.popCommitted,
              dmEnabled: this.danmakuOn && !this.audioOnlyMode,
              seekRevision: 0,
              opacityLevel: this.dmPrefs.opacity,
              fontScale: this.dmPrefs.fontScale,
              displayArea: danmakuEffectiveArea(this.dmPrefs, true),
              speedScale: this.dmPrefs.speed,
              lineHeightScale: this.dmPrefs.lineHeight,
              strokeStyle: this.dmPrefs.strokeStyle,
              strokeWidth: this.dmPrefs.strokeWidth,
              fontWeightMode: this.dmPrefs.fontWeight,
              fontFamily: this.dmPrefs.fontFamily,
              topMargin: this.dmPrefs.topMargin,
              topControlsAvoid: this.danmakuTopControlsAvoidVp(),
              bottomAvoid: this.danmakuBottomAvoidVp(),
              densityMode: this.dmPrefs.density,
              minWeight: this.dmPrefs.minWeight,
              adaptiveSize: this.dmPrefs.adaptiveSize,
              uniformWhite: this.dmPrefs.uniformWhite,
              liveShowUser: this.dmPrefs.liveShowUser,
              blockScroll: this.dmPrefs.blockScroll,
              blockTop: this.dmPrefs.blockTop,
              blockBottom: this.dmPrefs.blockBottom,
              blockColor: this.dmPrefs.blockColor,
              mergeDup: this.dmPrefs.mergeDup,
              mergeScaleOn: this.dmPrefs.mergeScaleOn,
              mergeThreshold: this.dmPrefs.mergeThreshold,
              mergeRate: this.dmPrefs.mergeRate,
              blockedWords: this.dmPrefs.blockedWords,
              blockedHashes: this.dmPrefs.blockedHashes,
              hitBridge: this.dmHitBridge
            })
              .width('100%')
              .height('100%')
              .padding({ top: this.danmakuTopSafePad() })
              .opacity((this.controlsVisible && !this.screenLocked) ? 0.55 : 1.0)
              .animation((this.navPushTransitionActive || this.isOrientationTransitioning || this.windowRotating) ? null : Motion.fadeOpts(160, this.animationSpeed))
              .hitTestBehavior(HitTestMode.None)
          }

          // 触控与双指缩放 / 缩放平移 / 亮度与音量手势层
          Column()
            .id('live_stage_gesture_layer')
            .width('100%')
            .height('100%')
            .backgroundColor(Color.Transparent)
            .onTouch((ev: TouchEvent) => {
              if (ev.type === TouchType.Cancel) {
                this.resetTransientGestureState();
                return;
              }
              if (ev.touches.length === 0) {
                if (ev.type === TouchType.Up) {
                  if (this.isPinching) {
                    this.finishPinchZoom();
                  }
                  this.panDownValid = false;
                }
                return;
              }
              const x: number = ev.touches[0].x;
              const y: number = ev.touches[0].y;
              if (ev.type === TouchType.Down) {
                if (ev.touches.length === 1) {
                  if (this.isPinching) {
                    this.finishPinchZoom(false);
                  }
                  if (this.gestureKind !== '') {
                    this.cancelDragForPinch();
                  }
                  this.panDownX = x;
                  this.panDownY = y;
                  this.panDownValid = Number.isFinite(x) && Number.isFinite(y);
                } else {
                  this.panDownValid = false;
                  if (playerShouldCancelPinchForTouchCount(ev.touches.length, this.isPinching)) {
                    this.finishPinchZoom(false);
                  }
                }
              } else if (ev.type === TouchType.Move) {
                if (playerShouldCancelPinchForTouchCount(ev.touches.length, this.isPinching)) {
                  this.finishPinchZoom(false);
                }
              } else if (ev.type === TouchType.Up) {
                if (ev.touches.length <= 1) {
                  if (this.isPinching) {
                    this.finishPinchZoom();
                  }
                  this.panDownValid = false;
                }
              }
            })
            .onGestureRecognizerJudgeBegin((_event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
              if (this.awaitingManualStart && current.getTag() === 'live_stage_double_tap' && this.shouldSingleTapLiveStageStartPlaybackNow()) {
                return GestureJudgeResult.REJECT;
              }
              const gType: GestureControl.GestureType = current.getType();
              if (gType === GestureControl.GestureType.PINCH_GESTURE) {
                const pinchCfg: AppSettings = PrefsStore.settings();
                const canZoom: boolean = playerCanPinchZoom(this.screenLocked, this.audioOnlyMode, pinchCfg.pinchZoomOn);
                if (!canAcceptPinchGesture(canZoom, this.buildPinchFsGateInput(pinchCfg))) {
                  return GestureJudgeResult.REJECT;
                }
              }
              return GestureJudgeResult.CONTINUE;
            })
            .gesture(
              GestureGroup(GestureMode.Parallel,
                GestureGroup(GestureMode.Exclusive,
                  TapGesture({ count: 2 })
                    .tag('live_stage_double_tap')
                    .onAction(() => {
                      if (!this.isPinching && !this.screenLocked && this.avCtrl !== null) {
                        Haptics.tick();
                        this.handleLiveUserPlayPause();
                      }
                    }),
                  TapGesture({ count: 1 }).onAction(() => {
                    if (this.isPinching || (Date.now() - this.lastPinchEndMs) < VIDEO_ZOOM_POST_PINCH_GUARD_MS) {
                      return;
                    }
                    if (this.shouldSingleTapLiveStageStartPlaybackNow()) {
                      Haptics.tap();
                      this.handleLiveUserPlayPause();
                      return;
                    }
                    this.toggleControls();
                  }),
                  PanGesture({ fingers: 1, direction: PanDirection.All, distance: 8 })
                    .onActionStart((ev: GestureEvent) => {
                      if (this.screenLocked || this.isPinching) {
                        this.gestureKind = '';
                        return;
                      }
                      const curStageW: number = this.effectiveStageW();
                      const curStageH: number = this.effectiveStageH();
                      const pt: number[] = this.resolvePanStartPoint(ev, curStageW, curStageH);
                      const startX: number = pt[0];
                      const startY: number = pt[1];
                      // 无论缩小（如 0.25x）还是放大状态，单指拖动均可直接平移画面
                      if (this.isVideoZoomed() && !this.audioOnlyMode) {
                        this.hideZoomHudNow();
                        this.gestureKind = 'pan';
                        this.isZoomInteracting = true;
                        this.panBaseX = this.videoPanX;
                        this.panBaseY = this.videoPanY;
                        this.panStartOffsetX = ev.offsetX;
                        this.panStartOffsetY = ev.offsetY;
                        return;
                      }
                      if ((Date.now() - this.lastPinchEndMs) < VIDEO_ZOOM_POST_PINCH_GUARD_MS) {
                        this.gestureKind = '';
                        return;
                      }
                      this.hideZoomHudNow();
                      if (playerIsInEdgeDeadzone(startX, startY, curStageW, curStageH)) {
                        this.gestureKind = '';
                        return;
                      }
                      if (playerShouldLivePanWaitPending(ev.offsetX, ev.offsetY)) {
                        this.gestureKind = 'pending';
                        this.panPendingStartX = startX;
                        this.panPendingStartY = startY;
                        return;
                      }
                      this.beginLiveVerticalGesture(startX, startY, ev.offsetY, curStageW, curStageH);
                    })
                    .onActionUpdate((ev: GestureEvent) => {
                      if (this.screenLocked || this.isPinching || this.gestureKind === '') {
                        return;
                      }
                      if (this.gestureKind === 'pan') {
                        const box: VideoRenderBox = this.renderVideoBox();
                        const clamped: VideoPanPoint = playerClampVideoPan(
                          this.panBaseX + (ev.offsetX - this.panStartOffsetX),
                          this.panBaseY + (ev.offsetY - this.panStartOffsetY),
                          box.w,
                          box.h,
                          this.effectiveStageW(),
                          this.effectiveMediaViewportH(),
                          this.videoScale
                        );
                        this.videoPanX = clamped.x;
                        this.videoPanY = clamped.y;
                        return;
                      }
                      if (this.gestureKind === 'pending') {
                        if (Math.abs(ev.offsetX) >= 14 || Math.abs(ev.offsetY) >= 14) {
                          if (!playerShouldLivePanWaitPending(ev.offsetX, ev.offsetY)) {
                            this.beginLiveVerticalGesture(
                              this.panPendingStartX,
                              this.panPendingStartY,
                              ev.offsetY,
                              this.effectiveStageW(),
                              this.effectiveStageH()
                            );
                          } else {
                            this.gestureKind = '';
                          }
                        }
                        return;
                      }
                      if (this.gestureKind === 'bright') {
                        const step: ClampedVerticalDragStep = playerComputeClampedVerticalStep(
                          this.gestureBaseVal,
                          ev.offsetY,
                          this.gestureStartY,
                          Math.max(180, this.effectiveStageH() * 0.75),
                          BRIGHTNESS_HAPTIC_MIN,
                          1.0
                        );
                        this.gestureBaseVal = step.nextAnchorVal;
                        this.gestureStartY = step.nextAnchorOffsetY;
                        const nextVal: number = step.value;
                        this.brightnessVal = nextVal;
                        void SafeArea.setScreenBrightness(nextVal);
                        const brightCfg: AppSettings = PrefsStore.settings();
                        if (this.brightHaptics.update(nextVal, brightCfg.haptics, brightCfg.brightnessHaptics)) {
                          Haptics.tick();
                        }
                        this.showHudTip('亮度 ' + Math.round(nextVal * 100) + '%', 0);
                      } else if (this.gestureKind === 'vol') {
                        this.volCtrl.updateSlideGesture(ev.offsetY);
                      }
                    })
                    .onActionEnd(() => {
                      const wasVol: boolean = this.gestureKind === 'vol';
                      const wasBright: boolean = this.gestureKind === 'bright';
                      const wasPan: boolean = this.gestureKind === 'pan';
                      this.gestureKind = '';
                      if (wasVol) {
                        this.volCtrl.finishPanelSession(true);
                      }
                      if (wasVol || wasBright) {
                        this.scheduleHideHudTip(650);
                      }
                      if (wasPan && !this.isPinching) {
                        this.isZoomInteracting = false;
                      }
                      this.brightHaptics.reset();
                      this.volCtrl.resetGestureHaptics();
                    })
                    .onActionCancel(() => {
                      const wasVol: boolean = this.gestureKind === 'vol';
                      const wasBright: boolean = this.gestureKind === 'bright';
                      const wasPan: boolean = this.gestureKind === 'pan';
                      this.gestureKind = '';
                      this.volCtrl.finishPanelSession(wasVol);
                      if (wasVol || wasBright) {
                        this.scheduleHideHudTip(450);
                      }
                      if (wasPan && !this.isPinching) {
                        this.isZoomInteracting = false;
                      }
                      this.brightHaptics.reset();
                      this.volCtrl.resetGestureHaptics();
                    })
                ),
                PinchGesture({ fingers: 2, distance: 12, isFingerCountLimited: true })
                  .onActionStart(() => {
                    const pinchCfg: AppSettings = PrefsStore.settings();
                    const canZoomStart: boolean = playerCanPinchZoom(this.screenLocked, this.audioOnlyMode, pinchCfg.pinchZoomOn);
                    const branch: PinchSessionBranch = beginPinchSession(
                      this.pinchFsState,
                      this.buildPinchFsGateInput(pinchCfg),
                      canZoomStart
                    );
                    if (branch === 'none') {
                      this.clearPinchIdleWatchdog();
                      this.isPinching = false;
                      return;
                    }
                    this.cancelDragForPinch();
                    this.isPinching = true;
                    this.isZoomInteracting = true;
                    this.armPinchIdleWatchdog();
                    this.pinchBaseScale = this.videoScale;
                    this.pinchBasePanX = this.videoPanX;
                    this.pinchBasePanY = this.videoPanY;
                    this.pinchHitEdge = false;
                    this.pinchLastSide = this.videoScale < 1.0 ? -1 : (this.videoScale > 1.0 ? 1 : 0);
                    if (branch === 'zoom') {
                      this.showZoomHud(VIDEO_ZOOM_HUD_IDLE_WATCHDOG_MS);
                    }
                  })
                  .onActionUpdate((ev: GestureEvent) => {
                    if (!this.isPinching) {
                      return;
                    }
                    this.armPinchIdleWatchdog();
                    const canZoomNow: boolean = playerCanPinchZoom(this.screenLocked, this.audioOnlyMode, PrefsStore.settings().pinchZoomOn);
                    const pfStep: PinchSessionStepOutcome = stepPinchSession(
                      this.pinchFsState,
                      ev.scale,
                      this.isFullscreen,
                      canZoomNow
                    );
                    if (pfStep.mode === 'pending' || pfStep.mode === 'ignored') {
                      return;
                    }
                    if (pfStep.mode === 'pinch_fs') {
                      if (pfStep.shouldTickHaptic) {
                        Haptics.tick();
                      }
                      this.videoScale = pfStep.previewScale;
                      this.videoPanX = 0;
                      this.videoPanY = 0;
                      this.hideZoomHudNow();
                      this.pinchFsIconKind = pfStep.hudIcon;
                      this.pinchFsArmed = pfStep.armed;
                      this.pinchFsHudText = pfStep.hudText;
                      return;
                    }
                    if (!canZoomNow) {
                      return;
                    }
                    const box: VideoRenderBox = this.renderVideoBox();
                    const step: VideoPinchStepResult = playerComputePinchZoomStep({
                      baseScale: this.pinchBaseScale,
                      basePanX: this.pinchBasePanX,
                      basePanY: this.pinchBasePanY,
                      gestureScale: ev.scale,
                      renderW: box.w,
                      renderH: box.h,
                      stageW: this.effectiveStageW(),
                      stageH: this.effectiveMediaViewportH(),
                      prevHitEdge: this.pinchHitEdge,
                      prevSide: this.pinchLastSide
                    });
                    if (!step.valid) {
                      return;
                    }
                    this.pinchHitEdge = step.hitEdge;
                    this.pinchLastSide = step.nextSide;
                    if (step.shouldTickHaptic) {
                      Haptics.tick();
                    }
                    this.videoScale = step.scale;
                    this.videoPanX = step.panX;
                    this.videoPanY = step.panY;
                    this.showZoomHud(VIDEO_ZOOM_HUD_IDLE_WATCHDOG_MS);
                  })
                  .onActionEnd(() => {
                    this.finishPinchZoom(true);
                  })
                  .onActionCancel(() => {
                    this.finishPinchZoom(false);
                  })
              )
            )

          // 待手动起播且控制栏隐藏时的居中轻量化播放图标（直挂舞台 Stack 不包全屏容器，严禁拦截手势透传）
          if (shouldShowLiveManualStartCenterPlayOrb({
            awaitingManualStart: this.awaitingManualStart,
            isPlaying: this.isPlaying,
            isBuffering: this.isBuffering,
            playError: this.playError,
            audioOnlyMode: this.audioOnlyMode,
            screenLocked: this.screenLocked,
            controlsVisible: this.controlsVisible,
            zoomHudVisible: this.zoomHudVisible,
            centerPlayBtn: this.playbackRev >= 0 ? PrefsStore.settings().centerPlayBtn : true
          })) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.play_fill'))
                .fontSize(this.lm().minimalChrome ? 34 : 26)
                .maxFontScale(1.15)
                .fontColor(['#F2FFFFFF'])
                .symbolShadow(this.lSymSh())
            }
            .id('live_center_play_orb')
            .accessibilityText('播放直播')
            .width(56)
            .height(56)
            .borderRadius(28)
            .backgroundColor(this.lm().minimalChrome ? Color.Transparent : '#73000000')
            .border(this.lm().minimalChrome ? undefined : { width: 1, color: '#40FFFFFF' })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
            .onClick(() => {
              Haptics.tap();
              this.handleLiveUserPlayPause();
            })
          }

          // 缓冲指示 / 错误重试（居中缩放 HUD 展示时隐藏缓冲圈，避免双中心叠层透光误看作滑块异常）
          if (this.isBuffering && this.playError === '' && !this.zoomHudVisible) {
            LoadingProgress()
              .width(38)
              .height(38)
              .color('#FFFFFF')
              .hitTestBehavior(HitTestMode.None)
          }
          if (this.playError !== '') {
            Column({ space: 10 }) {
              Text(this.playError)
                .fontSize(13)
                .fontColor('#FFFFFF')
                .textAlign(TextAlign.Center)
                .padding({ left: 16, right: 16 })
              Text('重新连接')
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .padding({ left: 16, right: 16, top: 7, bottom: 7 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accent)
                .onClick(() => {
                  const rid: number = this.currentRoomId();
                  if (rid > 0) {
                    void this.startLivePlayback(rid, true, false, true);
                  }
                })
            }
            .padding(14)
            .borderRadius(Tokens.rCard)
            .backgroundColor('#B3000000')
          }

          // 手势提示 HUD
          if (this.hudVisible && this.hudLabel !== '') {
            Text(this.hudLabel)
              .id('live_gesture_hud')
              .fontSize(this.isFullscreen ? 14 : 13)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .textShadow({ radius: 3, color: '#CC000000', offsetY: 1 })
              .padding({ left: 15, right: 15, top: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#BD000000')
              .border({ width: 0.5, color: '#38FFFFFF' })
              .hitTestBehavior(HitTestMode.None)
          }

          // 双指缩放进退全屏松手确认 HUD
          if (this.pinchFsHudText !== '' && !this.audioOnlyMode) {
            WithTheme({ colorMode: ThemeColorMode.DARK }) {
              Row({ space: 7 }) {
                SymbolGlyph(this.pinchFsIconKind === 'pinch_exit'
                  ? $r('sys.symbol.arrow_down_right_and_arrow_up_left')
                  : $r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                  .fontSize(14)
                  .fontColor([this.pinchFsArmed ? this.pal.accent : '#FFFFFF'])
                Text(this.pinchFsHudText)
                  .fontSize(Tokens.fsCaption)
                  .maxFontScale(1.15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pinchFsArmed ? this.pal.accent : '#FFFFFF')
                  .textShadow({ radius: 2.5, color: '#CC000000', offsetX: 0, offsetY: 1 })
              }
              .id('live_pinch_fs_hud')
              .padding({ left: 14, right: 14, top: 9, bottom: 9 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#CC000000')
              .border(this.pinchFsArmed
                ? { width: 1, color: this.pal.accent }
                : { width: 0.5, color: '#38FFFFFF' })
              .alignItems(VerticalAlign.Center)
              .hitTestBehavior(HitTestMode.None)
            }
          }

          // 双指缩放倍率 HUD（0.25x <-> 1.0x <-> 4.0x 对数刻度）
          if (this.zoomHudVisible && !this.hudVisible && this.pinchFsHudText === '' && !this.audioOnlyMode) {
            this.liveZoomHud()
          }

          // 全屏常驻状态胶囊（时间 / 电量 / 网络）
          if (this.isFullscreen && this.liveFullscreenClockMode() !== 'off' &&
            (this.liveFullscreenClockMode() === 'always' || (this.controlsVisible && !this.screenLocked))) {
            PlayerFsClockFloatingBadge({
              status: this.fsStatusModel,
              showTime: this.fsStatusFlags().time,
              showBattery: this.fsStatusFlags().battery,
              showNetwork: this.fsStatusFlags().network,
              wideBar: this.isLandscapeFullscreen(),
              controlScale: this.lm().scale,
              minimalChrome: this.lm().minimalChrome
            })
              .position(this.fsClockFloatingPosition())
              .hitTestBehavior(HitTestMode.None)
          }

          // 直播全屏醒目留言（SuperChat）悬浮横幅
          if (this.isFullscreen && this.dmPrefs.liveShowScBanner &&
            this.liveSuperChats.length > 0 && this.liveSuperChats[0].id !== this.liveScBannerDismissedId) {
            PlayerLiveSuperChatBanner({
              uid: this.liveSuperChats[0].uid,
              face: this.liveSuperChats[0].face,
              uname: this.liveSuperChats[0].uname,
              price: this.liveSuperChats[0].price,
              message: this.liveSuperChats[0].message,
              bgColor: this.liveSuperChats[0].bgColor,
              onDismiss: () => {
                if (this.liveSuperChats.length > 0) {
                  this.dismissLiveSuperChat(this.liveSuperChats[0].id);
                }
              },
              onOpenUserSpace: () => {
                if (this.liveSuperChats.length > 0) {
                  const sc: LiveSuperChatMsg = this.liveSuperChats[0];
                  this.openUserSpace(sc.uid, sc.uname, sc.face);
                }
              }
            })
              .position({ x: this.isLandscapeFullscreen() ? 20 : 12, y: '100%' })
              .translate({ y: (this.controlsVisible && !this.screenLocked) ? -108 : -62 })
          }

          // 顶底播控层（锁屏时仅显示解锁按钮）
          if (this.controlsVisible && !this.screenLocked) {
            this.stageControlsOverlay()
          } else if (this.controlsVisible && this.screenLocked) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.lock_fill'))
                .fontSize(this.lm().lockOrbIcon)
                .fontColor(['#FFFFFF'])
                .symbolShadow(this.lSymSh())
            }
            .id('live_unlock_floating_btn')
            .accessibilityText('解锁屏幕')
            .width(this.lm().lockOrbSize)
            .height(this.lm().lockOrbSize)
            .borderRadius(this.lm().lockOrbSize / 2)
            .backgroundColor(this.lm().minimalChrome ? '#40000000' : '#80000000')
            .responseRegion({ x: -6, y: -6, width: this.lm().lockOrbSize + 12, height: this.lm().lockOrbSize + 12 })
            .position({
              x: this.liveLayout().lockBtnEdgePadVp,
              y: this.isFullscreen ? (this.liveLayout().lockBtnPosY + '%') : '50%'
            })
            .translate({ y: this.isFullscreen ? 0 : -(this.lm().lockOrbSize / 2) })
            .onClick(() => {
              this.toggleScreenLock();
            })
          }

          // 直播全屏 / 宽屏按键大小与位置实时悬浮微调卡
          if (this.layoutAdjustOpen && (this.isFullscreen || this.isWideSplitLayout()) && !this.screenLocked) {
            PlayerLayoutQuickOverlay({
              stageW: this.stageW,
              stageH: this.stageH,
              autoTopPadVp: this.isWideSplitLayout() ? this.liveTopControlsBarPadTop() : 14,
              playbackRev: this.playbackRev,
              isFullscreen: this.isFullscreen,
              isLive: true,
              onOpenFullEditor: () => {
                this.layoutAdjustOpen = false;
                if (this.isFullscreen) {
                  this.toggleFullscreen(false);
                }
                this.stack.pushPathByName('settings_player_layout', null);
              },
              onDismiss: () => {
                this.layoutAdjustOpen = false;
                this.scheduleHideControls();
              }
            }).width('100%').height('100%')
          }

          // 双指缩放一键复位胶囊（支持缩小与放大双向复位；PiliPlus 模式常驻，自由模式随控制栏显隐）
          if (this.shouldShowZoomResetPill()) {
            Row() {
              this.liveZoomResetPill()
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .position({
              x: 0,
              y: geoZoomResetPillTopY(
                this.controlsVisible,
                false,
                this.isFullscreen,
                this.isFullscreen,
                this.liveTopControlsBarPadTop(),
                this.danmakuTopSafePad()
              )
            })
            .hitTestBehavior(HitTestMode.Transparent)
          }
        }
        .width(this.isWideSplitLayout() ? this.splitStageWidth() : '100%')
        .height((this.isFullscreen || this.isWideSplitLayout()) ? '100%' : this.portraitStageHeight())
        .backgroundColor('#000000')
        .clip(true)
        .onAreaChange((_o: Area, n: Area) => {
          if (this.isFullscreenTransitionBusy()) {
            return;
          }
          const nw: number = Math.max(100, Number(n.width));
          const nh: number = Math.max(100, Number(n.height));
          if (Math.abs(nw - this.stageW) >= 1) {
            this.stageW = nw;
          }
          if (Math.abs(nh - this.stageH) >= 1) {
            this.stageH = nh;
          }
          this.clampVideoPan();
        })

        // 2. 下半区 / 右栏：实时弹幕聊天室、SC 栏、主播信息与发送条（全屏切换时以 Visibility.None 保活 + 冻结面板快照 + 零拷贝数据仓，消除旋转重建掉帧）
        PlayerLivePanelView({
          isWideSplit: this.livePanelMetrics.wideSplit,
          isCompactSplit: this.livePanelMetrics.compactSplit,
          isCompactHeight: this.livePanelMetrics.compactHeight || isCompactHeight(this.livePanelMetrics.winH),
          topInset: this.livePanelMetrics.topInset,
          bottomInset: this.livePanelMetrics.bottomInset,
          anchorMid: this.resolvedAnchorMid(),
          anchorFace: this.resolvedAnchorFace(),
          anchorOfficialVerify: this.liveAnchorOfficialVerify,
          anchorRawName: this.resolvedAnchorName(),
          anchorDisplayName: PrefsStore.formatUpName(this.resolvedAnchorMid(), this.resolvedAnchorName()),
          anchorSubtitle: computeLiveAnchorSubtitle(
            this.liveAreaName,
            this.ownerFans,
            this.resolvedRoomTitle(),
            this.resolvedAnchorName(),
            this.resolvedAnchorMid()
          ),
          ownerFollowed: this.ownerFollowed,
          anchorHasLiveReplay: this.ownerHasLiveReplay,
          liveWsConnected: this.liveWsConnected,
          livePopularity: this.livePopularity,
          liveWsStatus: this.liveWsStatus,
          inAppPipEnabled: PrefsStore.settings().inAppPipEnabled,
          liveScRev: this.livePanelData.syncLiveSuperChats(this.liveSuperChats),
          liveDanmakuRev: this.liveDanmakuRev,
          navPushTransitionActive: this.navPushTransitionActive,
          liveData: this.livePanelData,
          danmakuLiveShowMedal: this.dmPrefs.liveShowMedal,
          danmakuLiveChatFontSize: this.dmPrefs.liveChatFontSize,
          hasPickedMsg: this.pickedLiveMsg !== null,
          pickedMsgId: this.pickedLiveMsg !== null ? this.pickedLiveMsg.id : '',
          pickedMsgUid: this.pickedLiveMsg !== null ? this.pickedLiveMsg.uid : 0,
          pickedMsgUname: this.pickedLiveMsg !== null ? this.pickedLiveMsg.uname : '',
          pickedMsgFace: this.pickedLiveMsg !== null ? (this.pickedLiveMsg.face ?? '') : '',
          pickedMsgContent: this.pickedLiveMsg !== null ? this.pickedLiveMsg.content : '',
          pickedMsgReplyMid: this.pickedLiveMsg !== null && this.pickedLiveMsg.replyMid !== undefined ? this.pickedLiveMsg.replyMid : 0,
          pickedMsgReplyUname: this.pickedLiveMsg !== null && this.pickedLiveMsg.replyUname !== undefined ? this.pickedLiveMsg.replyUname : '',
          liveChatAutoScroll: this.liveChatAutoScroll,
          liveChatUnread: this.liveChatUnread,
          liveColorBarOpen: this.liveColorBarOpen,
          liveEmoteOpen: this.liveEmoteOpen,
          liveMentionOpen: this.liveMentionOpen,
          replyTargetMid: this.liveReplyTarget !== null ? this.liveReplyTarget.mid : 0,
          replyTargetUname: this.liveReplyTarget !== null ? this.liveReplyTarget.uname : '',
          focusInputTick: this.liveInputFocusTick,
          liveRoomId: this.currentRoomId(),
          liveEmoteRev: this.liveEmoteRev,
          dmSendMode: this.dmSendMode,
          dmSendColorDec: this.dmSendColorDec,
          liveChatDraft: this.liveChatDraft,
          liveChatScroller: this.liveChatScroller,
          onOpenAnchorSpace: () => {
            this.openAnchorSpace(false);
          },
          onOpenAnchorReplay: () => {
            this.openAnchorSpace(true);
          },
          onOpenUserSpace: (mid: number, uname: string, face: string) => {
            this.openUserSpace(mid, uname, face);
          },
          onToggleFollow: () => {
            this.toggleOwnerFollow();
          },
          onDismissSuperChat: (scId: string) => {
            this.dismissLiveSuperChat(scId);
          },
          onReconnectWs: () => {
            const rid: number = this.currentRoomId();
            if (rid > 0) {
              Haptics.tap();
              this.connectLiveWs(rid);
            }
          },
          onOpenDmSettings: () => {
            this.dmSettingsSheetOpen = true;
          },
          onOpenFansMedal: () => {
            this.openFansMedalSheet();
          },
          onOpenMiniWindow: () => {
            void this.openInAppMiniWindow();
          },
          onReplyPickedMsg: () => {
            if (this.pickedLiveMsg !== null) {
              const pm: LiveDanmakuMsg = this.pickedLiveMsg;
              this.selectLiveReplyTarget({
                mid: pm.uid,
                uname: pm.uname,
                dmid: pm.dmid !== undefined ? pm.dmid : sanitizeLiveReplayDmid(pm.id)
              }, false, false);
            }
          },
          onCopyPickedMsg: () => {
            if (this.pickedLiveMsg !== null && Format.copyText(this.pickedLiveMsg.content)) {
              Haptics.success();
              Toast.ok('已复制弹幕');
            }
            this.pickedLiveMsg = null;
          },
          onBlockPickedWord: () => {
            if (this.pickedLiveMsg !== null) {
              const nextPrefs: DanmakuPrefsSnapshot | null = danmakuWithBlockedWord(this.dmPrefs, this.pickedLiveMsg.content);
              if (nextPrefs !== null) {
                this.dmPrefs = nextPrefs;
                this.saveDanmakuPrefs();
                this.commitLiveDanmakus(this.liveDanmakus.filter(
                  (m: LiveDanmakuMsg) => !isLiveDanmakuBlocked(m, this.dmPrefs.blockedWords, this.dmPrefs.blockedHashes)
                ));
                Haptics.soft();
                Toast.ok('已屏蔽该弹幕词');
              }
            }
            this.pickedLiveMsg = null;
          },
          onBlockPickedUser: () => {
            if (this.pickedLiveMsg !== null && this.pickedLiveMsg.uid > 0) {
              const nextPrefs: DanmakuPrefsSnapshot | null = danmakuWithBlockedHash(this.dmPrefs, 'live_' + this.pickedLiveMsg.uid);
              if (nextPrefs !== null) {
                this.dmPrefs = nextPrefs;
                this.saveDanmakuPrefs();
                this.commitLiveDanmakus(this.liveDanmakus.filter(
                  (m: LiveDanmakuMsg) => !isLiveDanmakuBlocked(m, this.dmPrefs.blockedWords, this.dmPrefs.blockedHashes)
                ));
                Haptics.soft();
                Toast.ok('已屏蔽该用户弹幕');
              }
            }
            this.pickedLiveMsg = null;
          },
          onClearPickedMsg: () => {
            this.pickedLiveMsg = null;
          },
          onTogglePickMsg: (dm: LiveDanmakuMsg) => {
            const samePicked: boolean = this.pickedLiveMsg !== null &&
              resolveLiveDanmakuRowKey(this.pickedLiveMsg.id) === resolveLiveDanmakuRowKey(dm.id);
            this.pickedLiveMsg = samePicked ? null : dm;
          },
          onListAreaChange: (oldH: number, newH: number) => {
            if (this.liveChatAutoScroll && !this.isFullscreen && this.liveDanmakus.length > 0 &&
              Math.abs(newH - oldH) > 2) {
              this.scheduleLiveChatScrollToBottom(false, false);
            }
          },
          onListScrollIndex: (end: number) => {
            this.liveChatLastEndIdx = end;
          },
          onListWillScroll: (scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource) => {
            const isUserSource: boolean =
              scrollSource === ScrollSource.DRAG ||
              scrollSource === ScrollSource.FLING ||
              scrollSource === ScrollSource.OTHER_USER_INPUT ||
              scrollSource === ScrollSource.SCROLL_BAR ||
              scrollSource === ScrollSource.SCROLL_BAR_FLING;
            if (!isUserSource) {
              return;
            }
            if (scrollOffset < -1) {
              this.liveChatScrollingUp = true;
              this.clearLiveChatScrollTimers();
            } else if (scrollOffset > 1) {
              this.liveChatScrollingUp = false;
            }
          },
          onListDidScroll: (scrollOffset: number, scrollState: ScrollState) => {
            if (scrollState !== ScrollState.Scroll && scrollState !== ScrollState.Fling) {
              return;
            }
            if (scrollOffset < -1) {
              this.liveChatScrollingUp = true;
              this.clearLiveChatScrollTimers();
              if (this.liveChatAutoScroll && !this.isLiveChatScrollerAtEndSafe()) {
                this.liveChatAutoScroll = false;
              }
            } else if (scrollOffset > 1) {
              this.liveChatScrollingUp = false;
              if (!this.liveChatAutoScroll && this.isLiveChatScrollerAtEndSafe()) {
                this.resumeLiveChatAutoScroll();
              }
            }
          },
          onListReachEnd: () => {
            if (!this.liveChatAutoScroll && !this.liveChatScrollingUp) {
              this.resumeLiveChatAutoScroll();
            }
          },
          onListScrollStop: () => {
            this.liveChatScrollingUp = false;
            if (!this.liveChatAutoScroll && this.isLiveChatAtBottom()) {
              this.resumeLiveChatAutoScroll();
            }
          },
          onScrollToBottom: () => {
            this.scrollLiveChatToBottom();
          },
          onSetSendMode: (mode: number) => {
            this.dmSendMode = mode;
          },
          onSetSendColor: (dec: number) => {
            this.dmSendColorDec = dec;
          },
          onAppendEmote: (tok: string) => {
            this.liveChatDraft = this.liveChatDraft + tok;
          },
          onSendSticker: (item: LiveEmoteItem, pkg: LiveEmotePackage) => {
            this.sendLiveStickerNow(item, pkg, false);
          },
          onEmotesLoaded: () => {
            this.liveEmoteRev += 1;
          },
          onToggleColorBar: () => {
            this.liveColorBarOpen = !this.liveColorBarOpen;
            if (this.liveColorBarOpen) {
              this.liveEmoteOpen = false;
              this.liveMentionOpen = false;
            }
          },
          onToggleEmoteBar: () => {
            this.liveEmoteOpen = !this.liveEmoteOpen;
            if (this.liveEmoteOpen) {
              this.liveColorBarOpen = false;
              this.liveMentionOpen = false;
            }
          },
          onToggleMentionBar: () => {
            this.liveMentionOpen = !this.liveMentionOpen;
            if (this.liveMentionOpen) {
              this.liveColorBarOpen = false;
              this.liveEmoteOpen = false;
            }
          },
          onSelectMention: (target: LiveReplyTarget, fromInlineQuery: boolean) => {
            this.selectLiveReplyTarget(target, fromInlineQuery, false);
          },
          onClearReplyTarget: () => {
            this.liveReplyTarget = null;
          },
          onOpenGiftSheet: () => {
            this.openGiftSheet();
          },
          onDraftChange: (v: string) => {
            this.liveChatDraft = v;
          },
          onSendDanmaku: () => {
            this.sendLiveDanmakuNow();
          }
        })
          .layoutWeight(1)
          .width('100%')
          .height(this.livePanelMetrics.wideSplit ? '100%' : undefined)
          .padding({ bottom: playerAudioBarExtraVp(this.bottomInset, this.audioActive && this.audioVideoReturnMode,
            this.audioMiniRightMode, this.isFullscreen) })
          .backgroundColor(this.livePanelSurfaceBg())
          .border({ width: { left: this.livePanelMetrics.wideSplit ? 0.5 : 0 }, color: this.pal.lineSoft })
          .visibility(this.isFullscreen ? Visibility.None : Visibility.Visible)

        // 3. 独立 0x0 半模态锚点（避免多 bindSheet 冲突，强制 SheetType.BOTTOM）
        Row().width(0).height(0)
          .bindSheet($$this.qualitySheetOpen, this.qualitySheet(), this.liveSheetOpts(SheetSize.FIT_CONTENT, () => {
            this.qualitySheetOpen = false;
            this.reconcileAfterBlockingModalClosed();
          }, '清晰度'))
        Row().width(0).height(0)
          .bindSheet($$this.moreSheetOpen, this.moreOptionsSheet(), this.liveSheetOpts(SheetSize.MEDIUM, () => {
            this.moreSheetOpen = false;
            this.sleepCustomEditorOpen = false;
            this.reconcileAfterBlockingModalClosed();
          }, '播放工具箱'))
        SleepTimerSheetHost({
          open: $sleepTimerSheetOpen,
          isLive: true,
          isAudioContext: false,
          bottomInset: this.bottomInset,
          idPrefix: 'live_sleep_sheet',
          buildSheetOpts: () => this.liveSheetOpts(SheetSize.FIT_CONTENT, () => {
            this.sleepTimerSheetOpen = false;
            this.reconcileAfterBlockingModalClosed();
          }, '定时停止播放')
        })
        Row().width(0).height(0)
          .bindSheet($$this.dmSettingsSheetOpen, this.dmSettingsSheet(), this.liveSheetOpts(SheetSize.MEDIUM, () => {
            this.dmSettingsSheetOpen = false;
            this.reconcileAfterBlockingModalClosed();
          }))
        Row().width(0).height(0)
          .bindSheet($$this.dmComposeSheetOpen, this.dmComposeSheet(), this.liveSheetOpts(SheetSize.FIT_CONTENT, () => {
            this.dmComposeSheetOpen = false;
            this.reconcileAfterBlockingModalClosed();
          }))
        Row().width(0).height(0)
          .bindSheet($$this.medalSheetOpen, this.fansMedalSheet(), this.liveSheetOpts(SheetSize.FIT_CONTENT, () => {
            this.medalSheetOpen = false;
            this.reconcileAfterBlockingModalClosed();
          }))
        Row().width(0).height(0)
          .bindSheet($$this.giftSheetOpen, this.giftSheet(), this.liveSheetOpts(SheetSize.FIT_CONTENT, () => {
            this.giftSheetOpen = false;
            this.reconcileAfterBlockingModalClosed();
          }))
        Row().width(0).height(0)
          .bindSheet($$this.castSheetOpen, this.castSheet(), this.liveSheetOpts(SheetSize.MEDIUM, () => {
            this.castSheetOpen = false;
            this.reconcileAfterBlockingModalClosed();
          }, '电视投屏'))
        }
        .layoutWeight(1)
        .width('100%')
        .backgroundColor(this.isFullscreen ? '#000000' : this.livePanelSurfaceBg())
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.isFullscreen ? '#000000' : this.livePanelSurfaceBg())
      .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])

      if (this.shouldShowSplitResizeHandle()) {
        PlayerSplitResizeHandle({
          handleId: 'live_split_resize_handle',
          stageWidth: this.splitStageWidth(),
          winWidth: this.winWidthVp,
          winHeight: this.winHeightVp,
          topInset: this.livePanelMetrics.topInset,
          themeDark: this.themeDark,
          isDefaultRatio: this.playerWideSplitRatio <= 0,
          resolveDragStep: (startW: number, dx: number, hasLeft: boolean): SplitDragStepResult => {
            return geoResolveSplitDragStep(this.viewportSnapshot(), startW, dx, hasLeft);
          },
          onResizeStart: () => {
            this.pickedLiveMsg = null;
          },
          onResizeUpdate: (nextW: number, _ratio: number, _snapped: boolean) => {
            this.splitDragStageW = nextW;
            if (Math.abs(nextW - this.stageW) >= 1) {
              this.stageW = nextW;
            }
            this.refreshLivePanelMetrics(false);
            this.clampVideoPan();
          },
          onResizeEnd: (finalRatio: number, snapped: boolean) => {
            this.commitSplitResize(finalRatio, snapped);
          },
          onResizeCancel: () => {
            this.splitDragStageW = -1;
            const nextW: number = this.splitStageWidth();
            if (Math.abs(nextW - this.stageW) >= 1) {
              this.stageW = nextW;
            }
            this.refreshLivePanelMetrics(false);
            this.clampVideoPan();
          },
          onResizeReset: () => {
            this.resetSplitResizeToDefault();
          }
        })
      }

      // 独立隔离的鸿蒙系统媒体音量面板宿主（前台可见期预热常驻消除冷挂载延迟，离页/退后台立即卸载）
      PlayerVolumePanelHost({ model: this.volPanel })
      }
      .width('100%')
      .height('100%')
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
      const sz: number = this.stack.size();
      this.ownStackIndex = sz > 0 ? sz - 1 : -1;
      this.willDisappearPending = false;
    })
    .onWillShow(() => {
      this.willHideNavPending = false;
      this.willDisappearPending = false;
    })
    .onWillHide(() => {
      this.willHideNavPending = true;
    })
    .onActive(() => {
      this.willHideNavPending = false;
    })
    .onWillDisappear(() => {
      this.willDisappearPending = true;
    })
    .ignoreLayoutSafeArea(
      [LayoutSafeAreaType.SYSTEM],
      [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM, LayoutSafeAreaEdge.START, LayoutSafeAreaEdge.END]
    )
    .backgroundColor(this.isFullscreen ? '#000000' : this.livePanelSurfaceBg())
    .onShown(() => {
      this.willHideNavPending = false;
      this.willDisappearPending = false;
      this.pageActive = true;
      if (this.popCommitted && !this.exitingToMiniWindow) {
        Motion.endTransitionPriority('live_pop');
        this.popCommitted = false;
        this.livePopDeferTeardown = false;
        this.livePopCleanupDone = false;
      }
      this.pipCtrl.onShown();
      this.resetTransientGestureState();
      if (!this.initialOnShownCompleted && this.navPushTransitionActive) {
        this.initialOnShownCompleted = true;
        this.deferredPostPushShownSync = true;
        this.syncKeepScreenOn(true);
        this.syncFsStatusTimer();
        return;
      }
      this.initialOnShownCompleted = true;
      if (!this.liveDanmakuMounted) {
        this.liveDanmakuMounted = true;
      }
      this.flushDeferredLiveSecondaryWork();
      if (InAppPipManager.isActive()) {
        InAppPipManager.close();
      }
      this.ensureLiveWsAliveOnResume();
      this.bgListenCtrl.restoreVideoOnForegroundIfNeeded();
      if (this.avCtrl !== null) {
        this.queryLiveSurfaceId();
        const effectivePlaying: boolean = this.avCtrl.isEffectiveUiPlaying();
        this.isPlaying = effectivePlaying;
        this.pipCtrl.setPlayingForDanmaku(effectivePlaying);
        if (!effectivePlaying) {
          this.isBuffering = false;
        }
        this.avCtrl.reconcileUiStateNow();
        void this.avCtrl.handleForegroundReturn(this.colorHost.effectiveSurfaceId(this.surfaceId));
      }
      const shownCfg: AppSettings = PrefsStore.settings();
      this.autoSystemPipEnabled = shownCfg.autoSystemPipOnBackground;
      this.syncAutoRotatePrefsState(shownCfg);
      refreshSystemAiHdrOnForeground(shownCfg.sdrFullColorMode);
      this.syncColorDisplayState();
      SafeArea.enterDarkSurface(this.darkBarToken);
      this.syncLiveStatusBarHiddenScope();
      SafeArea.enterPlayerOrientationScope(this.playerOrientToken);
      if (AvPlayerController.isAppInBackground()) {
        Adaptive.refreshFromWindow(true);
      } else {
        this.reconcileForegroundLayout(true);
      }
      this.syncGravitySensorWatch();
      this.syncAutoSystemPiP();
      this.syncStageDimensions();
      if (!this.isFullscreen) {
        this.refreshLivePanelMetrics(false);
      }
      this.colorHost.setPausedIfActive(this.audioOnlyMode);
      if (this.colorHost.wantWideGamut()) {
        SafeArea.enterWideGamut(this.wideGamutToken);
      }
      this.syncKeepScreenOn(true);
      this.syncFsStatusTimer();
      if (!this.appInBackground && !AvPlayerController.isAppInBackground()) {
        this.volCtrl.scheduleWarmup(220);
      }
    })
    .onHidden((reason?: VisibilityChangeReason) => {
      const navWillHide: boolean = this.willHideNavPending;
      this.willHideNavPending = false;
      if (reason === VisibilityChangeReason.CONTENT_COVER) {
        this.resetTransientGestureState();
        this.brightHaptics.reset();
        this.volCtrl.resetGestureHaptics();
        return;
      }
      this.resetTransientGestureState();
      this.brightHaptics.reset();
      this.volCtrl.resetGestureHaptics();
      SafeArea.stopGravityRotationWatch(this.playerOrientToken);
      const isNavTransition: boolean = reason === VisibilityChangeReason.TRANSITION;
      const isAppBg: boolean = isLiveHiddenAppBackground(
        reason === VisibilityChangeReason.APP_STATE,
        isNavTransition,
        AvPlayerController.isAppInBackground(),
        navWillHide,
        this.willDisappearPending,
        this.isStillTopDestination(),
        reason === undefined
      );
      if (isAppBg) {
        this.pipCtrl.cancelPendingTimers();
        this.volCtrl.unmountPanel();
        this.tryAbortPendingExitFsInBg();
        this.colorHost.setPausedIfActive(true);
        SafeArea.leaveWideGamut(this.wideGamutToken);
        this.syncKeepScreenOn(false);
        this.syncFsStatusTimer();
        this.bgListenCtrl.enterSystemBackground();
        if (!this.pipCtrl.isEnteringPip() && this.avCtrl !== null && AvPlayerController.isActiveOrSessionOwner(this.avCtrl)) {
          if (this.avCtrl.canPlayInBackground() || this.castState.protocol !== 'none') {
            this.avCtrl.prepareForBackgroundPlay();
          } else {
            this.avCtrl.pauseForBackgroundDisabled();
          }
        }
        return;
      }
      this.pageActive = false;
      this.volCtrl.unmountPanel();
      this.screenLocked = false;
      this.modalBlockedOrientFlip = false;
      this.clearPendingFullscreenTimers();
      this.colorHost.setPausedIfActive(true);
      const deferForLivePop: boolean = shouldDeferPlayerPopSideEffects(
        this.popCommitted,
        this.livePopDeferTeardown,
        false
      );
      if (!deferForLivePop) {
        SafeArea.leavePlayerOrientationScope(this.playerOrientToken);
        if (!SafeArea.isPlayerOrientationManaged()) {
          HomeRcmdCache.onPlayerRouteExited();
        }
        void SafeArea.releasePlayerPortraitLock();
        SafeArea.leaveWideGamut(this.wideGamutToken);
        SafeArea.leaveStatusBarHidden(this.statusBarHiddenToken);
        SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
      }
      this.syncKeepScreenOn(false);
      this.syncFsStatusTimer();
      this.pipCtrl.onHiddenByNavigation(this.willDisappearPending || this.popCommitted);
    })
    .onBackPressed(() => {
      return this.handleBackAction();
    })
  }
}
