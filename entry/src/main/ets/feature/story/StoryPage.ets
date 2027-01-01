import { StoryCoinReceipt } from '../player/VideoCoinRules';
import uiMaterial from '@ohos.arkui.uiMaterial';
import { UIContext } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { BREAKPOINT_SM_END, isSquareOrWideScreen } from '../../common/Adaptive';
import {
  AiContentLabel,
  ContentNoticeKind,
  StoryAiNoticePill
} from '../../common/AiContentLabel';
import { CachedAvatarImage } from '../../common/CachedAvatarImage';
import { ChargeContentLabel, ChargeCoverBadge } from '../../common/ChargeContentLabel';
import { buildActiveContinuePayload } from '../../common/ContinuationLifecyclePolicy';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import {
  HeroPlayerHandler,
  HeroRectVp,
  HeroSearchSnapshot,
  HeroSourceSnapshot,
  HeroTransition
} from '../../common/HeroTransition';
import { InAppPipManager } from '../../common/InAppPip';
import {
  resolveCoveringChildRouteName,
  resolveStorySubRouteCoverAction
} from '../player/PlayerSubRoutePlayPolicy';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import {
  GLASS_COMMENT_ON_DEFAULT,
  GLASS_REGION_COMMENT,
  GLASS_SHEET_ON_DEFAULT,
  GLASS_STORY_RAIL_ON_DEFAULT,
  GLASS_STRENGTH_DEFAULT,
  Mat,
  PLAYER_GLASS_TIER_DEFAULT,
  PlayerGlassTier,
  resolveRegionGlassActive
} from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import {
  HeroPushHandoffSpec,
  resolveHeroPushHandoffSpec,
  shouldEnableHeroContainerRenderGroup,
  shouldMaskVideoStageDuringHeroFlight,
  shouldTriggerHeroPushEarlyReveal
} from '../../common/PageTransitionPolicy';
import { VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { SafeArea } from '../../common/SafeArea';
import { SleepTimerSheetHost, SleepTimerTopPill } from '../../common/SleepTimerSheet';
import { SmartGrip } from '../../common/SmartGrip';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  ActiveContinuePayload,
  DanmakuItem,
  FavFolderItem,
  LoginRouteParam,
  PlayStreamBundle,
  PlayerRouteParam,
  StoryRouteParam,
  UpSpaceRouteParam,
  VideoCardItem,
  VideoDetailModel,
  VideoStreamTrack
} from '../../common/Types';
import { BiliFeedApi, FeedResult } from '../../core/api/BiliFeedApi';
import {
  BiliUserApi,
  FavFoldersResult,
  OwnerCardStats,
  RelationActionResult,
  UpSpaceInfo
} from '../../core/api/BiliUserApi';
import {
  BiliVideoApi,
  DealFavoriteResult,
  VideoActionResult,
  VideoRelationState
} from '../../core/api/BiliVideoApi';
import { DanmakuHitBridge, DanmakuOverlay } from '../../core/danmaku/DanmakuOverlay';
import { DanmakuPrefsSnapshot, danmakuEffectiveFontScale, danmakuPrefsEqual, danmakuPrefsFromSettings } from '../../core/danmaku/DanmakuPrefsModel';
import { BiliDanmakuApi, DanmakuSegmentResult } from '../../core/danmaku/DanmakuProto';
import { shouldResetDanmakuOnCidChange } from '../../core/danmaku/DanmakuResilienceRules';
import {
  DANMAKU_SEND_COLORS,
  DanmakuQuickPanel,
  DanmakuSendColor,
  danmakuColorHexOf
} from '../../core/danmaku/DanmakuSettingsPanel';
import { BiliHttp } from '../../core/net/BiliHttp';
import { bvToAv } from '../../core/net/Md5';
import { HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import { NetUtil } from '../../core/net/NetUtil';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { SleepTimerManager } from '../../core/player/SleepTimerManager';
import {
  AvPlayerController,
  computeVideoRenderBox,
  PlayerCallbacks,
  resolveEffectiveVideoAspectMode,
  VideoRenderBox
} from '../../core/player/AvPlayerController';
import { AvPlayerHandoffPayload, PlayerInstanceHandoff } from '../../core/player/PlayerInstanceHandoff';
import {
  canHandoffStorySlotToPlayer,
  resolveStoryReturnRecoveryAction,
  resolveStorySurfaceLoadedAction,
  StoryReturnRecoveryDecision,
  StorySurfaceLoadedAction
} from '../../core/player/PlayerInstanceHandoffRules';
import {
  BundleDolbyVisionStatus,
  canBundlePlayDolbyVision,
  DOLBY_VISION_MODE_DOWNGRADE,
  dolbyVisionQualityBadgeText,
  evaluateBundleDolbyVisionStatus,
  normalizeDolbyVisionMode
} from '../../core/player/DolbyVisionPolicy';
import { PlayPreloadCache, WarmVideoEntry } from '../../core/player/PlayPreloadCache';
import {
  resolveAuthoritativeVideoCid,
  shouldRetryStreamWithAuthoritativeCid,
  VideoCidResolution
} from '../../core/player/VideoCidRules';
import {
  colorPlanEqual,
  ColorSurfaceKind,
  createDefaultColorPlan,
  EffectiveColorPlan,
  refreshSystemAiHdrIfStale,
  refreshSystemAiHdrOnForeground,
  resolveEffectiveColorPlan,
  resolveNativeHdrBoostActive,
  resolveScopedSdrColorMode,
  shouldBypassVideoStageBlurForHdr,
  subscribeColorCapabilityChange,
  VideoColorController
} from '../../core/player/VideoColorController';
import {
  VR_FOV_DEFAULT,
  VR_PROJ_SPHERE,
  VrController,
  vrProjectionLabel
} from '../../core/player/VrController';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { resolveFullscreenFillEffectiveAspectMode } from '../player/PlayerAspectFillRules';
import {
  isResumePositionCompleted,
  sharedWatchProgressIndex
} from '../../core/storage/WatchProgressHelper';
import { WatchProgressSync } from '../../core/storage/WatchProgressSync';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { BiliCoinIcon } from '../../common/BiliCoinIcon';
import {
  applyFavDeltaToFolders,
  buildFavCommitToast,
  computeFavDiff,
  FavSelectionDiff,
  mergeFavFolderCovers,
  PlayerCoinSheetView,
  PlayerFavPickSheetView
} from '../player/PlayerMediaSheets';
import { DynamicStatStore } from '../dynamic/DynamicStatStore';
import {
  AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL,
  playerShouldAllowBackgroundPlay
} from '../player/PlayerAudioModeRules';
import { StoryBgListenController } from './StoryBgListenController';
import {
  playerClampSliderValueMs,
  shouldAcceptSimpleSliderEnd
} from '../player/PlayerSliderClockRules';
import { STORY_SPEEDS, STORY_TWO_FINGER_HOLD_MS, STORY_TWO_FINGER_MAX_MOVE_VP, STORY_TWO_FINGER_MAX_PINCH_DELTA_VP, STORY_TWO_FINGER_SUPPRESS_MS, storyQualityLabel, StoryQualityOption, StoryHeartBurst, StoryPlayerSlot, StoryFeedDataSource, StorySlideSurface, storyTouchPointX, storyTouchPointY, storyCollectActiveTouches, storyNextPreloadPolicy, storyResolveItemBvid, storyEffectiveSlotSurfaceId, storyMarkItemSeen, storyMergeDanmakus, storySpeedUnlockModeNow, storySyncSlotIndices, storyResolveCurrentUserMid, StoryAdoptedSlotState, storyApplyReturnedHandoffToSlot } from './StorySlideAndHelpers';
import {
  planStoryNotInterested,
  StoryNotInterestedPlan,
  VideoNotInterestedReason
} from '../../common/VideoNotInterestedPolicy';
import { applyVideoNotInterested, COVER_MEMORY_READY, setNotInterestedAutoNextPref } from '../home/VideoCardLayoutHelper';
import { StoryLockOverlay } from './StoryLockOverlay';
import { StoryMoreSheetView, storyCopyVideoLink, storyToggleWatchLaterAction } from './StoryMoreSheet';
import { VideoShareSheetHost } from '../player/VideoShareSheetHost';
import { buildVideoShareTarget, EMPTY_VIDEO_SHARE_TARGET, VideoShareTarget } from '../player/VideoShareRules';
import {
  resolveStoryToolSheetLayout,
  STORY_MORE_SHEET_MAX_VP,
  STORY_MORE_SHEET_RATIO,
  STORY_QUALITY_SHEET_MAX_VP,
  STORY_QUALITY_SHEET_RATIO,
  STORY_TOOL_SHEET_DEFAULT_MAX_VP,
  STORY_TOOL_SHEET_DEFAULT_RATIO,
  StoryToolSheetLayoutSpec
} from './StorySheetLayoutRules';
import { StoryContinuationSnapshot, StoryContinuationStore } from './StoryProtocolHelpers';
import {
  STORY_SPEED_HYSTERESIS_VP,
  STORY_SPEED_STEP_VP,
  StorySideVerticalKind,
  StoryStagePanIntent,
  storyClassifySideVerticalZone,
  storyClassifyStagePanIntent,
  storyFindSpeedIdx,
  storyLongPressStartSpeed,
  storyPanSeekDeltaMs,
  storyPanSeekSpanMs,
  storyShouldChildPanAccept,
  storyShouldKeepScreenOn,
  storyShouldSwiperYieldToSideGesture,
  storyTwoFingerHoldBroken
} from './StoryGestureRules';
import {
  STORY_PURE_PAUSED_HINT_TEXT,
  StorySingleTapTimerAction,
  StoryStageTapAction,
  normalizeStoryTapMode,
  storyResolveSingleTapTimerAction,
  storyResolveStageTapAction,
  storyShouldShowCenterPlayOrb,
  storyShouldShowTopBar,
  storyShouldShowTopImmersiveBtn,
  storyShouldSuppressSpeedLockedPill,
  storyTapDoubleWindowMs
} from './StoryTapModePolicy';
import {
  storyComputePureProgressReserveVp,
  storyComputeTimeSyncMinGapMs,
  storyResolvePureModeToggleToast,
  storyShouldShowPureProgressBar
} from './StoryPureModeRules';
import { StoryPureProgressBar } from './StoryPureProgressBar';
import { StoryMediaControlController, StoryMediaQuickModel } from './StoryMediaControlController';
import { PlayerVolumePanelHost, PlayerVolumePanelModel } from '../player/PlayerVolumePanelHost';
import {
  STORY_HERO_MODE_CARD,
  STORY_HERO_MODE_NONE,
  STORY_HERO_MODE_ORB,
  StoryCardFlyerPlan,
  StoryHeroFlyModel,
  StoryHeroFlyOverlay,
  resolveStoryCardPopVisualSettleMs,
  runStoryCardPopAnim,
  runStoryCardPushAnim,
  runStoryOrbPopAnim,
  runStoryOrbPushAnim,
  storyCanHeroPopToCard,
  storyComputeCardFlyerPlan,
  storyComputeHeroStageRect,
  storyComputeSlideShiftUp,
  storyResolveHeroEntryMatchKey,
  storyResolveSlideCoverFit,
  storyShouldRenderStagePopSnapOverlay,
  storyShouldUseCardHeroTransition
} from './StoryHeroTransition';
import {
  HeroPopSurfaceSnapPolicy,
  resolveHeroPopSurfaceSnapPolicy,
  resolvePlayerHeroPopSnapFit
} from '../player/PlayerHeroTransitionPolicy';
import {
  shouldAllowPlayerCoverHeroTransition,
  shouldRenderStorySlideCover
} from '../player/PlayerCoverDisplayPolicy';
import {
  STORY_HISTORY_MIN_WATCH_MS,
  StoryDedupInitialResult,
  StoryEffectiveCompleteAction,
  StoryHistoryReportDecision,
  StoryOnCompletedDecision,
  storyBuildLocalHistoryItem,
  storyDecideOnCompleted,
  storyDeduplicateInitialItems,
  storyNeedsPreloadAfterAppend,
  storyNormalizeVideoKey,
  storyPickFreshItems,
  resolveStoryEntryResumeMs,
  storyResolveEffectiveCompleteAction,
  storyResolveHistoryReport,
  storyShouldDrainDeferredLoadMore,
  storyShouldReleaseEntryAnchor,
  storyShouldRetryOnAllDuplicates,
  storyShouldRetryOnEmptyResponse,
  storyShouldTopUpFeed,
  storyShouldTriggerPeriodicHeartbeat
} from './StoryFeedRules';
import {
  ClampedLongPressSpeedStep,
  LongPressEndOutcome,
  LongPressVerticalResult,
  normalizeSpeedLockHintMode,
  PlayerGestureHudModel,
  playerComputeClampedLongPressSpeedStep,
  playerComputeLongPressVerticalArm,
  playerIsSwipeUnlockActive,
  playerResolveLongPressEndOutcome,
  SeekHapticTracker,
  SPEED_LOCK_PILL_AUTO_HIDE_MS,
  SpeedLockHintMode
} from '../player/PlayerGestureEngine';
import { StoryCenterGestureHudOverlay, StorySpeedHudOverlay } from './StoryGestureOverlay';
import {
  SeekPreviewTrackBounds,
  SlideSeekTargetResult,
  computeStorySeekPreviewTrack,
  evalSeekCancelArmed,
  normalizeSeekPreviewStyle,
  playerApplySlideSeekStepMs
} from '../player/PlayerSeekPreviewRules';
import { StoryVideoShotController } from './StoryVideoShotController';
import {
  LONG_PRESS_HUD_WAKE_DRAG_OFFSET_VP,
  resolveLongPressHudAutoHideDelayMs
} from '../player/PlayerLongPressHudPolicy';
import { shouldDeferBackgroundSyncDuringLongPress } from '../player/PlayerLandscapeDeskRules';
import { PlayerPortraitToLandscapeOverlay } from '../player/PlayerFsOrientPill';
import { playerResolveInitialAudioOnlyMode } from '../player/PlayerAudioModeRules';
import {
  PlayerControlLayoutConfig,
  StoryControlMetrics,
  resolveEffectiveControlScalePct,
  resolveStoryControlMetrics,
  storyScaledRailEstimatedHeight,
  storyScaledTopBarHostHeight
} from '../player/PlayerControlLayout';
import {
  SubReplySheetChromePolicy,
  resolveStoryCommentSheetFullWidthDocked,
  shouldFlushStoryCommentSheet,
  resolveSubReplySheetChrome
} from '../player/PlayerInfoBoxStylePolicy';
import {
  PlayerStoryReturnBridge,
  storyCanShowMoreLandscapeFsAction,
  storyComputeLandscapeFsBtnTopY,
  StoryFsReturnBridge,
  StoryFsReturnPayload,
  storyShouldShowLandscapeFsBtn
} from '../player/PlayerFsOrientSwitchRules';
import {
  STORY_COMMENT_DETENT_HALF,
  StoryCommentDismissChoreography,
  StoryCommentSheetHostState,
  StoryCommentStagePose,
  storyComputeCommentStagePose,
  storyResolveCommentDismissChoreography,
  storyShouldPauseDanmakuForCommentSheet,
  storyShouldPauseTimeSyncForCommentSheet
} from './StoryCommentMotion';
import { StoryCommentSheetController, StoryCommentSheetView } from './StoryCommentSheet';
import {
  StoryOnlineWatchingPlacement,
  storyComputeDanmakuTopPad,
  storyComputeSpeedHudTopPad,
  storyComputeTopBarHostHeight,
  storyResolveOnlineWatchingPlacement
} from './StoryOnlineWatchingRules';
import {
  StoryPureDanmakuToggleResult,
  storyComputeDanmakuBottomAvoidVp,
  storyIsDanmakuOverlayEnabled,
  storyIsPureDanmakuEffectivelyOn,
  storyResolvePureDanmakuToggle,
  storyShouldBlockBottomDanmaku,
  storyShouldRenderDanmakuOverlay
} from './StoryDanmakuRules';
import { StoryOnlineWatchingController, StoryOnlineWatchingPill } from './StoryOnlineWatchingView';
import { makeSettingsAnchorParam } from '../settings/SettingsRegistry';
import { storyShouldShowTopSubtitlePill } from './StorySubtitleRules';
import {
  StorySubtitleController,
  StorySubtitleModel,
  StorySubtitleOverlay,
  StorySubtitleSheetHost,
  StoryTopSubtitlePill
} from './StorySubtitleView';
import { StorySponsorSeekJumpResult } from './StorySponsorRules';
import {
  StorySponsorController,
  StorySponsorModel,
  StorySponsorPillOverlay,
  StorySponsorSheetHost,
  StorySponsorTrackOverlay
} from './StorySponsorView';
import {
  SponsorSkipFadeHost,
  SponsorSkipFadeModel,
  SponsorSkipFadeOverlay
} from '../player/SponsorSkipFadeOverlay';
import {
  VideoFrameCaptureHelper
} from '../../core/player/VideoFrameCaptureHelper';
import {
  StoryActionCountStore,
  StoryCoinState,
  storyBuildActionAccessibility,
  storyFavCountDelta,
  storyFormatActionLabel,
  storyLikeCountDelta,
  storyNormalizeCount,
  storyRailEstimatedHeightVp,
  storyRailFitScale,
  storyRailHostWidthVp,
  storyRailNativeGlassScope,
  storyShouldPreloadFirstSlideMeta,
  storyShouldShowActionCountLabel
} from './StoryActionCountRules';
import { StoryRailPlan, StoryRailState, storyRailCaption, storyRailOnLeft } from './StoryActionRailRules';

/**
 * 沉浸式竖屏连刷 Story 模式（官方短视频双级预加载 + 预接力架构）：
 * - 接入 B 站原生竖屏 Story 流接口（app.bilibili.com/x/v2/feed/index/story），真 9:16 竖屏连刷；
 * - Swiper + LazyForEach + cachedCount(1) 为当前与相邻视频提供独立 Surface 与 AVPlayer 槽位：
 *   当前条首帧渲染后自动后台将下一条预加载至 AVPlayer prepared（预解首帧 + 预热首分片 RAM），Wi-Fi 下再前瞻预热 idx+2；
 * - 在 onAnimationStart 动效起手瞬间预接力起播已 prepared 播放器，配合 Curve.Ease 280ms 动效实现上滑秒播；
 * - 严格按蜂窝省流/流量提醒设置克制后台预载，滑出窗口或离页即时回收释放，杜绝内存膨胀与双音串流。
 */
@Component
export struct StoryPage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: StoryRouteParam = {};
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP) titleBtnRightReserveVp: number = 0;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('playerWinWidthVp') winWidthVp: number = 390;
  @StorageLink('playerWinHeightVp') winHeightVp: number = 844;
  @StorageLink('windowRotating') @Watch('onWindowRotatingChange') windowRotating: boolean = false;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.GLASS_COMMENT_ON) glassCommentOn: boolean = GLASS_COMMENT_ON_DEFAULT;
  @StorageLink(StorageKeys.GLASS_SHEET_ON) glassSheetOn: boolean = GLASS_SHEET_ON_DEFAULT;
  @StorageLink(StorageKeys.GLASS_STORY_RAIL_ON) glassStoryRailOn: boolean = GLASS_STORY_RAIL_ON_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  @StorageLink('playerControlsImmersive') playerControlsImmersive: boolean = PrefsStore.settings().playerControlsImmersive;
  @StorageLink('danmakuComposeImmersive') danmakuComposeImmersive: boolean = PrefsStore.settings().danmakuComposeImmersive;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink(StorageKeys.STORY_RAIL_LAYOUT) @Watch('onRailLayoutChange') railLayoutRaw: string = PrefsStore.settings().storyRailLayout;
  @State private actionRail: StoryRailState = new StoryRailState(PrefsStore.settings().storyRailLayout);
  @StorageLink('smartGripOn') smartGripOn: boolean = false;
  @StorageLink('smartGripSide') smartGripSide: string = 'right';
  @StorageLink('danmakuRev') @Watch('onDanmakuSettingsRev') danmakuRev: number = 0;
  @StorageLink('playbackRev') @Watch('onPlaybackSettingsRev') playbackRev: number = 0;
  @StorageLink('dislikedVideosTick') dislikedVideosTick: number = 0;
  @StorageLink('showAiContentLabel') showAiContentLabel: boolean = true;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;
  @StorageLink('hidePlayerProgressBar') hidePlayerProgressBar: boolean = PrefsStore.settings().hidePlayerProgressBar;
  @StorageLink('hiddenBottomProgress') hiddenBottomProgress: boolean = PrefsStore.settings().hiddenBottomProgress;
  @StorageLink('portraitFsProgressPos') portraitFsProgressPos: string = PrefsStore.settings().portraitFsProgressPos;
  @StorageLink('screenCornerBL') screenCornerBL: number = 0;
  @StorageLink('screenCornerBR') screenCornerBR: number = 0;
  @StorageLink('storyTwoFingerImmersive') storyTwoFingerImmersive: boolean = PrefsStore.settings().storyTwoFingerImmersive;
  @StorageLink('storyHideImmersiveBtn') storyHideImmersiveBtn: boolean = PrefsStore.settings().storyHideImmersiveBtn;
  @StorageLink(StorageKeys.STORY_TAP_MODE) storyTapMode: string = PrefsStore.settings().storyTapMode;
  @StorageLink(StorageKeys.STORY_PURE_SHOW_DANMAKU) storyPureShowDanmaku: boolean = PrefsStore.settings().storyPureShowDanmaku;
  @StorageLink('centerPlayBtn') centerPlayBtn: boolean = PrefsStore.settings().centerPlayBtn;
  @StorageLink('centerPlayBtnMinimal') centerPlayBtnMinimal: boolean = PrefsStore.settings().centerPlayBtnMinimal;
  @StorageLink(StorageKeys.PLAYER_QUICK_AUDIO_BTN) playerQuickAudioBtn: boolean = PrefsStore.settings().playerQuickAudioBtn;
  @StorageLink(StorageKeys.VERTICAL_LANDSCAPE_FS_BTN) verticalLandscapeFsBtn: boolean = PrefsStore.settings().verticalLandscapeFsBtn;
  @StorageLink('authRefreshTick') @Watch('onAuthRefresh') authRefreshTick: number = 0;

  @State private items: VideoCardItem[] = [];
  @State private currentIndex: number = 0;
  @State @Watch('onKeepScreenOnDepChange') private isPlaying: boolean = false;
  @State @Watch('onKeepScreenOnDepChange') private isBuffering: boolean = true;
  @State @Watch('onKeepScreenOnDepChange') private playError: string = '';
  @State private currentMs: number = 0;
  @State private durationMs: number = 0;
  @State private isSeeking: boolean = false;
  @State private isPanSeeking: boolean = false;
  @State private seekPreviewMs: number = 0;
  @State private seekAppliedDeltaMs: number = 0;
  private readonly shotCtrl: StoryVideoShotController = new StoryVideoShotController();
  private storySliderTouchStartY: number = 0;
  private storySliderDragStartMs: number = 0;
  @State private likedIds: string[] = [];
  @State private favedIds: string[] = [];
  @State private followedMids: number[] = [];
  @State private followPendingMids: number[] = [];
  private likePendingKeys: Set<string> = new Set<string>();
  private relationFetchedKeys: Set<string> = new Set<string>();
  private ownerFollowSyncedMids: Set<number> = new Set<number>();
  private ownerFollowFetchingMids: Set<number> = new Set<number>();
  private ownerFollowRev: Map<number, number> = new Map<number, number>();
  private pendingAttentionByItemId: Map<string, boolean> = new Map<string, boolean>();
  private needsRelationResyncOnShow: boolean = false;
  private coinAccount: string = BiliHttp.authIdentityTag();
  @State private coinSheetOpen: boolean = false;
  private coinTarget: VideoCardItem | null = null;
  private coinSheetOptsCache: SheetOptions | null = null;
  @State private favSheetOpen: boolean = false;
  @State private favFolders: FavFolderItem[] = [];
  @State private favSelectedIds: number[] = [];
  @State private favInitialIds: number[] = [];
  @State private favLoading: boolean = false;
  @State private favSubmitting: boolean = false;
  @State private favLoadError: boolean = false;
  @State private favLoadErrorMsg: string = '';
  @State private stageW: number = 390;
  @State private stageH: number = 844;
  @State private stageMeasured: boolean = false;
  @State private videoW: number = 9;
  @State private videoH: number = 16;
  @State private storyFillMode: boolean = false;
  @State private storyManualFillOverride: boolean = false;
  @State private activeSlideIsVr: boolean = false;
  @State private activeSlideVrOn: boolean = false;
  @State private vrDragLocked: boolean = false;
  @State private vrGyroOn: boolean = true;
  @State private vrProjectionMode: number = VR_PROJ_SPHERE;
  @State private vrFovDeg: number = VR_FOV_DEFAULT;
  private vrPanLastX: number = 0;
  private vrPanLastY: number = 0;
  private vrPanning: boolean = false;
  private vrPinching: boolean = false;
  private vrAutoToastIds: Set<string> = new Set<string>();
  @State private pureImmersiveMode: boolean = false;
  @State private screenLocked: boolean = false;
  @State private lockHintVisible: boolean = false;
  private lockHintTimer: number = -1;

  // 竖屏长按倍速 / 上滑锁定 / 横滑取消 / 全景 FOV / 亮度音量浮层（复用 PlayerGestureHudModel 隔离高频刷新与定时器）
  @State private playbackSpeed: number = 1.0;
  @State private gestureHud: PlayerGestureHudModel = new PlayerGestureHudModel();
  @State private volPanel: PlayerVolumePanelModel = new PlayerVolumePanelModel();
  @State private mediaQuickModel: StoryMediaQuickModel = new StoryMediaQuickModel();

  // 竖屏弹幕叠层（全量共享 DanmakuPrefsSnapshot 响应自定义样式）& 双击飘心动画
  @State private storyDanmakuOn: boolean = false;
  @State private danmakus: DanmakuItem[] = [];
  @State private danmakuSeekRev: number = 0;
  @State private dmPrefs: DanmakuPrefsSnapshot = danmakuPrefsFromSettings(PrefsStore.settings());
  @State private dmSettingsSheetOpen: boolean = false;
  @State private dmSendColorDec: number = 16777215;
  @State private dmSendMode: number = 1;
  @State private heartBursts: StoryHeartBurst[] = [];
  private dmHitBridge: DanmakuHitBridge = new DanmakuHitBridge();
  private loadedDmSegments: Set<number> = new Set<number>();
  private loadingDmSegments: Set<number> = new Set<number>();
  private dmSegFailAt: Map<number, number> = new Map<number, number>();

  // Story 评论抽屉已独立抽离至 StoryCommentSheetView，宿主仅持开关、展开态、协同舞台动效与轻量桥接控制器
  @State private commentSheetOpen: boolean = false;
  @State private commentSheetExpanded: boolean = false;
  @State private commentTargetOid: string = '';
  @State private commentTargetOwnerMid: number = 0;
  @State private commentStageScale: number = 1;
  @State private commentStageTy: number = 0;
  @State private commentChromeOpacity: number = 1;
  @State private commentStageTransitioning: boolean = false;
  private storyPopDeferTeardown: boolean = false;
  private storyPopCleanupDone: boolean = false;
  private commentSheetMounted: boolean = false;
  private commentHost: StoryCommentSheetHostState = new StoryCommentSheetHostState();
  private commentSheetOptsCache: SheetOptions | null = null;
  private commentCtrl: StoryCommentSheetController = new StoryCommentSheetController();
  private readonly shortcutId: string = KeyboardShortcuts.allocId('story');
  @State private dmComposeOpen: boolean = false;
  @State private dmDraft: string = '';
  @State private firstFrameReady: boolean = false;
  @State private isHdrActive: boolean = false;
  @State private colorPlan: EffectiveColorPlan = createDefaultColorPlan();
  @State private slotVisualRev: number = 0;
  @State private itemMetaRev: number = 0;
  @State private activeQuality: number = 0;
  @State private activeAcceptQualities: number[] = [];
  @State private qualitySheetOpen: boolean = false;
  @State private moreSheetOpen: boolean = false;
  @State private shareSheetOpen: boolean = false;
  @State private sleepTimerSheetOpen: boolean = false;
  @State private shareTarget: VideoShareTarget = EMPTY_VIDEO_SHARE_TARGET;
  @StorageLink(StorageKeys.SLEEP_TIMER_MODE) sleepModeMin: number = 0;
  @StorageLink(StorageKeys.SLEEP_TIMER_REMAIN_SEC) sleepRemainSec: number = 0;
  @StorageLink(StorageKeys.PLAYER_SHOW_COVER) playerShowCover: boolean = PrefsStore.settings().playerShowCover;
  @StorageLink(StorageKeys.APP_IN_BACKGROUND) @Watch('onAppBgStorageChanged') appBgStorageLink: boolean = false;
  private readonly bgListenCtrl: StoryBgListenController = new StoryBgListenController({
    isPageDisposed: (): boolean => this.pageDisposed,
    isPopCommitted: (): boolean => this.popCommitted,
    isPageActive: (): boolean => this.pageActive,
    isAppBackgrounded: (): boolean => this.appBackgrounded,
    isFromPlayerDetail: (): boolean => this.param.fromPlayerDetail === true,
    isUiPlaying: (): boolean => this.isPlaying,
    getPlayError: (): string => this.playError,
    getCurrentMs: (): number => this.currentMs,
    getDurationMs: (): number => this.durationMs,
    getCurrentCid: (): number => this.currentCid,
    getCurrentIndex: (): number => this.currentIndex,
    getItems: (): VideoCardItem[] => this.items,
    getCurrentItem: (): VideoCardItem | null => this.currentItem(),
    getActiveSlot: (): StoryPlayerSlot | null => this.activeSlot(),
    resolveItemBvid: (item: VideoCardItem): string => this.resolveItemBvid(item),
    resolveStoryQuality: (): number => this.resolveStoryQuality(),
    resolveEffectiveSurfaceId: (slot: StoryPlayerSlot): string => this.effectiveSlotSurfaceId(slot),
    resolveOwnerFace: (item: VideoCardItem): string => this.slideOwnerFace(item, this.itemMetaRev),
    resolveViewCount: (item: VideoCardItem): number => this.slideViewCount(item, this.itemMetaRev),
    onSyncRestoredPosition: (posMs: number, wantAutoPlay: boolean): void => {
      this.currentMs = posMs;
      this.dmHitBridge.setTimeMs(posMs);
      this.subCtrl.syncAtMs(posMs);
      this.danmakuSeekRev += 1;
      this.firstFrameReady = false;
      this.isBuffering = wantAutoPlay;
      this.playError = '';
    },
    onPrepareLeaveForAudioHandoff: (): void => {
      this.popCommitted = true;
      this.pageActive = false;
      Motion.beginTransitionPriority('story_pop', 760);
      this.setStoryScreenLocked(false, false);
      SafeArea.leaveImmersiveBars(this.immersiveBarToken);
      SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
      this.clearPendingNextPrefetch();
    },
    silenceAllSlotsStopping: (): void => { this.silenceAllSlots(true); },
    commitLeavePopWithoutSilence: (hadPushInFlight: boolean): void => { this.triggerPopWithVisualPrep(hadPushInFlight, true); }
  });
  private sleepStopUnsub: (() => void) | null = null;
  @State private subtitleSheetOpen: boolean = false;
  @State private subModel: StorySubtitleModel = new StorySubtitleModel();
  private subCtrl: StorySubtitleController = new StorySubtitleController(this.subModel);
  @State private sponsorSheetOpen: boolean = false;
  @State private sponsorModel: StorySponsorModel = new StorySponsorModel();
  private sponsorCtrl: StorySponsorController = new StorySponsorController(this.sponsorModel);
  @State private sponsorFadeModel: SponsorSkipFadeModel = new SponsorSkipFadeModel();
  private sponsorFadeHost: SponsorSkipFadeHost = new SponsorSkipFadeHost(
    this.sponsorFadeModel,
    (): UIContext | null => this.resolveFadeUiContext(),
    (targetMs: number) => {
      this.seekActiveStoryDirect(targetMs, this.appBackgrounded || AvPlayerController.isAppInBackground());
    }
  );
  @State private onlineTotal: string = '';
  private onlineCtrl: StoryOnlineWatchingController = new StoryOnlineWatchingController((text: string) => {
    this.onlineTotal = text;
  });
  @State private storyFeedSourceLabel: string = '';
  private pendingAdvanceAfterDislikeIdx: number = -1;
  // 首页底部 Story 入口圆钮与视频卡片一镜到底展开/归位转场状态
  @State private heroActive: boolean = false;
  @State private heroMode: string = STORY_HERO_MODE_NONE;
  @State private heroPushSurfaceDeferred: boolean = false;
  @State private heroFly: StoryHeroFlyModel = new StoryHeroFlyModel();
  @State private heroScrimAlpha: number = 0;
  @State private heroBoxW: number = 390;
  @State private heroBoxH: number = 844;
  @State private heroTx: number = 0;
  @State private heroTy: number = 0;
  @State private heroRadius: number = 0;
  @State private heroRimOpacity: number = 0;
  @State private heroShellOpacity: number = 1;
  @State private heroWinW: number = 390;
  @State private heroWinH: number = 844;
  @State private heroContentOpacity: number = 1;
  @State private heroContentScale: number = 1;
  @State private heroOrbIconOpacity: number = 0;
  @State private heroPopFrozen: boolean = false;
  @State private heroPopSnap: image.PixelMap | null = null;
  private sessionQualityOverride: number = 0;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('story');
  private storyEntrySeedAid: number = 0;
  private storyEntrySeedCid: number = 0;
  private storyEntrySeedBvid: string = '';
  private storyEntrySeedTrackId: string = '';
  private entryPlayerBvid: string = '';
  private returnBridgePublished: boolean = false;
  private startedWithInitialItems: boolean = false;
  private furthestVisitedIndex: number = 0;
  private storySessionPage: number = 0;
  private lastCompletedHeartbeatId: string = '';
  private lastLocalHistoryKey: string = '';
  private lastPeriodicHeartbeatKey: string = '';
  private lastPeriodicHeartbeatSec: number = 0;
  private lastCloudHeartbeatKey: string = '';
  private lastCloudHeartbeatSec: number = -1;
  private lastCloudHeartbeatTsMs: number = 0;
  private handedOffToDetailItemId: string = '';
  private lentToPlayerItemId: string = '';
  private lentToPlayerLastPosMs: number = 0;
  private navDestId: string = '';
  private heroSource: HeroSearchSnapshot | null = null;
  private heroCardSource: HeroSourceSnapshot | null = null;
  private heroHandlerObj: HeroPlayerHandler | null = null;
  private heroPushDoneFn: (() => void) | null = null;
  private heroPopDoneFn: (() => void) | null = null;
  private heroPushStarted: boolean = false;
  private heroPushRunning: boolean = false;
  private heroPushLanded: boolean = false;
  private heroPushRevealFadeMs: number = 84;
  private heroGuardTimer: number = -1;
  private heroFallbackTimer: number = -1;
  private heroDeferredPopTimer: number = -1;
  private heroSurfaceMountTimer: number = -1;
  private heroEarlyRevealTimer: number = -1;
  private heroVisualSettleTimer: number = -1;
  private heroRevealFinishTimer: number = -1;
  private heroPhaseTimers: number[] = [];
  private heroPopSnapSeq: number = 0;
  private popCommitted: boolean = false;
  private rootBoxW: number = 0;
  private rootBoxH: number = 0;

  private readonly darkBarToken: string = SafeArea.newDarkToken('story');
  private readonly wideGamutToken: string = SafeArea.newDarkToken('story_hdr');
  private readonly keepScreenOnToken: string = SafeArea.newDarkToken('story_kso');
  private readonly immersiveBarToken: string = SafeArea.newDarkToken('story_immersive');
  private readonly storyOrientToken: string = SafeArea.newDarkToken('story_orient');
  private lastAreaLandscape: boolean = false;
  private pendingInitialResumeMs: number = 0;
  private pendingInitialResumeItemId: string = '';

  private onWindowRotatingChange(): void {
    if (this.pageDisposed || this.windowRotating) {
      if (this.windowRotating) {
        this.clearSingleTapTimer();
        this.resetTwoFingerImmersiveState();
        this.resetStorySideMediaDrag();
      }
      return;
    }
    if (this.pureImmersiveMode && this.pageActive && !this.appBackgrounded) {
      SafeArea.syncImmersiveBarsNow();
    }
    const active: StoryPlayerSlot | null = this.activeSlot();
    if (active !== null && !this.isSeeking && !this.isPanSeeking && active.currentMs > 0 && active.currentMs !== this.currentMs) {
      this.currentMs = active.currentMs;
      this.subCtrl.syncAtMs(active.currentMs);
    }
    if (this.commentSheetOpen && !this.commentHost.dismissing) {
      this.syncStoryCommentStagePose(true, this.commentSheetExpanded, false);
    }
  }

  private syncKeepScreenOnState(force: boolean = false): void {
    const keepOn: boolean = storyShouldKeepScreenOn({
      keepScreenOnEnabled: PrefsStore.settings().keepScreenOn,
      pageDisposed: this.pageDisposed,
      pageActive: this.pageActive,
      appBackgrounded: this.appBackgrounded,
      playError: this.playError,
      isPlaying: this.isPlaying,
      isBuffering: this.isBuffering
    });
    if (keepOn) {
      SafeArea.enterKeepScreenOn(this.keepScreenOnToken, force);
    } else {
      SafeArea.leaveKeepScreenOn(this.keepScreenOnToken, force);
    }
  }

  private clearLockHintTimer(): void {
    if (this.lockHintTimer >= 0) {
      clearTimeout(this.lockHintTimer);
      this.lockHintTimer = -1;
    }
  }

  private scheduleHideLockHint(): void {
    this.clearLockHintTimer();
    if (!this.screenLocked || this.pageDisposed) {
      return;
    }
    this.lockHintTimer = setTimeout(() => {
      this.lockHintTimer = -1;
      if (!this.pageDisposed && this.screenLocked) {
        this.lockHintVisible = false;
      }
    }, 3200);
  }

  private setStoryScreenLocked(locked: boolean, notify: boolean = true): void {
    this.clearLockHintTimer();
    if (locked) {
      this.moreSheetOpen = false;
      this.subtitleSheetOpen = false;
      this.qualitySheetOpen = false;
      this.dmSettingsSheetOpen = false;
      this.dmComposeOpen = false;
      this.clearSingleTapTimer();
      this.resetTwoFingerImmersiveState();
      this.resetStorySideMediaDrag();
      this.isPanSeeking = false;
      this.isSeeking = false;
      this.seekHaptics.reset();
      this.gestureHud.seekCancelArmed = false;
      this.gestureHud.clearSeekCancelFadeOut();
      this.gestureHud.clearLongPressActiveFlags();
    }
    this.screenLocked = locked;
    this.lockHintVisible = locked;
    if (locked) {
      this.scheduleHideLockHint();
    }
    if (notify) {
      Haptics.toggle(locked);
      Toast.playerInfo(locked ? '屏幕已锁定，轻触屏幕点击锁屏图标解锁' : '已解除屏幕锁定');
    }
  }

  private onKeepScreenOnDepChange(): void {
    this.syncKeepScreenOnState(false);
  }
  private favTargetAid: number = 0;
  private favTargetMid: number = 0;
  private favTargetKey: string = '';
  private favSessionToken: number = 0;
  private favPendingCommitted: boolean = false;
  private favInFlightCommit: Promise<void> | null = null;
  private lastFavLongPressAt: number = 0;
  private actionRailTouchActive: boolean = false;

  private dataSource: StoryFeedDataSource = new StoryFeedDataSource();
  private slots: Map<string, StoryPlayerSlot> = new Map<string, StoryPlayerSlot>();
  private resolvedFaces: Map<string, string> = new Map<string, string>();
  private resolvedOwnerOfficialVerify: Map<number, number> = new Map<number, number>();
  private ownerOfficialFetchingMids: Set<number> = new Set<number>();
  private capturingVideoFrame: boolean = false;
  private captureSheetTimer: number = -1;
  private resolvedViews: Map<string, number> = new Map<string, number>();
  private actionCounts: StoryActionCountStore = new StoryActionCountStore();
  private detailFetchInFlight: Map<string, Promise<VideoDetailModel | null>> = new Map<string, Promise<VideoDetailModel | null>>();
  private resolvedArgueMsgs: Map<string, string> = new Map<string, string>();
  private avatarOrigFallbackIds: Set<string> = new Set<string>();
  private metaFetchingIds: Set<string> = new Set<string>();
  private activeSlotId: string = '';
  private initialIndex: number = 0;
  private heroEntrySeedIdx: number = 0;
  private swiperCtrl: SwiperController = new SwiperController();
  private sessionSeq: number = 0;
  private currentCid: number = 0;
  private loadingFeed: boolean = false;
  private deferredLoadMore: boolean = false;
  private pendingAutoAdvanceOnAppend: boolean = false;
  private singleTapTimer: number = -1;
  private stallWatchdogTimer: number = -1;
  private pendingNextPrefetch: (() => void) | null = null;
  private nextPrefetchFallbackTimer: number = -1;
  private nextPreloadDelayTimer: number = -1;
  private preloadWindowOpen: boolean = false;
  private pageActive: boolean = true;
  private appBackgrounded: boolean = false;
  private willHideNavPending: boolean = false;
  private willDisappearPending: boolean = false;
  private resumeActiveOnNavReturn: boolean = false;
  private ownStackIndex: number = -1;
  private pageDisposed: boolean = false;
  private colorCapUnsub: () => void = () => {};

  private isStillTopDestination(): boolean {
    if (this.ownStackIndex < 0) {
      return false;
    }
    const names: string[] = this.stack.getAllPathName();
    return names.length === this.ownStackIndex + 1 && names[this.ownStackIndex] === 'story';
  }
  private lastTouchX: number = 195;
  private lastTouchY: number = 420;
  private longPressStartX: number = 0;
  private longPressStartY: number = 0;
  private longPressBaseIdx: number = 2;
  private longPressCurrentIdx: number = 2;
  private lastUiTimeSyncTs: number = 0;
  private lastContinueSyncTs: number = 0;
  private speedBeforeBoost: number = 1.0;
  private panStartMs: number = 0;
  private panSeekStartOffsetX: number = 0;
  private storyPanMode: StoryStagePanIntent = '';
  private stageTouchDownX: number = 0;
  private stageTouchDownY: number = 0;
  private stageTouchDownValid: boolean = false;
  private readonly seekHaptics: SeekHapticTracker = new SeekHapticTracker();
  private readonly mediaCtrl: StoryMediaControlController = new StoryMediaControlController({
    getPanelModel: (): PlayerVolumePanelModel => this.volPanel,
    getHudModel: (): PlayerGestureHudModel => this.gestureHud,
    getQuickModel: (): StoryMediaQuickModel => this.mediaQuickModel,
    getActiveCtrl: (): AvPlayerController | null => this.activeCtrl(),
    isPageDisposed: (): boolean => this.pageDisposed,
    isPageActive: (): boolean => this.pageActive,
    isAppBackgrounded: (): boolean => this.appBackgrounded,
    isPopCommitted: (): boolean => this.popCommitted,
    isTransitionBusy: (): boolean => this.heroActive || this.windowRotating,
    isDraggingVolume: (): boolean => this.storyPanMode === 'volume',
    getStageH: (): number => this.stageH
  });
  private heartSeq: number = 0;
  private lastResumeTapMs: number = 0;
  private lastCenterOrbResumeMs: number = 0;
  private twoFingerHoldTimer: number = -1;
  private activeFingerCount: number = 0;
  private twoFingerActive: boolean = false;
  private twoFingerTriggered: boolean = false;
  private storyPinching: boolean = false;
  private twoFingerSuppressUntilMs: number = 0;
  private twoFingerId0: number = -1;
  private twoFingerId1: number = -1;
  private twoFingerAnchorX0: number = 0;
  private twoFingerAnchorY0: number = 0;
  private twoFingerAnchorX1: number = 0;
  private twoFingerAnchorY1: number = 0;

  private activeSlot(): StoryPlayerSlot | null {
    if (this.activeSlotId !== '') {
      const s: StoryPlayerSlot | undefined = this.slots.get(this.activeSlotId);
      if (s !== undefined) {
        return s;
      }
    }
    const cur: VideoCardItem | null = this.currentItem();
    if (cur !== null) {
      const s2: StoryPlayerSlot | undefined = this.slots.get(cur.id);
      if (s2 !== undefined) {
        return s2;
      }
    }
    return null;
  }

  private activeCtrl(): AvPlayerController | null {
    const slot: StoryPlayerSlot | null = this.activeSlot();
    return slot !== null ? slot.ctrl : null;
  }

  private storyVideoDurationSec(): number {
    return this.durationMs > 0 ? Math.floor(this.durationMs / 1000) : 0;
  }

  private jumpStoryTimestamp(ts: number, label: string = ''): void {
    if (!Number.isFinite(ts) || ts < 0) {
      return;
    }
    const slot: StoryPlayerSlot | null = this.activeSlot();
    if (slot === null) {
      return;
    }
    const ctrl: AvPlayerController = slot.ctrl;
    const safeSec: number = Math.max(0, Math.floor(ts));
    const maxSec: number = this.storyVideoDurationSec();
    const clampedSec: number = maxSec > 0 ? Math.min(safeSec, maxSec) : safeSec;
    const targetMs: number = clampedSec * 1000;
    const curSt: string = ctrl.getState();
    const shouldResume: boolean = curSt === 'completed' || curSt === 'paused' || curSt === 'prepared';
    Haptics.tick();
    slot.currentMs = targetMs;
    this.currentMs = targetMs;
    this.dmHitBridge.setTimeMs(targetMs);
    this.subCtrl.syncAtMs(targetMs);
    this.danmakuSeekRev += 1;
    if (this.storyDanmakuOn && this.currentCid > 0) {
      this.ensureStoryDanmakuForMs(targetMs, this.sessionSeq);
    }
    ctrl.seekTo(targetMs);
    this.checkStorySponsorAtMs(targetMs, false);
    if (shouldResume) {
      ctrl.play();
    }
    const suffix: string = label.trim() !== '' ? (' · ' + label.trim()) : '';
    Toast.playerInfo('已空降至 ' + Format.duration(clampedSec) + suffix);
  }

  private bumpSlotVisualRev(): void {
    this.slotVisualRev = (this.slotVisualRev + 1) % 1000000;
  }

  private bumpItemMetaRev(): void {
    this.itemMetaRev = (this.itemMetaRev + 1) % 1000000;
  }

  private slideOwnerName(item: VideoCardItem, _rev: number): string {
    if (_rev < 0) {
      return item.ownerName;
    }
    return item.ownerName;
  }

  private slideOwnerFace(item: VideoCardItem, _rev: number): string {
    const resolved: string | undefined = this.resolvedFaces.get(item.id);
    const rawFace: string = (resolved !== undefined && resolved !== '') ? resolved : item.ownerFace;
    if (rawFace === '') {
      return '';
    }
    return this.avatarOrigFallbackIds.has(item.id) ? Format.origImgUrl(rawFace) : rawFace;
  }

  private ensureOwnerOfficialVerify(mid: number): void {
    if (this.pageDisposed || mid <= 0) {
      return;
    }
    const cleanMid: number = Math.floor(mid);
    if (this.resolvedOwnerOfficialVerify.has(cleanMid) || this.ownerOfficialFetchingMids.has(cleanMid)) {
      return;
    }
    this.ownerOfficialFetchingMids.add(cleanMid);
    void BiliUserApi.fetchOwnerCardStats(cleanMid).then((stats: OwnerCardStats | null) => {
      if (this.pageDisposed || stats === null) {
        return;
      }
      const nextOv: number = stats.officialVerify ?? -1;
      const prevOv: number = this.resolvedOwnerOfficialVerify.get(cleanMid) ?? -1;
      this.resolvedOwnerOfficialVerify.set(cleanMid, nextOv);
      if (nextOv !== prevOv) {
        this.bumpItemMetaRev();
      }
    }).finally(() => {
      this.ownerOfficialFetchingMids.delete(cleanMid);
    });
  }

  private slideOwnerOfficialVerify(item: VideoCardItem, _rev: number): number {
    if (_rev < 0 || item.ownerMid <= 0) {
      return -1;
    }
    return this.resolvedOwnerOfficialVerify.get(item.ownerMid) ?? -1;
  }

  private clearCaptureSheetTimer(): void {
    if (this.captureSheetTimer >= 0) {
      clearTimeout(this.captureSheetTimer);
      this.captureSheetTimer = -1;
    }
  }

  private async captureCurrentStoryFrame(): Promise<void> {
    const item: VideoCardItem | null = this.currentItem();
    const slot: StoryPlayerSlot | null = this.activeSlot();
    const primarySid: string = slot !== null ? slot.surfaceId : '';
    const fallbackSid: string = slot !== null ? this.effectiveSlotSurfaceId(slot) : '';
    const bvid: string = item !== null ? this.resolveItemBvid(item) : '';
    await VideoFrameCaptureHelper.runCaptureFlow({
      guard: {
        pageDisposed: this.pageDisposed,
        inFlight: this.capturingVideoFrame,
        audioOnlyMode: false,
        dataSaverHold: false,
        cellularConfirmHold: false,
        firstFrameReady: slot !== null && slot.firstFrameReady,
        surfaceId: primarySid !== '' ? primarySid : fallbackSid
      },
      request: {
        surfaceId: primarySid !== '' ? primarySid : fallbackSid,
        fallbackSurfaceId: fallbackSid,
        videoW: slot !== null ? slot.videoW : 0,
        videoH: slot !== null ? slot.videoH : 0,
        videoMirrored: false,
        vrModeActive: slot !== null && slot.vrActive,
        title: item !== null ? item.title : '',
        mediaId: bvid !== '' ? bvid : (item !== null && item.aid > 0 ? ('av' + String(item.aid)) : ''),
        positionMs: slot !== null ? slot.currentMs : this.currentMs
      },
      isPageDisposed: (): boolean => this.pageDisposed,
      setInFlight: (busy: boolean) => {
        this.capturingVideoFrame = busy;
      },
      emptyFrameMessage: this.isBuffering || !this.isPlaying
        ? '画面正在切换或缓冲中，请出帧后重试'
        : '截取当前视频帧失败，请稍后重试',
      emptyFrameIsInfo: true,
      dismissSheetBeforeSave: this.moreSheetOpen,
      onDismissSheet: () => {
        this.moreSheetOpen = false;
      },
      scheduleDelayedSave: (delayMs: number, run: () => void) => {
        this.clearCaptureSheetTimer();
        this.captureSheetTimer = setTimeout(() => {
          this.captureSheetTimer = -1;
          run();
        }, delayMs);
      }
    });
  }

  private slideViewCount(item: VideoCardItem, _rev: number): number {
    const resolved: number | undefined = this.resolvedViews.get(item.id);
    if (resolved !== undefined && resolved > item.viewCount) {
      return resolved;
    }
    return item.viewCount;
  }

  private slideLikeCount(item: VideoCardItem, _rev: number): number {
    return _rev < 0 ? storyNormalizeCount(item.likeCount) : this.actionCounts.getLikeCount(item);
  }

  private slideReplyCount(item: VideoCardItem, _rev: number): number {
    return _rev < 0 ? storyNormalizeCount(item.replyCount) : this.actionCounts.getReplyCount(item);
  }

  private slideFavoriteCount(item: VideoCardItem, _rev: number): number {
    return _rev < 0 ? storyNormalizeCount(item.favoriteCount) : this.actionCounts.getFavoriteCount(item);
  }

  private slideCoins(item: VideoCardItem, _rev: number): StoryCoinState {
    return this.actionCounts.coinsFor(this.resolveItemBvid(item));
  }

  private applyLocalLikeDelta(item: VideoCardItem, delta: number): void {
    if (!this.pageDisposed && this.actionCounts.applyLocalLikeDelta(item, delta)) {
      this.bumpItemMetaRev();
    }
  }

  private applyLocalFavDeltaByKey(key: string, aid: number, delta: number): void {
    if (!this.pageDisposed && this.actionCounts.applyLocalFavDelta(this.items, key, aid, delta)) {
      this.bumpItemMetaRev();
    }
  }

  private applyCommentServerTotal(oid: string, total: number, closed: boolean): void {
    if (!this.pageDisposed && this.actionCounts.applyCommentServerTotal(
      this.items, oid, total, closed, (it: VideoCardItem): string => this.resolveItemCommentOid(it)
    )) {
      this.bumpItemMetaRev();
    }
  }

  private fetchSlideDetailOnce(
    item: VideoCardItem,
    bvidOverride: string = '',
    warmTask: Promise<VideoDetailModel | null> | null = null
  ): Promise<VideoDetailModel | null> {
    const inflight: Promise<VideoDetailModel | null> | undefined = this.detailFetchInFlight.get(item.id);
    if (inflight !== undefined) {
      return inflight;
    }
    const fallbackId: string = bvidOverride !== ''
      ? bvidOverride
      : (this.resolveItemBvid(item) !== '' ? this.resolveItemBvid(item) : (item.aid > 0 ? String(item.aid) : ''));
    if (warmTask === null && fallbackId === '') {
      return Promise.resolve(null);
    }
    const task: Promise<VideoDetailModel | null> = (warmTask !== null
      ? warmTask.catch(() => null).then((d: VideoDetailModel | null): Promise<VideoDetailModel | null> => {
          if (d !== null || fallbackId === '' || this.pageDisposed) {
            return Promise.resolve(d);
          }
          return BiliVideoApi.fetchDetail(fallbackId).catch(() => null);
        })
      : BiliVideoApi.fetchDetail(fallbackId).catch(() => null)
    ).then((detail: VideoDetailModel | null) => {
      if (!this.pageDisposed && detail !== null) {
        this.applyDetailMetaToItem(item, detail);
      }
      return detail;
    }).finally(() => {
      if (this.detailFetchInFlight.get(item.id) === task) {
        this.detailFetchInFlight.delete(item.id);
      }
    });
    this.detailFetchInFlight.set(item.id, task);
    return task;
  }

  private slideArgueMsg(item: VideoCardItem, _rev: number): string {
    const resolved: string | undefined = this.resolvedArgueMsgs.get(item.id);
    if (resolved !== undefined && resolved !== '') {
      return resolved;
    }
    if (item.argueMsg !== undefined && item.argueMsg !== '') {
      return item.argueMsg;
    }
    if (item.bvid !== '') {
      const cached = AiContentLabel.getCachedVideoNotice(item.bvid);
      if (cached !== null && cached.msg !== '') {
        return cached.msg;
      }
    }
    return '';
  }

  private shouldShowStoryNotice(item: VideoCardItem, rev: number): boolean {
    const msg: string = this.slideArgueMsg(item, rev);
    const k: ContentNoticeKind = AiContentLabel.classify(msg, item.isAigc === true);
    if (k === 'none') {
      return false;
    }
    if ((k === 'ai_declared' || k === 'ai_suspected') && !this.showAiContentLabel) {
      return false;
    }
    return AiContentLabel.storyPillText(msg, item.isAigc === true) !== '';
  }

  private handleAvatarLoadError(itemId: string, faceUrl: string): void {
    if (faceUrl === '' || this.avatarOrigFallbackIds.has(itemId)) {
      return;
    }
    const orig: string = Format.origImgUrl(faceUrl);
    if (orig !== '' && orig !== faceUrl) {
      this.avatarOrigFallbackIds.add(itemId);
      this.bumpItemMetaRev();
    }
  }

  private applyDetailMetaToItem(item: VideoCardItem, detail: VideoDetailModel | null): void {
    if (detail === null || this.pageDisposed) {
      return;
    }
    let changed: boolean = false;
    if (detail.aid > 0 && item.aid <= 0) {
      item.aid = detail.aid;
    }
    if (detail.bvid !== '' && item.bvid === '') {
      item.bvid = detail.bvid;
    }
    const itemCidRes: VideoCidResolution = resolveAuthoritativeVideoCid(detail, item.cid);
    if (itemCidRes.cid > 0 && itemCidRes.cid !== item.cid) {
      if (itemCidRes.replacedStaleCid && item.cid > 0 && (detail.bvid !== '' || item.bvid !== '')) {
        PlayPreloadCache.recordStaleCidRedirect(detail.bvid !== '' ? detail.bvid : item.bvid, item.cid, itemCidRes.cid);
      }
      item.cid = itemCidRes.cid;
    }
    if (detail.ownerFace !== '' && item.ownerFace !== detail.ownerFace) {
      item.ownerFace = detail.ownerFace;
      this.resolvedFaces.set(item.id, detail.ownerFace);
      changed = true;
    } else if (detail.ownerFace !== '' && !this.resolvedFaces.has(item.id)) {
      this.resolvedFaces.set(item.id, detail.ownerFace);
      changed = true;
    }
    let resolvedOwnerMidNow: number = 0;
    if (detail.ownerMid > 0 && item.ownerMid <= 0) {
      item.ownerMid = detail.ownerMid;
      resolvedOwnerMidNow = detail.ownerMid;
      changed = true;
    }
    if (detail.ownerName !== '' && item.ownerName === '') {
      item.ownerName = detail.ownerName;
      changed = true;
    }
    if (detail.viewCount > 0 && detail.viewCount > item.viewCount) {
      item.viewCount = detail.viewCount;
      this.resolvedViews.set(item.id, detail.viewCount);
      changed = true;
    }
    if (this.actionCounts.applyDetail(item, detail)) {
      changed = true;
    }
    if (this.slideCoins(item, this.itemMetaRev).applyDetail(detail.coinCount, detail.copyright)) {
      changed = true;
    }
    if (detail.danmakuCount > 0 && item.danmakuCount <= 0) {
      item.danmakuCount = detail.danmakuCount;
    }
    if (detail.duration > 0 && item.duration <= 0) {
      item.duration = detail.duration;
      changed = true;
    }
    if (detail.tname.trim() !== '' && (item.tname.trim() === '' || item.tname.trim() === '竖屏')) {
      item.tname = detail.tname.trim();
      changed = true;
    }
    if (detail.tid !== undefined && detail.tid > 0 && (item.tid === undefined || item.tid <= 0)) {
      item.tid = detail.tid;
    }
    if (detail.argueMsg !== undefined && detail.argueMsg !== '') {
      if (item.argueMsg !== detail.argueMsg || this.resolvedArgueMsgs.get(item.id) !== detail.argueMsg) {
        item.argueMsg = detail.argueMsg;
        item.argueLink = detail.argueLink;
        item.isAigc = detail.isAigc;
        this.resolvedArgueMsgs.set(item.id, detail.argueMsg);
        changed = true;
      }
    } else if (detail.isAigc === true && item.isAigc !== true) {
      item.isAigc = true;
      this.resolvedArgueMsgs.set(item.id, '含AI生成内容');
      changed = true;
    }
    if (detail.isChargeOnly === true && item.isChargeOnly !== true) {
      item.isChargeOnly = true;
      changed = true;
    }
    if (changed) {
      this.bumpItemMetaRev();
    }
    const curOnlineItem: VideoCardItem | null = this.currentItem();
    if (curOnlineItem !== null && curOnlineItem.id === item.id) {
      const resolvedBvNow: string = this.resolveItemBvid(item);
      if (resolvedBvNow !== '' && item.cid > 0) {
        this.onlineCtrl.loadForActive(resolvedBvNow, item.cid);
      }
      if (item.cid > 0 && this.currentCid !== item.cid) {
        if (shouldResetDanmakuOnCidChange(this.currentCid, item.cid)) {
          this.resetStoryDanmakuForCidChange();
        }
        this.currentCid = item.cid;
        if (this.storyDanmakuOn) {
          this.ensureStoryDanmakuForMs(Math.max(0, this.currentMs), this.sessionSeq);
        }
      }
    }
    if (resolvedOwnerMidNow > 0) {
      const pendingAttn: boolean | undefined = this.pendingAttentionByItemId.get(item.id);
      if (pendingAttn !== undefined) {
        this.pendingAttentionByItemId.delete(item.id);
        if ((this.ownerFollowRev.get(resolvedOwnerMidNow) ?? 0) === 0 && !this.isFollowPending(resolvedOwnerMidNow)) {
          this.setOwnerFollowedLocal(resolvedOwnerMidNow, pendingAttn);
          this.ownerFollowSyncedMids.add(resolvedOwnerMidNow);
        }
      } else if (BiliHttp.hasLoginCookie() && !this.ownerFollowSyncedMids.has(resolvedOwnerMidNow)) {
        this.syncOwnerFollowFallback(resolvedOwnerMidNow, false);
      }
      this.ensureOwnerOfficialVerify(resolvedOwnerMidNow);
    }
  }

  /** 为缺少作者头像、播放量或评论/收藏计数的竖屏卡片异步补齐基础元数据，与 loadSlot 共用详情去重，绝不重建播放 Surface */
  private ensureSlideMeta(item: VideoCardItem | null, warmDetailTask: Promise<VideoDetailModel | null> | null = null): void {
    if (item === null || this.pageDisposed) {
      return;
    }
    if (item.ownerMid > 0) {
      this.ensureOwnerOfficialVerify(item.ownerMid);
    }
    const hasFace: boolean = this.slideOwnerFace(item, this.itemMetaRev) !== '';
    const hasViews: boolean = this.slideViewCount(item, this.itemMetaRev) > 0;
    const hasOwner: boolean = item.ownerMid > 0 && item.ownerName !== '';
    if (hasFace && hasViews && hasOwner && !this.actionCounts.needsDetailMeta(item)) {
      return;
    }
    const bvid: string = this.resolveItemBvid(item);
    if (bvid === '' && item.aid <= 0 && item.ownerMid <= 0) {
      return;
    }
    if (this.metaFetchingIds.has(item.id)) {
      if (warmDetailTask !== null) {
        void this.fetchSlideDetailOnce(item, bvid, warmDetailTask);
      }
      return;
    }
    this.metaFetchingIds.add(item.id);
    void (async (): Promise<void> => {
      try {
        let resolved: VideoDetailModel | null = null;
        if (warmDetailTask !== null) {
          resolved = await this.fetchSlideDetailOnce(item, bvid, warmDetailTask);
          if (this.pageDisposed) {
            return;
          }
        }
        const stillNeedsDetail: boolean = this.slideOwnerFace(item, this.itemMetaRev) === '' ||
          this.slideViewCount(item, this.itemMetaRev) <= 0 ||
          item.ownerMid <= 0 ||
          item.ownerName === '' ||
          this.actionCounts.needsDetailMeta(item);
        if (stillNeedsDetail && (bvid !== '' || item.aid > 0) && resolved === null) {
          await this.fetchSlideDetailOnce(item, bvid);
          if (this.pageDisposed) {
            return;
          }
        }
        if (this.slideOwnerFace(item, this.itemMetaRev) === '' && item.ownerMid > 0) {
          const upInfo: UpSpaceInfo | null = await BiliUserApi.fetchUpSpaceInfo(item.ownerMid, false);
          if (!this.pageDisposed && upInfo !== null) {
            if (upInfo.officialVerify !== undefined && upInfo.officialVerify >= 0) {
              this.resolvedOwnerOfficialVerify.set(item.ownerMid, upInfo.officialVerify);
            }
            if (upInfo.face !== '') {
              item.ownerFace = upInfo.face;
              this.resolvedFaces.set(item.id, upInfo.face);
            }
            this.bumpItemMetaRev();
          }
        }
      } finally {
        if (this.slideOwnerFace(item, this.itemMetaRev) === '' || this.actionCounts.needsDetailMeta(item)) {
          this.metaFetchingIds.delete(item.id);
        }
      }
    })();
  }

  private applyActiveHdr(allow: boolean): void {
    this.isHdrActive = allow;
    this.syncActiveColorState();
  }

  private resolveSlotHdrBoost(slot: StoryPlayerSlot | undefined, controllerHdr: boolean): boolean {
    const cfg: AppSettings = PrefsStore.settings();
    const bundle: PlayStreamBundle | null = slot !== undefined ? slot.ctrl.getActiveStreamBundle() : null;
    const bundleCanDv: boolean = bundle === null || canBundlePlayDolbyVision(
      bundle,
      SafeArea.isDisplayDolbyVisionSupported(),
      cfg.dolbyVisionMode
    );
    return resolveNativeHdrBoostActive({
      controllerHdrActive: controllerHdr,
      activeQualityId: slot !== undefined ? slot.ctrl.getActiveQualityId() : 0,
      requestedQualityId: slot !== undefined ? slot.currentQuality : this.activeQuality,
      bundleCanPlayDolbyVision: bundleCanDv,
      hdrPlayEnabled: cfg.hdrPlayEnabled
    });
  }

  private onPlaybackSettingsRev(): void {
    this.slots.forEach((slot: StoryPlayerSlot) => {
      slot.colorVpeFailed = false;
      slot.isHdr = this.resolveSlotHdrBoost(slot, slot.ctrl.isHdrActive());
    });
    const activeSlot: StoryPlayerSlot | null = this.activeSlot();
    if (activeSlot !== null) {
      this.isHdrActive = activeSlot.isHdr;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const effComplete: StoryEffectiveCompleteAction = storyResolveEffectiveCompleteAction(
      cfg.storyCompleteMode,
      cfg.playLoopMode,
      cfg.autoPlayNext,
      cfg.portraitFsNoAutoNextRelated
    );
    if (effComplete !== 'next') {
      this.pendingAutoAdvanceOnAppend = false;
    }
    this.syncActiveColorState();
    this.subCtrl.onPlaybackPrefsChanged(() => this.currentMs);
    this.sponsorCtrl.onPlaybackPrefsChanged(
      () => this.currentMs,
      (targetMs: number) => { this.triggerStorySponsorSkip(targetMs, false); },
      () => this.pageActive && !this.isSeeking && !this.isPanSeeking && !this.heroActive
    );
    this.onlineCtrl.onPlaybackPrefsChanged();
    this.mediaCtrl.onPlaybackSettingsChanged();
    this.syncKeepScreenOnState(true);
    this.bumpSlotVisualRev();
  }

  private replayStorySlotFromStart(slot: StoryPlayerSlot): void {
    slot.wantPlay = true;
    slot.currentMs = 0;
    if (this.activeSlotId === slot.itemId) {
      this.currentMs = 0;
      this.dmHitBridge.setTimeMs(0);
      this.subCtrl.syncAtMs(0);
      this.sponsorCtrl.resetSkippedFlags();
      this.danmakuSeekRev += 1;
      this.playError = '';
      if (this.storyDanmakuOn && this.currentCid > 0) {
        this.ensureStoryDanmakuForMs(0, this.sessionSeq);
      }
    }
    slot.ctrl.setAvSessionEnabled(true);
    slot.ctrl.seekTo(0);
    const started: boolean = slot.ctrl.play();
    if (!started && this.activeSlotId === slot.itemId) {
      this.activateSlide(this.currentIndex, true);
    }
  }

  private loadStorySubtitlesForActive(bvid: string, cid: number): void {
    if (bvid === '' || cid <= 0) {
      return;
    }
    this.subCtrl.loadMetaForActive(bvid, cid, () => this.currentMs, () => {
      const slot: StoryPlayerSlot | null = this.activeSlot();
      if (slot !== null && slot.bvid === bvid && slot.cid === cid) {
        this.markSlotAsVr(slot);
      }
    });
  }

  private shouldShowStoryTopSubtitlePill(): boolean {
    const revTouch: number = this.playbackRev + this.subModel.tracks.length + (this.subModel.hasCues ? 1 : 0);
    if (revTouch < 0) {
      return false;
    }
    return storyShouldShowTopSubtitlePill(
      PrefsStore.settings().playerSubtitleBtnMode,
      this.subCtrl.hasSubtitleOrAsrAvailable(),
      this.stageW,
      this.activeSlideIsVr || this.activeSlideVrOn,
      this.playerQuickAudioBtn,
      storyShouldShowTopImmersiveBtn(this.storyTwoFingerImmersive, this.storyTapMode, this.storyHideImmersiveBtn)
    );
  }

  private openAsrSettingsFromStory(): void {
    this.subtitleSheetOpen = false;
    this.moreSheetOpen = false;
    this.stack.pushPathByName('settings_ai', makeSettingsAnchorParam('asr_section'));
  }

  private handleStorySubtitleBtnTrigger(trigger: 'tap' | 'long_press'): void {
    this.subCtrl.handleTopBarTrigger(
      trigger,
      () => this.currentMs,
      () => { this.subtitleSheetOpen = true; },
      () => { this.openAsrSettingsFromStory(); }
    );
  }

  private resolveFadeUiContext(): UIContext | null {
    if (this.pageDisposed) {
      return null;
    }
    try {
      return this.getUIContext();
    } catch (_e) {
      return null;
    }
  }

  private triggerStorySponsorSkip(targetMs: number, backgroundOnly: boolean): void {
    const bgNow: boolean = backgroundOnly || this.appBackgrounded || AvPlayerController.isAppInBackground();
    if (bgNow) {
      this.sponsorFadeHost.cancel(false);
      this.seekActiveStoryDirect(targetMs, true);
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    this.sponsorFadeHost.triggerOrSeekDirect(
      targetMs,
      {
        sponsorSkipFadeOn: cfg.sponsorSkipFadeOn,
        reduceMotion: cfg.reduceMotion,
        backgroundOnly: false,
        audioOnlyMode: false,
        pageActive: this.pageActive && !this.pageDisposed && !this.popCommitted,
        suppressVisualTransition: this.heroActive ||
          this.heroPopFrozen ||
          this.windowRotating ||
          SafeArea.isRotationInProgress(),
        firstFrameReady: this.firstFrameReady,
        fromMs: this.currentMs,
        targetMs: targetMs
      },
      this.animationSpeed,
      false
    );
  }

  private loadStorySponsorForActive(bvid: string, cid: number): void {
    if (bvid === '' || cid <= 0) {
      return;
    }
    this.sponsorCtrl.loadForActive(
      bvid, cid, () => this.currentMs,
      (targetMs: number) => { this.triggerStorySponsorSkip(targetMs, false); },
      false, false, () => this.pageActive && !this.isSeeking && !this.isPanSeeking && !this.heroActive
    );
  }

  private seekActiveStoryDirect(targetMs: number, backgroundOnly: boolean = false): void {
    const clamped: number = Math.max(0, Math.min(this.durationMs > 0 ? this.durationMs : targetMs, Math.round(targetMs)));
    const slot: StoryPlayerSlot | null = this.activeSlot();
    if (slot !== null) {
      slot.currentMs = clamped;
    }
    this.dmHitBridge.setTimeMs(clamped);
    if (!backgroundOnly) {
      this.currentMs = clamped;
      this.subCtrl.syncAtMs(clamped);
      this.danmakuSeekRev += 1;
      if (this.storyDanmakuOn && this.currentCid > 0) {
        this.ensureStoryDanmakuForMs(clamped, this.sessionSeq);
      }
    }
    const ctrl: AvPlayerController | null = slot !== null ? slot.ctrl : this.activeCtrl();
    if (ctrl !== null) {
      ctrl.seekTo(clamped);
    }
  }

  private seekActiveStoryWithSponsorCheck(rawTargetMs: number, fromUserSeek: boolean): void {
    let destMs: number = rawTargetMs;
    let sponsorAutoJumped: boolean = false;
    if (fromUserSeek) {
      const jump: StorySponsorSeekJumpResult = this.sponsorCtrl.resolveUserSeek(rawTargetMs);
      destMs = jump.targetMs;
      sponsorAutoJumped = jump.jumped;
      if (jump.jumped && jump.toastText !== '') {
        Haptics.soft();
        Toast.playerInfo(jump.toastText);
      }
    }
    if (sponsorAutoJumped) {
      this.triggerStorySponsorSkip(destMs, false);
      return;
    }
    this.sponsorFadeHost.cancel(false);
    this.seekActiveStoryDirect(destMs, false);
    this.checkStorySponsorAtMs(destMs, false);
  }

  private checkStorySponsorAtMs(ms: number, backgroundOnly: boolean = false): void {
    if (!backgroundOnly && !this.pageActive) {
      return;
    }
    this.sponsorCtrl.evaluateAtMs(ms, backgroundOnly, (targetMs: number) => {
      this.triggerStorySponsorSkip(targetMs, backgroundOnly);
    });
  }

  private openSponsorSettingsFromStory(): void {
    this.sponsorSheetOpen = false;
    this.moreSheetOpen = false;
    this.stack.pushPathByName('settings_sponsor', null);
  }

  private currentDragSponsorBadgeText(): string {
    return (this.isSeeking || this.isPanSeeking)
      ? this.sponsorCtrl.dragBadgeText(this.seekPreviewMs, PrefsStore.settings().sponsorShowBarSegments)
      : '';
  }

  private currentDragSponsorBadgeColor(): string {
    return (this.isSeeking || this.isPanSeeking)
      ? this.sponsorCtrl.dragBadgeColor(this.seekPreviewMs, PrefsStore.settings().sponsorShowBarSegments)
      : '';
  }

  private currentSlideHasBottomNotice(): boolean {
    const cur: VideoCardItem | null = this.currentItem();
    return cur !== null && (this.shouldShowStoryNotice(cur, this.itemMetaRev) ||
      (this.itemMetaRev >= 0 && this.chargeVideoRev >= 0 && ChargeContentLabel.isCardChargeOnly(cur)));
  }

  private currentSlideLandscapeFsBtnTopY(): number {
    const cur: VideoCardItem | null = this.currentItem();
    return (cur !== null && this.shouldShowStoryLandscapeFsBtn(cur, this.slotVisualRev))
      ? this.storyLandscapeFsBtnTopY(cur, this.slotVisualRev)
      : -1;
  }

  private resolveSlideColorKind(itemId: string, _rev: number): ColorSurfaceKind {
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    return (slot !== undefined && !slot.vrActive) ? slot.colorSurfaceKind : 'direct';
  }

  private detachSlotColor(slot: StoryPlayerSlot): void {
    const oldSid: string = slot.colorVideoSurfaceId;
    if (slot.colorCtrl !== null) {
      slot.colorCtrl.setOnRuntimeError(null);
      slot.colorCtrl.detach();
      slot.colorCtrl = null;
    }
    slot.colorVideoSurfaceId = '';
    if (oldSid !== '') {
      slot.ctrl.markSurfaceDetached(oldSid);
    }
  }

  private syncActiveColorState(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const rawMode: string = resolveScopedSdrColorMode(cfg.sdrFullColorMode, cfg.sdrFullColorStory);
    const active: StoryPlayerSlot | null = this.activeSlot();
    const plan: EffectiveColorPlan = resolveEffectiveColorPlan(
      rawMode, this.isHdrActive, active !== null ? active.vrActive : false, false,
      active !== null ? active.videoW : this.videoW, active !== null ? active.videoH : this.videoH,
      active !== null ? active.colorVpeFailed : false
    );
    if (!colorPlanEqual(this.colorPlan, plan)) {
      this.colorPlan = plan;
    }
    let changed: boolean = false;
    this.slots.forEach((slot: StoryPlayerSlot) => {
      const targetKind: ColorSurfaceKind = (active !== null && slot === active && !slot.vrActive) ? plan.surfaceKind : 'direct';
      if (slot.colorSurfaceKind !== targetKind) {
        if (slot.colorSurfaceKind !== 'direct') {
          this.detachSlotColor(slot);
        } else if (slot.surfaceId !== '') {
          slot.ctrl.markSurfaceDetached(slot.surfaceId);
        }
        slot.colorSurfaceKind = targetKind;
        changed = true;
      }
    });
    if (changed) {
      this.bumpSlotVisualRev();
    }
    if (plan.wantWideGamut && this.pageActive && !this.appBackgrounded) {
      SafeArea.enterWideGamut(this.wideGamutToken);
    } else {
      SafeArea.leaveWideGamut(this.wideGamutToken);
    }
  }

  private clearSingleTapTimer(): void {
    if (this.singleTapTimer >= 0) {
      clearTimeout(this.singleTapTimer);
      this.singleTapTimer = -1;
    }
  }

  private clearTwoFingerHoldTimer(): void {
    if (this.twoFingerHoldTimer >= 0) {
      clearTimeout(this.twoFingerHoldTimer);
      this.twoFingerHoldTimer = -1;
    }
  }

  private resetTwoFingerImmersiveState(): void {
    this.clearTwoFingerHoldTimer();
    this.activeFingerCount = 0;
    this.twoFingerActive = false;
    this.twoFingerTriggered = false;
    this.storyPinching = false;
    this.twoFingerId0 = -1;
    this.twoFingerId1 = -1;
  }

  private isAnyStorySheetOpen(): boolean {
    return this.commentSheetOpen ||
      this.favSheetOpen ||
      this.dmComposeOpen ||
      this.dmSettingsSheetOpen ||
      this.qualitySheetOpen ||
      this.moreSheetOpen ||
      this.subtitleSheetOpen ||
      this.sponsorSheetOpen ||
      this.shareSheetOpen ||
      this.coinSheetOpen ||
      this.sleepTimerSheetOpen;
  }

  private shouldBlockSingleFingerForTwoFinger(): boolean {
    if (!this.storyTwoFingerImmersive) {
      return false;
    }
    return this.activeFingerCount >= 2 ||
      this.twoFingerActive ||
      this.twoFingerTriggered ||
      Date.now() < this.twoFingerSuppressUntilMs;
  }

  private touchPointX(t: TouchObject): number { return storyTouchPointX(t); }

  private touchPointY(t: TouchObject): number { return storyTouchPointY(t); }

  private collectActiveTouches(ev: TouchEvent): TouchObject[] { return storyCollectActiveTouches(ev); }

  /**
   * Story 双指长按切换纯净沉浸状态机：
   * - 仅在开启设置「storyTwoFingerImmersive」时激活，默认关闭对现有手势零影响；
   * - 精确追踪双指按下锚点与双指间距，保持静止 >= 450ms（单指漂移 <= 18vp 且双指间距变化 < 12vp）才触发切换；
   * - 一旦间距变化达到捏合阈值或单指位移超限立即让位于双指捏合 / 滑屏，并与单指长按倍速、横滑进度、单击/双击点赞严格互斥。
   */
  private handleTwoFingerImmersiveTouch(ev: TouchEvent): void {
    if (this.screenLocked || !this.storyTwoFingerImmersive) {
      if (this.twoFingerHoldTimer >= 0 || this.activeFingerCount > 0 || this.twoFingerActive || this.twoFingerTriggered) {
        this.resetTwoFingerImmersiveState();
      }
      return;
    }
    if (ev.type === TouchType.Cancel) {
      this.resetTwoFingerImmersiveState();
      return;
    }
    const active: TouchObject[] = this.collectActiveTouches(ev);
    const count: number = active.length;
    const prevCount: number = this.activeFingerCount;
    this.activeFingerCount = count;

    if (count === 0) {
      this.clearTwoFingerHoldTimer();
      if (this.twoFingerTriggered || this.twoFingerActive || this.storyPinching) {
        const suppressMs: number = this.twoFingerTriggered ? STORY_TWO_FINGER_SUPPRESS_MS : 180;
        this.twoFingerSuppressUntilMs = Math.max(this.twoFingerSuppressUntilMs, Date.now() + suppressMs);
      }
      this.twoFingerActive = false;
      this.twoFingerTriggered = false;
      this.storyPinching = false;
      this.twoFingerId0 = -1;
      this.twoFingerId1 = -1;
      return;
    }

    if (count === 1) {
      this.clearTwoFingerHoldTimer();
      if (ev.type === TouchType.Down && prevCount === 0) {
        this.twoFingerActive = false;
        this.twoFingerTriggered = false;
        this.storyPinching = false;
        this.twoFingerId0 = -1;
        this.twoFingerId1 = -1;
      } else if (this.twoFingerTriggered) {
        this.twoFingerSuppressUntilMs = Math.max(this.twoFingerSuppressUntilMs, Date.now() + STORY_TWO_FINGER_SUPPRESS_MS);
      }
      return;
    }

    if (count >= 3) {
      this.twoFingerActive = true;
      this.clearTwoFingerHoldTimer();
      return;
    }

    // count === 2
    if (this.gestureHud.longPressBoosting) {
      this.clearTwoFingerHoldTimer();
      return;
    }
    this.twoFingerActive = true;
    this.clearSingleTapTimer();
    if (this.twoFingerTriggered || this.storyPinching || this.vrPinching ||
      this.isPanSeeking || this.vrPanning || this.storyPanMode !== '' || this.playError !== '' ||
      this.heroActive || this.heroPopFrozen || this.isAnyStorySheetOpen()) {
      this.clearTwoFingerHoldTimer();
      return;
    }

    if (ev.type === TouchType.Down && prevCount < 2) {
      const t0: TouchObject = active[0];
      const t1: TouchObject = active[1];
      const x0: number = this.touchPointX(t0);
      const y0: number = this.touchPointY(t0);
      const x1: number = this.touchPointX(t1);
      const y1: number = this.touchPointY(t1);
      this.twoFingerId0 = t0.id;
      this.twoFingerId1 = t1.id;
      this.twoFingerAnchorX0 = x0;
      this.twoFingerAnchorY0 = y0;
      this.twoFingerAnchorX1 = x1;
      this.twoFingerAnchorY1 = y1;
      this.clearTwoFingerHoldTimer();
      this.twoFingerHoldTimer = setTimeout(() => {
        this.twoFingerHoldTimer = -1;
        if (this.pageDisposed || !this.pageActive || !this.storyTwoFingerImmersive) {
          return;
        }
        if (this.activeFingerCount !== 2 || this.twoFingerTriggered || this.storyPinching ||
          this.vrPinching || this.gestureHud.longPressBoosting || this.isPanSeeking || this.vrPanning || this.storyPanMode !== '' ||
          this.playError !== '' || this.heroActive || this.heroPopFrozen || this.isAnyStorySheetOpen()) {
          return;
        }
        this.twoFingerTriggered = true;
        this.twoFingerSuppressUntilMs = Date.now() + STORY_TWO_FINGER_SUPPRESS_MS;
        this.clearSingleTapTimer();
        this.setPureImmersiveMode(!this.pureImmersiveMode, true);
      }, STORY_TWO_FINGER_HOLD_MS);
    } else if (ev.type === TouchType.Move && this.twoFingerHoldTimer >= 0) {
      let t0: TouchObject | null = null;
      let t1: TouchObject | null = null;
      for (let i = 0; i < active.length; i++) {
        const cur: TouchObject = active[i];
        if (cur.id === this.twoFingerId0) {
          t0 = cur;
        } else if (cur.id === this.twoFingerId1) {
          t1 = cur;
        }
      }
      if (t0 === null || t1 === null) {
        this.clearTwoFingerHoldTimer();
        return;
      }
      const broken: boolean = storyTwoFingerHoldBroken(
        { x0: this.twoFingerAnchorX0, y0: this.twoFingerAnchorY0, x1: this.twoFingerAnchorX1, y1: this.twoFingerAnchorY1 },
        { x0: this.touchPointX(t0), y0: this.touchPointY(t0), x1: this.touchPointX(t1), y1: this.touchPointY(t1) },
        STORY_TWO_FINGER_MAX_MOVE_VP,
        STORY_TWO_FINGER_MAX_PINCH_DELTA_VP
      );
      if (broken) {
        this.clearTwoFingerHoldTimer();
      }
    }
  }

  private resolveStoryTouchPoint(event: BaseGestureEvent): number[] {
    if (this.stageTouchDownValid && Number.isFinite(this.stageTouchDownX) && Number.isFinite(this.stageTouchDownY)) {
      return [this.stageTouchDownX, this.stageTouchDownY];
    }
    if (event.fingerList !== undefined && event.fingerList.length > 0) {
      const f: FingerInfo | undefined = event.fingerList[0];
      if (f !== undefined && Number.isFinite(f.localX) && Number.isFinite(f.localY)) {
        return [f.localX, f.localY];
      }
    }
    return [this.stageW * 0.5, this.stageH * 0.5];
  }

  private resolveStorySideVerticalKind(event: BaseGestureEvent): StorySideVerticalKind {
    const pt: number[] = this.resolveStoryTouchPoint(event);
    const cfg: AppSettings = PrefsStore.settings();
    return storyClassifySideVerticalZone({
      startX: pt[0],
      startY: pt[1],
      stageW: this.stageW,
      stageH: this.stageH,
      topInset: this.topInset,
      bottomInset: this.bottomInset,
      storySideVerticalGesture: cfg.storySideVerticalGesture,
      verticalGestureMode: cfg.verticalGestureMode,
      leftSlideBrightness: cfg.leftSlideBrightness,
      rightSlideVolume: cfg.rightSlideVolume,
      smartGripInvertActive: cfg.smartGripOn && cfg.smartGripInvertVert,
      smartGripThumbLeft: SmartGrip.isLeft(this.smartGripOn, this.smartGripSide),
      screenLocked: this.screenLocked,
      vrDragLocked: this.activeSlideVrOn && this.vrDragLocked,
      actionRailTouchActive: this.actionRailTouchActive,
      anySheetOpen: this.isAnyStorySheetOpen(),
      twoFingerBlocked: this.shouldBlockSingleFingerForTwoFinger(),
      heroBlocked: this.heroActive || this.heroPopFrozen
    });
  }

  private resetStorySideMediaDrag(): void {
    const prev: StoryStagePanIntent = this.storyPanMode;
    this.storyPanMode = '';
    this.stageTouchDownValid = false;
    if (prev === 'brightness') {
      this.mediaCtrl.endBrightnessDrag();
    } else if (prev === 'volume') {
      this.mediaCtrl.endVolumeDrag(true);
    } else {
      this.mediaCtrl.cancelTransient();
    }
  }

  private resolveStoryPanOffsets(event: BaseGestureEvent): number[] {
    const panEvt: PanGestureEvent = event as PanGestureEvent;
    let ox: number = Number.isFinite(panEvt.offsetX) ? panEvt.offsetX : 0;
    let oy: number = Number.isFinite(panEvt.offsetY) ? panEvt.offsetY : 0;
    if (ox === 0 && oy === 0 && this.stageTouchDownValid) {
      ox = this.lastTouchX - this.stageTouchDownX;
      oy = this.lastTouchY - this.stageTouchDownY;
    }
    return [ox, oy];
  }

  private judgeStorySwiperGesture(event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult {
    if (current.isBuiltIn() && current.getType() === GestureControl.GestureType.PAN_GESTURE) {
      const off: number[] = this.resolveStoryPanOffsets(event);
      const sideKind: StorySideVerticalKind = this.resolveStorySideVerticalKind(event);
      const otherBusy: boolean = this.storyPanMode !== '' || this.isPanSeeking || this.vrPanning ||
        this.gestureHud.longPressBoosting || this.storyPinching || this.vrPinching || this.twoFingerActive ||
        (event.fingerList !== undefined && event.fingerList.length >= 2);
      if (storyShouldSwiperYieldToSideGesture(sideKind, off[0], off[1], otherBusy)) {
        return GestureJudgeResult.REJECT;
      }
    }
    return GestureJudgeResult.CONTINUE;
  }

  private judgeStoryStageGesture(event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult {
    const gType: GestureControl.GestureType = current.getType();
    if (this.screenLocked &&
      (gType === GestureControl.GestureType.LONG_PRESS_GESTURE ||
        gType === GestureControl.GestureType.PAN_GESTURE ||
        gType === GestureControl.GestureType.PINCH_GESTURE)) {
      return GestureJudgeResult.REJECT;
    }
    if (gType === GestureControl.GestureType.LONG_PRESS_GESTURE && !PrefsStore.settings().longPressBoostOn) {
      return GestureJudgeResult.REJECT;
    }
    if (this.actionRailTouchActive &&
      (gType === GestureControl.GestureType.LONG_PRESS_GESTURE || gType === GestureControl.GestureType.PAN_GESTURE)) {
      return GestureJudgeResult.REJECT;
    }
    if (this.storyTwoFingerImmersive) {
      const fingerCount: number = Math.max(
        this.activeFingerCount,
        event.fingerList !== undefined ? event.fingerList.length : 0
      );
      const now: number = Date.now();
      if (gType === GestureControl.GestureType.LONG_PRESS_GESTURE) {
        if (fingerCount >= 2 || this.twoFingerActive || this.twoFingerTriggered || now < this.twoFingerSuppressUntilMs) {
          return GestureJudgeResult.REJECT;
        }
      } else if (gType === GestureControl.GestureType.PAN_GESTURE) {
        if (fingerCount >= 2 || this.twoFingerTriggered || now < this.twoFingerSuppressUntilMs) {
          return GestureJudgeResult.REJECT;
        }
      } else if (gType === GestureControl.GestureType.PINCH_GESTURE) {
        if (this.twoFingerTriggered || now < this.twoFingerSuppressUntilMs) {
          return GestureJudgeResult.REJECT;
        }
      }
    }
    if (gType === GestureControl.GestureType.PAN_GESTURE && !current.isBuiltIn()) {
      if (this.gestureHud.longPressBoosting || this.vrPinching || this.storyPinching ||
        this.shouldBlockSingleFingerForTwoFinger() || (event.fingerList !== undefined && event.fingerList.length >= 2)) {
        return GestureJudgeResult.REJECT;
      }
      const off: number[] = this.resolveStoryPanOffsets(event);
      const sideKind: StorySideVerticalKind = this.resolveStorySideVerticalKind(event);
      const canHoriz: boolean = this.activeSlideVrOn || this.durationMs > 0;
      if (!storyShouldChildPanAccept(sideKind, off[0], off[1], canHoriz)) {
        return GestureJudgeResult.REJECT;
      }
    }
    return GestureJudgeResult.CONTINUE;
  }

  private clearStallWatchdog(): void {
    if (this.stallWatchdogTimer >= 0) {
      clearTimeout(this.stallWatchdogTimer);
      this.stallWatchdogTimer = -1;
    }
  }

  private armStallWatchdog(seq: number, slotId: string, bvid: string, cid: number, storyQn: number): void {
    this.clearStallWatchdog();
    if (bvid === '' || cid <= 0) {
      return;
    }
    this.stallWatchdogTimer = setTimeout(() => {
      this.stallWatchdogTimer = -1;
      if (seq !== this.sessionSeq || !this.pageActive || this.activeSlotId !== slotId) {
        return;
      }
      const slot: StoryPlayerSlot | undefined = this.slots.get(slotId);
      if (slot === undefined || this.firstFrameReady || this.currentMs > 100 || this.playError !== '') {
        return;
      }
      // 8 秒仍未出首帧则重建干净实例并自动切换同源 MP4 直链自愈，彻底杜绝无限转圈
      void BiliVideoApi.fetchDirectMp4Url(bvid, cid, Math.min(storyQn, 64)).then((mp4: string) => {
        if (seq !== this.sessionSeq || !this.pageActive || this.activeSlotId !== slotId || this.firstFrameReady) {
          return;
        }
        const curSlot: StoryPlayerSlot | undefined = this.slots.get(slotId);
        if (curSlot === undefined) {
          return;
        }
        if (mp4 !== '') {
          void curSlot.ctrl.loadDirectUrl(mp4, 0, this.pageActive, true);
        } else {
          this.isBuffering = false;
          this.playError = '加载超时，点击重试';
        }
      });
    }, 8000);
  }

  private clearPendingNextPrefetch(): void {
    this.pendingNextPrefetch = null;
    if (this.nextPrefetchFallbackTimer >= 0) {
      clearTimeout(this.nextPrefetchFallbackTimer);
      this.nextPrefetchFallbackTimer = -1;
    }
    if (this.nextPreloadDelayTimer >= 0) {
      clearTimeout(this.nextPreloadDelayTimer);
      this.nextPreloadDelayTimer = -1;
    }
  }

  private flushPendingNextPrefetch(): void {
    if (this.nextPrefetchFallbackTimer >= 0) {
      clearTimeout(this.nextPrefetchFallbackTimer);
      this.nextPrefetchFallbackTimer = -1;
    }
    const task: (() => void) | null = this.pendingNextPrefetch;
    this.pendingNextPrefetch = null;
    if (task !== null) {
      task();
    }
  }

  private shouldSkipNextPreload(): boolean { return storyNextPreloadPolicy() === 'skip'; }

  private resolveStoryQuality(): number {
    const raw: number = this.sessionQualityOverride > 0
      ? this.sessionQualityOverride
      : PrefsStore.settings().storyQuality;
    return PlayPreloadCache.resolveDefaultQuality(raw);
  }

  private storyQualityOptions(): StoryQualityOption[] {
    const opts: StoryQualityOption[] = [{ qn: 0, label: '自动（跟随默认画质）' }];
    const candidates: number[] = this.activeAcceptQualities.length > 0
      ? this.activeAcceptQualities
      : [120, 116, 112, 80, 64, 32];
    const seen: Set<number> = new Set<number>();
    for (let i = 0; i < candidates.length; i++) {
      const q: number = candidates[i];
      if (q > 0 && !seen.has(q)) {
        seen.add(q);
        opts.push({ qn: q, label: storyQualityLabel(q) });
      }
    }
    return opts;
  }

  private activeStoryDolbyStatus(): BundleDolbyVisionStatus {
    const active: StoryPlayerSlot | null = this.activeSlot();
    const bundle: PlayStreamBundle | null = active !== null ? active.ctrl.getActiveStreamBundle() : null;
    return evaluateBundleDolbyVisionStatus(
      bundle,
      SafeArea.isDisplayDolbyVisionSupported(),
      PrefsStore.settings().dolbyVisionMode
    );
  }

  private activeStoryDolbyBadgeText(): string {
    const status: BundleDolbyVisionStatus = this.activeStoryDolbyStatus();
    if (status === 'none') {
      const mode: string = normalizeDolbyVisionMode(PrefsStore.settings().dolbyVisionMode);
      return (!SafeArea.isDisplayDolbyVisionSupported() && mode === DOLBY_VISION_MODE_DOWNGRADE) ? '自动降级' : '';
    }
    return dolbyVisionQualityBadgeText(status, SafeArea.isDisplayHdrSupported(), false);
  }

  private applyStoryQualityChoice(qn: number): void {
    this.qualitySheetOpen = false;
    this.sessionQualityOverride = qn;
    const cfg: AppSettings = PrefsStore.settings();
    cfg.storyQuality = qn;
    cfg.storyQualityMigratedV2 = true;
    PrefsStore.saveSettings(cfg);
    const dvStatus: BundleDolbyVisionStatus = this.activeStoryDolbyStatus();
    if (qn === 126 && (dvStatus === 'downgrade_p5' || dvStatus === 'downgrade_user' ||
      (!SafeArea.isDisplayDolbyVisionSupported() && normalizeDolbyVisionMode(cfg.dolbyVisionMode) === DOLBY_VISION_MODE_DOWNGRADE))) {
      Toast.playerInfo(dvStatus === 'downgrade_p5'
        ? '该视频为杜比视界 Profile 5（无 HDR 兼容层），将自动降级播放'
        : '当前杜比视界策略为始终降级，将自动降级播放');
    } else {
      Toast.playerInfo(qn > 0 ? ('竖屏画质已切换为 ' + storyQualityLabel(qn)) : '竖屏画质已设为跟随默认');
    }
    const active: StoryPlayerSlot | null = this.activeSlot();
    if (active !== null && this.pageActive) {
      const resumePos: number = this.currentMs > 800 ? this.currentMs : 0;
      void this.loadSlotMedia(active, this.isPlaying || active.wantPlay, true, resumePos);
    }
  }

  private resolveItemBvid(item: VideoCardItem): string { return storyResolveItemBvid(item); }

  /**
   * 解析从外部入口进入 Story 竖屏页时首条视频的续播位置（毫秒，0 表示从头）：
   * - 路由显式移交位置（播放页切竖屏、横屏全屏返回）优先；
   * - 否则读取本地断点与账号云端进度索引，并与卡片内嵌进度按全站统一仲裁规则合并，
   *   修复竖屏模式退出后再进入同一视频从 0:00 开头的问题。
   */
  private resolveStoryInitialResumeMs(item: VideoCardItem | null, routeResumeMs?: number): number {
    if (item === null || item.isLive) {
      return routeResumeMs !== undefined && Number.isFinite(routeResumeMs) && routeResumeMs >= 1000
        ? Math.floor(routeResumeMs)
        : 0;
    }
    const bvid: string = this.resolveItemBvid(item);
    if (bvid === '') {
      return routeResumeMs !== undefined && Number.isFinite(routeResumeMs) && routeResumeMs >= 1000
        ? Math.floor(routeResumeMs)
        : 0;
    }
    const local = PrefsStore.loadProgressRecord(bvid, item.cid);
    const cloud = BiliHttp.hasLoginCookie()
      ? sharedWatchProgressIndex.lookupCloud(BiliHttp.authIdentityTag(), bvid, item.cid, item.epId ?? 0, false)
      : null;
    return resolveStoryEntryResumeMs({
      explicitResumeMs: routeResumeMs,
      embeddedProgressSec: item.progressSec,
      cardCompleted: item.badgeText === '已看完',
      durationSec: item.duration,
      local: local,
      cloud: cloud
    });
  }

  /**
   * 调度下一条视频预加载：
   * - 当前条出首帧后延迟 120ms 启动下一条后台 prepared 预加载（既避免快速连划时浪费流量/解码器，又不抢占当前首帧带宽）；
   * - 弱网兜底 1.1s 释放，确保当前条慢时下一条仍能及时开始预载。
   */
  private scheduleNextPreload(idx: number, seq: number): void {
    this.clearPendingNextPrefetch();
    this.preloadWindowOpen = false;
    if (!this.pageActive || this.appBackgrounded || AvPlayerController.isAppInBackground() || this.shouldSkipNextPreload()) {
      return;
    }
    const runPreload = (): void => {
      if (!this.pageActive || seq !== this.sessionSeq) {
        return;
      }
      if (this.nextPreloadDelayTimer >= 0) {
        clearTimeout(this.nextPreloadDelayTimer);
      }
      this.nextPreloadDelayTimer = setTimeout(() => {
        this.nextPreloadDelayTimer = -1;
        if (this.pageActive && seq === this.sessionSeq) {
          this.preloadWindowOpen = true;
          this.preloadNextSlide(idx);
        }
      }, 120);
    };
    if (this.firstFrameReady) {
      runPreload();
      return;
    }
    this.pendingNextPrefetch = runPreload;
    this.nextPrefetchFallbackTimer = setTimeout(() => {
      this.nextPrefetchFallbackTimer = -1;
      this.flushPendingNextPrefetch();
    }, 1100);
  }

  /** 下一条按执行时的网络策略解析地址或准备播放器 */
  private preloadNextSlide(idx: number): void {
    const mode = storyNextPreloadPolicy();
    if (idx !== this.currentIndex || !this.pageActive || this.appBackgrounded || AvPlayerController.isAppInBackground() || mode === 'skip') {
      return;
    }
    const nextIdx: number = idx + 1;
    if (nextIdx < 0 || nextIdx >= this.items.length) {
      return;
    }
    const nxt: VideoCardItem = this.items[nextIdx];
    if (nxt.isLive) {
      return;
    }
    const bvid: string = this.resolveItemBvid(nxt);
    const storyQn: number = this.resolveStoryQuality();
    if (mode === 'address') {
      if (bvid !== '') {
        PlayPreloadCache.warmVideo(bvid, nxt.cid, storyQn, false, false, 'address');
      }
      return;
    }
    const needNextMeta: boolean = storyShouldPreloadFirstSlideMeta(nxt, this.actionCounts.needsDetailMeta(nxt));
    if (bvid !== '') {
      const warmNext: WarmVideoEntry | null = PlayPreloadCache.warmVideo(
        bvid, nxt.cid, storyQn, needNextMeta, true, 'media',
        (): boolean => this.canPrepareStoryMedia() && this.items[this.currentIndex + 1]?.id === nxt.id
      );
      if (needNextMeta) {
        this.ensureSlideMeta(nxt, warmNext !== null ? warmNext.detailTask : null);
      }
    } else if (needNextMeta) {
      this.ensureSlideMeta(nxt);
    }
    const nextSlot: StoryPlayerSlot | undefined = this.slots.get(nxt.id);
    if (nextSlot !== undefined && this.effectiveSlotSurfaceId(nextSlot) !== '') {
      if (nextSlot.loadState === 'idle') {
        void this.loadSlotMedia(nextSlot, false, false);
      } else if (nextSlot.preparedReady || nextSlot.loadState === 'prepared') {
        this.prefetchLookaheadItem(idx + 2);
      }
    }
  }

  private canPrepareStoryMedia(): boolean {
    return this.pageActive && !this.appBackgrounded && !AvPlayerController.isAppInBackground() &&
      storyNextPreloadPolicy() === 'prepare';
  }

  /** 二级前瞻预热（仅 Wi-Fi，待 idx+1 进入 prepared 后触发）：提前拉取 idx+2 的 playurl 与非固定首段 RAM */
  private prefetchLookaheadItem(lookaheadIdx: number): void {
    if (!this.canPrepareStoryMedia() || lookaheadIdx !== this.currentIndex + 2) {
      return;
    }
    if (lookaheadIdx < 0 || lookaheadIdx >= this.items.length) {
      return;
    }
    const it: VideoCardItem = this.items[lookaheadIdx];
    if (it.isLive) {
      return;
    }
    const bvid: string = this.resolveItemBvid(it);
    if (bvid !== '') {
      PlayPreloadCache.warmVideo(bvid, it.cid, this.resolveStoryQuality(), false, false, 'media',
        (): boolean => this.canPrepareStoryMedia() && this.items[this.currentIndex + 2]?.id === it.id);
    }
  }

  private silenceAllSlots(stopping: boolean, deferBgTaskStop: boolean = false): void {
    this.slots.forEach((slot: StoryPlayerSlot) => {
      slot.wantPlay = false;
      if (slot.vrCtrl !== null) {
        slot.vrCtrl.setPaused(true);
      }
      if (slot.colorCtrl !== null) {
        slot.colorCtrl.setPaused(true);
      }
      slot.ctrl.setAvSessionEnabled(false);
      slot.ctrl.silenceAndPauseNow(stopping, true, deferBgTaskStop);
      if (!stopping && slot.loadState === 'playing') {
        slot.loadState = 'paused';
      }
    });
  }

  private releaseAllSlots(deferNativeRelease: boolean = false): void {
    const list: StoryPlayerSlot[] = [];
    this.slots.forEach((slot: StoryPlayerSlot) => {
      list.push(slot);
    });
    this.slots.clear();
    this.activeSlotId = '';
    for (let i = 0; i < list.length; i++) {
      const s: StoryPlayerSlot = list[i];
      s.wantPlay = false;
      s.loadSeq += 1;
      if (s.vrCtrl !== null) {
        s.vrCtrl.detach();
        s.vrCtrl = null;
      }
      this.detachSlotColor(s);
      s.ctrl.setAvSessionEnabled(false);
      s.ctrl.silenceAndPauseNow(true);
      if (deferNativeRelease) {
        const ctrlRef: AvPlayerController = s.ctrl;
        setTimeout(() => {
          void ctrlRef.release();
        }, 24);
      } else {
        void s.ctrl.release();
      }
    }
  }

  private buildSlotCallbacks(itemId: string): PlayerCallbacks {
    return {
      onStateChange: (st: string) => {
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot === undefined || !this.pageActive) {
          return;
        }
        const isActive: boolean = this.activeSlotId === itemId;
        if (st === 'prepared') {
          slot.preparedReady = true;
          if (!slot.wantPlay) {
            slot.loadState = 'prepared';
            DiagLog.record('STORY', 'preload prepared idx=' + String(slot.idx));
            if (slot.idx === this.currentIndex + 1) {
              this.prefetchLookaheadItem(this.currentIndex + 2);
            }
          }
        } else if (st === 'playing') {
          // 硬隔离：非当前活跃滑块绝不允许后台出声或继续播放
          if (!isActive || !slot.wantPlay) {
            slot.wantPlay = false;
            slot.ctrl.setAvSessionEnabled(false);
            slot.ctrl.silenceAndPauseNow(false);
            slot.loadState = 'paused';
            return;
          }
          slot.loadState = 'playing';
          slot.preparedReady = true;
          slot.firstFrameReady = true;
          slot.errorMsg = '';
          this.bumpSlotVisualRev();
        } else if (st === 'paused' || st === 'stopped' || st === 'completed') {
          if (slot.loadState === 'playing') {
            slot.loadState = 'paused';
          }
        }

        if (!isActive) {
          return;
        }
        if (this.bgListenCtrl.consumeRestoreStateEvent(st, slot.ctrl.isPureAudioStream(), slot.wantPlay)) {
          return;
        }
        this.isPlaying = st === 'playing';
        if (st === 'playing') {
          this.firstFrameReady = true;
          this.isBuffering = false;
          this.playError = '';
          this.tryTriggerStoryCardHeroEarlyReveal();
          this.clearStallWatchdog();
          this.flushPendingNextPrefetch();
        } else if (st === 'paused' || st === 'stopped' || st === 'completed') {
          this.isBuffering = false;
        } else if (st === 'prepared' && !slot.wantPlay) {
          this.isBuffering = false;
        }
      },
      onFirstFrame: () => {
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot === undefined || !this.pageActive) {
          return;
        }
        slot.firstFrameReady = true;
        slot.errorMsg = '';
        this.bumpSlotVisualRev();
        if (this.activeSlotId === itemId) {
          this.sponsorFadeHost.notifySeekLanded(slot.currentMs);
          this.bgListenCtrl.clearRestoringVideo();
          this.firstFrameReady = true;
          this.isBuffering = false;
          this.playError = '';
          this.tryTriggerStoryCardHeroEarlyReveal();
          this.clearStallWatchdog();
          this.flushPendingNextPrefetch();
        }
      },
      onSeekDone: (landedMs: number) => {
        if (this.activeSlotId === itemId) {
          this.sponsorFadeHost.notifySeekLanded(landedMs);
        }
      },
      onTimeUpdate: (ms: number) => {
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot === undefined) {
          return;
        }
        slot.currentMs = ms;
        if (this.appBackgrounded || AvPlayerController.isAppInBackground()) {
          if (this.activeSlotId === itemId) {
            this.checkStorySponsorAtMs(ms, true);
          }
          return;
        }
        if (this.activeSlotId === itemId) {
          this.sponsorFadeHost.notifyTimeProgress(ms);
          this.dmHitBridge.setTimeMs(ms);
          this.subCtrl.syncAtMs(ms);
          if (this.storyDanmakuOn && this.currentCid > 0) {
            this.ensureStoryDanmakuForMs(ms, this.sessionSeq);
          }
          if (this.pageActive && !this.isSeeking && !this.isPanSeeking) {
            if (!shouldDeferBackgroundSyncDuringLongPress(this.gestureHud.longPressBoosting, false)) {
              this.maybeTickStoryHistory(itemId, ms);
              this.syncActiveContinuePlay(ms, false);
            }
            if (!this.heroActive) {
              this.checkStorySponsorAtMs(ms, false);
            }
          }
          // 旋转、评论抽屉开合/展示或退场转场窗口内暂停 10Hz @State currentMs 刷新，避免抢占主线程；落定后自动补齐
          if (
            this.heroActive ||
            this.windowRotating ||
            SafeArea.isRotationInProgress() ||
            this.popCommitted ||
            storyShouldPauseTimeSyncForCommentSheet(this.commentSheetOpen, this.commentStageTransitioning)
          ) {
            return;
          }
          if (!this.isSeeking && !this.isPanSeeking) {
            const nowTs: number = Date.now();
            const minGapMs: number = storyComputeTimeSyncMinGapMs(
              this.pureImmersiveMode,
              this.isPureProgressBarVisibleNow(),
              this.gestureHud.longPressBoosting
            );
            if (minGapMs <= 0 || (nowTs - this.lastUiTimeSyncTs) >= minGapMs) {
              this.lastUiTimeSyncTs = nowTs;
              this.currentMs = ms;
            }
          }
        }
      },
      onDuration: (durMs: number) => {
        if (durMs <= 0) {
          return;
        }
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot !== undefined) {
          slot.durationMs = durMs;
        }
        if (this.activeSlotId === itemId) {
          this.durationMs = durMs;
          this.subCtrl.updateDurationMs(durMs);
          this.sponsorCtrl.updateDurationMs(durMs);
        }
      },
      onBuffering: (buf: boolean) => {
        if (this.activeSlotId === itemId) {
          this.isBuffering = buf;
        }
      },
      onCompleted: () => {
        if (this.activeSlotId !== itemId || !this.pageActive) {
          return;
        }
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot !== undefined && !slot.wantPlay) {
          return;
        }
        this.reportActiveStoryHeartbeat(true);
        if (SleepTimerManager.shared().consumeAfterCurrentStop(false, false)) {
          this.pendingAutoAdvanceOnAppend = false;
          if (slot !== undefined) {
            slot.wantPlay = false;
            slot.loadState = 'paused';
            if (slot.durationMs > 0) {
              slot.currentMs = slot.durationMs;
            }
          }
          if (this.durationMs > 0) {
            this.currentMs = this.durationMs;
          }
          this.isPlaying = false;
          this.isBuffering = false;
          this.syncKeepScreenOnState(false);
          return;
        }
        const cfg: AppSettings = PrefsStore.settings();
        const commentReadingBlocked: boolean = cfg.pauseAutoNextOnComments && this.commentSheetOpen;
        const effWithoutComments: StoryEffectiveCompleteAction = storyResolveEffectiveCompleteAction(
          cfg.storyCompleteMode,
          cfg.playLoopMode,
          cfg.autoPlayNext,
          cfg.portraitFsNoAutoNextRelated
        );
        const rawAction: StoryOnCompletedDecision = storyDecideOnCompleted(
          this.currentIndex,
          this.items.length,
          cfg.storyCompleteMode,
          cfg.playLoopMode,
          cfg.autoPlayNext,
          commentReadingBlocked,
          cfg.portraitFsNoAutoNextRelated
        );
        const backgroundNoAudioListen: boolean = (this.appBackgrounded || AvPlayerController.isAppInBackground()) &&
          NetUtil.isCellular() && !this.bgListenCtrl.isSystemBgActive();
        const action: StoryOnCompletedDecision = backgroundNoAudioListen ? 'pause' : rawAction;
        if (action === 'pause') {
          this.pendingAutoAdvanceOnAppend = false;
          if (slot !== undefined) {
            slot.wantPlay = false;
            slot.loadState = 'paused';
            if (slot.durationMs > 0) {
              slot.currentMs = slot.durationMs;
            }
          }
          if (this.durationMs > 0) {
            this.currentMs = this.durationMs;
          }
          this.isPlaying = false;
          this.isBuffering = false;
          if (!backgroundNoAudioListen && commentReadingBlocked && effWithoutComments === 'next') {
            Toast.playerInfo('阅读评论中，已暂缓自动连播');
          }
          return;
        }
        if (action === 'replay') {
          this.pendingAutoAdvanceOnAppend = false;
          if (slot !== undefined) {
            this.replayStorySlotFromStart(slot);
          }
          return;
        }
        if (action === 'advance') {
          const nextIdx: number = this.currentIndex + 1;
          if (this.appBackgrounded) {
            this.swiperCtrl.changeIndex(nextIdx, false);
            this.activateSlide(nextIdx, false);
          } else {
            this.swiperCtrl.showNext();
          }
        } else {
          this.pendingAutoAdvanceOnAppend = true;
          void this.loadMoreFeed(this.storyEntrySeedAid, this.storyEntrySeedBvid, false);
          if (slot !== undefined) {
            this.replayStorySlotFromStart(slot);
          }
        }
      },
      onError: (msg: string) => {
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot === undefined || !this.pageActive) {
          return;
        }
        const errText: string = msg !== '' ? msg : '视频流加载失败';
        slot.loadState = 'error';
        slot.preparedReady = false;
        slot.errorMsg = errText;
        if (this.activeSlotId === itemId) {
          this.sponsorFadeHost.cancel(false);
          this.bgListenCtrl.clearRestoringVideo();
          this.clearStallWatchdog();
          this.isBuffering = false;
          this.isPlaying = false;
          this.playError = errText;
        }
      },
      onVideoSize: (w: number, h: number) => {
        if (w <= 0 || h <= 0) {
          return;
        }
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot !== undefined) {
          slot.videoW = w;
          slot.videoH = h;
          this.bumpSlotVisualRev();
        }
        if (this.activeSlotId === itemId) {
          this.videoW = w;
          this.videoH = h;
          this.syncActiveColorState();
        }
      },
      onHdrStateChange: (isHdr: boolean) => {
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        const allow: boolean = this.resolveSlotHdrBoost(slot, isHdr);
        if (slot !== undefined) {
          slot.isHdr = allow;
        }
        if (this.activeSlotId === itemId) {
          this.applyActiveHdr(allow);
        }
      },
      onRefreshStream: async (resumeMs: number): Promise<boolean> => {
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot === undefined || !this.pageActive || this.activeSlotId !== itemId || !slot.wantPlay) {
          return false;
        }
        const bvid: string = slot.bvid;
        const cid: number = slot.cid;
        if (bvid === '' || cid <= 0) {
          return false;
        }
        const loadSeq: number = slot.loadSeq;
        const storyQn: number = this.resolveStoryQuality();
        const freshStream: PlayStreamBundle | null = await BiliVideoApi.fetchPlayUrl(bvid, cid, storyQn);
        if (!this.pageActive || this.activeSlotId !== itemId || this.slots.get(itemId) !== slot ||
          slot.loadSeq !== loadSeq || !slot.wantPlay) {
          return false;
        }
        const latestPos: number = this.currentMs > 0 ? this.currentMs : resumeMs;
        if (freshStream !== null && (freshStream.dashVideos.length > 0 || freshStream.durlFallbackUrl !== '')) {
          const mp4Resolver = (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(bvid, cid, Math.min(storyQn, 64));
          await slot.ctrl.playBundle(
            freshStream,
            storyQn,
            freshStream.durlFallbackUrl,
            latestPos,
            true,
            false,
            false,
            false,
            mp4Resolver,
            true,
            true
          );
          return true;
        }
        const freshMp4: string = await BiliVideoApi.fetchDirectMp4Url(bvid, cid, Math.min(storyQn, 64));
        if (this.pageActive && this.activeSlotId === itemId && this.slots.get(itemId) === slot &&
          slot.loadSeq === loadSeq && slot.wantPlay && freshMp4 !== '') {
          await slot.ctrl.loadDirectUrl(freshMp4, latestPos, true, true);
          return true;
        }
        return false;
      },
      onExternalSeek: (targetMs: number) => {
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot !== undefined) {
          slot.currentMs = targetMs;
        }
        if (this.activeSlotId === itemId) {
          this.currentMs = targetMs;
          this.dmHitBridge.setTimeMs(targetMs);
          this.subCtrl.syncAtMs(targetMs);
          this.danmakuSeekRev += 1;
          if (this.storyDanmakuOn && this.currentCid > 0) {
            this.ensureStoryDanmakuForMs(targetMs, this.sessionSeq);
          }
        }
      },
      onPlayNext: () => {
        if (this.activeSlotId !== itemId || !this.pageActive) {
          return;
        }
        if (this.currentIndex + 1 < this.items.length) {
          const nextIdx: number = this.currentIndex + 1;
          this.swiperCtrl.changeIndex(nextIdx, !this.appBackgrounded);
          if (this.appBackgrounded) {
            this.activateSlide(nextIdx, false);
          }
        } else {
          this.pendingAutoAdvanceOnAppend = true;
          void this.loadMoreFeed(this.storyEntrySeedAid, this.storyEntrySeedBvid, false);
          Toast.playerInfo('正在加载更多视频');
        }
      },
      onPlayPrevious: () => {
        if (this.activeSlotId !== itemId || !this.pageActive) {
          return;
        }
        if (this.currentIndex > 0) {
          const prevIdx: number = this.currentIndex - 1;
          this.swiperCtrl.changeIndex(prevIdx, !this.appBackgrounded);
          if (this.appBackgrounded) {
            this.activateSlide(prevIdx, false);
          }
        } else {
          const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
          if (slot !== undefined) {
            slot.currentMs = 0;
            this.currentMs = 0;
            this.dmHitBridge.setTimeMs(0);
            this.subCtrl.syncAtMs(0);
            this.sponsorCtrl.resetSkippedFlags();
            this.danmakuSeekRev += 1;
            slot.ctrl.seekTo(0);
            slot.ctrl.syncExternalSeekPosition(0);
          }
        }
      }
    };
  }

  private createSlotController(itemId: string): AvPlayerController {
    const ctrl: AvPlayerController = new AvPlayerController(this.buildSlotCallbacks(itemId));
    ctrl.setCompactBufferMode(true);
    ctrl.setAvSessionEnabled(false);
    ctrl.setBackgroundPlayPolicy(AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL);
    ctrl.setManualBgListenResumeListener((): boolean => this.bgListenCtrl.resumeManualBgListenFromSession(itemId));
    return ctrl;
  }

  private isSlideVrActive(itemId: string, _rev: number): boolean {
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot !== undefined) {
      return slot.vrActive;
    }
    const item: VideoCardItem | null = this.findItemById(itemId);
    return item !== null && item.is360 === true;
  }

  private effectiveSlotSurfaceId(slot: StoryPlayerSlot): string { return storyEffectiveSlotSurfaceId(slot); }

  private syncActiveVrUiFromSlot(slot: StoryPlayerSlot | null): void {
    if (slot === null) {
      this.activeSlideIsVr = false;
      this.activeSlideVrOn = false;
      this.vrDragLocked = false;
      this.gestureHud.hideVrFovHudNow();
      return;
    }
    this.activeSlideIsVr = slot.is360;
    this.activeSlideVrOn = slot.vrActive;
    if (!slot.vrActive) {
      this.vrDragLocked = false;
      this.gestureHud.hideVrFovHudNow();
    } else if (slot.vrCtrl !== null) {
      this.vrProjectionMode = slot.vrCtrl.getProjectionMode();
      this.vrFovDeg = Math.round(slot.vrCtrl.getFovDeg());
    }
  }

  private markSlotAsVr(slot: StoryPlayerSlot): void {
    slot.is360 = true;
    slot.is360Checked = true;
    const isActive: boolean = this.activeSlotId === slot.itemId;
    if (isActive) {
      this.activeSlideIsVr = true;
    }
    if (!slot.vrActive && !slot.vrUserDisabled && isActive) {
      this.enableVrForSlot(slot, true);
    }
  }

  private enableVrForSlot(slot: StoryPlayerSlot, autoTriggered: boolean): void {
    if (!slot.vrActive && slot.surfaceId !== '') {
      slot.ctrl.markSurfaceDetached(slot.surfaceId);
    }
    if (slot.colorSurfaceKind !== 'direct') {
      this.detachSlotColor(slot);
      slot.colorSurfaceKind = 'direct';
    }
    slot.vrActive = true;
    slot.vrUserDisabled = false;
    this.bumpSlotVisualRev();
    this.syncActiveColorState();
    if (this.activeSlotId === slot.itemId) {
      this.activeSlideVrOn = true;
      this.vrProjectionMode = VR_PROJ_SPHERE;
      this.vrFovDeg = VR_FOV_DEFAULT;
      if (autoTriggered) {
        if (!this.vrAutoToastIds.has(slot.itemId)) {
          this.vrAutoToastIds.add(slot.itemId);
          Toast.playerInfo('已开启 360° 全景视角，横滑或转动手机环顾');
        }
      } else {
        Haptics.tick();
        Toast.playerOk('已开启 360° 全景视角');
      }
    }
  }

  private disableVrForSlot(slot: StoryPlayerSlot, userManual: boolean): void {
    if (userManual) {
      slot.vrUserDisabled = true;
    }
    slot.vrActive = false;
    const oldVrSid: string = slot.vrVideoSurfaceId;
    slot.vrVideoSurfaceId = '';
    if (slot.vrCtrl !== null) {
      slot.vrCtrl.detach();
      slot.vrCtrl = null;
    }
    if (oldVrSid !== '') {
      slot.ctrl.markSurfaceDetached(oldVrSid);
    }
    this.bumpSlotVisualRev();
    this.syncActiveColorState();
    if (this.activeSlotId === slot.itemId) {
      this.activeSlideVrOn = false;
      this.vrDragLocked = false;
      this.gestureHud.hideVrFovHudNow();
      if (userManual) {
        Haptics.tick();
        Toast.playerInfo('已切换为普通平面画面');
      }
    }
  }

  private toggleCurrentVrMode(): void {
    const slot: StoryPlayerSlot | null = this.activeSlot();
    if (slot === null) {
      return;
    }
    if (slot.vrActive) {
      this.disableVrForSlot(slot, true);
    } else {
      this.enableVrForSlot(slot, false);
    }
  }

  private toggleCurrentVrGyro(): void {
    const next: boolean = !this.vrGyroOn;
    this.vrGyroOn = next;
    Haptics.tick();
    const slot: StoryPlayerSlot | null = this.activeSlot();
    const ok: boolean = (slot !== null && slot.vrCtrl !== null) ? slot.vrCtrl.setGyroEnabled(next) : next;
    if (!next) {
      Toast.playerInfo('已关闭陀螺仪');
    } else if (!ok) {
      Toast.playerInfo('当前设备不支持陀螺仪，可拖曳旋转视角');
    } else {
      Toast.playerInfo('已开启陀螺仪体感视角');
    }
  }

  private recenterCurrentVr(): void {
    const slot: StoryPlayerSlot | null = this.activeSlot();
    if (slot === null || slot.vrCtrl === null) {
      return;
    }
    Haptics.tick();
    slot.vrCtrl.recenterAnimated();
    this.vrFovDeg = VR_FOV_DEFAULT;
    Toast.playerInfo('已回正全景视角');
  }

  private setCurrentVrProjection(mode: number): void {
    const slot: StoryPlayerSlot | null = this.activeSlot();
    this.vrProjectionMode = mode;
    if (slot !== null && slot.vrCtrl !== null) {
      slot.vrCtrl.setProjectionMode(mode);
    }
    Haptics.tick();
    Toast.playerInfo('全景视图：' + vrProjectionLabel(mode));
  }

  private toggleVrDragLock(): void {
    if (!this.activeSlideVrOn) {
      return;
    }
    this.vrDragLocked = !this.vrDragLocked;
    Haptics.tick();
    Toast.playerInfo(this.vrDragLocked ? '已锁定上下切屏，可单指 360° 全向自由拖曳' : '已恢复上下滑切换视频');
  }

  private handleSlideSurfaceLoaded(idx: number, itemId: string, surfaceId: string): void {
    if (!this.pageActive || surfaceId === '') {
      return;
    }
    const item: VideoCardItem | null = (idx >= 0 && idx < this.items.length && this.items[idx].id === itemId)
      ? this.items[idx]
      : this.findItemById(itemId);
    const resolvedIdx: number = item !== null ? this.findIndexById(itemId, idx) : idx;
    let slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot !== undefined) {
      slot.idx = resolvedIdx;
      slot.surfaceId = surfaceId;
      if (slot.vrActive || slot.colorSurfaceKind !== 'direct') {
        return;
      }
      if (this.activeSlotId === itemId && this.bgListenCtrl.isRestoringVideo()) {
        slot.ctrl.updateSurface(surfaceId, true);
        return;
      }
      const surfAct: StorySurfaceLoadedAction = resolveStorySurfaceLoadedAction(
        this.activeSlotId === itemId,
        slot.wantPlay,
        slot.loadState,
        slot.ctrl.getState()
      );
      if (surfAct === 'rebind_playing') {
        slot.ctrl.updateSurface(surfaceId);
        void slot.ctrl.handleForegroundReturn(surfaceId);
        return;
      }
      if (surfAct === 'rebind_paused') {
        slot.ctrl.updateSurface(surfaceId);
        return;
      }
      void slot.ctrl.init(surfaceId);
    } else {
      const initW: number = (item !== null && item.width !== undefined && item.width > 0) ? item.width : 9;
      const initH: number = (item !== null && item.height !== undefined && item.height > 0) ? item.height : 16;
      const itemIs360: boolean = item !== null && item.is360 === true;
      const ctrl: AvPlayerController = this.createSlotController(itemId);
      slot = {
        itemId: itemId,
        idx: resolvedIdx,
        surfaceId: surfaceId,
        ctrl: ctrl,
        loadSeq: 0,
        loadState: 'idle',
        wantPlay: false,
        firstFrameReady: false,
        preparedReady: false,
        isHdr: false,
        bvid: item !== null ? this.resolveItemBvid(item) : '',
        cid: item !== null ? item.cid : 0,
        videoW: initW,
        videoH: initH,
        durationMs: item !== null ? item.duration * 1000 : 0,
        currentMs: 0,
        currentQuality: 0,
        acceptQualities: [],
        errorMsg: '',
        is360: itemIs360,
        is360Checked: itemIs360,
        vrActive: false,
        vrUserDisabled: false,
        vrVideoSurfaceId: '',
        vrCtrl: null,
        colorSurfaceKind: 'direct',
        colorVideoSurfaceId: '',
        colorCtrl: null,
        colorVpeFailed: false
      };
      this.slots.set(itemId, slot);
      void ctrl.init(surfaceId);
    }

    if (resolvedIdx === this.currentIndex) {
      this.activateSlide(resolvedIdx, false);
    } else if (resolvedIdx === this.currentIndex + 1 && this.preloadWindowOpen) {
      this.preloadNextSlide(this.currentIndex);
    }
  }

  private handleSlideVrSurfaceLoaded(idx: number, itemId: string, videoSurfaceId: string, vrCtrl: VrController): void {
    if (!this.pageActive || videoSurfaceId === '') {
      return;
    }
    const item: VideoCardItem | null = (idx >= 0 && idx < this.items.length && this.items[idx].id === itemId)
      ? this.items[idx]
      : this.findItemById(itemId);
    const resolvedIdx: number = item !== null ? this.findIndexById(itemId, idx) : idx;
    let slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot === undefined) {
      const initW: number = (item !== null && item.width !== undefined && item.width > 0) ? item.width : 9;
      const initH: number = (item !== null && item.height !== undefined && item.height > 0) ? item.height : 16;
      const ctrl: AvPlayerController = this.createSlotController(itemId);
      slot = {
        itemId: itemId,
        idx: resolvedIdx,
        surfaceId: '',
        ctrl: ctrl,
        loadSeq: 0,
        loadState: 'idle',
        wantPlay: false,
        firstFrameReady: false,
        preparedReady: false,
        isHdr: false,
        bvid: item !== null ? this.resolveItemBvid(item) : '',
        cid: item !== null ? item.cid : 0,
        videoW: initW,
        videoH: initH,
        durationMs: item !== null ? item.duration * 1000 : 0,
        currentMs: 0,
        currentQuality: 0,
        acceptQualities: [],
        errorMsg: '',
        is360: true,
        is360Checked: true,
        vrActive: true,
        vrUserDisabled: false,
        vrVideoSurfaceId: videoSurfaceId,
        vrCtrl: vrCtrl,
        colorSurfaceKind: 'direct',
        colorVideoSurfaceId: '',
        colorCtrl: null,
        colorVpeFailed: false
      };
      this.slots.set(itemId, slot);
    } else {
      slot.idx = resolvedIdx;
      slot.vrActive = true;
      slot.vrVideoSurfaceId = videoSurfaceId;
      slot.vrCtrl = vrCtrl;
    }

    const isActive: boolean = this.activeSlotId === itemId || resolvedIdx === this.currentIndex;
    vrCtrl.setProjectionMode(this.vrProjectionMode);
    vrCtrl.setGyroEnabled(this.vrGyroOn);
    vrCtrl.setPaused(!isActive || this.appBackgrounded);

    if (isActive && slot.wantPlay) {
      const curSt: string = slot.ctrl.getState();
      if (curSt === 'playing' || curSt === 'paused' || curSt === 'prepared') {
        slot.ctrl.updateSurface(videoSurfaceId);
        void slot.ctrl.handleForegroundReturn(videoSurfaceId);
        this.syncActiveVrUiFromSlot(slot);
        return;
      }
    }
    void slot.ctrl.init(videoSurfaceId);
    if (resolvedIdx === this.currentIndex) {
      this.activateSlide(resolvedIdx, false);
    } else if (resolvedIdx === this.currentIndex + 1 && this.preloadWindowOpen) {
      this.preloadNextSlide(this.currentIndex);
    }
  }

  private handleNormalSurfaceDetached(itemId: string, oldSid: string): void {
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot === undefined) {
      return;
    }
    const sid: string = oldSid !== '' ? oldSid : slot.surfaceId;
    if (sid !== '' && slot.surfaceId === sid) {
      slot.surfaceId = '';
    }
    if (sid !== '' && !slot.vrActive && slot.colorSurfaceKind === 'direct') {
      slot.ctrl.markSurfaceDetached(sid);
    }
  }

  private handleSlideColorSurfaceLoaded(
    idx: number, itemId: string, videoSurfaceId: string, kind: 'vpe', colorCtrl: VideoColorController
  ): void {
    if (!this.pageActive || videoSurfaceId === '') {
      return;
    }
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot === undefined || slot.vrActive || slot.colorSurfaceKind !== kind) {
      return;
    }
    slot.idx = this.findIndexById(itemId, idx);
    slot.colorVideoSurfaceId = videoSurfaceId;
    slot.colorCtrl = colorCtrl;
    colorCtrl.setOnRuntimeError((errKind: 'vpe') => { this.handleSlideColorInitFailed(itemId, errKind); });
    const isActive: boolean = this.activeSlotId === itemId || slot.idx === this.currentIndex;
    colorCtrl.setPaused(!isActive || this.appBackgrounded);
    const colorSurfAct: StorySurfaceLoadedAction = resolveStorySurfaceLoadedAction(
      isActive,
      slot.wantPlay,
      slot.loadState,
      slot.ctrl.getState()
    );
    if (colorSurfAct === 'rebind_playing') {
      slot.ctrl.updateSurface(videoSurfaceId);
      void slot.ctrl.handleForegroundReturn(videoSurfaceId);
      return;
    }
    if (colorSurfAct === 'rebind_paused') {
      slot.ctrl.updateSurface(videoSurfaceId);
      return;
    }
    void slot.ctrl.init(videoSurfaceId);
    if (slot.idx === this.currentIndex) {
      this.activateSlide(slot.idx, false);
    }
  }

  private handleColorSurfaceDetached(itemId: string, oldVideoSid: string): void {
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot === undefined) {
      return;
    }
    if (oldVideoSid !== '' && slot.colorVideoSurfaceId === oldVideoSid) {
      slot.colorVideoSurfaceId = '';
    }
    if (oldVideoSid !== '') {
      slot.ctrl.markSurfaceDetached(oldVideoSid);
    }
  }

  private handleSlideColorInitFailed(itemId: string, kind: 'vpe'): void {
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot === undefined) {
      return;
    }
    if (kind === 'vpe' && !slot.colorVpeFailed) {
      slot.colorVpeFailed = true;
      if (slot === this.activeSlot()) {
        refreshSystemAiHdrIfStale();
      }
    }
    DiagLog.record('COLOR', 'story fallback kind=' + kind + ' id=' + itemId);
    this.syncActiveColorState();
  }

  private handleVrSurfaceDetached(itemId: string, oldVideoSid: string): void {
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot === undefined) {
      return;
    }
    if (oldVideoSid !== '' && slot.vrVideoSurfaceId === oldVideoSid) {
      slot.vrVideoSurfaceId = '';
    }
    if (oldVideoSid !== '') {
      slot.ctrl.markSurfaceDetached(oldVideoSid);
    }
  }

  private handleSlideVrInitFailed(itemId: string): void {
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot === undefined) {
      return;
    }
    Toast.info('当前设备暂不支持全景渲染，已回退普通画面');
    this.disableVrForSlot(slot, false);
  }

  private handleSlideDisappeared(itemId: string): void {
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot === undefined) {
      return;
    }
    // 开启后台播放、后台听视频模式或切回前台自动续播且当前活跃滑块退后台时，仅解绑旧 Surface 引用而保留播放器实例，切回前台无缝续播不重头开始
    const bgCfg: AppSettings = PrefsStore.settings();
    if ((this.appBackgrounded || AvPlayerController.isAppInBackground()) &&
      (bgCfg.bgPlay || bgCfg.autoResumeOnForeground || bgCfg.autoBgListenOnLeave) && this.activeSlotId === itemId && !this.pageDisposed) {
      const oldSid: string = this.effectiveSlotSurfaceId(slot);
      slot.surfaceId = '';
      slot.vrVideoSurfaceId = '';
      if (slot.vrCtrl !== null) {
        slot.vrCtrl.detach();
        slot.vrCtrl = null;
      }
      this.detachSlotColor(slot);
      slot.ctrl.markSurfaceDetached(oldSid);
      return;
    }
    this.slots.delete(itemId);
    if (this.activeSlotId === itemId) {
      this.activeSlotId = '';
      this.syncActiveVrUiFromSlot(null);
    }
    slot.wantPlay = false;
    slot.loadSeq += 1;
    if (slot.vrCtrl !== null) {
      slot.vrCtrl.detach();
      slot.vrCtrl = null;
    }
    this.detachSlotColor(slot);
    slot.ctrl.setAvSessionEnabled(false);
    slot.ctrl.silenceAndPauseNow(true);
    void slot.ctrl.release();
  }

  private findItemById(itemId: string): VideoCardItem | null {
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].id === itemId) {
        return this.items[i];
      }
    }
    return null;
  }

  private findIndexById(itemId: string, hintIdx: number): number {
    if (hintIdx >= 0 && hintIdx < this.items.length && this.items[hintIdx].id === itemId) {
      return hintIdx;
    }
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].id === itemId) {
        return i;
      }
    }
    return hintIdx;
  }

  private resolveSlideAspectMode(
    item: VideoCardItem,
    _rev: number,
    stageWOverride?: number,
    stageHOverride?: number
  ): string {
    if (this.storyManualFillOverride) {
      return this.storyFillMode ? 'fill' : 'fit';
    }
    const slot: StoryPlayerSlot | undefined = this.slots.get(item.id);
    const isCardEntrySeed: boolean = this.heroCardSource !== null &&
      this.heroEntrySeedIdx >= 0 &&
      this.heroEntrySeedIdx < this.items.length &&
      this.items[this.heroEntrySeedIdx].id === item.id;
    let vw: number = isCardEntrySeed ? 16 : 9;
    let vh: number = isCardEntrySeed ? 9 : 16;
    if (slot !== undefined && slot.videoW > 0 && slot.videoH > 0) {
      vw = slot.videoW;
      vh = slot.videoH;
    } else if (item.width !== undefined && item.width > 0 && item.height !== undefined && item.height > 0) {
      vw = item.width;
      vh = item.height;
    }
    const cfg: AppSettings = this.playbackRev >= 0 ? PrefsStore.settings() : PrefsStore.settings();
    const isPort: boolean = vh > vw * 1.05;
    const raw: string = isPort ? cfg.portraitAspectRatio : cfg.landscapeAspectRatio;
    const rawValid: string = (raw === 'fit' || raw === 'fill' || raw === 'stretch' || raw === '16:9' || raw === '4:3' || raw === '1:1')
      ? raw
      : 'fit';
    const sw: number = stageWOverride !== undefined && Number.isFinite(stageWOverride) && stageWOverride > 1
      ? stageWOverride
      : this.stageW;
    const sh: number = stageHOverride !== undefined && Number.isFinite(stageHOverride) && stageHOverride > 1
      ? stageHOverride
      : this.stageH;
    const valid: string = resolveFullscreenFillEffectiveAspectMode({
      aspectMode: rawValid,
      stageW: sw,
      stageH: sh,
      videoW: vw,
      videoH: vh,
      isFullscreen: true,
      fullStage: true,
      landscapeFsFillKeepFit: cfg.playerLandscapeFsFillKeepFit,
      manualFullscreenFill: false
    });
    return resolveEffectiveVideoAspectMode(valid, sw, sh, vw, vh, true);
  }

  private slideCoverFit(item: VideoCardItem, rev: number): ImageFit {
    const mode: string = this.resolveSlideAspectMode(item, rev);
    const slot: StoryPlayerSlot | undefined = this.slots.get(item.id);
    const isCardSeed: boolean = this.startedWithInitialItems &&
      this.heroEntrySeedIdx >= 0 &&
      this.heroEntrySeedIdx < this.items.length &&
      this.items[this.heroEntrySeedIdx].id === item.id;
    let vw: number = isCardSeed ? 16 : 9;
    let vh: number = isCardSeed ? 9 : 16;
    if (slot !== undefined && slot.videoW > 0 && slot.videoH > 0) {
      vw = slot.videoW;
      vh = slot.videoH;
    } else if (item.width !== undefined && item.width > 0 && item.height !== undefined && item.height > 0) {
      vw = item.width;
      vh = item.height;
    }
    const isPort: boolean = vh > vw * 1.05;
    return storyResolveSlideCoverFit(mode, this.stageW, this.stageH, isPort, isCardSeed);
  }

  private slideRenderBox(item: VideoCardItem, _rev: number): VideoRenderBox {
    const slot: StoryPlayerSlot | undefined = this.slots.get(item.id);
    const isCardEntrySeed: boolean = this.heroCardSource !== null &&
      this.heroEntrySeedIdx >= 0 &&
      this.heroEntrySeedIdx < this.items.length &&
      this.items[this.heroEntrySeedIdx].id === item.id;
    let vw: number = isCardEntrySeed ? 16 : 9;
    let vh: number = isCardEntrySeed ? 9 : 16;
    if (slot !== undefined && slot.videoW > 0 && slot.videoH > 0) {
      vw = slot.videoW;
      vh = slot.videoH;
    } else if (item.width !== undefined && item.width > 0 && item.height !== undefined && item.height > 0) {
      vw = item.width;
      vh = item.height;
    }
    const mode: string = this.resolveSlideAspectMode(item, _rev);
    return computeVideoRenderBox(this.stageW, this.stageH, vw, vh, mode);
  }

  /**
   * 竖屏 Story 画面纵向视觉上移量（对齐官方 Story 光学居中布局）：
   * - 将非满高视频（16:9 / 4:3 / 1:1 及高长宽比手机上的 9:16）移至顶部返回栏与底部信息/进度/弹幕栏之间的视觉安全区中点，
   *   收缩顶部多余黑边并避免底部文案、进度条与右侧互动按钮挤压遮挡画面；
   * - 严格限制上移后画面顶部不侵入状态栏安全区（topInset），并受舞台高度 11% 上限约束，兼顾平板、折叠屏与分屏小窗；
   * - 双指捏合切入全屏铺满模式（storyFillMode）或视频本身已占满舞台高度时自动归零，零裁切零拉伸。
   */
  private isPureProgressBarVisibleNow(): boolean {
    return storyShouldShowPureProgressBar({
      isCurrentSlide: true,
      pureImmersiveMode: this.pureImmersiveMode,
      screenLocked: this.screenLocked,
      hidePlayerProgressBar: this.hidePlayerProgressBar,
      hiddenBottomProgress: this.hiddenBottomProgress,
      heroPopFrozen: this.heroPopFrozen,
      durationMs: this.durationMs
    });
  }

  private currentPureProgressReserveVp(): number {
    return storyComputePureProgressReserveVp(this.isPureProgressBarVisibleNow(), {
      stageW: this.stageW,
      stageH: this.stageH,
      bottomInset: this.bottomInset,
      screenCornerBL: this.screenCornerBL,
      screenCornerBR: this.screenCornerBR,
      isMultiWindow: SafeArea.isCurrentMultiWindow(),
      portraitFsProgressPos: this.portraitFsProgressPos,
      compactViewport: this.isCompactStoryViewport(),
      ultraShortViewport: this.isUltraShortStoryViewport()
    });
  }

  private handleStoryProgressSliderChange(val: number, mode: SliderChangeMode): void {
    if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
      if (mode === SliderChangeMode.Begin) {
        this.gestureHud.seekCancelArmed = false;
        this.gestureHud.clearSeekCancelFadeOut();
        this.storySliderDragStartMs = this.currentMs;
        this.seekAppliedDeltaMs = 0;
      }
      if (mode === SliderChangeMode.Begin || !this.isSeeking) {
        this.seekHaptics.begin(val, this.durationMs, this.durationMs);
      } else if (!this.gestureHud.seekCancelArmed) {
        const seekCfg: AppSettings = PrefsStore.settings();
        if (this.seekHaptics.update(val, Date.now(), seekCfg.haptics, seekCfg.seekHaptics)) {
          Haptics.tick();
        }
      }
      this.isSeeking = true;
      if (!this.gestureHud.seekCancelArmed) {
        this.seekPreviewMs = val;
        this.seekAppliedDeltaMs = val - this.storySliderDragStartMs;
        this.syncStorySeekPreviewFrame(val);
      }
    } else {
      const wasSeeking: boolean = this.isSeeking;
      const wasCancelled: boolean = this.gestureHud.seekCancelArmed;
      this.isSeeking = false;
      this.seekHaptics.reset();
      if (wasCancelled) {
        this.seekPreviewMs = this.storySliderDragStartMs;
        this.seekAppliedDeltaMs = 0;
        this.gestureHud.triggerSeekCancelFadeOut();
        return;
      }
      this.gestureHud.seekCancelArmed = false;
      if (mode === SliderChangeMode.End && !shouldAcceptSimpleSliderEnd(wasSeeking)) {
        return;
      }
      this.seekActiveStoryWithSponsorCheck(val, true);
    }
  }

  private handleStoryProgressSliderTouch(ev: TouchEvent): void {
    const t: TouchObject | undefined = ev.touches.length > 0 ? ev.touches[0] : undefined;
    const ty: number = t !== undefined ? (Number.isFinite(t.windowY) ? t.windowY : t.y) : this.storySliderTouchStartY;
    if (ev.type === TouchType.Down) {
      this.storySliderTouchStartY = ty;
      this.storySliderDragStartMs = this.currentMs;
      this.gestureHud.seekCancelArmed = false;
      this.gestureHud.clearSeekCancelFadeOut();
    } else if (ev.type === TouchType.Move && this.isSeeking) {
      const cancelNow: boolean = evalSeekCancelArmed(
        ty - this.storySliderTouchStartY,
        this.gestureHud.seekCancelArmed,
        PrefsStore.settings().slideSeekCancelUp
      );
      if (cancelNow !== this.gestureHud.seekCancelArmed) {
        this.gestureHud.seekCancelArmed = cancelNow;
        Haptics.tick();
        if (!cancelNow) {
          this.seekHaptics.reanchor(this.seekPreviewMs, Date.now());
        }
      }
    } else if (ev.type === TouchType.Cancel && this.isSeeking) {
      const wasCancelled: boolean = this.gestureHud.seekCancelArmed;
      this.isSeeking = false;
      this.seekHaptics.reset();
      if (wasCancelled) {
        this.seekPreviewMs = this.storySliderDragStartMs;
        this.gestureHud.triggerSeekCancelFadeOut();
      } else {
        this.gestureHud.seekCancelArmed = false;
      }
    }
  }

  private setPureImmersiveMode(on: boolean, fromGesture: boolean = false): void {
    this.clearSingleTapTimer();
    if (this.pureImmersiveMode === on) {
      return;
    }
    if (fromGesture) {
      Haptics.confirm();
    } else {
      Haptics.tick();
    }
    this.pureImmersiveMode = on;
    const active: StoryPlayerSlot | null = this.activeSlot();
    if (active !== null && !this.isSeeking && !this.isPanSeeking && active.currentMs >= 0 && active.currentMs !== this.currentMs) {
      this.lastUiTimeSyncTs = Date.now();
      this.currentMs = active.currentMs;
    }
    if (on) {
      this.closeStoryCommentSheet();
      this.coinSheetOpen = false;
      this.favSheetOpen = false;
      this.flushStoryFavSelectionOnDismiss();
      this.dmComposeOpen = false;
      this.dmSettingsSheetOpen = false;
      this.qualitySheetOpen = false;
      this.moreSheetOpen = false;
      this.subtitleSheetOpen = false;
      SafeArea.enterImmersiveBars(this.immersiveBarToken);
    } else {
      SafeArea.leaveImmersiveBars(this.immersiveBarToken);
    }
    const toastMsg: string = storyResolvePureModeToggleToast(on, this.storyTapMode, this.storyTwoFingerImmersive);
    if (toastMsg !== '') {
      Toast.playerInfo(toastMsg);
    }
  }

  private slideShiftUp(item: VideoCardItem, rev: number): number {
    const mode: string = this.resolveSlideAspectMode(item, rev);
    const box: VideoRenderBox = this.slideRenderBox(item, rev);
    return storyComputeSlideShiftUp(
      this.stageH,
      box.h,
      this.topInset,
      this.bottomInset,
      mode,
      this.pureImmersiveMode,
      this.isSlideVrActive(item.id, rev)
    );
  }

  private slideCenterY(item: VideoCardItem, rev: number): Length {
    const shiftUp: number = this.slideShiftUp(item, rev);
    if (shiftUp <= 0 || !Number.isFinite(this.stageH) || this.stageH <= 100) {
      return '50%';
    }
    return this.stageH * 0.5 - shiftUp;
  }

  private currentSlideShiftUp(): number {
    const cur: VideoCardItem | null = this.currentItem();
    if (cur === null) {
      return 0;
    }
    return this.slideShiftUp(cur, this.slotVisualRev);
  }

  /** 计算单条视频画面底边距离舞台底部的黑边高度（用于确保竖屏互动组件完全落在视频画面内，杜绝详情键一半视频一半黑边） */
  private slideVideoBottomGap(item: VideoCardItem, rev: number): number {
    const mode: string = this.resolveSlideAspectMode(item, rev);
    if (mode === 'fill' || mode === 'stretch' || this.isSlideVrActive(item.id, rev) || !Number.isFinite(this.stageH) || this.stageH <= 100) {
      return 0;
    }
    const box: VideoRenderBox = this.slideRenderBox(item, rev);
    const slack: number = Math.max(0, this.stageH - box.h);
    if (slack <= 2) {
      return 0;
    }
    const shiftUp: number = this.slideShiftUp(item, rev);
    return Math.max(0, slack * 0.5 + shiftUp);
  }

  private storyLayout(): PlayerControlLayoutConfig {
    return this.playbackRev >= 0 ? PrefsStore.settings().playerLayout : PrefsStore.settings().playerLayout;
  }

  private onRailLayoutChange(): void {
    this.actionRailTouchActive = false;
    this.actionRail = new StoryRailState(this.railLayoutRaw);
  }

  private toggleStoryRail(): void {
    const expanded: boolean = !this.actionRail.expanded;
    const next: StoryRailState = new StoryRailState(this.railLayoutRaw, expanded);
    Haptics.tick();
    this.getUIContext().animateTo(expanded ? Motion.sheetOpenAnim() : Motion.sheetCloseAnim(), () => {
      this.actionRail = next;
    });
  }

  private railPlan(item: VideoCardItem | null = this.currentItem()): StoryRailPlan {
    return item !== null && !item.isLive && this.resolveItemBvid(item) !== ''
      ? this.actionRail.normal : this.actionRail.withoutCoin;
  }

  private railLabelSlots(plan: StoryRailPlan): number {
    return this.isUltraShortStoryViewport() ? plan.countLabels : plan.labels;
  }

  private railOnLeft(): boolean {
    return storyRailOnLeft(this.actionRail.layout, SmartGrip.isLeft(this.smartGripOn, this.smartGripSide));
  }

  private railReserveWidth(): number {
    return this.railPlan().slots === 0 ? 0 : this.storyOrbSize() + 18;
  }

  private railCaption(id: string): string {
    return storyRailCaption(this.actionRail.layout, id);
  }

  private storyCtrlMetrics(): StoryControlMetrics {
    const layout: PlayerControlLayoutConfig = this.storyLayout();
    const plan: StoryRailPlan = this.railPlan();
    return resolveStoryControlMetrics({
      railSlots: plan.slots,
      railLabels: this.railLabelSlots(plan),
      ultraShortViewport: this.isUltraShortStoryViewport(),
      compactViewport: this.isCompactStoryViewport(),
      stageW: this.stageW,
      railAreaHeight: this.storyViewportHeight() - this.topInset - 56 - this.storyRailBottomPadding(),
      controlScalePct: resolveEffectiveControlScalePct(layout, true),
      controlChromeStyle: layout.controlChromeStyle
    });
  }

  private isStoryMinimalChrome(): boolean {
    return this.storyLayout().controlChromeStyle === 'minimal';
  }

  private sCtrlBg(inScope: boolean, legacyBg: string = '#59000000'): ResourceColor {
    return this.isStoryMinimalChrome()
      ? Color.Transparent
      : Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, legacyBg);
  }

  private sCtrlEffect(inScope: boolean): BackgroundEffectOptions | undefined {
    return this.isStoryMinimalChrome()
      ? undefined
      : Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality);
  }

  private sCtrlBorder(inScope: boolean, legacyBorder?: BorderOptions): BorderOptions {
    return this.isStoryMinimalChrome()
      ? { width: 0, color: Color.Transparent }
      : Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, legacyBorder);
  }

  private sCtrlShadow(inScope: boolean): ShadowOptions | undefined {
    return this.isStoryMinimalChrome()
      ? undefined
      : Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality);
  }

  private sCtrlMaterial(inScope: boolean): uiMaterial.Material {
    return this.isStoryMinimalChrome()
      ? Mat.empty()
      : Mat.videoCtrl(this.isStoryControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality);
  }

  private sCtrlFg(inScope: boolean, fallback: string = '#FFFFFF'): ResourceColor {
    return this.isStoryMinimalChrome()
      ? fallback
      : Mat.videoCtrlFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, fallback);
  }

  private sCtrlSubFg(inScope: boolean, fallback: string = '#CCFFFFFF'): ResourceColor {
    return this.isStoryMinimalChrome()
      ? fallback
      : Mat.videoCtrlSubFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, fallback);
  }

  private sCtrlIcon(inScope: boolean, fallback: string = '#FFFFFF'): ResourceColor {
    return this.isStoryMinimalChrome()
      ? fallback
      : Mat.videoCtrlIcon(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, fallback);
  }

  private sMinTxtSh(): ShadowOptions {
    return this.isStoryMinimalChrome() ? Mat.videoMinimalTextShadow() : Mat.videoNoShadow();
  }

  private sMinSymSh(): ShadowOptions {
    return this.isStoryMinimalChrome() ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow();
  }

  private sRailBg(inScope: boolean): ResourceColor {
    return this.isStoryMinimalChrome()
      ? Color.Transparent
      : Mat.storyOrbBg(this.isStoryRailGlassActive(), inScope, this.materialQuality);
  }

  private sRailEffect(inScope: boolean): BackgroundEffectOptions | undefined {
    return this.isStoryMinimalChrome()
      ? undefined
      : Mat.storyOrbEffect(this.isStoryRailGlassActive(), inScope, this.materialQuality, this.glassStrength, this.playerGlassTier);
  }

  private sRailBorder(inScope: boolean): BorderOptions {
    return this.isStoryMinimalChrome()
      ? { width: 0, color: Color.Transparent }
      : Mat.storyOrbBorder(this.isStoryRailGlassActive(), inScope, this.materialQuality, this.glassStrength);
  }

  private sRailShadow(inScope: boolean): ShadowOptions | undefined {
    return this.isStoryMinimalChrome()
      ? undefined
      : Mat.storyOrbShadow(this.isStoryRailGlassActive(), inScope, this.materialQuality);
  }

  private sRailMaterial(inScope: boolean): uiMaterial.Material {
    return this.isStoryMinimalChrome()
      ? Mat.empty()
      : Mat.storyOrb(this.isStoryRailGlassActive(), inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier);
  }

  private sRailIcon(inScope: boolean): ResourceColor {
    return this.isStoryMinimalChrome()
      ? '#FFFFFF'
      : Mat.storyOrbIcon(this.isStoryRailGlassActive(), inScope, this.materialQuality, this.glassStrength, this.playerGlassTier);
  }

  private storyOrbSize(): number {
    return this.storyCtrlMetrics().orbSize;
  }

  private storyRailItemSpace(): number {
    return this.storyCtrlMetrics().railItemSpace;
  }

  private storyRailEstimatedHeight(): number {
    const m: StoryControlMetrics = this.storyCtrlMetrics();
    const plan: StoryRailPlan = this.railPlan();
    return storyScaledRailEstimatedHeight(
      storyRailEstimatedHeightVp(this.isUltraShortStoryViewport(), this.isCompactStoryViewport()),
      this.isUltraShortStoryViewport(),
      m.orbSize,
      m.orbLabelFont,
      m.railItemSpace,
      m.showRailLabels,
      plan.slots,
      this.railLabelSlots(plan)
    );
  }

  private storyRailHostWidth(): number {
    return storyRailHostWidthVp(this.storyOrbSize());
  }

  private storyRailHostPadV(): number {
    return this.isUltraShortStoryViewport() ? 4 : 12;
  }

  private storyRailHostHeight(): number {
    return this.storyRailEstimatedHeight() + this.storyRailHostPadV() * 2;
  }

  private isCommentGlassActive(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassCommentOn);
  }

  private isStoryRailGlassEnabled(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassStoryRailOn);
  }

  private isStoryRailGlassActive(): boolean {
    return this.isStoryRailGlassEnabled() &&
      !shouldBypassVideoStageBlurForHdr(this.isHdrActive, this.colorPlan.effectiveMode);
  }

  /**
   * 互动栏宿主作用域仅按全局光感设置与设备能力稳定裁定：
   * 严禁按当前索引或单条 HDR / VPE 回退态动态切换 Tabs <-> Stack，否则切条时子树重建会重播入场动效。
   */
  private useNativeStoryRailGlass(): boolean {
    return storyRailNativeGlassScope(
      this.isStoryMinimalChrome(),
      Mat.useNativeGlass(this.isStoryRailGlassEnabled(), true, this.materialQuality)
    );
  }

  /** 是否启用 Story 顶部/画面控制按钮沉浸光感（默认关闭即原始黑色模糊，受「播放画面控制按钮样式」统一控制；HDR/全彩活跃期绕开视频上方模糊以保持 HWC 硬件直通） */
  private isStoryControlsImmersiveActive(): boolean {
    if (shouldBypassVideoStageBlurForHdr(this.isHdrActive, this.colorPlan.effectiveMode)) {
      return false;
    }
    return this.glassStrength >= 0 && this.playerGlassTier.length > 0 && this.playerControlsImmersive && this.hdsOn && this.materialQuality !== 'smooth';
  }

  private useNativeStoryCtrlGlass(): boolean {
    return !this.isStoryMinimalChrome() && this.isStoryControlsImmersiveActive() && Mat.useNativeGlass(this.hdsOn, true, this.materialQuality);
  }

  private storyOnlinePlacement(): StoryOnlineWatchingPlacement {
    const revTouch: number = this.playbackRev;
    if (revTouch < 0) {
      return 'none';
    }
    return storyResolveOnlineWatchingPlacement({
      showOnlineWatching: PrefsStore.settings().showOnlineWatching,
      onlineText: this.onlineTotal,
      pureImmersiveMode: this.pureImmersiveMode,
      screenLocked: this.screenLocked,
      stageW: this.stageW,
      hasVrBtn: this.activeSlideIsVr || this.activeSlideVrOn,
      hasSubtitlePill: this.shouldShowStoryTopSubtitlePill(),
      hasAudioBtn: this.playerQuickAudioBtn,
      hasImmersiveBtn: storyShouldShowTopImmersiveBtn(this.storyTwoFingerImmersive, this.storyTapMode, this.storyHideImmersiveBtn)
    });
  }

  private hasStoryOnlineSecondRow(): boolean {
    return this.storyOnlinePlacement() === 'top_second_left';
  }

  private hasStoryTopSecondRow(): boolean {
    return this.hasStoryOnlineSecondRow() || (this.sleepModeMin !== 0 && !this.pureImmersiveMode);
  }

  private hasStoryVrRow(): boolean {
    return this.activeSlideVrOn && !this.pureImmersiveMode;
  }

  private storyTopCtrlHostHeight(): number {
    const m: StoryControlMetrics = this.storyCtrlMetrics();
    const secondRow: boolean = this.hasStoryTopSecondRow();
    return storyScaledTopBarHostHeight(
      storyComputeTopBarHostHeight(
        secondRow,
        this.hasStoryVrRow(),
        this.isUltraShortStoryViewport()
      ),
      m.topBackSize,
      m.topPillHeight,
      m.scale,
      secondRow,
      this.hasStoryVrRow()
    );
  }

  /**
   * 竖屏互动栏（点赞、评论、收藏、分享、详情）整体距底视觉抬升高度：
   * - 默认稳定锚定在底部拇指舒适区（与左下角作者/标题信息区齐平，脱离底排发弹幕与进度条遮挡）；
   * - 仅当竖屏高画面（9:16 等，高度占舞台 ≥68% 且高宽比 ≥1.15）底边恰好切过最下方详情键时，
   *   才在有限范围（≤44vp）内微幅上移以避开「一半视频一半黑边」割裂；
   * - 4:3 / 1:1 / 3:4 / 16:9 等非满屏画面严禁跟随视频底边大幅上移至屏幕中上部，避免按钮漂移错位与遮挡字幕。
   */
  private storyRailBottomPadding(): number {
    const padBottom: number = this.isCompactStoryViewport() ? Math.max(6, this.bottomInset + 4) : (this.bottomInset + 8);
    const colSpace: number = this.isUltraShortStoryViewport() ? 4 : 6;
    return padBottom + colSpace;
  }

  private storyRailBaseBottom(): number {
    return this.storyRailBottomPadding() + this.storyCtrlMetrics().botRowHeight;
  }

  private storyRailScale(): number {
    return storyRailFitScale(this.stageH, this.topInset, this.storyRailBaseBottom(), this.storyRailEstimatedHeight());
  }

  private storyActionRailBottomOffset(item: VideoCardItem, rev: number): number {
    const baseBottom: number = this.storyRailBaseBottom();
    const baseLift: number = this.isUltraShortStoryViewport() ? 14 : (this.isCompactStoryViewport() ? 24 : 36);
    if (!Number.isFinite(this.stageH) || this.stageH <= 100) {
      return baseBottom + baseLift;
    }
    const topSafeEnd: number = Math.max(0, Number.isFinite(this.topInset) ? this.topInset : 0) + 56;
    const railH: number = this.storyRailEstimatedHeight() * this.storyRailScale();
    const maxBottom: number = Math.max(baseBottom, Math.floor(this.stageH - topSafeEnd - railH));
    const minBottom: number = Math.min(maxBottom, baseBottom + baseLift);
    const box: VideoRenderBox = this.slideRenderBox(item, rev);
    const videoBottomGap: number = this.slideVideoBottomGap(item, rev);
    if (videoBottomGap <= 2) {
      return Math.min(maxBottom, minBottom);
    }
    // 仅针对近满屏竖屏视频（如 20:9 屏播放 9:16）在底边刚好切过详情键的小区间内微幅避缝，严禁将横屏/方屏/4:3/3:4 抬至画面中上部
    const isTallPortraitFrame: boolean = box.h >= railH + 8 &&
      box.h >= this.stageH * 0.68 &&
      box.w > 0 &&
      box.h >= box.w * 1.15;
    const maxSeamLiftBand: number = this.isCompactStoryViewport() ? 28 : 44;
    if (isTallPortraitFrame && videoBottomGap > (minBottom - 6) && videoBottomGap <= (minBottom + maxSeamLiftBand)) {
      const seamClearBottom: number = Math.ceil(videoBottomGap + 12);
      return Math.min(maxBottom, Math.max(minBottom, seamClearBottom));
    }
    // 16:9 / 4:3 等横屏画面底部黑区足以完整容纳互动栏时，自然落在画面下方避免点赞按钮切到画面底边
    if (videoBottomGap >= (baseBottom + railH + 6)) {
      const belowVideoBottom: number = Math.max(baseBottom + 4, Math.min(minBottom, Math.floor(videoBottomGap - railH - 10)));
      return Math.min(maxBottom, belowVideoBottom);
    }
    return Math.min(maxBottom, minBottom);
  }

  private isSlideFrameVisible(itemId: string, idx: number, _rev: number): boolean {
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot === undefined) {
      return false;
    }
    if (idx === this.currentIndex) {
      return this.firstFrameReady || slot.firstFrameReady;
    }
    return slot.firstFrameReady;
  }

  private async loadSlotMedia(
    slot: StoryPlayerSlot,
    autoPlay: boolean,
    forceFresh: boolean,
    resumeMs: number = 0,
    audioOnly: boolean = false
  ): Promise<void> {
    const slotSurfaceId: string = this.effectiveSlotSurfaceId(slot);
    if (!this.pageActive || (slotSurfaceId === '' && (!audioOnly || !slot.ctrl.hasNativePlayer())) ||
      this.slots.get(slot.itemId) !== slot) {
      return;
    }
    const item: VideoCardItem | null = (slot.idx >= 0 && slot.idx < this.items.length && this.items[slot.idx].id === slot.itemId)
      ? this.items[slot.idx]
      : this.findItemById(slot.itemId);
    if (item === null) {
      return;
    }
    const seq: number = ++slot.loadSeq;
    const activeSessionSeq: number = this.sessionSeq;
    slot.wantPlay = autoPlay;
    slot.loadState = 'loading';
    slot.preparedReady = false;
    slot.firstFrameReady = false;
    slot.errorMsg = '';
    slot.currentMs = resumeMs;
    slot.ctrl.abortCurrentLoad();
    if (slotSurfaceId !== '') {
      void slot.ctrl.init(slotSurfaceId);
    }

    const cfg: AppSettings = PrefsStore.settings();
    const storyQn: number = this.resolveStoryQuality();
    let bvid: string = slot.bvid !== '' ? slot.bvid : this.resolveItemBvid(item);
    let cid: number = PlayPreloadCache.resolveKnownCid(bvid, slot.cid > 0 ? slot.cid : item.cid);
    if (forceFresh && bvid !== '') {
      PlayPreloadCache.invalidateVideo(bvid, cid);
    }

    const warm: WarmVideoEntry | null = (!forceFresh && bvid !== '') ? PlayPreloadCache.take(bvid, cid) : null;
    let stream: PlayStreamBundle | null = null;
    let prewarmedMp4: string = '';

    if (warm !== null) {
      if (warm.detailTask !== null && cid > 0) {
        slot.is360Checked = true;
        const warmSlot: StoryPlayerSlot = slot;
        const warmSeq: number = seq;
        void this.fetchSlideDetailOnce(item, bvid, warm.detailTask).then((wd: VideoDetailModel | null) => {
          if (!this.pageActive || warmSeq !== warmSlot.loadSeq || this.slots.get(warmSlot.itemId) !== warmSlot) {
            return;
          }
          if (wd !== null && wd.is360 === true) {
            this.markSlotAsVr(warmSlot);
          }
        });
      }
      if (cid <= 0 && warm.detailTask !== null) {
        const wd: VideoDetailModel | null = await this.fetchSlideDetailOnce(item, bvid, warm.detailTask);
        if (!this.pageActive || seq !== slot.loadSeq || this.slots.get(slot.itemId) !== slot) {
          return;
        }
        if (wd !== null) {
          bvid = wd.bvid !== '' ? wd.bvid : bvid;
          cid = wd.cid;
          if (wd.width !== undefined && wd.width > 0 && wd.height !== undefined && wd.height > 0) {
            slot.videoW = wd.width;
            slot.videoH = wd.height;
            this.bumpSlotVisualRev();
          }
          if (wd.duration > 0) {
            slot.durationMs = wd.duration * 1000;
          }
          slot.is360Checked = true;
          if (wd.is360 === true) {
            this.markSlotAsVr(slot);
          }
        }
      }
      stream = await warm.streamTask;
      if (cfg.playerEngine === 'direct_mp4' && warm.mp4Task !== null) {
        prewarmedMp4 = await warm.mp4Task;
      }
      if (!this.pageActive || seq !== slot.loadSeq || this.slots.get(slot.itemId) !== slot) {
        return;
      }
    }

    if (bvid === '' || cid <= 0) {
      const detail: VideoDetailModel | null = await this.fetchSlideDetailOnce(item, bvid);
      if (!this.pageActive || seq !== slot.loadSeq || this.slots.get(slot.itemId) !== slot) {
        return;
      }
      if (detail !== null) {
        bvid = detail.bvid;
        cid = detail.cid;
        if (detail.width !== undefined && detail.width > 0 && detail.height !== undefined && detail.height > 0) {
          slot.videoW = detail.width;
          slot.videoH = detail.height;
          this.bumpSlotVisualRev();
        }
        if (detail.duration > 0) {
          slot.durationMs = detail.duration * 1000;
        }
        slot.is360Checked = true;
        if (detail.is360 === true) {
          this.markSlotAsVr(slot);
        }
      }
    }

    if (bvid === '' || cid <= 0) {
      slot.loadState = 'error';
      slot.errorMsg = '无法获取该视频播放参数';
      if (this.activeSlotId === slot.itemId) {
        this.isBuffering = false;
        this.playError = slot.errorMsg;
      }
      return;
    }

    slot.bvid = bvid;
    slot.cid = cid;
    if (item.bvid === '' && bvid !== '') {
      item.bvid = bvid;
    }
    if (item.cid <= 0 && cid > 0) {
      item.cid = cid;
    }
    // 若当前条尚未核验是否 360° 全景视频（如由 feed 直出 cid 跳过 fetchDetail），并发异步核验并复用在途详情请求，绝不阻塞首帧起播
    if (!slot.is360Checked && bvid !== '') {
      slot.is360Checked = true;
      const probeSlot: StoryPlayerSlot = slot;
      const probeSeq: number = seq;
      void this.fetchSlideDetailOnce(item, bvid).then((d: VideoDetailModel | null) => {
        if (!this.pageActive || probeSeq !== probeSlot.loadSeq || this.slots.get(probeSlot.itemId) !== probeSlot) {
          return;
        }
        if (d !== null && d.width !== undefined && d.width > 0 && d.height !== undefined && d.height > 0 &&
          (probeSlot.videoW <= 16 || probeSlot.videoH <= 16)) {
          probeSlot.videoW = d.width;
          probeSlot.videoH = d.height;
          this.bumpSlotVisualRev();
          if (this.activeSlotId === probeSlot.itemId) {
            this.videoW = d.width;
            this.videoH = d.height;
          }
        }
        if (d !== null && d.is360 === true) {
          this.markSlotAsVr(probeSlot);
        }
      });
    } else if (slot.is360 && !slot.vrActive && !slot.vrUserDisabled && this.activeSlotId === slot.itemId) {
      this.enableVrForSlot(slot, true);
    }
    if (this.activeSlotId === slot.itemId) {
      this.currentCid = cid;
      this.videoW = slot.videoW;
      this.videoH = slot.videoH;
      if (slot.durationMs > 0) {
        this.durationMs = slot.durationMs;
      }
      if (this.storyDanmakuOn && this.danmakus.length === 0) {
        void this.loadDanmakuFor(cid, this.sessionSeq);
      }
      this.loadStorySubtitlesForActive(bvid, cid);
      this.loadStorySponsorForActive(bvid, cid);
      this.onlineCtrl.loadForActive(bvid, cid);
    }

    if (stream === null) {
      const redirectedBeforeFetch: number = PlayPreloadCache.resolveKnownCid(bvid, cid);
      if (redirectedBeforeFetch > 0 && redirectedBeforeFetch !== cid) {
        cid = redirectedBeforeFetch;
        slot.cid = cid;
        item.cid = cid;
        if (this.activeSlotId === slot.itemId) {
          this.currentCid = cid;
        }
      }
      stream = await BiliVideoApi.fetchPlayUrl(bvid, cid, storyQn);
    }
    if (!this.pageActive || seq !== slot.loadSeq || this.slots.get(slot.itemId) !== slot) {
      return;
    }
    // 推荐流 / Story 卡片携带的 cid 可能因 UP 主换源失效返回 -404：先查权威详情纠偏 cid 再重试拉流
    if (stream === null && prewarmedMp4 === '' && bvid !== '') {
      const authDetail: VideoDetailModel | null = await this.fetchSlideDetailOnce(
        item,
        bvid,
        warm !== null ? warm.detailTask : null
      );
      if (!this.pageActive || seq !== slot.loadSeq || this.slots.get(slot.itemId) !== slot) {
        return;
      }
      const authCidRes: VideoCidResolution = resolveAuthoritativeVideoCid(authDetail, cid);
      if (shouldRetryStreamWithAuthoritativeCid(cid, authCidRes)) {
        const oldCid: number = cid;
        cid = authCidRes.cid;
        if (oldCid > 0) {
          PlayPreloadCache.recordStaleCidRedirect(bvid, oldCid, cid);
        }
        DiagLog.record('STORY', 'stale_cid_recover bv=' + bvid + ' old=' + String(oldCid) + ' fresh=' + String(cid));
        slot.cid = cid;
        item.cid = cid;
        if (this.activeSlotId === slot.itemId) {
          if (shouldResetDanmakuOnCidChange(oldCid, cid)) {
            this.resetStoryDanmakuForCidChange();
          }
          this.currentCid = cid;
          if (this.storyDanmakuOn) {
            void this.loadDanmakuFor(cid, this.sessionSeq);
          }
          this.loadStorySubtitlesForActive(bvid, cid);
          this.loadStorySponsorForActive(bvid, cid);
          this.onlineCtrl.loadForActive(bvid, cid);
        }
        stream = await BiliVideoApi.fetchPlayUrl(bvid, cid, storyQn);
        if (!this.pageActive || seq !== slot.loadSeq || this.slots.get(slot.itemId) !== slot) {
          return;
        }
      }
    }

    // 优先采用 DASH 视频流真实宽高，确保横屏视频绝不被错误裁成 9:16 竖屏拉伸
    if (stream !== null && stream.dashVideos.length > 0) {
      const tr = stream.dashVideos[0];
      if (tr.width > 0 && tr.height > 0) {
        slot.videoW = tr.width;
        slot.videoH = tr.height;
        this.bumpSlotVisualRev();
        if (this.activeSlotId === slot.itemId) {
          this.videoW = tr.width;
          this.videoH = tr.height;
        }
      }
    }

    const isActiveNow: boolean = this.activeSlotId === slot.itemId;
    const isNextNow: boolean = slot.idx === this.currentIndex + 1;
    // 若加载期间用户已快速滑走，既不是当前条也不是下一条，则直接中止免浪费解码资源
    if (!isActiveNow && (!isNextNow || !this.canPrepareStoryMedia())) {
      slot.wantPlay = false;
      slot.loadState = 'idle';
      return;
    }

    const shouldPlayNow: boolean = this.pageActive && isActiveNow && slot.wantPlay;
    const directMp4: string = prewarmedMp4 !== '' ? prewarmedMp4 : (stream !== null ? stream.durlFallbackUrl : '');
    const resolvedBvid: string = bvid;
    const resolvedCid: number = cid;
    const mp4FallbackResolver = (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(resolvedBvid, resolvedCid, Math.min(storyQn, 64));

    slot.ctrl.setAvSessionEnabled(isActiveNow);
    slot.ctrl.setMetadata(item.title, item.ownerName, item.cover, slot.durationMs);
    if (shouldPlayNow) {
      slot.ctrl.setSpeed(this.playbackSpeed);
      this.mediaCtrl.syncActiveSlotVolume(slot.ctrl);
      this.playError = '';
      this.isBuffering = true;
      this.armStallWatchdog(isActiveNow ? this.sessionSeq : activeSessionSeq, slot.itemId, resolvedBvid, resolvedCid, storyQn);
    }

    if (stream !== null && (stream.dashVideos.length > 0 || directMp4 !== '')) {
      slot.acceptQualities = stream.acceptQuality.slice();
      const pickedTrack: VideoStreamTrack | null = await slot.ctrl.playBundle(
        stream,
        storyQn,
        directMp4,
        resumeMs,
        shouldPlayNow,
        audioOnly,
        false,
        storyQn > 32,
        mp4FallbackResolver,
        forceFresh
      );
      slot.currentQuality = pickedTrack !== null ? pickedTrack.id : (stream.quality > 0 ? stream.quality : storyQn);
      if (this.activeSlotId === slot.itemId) {
        this.activeQuality = slot.currentQuality;
        this.activeAcceptQualities = slot.acceptQualities.slice();
      }
    } else {
      const fbMp4: string = directMp4 !== ''
        ? directMp4
        : await BiliVideoApi.fetchDirectMp4Url(resolvedBvid, resolvedCid, Math.min(storyQn, 64));
      if (!this.pageActive || seq !== slot.loadSeq || this.slots.get(slot.itemId) !== slot) {
        return;
      }
      const playAfterFb: boolean = this.pageActive && this.activeSlotId === slot.itemId && slot.wantPlay;
      if (fbMp4 !== '') {
        slot.currentQuality = Math.min(storyQn, 64);
        if (this.activeSlotId === slot.itemId) {
          this.activeQuality = slot.currentQuality;
        }
        await slot.ctrl.loadDirectUrl(fbMp4, resumeMs, playAfterFb, forceFresh, audioOnly);
      } else {
        slot.loadState = 'error';
        slot.errorMsg = '未能解析到可播放地址';
        if (this.activeSlotId === slot.itemId) {
          this.clearStallWatchdog();
          this.isBuffering = false;
          this.playError = slot.errorMsg;
        }
      }
    }
  }

  /**
   * 切换/激活指定索引的 Story 视频（由 onAnimationStart 动效起手瞬间预接力触发）：
   * 1. 若目标槽位已后台 prepared 或刚划回的 paused，0ms 瞬切 play() 免去 reset/prepare；
   * 2. 若目标槽位仍在后台预载中，原地晋升 wantPlay = true，无缝衔接不重复请求；
   * 3. 未命中或手动重试则干净走冷加载；同时调度新 idx+1 预加载与提前补流。
   */
  private markStoryItemSeen(item: VideoCardItem | null): void { storyMarkItemSeen(item); }

  private pushStoryLocalHistoryItem(
    item: VideoCardItem,
    bvid: string,
    cid: number,
    progressSec: number,
    durationSec: number,
    completed: boolean,
    nowMs: number
  ): void {
    const resolvedAid: number = item.aid > 0 ? item.aid : bvToAv(bvid);
    const dims: number[] = this.slideEffectiveDims(item, this.slotVisualRev);
    const argueMsg: string = this.slideArgueMsg(item, this.itemMetaRev);
    const card: VideoCardItem = storyBuildLocalHistoryItem({
      item: item,
      bvid: bvid,
      aid: resolvedAid,
      cid: cid,
      ownerFace: this.slideOwnerFace(item, this.itemMetaRev),
      viewCount: this.slideViewCount(item, this.itemMetaRev),
      durationSec: durationSec,
      progressSec: progressSec,
      completed: completed,
      nowSec: Math.floor(nowMs / 1000),
      width: dims[0] > 0 ? dims[0] : undefined,
      height: dims[1] > 0 ? dims[1] : undefined,
      argueMsg: argueMsg !== '' ? argueMsg : undefined
    });
    PrefsStore.pushLocalHistory(card);
    AppStorage.setOrCreate(StorageKeys.MINE_ASSETS_TICK, nowMs);
    AppStorage.setOrCreate(StorageKeys.MINE_HISTORY_TICK, nowMs);
  }

  private maybeTickStoryHistory(itemId: string, ms: number): void {
    if (ms < STORY_HISTORY_MIN_WATCH_MS || PrefsStore.settings().incognitoMode) {
      return;
    }
    const curItem: VideoCardItem | null = this.currentItem();
    if (curItem === null || curItem.id !== itemId) {
      return;
    }
    if (this.lastLocalHistoryKey !== itemId) {
      const active: StoryPlayerSlot | null = this.activeSlot();
      const bvid: string = (active !== null && active.bvid !== '') ? active.bvid : this.resolveItemBvid(curItem);
      if (bvid !== '') {
        const cid: number = (active !== null && active.cid > 0)
          ? active.cid
          : (curItem.cid > 0 ? curItem.cid : this.currentCid);
        const durMs: number = active !== null
          ? Math.max(active.durationMs, this.durationMs)
          : (curItem.duration > 0 ? curItem.duration * 1000 : this.durationMs);
        const durSec: number = durMs > 0 ? Math.floor(durMs / 1000) : curItem.duration;
        this.lastLocalHistoryKey = itemId;
        this.pushStoryLocalHistoryItem(curItem, bvid, cid, Math.max(1, Math.floor(ms / 1000)), durSec, false, Date.now());
      }
    }
    if (this.lastPeriodicHeartbeatKey !== itemId) {
      this.lastPeriodicHeartbeatKey = itemId;
      this.lastPeriodicHeartbeatSec = 0;
    }
    if (storyShouldTriggerPeriodicHeartbeat(ms, this.lastPeriodicHeartbeatSec)) {
      this.lastPeriodicHeartbeatSec = Math.floor(ms / 1000);
      this.reportActiveStoryHeartbeat(false, true);
    }
  }

  private reportActiveStoryHeartbeat(completed: boolean = false, isPeriodicTick: boolean = false): void {
    const departingItem: VideoCardItem | null = this.currentItem();
    const active: StoryPlayerSlot | null = this.activeSlot();
    const cfg: AppSettings = PrefsStore.settings();
    const incognito: boolean = cfg.incognitoMode;
    const bvid: string = (active !== null && active.bvid !== '')
      ? active.bvid
      : (departingItem !== null ? this.resolveItemBvid(departingItem) : '');
    // 无论停留时长是否满 1 秒、是否已起播，划走瞬间均无条件记入本地跨流硬去重，杜绝快划反复回推
    if (!isPeriodicTick) {
      if (departingItem !== null) {
        this.markStoryItemSeen(departingItem);
      } else if (bvid !== '') {
        PrefsStore.markVideoWatched(BiliHttp.authIdentityTag(), bvid, !incognito);
      }
    }
    const cid: number = (active !== null && active.cid > 0)
      ? active.cid
      : (departingItem !== null && departingItem.cid > 0 ? departingItem.cid : this.currentCid);
    const posMs: number = active !== null
      ? Math.max(active.currentMs, active.ctrl.getCurrentPosMs())
      : this.currentMs;
    const durMs: number = active !== null
      ? Math.max(active.durationMs, this.durationMs)
      : (departingItem !== null ? departingItem.duration * 1000 : this.durationMs);
    const reportKey: string = active !== null ? active.itemId : (departingItem !== null ? departingItem.id : bvid);
    const nowMs: number = Date.now();
    const decision: StoryHistoryReportDecision = storyResolveHistoryReport({
      incognitoMode: incognito,
      hasLoginCookie: BiliHttp.hasLoginCookie(),
      storyReportQuickSwipe: cfg.storyReportQuickSwipe,
      handedOffToDetail: this.handedOffToDetailItemId !== '' && reportKey === this.handedOffToDetailItemId,
      bvid: bvid,
      cid: cid,
      posMs: posMs,
      durationMs: durMs,
      completed: completed,
      alreadyCompletedReported: this.lastCompletedHeartbeatId === reportKey && reportKey !== '',
      isPeriodicTick: isPeriodicTick,
      reportKey: reportKey,
      lastCloudReportKey: this.lastCloudHeartbeatKey,
      lastCloudReportSec: this.lastCloudHeartbeatSec,
      lastCloudReportTsMs: this.lastCloudHeartbeatTsMs,
      nowMs: nowMs
    });
    if (decision.shouldMarkWatched) {
      PrefsStore.markVideoWatched(BiliHttp.authIdentityTag(), decision.cleanBvid, decision.persistWatched);
    }
    if (decision.shouldRecordProgress) {
      WatchProgressSync.recordLocalProgress(
        decision.cleanBvid,
        cid,
        decision.progressSec,
        decision.durationSec,
        decision.progressCompleted
      );
    }
    if (decision.shouldPushLocalHistory && departingItem !== null) {
      this.lastLocalHistoryKey = reportKey;
      this.pushStoryLocalHistoryItem(
        departingItem,
        decision.cleanBvid,
        cid,
        decision.localProgressSec,
        decision.durationSec,
        decision.localCompleted,
        nowMs
      );
    }
    if (decision.markCompletedId) {
      this.lastCompletedHeartbeatId = reportKey;
    }
    if (decision.shouldReportCloud) {
      this.lastCloudHeartbeatKey = reportKey;
      this.lastCloudHeartbeatSec = decision.cloudPlayedSec;
      this.lastCloudHeartbeatTsMs = nowMs;
      const hbTrackId: string = (departingItem !== null && departingItem.trackId !== undefined)
        ? departingItem.trackId
        : '';
      void BiliVideoApi.reportHeartbeat(
        decision.cleanBvid,
        cid,
        decision.cloudPlayedSec,
        decision.durationSec,
        hbTrackId
      ).then(() => {
        AppStorage.setOrCreate(StorageKeys.MINE_HISTORY_TICK, Date.now());
      });
    }
  }

  private syncActiveContinuePlay(ms: number, force: boolean = false): void {
    if (this.pageDisposed || !this.pageActive) {
      return;
    }
    const nowTs: number = Date.now();
    if (!force && (nowTs - this.lastContinueSyncTs) < 1500) {
      return;
    }
    const cur: VideoCardItem | null = this.currentItem();
    if (cur === null) {
      return;
    }
    const slot: StoryPlayerSlot | null = this.activeSlot();
    const bv: string = (slot !== null && slot.bvid !== '') ? slot.bvid : this.resolveItemBvid(cur);
    const cid: number = (slot !== null && slot.cid > 0) ? slot.cid : (this.currentCid > 0 ? this.currentCid : cur.cid);
    const durSec: number = (slot !== null && slot.durationMs > 0) ? Math.floor(slot.durationMs / 1000) : cur.duration;
    const payload: ActiveContinuePayload | undefined = buildActiveContinuePayload(
      bv,
      cur.aid,
      cid,
      ms,
      cur.title,
      cur.cover,
      cur.ownerName,
      cur.ownerMid,
      cur.ownerFace,
      durSec
    );
    if (payload !== undefined) {
      this.lastContinueSyncTs = nowTs;
      AppStorage.setOrCreate('activeContinuePlay', payload);
    }
  }

  private activateSlide(idx: number, forceFresh: boolean = false): void {
    if (!this.pageActive || idx < 0 || idx >= this.items.length) {
      return;
    }
    if (idx !== this.currentIndex) {
      this.coinSheetOpen = false;
      this.reportActiveStoryHeartbeat(false);
    }
    const targetItem: VideoCardItem = this.items[idx];
    this.markStoryItemSeen(targetItem);
    const existingSlot: StoryPlayerSlot | undefined = this.slots.get(targetItem.id);
    if (!forceFresh &&
      idx === this.currentIndex &&
      this.activeSlotId === targetItem.id &&
      existingSlot !== undefined &&
      existingSlot.wantPlay &&
      (existingSlot.loadState === 'playing' || existingSlot.loadState === 'loading')) {
      return;
    }

    const seq: number = ++this.sessionSeq;
    this.shareSheetOpen = false;
    this.initialIndex = idx;
    if (this.activeSlotId !== targetItem.id || idx !== this.currentIndex) {
      this.actionRailTouchActive = false;
      if (this.actionRail.expanded !== this.actionRail.layout.defaultExpanded) {
        this.actionRail = new StoryRailState(this.railLayoutRaw);
      }
    }
    this.currentIndex = idx;
    if (idx > this.furthestVisitedIndex) {
      this.furthestVisitedIndex = idx;
    }
    this.pendingAutoAdvanceOnAppend = false;
    this.pendingAdvanceAfterDislikeIdx = -1;
    this.activeSlotId = targetItem.id;
    if (this.lastCompletedHeartbeatId === targetItem.id) {
      this.lastCompletedHeartbeatId = '';
    }
    this.ensureSlideMeta(targetItem);
    this.syncSlideRelation(targetItem);
    this.syncCommentsForSlideSwitch(targetItem);
    this.clearSingleTapTimer();
    this.resetTwoFingerImmersiveState();
    this.clearStallWatchdog();
    this.clearPendingNextPrefetch();
    this.lastResumeTapMs = 0;
    this.lastCenterOrbResumeMs = 0;
    this.danmakus = [];
    this.dmHitBridge.setItems([]);
    this.dmHitBridge.setTimeMs(0);
    this.loadedDmSegments.clear();
    this.loadingDmSegments.clear();
    this.dmSegFailAt.clear();
    this.danmakuSeekRev += 1;
    const subInitBv: string = (existingSlot !== undefined && existingSlot.bvid !== '') ? existingSlot.bvid : this.resolveItemBvid(targetItem);
    const subInitCid: number = (existingSlot !== undefined && existingSlot.cid > 0) ? existingSlot.cid : targetItem.cid;
    this.subCtrl.resetForSlide(subInitBv, subInitCid, targetItem.duration * 1000, targetItem.duration);
    this.sponsorCtrl.resetForSlide(subInitBv, subInitCid, targetItem.duration * 1000);
    this.sponsorFadeHost.cancel(false);
    this.onlineCtrl.resetForSlide(subInitBv, subInitCid);
    this.shotCtrl.resetForSlide(subInitBv, subInitCid);
    this.syncActiveContinuePlay(existingSlot !== undefined ? Math.max(0, existingSlot.currentMs) : 0, true);
    if (subInitBv !== '' && subInitCid > 0) {
      this.loadStorySubtitlesForActive(subInitBv, subInitCid);
      this.loadStorySponsorForActive(subInitBv, subInitCid);
      this.onlineCtrl.loadForActive(subInitBv, subInitCid);
      this.shotCtrl.preloadForActive(subInitBv, subInitCid);
    } else if (subInitBv !== '') {
      this.shotCtrl.preloadForActive(subInitBv, 0);
    }
    this.isSeeking = false;
    this.isPanSeeking = false;
    this.seekAppliedDeltaMs = 0;
    this.seekHaptics.reset();
    this.resetStorySideMediaDrag();
    this.gestureHud.seekCancelArmed = false;
    this.gestureHud.clearSeekCancelFadeOut();
    this.vrDragLocked = false;
    this.vrPanning = false;
    this.vrPinching = false;
    this.gestureHud.hideVrFovHudNow();

    if (PrefsStore.settings().speedResetPerVideo && (this.playbackSpeed !== 1.0 || this.gestureHud.speedLockedBySlide)) {
      this.gestureHud.resetSpeedLockAll();
      this.playbackSpeed = 1.0;
      this.speedBeforeBoost = 1.0;
      this.dmHitBridge.setPlaybackSpeed(1.0);
    }

    // 0ms 立即静音并暂停其它所有槽位，仅保留 idx-1 暂停帧（回滑秒开）与 idx+1 预载态
    this.slots.forEach((s: StoryPlayerSlot) => {
      if (s.itemId === targetItem.id) {
        return;
      }
      s.wantPlay = false;
      if (s.vrCtrl !== null) {
        s.vrCtrl.setPaused(true);
      }
      if (s.colorCtrl !== null) {
        s.colorCtrl.setPaused(true);
      }
      s.ctrl.setAvSessionEnabled(false);
      const st: string = s.ctrl.getState();
      if (st === 'playing' || s.loadState === 'playing') {
        s.ctrl.silenceAndPauseNow(false);
        s.loadState = 'paused';
      } else if (s.loadState === 'loading' && s.idx !== idx + 1) {
        s.loadSeq += 1;
        s.ctrl.abortCurrentLoad();
        s.loadState = 'idle';
      }
    });

    if (idx >= this.items.length - 4) {
      // 翻页沿用进入本次 Story 会话时的原始种子（悬浮球直进时为 0），不把刚划过的任意条变成新种子污染后续推荐
      void this.loadMoreFeed(this.storyEntrySeedAid, this.storyEntrySeedBvid, false);
    }

    const forceAudioOnly: boolean = this.bgListenCtrl.isSystemBgActive();
    if (existingSlot === undefined || this.effectiveSlotSurfaceId(existingSlot) === '') {
      this.syncActiveVrUiFromSlot(existingSlot ?? null);
      this.firstFrameReady = false;
      this.isPlaying = false;
      this.isBuffering = true;
      this.playError = '';
      this.currentMs = (targetItem.id === this.pendingInitialResumeItemId && this.pendingInitialResumeMs > 0)
        ? this.pendingInitialResumeMs
        : 0;
      this.durationMs = targetItem.duration * 1000;
      this.currentCid = targetItem.cid;
      if (targetItem.width !== undefined && targetItem.width > 0 && targetItem.height !== undefined && targetItem.height > 0) {
        this.videoW = targetItem.width;
        this.videoH = targetItem.height;
      }
      this.applyActiveHdr(false);
      this.activeQuality = 0;
      this.activeAcceptQualities = [];
      const bv: string = this.resolveItemBvid(targetItem);
      if (forceFresh && bv !== '' && !forceAudioOnly) {
        PlayPreloadCache.invalidateVideo(bv, targetItem.cid);
      } else if (!forceFresh && bv !== '' && !forceAudioOnly &&
        !this.appBackgrounded && !AvPlayerController.isAppInBackground()) {
        PlayPreloadCache.warmVideo(bv, targetItem.cid, this.resolveStoryQuality(), false, true);
      }
      return;
    }

    existingSlot.idx = idx;
    existingSlot.ctrl.setAvSessionEnabled(true);
    existingSlot.ctrl.setSpeed(this.playbackSpeed);
    this.mediaCtrl.syncActiveSlotVolume(existingSlot.ctrl);
    if (existingSlot.is360 && !existingSlot.vrUserDisabled && !existingSlot.vrActive) {
      this.enableVrForSlot(existingSlot, true);
    } else if (existingSlot.vrActive && existingSlot.vrCtrl !== null) {
      existingSlot.vrCtrl.setPaused(false);
      existingSlot.vrCtrl.setGyroEnabled(this.vrGyroOn);
    } else if (existingSlot.colorSurfaceKind !== 'direct' && existingSlot.colorCtrl !== null) {
      existingSlot.colorCtrl.setPaused(this.appBackgrounded);
    }
    this.syncActiveVrUiFromSlot(existingSlot);
    this.videoW = existingSlot.videoW;
    this.videoH = existingSlot.videoH;
    this.durationMs = existingSlot.durationMs > 0 ? existingSlot.durationMs : (targetItem.duration * 1000);
    this.currentCid = existingSlot.cid > 0 ? existingSlot.cid : targetItem.cid;
    this.activeQuality = existingSlot.currentQuality;
    this.activeAcceptQualities = existingSlot.acceptQualities.slice();
    this.applyActiveHdr(existingSlot.isHdr);
    if (this.storyDanmakuOn && this.currentCid > 0) {
      void this.loadDanmakuFor(this.currentCid, seq);
    }

    const nativeSt: string = existingSlot.ctrl.getState();
    const storyQn: number = this.resolveStoryQuality();

    // 路径 1：命中后台已 prepared 或刚划过的 paused 槽位 -> 0ms 直接 play() 秒播
    if (!forceAudioOnly &&
      !forceFresh &&
      existingSlot.loadState !== 'error' &&
      (nativeSt === 'prepared' || nativeSt === 'paused' || nativeSt === 'completed' || nativeSt === 'playing')) {
      existingSlot.wantPlay = true;
      if (nativeSt === 'completed') {
        existingSlot.ctrl.seekTo(0);
        existingSlot.currentMs = 0;
        this.sponsorCtrl.resetSkippedFlags();
      }
      this.currentMs = existingSlot.currentMs;
      this.dmHitBridge.setTimeMs(existingSlot.currentMs);
      this.subCtrl.syncAtMs(existingSlot.currentMs);
      this.checkStorySponsorAtMs(existingSlot.currentMs, false);
      this.playError = '';
      this.firstFrameReady = existingSlot.firstFrameReady || existingSlot.ctrl.isFirstFrameEmitted();
      this.isBuffering = false;
      existingSlot.ctrl.setMetadata(targetItem.title, targetItem.ownerName, targetItem.cover, this.durationMs);
      const started: boolean = existingSlot.ctrl.play();
      if (started) {
        if (nativeSt === 'playing' || existingSlot.ctrl.getState() === 'playing') {
          this.isPlaying = true;
        }
        DiagLog.record('STORY', 'switch hit=' + nativeSt + ' idx=' + String(idx));
        if (!this.firstFrameReady) {
          this.armStallWatchdog(seq, existingSlot.itemId, existingSlot.bvid, existingSlot.cid, storyQn);
        }
        this.scheduleNextPreload(idx, seq);
        return;
      }
    }

    // 路径 2：命中正在后台预加载中的槽位 -> 原地晋升自动起播，不打断已在途的 playurl/prepare
    if (!forceAudioOnly && !forceFresh && existingSlot.loadState === 'loading') {
      existingSlot.wantPlay = true;
      this.currentMs = 0;
      this.firstFrameReady = false;
      this.isPlaying = false;
      this.isBuffering = true;
      this.playError = '';
      existingSlot.ctrl.promoteToAutoPlay();
      DiagLog.record('STORY', 'switch hit=loading idx=' + String(idx));
      this.armStallWatchdog(seq, existingSlot.itemId, existingSlot.bvid, existingSlot.cid, storyQn);
      this.scheduleNextPreload(idx, seq);
      return;
    }

    // 路径 3：冷启动 / 预载失败 / 手动重试 -> 干净重拉
    DiagLog.record('STORY', 'switch hit=' + (forceFresh ? 'retry' : 'cold') + ' idx=' + String(idx));
    this.firstFrameReady = false;
    this.isPlaying = false;
    this.isBuffering = true;
    this.playError = '';
    let initResumeMs: number = 0;
    if (!forceFresh && targetItem.id === this.pendingInitialResumeItemId && this.pendingInitialResumeMs > 0) {
      initResumeMs = this.pendingInitialResumeMs;
      this.pendingInitialResumeMs = 0;
      this.pendingInitialResumeItemId = '';
    }
    this.currentMs = initResumeMs;
    void this.loadSlotMedia(existingSlot, true, forceFresh, initResumeMs, forceAudioOnly);
    this.scheduleNextPreload(idx, seq);
  }

  private spawnHeartAt(x: number, y: number): void {
    const id: number = ++this.heartSeq;
    const angle: number = ((id % 5) - 2) * 8;
    const burst: StoryHeartBurst = {
      id: id,
      x: Math.max(48, Math.min(this.stageW - 48, x)),
      y: Math.max(120, Math.min(this.stageH - 180, y)),
      angle: angle,
      flying: false
    };
    const next: StoryHeartBurst[] = this.heartBursts.slice();
    next.push(burst);
    this.heartBursts = next;
    setTimeout(() => {
      if (!this.pageActive) {
        return;
      }
      const updated: StoryHeartBurst[] = [];
      for (let i = 0; i < this.heartBursts.length; i++) {
        const b: StoryHeartBurst = this.heartBursts[i];
        if (b.id === id) {
          updated.push({ id: b.id, x: b.x, y: b.y, angle: b.angle, flying: true });
        } else {
          updated.push(b);
        }
      }
      this.heartBursts = updated;
    }, 24);
    setTimeout(() => {
      if (!this.pageActive) {
        return;
      }
      this.heartBursts = this.heartBursts.filter((b: StoryHeartBurst) => b.id !== id);
    }, 760);
  }

  private resumeCurrentPlayback(fromCenterOrb: boolean = false): void {
    this.clearSingleTapTimer();
    Haptics.tap();
    if (this.playError !== '') {
      this.activateSlide(this.currentIndex, true);
      return;
    }
    const nowMs: number = Date.now();
    this.lastResumeTapMs = nowMs;
    if (fromCenterOrb) {
      this.lastCenterOrbResumeMs = nowMs;
    }
    const slot: StoryPlayerSlot | null = this.activeSlot();
    if (slot === null) {
      this.activateSlide(this.currentIndex, true);
      return;
    }
    const nativeSt: string = slot.ctrl.getState();
    const nearEndOnCompleted: boolean = nativeSt === 'completed' &&
      (this.durationMs <= 0 || this.currentMs >= Math.max(0, this.durationMs - 1500));
    if (nearEndOnCompleted) {
      this.replayStorySlotFromStart(slot);
      this.scheduleNextPreload(this.currentIndex, this.sessionSeq);
      return;
    }
    slot.wantPlay = true;
    slot.ctrl.setAvSessionEnabled(true);
    const resumed: boolean = slot.ctrl.play();
    if (!resumed) {
      this.activateSlide(this.currentIndex, true);
    } else {
      this.scheduleNextPreload(this.currentIndex, this.sessionSeq);
    }
  }

  private pauseCurrentPlayback(fromDoubleTap: boolean = false): void {
    const slot: StoryPlayerSlot | null = this.activeSlot();
    if (slot === null) {
      return;
    }
    slot.wantPlay = false;
    this.isPlaying = false;
    this.isBuffering = false;
    slot.ctrl.pause();
    if (fromDoubleTap && this.pureImmersiveMode && normalizeStoryTapMode(this.storyTapMode) === 'pure_toggle') {
      Toast.playerInfo(STORY_PURE_PAUSED_HINT_TEXT);
    }
  }

  private handleStageTap(): void {
    const action: StoryStageTapAction = storyResolveStageTapAction({
      tapMode: this.storyTapMode,
      screenLocked: this.screenLocked,
      twoFingerBlocked: this.shouldBlockSingleFingerForTwoFinger(),
      playError: this.playError,
      isPlaying: this.isPlaying,
      firstFrameReady: this.firstFrameReady,
      isBuffering: this.isBuffering,
      hasPendingSingleTap: this.singleTapTimer >= 0,
      nowMs: Date.now(),
      lastResumeTapMs: this.lastResumeTapMs,
      lastCenterOrbResumeMs: this.lastCenterOrbResumeMs
    });
    if (action === 'toggle_lock_hint') {
      this.lockHintVisible = !this.lockHintVisible;
      if (this.lockHintVisible) {
        this.scheduleHideLockHint();
      } else {
        this.clearLockHintTimer();
      }
      return;
    }
    if (action === 'ignore') {
      return;
    }
    if (action === 'retry_error') {
      this.clearSingleTapTimer();
      Haptics.tap();
      this.activateSlide(this.currentIndex, true);
      return;
    }
    if (action === 'resume_immediate') {
      this.resumeCurrentPlayback(false);
      return;
    }
    if (action === 'double_like') {
      this.clearSingleTapTimer();
      Haptics.confirm();
      this.spawnHeartAt(this.lastTouchX, this.lastTouchY);
      this.toggleLikeCurrent(true);
      return;
    }
    if (action === 'double_toggle_play_pause') {
      this.clearSingleTapTimer();
      if (this.isPlaying) {
        Haptics.tap();
        this.pauseCurrentPlayback(true);
      } else if (this.firstFrameReady || !this.isBuffering) {
        this.resumeCurrentPlayback(false);
      }
      return;
    }
    this.singleTapTimer = setTimeout(() => {
      this.singleTapTimer = -1;
      const timerAction: StorySingleTapTimerAction = storyResolveSingleTapTimerAction(this.storyTapMode, this.playError);
      if (timerAction === 'retry_error') {
        Haptics.tap();
        this.activateSlide(this.currentIndex, true);
        return;
      }
      if (timerAction === 'toggle_pure_immersive') {
        this.setPureImmersiveMode(!this.pureImmersiveMode, true);
        return;
      }
      Haptics.tap();
      if (this.isPlaying) {
        this.pauseCurrentPlayback(false);
      } else {
        this.resumeCurrentPlayback(false);
      }
    }, storyTapDoubleWindowMs(this.storyTapMode));
  }

  private onDanmakuSettingsRev(): void {
    this.syncDanmakuFromPrefs();
  }

  private syncDanmakuFromPrefs(): void {
    const cfg: AppSettings = PrefsStore.settings();
    if (this.storyDanmakuOn !== cfg.storyDanmakuOn) {
      this.storyDanmakuOn = cfg.storyDanmakuOn;
    }
    const nextPrefs: DanmakuPrefsSnapshot = danmakuPrefsFromSettings(cfg);
    if (!danmakuPrefsEqual(this.dmPrefs, nextPrefs)) {
      this.dmPrefs = nextPrefs;
    }
    if (this.storyDanmakuOn && (!this.pureImmersiveMode || cfg.storyPureShowDanmaku) &&
      this.danmakus.length === 0 && this.currentCid > 0) {
      this.ensureStoryDanmakuForMs(Math.max(0, this.currentMs), this.sessionSeq);
    }
  }

  private isStoryDmComposeGlassActive(): boolean {
    return this.glassStrength >= 0 && this.danmakuComposeImmersive && this.hdsOn && this.materialQuality !== 'smooth';
  }

  private storyDmComposeSheetOpts(onDisappear: () => void): SheetOptions {
    const _darkDep: boolean = this.themeDark;
    const glassOn: boolean = this.isStoryDmComposeGlassActive();
    if (_darkDep && !glassOn) {
      return this.storyToolSheetOpts(onDisappear, false);
    }
    if (!glassOn) {
      return this.storyToolSheetOpts(onDisappear, false);
    }
    return Mat.danmakuComposeSheetOpts(true, this.hdsOn, onDisappear, true, false, this.glassStrength, this.pal);
  }

  private storyToolSheetOpts(
    onDisappear: () => void,
    scrollablePanel: boolean = false,
    titleText: string = '',
    portraitMaxVp: number = STORY_TOOL_SHEET_DEFAULT_MAX_VP,
    portraitRatio: number = STORY_TOOL_SHEET_DEFAULT_RATIO,
    preferDragBar: boolean = false
  ): SheetOptions {
    const layout: StoryToolSheetLayoutSpec = resolveStoryToolSheetLayout(
      this.storyViewportWidth(),
      this.storyViewportHeight(),
      scrollablePanel,
      portraitMaxVp,
      portraitRatio,
      preferDragBar
    );
    const sheetH: SheetSize | Length = layout.preferSide
      ? SheetSize.LARGE
      : (layout.useFitContent ? SheetSize.FIT_CONTENT : layout.heightVp);
    const _themeGuard: boolean = this.themeDark || this.pal.isDark || this.pal.pureBlackDark || this.materialQuality !== '' || this.glassSheetOn;
    const opts: SheetOptions = Mat.sheetOpts(
      this.hdsOn,
      sheetH,
      onDisappear,
      false,
      layout.showDragBar,
      true,
      _themeGuard ? this.glassStrength : this.glassStrength,
      this.pal
    );
    if (titleText !== '') {
      opts.title = { title: titleText };
    }
    if (layout.preferSide) {
      opts.height = undefined;
      opts.preferType = SheetType.SIDE;
      opts.width = layout.sideWidthVp;
    } else {
      opts.preferType = SheetType.BOTTOM;
    }
    return opts;
  }

  private storyViewportWidth(): number {
    if (this.stageMeasured && this.stageW > 100) {
      return Math.round(this.stageW);
    }
    return this.winWidthVp > 100 ? this.winWidthVp : 390;
  }

  private storyViewportHeight(): number {
    if (this.stageMeasured && this.stageH > 100) {
      return Math.round(this.stageH);
    }
    return this.winHeightVp > 100 ? this.winHeightVp : 844;
  }

  private isSquareOrWideCommentMode(): boolean {
    return isSquareOrWideScreen(this.storyViewportWidth(), this.storyViewportHeight());
  }

  private isCompactStoryCommentSheet(): boolean {
    return this.isSquareOrWideCommentMode() && this.storyViewportHeight() <= 460;
  }

  private resolveRememberedStoryCommentExpanded(): boolean {
    const mode: string = PrefsStore.settings().storyCommentExpandMode;
    if (mode === 'full') {
      return true;
    }
    if (mode === 'half') {
      return false;
    }
    return this.isSquareOrWideCommentMode();
  }

  private syncCurrentMsAfterCommentSettle(): void {
    const active: StoryPlayerSlot | null = this.activeSlot();
    if (active !== null && !this.isSeeking && !this.isPanSeeking && active.currentMs >= 0) {
      this.lastUiTimeSyncTs = Date.now();
      if (this.currentMs !== active.currentMs) {
        this.currentMs = active.currentMs;
      }
    }
  }

  private syncStoryCommentStagePose(open: boolean, expandedFull: boolean, animate: boolean): void {
    this.commentHost.clearStageTimers();
    const cur: VideoCardItem | null = this.currentItem();
    const stageW: number = this.storyViewportWidth();
    const stageH: number = this.storyViewportHeight();
    const box: VideoRenderBox | null = cur !== null ? this.slideRenderBox(cur, this.slotVisualRev) : null;
    const shiftUp: number = cur !== null ? this.slideShiftUp(cur, this.slotVisualRev) : 0;
    const isFlagship: boolean = Motion.isFlagship();
    const pose: StoryCommentStagePose = storyComputeCommentStagePose({
      commentOpen: open,
      expandedFull: expandedFull,
      stageW: stageW,
      stageH: stageH,
      topInset: this.topInset,
      renderW: box !== null ? box.w : stageW,
      renderH: box !== null ? box.h : stageH,
      baseShiftUp: shiftUp,
      isSquareOrWide: this.isSquareOrWideCommentMode(),
      isVrActive: this.activeSlideVrOn,
      isFlagshipMotion: isFlagship
    });
    const applyPose = (): void => {
      this.commentStageScale = pose.scale;
      this.commentStageTy = pose.translateY;
      this.commentChromeOpacity = pose.chromeOpacity;
    };
    if (animate && !this.pageDisposed && !this.windowRotating) {
      if (!open) {
        const closeBaseMs: number = Motion.scaleDuration(isFlagship ? 250 : 200, undefined, 75);
        const choreo: StoryCommentDismissChoreography = storyResolveCommentDismissChoreography(closeBaseMs, isFlagship);
        Motion.beginTransitionPriority('story_comment_sheet', choreo.stageSettleMs + 60);
        this.commentStageTransitioning = true;
        try {
          this.getUIContext().animateTo(Motion.sheetCloseAnim(), () => {
            this.commentStageScale = pose.scale;
            this.commentStageTy = pose.translateY;
          });
        } catch (_e) {
          this.commentStageScale = pose.scale;
          this.commentStageTy = pose.translateY;
        }
        this.commentHost.scheduleChromeRestore(choreo.chromeRestoreDelayMs, () => {
          if (this.pageDisposed || this.commentSheetOpen) {
            return;
          }
          try {
            this.getUIContext().animateTo({
              duration: choreo.chromeRestoreDurationMs,
              curve: Motion.smoothDecelFor(),
              expectedFrameRateRange: Motion.highPriorityFrameRate()
            }, () => {
              this.commentChromeOpacity = pose.chromeOpacity;
            });
          } catch (_ce) {
            this.commentChromeOpacity = pose.chromeOpacity;
          }
        });
        this.commentHost.scheduleStageSettle(choreo.stageSettleMs, () => {
          if (this.pageDisposed) {
            return;
          }
          if (!this.commentSheetOpen) {
            this.commentChromeOpacity = pose.chromeOpacity;
          }
          this.commentStageTransitioning = false;
          this.syncCurrentMsAfterCommentSettle();
          Motion.endTransitionPriority('story_comment_sheet');
        });
        return;
      }
      const openHoldMs: number = Motion.scaleDuration(isFlagship ? 340 : 240, undefined, 100);
      Motion.beginTransitionPriority('story_comment_sheet', openHoldMs + 80);
      this.commentStageTransitioning = true;
      try {
        this.getUIContext().animateTo(Motion.sheetOpenAnim(), applyPose);
        this.commentHost.scheduleStageSettle(openHoldMs, () => {
          if (!this.pageDisposed) {
            this.commentStageTransitioning = false;
            Motion.endTransitionPriority('story_comment_sheet');
          }
        });
        return;
      } catch (_e) {
        this.commentStageTransitioning = false;
        Motion.endTransitionPriority('story_comment_sheet');
      }
    }
    applyPose();
    if (!open) {
      this.commentStageTransitioning = false;
      this.syncCurrentMsAfterCommentSettle();
      Motion.endTransitionPriority('story_comment_sheet');
    }
  }

  private finalizeStoryCommentFallback(): void {
    this.commentSheetOpen = false;
    if (this.commentStageScale !== 1 || this.commentStageTy !== 0 || this.commentChromeOpacity !== 1) {
      this.syncStoryCommentStagePose(false, false, false);
    }
    this.commentCtrl.resetOnDismiss();
    this.commentHost.handleDisappear(
      this.commentHost.sessionGen,
      (): boolean => !this.pageDisposed && this.pageActive && !this.popCommitted && !this.commentSheetOpen,
      () => { this.openCommentsCurrent(); }
    );
  }

  private beginStoryCommentDismiss(deferStageAnim: boolean = false): void {
    const first: boolean = this.commentHost.beginDismiss(
      (): boolean => this.pageDisposed,
      () => { this.finalizeStoryCommentFallback(); }
    );
    if (first) {
      if (deferStageAnim) {
        setTimeout(() => {
          if (!this.pageDisposed && (!this.commentSheetOpen || this.commentHost.dismissing)) {
            this.syncStoryCommentStagePose(false, false, true);
          }
        }, 0);
      } else {
        this.syncStoryCommentStagePose(false, false, true);
      }
    }
  }

  private closeStoryCommentSheet(): void {
    if (this.commentSheetOpen) {
      this.commentCtrl.captureBeforeDismiss();
    }
    if (this.commentHost.requestClose(
      this.commentSheetOpen,
      (): boolean => this.pageDisposed,
      () => { this.finalizeStoryCommentFallback(); }
    )) {
      this.commentSheetOpen = false;
      this.syncStoryCommentStagePose(false, false, true);
    } else if (this.commentStageScale !== 1 || this.commentStageTy !== 0 || this.commentChromeOpacity !== 1) {
      this.syncStoryCommentStagePose(false, false, true);
    }
  }

  private toggleStoryCommentExpanded(): void {
    Haptics.tick();
    const next: boolean = !this.commentSheetExpanded;
    const cfg: AppSettings = PrefsStore.settings();
    cfg.storyCommentExpandMode = next ? 'full' : 'half';
    PrefsStore.saveSettings(cfg);
    if (this.commentSheetOpen && !this.commentHost.dismissing && !this.pageDisposed && !this.windowRotating) {
      try {
        this.getUIContext().animateTo(Motion.sheetOpenAnim(), () => {
          this.commentSheetExpanded = next;
          this.syncStoryCommentStagePose(true, next, false);
        });
        return;
      } catch (_e) {
      }
    }
    this.commentSheetExpanded = next;
    if (this.commentSheetOpen && !this.commentHost.dismissing) {
      this.syncStoryCommentStagePose(true, next, true);
    }
  }

  private isCompactStoryViewport(): boolean {
    return this.storyViewportHeight() <= 460;
  }

  private isUltraShortStoryViewport(): boolean {
    return this.storyViewportHeight() <= 380;
  }

  private cachedStoryCommentSheetOpts(): SheetOptions {
    if ((!this.commentSheetOpen || this.commentHost.dismissing) && this.commentSheetOptsCache !== null) {
      return this.commentSheetOptsCache;
    }
    const _themeGuard: boolean = this.themeDark || this.pal.isDark || this.pal.pureBlackDark ||
      this.materialQuality !== '' || this.glassStrength >= 0 || this.glassCommentOn || this.playerInfoBoxStyle !== '';
    const fresh: SheetOptions = _themeGuard ? this.storyCommentSheetOpts() : this.storyCommentSheetOpts();
    this.commentSheetOptsCache = fresh;
    return fresh;
  }

  private isStoryCommentFullWidthDocked(): boolean {
    const fullWidth: boolean = resolveStoryCommentSheetFullWidthDocked(
      this.storyViewportWidth(), this.commentSheetExpanded, BREAKPOINT_SM_END
    );
    return shouldFlushStoryCommentSheet(this.playerInfoBoxStyle, fullWidth, this.commentSheetExpanded);
  }

  private storyCommentSheetOpts(): SheetOptions {
    const sessionGen: number = this.commentHost.sessionGen;
    const expandedFull: boolean = this.commentSheetExpanded;
    // API 26 实测：同时传 detents=['74%', LARGE] 与 detentSelection 时，程序切换 detentSelection 会被忽略且强行加 56px dragBar 占位，
    // 故沿用 height + ScrollSizeMode.CONTINUOUS 保证铺满/还原按钮与单次下滑关闭均可靠生效，并由舞台协同姿态同步动效。
    const targetHeight: SheetSize | Length = expandedFull ? SheetSize.LARGE : STORY_COMMENT_DETENT_HALF;
    const commentGlass: boolean = this.isCommentGlassActive();
    const opts: SheetOptions = Mat.sheetOpts(commentGlass, targetHeight, () => {
      if (sessionGen !== this.commentHost.sessionGen) {
        return;
      }
      this.commentSheetOpen = false;
      if (this.commentStageScale !== 1 || this.commentStageTy !== 0 || this.commentChromeOpacity !== 1) {
        this.syncStoryCommentStagePose(false, false, false);
      }
      this.commentCtrl.resetOnDismiss();
      this.commentHost.handleDisappear(
        sessionGen,
        (): boolean => !this.pageDisposed && this.pageActive && !this.popCommitted && !this.commentSheetOpen,
        () => { this.openCommentsCurrent(); }
      );
    }, false, !expandedFull, true, this.glassStrength, this.pal, GLASS_REGION_COMMENT);
    opts.scrollSizeMode = ScrollSizeMode.CONTINUOUS;
    opts.keyboardAvoidMode = SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE;
    const vpW: number = this.storyViewportWidth();
    const isFullWidthDocked: boolean = this.isStoryCommentFullWidthDocked();
    const isSideSheet: boolean = opts.preferType === SheetType.SIDE;
    const sheetChrome: SubReplySheetChromePolicy = resolveSubReplySheetChrome(
      this.playerInfoBoxStyle,
      isFullWidthDocked,
      isSideSheet
    );
    if (expandedFull && vpW >= BREAKPOINT_SM_END) {
      opts.width = vpW;
    }
    if (sheetChrome.overrideRadius) {
      const bottomR: number = (!isFullWidthDocked && this.isSquareOrWideCommentMode()) ? sheetChrome.topRadiusVp : 0;
      opts.radius = {
        topLeft: sheetChrome.topRadiusVp,
        topRight: sheetChrome.topRadiusVp,
        bottomLeft: bottomR,
        bottomRight: bottomR
      };
    } else if (!isSideSheet && (expandedFull || vpW < BREAKPOINT_SM_END)) {
      const r: number = this.isCompactStoryCommentSheet() ? 16 : 20;
      const bottomR: number = this.isSquareOrWideCommentMode() ? r : 0;
      opts.radius = { topLeft: r, topRight: r, bottomLeft: bottomR, bottomRight: bottomR };
    }
    if (!isSideSheet) {
      opts.dragBar = sheetChrome.showDragBar;
    }
    if (sheetChrome.suppressSideBorder) {
      opts.borderWidth = { top: 0.5, left: 0, right: 0, bottom: 0 };
    }
    opts.onWillSpringBackWhenDismiss = (springBackAction: SpringBackAction) => {
      // Story 评论/楼中楼半模态下滑关闭不会被 onWillDismiss 拦截，取消默认回弹避免松手抽搐
      if (isSideSheet && this.commentCtrl.hasSubOrEmote()) {
        springBackAction.springBack();
      }
    };
    opts.onWillDisappear = (): void => {
      this.commentCtrl.captureBeforeDismiss();
      if (sessionGen === this.commentHost.sessionGen && !this.commentHost.dismissing) {
        this.beginStoryCommentDismiss(true);
      }
    };
    opts.onWillDismiss = (action: DismissSheetAction) => {
      const isBackGesture: boolean = action.reason === DismissReason.PRESS_BACK || action.reason === DismissReason.SLIDE;
      if (isBackGesture && this.commentCtrl.handleDismissBackGesture()) {
        return;
      }
      this.commentCtrl.captureBeforeDismiss();
      this.beginStoryCommentDismiss(false);
      action.dismiss();
      this.commentSheetOpen = false;
    };
    return opts;
  }

  private setStoryDanmakuEnabled(on: boolean): void {
    this.storyDanmakuOn = on;
    const cfg: AppSettings = PrefsStore.settings();
    cfg.storyDanmakuOn = on;
    PrefsStore.saveSettings(cfg);
    Toast.playerInfo(on ? '已开启竖屏弹幕' : '已关闭竖屏弹幕');
    if (on && this.currentCid > 0) {
      this.ensureStoryDanmakuForMs(Math.max(0, this.currentMs), this.sessionSeq);
    }
  }

  private toggleStoryDanmaku(): void {
    Haptics.toggle(!this.storyDanmakuOn);
    this.setStoryDanmakuEnabled(!this.storyDanmakuOn);
  }

  private toggleStoryPureDanmaku(): void {
    const res: StoryPureDanmakuToggleResult = storyResolvePureDanmakuToggle(
      this.storyDanmakuOn,
      this.storyPureShowDanmaku
    );
    Haptics.toggle(res.nextStoryPureShowDanmaku);
    this.storyDanmakuOn = res.nextStoryDanmakuOn;
    this.storyPureShowDanmaku = res.nextStoryPureShowDanmaku;
    const cfg: AppSettings = PrefsStore.settings();
    cfg.storyDanmakuOn = res.nextStoryDanmakuOn;
    cfg.storyPureShowDanmaku = res.nextStoryPureShowDanmaku;
    PrefsStore.saveSettings(cfg);
    Toast.playerInfo(res.toastText);
    if (res.shouldEnsureLoad && this.currentCid > 0) {
      this.ensureStoryDanmakuForMs(Math.max(0, this.currentMs), this.sessionSeq);
    }
  }

  private mergeStoryDanmakus(existing: DanmakuItem[], incoming: DanmakuItem[]): DanmakuItem[] { return storyMergeDanmakus(existing, incoming); }

  private resetStoryDanmakuForCidChange(): void {
    this.danmakus = [];
    this.dmHitBridge.setItems([]);
    this.loadedDmSegments.clear();
    this.loadingDmSegments.clear();
    this.dmSegFailAt.clear();
  }

  private ensureStoryDanmakuForMs(ms: number, seq: number): void {
    if (!this.storyDanmakuOn || this.currentCid <= 0 || !this.pageActive || seq !== this.sessionSeq) {
      return;
    }
    const safeMs: number = Math.max(0, Number.isFinite(ms) ? ms : 0);
    const curSeg: number = Math.floor(safeMs / 360000) + 1;
    if (!this.loadedDmSegments.has(curSeg) && !this.loadingDmSegments.has(curSeg)) {
      void this.loadDanmakuSegment(this.currentCid, curSeg, seq);
    }
    const offsetInSegMs: number = safeMs % 360000;
    const nextSegStartMs: number = curSeg * 360000;
    if (offsetInSegMs >= 270000 && (this.durationMs <= 0 || nextSegStartMs < this.durationMs)) {
      const nextSeg: number = curSeg + 1;
      if (!this.loadedDmSegments.has(nextSeg) && !this.loadingDmSegments.has(nextSeg)) {
        void this.loadDanmakuSegment(this.currentCid, nextSeg, seq);
      }
    }
  }

  private async loadDanmakuSegment(cid: number, segIdx: number, seq: number): Promise<void> {
    if (cid <= 0 || segIdx <= 0 || seq !== this.sessionSeq || cid !== this.currentCid || !this.pageActive) {
      return;
    }
    if (this.loadedDmSegments.has(segIdx) || this.loadingDmSegments.has(segIdx)) {
      return;
    }
    const lastFailAt: number | undefined = this.dmSegFailAt.get(segIdx);
    if (lastFailAt !== undefined && (Date.now() - lastFailAt) < 4000) {
      return;
    }
    this.loadingDmSegments.add(segIdx);
    const curItem: VideoCardItem | null = this.currentItem();
    const aidVal: number = curItem !== null ? curItem.aid : 0;
    let res: DanmakuSegmentResult = { ok: false, items: [], statusCode: 0 };
    try {
      res = await BiliDanmakuApi.fetchSegmentResult(
        cid,
        segIdx,
        aidVal,
        () => !this.pageActive || seq !== this.sessionSeq || cid !== this.currentCid
      );
    } finally {
      if (seq === this.sessionSeq && cid === this.currentCid) {
        this.loadingDmSegments.delete(segIdx);
      }
    }
    if (seq !== this.sessionSeq || cid !== this.currentCid || !this.pageActive) {
      return;
    }
    if (!res.ok) {
      this.dmSegFailAt.set(segIdx, Date.now());
      return;
    }
    this.dmSegFailAt.delete(segIdx);
    this.loadedDmSegments.add(segIdx);
    if (res.items.length > 0) {
      const wasEmpty: boolean = this.danmakus.length === 0;
      const merged: DanmakuItem[] = this.mergeStoryDanmakus(this.danmakus, res.items);
      this.danmakus = merged;
      this.dmHitBridge.setItems(merged);
      if (wasEmpty) {
        this.danmakuSeekRev += 1;
      }
    }
  }

  private async loadDanmakuFor(cid: number, seq: number): Promise<void> {
    if (cid <= 0) {
      return;
    }
    const startSeg: number = Math.max(1, Math.floor(Math.max(0, this.currentMs) / 360000) + 1);
    await this.loadDanmakuSegment(cid, startSeg, seq);
  }

  private storySpeedUnlockModeNow(): string { return storySpeedUnlockModeNow(); }

  private isStorySwipeUnlockActive(): boolean {
    return playerIsSwipeUnlockActive(
      this.gestureHud.longPressEnteredFromLocked,
      PrefsStore.settings().longPressSlideUpLock,
      this.storySpeedUnlockModeNow()
    );
  }

  private storyLongPressHudAutoHideDelayNow(): number {
    const cfg: AppSettings = PrefsStore.settings();
    return resolveLongPressHudAutoHideDelayMs(
      cfg.longPressHudAutoHideMode,
      cfg.longPressHudAutoHideMs,
      true
    );
  }

  private resetStorySpeed(): void {
    this.gestureHud.resetSpeedLockAll();
    this.playbackSpeed = 1.0;
    this.speedBeforeBoost = 1.0;
    this.dmHitBridge.setPlaybackSpeed(1.0);
    const ctrl: AvPlayerController | null = this.activeCtrl();
    if (ctrl !== null) {
      ctrl.setSpeed(1.0);
      ctrl.setLongPressBoostActive(false);
    }
  }

  private clearHeroTimers(): void {
    if (this.heroGuardTimer >= 0) {
      clearTimeout(this.heroGuardTimer);
      this.heroGuardTimer = -1;
    }
    if (this.heroFallbackTimer >= 0) {
      clearTimeout(this.heroFallbackTimer);
      this.heroFallbackTimer = -1;
    }
    if (this.heroDeferredPopTimer >= 0) {
      clearTimeout(this.heroDeferredPopTimer);
      this.heroDeferredPopTimer = -1;
    }
    if (this.heroSurfaceMountTimer >= 0) {
      clearTimeout(this.heroSurfaceMountTimer);
      this.heroSurfaceMountTimer = -1;
    }
    if (this.heroEarlyRevealTimer >= 0) {
      clearTimeout(this.heroEarlyRevealTimer);
      this.heroEarlyRevealTimer = -1;
    }
    if (this.heroVisualSettleTimer >= 0) {
      clearTimeout(this.heroVisualSettleTimer);
      this.heroVisualSettleTimer = -1;
    }
    if (this.heroRevealFinishTimer >= 0) {
      clearTimeout(this.heroRevealFinishTimer);
      this.heroRevealFinishTimer = -1;
    }
    if (this.heroPhaseTimers.length > 0) {
      for (let i = 0; i < this.heroPhaseTimers.length; i++) {
        clearTimeout(this.heroPhaseTimers[i]);
      }
      this.heroPhaseTimers = [];
    }
  }

  private scheduleHeroPhaseTimer(delayMs: number, fn: () => void): void {
    const tid: number = setTimeout(() => {
      const idx: number = this.heroPhaseTimers.indexOf(tid);
      if (idx >= 0) {
        this.heroPhaseTimers.splice(idx, 1);
      }
      fn();
    }, delayMs);
    this.heroPhaseTimers.push(tid);
  }

  private releaseHeroPopSnap(): void {
    this.heroPopSnapSeq += 1;
    const old: image.PixelMap | null = this.heroPopSnap;
    this.heroPopSnap = null;
    if (old !== null) {
      try {
        void old.release();
      } catch (_e) {
      }
    }
  }

  private finishActiveHeroPushIfAny(): void {
    const fn: (() => void) | null = this.heroPushDoneFn;
    this.heroPushDoneFn = null;
    this.heroPushRunning = false;
    if (fn !== null) {
      try {
        fn();
      } catch (_e) {
      }
    }
  }

  private flushStartFrame(applyStart: () => void): void {
    try {
      this.getUIContext().animateToImmediately({ duration: 0 }, applyStart);
    } catch (_e) {
      applyStart();
    }
  }

  private resolvedSlideCover(item: VideoCardItem): string {
    if (item.cover === '') {
      return '';
    }
    return HomeRcmdCache.resolveCover(item.cover);
  }

  private currentResolvedStoryCover(): string {
    const cur: VideoCardItem | null = this.currentItem();
    return cur !== null ? this.resolvedSlideCover(cur) : '';
  }

  private computeCardHeroStageRect(
    item: VideoCardItem | null,
    winW: number,
    winH: number,
    srcRect: HeroRectVp | null
  ): HeroRectVp {
    let vw: number = 0;
    let vh: number = 0;
    let mode: string = 'fit';
    let vrOn: boolean = false;
    if (item !== null) {
      const slot: StoryPlayerSlot | undefined = this.slots.get(item.id);
      if (slot !== undefined && slot.videoW > 0 && slot.videoH > 0) {
        vw = slot.videoW;
        vh = slot.videoH;
      } else if (item.width !== undefined && item.width > 0 && item.height !== undefined && item.height > 0) {
        vw = item.width;
        vh = item.height;
      }
      mode = this.resolveSlideAspectMode(item, this.slotVisualRev, winW, winH);
      vrOn = this.isSlideVrActive(item.id, this.slotVisualRev);
    }
    return storyComputeHeroStageRect(
      winW,
      winH,
      this.topInset,
      this.bottomInset,
      vw,
      vh,
      mode,
      this.pureImmersiveMode,
      vrOn,
      srcRect
    );
  }

  private resetHeroShellFullWindow(winW: number, winH: number, scrim: number, contentOpacity: number, contentScale: number): void {
    this.heroWinW = winW;
    this.heroWinH = winH;
    this.heroBoxW = winW;
    this.heroBoxH = winH;
    this.heroTx = 0;
    this.heroTy = 0;
    this.heroRadius = 0;
    this.heroRimOpacity = 0;
    this.heroOrbIconOpacity = 0;
    this.heroShellOpacity = 1;
    this.heroScrimAlpha = scrim;
    this.heroContentOpacity = contentOpacity;
    this.heroContentScale = contentScale;
  }

  private beginStoryCardHeroReveal(fadeMs: number): void {
    if (!this.heroPushRunning || this.heroMode !== STORY_HERO_MODE_CARD ||
      this.heroFly.revealing || this.popCommitted || this.pageDisposed) {
      return;
    }
    this.heroFly.revealing = true;
    if (this.heroEarlyRevealTimer >= 0) {
      clearTimeout(this.heroEarlyRevealTimer);
      this.heroEarlyRevealTimer = -1;
    }
    if (this.heroVisualSettleTimer >= 0) {
      clearTimeout(this.heroVisualSettleTimer);
      this.heroVisualSettleTimer = -1;
    }
    const finishNow = (): void => {
      const fn: (() => void) | null = this.heroPushDoneFn;
      if (fn !== null) {
        fn();
      }
    };
    if (!this.heroFly.active || fadeMs <= 0) {
      finishNow();
      return;
    }
    if (this.heroRevealFinishTimer >= 0) {
      clearTimeout(this.heroRevealFinishTimer);
    }
    this.heroRevealFinishTimer = setTimeout(() => {
      this.heroRevealFinishTimer = -1;
      finishNow();
    }, fadeMs + 16);
    try {
      this.getUIContext().animateTo({
        duration: fadeMs,
        curve: Motion.smoothDecelFor(),
        expectedFrameRateRange: Motion.highPriorityFrameRate(),
        onFinish: () => {
          finishNow();
        }
      }, () => {
        this.heroFly.opacity = 0;
      });
    } catch (_e) {
      finishNow();
    }
  }

  private tryTriggerStoryCardHeroEarlyReveal(): void {
    if (this.heroMode !== STORY_HERO_MODE_CARD) {
      return;
    }
    if (shouldTriggerHeroPushEarlyReveal(
      this.heroPushRunning,
      this.heroPushLanded,
      this.heroFly.revealing,
      this.firstFrameReady,
      false,
      this.popCommitted,
      this.pageDisposed
    )) {
      this.beginStoryCardHeroReveal(this.heroPushRevealFadeMs);
    }
  }

  private settleHeroImmediate(): void {
    this.clearHeroTimers();
    this.heroPushRunning = false;
    this.heroPushLanded = false;
    this.heroPushDoneFn = null;
    this.heroActive = false;
    this.heroPushSurfaceDeferred = false;
    this.heroFly.reset();
    HeroTransition.clearHiddenSourceNode();
    HeroTransition.resetActiveUnderlay();
    if (!this.pageDisposed && !this.popCommitted) {
      SafeArea.enterDarkSurface(this.darkBarToken);
    }
    const winW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
    const winH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    this.resetHeroShellFullWindow(winW, winH, 0, 1, 1);
  }

  private resolvePopTargetRect(snap: HeroSearchSnapshot, winW: number): HeroRectVp {
    if (HeroTransition.currentSearchDockSig() === snap.dockSig) {
      return snap.rect;
    }
    const liveRect: HeroRectVp | null = HeroTransition.measureRectById(this.getUIContext(), snap.nodeId, true);
    if (liveRect === null) {
      return snap.rect;
    }
    if (Math.abs(liveRect.width - snap.rect.width) > 8 || Math.abs(liveRect.height - snap.rect.height) > 8) {
      return snap.rect;
    }
    const safeLeft: number = Math.max(0, Math.min(Math.max(0, winW - liveRect.width), liveRect.left));
    const safeTop: number = Math.abs(liveRect.top - snap.rect.top) <= 12 ? liveRect.top : snap.rect.top;
    return {
      left: safeLeft,
      top: safeTop,
      width: liveRect.width,
      height: liveRect.height
    };
  }

  private canHeroPopToOrb(): boolean {
    if (this.heroMode !== STORY_HERO_MODE_ORB || this.heroSource === null || !HeroTransition.isEnabled() || this.ownStackIndex !== 0) {
      return false;
    }
    const curW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
    const curH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    if (Math.abs(curW - this.heroSource.winW) > 6 || Math.abs(curH - this.heroSource.winH) > 6) {
      return false;
    }
    return true;
  }

  private canHeroPopToCard(): boolean {
    const cur: VideoCardItem | null = this.currentItem();
    const curKey: string = cur !== null ? storyResolveHeroEntryMatchKey(cur.bvid, cur.aid, cur.roomId) : '';
    const curW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
    const curH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    const cardHeroOn: boolean = shouldAllowPlayerCoverHeroTransition(
      storyShouldUseCardHeroTransition(
        HeroTransition.isEnabled(),
        PrefsStore.settings().storyCardHeroTransition
      ),
      this.playerShowCover
    );
    return storyCanHeroPopToCard(
      this.heroMode,
      this.heroCardSource,
      cardHeroOn,
      this.currentIndex,
      this.heroEntrySeedIdx,
      curKey,
      curW,
      curH
    );
  }

  private canHeroPop(): boolean {
    return this.heroMode === STORY_HERO_MODE_CARD ? this.canHeroPopToCard() : this.canHeroPopToOrb();
  }

  private currentStoryCover(): string {
    if (this.currentIndex >= 0 && this.currentIndex < this.items.length) {
      return this.items[this.currentIndex].cover;
    }
    return '';
  }

  private prepareHeroPopVisualsSyncFallback(): void {
    this.releaseHeroPopSnap();
    const active: StoryPlayerSlot | null = this.activeSlot();
    const hasCover: boolean = this.currentStoryCover().length > 0;
    const highResOrHdr: boolean = active !== null && (active.isHdr || Math.max(active.videoW, active.videoH) > 1280);
    if (active !== null && active.surfaceId !== '' && active.firstFrameReady && (!hasCover || !highResOrHdr)) {
      try {
        this.heroPopSnap = image.createPixelMapFromSurfaceSync(active.surfaceId);
      } catch (_e) {
        this.heroPopSnap = null;
      }
    }
    this.heroPopFrozen = true;
  }

  private prepareHeroPopVisualsAsync(onDone: () => void): void {
    this.releaseHeroPopSnap();
    const active: StoryPlayerSlot | null = this.activeSlot();
    const hasCover: boolean = this.currentStoryCover().length > 0;
    if (active === null || active.surfaceId === '' || !active.firstFrameReady || (active.isHdr && hasCover)) {
      this.heroPopFrozen = true;
      onDone();
      return;
    }
    const snapSeq: number = ++this.heroPopSnapSeq;
    const snapSid: string = active.surfaceId;
    let settled: boolean = false;
    let deadlineTimer: number = -1;
    const finish = (pm: image.PixelMap | null): void => {
      if (settled) {
        if (pm !== null) {
          try {
            void pm.release();
          } catch (_e) {
          }
        }
        return;
      }
      settled = true;
      if (deadlineTimer >= 0) {
        clearTimeout(deadlineTimer);
        deadlineTimer = -1;
      }
      if (this.pageDisposed || this.heroPopSnapSeq !== snapSeq) {
        if (pm !== null) {
          try {
            void pm.release();
          } catch (_e) {
          }
        }
        return;
      }
      this.heroPopSnap = pm;
      this.heroPopFrozen = true;
      onDone();
    };
    deadlineTimer = setTimeout(() => {
      deadlineTimer = -1;
      finish(null);
    }, 42);
    try {
      image.createPixelMapFromSurface(snapSid).then((pm: image.PixelMap) => {
        if (settled || this.pageDisposed || this.heroPopSnapSeq !== snapSeq) {
          try {
            void pm.release();
          } catch (_e) {
          }
          return;
        }
        let maxSide: number = 0;
        try {
          const info: image.ImageInfo = pm.getImageInfoSync();
          maxSide = Math.max(info.size.width, info.size.height);
        } catch (_e) {
          maxSide = 0;
        }
        if (maxSide > 720) {
          const ratio: number = 720 / maxSide;
          pm.scale(ratio, ratio).then(() => {
            finish(pm);
          }).catch(() => {
            finish(pm);
          });
          return;
        }
        finish(pm);
      }).catch(() => {
        finish(null);
      });
    } catch (_e) {
      finish(null);
    }
  }

  private cleanupDeferredStoryPopSideEffects(deferDiskAndRelease: boolean = true): void {
    Motion.endTransitionPriority('story_pop');
    if (!this.popCommitted || this.storyPopCleanupDone) {
      return;
    }
    this.storyPopCleanupDone = true;
    this.storyPopDeferTeardown = false;
    this.releaseHeroPopSnap();
    if (this.navDestId !== '' || this.heroHandlerObj !== null) {
      HeroTransition.unregisterStory(this.navDestId, this.heroHandlerObj);
    }
    SafeArea.leaveImmersiveBars(this.immersiveBarToken);
    SafeArea.leaveStoryOrientationScope(this.storyOrientToken);
    SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
    SafeArea.leaveWideGamut(this.wideGamutToken);
    SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
    this.releaseAllSlots(deferDiskAndRelease);
    if (deferDiskAndRelease) {
      setTimeout(() => {
        PrefsStore.flushLocalHistoryNow();
        PrefsStore.flushRecentSeenImmediate();
      }, 32);
    } else {
      PrefsStore.flushLocalHistoryNow();
      PrefsStore.flushRecentSeenImmediate();
    }
  }

  /** 统一标记 Story 返回退场延迟释放态（供顶栏返回、键盘返回与系统侧滑返回三端共用，零首帧窗口 IPC） */
  private armStoryPopDeferOnLeave(unlockScreen: boolean): void {
    this.publishReturnProgressToPlayerIfNeeded();
    this.popCommitted = true;
    this.storyPopDeferTeardown = true;
    this.storyPopCleanupDone = false;
    this.pageActive = false;
    Motion.beginTransitionPriority('story_pop', 760);
    if (unlockScreen) {
      this.setStoryScreenLocked(false, false);
    }
    this.clearPendingNextPrefetch();
  }

  private triggerPopWithVisualPrep(hadPushInFlight: boolean, skipSilence: boolean = false): void {
    this.storyPopDeferTeardown = true;
    this.storyPopCleanupDone = false;
    Motion.beginTransitionPriority('story_pop', 760);
    const commitPop = (): void => {
      if (this.pageDisposed) {
        return;
      }
      if (!skipSilence) {
        this.silenceAllSlots(true, true);
      }
      if (hadPushInFlight) {
        this.heroDeferredPopTimer = setTimeout(() => {
          this.heroDeferredPopTimer = -1;
          if (!this.pageDisposed) {
            this.stack.pop();
          }
        }, 24);
      } else {
        this.stack.pop();
      }
    };
    if (this.canHeroPopToCard()) {
      const active: StoryPlayerSlot | null = this.activeSlot();
      const snapPolicy: HeroPopSurfaceSnapPolicy = resolveHeroPopSurfaceSnapPolicy(
        false,
        active !== null && active.firstFrameReady,
        false,
        active !== null && active.surfaceId !== ''
      );
      if (snapPolicy.shouldCapture) {
        this.prepareHeroPopVisualsAsync(commitPop);
      } else {
        this.releaseHeroPopSnap();
        this.heroPopFrozen = true;
        commitPop();
      }
      return;
    }
    if (this.canHeroPopToOrb()) {
      this.prepareHeroPopVisualsAsync(commitPop);
      return;
    }
    commitPop();
  }

  private armHeroPushIfAvailable(): void {
    this.heroMode = STORY_HERO_MODE_NONE;
    this.heroSource = null;
    this.heroCardSource = null;
    this.heroPushSurfaceDeferred = false;
    this.heroPushLanded = false;
    this.heroFly.reset();
    this.heroShellOpacity = 1;
    this.heroPopFrozen = false;
    this.popCommitted = false;
    const hasInitialItems: boolean = this.param.initialItems !== undefined && this.param.initialItems.length > 0;
    if (!HeroTransition.isEnabled()) {
      HeroTransition.clearPendingStorySource();
      HeroTransition.clearPendingPlayerSource();
      return;
    }
    if (hasInitialItems) {
      HeroTransition.clearPendingStorySource();
      if (!shouldAllowPlayerCoverHeroTransition(storyShouldUseCardHeroTransition(HeroTransition.isEnabled(), PrefsStore.settings().storyCardHeroTransition), this.playerShowCover)) {
        HeroTransition.clearPendingPlayerSource();
        DiagLog.record('HERO', 'story_card_arm skipped_by_pref');
        return;
      }
      const initList: VideoCardItem[] = this.param.initialItems!;
      const startIdx: number = this.param.startIndex !== undefined
        ? Math.max(0, Math.min(initList.length - 1, this.param.startIndex))
        : 0;
      const first: VideoCardItem = initList[startIdx];
      const matchKey: string = storyResolveHeroEntryMatchKey(first.bvid, first.aid, first.roomId);
      const cardSnap: HeroSourceSnapshot | null = HeroTransition.consumePendingPlayerSource(matchKey);
      if (cardSnap === null) {
        DiagLog.record('HERO', 'story_card_arm miss key=' + matchKey);
        return;
      }
      this.heroMode = STORY_HERO_MODE_CARD;
      this.heroCardSource = cardSnap;
      const winW: number = this.winWidthVp > 100 ? this.winWidthVp : cardSnap.winW;
      const winH: number = this.winHeightVp > 100 ? this.winHeightVp : cardSnap.winH;
      const dstRect: HeroRectVp = this.computeCardHeroStageRect(first, winW, winH, cardSnap.rect);
      const plan: StoryCardFlyerPlan = storyComputeCardFlyerPlan(cardSnap.rect, cardSnap.radiusVp, dstRect);
      const coverSrc: string = this.resolvedSlideCover(first);
      this.resetHeroShellFullWindow(winW, winH, 0, 0, 1.0);
      this.heroFly.armCardPushStart(coverSrc, cardSnap.rect, dstRect, plan, COVER_MEMORY_READY.has(coverSrc));
      this.heroPushSurfaceDeferred = true;
      this.heroPushStarted = false;
      this.heroPushRunning = false;
      this.heroActive = true;
      HeroTransition.registerPendingStory(this.ensureHeroHandler());
      DiagLog.record('HERO', 'story_card_arm ok key=' + matchKey + ' morph=' + (plan.useBoxMorph ? '1' : '0'));

      this.clearHeroTimers();
      this.heroGuardTimer = setTimeout(() => {
        this.heroGuardTimer = -1;
        if (!this.heroPushStarted && this.heroActive) {
          this.settleHeroImmediate();
        }
      }, 520);
      return;
    }
    HeroTransition.clearPendingPlayerSource();
    const snap: HeroSearchSnapshot | null = HeroTransition.consumePendingStorySource();
    if (snap === null) {
      return;
    }
    this.heroMode = STORY_HERO_MODE_ORB;
    this.heroSource = snap;
    const winW: number = this.winWidthVp > 100 ? this.winWidthVp : snap.winW;
    const winH: number = this.winHeightVp > 100 ? this.winHeightVp : snap.winH;
    this.heroWinW = winW;
    this.heroWinH = winH;
    this.heroBoxW = snap.rect.width;
    this.heroBoxH = snap.rect.height;
    this.heroTx = snap.rect.left;
    this.heroTy = snap.rect.top;
    this.heroRadius = snap.radiusVp;
    this.heroRimOpacity = 1;
    this.heroShellOpacity = 1;
    this.heroScrimAlpha = 0;
    this.heroContentOpacity = 0;
    this.heroContentScale = 0.9;
    this.heroOrbIconOpacity = 1;
    this.heroPushStarted = false;
    this.heroPushRunning = false;
    this.heroActive = true;
    HeroTransition.registerPendingStory(this.ensureHeroHandler());
    DiagLog.record('HERO', 'story_arm ok');

    this.clearHeroTimers();
    this.heroGuardTimer = setTimeout(() => {
      this.heroGuardTimer = -1;
      if (!this.heroPushStarted && this.heroActive) {
        this.settleHeroImmediate();
      }
    }, 520);
  }

  private ensureHeroHandler(): HeroPlayerHandler {
    if (this.heroHandlerObj !== null) {
      return this.heroHandlerObj;
    }
    const handler: HeroPlayerHandler = {
      canPush: (): boolean => {
        if (this.heroMode === STORY_HERO_MODE_CARD) {
          return this.heroCardSource !== null &&
            shouldAllowPlayerCoverHeroTransition(
              storyShouldUseCardHeroTransition(HeroTransition.isEnabled(), PrefsStore.settings().storyCardHeroTransition),
              this.playerShowCover
            ) &&
            !this.heroPushStarted;
        }
        return this.heroSource !== null && HeroTransition.isEnabled() && !this.heroPushStarted;
      },
      runPush: (proxy: NavigationTransitionProxy): void => {
        this.heroPushStarted = true;
        this.heroPushRunning = true;
        this.clearHeroTimers();
        const winW: number = this.rootBoxW > 100 ? this.rootBoxW : (this.winWidthVp > 100 ? this.winWidthVp : this.heroWinW);
        const winH: number = this.rootBoxH > 100 ? this.rootBoxH : (this.winHeightVp > 100 ? this.winHeightVp : this.heroWinH);
        this.heroWinW = winW;
        this.heroWinH = winH;
        this.heroActive = true;
        const isCardMode: boolean = this.heroMode === STORY_HERO_MODE_CARD;
        DiagLog.record('HERO', isCardMode ? 'story_card_push start' : 'story_push start');

        let finished: boolean = false;
        const done = (): void => {
          if (finished || this.heroPushDoneFn !== done) {
            return;
          }
          finished = true;
          this.heroPushDoneFn = null;
          HeroTransition.endNavTransition(done);
          this.settleHeroImmediate();
          DiagLog.record('HERO', isCardMode ? 'story_card_push done' : 'story_push done');
          try {
            proxy.finishTransition();
          } catch (_e) {
          }
        };
        this.heroPushDoneFn = done;
        HeroTransition.beginNavTransition('push', done);

        if (isCardMode) {
          const cardSnap: HeroSourceSnapshot | null = this.heroCardSource;
          if (cardSnap === null) {
            done();
            return;
          }
          const curItem: VideoCardItem | null = this.currentItem();
          const dstRect: HeroRectVp = this.computeCardHeroStageRect(curItem, winW, winH, cardSnap.rect);
          this.heroBoxW = winW;
          this.heroBoxH = winH;
          this.heroFly.active = true;
          this.heroFly.revealing = false;
          this.heroPushLanded = false;
          HeroTransition.setSourceNodeHidden(cardSnap.nodeId, true);
          const pushDurMs: number = HeroTransition.playerOpenDuration();
          const darkBarDelayMs: number = Math.max(32, Math.round(pushDurMs * 0.40));
          this.scheduleHeroPhaseTimer(darkBarDelayMs, () => {
            if (!this.pageDisposed && !this.popCommitted) {
              SafeArea.enterDarkSurface(this.darkBarToken);
            }
          });
          const handoff: HeroPushHandoffSpec = resolveHeroPushHandoffSpec(
            Motion.currentAnimSpeed(),
            AppStorage.get<string>('motionMode')
          );
          this.heroPushRevealFadeMs = handoff.flyRevealFadeMs;
          const fallbackMs: number = runStoryCardPushAnim(this.getUIContext(), this.heroFly, dstRect, {
            setScrim: (a: number) => { this.heroScrimAlpha = a; },
            revealContent: () => { this.heroContentOpacity = 1; this.heroContentScale = 1; },
            onDone: () => { done(); }
          });
          if (!finished) {
            this.heroSurfaceMountTimer = setTimeout(() => {
              this.heroSurfaceMountTimer = -1;
              if (this.pageDisposed || this.popCommitted || this.heroPopFrozen || !this.heroPushRunning) {
                return;
              }
              if (this.heroPushSurfaceDeferred) {
                this.heroPushSurfaceDeferred = false;
              }
            }, handoff.surfaceMountDelayMs);
            this.heroEarlyRevealTimer = setTimeout(() => {
              this.heroEarlyRevealTimer = -1;
              if (this.pageDisposed || this.popCommitted || !this.heroPushRunning) {
                return;
              }
              this.heroPushLanded = true;
              this.tryTriggerStoryCardHeroEarlyReveal();
            }, handoff.earlyRevealMinMs);
            if (Motion.isFlagship()) {
              this.heroVisualSettleTimer = setTimeout(() => {
                this.heroVisualSettleTimer = -1;
                if (this.pageDisposed || this.popCommitted || !this.heroPushRunning || this.heroFly.revealing) {
                  return;
                }
                this.heroPushLanded = true;
                this.beginStoryCardHeroReveal(Math.min(60, handoff.flyRevealFadeMs));
              }, handoff.visualSettleMs);
            }
            this.heroFallbackTimer = setTimeout(() => {
              this.heroFallbackTimer = -1;
              done();
            }, fallbackMs);
          }
          return;
        }

        const orbFallbackMs: number = runStoryOrbPushAnim(this.getUIContext(), {
          expandBox: () => { this.heroTx = 0; this.heroTy = 0; this.heroBoxW = winW; this.heroBoxH = winH; this.heroRadius = 0; },
          fadeChrome: () => { this.heroScrimAlpha = 0.45; this.heroOrbIconOpacity = 0; this.heroRimOpacity = 0; },
          revealContent: () => { this.heroContentOpacity = 1; this.heroContentScale = 1; },
          onDone: () => { done(); }
        });
        if (!finished) {
          this.heroFallbackTimer = setTimeout(() => {
            this.heroFallbackTimer = -1;
            done();
          }, orbFallbackMs);
        }
      },
      onPushEnded: (): void => {
        if (this.heroPushDoneFn !== null) {
          HeroTransition.endNavTransition(this.heroPushDoneFn);
          this.heroPushDoneFn = null;
        }
        if (!this.popCommitted) {
          this.settleHeroImmediate();
        } else {
          this.heroPushRunning = false;
        }
      },
      canPop: (): boolean => {
        return this.canHeroPop();
      },
      runPop: (proxy: NavigationTransitionProxy): void => {
        if (this.heroPushRunning) {
          this.finishActiveHeroPushIfAny();
        }
        this.clearHeroTimers();
        const isCardMode: boolean = this.heroMode === STORY_HERO_MODE_CARD;
        if (!this.heroPopFrozen) {
          if (isCardMode && this.currentResolvedStoryCover() !== '') {
            this.heroPopFrozen = true;
          } else {
            this.prepareHeroPopVisualsSyncFallback();
          }
        }
        DiagLog.record('HERO', isCardMode ? 'story_card_pop start' : 'story_pop start');
        let finished: boolean = false;
        const done = (): void => {
          if (finished || this.heroPopDoneFn !== done) {
            return;
          }
          finished = true;
          this.heroPopDoneFn = null;
          HeroTransition.endNavTransition(done);
          this.clearHeroTimers();
          DiagLog.record('HERO', isCardMode ? 'story_card_pop done' : 'story_pop done');
          try {
            proxy.finishTransition();
          } catch (_e) {
          }
        };
        this.heroPopDoneFn = done;
        HeroTransition.beginNavTransition('pop', done);

        if (isCardMode) {
          const cardSnap: HeroSourceSnapshot | null = this.heroCardSource;
          if (cardSnap === null) {
            done();
            return;
          }
          const winW: number = this.rootBoxW > 100 ? this.rootBoxW : (this.winWidthVp > 100 ? this.winWidthVp : cardSnap.winW);
          const winH: number = this.rootBoxH > 100 ? this.rootBoxH : (this.winHeightVp > 100 ? this.winHeightVp : cardSnap.winH);
          const liveRect: HeroRectVp | null = HeroTransition.measureRectById(this.getUIContext(), cardSnap.nodeId, true);
          const targetRect: HeroRectVp = liveRect !== null ? liveRect : cardSnap.rect;
          const targetRadius: number = cardSnap.radiusVp;
          const curItem: VideoCardItem | null = this.currentItem();
          const startRect: HeroRectVp = this.computeCardHeroStageRect(curItem, winW, winH, targetRect);
          const plan: StoryCardFlyerPlan = storyComputeCardFlyerPlan(targetRect, targetRadius, startRect);
          const coverSrc: string = this.currentResolvedStoryCover();
          const closeDurMs: number = HeroTransition.playerCloseDuration(false);
          const hasLiveSnap: boolean = this.heroPopSnap !== null;
          const dims: number[] = curItem !== null ? this.slideEffectiveDims(curItem, this.slotVisualRev) : [0, 0];
          const snapFit: ImageFit = resolvePlayerHeroPopSnapFit(
            dims[0], dims[1], startRect.width, startRect.height, plan.fit, false
          );
          HeroTransition.setSourceNodeHidden(cardSnap.nodeId, true);

          this.flushStartFrame(() => {
            HeroTransition.applyActiveUnderlayScale(0.972);
            this.resetHeroShellFullWindow(winW, winH, 0.26, 1, 1);
            this.heroFly.armCardPopStart(coverSrc, startRect, plan, COVER_MEMORY_READY.has(coverSrc), hasLiveSnap, snapFit);
            this.heroActive = true;
          });

          this.scheduleHeroPhaseTimer(Math.max(0, Math.round(closeDurMs * 0.85)), () => {
            HeroTransition.clearHiddenSourceNode();
          });
          this.scheduleHeroPhaseTimer(Math.max(28, Math.round(closeDurMs * 0.36)), () => {
            if (!this.pageDisposed && this.popCommitted) {
              SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
            }
          });

          const fallbackMs: number = runStoryCardPopAnim(this.getUIContext(), this.heroFly, targetRect, targetRadius, plan, {
            setScrim: (a: number) => { this.heroScrimAlpha = a; },
            hideContent: () => { this.heroContentOpacity = 0; this.heroContentScale = 1; },
            onDone: () => { done(); }
          }, hasLiveSnap);
          if (!finished) {
            if (Motion.isFlagship()) {
              this.heroVisualSettleTimer = setTimeout(() => {
                this.heroVisualSettleTimer = -1;
                done();
              }, resolveStoryCardPopVisualSettleMs(closeDurMs));
            }
            this.heroFallbackTimer = setTimeout(() => {
              this.heroFallbackTimer = -1;
              done();
            }, fallbackMs);
          }
          return;
        }

        const snap: HeroSearchSnapshot | null = this.heroSource;
        if (snap === null) {
          done();
          return;
        }
        const winW: number = this.rootBoxW > 100 ? this.rootBoxW : (this.winWidthVp > 100 ? this.winWidthVp : snap.winW);
        const winH: number = this.rootBoxH > 100 ? this.rootBoxH : (this.winHeightVp > 100 ? this.winHeightVp : snap.winH);
        const targetRect: HeroRectVp = this.resolvePopTargetRect(snap, winW);
        const targetMaxR: number = Math.min(targetRect.width, targetRect.height) * 0.5;
        const targetRadius: number = snap.radiusVp > 0 ? Math.min(snap.radiusVp, targetMaxR) : targetMaxR;

        this.resetHeroShellFullWindow(winW, winH, 0.45, 1, 1);
        this.heroActive = true;

        const orbPopFallbackMs: number = runStoryOrbPopAnim(this.getUIContext(), {
          collapseBox: () => {
            this.heroTx = targetRect.left;
            this.heroTy = targetRect.top;
            this.heroBoxW = targetRect.width;
            this.heroBoxH = targetRect.height;
            this.heroRadius = targetRadius;
            this.heroScrimAlpha = 0;
          },
          hideContent: () => { this.heroContentOpacity = 0; this.heroContentScale = 0.9; },
          showOrbChrome: () => { this.heroOrbIconOpacity = 1; this.heroRimOpacity = 1; },
          fadeShell: () => { this.heroShellOpacity = 0; },
          onDone: () => { done(); }
        });
        if (!finished) {
          this.heroFallbackTimer = setTimeout(() => {
            this.heroFallbackTimer = -1;
            done();
          }, orbPopFallbackMs);
        }
      },
      onPopEnded: (ok?: boolean): void => {
        if (this.heroPopDoneFn !== null) {
          HeroTransition.endNavTransition(this.heroPopDoneFn);
          this.heroPopDoneFn = null;
        }
        this.clearHeroTimers();
        HeroTransition.clearHiddenSourceNode();
        HeroTransition.resetActiveUnderlay();
        if (ok === false && this.isStillTopDestination() && !this.pageDisposed) {
          SafeArea.enterDarkSurface(this.darkBarToken);
          this.popCommitted = false;
          this.storyPopDeferTeardown = false;
          this.storyPopCleanupDone = false;
          this.heroPopFrozen = false;
          this.pageActive = true;
          this.releaseHeroPopSnap();
          this.settleHeroImmediate();
          return;
        }
        this.heroShellOpacity = 0;
        this.heroContentOpacity = 0;
        this.heroScrimAlpha = 0;
        this.heroFly.opacity = 0;
        this.heroFly.active = false;
        if (this.popCommitted) {
          this.cleanupDeferredStoryPopSideEffects(true);
        }
      }
    };
    this.heroHandlerObj = handler;
    return handler;
  }

  private registerHeroHandlers(destId: string): void {
    HeroTransition.registerStory(destId, this.ensureHeroHandler());
  }

  aboutToAppear(): void {
    this.pageDisposed = false;
    const initWinW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
    const initWinH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    if (!this.stageMeasured) {
      this.stageW = initWinW;
      this.stageH = initWinH;
    }
    this.armHeroPushIfAvailable();
    if (InAppPipManager.isActive()) {
      InAppPipManager.close();
    }
    AudioPlayerManager.shared().pauseForVideoPlayerEntry();
    if (this.param.fromPlayerDetail !== true) {
      AvPlayerController.silenceActiveOwnerOnNewPlayerEntry(null);
    }
    if (!this.heroActive || this.heroMode !== STORY_HERO_MODE_CARD) {
      SafeArea.enterDarkSurface(this.darkBarToken);
    }
    SafeArea.enterStoryOrientationScope(this.storyOrientToken);
    this.syncKeepScreenOnState(true);
    this.sleepStopUnsub = SleepTimerManager.shared().registerStopHandler('story_' + this.keepScreenOnToken, () => {
      if (this.pageDisposed) {
        return;
      }
      const active: StoryPlayerSlot | undefined = this.slots.get(this.activeSlotId);
      if (active !== undefined) {
        active.wantPlay = false;
        active.ctrl.pause();
        active.loadState = 'paused';
      }
      this.isPlaying = false;
      this.isBuffering = false;
      this.syncKeepScreenOnState(false);
    });
    this.mediaCtrl.scheduleWarmup(260);
    this.storyDanmakuOn = PrefsStore.settings().storyDanmakuOn;
    this.subCtrl.initFromPrefs();
    this.sponsorCtrl.initFromPrefs();
    this.syncDanmakuFromPrefs();
    this.colorCapUnsub = subscribeColorCapabilityChange(() => {
      if (!this.pageDisposed) {
        this.syncActiveColorState();
      }
    });
    this.syncActiveColorState();
    this.commentCtrl.sortMode = PrefsStore.settings().defaultCommentSort === 2 ? 2 : 3;
    this.commentSheetExpanded = this.resolveRememberedStoryCommentExpanded();
    // 提前预热全局 AVPlayer 热池与本机 MPD 服务，削减首条与第二条冷启耗时
    AvPlayerController.warmPool();
    BiliFeedApi.beginNewStorySession();
    this.storySessionPage = 0;
    this.storyEntrySeedAid = 0;
    this.storyEntrySeedCid = 0;
    this.storyEntrySeedBvid = '';
    this.storyEntrySeedTrackId = '';
    this.entryPlayerBvid = '';
    this.returnBridgePublished = false;
    this.startedWithInitialItems = false;
    this.furthestVisitedIndex = 0;
    this.deferredLoadMore = false;
    this.pendingAutoAdvanceOnAppend = false;
    this.lastCompletedHeartbeatId = '';
    this.lastLocalHistoryKey = '';
    this.lastPeriodicHeartbeatKey = '';
    this.lastPeriodicHeartbeatSec = 0;
    this.lastCloudHeartbeatKey = '';
    this.lastCloudHeartbeatSec = -1;
    this.lastCloudHeartbeatTsMs = 0;
    this.handedOffToDetailItemId = '';
    this.lentToPlayerItemId = '';
    this.lentToPlayerLastPosMs = 0;
    this.pendingInitialResumeMs = 0;
    this.pendingInitialResumeItemId = '';

    if (this.param.initialItems !== undefined && this.param.initialItems.length > 0) {
      this.startedWithInitialItems = true;
      const initRes: StoryDedupInitialResult<VideoCardItem> = storyDeduplicateInitialItems<VideoCardItem>(
        this.param.initialItems,
        this.param.startIndex !== undefined ? this.param.startIndex : 0,
        (it: VideoCardItem) => BiliFeedApi.canonicalVideoKey(it)
      );
      if (initRes.items.length === 0) {
        void this.loadMoreFeed(0, '', false);
        return;
      }
      const initList: VideoCardItem[] = initRes.items;
      const startIdx: number = initRes.startIdx;
      this.heroEntrySeedIdx = startIdx;
      this.initialIndex = startIdx;
      this.currentIndex = startIdx;
      this.furthestVisitedIndex = startIdx;
      this.dataSource.setInitial(initList);
      this.items = initList;
      const first: VideoCardItem = initList[startIdx];
      this.pendingInitialResumeMs = this.resolveStoryInitialResumeMs(first, this.param.initialResumeMs);
      this.pendingInitialResumeItemId = this.pendingInitialResumeMs > 0 ? first.id : '';
      if (this.pendingInitialResumeMs > 0) {
        this.currentMs = this.pendingInitialResumeMs;
      }
      this.markStoryItemSeen(first);
      if (first.width !== undefined && first.width > 0 && first.height !== undefined && first.height > 0) {
        this.videoW = first.width;
        this.videoH = first.height;
        this.syncActiveColorState();
      }
      // 进页瞬间不等 XComponent 挂载即启动首条 playurl + 首段 RAM 预热；若首条缺少作者头像/播放量或评论/收藏计数，顺带并发补齐
      const firstBv: string = this.resolveItemBvid(first);
      this.storyEntrySeedAid = first.aid;
      this.storyEntrySeedCid = first.cid;
      this.storyEntrySeedBvid = firstBv;
      this.storyEntrySeedTrackId = first.trackId !== undefined ? first.trackId : '';
      this.entryPlayerBvid = firstBv;
      const needFirstMeta: boolean = storyShouldPreloadFirstSlideMeta(first, this.actionCounts.needsDetailMeta(first));
      if (firstBv !== '') {
        const warmFirst: WarmVideoEntry | null = PlayPreloadCache.warmVideo(
          firstBv,
          first.cid,
          this.resolveStoryQuality(),
          needFirstMeta,
          true
        );
        if (needFirstMeta) {
          this.ensureSlideMeta(first, warmFirst !== null ? warmFirst.detailTask : null);
        }
      } else if (needFirstMeta) {
        this.ensureSlideMeta(first);
      }
      this.syncSlideRelation(first);
      if (firstBv !== '' && first.cid > 0) {
        this.onlineCtrl.resetForSlide(firstBv, first.cid);
        this.onlineCtrl.loadForActive(firstBv, first.cid);
      }
      // 传入单条竖屏视频时立即异步补齐后续 Story 流，确保立刻可上滑连刷并触发下一条预加载
      if (initList.length < 4) {
        void this.loadMoreFeed(first.aid, firstBv, true);
      }
    } else {
      const authId: string = BiliFeedApi.currentAuthIdentity();
      const watchedSet: Set<string> = PrefsStore.getWatchedKeys(authId);
      const restored: StoryContinuationSnapshot | null = StoryContinuationStore.shared.claim(
        authId,
        (it: VideoCardItem): boolean => {
          const k: string = BiliFeedApi.canonicalVideoKey(it);
          return watchedSet.has(k) ||
            PrefsStore.isDislikedVideo(it) ||
            (it.ownerMid > 0 && PrefsStore.isBlockedUp(it.ownerMid));
        }
      );
      if (restored !== null && restored.items.length > 0) {
        BiliFeedApi.restoreStoryCursorHints(restored.lastTrackId, restored.lastAnchorAid);
        this.storyFeedSourceLabel = '续接未看竖屏流';
        this.heroEntrySeedIdx = 0;
        this.initialIndex = 0;
        this.currentIndex = 0;
        this.furthestVisitedIndex = 0;
        this.dataSource.setInitial(restored.items);
        this.items = restored.items;
        const first: VideoCardItem = restored.items[0];
        this.markStoryItemSeen(first);
        this.pendingInitialResumeMs = this.resolveStoryInitialResumeMs(first, undefined);
        this.pendingInitialResumeItemId = this.pendingInitialResumeMs > 0 ? first.id : '';
        if (this.pendingInitialResumeMs > 0) {
          this.currentMs = this.pendingInitialResumeMs;
        }
        if (first.width !== undefined && first.width > 0 && first.height !== undefined && first.height > 0) {
          this.videoW = first.width;
          this.videoH = first.height;
          this.syncActiveColorState();
        }
        const firstBv: string = this.resolveItemBvid(first);
        const needFirstMeta: boolean = storyShouldPreloadFirstSlideMeta(first, this.actionCounts.needsDetailMeta(first));
        if (firstBv !== '') {
          const warmRestored: WarmVideoEntry | null = PlayPreloadCache.warmVideo(
            firstBv,
            first.cid,
            this.resolveStoryQuality(),
            needFirstMeta,
            true
          );
          if (needFirstMeta) {
            this.ensureSlideMeta(first, warmRestored !== null ? warmRestored.detailTask : null);
          }
        } else if (needFirstMeta) {
          this.ensureSlideMeta(first);
        }
        this.syncSlideRelation(first);
        if (firstBv !== '' && first.cid > 0) {
          this.onlineCtrl.resetForSlide(firstBv, first.cid);
          this.onlineCtrl.loadForActive(firstBv, first.cid);
        }
        if (restored.items.length < 4) {
          void this.loadMoreFeed(0, '', false);
        }
      } else {
        void this.loadMoreFeed(0, '', false);
      }
    }
  }

  private syncStorySeekPreviewFrame(ms: number): void {
    const cur: VideoCardItem | null = this.currentItem();
    if (cur === null) {
      return;
    }
    const bv: string = this.resolveItemBvid(cur);
    const activeSlotNow: StoryPlayerSlot | null = this.activeSlot();
    const cid: number = (activeSlotNow !== null && activeSlotNow.cid > 0)
      ? activeSlotNow.cid
      : (this.currentCid > 0 ? this.currentCid : cur.cid);
    this.shotCtrl.syncAtMs(
      ms,
      bv,
      cid,
      (): boolean => this.isSeeking || this.isPanSeeking,
      (): number => this.seekPreviewMs
    );
  }

  private storySeekTrackBounds(): SeekPreviewTrackBounds {
    const metrics: StoryControlMetrics = this.storyCtrlMetrics();
    return computeStorySeekPreviewTrack({
      stageW: this.storyViewportWidth(),
      bottomInset: this.bottomInset,
      compactViewport: this.isCompactStoryViewport(),
      ultraShortViewport: this.isUltraShortStoryViewport(),
      botRowHeight: metrics.botRowHeight,
      sendDmWidthVp: metrics.sendDmTabsW,
      timeTextWidthVp: this.durationMs >= 3600000 ? 54 : 42,
      pureImmersive: this.pureImmersiveMode,
      hideProgressBar: this.hidePlayerProgressBar
    });
  }

  aboutToDisappear(): void {
    this.coinSheetOpen = false;
    this.flushStoryFavSelectionOnDismiss();
    this.shareSheetOpen = false;
    this.shareTarget = EMPTY_VIDEO_SHARE_TARGET;
    KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
    this.reportActiveStoryHeartbeat(false, false);
    if (!this.startedWithInitialItems && this.items.length > 0) {
      StoryContinuationStore.shared.save(
        BiliFeedApi.currentAuthIdentity(),
        this.items,
        Math.max(this.furthestVisitedIndex, this.currentIndex),
        BiliFeedApi.getStoryLastTrackId(),
        BiliFeedApi.getStoryLastSeedAid()
      );
    }
    if (!this.storyPopCleanupDone) {
      PrefsStore.flushLocalHistoryNow();
      PrefsStore.flushRecentSeenImmediate();
    }
    AppStorage.setOrCreate('activeContinuePlay', undefined);
    this.pageActive = false;
    this.pageDisposed = true;
    this.sponsorFadeHost.dispose();
    this.bgListenCtrl.reset();
    if (this.sleepStopUnsub !== null) {
      this.sleepStopUnsub();
      this.sleepStopUnsub = null;
    }
    this.pageTrans.unbind();
    Motion.endTransitionPriority('story_swiper');
    Motion.endTransitionPriority('story_comment_sheet');
    Motion.endTransitionPriority('story_comment_ime');
    Motion.endTransitionPriority('story_pop');
    this.commentStageTransitioning = false;
    this.storyPopDeferTeardown = false;
    this.capturingVideoFrame = false;
    this.clearCaptureSheetTimer();
    this.clearHeroTimers();
    this.releaseHeroPopSnap();
    if (this.navDestId !== '' || this.heroHandlerObj !== null) {
      HeroTransition.unregisterStory(this.navDestId, this.heroHandlerObj);
      this.navDestId = '';
      this.heroHandlerObj = null;
    }
    if (this.heroPushDoneFn !== null) {
      HeroTransition.endNavTransition(this.heroPushDoneFn);
      this.heroPushDoneFn = null;
    }
    if (this.heroPopDoneFn !== null) {
      HeroTransition.endNavTransition(this.heroPopDoneFn);
      this.heroPopDoneFn = null;
    }
    this.clearSingleTapTimer();
    this.clearLockHintTimer();
    this.commentHost.dispose();
    this.commentCtrl.dispose();
    this.subCtrl.dispose();
    this.sponsorCtrl.dispose();
    this.onlineCtrl.dispose();
    this.shotCtrl.dispose();
    this.gestureHud.disposeTimers();
    this.seekHaptics.reset();
    this.resetTwoFingerImmersiveState();
    this.mediaCtrl.release();
    this.colorCapUnsub();
    this.colorCapUnsub = () => {};
    this.clearStallWatchdog();
    this.clearPendingNextPrefetch();
    this.pendingAdvanceAfterDislikeIdx = -1;
    this.sessionSeq += 1;
    if (!this.storyPopCleanupDone) {
      SafeArea.leaveImmersiveBars(this.immersiveBarToken);
      SafeArea.leaveStoryOrientationScope(this.storyOrientToken);
      SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
      SafeArea.leaveWideGamut(this.wideGamutToken);
      SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
    }
    BiliDanmakuApi.clearSegmentCache();
    PlayerInstanceHandoff.clearPlayerToStory(true);
    this.releaseAllSlots(true);
  }

  private async loadMoreFeed(anchorAid: number, anchorBvid: string = '', blendRelated: boolean = false, retryCount: number = 0): Promise<void> {
    if (!this.pageActive) {
      return;
    }
    if (this.loadingFeed) {
      this.deferredLoadMore = true;
      return;
    }
    this.loadingFeed = true;
    this.deferredLoadMore = false;
    this.storySessionPage += 1;
    const reqPage: number = this.storySessionPage;
    const excludeKeys: Set<string> = new Set<string>();
    for (let i = 0; i < this.items.length; i++) {
      excludeKeys.add(BiliFeedApi.canonicalVideoKey(this.items[i]));
    }
    const res: FeedResult = await BiliFeedApi.fetchStoryFeed(
      anchorAid,
      anchorBvid,
      blendRelated,
      reqPage,
      excludeKeys,
      anchorAid > 0 ? this.storyEntrySeedCid : 0,
      anchorAid > 0 ? this.storyEntrySeedTrackId : ''
    );
    this.loadingFeed = false;
    if (res.sourceLabel !== undefined && res.sourceLabel !== '') {
      this.storyFeedSourceLabel = res.sourceLabel;
    }
    const nearQueueEnd: boolean = this.items.length === 0 || this.currentIndex >= this.items.length - 2;
    if (!this.pageActive || res.items.length === 0) {
      if (storyShouldRetryOnEmptyResponse(anchorAid, retryCount, this.pageActive, nearQueueEnd)) {
        this.storyEntrySeedAid = 0;
        this.storyEntrySeedCid = 0;
        this.storyEntrySeedBvid = '';
        this.storyEntrySeedTrackId = '';
        void this.loadMoreFeed(0, '', false, retryCount + 1);
      } else if (retryCount < 1 && storyShouldDrainDeferredLoadMore(this.pageActive, this.deferredLoadMore, this.currentIndex, this.items.length)) {
        this.deferredLoadMore = false;
        void this.loadMoreFeed(0, '', false, retryCount + 1);
      } else if (this.pendingAdvanceAfterDislikeIdx >= 0) {
        this.pendingAdvanceAfterDislikeIdx = -1;
        this.isBuffering = false;
      }
      return;
    }
    const added: VideoCardItem[] = storyPickFreshItems<VideoCardItem>(
      this.items,
      res.items,
      (it: VideoCardItem) => BiliFeedApi.canonicalVideoKey(it)
    ).filter((it: VideoCardItem) => !PrefsStore.isDislikedVideo(it) && !(it.ownerMid > 0 && PrefsStore.isBlockedUp(it.ownerMid)));
    // 入口锚点仅用于首批关联扩充（或新视频偏少时提前释放），避免后续翻页长期锁死在单视频小池
    const freshNum: number = res.freshCount !== undefined ? res.freshCount : added.length;
    if (storyShouldReleaseEntryAnchor(anchorAid, reqPage, added.length, freshNum)) {
      this.storyEntrySeedAid = 0;
      this.storyEntrySeedCid = 0;
      this.storyEntrySeedBvid = '';
      this.storyEntrySeedTrackId = '';
    }
    if (added.length === 0) {
      if (storyShouldRetryOnAllDuplicates(retryCount, this.pageActive)) {
        this.storyEntrySeedAid = 0;
        this.storyEntrySeedCid = 0;
        this.storyEntrySeedBvid = '';
        this.storyEntrySeedTrackId = '';
        void this.loadMoreFeed(0, '', false, retryCount + 1);
      } else {
        this.deferredLoadMore = false;
        if (this.pendingAdvanceAfterDislikeIdx >= 0) {
          this.pendingAdvanceAfterDislikeIdx = -1;
          this.isBuffering = false;
        }
      }
      return;
    }
    const wasEmpty: boolean = this.items.length === 0;
    if (wasEmpty) {
      this.markStoryItemSeen(added[0]);
      const firstBv: string = this.resolveItemBvid(added[0]);
      const needFirstMeta: boolean = storyShouldPreloadFirstSlideMeta(added[0], this.actionCounts.needsDetailMeta(added[0]));
      if (firstBv !== '') {
        const warmAdded: WarmVideoEntry | null = PlayPreloadCache.warmVideo(
          firstBv,
          added[0].cid,
          this.resolveStoryQuality(),
          needFirstMeta,
          true
        );
        if (needFirstMeta) {
          this.ensureSlideMeta(added[0], warmAdded !== null ? warmAdded.detailTask : null);
        }
      } else if (needFirstMeta) {
        this.ensureSlideMeta(added[0]);
      }
      this.syncSlideRelation(added[0]);
      this.heroEntrySeedIdx = 0;
      this.initialIndex = 0;
      this.currentIndex = 0;
      this.dataSource.setInitial(added);
      this.items = added;
      this.pendingInitialResumeMs = this.resolveStoryInitialResumeMs(added[0], undefined);
      this.pendingInitialResumeItemId = this.pendingInitialResumeMs > 0 ? added[0].id : '';
      if (this.pendingInitialResumeMs > 0) {
        this.currentMs = this.pendingInitialResumeMs;
      }
    } else {
      const prevLen: number = this.items.length;
      this.items = this.items.concat(added);
      // 增量追加仅触发 onDataAdd，保持当前正在播放的滑块与 XComponent 零闪烁，同时让 Swiper cachedCount(1) 挂载新下一条
      this.dataSource.appendItems(added);
      if (this.pendingAdvanceAfterDislikeIdx === this.currentIndex && this.pageActive && this.currentIndex + 1 < this.items.length) {
        const nextIdx: number = this.currentIndex + 1;
        this.pendingAdvanceAfterDislikeIdx = -1;
        this.pendingAutoAdvanceOnAppend = false;
        this.swiperCtrl.changeIndex(nextIdx, !this.appBackgrounded);
        if (this.appBackgrounded) { this.activateSlide(nextIdx, false); }
      } else if (this.pendingAutoAdvanceOnAppend && this.pageActive &&
        this.currentIndex >= prevLen - 1 && this.currentIndex + 1 < this.items.length) {
        this.pendingAutoAdvanceOnAppend = false;
        const nextIdx: number = this.currentIndex + 1;
        if (this.appBackgrounded) {
          this.swiperCtrl.changeIndex(nextIdx, false);
          this.activateSlide(nextIdx, false);
        } else {
          this.swiperCtrl.showNext();
        }
      } else {
        // 修复单条进页或滑到批末时：新数据补齐后立即为 currentIndex + 1 启动预加载
        const needPreload: boolean = storyNeedsPreloadAfterAppend(this.currentIndex, prevLen);
        if (needPreload && this.preloadWindowOpen) {
          this.preloadNextSlide(this.currentIndex);
        } else if (needPreload && this.firstFrameReady) {
          this.scheduleNextPreload(this.currentIndex, this.sessionSeq);
        }
      }
    }
    // 强去重过滤后若本批有效新条偏少且已接近列表末尾，或在途期间用户继续滑近末尾，自动补拉一轮常规流避免滑到底断流
    if (storyShouldTopUpFeed(this.pageActive, added.length, this.currentIndex, this.items.length, retryCount) ||
      (retryCount < 1 && storyShouldDrainDeferredLoadMore(this.pageActive, this.deferredLoadMore, this.currentIndex, this.items.length))) {
      this.deferredLoadMore = false;
      void this.loadMoreFeed(0, '', false, retryCount + 1);
    }
  }

  private currentItem(): VideoCardItem | null {
    if (this.currentIndex >= 0 && this.currentIndex < this.items.length) {
      return this.items[this.currentIndex];
    }
    return null;
  }

  private isLiked(item: VideoCardItem): boolean {
    const key: string = item.bvid !== '' ? item.bvid : String(item.aid);
    return this.likedIds.indexOf(key) >= 0;
  }

  private isFaved(item: VideoCardItem): boolean {
    const key: string = item.bvid !== '' ? item.bvid : String(item.aid);
    return this.favedIds.indexOf(key) >= 0;
  }

  private isSelfSlideOwner(item: VideoCardItem): boolean {
    const authTick: number = this.authRefreshTick;
    if (authTick < 0) {
      return false;
    }
    const selfMid: number = storyResolveCurrentUserMid();
    return selfMid > 0 && item.ownerMid > 0 && item.ownerMid === selfMid;
  }

  private canFollowSlideOwner(item: VideoCardItem, rev: number): boolean {
    if (rev < 0) {
      return false;
    }
    return item.ownerMid > 0 && !this.isSelfSlideOwner(item);
  }

  private isOwnerFollowed(mid: number): boolean {
    return mid > 0 && this.followedMids.indexOf(mid) >= 0;
  }

  private isFollowPending(mid: number): boolean {
    return mid > 0 && this.followPendingMids.indexOf(mid) >= 0;
  }

  private setOwnerFollowedLocal(mid: number, followed: boolean): void {
    if (mid <= 0) {
      return;
    }
    const has: boolean = this.followedMids.indexOf(mid) >= 0;
    if (followed && !has) {
      this.followedMids = this.followedMids.concat([mid]);
    } else if (!followed && has) {
      this.followedMids = this.followedMids.filter((m: number) => m !== mid);
    }
  }

  private setFollowPendingLocal(mid: number, pending: boolean): void {
    if (mid <= 0) {
      return;
    }
    const has: boolean = this.followPendingMids.indexOf(mid) >= 0;
    if (pending && !has) {
      this.followPendingMids = this.followPendingMids.concat([mid]);
    } else if (!pending && has) {
      this.followPendingMids = this.followPendingMids.filter((m: number) => m !== mid);
    }
  }

  private storyFavListMaxHeight(): number {
    const h: number = this.stageH > 100 ? this.stageH : 800;
    if (h < 460) {
      return Math.max(132, Math.round(h * 0.42));
    }
    return Math.max(220, Math.min(340, Math.round(h * 0.46)));
  }

  private resolveCurrentUserMid(): number { return storyResolveCurrentUserMid(); }

  private storyCoinSheetOpts(): SheetOptions {
    if (!this.coinSheetOpen && this.coinSheetOptsCache !== null) {
      return this.coinSheetOptsCache;
    }
    const target = this.coinTarget;
    this.coinSheetOptsCache = this.storyToolSheetOpts(() => {
      if (this.coinTarget === target) {
        this.coinSheetOpen = false;
        this.coinTarget = null;
      }
    }, false, '给 UP 主投币');
    return this.coinSheetOptsCache;
  }

  private async openStoryCoinSheet(item: VideoCardItem): Promise<void> {
    const bvid: string = this.resolveItemBvid(item);
    if (item.isLive || bvid === '' || this.currentItem()?.id !== item.id) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可投币');
      return;
    }
    const coins: StoryCoinState = this.actionCounts.coinsFor(bvid);
    if (coins.isPending() || this.likePendingKeys.has(item.bvid !== '' ? item.bvid : String(item.aid))) {
      Toast.info('操作处理中，请稍后再试');
      return;
    }
    // 完整的推荐卡可能未请求详情，仅在点开时按需补齐版权上限。
    if (coins.limit === 0) {
      const seq: number = this.sessionSeq;
      await this.fetchSlideDetailOnce(item, bvid);
      if (this.pageDisposed || seq !== this.sessionSeq || coins !== this.actionCounts.coinsFor(bvid)) {
        return;
      }
      if (coins.limit === 0) {
        Toast.err('暂时无法获取投币额度，请稍后重试');
        return;
      }
    }
    if (!this.pageActive || this.currentItem()?.id !== item.id || this.isAnyStorySheetOpen() ||
      this.screenLocked || this.pureImmersiveMode) {
      return;
    }
    Haptics.tap();
    this.coinTarget = item;
    this.coinSheetOpen = true;
  }

  private async confirmStoryCoin(requested: number, selectLike: boolean): Promise<void> {
    const item: VideoCardItem | null = this.coinTarget;
    if (!this.coinSheetOpen || !this.pageActive || item === null || this.currentItem()?.id !== item.id) {
      return;
    }
    this.coinSheetOpen = false;
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可投币');
      return;
    }
    if (this.coinAccount !== BiliHttp.authIdentityTag()) {
      return;
    }
    const bvid: string = this.resolveItemBvid(item);
    const coins: StoryCoinState = this.actionCounts.coinsFor(bvid);
    if (this.likePendingKeys.has(item.bvid !== '' ? item.bvid : String(item.aid))) {
      Toast.info('操作处理中，请稍后再试');
      return;
    }
    const count: number = coins.begin(requested);
    if (count === 0) {
      return;
    }
    Haptics.confirm();
    const account: string = this.coinAccount;
    const res: VideoActionResult = await BiliVideoApi.coinVideoDetailed(bvid, count, item.aid, selectLike)
      .catch((): VideoActionResult => {
        return { ok: false, code: -1, message: '网络异常，请稍后重试' };
      });
    coins.finish(res.ok, res.code);
    if (account !== BiliHttp.authIdentityTag() || !BiliHttp.hasLoginCookie()) {
      return;
    }
    if (res.ok) {
      const receipt: StoryCoinReceipt = {
        bvid: bvid, authTick: AppStorage.get<number>('authRefreshTick') ?? 0, mine: coins.mine, added: count, liked: selectLike
      };
      AppStorage.setOrCreate<StoryCoinReceipt>('storyCoinReceipt', receipt);
    }
    if (this.pageDisposed || coins !== this.actionCounts.coinsFor(bvid)) {
      return;
    }
    if (res.ok && selectLike) {
      if (!this.isLiked(item)) {
        this.likedIds = this.likedIds.concat([item.bvid !== '' ? item.bvid : String(item.aid)]);
        this.applyLocalLikeDelta(item, 1);
      }
      DynamicStatStore.syncVideoLikeState(bvid, item.aid, true, undefined, true);
    }
    this.bumpItemMetaRev();
    if (!this.pageActive || this.currentItem()?.id !== item.id) {
      return;
    }
    if (res.ok) {
      Haptics.success();
      Toast.ok('投币 +' + String(count) + ' 成功');
    } else {
      Toast.err(res.message !== '' ? res.message : '投币失败，请稍后重试');
    }
  }

  private storyFavSheetOpts(): SheetOptions {
    const _dark: boolean = this.themeDark;
    const _qual: string = this.materialQuality;
    if (_dark && _qual === '__unused__') {
      return {};
    }
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
      this.favSheetOpen = false;
      this.flushStoryFavSelectionOnDismiss();
    }, false, false, true, this.glassStrength, this.pal);
    opts.onWillDisappear = () => {
      this.flushStoryFavSelectionOnDismiss();
    };
    return opts;
  }

  private setStoryFavedKey(key: string, faved: boolean): void {
    if (key === '') {
      return;
    }
    const idx: number = this.favedIds.indexOf(key);
    if (faved && idx < 0) {
      this.favedIds = this.favedIds.concat([key]);
    } else if (!faved && idx >= 0) {
      const next: string[] = this.favedIds.slice();
      next.splice(idx, 1);
      this.favedIds = next;
    }
  }

  private openStoryFavPicker(mid: number, aid: number, key: string): void {
    this.favSessionToken += 1;
    const token: number = this.favSessionToken;
    this.favTargetAid = aid;
    this.favTargetMid = mid;
    this.favTargetKey = key;
    this.favLoading = true;
    this.favSubmitting = false;
    this.favLoadError = false;
    this.favLoadErrorMsg = '';
    this.favPendingCommitted = false;
    this.favInitialIds = [];
    this.favSelectedIds = [];
    this.favSheetOpen = true;
    const prevCommit: Promise<void> | null = this.favInFlightCommit;
    const loadFolders = async (): Promise<void> => {
      if (prevCommit !== null) {
        try {
          await prevCommit;
        } catch (_e) {
        }
      }
      const res: FavFoldersResult = await BiliUserApi.fetchFavFoldersDetailed(mid, aid);
      if (this.pageDisposed || token !== this.favSessionToken) {
        return;
      }
      if (!res.ok) {
        this.favLoadError = true;
        this.favLoadErrorMsg = res.message;
        this.favLoading = false;
        return;
      }
      const merged: FavFolderItem[] = mergeFavFolderCovers(res.folders, this.favFolders);
      const initIds: number[] = [];
      for (let i = 0; i < merged.length; i++) {
        if (merged[i].favState === 1) {
          initIds.push(merged[i].id);
        }
      }
      this.favFolders = merged;
      this.favInitialIds = initIds.slice();
      this.favSelectedIds = initIds.slice();
      this.favLoadError = false;
      this.favLoadErrorMsg = '';
      this.favLoading = false;
      this.setStoryFavedKey(key, initIds.length > 0);
      let needCovers: boolean = false;
      for (let i = 0; i < merged.length; i++) {
        if (merged[i].mediaCount > 0 && merged[i].cover === '') {
          needCovers = true;
          break;
        }
      }
      if (needCovers) {
        const filled: FavFolderItem[] = await BiliUserApi.fillFavFolderCovers(merged, 0, mid);
        if (!this.pageDisposed && token === this.favSessionToken) {
          this.favFolders = filled;
        }
      }
    };
    void loadFolders();
  }

  private toggleStoryFavFolder(folder: FavFolderItem): void {
    if (this.favLoading || this.favSubmitting || folder.id <= 0) {
      return;
    }
    const next: number[] = this.favSelectedIds.slice();
    const idx: number = next.indexOf(folder.id);
    if (idx >= 0) {
      next.splice(idx, 1);
    } else {
      next.push(folder.id);
    }
    this.favSelectedIds = next;
    Haptics.tick();
  }

  private commitStoryFavSelection(closeAfterCommit: boolean): void {
    if (this.favPendingCommitted || this.favLoading || this.favSubmitting || this.favLoadError) {
      return;
    }
    const aid: number = this.favTargetAid;
    const key: string = this.favTargetKey;
    const diff: FavSelectionDiff = computeFavDiff(this.favInitialIds, this.favSelectedIds);
    if (aid <= 0 || (diff.addIds.length === 0 && diff.delIds.length === 0)) {
      this.favPendingCommitted = true;
      if (closeAfterCommit) {
        this.favSheetOpen = false;
      }
      return;
    }
    this.favPendingCommitted = true;
    const wasFaved: boolean = this.favInitialIds.length > 0;
    const finalSelected: number[] = this.favSelectedIds.slice();
    const nowFaved: boolean = finalSelected.length > 0;
    const favDelta: number = storyFavCountDelta(wasFaved, nowFaved);
    const foldersSnapshot: FavFolderItem[] = this.favFolders.slice();
    if (closeAfterCommit) {
      this.favSubmitting = true;
    }
    const task: Promise<void> = BiliVideoApi.dealFavoriteFoldersDetailed(aid, diff.addIds, diff.delIds).then((res: DealFavoriteResult) => {
      if (res.ok) {
        if (!this.pageDisposed) {
          this.favFolders = applyFavDeltaToFolders(this.favFolders, diff.addIds, diff.delIds);
          if (this.favTargetAid === aid) {
            this.favInitialIds = finalSelected.slice();
          }
          this.setStoryFavedKey(key, nowFaved);
          if (favDelta !== 0) {
            this.applyLocalFavDeltaByKey(key, aid, favDelta);
          }
          if (closeAfterCommit) {
            this.favSubmitting = false;
            this.favSheetOpen = false;
          }
        }
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
        Haptics.success();
        const msg: string = buildFavCommitToast(foldersSnapshot, diff.addIds, diff.delIds);
        if (msg !== '') {
          Toast.ok(msg);
        }
      } else {
        if (!this.pageDisposed && closeAfterCommit) {
          this.favSubmitting = false;
          this.favPendingCommitted = false;
        }
        Toast.err(res.message !== '' ? res.message : '收藏更新失败，请稍后重试');
      }
    }).catch(() => {
      if (!this.pageDisposed && closeAfterCommit) {
        this.favSubmitting = false;
        this.favPendingCommitted = false;
      }
      Toast.err('收藏更新失败，请稍后重试');
    }).finally(() => {
      if (this.favInFlightCommit === task) {
        this.favInFlightCommit = null;
      }
    });
    this.favInFlightCommit = task;
    void task;
  }

  private flushStoryFavSelectionOnDismiss(): void {
    this.commitStoryFavSelection(false);
  }

  private async openFavCurrent(forcePicker: boolean = false): Promise<void> {
    const it: VideoCardItem | null = this.currentItem();
    if (it === null) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可收藏到收藏夹');
      return;
    }
    Haptics.tap();
    const key: string = it.bvid !== '' ? it.bvid : String(it.aid);
    let aid: number = it.aid;
    if (aid <= 0 && it.bvid !== '') {
      const detail: VideoDetailModel | null = await BiliVideoApi.fetchDetail(it.bvid);
      if (detail !== null && detail.aid > 0) {
        aid = detail.aid;
      }
    }
    if (aid <= 0) {
      Toast.err('未能解析视频 ID，暂无法收藏');
      return;
    }
    const mid: number = this.resolveCurrentUserMid();
    if (mid <= 0) {
      Toast.err('登录态缺少用户 ID，请重新登录');
      return;
    }
    if (PrefsStore.settings().quickFavDefault && !forcePicker) {
      const res: FavFoldersResult = await BiliUserApi.fetchFavFoldersDetailed(mid, aid);
      if (this.pageDisposed) {
        return;
      }
      if (res.ok && res.folders.length > 0) {
        this.favFolders = mergeFavFolderCovers(res.folders, this.favFolders);
        let wasFavedBefore: boolean = false;
        for (let i = 0; i < res.folders.length; i++) {
          if (res.folders[i].favState === 1) {
            wasFavedBefore = true;
            break;
          }
        }
        const defaultFolder: FavFolderItem = res.folders[0];
        const alreadyInDefault: boolean = defaultFolder.favState === 1;
        const dealRes: DealFavoriteResult = await BiliVideoApi.dealFavoriteFoldersDetailed(
          aid,
          alreadyInDefault ? [] : [defaultFolder.id],
          alreadyInDefault ? [defaultFolder.id] : []
        );
        if (dealRes.ok) {
          if (!this.pageDisposed) {
            let stillFaved: boolean = !alreadyInDefault;
            if (alreadyInDefault) {
              for (let i = 1; i < res.folders.length; i++) {
                if (res.folders[i].favState === 1) {
                  stillFaved = true;
                  break;
                }
              }
            }
            this.setStoryFavedKey(key, stillFaved);
            const quickFavDelta: number = storyFavCountDelta(wasFavedBefore, stillFaved);
            if (quickFavDelta !== 0) {
              this.applyLocalFavDeltaByKey(key, aid, quickFavDelta);
            }
          }
          AppStorage.setOrCreate('mineAssetsTick', Date.now());
          Haptics.success();
          Toast.ok(alreadyInDefault
            ? ('已从「' + defaultFolder.title + '」移出')
            : ('已收藏至「' + defaultFolder.title + '」'));
        } else {
          Toast.err(dealRes.message !== '' ? dealRes.message : '收藏失败，请稍后重试');
        }
        return;
      }
    }
    this.openStoryFavPicker(mid, aid, key);
  }

  private onAuthRefresh(): void {
    const account: string = BiliHttp.authIdentityTag();
    if (account !== this.coinAccount) {
      this.coinAccount = account;
      this.coinSheetOpen = false;
      this.actionCounts.resetCoins();
      this.bumpItemMetaRev();
      this.likePendingKeys.clear();
      this.likedIds = [];
      this.favedIds = [];
    }
    this.relationFetchedKeys.clear();
    this.ownerFollowSyncedMids.clear();
    this.ownerFollowFetchingMids.clear();
    this.ownerFollowRev.clear();
    this.pendingAttentionByItemId.clear();
    this.followPendingMids = [];
    if (!BiliHttp.hasLoginCookie()) {
      this.likedIds = [];
      this.favedIds = [];
      this.followedMids = [];
      return;
    }
    this.followedMids = [];
    const cur: VideoCardItem | null = this.currentItem();
    if (cur !== null) {
      this.syncSlideRelation(cur, true);
    }
  }

  private syncOwnerFollowFallback(mid: number, force: boolean = false): void {
    if (this.pageDisposed || !BiliHttp.hasLoginCookie() || mid <= 0) {
      return;
    }
    if (!force && this.ownerFollowSyncedMids.has(mid)) {
      return;
    }
    if (this.ownerFollowFetchingMids.has(mid)) {
      return;
    }
    const reqRev: number = this.ownerFollowRev.get(mid) ?? 0;
    this.ownerFollowFetchingMids.add(mid);
    void BiliUserApi.fetchOwnerCardStats(mid).then((stats: OwnerCardStats | null) => {
      if (this.pageDisposed || !BiliHttp.hasLoginCookie()) {
        return;
      }
      if (stats !== null && stats.officialVerify !== undefined) {
        const prevOv: number = this.resolvedOwnerOfficialVerify.get(mid) ?? -1;
        if (prevOv !== stats.officialVerify) {
          this.resolvedOwnerOfficialVerify.set(mid, stats.officialVerify);
          this.bumpItemMetaRev();
        }
      }
      if (stats !== null && stats.hasFollowState) {
        if ((this.ownerFollowRev.get(mid) ?? 0) === reqRev && !this.isFollowPending(mid)) {
          this.setOwnerFollowedLocal(mid, stats.following);
        }
        this.ownerFollowSyncedMids.add(mid);
      }
    }).finally(() => {
      this.ownerFollowFetchingMids.delete(mid);
    });
  }

  private syncSlideRelation(item: VideoCardItem, force: boolean = false): void {
    if (!this.pageActive || !BiliHttp.hasLoginCookie()) {
      return;
    }
    const key: string = item.bvid !== '' ? item.bvid : String(item.aid);
    const bvid: string = this.resolveItemBvid(item);
    if ((bvid === '' && item.aid <= 0) || key === '' || key === '0') {
      if (item.ownerMid > 0) {
        this.syncOwnerFollowFallback(item.ownerMid, force);
      }
      return;
    }
    if (!force && this.relationFetchedKeys.has(key)) {
      if (item.ownerMid > 0 && !this.ownerFollowSyncedMids.has(item.ownerMid)) {
        this.syncOwnerFollowFallback(item.ownerMid, false);
      }
      return;
    }
    this.relationFetchedKeys.add(key);
    const authTick: number = this.authRefreshTick;
    const coins: StoryCoinState = this.actionCounts.coinsFor(bvid);
    const reqMidBefore: number = item.ownerMid;
    const reqRev: number = reqMidBefore > 0 ? (this.ownerFollowRev.get(reqMidBefore) ?? 0) : 0;
    void BiliVideoApi.fetchVideoRelation(bvid, item.aid).then((rel: VideoRelationState | null) => {
      if (this.pageDisposed || authTick !== this.authRefreshTick) {
        return;
      }
      if (rel === null) {
        this.relationFetchedKeys.delete(key);
        if (item.ownerMid > 0) {
          this.syncOwnerFollowFallback(item.ownerMid, force);
        }
        return;
      }
      if (!BiliHttp.hasLoginCookie()) {
        return;
      }
      if (coins.syncMine(rel.coin)) {
        this.bumpItemMetaRev();
      }
      if (!this.likePendingKeys.has(key) && !coins.isPending() && rel.coin >= coins.mine) {
        if (rel.like && this.likedIds.indexOf(key) < 0) {
          this.likedIds = this.likedIds.concat([key]);
        } else if (!rel.like && this.likedIds.indexOf(key) >= 0) {
          this.likedIds = this.likedIds.filter((k: string) => k !== key);
        }
        DynamicStatStore.syncVideoLikeState(bvid, item.aid, rel.like, undefined, false);
      }
      if (rel.favorite && this.favedIds.indexOf(key) < 0) {
        this.favedIds = this.favedIds.concat([key]);
      } else if (!rel.favorite && this.favedIds.indexOf(key) >= 0) {
        this.favedIds = this.favedIds.filter((k: string) => k !== key);
      }
      if (rel.hasAttention === true) {
        const effMid: number = item.ownerMid;
        if (effMid > 0) {
          if ((this.ownerFollowRev.get(effMid) ?? 0) === reqRev && !this.isFollowPending(effMid)) {
            this.setOwnerFollowedLocal(effMid, rel.attention === true);
          }
          this.ownerFollowSyncedMids.add(effMid);
        } else {
          this.pendingAttentionByItemId.set(item.id, rel.attention === true);
        }
      } else if (item.ownerMid > 0) {
        this.syncOwnerFollowFallback(item.ownerMid, force);
      }
    });
  }

  private toggleFollowSlideOwner(item: VideoCardItem): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const mid: number = item.ownerMid;
    if (mid <= 0 || this.isSelfSlideOwner(item) || this.isFollowPending(mid)) {
      return;
    }
    const already: boolean = this.isOwnerFollowed(mid);
    const next: boolean = !already;
    const nextRev: number = (this.ownerFollowRev.get(mid) ?? 0) + 1;
    this.ownerFollowRev.set(mid, nextRev);
    this.setFollowPendingLocal(mid, true);
    void BiliUserApi.modifyRelationDetailed(mid, next ? 1 : 2).then((res: RelationActionResult) => {
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        this.setOwnerFollowedLocal(mid, next);
        this.ownerFollowSyncedMids.add(mid);
        if (next) {
          Haptics.success();
          Toast.ok('已关注 UP 主');
        } else {
          Haptics.soft();
          Toast.info('已取消关注');
        }
      } else {
        Toast.err(res.message !== '' ? res.message : '操作失败');
      }
    }).finally(() => {
      if (!this.pageDisposed) {
        this.setFollowPendingLocal(mid, false);
      }
    });
  }

  private toggleLikeCurrent(forceLike: boolean = false): void {
    const it: VideoCardItem | null = this.currentItem();
    if (it === null) {
      return;
    }
    const bvid: string = this.resolveItemBvid(it);
    if (bvid === '' && it.aid <= 0) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞互动');
      return;
    }
    const already: boolean = this.isLiked(it);
    const next: boolean = forceLike ? true : !already;
    if (already && forceLike) {
      Haptics.confirm();
      return;
    }
    const key: string = it.bvid !== '' ? it.bvid : String(it.aid);
    if (this.likePendingKeys.has(key) || this.actionCounts.coinsFor(bvid).isPending()) {
      return;
    }
    const account: string = this.coinAccount;
    this.likePendingKeys.add(key);
    if (next && PrefsStore.settings().likeHaptics) {
      Haptics.confirm();
    }
    void BiliVideoApi.likeVideoDetailed(bvid, next, it.aid).then((res: VideoActionResult) => {
      if (!this.pageActive || account !== this.coinAccount) {
        return;
      }
      if (res.ok) {
        const finalLiked: boolean = res.liked !== undefined ? res.liked : next;
        const likeDelta: number = storyLikeCountDelta(already, finalLiked, res.alreadySynced === true);
        if (finalLiked) {
          if (this.likedIds.indexOf(key) < 0) {
            this.likedIds = this.likedIds.concat([key]);
          }
          Toast.ok(res.alreadySynced === true ? '你已赞过该视频' : '点赞成功');
        } else {
          this.likedIds = this.likedIds.filter((k: string) => k !== key);
        }
        if (likeDelta !== 0) {
          this.applyLocalLikeDelta(it, likeDelta);
        }
        DynamicStatStore.syncVideoLikeState(bvid, it.aid, finalLiked, undefined, true);
      } else {
        Toast.err(res.message !== '' ? res.message : '点赞失败，请稍后重试');
      }
    }).finally(() => {
      if (account === this.coinAccount) {
        this.likePendingKeys.delete(key);
      }
    });
  }

  private resolveItemCommentOid(item: VideoCardItem): string {
    if (item.aid > 0) {
      return String(item.aid);
    }
    return this.resolveItemBvid(item);
  }

  private syncCommentsForSlideSwitch(targetItem: VideoCardItem): void {
    const nextOid: string = this.resolveItemCommentOid(targetItem);
    this.commentTargetOwnerMid = targetItem.ownerMid > 0 ? targetItem.ownerMid : 0;
    if (this.commentTargetOid !== nextOid) {
      this.commentTargetOid = nextOid;
    }
  }

  private openCommentsCurrent(): void {
    const it: VideoCardItem | null = this.currentItem();
    if (it === null) {
      return;
    }
    Haptics.tap();
    if (!this.commentHost.requestOpen(this.commentSheetOpen)) {
      return;
    }
    this.commentTargetOid = this.resolveItemCommentOid(it);
    this.commentTargetOwnerMid = it.ownerMid > 0 ? it.ownerMid : 0;
    const expanded: boolean = this.resolveRememberedStoryCommentExpanded();
    this.commentSheetExpanded = expanded;
    this.commentSheetOpen = true;
    this.syncStoryCommentStagePose(true, expanded, true);
  }

  /**
   * 打开 Story 竖屏转发与分享抽屉：
   * - 在点击瞬间冻结当前条目的 BV/标题/封面/UP/时长快照，避免切条或详情回填导致分享对象漂移；
   * - 同步复用播放页官方分享面板，提供转发动态、私信视频卡片、微信链接卡片、系统分享、封面图卡与复制入口。
   */
  private openStoryShareSheet(item: VideoCardItem): void {
    if (this.shareSheetOpen) {
      return;
    }
    const current: VideoCardItem | null = this.currentItem();
    if (current === null || current.id !== item.id) {
      return;
    }
    const active: StoryPlayerSlot | null = this.activeSlot();
    const duration: number = active !== null && active.itemId === current.id && active.durationMs > 0
      ? active.durationMs : this.durationMs;
    const target: VideoShareTarget = buildVideoShareTarget(
      current, this.resolveItemBvid(current), this.resolvedSlideCover(current),
      this.slideOwnerName(current, this.itemMetaRev), duration / 1000
    );
    if (target.url === '') {
      Toast.info('分享链接尚未就绪');
      return;
    }
    Haptics.tap();
    this.moreSheetOpen = false;
    this.shareTarget = target;
    this.shareSheetOpen = true;
  }

  private openDetailCurrent(startLandscapeFs: boolean = false): void {
    const it: VideoCardItem | null = this.currentItem();
    if (it === null) {
      return;
    }
    PlayerStoryReturnBridge.clear();
    HeroTransition.clearPendingPlayerSource();
    Haptics.tap();
    this.pageActive = false;
    this.handedOffToDetailItemId = it.id;
    this.clearPendingNextPrefetch();
    const active: StoryPlayerSlot | null = this.activeSlot();
    const bv: string = (active !== null && active.bvid !== '') ? active.bvid : this.resolveItemBvid(it);
    const rawCid: number = (active !== null && active.cid > 0) ? active.cid : (this.currentCid > 0 ? this.currentCid : it.cid);
    const resolvedCid: number = bv !== '' ? PlayPreloadCache.resolveKnownCid(bv, rawCid) : rawCid;
    const dims: number[] = this.slideEffectiveDims(it, this.slotVisualRev);
    const vw: number = dims[0] > 16 ? dims[0] : (this.videoW > 16 ? this.videoW : 0);
    const vh: number = dims[1] > 16 ? dims[1] : (this.videoH > 16 ? this.videoH : 0);
    const livePosMs: number = active !== null ? Math.max(this.currentMs, active.currentMs, active.ctrl.getCurrentPosMs()) : this.currentMs;
    const storyEffDurMs: number = this.durationMs > 0
      ? this.durationMs
      : ((active !== null && active.durationMs > 0) ? active.durationMs : (it.duration > 0 ? it.duration * 1000 : 0));
    const nativeSt: string = active !== null ? active.ctrl.getState() : 'idle';
    const isCompletedNow: boolean = nativeSt === 'completed' ||
      isResumePositionCompleted(this.currentMs, storyEffDurMs, false) ||
      isResumePositionCompleted(livePosMs, storyEffDurMs, false);
    const storyHandoffStartMs: number | undefined = (livePosMs > 0 && !isCompletedNow) ? livePosMs : undefined;
    const cfg: AppSettings = PrefsStore.settings();
    const willStartAudioOnly: boolean = playerResolveInitialAudioOnlyMode(
      false,
      startLandscapeFs,
      cfg.rememberAudioOnlyMode,
      PrefsStore.loadRememberedAudioOnlyMode()
    );
    let seamlessStashed: boolean = false;
    if (active !== null && active.itemId === it.id && canHandoffStorySlotToPlayer({
      hasSlot: true,
      bvid: bv,
      cid: resolvedCid,
      slotBvid: active.bvid,
      slotCid: active.cid,
      vrActive: active.vrActive,
      canSeamlessHandoff: active.ctrl.canSeamlessHandoff(),
      nativeState: nativeSt,
      isCompleted: isCompletedNow,
      willStartAudioOnly: willStartAudioOnly
    })) {
      const handoffCtrl: AvPlayerController = active.ctrl;
      const wasPlayingNow: boolean = nativeSt === 'playing';
      const bundleSnap: PlayStreamBundle | null = handoffCtrl.getActiveStreamBundle();
      const hdrSnap: boolean = active.isHdr || handoffCtrl.isHdrActive();
      const qnSnap: number = handoffCtrl.getActiveQualityId() > 0 ? handoffCtrl.getActiveQualityId() : active.currentQuality;
      const acceptSnap: number[] = active.acceptQualities.slice();
      const speedSnap: number = handoffCtrl.getCurrentSpeed();
      if (active.colorSurfaceKind !== 'direct') {
        this.detachSlotColor(active);
        active.colorSurfaceKind = 'direct';
        this.bumpSlotVisualRev();
      }
      if (this.mediaCtrl.volState.sysVolReady && this.mediaCtrl.volState.hasSteplessVol) {
        handoffCtrl.setVolume(1.0);
      }
      handoffCtrl.setLongPressBoostActive(false);
      handoffCtrl.setCompactBufferMode(false);
      handoffCtrl.detachCallbacks();
      const stashed: boolean = PlayerInstanceHandoff.stashStoryToPlayer(
        bv, resolvedCid, handoffCtrl, bundleSnap, hdrSnap, wasPlayingNow,
        livePosMs, storyEffDurMs, vw, vh, qnSnap, acceptSnap, speedSnap
      );
      if (stashed) {
        seamlessStashed = true;
        active.ctrl = this.createSlotController(active.itemId);
        active.wantPlay = false;
        active.loadState = 'idle';
        active.preparedReady = false;
        active.firstFrameReady = false;
        active.loadSeq += 1;
        this.lentToPlayerItemId = it.id;
        this.lentToPlayerLastPosMs = livePosMs;
        DiagLog.record('HANDOFF', 'story->player stash bv=' + bv + ' cid=' + String(resolvedCid) +
          ' fs=' + (startLandscapeFs ? '1' : '0') + ' st=' + nativeSt + ' pos=' + String(livePosMs));
      } else {
        handoffCtrl.setCompactBufferMode(true);
        handoffCtrl.rebindCallbacks(this.buildSlotCallbacks(active.itemId));
      }
    }
    this.silenceAllSlots(false);
    if (!seamlessStashed && bv !== '') {
      PlayPreloadCache.warmVideo(bv, resolvedCid);
    }
    const p: PlayerRouteParam = {
      bvid: bv,
      aid: it.aid,
      cid: resolvedCid,
      title: it.title,
      cover: it.cover,
      ownerName: it.ownerName,
      ownerMid: it.ownerMid,
      ownerFace: this.slideOwnerFace(it, this.itemMetaRev),
      viewCount: this.slideViewCount(it, this.itemMetaRev),
      duration: it.duration,
      startMs: storyHandoffStartMs,
      startMsIsAutoResume: !seamlessStashed && storyHandoffStartMs !== undefined ? true : undefined,
      videoWidth: vw > 0 ? vw : undefined,
      videoHeight: vh > 0 ? vh : undefined,
      is360: this.activeSlideIsVr || this.activeSlideVrOn,
      argueMsg: this.slideArgueMsg(it, this.itemMetaRev) !== '' ? this.slideArgueMsg(it, this.itemMetaRev) : undefined,
      argueLink: it.argueLink,
      forcePlayerPage: true,
      startLandscapeFullscreen: startLandscapeFs ? true : undefined,
      fromStoryLandscapeFs: startLandscapeFs ? true : undefined,
      fromStoryPage: true,
      tname: it.tname !== '' ? it.tname : undefined,
      tid: it.tid !== undefined && it.tid > 0 ? it.tid : undefined,
      trackId: it.trackId !== undefined && it.trackId !== '' ? it.trackId : undefined
    };
    pushFreshPlayerRoute(this.stack, p, !startLandscapeFs);
  }

  private slideEffectiveDims(item: VideoCardItem, _rev: number): number[] {
    const slot: StoryPlayerSlot | undefined = this.slots.get(item.id);
    if (slot !== undefined && slot.videoW > 0 && slot.videoH > 0) {
      return [slot.videoW, slot.videoH];
    }
    if (item.width !== undefined && item.width > 0 && item.height !== undefined && item.height > 0) {
      return [item.width, item.height];
    }
    return [0, 0];
  }

  private storyLandscapeFsBtnTopY(item: VideoCardItem, rev: number): number {
    const box: VideoRenderBox = this.slideRenderBox(item, rev);
    return storyComputeLandscapeFsBtnTopY({
      stageW: this.stageW,
      stageH: this.stageH,
      renderH: box.h,
      shiftUpVp: this.slideShiftUp(item, rev),
      topInset: this.topInset,
      bottomInset: this.bottomInset,
      aspectMode: this.resolveSlideAspectMode(item, rev),
      vrActive: this.isSlideVrActive(item.id, rev),
      compactViewport: this.isCompactStoryViewport(),
      ultraShortViewport: this.isUltraShortStoryViewport(),
      hasBottomNotice: this.shouldShowStoryNotice(item, this.itemMetaRev) ||
        (this.itemMetaRev >= 0 && this.chargeVideoRev >= 0 && ChargeContentLabel.isCardChargeOnly(item))
    });
  }

  private isCurrentStoryLandscapeVideo(): boolean {
    const cur: VideoCardItem | null = this.currentItem();
    if (cur === null) {
      return false;
    }
    const dims: number[] = this.slideEffectiveDims(cur, this.slotVisualRev);
    return storyCanShowMoreLandscapeFsAction(true, dims[0], dims[1]);
  }

  private shouldShowStoryLandscapeFsBtn(item: VideoCardItem, rev: number): boolean {
    const dims: number[] = this.slideEffectiveDims(item, rev);
    if (!storyShouldShowLandscapeFsBtn({
      switchEnabled: this.verticalLandscapeFsBtn,
      videoW: dims[0],
      videoH: dims[1],
      stageW: this.stageW,
      stageH: this.stageH,
      pureImmersiveMode: this.pureImmersiveMode,
      commentSheetOpen: this.commentSheetOpen,
      heroActive: this.heroActive,
      heroPopFrozen: this.heroPopFrozen,
      playError: this.playError
    })) {
      return false;
    }
    return this.storyLandscapeFsBtnTopY(item, rev) >= 0;
  }

  private openLandscapeFullscreenCurrent(): void {
    this.openDetailCurrent(true);
  }

  private publishReturnProgressToPlayerIfNeeded(): void {
    if (this.param.fromPlayerDetail !== true || this.returnBridgePublished) {
      return;
    }
    const cur: VideoCardItem | null = this.currentItem();
    if (cur === null || cur.isLive) {
      return;
    }
    const active: StoryPlayerSlot | null = this.activeSlot();
    const bv: string = (active !== null && active.bvid !== '') ? active.bvid : this.resolveItemBvid(cur);
    if (bv === '') {
      return;
    }
    const cid: number = (active !== null && active.cid > 0) ? active.cid : (cur.cid > 0 ? cur.cid : this.currentCid);
    const posMs: number = active !== null ? Math.max(active.currentMs, active.ctrl.getCurrentPosMs()) : this.currentMs;
    const wasPlayingNow: boolean = this.isPlaying || (active !== null && active.ctrl.isEffectiveUiPlaying());
    const dims: number[] = this.slideEffectiveDims(cur, this.slotVisualRev);
    const vw: number = dims[0] > 16 ? dims[0] : (this.videoW > 16 ? this.videoW : (cur.width ?? 0));
    const vh: number = dims[1] > 16 ? dims[1] : (this.videoH > 16 ? this.videoH : (cur.height ?? 0));
    const effDurMs: number = (active !== null && active.durationMs > 0)
      ? active.durationMs
      : (this.durationMs > 0 ? this.durationMs : (cur.duration > 0 ? cur.duration * 1000 : 0));
    const effDurSec: number = effDurMs > 0 ? Math.round(effDurMs / 1000) : cur.duration;
    const resolvedArgue: string = this.slideArgueMsg(cur, this.itemMetaRev);
    const retCard: VideoCardItem = {
      id: 'story_ret_' + bv,
      bvid: bv,
      aid: cur.aid,
      cid: cid,
      title: cur.title,
      cover: cur.cover,
      ownerName: cur.ownerName,
      ownerMid: cur.ownerMid,
      ownerFace: this.slideOwnerFace(cur, this.itemMetaRev),
      viewCount: this.slideViewCount(cur, this.itemMetaRev),
      danmakuCount: cur.danmakuCount,
      likeCount: this.actionCounts.getLikeCount(cur),
      replyCount: this.actionCounts.getReplyCount(cur) > 0 ? this.actionCounts.getReplyCount(cur) : cur.replyCount,
      favoriteCount: this.actionCounts.getFavoriteCount(cur) > 0 ? this.actionCounts.getFavoriteCount(cur) : cur.favoriteCount,
      duration: effDurSec,
      pubdate: cur.pubdate,
      tname: cur.tname,
      badgeText: '',
      isLive: false,
      roomId: 0,
      progressSec: posMs > 0 ? Math.floor(posMs / 1000) : 0,
      width: vw > 0 ? vw : undefined,
      height: vh > 0 ? vh : undefined,
      isChargeOnly: cur.isChargeOnly,
      tid: cur.tid,
      trackId: cur.trackId,
      is360: this.activeSlideIsVr || this.activeSlideVrOn,
      argueMsg: resolvedArgue !== '' ? resolvedArgue : cur.argueMsg,
      argueLink: cur.argueLink,
      isAigc: cur.isAigc
    };
    this.returnBridgePublished = true;
    PlayerStoryReturnBridge.setPending(bv, cid, posMs, wasPlayingNow, Date.now(), retCard);
    if (this.entryPlayerBvid === '' || storyNormalizeVideoKey(bv) !== storyNormalizeVideoKey(this.entryPlayerBvid)) {
      PlayPreloadCache.warmVideo(bv, cid);
    }
  }

  /** 将当前竖屏视频无缝移交至全局「听音乐」界面，关闭视频画面并保留当前进度续听 */
  private handoffCurrentToMusicPlayer(): void {
    if (this.popCommitted) {
      return;
    }
    StoryFsReturnBridge.clear();
    PlayerStoryReturnBridge.clear();
    PlayerInstanceHandoff.clearStoryToPlayer(true);
    PlayerInstanceHandoff.clearPlayerToStory(true);
    const it: VideoCardItem | null = this.currentItem();
    if (it === null || it.isLive) {
      return;
    }
    const bv: string = this.resolveItemBvid(it);
    if (bv === '') {
      Toast.info('当前视频暂不支持转听音乐');
      return;
    }
    Haptics.tap();
    this.qualitySheetOpen = false;
    this.moreSheetOpen = false;
    this.subtitleSheetOpen = false;
    this.sponsorSheetOpen = false;
    this.commentSheetOpen = false;
    this.coinSheetOpen = false;
    this.favSheetOpen = false;
    this.dmComposeOpen = false;
    this.dmSettingsSheetOpen = false;
    this.clearStallWatchdog();
    this.pendingAdvanceAfterDislikeIdx = -1;
    if (this.heroPushRunning) {
      this.finishActiveHeroPushIfAny();
    }
    HeroTransition.clearPendingPlayerSource();
    this.popCommitted = true;
    this.pageActive = false;
    this.handedOffToDetailItemId = it.id;
    SafeArea.leaveImmersiveBars(this.immersiveBarToken);
    SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
    this.clearPendingNextPrefetch();
    this.silenceAllSlots(true);
    const resolvedCid: number = this.currentCid > 0 ? this.currentCid : it.cid;
    const card: VideoCardItem = {
      id: 'st_audio_' + bv + '_' + String(resolvedCid),
      bvid: bv,
      aid: it.aid,
      cid: resolvedCid,
      title: it.title,
      cover: it.cover,
      ownerName: it.ownerName,
      ownerMid: it.ownerMid,
      ownerFace: this.slideOwnerFace(it, this.itemMetaRev),
      viewCount: this.slideViewCount(it, this.itemMetaRev),
      danmakuCount: it.danmakuCount,
      likeCount: it.likeCount,
      duration: it.duration,
      pubdate: it.pubdate,
      tname: it.tname,
      badgeText: '',
      isLive: false,
      roomId: 0,
      progressSec: 0
    };
    AudioPlayerManager.shared().openVideoCardInMusicPlayer(card, '竖屏转听', this.currentMs);
    Toast.playerOk('已转入「听音乐」模式');
    this.stack.pop();
  }

  private onAppBgStorageChanged(): void {
    if (this.pageDisposed || this.popCommitted || !this.pageActive) { return; }
    if (this.appBgStorageLink) {
      this.bgListenCtrl.enterSystemBackground();
    } else if (this.bgListenCtrl.isSystemBgActive()) {
      this.appBackgrounded = false;
      this.bgListenCtrl.restoreVideoOnForegroundIfNeeded();
    }
  }

  private isCurrentStoryDisliked(): boolean {
    if (this.dislikedVideosTick < 0) { return false; }
    const cur: VideoCardItem | null = this.currentItem();
    return cur !== null && PrefsStore.isDislikedVideo(cur);
  }

  private handleStoryNotInterested(reason: VideoNotInterestedReason): void {
    const cur: VideoCardItem | null = this.currentItem();
    const curIdx: number = this.currentIndex;
    this.moreSheetOpen = false;
    if (cur === null || curIdx < 0 || curIdx >= this.items.length) { return; }
    const msg: string = applyVideoNotInterested(cur, reason);
    this.markStoryItemSeen(cur);
    const plan: StoryNotInterestedPlan = planStoryNotInterested(
      this.items, curIdx, reason, PrefsStore.settings().notInterestedAutoNext,
      this.storyEntrySeedAid, this.storyEntrySeedBvid
    );
    if (plan.shouldClearEntrySeed) {
      this.storyEntrySeedAid = 0;
      this.storyEntrySeedCid = 0;
      this.storyEntrySeedBvid = '';
      this.storyEntrySeedTrackId = '';
    }
    if (plan.removeFutureIndicesDesc.length > 0) {
      const nextItems: VideoCardItem[] = this.items.slice();
      for (let i = 0; i < plan.removeFutureIndicesDesc.length; i++) {
        const rmIdx: number = plan.removeFutureIndicesDesc[i];
        if (rmIdx > curIdx && rmIdx < nextItems.length) { nextItems.splice(rmIdx, 1); }
      }
      this.items = nextItems;
      this.dataSource.removeAtIndicesDesc(plan.removeFutureIndicesDesc);
      storySyncSlotIndices(this.items, this.slots);
    }
    Haptics.soft();
    if (plan.shouldAdvanceNow && plan.nextIndex >= 0 && plan.nextIndex < this.items.length) {
      this.pendingAdvanceAfterDislikeIdx = -1;
      Toast.ok(msg);
      this.swiperCtrl.changeIndex(plan.nextIndex, !this.appBackgrounded);
      if (this.appBackgrounded) { this.activateSlide(plan.nextIndex, false); }
      if (this.items.length - 1 - plan.nextIndex < 4) { void this.loadMoreFeed(0, '', false); }
      return;
    }
    if (plan.shouldAwaitLoadMore) {
      const active: StoryPlayerSlot | null = this.activeSlot();
      if (active !== null) {
        active.wantPlay = false;
        active.ctrl.silenceAndPauseNow(false);
        active.loadState = 'paused';
      }
      this.isPlaying = false;
      this.isBuffering = true;
      this.pendingAdvanceAfterDislikeIdx = curIdx;
      Toast.ok(msg + '，正在加载下一条推荐');
      void this.loadMoreFeed(0, '', false);
      return;
    }
    Toast.ok(msg);
  }

  private submitStoryDanmaku(): void {
    const it: VideoCardItem | null = this.currentItem();
    const txt: string = this.dmDraft.trim();
    if (it === null || txt === '') {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可发送弹幕');
      return;
    }
    if (this.currentCid <= 0) {
      return;
    }
    Haptics.confirm();
    const cid: number = this.currentCid;
    const bvid: string = it.bvid;
    const posMs: number = Math.max(0, Math.floor(this.currentMs));
    const sendMode: number = this.dmSendMode === 5 ? 5 : 1;
    const sendColor: number = this.dmSendColorDec;
    void BiliDanmakuApi.sendDanmaku(bvid, cid, txt, posMs, sendMode, sendColor, 25).then((ok: boolean) => {
      if (ok) {
        this.dmDraft = '';
        this.dmComposeOpen = false;
        if (!this.storyDanmakuOn) {
          this.storyDanmakuOn = true;
          const cfg: AppSettings = PrefsStore.settings();
          cfg.storyDanmakuOn = true;
          PrefsStore.saveSettings(cfg);
        }
        const localItem: DanmakuItem = {
          id: 'local_s_' + Date.now(),
          progressMs: posMs + 60,
          mode: sendMode,
          fontSize: 25,
          colorHex: danmakuColorHexOf(sendColor),
          content: txt,
          weight: 10,
          isSelf: true
        };
        const nextDm: DanmakuItem[] = this.danmakus.concat([localItem]);
        this.danmakus = nextDm;
        this.dmHitBridge.setItems(nextDm);
        this.dmHitBridge.pushLocal(localItem);
        Toast.ok('弹幕已发送');
      } else {
        Toast.err('发送弹幕失败');
      }
    });
  }

  @Builder
  storyDanmakuSheet() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('发一条弹幕')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#F5F7FA' : '#12151C') : Tokens.fg)
        Blank()
        Text('样式设置')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accent)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#59121722' : '#A8FFFFFF') : Tokens.accentSoft)
          .border(this.isStoryDmComposeGlassActive() ? { width: 0.7, color: Tokens.accent } : { width: 0, color: Color.Transparent })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => {
            Haptics.tap();
            this.dmComposeOpen = false;
            this.dmSettingsSheetOpen = true;
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 8 }) {
        Text('滚动')
          .fontSize(11.5)
          .fontWeight(this.dmSendMode === 1 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.dmSendMode === 1
            ? Tokens.accentInk
            : (this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#F0F3F8' : '#181B22') : Tokens.fg))
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.dmSendMode === 1
            ? Tokens.accent
            : (this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#540F141F' : '#85FFFFFF') : Tokens.surface2))
          .border((this.isStoryDmComposeGlassActive() && this.dmSendMode !== 1)
            ? { width: 0.6, color: this.themeDark ? '#38FFFFFF' : '#240F172A' }
            : { width: 0, color: Color.Transparent })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => { Haptics.tick(); this.dmSendMode = 1; })
        Text('顶部')
          .fontSize(11.5)
          .fontWeight(this.dmSendMode === 5 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.dmSendMode === 5
            ? Tokens.accentInk
            : (this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#F0F3F8' : '#181B22') : Tokens.fg))
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.dmSendMode === 5
            ? Tokens.accent
            : (this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#540F141F' : '#85FFFFFF') : Tokens.surface2))
          .border((this.isStoryDmComposeGlassActive() && this.dmSendMode !== 5)
            ? { width: 0.6, color: this.themeDark ? '#38FFFFFF' : '#240F172A' }
            : { width: 0, color: Color.Transparent })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => { Haptics.tick(); this.dmSendMode = 5; })
      }
      .width('100%')

      Row({ space: 8 }) {
        ForEach(DANMAKU_SEND_COLORS, (clr: DanmakuSendColor) => {
          Row()
            .width(22)
            .height(22)
            .borderRadius(11)
            .backgroundColor(clr.hex)
            .border({
              width: this.dmSendColorDec === clr.dec ? 2.2 : (this.isStoryDmComposeGlassActive() ? 0.9 : 0.8),
              color: this.dmSendColorDec === clr.dec
                ? Tokens.accent
                : (this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#70FFFFFF' : '#380F172A') : Tokens.line)
            })
            .onClick(() => {
              Haptics.tick();
              this.dmSendColorDec = clr.dec;
            })
        }, (clr: DanmakuSendColor) => 'sdmc_' + clr.dec + '_' + (this.dmSendColorDec === clr.dec ? '1' : '0') + '_' + (this.isStoryDmComposeGlassActive() ? 'g1' : 'g0'))
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)

      Row({ space: 8 }) {
        TextInput({ text: this.dmDraft, placeholder: '发个友善的弹幕见证当下...' })
          .layoutWeight(1)
          .height(40)
          .fontSize(Tokens.fsBody)
          .fontColor(this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#F5F7FA' : '#12151C') : Tokens.fg)
          .placeholderColor(this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#B0BAC9' : '#4B5260') : Tokens.dim2)
          .backgroundColor(this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#660D121C' : '#96FFFFFF') : Tokens.surface2)
          .border(this.isStoryDmComposeGlassActive()
            ? { width: 0.8, color: this.themeDark ? '#42FFFFFF' : '#2B0F172A' }
            : { width: 0, color: Color.Transparent })
          .borderRadius(Tokens.rPill)
          .padding({ left: 14, right: 14 })
          .onChange((v: string) => { this.dmDraft = v; })
          .onSubmit(() => { this.submitStoryDanmaku(); })
        Text('发送')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => { this.submitStoryDanmaku(); })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 24 })
    .backgroundColor(this.isStoryDmComposeGlassActive() ? Color.Transparent : Tokens.bg)
  }

  @Builder
  storyDanmakuSettingsSheet() {
    DanmakuQuickPanel({
      isLive: false,
      isStory: true,
      storyDanmakuOn: this.storyDanmakuOn,
      bottomInset: this.bottomInset,
      onSettingsChanged: () => {
        this.syncDanmakuFromPrefs();
      },
      onStoryToggle: (on: boolean) => {
        this.setStoryDanmakuEnabled(on);
      }
    })
  }

  @Builder
  storyCoinSheet() {
    if (this.coinTarget !== null) {
      PlayerCoinSheetView({
        coinedCount: this.slideCoins(this.coinTarget, this.itemMetaRev).mine,
        maxCoinAllowed: this.slideCoins(this.coinTarget, this.itemMetaRev).limit,
        alreadyLiked: this.isLiked(this.coinTarget),
        confirmButtonId: 'story_coin_confirm_btn',
        showQuickCoinHint: false,
        onConfirmCoin: (count: number, selectLike: boolean) => {
          void this.confirmStoryCoin(count, selectLike);
        }
      })
    }
  }

  @Builder
  storyFavSheet() {
    PlayerFavPickSheetView({
      favFolders: this.favFolders,
      selectedIds: this.favSelectedIds,
      initialIds: this.favInitialIds,
      loading: this.favLoading,
      submitting: this.favSubmitting,
      loadError: this.favLoadError,
      loadErrorMsg: this.favLoadErrorMsg,
      listMaxHeight: this.storyFavListMaxHeight(),
      onToggleFolder: (f: FavFolderItem) => {
        this.toggleStoryFavFolder(f);
      },
      onConfirm: () => {
        this.commitStoryFavSelection(true);
      },
      onRetry: () => {
        const mid: number = this.favTargetMid > 0 ? this.favTargetMid : this.resolveCurrentUserMid();
        if (mid > 0 && this.favTargetAid > 0) {
          this.openStoryFavPicker(mid, this.favTargetAid, this.favTargetKey);
        }
      }
    })
  }

  @Builder
  storyActionRail(item: VideoCardItem, inMaterialScope: boolean) {
    Column({ space: this.storyRailItemSpace() }) {
      if (this.railPlan(item).toggle) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(this.actionRail.expanded ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_up'))
            .fontSize(this.storyCtrlMetrics().orbDetailIcon)
            .fontColor([this.sRailIcon(inMaterialScope)])
            .symbolShadow(this.sMinSymSh())
        }
        .width(this.storyOrbSize())
        .height(this.storyOrbSize())
        .borderRadius(this.storyOrbSize() / 2)
        .backgroundColor(this.sRailBg(inMaterialScope))
        .backgroundEffect(this.sRailEffect(inMaterialScope))
        .border(this.sRailBorder(inMaterialScope))
        .shadow(this.sRailShadow(inMaterialScope))
        .systemMaterial(this.sRailMaterial(inMaterialScope))
        .id('story_rail_toggle')
        .accessibilityText(this.actionRail.expanded ? '收起侧栏' : '展开侧栏')
        .onClick(() => { this.toggleStoryRail(); })
      }
      ForEach(this.railPlan(item).ids, (action: string) => {
        if (action === 'like') {
          Column({ space: this.isUltraShortStoryViewport() ? 1.5 : 2.5 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.hand_thumbsup_fill'))
                .fontSize(this.storyCtrlMetrics().orbLikeIcon)
                .fontColor([this.isLiked(item) ? Tokens.accent : this.sRailIcon(inMaterialScope)])
                .symbolShadow(this.sMinSymSh())
            }
            .width(this.storyOrbSize())
            .height(this.storyOrbSize())
            .borderRadius(this.storyOrbSize() / 2)
            .backgroundColor(this.sRailBg(inMaterialScope))
            .backgroundEffect(this.sRailEffect(inMaterialScope))
            .border(this.sRailBorder(inMaterialScope))
            .shadow(this.sRailShadow(inMaterialScope))
            .systemMaterial(this.sRailMaterial(inMaterialScope))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            if (this.railCaption('like') !== 'off' && this.storyCtrlMetrics().showRailLabels &&
              (!this.isUltraShortStoryViewport() || this.railCaption('like') === 'count') &&
              storyShouldShowActionCountLabel(this.isUltraShortStoryViewport(), this.slideLikeCount(item, this.itemMetaRev))) {
              Text(this.railCaption('like') === 'name' ? '点赞' : storyFormatActionLabel(this.slideLikeCount(item, this.itemMetaRev), '点赞'))
                .fontSize(this.storyCtrlMetrics().orbLabelFont)
                .minFontSize(8)
                .maxFontSize(this.storyCtrlMetrics().orbLabelFont)
                .maxFontScale(1.15)
                .maxLines(1)
                .textAlign(TextAlign.Center)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .textShadow({ radius: 6, color: '#B8000000', offsetY: 1 })
            }
          }
          .id('story_like_btn')
          .accessibilityText(storyBuildActionAccessibility('点赞', this.slideLikeCount(item, this.itemMetaRev)))
          .onClick(() => { this.toggleLikeCurrent(false); })
        } else if (action === 'comment') {
          Column({ space: this.isUltraShortStoryViewport() ? 1.5 : 2.5 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.message_fill'))
                .fontSize(this.storyCtrlMetrics().orbMsgIcon)
                .fontColor([this.sRailIcon(inMaterialScope)])
                .symbolShadow(this.sMinSymSh())
            }
            .width(this.storyOrbSize())
            .height(this.storyOrbSize())
            .borderRadius(this.storyOrbSize() / 2)
            .backgroundColor(this.sRailBg(inMaterialScope))
            .backgroundEffect(this.sRailEffect(inMaterialScope))
            .border(this.sRailBorder(inMaterialScope))
            .shadow(this.sRailShadow(inMaterialScope))
            .systemMaterial(this.sRailMaterial(inMaterialScope))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            if (this.railCaption('comment') !== 'off' && this.storyCtrlMetrics().showRailLabels &&
              (!this.isUltraShortStoryViewport() || this.railCaption('comment') === 'count') &&
              storyShouldShowActionCountLabel(this.isUltraShortStoryViewport(), this.slideReplyCount(item, this.itemMetaRev))) {
              Text(this.railCaption('comment') === 'name' ? '评论' : storyFormatActionLabel(this.slideReplyCount(item, this.itemMetaRev), '评论'))
                .fontSize(this.storyCtrlMetrics().orbLabelFont)
                .minFontSize(8)
                .maxFontSize(this.storyCtrlMetrics().orbLabelFont)
                .maxFontScale(1.15)
                .maxLines(1)
                .textAlign(TextAlign.Center)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .textShadow({ radius: 6, color: '#B8000000', offsetY: 1 })
            }
          }
          .id('story_comment_btn')
          .accessibilityText(storyBuildActionAccessibility('评论', this.slideReplyCount(item, this.itemMetaRev)))
          .onClick(() => { this.openCommentsCurrent(); })
        } else if (action === 'coin') {
          Column({ space: this.isUltraShortStoryViewport() ? 1.5 : 2.5 }) {
            Stack({ alignContent: Alignment.Center }) {
              BiliCoinIcon({
                filled: this.slideCoins(item, this.itemMetaRev).mine > 0,
                iconSize: this.storyCtrlMetrics().orbLikeIcon,
                tintColor: this.slideCoins(item, this.itemMetaRev).mine > 0 ? Tokens.accent : this.sRailIcon(inMaterialScope)
              })
            }
            .width(this.storyOrbSize())
            .height(this.storyOrbSize())
            .borderRadius(this.storyOrbSize() / 2)
            .backgroundColor(this.sRailBg(inMaterialScope))
            .backgroundEffect(this.sRailEffect(inMaterialScope))
            .border(this.sRailBorder(inMaterialScope))
            .shadow(this.sRailShadow(inMaterialScope))
            .systemMaterial(this.sRailMaterial(inMaterialScope))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            if (this.railCaption('coin') !== 'off' && this.storyCtrlMetrics().showRailLabels &&
              (!this.isUltraShortStoryViewport() || this.railCaption('coin') === 'count') &&
              storyShouldShowActionCountLabel(this.isUltraShortStoryViewport(), this.slideCoins(item, this.itemMetaRev).total)) {
              Text(this.railCaption('coin') === 'name' ? '投币' : storyFormatActionLabel(this.slideCoins(item, this.itemMetaRev).total, '投币'))
                .fontSize(this.storyCtrlMetrics().orbLabelFont)
                .minFontSize(8)
                .maxFontSize(this.storyCtrlMetrics().orbLabelFont)
                .maxFontScale(1.15)
                .maxLines(1)
                .textAlign(TextAlign.Center)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .textShadow({ radius: 6, color: '#B8000000', offsetY: 1 })
            }
          }
          .id('story_coin_btn')
          .accessibilityText(storyBuildActionAccessibility('投币', this.slideCoins(item, this.itemMetaRev).total))
          .onClick(() => { void this.openStoryCoinSheet(item); })
        } else if (action === 'fav') {
          Column({ space: this.isUltraShortStoryViewport() ? 1.5 : 2.5 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.star_fill'))
                .fontSize(this.storyCtrlMetrics().orbLikeIcon)
                .fontColor([this.isFaved(item) ? Tokens.accent : this.sRailIcon(inMaterialScope)])
                .symbolShadow(this.sMinSymSh())
            }
            .width(this.storyOrbSize())
            .height(this.storyOrbSize())
            .borderRadius(this.storyOrbSize() / 2)
            .backgroundColor(this.sRailBg(inMaterialScope))
            .backgroundEffect(this.sRailEffect(inMaterialScope))
            .border(this.sRailBorder(inMaterialScope))
            .shadow(this.sRailShadow(inMaterialScope))
            .systemMaterial(this.sRailMaterial(inMaterialScope))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            if (this.railCaption('fav') !== 'off' && this.storyCtrlMetrics().showRailLabels &&
              (!this.isUltraShortStoryViewport() || this.railCaption('fav') === 'count') &&
              storyShouldShowActionCountLabel(this.isUltraShortStoryViewport(), this.slideFavoriteCount(item, this.itemMetaRev))) {
              Text(this.railCaption('fav') === 'name' ? '收藏' : storyFormatActionLabel(this.slideFavoriteCount(item, this.itemMetaRev), '收藏'))
                .fontSize(this.storyCtrlMetrics().orbLabelFont)
                .minFontSize(8)
                .maxFontSize(this.storyCtrlMetrics().orbLabelFont)
                .maxFontScale(1.15)
                .maxLines(1)
                .textAlign(TextAlign.Center)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .textShadow({ radius: 6, color: '#B8000000', offsetY: 1 })
            }
          }
          .id('story_fav_btn')
          .accessibilityText(storyBuildActionAccessibility('收藏', this.slideFavoriteCount(item, this.itemMetaRev)))
          .onTouch((ev: TouchEvent) => {
            if (ev.type === TouchType.Down) {
              this.actionRailTouchActive = true;
            } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
              this.actionRailTouchActive = false;
            }
          })
          .priorityGesture(
            LongPressGesture({ repeat: false, duration: 300 })
              .onAction(() => {
                this.lastFavLongPressAt = Date.now();
                if (this.gestureHud.longPressBoosting) {
                  this.gestureHud.clearLongPressActiveFlags();
                  this.playbackSpeed = this.speedBeforeBoost;
                  this.dmHitBridge.setPlaybackSpeed(this.speedBeforeBoost);
                  const ctrl: AvPlayerController | null = this.activeCtrl();
                  if (ctrl !== null) {
                    ctrl.setSpeed(this.speedBeforeBoost);
                    ctrl.setLongPressBoostActive(false);
                  }
                }
                Haptics.long();
                void this.openFavCurrent(true);
              })
          )
          .onClick(() => {
            if (Date.now() - this.lastFavLongPressAt < 500) {
              return;
            }
            void this.openFavCurrent(false);
          })
        } else if (action === 'share') {
          Column({ space: this.isUltraShortStoryViewport() ? 1.5 : 2.5 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.arrowshape_turn_up_right'))
                .fontSize(this.storyCtrlMetrics().orbDetailIcon)
                .fontColor([this.sRailIcon(inMaterialScope)])
                .symbolShadow(this.sMinSymSh())
            }
            .width(this.storyOrbSize())
            .height(this.storyOrbSize())
            .borderRadius(this.storyOrbSize() / 2)
            .backgroundColor(this.sRailBg(inMaterialScope))
            .backgroundEffect(this.sRailEffect(inMaterialScope))
            .border(this.sRailBorder(inMaterialScope))
            .shadow(this.sRailShadow(inMaterialScope))
            .systemMaterial(this.sRailMaterial(inMaterialScope))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            if (this.railCaption('share') !== 'off' && this.storyCtrlMetrics().showRailLabels && !this.isUltraShortStoryViewport()) {
              Text('分享')
                .fontSize(this.storyCtrlMetrics().orbLabelFont)
                .minFontSize(8)
                .maxFontSize(this.storyCtrlMetrics().orbLabelFont)
                .maxFontScale(1.15)
                .maxLines(1)
                .textAlign(TextAlign.Center)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .textShadow({ radius: 6, color: '#B8000000', offsetY: 1 })
            }
          }
          .id('story_share_btn')
          .accessibilityText('分享')
          .onClick(() => { this.openStoryShareSheet(item); })
        } else if (action === 'detail') {
          Column({ space: this.isUltraShortStoryViewport() ? 1.5 : 2.5 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.info_circle'))
                .fontSize(this.storyCtrlMetrics().orbDetailIcon)
                .fontColor([this.sRailIcon(inMaterialScope)])
                .symbolShadow(this.sMinSymSh())
            }
            .width(this.storyOrbSize())
            .height(this.storyOrbSize())
            .borderRadius(this.storyOrbSize() / 2)
            .backgroundColor(this.sRailBg(inMaterialScope))
            .backgroundEffect(this.sRailEffect(inMaterialScope))
            .border(this.sRailBorder(inMaterialScope))
            .shadow(this.sRailShadow(inMaterialScope))
            .systemMaterial(this.sRailMaterial(inMaterialScope))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            if (this.railCaption('detail') !== 'off' && this.storyCtrlMetrics().showRailLabels && !this.isUltraShortStoryViewport()) {
              Text('详情')
                .fontSize(this.storyCtrlMetrics().orbLabelFont)
                .minFontSize(8)
                .maxFontSize(this.storyCtrlMetrics().orbLabelFont)
                .maxFontScale(1.15)
                .maxLines(1)
                .textAlign(TextAlign.Center)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .textShadow({ radius: 6, color: '#B8000000', offsetY: 1 })
            }
          }
          .id('story_detail_btn')
          .accessibilityText('详情')
          .onClick(() => { this.openDetailCurrent(); })
        }
      }, (action: string) => action)
    }
    .alignItems(HorizontalAlign.Center)
    .clip(false)
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        this.actionRailTouchActive = true;
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        this.actionRailTouchActive = false;
      }
    })
  }

  /** 竖屏互动栏原生沉浸光感 TabBar 容器（置于暗色主题作用域内激活 API 26 硬件 ImmersiveMaterial 实时折射映射，确保浅色系统模式下在暗画面上图标依然明亮清晰，亮画面下自动反色） */
  @Builder
  storyCenterPlayOrb(inScope: boolean) {
    if (this.centerPlayBtnMinimal || this.isStoryMinimalChrome()) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.play_fill'))
          .fontSize(this.storyCtrlMetrics().centerPlayMinimalIcon)
          .maxFontScale(1.15)
          .fontColor(['#F2FFFFFF'])
          .symbolShadow(Mat.videoMinimalSymbolShadow())
      }
      .id('story_center_play_minimal')
      .accessibilityText('播放')
      .width(this.storyCtrlMetrics().centerPlaySize)
      .height(this.storyCtrlMetrics().centerPlaySize)
      .clip(false)
      .backgroundColor(Color.Transparent)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.88 })
      .onClick(() => {
        this.resumeCurrentPlayback(true);
      })
    } else {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.play_fill'))
          .fontSize(this.storyCtrlMetrics().centerPlayOrbIcon)
          .maxFontScale(1.15)
          .fontColor([this.sCtrlIcon(inScope, '#E6FFFFFF')])
      }
      .id('story_center_play_orb')
      .accessibilityText('播放')
      .width(this.storyCtrlMetrics().centerPlaySize)
      .height(this.storyCtrlMetrics().centerPlaySize)
      .borderRadius(this.storyCtrlMetrics().centerPlaySize / 2)
      .backgroundColor(this.sCtrlBg(inScope, '#66000000'))
      .backgroundEffect(this.sCtrlEffect(inScope))
      .border(this.sCtrlBorder(inScope, { width: 1, color: '#33FFFFFF' }))
      .shadow(this.sCtrlShadow(inScope))
      .systemMaterial(this.sCtrlMaterial(inScope))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
      .onClick(() => {
        this.resumeCurrentPlayback(true);
      })
    }
  }

  @Builder
  storyCenterPlayTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.storyCenterPlayOrb(true)
      }
      .width('100%')
      .height('100%')
      .padding(12)
      .clip(false)
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  storySendDmPillInner(inScope: boolean) {
    Row({ space: 4 }) {
      SymbolGlyph($r('sys.symbol.message'))
        .fontSize(this.storyCtrlMetrics().sendDmIcon)
        .fontColor([this.sCtrlIcon(inScope, '#E6FFFFFF')])
        .symbolShadow(this.sMinSymSh())
      Text('发弹幕')
        .fontSize(this.storyCtrlMetrics().sendDmFont)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.sCtrlFg(inScope, '#E6FFFFFF'))
        .textShadow(this.sMinTxtSh())
        .maxLines(1)
    }
    .height(this.storyCtrlMetrics().sendDmHeight)
    .padding({ left: this.storyCtrlMetrics().sendDmPadLeft, right: this.storyCtrlMetrics().sendDmPadRight })
    .borderRadius(this.storyCtrlMetrics().sendDmHeight / 2)
    .backgroundColor(this.sCtrlBg(inScope, '#2EFFFFFF'))
    .backgroundEffect(this.sCtrlEffect(inScope))
    .border(this.sCtrlBorder(inScope, { width: 0.5, color: '#26FFFFFF' }))
    .shadow(this.sCtrlShadow(inScope))
    .systemMaterial(this.sCtrlMaterial(inScope))
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .id('story_send_dm_btn')
    .onClick(() => {
      Haptics.tap();
      this.dmComposeOpen = true;
    })
  }

  @Builder
  storySendDmPillTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.storySendDmPillInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  storyTopBarInner(inScope: boolean) {
    Column({ space: 6 }) {
      Row({ space: this.storyCtrlMetrics().topRowSpace }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(this.storyCtrlMetrics().topBackIcon)
            .fontColor([this.sCtrlIcon(inScope, '#FFFFFF')])
            .symbolShadow(this.sMinSymSh())
        }
        .width(this.storyCtrlMetrics().topBackSize)
        .height(this.storyCtrlMetrics().topBackSize)
        .borderRadius(this.storyCtrlMetrics().topBackSize / 2)
        .backgroundColor(this.sCtrlBg(inScope, '#59000000'))
        .backgroundEffect(this.sCtrlEffect(inScope))
        .border(this.sCtrlBorder(inScope))
        .shadow(this.sCtrlShadow(inScope))
        .systemMaterial(this.sCtrlMaterial(inScope))
        .flexShrink(0)
        .id('story_back_btn')
        .onClick(() => {
          if (this.popCommitted) {
            return;
          }
          Haptics.tap();
          const hadPushInFlight: boolean = this.heroPushRunning;
          if (hadPushInFlight) {
            this.finishActiveHeroPushIfAny();
          }
          if (this.bgListenCtrl.tryHandoffOnLeave(hadPushInFlight)) {
            return;
          }
          this.armStoryPopDeferOnLeave(false);
          this.triggerPopWithVisualPrep(hadPushInFlight);
        })

        if (this.storyOnlinePlacement() === 'top_inline') {
          StoryOnlineWatchingPill({
            onlineText: this.onlineTotal,
            inlineMode: true,
            compact: this.isUltraShortStoryViewport(),
            inScope: inScope,
            immersiveActive: this.isStoryControlsImmersiveActive(),
            themeDark: this.themeDark,
            materialQuality: this.materialQuality,
            glassStrength: this.glassStrength,
            controlScale: this.storyCtrlMetrics().scale,
            minimalChrome: this.isStoryMinimalChrome()
          })
        }

        Blank()

        if (this.pureImmersiveMode) {
          Row({ space: 0 }) {
            Text(storyIsPureDanmakuEffectivelyOn(this.storyDanmakuOn, this.storyPureShowDanmaku) ? '弹' : '弹关')
              .id('story_pure_dm_toggle_btn')
              .fontSize(this.storyCtrlMetrics().topDmFont)
              .fontWeight(FontWeight.Medium)
              .fontColor(storyIsPureDanmakuEffectivelyOn(this.storyDanmakuOn, this.storyPureShowDanmaku)
                ? Tokens.accent
                : this.sCtrlSubFg(inScope, '#CCFFFFFF'))
              .textShadow(this.sMinTxtSh())
              .maxLines(1)
              .padding({ left: this.storyCtrlMetrics().topDmPadLeft, right: this.storyCtrlMetrics().topDmPadRight, top: 4, bottom: 4 })
              .onClick(() => {
                this.toggleStoryPureDanmaku();
              })
              .gesture(
                LongPressGesture({ repeat: false, duration: 350 })
                  .onAction(() => {
                    Haptics.tap();
                    this.dmSettingsSheetOpen = true;
                  })
              )
            Row()
              .width(0.5)
              .height(this.storyCtrlMetrics().topDmDividerH)
              .backgroundColor(Mat.videoCtrlDivider(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.gearshape'))
                .fontSize(this.storyCtrlMetrics().topDmGearIcon)
                .fontColor([this.sCtrlIcon(inScope, '#E6FFFFFF')])
                .symbolShadow(this.sMinSymSh())
            }
            .width(this.storyCtrlMetrics().topDmGearWidth)
            .height(this.storyCtrlMetrics().topPillHeight)
            .padding({ right: 2 })
            .id('story_pure_dm_settings_btn')
            .accessibilityText('纯净模式弹幕设置')
            .onClick(() => {
              Haptics.tap();
              this.dmSettingsSheetOpen = true;
            })
          }
          .height(this.storyCtrlMetrics().topPillHeight)
          .borderRadius(this.storyCtrlMetrics().topPillHeight / 2)
          .backgroundColor(this.sCtrlBg(inScope, '#73000000'))
          .backgroundEffect(this.sCtrlEffect(inScope))
          .border(this.sCtrlBorder(inScope, { width: 0.5, color: '#4DFFFFFF' }))
          .shadow(this.sCtrlShadow(inScope))
          .systemMaterial(this.sCtrlMaterial(inScope))
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)

          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.arrow_down_right_and_arrow_up_left'))
              .fontSize(this.storyCtrlMetrics().sendDmIcon)
              .fontColor([this.sCtrlIcon(inScope, '#FFFFFF')])
              .symbolShadow(this.sMinSymSh())
            Text('退出纯净')
              .fontSize(this.storyCtrlMetrics().topPillFont)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.sCtrlFg(inScope, '#FFFFFF'))
              .textShadow(this.sMinTxtSh())
          }
          .height(this.storyCtrlMetrics().topPillHeight)
          .padding({ left: this.storyCtrlMetrics().topQualityPadLeft + 1, right: this.storyCtrlMetrics().topQualityPadLeft + 1 })
          .borderRadius(this.storyCtrlMetrics().topPillHeight / 2)
          .backgroundColor(this.sCtrlBg(inScope, '#73000000'))
          .backgroundEffect(this.sCtrlEffect(inScope))
          .border(this.sCtrlBorder(inScope, { width: 0.5, color: '#4DFFFFFF' }))
          .shadow(this.sCtrlShadow(inScope))
          .systemMaterial(this.sCtrlMaterial(inScope))
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .id('story_exit_immersive_btn')
          .onClick(() => {
            this.setPureImmersiveMode(false);
          })
        } else {
          if (this.activeSlideIsVr || this.activeSlideVrOn) {
            Text('360°')
              .fontSize(this.storyCtrlMetrics().topPillFont)
              .fontWeight(this.activeSlideVrOn ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.activeSlideVrOn ? '#FFFFFF' : this.sCtrlFg(inScope, '#FFFFFF'))
              .textShadow(this.activeSlideVrOn ? Mat.videoNoShadow() : this.sMinTxtSh())
              .height(this.storyCtrlMetrics().topPillHeight)
              .padding({ left: this.storyCtrlMetrics().topQualityPadLeft, right: this.storyCtrlMetrics().topQualityPadLeft })
              .borderRadius(this.storyCtrlMetrics().topPillHeight / 2)
              .backgroundColor(this.activeSlideVrOn ? '#CCFB7299' : this.sCtrlBg(inScope, '#59000000'))
              .backgroundEffect(this.activeSlideVrOn ? undefined : this.sCtrlEffect(inScope))
              .border(this.activeSlideVrOn
                ? { width: 0.5, color: '#E6FB7299' }
                : this.sCtrlBorder(inScope, { width: 0.5, color: '#33FFFFFF' }))
              .shadow(this.activeSlideVrOn ? undefined : this.sCtrlShadow(inScope))
              .systemMaterial(this.activeSlideVrOn ? Mat.empty() : this.sCtrlMaterial(inScope))
              .textAlign(TextAlign.Center)
              .flexShrink(0)
              .onClick(() => {
                this.toggleCurrentVrMode();
              })
          }

          // 二合一弹幕开关与样式设置胶囊（置于清晰度控件前方，对齐横屏全屏布局）
          Row({ space: 0 }) {
            Text(this.storyDanmakuOn ? '弹' : '弹关')
              .id('story_dm_toggle_btn')
              .fontSize(this.storyCtrlMetrics().topDmFont)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.storyDanmakuOn ? Tokens.accent : this.sCtrlSubFg(inScope, '#CCFFFFFF'))
              .textShadow(this.sMinTxtSh())
              .maxLines(1)
              .padding({ left: this.storyCtrlMetrics().topDmPadLeft, right: this.storyCtrlMetrics().topDmPadRight, top: 4, bottom: 4 })
              .onClick(() => {
                this.toggleStoryDanmaku();
              })
              .gesture(
                LongPressGesture({ repeat: false, duration: 350 })
                  .onAction(() => {
                    Haptics.tap();
                    this.dmSettingsSheetOpen = true;
                  })
              )
            Row()
              .width(0.5)
              .height(this.storyCtrlMetrics().topDmDividerH)
              .backgroundColor(Mat.videoCtrlDivider(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.gearshape'))
                .fontSize(this.storyCtrlMetrics().topDmGearIcon)
                .fontColor([this.sCtrlIcon(inScope, '#E6FFFFFF')])
                .symbolShadow(this.sMinSymSh())
            }
            .width(this.storyCtrlMetrics().topDmGearWidth)
            .height(this.storyCtrlMetrics().topPillHeight)
            .padding({ right: 2 })
            .id('story_dm_settings_btn')
            .accessibilityText('弹幕设置')
            .onClick(() => {
              Haptics.tap();
              this.dmSettingsSheetOpen = true;
            })
          }
          .height(this.storyCtrlMetrics().topPillHeight)
          .borderRadius(this.storyCtrlMetrics().topPillHeight / 2)
          .backgroundColor(this.sCtrlBg(inScope, '#59000000'))
          .backgroundEffect(this.sCtrlEffect(inScope))
          .border(this.sCtrlBorder(inScope, { width: 0.5, color: '#33FFFFFF' }))
          .shadow(this.sCtrlShadow(inScope))
          .systemMaterial(this.sCtrlMaterial(inScope))
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)

          Row({ space: 4 }) {
            Text(this.activeQuality > 0
              ? storyQualityLabel(this.activeQuality)
              : storyQualityLabel(this.resolveStoryQuality()))
              .fontSize(this.storyCtrlMetrics().topPillFont)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.sCtrlFg(inScope, '#FFFFFF'))
              .textShadow(this.sMinTxtSh())
              .maxLines(1)
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(this.storyCtrlMetrics().topChevronIcon)
              .fontColor([this.isStoryMinimalChrome() ? '#CCFFFFFF' : Mat.videoCtrlSubIcon(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#CCFFFFFF')])
              .symbolShadow(this.sMinSymSh())
          }
          .height(this.storyCtrlMetrics().topPillHeight)
          .padding({ left: this.storyCtrlMetrics().topQualityPadLeft, right: this.storyCtrlMetrics().topQualityPadRight })
          .borderRadius(this.storyCtrlMetrics().topPillHeight / 2)
          .backgroundColor(this.sCtrlBg(inScope, '#59000000'))
          .backgroundEffect(this.sCtrlEffect(inScope))
          .border(this.sCtrlBorder(inScope, { width: 0.5, color: '#33FFFFFF' }))
          .shadow(this.sCtrlShadow(inScope))
          .systemMaterial(this.sCtrlMaterial(inScope))
          .flexShrink(0)
          .id('story_quality_btn')
          .onClick(() => {
            Haptics.tap();
            this.qualitySheetOpen = true;
          })

          if (this.shouldShowStoryTopSubtitlePill()) {
            StoryTopSubtitlePill({
              subModel: this.subModel,
              stageW: this.stageW,
              immersive: this.isStoryControlsImmersiveActive(),
              inScope: inScope,
              themeDark: this.themeDark,
              materialQuality: this.materialQuality,
              pillFontSize: this.storyCtrlMetrics().topDmFont,
              pillPadH: this.storyCtrlMetrics().topSubPadH,
              pillHeight: this.storyCtrlMetrics().topPillHeight,
              minimalChrome: this.isStoryMinimalChrome(),
              onTap: () => { this.handleStorySubtitleBtnTrigger('tap'); },
              onLongTap: () => { this.handleStorySubtitleBtnTrigger('long_press'); },
              onTouchActive: (active: boolean) => { this.actionRailTouchActive = active; }
            })
          }

          if (this.playerQuickAudioBtn) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.headphones'))
                .fontSize(this.storyCtrlMetrics().topActionIcon)
                .fontColor([this.sCtrlIcon(inScope, '#E6FFFFFF')])
                .symbolShadow(this.sMinSymSh())
            }
            .width(this.storyCtrlMetrics().topActionSize)
            .height(this.storyCtrlMetrics().topActionSize)
            .borderRadius(this.storyCtrlMetrics().topActionSize / 2)
            .backgroundColor(this.sCtrlBg(inScope, '#59000000'))
            .backgroundEffect(this.sCtrlEffect(inScope))
            .border(this.sCtrlBorder(inScope, { width: 0.5, color: '#33FFFFFF' }))
            .shadow(this.sCtrlShadow(inScope))
            .systemMaterial(this.sCtrlMaterial(inScope))
            .flexShrink(0)
            .id('story_top_audio_btn')
            .accessibilityText('转为听音乐模式')
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              this.handoffCurrentToMusicPlayer();
            })
          }

          // 纯净沉浸图标按钮（默认常驻；启用单击纯净或双指长按并手动勾选隐藏按钮时收起，暂停或单击/返回键仍可退出）
          if (storyShouldShowTopImmersiveBtn(this.storyTwoFingerImmersive, this.storyTapMode, this.storyHideImmersiveBtn)) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.eye_slash'))
                .fontSize(this.storyCtrlMetrics().topActionIcon)
                .fontColor([this.sCtrlIcon(inScope, '#E6FFFFFF')])
                .symbolShadow(this.sMinSymSh())
            }
            .width(this.storyCtrlMetrics().topActionSize)
            .height(this.storyCtrlMetrics().topActionSize)
            .borderRadius(this.storyCtrlMetrics().topActionSize / 2)
            .backgroundColor(this.sCtrlBg(inScope, '#59000000'))
            .backgroundEffect(this.sCtrlEffect(inScope))
            .border(this.sCtrlBorder(inScope, { width: 0.5, color: '#33FFFFFF' }))
            .shadow(this.sCtrlShadow(inScope))
            .systemMaterial(this.sCtrlMaterial(inScope))
            .flexShrink(0)
            .id('story_immersive_btn')
            .accessibilityText('纯净沉浸模式')
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              this.setPureImmersiveMode(true);
            })
          }

          // Story 更多操作入口（含稍后再看 / 复制链接 / 进入详情 / 不感兴趣）
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
              .fontSize(this.storyCtrlMetrics().topMoreIcon)
              .fontColor([this.sCtrlIcon(inScope, '#E6FFFFFF')])
              .symbolShadow(this.sMinSymSh())
          }
          .width(this.storyCtrlMetrics().topActionSize)
          .height(this.storyCtrlMetrics().topActionSize)
          .borderRadius(this.storyCtrlMetrics().topActionSize / 2)
          .backgroundColor(this.sCtrlBg(inScope, '#59000000'))
          .backgroundEffect(this.sCtrlEffect(inScope))
          .border(this.sCtrlBorder(inScope, { width: 0.5, color: '#33FFFFFF' }))
          .shadow(this.sCtrlShadow(inScope))
          .systemMaterial(this.sCtrlMaterial(inScope))
          .flexShrink(0)
          .id('story_more_btn')
          .accessibilityText('更多操作')
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            Haptics.tap();
            this.mediaCtrl.refreshQuickModel(true);
            this.moreSheetOpen = true;
          })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)

      if (this.hasStoryTopSecondRow()) {
        Row({ space: 6 }) {
          if (this.hasStoryOnlineSecondRow()) {
            StoryOnlineWatchingPill({
              onlineText: this.onlineTotal,
              inlineMode: false,
              compact: this.isUltraShortStoryViewport(),
              inScope: inScope,
              immersiveActive: this.isStoryControlsImmersiveActive(),
              themeDark: this.themeDark,
              materialQuality: this.materialQuality,
              glassStrength: this.glassStrength,
              controlScale: this.storyCtrlMetrics().scale,
              minimalChrome: this.isStoryMinimalChrome()
            })
          }
          Blank()
          if (this.sleepModeMin !== 0 && !this.pureImmersiveMode) {
            SleepTimerTopPill({
              pillId: 'story_top_sleep_pill',
              fontSize: Math.max(10.5, this.storyCtrlMetrics().topPillFont - 0.5),
              padH: 8,
              padV: 3,
              inScope: inScope,
              immersiveActive: this.isStoryControlsImmersiveActive(),
              themeDark: this.themeDark,
              materialQuality: this.materialQuality,
              minimalChrome: this.isStoryMinimalChrome(),
              onTap: () => {
                this.sleepTimerSheetOpen = true;
              }
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)
      }

      // 360° 全景快捷操控胶囊栏（仅全景模式生效，靠右收拢避免遮挡画面主体与弹幕）
      if (this.activeSlideVrOn && !this.pureImmersiveMode) {
        Row({ space: 6 }) {
          Text(this.vrDragLocked ? '切视频' : '自由拖')
            .fontSize(this.storyCtrlMetrics().topVrFont)
            .fontWeight(this.vrDragLocked ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.vrDragLocked ? '#FFFFFF' : this.sCtrlFg(inScope, '#FFFFFF'))
            .textShadow(this.vrDragLocked ? Mat.videoNoShadow() : this.sMinTxtSh())
            .padding({ left: this.storyCtrlMetrics().topVrPadH, right: this.storyCtrlMetrics().topVrPadH, top: this.storyCtrlMetrics().topVrPadV, bottom: this.storyCtrlMetrics().topVrPadV })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.vrDragLocked ? '#CCFB7299' : this.sCtrlBg(inScope, '#73000000'))
            .backgroundEffect(this.vrDragLocked ? undefined : this.sCtrlEffect(inScope))
            .border(this.vrDragLocked
              ? { width: 0.5, color: '#E6FB7299' }
              : this.sCtrlBorder(inScope, { width: 0.5, color: '#38FFFFFF' }))
            .shadow(this.vrDragLocked ? undefined : this.sCtrlShadow(inScope))
            .systemMaterial(this.vrDragLocked ? Mat.empty() : this.sCtrlMaterial(inScope))
            .onClick(() => {
              this.toggleVrDragLock();
            })
          Text(vrProjectionLabel(this.vrProjectionMode))
            .fontSize(this.storyCtrlMetrics().topVrFont)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.sCtrlFg(inScope, '#FFFFFF'))
            .textShadow(this.sMinTxtSh())
            .padding({ left: this.storyCtrlMetrics().topVrPadH, right: this.storyCtrlMetrics().topVrPadH, top: this.storyCtrlMetrics().topVrPadV, bottom: this.storyCtrlMetrics().topVrPadV })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.sCtrlBg(inScope, '#73000000'))
            .backgroundEffect(this.sCtrlEffect(inScope))
            .border(this.sCtrlBorder(inScope, { width: 0.5, color: '#38FFFFFF' }))
            .shadow(this.sCtrlShadow(inScope))
            .systemMaterial(this.sCtrlMaterial(inScope))
            .onClick(() => {
              this.setCurrentVrProjection((this.vrProjectionMode + 1) % 3);
            })
          Row({ space: 4 }) {
            Circle()
              .width(this.storyCtrlMetrics().topVrDotSize)
              .height(this.storyCtrlMetrics().topVrDotSize)
              .fill(this.vrGyroOn ? Tokens.accent : '#80FFFFFF')
            Text('陀螺仪')
              .fontSize(this.storyCtrlMetrics().topVrFont)
              .fontColor(this.vrGyroOn ? '#FFFFFF' : this.sCtrlFg(inScope, '#FFFFFF'))
              .textShadow(this.vrGyroOn ? Mat.videoNoShadow() : this.sMinTxtSh())
          }
          .padding({ left: Math.max(4, this.storyCtrlMetrics().topVrPadH - 1), right: this.storyCtrlMetrics().topVrPadH, top: this.storyCtrlMetrics().topVrPadV, bottom: this.storyCtrlMetrics().topVrPadV })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.vrGyroOn ? '#73FB7299' : this.sCtrlBg(inScope, '#73000000'))
          .backgroundEffect(this.vrGyroOn ? undefined : this.sCtrlEffect(inScope))
          .border(this.vrGyroOn
            ? { width: 0.5, color: '#99FB7299' }
            : this.sCtrlBorder(inScope, { width: 0.5, color: '#38FFFFFF' }))
          .shadow(this.vrGyroOn ? undefined : this.sCtrlShadow(inScope))
          .systemMaterial(this.vrGyroOn ? Mat.empty() : this.sCtrlMaterial(inScope))
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.toggleCurrentVrGyro();
          })
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(this.storyCtrlMetrics().topVrFont)
              .fontColor([this.sCtrlIcon(inScope, '#FFFFFF')])
              .symbolShadow(this.sMinSymSh())
            Text('回正')
              .fontSize(this.storyCtrlMetrics().topVrFont)
              .fontColor(this.sCtrlFg(inScope, '#FFFFFF'))
              .textShadow(this.sMinTxtSh())
          }
          .padding({ left: Math.max(4, this.storyCtrlMetrics().topVrPadH - 1), right: this.storyCtrlMetrics().topVrPadH, top: this.storyCtrlMetrics().topVrPadV, bottom: this.storyCtrlMetrics().topVrPadV })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.sCtrlBg(inScope, '#73000000'))
          .backgroundEffect(this.sCtrlEffect(inScope))
          .border(this.sCtrlBorder(inScope, { width: 0.5, color: '#38FFFFFF' }))
          .shadow(this.sCtrlShadow(inScope))
          .systemMaterial(this.sCtrlMaterial(inScope))
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.recenterCurrentVr();
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .hitTestBehavior(HitTestMode.Transparent)
      }
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  storyTopBarTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Column() {
        this.storyTopBarInner(true)
      }
      .width('100%')
      .height('100%')
      .padding({ left: 14, right: 14 + this.titleBtnRightReserveVp, top: 10, bottom: 10 })
      .justifyContent(FlexAlign.Start)
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  storyActionRailTabBar(item: VideoCardItem) {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.storyActionRail(item, true)
      }
      .width('100%')
      .height('100%')
      .padding({ left: 6, right: 6, top: this.storyRailHostPadV(), bottom: this.storyRailHostPadV() })
      .clip(false)
      .backgroundColor(Color.Transparent)
    }
  }

  @Builder
  storyActionRailHost(item: VideoCardItem) {
    if (this.useNativeStoryRailGlass()) {
      WithTheme({ colorMode: ThemeColorMode.DARK }) {
        Tabs({ barPosition: BarPosition.End }) {
          TabContent() {
            Column()
              .width('100%')
              .height('100%')
              .backgroundColor(Color.Transparent)
              .hitTestBehavior(HitTestMode.None)
          }
          .tabBar(this.storyActionRailTabBar(item))
        }
        .vertical(false)
        .scrollable(false)
        .barOverlap(true)
        .barBackgroundColor(Color.Transparent)
        .barBackgroundBlurStyle(BlurStyle.NONE)
        .barWidth('100%')
        .barHeight('100%')
        .divider(null)
        .width(this.storyRailHostWidth())
        .height(this.storyRailHostHeight())
        .clip(false)
        .backgroundColor(Color.Transparent)
      }
    } else {
      WithTheme({ colorMode: ThemeColorMode.DARK }) {
        Stack({ alignContent: Alignment.Center }) {
          this.storyActionRail(item, false)
        }
        .width(this.storyRailHostWidth())
        .height(this.storyRailHostHeight())
        .padding({ left: 6, right: 6, top: this.storyRailHostPadV(), bottom: this.storyRailHostPadV() })
        .clip(false)
        .backgroundColor(Color.Transparent)
      }
    }
  }

  @Builder
  storyCommentSheet() {
    StoryCommentSheetView({
      getStack: (): NavPathStack => this.stack,
      controller: this.commentCtrl,
      oid: this.commentTargetOid,
      ownerMid: this.commentTargetOwnerMid,
      maxTimestampSec: this.storyVideoDurationSec(),
      compact: this.isCompactStoryCommentSheet(),
      expanded: this.commentSheetExpanded,
      flushDocked: this.isStoryCommentFullWidthDocked(),
      hdsOn: this.isCommentGlassActive(),
      themeDark: this.themeDark,
      onToggleExpand: () => {
        this.toggleStoryCommentExpanded();
      },
      onRequestClose: () => {
        this.closeStoryCommentSheet();
      },
      onJumpTimestamp: (ts: number, label: string) => {
        this.jumpStoryTimestamp(ts, label);
      },
      onServerTotalChange: (oid: string, total: number, closed: boolean) => {
        this.applyCommentServerTotal(oid, total, closed);
      }
    })
  }

  @Builder
  storyMoreSheet() {
    StoryMoreSheetView({
      mediaModel: this.mediaQuickModel,
      videoBvid: this.itemMetaRev >= 0 && this.currentItem() !== null ? this.resolveItemBvid(this.currentItem() as VideoCardItem) : '',
      videoAid: this.itemMetaRev >= 0 && this.currentItem() !== null ? (this.currentItem() as VideoCardItem).aid : 0,
      videoTitle: this.itemMetaRev >= 0 && this.currentItem() !== null ? (this.currentItem() as VideoCardItem).title : '',
      ownerName: this.itemMetaRev >= 0 && this.currentItem() !== null ? (this.currentItem() as VideoCardItem).ownerName : '',
      ownerMid: this.itemMetaRev >= 0 && this.currentItem() !== null ? (this.currentItem() as VideoCardItem).ownerMid : 0,
      zoneName: this.itemMetaRev >= 0 && this.currentItem() !== null ? (this.currentItem() as VideoCardItem).tname : '',
      hasValidVideo: this.currentItem() !== null,
      isLandscapeVideo: this.isCurrentStoryLandscapeVideo(),
      alreadyMarked: this.isCurrentStoryDisliked(),
      autoNextEnabled: this.playbackRev >= 0 ? PrefsStore.settings().notInterestedAutoNext : true,
      subtitleActive: this.subModel.asrLoading || (this.subModel.subtitleOn && this.subModel.activeSubIdx >= 0 && this.subModel.tracks.length > 0),
      subtitleStatusText: this.playbackRev >= 0 && this.subModel.tracks.length >= 0 ? this.subCtrl.statusText() : '',
      sponsorActive: this.playbackRev >= 0 && this.sponsorModel.segments.length >= 0 && this.sponsorModel.draftStartSec >= -1
        ? this.sponsorCtrl.isMoreEntryActive() : false,
      sponsorStatusText: this.playbackRev >= 0 && this.sponsorModel.segments.length >= 0 && this.sponsorModel.draftStartSec >= -1
        ? this.sponsorCtrl.moreSummaryText() : '',
      sponsorBadgeText: this.playbackRev >= 0 && this.sponsorModel.segments.length >= 0 && this.sponsorModel.draftStartSec >= -1
        ? this.sponsorCtrl.moreBadgeText() : '',
      screenLocked: this.screenLocked,
      pureImmersiveMode: this.pureImmersiveMode,
      bottomInset: this.bottomInset,
      onBrightnessChange: (pct: number, mode: SliderChangeMode) => {
        this.mediaCtrl.onBrightnessSliderChange(pct, mode);
      },
      onResetAutoBrightness: () => {
        this.mediaCtrl.resetBrightnessToAuto();
        Toast.playerInfo('已恢复系统自动亮度');
      },
      onVolumeChange: (pct: number, mode: SliderChangeMode) => {
        this.mediaCtrl.onVolumeSliderChange(pct, mode);
      },
      onToggleMute: () => {
        this.mediaCtrl.toggleMuteFromSheet();
      },
      onWatchLater: () => {
        const it: VideoCardItem | null = this.currentItem();
        if (it !== null) { storyToggleWatchLaterAction(this.resolveItemBvid(it), it.aid); }
      },
      onCopyLink: () => {
        const it: VideoCardItem | null = this.currentItem();
        this.moreSheetOpen = false;
        if (it !== null) { storyCopyVideoLink(this.resolveItemBvid(it), it.aid, it.isBangumi === true, it.epId ?? 0); }
      },
      onOpenDetail: () => { this.moreSheetOpen = false; this.openDetailCurrent(); },
      onOpenLandscapeFullscreen: () => { this.moreSheetOpen = false; this.openLandscapeFullscreenCurrent(); },
      onOpenMusicPlayer: () => { this.moreSheetOpen = false; this.handoffCurrentToMusicPlayer(); },
      onOpenSleepTimer: () => {
        this.moreSheetOpen = false;
        this.mediaCtrl.onMoreSheetClosed();
        this.sleepTimerSheetOpen = true;
      },
      onCaptureVideoFrame: () => { void this.captureCurrentStoryFrame(); },
      onOpenQuality: () => { this.moreSheetOpen = false; this.qualitySheetOpen = true; },
      onOpenSubtitle: () => { this.moreSheetOpen = false; this.subtitleSheetOpen = true; },
      onOpenSponsor: () => { this.moreSheetOpen = false; this.sponsorSheetOpen = true; },
      onToggleScreenLock: () => { this.setStoryScreenLocked(!this.screenLocked, true); },
      onTogglePureImmersive: () => { this.moreSheetOpen = false; this.setPureImmersiveMode(!this.pureImmersiveMode); },
      onToggleAutoNext: (enabled: boolean) => { setNotInterestedAutoNextPref(enabled); },
      onSelectNotInterested: (reason: VideoNotInterestedReason) => { this.handleStoryNotInterested(reason); }
    })
  }

  @Builder
  storyQualitySheet() {
    // 单层 Column 交由 bindSheet 内置 SheetScroll 垂直滚动，避免多档清晰度或高显示比例下嵌套 Scroll 滑不动
    Column({ space: 8 }) {
        Row({ space: 8 }) {
          Text('竖屏清晰度与全景')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Blank()
          if (this.storyFeedSourceLabel !== '') {
            Text('推荐源：' + this.storyFeedSourceLabel)
              .fontSize(11)
              .fontColor(Tokens.accent)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
          }
        }
        .width('100%')
        .padding({ bottom: 4 })
        .alignItems(VerticalAlign.Center)

        // 360° 全景 / VR 手动适配开关（置顶免截断，支持未打标的全景视频手动切换）
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text('360° 全景模式')
              .fontSize(Tokens.fsBody)
              .fontWeight(this.activeSlideVrOn ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.activeSlideVrOn ? Tokens.accent : Tokens.fg)
            Text(this.activeSlideVrOn ? '已开启球面全景渲染与视角交互' : '手动开启全景视角适配（VR 视频将自动开启）')
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Text(this.activeSlideVrOn ? '已开启' : '未开启')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.activeSlideVrOn ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.activeSlideVrOn ? Tokens.accent : Tokens.surface)
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        .borderRadius(Tokens.rCard)
        .backgroundColor(this.activeSlideVrOn ? Tokens.accentSoft : Tokens.surface2)
        .onClick(() => {
          this.qualitySheetOpen = false;
          this.toggleCurrentVrMode();
        })

        // 转为听音乐模式（关闭画面并以全屏听音乐页续播当前进度）
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.headphones'))
            .fontSize(18)
            .fontColor([Tokens.accent])
          Column({ space: 2 }) {
            Text('转为听音乐模式')
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
            Text('关闭画面并在听音乐页续听当前进度')
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Text('转听音乐')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accentInk)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
        }
        .id('story_sheet_listen_music_btn')
        .width('100%')
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        .borderRadius(Tokens.rCard)
        .backgroundColor(Tokens.surface2)
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          this.handoffCurrentToMusicPlayer();
        })

        ForEach(this.storyQualityOptions(), (opt: StoryQualityOption) => {
          Row({ space: 10 }) {
            Text(opt.label)
              .fontSize(Tokens.fsBody)
              .fontWeight(PrefsStore.settings().storyQuality === opt.qn ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(PrefsStore.settings().storyQuality === opt.qn ? Tokens.accent : Tokens.fg)
              .layoutWeight(1)
            if (opt.qn === 0 && this.activeQuality > 0) {
              Text('当前 ' + storyQualityLabel(this.activeQuality))
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim2)
            } else if (opt.qn === 126 && this.activeStoryDolbyBadgeText() !== '') {
              Text(this.activeStoryDolbyBadgeText())
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim2)
            }
            if (PrefsStore.settings().storyQuality === opt.qn) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(15)
                .fontColor([Tokens.accent])
            }
          }
          .width('100%')
          .height(44)
          .padding({ left: 14, right: 14 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(PrefsStore.settings().storyQuality === opt.qn ? Tokens.accentSoft : Tokens.surface2)
          .onClick(() => {
            Haptics.tap();
            this.applyStoryQualityChoice(opt.qn);
          })
        }, (opt: StoryQualityOption) => 'sq_' + opt.qn + '_' + (PrefsStore.settings().storyQuality === opt.qn ? '1' : '0') + '_' + this.activeQuality)
      }
      .width('100%')
      .height('auto')
      .padding({ left: 16, right: 16, top: 8, bottom: Math.max(26, this.bottomInset + 16) })
      .backgroundColor(Color.Transparent)
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.heroActive) {
          Row()
            .width('100%')
            .height('100%')
            .backgroundColor('#000000')
            .opacity(this.heroScrimAlpha)
            .hitTestBehavior(HitTestMode.None)
        }

        Stack({ alignContent: Alignment.Center }) {
      Stack({ alignContent: Alignment.Center }) {
        // 上下滑动翻页舞台（每条独立硬件 Surface + LazyForEach cachedCount(1) 后台 prepared 预加载 + onAnimationStart 预接力）
        if (this.items.length > 0) {
          Swiper(this.swiperCtrl) {
            LazyForEach(this.dataSource, (item: VideoCardItem, idx: number) => {
              Stack({ alignContent: Alignment.BottomStart }) {
                // 单条独立 XComponent 硬件播放舞台（按该条视频真实分辨率自适应，随手指跟手滑动零拉伸；非满高画面适度上移避让底部信息与操作区）
                Stack({ alignContent: Alignment.Center }) {
                  if (!this.heroPopFrozen && !this.heroPushSurfaceDeferred) {
                    StorySlideSurface({
                      itemId: item.id,
                      slideIndex: idx,
                      renderW: this.slideRenderBox(item, this.slotVisualRev).w,
                      renderH: this.slideRenderBox(item, this.slotVisualRev).h,
                      hdrActive: idx === this.currentIndex && this.isHdrActive,
                      hdrBrightnessVal: idx === this.currentIndex ? this.colorPlan.hdrBrightness : 0.0,
                      hdrTypeVal: idx === this.currentIndex
                        ? this.colorPlan.hdrType
                        : (this.colorPlan.hdrType === HdrType.AIHDR ? HdrType.AIHDR : HdrType.DEFAULT),
                      colorSurfaceKind: this.resolveSlideColorKind(item.id, this.slotVisualRev),
                      vrActive: this.isSlideVrActive(item.id, this.slotVisualRev),
                      onSurfaceLoaded: (sIdx: number, id: string, sid: string) => {
                        this.handleSlideSurfaceLoaded(sIdx, id, sid);
                      },
                      onNormalSurfaceDetached: (id: string, sid: string) => {
                        this.handleNormalSurfaceDetached(id, sid);
                      },
                      onColorSurfaceLoaded: (sIdx: number, id: string, vSid: string, kind: 'vpe', cCtrl: VideoColorController) => {
                        this.handleSlideColorSurfaceLoaded(sIdx, id, vSid, kind, cCtrl);
                      },
                      onColorSurfaceDetached: (id: string, vSid: string) => { this.handleColorSurfaceDetached(id, vSid); },
                      onColorInitFailed: (id: string, kind: 'vpe') => { this.handleSlideColorInitFailed(id, kind); },
                      onVrSurfaceLoaded: (sIdx: number, id: string, vSid: string, vrCtrl: VrController) => {
                        this.handleSlideVrSurfaceLoaded(sIdx, id, vSid, vrCtrl);
                      },
                      onVrSurfaceDetached: (id: string, vSid: string) => {
                        this.handleVrSurfaceDetached(id, vSid);
                      },
                      onVrInitFailed: (id: string) => {
                        this.handleSlideVrInitFailed(id);
                      },
                      onSlideDisappeared: (id: string) => {
                        this.handleSlideDisappeared(id);
                      }
                    })
                  }

                  // 卡片一镜到底并行预挂载 Surface 期间以纯黑幕遮蔽舞台，允许后台解码首帧但绝不提前透出双影
                  if (
                    this.heroActive &&
                    this.heroMode === STORY_HERO_MODE_CARD &&
                    idx === this.currentIndex &&
                    shouldMaskVideoStageDuringHeroFlight(this.heroFly.active, this.heroFly.revealing, this.heroPopFrozen, false)
                  ) {
                    Row()
                      .width('100%')
                      .height('100%')
                      .backgroundColor('#000000')
                      .hitTestBehavior(HitTestMode.None)
                  }

                  // 该条首帧未出、退场冻结或发生错误时显示清晰封面（关闭「播放页显示封面」后跳过占位直显视频首帧）
                  if (shouldRenderStorySlideCover({
                    playerShowCover: this.playerShowCover,
                    frameVisible: this.isSlideFrameVisible(item.id, idx, this.slotVisualRev),
                    heroPopFrozen: this.heroPopFrozen,
                    isCurrentSlide: idx === this.currentIndex,
                    hasPlayError: this.playError !== '',
                    maskedByCardHeroFlyer: this.heroActive && this.heroMode === STORY_HERO_MODE_CARD && this.heroFly.active && !this.heroFly.revealing && idx === this.currentIndex,
                    hasCoverSrc: this.resolvedSlideCover(item) !== ''
                  })) {
                    Image(this.resolvedSlideCover(item))
                      .width('100%')
                      .height('100%')
                      .objectFit(this.slideCoverFit(item, this.slotVisualRev))
                      .syncLoad(this.heroPopFrozen || this.heroActive || this.resolvedSlideCover(item).startsWith('file://') || COVER_MEMORY_READY.has(this.resolvedSlideCover(item)))
                      .backgroundColor('#000000')
                  }

                  if (storyShouldRenderStagePopSnapOverlay(this.heroPopFrozen, idx === this.currentIndex, this.heroPopSnap !== null, this.heroFly.active)) {
                    Image(this.heroPopSnap!)
                      .width(this.slideRenderBox(item, this.slotVisualRev).w)
                      .height(this.slideRenderBox(item, this.slotVisualRev).h)
                      .objectFit(ImageFit.Fill)
                      .syncLoad(true)
                  }

                  if (idx === this.currentIndex) {
                    SponsorSkipFadeOverlay({
                      model: this.sponsorFadeModel,
                      overlayId: 'story_sponsor_skip_fade_veil'
                    })
                  }
                }
                .width('100%')
                .height('100%')
                .padding({ bottom: this.slideShiftUp(item, this.slotVisualRev) * 2 })
                .scale(idx === this.currentIndex
                  ? { x: this.commentStageScale, y: this.commentStageScale, centerX: '50%', centerY: '50%' }
                  : { x: 1, y: 1, centerX: '50%', centerY: '50%' })
                .translate({ y: idx === this.currentIndex ? this.commentStageTy : 0 })
                .backgroundColor('#000000')

                // 竖屏 60Hz 原生弹幕叠加层（置于视频画面之上、手势与暂停/点赞/底部控条之下，确保按键始终位于弹幕上层不遮挡；纯净沉浸模式按 storyPureShowDanmaku 保留挂载与安全避让）
                if (storyShouldRenderDanmakuOverlay({
                  isCurrentSlide: idx === this.currentIndex,
                  storyDanmakuOn: this.storyDanmakuOn,
                  pureImmersiveMode: this.pureImmersiveMode,
                  storyPureShowDanmaku: this.storyPureShowDanmaku,
                  heroPopFrozen: this.heroPopFrozen,
                  danmakuCount: this.danmakus.length
                })) {
                  DanmakuOverlay({
                    isPlaying: this.isPlaying,
                    pausedForTransition: this.heroActive || this.windowRotating || this.popCommitted ||
                      storyShouldPauseDanmakuForCommentSheet(this.commentSheetOpen, this.commentStageTransitioning),
                    dmEnabled: storyIsDanmakuOverlayEnabled({
                      storyDanmakuOn: this.storyDanmakuOn,
                      pureImmersiveMode: this.pureImmersiveMode,
                      storyPureShowDanmaku: this.storyPureShowDanmaku,
                      isBuffering: this.isBuffering,
                      playError: this.playError
                    }),
                    seekRevision: this.danmakuSeekRev,
                    opacityLevel: this.dmPrefs.opacity,
                    fontScale: danmakuEffectiveFontScale(this.dmPrefs, true),
                    displayArea: this.dmPrefs.area,
                    speedScale: this.dmPrefs.speed,
                    lineHeightScale: this.dmPrefs.lineHeight,
                    strokeStyle: this.dmPrefs.strokeStyle,
                    strokeWidth: this.dmPrefs.strokeWidth,
                    fontWeightMode: this.dmPrefs.fontWeight,
                    fontFamily: this.dmPrefs.fontFamily,
                    topMargin: this.dmPrefs.topMargin,
                    bottomAvoid: storyComputeDanmakuBottomAvoidVp(
                      this.pureImmersiveMode,
                      this.bottomInset,
                      this.subModel.subtitleOn && this.subModel.activeSubIdx >= 0 && this.subModel.tracks.length > 0,
                      this.dmPrefs.bottomAvoidSub,
                      this.currentPureProgressReserveVp()
                    ),
                    densityMode: this.dmPrefs.density,
                    minWeight: this.dmPrefs.minWeight,
                    adaptiveSize: this.dmPrefs.adaptiveSize,
                    uniformWhite: this.dmPrefs.uniformWhite,
                    blockScroll: this.dmPrefs.blockScroll,
                    blockTop: this.dmPrefs.blockTop,
                    blockBottom: storyShouldBlockBottomDanmaku(this.pureImmersiveMode, this.dmPrefs.blockBottom),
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
                    .padding({
                      top: storyComputeDanmakuTopPad(
                        this.topInset,
                        this.hasStoryTopSecondRow(),
                        this.hasStoryVrRow(),
                        this.pureImmersiveMode || this.screenLocked
                      )
                    })
                    .opacity(this.commentChromeOpacity)
                    .hitTestBehavior(HitTestMode.None)
                }

                // 竖屏 CC / AI 双语字幕叠加层（置于视频与弹幕之上、按键与互动栏之下，HitTestMode.None 不抢手势）
                if (idx === this.currentIndex && !this.heroPopFrozen) {
                  StorySubtitleOverlay({
                    subModel: this.subModel,
                    stageW: this.stageW,
                    stageH: this.stageH,
                    renderW: this.slideRenderBox(item, this.slotVisualRev).w,
                    renderH: this.slideRenderBox(item, this.slotVisualRev).h,
                    shiftUpVp: this.slideShiftUp(item, this.slotVisualRev),
                    topInset: this.topInset,
                    bottomInset: this.bottomInset,
                    aspectMode: this.resolveSlideAspectMode(item, this.slotVisualRev),
                    vrActive: this.isSlideVrActive(item.id, this.slotVisualRev),
                    pureImmersiveMode: this.pureImmersiveMode || this.screenLocked,
                    compactViewport: this.isCompactStoryViewport(),
                    ultraShortViewport: this.isUltraShortStoryViewport(),
                    hasBottomNotice: this.shouldShowStoryNotice(item, this.itemMetaRev) ||
                      (this.itemMetaRev >= 0 && this.chargeVideoRev >= 0 && ChargeContentLabel.isCardChargeOnly(item)),
                    actionRailBottomVp: this.storyActionRailBottomOffset(item, this.slotVisualRev),
                    actionRailHeightVp: this.storyRailEstimatedHeight() * this.storyRailScale(),
                    actionRailWidthVp: this.railReserveWidth(),
                    actionRailLeftSide: this.railOnLeft(),
                    pureProgressBarReserveVp: this.currentPureProgressReserveVp(),
                    overlayOpacity: this.commentChromeOpacity
                  })
                }

                // 全屏竖屏交互热区：单击暂停、双击飘心点赞、单指长按 2x 调速/上滑锁定、横滑调进度(+上滑取消)、双指捏合铺满、可选双指长按切换沉浸
                Row()
                  .width('100%')
                  .height('100%')
                  .backgroundColor('#01000000')
                  .onTouch((ev: TouchEvent) => {
                    this.handleTwoFingerImmersiveTouch(ev);
                    if (ev.touches.length === 0) {
                      return;
                    }
                    const tx: number = ev.touches[0].x;
                    const ty: number = ev.touches[0].y;
                    if (ev.type === TouchType.Down) {
                      this.lastTouchX = tx;
                      this.lastTouchY = ty;
                      this.longPressStartX = tx;
                      this.longPressStartY = ty;
                      this.gestureHud.longPressLockArmed = false;
                      if (ev.touches.length === 1) {
                        this.stageTouchDownX = tx;
                        this.stageTouchDownY = ty;
                        this.stageTouchDownValid = true;
                      } else {
                        this.stageTouchDownValid = false;
                      }
                    } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
                      if (ev.touches.length <= 1) {
                        this.stageTouchDownValid = false;
                      }
                    } else if (ev.type === TouchType.Move) {
                      this.lastTouchX = tx;
                      this.lastTouchY = ty;
                      if (this.gestureHud.longPressBoosting) {
                        const cfg: AppSettings = PrefsStore.settings();
                        if (cfg.longPressSlideUpLock) {
                          const dy: number = ty - this.longPressStartY;
                          const swipeUnlock: boolean = this.isStorySwipeUnlockActive();
                          const vertRes: LongPressVerticalResult = playerComputeLongPressVerticalArm(
                            dy,
                            swipeUnlock,
                            this.storySpeedUnlockModeNow(),
                            cfg.longPressSlideUpLock
                          );
                          this.gestureHud.setLongPressDragOffsetY(vertRes.dragOffsetY);
                          if (swipeUnlock) {
                            if (vertRes.armed !== this.gestureHud.longPressUnlockArmed) {
                              this.gestureHud.longPressUnlockArmed = vertRes.armed;
                              Haptics.tick();
                              if (vertRes.armed) {
                                this.gestureHud.holdLongPressHudVisible();
                              } else {
                                this.gestureHud.wakeLongPressHud(this.storyLongPressHudAutoHideDelayNow());
                              }
                            } else if (!this.gestureHud.longPressHudVisible && Math.abs(vertRes.dragOffsetY) >= LONG_PRESS_HUD_WAKE_DRAG_OFFSET_VP) {
                              this.gestureHud.wakeLongPressHud(this.storyLongPressHudAutoHideDelayNow());
                            }
                          } else if (vertRes.armed !== this.gestureHud.longPressLockArmed) {
                            this.gestureHud.longPressLockArmed = vertRes.armed;
                            Haptics.tick();
                            if (vertRes.armed) {
                              this.gestureHud.holdLongPressHudVisible();
                            } else {
                              this.gestureHud.wakeLongPressHud(this.storyLongPressHudAutoHideDelayNow());
                            }
                          } else if (!this.gestureHud.longPressHudVisible && Math.abs(vertRes.dragOffsetY) >= LONG_PRESS_HUD_WAKE_DRAG_OFFSET_VP) {
                            this.gestureHud.wakeLongPressHud(this.storyLongPressHudAutoHideDelayNow());
                          }
                        }
                        if (cfg.longPressSlideSpeed) {
                          const speedStep: ClampedLongPressSpeedStep = playerComputeClampedLongPressSpeedStep(
                            tx,
                            this.longPressStartX,
                            this.longPressBaseIdx,
                            this.longPressCurrentIdx,
                            STORY_SPEEDS,
                            STORY_SPEED_STEP_VP,
                            STORY_SPEED_HYSTERESIS_VP,
                            cfg.longPressSlideSpeed
                          );
                          this.longPressStartX = speedStep.nextAnchorX;
                          const nextIdx: number = speedStep.nextIdx;
                          if (nextIdx !== this.longPressCurrentIdx) {
                            this.longPressCurrentIdx = nextIdx;
                            const nextSp: number = STORY_SPEEDS[nextIdx];
                            if (nextSp !== this.playbackSpeed) {
                              this.playbackSpeed = nextSp;
                              this.dmHitBridge.setPlaybackSpeed(nextSp);
                              const ctrl: AvPlayerController | null = this.activeCtrl();
                              if (ctrl !== null) {
                                ctrl.setSpeed(nextSp);
                              }
                              Haptics.tick();
                            }
                            this.gestureHud.wakeLongPressHud(this.storyLongPressHudAutoHideDelayNow());
                          }
                        }
                      }
                    }
                  })
                  .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
                    return this.judgeStoryStageGesture(event, current);
                  })
                  .gesture(
                    GestureGroup(GestureMode.Parallel,
                      LongPressGesture({ repeat: false, duration: 320 })
                        .onAction(() => {
                          const cfg: AppSettings = PrefsStore.settings();
                          if (!cfg.longPressBoostOn || !this.isPlaying || this.playError !== '' || this.actionRailTouchActive ||
                            this.storyPanMode !== '' || this.shouldBlockSingleFingerForTwoFinger()) {
                            return;
                          }
                          this.clearSingleTapTimer();
                          Haptics.long();
                          const wasLocked: boolean = this.gestureHud.speedLockedBySlide;
                          if (!wasLocked) {
                            this.speedBeforeBoost = this.playbackSpeed;
                          }
                          this.longPressStartX = this.lastTouchX;
                          this.longPressStartY = this.lastTouchY;
                          this.gestureHud.beginLongPress(wasLocked, this.storyLongPressHudAutoHideDelayNow());
                          const startSp: number = storyLongPressStartSpeed(
                            wasLocked,
                            this.playbackSpeed,
                            this.speedBeforeBoost,
                            cfg.longPressSpeed
                          );
                          const bIdx: number = storyFindSpeedIdx(STORY_SPEEDS, startSp);
                          this.longPressBaseIdx = bIdx;
                          this.longPressCurrentIdx = bIdx;
                          this.playbackSpeed = startSp;
                          this.dmHitBridge.setPlaybackSpeed(startSp);
                          const ctrl: AvPlayerController | null = this.activeCtrl();
                          if (ctrl !== null) {
                            ctrl.setLongPressBoostActive(true);
                            ctrl.setSpeed(startSp);
                          }
                        })
                        .onActionEnd(() => {
                          if (this.gestureHud.longPressBoosting) {
                            const cfg: AppSettings = PrefsStore.settings();
                            const prefHintMode: SpeedLockHintMode = normalizeSpeedLockHintMode(cfg.speedLockHintMode, cfg.speedLockPillAutoHide);
                            const effectiveHintMode: SpeedLockHintMode = (this.pureImmersiveMode && this.isPlaying)
                              ? 'toast_only'
                              : prefHintMode;
                            const outcome: LongPressEndOutcome = playerResolveLongPressEndOutcome({
                              swipeUnlockMode: this.isStorySwipeUnlockActive(),
                              unlockArmed: this.gestureHud.longPressUnlockArmed,
                              lockArmed: this.gestureHud.longPressLockArmed,
                              slideUpLockEnabled: cfg.longPressSlideUpLock,
                              playbackSpeed: this.playbackSpeed,
                              speedBeforeBoost: this.speedBeforeBoost,
                              hintMode: effectiveHintMode,
                              wasLocked: this.gestureHud.longPressEnteredFromLocked,
                              speedChangedDuringHold: this.longPressCurrentIdx !== this.longPressBaseIdx
                            });
                            this.gestureHud.clearLongPressActiveFlags();
                            const ctrl: AvPlayerController | null = this.activeCtrl();
                            if (outcome.keepSpeedLocked) {
                              if (ctrl !== null) {
                                ctrl.setLongPressBoostActive(false);
                              }
                              this.gestureHud.speedLockedBySlide = true;
                              if (outcome.showSpeedLockPill) {
                                this.gestureHud.scheduleSpeedLockPillAutoHide(outcome.pillAutoHide, SPEED_LOCK_PILL_AUTO_HIDE_MS);
                              } else {
                                this.gestureHud.hideSpeedLockPillOnly();
                              }
                              if (outcome.action === 'lock') {
                                Haptics.success();
                              }
                            } else {
                              this.gestureHud.clearSpeedLockState();
                              this.playbackSpeed = outcome.nextSpeed;
                              this.dmHitBridge.setPlaybackSpeed(outcome.nextSpeed);
                              if (ctrl !== null) {
                                ctrl.setSpeed(outcome.nextSpeed);
                                ctrl.setLongPressBoostActive(false);
                              }
                              if (outcome.shouldSoftHaptic) {
                                Haptics.soft();
                              }
                            }
                            if (outcome.toastMessage !== '') {
                              Toast.playerInfo(outcome.toastMessage);
                            }
                            const liveMs: number = this.dmHitBridge.getTimeMs();
                            if (liveMs > 0 && !this.isSeeking && !this.isPanSeeking) {
                              this.currentMs = liveMs;
                              if (this.pageActive && this.activeSlotId !== '') {
                                this.maybeTickStoryHistory(this.activeSlotId, liveMs);
                                this.syncActiveContinuePlay(liveMs, false);
                              }
                            }
                          }
                        })
                        .onActionCancel(() => {
                          if (this.gestureHud.longPressBoosting) {
                            const keepLocked: boolean = this.isStorySwipeUnlockActive();
                            this.gestureHud.clearLongPressActiveFlags();
                            const ctrl: AvPlayerController | null = this.activeCtrl();
                            if (keepLocked) {
                              const cfg: AppSettings = PrefsStore.settings();
                              const hintMode: SpeedLockHintMode = normalizeSpeedLockHintMode(cfg.speedLockHintMode, cfg.speedLockPillAutoHide);
                              this.gestureHud.speedLockedBySlide = true;
                              this.gestureHud.speedLockPillVisible = hintMode === 'pill_keep';
                              if (ctrl !== null) {
                                ctrl.setLongPressBoostActive(false);
                              }
                            } else {
                              this.gestureHud.clearSpeedLockState();
                              this.playbackSpeed = this.speedBeforeBoost;
                              this.dmHitBridge.setPlaybackSpeed(this.speedBeforeBoost);
                              if (ctrl !== null) {
                                ctrl.setSpeed(this.speedBeforeBoost);
                                ctrl.setLongPressBoostActive(false);
                              }
                            }
                            const liveMs: number = this.dmHitBridge.getTimeMs();
                            if (liveMs > 0 && !this.isSeeking && !this.isPanSeeking) {
                              this.currentMs = liveMs;
                              if (this.pageActive && this.activeSlotId !== '') {
                                this.maybeTickStoryHistory(this.activeSlotId, liveMs);
                                this.syncActiveContinuePlay(liveMs, false);
                              }
                            }
                          }
                        }),
                      PanGesture({ fingers: 1, direction: PanDirection.All, distance: 8 })
                        .onActionStart((e: GestureEvent) => {
                          if (this.gestureHud.longPressBoosting || this.vrPinching || this.storyPinching || this.shouldBlockSingleFingerForTwoFinger()) {
                            this.storyPanMode = '';
                            return;
                          }
                          const sideKind: StorySideVerticalKind = this.resolveStorySideVerticalKind(e);
                          const intent: StoryStagePanIntent = storyClassifyStagePanIntent({
                            offsetX: e.offsetX,
                            offsetY: e.offsetY,
                            sideKind,
                            activeSlideVrOn: this.activeSlideVrOn && idx === this.currentIndex,
                            slideSeekOn: true,
                            durationMs: this.durationMs
                          });
                          if (intent === 'brightness') {
                            this.clearSingleTapTimer();
                            this.storyPanMode = 'brightness';
                            this.mediaCtrl.beginBrightnessDrag(e.offsetY);
                            return;
                          }
                          if (intent === 'volume') {
                            this.clearSingleTapTimer();
                            this.storyPanMode = 'volume';
                            this.mediaCtrl.beginVolumeDrag(e.offsetY);
                            return;
                          }
                          if (intent === 'vr') {
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              this.clearSingleTapTimer();
                              this.storyPanMode = 'vr';
                              this.vrPanning = true;
                              this.vrPanLastX = 0;
                              this.vrPanLastY = 0;
                              slot.vrCtrl.onDragStart();
                              return;
                            }
                          }
                          if (intent !== 'seek' || this.durationMs <= 0) {
                            this.storyPanMode = '';
                            return;
                          }
                          this.clearSingleTapTimer();
                          this.storyPanMode = 'seek';
                          this.isPanSeeking = true;
                          this.gestureHud.seekCancelArmed = false;
                          this.gestureHud.clearSeekCancelFadeOut();
                          const activeSlotNow: StoryPlayerSlot | null = this.activeSlot();
                          const liveStartMs: number = (activeSlotNow !== null && activeSlotNow.currentMs >= 0)
                            ? Math.max(0, Math.min(this.durationMs, activeSlotNow.currentMs))
                            : this.currentMs;
                          this.panStartMs = liveStartMs;
                          this.panSeekStartOffsetX = e.offsetX;
                          this.seekPreviewMs = liveStartMs;
                          this.seekAppliedDeltaMs = 0;
                          this.seekHaptics.begin(liveStartMs, this.durationMs, storyPanSeekSpanMs(this.durationMs));
                          this.syncStorySeekPreviewFrame(liveStartMs);
                        })
                        .onActionUpdate((e: GestureEvent) => {
                          if (this.storyPanMode === 'brightness') {
                            this.mediaCtrl.updateBrightnessDrag(e.offsetY);
                            return;
                          }
                          if (this.storyPanMode === 'volume') {
                            this.mediaCtrl.updateVolumeDrag(e.offsetY);
                            return;
                          }
                          if (this.vrPanning) {
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              const dx: number = e.offsetX - this.vrPanLastX;
                              const dy: number = e.offsetY - this.vrPanLastY;
                              this.vrPanLastX = e.offsetX;
                              this.vrPanLastY = e.offsetY;
                              slot.vrCtrl.onDragDelta(dx, dy, this.stageW, this.stageH, false);
                            }
                            return;
                          }
                          if (!this.isPanSeeking || this.durationMs <= 0) {
                            return;
                          }
                          const seekCfg: AppSettings = PrefsStore.settings();
                          const cancelNow: boolean = evalSeekCancelArmed(
                            e.offsetY,
                            this.gestureHud.seekCancelArmed,
                            seekCfg.slideSeekCancelUp
                          );
                          let cancelToggled: boolean = false;
                          if (cancelNow !== this.gestureHud.seekCancelArmed) {
                            this.gestureHud.seekCancelArmed = cancelNow;
                            cancelToggled = true;
                            Haptics.tick();
                          }
                          if (!this.gestureHud.seekCancelArmed) {
                            const rawDeltaMs: number = storyPanSeekDeltaMs(
                              e.offsetX - this.panSeekStartOffsetX,
                              this.stageW,
                              this.durationMs
                            );
                            const stepped: SlideSeekTargetResult = playerApplySlideSeekStepMs(
                              this.panStartMs,
                              rawDeltaMs,
                              this.durationMs,
                              seekCfg.slideSeekStepSec
                            );
                            this.seekPreviewMs = stepped.targetMs;
                            this.seekAppliedDeltaMs = stepped.appliedDeltaMs;
                            if (cancelToggled) {
                              this.seekHaptics.reanchor(this.seekPreviewMs, Date.now());
                            } else if (this.seekHaptics.update(this.seekPreviewMs, Date.now(), seekCfg.haptics, seekCfg.seekHaptics)) {
                              Haptics.tick();
                            }
                            this.syncStorySeekPreviewFrame(this.seekPreviewMs);
                          }
                        })
                        .onActionEnd((e: GestureEvent) => {
                          if (this.storyPanMode === 'brightness') {
                            this.storyPanMode = '';
                            this.mediaCtrl.endBrightnessDrag();
                            return;
                          }
                          if (this.storyPanMode === 'volume') {
                            this.storyPanMode = '';
                            this.mediaCtrl.endVolumeDrag(true);
                            return;
                          }
                          this.storyPanMode = '';
                          if (this.vrPanning) {
                            this.vrPanning = false;
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              slot.vrCtrl.onDragEnd(e.velocityX, 0, this.stageW, this.stageH, false);
                            }
                            return;
                          }
                          if (!this.isPanSeeking) {
                            return;
                          }
                          const cancelled: boolean = this.gestureHud.seekCancelArmed;
                          this.isPanSeeking = false;
                          this.seekHaptics.reset();
                          if (cancelled) {
                            this.seekAppliedDeltaMs = 0;
                            this.gestureHud.triggerSeekCancelFadeOut();
                          } else {
                            this.gestureHud.seekCancelArmed = false;
                            this.seekActiveStoryWithSponsorCheck(this.seekPreviewMs, true);
                          }
                        })
                        .onActionCancel(() => {
                          const wasBright: boolean = this.storyPanMode === 'brightness';
                          const wasVol: boolean = this.storyPanMode === 'volume';
                          this.storyPanMode = '';
                          if (wasBright) {
                            this.mediaCtrl.endBrightnessDrag();
                          } else if (wasVol) {
                            this.mediaCtrl.endVolumeDrag(true);
                          }
                          if (this.vrPanning) {
                            this.vrPanning = false;
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              slot.vrCtrl.onDragCancel();
                            }
                          }
                          this.isPanSeeking = false;
                          this.seekHaptics.reset();
                          this.gestureHud.seekCancelArmed = false;
                          this.gestureHud.clearSeekCancelFadeOut();
                        }),
                      PinchGesture({ fingers: 2, distance: 12 })
                        .onActionStart(() => {
                          if (this.twoFingerTriggered) {
                            return;
                          }
                          this.clearSingleTapTimer();
                          this.resetStorySideMediaDrag();
                          this.storyPinching = true;
                          this.clearTwoFingerHoldTimer();
                          if (this.activeSlideVrOn && idx === this.currentIndex) {
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              this.vrPinching = true;
                              this.vrPanning = false;
                              slot.vrCtrl.onPinchStart();
                              this.gestureHud.showVrFovHud(true);
                            }
                          }
                        })
                        .onActionUpdate((e: GestureEvent) => {
                          if (this.twoFingerTriggered) {
                            return;
                          }
                          if (this.vrPinching && this.activeSlideVrOn && idx === this.currentIndex) {
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null && Number.isFinite(e.scale) && e.scale > 0) {
                              this.vrFovDeg = Math.round(slot.vrCtrl.onPinchUpdate(e.scale));
                              this.gestureHud.showVrFovHud(true);
                            }
                          }
                        })
                        .onActionEnd((e: GestureEvent) => {
                          this.storyPinching = false;
                          if (this.twoFingerTriggered) {
                            if (this.vrPinching) {
                              this.vrPinching = false;
                              this.gestureHud.showVrFovHud(false);
                            }
                            return;
                          }
                          if (this.vrPinching) {
                            this.vrPinching = false;
                            this.gestureHud.showVrFovHud(false);
                            return;
                          }
                          const curFilled: boolean = this.storyManualFillOverride
                            ? this.storyFillMode
                            : (this.resolveSlideAspectMode(item, this.slotVisualRev) === 'fill');
                          if (e.scale > 1.15 && !curFilled) {
                            this.storyManualFillOverride = true;
                            this.storyFillMode = true;
                            Haptics.tick();
                            Toast.playerInfo('已切换为全屏铺满');
                          } else if (e.scale < 0.88 && curFilled) {
                            this.storyManualFillOverride = true;
                            this.storyFillMode = false;
                            Haptics.tick();
                            Toast.playerInfo('已恢复完整画面');
                          }
                        })
                        .onActionCancel(() => {
                          this.storyPinching = false;
                          if (this.vrPinching) {
                            this.vrPinching = false;
                            this.gestureHud.showVrFovHud(false);
                          }
                        })
                    )
                  )
                  .onClick(() => {
                    this.handleStageTap();
                  })

                // 360° 全景「自由拖」锁定层：锁定上下切屏后支持单指全向 360° 水平+俯仰拖曳、双指 FOV 缩放与可选双指长按切换沉浸
                if (idx === this.currentIndex && this.activeSlideVrOn && this.vrDragLocked) {
                  Row()
                    .width('100%')
                    .height('100%')
                    .backgroundColor('#01000000')
                    .onTouch((ev: TouchEvent) => {
                      this.handleTwoFingerImmersiveTouch(ev);
                    })
                    .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
                      return this.judgeStoryStageGesture(event, current);
                    })
                    .gesture(
                      GestureGroup(GestureMode.Parallel,
                        PanGesture({ direction: PanDirection.All, distance: 8 })
                          .onActionStart(() => {
                            if (this.vrPinching || this.shouldBlockSingleFingerForTwoFinger()) {
                              return;
                            }
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              this.clearSingleTapTimer();
                              this.vrPanning = true;
                              this.vrPanLastX = 0;
                              this.vrPanLastY = 0;
                              slot.vrCtrl.onDragStart();
                            }
                          })
                          .onActionUpdate((e: GestureEvent) => {
                            if (!this.vrPanning || this.vrPinching) {
                              return;
                            }
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              const dx: number = e.offsetX - this.vrPanLastX;
                              const dy: number = e.offsetY - this.vrPanLastY;
                              this.vrPanLastX = e.offsetX;
                              this.vrPanLastY = e.offsetY;
                              slot.vrCtrl.onDragDelta(dx, dy, this.stageW, this.stageH, true);
                            }
                          })
                          .onActionEnd((e: GestureEvent) => {
                            if (this.vrPanning) {
                              this.vrPanning = false;
                              const slot: StoryPlayerSlot | null = this.activeSlot();
                              if (slot !== null && slot.vrCtrl !== null) {
                                slot.vrCtrl.onDragEnd(e.velocityX, e.velocityY, this.stageW, this.stageH, true);
                              }
                            }
                          })
                          .onActionCancel(() => {
                            if (this.vrPanning) {
                              this.vrPanning = false;
                              const slot: StoryPlayerSlot | null = this.activeSlot();
                              if (slot !== null && slot.vrCtrl !== null) {
                                slot.vrCtrl.onDragCancel();
                              }
                            }
                          }),
                        PinchGesture({ fingers: 2, distance: 12 })
                          .onActionStart(() => {
                            if (this.twoFingerTriggered) {
                              return;
                            }
                            this.clearSingleTapTimer();
                            this.storyPinching = true;
                            this.clearTwoFingerHoldTimer();
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              this.vrPinching = true;
                              this.vrPanning = false;
                              slot.vrCtrl.onPinchStart();
                              this.gestureHud.showVrFovHud(true);
                            }
                          })
                          .onActionUpdate((e: GestureEvent) => {
                            if (this.twoFingerTriggered) {
                              return;
                            }
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (this.vrPinching && slot !== null && slot.vrCtrl !== null && Number.isFinite(e.scale) && e.scale > 0) {
                              this.vrFovDeg = Math.round(slot.vrCtrl.onPinchUpdate(e.scale));
                              this.gestureHud.showVrFovHud(true);
                            }
                          })
                          .onActionEnd(() => {
                            this.storyPinching = false;
                            this.vrPinching = false;
                            this.gestureHud.showVrFovHud(false);
                          })
                          .onActionCancel(() => {
                            this.storyPinching = false;
                            this.vrPinching = false;
                            this.gestureHud.showVrFovHud(false);
                          })
                      )
                    )
                    .onClick(() => {
                      this.handleStageTap();
                    })
                }

                // 暂停大播放按钮（受「暂停时显示中央暂停图标」与类官方纯净态规则控制；点按 0ms 立即续播）
                if (storyShouldShowCenterPlayOrb(
                  idx === this.currentIndex,
                  this.screenLocked,
                  this.centerPlayBtn,
                  this.isPlaying,
                  this.isBuffering,
                  this.playError,
                  this.pureImmersiveMode,
                  this.storyTapMode
                )) {
                  if (!this.centerPlayBtnMinimal && !this.isStoryMinimalChrome() && this.useNativeStoryCtrlGlass()) {
                    WithTheme({ colorMode: ThemeColorMode.DARK }) {
                      Tabs({ barPosition: BarPosition.End }) {
                        TabContent() {
                          Column()
                            .width('100%')
                            .height('100%')
                            .backgroundColor(Color.Transparent)
                            .hitTestBehavior(HitTestMode.None)
                        }
                        .tabBar(this.storyCenterPlayTabBar())
                      }
                      .vertical(false)
                      .scrollable(false)
                      .barOverlap(true)
                      .barBackgroundColor(Color.Transparent)
                      .barBackgroundBlurStyle(BlurStyle.NONE)
                      .barWidth('100%')
                      .barHeight('100%')
                      .divider(null)
                      .width(this.storyCtrlMetrics().centerPlaySize + 24)
                      .height(this.storyCtrlMetrics().centerPlaySize + 24)
                      .clip(false)
                      .backgroundColor(Color.Transparent)
                      .position({ x: '50%', y: this.slideCenterY(item, this.slotVisualRev) })
                      .markAnchor({ x: (this.storyCtrlMetrics().centerPlaySize + 24) / 2, y: (this.storyCtrlMetrics().centerPlaySize + 24) / 2 })
                      .opacity(this.commentChromeOpacity)
                      .hitTestBehavior(HitTestMode.Transparent)
                      .transition(Motion.playOrbOpacityTransition(this.animationSpeed))
                    }
                  } else {
                    Row() {
                      this.storyCenterPlayOrb(false)
                    }
                    .position({ x: '50%', y: this.slideCenterY(item, this.slotVisualRev) })
                    .markAnchor({ x: this.storyCtrlMetrics().centerPlaySize / 2, y: this.storyCtrlMetrics().centerPlaySize / 2 })
                    .opacity(this.commentChromeOpacity)
                    .transition(Motion.playOrbTransition(this.animationSpeed))
                  }
                }

                // 流加载失败容错面板（跟随画面中心对齐，绝不卡死转圈）
                if (idx === this.currentIndex && this.playError !== '') {
                  Column() {
                    Column({ space: 12 }) {
                      Text(this.playError)
                        .fontSize(Tokens.fsFoot)
                        .fontColor('#FFFFFF')
                      Row({ space: 10 }) {
                        Text('重试')
                          .fontSize(Tokens.fsCaption)
                          .fontWeight(FontWeight.Medium)
                          .fontColor('#FFFFFF')
                          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(Tokens.accent)
                          .onClick(() => {
                            this.activateSlide(this.currentIndex, true);
                          })
                        if (this.currentIndex + 1 < this.items.length) {
                          Text('下一条')
                            .fontSize(Tokens.fsCaption)
                            .fontColor('#FFFFFF')
                            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor('#66FFFFFF')
                            .onClick(() => {
                              this.swiperCtrl.showNext();
                            })
                        }
                      }
                    }
                    .padding(18)
                    .borderRadius(Tokens.rCard)
                    .backgroundColor('#B8000000')
                  }
                  .width('100%')
                  .height('100%')
                  .padding({ bottom: this.slideShiftUp(item, this.slotVisualRev) * 2 })
                  .justifyContent(FlexAlign.Center)
                  .alignItems(HorizontalAlign.Center)
                  .hitTestBehavior(HitTestMode.Transparent)
                }

                // 底部渐变信息 + 可拖动进度条 + 精简底栏（发弹幕 / 进度条），与右侧沉浸光感互动栏分层叠放，避免底栏暗渐变遮挡互动按钮实时映射
                if (!this.pureImmersiveMode && !this.screenLocked) {
                Column({ space: this.isUltraShortStoryViewport() ? 4 : 6 }) {
                  Column({ space: 5 }) {
                    if (this.itemMetaRev >= 0 && this.chargeVideoRev >= 0 && ChargeContentLabel.isCardChargeOnly(item)) {
                      ChargeCoverBadge({ compact: false })
                    }
                    if (this.shouldShowStoryNotice(item, this.itemMetaRev)) {
                      StoryAiNoticePill({
                        message: this.slideArgueMsg(item, this.itemMetaRev),
                        isAigc: item.isAigc === true
                      })
                    }
                    Row({ space: 8 }) {
                      Row({ space: 8 }) {
                        if (this.slideOwnerFace(item, this.itemMetaRev) !== '' || this.slideOwnerName(item, this.itemMetaRev) !== '') {
                          VerifiedAvatarView({
                            srcUrl: this.slideOwnerFace(item, this.itemMetaRev),
                            avatarSize: 32,
                            officialVerify: this.slideOwnerOfficialVerify(item, this.itemMetaRev),
                            ringWidth: 1.5,
                            ringColor: '#CCFFFFFF',
                            onDarkSurface: true,
                            onImgError: () => {
                              if (this.slideOwnerFace(item, this.itemMetaRev) !== '') {
                                this.handleAvatarLoadError(item.id, this.slideOwnerFace(item, this.itemMetaRev));
                              }
                            }
                          })
                        }
                        if (this.slideOwnerName(item, this.itemMetaRev) !== '') {
                          Text('@' + this.slideOwnerName(item, this.itemMetaRev))
                            .fontSize(Tokens.fsBody)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .constraintSize({ minWidth: 0 })
                            .flexShrink(1)
                        }
                      }
                      .alignItems(VerticalAlign.Center)
                      .constraintSize({ minWidth: 0 })
                      .flexShrink(1)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                      .onClick(() => {
                        if (item.ownerMid > 0) {
                          Haptics.tap();
                          const up: UpSpaceRouteParam = {
                            mid: item.ownerMid,
                            name: this.slideOwnerName(item, this.itemMetaRev),
                            face: this.slideOwnerFace(item, this.itemMetaRev),
                            playingBvid: item.bvid !== '' ? item.bvid : undefined,
                            playingAid: item.aid > 0 ? item.aid : undefined
                          };
                          this.stack.pushPathByName('up_space', up);
                        }
                      })

                      if (this.canFollowSlideOwner(item, this.itemMetaRev)) {
                        Row() {
                          Text(this.isOwnerFollowed(item.ownerMid) ? '已关注' : '+ 关注')
                            .fontSize(this.isUltraShortStoryViewport() ? 11 : 11.5)
                            .maxFontScale(1.18)
                            .maxLines(1)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.isOwnerFollowed(item.ownerMid) ? '#E6FFFFFF' : Tokens.accentInk)
                        }
                        .id(idx === this.currentIndex ? 'story_owner_follow_btn' : ('story_owner_follow_btn_' + item.id))
                        .accessibilityText(this.isOwnerFollowed(item.ownerMid) ? '已关注，点击取消关注' : '关注 UP 主')
                        .height(this.isUltraShortStoryViewport() ? 24 : 26)
                        .padding({ left: 10, right: 10 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.isOwnerFollowed(item.ownerMid) ? '#7A1C1F26' : Tokens.accent)
                        .border({
                          width: 0.6,
                          color: this.isOwnerFollowed(item.ownerMid) ? '#52FFFFFF' : Color.Transparent
                        })
                        .opacity(this.isFollowPending(item.ownerMid) ? 0.65 : 1)
                        .justifyContent(FlexAlign.Center)
                        .alignItems(VerticalAlign.Center)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.toggleFollowSlideOwner(item);
                        })
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                    .hitTestBehavior(HitTestMode.Transparent)

                    Text(item.title)
                      .fontSize(this.isUltraShortStoryViewport() ? Tokens.fsFoot : Tokens.fsSub)
                      .fontColor('#F2FFFFFF')
                      .maxLines(this.isUltraShortStoryViewport() ? 1 : 2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .lineHeight(this.isUltraShortStoryViewport() ? 18 : 20)

                    Text((this.slideViewCount(item, this.itemMetaRev) > 0 ? (Format.count(this.slideViewCount(item, this.itemMetaRev)) + '播放 · ') : '') + Format.duration(item.duration))
                      .fontSize(11.5)
                      .fontColor('#B3FFFFFF')
                  }
                  .width('100%')
                  .padding(this.railOnLeft()
                    ? { left: this.railReserveWidth() }
                    : { right: this.railReserveWidth() })
                  .alignItems(HorizontalAlign.Start)
                  .hitTestBehavior(HitTestMode.Transparent)

                  // 底部单排控条（参考横屏全屏布局：发弹幕胶囊与进度条同一排，Slider 保持在 Tabs 作用域外杜绝拖动冲突）
                  Row({ space: 6 }) {
                    if (this.useNativeStoryCtrlGlass() && Math.abs(idx - this.currentIndex) <= 1) {
                      WithTheme({ colorMode: ThemeColorMode.DARK }) {
                        Tabs({ barPosition: BarPosition.End }) {
                          TabContent() {
                            Column()
                              .width('100%')
                              .height('100%')
                              .backgroundColor(Color.Transparent)
                              .hitTestBehavior(HitTestMode.None)
                          }
                          .tabBar(this.storySendDmPillTabBar())
                        }
                        .vertical(false)
                        .scrollable(false)
                        .barOverlap(true)
                        .barBackgroundColor(Color.Transparent)
                        .barBackgroundBlurStyle(BlurStyle.NONE)
                        .barWidth('100%')
                        .barHeight('100%')
                        .divider(null)
                        .width(this.storyCtrlMetrics().sendDmTabsW)
                        .height(this.storyCtrlMetrics().sendDmTabsH)
                        .margin({
                          top: -((this.storyCtrlMetrics().sendDmTabsH - this.storyCtrlMetrics().sendDmHeight) / 2),
                          bottom: -((this.storyCtrlMetrics().sendDmTabsH - this.storyCtrlMetrics().sendDmHeight) / 2)
                        })
                        .clip(false)
                        .flexShrink(0)
                        .backgroundColor(Color.Transparent)
                        .hitTestBehavior(HitTestMode.Transparent)
                      }
                    } else {
                      this.storySendDmPillInner(false)
                    }

                    if (!this.hidePlayerProgressBar && idx === this.currentIndex && this.durationMs > 0) {
                      Text(Format.durationMs((this.isSeeking || this.isPanSeeking) ? this.seekPreviewMs : this.currentMs))
                        .fontSize(this.storyCtrlMetrics().botTimeFont)
                        .fontColor('#CCFFFFFF')
                        .maxLines(1)
                        .flexShrink(0)
                      Stack({ alignContent: Alignment.Center }) {
                        Slider({
                          value: playerClampSliderValueMs(
                            (this.isSeeking || this.isPanSeeking) ? this.seekPreviewMs : this.currentMs,
                            this.durationMs
                          ),
                          min: 0,
                          max: Math.max(1000, this.durationMs),
                          style: SliderStyle.OutSet
                        })
                          .width('100%')
                          .height(Math.max(24, this.storyCtrlMetrics().botRowHeight - 4))
                          .trackThickness(this.storyCtrlMetrics().sliderTrackThickness)
                          .blockSize({ width: this.storyCtrlMetrics().sliderBlockSize, height: this.storyCtrlMetrics().sliderBlockSize })
                          .trackColor('#4DFFFFFF')
                          .selectedColor(Tokens.accent)
                          .blockColor('#FFFFFF')
                          .onChange((val: number, mode: SliderChangeMode) => {
                            this.handleStoryProgressSliderChange(val, mode);
                          })
                          .onTouch((ev: TouchEvent) => {
                            this.handleStoryProgressSliderTouch(ev);
                          })
                        StorySponsorTrackOverlay({
                          sponsorModel: this.sponsorModel,
                          durationMs: this.durationMs,
                          progressRatio: this.durationMs > 0
                            ? Math.max(0, Math.min(1, ((this.isSeeking || this.isPanSeeking) ? this.seekPreviewMs : this.currentMs) / this.durationMs))
                            : 0,
                          trackThickness: this.storyCtrlMetrics().sliderTrackThickness,
                          thumbRadius: this.storyCtrlMetrics().sliderBlockSize / 2
                        })
                      }
                      .layoutWeight(1)
                      .height(Math.max(24, this.storyCtrlMetrics().botRowHeight - 4))
                      Text(Format.durationMs(this.durationMs))
                        .fontSize(this.storyCtrlMetrics().botTimeFont)
                        .fontColor('#CCFFFFFF')
                        .maxLines(1)
                        .flexShrink(0)
                    } else {
                      Blank()
                    }
                  }
                  .width('100%')
                  .height(this.storyCtrlMetrics().botRowHeight)
                  .alignItems(VerticalAlign.Center)
                }
                .width('100%')
                .padding({
                  left: this.isUltraShortStoryViewport() ? 12 : 14,
                  right: this.isUltraShortStoryViewport() ? 10 : 12,
                  top: this.isUltraShortStoryViewport() ? 14 : (this.isCompactStoryViewport() ? 22 : 36),
                  bottom: this.isCompactStoryViewport() ? Math.max(6, this.bottomInset + 4) : (this.bottomInset + 8)
                })
                .linearGradient({
                  angle: 180,
                  colors: [['#00000000', 0.0], ['#CC000000', 1.0]]
                })
                .opacity(this.commentChromeOpacity)
                .hitTestBehavior(HitTestMode.Transparent)

                // 横屏视频在竖屏 Story 容器内居中播放时的「全屏播放」快捷胶囊（受 verticalLandscapeFsBtn 控制，默认开启）
                if (idx === this.currentIndex && this.shouldShowStoryLandscapeFsBtn(item, this.slotVisualRev)) {
                  PlayerPortraitToLandscapeOverlay({
                    btnId: 'story_landscape_fs_btn',
                    label: '全屏播放',
                    accessLabel: '切换横屏全屏播放',
                    topY: this.storyLandscapeFsBtnTopY(item, this.slotVisualRev),
                    overlayOpacity: this.commentChromeOpacity,
                    immersive: this.isStoryControlsImmersiveActive(),
                    themeDark: this.themeDark,
                    materialQuality: this.materialQuality,
                    controlScale: this.storyCtrlMetrics().scale,
                    minimalChrome: this.isStoryMinimalChrome(),
                    onTouchActive: (active: boolean) => {
                      this.actionRailTouchActive = active;
                    },
                    onTap: () => {
                      this.openLandscapeFullscreenCurrent();
                    }
                  })
                }

                // 独立悬浮的竖屏沉浸光感互动栏（点赞 / 评论 / 投币 / 收藏 / 分享 / 详情）：
                // 直接以真实尺寸通过 Edges 紧贴右侧（或智感握姿左侧）锚定并保持默认 HitTestMode，避免外层全宽 Transparent 容器把长按收藏事件穿透到下层倍速热区
                if (this.railPlan(item).slots > 0) {
                  Stack({ alignContent: Alignment.Center }) {
                    this.storyActionRailHost(item)
                  }
                  .scale({ x: this.storyRailScale(), y: this.storyRailScale(), centerY: '100%' })
                  .position(
                    this.railOnLeft()
                      ? { left: 0, bottom: Math.max(0, this.storyActionRailBottomOffset(item, this.slotVisualRev) - this.storyRailHostPadV() * this.storyRailScale()) }
                      : { right: 0, bottom: Math.max(0, this.storyActionRailBottomOffset(item, this.slotVisualRev) - this.storyRailHostPadV() * this.storyRailScale()) }
                  )
                  .opacity(this.commentChromeOpacity)
                  .hitTestBehavior(HitTestMode.Default)
                }
                }

                // 纯净沉浸态底部极简可拖动进度条（参考 B 站原生竖屏模式，受「播放进度条显示」与防误触锁屏控制）
                if (storyShouldShowPureProgressBar({
                  isCurrentSlide: idx === this.currentIndex,
                  pureImmersiveMode: this.pureImmersiveMode,
                  screenLocked: this.screenLocked,
                  hidePlayerProgressBar: this.hidePlayerProgressBar,
                  hiddenBottomProgress: this.hiddenBottomProgress,
                  heroPopFrozen: this.heroPopFrozen,
                  durationMs: this.durationMs
                })) {
                  StoryPureProgressBar({
                    currentMs: (this.isSeeking || this.isPanSeeking) ? this.seekPreviewMs : this.currentMs,
                    durationMs: this.durationMs,
                    isSeeking: this.isSeeking || this.isPanSeeking,
                    sponsorModel: this.sponsorModel,
                    stageW: this.stageW,
                    stageH: this.stageH,
                    bottomInset: this.bottomInset,
                    screenCornerBL: this.screenCornerBL,
                    screenCornerBR: this.screenCornerBR,
                    portraitFsProgressPos: this.portraitFsProgressPos,
                    compactViewport: this.isCompactStoryViewport(),
                    ultraShortViewport: this.isUltraShortStoryViewport(),
                    overlayOpacity: this.commentChromeOpacity,
                    onTouchActive: (active: boolean) => {
                      this.actionRailTouchActive = active;
                    },
                    onSliderChange: (val: number, mode: SliderChangeMode) => {
                      this.handleStoryProgressSliderChange(val, mode);
                    },
                    onSliderTouch: (ev: TouchEvent) => {
                      this.handleStoryProgressSliderTouch(ev);
                    }
                  })
                }
              }
              .width('100%')
              .height('100%')
            }, (item: VideoCardItem) => item.id)
          }
          .index(this.initialIndex)
          .vertical(true)
          .loop(false)
          .disableSwipe(this.screenLocked || (this.activeSlideVrOn && this.vrDragLocked))
          .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
            return this.judgeStorySwiperGesture(event, current);
          })
          .cachedCount(1)
          .curve(Motion.swiperSpringFor(this.animationSpeed))
          .duration(Motion.swiperDuration(330, this.animationSpeed))
          .indicator(false)
          .width('100%')
          .height('100%')
          .onAnimationStart((_index: number, targetIndex: number, _extraInfo: SwiperAnimationEvent) => {
            Motion.beginTransitionPriority('story_swiper', Motion.swiperPriorityHoldMs(this.animationSpeed));
            if (targetIndex !== this.currentIndex && targetIndex >= 0 && targetIndex < this.items.length) {
              Haptics.soft();
              this.activateSlide(targetIndex, false);
            }
          })
          .onChange((idx: number) => {
            if (idx !== this.currentIndex && idx >= 0 && idx < this.items.length) {
              Haptics.soft();
              this.activateSlide(idx, false);
            }
          })
          .onAnimationEnd((idx: number, _extraInfo: SwiperAnimationEvent) => {
            Motion.endTransitionPriority('story_swiper');
            if (idx !== this.currentIndex && idx >= 0 && idx < this.items.length) {
              this.activateSlide(idx, false);
            }
          })
        } else {
          LoadingProgress().width(36).height(36).color('#FFFFFF')
        }

        // 双击点赞飘心特效层
        ForEach(this.heartBursts, (hb: StoryHeartBurst) => {
          SymbolGlyph($r('sys.symbol.heart_fill'))
            .fontSize(82)
            .fontColor(['#FB7299'])
            .position({ x: hb.x - 41, y: hb.y - 41 })
            .rotate({ z: 1, angle: hb.angle })
            .scale({ x: hb.flying ? 1.38 : 0.45, y: hb.flying ? 1.38 : 0.45 })
            .translate({ y: hb.flying ? -84 : 0 })
            .opacity(hb.flying ? 0 : 1)
            .animation({ duration: Motion.scaleDuration(640, this.animationSpeed, 260), curve: Curve.EaseOut })
            .hitTestBehavior(HitTestMode.None)
        }, (hb: StoryHeartBurst) => 'hb_' + hb.id)

        if (this.isBuffering && this.playError === '') {
          LoadingProgress()
            .width(34)
            .height(34)
            .color('#FFFFFF')
            .translate({ y: -this.currentSlideShiftUp() })
            .hitTestBehavior(HitTestMode.None)
        }

        // 居中手势反馈浮层（横滑/拖进度条缩略图预览与上滑取消淡出 + 360° 全景视场角 HUD）
        StoryCenterGestureHudOverlay({
          hud: this.gestureHud,
          shotModel: this.shotCtrl.model,
          seekingVisible: this.isPanSeeking || this.isSeeking,
          isPanSeeking: this.isPanSeeking,
          seekPreviewMs: this.seekPreviewMs,
          durationMs: this.durationMs,
          seekAppliedDeltaMs: this.seekAppliedDeltaMs,
          showSeekDeltaBadge: this.isPanSeeking,
          seekPreviewStyle: this.playbackRev >= 0 ? normalizeSeekPreviewStyle(PrefsStore.settings().seekPreviewStyle) : 'follow_bar',
          showSeekCancelHint: PrefsStore.settings().slideSeekCancelUp,
          stageW: this.storyViewportWidth(),
          stageH: this.stageH,
          seekTrackLeftVp: this.storySeekTrackBounds().trackLeftVp,
          seekTrackRightVp: this.storySeekTrackBounds().trackRightVp,
          seekAnchorBottomVp: this.storySeekTrackBounds().anchorBottomVp,
          seekTopSafeVp: Math.max(48, this.topInset + 44),
          shiftUpVp: this.currentSlideShiftUp(),
          activeSlideVrOn: this.activeSlideVrOn,
          vrFovDeg: this.vrFovDeg,
          sponsorBadgeText: this.currentDragSponsorBadgeText(),
          sponsorBadgeColor: this.currentDragSponsorBadgeColor(),
          useNativeGlass: this.useNativeStoryCtrlGlass(),
          immersiveActive: this.isStoryControlsImmersiveActive(),
          themeDark: this.themeDark,
          materialQuality: this.materialQuality,
          glassStrength: this.glassStrength,
          videoShotCache: this.shotCtrl.cache
        })

        // 顶部倍速调速/锁速 HUD 浮层（严格居中适配任意屏幕宽度）
        StorySpeedHudOverlay({
          hud: this.gestureHud,
          playbackSpeed: this.playbackSpeed,
          speedBeforeBoost: this.speedBeforeBoost,
          stageW: this.storyViewportWidth(),
          topPad: storyComputeSpeedHudTopPad(this.topInset, this.hasStoryTopSecondRow(), this.hasStoryVrRow()),
          suppressLockedPill: storyShouldSuppressSpeedLockedPill(this.pureImmersiveMode, this.screenLocked, this.isPlaying, this.storyTapMode),
          useNativeGlass: this.useNativeStoryCtrlGlass(),
          immersiveActive: this.isStoryControlsImmersiveActive(),
          themeDark: this.themeDark,
          materialQuality: this.materialQuality,
          glassStrength: this.glassStrength,
          settingsRev: this.playbackRev,
          onRestoreLockedSpeed: () => {
            this.resetStorySpeed();
            Toast.playerInfo('已恢复 1.0x 原速');
          }
        })

        // 顶部返回按钮与右上角弹幕设置/清晰度/纯净沉浸控制栏（支持可选沉浸光感，默认原始黑色模糊）
        if (storyShouldShowTopBar(this.screenLocked, this.pureImmersiveMode, this.isPlaying, this.playError, this.storyTapMode)) {
          if (this.useNativeStoryCtrlGlass()) {
            WithTheme({ colorMode: ThemeColorMode.DARK }) {
              Tabs({ barPosition: BarPosition.End }) {
                TabContent() {
                  Column()
                    .width('100%')
                    .height('100%')
                    .backgroundColor(Color.Transparent)
                    .hitTestBehavior(HitTestMode.None)
                }
                .tabBar(this.storyTopBarTabBar())
              }
              .vertical(false)
              .scrollable(false)
              .barOverlap(true)
              .barBackgroundColor(Color.Transparent)
              .barBackgroundBlurStyle(BlurStyle.NONE)
              .barWidth('100%')
              .barHeight('100%')
              .divider(null)
              .width('100%')
              .height(this.storyTopCtrlHostHeight())
              .clip(false)
              .backgroundColor(Color.Transparent)
              .position({ x: 0, y: Math.max(0, this.topInset - 6) })
              .opacity(this.commentChromeOpacity)
              .hitTestBehavior(HitTestMode.Transparent)
            }
          } else {
            Column() {
              this.storyTopBarInner(false)
            }
            .width('100%')
            .padding({ left: 14, right: 14 + this.titleBtnRightReserveVp })
            .position({ x: 0, y: this.topInset + 4 })
            .opacity(this.commentChromeOpacity)
            .hitTestBehavior(HitTestMode.Transparent)
          }
        }

        StorySponsorPillOverlay({
          sponsorModel: this.sponsorModel,
          stageW: this.stageW,
          stageH: this.stageH,
          topInset: this.topInset,
          bottomInset: this.bottomInset,
          pureImmersiveMode: this.pureImmersiveMode,
          compactViewport: this.isCompactStoryViewport(),
          ultraShortViewport: this.isUltraShortStoryViewport(),
          hasBottomNotice: this.currentSlideHasBottomNotice(),
          vrActive: this.activeSlideVrOn,
          actionRailWidthVp: this.railReserveWidth(),
          actionRailLeftSide: this.railOnLeft(),
          landscapeFsBtnTopY: this.currentSlideLandscapeFsBtnTopY(),
          pureProgressBarReserveVp: this.currentPureProgressReserveVp(),
          overlayOpacity: this.commentChromeOpacity,
          suppressed: this.screenLocked || this.commentSheetOpen || this.heroActive || this.heroPopFrozen || this.playError !== '',
          onSkipActive: () => { this.sponsorCtrl.skipActiveSegmentNow((ms: number) => { this.triggerStorySponsorSkip(ms, false); }); },
          onDismissActive: () => { this.sponsorCtrl.dismissActiveSegment(); },
          onCaptureDraftEnd: () => { this.sponsorCtrl.captureEndNow(this.currentMs); Haptics.tap(); this.sponsorSheetOpen = true; },
          onCancelDraft: () => { this.sponsorCtrl.clearDraft(true); },
          onTouchActive: (active: boolean) => { this.actionRailTouchActive = active; }
        })

        StoryLockOverlay({
          screenLocked: this.screenLocked,
          hintVisible: this.lockHintVisible,
          immersiveActive: this.isStoryControlsImmersiveActive(),
          themeDark: this.themeDark,
          materialQuality: this.materialQuality,
          orbSize: this.storyCtrlMetrics().lockOrbSize,
          iconSize: this.storyCtrlMetrics().lockOrbIcon,
          minimalChrome: this.isStoryMinimalChrome(),
          lockPosY: this.storyLayout().lockBtnPosY,
          lockEdgePadVp: this.storyLayout().lockBtnEdgePadVp,
          onUnlock: () => {
            this.setStoryScreenLocked(false, true);
          }
        })

        // 独立 0x0 锚点挂载 Story 评论、投币、收藏、清晰度、发弹幕与弹幕样式抽屉
        if (this.commentSheetOpen || this.commentSheetMounted) {
          Row().width(0).height(0)
            .bindSheet($$this.commentSheetOpen, this.storyCommentSheet(), this.cachedStoryCommentSheetOpts())
            .onAppear(() => {
              this.commentSheetMounted = true;
            })
        }
        Row().width(0).height(0)
          .bindSheet($$this.coinSheetOpen, this.storyCoinSheet(), this.storyCoinSheetOpts())
        Row().width(0).height(0)
          .bindSheet($$this.favSheetOpen, this.storyFavSheet(), this.storyFavSheetOpts())
        Row().width(0).height(0)
          .bindSheet($$this.qualitySheetOpen, this.storyQualitySheet(), this.storyToolSheetOpts(() => {
            this.qualitySheetOpen = false;
          }, true, '', STORY_QUALITY_SHEET_MAX_VP, STORY_QUALITY_SHEET_RATIO, true))
        Row().width(0).height(0)
          .bindSheet($$this.dmComposeOpen, this.storyDanmakuSheet(), this.storyDmComposeSheetOpts(() => {
            this.dmComposeOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.dmSettingsSheetOpen, this.storyDanmakuSettingsSheet(), this.storyToolSheetOpts(() => {
            this.dmSettingsSheetOpen = false;
          }, true))
        Row().width(0).height(0)
          .bindSheet($$this.moreSheetOpen, this.storyMoreSheet(), this.storyToolSheetOpts(() => {
            this.moreSheetOpen = false;
            this.mediaCtrl.onMoreSheetClosed();
          }, true, '', STORY_MORE_SHEET_MAX_VP, STORY_MORE_SHEET_RATIO, true))
        PlayerVolumePanelHost({ model: this.volPanel })
        SleepTimerSheetHost({
          open: $sleepTimerSheetOpen,
          isLive: false,
          isAudioContext: false,
          bottomInset: this.bottomInset,
          idPrefix: 'story_sleep_sheet',
          buildSheetOpts: () => this.storyToolSheetOpts(() => {
            this.sleepTimerSheetOpen = false;
          }, true, '定时停止播放', 460, 0.58, true)
        })
        VideoShareSheetHost({
          target: this.shareTarget,
          open: this.shareSheetOpen,
          currentSession: (): number => this.sessionSeq,
          bottomInset: this.bottomInset,
          onRequestClose: () => {
            this.shareSheetOpen = false;
          },
          onOpenLogin: () => {
            this.shareSheetOpen = false;
            this.stack.pushPathByName('login', null);
          },
          onOpenAppAuthLogin: () => {
            this.shareSheetOpen = false;
            const loginParam: LoginRouteParam = { preferQrMode: 'app' };
            this.stack.pushPathByName('login', loginParam);
          },
          onOpenWechatShareSettings: () => {
            this.shareSheetOpen = false;
            this.stack.pushPathByName('settings_wechat_share', null);
          },
          buildSheetOpts: () => this.storyToolSheetOpts(() => {
            this.shareSheetOpen = false;
          }, true, '转发与分享', 580, 0.76, true)
        })
        StorySubtitleSheetHost({
          open: $subtitleSheetOpen,
          subModel: this.subModel,
          bottomInset: this.bottomInset,
          buildSheetOpts: () => this.storyToolSheetOpts(() => {
            this.subtitleSheetOpen = false;
          }, true),
          onSelectSubtitleTrack: (idx: number) => {
            void this.subCtrl.selectPrimaryTrack(idx, () => this.currentMs, false);
          },
          onSelectSecondarySubtitleTrack: (idx: number) => {
            void this.subCtrl.selectSecondaryTrack(idx, () => this.currentMs);
          },
          onGenerateAsrSubtitle: () => {
            void this.subCtrl.triggerAsr(() => this.currentMs, () => { this.openAsrSettingsFromStory(); });
          },
          onOpenAsrSettings: () => {
            this.openAsrSettingsFromStory();
          },
          onExportSubtitles: (fmt: 'srt' | 'vtt') => {
            this.subCtrl.exportSubtitles(fmt);
          }
        })
        StorySponsorSheetHost({
          open: $sponsorSheetOpen,
          sponsorModel: this.sponsorModel,
          sponsorCtrl: this.sponsorCtrl,
          currentMs: this.currentMs,
          durationMs: this.durationMs,
          buildSheetOpts: () => this.storyToolSheetOpts(() => { this.sponsorSheetOpen = false; }, true, '空降助手 · 提交片段'),
          getCurrentMs: () => this.currentMs,
          onSeekDirect: (targetMs: number) => { this.seekActiveStoryDirect(targetMs, false); },
          onOpenSettings: () => { this.openSponsorSettingsFromStory(); }
        })
      }
      .width(this.heroActive ? this.heroWinW : '100%')
      .height(this.heroActive ? this.heroWinH : '100%')
      .scale(this.heroActive
        ? { x: this.heroContentScale, y: this.heroContentScale, centerX: '50%', centerY: '50%' }
        : { x: 1, y: 1 })
      .opacity(this.heroActive ? this.heroContentOpacity : 1)
      .renderGroup(shouldEnableHeroContainerRenderGroup(this.heroActive, this.heroPushSurfaceDeferred || this.heroPopFrozen))
      .clip(true)
      .backgroundColor('#000000')
      .onAreaChange((_o: Area, n: Area) => {
        const w: number = Number(n.width);
        const h: number = Number(n.height);
        if (Number.isFinite(w) && w > 100 && Number.isFinite(h) && h > 100) {
          if (Math.abs(w - this.stageW) >= 1) {
            this.stageW = w;
          }
          if (Math.abs(h - this.stageH) >= 1) {
            this.stageH = h;
          }
          this.stageMeasured = true;
          if (this.commentSheetOpen && !this.commentHost.dismissing) {
            this.syncStoryCommentStagePose(true, this.commentSheetExpanded, false);
          }
          const nowLand: boolean = w > h;
          if (nowLand !== this.lastAreaLandscape) {
            this.lastAreaLandscape = nowLand;
            if (this.pureImmersiveMode && this.pageActive && !this.appBackgrounded) {
              SafeArea.syncImmersiveBarsNow();
            }
          }
        }
      })

          if (this.heroActive && this.heroMode === STORY_HERO_MODE_ORB) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.play_circle_fill'))
                .fontSize(22)
                .fontColor([Tokens.accent])
            }
            .width('100%')
            .height('100%')
            .opacity(this.heroOrbIconOpacity)
            .hitTestBehavior(HitTestMode.None)

            Row()
              .width('100%')
              .height('100%')
              .borderRadius(this.heroRadius)
              .border({
                width: 1,
                color: '#59FFFFFF'
              })
              .opacity(this.heroRimOpacity)
              .hitTestBehavior(HitTestMode.None)
          }
        }
        .width(this.heroActive ? this.heroBoxW : '100%')
        .height(this.heroActive ? this.heroBoxH : '100%')
        .borderRadius(this.heroActive ? this.heroRadius : 0)
        .backgroundColor(this.heroActive && this.heroMode === STORY_HERO_MODE_CARD ? Color.Transparent : '#000000')
        .clip(this.heroActive && this.heroMode === STORY_HERO_MODE_ORB)
        .opacity(this.heroShellOpacity)
        .translate({ x: this.heroTx, y: this.heroTy })

        StoryHeroFlyOverlay({ fly: this.heroFly, popSnap: this.heroPopSnap })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .onAreaChange((_o: Area, n: Area) => {
        const w: number = Number(n.width);
        const h: number = Number(n.height);
        if (Number.isFinite(w) && w > 100) {
          this.rootBoxW = w;
        }
        if (Number.isFinite(h) && h > 100) {
          this.rootBoxH = h;
        }
      })
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Color.Transparent)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
      this.pageTrans.setTransitionLifecycle(null, (isPush: boolean) => {
        if (!isPush && this.popCommitted && !this.pageDisposed && !this.isStillTopDestination()) {
          this.cleanupDeferredStoryPopSideEffects(true);
        }
      });
      const sz: number = this.stack.size();
      this.ownStackIndex = sz > 0 ? sz - 1 : -1;
      this.willDisappearPending = false;
      const destId: string = ctx.navDestinationId !== undefined ? ctx.navDestinationId : '';
      if (destId !== '') {
        this.navDestId = destId;
        this.registerHeroHandlers(destId);
      }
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
      if (!this.popCommitted && this.handedOffToDetailItemId === '') {
        this.publishReturnProgressToPlayerIfNeeded();
      }
    })
    .onShown((_reason?: VisibilityChangeReason) => {
      this.willHideNavPending = false;
      this.willDisappearPending = false;
      this.returnBridgePublished = false;
      this.appBackgrounded = false;
      this.pageActive = true;
      if (this.popCommitted) {
        this.popCommitted = false;
        this.storyPopDeferTeardown = false;
        this.storyPopCleanupDone = false;
      }
      this.handedOffToDetailItemId = '';
      if (!this.commentSheetOpen && !this.commentHost.dismissing &&
        (this.commentStageScale !== 1 || this.commentStageTy !== 0 || this.commentChromeOpacity !== 1)) {
        this.syncStoryCommentStagePose(false, false, false);
      }
      if (this.needsRelationResyncOnShow) {
        this.needsRelationResyncOnShow = false;
        const curRelItem: VideoCardItem | null = this.currentItem();
        if (curRelItem !== null && BiliHttp.hasLoginCookie()) {
          this.syncSlideRelation(curRelItem, true);
        }
      }
      if (InAppPipManager.isActive()) {
        InAppPipManager.close();
      }
      SafeArea.enterDarkSurface(this.darkBarToken);
      SafeArea.enterStoryOrientationScope(this.storyOrientToken);
      void SafeArea.syncLandscapeMultiWindow(false);
      if (this.pureImmersiveMode) {
        SafeArea.enterImmersiveBars(this.immersiveBarToken);
      }
      this.syncKeepScreenOnState(true);
      this.mediaCtrl.onShown();
      const storyColorCfg: AppSettings = PrefsStore.settings();
      refreshSystemAiHdrOnForeground(resolveScopedSdrColorMode(storyColorCfg.sdrFullColorMode, storyColorCfg.sdrFullColorStory));
      const active: StoryPlayerSlot | null = this.activeSlot();
      const curItemForRet: VideoCardItem | null = this.currentItem();
      const curBvForRet: string = (active !== null && active.bvid !== '')
        ? active.bvid
        : (curItemForRet !== null ? this.resolveItemBvid(curItemForRet) : '');
      const curCidForRet: number = (active !== null && active.cid > 0)
        ? active.cid
        : (this.currentCid > 0 ? this.currentCid : (curItemForRet !== null ? curItemForRet.cid : 0));
      const wasLentSlot: boolean = this.lentToPlayerItemId !== '' &&
        active !== null && this.lentToPlayerItemId === active.itemId;
      const lentLastPosMs: number = this.lentToPlayerLastPosMs;
      this.lentToPlayerItemId = '';
      this.lentToPlayerLastPosMs = 0;
      const fsReturn: StoryFsReturnPayload | null = curBvForRet !== ''
        ? StoryFsReturnBridge.consumeFor(curBvForRet)
        : null;
      const returnedHandoff: AvPlayerHandoffPayload | null = curBvForRet !== ''
        ? PlayerInstanceHandoff.claimPlayerToStory(curBvForRet, curCidForRet)
        : null;
      if (returnedHandoff !== null && active === null && !returnedHandoff.ctrl.isDisposed()) {
        returnedHandoff.ctrl.silenceAndPauseNow(true);
        void returnedHandoff.ctrl.release();
      }
      const returnRecovery: StoryReturnRecoveryDecision = resolveStoryReturnRecoveryAction({
        claimedLiveHandoff: returnedHandoff !== null && active !== null && !returnedHandoff.ctrl.isDisposed(),
        wasLentToPlayer: wasLentSlot,
        hasActiveSlot: active !== null,
        hasFsReturn: fsReturn !== null,
        fsReturnWasPlaying: fsReturn !== null ? fsReturn.wasPlaying : false,
        fsReturnPosMs: fsReturn !== null ? fsReturn.posMs : 0,
        slotLastPosMs: lentLastPosMs
      });
      if (returnRecovery.action === 'adopt_live' && active !== null && returnedHandoff !== null) {
        const adoptedCtrl: AvPlayerController = returnedHandoff.ctrl;
        const liveHdr: boolean = this.resolveSlotHdrBoost(active, returnedHandoff.isHdr || adoptedCtrl.isHdrActive());
        const st: StoryAdoptedSlotState = storyApplyReturnedHandoffToSlot(active, returnedHandoff, liveHdr);
        this.applyActiveHdr(liveHdr);
        if (st.liveDur > 0) {
          this.durationMs = st.liveDur;
          this.subCtrl.updateDurationMs(st.liveDur);
          this.sponsorCtrl.updateDurationMs(st.liveDur);
        }
        if (st.vw > 0 && st.vh > 0) { this.videoW = st.vw; this.videoH = st.vh; }
        if (st.liveQn > 0 && st.liveQn < 30000) { this.activeQuality = st.liveQn; }
        if (returnedHandoff.acceptQualities.length > 0) { this.activeAcceptQualities = returnedHandoff.acceptQualities.slice(); }
        if (st.liveSpeed > 0) {
          this.playbackSpeed = st.liveSpeed;
          this.speedBeforeBoost = st.liveSpeed;
          this.dmHitBridge.setPlaybackSpeed(st.liveSpeed);
        }
        adoptedCtrl.setBackgroundPlayPolicy(AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL);
        adoptedCtrl.setManualBgListenResumeListener((): boolean => this.bgListenCtrl.resumeManualBgListenFromSession(active.itemId));
        adoptedCtrl.rebindCallbacks(this.buildSlotCallbacks(active.itemId));
        this.mediaCtrl.syncActiveSlotVolume(adoptedCtrl);
        this.isPlaying = st.playingNow;
        this.firstFrameReady = st.firstFrameReady;
        this.isBuffering = false;
        this.playError = '';
        this.currentMs = st.livePos;
        this.dmHitBridge.setTimeMs(st.livePos);
        this.subCtrl.syncAtMs(st.livePos);
        this.checkStorySponsorAtMs(st.livePos, false);
        this.danmakuSeekRev += 1;
        this.bumpSlotVisualRev();
        this.syncActiveColorState();
        this.syncActiveContinuePlay(Math.max(0, st.livePos), true);
        if (this.colorPlan.wantWideGamut) { SafeArea.enterWideGamut(this.wideGamutToken); }
        if (active.colorSurfaceKind !== 'direct' && active.colorCtrl !== null) { active.colorCtrl.setPaused(false); }
        const liveSidNow: string = this.effectiveSlotSurfaceId(active);
        if (liveSidNow !== '') { adoptedCtrl.updateSurface(liveSidNow); }
        if (this.storyDanmakuOn && this.currentCid > 0) {
          this.ensureStoryDanmakuForMs(Math.max(0, st.livePos), this.sessionSeq);
        }
        adoptedCtrl.reconcileUiStateNow();
        void adoptedCtrl.handleForegroundReturn(liveSidNow);
        DiagLog.record('HANDOFF', 'player->story adopt bv=' + curBvForRet + ' cid=' + String(curCidForRet) +
          ' st=' + st.nativeSt + ' pos=' + String(st.livePos) + ' sid=' + (liveSidNow !== '' ? 'ok' : 'pending'));
      } else {
        this.syncActiveColorState();
        this.syncActiveContinuePlay(Math.max(0, this.currentMs), true);
        if (this.colorPlan.wantWideGamut) {
          SafeArea.enterWideGamut(this.wideGamutToken);
        }
        if (active !== null && active.vrActive && active.vrCtrl !== null) {
          active.vrCtrl.setPaused(false);
          active.vrCtrl.setGyroEnabled(this.vrGyroOn);
        }
        if (active !== null && active.colorSurfaceKind !== 'direct' && active.colorCtrl !== null) {
          active.colorCtrl.setPaused(false);
        }
        if (returnRecovery.action === 'reload_lent_slot' && active !== null) {
          DiagLog.record('HANDOFF', 'story reload lent slot bv=' + curBvForRet + ' pos=' + String(returnRecovery.resumeMs) +
            ' play=' + (returnRecovery.autoPlay ? '1' : '0'));
          this.currentMs = returnRecovery.resumeMs;
          active.currentMs = returnRecovery.resumeMs;
          this.dmHitBridge.setTimeMs(returnRecovery.resumeMs);
          this.subCtrl.syncAtMs(returnRecovery.resumeMs);
          this.checkStorySponsorAtMs(returnRecovery.resumeMs, false);
          this.danmakuSeekRev += 1;
          if (returnRecovery.autoPlay) {
            if (returnRecovery.resumeMs >= 1000) {
              this.pendingInitialResumeItemId = active.itemId;
              this.pendingInitialResumeMs = returnRecovery.resumeMs;
            }
            this.activateSlide(this.currentIndex, true);
          } else {
            this.isPlaying = false;
            void this.loadSlotMedia(active, false, true, returnRecovery.resumeMs);
          }
        } else {
          const rebuiltVideoOnShown: boolean = this.bgListenCtrl.restoreVideoOnForegroundIfNeeded();
          const ctrl: AvPlayerController | null = active !== null ? active.ctrl : null;
          if (ctrl !== null) {
            if (!rebuiltVideoOnShown) {
              const effectivePlaying: boolean = ctrl.isEffectiveUiPlaying();
              this.isPlaying = effectivePlaying;
              if (!effectivePlaying) {
                this.isBuffering = false;
              }
              if (active !== null && active.currentMs >= 0 && !this.isSeeking && !this.isPanSeeking) {
                this.currentMs = active.currentMs;
                this.dmHitBridge.setTimeMs(active.currentMs);
                this.subCtrl.syncAtMs(active.currentMs);
                this.checkStorySponsorAtMs(active.currentMs, false);
              }
              if (this.storyDanmakuOn && this.currentCid > 0 && this.danmakus.length === 0) {
                this.ensureStoryDanmakuForMs(Math.max(0, this.currentMs), this.sessionSeq);
              }
              ctrl.reconcileUiStateNow();
            }
            if (fsReturn !== null) {
              this.currentMs = fsReturn.posMs;
              if (active !== null) {
                active.currentMs = fsReturn.posMs;
              }
              this.dmHitBridge.setTimeMs(fsReturn.posMs);
              this.subCtrl.syncAtMs(fsReturn.posMs);
              this.checkStorySponsorAtMs(fsReturn.posMs, false);
              this.danmakuSeekRev += 1;
            }
            const liveSidNow: string = active !== null ? this.effectiveSlotSurfaceId(active) : '';
            if (rebuiltVideoOnShown && liveSidNow !== '') {
              ctrl.updateSurface(liveSidNow, true);
            }
            const fgTask: Promise<void> = rebuiltVideoOnShown
              ? Promise.resolve()
              : ctrl.handleForegroundReturn(liveSidNow);
            const shouldResumeStoryNavReturn: boolean = this.resumeActiveOnNavReturn && fsReturn === null;
            this.resumeActiveOnNavReturn = false;
            if (shouldResumeStoryNavReturn && active !== null && !this.pageDisposed && !ctrl.isUserPaused() &&
              !ctrl.isEffectiveUiPlaying()) {
              active.wantPlay = true;
              ctrl.setAvSessionEnabled(true);
              if (!ctrl.play()) {
                this.activateSlide(this.currentIndex, true);
              }
            }
            void fgTask.then(() => {
              if (this.pageDisposed || !this.pageActive || active === null || fsReturn === null) {
                return;
              }
              if (fsReturn.posMs > 0) {
                ctrl.seekTo(fsReturn.posMs);
              }
              if (fsReturn.wasPlaying) {
                active.wantPlay = true;
                ctrl.setAvSessionEnabled(true);
                if (!ctrl.play()) {
                  this.activateSlide(this.currentIndex, true);
                }
              }
            });
          }
        }
      }
      KeyboardShortcuts.registerBackHandler(this.shortcutId, (): boolean => {
        if (this.commentSheetOpen) {
          if (!this.commentCtrl.handleBackPress()) {
            this.closeStoryCommentSheet();
          }
          return true;
        }
        if (this.favSheetOpen) {
          this.favSheetOpen = false;
          this.flushStoryFavSelectionOnDismiss();
          return true;
        }
        if (this.dmComposeOpen) {
          this.dmComposeOpen = false;
          return true;
        }
        if (this.qualitySheetOpen) {
          this.qualitySheetOpen = false;
          return true;
        }
        if (this.moreSheetOpen) {
          this.moreSheetOpen = false;
          this.mediaCtrl.onMoreSheetClosed();
          return true;
        }
        if (this.dmSettingsSheetOpen) {
          this.dmSettingsSheetOpen = false;
          return true;
        }
        if (this.subtitleSheetOpen) {
          this.subtitleSheetOpen = false;
          return true;
        }
        if (this.sponsorSheetOpen) {
          this.sponsorSheetOpen = false;
          return true;
        }
        if (this.shareSheetOpen) {
          this.shareSheetOpen = false;
          return true;
        }
        if (this.sleepTimerSheetOpen) {
          this.sleepTimerSheetOpen = false;
          return true;
        }
        if (this.coinSheetOpen) {
          this.coinSheetOpen = false;
          return true;
        }
        if (this.screenLocked) {
          this.lockHintVisible = true;
          this.scheduleHideLockHint();
          Toast.playerInfo('屏幕已锁定，请先点击锁屏图标解锁');
          return true;
        }
        if (this.pureImmersiveMode) {
          this.setPureImmersiveMode(false);
          return true;
        }
        if (this.vrDragLocked) {
          this.vrDragLocked = false;
          Toast.playerInfo('已恢复上下滑切换视频');
          return true;
        }
        if (this.popCommitted) {
          return true;
        }
        const hadPushInFlight: boolean = this.heroPushRunning;
        if (hadPushInFlight) {
          this.finishActiveHeroPushIfAny();
        }
        if (this.bgListenCtrl.tryHandoffOnLeave(hadPushInFlight)) {
          return true;
        }
        this.armStoryPopDeferOnLeave(true);
        if (this.canHeroPop()) {
          this.triggerPopWithVisualPrep(hadPushInFlight);
          return true;
        }
        this.silenceAllSlots(true, true);
        if (hadPushInFlight) {
          this.heroDeferredPopTimer = setTimeout(() => {
            this.heroDeferredPopTimer = -1;
            if (!this.pageDisposed) {
              this.stack.pop();
            }
          }, 24);
          return true;
        }
        return false;
      });
    })
    .onHidden((reason?: VisibilityChangeReason) => {
      if (reason !== VisibilityChangeReason.CONTENT_COVER) {
        KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
      }
      const navWillHide: boolean = this.willHideNavPending;
      this.willHideNavPending = false;
      if (reason === VisibilityChangeReason.CONTENT_COVER) {
        return;
      }
      const isNavTransition: boolean = reason === VisibilityChangeReason.TRANSITION;
      const isAppBackground: boolean = reason === VisibilityChangeReason.APP_STATE ||
        (!isNavTransition && AvPlayerController.isAppInBackground()) ||
        (!isNavTransition && !this.willDisappearPending && this.isStillTopDestination()) ||
        (reason === undefined && !navWillHide && !this.willDisappearPending);
      const deferForStoryPop: boolean = !isAppBackground && this.popCommitted && (this.storyPopDeferTeardown || this.heroActive);
      this.reportActiveStoryHeartbeat(false, false);
      if (!deferForStoryPop) {
        PrefsStore.flushLocalHistoryNow();
      }
      if (isAppBackground) {
        PrefsStore.flushRecentSeenImmediate();
        this.appBackgrounded = true;
        this.sponsorFadeHost.cancel(true);
        this.seekHaptics.reset();
        SafeArea.leaveImmersiveBars(this.immersiveBarToken);
        SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
        this.clearSingleTapTimer();
        this.clearLockHintTimer();
        this.resetTwoFingerImmersiveState();
        this.resetStorySideMediaDrag();
        this.mediaCtrl.onHidden(true);
        this.clearStallWatchdog();
        this.clearPendingNextPrefetch();
        SafeArea.leaveWideGamut(this.wideGamutToken);
        const active: StoryPlayerSlot | null = this.activeSlot();
        this.slots.forEach((slot: StoryPlayerSlot) => {
          if (slot.vrCtrl !== null) {
            slot.vrCtrl.setPaused(true);
          }
          if (slot.colorCtrl !== null) {
            slot.colorCtrl.setPaused(true);
          }
          if (active !== null && slot === active) {
            return;
          }
          slot.wantPlay = false;
          slot.ctrl.setAvSessionEnabled(false);
          slot.ctrl.silenceAndPauseNow(false);
          if (slot.loadState === 'playing') {
            slot.loadState = 'paused';
          }
        });
        this.bgListenCtrl.enterSystemBackground();
        if (active !== null && AvPlayerController.isActiveOrSessionOwner(active.ctrl)) {
          const bgCfg: AppSettings = PrefsStore.settings();
          if (playerShouldAllowBackgroundPlay(
            false,
            this.bgListenCtrl.isSystemBgActive(),
            false,
            bgCfg.bgPlay,
            bgCfg.autoBgListenOnLeave,
            active.ctrl.isManualBgListenGranted()
          )) {
            active.ctrl.prepareForBackgroundPlay();
          } else {
            active.wantPlay = bgCfg.autoResumeOnForeground && active.wantPlay;
            active.ctrl.pauseForBackgroundDisabled();
            if (active.loadState === 'playing') {
              active.loadState = 'paused';
            }
          }
        }
        return;
      }
      if (!deferForStoryPop) {
        PrefsStore.flushRecentSeenImmediate();
      }
      AppStorage.setOrCreate('activeContinuePlay', undefined);
      this.needsRelationResyncOnShow = true;
      this.coinSheetOpen = false;
      this.pageActive = false;
      this.sponsorFadeHost.cancel(false);
      this.setStoryScreenLocked(false, false);
      this.clearSingleTapTimer();
      this.seekHaptics.reset();
      this.resetTwoFingerImmersiveState();
      this.resetStorySideMediaDrag();
      this.mediaCtrl.onHidden(false);
      this.clearStallWatchdog();
      this.clearPendingNextPrefetch();
      this.pendingAdvanceAfterDislikeIdx = -1;
      if (deferForStoryPop) {
        // 竖屏退场动画（一镜到底或右滑退场）在途：将同步磁盘落盘、窗口方向/状态栏/广色域 IPC 与底层释放延后至退场落定后执行，
        // 彻底消除侧滑返回首帧同步磁盘 I/O + 5 连窗口 IPC 导致的严重掉帧。
        return;
      }
      SafeArea.leaveImmersiveBars(this.immersiveBarToken);
      SafeArea.leaveStoryOrientationScope(this.storyOrientToken);
      SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
      SafeArea.leaveWideGamut(this.wideGamutToken);
      SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
      const coveringStoryChild: string = !this.willDisappearPending
        ? resolveCoveringChildRouteName(this.stack.getAllPathName(), this.ownStackIndex, 'story')
        : '';
      const activeForCover: StoryPlayerSlot | null = this.activeSlot();
      const storyCoverAct: 'pause_and_resume_on_return' | 'keep_playing' | 'pause_no_resume' = activeForCover !== null
        ? resolveStorySubRouteCoverAction(
          PrefsStore.settings().playerSubRoutePlayMode,
          coveringStoryChild,
          this.isPlaying || activeForCover.ctrl.isActivelyPlayingOrResuming(),
          activeForCover.ctrl.isUserPaused()
        )
        : 'pause_no_resume';
      if (storyCoverAct === 'keep_playing' && activeForCover !== null) {
        this.resumeActiveOnNavReturn = false;
        this.slots.forEach((slot: StoryPlayerSlot) => {
          if (slot === activeForCover) {
            return;
          }
          slot.wantPlay = false;
          slot.ctrl.setAvSessionEnabled(false);
          slot.ctrl.silenceAndPauseNow(false);
          if (slot.loadState === 'playing') {
            slot.loadState = 'paused';
          }
        });
      } else if (storyCoverAct === 'pause_and_resume_on_return' && activeForCover !== null) {
        this.resumeActiveOnNavReturn = true;
        this.slots.forEach((slot: StoryPlayerSlot) => {
          if (slot.vrCtrl !== null) { slot.vrCtrl.setPaused(true); }
          if (slot.colorCtrl !== null) { slot.colorCtrl.setPaused(true); }
          if (slot === activeForCover) {
            slot.wantPlay = false;
            slot.ctrl.pauseForNavigationCover();
            if (slot.loadState === 'playing') { slot.loadState = 'paused'; }
          } else {
            slot.wantPlay = false;
            slot.ctrl.setAvSessionEnabled(false);
            slot.ctrl.silenceAndPauseNow(false);
            if (slot.loadState === 'playing') { slot.loadState = 'paused'; }
          }
        });
      } else {
        this.resumeActiveOnNavReturn = false;
        this.silenceAllSlots(false);
      }
    })
    .onBackPressed(() => {
      const openImg: string | undefined = AppStorage.get<string>('bigImg');
      if (openImg !== undefined && openImg !== '') {
        AppStorage.setOrCreate('bigImgCloseReq', Date.now());
        return true;
      }
      if (this.commentSheetOpen) {
        if (!this.commentCtrl.handleBackPress()) {
          this.closeStoryCommentSheet();
        }
        return true;
      }
      if (this.favSheetOpen) {
        this.favSheetOpen = false;
        this.flushStoryFavSelectionOnDismiss();
        return true;
      }
      if (this.dmComposeOpen) {
        this.dmComposeOpen = false;
        return true;
      }
      if (this.qualitySheetOpen) {
        this.qualitySheetOpen = false;
        return true;
      }
      if (this.moreSheetOpen) {
        this.moreSheetOpen = false;
        this.mediaCtrl.onMoreSheetClosed();
        return true;
      }
      if (this.dmSettingsSheetOpen) {
        this.dmSettingsSheetOpen = false;
        return true;
      }
      if (this.subtitleSheetOpen) {
        this.subtitleSheetOpen = false;
        return true;
      }
      if (this.sponsorSheetOpen) {
        this.sponsorSheetOpen = false;
        return true;
      }
      if (this.shareSheetOpen) {
        this.shareSheetOpen = false;
        return true;
      }
      if (this.sleepTimerSheetOpen) {
        this.sleepTimerSheetOpen = false;
        return true;
      }
      if (this.coinSheetOpen) {
        this.coinSheetOpen = false;
        return true;
      }
      if (this.screenLocked) {
        this.lockHintVisible = true;
        this.scheduleHideLockHint();
        Toast.playerInfo('屏幕已锁定，请先点击锁屏图标解锁');
        return true;
      }
      if (this.pureImmersiveMode) {
        this.setPureImmersiveMode(false);
        return true;
      }
      if (this.vrDragLocked) {
        this.vrDragLocked = false;
        Toast.playerInfo('已恢复上下滑切换视频');
        return true;
      }
      if (this.popCommitted) {
        return true;
      }
      const hadPushInFlight: boolean = this.heroPushRunning;
      if (hadPushInFlight) {
        this.finishActiveHeroPushIfAny();
      }
      if (this.bgListenCtrl.tryHandoffOnLeave(hadPushInFlight)) {
        return true;
      }
      this.armStoryPopDeferOnLeave(true);
      if (this.canHeroPop()) {
        this.triggerPopWithVisualPrep(hadPushInFlight);
        return true;
      }
      this.silenceAllSlots(true, true);
      if (hadPushInFlight) {
        this.heroDeferredPopTimer = setTimeout(() => {
          this.heroDeferredPopTimer = -1;
          if (!this.pageDisposed) {
            this.stack.pop();
          }
        }, 24);
        return true;
      }
      return false;
    })
  }
}
