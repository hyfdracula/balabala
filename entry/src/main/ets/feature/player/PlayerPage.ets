import { CommonModifier, LengthMetrics } from '@kit.ArkUI';
import uiMaterial from '@ohos.arkui.uiMaterial';
import { audio } from '@kit.AudioKit';
import { avSession } from '@kit.AVSessionKit';
import { BusinessError, commonEventManager } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { connection } from '@kit.NetworkKit';
import {
  Adaptive,
  isCompactHeight
} from '../../common/Adaptive';
import { BiliLinkNavigator } from '../../common/BiliLinkNavigator';
import { ParsedBiliLink } from '../../common/BiliLinkParser';
import { ChargeContentLabel } from '../../common/ChargeContentLabel';
import {
  TopBarMaskStyle,
  TopGradientBlurBackdrop,
  normalizeTopBarMaskStyle
} from '../../common/Chrome';
import { DiagLog } from '../../common/DiagLog';
import { AppCtx } from '../../common/AppCtx';
import { pickAndUploadCommentPics } from '../../common/CommentPicHelper';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import {
  HeroPlayerHandler,
  HeroRectVp,
  HeroSourceSnapshot,
  HeroTransition
} from '../../common/HeroTransition';
import { InAppPipHandoff, InAppPipManager } from '../../common/InAppPip';
import {
  hasModifierKey,
  hasShiftModifierKey,
  KEY_COMMA,
  KEY_D,
  KEY_DPAD_DOWN,
  KEY_DPAD_LEFT,
  KEY_DPAD_RIGHT,
  KEY_DPAD_UP,
  KEY_EQUALS,
  KEY_F,
  KEY_J,
  KEY_K,
  KEY_L,
  KEY_LEFT_BRACKET,
  KEY_M,
  KEY_MEDIA_FAST_FORWARD,
  KEY_MEDIA_NEXT,
  KEY_MEDIA_PAUSE,
  KEY_MEDIA_PLAY,
  KEY_MEDIA_PLAY_PAUSE,
  KEY_MEDIA_PREVIOUS,
  KEY_MEDIA_REWIND,
  KEY_MINUS,
  KEY_PERIOD,
  KEY_PLUS,
  KEY_RIGHT_BRACKET,
  KEY_SPACE,
  KeyboardShortcuts
} from '../../common/KeyboardShortcuts';
import { GLASS_STRENGTH_DEFAULT, Mat, PLAYER_GLASS_TIER_DEFAULT, PlayerGlassTier } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import {
  playerRouteSignature,
  pushFreshStoryRoute,
  replaceFreshStoryRoute
} from '../../common/NavRouteHelper';
import { parseCutoutSnapshot, SafeArea, DeviceGravityOrient } from '../../common/SafeArea';
import { ShareHelper } from '../../common/ShareHelper';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { SmartGrip } from '../../common/SmartGrip';
import { StorageKeys } from '../../common/StorageKeys';
import { FollowedUpLabel } from '../../common/FollowedUpLabel';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  ActiveContinuePayload,
  AiSummaryItem,
  CommentItem,
  CommentJumpLink,
  CommentJumpTarget,
  DanmakuItem,
  FavFolderItem,
  InAppPipPayload,
  OfflineCacheFolder,
  OfflineCacheItem,
  OfflineHubRouteParam,
  PlayerRouteParam,
  PlayStreamBundle,
  SearchRouteParam,
  SponsorSegment,
  StoryRouteParam,
  SubtitleCue,
  SubtitleTrackMeta,
  UpSpaceRouteParam,
  UploadedDynPic,
  VideoBgmTrack,
  VideoCardItem,
  VideoDetailModel,
  VideoHighEnergy,
  VideoNoteItem,
  VideoPagePart,
  VideoSeasonEpisode,
  VideoShotInfo,
  VideoStaffMember,
  VideoViewPoint,
  WebRouteParam,
  WhisperSessionItem
} from '../../common/Types';
import { VideoGalleryHelper, VideoGallerySaveResult } from '../../common/VideoGalleryHelper';
import { resolvePlayerIntroViewCount } from '../../common/CoverViewCountPolicy';
import { VideoFrameCaptureHelper } from '../../core/player/VideoFrameCaptureHelper';
import { AiClientApi, ASR_LOCAL_TRACK_ID, AsrCachedSubtitleRecord, AsrTranscribeResult } from '../../core/api/AiClientApi';
import { AsrAudioSourceCandidate, formatAsrCompleteToast } from '../../core/api/AsrAudioPolicy';
import { normalizeAiSummaryItem } from '../../core/api/AiSummaryParser';
import { normalizeOnlineWatchingText } from '../../core/api/BiliApiJson';
import { BiliMusicApi, VideoBgmArtist, mergeVideoBgmTrackLists, shouldFetchVideoBgmList } from '../../core/api/BiliMusicApi';
import {
  extractStaffMids,
  resolveEffectiveStaffList,
  resolveStaffMemberFollowed
} from '../../core/api/BiliStaffHelper';
import { BlockUserCoordinator } from '../../core/filter/BlockUserCoordinator';
import { resolveWhisperShareCardMeta, WhisperShareMetaResolved } from '../../core/api/BiliImGrpcCodec';
import {
  BiliUserApi,
  FavFoldersResult,
  OwnerCardStats,
  RelationActionResult,
  RepostVideoResult,
  UpCollectionItem,
  UpCollectionsPage,
  UpCollectionVideosPage,
  WhisperSendResult
} from '../../core/api/BiliUserApi';
import {
  BangumiUserStatus,
  BiliVideoApi,
  CommentDialogPage,
  CommentFetchMeta,
  CommentThreadResult,
  DealFavoriteResult,
  isDolbyVisionQuality,
  isHdrQuality,
  PlayerV2Meta,
  qualityBadgeText,
  qualityLabelOf,
  resolveBangumiUnitByTypeLabel,
  resolveCommentDialogId,
  SeasonSubscribeResult,
  VideoActionResult,
  VideoRelationState,
  WatchLaterActionResult
} from '../../core/api/BiliVideoApi';
import {
  SeasonFavChangeEvent,
  canSubscribeUgcSeason,
  computeSeasonFavDisplayCount,
  decodeSeasonFavChange,
  encodeSeasonFavChange,
  sharedSeasonSubscribeCache
} from '../../core/api/SeasonSubscribeHelper';
import { sharedWatchLaterStore } from '../../core/api/WatchLaterStateHelper';
import {
  SponsorBlockApi,
  SponsorSubmitResult,
  SponsorVoteResult,
  isSponsorSegmentHit,
  resolveSponsorAction
} from '../../core/api/SponsorBlockApi';
import { DanmakuHitBridge, DanmakuHitMatch, DanmakuOverlay } from '../../core/danmaku/DanmakuOverlay';
import {
  decideStageTapWithPickedDanmaku,
  PickedDanmakuAnchor,
  PickedDanmakuStageTapAction
} from '../../core/danmaku/DanmakuPinRules';
import {
  DanmakuPrefsSnapshot,
  danmakuEffectiveArea,
  danmakuPrefsEqual,
  danmakuPrefsFromSettings,
  danmakuWithBlockedHash,
  danmakuWithBlockedWord,
  danmakuWritePrefsToSettings
} from '../../core/danmaku/DanmakuPrefsModel';
import {
  BiliDanmakuApi,
  DanmakuLikeStat,
  DanmakuSegmentResult,
  DanmakuSendResult,
  DanmakuThumbupResult
} from '../../core/danmaku/DanmakuProto';
import { shouldResetDanmakuOnCidChange } from '../../core/danmaku/DanmakuResilienceRules';
import { DanmakuQuickPanel, danmakuColorHexOf } from '../../core/danmaku/DanmakuSettingsPanel';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { CommentAiSyncResult, CommentThreadController } from '../../core/comment/CommentThreadController';
import {
  resolveCommentCopyToastText,
  shouldEnableWholeCommentLongPress
} from '../../core/comment/CommentCopyPolicy';
import {
  isSubReplyFabMode,
  resolveSubReplyBackStep,
  SubReplyBackStep
} from '../../core/comment/SubReplyInputPolicy';
import { shouldShowSubReplyRoot } from '../../core/comment/SubReplyRootPolicy';
import {
  appendUniqueId,
  buildCommentUpSpaceRoute,
  CommentJumpMatch,
  CommentMergeResult,
  computeSubReplyScrollDelayMs,
  computeSubReplyTargetListIndex,
  formatSubReplyContent,
  mergeUniqueComments,
  prependCommentIfMissing,
  removeCommentByRpid,
  resolveCommentJumpMatch,
  SUB_REPLY_SORT_DEFAULT,
  toggleIdInList
} from '../../core/comment/CommentThreadHelpers';
import { HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import { BiliHttp, StreamDownloadResult } from '../../core/net/BiliHttp';
import { avToBv, bvToAv } from '../../core/net/Md5';
import { CompactNetworkKind, CompactNetworkStatus, NetUtil } from '../../core/net/NetUtil';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import {
  AvPlayerController,
  computeVideoRenderBox,
  PlayerCallbacks,
  VideoRenderBox
} from '../../core/player/AvPlayerController';
import { LocalMpdServer } from '../../core/player/DashMpdBuilder';
import {
  OFFLINE_CACHED_SUBTITLE_TRACK_ID,
  OFFLINE_CACHED_SUBTITLE_TRACK_URL,
  OfflinePlaybackDecision,
  OfflineSessionHydration,
  prepareOfflineSessionHydration,
  resolveOfflinePlaybackCandidate,
  resolvePlayerQualityBadgeText,
  shouldSkipNetworkWarmupForRoute
} from '../../core/player/OfflinePlaybackRules';
import { PlayPreloadCache, WarmBangumiEntry, WarmVideoEntry } from '../../core/player/PlayPreloadCache';
import {
  resolveAuthoritativeVideoCid,
  shouldRetryStreamWithAuthoritativeCid,
  VideoCidResolution
} from '../../core/player/VideoCidRules';
import { shouldDispatchUiProgressUpdate } from '../../core/player/SystemMediaBridge';
import {
  resolveVideoShotFrame,
  VideoShotCache,
  VideoShotFrameLoc,
  VideoShotPreviewCanvas
} from '../../core/player/VideoShotPreview';
import {
  VR_FOV_DEFAULT,
  VR_PROJ_SPHERE,
  VrController,
  vrProjectionLabel
} from '../../core/player/VrController';
import { ColorSurfaceView } from '../../core/player/ColorSurfaceView';
import {
  ColorStageSyncOutcome,
  createDefaultColorPlan,
  EffectiveColorPlan,
  applyOpaqueVideoSurfaceConfig,
  formatSdrColorApplyToast,
  formatSdrColorFallbackToast,
  getSdrColorCapabilities,
  isSdrColorModeSelectable,
  isVpeSdr2HdrHardwareSupported,
  normalizeSdrFullColorMode,
  SDR_FULL_COLOR_OFF,
  SdrColorCapabilities,
  sdrColorModeUnavailableReason,
  shouldBypassVideoStageBlurForHdr,
  VideoColorStageHost
} from '../../core/player/VideoColorController';
import { VrSurfaceView } from '../../core/player/VrSurfaceView';
import { CastManager, CastMediaRequest, CastStateSnapshot } from '../../core/cast/CastManager';
import {
  isResumePositionCompleted,
  isWatchProgressCompleted,
  reconcileResumeWithActualDuration,
  resolveEffectiveVideoPartDurationMs,
  resolveInitialResumeDecision,
  ResumeStartDecision,
  sharedWatchProgressIndex,
  shouldApplyCloudV2Resume,
  WatchProgressRecord
} from '../../core/storage/WatchProgressHelper';
import { WatchProgressSync } from '../../core/storage/WatchProgressSync';
import { CastDevice } from '../../core/cast/DlnaCastClient';
import { AvatarCache } from '../../core/storage/AvatarCache';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { OfflineCacheManager, OfflineDownloadRequest } from '../../core/storage/OfflineCacheManager';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  applyVideoNotInterested,
  filterListAfterNotInterested,
  VideoNotInterestedReason
} from '../home/VideoCardView';
import { setNotInterestedAutoNextPref } from '../home/VideoCardLayoutHelper';
import {
  buildPlayerFeedbackCard,
  pickNextPlayerVideoAfterNotInterested,
  PlayerNotInterestedNextPlan,
  resolvePlayerMoreFeedbackMeta
} from '../../common/VideoNotInterestedPolicy';
import {
  ASPECT_MODES,
  aspectLabelOf,
  autoRotateModeLabel,
  batterySymbolOf,
  buildPlayerPanelTabs,
  buildStubDetailForCard,
  buildStubDetailForHistory,
  CompactBatteryStatus,
  EMPTY_COMMENT_ITEM,
  findCueTextAtSec,
  formatNowClockText,
  formatVideoScale,
  fullscreenStatusItemsSummary,
  loopModeLabel,
  MAX_VIDEO_HISTORY_DEPTH,
  networkSymbolOf,
  normalizeFullscreenClockMode,
  pickNextIndex,
  PlayerHistoryEntry,
  pruneVideoHistorySnapshots,
  readCompactBatteryStatus,
  resolveAutoRotateMode,
  resolveEffectiveDetailSnapshot,
  resolveEffectiveRelatedSnapshot,
  resolveHistoryScrollRestoreY,
  resolveStoryHandoffDetail,
  sampleHighEnergyBars,
  shouldPreservePendingRelatedOnSecondaryClear,
  shouldSkipRelatedFetchOnSecondaryLoad,
  SLEEP_MINUTES,
  LONG_SLIDE_SPEEDS
} from './PlayerModels';
import { ChapterTrackMarkersView, HighEnergyWaveView } from './PlayerWidgets';
import {
  SponsorBarRenderSegment,
  buildSponsorBarSegments,
  findSponsorSegmentAtMs,
  formatDragSponsorBadgeText
} from './PlayerSponsorBarRules';
import { SponsorTrackSegmentsView } from './SponsorTrackSegmentsView';
import { PlayerSessionScope } from './PlayerSessionScope';
import {
  checkAndRecordKeyEventDedup,
  createKeyDedupState,
  KeyboardRightHoldController,
  KeyboardRightHostBridge,
  KeyboardRightKeyDecision,
  KeyDedupState,
  resolveKeyboardBoostHudTopPad,
  resolveKeyboardBoostTargetSpeed,
  resolvePlayerKeyboardShortcutBlocked,
  shouldRestorePlayerKeyFocusOnModalClose
} from './PlayerKeyboardSpeedBoost';
import {
  BRIGHTNESS_HAPTIC_MAX,
  BRIGHTNESS_HAPTIC_MIN,
  BrightnessHapticTracker,
  BrightnessStepResult,
  ClampedLongPressSpeedStep,
  ClampedVerticalDragStep,
  LongPressEndOutcome,
  LongPressVerticalResult,
  normalizeSpeedLockHintMode,
  PlayerGestureHudModel,
  PlayPauseControlsOutcome,
  playerCanPinchZoom,
  playerClampVideoPan,
  playerClassifyPanIntent,
  playerComputeBrightnessStep,
  playerComputeClampedLongPressSpeedStep,
  playerComputeClampedVerticalStep,
  playerComputeLongPressVerticalArm,
  playerComputePinchZoomStep,
  playerFindNearestLongSlideSpeedIdx,
  playerFinishPinchZoom,
  playerIsInEdgeDeadzone,
  playerIsVideoZoomed,
  playerResolveLongPressEndOutcome,
  playerResolveSlideSeekSpanMs,
  playerResolveVideoScalePreset,
  playerShouldShowZoomResetPill,
  resolvePlayPauseControlsOutcome,
  SeekHapticTracker,
  SPEED_LOCK_PILL_AUTO_HIDE_MS,
  SpeedLockHintMode,
  VIDEO_ZOOM_POST_PINCH_GUARD_MS,
  VideoPanPoint,
  VideoPinchFinishResult,
  VideoPinchStepResult,
  VideoScalePresetResult
} from './PlayerGestureEngine';
import { PlayerCenterGestureHudOverlay, PlayerSpeedHudOverlay } from './PlayerGestureOverlay';
import { PlayerVolumePanelHost, PlayerVolumePanelModel } from './PlayerVolumePanelHost';
import {
  playerCanMountVolPanelNow,
  playerComputeVolumeDragSpan,
  playerShouldKeepVolPanelWarm,
  PlayerVolumeState,
  VOL_MAX_SYNC_RETRY_ATTEMPTS,
  VOL_PANEL_DRAG_LAG_NUDGE_MS,
  VOL_WARMUP_READY_MS,
  VolPanelWarmPolicyInput,
  VolumeApplyOutcome,
  VolumeStreamOutcome,
  VolumeVerifyOutcome
} from './PlayerVolumeRules';
import {
  computePlayerPanelMetrics,
  FsClockFloatingCornerInsets,
  geoActivePortraitStageHeight,
  geoBottomDualAreaHeight,
  geoBottomDualAreaTop,
  geoBottomDualLeftWidth,
  geoBottomDualRightWidth,
  geoDanmakuTopSafePad,
  geoEffectiveStageH,
  geoEffectiveStageW,
  geoEstimatedPortraitPanelHeight,
  geoFsClockFloatingCornerInsets,
  geoIsLandscapeFullscreen,
  geoIsPortraitFullscreen,
  geoIsPortraitSplitLayout,
  geoIsPortraitVideo,
  geoIsVideoCollapsedActive,
  geoIsWideSplitLayout,
  geoIsWideSplitViewportForPortrait,
  geoLandscapeFsTopBarSafePad,
  geoPlayerBottomRow2Layout,
  geoPlayerControlVerticalMetrics,
  geoPortraitStageExpandBounds,
  geoPortraitStageHeight,
  geoResolveBottomDualDragStep,
  geoResolveSplitDragStep,
  geoShouldCollapseSinglePanelDanmakuLabel,
  geoShouldUseCompactDualRightTabs,
  geoShouldUseCompactPanelTabs,
  geoShowDualRightDanmakuLabel,
  geoSpeedHudTopPad,
  geoSplitStageWidth,
  geoSplitSubReplySheetWidth,
  geoTopControlsBarPadTop,
  geoTopOverlaySafePad,
  geoZoomResetPillTopY,
  normalizeWideSplitRatio,
  PlayerBottomRow2Layout,
  PlayerControlVerticalMetrics,
  PlayerPanelMetrics,
  playerPanelMetricsEqual,
  PlayerViewport,
  SplitDragStepResult
} from './PlayerLayoutGeometry';
import {
  FS_BOTTOM_PAD_DEFAULT,
  FsStatusResolvedPlacement,
  LockButtonVisibility,
  OnlinePillResolvedPlacement,
  PlayerControlLayoutConfig,
  PlayerControlMetrics,
  ResolvedPlayerControlSlots,
  applyFsStatusQuickSide,
  resolveFsBottomPad,
  resolveFsBottomSidePad,
  resolveFsClockFloatEdgePad,
  resolveFsStatusPlacement,
  resolveFsStatusQuickSide,
  resolveFsTopSidePad,
  resolveLockButtonVisibility,
  resolveOnlinePillPlacement,
  resolvePlayerControlMetrics,
  resolvePlayerControlSlots,
  scaleControlDim
} from './PlayerControlLayout';
import { PlayerLayoutQuickOverlay } from './PlayerLayoutQuickOverlay';
import {
  PlayerFsOrientCtrlBtn,
  PlayerPortraitToLandscapeOverlay,
  playerToggleFsOrientSwitchSetting,
  playerToggleVerticalLandscapeFsSetting
} from './PlayerFsOrientPill';
import {
  playerCanShowControlBarOrientSwitch, playerCanShowPortraitToLandscapePill, playerCanSwitchFsOrientation,
  PlayerCenterFsSwipeAction, PlayerCenterFsSwipeOutcome, playerComputePortraitFsLandscapeBtnTopY,
  playerCountBottomExtraPills, PlayerFsOrientationOverride, playerResolveCenterFsSwipeIntent,
  playerResolveEffectivePortraitFs, playerShouldShowOrientBtnLabel, StoryFsReturnBridge
} from './PlayerFsOrientSwitchRules';
import { PlayerSplitResizeHandle, persistDualSplitRatioPref } from './PlayerSplitDivider';
import { PlayerPanelDataStore } from './PlayerPanelDataStore';
import {
  FsStatusItemFlags,
  fsStatusItemCount,
  fsStatusResolveFlags,
  fsStatusShouldRunTimer,
  fsStatusShowInlineInTopBar,
  PlayerFsClockFloatingBadge,
  PlayerFsClockTopBarPill,
  PlayerFsStatusModel
} from './PlayerFsStatus';
import {
  clearCommentHeaderScrollAccum,
  CommentHeaderScrollState,
  createCommentHeaderScrollState,
  PanelHeaderDualPane,
  panelHeaderSecondRow,
  PlayerDualBottomHeader,
  PlayerPanelFloatingHeader,
  PlayerPanelTopMaskSpec,
  resetCommentHeaderScrollState,
  resolvePlayerPanelContentTopPadVp,
  resolvePlayerPanelHeaderHeightVp,
  resolvePlayerPanelTopMaskSpec,
  stepCommentHeaderScroll
} from './PlayerPanelHeader';
import {
  PlayerAutoRotateModePatch,
  PlayerGravityAutoFsDecision,
  PlayerModalCloseAutoFsDecision,
  PlayerPendingManualOrient,
  PlayerWindowAutoFsDecision,
  playerCanAutoRotateFullscreen,
  playerShouldWatchGravityRotation,
  resolveAutoRotateModePatch,
  resolvePlayerAutoFullscreenAfterModalClose,
  resolvePlayerGravityAutoFullscreen,
  resolvePlayerWindowAutoFullscreen
} from './PlayerAutoRotateRules';
import {
  PlayerPipSessionSnapshot,
  PlayerPipSessionStore,
  ResolvedPipSubtitleRestore,
  resolvePipSubtitleRestore,
  shouldApplyAutoSubtitleOnMeta,
  shouldParallelizeAdoptedDetailLoad,
  shouldRefreshPipVolatileMeta
} from './PlayerPipSessionStore';
import {
  BottomFabKind,
  createPlayerCommentSubReplyTapGuard,
  PanelTabDisplayResult,
  PLAYER_SUB_SHEET_DISMISS_FALLBACK_MS,
  playerBottomFabKind,
  playerBuildPanelTabDisplay,
  PlayerCommentSubReplyTapGuard,
  playerCommentTabLabel,
  playerEffectiveDualRightTab,
  playerPanelTabDisplayChanged,
  playerShouldBlockInfoPanelHitTest,
  playerShouldDisablePanelSwipe,
  playerShouldIgnoreCommentSubReplyOpen,
  playerShouldKeepScreenOn,
  playerShouldRejectPanelSwipeGesture,
  playerShouldShowDualSplitResizeHandle,
  playerShouldShowPortraitExpandHandle,
  playerShouldShowSplitResizeHandle,
  playerTabIndexOf,
  recordPlayerCommentTouchDown,
  recordPlayerCommentTouchEnd,
  recordPlayerCommentTouchMove,
  resetPlayerCommentSubReplyTapGuard
} from './PlayerWatchRules';
import { PlayerCastSheetView } from './PlayerCastSheet';
import {
  PlayerDanmakuComposeSheetView,
  PlayerDanmakuListSheetView
} from './PlayerDanmakuSheets';
import {
  PlayerCommentComposeSheetView,
  PlayerSubReplySheetView
} from './PlayerCommentSheets';
import {
  applyFavDeltaToFolders,
  buildFavCommitToast,
  computeFavDiff,
  FavSelectionDiff,
  mergeFavFolderCovers,
  PlayerCoinSheetView,
  PlayerDownloadSheetView,
  PlayerEpisodeListSheetView,
  PlayerFavPickSheetView,
  PlayerNoteSheetView,
  PlayerQualitySheetView,
  PlayerShareSheetView,
  PlayerSpeedSheetView
} from './PlayerMediaSheets';
import { PlayerSponsorSheetView } from './PlayerSponsorSheet';
import { PlayerActionBarSheetHost } from './PlayerActionBar';
import { PlayerMoreOptionsSheetView } from './PlayerMoreOptionsSheet';
import { PlayerScreenshotCtrlBtn } from './PlayerScreenshotBtn';
import { PlayerCommentTabView } from './PlayerCommentTab';
import { PlayerIntroTabView, PlayerRelatedTabView } from './PlayerIntroTab';
import { resolvePlayerPanelUsesSurfaceBg } from './PlayerInfoBoxStylePolicy';
import { PlayerMusicSheetHost } from './PlayerMusicSheet';
import { PlayerStaffSheetHost } from './PlayerStaffStrip';
import { PlayerAiTabView } from './PlayerAiTab';
import { PlayerPortraitExpandHandle } from './PlayerPortraitExpandHandle';
import {
  canCenterVideoSwipeExpandPortraitStage,
  PanelTouchEndOutcome,
  PanelTouchMoveOutcome,
  PortraitExpandDragFinishResult,
  PortraitExpandDragTracker,
  PortraitStageExpandBounds,
  resolvePortraitExpandProgress
} from './PlayerPortraitExpandRules';
import { formatSpeedBadgeText, PlayerFsFloatingPanel } from './PlayerFsFloatingPanel';
import { PlayerPickedDanmakuOverlay } from './PlayerPickedDanmakuOverlay';
import { playerAdjustSubtitlePosFs, playerComputeSubtitleBottomPad, playerComputeSubtitleFloorPad, playerSetSubtitleBtnMode, playerSetSubtitleBtnTapMode, playerShouldShowSubtitleCtrlBtn, playerShouldShowSubtitlePillInTopBar, playerSubtitleCtrlBtnLabel, PlayerSubtitleCtrlPill, PlayerSubtitleOverlay, PlayerSubtitleSheetHost, playerToggleCenterPlayBtn } from './PlayerSubtitleSheet';
import {
  SubtitleBtnActionResult,
  SubtitleExternalSyncResult,
  SubtitleSelectionPersistenceResult,
  playerResolveSubtitleBtnAction,
  playerResolveSubtitleExternalSync,
  playerResolveSubtitleGlobalPersistence,
  playerShouldOverflowPortraitTopSubtitle
} from './PlayerSubtitleRules';
import {
  AudioHandoffQueueResult,
  PlayerQuickAudioAction,
  playerAudioHandoffOpenMusicDelayMs,
  playerBuildAudioHandoffQueue,
  playerCanHandoffToMusicPage,
  playerResolveInitialAudioOnlyMode,
  playerResolveQuickAudioAction,
  playerShouldAllowAutoFullscreenWithAudioOnly,
  playerShouldAllowAutoStoryWithAudioOnly,
  playerShouldShowQuickAudioBtn
} from './PlayerAudioModeRules';
import { makeSettingsAnchorParam } from '../settings/SettingsRegistry';
import { DynamicStatStore } from '../dynamic/DynamicStatStore';
import {
  playerClampSliderValueMs,
  resolveDeferredTimeSyncMs,
  shouldAcceptPlayerSliderCommit
} from './PlayerSliderClockRules';
import { IDLE_SHEET_OPTS, FlyerTransform, CommentTimestampJumpPlan, PlayerOwnerProfileSnapshot, playerComputeFlyerTransform, playerScalePresetLabel, playerComputeSlideSeekDeltaMs, playerResolveDefaultAspectMode, playerExportSubtitles, playerChapterIndexAtMs, playerBuildSponsorConfigSig, playerMergeDanmakuItems, playerPickAsrAudioCandidates, playerResolveCurrentUserMid, playerCloneCommentWithVote, playerCloneCommentWithReplyDelta, playerPlanCommentTimestampJump, resolvePlayerOwnerProfile } from './PlayerPureHelpers';
import {
  evaluateSwitchQualityNoOp,
  FullscreenQualitySwitchPlan,
  planFullscreenQualitySwitch,
  resolveEffectiveTrackQualityFromBundle,
  resolveSessionPreferredQuality,
  SwitchQualityNoOpDecision
} from './PlayerQualitySwitchRules';

/**
 * 旗舰原生播放页（AVPlayer DASH+MP4 / TaskPool+DisplaySync 弹幕 / 空降助手 / 画中画 / AI 总结 / 笔记）：
 * - 支持封面 geometryTransition 一镜到底、手势（双击暂停、长按 2x 倍速、横滑调进度、左滑亮度）；
 * - 面向小白设计清晰易懂的液态玻璃浮层（清晰度、倍速、发弹幕、记笔记、收藏夹）。
 */
@Component
export struct PlayerPage {
  @Consume('stack') stack: NavPathStack;
  @Prop @Watch('onParamPropChange') param: PlayerRouteParam = {
    bvid: '', aid: 0, cid: 0, title: '', cover: '',
    ownerName: '', ownerMid: 0, ownerFace: '', duration: 0
  };

  @StorageLink('topInset') @Watch('onSystemInsetsChange') topInset: number = 40;
  @StorageLink('sysStatusBarVp') sysStatusBarVp: number = 0;
  @StorageLink('bottomInset') @Watch('onSystemInsetsChange') bottomInset: number = 20;
  @StorageLink('playerWinWidthVp') winWidthVp: number = Adaptive.currentWidthVp();
  @StorageLink('playerWinHeightVp') winHeightVp: number = Adaptive.currentHeightVp();
  @StorageLink('playerWinMetricsRev') @Watch('onWindowMetricsChange') winMetricsRev: number = 0;
  @StorageLink('windowRotating') @Watch('onWindowRotatingChange') windowRotating: boolean = false;
  @StorageLink('foldChangeRev') @Watch('onFoldChange') foldChangeRev: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = PrefsStore.settings().topBarMaskStyle;
  @StorageLink('playerPanelImmersive') playerPanelImmersive: boolean = false;
  @StorageLink('playerControlsImmersive') playerControlsImmersive: boolean = PrefsStore.settings().playerControlsImmersive;
  @StorageLink('danmakuComposeImmersive') danmakuComposeImmersive: boolean = PrefsStore.settings().danmakuComposeImmersive;
  @StorageLink('playerBottomDualColumn') @Watch('onBottomDualColumnChange') playerBottomDualColumn: boolean = PrefsStore.settings().playerBottomDualColumn;
  @StorageLink('playerWideSplitRatio') @Watch('onWideSplitRatioChange') playerWideSplitRatio: number = PrefsStore.settings().playerWideSplitRatio;
  @StorageLink(StorageKeys.PLAYER_SPLIT_DRAG_RESIZE_ON) @Watch('onSplitDragResizeSettingChange') playerSplitDragResizeOn: boolean = PrefsStore.settings().playerSplitDragResizeOn;
  @StorageLink(StorageKeys.PLAYER_DUAL_SPLIT_RATIO) @Watch('onDualSplitRatioChange') playerDualSplitRatio: number = PrefsStore.settings().playerDualSplitRatio;
  @StorageLink(StorageKeys.PORTRAIT_VIDEO_PULL_EXPAND) @Watch('onPortraitPullExpandSettingChange') portraitVideoPullExpand: boolean = PrefsStore.settings().portraitVideoPullExpand;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.SHOW_VIDEO_BGM_ENTRY) @Watch('onShowVideoBgmEntryChange') showVideoBgmEntry: boolean = PrefsStore.settings().showVideoBgmEntry;
  @StorageLink('centerPlayBtn') centerPlayBtn: boolean = PrefsStore.settings().centerPlayBtn;
  @StorageLink('centerPlayBtnMinimal') centerPlayBtnMinimal: boolean = PrefsStore.settings().centerPlayBtnMinimal;
  @StorageLink('doubleTapSilentPause') doubleTapSilentPause: boolean = PrefsStore.settings().doubleTapSilentPause;
  @StorageLink('hiddenBottomProgress') hiddenBottomProgress: boolean = PrefsStore.settings().hiddenBottomProgress;
  @StorageLink('hidePlayerProgressBar') hidePlayerProgressBar: boolean = PrefsStore.settings().hidePlayerProgressBar;
  @StorageLink(StorageKeys.SPONSOR_SHOW_BAR_SEGMENTS) sponsorShowBarSegments: boolean = PrefsStore.settings().sponsorShowBarSegments;
  @StorageLink('portraitFsProgressPos') portraitFsProgressPos: string = PrefsStore.settings().portraitFsProgressPos;
  @StorageLink('screenCornerBL') screenCornerBL: number = SafeArea.getBottomCornerRadiusVp(true);
  @StorageLink('screenCornerBR') screenCornerBR: number = SafeArea.getBottomCornerRadiusVp(false);
  @StorageLink(StorageKeys.CUTOUT_BOUNDS_VP) cutoutBoundsVp: string = SafeArea.getCutoutBoundsVp();
  @StorageLink('playerControlBarStyle') playerControlBarStyle: string = PrefsStore.settings().playerControlBarStyle;
  @StorageLink('playerSubtitleBtnMode') playerSubtitleBtnMode: string = PrefsStore.settings().playerSubtitleBtnMode;
  @StorageLink(StorageKeys.PLAYER_SUBTITLE_BTN_TAP_MODE) playerSubtitleBtnTapMode: string = PrefsStore.settings().playerSubtitleBtnTapMode;
  @StorageLink(StorageKeys.PLAYER_QUICK_AUDIO_BTN) playerQuickAudioBtn: boolean = PrefsStore.settings().playerQuickAudioBtn;
  @StorageLink(StorageKeys.PLAYER_AUDIO_QUICK_TARGET) playerAudioQuickTarget: string = PrefsStore.settings().playerAudioQuickTarget;
  @StorageLink(StorageKeys.VERTICAL_LANDSCAPE_FS_BTN) verticalLandscapeFsBtn: boolean = PrefsStore.settings().verticalLandscapeFsBtn;
  @StorageLink(StorageKeys.PLAYER_FS_ORIENT_SWITCH_BTN) playerFsOrientSwitchBtn: boolean = PrefsStore.settings().playerFsOrientSwitchBtn;
  @StorageLink('fullscreenClockMode') @Watch('onFullscreenClockModeChange') fullscreenClockMode: string = PrefsStore.settings().fullscreenClockMode;
  @StorageLink('fullscreenClockShowTime') @Watch('onFullscreenClockModeChange') fullscreenClockShowTime: boolean = PrefsStore.settings().fullscreenClockShowTime;
  @StorageLink('fullscreenClockShowBattery') @Watch('onFullscreenClockModeChange') fullscreenClockShowBattery: boolean = PrefsStore.settings().fullscreenClockShowBattery;
  @StorageLink('fullscreenClockShowNetwork') @Watch('onFullscreenClockModeChange') fullscreenClockShowNetwork: boolean = PrefsStore.settings().fullscreenClockShowNetwork;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('darkCoverDim') darkCoverDim: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('itemEnterAnim') @Watch('onPlayerItemEnterAnimChange') itemEnterAnim: string = PrefsStore.settings().itemEnterAnim;
  @StorageLink('smartGripOn') @Watch('onPlayerBottomFabDepsChange') smartGripOn: boolean = false;
  @StorageLink('smartGripSide') smartGripSide: string = 'right';
  @StorageLink('playbackRev') @Watch('onPlaybackSettingsRev') playbackRev: number = 0;
  @StorageLink('danmakuRev') @Watch('onDanmakuSettingsRev') danmakuRev: number = 0;
  @StorageLink('filterRev') @Watch('onFilterSettingsRev') filterRev: number = 0;
  @StorageLink('dislikedVideosTick') dislikedVideosTick: number = 0;
  @StorageLink('appForegroundResumeTick') @Watch('onAppForegroundResume') appForegroundResumeTick: number = 0;
  @StorageLink('aiCommentFilterMode') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('aiCommentThreshold') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink('aiCommentAvatarScan') aiCommentAvatarScan: boolean = PrefsStore.settings().aiCommentAvatarScan;
  @StorageLink('dafeiyuStatsTick') dafeiyuStatsTick: number = 0;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;
  @StorageLink('authRefreshTick') @Watch('onAuthRefresh') authRefreshTick: number = 0;
  @StorageLink('seasonFavTick') @Watch('onSeasonFavTick') seasonFavTick: number = 0;
  @StorageLink(StorageKeys.WATCH_LATER_REV) @Watch('onWatchLaterRevChange') watchLaterRev: number = 0;
  @StorageLink(StorageKeys.FOLLOW_UP_REV) @Watch('onGlobalFollowRevChange') followUpRev: number = 0;
  @StorageLink('bigImg') bigImg: string = '';
  @StorageLink(StorageKeys.AUDIO_PLAYER_SHEET_OPEN) audioPlayerSheetOpen: boolean = false;
  @StorageLink('kbdTextInputFocused') kbdTextInputFocused: boolean = false;

  // 播放状态
  @State private currentBvid: string = '';
  @State @Watch('syncCommentTabLabel') private currentAid: number = 0;
  @State private currentCid: number = 0;
  @State @Watch('syncCommentTabLabel') private detail: VideoDetailModel | null = null;
  @State private related: VideoCardItem[] = [];
  @State private streamBundle: PlayStreamBundle | null = null;
  @State private currentQuality: number = 80;
  @State private isHdrActive: boolean = false;
  @State @Watch('onKeepScreenOnDepChange') private isPlaying: boolean = false;
  @State @Watch('onKeepScreenOnDepChange') private isBuffering: boolean = true;
  @State private firstFrameReady: boolean = false;
  @State private playStartPending: boolean = false;
  @State @Watch('onKeepScreenOnDepChange') private playError: string = '';
  @State private currentMs: number = 0;
  @State private durationMs: number = 0;
  @State private isDraggingSlider: boolean = false;
  @State private dragPreviewMs: number = 0;
  @State private playbackSpeed: number = 1.0;
  @State private longPressBoosting: boolean = false;
  @State @Watch('onFullscreenStateChange') private isFullscreen: boolean = false;
  @State private infoPanelMounted: boolean = true;
  @State private panelMetrics: PlayerPanelMetrics = computePlayerPanelMetrics({
    winW: Adaptive.currentWidthVp(),
    winH: Adaptive.currentHeightVp(),
    topInset: 40,
    bottomInset: 20,
    isLive: false,
    videoW: 16,
    videoH: 9,
    largeScreen: SafeArea.isLargeScreenFormFactor(),
    dualSettingOn: PrefsStore.settings().playerBottomDualColumn,
    hasCommentsTab: true,
    wideSplitRatio: PrefsStore.settings().playerWideSplitRatio
  });
  @State @Watch('onControlsVisibleChange') private controlsVisible: boolean = true;
  @State private silentPausedByDoubleTap: boolean = false;
  @State private aspectMode: string = 'fit'; // 'fit' | 'fill' | 'stretch' | '16:9' | '4:3' | '1:1'
  @State private stageW: number = 390;
  @State private stageH: number = 220;
  @State private splitDragStageW: number = -1;
  @State private dualDragLeftW: number = -1;
  @State private portraitSplitRatio: number = 0;
  @State private videoW: number = 16;
  @State private videoH: number = 9;
  @State private videoMirrored: boolean = false;
  // 一镜到底纯 GPU 共享封面转场态（严禁动画期间改动宽高引发布局重测，仅驱动 scale/translate/opacity）
  @State private heroActive: boolean = false;
  @State private heroScrimAlpha: number = 0;
  @State private heroPageScale: number = 1;
  @State private heroPageTy: number = 0;
  @State private heroPageOpacity: number = 1;
  @State private heroFlyActive: boolean = false;
  @State private heroFlyCover: string = '';
  @State private heroFlyW: number = 390;
  @State private heroFlyH: number = 220;
  @State private heroFlyScaleX: number = 1;
  @State private heroFlyScaleY: number = 1;
  @State private heroFlyTx: number = 0;
  @State private heroFlyTy: number = 0;
  @State private heroFlyRadius: number = 0;
  @State private heroFlyOpacity: number = 1;
  @State private heroFlyFit: ImageFit = ImageFit.Cover;
  @State private heroOverlayOpacity: number = 1;
  @State private heroPushSurfaceDeferred: boolean = false;
  @State private heroDanmakuMounted: boolean = true;
  @State private heroPanelPreloadReady: boolean = true;
  @State private heroPopFrozen: boolean = false;
  @State private heroPopSnap: image.PixelMap | null = null;
  @State private heroPopSnapOpacity: number = 1;
  // 播放页内切换推荐视频与返回上一视频的纯 GPU 过渡动画态
  @State private switchFlyActive: boolean = false;
  @State private switchFlyCover: string = '';
  @State private switchFlyW: number = 390;
  @State private switchFlyH: number = 220;
  @State private switchFlyScaleX: number = 1;
  @State private switchFlyScaleY: number = 1;
  @State private switchFlyTx: number = 0;
  @State private switchFlyTy: number = 0;
  @State private switchFlyRadius: number = 0;
  @State private switchFlyOpacity: number = 1;
  @State private switchFlyFit: ImageFit = ImageFit.Cover;
  @State private switchOutCover: string = '';
  @State private switchOutFit: ImageFit = ImageFit.Cover;
  @State private switchOutTx: number = 0;
  @State private switchOutScale: number = 1;
  @State private switchOutOpacity: number = 0;
  @State private switchInStageScale: number = 1;
  @State private switchInStageTx: number = 0;
  @State private switchPanelTx: number = 0;
  @State private switchPanelTy: number = 0;
  @State private switchPanelOpacity: number = 1;
  @State private panelFsOpacity: number = 1;
  @State private mountedSheetsMask: number = 0;
  @State private isOrientationTransitioning: boolean = false;

  private navDestId: string = '';
  private navDestCtx: NavDestinationContext | null = null;
  private boundRouteSig: string = '';
  private boundRouteToken: number = 0;
  private heroSource: HeroSourceSnapshot | null = null;
  private heroHandlerObj: HeroPlayerHandler | null = null;
  private heroPushDoneFn: (() => void) | null = null;
  private heroPopDoneFn: (() => void) | null = null;
  private heroPushStarted: boolean = false;
  private heroPushRunning: boolean = false;
  private heroPopDeferTeardown: boolean = false;
  private initialOnShownCompleted: boolean = false;
  private deferredPostPushShownSync: boolean = false;
  private readonly sessionScope: PlayerSessionScope = new PlayerSessionScope();
  private readonly panelHeaderBarModifier: CommonModifier = new CommonModifier().clip(false);
  private inPlaceSwitchRunning: boolean = false;
  private inPlaceSwitchSeq: number = 0;
  private heroPopSnapSeq: number = 0;
  private secondaryDeferredForHero: boolean = false;
  private pendingDetailAfterHero: VideoDetailModel | null = null;
  private pendingDetailCidAfterHero: number = 0;
  private pendingDetailSeqAfterHero: number = 0;
  private pendingWideGamutAfterHero: boolean = false;
  private deferredPipSyncAfterTransition: boolean = false;
  private pendingRelatedAfterTransition: VideoCardItem[] | null = null;
  private pendingRelatedBvidAfterTransition: string = '';
  private pendingRelatedSeqAfterTransition: number = 0;
  private pendingRelatedSkipEnterAnim: boolean = false;
  private pendingDanmakuSegAfterTransition: DanmakuItem[] | null = null;
  private pendingDanmakuCidAfterTransition: number = 0;
  private latestTimeUpdateMs: number = 0;
  private latestTimeUpdateSessionSeq: number = 0;
  private lastContinueSyncTs: number = 0;
  private progressPersistedOnExit: boolean = false;
  private readonly panelData: PlayerPanelDataStore = new PlayerPanelDataStore();
  private exitingToMiniWindow: boolean = false;
  private heroPopTargetPip: boolean = false;
  private popCommitted: boolean = false;
  private switchedInPlace: boolean = false;
  private suppressStoryAutoRedirect: boolean = false;
  private switchingVideoSession: boolean = false;
  private userOverrodeAspectInVideo: boolean = false;
  private restoredRelatedBvid: string = '';
  private videoHistoryStack: PlayerHistoryEntry[] = [];
  @State private videoHistoryDepth: number = 0;
  @State private navStackDepth: number = 1;
  private sessionAppliedResumeMs: number = 0;
  private rootBoxW: number = 0;
  private rootBoxH: number = 0;
  private lastWinLandscape: boolean = false;
  private autoRotateSuppressUntil: number = 0;
  private pendingManualOrient: PlayerPendingManualOrient = '';
  private modalBlockedOrientFlip: boolean = false;
  private pendingEnterFsToLandscape: boolean = false;
  private gravitySuppressedTarget: PlayerPendingManualOrient = '';
  private pendingExitFsToPortrait: boolean = false;
  private suppressCloudResume: boolean = false;
  private lastLargeScreen: boolean = false;
  private lastFoldDisplayMode: number = 0;
  private lastFoldState: string = 'folded';
  private pendingFoldModeReconcile: boolean = false;
  private foldTransitionSuppressUntil: number = 0;
  @State @Watch('onScreenLockedChange') private screenLocked: boolean = false;
  @State private fsStatus: PlayerFsStatusModel = new PlayerFsStatusModel();
  @State private layoutAdjustOpen: boolean = false;
  @State @Watch('onKeepScreenOnDepChange') private audioOnlyMode: boolean = false;
  @State private playLoopMode: string = 'list'; // 'pause' | 'single' | 'list' | 'reverse'
  @State private autoRotateMode: string = 'system'; // 'off' | 'system' | 'gravity'
  @State private autoRotateLargeScreenFs: boolean = false;
  @State private autoRotateReturnComments: boolean = false;
  @State private autoSystemPipEnabled: boolean = false;
  @State private sleepModeMin: number = 0; // 0 关闭 | -1 播完当前集 | 15/30/60/120 或自定义分钟
  @State private sleepRemainSec: number = 0;
  @State private sleepCustomEditorOpen: boolean = false;
  @State private sleepCustomInput: string = '';
  @State private videoScale: number = 1.0;
  @State private videoPanX: number = 0;
  @State private videoPanY: number = 0;
  @State private isZoomInteracting: boolean = false;
  @State private gestureHud: PlayerGestureHudModel = new PlayerGestureHudModel();
  @State private volPanel: PlayerVolumePanelModel = new PlayerVolumePanelModel();
  @State private dataSaverHold: boolean = false;
  @State private cellularConfirmHold: boolean = false;
  @State private videoCollapsed: boolean = false;
  @State private portraitStageExpanded: boolean = false;
  @State private portraitExpandDragH: number = -1;
  @State private portraitExpandDragging: boolean = false;
  @State private commentPanelHeaderHidden: boolean = false;
  private videoCollapsedKeepWhilePlaying: boolean = false;
  @State @Watch('syncCommentTabLabel') private panelTabs: SegmentOption[] = [
    { id: 'intro', label: '简介' },
    { id: 'comments', label: '评论' },
    { id: 'ai', label: 'AI 总结' }
  ];
  @State private panelTabDisplay: SegmentOption[] = [
    { id: 'intro', label: '简介' },
    { id: 'comments', label: '评论' },
    { id: 'ai', label: 'AI 总结' }
  ];
  @State private dualRightTabDisplay: SegmentOption[] = [
    { id: 'comments', label: '评论' },
    { id: 'ai', label: 'AI 总结' }
  ];
  @State @Watch('onPlayerBottomFabDepsChange') private dualRightTab: string = 'comments';
  @State private tripleCharging: boolean = false;
  @State private coinCharging: boolean = false;
  @State private cachingOffline: boolean = false;
  @StorageLink('offlineCacheBusy') private offlineCacheBusy: boolean = false;
  @State private activeLocalFilePath: string = '';
  @State private activeOfflineQualityLabel: string = '';
  private sessionPreferOffline: boolean = false;
  private sessionExplicitLocalPath: string = '';
  private activeOfflineSubtitleCues: SubtitleCue[] = [];

  // 弹幕、字幕、空降、高能曲线与分段章节（全面对齐 PiliPlus；30 个弹幕样式/屏蔽/合并配置已收口为 DanmakuPrefsSnapshot）
  @State private danmakus: DanmakuItem[] = [];
  @State private danmakuOn: boolean = true;
  @State private danmakuSeekRev: number = 0;
  @State private dmPrefs: DanmakuPrefsSnapshot = danmakuPrefsFromSettings(PrefsStore.settings());
  @State private dmSendColorDec: number = 16777215;
  @State private dmSendMode: number = 1;
  @State private dmSendFontSize: number = 25;
  @State private pickedDanmaku: DanmakuItem | null = null;
  @State private pickedDanmakuAnchor: PickedDanmakuAnchor | null = null;
  @State private sponsorSegments: SponsorSegment[] = [];
  @State private activeSponsorSeg: SponsorSegment | null = null;
  private sponsorLoadedKey: string = '';
  private sponsorFetchSeq: number = 0;
  @State private subtitleTracks: SubtitleTrackMeta[] = [];
  @State private activeSubIdx: number = -1;
  @State private secondarySubIdx: number = -1;
  @State private subtitleCues: SubtitleCue[] = [];
  @State private secondarySubtitleCues: SubtitleCue[] = [];
  @State private subtitleOn: boolean = true;
  @State private activeSubtitleText: string = '';
  @State private activeSecondarySubText: string = '';
  private lastGlobalSubtitleOn: boolean = PrefsStore.settings().subtitleOn;
  @State private aiSubMode: string = 'summary'; // 'summary' | 'chat'
  @State private aiContextCues: SubtitleCue[] = [];
  @State private aiContextSource: string = ''; // '' | 'official' | 'asr'
  @State private aiAsrLoading: boolean = false;
  @State private aiAsrHint: string = '';
  @State private aiAsrError: string = '';
  private aiTranscriptTaskKey: string = '';
  private aiTranscriptInFlight: Promise<SubtitleCue[]> | null = null;
  private asrSubtitleCues: SubtitleCue[] = [];
  private asrSubtitleTruncated: boolean = false;
  private asrSubtitleEstimatedTs: boolean = false;
  private asrManualTaskKey: string = '';
  private asrManualInFlight: Promise<SubtitleCue[]> | null = null;
  private userPickedSubtitleManually: boolean = false;
  private lastManualSubIdx: number = -1;
  private lastSubtitlePref: string = PrefsStore.settings().subtitlePref;
  @State private ownerCollections: UpCollectionItem[] = [];
  @State private ownerHasLiveReplay: boolean = false;
  @State private matchedSeriesTitle: string = '';
  @State private matchedSeriesEpisodes: VideoSeasonEpisode[] = [];
  private matchedSeriesCollection: UpCollectionItem | null = null;
  private ownerCollectionsMid: number = 0;
  private ownerCollectionsSeq: number = 0;
  @State private commentEmoteOpen: boolean = false;
  @State private subEmoteOpen: boolean = false;
  @State private subComposerOpen: boolean = false;
  @State private viewPoints: VideoViewPoint[] = [];
  @State private chapterRatios: number[] = [];
  @State private activeChapterIdx: number = -1;
  private hasOfficialViewPoints: boolean = false;
  @State private highEnergy: VideoHighEnergy | null = null;
  @State private highEnergyBars: number[] = [];
  @State private videoShot: VideoShotInfo | null = null;
  @State private dragPreviewSheetUrl: string = '';
  @State private dragPreviewCol: number = 0;
  @State private dragPreviewRow: number = 0;
  @State private dragPreviewRev: number = 0;
  private videoShotCache: VideoShotCache = new VideoShotCache();
  private videoShotRequestedKey: string = '';
  private lastPreviewFrameKey: string = '';
  @State private onlineTotal: string = '';
  @State private videoTags: string[] = [];
  @State private videoBgmTracks: VideoBgmTrack[] = [];
  @State private ownerFollowed: boolean = false;
  @State private ownerFans: number = -1;
  @State private ownerVideos: number = -1;
  @State private ownerOfficialVerify: number = -1;
  private ownerStatsMid: number = 0;
  private ownerStatsLoadingMid: number = 0;
  private ownerStatsSeq: number = 0;
  private ownerFollowTouched: boolean = false;
  @State private bangumiFollowed: boolean = false;
  private bangumiFollowedSeasonId: number = 0;
  private bangumiFollowTouched: boolean = false;
  private bangumiFollowPending: boolean = false;
  private bangumiFollowSyncSeq: number = 0;
  private bangumiFollowServerSyncedSid: number = 0;
  @State private seasonSubscribed: boolean = false;
  @State private seasonSubPending: boolean = false;
  private seasonSubSeasonId: number = 0;
  private seasonSubCountDelta: number = 0;
  private seasonRelationSyncedBvid: string = '';
  private seasonRelationSyncedFav: boolean = false;
  @State private currentEpId: number = 0;
  @State private playlistItems: VideoCardItem[] = [];
  @State private playlistIdx: number = -1;
  private playedVideoHistory: VideoCardItem[] = [];
  private currentTrackId: string = '';

  // 互动、评论、AI 总结与面板状态
  @State @Watch('onPlayerBottomFabDepsChange') private activeTab: string = 'intro';
  @State private fabHostMounted: boolean = false;
  @State private fabVisualVisible: boolean = false;
  @State private fabOrbKind: string = 'compose'; // 'compose' | 'quick'
  @State private descExpanded: boolean = false;
  @State private liked: boolean = false;
  @State private coined: boolean = false;
  @State private coinedCount: number = 0;
  @State private coinCountDelta: number = 0;
  @State private faved: boolean = false;
  @State private watchLater: boolean = false;
  private likePending: boolean = false;
  private likeReqSeq: number = 0;
  private coinPending: boolean = false;
  private coinReqSeq: number = 0;
  private triplePending: boolean = false;
  private tripleReqSeq: number = 0;
  private watchLaterPending: boolean = false;
  private watchLaterReqSeq: number = 0;
  private relationSyncSeq: number = 0;
  @State private likeCount: number = 0;
  @State private shareCount: number = 0;
  @State private shareSheetOpen: boolean = false;
  @State private shareDraft: string = '';
  @State private shareBusy: boolean = false;
  @State private shareErrorMsg: string = '';
  @State private shareContactsLoading: boolean = false;
  @State private shareWhisperContacts: WhisperSessionItem[] = [];
  @State private shareSelectedContactMid: number = 0;
  private shareContactsReqSeq: number = 0;
  private shareContactsAuthTag: string = '';
  private shareSubmitSeq: number = 0;
  @State @Watch('syncCommentTabLabel') private comments: CommentItem[] = [];
  @State @Watch('syncCommentTabLabel') private commentServerTotal: number = 0;
  @State private commentSortMode: number = 3; // 3 按热度 | 2 按时间
  @State @Watch('syncCommentTabLabel') private commentsLoading: boolean = false;
  @State private commentLoadingMore: boolean = false;
  @State private commentHasMore: boolean = true;
  @State private commentLoadError: string = '';
  @State @Watch('syncCommentTabLabel') private commentClosed: boolean = false;
  @State private commentFilteredOutCount: number = 0;
  @State private expandedCommentIds: string[] = [];
  @State private unfoldedAiCommentIds: string[] = [];
  private readonly commentCtrl: CommentThreadController = new CommentThreadController('player');
  @State private commentDraft: string = '';
  @State private commentPics: UploadedDynPic[] = [];
  @State private commentUploading: boolean = false;
  @State private commentComposeOpen: boolean = false;
  @State private subSheetOpen: boolean = false;
  @State private subRoot: CommentItem | null = null;
  @State private subReplyTarget: CommentItem | null = null;
  @State private subReplies: CommentItem[] = [];
  @State private subLoading: boolean = false;
  @State private subLoadingMore: boolean = false;
  @State private subHasMore: boolean = true;
  @State private subHasPrev: boolean = false;
  @State private subLoadingPrev: boolean = false;
  @State private subSortMode: number = SUB_REPLY_SORT_DEFAULT;
  @State private subReplyDraft: string = '';
  @State private subReplyPics: UploadedDynPic[] = [];
  @State private subReplyUploading: boolean = false;
  @State private subForceShowRoot: boolean = false;
  @State private subDialogOpen: boolean = false;
  @State private subDialogId: string = '';
  @State private subDialogAnchorRpid: string = '';
  @State private subDialogReplies: CommentItem[] = [];
  @State private subDialogLoading: boolean = false;
  @State private subDialogLoadingMore: boolean = false;
  @State private subDialogHasMore: boolean = false;
  private subDialogNextMinFloor: number = 0;
  private subDialogNextOffset: string = '';
  private subDialogReqSeq: number = 0;
  private subDialogScroller: Scroller = new Scroller();
  @State private highlightMainRpid: string = '';
  @State private highlightSubRpid: string = '';
  private pendingCommentJump: CommentJumpTarget | null = null;
  private subListScroller: Scroller = new Scroller();
  @State private episodeSheetOpen: boolean = false;
  @State private episodeSheetKind: string = 'auto'; // 'auto' | 'parts' | 'season' | 'chapters'
  @State private episodeSortDesc: boolean = false;
  @State private episodeLocateNonce: number = 0;
  @State private chapterLocateNonce: number = 0;
  private commentPage: number = 1;

  @State private aiSummary: AiSummaryItem | null = null;
  @State private aiLoading: boolean = false;
  @State private aiLoadingHint: string = '';
  @State private aiError: string = '';
  private aiSummaryReqSeq: number = 0;
  private sessionForceShowAiTab: boolean = false;

  @State private qualitySheetOpen: boolean = false;
  @State private speedSheetOpen: boolean = false;
  @State private coinSheetOpen: boolean = false;
  @State private actionBarSheetOpen: boolean = false;
  @State private subtitleSheetOpen: boolean = false;
  private subtitleSheetInitialTab: string = 'tracks';
  @State private bgmSheetOpen: boolean = false;
  private bgmSheetInitialId: string = '';
  private bgmLoadedCid: number = 0;
  @State private staffSheetOpen: boolean = false;
  @State private staffFollowPendingRev: number = 0;
  private staffFollowPendingMids: Set<number> = new Set<number>();
  @State private fsFloatingPanel: string = ''; // '' | 'speed' | 'quality' | 'subtitle'
  @State private dmSheetOpen: boolean = false;
  @State private dmSettingsSheetOpen: boolean = false;
  @State private dmListSheetOpen: boolean = false;
  @State private dmListFilter: string = 'near'; // 'near' | 'all'
  @State private dmListQuery: string = '';
  @State private dmListLoading: boolean = false;
  @State private dmListAnchorMs: number = 0;
  @State private dmLikeRev: number = 0;
  private dmLikeStats: Map<string, DanmakuLikeStat> = new Map<string, DanmakuLikeStat>();
  private dmLikePending: Set<string> = new Set<string>();
  private dmStatsFetched: Set<string> = new Set<string>();
  @State private moreSheetOpen: boolean = false;
  @State private dafeiyuToolboxToggleTick: number = 0;
  @State private relatedEntered: boolean = true;
  @State private castSheetOpen: boolean = false;
  @State private castSessionReady: boolean = false;
  @State private castState: CastStateSnapshot = CastManager.shared().snapshot();
  @State private castManualIp: string = '';
  @State private dmDraft: string = '';
  @State private noteSheetOpen: boolean = false;
  @State private noteDraft: string = '';
  @State private favSheetOpen: boolean = false;
  @State private favFolders: FavFolderItem[] = [];
  @State private favSelectedIds: number[] = [];
  @State private favInitialIds: number[] = [];
  @State private favLoading: boolean = false;
  @State private favSubmitting: boolean = false;
  @State private favLoadError: boolean = false;
  @State private favLoadErrorMsg: string = '';
  private favTargetAid: number = 0;
  private favTargetMid: number = 0;
  private favSessionToken: number = 0;
  private favPendingCommitted: boolean = false;
  private favInFlightCommit: Promise<void> | null = null;
  @State private downloadSheetOpen: boolean = false;
  @State private downloadQn: number = 80;
  @State private downloadFolderId: string = '';
  @State private sponsorSheetOpen: boolean = false;
  @State private sponsorDraftStartSec: number = -1;
  @State private sponsorDraftEndSec: number = -1;
  @State private sponsorDraftCategory: string = 'sponsor';
  @State private sponsorDraftActionType: string = 'skip';
  @State private sponsorSubmitting: boolean = false;
  @State private sponsorVotingUuid: string = '';
  @State private cacheFolders: OfflineCacheFolder[] = [];
  @State private newCacheFolderDraft: string = '';
  @State @Watch('onPlayerBottomFabDepsChange') private introScrolled: boolean = false;
  @State private isVrVideo: boolean = false;
  @State private vrModeActive: boolean = false;
  @State private vrProjectionMode: number = VR_PROJ_SPHERE;
  @State private vrGyroOn: boolean = true;
  @State private vrFovDeg: number = VR_FOV_DEFAULT;
  @State private colorPlan: EffectiveColorPlan = createDefaultColorPlan();

  private readonly darkBarToken: string = SafeArea.newDarkToken('player');
  private readonly wideGamutToken: string = SafeArea.newDarkToken('player_hdr');
  private readonly playerOrientToken: string = SafeArea.newDarkToken('player_orient');
  private readonly keepScreenOnToken: string = SafeArea.newDarkToken('player_kso');
  private readonly sheetOptsCache: Map<string, SheetOptions> = new Map<string, SheetOptions>();

  private introScroller: Scroller = new Scroller();
  private relatedTabScroller: Scroller = new Scroller();
  private aiTabScroller: Scroller = new Scroller();
  private readonly portraitExpandTracker: PortraitExpandDragTracker = new PortraitExpandDragTracker();
  private introScrollOffsetY: number = 0;
  private relatedTabScrollOffsetY: number = 0;
  private xController: XComponentController = new XComponentController();
  private vrCtrl: VrController = new VrController();
  private vrVideoSurfaceId: string = '';
  private vrDisplaySurfaceId: string = '';
  private readonly colorHost: VideoColorStageHost = new VideoColorStageHost(PrefsStore.settings().sdrFullColorMode);
  private vrUserDisabledBvid: string = '';
  private vrAutoToastBvid: string = '';
  private vrPanLastX: number = 0;
  private vrPanLastY: number = 0;
  private avCtrl: AvPlayerController | null = null;
  private surfaceId: string = '';
  private capturingVideoFrame: boolean = false;
  private prefetchedBvid: string = '';
  private prefetchedCid: number = 0;
  private prefetchedDetailTask: Promise<VideoDetailModel | null> | null = null;
  private prefetchedStreamTask: Promise<PlayStreamBundle | null> | null = null;
  private prefetchedMp4Task: Promise<string> | null = null;
  private prefetchedBangumiTask: Promise<VideoDetailModel | null> | null = null;
  private prefetchedBangumiEntry: WarmBangumiEntry | null = null;
  private lastHeartbeatSec: number = 0;
  private completedProgressKey: string = '';
  private lastLiveProgressSyncTs: number = 0;
  private lastCommentLinkTapAt: number = 0;
  private lastCommentLongPressAt: number = 0;
  private commentTextSelecting: boolean = false;
  private readonly shortcutId: string = KeyboardShortcuts.allocId('player');
  private readonly keyAnchorId: string = KeyboardShortcuts.allocId('player_key_anchor');
  private readonly keyDedupState: KeyDedupState = createKeyDedupState();
  private readonly kbdRightCtrl: KeyboardRightHoldController = new KeyboardRightHoldController();
  private commentListScroller: Scroller = new Scroller();
  private videoCollapseChangedAt: number = 0;
  private commentCollapseDragAccum: number = 0;
  private commentExpandPullAccum: number = 0;
  private commentHeaderScroll: CommentHeaderScrollState = createCommentHeaderScrollState();
  private commentScrolledDownAfterCollapse: boolean = false;
  private commentTouchStartX: number = 0;
  private commentTouchStartY: number = 0;
  private commentTouchStartFromTop: number = 0;
  private commentTouchActioned: boolean = false;
  private commentSubTapGuard: PlayerCommentSubReplyTapGuard = createPlayerCommentSubReplyTapGuard();
  private preMuteVolRatio: number = 0.6;
  private isKeyboardMuted: boolean = false;
  private loadedDmSegments: Set<number> = new Set<number>();
  private loadingDmSegments: Set<number> = new Set<number>();
  private dmSegFailAt: Map<number, number> = new Map<number, number>();
  private speedBeforeBoost: number = 1.0;
  private gestureStartMs: number = 0;
  private seekPanStartOffsetX: number = 0;
  private brightnessVal: number = 0.5;
  private hasCustomBrightness: boolean = false;
  private gestureStartBright: number = 0.5;
  private brightPanStartOffsetY: number = 0;
  private readonly brightHaptics: BrightnessHapticTracker = new BrightnessHapticTracker();
  private readonly seekHaptics: SeekHapticTracker = new SeekHapticTracker();
  private readonly volState: PlayerVolumeState = new PlayerVolumeState();
  private volManager: audio.AudioVolumeManager | null = null;
  private sysVolCb: ((ev: audio.StreamVolumeEvent) => void) | null = null;
  private dragMode: string = ''; // 'seek' | 'brightness' | 'volume' | 'pan'
  private pinchBaseScale: number = 1.0;
  private pinchBasePanX: number = 0;
  private pinchBasePanY: number = 0;
  private isPinching: boolean = false;
  private pinchHitEdge: boolean = false;
  private pinchLastSide: number = 0;
  private lastPinchEndMs: number = 0;
  private panBaseX: number = 0;
  private panBaseY: number = 0;
  private panStartOffsetX: number = 0;
  private panStartOffsetY: number = 0;
  private bypassNetworkHold: boolean = false;
  private dmHitBridge: DanmakuHitBridge = new DanmakuHitBridge();
  private lastTouchX: number = 0;
  private lastTouchY: number = 0;
  private panDownX: number = 0;
  private panDownY: number = 0;
  private panDownValid: boolean = false;
  private panPendingStartX: number = 0;
  private panPendingStartY: number = 0;
  private sliderBarTouchActive: boolean = false;
  private sliderBarTouchTs: number = 0;
  private sliderClickCommitted: boolean = false;
  private lastSliderSeekTs: number = 0;
  private lastSliderSeekMs: number = -1;
  private longPressStartX: number = 0;
  private longPressStartY: number = 0;
  private longPressBaseSpeedIdx: number = 4;
  private longPressCurrentSpeedIdx: number = 4;
  private fsQualityAnchorX: number = 0;
  private fsSpeedAnchorX: number = 0;
  private fsSubtitleAnchorX: number = 0;
  private lastUiTimeSyncTs: number = 0;
  private fsSwipeAlreadyTriggered: boolean = false;
  private fsSwipePendingAction: PlayerCenterFsSwipeAction = 'none';
  private sessionFsOrientOverride: PlayerFsOrientationOverride = 'none';
  private fromStoryLandscapeFs: boolean = false;
  private pendingPopToStoryOnPortrait: boolean = false;
  private portraitQualityBeforeFs: number = 0;
  private qualitySwitchSeq: number = 0;
  private pageActive: boolean = true;
  private appBackgrounded: boolean = false;
  private willHideNavPending: boolean = false;
  private willDisappearPending: boolean = false;
  private resumeOnNavReturn: boolean = false;
  private reopenSubSheetOnReturn: boolean = false;
  private subSheetDismissing: boolean = false;
  private subSheetSessionGen: number = 0;
  private ownStackIndex: number = -1;
  private pageDisposed: boolean = false;
  private enteringPip: boolean = false;
  private openingInAppPip: boolean = false;
  private adoptedFromInAppPip: boolean = false;
  private restoredPipSnapshot: PlayerPipSessionSnapshot | null = null;
  private playerV2MetaLoadedCid: number = 0;

  private isStillTopDestination(): boolean {
    if (this.ownStackIndex < 0) {
      return false;
    }
    const names: string[] = this.stack.getAllPathName();
    return names.length === this.ownStackIndex + 1 && names[this.ownStackIndex] === 'player';
  }

  private isCoveredByChildDestination(): boolean {
    if (this.ownStackIndex < 0) {
      return false;
    }
    const names: string[] = this.stack.getAllPathName();
    return names.length > this.ownStackIndex + 1 && names[this.ownStackIndex] === 'player';
  }

  private clearReopenSubSheetTimer(): void {
    this.sessionScope.cancelPage('subSheet.reopen');
  }

  private clearSubSheetDismissFallbackTimer(): void {
    this.sessionScope.cancelPage('subSheet.dismissFallback');
  }

  private beginSubSheetDismiss(): void {
    this.subSheetDismissing = true;
    const expectedGen: number = this.subSheetSessionGen;
    this.sessionScope.schedulePage('subSheet.dismissFallback', PLAYER_SUB_SHEET_DISMISS_FALLBACK_MS, () => {
      if (this.pageDisposed || expectedGen !== this.subSheetSessionGen) {
        return;
      }
      if (this.subSheetDismissing) {
        this.subSheetDismissing = false;
      }
    });
  }

  private closeSubReplySheet(clearDialog: boolean = true): void {
    this.sessionScope.cancelSession('subSheet.scrollToTarget');
    const wasOpen: boolean = this.subSheetOpen;
    if (this.subSheetOpen) {
      this.beginSubSheetDismiss();
      this.subSheetOpen = false;
    }
    this.subHasPrev = false;
    this.subLoadingPrev = false;
    this.subEmoteOpen = false;
    this.subComposerOpen = false;
    if (clearDialog) {
      this.resetSubDialogState();
    }
    if (wasOpen && !this.reopenSubSheetOnReturn && !this.hasAnySheetOpen()) {
      this.ensurePlayerKeyFocus(120);
    }
  }

  private canBackgroundPlay(): boolean {
    const pipAllowed: boolean = this.avCtrl !== null && (this.avCtrl.isPipActive() || this.avCtrl.isAutoPiPArmed());
    return this.audioOnlyMode || this.enteringPip || pipAllowed || PrefsStore.settings().bgPlay;
  }

  private isPlaybackPermitted(): boolean {
    return !this.pageDisposed && this.pageActive && (!this.appBackgrounded || this.canBackgroundPlay());
  }
  private castUnsub: (() => void) | null = null;
  private panelSwiperCtrl: SwiperController = new SwiperController();
  private panelSwiperInitIdx: number = 0;
  private dualRightSwiperCtrl: SwiperController = new SwiperController();
  private dualRightSwiperInitIdx: number = 0;
  private initialSessionBooted: boolean = false;
  private pendingSecondaryLoad: (() => void) | null = null;
  private hasPlayerDuration: boolean = false;
  private videoSessionSeq: number = 0;
  private secondaryDispatchedSessionSeq: number = 0;
  private commentReqSeq: number = 0;
  private lastCommentLoadMoreErrAt: number = 0;
  private loadedCommentOid: string = '';
  private loadingCommentOid: string = '';

  private clearPendingSecondaryLoads(clearDeferredDetail: boolean = true): void {
    this.pendingSecondaryLoad = null;
    this.secondaryDeferredForHero = false;
    if (clearDeferredDetail) {
      this.pendingDetailAfterHero = null;
      this.pendingDetailCidAfterHero = 0;
      this.pendingDetailSeqAfterHero = 0;
      this.deferredPipSyncAfterTransition = false;
      this.sessionScope.cancelPage('vol.deferredInit');
    }
    if (!shouldPreservePendingRelatedOnSecondaryClear(
      clearDeferredDetail,
      this.pendingRelatedAfterTransition,
      this.pendingRelatedBvidAfterTransition,
      this.pendingRelatedSeqAfterTransition,
      this.currentBvid,
      this.videoSessionSeq
    )) {
      this.pendingRelatedAfterTransition = null;
      this.pendingRelatedBvidAfterTransition = '';
      this.pendingRelatedSeqAfterTransition = 0;
      this.pendingRelatedSkipEnterAnim = false;
    }
    this.pendingDanmakuSegAfterTransition = null;
    this.pendingDanmakuCidAfterTransition = 0;
    this.sessionScope.cancelSession('session.secondaryFallback');
    this.sessionScope.cancelSession('session.nextPrewarm');
  }

  private scheduleNextItemPrewarm(bvid: string, activeCid: number): void {
    this.sessionScope.cancelSession('session.nextPrewarm');
    if (NetUtil.isCellular() || !this.pageActive || this.appBackgrounded || this.param.isLive === true) {
      return;
    }
    this.sessionScope.scheduleSession('session.nextPrewarm', 10000, () => {
      if (!this.pageActive || this.appBackgrounded || this.currentBvid !== bvid || NetUtil.isCellular() || this.activeLocalFilePath !== '') {
        return;
      }
      // 1. 多分 P 视频：静默预缓存下一 P
      if (this.detail !== null && this.detail.pages.length > 1 && this.detail.isBangumi !== true) {
        for (let i = 0; i < this.detail.pages.length - 1; i++) {
          if (this.detail.pages[i].cid === activeCid) {
            const nxtPart: VideoPagePart = this.detail.pages[i + 1];
            if (nxtPart.cid > 0) {
              PlayPreloadCache.warmNextInBackground(bvid, nxtPart.cid);
              return;
            }
          }
        }
      }
      // 2. 播放列表连播：静默预缓存下一条（延后至稳定播放 10 秒后启动，避免开播前几秒与当前高码率视频抢占主线程与带宽）
      if (this.playlistItems.length > 1 && this.playlistIdx >= 0 && (this.playlistIdx + 1) < this.playlistItems.length) {
        const nxtItem: VideoCardItem = this.playlistItems[this.playlistIdx + 1];
        if (!nxtItem.isLive && nxtItem.bvid !== '' && nxtItem.preferOffline !== true && (nxtItem.localFilePath ?? '') === '') {
          PlayPreloadCache.warmNextInBackground(nxtItem.bvid, nxtItem.cid);
        }
      }
    });
  }

  private deferredServicesBooted: boolean = false;

  private isFullscreenTransitionBusy(): boolean {
    return this.pendingEnterFsToLandscape || this.pendingExitFsToPortrait || this.isOrientationTransitioning || this.windowRotating;
  }

  private isTransitionAnimationBusy(): boolean {
    return (this.heroActive && !this.popCommitted) || this.heroPushRunning || this.inPlaceSwitchRunning || this.isFullscreenTransitionBusy();
  }

  private ensureDeferredPlayerServices(): void {
    if (this.deferredServicesBooted || !this.pageActive || this.pageDisposed || this.sessionScope.hasPageTimer('vol.deferredInit')) {
      return;
    }
    // 延后错峰初始化 AudioKit 音量监听并预热 AVVolumePanel，避开一镜到底与全屏旋转关键帧，实际手势时亦可按需立即就绪
    this.sessionScope.schedulePage('vol.deferredInit', 400, () => {
      if (this.deferredServicesBooted || !this.pageActive || this.pageDisposed) {
        return;
      }
      if (this.isTransitionAnimationBusy()) {
        this.ensureDeferredPlayerServices();
        return;
      }
      this.deferredServicesBooted = true;
      this.initSystemVolume();
      this.ensureVolPanelWarmIfEligible();
    });
  }

  private flushPendingSecondaryLoads(): void {
    if (!this.pageActive || this.pageDisposed) {
      return;
    }
    // 一镜到底进场、页内推荐切换或全屏旋转在途时延后释放次要请求，避免关键帧突发重排/解析导致掉帧
    if (this.isTransitionAnimationBusy()) {
      this.secondaryDeferredForHero = true;
      return;
    }
    this.secondaryDeferredForHero = false;
    this.ensureDeferredPlayerServices();
    if (this.appBackgrounded) {
      return;
    }
    this.sessionScope.cancelSession('session.secondaryFallback');
    const task: (() => void) | null = this.pendingSecondaryLoad;
    this.pendingSecondaryLoad = null;
    if (task !== null) {
      task();
    }
  }

  private scheduleSecondaryLoads(
    bvid: string,
    activeCid: number,
    cmtOid: string,
    cfg: AppSettings,
    immediate: boolean,
    sessionSeq: number
  ): void {
    // 同一视频会话内排期次要加载时，严禁清空已由并发 fetchDetail 暂存的 pendingDetailAfterHero
    this.clearPendingSecondaryLoads(false);
    if ((immediate || this.firstFrameReady) && !this.isTransitionAnimationBusy()) {
      this.triggerSecondaryLoads(bvid, activeCid, cmtOid, cfg, sessionSeq);
      return;
    }
    this.pendingSecondaryLoad = () => {
      if (this.pageActive && !this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid) {
        this.triggerSecondaryLoads(bvid, activeCid, cmtOid, cfg, sessionSeq);
      }
    };
    if (immediate || this.firstFrameReady) {
      this.secondaryDeferredForHero = true;
    }
    // 首帧渲染后立即释放次要请求；若弱网/首帧较慢，最迟 1.2s 兜底释放，确保评论与简介不空白
    this.sessionScope.scheduleSession('session.secondaryFallback', 1200, () => {
      this.flushPendingSecondaryLoads();
    });
  }

  private panelTabIndexOf(id: string): number {
    for (let i = 0; i < this.panelTabs.length; i++) {
      if (this.panelTabs[i].id === id) {
        return i;
      }
    }
    return 0;
  }

  private dualRightTabIndexOf(id: string): number {
    return playerTabIndexOf(this.dualRightTabDisplay, id);
  }

  private effectiveDualRightTab(): string {
    return playerEffectiveDualRightTab(this.dualRightTabDisplay, this.dualRightTab);
  }

  private applyDualRightTab(nextId: string, animateStage: boolean = true): void {
    const prevTab: string = this.dualRightTab;
    const willExpandCollapsed: boolean = nextId !== 'comments' && this.videoCollapsed;
    const applyRight = (): void => {
      this.dualRightTab = nextId;
      this.activeTab = nextId;
      this.panelSwiperInitIdx = this.panelTabIndexOf(nextId);
      if (willExpandCollapsed) {
        this.videoCollapsed = false;
        this.videoCollapsedKeepWhilePlaying = false;
        this.controlsVisible = true;
        this.scheduleAutoHideControls();
        this.stageH = this.effectiveStageH();
        this.clampVideoPan();
      }
    };
    if (prevTab === nextId && !willExpandCollapsed) {
      if (this.activeTab !== nextId) {
        this.activeTab = nextId;
        this.panelSwiperInitIdx = this.panelTabIndexOf(nextId);
      }
      return;
    }
    if (animateStage && willExpandCollapsed) {
      try {
        this.getUIContext().animateTo({
          duration: Motion.scaleDuration(220, this.animationSpeed, 80),
          curve: HeroTransition.switchCurveFor(this.animationSpeed),
          expectedFrameRateRange: Motion.highPriorityFrameRate()
        }, applyRight);
        return;
      } catch (_e) {
      }
    }
    applyRight();
  }

  private selectDualRightTab(id: string, animate: boolean = true, suppressRelatedAnim: boolean = false): void {
    const idx: number = this.dualRightTabIndexOf(id);
    if (idx < 0 || idx >= this.dualRightTabDisplay.length) {
      return;
    }
    const targetId: string = this.dualRightTabDisplay[idx].id;
    this.dualRightSwiperInitIdx = idx;
    this.applyDualRightTab(targetId, animate);
    if (this.dualRightTabDisplay.length > 1) {
      try {
        this.dualRightSwiperCtrl.changeIndex(idx, animate);
      } catch (_e) {
      }
    }
    if (targetId === 'comments' && this.pendingSecondaryLoad !== null) {
      this.flushPendingSecondaryLoads();
    }
    if (!suppressRelatedAnim && targetId === 'related' && this.related.length > 0) {
      this.triggerRelatedEnterAnim(60);
    }
    if (targetId === 'ai') {
      this.maybeAutoLoadAiSummary();
    }
  }

  private syncDualColumnLayoutState(): void {
    const validRight: string = this.effectiveDualRightTab();
    if (this.dualRightTab !== validRight) {
      this.dualRightTab = validRight;
    }
    this.dualRightSwiperInitIdx = this.dualRightTabIndexOf(validRight);
    this.panelSwiperInitIdx = this.panelTabIndexOf(this.activeTab);
    if (this.isBottomDualColumnPanel()) {
      if (this.pendingSecondaryLoad !== null) {
        this.flushPendingSecondaryLoads();
      }
      if (validRight === 'ai') {
        this.maybeAutoLoadAiSummary();
      }
    }
    this.syncPlayerBottomFabState(false);
  }

  private onBottomDualColumnChange(): void {
    if (this.dualDragLeftW > 0) { this.dualDragLeftW = -1; }
    this.syncPanelViewportIfVisible();
    this.syncDualColumnLayoutState();
  }

  private resetCommentPanelHeaderState(): void {
    resetCommentHeaderScrollState(this.commentHeaderScroll);
    if (this.commentPanelHeaderHidden) {
      this.commentPanelHeaderHidden = false;
    }
  }

  private applyActivePanelTab(nextId: string, animateStage: boolean = true): void {
    const prevTab: string = this.activeTab;
    if (prevTab === nextId) {
      return;
    }
    this.resetCommentPanelHeaderState();
    const willExpandCollapsed: boolean = nextId !== 'comments' && this.videoCollapsed;
    const applyTab = (): void => {
      this.activeTab = nextId;
      if (willExpandCollapsed) {
        this.videoCollapsed = false;
        this.videoCollapsedKeepWhilePlaying = false;
        this.controlsVisible = true;
        this.scheduleAutoHideControls();
        this.stageH = this.effectiveStageH();
        this.clampVideoPan();
      }
    };
    if (animateStage && willExpandCollapsed) {
      try {
        this.getUIContext().animateTo({
          duration: Motion.scaleDuration(220, this.animationSpeed, 80),
          curve: HeroTransition.switchCurveFor(this.animationSpeed),
          expectedFrameRateRange: Motion.highPriorityFrameRate()
        }, applyTab);
        return;
      } catch (_e) {
      }
    }
    applyTab();
  }

  private selectPanelTab(id: string, animate: boolean = true, suppressRelatedAnimAndReset: boolean = false): void {
    if (this.isBottomDualColumnPanel()) {
      if (id === 'intro') {
        this.activeTab = 'intro';
        this.panelSwiperInitIdx = this.panelTabIndexOf('intro');
        if (!suppressRelatedAnimAndReset) {
          this.scrollIntroToTop();
        }
        return;
      }
      this.selectDualRightTab(id, animate, suppressRelatedAnimAndReset);
      return;
    }
    const idx: number = this.panelTabIndexOf(id);
    if (idx >= 0 && idx < this.panelTabs.length) {
      const sameCommentsTab: boolean = this.activeTab === 'comments' && this.panelTabs[idx].id === 'comments';
      this.panelSwiperInitIdx = idx;
      this.applyActivePanelTab(this.panelTabs[idx].id, animate);
      if (sameCommentsTab) {
        this.resetCommentPanelHeaderState();
        try {
          this.commentListScroller.scrollEdge(Edge.Top);
        } catch (_e) {
        }
      }
      try {
        this.panelSwiperCtrl.changeIndex(idx, animate);
      } catch (_e) {
      }
      if (this.activeTab === 'comments' && this.pendingSecondaryLoad !== null) {
        this.flushPendingSecondaryLoads();
      }
      if (!suppressRelatedAnimAndReset && this.activeTab === 'related' && this.related.length > 0) {
        this.triggerRelatedEnterAnim(60);
      }
      if (this.activeTab === 'ai') {
        this.maybeAutoLoadAiSummary();
      }
    }
  }

  private clearPanelTabSyncTimer(): void {
    this.sessionScope.cancelPage('ui.panelTabSync');
  }

  private schedulePanelTabSwiperSync(targetTabId: string, animate: boolean): void {
    this.sessionScope.schedulePage('ui.panelTabSync', 36, () => {
      if (this.pageDisposed || this.popCommitted || this.isFullscreen) {
        return;
      }
      if (this.isBottomDualColumnPanel()) {
        const rightId: string = this.dualRightTab === targetTabId ? targetTabId : this.effectiveDualRightTab();
        const rIdx: number = this.dualRightTabIndexOf(rightId);
        this.dualRightSwiperInitIdx = rIdx;
        if (this.dualRightTabDisplay.length > 1) {
          try {
            this.dualRightSwiperCtrl.changeIndex(rIdx, animate);
          } catch (_e) {
          }
        }
        return;
      }
      const tabId: string = this.hasPanelTab(targetTabId) ? targetTabId : this.activeTab;
      const idx: number = this.panelTabIndexOf(tabId);
      this.panelSwiperInitIdx = idx;
      try {
        this.panelSwiperCtrl.changeIndex(idx, animate);
      } catch (_e) {
      }
    });
  }

  private syncPanelTabsFromPrefs(cfg: AppSettings, allowSwiperSync: boolean): void {
    if (this.param.isLive === true) {
      return;
    }
    const isBangumi: boolean = (this.detail !== null && this.detail.isBangumi === true) ||
      (this.detail === null && !this.switchedInPlace && this.param.isBangumi === true);
    const nextTabs: SegmentOption[] = buildPlayerPanelTabs(cfg, isBangumi);
    const forceComments: boolean = this.pendingCommentJump !== null ||
      this.param.commentJump !== undefined ||
      this.param.initialTab === 'comments';
    if (forceComments) {
      let hasComments: boolean = false;
      for (let i = 0; i < nextTabs.length; i++) {
        if (nextTabs[i].id === 'comments') {
          hasComments = true;
          break;
        }
      }
      if (!hasComments) {
        nextTabs.splice(Math.min(1, nextTabs.length), 0, { id: 'comments', label: '评论' });
      }
    }
    let hasAiInPrefs: boolean = false;
    for (let i = 0; i < nextTabs.length; i++) {
      if (nextTabs[i].id === 'ai') {
        hasAiInPrefs = true;
        break;
      }
    }
    if (hasAiInPrefs) {
      this.sessionForceShowAiTab = false;
    } else if (this.sessionForceShowAiTab) {
      nextTabs.push({ id: 'ai', label: 'AI 总结' });
    }
    let tabsChanged: boolean = nextTabs.length !== this.panelTabs.length;
    if (!tabsChanged) {
      for (let i = 0; i < nextTabs.length; i++) {
        if (nextTabs[i].id !== this.panelTabs[i].id || nextTabs[i].label !== this.panelTabs[i].label) {
          tabsChanged = true;
          break;
        }
      }
    }
    if (tabsChanged) {
      this.panelTabs = nextTabs;
      this.syncPanelViewportIfVisible();
      this.syncCommentTabLabel();
      if (!this.hasPanelTab(this.activeTab)) {
        this.activeTab = 'intro';
      }
      this.panelSwiperInitIdx = this.panelTabIndexOf(this.activeTab);
      const validRight: string = this.effectiveDualRightTab();
      if (this.dualRightTab !== validRight) {
        this.dualRightTab = validRight;
      }
      this.dualRightSwiperInitIdx = this.dualRightTabIndexOf(validRight);
      if (allowSwiperSync) {
        this.schedulePanelTabSwiperSync(this.isBottomDualColumnPanel() ? validRight : this.activeTab, false);
      }
    } else {
      this.syncCommentTabLabel();
    }
    if (allowSwiperSync && cfg.aiSummaryOn && this.currentBvid !== '' && this.aiSummary === null && !this.aiLoading && this.aiError !== '') {
      const aiActiveNow: boolean = this.isBottomDualColumnPanel()
        ? this.effectiveDualRightTab() === 'ai'
        : this.activeTab === 'ai';
      if (aiActiveNow) {
        this.aiError = '';
        this.maybeAutoLoadAiSummary();
      }
    }
  }

  private openAiSummaryFromMoreSheet(): void {
    if (this.param.isLive === true) {
      return;
    }
    Haptics.tap();
    this.moreSheetOpen = false;
    this.aiSubMode = 'summary';
    let tabAdded: boolean = false;
    if (!this.hasPanelTab('ai')) {
      this.sessionForceShowAiTab = true;
      const nextTabs: SegmentOption[] = this.panelTabs.slice();
      nextTabs.push({ id: 'ai', label: 'AI 总结' });
      this.panelTabs = nextTabs;
      this.syncPanelViewportIfVisible();
      this.syncCommentTabLabel();
      tabAdded = true;
    }
    if (this.aiSummary === null && !this.aiLoading) {
      this.aiError = '';
    }
    if (this.isFullscreen) {
      if (this.isBottomDualColumnPanel()) {
        const rIdx: number = this.dualRightTabIndexOf('ai');
        this.dualRightTab = 'ai';
        this.activeTab = 'ai';
        this.dualRightSwiperInitIdx = rIdx;
        this.panelSwiperInitIdx = this.panelTabIndexOf('ai');
      } else {
        this.activeTab = 'ai';
        this.panelSwiperInitIdx = this.panelTabIndexOf('ai');
      }
      this.applyFullscreenState(false, false);
      this.maybeAutoLoadAiSummary();
      if (tabAdded) {
        this.schedulePanelTabSwiperSync('ai', false);
      }
      return;
    }
    if (tabAdded) {
      if (this.isBottomDualColumnPanel()) {
        const rIdx: number = this.dualRightTabIndexOf('ai');
        this.dualRightSwiperInitIdx = rIdx;
        this.applyDualRightTab('ai', true);
      } else {
        const idx: number = this.panelTabIndexOf('ai');
        this.panelSwiperInitIdx = idx;
        this.applyActivePanelTab('ai', true);
      }
      this.maybeAutoLoadAiSummary();
      this.schedulePanelTabSwiperSync('ai', true);
    } else {
      this.selectPanelTab('ai', true);
      this.maybeAutoLoadAiSummary();
    }
  }

  private onPlayerItemEnterAnimChange(): void {
    if (this.related.length > 0) {
      this.triggerRelatedEnterAnim(120);
    }
  }

  private triggerRelatedEnterAnim(delayMs: number = 72): void {
    this.sessionScope.cancelSession('session.relatedEnter');
    if (!Motion.isItemEnterAnimEnabled(this.itemEnterAnim) || Motion.isEnterSuppressed()) {
      this.relatedEntered = true;
      return;
    }
    this.relatedEntered = false;
    this.sessionScope.scheduleSession('session.relatedEnter', delayMs, () => {
      if (!this.pageDisposed) {
        this.relatedEntered = true;
      }
    });
  }

  private buildPlayerCallbacks(): PlayerCallbacks {
    return {
      onStateChange: (st: string) => {
        if (this.switchingVideoSession && st !== 'playing') {
          this.isPlaying = false;
          this.playStartPending = false;
          this.syncAutoSystemPiP();
          return;
        }
        const nextPlaying: boolean = st === 'playing';
        this.isPlaying = nextPlaying;
        if (nextPlaying) {
          this.playStartPending = false;
          this.silentPausedByDoubleTap = false;
          this.switchingVideoSession = false;
          this.firstFrameReady = true;
          this.isBuffering = false;
          this.playError = '';
          if (this.videoCollapsed && !this.videoCollapsedKeepWhilePlaying) {
            this.setVideoCollapsed(false, true);
          }
          this.flushPendingSecondaryLoads();
          this.scheduleAutoHideControls();
        } else if (st === 'paused' || st === 'stopped' || st === 'completed' || st === 'error' || st === 'idle') {
          this.playStartPending = false;
          if (st !== 'idle') {
            this.isBuffering = false;
          }
        }
        this.syncKeepScreenOnState(false);
        this.syncAutoSystemPiP();
      },
      onFirstFrame: () => {
        this.firstFrameReady = true;
        if (this.playStartPending) {
          this.playStartPending = false;
          this.isPlaying = true;
        }
        this.isBuffering = false;
        this.playError = '';
        this.flushPendingSecondaryLoads();
        this.scheduleNextItemPrewarm(this.currentBvid, this.currentCid);
      },
      onCastDeviceChange: (state: avSession.ConnectionState, device: avSession.OutputDeviceInfo) => {
        if (state === avSession.ConnectionState.STATE_CONNECTED && device.devices !== undefined &&
          device.devices.length > 0 && device.devices[0].castCategory === avSession.AVCastCategory.CATEGORY_REMOTE) {
          if (this.avCtrl !== null) {
            this.avCtrl.pause();
          }
        }
        const sess: avSession.AVSession | null = this.avCtrl !== null ? this.avCtrl.getAvSession() : null;
        void CastManager.shared().handleSystemOutputDeviceChange(sess, state, device, this.buildCastRequest());
      },
      onTimeUpdate: (ms: number) => {
        if (this.param.isLive === true || this.switchingVideoSession) {
          return;
        }
        this.latestTimeUpdateMs = ms;
        this.latestTimeUpdateSessionSeq = this.videoSessionSeq;
        // 退后台期间（含听视频/后台播放）静默跳过 10Hz 离屏 ArkUI @State 刷新与弹幕时间同步，仅保留断点心跳与空降自动跳，避免主线程积压导致切回前台假死
        if (this.appBackgrounded || AvPlayerController.isAppInBackground()) {
          this.onProgressTick(ms, true);
          return;
        }
        if (!this.audioOnlyMode) {
          this.dmHitBridge.setTimeMs(ms);
        }
        // 转场与横竖屏旋转窗口内跳过 10Hz @State currentMs 刷新与 Canvas 重绘，过渡落定后自动补齐
        if (this.heroActive || this.isOrientationTransitioning || this.windowRotating || SafeArea.isRotationInProgress()) {
          return;
        }
        if (!this.isDraggingSlider) {
          const nowTs: number = Date.now();
          let minGapMs: number = 0;
          if (this.audioOnlyMode) {
            minGapMs = this.controlsVisible ? 250 : 500;
          } else if (!this.controlsVisible) {
            minGapMs = this.shouldShowHiddenBottomProgress() ? 250 : 500;
          } else if (this.longPressBoosting) {
            minGapMs = 250;
          }
          if (shouldDispatchUiProgressUpdate(false, nowTs, this.lastUiTimeSyncTs, minGapMs)) {
            this.lastUiTimeSyncTs = nowTs;
            this.currentMs = ms;
          }
        }
        this.onProgressTick(ms, false);
        this.ensureAutoHideArmedIfNeeded();
      },
      onDuration: (durMs: number) => {
        if (this.switchingVideoSession) {
          return;
        }
        if (durMs > 0) {
          this.hasPlayerDuration = true;
          this.durationMs = durMs;
          this.onDurationUpdated();
        }
      },
      onBuffering: (buf: boolean) => {
        if (this.switchingVideoSession && !buf) {
          return;
        }
        this.isBuffering = buf;
      },
      onCompleted: () => {
        this.cancelKeyboardRightHold(true);
        this.recordCompletedProgressNow();
        this.isPlaying = false;
        this.playStartPending = false;
        this.silentPausedByDoubleTap = false;
        this.controlsVisible = true;
        this.syncKeepScreenOnState(false);
        this.syncAutoSystemPiP();
        if (this.sleepModeMin === -1) {
          this.sleepModeMin = 0;
          Toast.playerInfo('定时关闭：当前视频已播完，已停止连播');
          return;
        }
        if (this.playLoopMode === 'single') {
          this.seekAndSync(0);
          if (this.avCtrl !== null) {
            this.avCtrl.play();
          }
          return;
        }
        if (this.isFullscreen && PrefsStore.settings().exitFullscreenOnComplete) {
          this.toggleFullscreen();
        }
        if (this.playLoopMode === 'pause') {
          return;
        }
        const advanced: boolean = this.tryAdvanceNextEpisode(this.playLoopMode);
        if (!advanced && PrefsStore.settings().autoPlayNext && this.related.length > 0) {
          const pickIdx: number = this.playLoopMode === 'random'
            ? Math.floor(Math.random() * this.related.length)
            : 0;
          Toast.playerInfo(this.playLoopMode === 'random' ? '随机连播推荐视频' : '即将自动连播下一个视频');
          this.switchToVideo(this.related[pickIdx], true);
        }
      },
      onError: (msg: string) => {
        this.cancelKeyboardRightHold(true);
        this.playStartPending = false;
        this.isBuffering = false;
        this.playError = msg;
        this.flushPendingSecondaryLoads();
      },
      onStutterDowngrade: () => {
        this.tryDowngradeQualityOnStutter();
      },
      onVideoSize: (w: number, h: number) => {
        if (w > 0 && h > 0) {
          this.updateVideoDimensions(w, h);
        }
      },
      onQualityChanged: (qn: number, _label: string) => {
        if (qn > 0 && qn < 30000) {
          this.currentQuality = qn;
        }
      },
      onHdrStateChange: (isHdr: boolean) => {
        this.syncHdrDisplayState(isHdr);
      },
      onRefreshStream: (resumeMs: number): Promise<boolean> => {
        return this.refreshActiveStreamForRecovery(resumeMs);
      },
      onPlayNext: () => {
        this.handleExternalPlayNext();
      },
      onPlayPrevious: () => {
        this.handleExternalPlayPrevious();
      },
      onFastForward: (deltaMs: number) => {
        this.handleExternalRelativeSeek(deltaMs);
      },
      onRewind: (deltaMs: number) => {
        this.handleExternalRelativeSeek(-deltaMs);
      },
      onExternalSeek: (targetMs: number) => {
        this.handleExternalSeekCommand(targetMs);
      }
    };
  }

  aboutToAppear(): void {
    this.pageActive = true;
    this.pageDisposed = false;
    this.modalBlockedOrientFlip = false;
    this.boundRouteSig = playerRouteSignature(this.param);
    this.boundRouteToken = this.param.routeToken !== undefined ? this.param.routeToken : 0;
    this.enteringPip = false;
    this.openingInAppPip = false;
    this.adoptedFromInAppPip = false;
    this.restoredPipSnapshot = null;
    this.playerV2MetaLoadedCid = 0;
    const cfg: AppSettings = PrefsStore.settings();
    this.syncDanmakuStateFromPrefs();
    this.playbackSpeed = cfg.defaultPlaybackSpeed > 0 ? cfg.defaultPlaybackSpeed : 1.0;
    this.dmHitBridge.setPlaybackSpeed(this.playbackSpeed);
    this.descExpanded = cfg.defaultExpandDesc;
    this.commentSortMode = cfg.defaultCommentSort === 2 ? 2 : 3;
    this.subtitleOn = cfg.subtitleOn;
    this.lastGlobalSubtitleOn = cfg.subtitleOn;
    this.lastSubtitlePref = cfg.subtitlePref;
    this.playLoopMode = cfg.playLoopMode;
    this.episodeSortDesc = PrefsStore.loadBangumiEpisodeSortDesc();
    this.autoRotateMode = resolveAutoRotateMode(cfg);
    this.autoRotateLargeScreenFs = cfg.autoRotateLargeScreenFullscreen;
    this.autoRotateReturnComments = cfg.autoRotateReturnComments;
    this.autoSystemPipEnabled = cfg.autoSystemPipOnBackground;
    this.userOverrodeAspectInVideo = false;
    if (this.param.forceVideoMode === true) {
      PrefsStore.saveRememberedAudioOnlyMode(false);
    }
    this.audioOnlyMode = playerResolveInitialAudioOnlyMode(
      this.param.isLive === true,
      this.param.forceVideoMode === true || this.param.startLandscapeFullscreen === true,
      cfg.rememberAudioOnlyMode,
      PrefsStore.loadRememberedAudioOnlyMode()
    );
    this.currentTrackId = this.param.trackId !== undefined ? this.param.trackId : '';
    if (this.param.playlist !== undefined && this.param.playlist.length > 0) {
      this.playlistItems = this.param.playlist.slice();
      this.playlistIdx = this.param.playlistIndex !== undefined ? this.param.playlistIndex : 0;
    }
    this.currentEpId = this.param.epId !== undefined ? this.param.epId : 0;
    if (this.param.isBangumi === true && this.param.bangumiFollowed === true) {
      this.bangumiFollowed = true;
      this.bangumiFollowedSeasonId = this.param.seasonId ?? 0;
    }
    const hasCommentJump: boolean = this.param.commentJump !== undefined;
    if (hasCommentJump && this.param.commentJump !== undefined) {
      this.pendingCommentJump = this.param.commentJump;
      this.highlightMainRpid = this.param.commentJump.rootId !== ''
        ? this.param.commentJump.rootId
        : this.param.commentJump.targetRpid;
    }
    this.panelTabs = buildPlayerPanelTabs(cfg, this.param.isBangumi === true);
    if (hasCommentJump || this.param.initialTab === 'comments') {
      let hasCommentsTab: boolean = false;
      for (let i = 0; i < this.panelTabs.length; i++) {
        if (this.panelTabs[i].id === 'comments') {
          hasCommentsTab = true;
          break;
        }
      }
      if (!hasCommentsTab) {
        const nextTabs: SegmentOption[] = this.panelTabs.slice();
        nextTabs.splice(Math.min(1, nextTabs.length), 0, { id: 'comments', label: '评论' });
        this.panelTabs = nextTabs;
      }
    }
    this.syncCommentTabLabel();
    let initialTab: string = hasCommentJump
      ? 'comments'
      : ((this.param.initialTab !== undefined && this.param.initialTab !== '') ? this.param.initialTab : cfg.defaultVideoTab);
    let foundInitial: boolean = false;
    for (let i = 0; i < this.panelTabs.length; i++) {
      if (this.panelTabs[i].id === initialTab) {
        foundInitial = true;
        break;
      }
    }
    this.activeTab = foundInitial ? initialTab : 'intro';
    if (this.param.videoWidth !== undefined && this.param.videoWidth > 0 &&
      this.param.videoHeight !== undefined && this.param.videoHeight > 0) {
      this.videoW = this.param.videoWidth;
      this.videoH = this.param.videoHeight;
    }
    this.aspectMode = this.resolveDefaultAspectMode(this.isPortraitVideo());
    if (this.param.is360 === true && this.param.isLive !== true) {
      this.isVrVideo = true;
      this.vrModeActive = true;
      this.vrProjectionMode = VR_PROJ_SPHERE;
      this.vrFovDeg = VR_FOV_DEFAULT;
      this.vrCtrl.resetCameraState(false);
      this.vrCtrl.setGyroEnabled(this.vrGyroOn);
    }
    this.colorHost.setOnRuntimeError((kind: 'vpe') => {
      this.handleColorPipelineFallback(kind, true);
    });
    this.syncColorDisplayState();
    this.panelSwiperInitIdx = this.panelTabIndexOf(this.activeTab);
    this.dualRightTab = this.activeTab !== 'intro' ? this.activeTab : 'comments';
    this.dualRightTab = this.effectiveDualRightTab();
    this.dualRightSwiperInitIdx = this.dualRightTabIndexOf(this.dualRightTab);
    this.lastLargeScreen = SafeArea.isLargeScreenFormFactor();
    this.lastFoldDisplayMode = AppStorage.get<number>('foldDisplayMode') ?? 0;
    this.lastFoldState = AppStorage.get<string>('foldState') ?? 'folded';
    this.pendingFoldModeReconcile = false;
    this.foldTransitionSuppressUntil = 0;
    this.lastWinLandscape = this.winWidthVp > this.winHeightVp && this.winHeightVp > 0;
    this.progressPersistedOnExit = false;
    this.latestTimeUpdateMs = 0;
    this.latestTimeUpdateSessionSeq = 0;
    SafeArea.enterPlayerOrientationScope(this.playerOrientToken);
    this.fromStoryLandscapeFs = this.param.fromStoryLandscapeFs === true;
    this.pendingPopToStoryOnPortrait = false;
    this.sessionFsOrientOverride = this.param.startLandscapeFullscreen === true ? 'landscape' : 'none';
    if ((this.param.startLandscapeFullscreen === true ||
      (cfg.autoFullscreenOnEnter && !hasCommentJump && playerShouldAllowAutoFullscreenWithAudioOnly(this.audioOnlyMode))) &&
      !this.isFullscreen) {
      this.isFullscreen = true;
      this.infoPanelMounted = false;
      const isPort: boolean = this.resolveEffectivePortraitFs(false, true);
      const willForceOrient: boolean = !SafeArea.isCurrentMultiWindow() && (
        !this.lastLargeScreen ||
        (!isPort && !this.lastWinLandscape && !SafeArea.isCurrentNearSquare())
      );
      if (willForceOrient) {
        this.pendingManualOrient = isPort ? 'portrait' : 'landscape';
        this.autoRotateSuppressUntil = Date.now() + 900;
        if (!isPort && !this.lastLargeScreen) {
          this.gravitySuppressedTarget = 'portrait';
        }
      } else {
        this.pendingManualOrient = '';
        this.autoRotateSuppressUntil = 0;
      }
      void SafeArea.setFullscreenPlayer(true, isPort, false, cfg.autoRotatePlayer);
    } else if (this.canAutoRotateFullscreen() && this.lastWinLandscape && !this.isFullscreen && !this.lastLargeScreen) {
      this.isFullscreen = true;
      this.infoPanelMounted = false;
      void SafeArea.setFullscreenPlayer(true, false, true, cfg.autoRotatePlayer);
    } else {
      this.infoPanelMounted = true;
    }
    this.currentQuality = this.resolvePreferredSessionQuality();
    this.portraitQualityBeforeFs = 0;
    this.panelFsOpacity = this.isFullscreen ? 0 : 1;
    this.stageW = this.effectiveStageW();
    this.stageH = this.effectiveStageH();
    this.refreshPanelMetrics(true);
    this.syncPlayerBottomFabState(true);
    this.syncFsClockTimer(true);

    // 兼容仅传 aid（如 App 端推荐卡片）场景，自动换算为 BV 号，杜绝首页视频黑屏不播
    this.currentBvid = this.param.bvid !== ''
      ? this.param.bvid
      : (this.param.aid > 0 ? avToBv(this.param.aid) : '');
    this.currentAid = this.param.aid > 0 ? Math.floor(this.param.aid) : bvToAv(this.currentBvid);
    this.currentCid = PlayPreloadCache.resolveKnownCid(this.currentBvid, this.param.cid);
    this.durationMs = this.param.duration * 1000;
    this.sessionPreferOffline = shouldSkipNetworkWarmupForRoute(this.param);
    this.sessionExplicitLocalPath = this.param.localFilePath !== undefined ? this.param.localFilePath.trim() : '';
    this.syncWatchLaterFromCache(this.currentBvid, this.currentAid);

    // 若由应用内悬浮小窗无缝还原，直接接管活跃 AvPlayerController（热换绑 Surface，零卡顿、不从头重启）
    const expandKey: string = InAppPipManager.makeMediaKey(
      this.currentBvid, this.currentCid, this.param.roomId ?? 0, this.currentEpId
    );
    const adoptedOk: boolean = this.adoptInAppPipHandoff(expandKey, this.param.fromInAppPip === true, cfg, false);
    // 进入完整播放页时关闭其他已有应用内悬浮小窗，避免双路音频叠加
    InAppPipManager.close();
    if (!adoptedOk) {
      this.avCtrl = new AvPlayerController(this.buildPlayerCallbacks());
      if (this.param.isLive !== true) {
        this.avCtrl.setLooping(this.playLoopMode === 'single');
        if (this.playbackSpeed !== 1.0) {
          this.avCtrl.setSpeed(this.playbackSpeed);
        }
      }
      // 并行预创建原生 AVPlayer，不等 XComponent onLoad，削减首帧等待
      void this.avCtrl.ensureCreated();
    }
    this.bindAvPipStateListener();

    this.armHeroPushIfAvailable();

    if (!this.heroPushSurfaceDeferred) {
      if (!this.isFullscreen) {
        void SafeArea.syncPlayerAutoRotatePolicy(cfg.autoRotatePlayer, this.isFullscreen, this.isPortraitVideo());
      }
      this.syncGravitySensorWatch();
    } else {
      this.deferredPostPushShownSync = true;
    }

    this.syncKeepScreenOnState(true);
    SafeArea.enterDarkSurface(this.darkBarToken);
    // 将 AudioKit 音量监听与后台音频保活 IPC 延后至首帧后启动，缩短进页到 XComponent 挂载耗时
    this.castUnsub = CastManager.shared().subscribe((snap: CastStateSnapshot) => {
      this.castState = snap;
    });
    const hasSnapDetail: boolean = this.hasRestoredPipDetail();
    const skipWarmForOffline: boolean = shouldSkipNetworkWarmupForRoute(this.param);
    // 优先消费点击卡片瞬间发起的全局预热任务，否则在 aboutToAppear 立即并行预拉取详情 + 播放流 + 首帧字节（显式离线入口跳过网络预热直启本地播放）
    if (skipWarmForOffline && this.param.isLive !== true) {
      this.prefetchedBvid = '';
      this.prefetchedCid = 0;
      this.prefetchedDetailTask = null;
      this.prefetchedStreamTask = null;
      this.prefetchedMp4Task = null;
      this.prefetchedBangumiEntry = null;
      this.prefetchedBangumiTask = null;
      this.initialSessionBooted = true;
      void this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
    } else if (this.param.isBangumi === true && ((this.param.seasonId ?? 0) > 0 || (this.param.epId ?? 0) > 0)) {
      const sidNow: number = this.param.seasonId ?? 0;
      const epNow: number = this.param.epId ?? 0;
      if (hasSnapDetail) {
        this.prefetchedBangumiEntry = null;
        this.prefetchedBangumiTask = null;
      } else if (adoptedOk) {
        this.prefetchedBangumiEntry = null;
        this.prefetchedBangumiTask = BiliVideoApi.fetchBangumiDetail(sidNow, epNow);
      } else {
        const bgmWarm: WarmBangumiEntry | null = PlayPreloadCache.takeBangumi(sidNow, epNow);
        if (bgmWarm !== null) {
          this.prefetchedBangumiEntry = bgmWarm;
          this.prefetchedBangumiTask = bgmWarm.detailTask;
        } else {
          const freshBgm: WarmBangumiEntry | null = PlayPreloadCache.warmBangumi(sidNow, epNow, false);
          const consumedBgm: WarmBangumiEntry | null = freshBgm !== null ? PlayPreloadCache.takeBangumi(sidNow, epNow) : null;
          if (consumedBgm !== null) {
            this.prefetchedBangumiEntry = consumedBgm;
            this.prefetchedBangumiTask = consumedBgm.detailTask;
          } else {
            this.prefetchedBangumiTask = BiliVideoApi.fetchBangumiDetail(sidNow, epNow);
          }
        }
      }
      this.initialSessionBooted = true;
      void this.loadBangumiSession(sidNow, epNow);
    } else if (this.param.isLive !== true && this.currentBvid !== '') {
      this.prefetchedBvid = this.currentBvid;
      this.prefetchedCid = this.currentCid;
      const bvNow: string = this.currentBvid;
      const qnNow: number = this.currentQuality;
      if (hasSnapDetail) {
        this.prefetchedDetailTask = null;
        this.prefetchedStreamTask = null;
        this.prefetchedMp4Task = null;
      } else if (adoptedOk || (this.currentCid <= 0 && (this.param.pageIndex ?? 0) > 1)) {
        this.prefetchedDetailTask = BiliVideoApi.fetchDetail(bvNow);
        this.prefetchedStreamTask = null;
        this.prefetchedMp4Task = null;
      } else {
        const warm: WarmVideoEntry | null = PlayPreloadCache.take(bvNow, this.currentCid);
        if (warm !== null) {
          if (warm.cid > 0) {
            this.prefetchedCid = warm.cid;
            this.currentCid = warm.cid;
          }
          this.prefetchedDetailTask = warm.detailTask !== null ? warm.detailTask : BiliVideoApi.fetchDetail(bvNow);
          this.prefetchedStreamTask = warm.streamTask;
          this.prefetchedMp4Task = warm.mp4Task;
        } else {
          const freshWarm: WarmVideoEntry | null = PlayPreloadCache.warmVideo(bvNow, this.currentCid, qnNow, true);
          const consumed: WarmVideoEntry | null = freshWarm !== null ? PlayPreloadCache.take(bvNow, this.currentCid) : null;
          if (consumed !== null) {
            if (consumed.cid > 0) {
              this.prefetchedCid = consumed.cid;
              this.currentCid = consumed.cid;
            }
            this.prefetchedDetailTask = consumed.detailTask !== null ? consumed.detailTask : BiliVideoApi.fetchDetail(bvNow);
            this.prefetchedStreamTask = consumed.streamTask;
            this.prefetchedMp4Task = consumed.mp4Task;
          } else {
            this.prefetchedDetailTask = BiliVideoApi.fetchDetail(bvNow);
            this.prefetchedStreamTask = null;
            this.prefetchedMp4Task = null;
          }
        }
      }
      // 立即在 aboutToAppear 阶段并行启动播放器会话（不阻塞等待 XComponent.onLoad 动画完毕，surface 就绪即刻 prepare）
      this.initialSessionBooted = true;
      void this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
    }
    this.scheduleAutoHideControls();
  }

  private clearVolPanelSyncTimers(): void {
    this.sessionScope.cancelPage('vol.panelHide');
    this.sessionScope.cancelPage('vol.syncRetry');
    this.sessionScope.cancelPage('vol.syncNudge');
  }

  private clearVolPanelTimers(): void {
    this.clearVolPanelSyncTimers();
    this.sessionScope.cancelPage('vol.warmup');
    this.sessionScope.cancelPage('vol.warmReady');
  }

  private canKeepVolPanelWarm(requireSlideGesture: boolean): boolean {
    const cfg: AppSettings = PrefsStore.settings();
    const input: VolPanelWarmPolicyInput = {
      pageDisposed: this.pageDisposed,
      pageActive: this.pageActive,
      appBackgrounded: this.appBackgrounded,
      popCommitted: this.popCommitted,
      enteringPip: this.enteringPip,
      openingInAppPip: this.openingInAppPip,
      exitingToMiniWindow: this.exitingToMiniWindow,
      sysVolReady: this.volState.sysVolReady,
      verticalGestureMode: cfg.verticalGestureMode,
      rightSlideVolume: cfg.rightSlideVolume
    };
    return requireSlideGesture ? playerShouldKeepVolPanelWarm(input) : playerCanMountVolPanelNow(input);
  }

  private mountVolPanelAt(step: number): boolean {
    const wasMounted: boolean = this.volPanel.mounted;
    if (!wasMounted) {
      this.volState.panelConfirmedReady = false;
      this.volPanel.mountAt(step);
      this.sessionScope.schedulePage('vol.warmReady', VOL_WARMUP_READY_MS, () => {
        if (!this.pageDisposed && this.volPanel.mounted) {
          this.volState.panelConfirmedReady = true;
        }
      });
    } else {
      this.volPanel.setLevel(step);
    }
    return wasMounted;
  }

  private unmountVolPanel(): void {
    this.clearVolPanelTimers();
    this.volState.panelConfirmedReady = false;
    this.volPanel.unmount();
  }

  private ensureVolPanelWarmIfEligible(): void {
    if (!this.volState.sysVolReady) {
      return;
    }
    if (!this.canKeepVolPanelWarm(true)) {
      if (this.dragMode !== 'volume' && !this.sessionScope.hasPageTimer('vol.panelHide')) {
        this.unmountVolPanel();
      }
      return;
    }
    const cur: number = this.readFreshSystemVolume();
    if (this.volState.reconcileFreshStep(cur)) {
      this.volState.syncExternal(cur);
      if (this.avCtrl !== null) {
        this.avCtrl.setVolume(1.0);
      }
    }
    this.mountVolPanelAt(cur);
  }

  private scheduleVolPanelWarmup(delayMs: number): void {
    if (this.pageDisposed) {
      return;
    }
    this.sessionScope.schedulePage('vol.warmup', delayMs, () => {
      if (this.pageDisposed || !this.pageActive || this.appBackgrounded) {
        return;
      }
      if (this.isTransitionAnimationBusy()) {
        this.scheduleVolPanelWarmup(240);
        return;
      }
      if (!this.volState.sysVolReady) {
        this.initSystemVolume();
      }
      this.ensureVolPanelWarmIfEligible();
    });
  }

  private initSystemVolume(): void {
    if (this.volManager !== null) {
      return;
    }
    try {
      const vm: audio.AudioVolumeManager = audio.getAudioManager().getVolumeManager();
      this.volManager = vm;
      const minStep: number = vm.getMinVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC);
      const maxStep: number = vm.getMaxVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC);
      const cur: number = vm.getVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC);
      const clampedCur: number = this.volState.initSystem(minStep, maxStep, cur);
      this.volPanel.setLevel(clampedCur);
      this.sysVolCb = (ev: audio.StreamVolumeEvent) => {
        if (this.pageDisposed) {
          return;
        }
        const out: VolumeStreamOutcome = this.volState.handleStreamEvent(
          ev.volume,
          ev.updateUi === true,
          this.dragMode === 'volume',
          Date.now()
        );
        if (out.clearSyncRetry) {
          this.clearVolPanelSyncTimers();
        }
        if (out.syncPanelLevel) {
          this.volPanel.setLevel(out.panelLevel);
        }
        if (out.applyPlayerGain && this.avCtrl !== null) {
          this.avCtrl.setVolume(out.playerGain);
        }
      };
      vm.on('streamVolumeChange', audio.StreamUsage.STREAM_USAGE_MUSIC, this.sysVolCb);
    } catch (_e) {
      this.volState.sysVolReady = false;
    }
  }

  private readFreshSystemVolume(): number {
    if (this.volManager !== null) {
      try {
        return this.volState.clampStep(this.volManager.getVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC));
      } catch (_e) {
      }
    }
    return this.volPanel.level;
  }

  private volumeGestureDragSpan(): number {
    return playerComputeVolumeDragSpan(this.effectiveStageH(), this.isFullscreen);
  }

  private runVolPanelVerifyCheck(delayMs: number): void {
    this.sessionScope.schedulePage('vol.syncRetry', delayMs, () => {
      if (this.pageDisposed || !this.volPanel.mounted || !this.volState.sysVolReady) {
        return;
      }
      const res: VolumeVerifyOutcome = this.volState.evaluateVerifyCheck(
        this.volPanel.mounted,
        this.readFreshSystemVolume(),
        this.dragMode === 'volume',
        Date.now(),
        VOL_MAX_SYNC_RETRY_ATTEMPTS
      );
      if (res.applyPlayerGain && this.avCtrl !== null) {
        this.avCtrl.setVolume(res.playerGain);
      }
      if (res.decision === 'already_synced' || res.decision === 'stop') {
        return;
      }
      if (res.decision === 'retry_later') {
        this.runVolPanelVerifyCheck(90);
        return;
      }
      // 极早冷挂载窗口或跨进程偶发丢包：先对齐当前真实档位，再推齐最新实时目标档位（拖动中亦立即追平，无需等松手）
      this.volPanel.setLevel(res.actualSysVol);
      this.sessionScope.schedulePage('vol.syncNudge', 20, () => {
        if (this.pageDisposed || !this.volPanel.mounted) {
          return;
        }
        this.volPanel.setLevel(this.volState.targetSysVolStep);
        this.volState.volSyncRetryAttempts += 1;
        if (this.volState.volSyncRetryAttempts < VOL_MAX_SYNC_RETRY_ATTEMPTS) {
          this.runVolPanelVerifyCheck(140);
        }
      });
    });
  }

  private scheduleVolPanelVerifySync(delayMs: number = 120): void {
    if (!this.volState.sysVolReady || !this.volPanel.mounted) {
      return;
    }
    this.volState.volSyncRetryAttempts = 0;
    this.runVolPanelVerifyCheck(delayMs);
  }

  private finishVolPanelSession(verifyNow: boolean): void {
    if (!this.volPanel.mounted) {
      return;
    }
    if (verifyNow) {
      this.scheduleVolPanelVerifySync(120);
    }
    if (!this.canKeepVolPanelWarm(true)) {
      this.sessionScope.schedulePage('vol.panelHide', 1200, () => {
        if (!this.canKeepVolPanelWarm(true)) {
          this.unmountVolPanel();
        }
      });
    }
  }

  /** 无极连续音量调节：常驻预热系统音量面板实时进档 + 按实测系统档位单调协同流内增益 */
  private applySteplessVolume(ratio: number, allowHaptics: boolean): void {
    const effAllowHaptics: boolean = allowHaptics && PrefsStore.settings().haptics;
    const out: VolumeApplyOutcome = this.volState.applyRatio(ratio, Date.now(), effAllowHaptics, this.volPanel.mounted);
    this.gestureHud.setVolumeHud(out.clampedRatio);
    if (out.applyPlayerGain && this.avCtrl !== null) {
      this.avCtrl.setVolume(out.playerGain);
    }
    if (out.useSystemPanel) {
      this.volPanel.setLevel(out.targetPanelLevel);
      if (out.needsSyncVerify && !this.sessionScope.hasPageTimer('vol.syncRetry')) {
        this.scheduleVolPanelVerifySync(out.needsColdSyncRetry ? 100 : VOL_PANEL_DRAG_LAG_NUDGE_MS);
      }
    }
    if (out.triggerHaptic) {
      Haptics.tick();
    }
  }

  private releaseSystemVolume(): void {
    this.unmountVolPanel();
    if (this.volManager !== null && this.sysVolCb !== null) {
      try {
        this.volManager.off('streamVolumeChange', this.sysVolCb);
      } catch (_e) {
      }
    }
    this.sysVolCb = null;
    this.volManager = null;
  }

  aboutToDisappear(): void {
    this.flushFavSelectionOnDismiss();
    this.unregisterPlayerShortcuts();
    this.pageActive = false;
    this.pageDisposed = true;
    this.capturingVideoFrame = false;
    this.modalBlockedOrientFlip = false;
    this.sessionScope.dispose();
    this.videoSessionSeq = this.sessionScope.sessionSeq;
    this.navDestCtx = null;
    this.commentCtrl.dispose();
    this.resetInPlaceSwitchAnim();
    this.heroPopDeferTeardown = false;
    this.clearPendingFullscreenTimers();
    this.clearOrientationTransitionTimer();
    this.subSheetDismissing = false;
    this.commentTextSelecting = false;
    resetPlayerCommentSubReplyTapGuard(this.commentSubTapGuard);
    this.resumeOnNavReturn = false;
    this.reopenSubSheetOnReturn = false;
    this.releaseHeroPopSnap();
    if (this.heroPopTargetPip) {
      InAppPipManager.revealFromHero();
    }
    if (this.navDestId !== '' || this.heroHandlerObj !== null) {
      HeroTransition.unregisterPlayer(this.navDestId, this.heroHandlerObj);
      this.navDestId = '';
      this.heroHandlerObj = null;
      if (this.heroPushDoneFn !== null) {
        HeroTransition.endNavTransition(this.heroPushDoneFn);
        this.heroPushDoneFn = null;
      }
      if (this.heroPopDoneFn !== null) {
        HeroTransition.endNavTransition(this.heroPopDoneFn);
        this.heroPopDoneFn = null;
      }
    }
    this.clearSleepTimer();
    this.clearFsClockTimer();
    this.clearPendingSecondaryLoads();
    this.videoHistoryStack = [];
    this.videoHistoryDepth = 0;
    this.playedVideoHistory = [];
    this.related = [];
    this.comments = [];
    this.danmakus = [];
    this.dismissPickedDanmaku();
    this.dmHitBridge.setItems([]);
    this.streamBundle = null;
    this.panelData.clear();
    WatchProgressSync.clearLiveProgress();
    BiliDanmakuApi.clearSegmentCache();
    this.switchingVideoSession = false;
    this.restoredRelatedBvid = '';
    this.resetPreviewShotState(true);
    this.gestureHud.disposeTimers();
    this.vrCtrl.detach();
    this.colorHost.dispose();
    this.stopTripleCharge();
    this.stopCoinCharge();
    this.releaseSystemVolume();
    if (this.castUnsub !== null) {
      this.castUnsub();
      this.castUnsub = null;
    }
    AppStorage.setOrCreate('activeContinuePlay', undefined);
    if (!this.progressPersistedOnExit) {
      this.persistCurrentProgressNow();
    }
    SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    SafeArea.leavePlayerOrientationScope(this.playerOrientToken);
    if (!SafeArea.isPlayerOrientationManaged()) {
      HomeRcmdCache.onPlayerRouteExited();
    }
    if (this.isFullscreen) {
      void SafeArea.setFullscreenPlayer(false, false, false, true);
    } else {
      void SafeArea.releasePlayerPortraitLock();
    }
    SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
    void SafeArea.setScreenBrightness(-1);
    SafeArea.leaveWideGamut(this.wideGamutToken);
    SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
    if (this.avCtrl !== null) {
      const ctrlToRelease: AvPlayerController = this.avCtrl;
      this.avCtrl = null;
      ctrlToRelease.setPipStateListener(null);
      ctrlToRelease.silenceAndPauseNow(true);
      // 立即静音止播，将 AVPlayer 解绑事件/会话反激活等重型原生清理错峰 24ms 执行，避免返回列表首帧卡顿
      setTimeout(() => {
        void ctrlToRelease.release();
      }, 24);
    }
  }

  private clearHeroTimers(): void {
    this.sessionScope.cancelPagePrefix('hero.');
  }

  /** 将转场起始态与新挂载飞行图层在 0ms 内同步提交至渲染树，避免同帧 animateTo 合并起始/终态导致动画被跳过 */
  private flushStartFrame(applyStart: () => void): void {
    try {
      this.getUIContext().animateToImmediately({ duration: 0 }, applyStart);
    } catch (_e) {
      applyStart();
    }
  }

  private clearInPlaceSwitchTimer(): void {
    this.sessionScope.cancelPage('switch.inPlace');
  }

  private resetInPlaceSwitchAnim(): void {
    this.inPlaceSwitchSeq += 1;
    this.clearInPlaceSwitchTimer();
    Motion.endTransitionPriority('player_switch');
    this.inPlaceSwitchRunning = false;
    this.switchFlyActive = false;
    this.switchFlyCover = '';
    this.switchFlyScaleX = 1;
    this.switchFlyScaleY = 1;
    this.switchFlyTx = 0;
    this.switchFlyTy = 0;
    this.switchFlyRadius = 0;
    this.switchFlyOpacity = 1;
    this.switchOutCover = '';
    this.switchOutTx = 0;
    this.switchOutScale = 1;
    this.switchOutOpacity = 0;
    this.switchInStageScale = 1;
    this.switchInStageTx = 0;
    this.switchPanelTx = 0;
    this.switchPanelTy = 0;
    this.switchPanelOpacity = 1;
  }

  private finishInPlaceSwitchAnim(seq: number): void {
    if (seq !== this.inPlaceSwitchSeq) {
      return;
    }
    this.clearInPlaceSwitchTimer();
    this.inPlaceSwitchRunning = false;
    this.switchFlyActive = false;
    this.switchFlyCover = '';
    this.switchOutCover = '';
    this.switchOutTx = 0;
    this.switchOutScale = 1;
    this.switchOutOpacity = 0;
    this.switchInStageScale = 1;
    this.switchInStageTx = 0;
    this.switchPanelTx = 0;
    this.switchPanelTy = 0;
    this.switchPanelOpacity = 1;
    if (!this.pageDisposed && !this.popCommitted && !this.heroActive && !this.isTransitionAnimationBusy() &&
      (!this.heroDanmakuMounted || this.pendingDetailAfterHero !== null || this.secondaryDeferredForHero || this.pendingWideGamutAfterHero ||
        this.pendingRelatedAfterTransition !== null || this.pendingDanmakuSegAfterTransition !== null ||
        this.deferredPipSyncAfterTransition)) {
      this.sessionScope.schedulePage('hero.postSettle', 16, () => {
        this.flushPostHeroDeferredWork();
      });
    }
  }

  private computeHeroStageRect(winW: number, winH: number): HeroRectVp {
    const safeW: number = winW > 100 ? winW : 390;
    const safeH: number = winH > 100 ? winH : 844;
    if (this.isWideSplitLayout()) {
      const splitW: number = this.splitStageWidth();
      const boxH: number = Math.min(safeH, Math.max(120, Math.round(splitW * 9 / 16)));
      return {
        left: 0,
        top: Math.round((safeH - boxH) * 0.5),
        width: splitW,
        height: boxH
      };
    }
    const stageH: number = this.isVideoCollapsedActive()
      ? this.portraitStageHeight()
      : this.activePortraitStageHeight();
    return {
      left: 0,
      top: this.topInset,
      width: safeW,
      height: stageH > 60 ? stageH : Math.round(safeW * 9 / 16)
    };
  }

  private computeFlyerTransform(srcRect: HeroRectVp, srcRadiusVp: number, dstRect: HeroRectVp, forceContain: boolean = false): FlyerTransform {
    return playerComputeFlyerTransform(srcRect, srcRadiusVp, dstRect, forceContain);
  }

  private startForwardVideoSwitchAnim(prevCover: string, newCover: string, snap: HeroSourceSnapshot | null): void {
    this.resetInPlaceSwitchAnim();
    if (PrefsStore.settings().reduceMotion || this.pageDisposed) {
      return;
    }
    const seq: number = this.inPlaceSwitchSeq;
    const resolvedNew: string = newCover !== '' ? HomeRcmdCache.resolveCover(newCover) : '';
    const canFlyCover: boolean = snap !== null &&
      resolvedNew !== '' &&
      !this.isFullscreen &&
      !this.videoCollapsed &&
      !this.audioOnlyMode &&
      HeroTransition.isEnabled();

    this.inPlaceSwitchRunning = true;
    const durMs: number = HeroTransition.switchDuration(canFlyCover);
    const switchCurve: ICurve = HeroTransition.switchCurveFor();
    Motion.beginTransitionPriority('player_switch', durMs + 140);
    this.sessionScope.schedulePage('switch.inPlace', durMs + 110, () => {
      Motion.endTransitionPriority('player_switch');
      this.finishInPlaceSwitchAnim(seq);
    });

    if (canFlyCover && snap !== null) {
      const winW: number = this.rootBoxW > 100 ? this.rootBoxW : (this.winWidthVp > 100 ? this.winWidthVp : snap.winW);
      const winH: number = this.rootBoxH > 100 ? this.rootBoxH : (this.winHeightVp > 100 ? this.winHeightVp : snap.winH);
      const dstRect: HeroRectVp = this.computeHeroStageRect(winW, winH);
      const tf: FlyerTransform = this.computeFlyerTransform(snap.rect, snap.radiusVp, dstRect, false);
      this.flushStartFrame(() => {
        this.switchFlyCover = resolvedNew;
        this.switchFlyW = dstRect.width;
        this.switchFlyH = dstRect.height;
        this.switchFlyScaleX = tf.scaleX;
        this.switchFlyScaleY = tf.scaleY;
        this.switchFlyTx = tf.tx;
        this.switchFlyTy = tf.ty;
        this.switchFlyRadius = tf.radius;
        this.switchFlyFit = tf.fit;
        this.switchFlyOpacity = 1;
        this.switchFlyActive = true;
        if (prevCover !== '') {
          this.switchOutCover = prevCover;
          this.switchOutFit = this.stageCoverFit();
          this.switchOutTx = 0;
          this.switchOutScale = 1;
          this.switchOutOpacity = 1;
        }
        this.switchPanelTx = 0;
        this.switchPanelTy = 22;
        this.switchPanelOpacity = 0.08;
      });
      try {
        this.getUIContext().animateTo({
          duration: durMs,
          curve: switchCurve,
          expectedFrameRateRange: Motion.highPriorityFrameRate(),
          onFinish: () => {
            Motion.endTransitionPriority('player_switch');
            this.finishInPlaceSwitchAnim(seq);
          }
        }, () => {
          this.switchFlyScaleX = 1;
          this.switchFlyScaleY = 1;
          this.switchFlyTx = dstRect.left;
          this.switchFlyTy = dstRect.top;
          this.switchFlyRadius = 0;
          this.switchOutOpacity = 0;
          this.switchOutScale = 0.96;
          this.switchPanelTy = 0;
          this.switchPanelOpacity = 1;
        });
      } catch (_e) {
        Motion.endTransitionPriority('player_switch');
        this.finishInPlaceSwitchAnim(seq);
      }
      return;
    }

    this.flushStartFrame(() => {
      if (prevCover !== '' && !this.audioOnlyMode) {
        this.switchOutCover = prevCover;
        this.switchOutFit = this.stageCoverFit();
        this.switchOutTx = 0;
        this.switchOutScale = 1;
        this.switchOutOpacity = 1;
        this.switchInStageScale = 0.96;
        this.switchInStageTx = 18;
      }
      this.switchPanelTx = 26;
      this.switchPanelTy = 0;
      this.switchPanelOpacity = 0.12;
    });
    try {
      this.getUIContext().animateTo({
        duration: durMs,
        curve: switchCurve,
        expectedFrameRateRange: Motion.highPriorityFrameRate(),
        onFinish: () => {
          Motion.endTransitionPriority('player_switch');
          this.finishInPlaceSwitchAnim(seq);
        }
      }, () => {
        this.switchOutTx = -26;
        this.switchOutScale = 0.96;
        this.switchOutOpacity = 0;
        this.switchInStageScale = 1;
        this.switchInStageTx = 0;
        this.switchPanelTx = 0;
        this.switchPanelOpacity = 1;
      });
    } catch (_e) {
      Motion.endTransitionPriority('player_switch');
      this.finishInPlaceSwitchAnim(seq);
    }
  }

  private startBackVideoSwitchAnim(prevCover: string): void {
    this.resetInPlaceSwitchAnim();
    if (PrefsStore.settings().reduceMotion || this.pageDisposed) {
      return;
    }
    const seq: number = this.inPlaceSwitchSeq;
    const durMs: number = HeroTransition.switchDuration(false);
    this.inPlaceSwitchRunning = true;
    Motion.beginTransitionPriority('player_switch', durMs + 140);
    this.sessionScope.schedulePage('switch.inPlace', durMs + 110, () => {
      Motion.endTransitionPriority('player_switch');
      this.finishInPlaceSwitchAnim(seq);
    });

    this.flushStartFrame(() => {
      if (prevCover !== '' && !this.audioOnlyMode) {
        this.switchOutCover = prevCover;
        this.switchOutFit = this.stageCoverFit();
        this.switchOutTx = 0;
        this.switchOutScale = 1;
        this.switchOutOpacity = 1;
        this.switchInStageScale = 0.96;
        this.switchInStageTx = -18;
      }
      this.switchPanelTx = -26;
      this.switchPanelTy = 0;
      this.switchPanelOpacity = 0.12;
    });
    try {
      this.getUIContext().animateTo({
        duration: durMs,
        curve: HeroTransition.playerCloseCurveFor(),
        expectedFrameRateRange: Motion.highPriorityFrameRate(),
        onFinish: () => {
          Motion.endTransitionPriority('player_switch');
          this.finishInPlaceSwitchAnim(seq);
        }
      }, () => {
        this.switchOutTx = 36;
        this.switchOutScale = 0.94;
        this.switchOutOpacity = 0;
        this.switchInStageScale = 1;
        this.switchInStageTx = 0;
        this.switchPanelTx = 0;
        this.switchPanelOpacity = 1;
      });
    } catch (_e) {
      Motion.endTransitionPriority('player_switch');
      this.finishInPlaceSwitchAnim(seq);
    }
  }

  private releaseHeroPopSnap(): void {
    this.heroPopSnapSeq += 1;
    const old: image.PixelMap | null = this.heroPopSnap;
    this.heroPopSnap = null;
    if (old !== null) {
      try {
        void old.release().catch(() => {});
      } catch (_re) {
      }
    }
  }

  private resetHeroExitState(): void {
    this.clearHeroTimers();
    this.resetInPlaceSwitchAnim();
    this.clearPendingFullscreenTimers();
    this.clearOrientationTransitionTimer();
    this.releaseHeroPopSnap();
    this.exitingToMiniWindow = false;
    this.heroPopTargetPip = false;
    this.heroPopDeferTeardown = false;
    this.popCommitted = false;
    this.progressPersistedOnExit = false;
    this.heroPopFrozen = false;
    this.heroPopSnapOpacity = 1;
    this.heroFlyActive = false;
    this.heroFlyOpacity = 1;
    this.heroPageOpacity = 1;
    this.heroPageScale = 1;
    this.heroPageTy = 0;
    if (this.heroActive && !this.heroPushRunning) {
      this.settleHeroImmediate();
    } else if (!this.heroActive && !this.heroDanmakuMounted) {
      this.heroDanmakuMounted = true;
    }
  }

  private resolvedStageCover(): string {
    const raw: string = this.detail !== null && this.detail.cover !== '' ? this.detail.cover : this.param.cover;
    if (raw === '') {
      return '';
    }
    return HomeRcmdCache.resolveCover(raw);
  }

  private isLocalStageCover(): boolean {
    return this.resolvedStageCover().startsWith('file://');
  }

  private shouldHideVideoSurfaceForHero(): boolean {
    return this.heroPushSurfaceDeferred ||
      (this.heroPopFrozen && (this.audioOnlyMode || this.heroPopSnap !== null || this.resolvedStageCover() !== ''));
  }

  private recordCompletedProgressNow(): void {
    if (this.param.isLive === true || this.currentBvid === '' || PrefsStore.settings().incognitoMode) {
      return;
    }
    const detailDur: number = this.detail !== null && this.detail.duration > 0 ? this.detail.duration : 0;
    const durSec: number = this.durationMs > 0
      ? Math.max(1, Math.round(this.durationMs / 1000))
      : (detailDur > 0 ? detailDur : Math.max(1, Math.round(this.currentMs / 1000)));
    this.completedProgressKey = this.currentBvid + ':' + String(this.currentCid);
    WatchProgressSync.recordLocalProgress(this.currentBvid, this.currentCid, durSec, durSec, true, this.currentEpId);
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    AppStorage.setOrCreate('mineHistoryTick', Date.now());
    void BiliVideoApi.reportHeartbeat(this.currentBvid, this.currentCid, -1, durSec, this.currentTrackId).then(() => {
      AppStorage.setOrCreate('mineHistoryTick', Date.now());
    });
  }

  private applySessionPos(posMs: number, bumpDanmaku: boolean = false, sessionSeq: number = 0): void {
    const clean: number = posMs > 0 ? Math.floor(posMs) : 0;
    this.currentMs = clean;
    this.latestTimeUpdateMs = clean;
    this.latestTimeUpdateSessionSeq = sessionSeq > 0 ? sessionSeq : 0;
    this.dragPreviewMs = clean;
    this.isDraggingSlider = false;
    this.sliderBarTouchActive = false;
    this.sliderClickCommitted = false;
    this.dmHitBridge.setTimeMs(clean);
    if (this.viewPoints.length > 0) {
      this.syncActiveChapterIndex(clean);
    }
    this.lastHeartbeatSec = Math.floor(clean / 1000);
    if (bumpDanmaku) {
      this.danmakuSeekRev += 1;
    }
  }

  private persistCurrentProgressNow(): void {
    if (this.param.isLive === true || this.currentBvid === '' || this.switchingVideoSession || PrefsStore.settings().incognitoMode) {
      return;
    }
    const sessionKey: string = this.currentBvid + ':' + String(this.currentCid);
    if (this.completedProgressKey === sessionKey) {
      return;
    }
    const livePos: number = this.avCtrl !== null ? this.avCtrl.getCurrentPosMs() : 0;
    const latestSessionPos: number = this.latestTimeUpdateSessionSeq === this.videoSessionSeq ? this.latestTimeUpdateMs : 0;
    const bestMs: number = Math.max(this.currentMs, latestSessionPos, livePos);
    const durSec: number = this.durationMs > 0
      ? Math.floor(this.durationMs / 1000)
      : (this.detail !== null && this.detail.duration > 0 ? this.detail.duration : 0);
    if (bestMs >= 2000) {
      WatchProgressSync.recordLocalProgress(this.currentBvid, this.currentCid, bestMs / 1000, durSec, false, this.currentEpId);
      AppStorage.setOrCreate('mineAssetsTick', Date.now());
    }
    if (bestMs >= 1000) {
      const reportSec: number = isWatchProgressCompleted(bestMs / 1000, durSec, false) ? -1 : (bestMs / 1000);
      AppStorage.setOrCreate('mineHistoryTick', Date.now());
      void BiliVideoApi.reportHeartbeat(this.currentBvid, this.currentCid, reportSec, durSec, this.currentTrackId).then(() => {
        AppStorage.setOrCreate('mineHistoryTick', Date.now());
      });
    }
  }

  /** UI 播放态（含首帧前待播乐观态）：用于按钮图标与中央圆钮 0ms 即时响应，同时不提前撤掉封面防闪黑 */
  private isUiPlaying(): boolean {
    return this.isPlaying || this.playStartPending;
  }

  /**
   * 用户主动播放/暂停统一入口：
   * - 以 UI 当前所见态（或强制播放意图）驱动显式 play() / pause()，杜绝音频打断/恢复竞态导致的 UI 与原生状态反相（点播放反被暂停）；
   * - 当底层播放器无源或已失效导致 play() 返回 false 时，自动重载当前视频/番剧/直播会话恢复播放。
   */
  private handleUserPlayPause(forcePlay: boolean = false, silentPause: boolean = false): void {
    const wantPlay: boolean = forcePlay || !this.isUiPlaying();
    if (wantPlay) {
      const ctrl: AvPlayerController = this.ensureLiveAvCtrl();
      this.silentPausedByDoubleTap = false;
      if (this.videoCollapsed) {
        this.setVideoCollapsed(false, true);
      }
      this.pageActive = true;
      this.appBackgrounded = false;
      this.playError = '';
      if (ctrl.getState() === 'completed') {
        this.completedProgressKey = '';
      }
      const ok: boolean = ctrl.play();
      if (ok) {
        if (!this.isPlaying) {
          if (this.audioOnlyMode || this.firstFrameReady) {
            this.isPlaying = true;
            this.playStartPending = false;
          } else {
            // 首帧尚未上屏的视频会话：立即以 playStartPending 切换按钮与中央圆钮，保持封面直到首帧落屏防闪黑
            this.playStartPending = true;
          }
        }
        this.scheduleAutoHideControls();
      } else {
        this.playStartPending = false;
        if (this.detail !== null && this.detail.isBangumi === true) {
          void this.loadBangumiSession(this.detail.seasonId ?? (this.param.seasonId ?? 0), this.currentEpId, this.currentAid);
        } else if (this.currentBvid !== '') {
          void this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
        }
      }
    } else {
      this.cancelKeyboardRightHold(true);
      this.playStartPending = false;
      this.isPlaying = false;
      this.isBuffering = false;
      this.silentPausedByDoubleTap = silentPause;
      if (this.avCtrl !== null) {
        this.avCtrl.pause();
      }
      this.syncKeepScreenOnState(false);
      this.syncAutoSystemPiP();
    }
  }

  /** 双击画面与键盘播放/暂停快捷键（Space / K / 媒体键）共享的播放/暂停与静默控条策略 */
  private togglePlayPauseWithSilentPolicy(): void {
    const outcome: PlayPauseControlsOutcome = resolvePlayPauseControlsOutcome(
      this.isUiPlaying(),
      PrefsStore.settings().doubleTapSilentPause,
      this.controlsVisible
    );
    if (outcome.clearControlTimers) {
      this.clearHideTimer();
      this.clearFsControlsRevealTimer();
    }
    if (outcome.controlsAction === 'hide') {
      this.controlsVisible = false;
    }
    this.handleUserPlayPause(false, outcome.silentPause);
    if (outcome.controlsAction === 'show') {
      this.controlsVisible = true;
    }
    if (outcome.scheduleAutoHide) {
      this.scheduleAutoHideControls();
    }
  }

  private finishActiveHeroPushIfAny(): void {
    const doneFn: (() => void) | null = this.heroPushDoneFn;
    this.heroPushDoneFn = null;
    this.heroPushRunning = false;
    if (doneFn !== null) {
      try {
        doneFn();
      } catch (_e) {
      }
    }
  }

  private canHeroPopToMiniWindow(): boolean {
    return HeroTransition.isEnabled() && !this.isFullscreen;
  }

  private canHeroPopToCard(): boolean {
    if (this.heroSource === null || !HeroTransition.isEnabled() || this.isFullscreen ||
      this.videoCollapsed || this.switchedInPlace || this.enteringPip ||
      this.exitingToMiniWindow) {
      return false;
    }
    const curW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
    const curH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    if (Math.abs(curW - this.heroSource.winW) > 6 || Math.abs(curH - this.heroSource.winH) > 6) {
      return false;
    }
    return true;
  }

  private shouldSkipSyncSurfaceSnap(forPip: boolean): boolean {
    if (this.audioOnlyMode || !this.firstFrameReady) {
      return true;
    }
    // 返回列表卡片时有已解码封面底图即跳过同步回读，0ms 启动纯 GPU 归位且无缝落回列表封面
    if (!forPip && this.resolvedStageCover() !== '') {
      return true;
    }
    if (forPip || this.resolvedStageCover() === '') {
      return false;
    }
    return this.isHdrActive || (this.videoW * this.videoH) > (1280 * 720);
  }

  private activeDisplaySurfaceIdForSnap(): string {
    return (this.vrModeActive && this.vrDisplaySurfaceId !== '')
      ? this.vrDisplaySurfaceId
      : this.colorHost.snapDisplaySurfaceId(this.surfaceId);
  }

  private async captureCurrentVideoFrame(fromMoreSheet: boolean = false): Promise<void> {
    const snapSid: string = this.activeDisplaySurfaceIdForSnap();
    const fallbackSid: string = this.queryLiveSurfaceId();
    const primarySid: string = snapSid !== '' ? snapSid : fallbackSid;
    const liveMs: number = this.dmHitBridge.getTimeMs() > 0 ? this.dmHitBridge.getTimeMs() : this.currentMs;
    const frameTitle: string = this.detail !== null && this.detail.title !== '' ? this.detail.title : this.param.title;
    await VideoFrameCaptureHelper.runCaptureFlow({
      guard: {
        pageDisposed: this.pageDisposed,
        inFlight: this.capturingVideoFrame,
        audioOnlyMode: this.audioOnlyMode,
        dataSaverHold: this.dataSaverHold,
        cellularConfirmHold: this.cellularConfirmHold,
        firstFrameReady: this.firstFrameReady,
        surfaceId: primarySid
      },
      request: {
        surfaceId: primarySid,
        fallbackSurfaceId: fallbackSid,
        videoW: this.videoW,
        videoH: this.videoH,
        videoMirrored: this.videoMirrored,
        vrModeActive: this.vrModeActive,
        title: frameTitle,
        mediaId: this.currentBvid !== '' ? this.currentBvid : (this.currentAid > 0 ? ('av' + String(this.currentAid)) : ''),
        positionMs: liveMs
      },
      isPageDisposed: (): boolean => this.pageDisposed,
      setInFlight: (busy: boolean) => {
        this.capturingVideoFrame = busy;
      },
      onBeforeCapture: () => {
        this.dismissPickedDanmaku();
        this.fsFloatingPanel = '';
        this.layoutAdjustOpen = false;
        this.clearHideTimer();
      },
      emptyFrameMessage: this.isBuffering || !this.isPlaying
        ? '画面正在切换或缓冲中，请出帧后重试'
        : '截取当前视频帧失败，请稍后重试',
      emptyFrameIsInfo: true,
      dismissSheetBeforeSave: fromMoreSheet && this.moreSheetOpen,
      onDismissSheet: () => {
        this.moreSheetOpen = false;
      },
      scheduleDelayedSave: (delayMs: number, run: () => void) => {
        this.sessionScope.schedulePage('capture.sheetDismiss', delayMs, run);
      },
      onAfterComplete: () => {
        if (!this.pageDisposed && this.controlsVisible && this.isPlaying) {
          this.scheduleAutoHideControls();
        }
      }
    });
  }

  private prepareHeroPopVisualsSyncFallback(forPip: boolean = false): void {
    this.releaseHeroPopSnap();
    const snapSid: string = this.activeDisplaySurfaceIdForSnap();
    if (snapSid !== '' && this.firstFrameReady && !this.audioOnlyMode && !this.shouldSkipSyncSurfaceSnap(forPip)) {
      try {
        this.heroPopSnap = image.createPixelMapFromSurfaceSync(snapSid);
      } catch (_se) {
        this.heroPopSnap = null;
      }
    }
    this.heroPopSnapOpacity = 1;
    this.heroPopFrozen = true;
  }

  private async prepareHeroPopVisualsAsync(forPip: boolean = false): Promise<void> {
    this.releaseHeroPopSnap();
    const seq: number = this.heroPopSnapSeq;
    const snapSid: string = this.activeDisplaySurfaceIdForSnap();
    const hasCover: boolean = this.resolvedStageCover() !== '';
    // 返回列表卡片且已有封面底图时跳过耗时 40~70ms 的 Surface 纹理回读与降采样，零延迟启动退场动画
    const needSurfaceSnap: boolean = forPip || !hasCover;
    if (needSurfaceSnap && snapSid !== '' && this.firstFrameReady && !this.audioOnlyMode) {
      let settled: boolean = false;
      let timerId: number = -1;
      const deadlineMs: number = forPip ? 70 : 42;
      const snapPromise: Promise<image.PixelMap | null> = image.createPixelMapFromSurface(snapSid).then(async (pm: image.PixelMap): Promise<image.PixelMap | null> => {
        if (settled || seq !== this.heroPopSnapSeq || this.pageDisposed) {
          try {
            void pm.release().catch(() => {});
          } catch (_re) {
          }
          return null;
        }
        // 高分视频帧异步降采样至 <=720px，避免退场首帧同步上传 8~33MB 纹理造成掉帧
        try {
          const info: image.ImageInfo = pm.getImageInfoSync();
          const maxDim: number = Math.max(info.size.width, info.size.height);
          if (maxDim > 720) {
            const ratio: number = 720 / maxDim;
            await pm.scale(ratio, ratio);
          }
        } catch (_scErr) {
        }
        if (settled || seq !== this.heroPopSnapSeq || this.pageDisposed) {
          try {
            void pm.release().catch(() => {});
          } catch (_re2) {
          }
          return null;
        }
        return pm;
      }).catch((): image.PixelMap | null => null);

      const timeoutPromise: Promise<image.PixelMap | null> = new Promise<image.PixelMap | null>((resolve) => {
        timerId = setTimeout(() => {
          timerId = -1;
          resolve(null);
        }, deadlineMs);
      });

      const captured: image.PixelMap | null = await Promise.race([snapPromise, timeoutPromise]);
      settled = true;
      if (timerId >= 0) {
        clearTimeout(timerId);
        timerId = -1;
      }
      if (seq !== this.heroPopSnapSeq || this.pageDisposed) {
        if (captured !== null) {
          try {
            void captured.release().catch(() => {});
          } catch (_re3) {
          }
        }
        return;
      }
      this.heroPopSnap = captured;
    }
    this.heroPopSnapOpacity = 1;
    this.heroPopFrozen = true;
  }

  /**
   * 4 阶段分帧错峰提交转场后挂起的内容与系统 IPC，彻底避免转场落地瞬间单帧爆发式重建/解析导致掉帧：
   * - Stage 0（落地首帧）：仅同步轻量进度、HDR 广色域与键盘叶焦点；
   * - Stage 1（+32ms）：提交视频详情头（标题/UP 主/互动数）；
   * - Stage 2（+86ms）：挂载弹幕画布、提交相关推荐与首段弹幕合并；
   * - Stage 3（+150ms）：释放次要请求（评论/AI/空降）、挂载副面板预热与系统旋转/重力/PiP IPC。
   */
  private flushPostHeroDeferredWork(): void {
    if (this.pageDisposed || !this.pageActive || this.heroActive || this.isTransitionAnimationBusy()) {
      return;
    }
    const canProceed = (): boolean => !this.pageDisposed && this.pageActive && !this.popCommitted && !this.heroActive && !this.isTransitionAnimationBusy();

    // Stage 0：轻量瞬时同步（<1ms）
    const heroSyncPosMs: number = resolveDeferredTimeSyncMs(
      this.latestTimeUpdateMs,
      this.latestTimeUpdateSessionSeq,
      this.videoSessionSeq,
      this.currentMs,
      this.durationMs,
      this.isDraggingSlider,
      this.switchingVideoSession
    );
    if (heroSyncPosMs >= 0) {
      this.currentMs = heroSyncPosMs;
      if (this.viewPoints.length > 0) {
        this.syncActiveChapterIndex(heroSyncPosMs);
      }
    }
    if (this.pendingWideGamutAfterHero) {
      this.pendingWideGamutAfterHero = false;
      if (this.colorHost.wantWideGamut() && !this.appBackgrounded) {
        SafeArea.enterWideGamut(this.wideGamutToken);
      }
    }
    this.ensurePlayerKeyFocus();

    // Stage 1：独立一帧提交视频详情头，避免与 Surface 挂载挤在同一帧
    this.sessionScope.schedulePage('hero.postStage1', 32, () => {
      if (!canProceed()) {
        return;
      }
      const deferredDetail: VideoDetailModel | null = this.pendingDetailAfterHero;
      const deferredCid: number = this.pendingDetailCidAfterHero;
      const deferredSeq: number = this.pendingDetailSeqAfterHero;
      this.pendingDetailAfterHero = null;
      this.pendingDetailCidAfterHero = 0;
      this.pendingDetailSeqAfterHero = 0;
      if (deferredDetail !== null && deferredSeq === this.videoSessionSeq &&
        (deferredDetail.bvid === this.currentBvid ||
          (deferredDetail.aid > 0 && deferredDetail.aid === this.currentAid))) {
        this.applyLoadedDetail(deferredDetail, deferredCid);
      }
    });

    // Stage 2：错峰挂载弹幕画布、相关推荐卡片与首段弹幕归并
    this.sessionScope.schedulePage('hero.postStage2', 86, () => {
      if (!canProceed()) {
        return;
      }
      if (!this.heroDanmakuMounted) {
        this.heroDanmakuMounted = true;
      }
      const deferredRelated: VideoCardItem[] | null = this.pendingRelatedAfterTransition;
      const deferredRelBvid: string = this.pendingRelatedBvidAfterTransition;
      const deferredRelSeq: number = this.pendingRelatedSeqAfterTransition;
      const skipRelEnterAnim: boolean = this.pendingRelatedSkipEnterAnim;
      this.pendingRelatedAfterTransition = null;
      this.pendingRelatedBvidAfterTransition = '';
      this.pendingRelatedSeqAfterTransition = 0;
      this.pendingRelatedSkipEnterAnim = false;
      if (deferredRelated !== null && deferredRelSeq === this.videoSessionSeq && deferredRelBvid === this.currentBvid) {
        this.related = deferredRelated;
        if (deferredRelated.length > 0 && !this.isFullscreen) {
          if (skipRelEnterAnim) {
            this.sessionScope.cancelSession('session.relatedEnter');
            this.relatedEntered = true;
          } else {
            this.triggerRelatedEnterAnim(72);
          }
        }
      }
      const deferredDm: DanmakuItem[] | null = this.pendingDanmakuSegAfterTransition;
      const deferredDmCid: number = this.pendingDanmakuCidAfterTransition;
      this.pendingDanmakuSegAfterTransition = null;
      this.pendingDanmakuCidAfterTransition = 0;
      if (deferredDm !== null && deferredDm.length > 0 && deferredDmCid === this.currentCid) {
        const merged: DanmakuItem[] = this.mergeDanmakuItems(this.danmakus, deferredDm);
        this.danmakus = merged;
        this.dmHitBridge.setItems(merged);
        this.tryBuildLocalHighEnergy();
      }
    });

    // Stage 3：错峰挂载非首屏副面板、释放次要请求与窗口/传感器/PiP 系统 IPC
    this.sessionScope.schedulePage('hero.postStage3', 150, () => {
      if (!canProceed()) {
        return;
      }
      if (!this.heroPanelPreloadReady) {
        this.heroPanelPreloadReady = true;
      }
      if (this.secondaryDeferredForHero) {
        this.secondaryDeferredForHero = false;
        this.flushPendingSecondaryLoads();
      }
      if (this.deferredPostPushShownSync) {
        this.deferredPostPushShownSync = false;
        const cfgSync: AppSettings = PrefsStore.settings();
        if (!this.isFullscreen) {
          void SafeArea.syncPlayerAutoRotatePolicy(cfgSync.autoRotatePlayer, this.isFullscreen, this.isPortraitVideo());
        }
        this.syncGravitySensorWatch();
        this.syncAutoSystemPiP();
        this.syncKeepScreenOnState(true);
        this.ensurePlayerKeyFocus();
      }
      if (this.deferredPipSyncAfterTransition) {
        this.deferredPipSyncAfterTransition = false;
        this.syncAutoSystemPiP();
      }
      this.ensureDeferredPlayerServices();
    });
  }

  private stageCoverFit(): ImageFit {
    const w: number = this.rootBoxW > 100 ? this.rootBoxW : (this.winWidthVp > 100 ? this.winWidthVp : 390);
    const h: number = this.activePortraitStageHeight();
    if (this.heroPopTargetPip) {
      return ImageFit.Contain;
    }
    if (this.isPortraitSplitLayout() || this.isPortraitStageExpandedActive()) {
      return ImageFit.Contain;
    }
    if (this.heroSource !== null && this.param.isBangumi !== true) {
      if (this.isWideSplitLayout() && this.heroActive) {
        return ImageFit.Cover;
      }
      const sr: HeroRectVp = this.heroSource.rect;
      if (sr.width > sr.height * 1.08 && h > 0 && (w / h) <= 2.08) {
        return ImageFit.Cover;
      }
    }
    return ImageFit.Contain;
  }

  private settleHeroImmediate(): void {
    this.clearHeroTimers();
    this.heroPushRunning = false;
    this.heroPushDoneFn = null;
    this.heroActive = false;
    this.heroPushSurfaceDeferred = false;
    this.heroFlyActive = false;
    this.heroFlyScaleX = 1;
    this.heroFlyScaleY = 1;
    this.heroFlyTx = 0;
    this.heroFlyTy = 0;
    this.heroFlyRadius = 0;
    this.heroFlyOpacity = 1;
    this.heroScrimAlpha = 0;
    this.heroPageScale = 1;
    this.heroPageTy = 0;
    this.heroPageOpacity = 1;
    this.heroOverlayOpacity = 1;
    if (!this.pageDisposed && !this.popCommitted && !this.isTransitionAnimationBusy() &&
      (!this.heroDanmakuMounted || !this.heroPanelPreloadReady ||
        this.deferredPostPushShownSync || this.pendingDetailAfterHero !== null || this.secondaryDeferredForHero ||
        this.pendingWideGamutAfterHero || this.pendingRelatedAfterTransition !== null ||
        this.pendingDanmakuSegAfterTransition !== null || this.deferredPipSyncAfterTransition ||
        resolveDeferredTimeSyncMs(
          this.latestTimeUpdateMs,
          this.latestTimeUpdateSessionSeq,
          this.videoSessionSeq,
          this.currentMs,
          this.durationMs,
          this.isDraggingSlider,
          this.switchingVideoSession
        ) >= 0)) {
      this.sessionScope.schedulePage('hero.postSettle', 24, () => {
        this.flushPostHeroDeferredWork();
      });
    }
  }

  private armHeroPushIfAvailable(): void {
    this.heroPopFrozen = false;
    this.heroPopSnapOpacity = 1;
    this.heroPopTargetPip = false;
    this.heroPopDeferTeardown = false;
    this.exitingToMiniWindow = false;
    this.popCommitted = false;
    this.heroPushSurfaceDeferred = false;
    this.heroDanmakuMounted = true;
    this.heroPanelPreloadReady = true;
    this.heroFlyActive = false;
    if (this.adoptedFromInAppPip || this.isFullscreen || !HeroTransition.isEnabled()) {
      HeroTransition.clearPendingPlayerSource();
      return;
    }
    const matchKey: string = HeroTransition.playerMatchKey(
      this.currentBvid,
      this.param.roomId,
      this.param.seasonId,
      this.currentEpId
    );
    const snap: HeroSourceSnapshot | null = HeroTransition.consumePendingPlayerSource(matchKey);
    if (snap === null) {
      DiagLog.record('HERO', 'player_arm miss key=' + matchKey);
      return;
    }
    this.heroSource = snap;
    const winW: number = this.winWidthVp > 100 ? this.winWidthVp : snap.winW;
    const winH: number = this.winHeightVp > 100 ? this.winHeightVp : snap.winH;
    const dstRect: HeroRectVp = this.computeHeroStageRect(winW, winH);
    const startTf: FlyerTransform = this.computeFlyerTransform(snap.rect, snap.radiusVp, dstRect, this.param.isBangumi === true);
    this.heroFlyCover = this.resolvedStageCover();
    this.heroFlyW = dstRect.width;
    this.heroFlyH = dstRect.height;
    this.heroFlyScaleX = startTf.scaleX;
    this.heroFlyScaleY = startTf.scaleY;
    this.heroFlyTx = startTf.tx;
    this.heroFlyTy = startTf.ty;
    this.heroFlyRadius = startTf.radius;
    this.heroFlyFit = startTf.fit;
    this.heroFlyOpacity = 1;
    this.heroFlyActive = true;
    this.heroScrimAlpha = 0;
    this.heroPageScale = 0.96;
    this.heroPageTy = 24;
    this.heroPageOpacity = 0;
    this.heroOverlayOpacity = 0;
    this.heroPushStarted = false;
    this.heroPushRunning = false;
    this.heroPushSurfaceDeferred = true;
    this.heroDanmakuMounted = false;
    this.heroPanelPreloadReady = false;
    this.heroActive = true;

    // 立即在 aboutToAppear 预注册 HeroHandler，彻底消除连续快速开关视频时 customNavContentTransition 抢先于 onReady 导致的失效
    const handler: HeroPlayerHandler = this.ensureHeroHandler();
    HeroTransition.registerPendingPlayer(handler);
    DiagLog.record('HERO', 'player_arm ok key=' + matchKey + ' split=' + (this.isWideSplitLayout() ? '1' : '0'));

    this.clearHeroTimers();
    this.sessionScope.schedulePage('hero.guard', 460, () => {
      if (!this.heroPushStarted && this.heroActive) {
        DiagLog.record('HERO', 'player_guard settle key=' + matchKey);
        this.settleHeroImmediate();
      }
    });
  }

  private ensureHeroHandler(): HeroPlayerHandler {
    if (this.heroHandlerObj !== null) {
      return this.heroHandlerObj;
    }
    const handler: HeroPlayerHandler = {
      canPush: (): boolean => {
        return this.heroSource !== null &&
          HeroTransition.isEnabled() &&
          !this.isFullscreen &&
          !this.adoptedFromInAppPip &&
          !this.heroPushStarted;
      },
      runPush: (proxy: NavigationTransitionProxy): void => {
        this.heroPushStarted = true;
        this.heroPushRunning = true;
        this.clearHeroTimers();
        const winW: number = this.rootBoxW > 100 ? this.rootBoxW : (this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW());
        const winH: number = this.rootBoxH > 100 ? this.rootBoxH : (this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH());
        const dstRect: HeroRectVp = this.computeHeroStageRect(winW, winH);
        this.heroActive = true;
        this.heroFlyActive = true;
        DiagLog.record('HERO', 'player_push start');

        let finished: boolean = false;
        const done = (): void => {
          if (finished || this.heroPushDoneFn !== done) {
            return;
          }
          finished = true;
          this.heroPushDoneFn = null;
          HeroTransition.endNavTransition(done);
          this.settleHeroImmediate();
          DiagLog.record('HERO', 'player_push done');
          try {
            proxy.finishTransition();
          } catch (_e) {
          }
        };
        this.heroPushDoneFn = done;
        HeroTransition.beginNavTransition('push', done);

        const pushDurMs: number = HeroTransition.playerOpenDuration();
        const pageRevealDurMs: number = Math.max(85, Math.round(pushDurMs * 0.78));
        const pageRevealDelayMs: number = Math.max(12, Math.round(pushDurMs * 0.12));
        this.sessionScope.schedulePage('hero.fallback', pushDurMs + 240, () => {
          done();
        });

        try {
          // 合并为 2 组 120Hz 高优先级纯 GPU 非线性变速动画（零布局宽高重排，优雅/均衡/快速三档同步变速）
          this.getUIContext().animateTo({
            duration: pushDurMs,
            curve: HeroTransition.playerOpenCurveFor(),
            expectedFrameRateRange: Motion.highPriorityFrameRate(),
            onFinish: () => {
              done();
            }
          }, () => {
            this.heroFlyScaleX = 1;
            this.heroFlyScaleY = 1;
            this.heroFlyTx = dstRect.left;
            this.heroFlyTy = dstRect.top;
            this.heroFlyRadius = 0;
            this.heroScrimAlpha = this.themeDark ? 0.40 : 0.24;
          });
          this.getUIContext().animateTo({
            duration: pageRevealDurMs,
            delay: pageRevealDelayMs,
            curve: Motion.smoothDecelFor(),
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.heroPageOpacity = 1;
            this.heroPageScale = 1;
            this.heroPageTy = 0;
            this.heroOverlayOpacity = 1;
          });
        } catch (_e) {
          done();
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
        if (this.heroPopTargetPip) {
          return this.canHeroPopToMiniWindow();
        }
        return this.canHeroPopToCard();
      },
      runPop: (proxy: NavigationTransitionProxy): void => {
        if (this.heroPushRunning) {
          this.finishActiveHeroPushIfAny();
        }
        this.clearHeroTimers();
        this.resetInPlaceSwitchAnim();
        const toPip: boolean = this.heroPopTargetPip;
        if (!this.heroPopFrozen) {
          this.prepareHeroPopVisualsSyncFallback(toPip);
        }
        DiagLog.record('HERO', 'player_pop start pip=' + (toPip ? '1' : '0'));
        let finished: boolean = false;
        const done = (): void => {
          if (finished || this.heroPopDoneFn !== done) {
            return;
          }
          finished = true;
          this.heroPopDoneFn = null;
          HeroTransition.endNavTransition(done);
          this.clearHeroTimers();
          if (toPip) {
            InAppPipManager.revealFromHero();
          }
          DiagLog.record('HERO', 'player_pop done');
          try {
            proxy.finishTransition();
          } catch (_e) {
          }
        };
        this.heroPopDoneFn = done;
        HeroTransition.beginNavTransition('pop', done);

        let winW: number = this.rootBoxW > 100 ? this.rootBoxW : (this.winWidthVp > 100 ? this.winWidthVp : 390);
        let winH: number = this.rootBoxH > 100 ? this.rootBoxH : (this.winHeightVp > 100 ? this.winHeightVp : 844);
        let targetRect: HeroRectVp;
        let targetRadius: number;

        if (toPip) {
          const pipWinW: number = this.winWidthVp > 100 ? this.winWidthVp : winW;
          const pipWinH: number = this.winHeightVp > 100 ? this.winHeightVp : winH;
          targetRect = InAppPipManager.predictTargetRect(
            pipWinW,
            pipWinH,
            this.topInset,
            this.bottomInset,
            this.videoW,
            this.videoH
          );
          targetRadius = InAppPipManager.CARD_RADIUS_VP;
        } else {
          const snap: HeroSourceSnapshot | null = this.heroSource;
          if (snap === null) {
            done();
            return;
          }
          winW = this.rootBoxW > 100 ? this.rootBoxW : (this.winWidthVp > 100 ? this.winWidthVp : snap.winW);
          winH = this.rootBoxH > 100 ? this.rootBoxH : (this.winHeightVp > 100 ? this.winHeightVp : snap.winH);
          const liveRect: HeroRectVp | null = HeroTransition.measureRectById(this.getUIContext(), snap.nodeId, true);
          targetRect = liveRect !== null ? liveRect : snap.rect;
          targetRadius = snap.radiusVp;
        }

        const startRect: HeroRectVp = this.computeHeroStageRect(winW, winH);
        const endTf: FlyerTransform = this.computeFlyerTransform(targetRect, targetRadius, startRect, toPip || this.param.isBangumi === true);

        this.flushStartFrame(() => {
          this.heroFlyCover = this.resolvedStageCover();
          this.heroFlyW = startRect.width;
          this.heroFlyH = startRect.height;
          this.heroFlyScaleX = 1;
          this.heroFlyScaleY = 1;
          this.heroFlyTx = startRect.left;
          this.heroFlyTy = startRect.top;
          this.heroFlyRadius = 0;
          this.heroFlyFit = endTf.fit;
          this.heroFlyOpacity = 1;
          this.heroFlyActive = true;
          this.heroScrimAlpha = this.themeDark ? 0.36 : 0.22;
          this.heroPageScale = 1;
          this.heroPageTy = 0;
          this.heroPageOpacity = 1;
          this.heroOverlayOpacity = 1;
          this.heroActive = true;
        });

        const closeDurMs: number = HeroTransition.playerCloseDuration(toPip);
        const pageExitDurMs: number = Math.max(60, Math.round(closeDurMs * 0.48));
        const flyTailDurMs: number = Math.max(36, Math.round(closeDurMs * 0.20));
        this.sessionScope.schedulePage('hero.fallback', closeDurMs + 180, () => {
          done();
        });

        if (toPip) {
          this.sessionScope.schedulePage('hero.pipReveal', Math.max(80, closeDurMs - 55), () => {
            InAppPipManager.revealFromHero();
          });
        }

        try {
          // 120Hz 高优先级纯 GPU 非线性变速归位（驱动独立封面图层 scale/translate 与主体层淡出，零布局重排）
          this.getUIContext().animateTo({
            duration: closeDurMs,
            curve: HeroTransition.playerCloseCurveFor(),
            expectedFrameRateRange: Motion.highPriorityFrameRate(),
            onFinish: () => {
              done();
            }
          }, () => {
            this.heroFlyScaleX = endTf.scaleX;
            this.heroFlyScaleY = endTf.scaleY;
            this.heroFlyTx = endTf.tx;
            this.heroFlyTy = endTf.ty;
            this.heroFlyRadius = endTf.radius;
            this.heroScrimAlpha = 0;
          });
          this.getUIContext().animateTo({
            duration: pageExitDurMs,
            curve: Motion.smoothDecelFor(),
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.heroPageOpacity = 0;
            this.heroPageTy = 18;
            this.heroPageScale = 0.97;
            this.heroOverlayOpacity = 0;
          });
          this.getUIContext().animateTo({
            duration: flyTailDurMs,
            delay: Math.max(0, closeDurMs - flyTailDurMs),
            curve: Motion.std,
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.heroFlyOpacity = 0;
          });
        } catch (_e) {
          done();
        }
      },
      onPopEnded: (ok?: boolean): void => {
        if (this.heroPopDoneFn !== null) {
          HeroTransition.endNavTransition(this.heroPopDoneFn);
          this.heroPopDoneFn = null;
        }
        this.clearHeroTimers();
        if (this.heroPopTargetPip) {
          InAppPipManager.revealFromHero();
        }
        // 若自定义退场被系统取消或新 push 打断且当前页仍在栈顶，恢复可见态避免白黑卡死
        if (ok === false && this.isStillTopDestination() && !this.pageDisposed) {
          this.resetHeroExitState();
          return;
        }
        // 保持透明退场态直至 NavDestination 销毁，避免退场末帧闪回全屏
        this.heroPageOpacity = 0;
        this.heroFlyOpacity = 0;
        // 立即释放被延迟的状态栏反色/旋转作用域/Hero 注册与底层播放器，避免系统缓存未立即 aboutToDisappear 时后台流持续占用或二次重入卡死
        this.cleanupDeferredHeroPopSideEffects();
      }
    };
    this.heroHandlerObj = handler;
    return handler;
  }

  private queryLiveSurfaceId(): string {
    if (this.vrModeActive) {
      return this.vrVideoSurfaceId;
    }
    if (!this.colorHost.isDirect()) {
      return this.colorHost.effectiveSurfaceId('');
    }
    let liveSid: string = this.surfaceId;
    try {
      const queried: string = this.xController.getXComponentSurfaceId();
      if (queried !== '') {
        liveSid = queried;
        this.surfaceId = queried;
      }
    } catch (_se) {
    }
    return liveSid;
  }

  /** 确保底层 AvPlayerController 处于可用态且已绑定最新 XComponent Surface（彻底杜绝复用页/取消退场后 avCtrl.disposed 卡死黑屏） */
  private ensureLiveAvCtrl(): AvPlayerController {
    if (this.avCtrl !== null && !this.avCtrl.isDisposed()) {
      const liveSidNow: string = this.queryLiveSurfaceId();
      if (liveSidNow !== '') {
        this.avCtrl.updateSurface(liveSidNow);
      }
      return this.avCtrl;
    }
    if (this.avCtrl !== null) {
      const deadCtrl: AvPlayerController = this.avCtrl;
      this.avCtrl = null;
      deadCtrl.setPipStateListener(null);
      void deadCtrl.release();
    }
    const fresh: AvPlayerController = new AvPlayerController(this.buildPlayerCallbacks());
    if (this.param.isLive !== true) {
      fresh.setLooping(this.playLoopMode === 'single');
      if (this.playbackSpeed !== 1.0) {
        fresh.setSpeed(this.playbackSpeed);
      }
    }
    this.avCtrl = fresh;
    const liveSid: string = this.queryLiveSurfaceId();
    if (liveSid !== '') {
      void fresh.init(liveSid);
    } else {
      void fresh.ensureCreated();
    }
    this.bindAvPipStateListener();
    return fresh;
  }

  private cleanupDeferredHeroPopSideEffects(): void {
    this.releaseHeroPopSnap();
    if (!this.popCommitted) {
      return;
    }
    if (this.avCtrl !== null) {
      void this.avCtrl.teardownStandbyPiP();
    }
    if (this.navDestId !== '' || this.heroHandlerObj !== null) {
      HeroTransition.unregisterPlayer(this.navDestId, this.heroHandlerObj);
    }
    // 非画中画退场落定后立即释放底层播放器与后台长时任务，防止系统缓存 NavDestination 延迟 aboutToDisappear 导致分片下载/后台保活泄漏
    if (!this.exitingToMiniWindow && !this.heroPopTargetPip && this.avCtrl !== null) {
      const ctrlToRelease: AvPlayerController = this.avCtrl;
      this.avCtrl = null;
      ctrlToRelease.setPipStateListener(null);
      ctrlToRelease.silenceAndPauseNow(true);
      void ctrlToRelease.release();
    }
    SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    SafeArea.leavePlayerOrientationScope(this.playerOrientToken);
    if (!SafeArea.isPlayerOrientationManaged()) {
      HomeRcmdCache.onPlayerRouteExited();
    }
    if (this.isFullscreen) {
      void SafeArea.setFullscreenPlayer(false, false, false, true);
    } else {
      void SafeArea.releasePlayerPortraitLock();
    }
    SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
    SafeArea.leaveWideGamut(this.wideGamutToken);
    SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
  }

  private onParamPropChange(): void {
    if (this.pageDisposed) {
      return;
    }
    this.reconcileReusedRouteParam(this.param);
  }

  private resolveCurrentNavRouteParam(): PlayerRouteParam | null {
    const candidates: PlayerRouteParam[] = [];
    // 1. 优先读取实时栈顶 'player' 路由参数：鸿蒙 Navigation 复用旧 NavDestination 时 navDestCtx.pathInfo 可能尚未同步刷新
    try {
      const names: string[] = this.stack.getAllPathName();
      if (names.length > 0) {
        const topIdx: number = names.length - 1;
        if (names[topIdx] === 'player') {
          this.ownStackIndex = topIdx;
          const topRaw: Object | undefined = this.stack.getParamByIndex(topIdx) as Object | undefined;
          if (topRaw !== undefined && topRaw !== null) {
            candidates.push(topRaw as PlayerRouteParam);
          }
        }
      }
    } catch (_te) {
    }
    // 2. NavDestinationContext 携带的最新 pathInfo.param
    try {
      if (this.navDestCtx !== null && this.navDestCtx.pathInfo !== undefined &&
        this.navDestCtx.pathInfo.param !== undefined && this.navDestCtx.pathInfo.param !== null) {
        candidates.push(this.navDestCtx.pathInfo.param as PlayerRouteParam);
      }
    } catch (_e) {
    }
    // 3. 按当前索引兜底回查
    if (this.ownStackIndex >= 0) {
      try {
        const raw: Object | undefined = this.stack.getParamByIndex(this.ownStackIndex) as Object | undefined;
        if (raw !== undefined && raw !== null) {
          candidates.push(raw as PlayerRouteParam);
        }
      } catch (_e2) {
      }
    }
    if (candidates.length === 0) {
      return null;
    }
    let best: PlayerRouteParam = candidates[0];
    let bestTok: number = best.routeToken !== undefined ? best.routeToken : 0;
    for (let i = 1; i < candidates.length; i++) {
      const cand: PlayerRouteParam = candidates[i];
      const tok: number = cand.routeToken !== undefined ? cand.routeToken : 0;
      if (tok > bestTok) {
        best = cand;
        bestTok = tok;
      }
    }
    return best;
  }

  private checkRouteParamMismatchOnShow(): boolean {
    const latest: PlayerRouteParam | null = this.resolveCurrentNavRouteParam();
    if (latest === null) {
      return false;
    }
    return this.reconcileReusedRouteParam(latest);
  }

  /**
   * 兜底防护：若鸿蒙 Navigation 在极端场景下复用了已退栈/缓存的旧 PlayerPage 实例并注入新路由参数，
   * 立即清空旧视频/番剧/直播会话与 Hero 残留态，按新参数重新初始化、重绑 XComponent Surface 并加载目标内容。
   */
  private reconcileReusedRouteParam(incoming: PlayerRouteParam | null | undefined): boolean {
    if (incoming === null || incoming === undefined || incoming.isLive === true || this.pageDisposed) {
      return false;
    }
    const nextSig: string = playerRouteSignature(incoming);
    if (nextSig === '') {
      return false;
    }
    const nextTok: number = incoming.routeToken !== undefined ? incoming.routeToken : 0;
    if (nextTok > 0 && nextTok === this.boundRouteToken) {
      return false;
    }
    if (nextTok === 0 && nextSig === this.boundRouteSig) {
      return false;
    }
    this.boundRouteSig = nextSig;
    this.boundRouteToken = nextTok;
    this.param = incoming;
    this.stopTripleCharge();
    this.stopCoinCharge();
    this.coinSheetOpen = false;
    this.actionBarSheetOpen = false;
    this.panelFsOpacity = this.isFullscreen ? 0 : 1;
    this.resetHeroExitState();
    this.heroDanmakuMounted = true;
    this.heroPushStarted = false;
    this.heroSource = null;
    if (this.navDestId !== '') {
      this.registerHeroHandlers(this.navDestId);
    }
    this.switchedInPlace = false;
    this.videoHistoryStack = [];
    this.videoHistoryDepth = 0;
    this.playedVideoHistory = [];
    this.switchingVideoSession = false;
    this.restoredRelatedBvid = '';
    this.suppressStoryAutoRedirect = incoming.forcePlayerPage === true;
    this.fromStoryLandscapeFs = incoming.fromStoryLandscapeFs === true;
    this.pendingPopToStoryOnPortrait = false;
    this.sessionFsOrientOverride = incoming.startLandscapeFullscreen === true ? 'landscape' : 'none';
    this.userOverrodeAspectInVideo = false;
    this.pageActive = true;
    this.appBackgrounded = false;
    this.enteringPip = false;
    this.openingInAppPip = false;
    this.adoptedFromInAppPip = false;
    this.restoredPipSnapshot = null;
    this.playerV2MetaLoadedCid = 0;
    this.resumeOnNavReturn = false;
    this.reopenSubSheetOnReturn = false;
    this.videoCollapsed = false;
    this.videoCollapsedKeepWhilePlaying = false;
    this.resetPortraitExpandState(false);
    const cfgRoute: AppSettings = PrefsStore.settings();
    if (incoming.forceVideoMode === true) {
      PrefsStore.saveRememberedAudioOnlyMode(false);
    }
    this.audioOnlyMode = playerResolveInitialAudioOnlyMode(
      false,
      incoming.forceVideoMode === true || incoming.startLandscapeFullscreen === true,
      cfgRoute.rememberAudioOnlyMode,
      PrefsStore.loadRememberedAudioOnlyMode()
    );
    this.clearPendingSecondaryLoads();
    this.resetPreviewShotState(true);
    this.commentCtrl.invalidateAllScopes();
    if (this.avCtrl === null || this.avCtrl.isDisposed()) {
      this.ensureLiveAvCtrl();
    } else {
      this.avCtrl.abortCurrentLoad();
      this.avCtrl.silenceAndPauseNow(false);
      const liveSidRebind: string = this.queryLiveSurfaceId();
      if (liveSidRebind !== '') {
        this.avCtrl.updateSurface(liveSidRebind);
      }
    }

    const cfg: AppSettings = PrefsStore.settings();
    this.completedProgressKey = '';
    this.sessionAppliedResumeMs = 0;
    this.suppressCloudResume = false;
    this.currentBvid = incoming.bvid !== ''
      ? incoming.bvid
      : (incoming.aid > 0 ? avToBv(incoming.aid) : '');
    this.currentAid = incoming.aid > 0 ? Math.floor(incoming.aid) : bvToAv(this.currentBvid);
    this.currentCid = PlayPreloadCache.resolveKnownCid(this.currentBvid, incoming.cid);
    this.currentEpId = incoming.epId !== undefined ? incoming.epId : 0;
    this.activeLocalFilePath = '';
    this.activeOfflineQualityLabel = '';
    this.activeOfflineSubtitleCues = [];
    this.sessionPreferOffline = shouldSkipNetworkWarmupForRoute(incoming);
    this.sessionExplicitLocalPath = incoming.localFilePath !== undefined ? incoming.localFilePath.trim() : '';
    this.durationMs = incoming.duration > 0 ? incoming.duration * 1000 : 0;
    this.hasPlayerDuration = false;
    this.applySessionPos(0, true);
    this.dmHitBridge.setItems([]);
    this.danmakus = [];
    this.firstFrameReady = false;
    this.playStartPending = false;
    this.isPlaying = false;
    this.isBuffering = true;
    this.playError = '';
    this.controlsVisible = true;
    this.silentPausedByDoubleTap = false;
    this.detail = null;
    this.related = [];
    this.streamBundle = null;
    this.portraitQualityBeforeFs = 0;
    this.sessionScope.cancelPage('fs.deferredQuality');
    this.liked = false;
    this.coined = false;
    this.coinedCount = 0;
    this.coinCountDelta = 0;
    this.faved = false;
    this.watchLater = false;
    this.likePending = false;
    this.coinPending = false;
    this.triplePending = false;
    this.watchLaterPending = false;
    this.resetSeasonSubscribeState();
    this.likeCount = 0;
    this.shareCount = 0;
    this.onlineTotal = '';
    this.videoTags = [];
    this.videoBgmTracks = [];
    this.bgmLoadedCid = 0;
    this.bgmSheetOpen = false;
    this.staffSheetOpen = false;
    this.staffFollowPendingMids.clear();
    this.staffFollowPendingRev += 1;
    this.viewPoints = [];
    this.hasOfficialViewPoints = false;
    this.chapterRatios = [];
    this.activeChapterIdx = -1;
    this.ownerFollowed = false;
    this.clearOwnerCardStats();
    this.resetCommentStateForSwitch(true);
    this.resetSubtitleAndAiContext();
    this.descExpanded = cfg.defaultExpandDesc;
    this.prefetchedBvid = '';
    this.prefetchedCid = 0;
    this.prefetchedDetailTask = null;
    this.prefetchedStreamTask = null;
    this.prefetchedMp4Task = null;
    this.prefetchedBangumiEntry = null;
    this.prefetchedBangumiTask = null;
    if (incoming.playlist !== undefined && incoming.playlist.length > 0) {
      this.playlistItems = incoming.playlist.slice();
      this.playlistIdx = incoming.playlistIndex !== undefined ? incoming.playlistIndex : 0;
    } else {
      this.playlistItems = [];
      this.playlistIdx = 0;
    }
    const hasCommentJump: boolean = incoming.commentJump !== undefined;
    if (incoming.commentJump !== undefined) {
      this.pendingCommentJump = incoming.commentJump;
      this.highlightMainRpid = incoming.commentJump.rootId !== ''
        ? incoming.commentJump.rootId
        : incoming.commentJump.targetRpid;
    } else {
      this.pendingCommentJump = null;
      this.highlightMainRpid = '';
      this.highlightSubRpid = '';
    }
    this.panelTabs = buildPlayerPanelTabs(cfg, incoming.isBangumi === true);
    this.syncCommentTabLabel();
    let initialTab: string = hasCommentJump
      ? 'comments'
      : ((incoming.initialTab !== undefined && incoming.initialTab !== '') ? incoming.initialTab : cfg.defaultVideoTab);
    let foundInitial: boolean = false;
    for (let i = 0; i < this.panelTabs.length; i++) {
      if (this.panelTabs[i].id === initialTab) {
        foundInitial = true;
        break;
      }
    }
    this.activeTab = foundInitial ? initialTab : 'intro';
    const nextTabIdx: number = this.panelTabIndexOf(this.activeTab);
    this.panelSwiperInitIdx = nextTabIdx;
    try {
      this.panelSwiperCtrl.changeIndex(nextTabIdx, false);
    } catch (_swErr) {
    }
    if (incoming.videoWidth !== undefined && incoming.videoWidth > 0 &&
      incoming.videoHeight !== undefined && incoming.videoHeight > 0) {
      this.videoW = incoming.videoWidth;
      this.videoH = incoming.videoHeight;
    } else {
      this.videoW = 16;
      this.videoH = 9;
    }
    this.aspectMode = this.resolveDefaultAspectMode(this.isPortraitVideo());
    this.scrollIntroToTop();
    this.scrollRelatedTabToTop();
    this.scheduleAutoHideControls();
    if (incoming.fromInAppPip === true) {
      const reuseKey: string = InAppPipManager.makeMediaKey(
        this.currentBvid, this.currentCid, incoming.roomId ?? 0, this.currentEpId
      );
      if (this.adoptInAppPipHandoff(reuseKey, true, cfg, true)) {
        this.bindAvPipStateListener();
      }
    }
    DiagLog.record('NAV', 'player_reuse_rebind bv=' + this.currentBvid + ' tok=' + String(nextTok));

    if (!shouldSkipNetworkWarmupForRoute(incoming) && incoming.isBangumi === true && ((incoming.seasonId ?? 0) > 0 || (incoming.epId ?? 0) > 0)) {
      void this.loadBangumiSession(incoming.seasonId ?? 0, incoming.epId ?? 0);
    } else if (this.currentBvid !== '' || this.sessionExplicitLocalPath !== '') {
      void this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
    }
    return true;
  }

  private registerHeroHandlers(destId: string): void {
    HeroTransition.registerPlayer(destId, this.ensureHeroHandler());
  }

  private syncHdrDisplayState(active: boolean): void {
    const curIsUnsupportedDv: boolean = isDolbyVisionQuality(this.currentQuality) &&
      !SafeArea.isDisplayDolbyVisionSupported();
    const allowBoost: boolean = active && !curIsUnsupportedDv &&
      (PrefsStore.settings().hdrPlayEnabled || isHdrQuality(this.currentQuality));
    this.isHdrActive = allowBoost;
    this.syncColorDisplayState();
  }

  private syncColorDisplayState(): void {
    const outcome: ColorStageSyncOutcome = this.colorHost.syncPlan({
      rawMode: PrefsStore.settings().sdrFullColorMode,
      nativeHdrActive: this.isHdrActive,
      vrActive: this.vrModeActive,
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
    if (outcome.plan.wantWideGamut && this.pageActive && !this.appBackgrounded) {
      if (this.isTransitionAnimationBusy()) {
        this.pendingWideGamutAfterHero = true;
        return;
      }
      this.pendingWideGamutAfterHero = false;
      SafeArea.enterWideGamut(this.wideGamutToken);
    } else {
      this.pendingWideGamutAfterHero = false;
      SafeArea.leaveWideGamut(this.wideGamutToken);
    }
  }

  private handleColorPipelineFallback(kind: 'vpe', runtimeError: boolean): void {
    if (this.pageDisposed) {
      return;
    }
    this.colorHost.markFailed(kind);
    DiagLog.record('COLOR', 'player fallback kind=' + kind + ' rt=' + (runtimeError ? '1' : '0'));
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
    this.syncColorDisplayState();
    Toast.playerInfo(formatSdrColorApplyToast(normalized, this.colorPlan.effectiveMode, this.isHdrActive));
  }

  private hasTrackForQuality(qn: number): boolean {
    if (this.streamBundle === null) {
      return false;
    }
    for (let i = 0; i < this.streamBundle.dashVideos.length; i++) {
      if (this.streamBundle.dashVideos[i].id === qn) {
        return true;
      }
    }
    return false;
  }

  private tryDowngradeQualityOnStutter(): void {
    if (this.activeLocalFilePath !== '') {
      return;
    }
    if (isDolbyVisionQuality(this.currentQuality)) {
      if (this.currentBvid !== '') {
        const cfg: AppSettings = PrefsStore.settings();
        const nextQn: number = (cfg.hdrPlayEnabled && SafeArea.isDisplayHdrSupported() && this.hasTrackForQuality(125))
          ? 125
          : 120;
        Toast.playerInfo('检测到连续卡顿，已自动降至 ' + qualityLabelOf(nextQn));
        void this.switchQuality(nextQn);
      }
      return;
    }
    const ladder: number[] = SafeArea.isDisplayDolbyVisionSupported()
      ? [127, 126, 125, 120, 116, 112, 80, 64, 32, 16]
      : [127, 125, 120, 116, 112, 80, 64, 32, 16];
    let nextQn: number = 0;
    for (let i = 0; i < ladder.length; i++) {
      if (ladder[i] < this.currentQuality) {
        nextQn = ladder[i];
        break;
      }
    }
    if (nextQn > 0 && this.currentBvid !== '') {
      Toast.playerInfo('检测到连续卡顿，已自动降至 ' + qualityLabelOf(nextQn));
      void this.switchQuality(nextQn);
    }
  }

  private async refreshActiveStreamForRecovery(resumeMs: number): Promise<boolean> {
    if (!this.isPlaybackPermitted() || this.avCtrl === null) {
      return false;
    }
    if (this.activeLocalFilePath !== '' && VideoGalleryHelper.isLocalVideoReady(this.activeLocalFilePath)) {
      const latestLocalPos: number = this.currentMs > 0 ? this.currentMs : resumeMs;
      await this.avCtrl.loadDirectUrl(this.activeLocalFilePath, latestLocalPos, !this.avCtrl.isUserPaused(), true, this.audioOnlyMode);
      return true;
    }
    const sessionSeq: number = this.videoSessionSeq;
    const ctrl: AvPlayerController = this.avCtrl;
    const targetQn: number = this.currentQuality > 0 ? this.currentQuality : 80;

    const bvid: string = this.currentBvid;
    const cid: number = this.currentCid;
    const isBangumi: boolean = (this.detail !== null && this.detail.isBangumi === true) ||
      (this.detail === null && !this.switchedInPlace && this.param.isBangumi === true);
    const epId: number = this.currentEpId > 0 ? this.currentEpId : (this.param.epId ?? 0);
    if (!isBangumi && (bvid === '' || cid <= 0)) {
      return false;
    }

    let freshStream: PlayStreamBundle | null = null;
    if (isBangumi && (epId > 0 || cid > 0)) {
      freshStream = await BiliVideoApi.fetchBangumiPlayUrl(epId, cid, targetQn);
    } else {
      freshStream = await BiliVideoApi.fetchPlayUrl(bvid, cid, targetQn);
    }
    if (!this.isPlaybackPermitted() || sessionSeq !== this.videoSessionSeq || this.avCtrl !== ctrl) {
      return false;
    }
    const latestPos: number = this.currentMs > 0 ? this.currentMs : resumeMs;
    const wantAutoPlay: boolean = !ctrl.isUserPaused();
    if (freshStream !== null && (freshStream.dashVideos.length > 0 || freshStream.durlFallbackUrl !== '')) {
      this.streamBundle = freshStream;
      const fallbackQn: number = Math.min(targetQn, 64);
      const mp4Resolver = (!isBangumi && bvid !== '' && cid > 0)
        ? (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(bvid, cid, fallbackQn)
        : undefined;
      await ctrl.playBundle(
        freshStream,
        targetQn,
        freshStream.durlFallbackUrl,
        latestPos,
        wantAutoPlay,
        this.audioOnlyMode,
        false,
        false,
        mp4Resolver,
        true,
        true
      );
      return true;
    }
    if (!isBangumi && bvid !== '' && cid > 0) {
      const freshMp4: string = await BiliVideoApi.fetchDirectMp4Url(bvid, cid, Math.min(targetQn, 64));
      if (this.isPlaybackPermitted() && sessionSeq === this.videoSessionSeq && this.avCtrl === ctrl && freshMp4 !== '') {
        await ctrl.loadDirectUrl(freshMp4, latestPos, wantAutoPlay, true);
        return true;
      }
    }
    return false;
  }

  private startTripleCharge(holdMs: number = 1350): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可长按一键三连');
      return;
    }
    const safeHoldMs: number = Number.isFinite(holdMs) && holdMs >= 300 ? Math.round(holdMs) : 1350;
    this.stopTripleCharge();
    this.tripleCharging = true;
    const hapticsOn: boolean = PrefsStore.settings().tripleHoldHaptics;
    if (hapticsOn) {
      Haptics.tick();
      this.sessionScope.scheduleSessionInterval('session.tripleHoldTick', 130, () => {
        if (this.tripleCharging) {
          Haptics.tick();
        }
      });
    }
    this.sessionScope.scheduleSession('session.tripleHold', safeHoldMs, () => {
      this.stopTripleCharge();
      this.handleTriple();
    });
  }

  private stopTripleCharge(): void {
    this.tripleCharging = false;
    this.sessionScope.cancelSession('session.tripleHoldTick');
    this.sessionScope.cancelSession('session.tripleHold');
  }

  private maxCoinAllowedForCurrentVideo(): number {
    return (this.detail !== null && this.detail.copyright === 2) ? 1 : 2;
  }

  private openCoinSheet(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可投币');
      return;
    }
    if (this.param.isLive === true) {
      return;
    }
    Haptics.tap();
    this.coinSheetOpen = true;
  }

  private startCoinCharge(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可投币');
      return;
    }
    if (this.coinPending || this.triplePending || this.param.isLive === true) {
      return;
    }
    const maxAllowed: number = this.maxCoinAllowedForCurrentVideo();
    if (this.coinedCount >= maxAllowed) {
      Haptics.soft();
      Toast.info('该视频已投满硬币啦');
      return;
    }
    this.stopCoinCharge();
    this.coinCharging = true;
    Haptics.tick();
    this.sessionScope.scheduleSessionInterval('session.coinHoldTick', 130, () => {
      if (this.coinCharging) {
        Haptics.tick();
      }
    });
    this.sessionScope.scheduleSession('session.coinHold', 550, () => {
      this.stopCoinCharge();
      Haptics.long();
      this.handleCoin(1, true);
    });
  }

  private stopCoinCharge(): void {
    this.coinCharging = false;
    this.sessionScope.cancelSession('session.coinHoldTick');
    this.sessionScope.cancelSession('session.coinHold');
  }

  /** 组装当前多端布局几何快照（所有尺寸判断委托 `PlayerLayoutGeometry` 纯函数，由单测锁死多端不回归） */
  private layoutVp(): PlayerViewport {
    return {
      winW: this.winWidthVp,
      winH: this.winHeightVp,
      stageW: this.stageW,
      stageH: this.stageH,
      panelWinW: this.panelMetrics.winW,
      panelWinH: this.panelMetrics.winH,
      topInset: this.topInset,
      isFullscreen: this.isFullscreen,
      isLive: this.param.isLive === true,
      videoW: this.videoW,
      videoH: this.videoH,
      largeScreen: SafeArea.isLargeScreenFormFactor(),
      wideSplitRatio: this.playerWideSplitRatio,
      portraitSplitRatio: this.portraitSplitRatio,
      dragStageWidthVp: this.splitDragStageW,
      portraitStageExpanded: this.portraitStageExpanded,
      portraitStageDragHeightVp: this.portraitExpandDragH,
      portraitStageExpandEnabled: this.portraitVideoPullExpand,
      audioOnlyMode: this.audioOnlyMode,
      bottomDualPanel: this.panelMetrics.bottomDual
    };
  }

  private onWideSplitRatioChange(): void {
    if (this.pageDisposed || this.isFullscreen || !this.isWideSplitLayout()) {
      return;
    }
    const nextW: number = this.effectiveStageW();
    if (Math.abs(nextW - this.stageW) >= 1) {
      this.stageW = nextW;
    }
    this.refreshPanelMetrics(false);
    this.clampVideoPan();
  }

  private commitSplitResize(finalRatio: number, snappedToDefault: boolean): void {
    const isPortraitSplit: boolean = this.isPortraitSplitLayout();
    this.splitDragStageW = -1;
    if (isPortraitSplit) {
      this.portraitSplitRatio = snappedToDefault ? 0 : finalRatio;
    } else {
      const nextRatio: number = snappedToDefault ? 0 : normalizeWideSplitRatio(finalRatio);
      this.playerWideSplitRatio = nextRatio;
      const cfg: AppSettings = PrefsStore.settings();
      if (cfg.playerWideSplitRatio !== nextRatio) {
        cfg.playerWideSplitRatio = nextRatio;
        PrefsStore.saveSettings(cfg);
      }
    }
    const nextW: number = this.effectiveStageW();
    if (Math.abs(nextW - this.stageW) >= 1) {
      this.stageW = nextW;
    }
    this.refreshPanelMetrics(false);
    this.clampVideoPan();
  }

  private resetSplitResizeToDefault(): void {
    Haptics.soft();
    this.splitDragStageW = -1;
    if (this.isPortraitSplitLayout()) {
      this.portraitSplitRatio = 0;
    } else {
      this.playerWideSplitRatio = 0;
      const cfg: AppSettings = PrefsStore.settings();
      if (cfg.playerWideSplitRatio !== 0) {
        cfg.playerWideSplitRatio = 0;
        PrefsStore.saveSettings(cfg);
      }
    }
    const nextW: number = this.effectiveStageW();
    if (Math.abs(nextW - this.stageW) >= 1) {
      this.stageW = nextW;
    }
    this.refreshPanelMetrics(false);
    this.clampVideoPan();
    Toast.playerInfo('已恢复默认分栏比例');
  }

  private onSplitDragResizeSettingChange(): void {
    if (this.playerSplitDragResizeOn) {
      return;
    }
    let changed: boolean = false;
    if (this.splitDragStageW > 0) {
      this.splitDragStageW = -1;
      changed = true;
    }
    if (this.dualDragLeftW > 0) {
      this.dualDragLeftW = -1;
      changed = true;
    }
    if (changed && !this.pageDisposed && !this.isFullscreen) {
      const nextW: number = this.effectiveStageW();
      if (Math.abs(nextW - this.stageW) >= 1) {
        this.stageW = nextW;
      }
      this.refreshPanelMetrics(false);
      this.clampVideoPan();
    }
  }

  private onDualSplitRatioChange(): void {
    if (this.dualDragLeftW > 0) { this.dualDragLeftW = -1; }
  }

  private commitDualSplitResize(finalRatio: number, snappedToDefault: boolean): void {
    this.dualDragLeftW = -1;
    this.playerDualSplitRatio = persistDualSplitRatioPref(finalRatio, snappedToDefault, false);
  }

  private resetDualSplitResizeToDefault(): void {
    this.dualDragLeftW = -1;
    this.playerDualSplitRatio = persistDualSplitRatioPref(0, true, true);
  }

  private onPortraitPullExpandSettingChange(): void {
    if (!this.portraitVideoPullExpand && (this.portraitStageExpanded || this.portraitExpandDragging || this.portraitExpandDragH > 0)) {
      this.resetPortraitExpandState(true);
    }
  }

  /** 同步计算当前舞台逻辑宽度（直接锚定实时窗口尺寸，避免横竖屏旋转首帧沿用滞后的 onAreaChange 旧值） */
  private effectiveStageW(): number {
    return geoEffectiveStageW(this.layoutVp());
  }

  /** 同步计算当前舞台逻辑高度（与 Flex 舞台尺寸表达式严格对齐，消除旋转首帧及短屏评论态 XComponent 越界裁切） */
  private effectiveStageH(): number {
    return geoEffectiveStageH(this.layoutVp());
  }

  private renderVideoBox(): VideoRenderBox {
    return computeVideoRenderBox(this.effectiveStageW(), this.effectiveStageH(), this.videoW, this.videoH, this.aspectMode);
  }

  private isVideoZoomed(): boolean {
    return playerIsVideoZoomed(this.videoScale);
  }

  private clampVideoPan(scale: number = this.videoScale): void {
    const box: VideoRenderBox = this.renderVideoBox();
    const next: VideoPanPoint = playerClampVideoPan(
      this.videoPanX,
      this.videoPanY,
      box.w,
      box.h,
      this.effectiveStageW(),
      this.effectiveStageH(),
      scale
    );
    if (next.x !== this.videoPanX) {
      this.videoPanX = next.x;
    }
    if (next.y !== this.videoPanY) {
      this.videoPanY = next.y;
    }
  }

  private scalePresetLabel(preset: number): string { return playerScalePresetLabel(preset); }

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
      this.effectiveStageH()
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
      Toast.playerInfo('已缩放至 ' + this.scalePresetLabel(res.scale) + '，可单指拖动平移');
    }
    this.gestureHud.showZoomHud(900);
  }

  private resetVideoZoom(flashHud: boolean = false): void {
    this.isPinching = false;
    this.isZoomInteracting = false;
    this.videoScale = 1.0;
    this.videoPanX = 0;
    this.videoPanY = 0;
    if (flashHud) {
      this.gestureHud.showZoomHud(700);
    } else {
      this.gestureHud.hideZoomHudNow();
    }
  }

  private restoreLockedPlaybackSpeed(): void {
    this.kbdRightCtrl.absorbAsHandled();
    this.sessionScope.cancelSession('kbd.rightHold');
    this.gestureHud.clearSpeedLockState();
    this.playbackSpeed = this.speedBeforeBoost;
    this.dmHitBridge.setPlaybackSpeed(this.speedBeforeBoost);
    if (this.avCtrl !== null) {
      this.avCtrl.setSpeed(this.speedBeforeBoost);
    }
    Toast.playerInfo('已恢复 ' + this.speedBeforeBoost + 'x 倍速');
    this.ensurePlayerKeyFocus(20);
  }

  private cancelDragForPinch(): void {
    this.cancelKeyboardRightHold(true);
    this.sliderBarTouchActive = false;
    this.sliderClickCommitted = false;
    if (this.isDraggingSlider) {
      this.isDraggingSlider = false;
      if (this.controlsVisible && this.isPlaying) {
        this.scheduleAutoHideControls();
      }
    }
    this.fsSwipeAlreadyTriggered = false;
    this.fsSwipePendingAction = 'none';
    if (this.dragMode === 'portrait_expand') {
      this.cancelPortraitExpandDrag();
    }
    this.dragMode = '';
    this.brightHaptics.reset();
    this.seekHaptics.reset();
    this.volState.resetGestureHaptics();
    this.gestureHud.resetTransientOverlays();
    if (this.volPanel.mounted) {
      if (this.canKeepVolPanelWarm(true)) {
        this.clearVolPanelSyncTimers();
      } else {
        this.unmountVolPanel();
      }
    }
    if (this.longPressBoosting && !this.gestureHud.keyboardSpeedBoosting) {
      const keepLocked: boolean = this.isSwipeUnlockActiveInLongPress();
      this.longPressBoosting = false;
      this.gestureHud.clearLongPressActiveFlags();
      if (keepLocked) {
        const cfg: AppSettings = PrefsStore.settings();
        const hintMode: SpeedLockHintMode = normalizeSpeedLockHintMode(cfg.speedLockHintMode, cfg.speedLockPillAutoHide);
        this.gestureHud.speedLockedBySlide = true;
        this.gestureHud.speedLockPillVisible = hintMode === 'pill_keep';
        if (this.avCtrl !== null) {
          this.avCtrl.setLongPressBoostActive(false);
        }
      } else {
        this.gestureHud.clearSpeedLockState();
        this.playbackSpeed = this.speedBeforeBoost;
        this.dmHitBridge.setPlaybackSpeed(this.speedBeforeBoost);
        if (this.avCtrl !== null) {
          this.avCtrl.setLongPressBoostActive(false);
          this.avCtrl.setSpeed(this.speedBeforeBoost);
        }
      }
      const liveMs: number = this.dmHitBridge.getTimeMs();
      if (liveMs > 0 && !this.isDraggingSlider) {
        this.currentMs = liveMs;
      }
    }
  }

  /** 统一清理中断/切后台/旋转/切视频残留的瞬态手势锁标志，杜绝偶发拖屏失效 */
  private resetTransientGestureState(): void {
    this.stopTripleCharge();
    this.stopCoinCharge();
    this.cancelDragForPinch();
    if (this.isPinching) {
      this.isPinching = false;
      this.isZoomInteracting = false;
      this.clampVideoPan();
      this.gestureHud.scheduleHideZoomHud();
    } else if (this.isZoomInteracting) {
      this.isZoomInteracting = false;
    }
    this.panDownValid = false;
    if (this.splitDragStageW > 0) {
      this.splitDragStageW = -1;
      this.refreshPanelMetrics(false);
    }
    if (this.dualDragLeftW > 0) { this.dualDragLeftW = -1; }
    if (this.portraitExpandDragging || this.portraitExpandDragH > 0 || this.portraitExpandTracker.isDragging()) {
      this.cancelPortraitExpandDrag();
    }
    this.commentTextSelecting = false;
    resetPlayerCommentSubReplyTapGuard(this.commentSubTapGuard);
  }

  private resolvePanStartPoint(e: GestureEvent, curStageW: number, curStageH: number): number[] {
    if (this.panDownValid && Number.isFinite(this.panDownX) && Number.isFinite(this.panDownY)) {
      return [this.panDownX, this.panDownY];
    }
    if (e.fingerList !== undefined) {
      for (let i = 0; i < e.fingerList.length; i++) {
        const f: FingerInfo | undefined = e.fingerList[i];
        if (f !== undefined && Number.isFinite(f.localX) && Number.isFinite(f.localY)) {
          return [f.localX, f.localY];
        }
      }
    }
    return [curStageW * 0.5, curStageH * 0.5];
  }

  private beginDirectionalPanMode(
    startX: number,
    startY: number,
    offsetX: number,
    offsetY: number,
    curStageW: number,
    curStageH: number,
    allowPending: boolean
  ): void {
    const cfg: AppSettings = PrefsStore.settings();
    const intent: string = playerClassifyPanIntent({
      startX,
      startY,
      offsetX,
      offsetY,
      stageW: curStageW,
      stageH: curStageH,
      allowPending,
      isLive: this.param.isLive === true,
      durationMs: this.durationMs,
      slideSeekOn: cfg.slideSeekOn,
      centerSwipeFullscreen: cfg.centerSwipeFullscreen,
      allowCenterSwipeDownToPortrait: cfg.landscapeFsSwipeDownPortrait && this.isFullscreen &&
        (this.isLandscapeFullscreen() ? this.canSwitchFsOrientationNow() : this.isPortraitFullscreen()),
      allowCenterSwipeDownPortraitExpand: this.canCenterVideoSwipeExpandPortraitStage(),
      verticalGestureMode: cfg.verticalGestureMode,
      smartGripInvertActive: cfg.smartGripOn && cfg.smartGripInvertVert,
      smartGripThumbLeft: SmartGrip.isLeft(this.smartGripOn, this.smartGripSide),
      leftSlideBrightness: cfg.leftSlideBrightness,
      rightSlideVolume: cfg.rightSlideVolume
    });

    if (intent === 'seek') {
      this.dragMode = 'seek';
      this.seekPanStartOffsetX = offsetX;
      this.isDraggingSlider = true;
      const startPos: number = (this.latestTimeUpdateSessionSeq === this.videoSessionSeq && this.latestTimeUpdateMs >= 0)
        ? Math.max(0, Math.min(this.durationMs > 0 ? this.durationMs : this.latestTimeUpdateMs, this.latestTimeUpdateMs))
        : this.currentMs;
      this.gestureStartMs = startPos;
      this.dragPreviewMs = startPos;
      this.seekHaptics.begin(
        startPos,
        this.durationMs,
        playerResolveSlideSeekSpanMs(this.durationMs, cfg.slideSeekRange)
      );
      this.syncDragPreviewFrame(this.dragPreviewMs);
      return;
    }
    if (intent === 'fullscreen') {
      this.dragMode = 'fullscreen';
      return;
    }
    if (intent === 'portrait_expand') {
      this.dragMode = 'portrait_expand';
      this.dismissPickedDanmaku();
      const startH: number = this.activePortraitStageHeight();
      this.portraitExpandTracker.beginVideoStageDrag(startH, offsetY);
      this.portraitExpandDragging = true;
      this.portraitExpandDragH = startH;
      return;
    }
    if (intent === 'brightness') {
      this.dragMode = 'brightness';
      if (!this.hasCustomBrightness) {
        this.brightnessVal = Math.max(
          BRIGHTNESS_HAPTIC_MIN,
          Math.min(BRIGHTNESS_HAPTIC_MAX, SafeArea.getScreenBrightness(0.5))
        );
      }
      this.gestureStartBright = this.brightnessVal;
      this.brightPanStartOffsetY = offsetY;
      this.brightHaptics.begin(this.brightnessVal);
      this.gestureHud.setBrightnessHud(this.brightnessVal);
      return;
    }
    if (intent === 'volume') {
      this.dragMode = 'volume';
      this.clearVolPanelSyncTimers();
      if (!this.volState.sysVolReady) {
        this.initSystemVolume();
      }
      const curVol: number = this.volState.sysVolReady ? this.readFreshSystemVolume() : 0;
      const startStep: number = this.volState.beginGesture(curVol, offsetY);
      if (this.volState.sysVolReady) {
        const wasMounted: boolean = this.mountVolPanelAt(startStep);
        if (!wasMounted || !this.volState.panelConfirmedReady) {
          this.scheduleVolPanelVerifySync(100);
        }
      }
      this.gestureHud.setVolumeHud(this.volState.volStartRatio);
      return;
    }
    this.dragMode = intent;
  }

  private finishPinchZoom(): void {
    if (!this.isPinching) {
      return;
    }
    this.isPinching = false;
    this.isZoomInteracting = false;
    this.lastPinchEndMs = Date.now();
    const box: VideoRenderBox = this.renderVideoBox();
    const res: VideoPinchFinishResult = playerFinishPinchZoom(
      this.videoScale,
      this.videoPanX,
      this.videoPanY,
      box.w,
      box.h,
      this.effectiveStageW(),
      this.effectiveStageH()
    );
    if (res.shouldTickHaptic) {
      Haptics.tick();
    }
    this.videoScale = res.scale;
    this.videoPanX = res.panX;
    this.videoPanY = res.panY;
    this.gestureHud.scheduleHideZoomHud();
  }

  private isPortraitVideo(): boolean {
    return geoIsPortraitVideo(this.videoW, this.videoH);
  }

  private isPortraitFullscreen(): boolean {
    return geoIsPortraitFullscreen(this.layoutVp());
  }

  private isLandscapeFullscreen(): boolean {
    return geoIsLandscapeFullscreen(this.layoutVp());
  }

  private isWideSplitViewportForPortrait(): boolean {
    return geoIsWideSplitViewportForPortrait(this.layoutVp());
  }

  private isPortraitSplitLayout(): boolean {
    return geoIsPortraitSplitLayout(this.layoutVp());
  }

  private isWideSplitLayout(): boolean {
    return geoIsWideSplitLayout(this.layoutVp());
  }

  /**
   * 折叠屏/大屏展开态视频下方双栏布局（左简介与推荐、右评论区）：
   * - 统一读取冻结快照 `panelMetrics`，全屏与旋转期间零变更，彻底杜绝隐藏保活子树在旋转首帧触发重排或重建。
   */
  private isBottomDualColumnPanel(): boolean {
    return this.panelMetrics.bottomDual;
  }

  private bottomDualLeftWidth(): number {
    return geoBottomDualLeftWidth(this.panelMetrics.winW, this.playerDualSplitRatio, this.dualDragLeftW);
  }

  private bottomDualRightWidth(): number {
    return geoBottomDualRightWidth(this.panelMetrics.winW, this.playerDualSplitRatio, this.dualDragLeftW);
  }

  private dualSplitAreaTop(): number {
    return geoBottomDualAreaTop(this.layoutVp(), this.videoCollapsed);
  }

  private dualSplitAreaHeight(): number {
    return geoBottomDualAreaHeight(this.layoutVp(), this.videoCollapsed);
  }

  private dualSplitHandleTopSafe(): number {
    return this.isPlayerPanelImmersiveActive()
      ? this.playerPanelHeaderHeight()
      : ((this.isCompactPanelHeight() || this.isShortCommentViewport()) ? 40 : 48);
  }

  private isCompactDualLeft(): boolean {
    return this.bottomDualLeftWidth() < 360;
  }

  private isCompactDualRight(): boolean {
    return this.bottomDualRightWidth() < 360;
  }

  private showDualRightDanmakuLabel(): boolean {
    return geoShowDualRightDanmakuLabel(this.dualRightTabDisplay.length, this.bottomDualRightWidth());
  }

  private shouldUseCompactDualRightTabs(): boolean {
    return geoShouldUseCompactDualRightTabs(this.dualRightTabDisplay.length, this.bottomDualRightWidth());
  }

  private shouldScrollDualRightTabs(): boolean {
    return this.isCompactDualRight() || this.dualRightTabDisplay.length >= 2;
  }

  private singlePanelAvailWidth(): number {
    return this.panelMetrics.singleAvailW;
  }

  private shouldUseCompactPanelTabs(): boolean {
    return geoShouldUseCompactPanelTabs(this.isCompactSplitPanel(), this.panelTabDisplay.length, this.singlePanelAvailWidth());
  }

  private shouldCollapseSinglePanelDanmakuLabel(): boolean {
    return geoShouldCollapseSinglePanelDanmakuLabel(
      this.isCompactSplitPanel(),
      this.panelTabDisplay.length,
      this.singlePanelAvailWidth()
    );
  }

  private shouldScrollSinglePanelTabs(): boolean {
    return this.isCompactSplitPanel() || this.panelTabDisplay.length >= 3;
  }

  private isFabAnchoredLeft(): boolean {
    return !this.isBottomDualColumnPanel() && this.isGripLeft();
  }

  private splitStageWidth(): number {
    return geoSplitStageWidth(this.layoutVp());
  }

  private isCompactSplitPanel(): boolean {
    return this.panelMetrics.compactSplit;
  }

  private estimatedPortraitPanelHeight(): number {
    return geoEstimatedPortraitPanelHeight(this.layoutVp());
  }

  /** 下半区信息面板高度局促（小折叠 1:1 外屏 / 半高分屏等）：收起悬浮大圆钮并允许评论区头部随列表滚动，避免遮挡与零可视区 */
  private isCompactPanelHeight(): boolean {
    return this.panelMetrics.compactHeight;
  }

  /** 竖屏下半区评论可视高度偏紧张（Pura X / Mate X / 半高分屏）：仅微调密度与间距，严禁压缩上方视频画幅 */
  private isShortCommentViewport(): boolean {
    return this.panelMetrics.shortPanel;
  }

  /** 评论排序与快捷操作栏：折叠屏下方双栏右栏吸顶（#221），单栏竖屏/短外屏/左右分栏随正文滚动（#237） */
  private shouldUseScrollableCommentSortBar(): boolean {
    return this.panelMetrics.scrollableSortBar;
  }

  private relatedGridCols(): number {
    return this.panelMetrics.relatedCols;
  }

  private portraitStageHeight(): number {
    return geoPortraitStageHeight(this.winWidthVp, this.winHeightVp, this.topInset);
  }

  private isVideoCollapsedActive(): boolean {
    return geoIsVideoCollapsedActive(this.layoutVp(), this.videoCollapsed);
  }

  /**
   * 仅当视频处于明确静止态（主动暂停、播放完成、省流/移动网络拦截、关闭自动起播后的已就绪态或加载失败），
   * 且不在首次起播加载、切集或缓冲续播过渡期时，才允许上滑评论区自动收起视频。
   */
  private isVideoIdleForCommentCollapse(): boolean {
    if (this.isPlaying || this.isBuffering || this.switchingVideoSession) {
      return false;
    }
    if (this.avCtrl !== null && this.avCtrl.isActivelyPlayingOrResuming()) {
      return false;
    }
    if (this.dataSaverHold || this.cellularConfirmHold || this.playError !== '') {
      return true;
    }
    const st: string = this.avCtrl !== null ? this.avCtrl.getState() : '';
    return st === 'paused' || st === 'completed' || st === 'stopped' || st === 'prepared';
  }

  private canCollapseVideoForComments(): boolean {
    const commentsVisible: boolean = this.isBottomDualColumnPanel()
      ? this.effectiveDualRightTab() === 'comments'
      : this.activeTab === 'comments';
    return !this.isFullscreen &&
      !this.isWideSplitLayout() &&
      !this.portraitStageExpanded &&
      !this.portraitExpandDragging &&
      !this.portraitExpandTracker.isInCommentCollapseCooldown(Date.now()) &&
      !this.heroActive &&
      !this.heroPushRunning &&
      !(this.subSheetOpen && !this.subSheetDismissing) &&
      this.param.isLive !== true &&
      commentsVisible &&
      this.isVideoIdleForCommentCollapse();
  }

  private canShowVideoCollapseToggle(): boolean {
    return !this.panelMetrics.wideSplit &&
      !this.heroActive &&
      !this.heroPushRunning &&
      this.param.isLive !== true;
  }

  private isPanelVideoCollapsedActive(): boolean {
    return this.videoCollapsed && !this.panelMetrics.wideSplit && this.param.isLive !== true;
  }

  private canManualToggleVideoCollapse(): boolean {
    return !this.isFullscreen && this.canShowVideoCollapseToggle();
  }

  private activePortraitStageHeight(): number { return geoActivePortraitStageHeight(this.layoutVp(), this.videoCollapsed); }
  private portraitExpandBounds(): PortraitStageExpandBounds { return geoPortraitStageExpandBounds(this.layoutVp()); }
  private canExpandPortraitStage(): boolean { return this.portraitExpandBounds().eligible; }
  private isPortraitStageExpandedActive(): boolean { return this.portraitStageExpanded && !this.isVideoCollapsedActive() && this.canExpandPortraitStage(); }
  private portraitExpandProgress(): number { return resolvePortraitExpandProgress(this.portraitExpandBounds(), this.activePortraitStageHeight()); }
  private shouldShowPortraitExpandHandle(): boolean {
    return playerShouldShowPortraitExpandHandle({
      eligible: this.canExpandPortraitStage(), videoCollapsed: this.isVideoCollapsedActive(),
      heroActive: this.heroActive, windowRotating: this.windowRotating, orientationTransitioning: this.isOrientationTransitioning
    });
  }
  private canCenterVideoSwipeExpandPortraitStage(): boolean {
    return canCenterVideoSwipeExpandPortraitStage({
      eligible: this.canExpandPortraitStage(), isFullscreen: this.isFullscreen, videoCollapsed: this.isVideoCollapsedActive(),
      isExpanded: this.portraitStageExpanded, centerSwipeFullscreen: PrefsStore.settings().centerSwipeFullscreen
    });
  }
  private setPortraitStageExpanded(expanded: boolean, animate: boolean = true): void {
    const target: boolean = expanded && this.canExpandPortraitStage();
    if (this.portraitStageExpanded === target && !this.portraitExpandDragging && this.portraitExpandDragH < 0) { return; }
    this.portraitExpandTracker.markStateChanged(Date.now());
    this.portraitExpandTracker.resetDrag();
    this.portraitExpandDragging = false;
    if (target) { this.videoCollapsed = false; this.videoCollapsedKeepWhilePlaying = false; }
    const apply = (): void => {
      this.portraitExpandDragH = -1;
      this.portraitStageExpanded = target;
      const nextH: number = this.effectiveStageH();
      if (Math.abs(nextH - this.stageH) >= 1) { this.stageH = nextH; }
      this.clampVideoPan();
    };
    if (animate && !this.windowRotating && !this.isOrientationTransitioning) {
      try {
        this.getUIContext().animateTo({
          duration: Motion.scaleDuration(250, this.animationSpeed, 90),
          curve: HeroTransition.switchCurveFor(this.animationSpeed),
          expectedFrameRateRange: Motion.highPriorityFrameRate()
        }, apply);
        return;
      } catch (_e) {}
    }
    apply();
  }
  private resetPortraitExpandState(animate: boolean = false): void {
    this.portraitExpandTracker.resetAll();
    if (this.portraitStageExpanded || this.portraitExpandDragging || this.portraitExpandDragH >= 0) {
      this.setPortraitStageExpanded(false, animate);
    }
  }
  private beginHandlePortraitExpandDrag(): void {
    this.dismissPickedDanmaku();
    this.portraitExpandTracker.resetDrag();
    this.portraitExpandDragging = true;
    this.portraitExpandDragH = this.activePortraitStageHeight();
  }
  private updateHandlePortraitExpandDrag(nextH: number): void {
    this.portraitExpandDragH = nextH;
    if (Math.abs(nextH - this.stageH) >= 1) { this.stageH = nextH; }
    this.clampVideoPan();
  }
  private finishPortraitExpandDrag(targetExpanded: boolean, changed: boolean): void {
    if (changed) { Haptics.tick(); }
    this.setPortraitStageExpanded(targetExpanded, true);
  }
  private cancelPortraitExpandDrag(): void {
    this.portraitExpandTracker.resetDrag();
    if (this.portraitExpandDragging || this.portraitExpandDragH >= 0) {
      this.setPortraitStageExpanded(this.portraitStageExpanded, !this.windowRotating && !this.isOrientationTransitioning);
    }
  }
  private activePanelScrolledFromTop(): number {
    try {
      if (this.activeTab === 'comments') { return this.commentListScrolledFromTop(); }
      if (this.activeTab === 'related') {
        const ry: number = this.relatedTabScroller.currentOffset().yOffset;
        return Number.isFinite(ry) ? (ry + this.playerPanelContentTopPadFor('related')) : 0;
      }
      if (this.activeTab === 'ai') {
        if (this.aiSubMode !== 'summary') { return 999; }
        const ay: number = this.aiTabScroller.currentOffset().yOffset;
        return Number.isFinite(ay) ? ay : 0;
      }
      const iy: number = this.introScroller.currentOffset().yOffset;
      return Number.isFinite(iy) ? iy : 0;
    } catch (_e) { return 0; }
  }
  private handlePortraitPanelTouch(ev: TouchEvent): void {
    const now: number = Date.now();
    const bounds: PortraitStageExpandBounds = this.portraitExpandBounds();
    const primaryTouch: TouchObject | undefined = (ev.touches !== undefined && ev.touches.length > 0)
      ? ev.touches[0]
      : ((ev.changedTouches !== undefined && ev.changedTouches.length > 0) ? ev.changedTouches[0] : undefined);
    if (ev.type === TouchType.Down) {
      if (primaryTouch !== undefined && bounds.eligible && !this.isVideoCollapsedActive()) {
        this.portraitExpandTracker.onTouchDown(primaryTouch.windowX, primaryTouch.windowY, this.activePanelScrolledFromTop(), this.activePortraitStageHeight(), now);
      } else { this.portraitExpandTracker.resetDrag(); }
      return;
    }
    if (ev.type === TouchType.Move) {
      if (primaryTouch === undefined || !bounds.eligible) { return; }
      const res: PanelTouchMoveOutcome = this.portraitExpandTracker.onTouchMove(
        primaryTouch.windowX, primaryTouch.windowY, now, bounds, this.portraitStageExpanded,
        this.isVideoCollapsedActive(), this.hasAnySheetOpen(), this.heroActive, this.commentTextSelecting,
        this.windowRotating, this.isOrientationTransitioning, (now - this.videoCollapseChangedAt) < 380
      );
      if (res.captured) {
        if (res.justStarted) { this.dismissPickedDanmaku(); this.portraitExpandDragging = true; }
        if (res.shouldTickHaptic) { Haptics.tick(); }
        this.updateHandlePortraitExpandDrag(res.stageH);
      }
      return;
    }
    if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
      const endRes: PanelTouchEndOutcome = this.portraitExpandTracker.onTouchEnd(bounds, this.portraitStageExpanded, ev.type === TouchType.Cancel, now);
      if (endRes.wasDragging) { this.finishPortraitExpandDrag(endRes.targetExpanded, endRes.changed); }
    }
  }
  private shouldBlockPanelScrollForPortraitExpand(scrollOffset: number, scrollSource: ScrollSource): boolean {
    return this.portraitExpandTracker.shouldBlockListScroll({
      eligible: this.canExpandPortraitStage(), videoCollapsed: this.isVideoCollapsedActive(),
      isExpanded: this.portraitStageExpanded, scrollOffset: scrollOffset,
      isUserDrag: scrollSource === ScrollSource.DRAG || scrollSource === ScrollSource.OTHER_USER_INPUT,
      activeListFromTop: this.activePanelScrolledFromTop(), nowMs: Date.now()
    });
  }

  private setVideoCollapsed(collapsed: boolean, animate: boolean = true, allowKeepWhilePlaying: boolean = false): void {
    if (this.videoCollapsed === collapsed) {
      if (collapsed && allowKeepWhilePlaying) {
        this.videoCollapsedKeepWhilePlaying = true;
      }
      return;
    }
    this.videoCollapseChangedAt = Date.now();
    this.commentCollapseDragAccum = 0;
    this.commentExpandPullAccum = 0;
    if (collapsed) {
      this.dismissPickedDanmaku();
      this.portraitStageExpanded = false;
      this.portraitExpandDragH = -1;
      this.portraitExpandDragging = false;
      this.portraitExpandTracker.resetDrag();
      this.commentScrolledDownAfterCollapse = false;
      this.videoCollapsedKeepWhilePlaying = allowKeepWhilePlaying;
    } else {
      this.videoCollapsedKeepWhilePlaying = false;
    }
    const apply = (): void => {
      this.videoCollapsed = collapsed;
      if (!collapsed) {
        this.controlsVisible = true;
        this.scheduleAutoHideControls();
      }
    };
    if (animate) {
      try {
        this.getUIContext().animateTo({
          duration: Motion.scaleDuration(240, this.animationSpeed, 90),
          curve: HeroTransition.switchCurveFor(this.animationSpeed),
          expectedFrameRateRange: Motion.highPriorityFrameRate()
        }, apply);
        return;
      } catch (_e) {
      }
    }
    apply();
  }

  private resumeOrStartFromCollapsedBar(): void {
    Haptics.tap();
    this.setVideoCollapsed(false, true);
    if (this.dataSaverHold || this.cellularConfirmHold) {
      this.bypassNetworkHold = true;
      this.dataSaverHold = false;
      this.cellularConfirmHold = false;
      void this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
    } else {
      this.handleUserPlayPause(true);
    }
  }

  private commentListScrolledFromTop(): number {
    try {
      const y: number = this.commentListScroller.currentOffset().yOffset;
      if (!Number.isFinite(y)) {
        return 0;
      }
      const baseTop: number = this.isPlayerPanelImmersiveActive()
        ? -this.playerPanelContentTopPadFor('comments')
        : 0;
      return y - baseTop;
    } catch (_e) {
      return 0;
    }
  }

  private handleCommentTouch(ev: TouchEvent): void {
    const primaryTouch: TouchObject | undefined = (ev.touches !== undefined && ev.touches.length > 0)
      ? ev.touches[0]
      : ((ev.changedTouches !== undefined && ev.changedTouches.length > 0) ? ev.changedTouches[0] : undefined);
    if (primaryTouch === undefined) {
      if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        this.commentTouchActioned = false;
        recordPlayerCommentTouchEnd(this.commentSubTapGuard, this.commentSubTapGuard.startX, this.commentSubTapGuard.startY, Date.now());
        this.ensureAutoHideArmedIfNeeded();
      }
      return;
    }
    const tx: number = primaryTouch.windowX;
    const ty: number = primaryTouch.windowY;
    if (ev.type === TouchType.Down) {
      this.commentTouchStartX = tx;
      this.commentTouchStartY = ty;
      this.commentTouchStartFromTop = this.commentListScrolledFromTop();
      this.commentTouchActioned = false;
      recordPlayerCommentTouchDown(this.commentSubTapGuard, tx, ty, this.subSheetOpen || this.subSheetDismissing);
      return;
    }
    if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
      this.commentTouchActioned = false;
      recordPlayerCommentTouchEnd(this.commentSubTapGuard, tx, ty, Date.now());
      this.ensureAutoHideArmedIfNeeded();
      return;
    }
    if (ev.type === TouchType.Move) {
      recordPlayerCommentTouchMove(this.commentSubTapGuard, tx, ty);
    }
    if (ev.type !== TouchType.Move || this.commentTouchActioned) {
      return;
    }
    if ((Date.now() - this.videoCollapseChangedAt) < 380) {
      return;
    }
    const dx: number = tx - this.commentTouchStartX;
    const dy: number = ty - this.commentTouchStartY;
    if (Math.abs(dy) < Math.abs(dx) * 1.25) {
      return;
    }
    if (!this.videoCollapsed) {
      if (this.canCollapseVideoForComments() && dy <= -28) {
        this.commentTouchActioned = true;
        this.setVideoCollapsed(true, true, false);
      }
      return;
    }
    const curTop: number = this.commentListScrolledFromTop();
    if (this.commentTouchStartFromTop <= 2 && curTop <= 2 && dy >= 42) {
      this.commentTouchActioned = true;
      this.setVideoCollapsed(false, true);
    } else if (this.commentTouchStartFromTop > 20 && curTop <= 2 && dy >= 24) {
      this.commentTouchActioned = true;
      this.setVideoCollapsed(false, true);
    }
  }

  private handleCommentWillScroll(scrollOffset: number, scrollSource: ScrollSource): void {
    const isUserSource: boolean =
      scrollSource === ScrollSource.DRAG ||
      scrollSource === ScrollSource.FLING ||
      scrollSource === ScrollSource.OTHER_USER_INPUT ||
      scrollSource === ScrollSource.SCROLL_BAR ||
      scrollSource === ScrollSource.SCROLL_BAR_FLING;
    if (!isUserSource) {
      return;
    }
    this.ensureAutoHideArmedIfNeeded();
    const fromTop: number = this.commentListScrolledFromTop();
    // 信息区沉浸光感单栏评论模式：下滑浏览评论时自动收起顶部悬浮胶囊行避免遮挡视野，上滑或回顶立即恢复（双栏保持固定）
    if (this.isPlayerPanelImmersiveActive() && !this.isBottomDualColumnPanel() && this.activeTab === 'comments') {
      if (stepCommentHeaderScroll(this.commentHeaderScroll, fromTop, scrollOffset, Date.now())) {
        this.commentPanelHeaderHidden = this.commentHeaderScroll.hidden;
      }
    }
    if (this.videoCollapsed && scrollSource === ScrollSource.DRAG && fromTop > 80) {
      this.commentScrolledDownAfterCollapse = true;
    }
    const now: number = Date.now();
    if ((now - this.videoCollapseChangedAt) < 380) {
      return;
    }
    if (!this.videoCollapsed) {
      if (this.canCollapseVideoForComments() && scrollOffset > 0) {
        this.commentCollapseDragAccum += scrollOffset;
        if (fromTop > 18 || this.commentCollapseDragAccum >= 24) {
          this.setVideoCollapsed(true, true, false);
        }
      } else if (scrollOffset < 0) {
        this.commentCollapseDragAccum = 0;
      }
      return;
    }
    // 已缩小时，仅在滑回到评论区最顶部时恢复
    if (scrollOffset < -0.5 && fromTop <= 2 && this.commentScrolledDownAfterCollapse) {
      this.setVideoCollapsed(false, true);
    }
  }

  private handleCommentReachStart(): void {
    this.resetCommentPanelHeaderState();
    if (!this.videoCollapsed || !this.commentScrolledDownAfterCollapse) {
      return;
    }
    if ((Date.now() - this.videoCollapseChangedAt) < 380) {
      return;
    }
    this.setVideoCollapsed(false, true);
  }

  private hasNonSubSheetOpen(): boolean {
    return this.fsFloatingPanel !== '' ||
      this.layoutAdjustOpen ||
      this.qualitySheetOpen ||
      this.speedSheetOpen ||
      this.coinSheetOpen ||
      this.actionBarSheetOpen ||
      this.subtitleSheetOpen ||
      this.bgmSheetOpen ||
      this.staffSheetOpen ||
      this.noteSheetOpen ||
      this.dmSheetOpen ||
      this.favSheetOpen ||
      this.episodeSheetOpen ||
      this.dmSettingsSheetOpen ||
      this.dmListSheetOpen ||
      this.moreSheetOpen ||
      this.commentComposeOpen ||
      this.castSheetOpen ||
      this.downloadSheetOpen ||
      this.sponsorSheetOpen ||
      this.shareSheetOpen;
  }

  private hasAnySheetOpen(): boolean {
    return this.subSheetOpen || this.hasNonSubSheetOpen();
  }

  private shouldDisablePanelSwipe(): boolean {
    return playerShouldDisablePanelSwipe({
      subSheetOpen: this.subSheetOpen,
      anySheetOpen: this.hasAnySheetOpen()
    });
  }

  private shouldRejectPanelSwipeGesture(): boolean {
    return playerShouldRejectPanelSwipeGesture({
      subSheetOpen: this.subSheetOpen,
      subSheetDismissing: this.subSheetDismissing,
      anySheetOpen: this.hasAnySheetOpen(),
      commentTextSelecting: this.commentTextSelecting,
      portraitExpandDragging: this.portraitExpandDragging
    });
  }

  private shouldBlockInfoPanelHitTest(): boolean {
    return playerShouldBlockInfoPanelHitTest({
      subSheetOpen: this.subSheetOpen,
      isFullscreen: this.isFullscreen
    });
  }

  private shouldShowSplitResizeHandle(): boolean {
    return playerShouldShowSplitResizeHandle({
      isFullscreen: this.isFullscreen,
      isWideSplit: this.isWideSplitLayout(),
      heroActive: this.heroActive,
      screenLocked: this.screenLocked,
      windowRotating: this.windowRotating,
      orientationTransitioning: this.isOrientationTransitioning,
      subSheetOpen: this.subSheetOpen,
      dragResizeEnabled: this.playerSplitDragResizeOn
    });
  }

  private shouldShowDualSplitResizeHandle(): boolean {
    return playerShouldShowDualSplitResizeHandle({
      isFullscreen: this.isFullscreen,
      isWideSplit: this.isWideSplitLayout(),
      isBottomDual: this.isBottomDualColumnPanel(),
      dragResizeEnabled: this.playerSplitDragResizeOn,
      heroActive: this.heroActive,
      screenLocked: this.screenLocked,
      windowRotating: this.windowRotating,
      orientationTransitioning: this.isOrientationTransitioning,
      subSheetOpen: this.subSheetOpen
    });
  }

  private closeTopOpenSheet(): boolean {
    if (this.pickedDanmaku !== null) {
      this.dismissPickedDanmaku();
      return true;
    }
    if (this.layoutAdjustOpen) {
      this.layoutAdjustOpen = false;
      this.scheduleAutoHideControls();
      return true;
    }
    if (this.fsFloatingPanel !== '') {
      this.fsFloatingPanel = '';
      this.scheduleAutoHideControls();
      return true;
    }
    if (this.shareSheetOpen) {
      this.shareSheetOpen = false;
      return true;
    }
    if (this.sponsorSheetOpen) {
      this.sponsorSheetOpen = false;
      return true;
    }
    if (this.commentComposeOpen) {
      this.commentComposeOpen = false;
      return true;
    }
    if (this.dmSheetOpen) {
      this.dmSheetOpen = false;
      return true;
    }
    if (this.noteSheetOpen) {
      this.noteSheetOpen = false;
      return true;
    }
    if (this.subSheetOpen) {
      const step: SubReplyBackStep = resolveSubReplyBackStep(
        this.subEmoteOpen,
        this.subComposerOpen,
        PrefsStore.settings().subReplyInputMode,
        this.subDialogOpen
      );
      if (step === 'close_emote') {
        Haptics.tick();
        this.subEmoteOpen = false;
        return true;
      }
      if (step === 'close_composer') {
        Haptics.tick();
        this.subComposerOpen = false;
        return true;
      }
      if (step === 'close_dialog') {
        Haptics.tick();
        this.resetSubDialogState();
        return true;
      }
      this.reopenSubSheetOnReturn = false;
      this.closeSubReplySheet(true);
      return true;
    }
    if (this.moreSheetOpen) {
      this.moreSheetOpen = false;
      this.dafeiyuToolboxToggleTick = 0;
      return true;
    }
    if (this.dmSettingsSheetOpen) {
      this.dmSettingsSheetOpen = false;
      return true;
    }
    if (this.dmListSheetOpen) {
      this.dmListSheetOpen = false;
      return true;
    }
    if (this.qualitySheetOpen) {
      this.qualitySheetOpen = false;
      return true;
    }
    if (this.speedSheetOpen) {
      this.speedSheetOpen = false;
      return true;
    }
    if (this.coinSheetOpen) {
      this.coinSheetOpen = false;
      return true;
    }
    if (this.actionBarSheetOpen) {
      this.actionBarSheetOpen = false;
      return true;
    }
    if (this.subtitleSheetOpen) {
      this.subtitleSheetOpen = false;
      return true;
    }
    if (this.bgmSheetOpen) {
      this.bgmSheetOpen = false;
      return true;
    }
    if (this.staffSheetOpen) {
      this.staffSheetOpen = false;
      return true;
    }
    if (this.episodeSheetOpen) {
      this.episodeSheetOpen = false;
      return true;
    }
    if (this.favSheetOpen) {
      this.favSheetOpen = false;
      this.flushFavSelectionOnDismiss();
      return true;
    }
    if (this.downloadSheetOpen) {
      this.downloadSheetOpen = false;
      return true;
    }
    if (this.castSheetOpen) {
      this.castSheetOpen = false;
      return true;
    }
    return false;
  }

  private prepareKeyboardVolumeSync(): void {
    if (!this.volState.sysVolReady) {
      this.initSystemVolume();
    }
    if (this.volState.sysVolReady && this.canKeepVolPanelWarm(false)) {
      const curVol: number = this.readFreshSystemVolume();
      const reconciled: boolean = this.volState.prepareKeyboardStep(curVol, Date.now());
      if (!this.volPanel.mounted || reconciled) {
        this.mountVolPanelAt(curVol);
      }
    }
  }

  private finishKeyboardVolumeSync(): void {
    if (!this.volState.sysVolReady) {
      return;
    }
    this.finishVolPanelSession(true);
  }

  private toggleKeyboardMute(): void {
    this.prepareKeyboardVolumeSync();
    const curRatio: number = this.volState.currentRatio();
    if (curRatio > 0.01) {
      this.preMuteVolRatio = Math.max(0.15, curRatio);
      this.isKeyboardMuted = true;
      this.applySteplessVolume(0.0, false);
      Toast.playerInfo('已静音');
    } else {
      this.isKeyboardMuted = false;
      const restore: number = Math.max(0.2, Math.min(1.0, this.preMuteVolRatio));
      this.applySteplessVolume(restore, false);
      Toast.playerInfo('已恢复音量 ' + Math.round(restore * 100) + '%');
    }
    this.finishKeyboardVolumeSync();
    this.gestureHud.clearCenterBarHud();
  }

  private adjustKeyboardVolume(delta: number): void {
    this.prepareKeyboardVolumeSync();
    const base: number = this.volState.currentRatio();
    const next: number = Math.max(0.0, Math.min(1.0, base + delta));
    this.isKeyboardMuted = next <= 0.005;
    if (next > 0.01) {
      this.preMuteVolRatio = next;
    }
    this.applySteplessVolume(next, false);
    this.finishKeyboardVolumeSync();
    Toast.playerInfo('音量 ' + Math.round(next * 100) + '%');
    this.gestureHud.clearCenterBarHud();
  }

  private toggleKeyboardDanmaku(): void {
    this.danmakuOn = !this.danmakuOn;
    if (!this.danmakuOn) {
      this.dismissPickedDanmaku();
    }
    Haptics.toggle(this.danmakuOn);
    this.saveDanmakuPrefs();
    if (this.danmakuOn && this.currentCid > 0) {
      this.ensureDanmakuForMs(this.currentMs, true);
    }
    Toast.playerInfo(this.danmakuOn ? '已开启弹幕' : '已关闭弹幕');
  }

  private clearKeyFocusTimer(): void {
    this.sessionScope.cancelPage('ui.keyFocus');
  }

  private ensurePlayerKeyFocus(delayMs: number = 0): void {
    if (this.pageDisposed || !this.pageActive || this.hasAnySheetOpen() || KeyboardShortcuts.isTextInputFocused()) {
      return;
    }
    const doFocus = (): void => {
      if (this.pageDisposed || !this.pageActive || this.hasAnySheetOpen() || KeyboardShortcuts.isTextInputFocused()) {
        return;
      }
      try {
        this.getUIContext().getFocusController().requestFocus(this.keyAnchorId);
      } catch (_fe) {
        try {
          this.getUIContext().getFocusController().requestFocus('balabala_player_key_host');
        } catch (_fe2) {
        }
      }
    };
    if (delayMs > 0) {
      this.sessionScope.schedulePage('ui.keyFocus', delayMs, () => {
        doFocus();
      });
    } else {
      doFocus();
    }
  }

  private stepKeyboardSpeed(delta: number): void {
    if (this.param.isLive === true) {
      return;
    }
    const presets: number[] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0];
    let bestIdx: number = 2;
    let bestDiff: number = 999;
    for (let i = 0; i < presets.length; i++) {
      const d: number = Math.abs(presets[i] - this.playbackSpeed);
      if (d < bestDiff) {
        bestDiff = d;
        bestIdx = i;
      }
    }
    const nextIdx: number = Math.max(0, Math.min(presets.length - 1, bestIdx + delta));
    const targetSp: number = presets[nextIdx];
    if (Math.abs(targetSp - this.playbackSpeed) > 0.01) {
      this.applySpeed(targetSp);
    } else {
      Toast.playerInfo('倍速 ' + targetSp + 'x');
    }
  }

  private seekByKeyboard(deltaMs: number): boolean {
    if (this.param.isLive === true || this.durationMs <= 0) {
      return false;
    }
    if (this.pickedDanmaku !== null) {
      this.dismissPickedDanmaku();
    }
    const target: number = Math.max(0, Math.min(this.durationMs, this.currentMs + deltaMs));
    this.seekAndSync(target, true);
    const secLabel: number = Math.round(Math.abs(deltaMs) / 1000);
    Toast.playerInfo((deltaMs >= 0 ? '前进 ' : '后退 ') + secLabel + ' 秒 · ' + Format.durationMs(target));
    return true;
  }

  private handlePlayerShortcutAction(action: string): boolean {
    if (!this.pageActive || this.pageDisposed || this.audioPlayerSheetOpen) {
      return false;
    }
    if (this.screenLocked) {
      Toast.playerInfo('请先点击左侧锁屏图标解锁');
      return true;
    }
    if (action === 'fullscreen') {
      if (this.hasAnySheetOpen()) {
        this.closeTopOpenSheet();
      }
      this.toggleFullscreen();
      return true;
    }
    if (action === 'mute') {
      this.toggleKeyboardMute();
      return true;
    }
    if (action === 'danmaku') {
      this.toggleKeyboardDanmaku();
      return true;
    }
    if (action === 'seek_back') {
      return this.seekByKeyboard(-5000);
    }
    if (action === 'seek_forward') {
      return this.seekByKeyboard(5000);
    }
    if (action === 'vol_up') {
      this.adjustKeyboardVolume(0.1);
      return true;
    }
    if (action === 'vol_down') {
      this.adjustKeyboardVolume(-0.1);
      return true;
    }
    if (action === 'play_pause') {
      if (this.isVideoCollapsedActive()) {
        this.resumeOrStartFromCollapsedBar();
      } else if (this.dataSaverHold || this.cellularConfirmHold) {
        this.resumeOrStartFromCollapsedBar();
      } else {
        Haptics.tap();
        this.togglePlayPauseWithSilentPolicy();
      }
      return true;
    }
    if (action === 'play') {
      if (!this.isUiPlaying()) {
        return this.handlePlayerShortcutAction('play_pause');
      }
      return true;
    }
    if (action === 'pause') {
      if (this.isUiPlaying()) {
        return this.handlePlayerShortcutAction('play_pause');
      }
      return true;
    }
    return false;
  }

  private canMountPlayerDirectionShortcuts(): boolean {
    return !resolvePlayerKeyboardShortcutBlocked({
      pageActive: this.pageActive,
      pageDisposed: this.pageDisposed,
      textInputFocused: this.kbdTextInputFocused,
      bigImgOpen: this.bigImg !== '',
      audioPlayerSheetOpen: this.audioPlayerSheetOpen,
      hasOtherBlockingSheetOpen: this.hasNonSubSheetOpen(),
      subSheetOpen: this.subSheetOpen,
      subComposerOpen: this.subComposerOpen,
      subEmoteOpen: this.subEmoteOpen
    });
  }

  private isPlayerKeyShortcutBlocked(): boolean {
    const openImg: string | undefined = AppStorage.get<string>('bigImg');
    return resolvePlayerKeyboardShortcutBlocked({
      pageActive: this.pageActive,
      pageDisposed: this.pageDisposed,
      textInputFocused: KeyboardShortcuts.isTextInputFocused(),
      bigImgOpen: openImg !== undefined && openImg !== '',
      audioPlayerSheetOpen: AppStorage.get<boolean>(StorageKeys.AUDIO_PLAYER_SHEET_OPEN) === true,
      hasOtherBlockingSheetOpen: this.hasNonSubSheetOpen(),
      subSheetOpen: this.subSheetOpen,
      subComposerOpen: this.subComposerOpen,
      subEmoteOpen: this.subEmoteOpen
    });
  }

  private canKeyboardRightBoostNow(): boolean {
    return !this.isPlayerKeyShortcutBlocked() && !this.screenLocked &&
      this.param.isLive !== true && (this.isPlaying || this.isBuffering || this.playStartPending) &&
      !this.dataSaverHold && !this.cellularConfirmHold && !this.isPinching && !this.isDraggingSlider &&
      this.dragMode === '' && !(this.longPressBoosting && !this.gestureHud.keyboardSpeedBoosting);
  }

  private stopKeyEventPropagation(ev: KeyEvent): void {
    if (ev.stopPropagation !== undefined) {
      try { ev.stopPropagation(); } catch (_se) {}
    }
  }

  private startKeyboardRightSpeedBoost(): void {
    if (this.pickedDanmaku !== null) {
      this.dismissPickedDanmaku();
    }
    Haptics.long();
    const cfg: AppSettings = PrefsStore.settings();
    const wasLocked: boolean = this.gestureHud.speedLockedBySlide;
    if (!wasLocked) {
      this.speedBeforeBoost = this.playbackSpeed;
    }
    const startSp: number = resolveKeyboardBoostTargetSpeed(wasLocked, this.playbackSpeed, cfg.longPressSpeed);
    this.longPressBoosting = true;
    this.gestureHud.beginKeyboardSpeedBoost(wasLocked);
    this.playbackSpeed = startSp;
    this.dmHitBridge.setPlaybackSpeed(startSp);
    if (this.avCtrl !== null) {
      this.avCtrl.setLongPressBoostActive(true);
      this.avCtrl.setSpeed(startSp);
    }
  }

  private endKeyboardRightBoostUi(restoreSpeed: boolean, showUnlockToast: boolean): void {
    const wasLocked: boolean = this.gestureHud.longPressEnteredFromLocked;
    this.longPressBoosting = false;
    this.gestureHud.clearLongPressActiveFlags();
    if (this.avCtrl !== null) {
      this.avCtrl.setLongPressBoostActive(false);
    }
    if (!restoreSpeed) {
      return;
    }
    this.gestureHud.clearSpeedLockState();
    this.playbackSpeed = this.speedBeforeBoost;
    this.dmHitBridge.setPlaybackSpeed(this.speedBeforeBoost);
    if (this.avCtrl !== null) {
      this.avCtrl.setSpeed(this.speedBeforeBoost);
    }
    if (showUnlockToast && wasLocked) {
      const cfg: AppSettings = PrefsStore.settings();
      if (normalizeSpeedLockHintMode(cfg.speedLockHintMode, cfg.speedLockPillAutoHide) === 'toast_only') {
        Toast.playerInfo('已恢复 ' + this.speedBeforeBoost + 'x 倍速');
      }
    }
    const liveMs: number = this.dmHitBridge.getTimeMs();
    if (liveMs > 0 && !this.isDraggingSlider) {
      this.currentMs = liveMs;
    }
  }

  private lockKeyboardRightSpeedBoost(): void {
    if (!this.kbdRightCtrl.lockWhileBoosting()) {
      return;
    }
    this.sessionScope.cancelSession('kbd.rightHold');
    const cfg: AppSettings = PrefsStore.settings();
    const outcome: LongPressEndOutcome = playerResolveLongPressEndOutcome({
      swipeUnlockMode: false, unlockArmed: false, lockArmed: true, slideUpLockEnabled: true,
      playbackSpeed: this.playbackSpeed, speedBeforeBoost: this.speedBeforeBoost,
      hintMode: normalizeSpeedLockHintMode(cfg.speedLockHintMode, cfg.speedLockPillAutoHide),
      wasLocked: this.gestureHud.longPressEnteredFromLocked, speedChangedDuringHold: false
    });
    this.endKeyboardRightBoostUi(false, false);
    this.gestureHud.speedLockedBySlide = true;
    if (outcome.showSpeedLockPill) {
      this.gestureHud.scheduleSpeedLockPillAutoHide(outcome.pillAutoHide, SPEED_LOCK_PILL_AUTO_HIDE_MS);
    } else {
      this.gestureHud.hideSpeedLockPillOnly();
    }
    if (outcome.toastMessage !== '') {
      Toast.playerInfo(outcome.toastMessage);
    }
    this.ensurePlayerKeyFocus(20);
  }

  private cancelKeyboardRightHold(restoreSpeed: boolean): void {
    const dec: KeyboardRightKeyDecision = this.kbdRightCtrl.cancel();
    if (dec.cancelTimer) {
      this.sessionScope.cancelSession('kbd.rightHold');
    }
    if (dec.action === 'cancelled_restore' || (this.longPressBoosting && this.gestureHud.keyboardSpeedBoosting)) {
      this.endKeyboardRightBoostUi(restoreSpeed, false);
    }
  }

  private handleKeyboardRightKeyEvent(ev: KeyEvent): boolean {
    if (ev.keyCode !== KEY_DPAD_RIGHT) {
      return false;
    }
    const host: KeyboardRightHostBridge = {
      isBlocked: (): boolean => this.isPlayerKeyShortcutBlocked(),
      isScreenLocked: (): boolean => this.screenLocked,
      canBoostNow: (): boolean => this.canKeyboardRightBoostNow(),
      canSeekNow: (): boolean => this.param.isLive !== true && this.durationMs > 0,
      scheduleHoldTimer: (seq: number, delayMs: number): void => {
        this.sessionScope.scheduleSession('kbd.rightHold', delayMs, () => {
          if (this.kbdRightCtrl.onHoldTimerFired(seq, this.canKeyboardRightBoostNow()).action === 'start_boost') {
            this.startKeyboardRightSpeedBoost();
          }
        });
      },
      cancelHoldTimer: (): void => { this.sessionScope.cancelSession('kbd.rightHold'); },
      onScreenLockedHint: (): void => { Toast.playerInfo('请先点击左侧锁屏图标解锁'); },
      onShortSeek: (deltaMs: number): void => { this.seekByKeyboard(deltaMs); },
      onStartBoost: (): void => { this.startKeyboardRightSpeedBoost(); },
      onStopRestore: (): void => { this.endKeyboardRightBoostUi(true, true); }
    };
    const evTs: number = typeof ev.timestamp === 'number' ? ev.timestamp : -1;
    const consumed: boolean = this.kbdRightCtrl.handleKeyEvent(
      ev.type === KeyType.Down, ev.type === KeyType.Up, ev.keyCode, KEY_DPAD_RIGHT,
      hasModifierKey(ev) || hasShiftModifierKey(ev), evTs, Date.now(), this.keyDedupState, host
    );
    if (consumed) {
      this.stopKeyEventPropagation(ev);
    }
    return consumed;
  }

  private handlePlayerPreImeKeyEvent(ev: KeyEvent): boolean {
    return ev.keyCode === KEY_DPAD_RIGHT ? this.handleKeyboardRightKeyEvent(ev) : false;
  }

  private handlePlayerKeyEvent(ev: KeyEvent): boolean {
    if (ev.keyCode === KEY_DPAD_RIGHT) {
      return this.handleKeyboardRightKeyEvent(ev);
    }
    if (ev.type !== KeyType.Down || this.isPlayerKeyShortcutBlocked() || hasModifierKey(ev)) {
      return false;
    }
    // 防止事件从叶锚点 -> 播放页宿主 -> 根容器多级冒泡时重复触发
    const nowMs: number = Date.now();
    const evTs: number = typeof ev.timestamp === 'number' ? ev.timestamp : -1;
    if (checkAndRecordKeyEventDedup(this.keyDedupState, ev.type, ev.keyCode, evTs, nowMs)) {
      return true;
    }
    const markHandled = (): boolean => {
      this.stopKeyEventPropagation(ev);
      return true;
    };

    const code: number = ev.keyCode;
    if (code === KEY_SPACE || code === KEY_K || code === KEY_MEDIA_PLAY_PAUSE) {
      return this.handlePlayerShortcutAction('play_pause') ? markHandled() : false;
    }
    if (code === KEY_MEDIA_PLAY) {
      return this.handlePlayerShortcutAction('play') ? markHandled() : false;
    }
    if (code === KEY_MEDIA_PAUSE) {
      return this.handlePlayerShortcutAction('pause') ? markHandled() : false;
    }
    if (code === KEY_F) {
      return this.handlePlayerShortcutAction('fullscreen') ? markHandled() : false;
    }
    if (code === KEY_M) {
      return this.handlePlayerShortcutAction('mute') ? markHandled() : false;
    }
    if (code === KEY_D) {
      return this.handlePlayerShortcutAction('danmaku') ? markHandled() : false;
    }
    if (this.screenLocked) {
      Toast.playerInfo('请先点击左侧锁屏图标解锁');
      return markHandled();
    }
    if (code === KEY_DPAD_LEFT || code === KEY_J || code === KEY_MEDIA_REWIND) {
      const stepMs: number = code === KEY_J ? -10000 : -5000;
      return this.seekByKeyboard(stepMs) ? markHandled() : false;
    }
    if (code === KEY_L || code === KEY_MEDIA_FAST_FORWARD) {
      const stepMs: number = code === KEY_L ? 10000 : 5000;
      return this.seekByKeyboard(stepMs) ? markHandled() : false;
    }
    if (code === KEY_DPAD_UP || code === KEY_EQUALS || code === KEY_PLUS) {
      this.adjustKeyboardVolume(0.1);
      return markHandled();
    }
    if (code === KEY_DPAD_DOWN || code === KEY_MINUS) {
      this.adjustKeyboardVolume(-0.1);
      return markHandled();
    }
    if (code === KEY_COMMA && this.param.isLive !== true) {
      this.stepKeyboardSpeed(-1);
      return markHandled();
    }
    if (code === KEY_PERIOD && this.param.isLive !== true) {
      this.stepKeyboardSpeed(1);
      return markHandled();
    }
    if ((code === KEY_LEFT_BRACKET || code === KEY_MEDIA_PREVIOUS) && this.hasPrevPartOrEp()) {
      this.switchPrevPartOrEp();
      return markHandled();
    }
    if ((code === KEY_RIGHT_BRACKET || code === KEY_MEDIA_NEXT) && this.hasNextPartOrEp()) {
      this.switchNextPartOrEp();
      return markHandled();
    }
    return false;
  }

  private registerPlayerShortcuts(): void {
    KeyboardShortcuts.registerBackHandler(this.shortcutId, (): boolean => {
      if (this.closeTopOpenSheet()) {
        Haptics.soft();
        this.ensurePlayerKeyFocus(60);
        return true;
      }
      if (this.screenLocked) {
        this.controlsVisible = true;
        this.scheduleAutoHideControls();
        Toast.playerInfo('屏幕已锁定，请先点击锁屏图标解锁');
        return true;
      }
      this.handleBackAction();
      return true;
    });
    KeyboardShortcuts.registerPlayerActionHandler(this.shortcutId, (action: string): boolean => {
      return this.handlePlayerShortcutAction(action);
    });
    KeyboardShortcuts.registerKeyEventHandler(this.shortcutId, (ev: KeyEvent): boolean => {
      return this.handlePlayerKeyEvent(ev);
    });
    KeyboardShortcuts.registerPreImeKeyEventHandler(this.shortcutId, (ev: KeyEvent): boolean => {
      return this.handlePlayerPreImeKeyEvent(ev);
    });
    KeyboardShortcuts.registerRefreshHandler(this.shortcutId, (): boolean => {
      const commentsVisible: boolean = this.isBottomDualColumnPanel()
        ? this.effectiveDualRightTab() === 'comments'
        : this.activeTab === 'comments';
      if (commentsVisible && !this.commentsLoading) {
        Haptics.soft();
        void this.reloadComments(this.commentSortMode);
        return true;
      }
      return false;
    });
  }

  private unregisterPlayerShortcuts(): void {
    this.cancelKeyboardRightHold(true);
    this.clearKeyFocusTimer();
    KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
    KeyboardShortcuts.unregisterPlayerActionHandler(this.shortcutId);
    KeyboardShortcuts.unregisterKeyEventHandler(this.shortcutId);
    KeyboardShortcuts.unregisterPreImeKeyEventHandler(this.shortcutId);
    KeyboardShortcuts.unregisterRefreshHandler(this.shortcutId);
  }

  private showTopBarTitle(): boolean {
    // 竖屏半屏时下方简介区已完整展示视频大标题，顶栏空间有限，仅在全屏/宽屏/直播时显示顶栏标题，避免与弹幕/画质/倍速/投屏控件挤压重叠
    return this.isFullscreen || this.stageW >= 520 || this.param.isLive === true;
  }

  private isCleanControlBar(): boolean {
    return this.playerControlBarStyle !== 'classic';
  }

  private isCleanTitleBarMode(): boolean {
    return this.isCleanControlBar() && (this.isFullscreen || this.isWideSplitLayout());
  }

  private playerLayout(): PlayerControlLayoutConfig {
    return this.playbackRev >= 0 ? PrefsStore.settings().playerLayout : PrefsStore.settings().playerLayout;
  }

  private isPortraitTopBarCrowdedForSubtitle(): boolean {
    if (this.isFullscreen || this.isWideSplitLayout()) {
      return false;
    }
    const layout: PlayerControlLayoutConfig = this.playerLayout();
    const hasTopShot: boolean = !this.audioOnlyMode &&
      layout.screenshotBtnPos !== 'hidden' &&
      layout.screenshotBtnPos !== 'bottom';
    return playerShouldOverflowPortraitTopSubtitle(
      this.stageW,
      this.shouldShowHomeButton(),
      this.param.isLive !== true && this.isPortraitVideo(),
      this.isVrVideo || this.vrModeActive,
      !this.isCleanControlBar() || this.castState.protocol !== 'none',
      playerShouldShowQuickAudioBtn(this.param.isLive === true, this.playerQuickAudioBtn),
      hasTopShot
    );
  }

  private resolvedControlSlots(): ResolvedPlayerControlSlots {
    return resolvePlayerControlSlots(this.playerLayout(), {
      isFullscreen: this.isFullscreen,
      isWideSplit: this.isWideSplitLayout(),
      isLive: this.param.isLive === true,
      stageW: this.stageW,
      isCleanStyle: this.isCleanControlBar(),
      hasDanmaku: this.danmakus.length > 0,
      canSwitchEpisode: this.canSwitchEpisodeList(),
      subtitleEnabled: this.isSubtitleCtrlBtnEnabled(),
      subtitleInTopDefault: this.showSubtitlePillInTopBar(),
      vrModeActive: this.vrModeActive,
      isCasting: this.castState.protocol !== 'none',
      audioOnlyMode: this.audioOnlyMode,
      portraitTopCrowded: this.isPortraitTopBarCrowdedForSubtitle()
    });
  }

  private useTwoRowBottomBar(): boolean {
    return this.resolvedControlSlots().useTwoRowBottomBar;
  }

  private showQualityPillInBottomBar(): boolean {
    return this.isCleanTitleBarMode() && (this.stageW >= 460 || !this.canSwitchEpisodeList());
  }

  private hasSubtitleOrAsrAvailable(): boolean { return this.subtitleTracks.length > 0 || this.subtitleCues.length > 0 || this.isAsrConfigured(); }
  private isSubtitleCtrlBtnEnabled(): boolean { return playerShouldShowSubtitleCtrlBtn(this.param.isLive === true, this.audioOnlyMode, this.playerSubtitleBtnMode, this.hasSubtitleOrAsrAvailable()); }
  private showSubtitlePillInTopBar(): boolean { return playerShouldShowSubtitlePillInTopBar(this.isCleanTitleBarMode(), this.isFullscreen, this.isWideSplitLayout(), this.playerSubtitleBtnMode, this.isSubtitleCtrlBtnEnabled()); }
  private isSubtitleCtrlBtnActive(): boolean { return this.aiAsrLoading || (this.subtitleOn && this.activeSubIdx >= 0 && this.subtitleTracks.length > 0); }
  private isPortraitTopSubtitleCompact(): boolean {
    return !this.isFullscreen && (
      this.shouldShowHomeButton() ||
      (this.param.isLive !== true && this.isPortraitVideo()) ||
      this.isVrVideo ||
      this.vrModeActive ||
      !this.isCleanControlBar() ||
      this.castState.protocol !== 'none' ||
      playerShouldShowQuickAudioBtn(this.param.isLive === true, this.playerQuickAudioBtn) ||
      this.resolvedControlSlots().topScreenshot
    );
  }
  private effectiveControlsBottomPad(): number {
    return resolveFsBottomPad(
      this.isPortraitFullscreen() || this.isWideSplitLayout(),
      this.isLandscapeFullscreen(),
      this.bottomInset,
      this.playerLayout()
    );
  }

  private subtitleControlsFloorPad(): number {
    const baseFloor: number = playerComputeSubtitleFloorPad(this.isFullscreen, this.shouldShowHighEnergyBar(), this.useTwoRowBottomBar() && !this.hidePlayerProgressBar, this.isPortraitFullscreen() || this.isWideSplitLayout(), this.bottomInset);
    const extraBot: number = this.isFullscreen ? Math.max(0, this.playerLayout().fsBottomPadVp - FS_BOTTOM_PAD_DEFAULT) : 0;
    return baseFloor + extraBot;
  }
  private effectiveSubtitleBottomPad(): number { return playerComputeSubtitleBottomPad(this.effectiveStageH(), this.isFullscreen || this.isWideSplitLayout(), this.controlsVisible && !this.screenLocked && !this.isVideoCollapsedActive(), this.subtitleControlsFloorPad(), PrefsStore.settings()); }

  private openSubtitleSheet(tab: string = 'tracks'): void {
    this.dismissPickedDanmaku();
    this.fsFloatingPanel = ''; this.moreSheetOpen = false;
    this.subtitleSheetInitialTab = tab === 'style' ? 'style' : 'tracks';
    this.subtitleSheetOpen = true; this.clearHideTimer();
  }

  private handleSubtitleCtrlBtnTrigger(trigger: 'tap' | 'long_press', clearAnchor: boolean): void {
    const act: SubtitleBtnActionResult = playerResolveSubtitleBtnAction(
      trigger,
      this.playerSubtitleBtnTapMode,
      this.param.isLive === true,
      this.audioOnlyMode,
      this.aiAsrLoading,
      this.subtitleOn,
      this.activeSubIdx,
      this.subtitleTracks,
      PrefsStore.settings().subtitlePref,
      this.lastManualSubIdx,
      this.isAsrConfigured()
    );
    if (act.kind === 'none') { return; }
    if (act.kind === 'asr_busy') {
      Toast.info(this.aiAsrHint !== '' ? this.aiAsrHint : '正在语音转写中，请稍候...');
      return;
    }
    if (act.kind === 'turn_off') {
      this.fsFloatingPanel = '';
      Haptics.toggle(false);
      void this.selectSubtitleTrack(-1, trigger === 'tap');
      this.scheduleAutoHideControls();
      return;
    }
    if (act.kind === 'turn_on' && act.trackIdx >= 0) {
      this.fsFloatingPanel = '';
      Haptics.toggle(true);
      void this.selectSubtitleTrack(act.trackIdx, trigger === 'tap');
      this.scheduleAutoHideControls();
      return;
    }
    if (act.kind === 'trigger_asr') {
      this.fsFloatingPanel = '';
      Haptics.tap();
      void this.triggerManualAsrSubtitle(false, true);
      return;
    }
    if (clearAnchor) {
      this.fsSubtitleAnchorX = 0;
    }
    this.openSubtitleControl('tracks');
  }

  private canShowFsFloatingPanel(): boolean {
    return this.isFullscreen || (this.isWideSplitLayout() && this.stageH >= 300);
  }

  private resolvedQualityBadgeText(): string {
    return resolvePlayerQualityBadgeText(
      this.audioOnlyMode,
      this.activeLocalFilePath !== '',
      qualityBadgeText(this.currentQuality)
    );
  }

  private openQualityControl(): void {
    Haptics.tap();
    this.dismissPickedDanmaku();
    if (this.activeLocalFilePath !== '' && !NetUtil.getCompactNetworkStatus().connected) {
      const qHint: string = this.activeOfflineQualityLabel !== '' ? ('（' + this.activeOfflineQualityLabel + '）') : '';
      Toast.playerInfo('正在播放本地离线缓存' + qHint + '，联网后可切换在线画质');
      return;
    }
    if (this.canShowFsFloatingPanel()) {
      this.layoutAdjustOpen = false;
      this.fsFloatingPanel = this.fsFloatingPanel === 'quality' ? '' : 'quality';
      if (this.fsFloatingPanel !== '') {
        this.clearHideTimer();
      } else {
        this.scheduleAutoHideControls();
      }
      return;
    }
    this.qualitySheetOpen = true;
  }

  private openSpeedControl(): void {
    Haptics.tap();
    this.dismissPickedDanmaku();
    if (this.avCtrl !== null && this.param.isLive !== true) {
      this.avCtrl.prewarmPitchAudio();
    }
    if (this.canShowFsFloatingPanel()) {
      this.layoutAdjustOpen = false;
      this.fsFloatingPanel = this.fsFloatingPanel === 'speed' ? '' : 'speed';
      if (this.fsFloatingPanel !== '') {
        this.clearHideTimer();
      } else {
        this.scheduleAutoHideControls();
      }
      return;
    }
    this.speedSheetOpen = true;
  }

  private openSubtitleControl(preferTab: string = 'tracks'): void {
    Haptics.tap();
    this.dismissPickedDanmaku();
    if (this.canShowFsFloatingPanel() && preferTab !== 'style') {
      this.layoutAdjustOpen = false;
      this.fsFloatingPanel = this.fsFloatingPanel === 'subtitle' ? '' : 'subtitle';
      if (this.fsFloatingPanel !== '') {
        this.clearHideTimer();
      } else {
        this.scheduleAutoHideControls();
      }
      return;
    }
    this.openSubtitleSheet(preferTab);
  }

  private fsFloatingPanelAnchorX(): number {
    if (this.fsFloatingPanel === 'quality') {
      return this.fsQualityAnchorX;
    }
    if (this.fsFloatingPanel === 'speed') {
      return this.fsSpeedAnchorX;
    }
    if (this.fsFloatingPanel === 'subtitle') {
      return this.fsSubtitleAnchorX;
    }
    return 0;
  }

  private fsFloatingPanelBottomOffset(): number {
    const padBot: number = this.ctrlVerticalMetrics().bottomPadBottom;
    const flippedExtra: number = (this.useTwoRowBottomBar() && !this.hidePlayerProgressBar && this.playerLayout().fsBottomRowOrder === 'actions_top') ? 40 : 0;
    const row2: PlayerBottomRow2Layout = this.ctrlBottomRow2Layout();
    return padBot + flippedExtra + Math.max(row2.playSize, row2.fsBtnHeight) + 8;
  }

  private toggleDanmakuQuick(): void {
    this.danmakuOn = !this.danmakuOn;
    if (!this.danmakuOn) {
      this.dismissPickedDanmaku();
    }
    Haptics.toggle(this.danmakuOn);
    this.saveDanmakuPrefs();
    if (this.danmakuOn && this.currentCid > 0) {
      this.ensureDanmakuForMs(this.currentMs, true);
    }
    Toast.playerInfo(this.danmakuOn ? '已开启弹幕' : '已关闭弹幕');
    this.scheduleAutoHideControls();
  }

  private showWideFullscreenPills(): boolean {
    return this.isFullscreen && this.stageW >= 520;
  }

  private isWideFullscreenBar(): boolean {
    return this.isFullscreen && this.stageW >= 520;
  }

  private isMinimalControlChrome(): boolean {
    return this.playerLayout().controlChromeStyle === 'minimal';
  }

  private ctrlMetrics(): PlayerControlMetrics {
    const layout: PlayerControlLayoutConfig = this.playerLayout();
    return resolvePlayerControlMetrics({
      isFullscreen: this.isFullscreen,
      isWideFullscreenBar: this.isWideFullscreenBar(),
      stageW: this.effectiveStageW(),
      controlScalePct: layout.controlScalePct,
      controlChromeStyle: layout.controlChromeStyle
    });
  }

  private ctrlBg(inScope: boolean, legacyBg: string = '#66000000'): ResourceColor {
    return this.isMinimalControlChrome()
      ? Color.Transparent
      : Mat.videoCtrlBg(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, legacyBg);
  }

  private ctrlEffect(inScope: boolean, isHud: boolean = false): BackgroundEffectOptions | undefined {
    if (this.isMinimalControlChrome()) {
      return undefined;
    }
    if (isHud) {
      return Mat.videoCtrlEffect(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, this.glassStrength, true, this.playerGlassTier);
    }
    return Mat.videoCtrlEffect(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, this.glassStrength, false, this.playerGlassTier);
  }

  private ctrlBorder(inScope: boolean, legacyBorder?: BorderOptions): BorderOptions {
    return this.isMinimalControlChrome()
      ? { width: 0, color: Color.Transparent }
      : Mat.videoCtrlBorder(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, legacyBorder);
  }

  private ctrlShadow(inScope: boolean): ShadowOptions | undefined {
    return this.isMinimalControlChrome()
      ? undefined
      : Mat.videoCtrlShadow(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality);
  }

  private ctrlMaterial(interactive: boolean, inScope: boolean): uiMaterial.Material {
    if (this.isMinimalControlChrome()) {
      return Mat.empty();
    }
    if (!interactive) {
      return Mat.videoCtrl(this.isPlayerControlsImmersiveActive(), false, inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier);
    }
    return Mat.videoCtrl(this.isPlayerControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier);
  }

  private ctrlFg(inScope: boolean, fallback: string = '#FFFFFF', isHud: boolean = false): ResourceColor {
    return this.isMinimalControlChrome()
      ? fallback
      : Mat.videoCtrlFg(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, fallback, this.glassStrength, this.playerGlassTier, isHud);
  }

  private ctrlSubFg(inScope: boolean, fallback: string = '#CCFFFFFF'): ResourceColor {
    return this.isMinimalControlChrome()
      ? fallback
      : Mat.videoCtrlSubFg(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, fallback);
  }

  private ctrlIconColor(inScope: boolean, fallback: string = '#FFFFFF'): ResourceColor {
    return this.isMinimalControlChrome()
      ? fallback
      : Mat.videoCtrlIcon(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, fallback);
  }

  private ctrlMinTextShadow(): ShadowOptions {
    return this.isMinimalControlChrome() ? Mat.videoMinimalTextShadow() : Mat.videoNoShadow();
  }

  private ctrlMinSymbolShadow(): ShadowOptions {
    return this.isMinimalControlChrome() ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow();
  }

  private ctrlTopBackSize(): number { return this.ctrlMetrics().topBackSize; }
  private ctrlTopBackIcon(): number { return this.ctrlMetrics().topBackIcon; }
  private ctrlTopActionSize(): number { return this.ctrlMetrics().topActionSize; }
  private ctrlTopTitleFont(): number { return this.ctrlMetrics().topTitleFont; }
  private ctrlTopPillFont(): number { return this.ctrlMetrics().topPillFont; }
  private ctrlTopPillPadH(): number { return this.ctrlMetrics().topPillPadH; }
  private ctrlTopPillPadV(): number { return this.ctrlMetrics().topPillPadV; }
  private ctrlTopGearSize(): number { return this.ctrlMetrics().topGearSize; }
  private ctrlTopGearIcon(): number { return this.ctrlMetrics().topGearIcon; }
  private ctrlBotTimeFont(): number { return this.ctrlMetrics().botTimeFont; }
  private ctrlBotPlaySize(): number { return this.ctrlMetrics().botPlaySize; }
  private ctrlBotPlayIcon(): number { return this.ctrlMetrics().botPlayIcon; }
  private ctrlBotEpBtnSize(): number { return this.ctrlMetrics().botEpBtnSize; }
  private ctrlBotEpIcon(): number { return this.ctrlMetrics().botEpIcon; }
  private ctrlBotFsSize(): number { return this.ctrlMetrics().botFsSize; }
  private ctrlBotFsIcon(): number { return this.ctrlMetrics().botFsIcon; }
  private ctrlBotPillFont(): number { return this.ctrlMetrics().botPillFont; }
  private ctrlBotPillIcon(): number { return this.ctrlMetrics().botPillIcon; }
  private ctrlBotPillPadH(): number { return this.ctrlMetrics().botPillPadH; }
  private ctrlBotPillPadV(): number { return this.ctrlMetrics().botPillPadV; }

  /**
   * 滑动快进/快退低加速度平滑映射：
   * - 扣除起手阈值偏移，避免刚触发横滑时时间突然跳变；
   * - 以不低于 520vp 的参考宽度归一化，消除竖屏灵敏度翻倍；
   * - 默认自适应模式按时长平方根阻尼封顶，并采用低加速渐进曲线，微调细腻易控。
   */
  private computeSlideSeekDeltaMs(offsetX: number, rangeCfg: string): number {
    return playerComputeSlideSeekDeltaMs(offsetX, this.seekPanStartOffsetX, this.durationMs, this.stageW, rangeCfg);
  }

  private shouldShowOnlineWatching(): boolean {
    return this.playbackRev >= 0 &&
      this.param.isLive !== true &&
      PrefsStore.settings().showOnlineWatching &&
      normalizeOnlineWatchingText(this.onlineTotal) !== '';
  }

  private shouldShowHomeButton(): boolean {
    return !this.isFullscreen && (this.videoHistoryDepth > 0 || this.navStackDepth > 1);
  }

  private showOnlinePillInlineInTopBar(): boolean {
    if (!this.shouldShowOnlineWatching()) {
      return false;
    }
    // 简洁顶栏下将「同时在看」轻置标题下方第二行，释放顶部完整标题空间
    if (this.isCleanTitleBarMode()) {
      return false;
    }
    const extraLeft: number = this.shouldShowHomeButton() ? 64 : 0;
    if (this.showTopBarTitle()) {
      return this.stageW >= (520 + extraLeft);
    }
    const hasStoryPill: boolean = this.isPortraitVideo() && !this.isFullscreen;
    const hasVrPill: boolean = this.isVrVideo || this.vrModeActive;
    const hasSubPill: boolean = this.resolvedControlSlots().topSubtitle;
    const hasCastBtn: boolean = this.resolvedControlSlots().topCast;
    const hasAudioBtn: boolean = playerShouldShowQuickAudioBtn(this.param.isLive === true, this.playerQuickAudioBtn);
    const hasShotBtn: boolean = this.resolvedControlSlots().topScreenshot;
    const extraRight: number = (hasStoryPill ? 120 : 0) + (hasVrPill ? 46 : 0) + (hasSubPill ? 54 : 0) +
      (hasCastBtn ? 34 : 0) + (hasAudioBtn ? 34 : 0) + (hasShotBtn ? 34 : 0);
    return this.stageW >= (340 + extraLeft + extraRight);
  }

  private ownerSubtitleText(): string {
    if (this.detail !== null && this.detail.isBangumi === true) {
      const bParts: string[] = [];
      if (this.detail.tname !== '') {
        bParts.push(this.detail.tname);
      }
      if (this.detail.seasonEpisodes !== undefined && this.detail.seasonEpisodes.length > 0) {
        bParts.push('全' + this.detail.seasonEpisodes.length + resolveBangumiUnitByTypeLabel(this.detail.tname));
      }
      return bParts.join(' · ');
    }
    const parts: string[] = [];
    if (this.ownerFans >= 0) {
      parts.push(Format.count(this.ownerFans) + '粉丝');
    }
    if (this.ownerVideos >= 0) {
      parts.push(Format.count(this.ownerVideos) + '视频');
    }
    return parts.join(' · ');
  }

  private clearOwnerCardStats(): void {
    this.ownerStatsSeq++;
    this.ownerStatsMid = 0;
    this.ownerStatsLoadingMid = 0;
    this.ownerFans = -1;
    this.ownerVideos = -1;
    this.ownerOfficialVerify = -1;
    this.ownerFollowed = false;
    this.ownerFollowTouched = false;
    this.clearOwnerCollectionsState();
  }

  private clearOwnerCollectionsState(): void {
    this.ownerCollectionsSeq++;
    this.ownerCollectionsMid = 0;
    this.ownerCollections = [];
    this.ownerHasLiveReplay = false;
    this.matchedSeriesTitle = '';
    this.matchedSeriesEpisodes = [];
    this.matchedSeriesCollection = null;
  }

  private prioritizeLiveReplayCollections(items: UpCollectionItem[]): UpCollectionItem[] {
    const replays: UpCollectionItem[] = [];
    const others: UpCollectionItem[] = [];
    for (let i = 0; i < items.length; i++) {
      const it: UpCollectionItem = items[i];
      if (it.isLiveReplay === true || (it.kind === 'series' && it.title.indexOf('直播回放') >= 0)) {
        replays.push(it);
      } else {
        others.push(it);
      }
    }
    return replays.concat(others);
  }

  private isLiveReplayVideoTitle(title: string): boolean {
    const t: string = title.trim();
    return t.indexOf('直播回放') >= 0 || t.indexOf('【录播') >= 0 || t.indexOf('直播录屏') >= 0;
  }

  private requestOwnerCollections(
    mid: number,
    videoBvid: string = '',
    videoTitle: string = '',
    hasUgcSeason: boolean = false
  ): void {
    const safeMid: number = Math.floor(mid);
    if (safeMid <= 0) {
      this.clearOwnerCollectionsState();
      return;
    }
    if (this.ownerCollectionsMid !== safeMid) {
      this.ownerCollectionsMid = safeMid;
      this.ownerCollections = [];
      this.ownerHasLiveReplay = false;
      this.matchedSeriesTitle = '';
      this.matchedSeriesEpisodes = [];
      this.matchedSeriesCollection = null;
    } else if (hasUgcSeason) {
      this.matchedSeriesTitle = '';
      this.matchedSeriesEpisodes = [];
      this.matchedSeriesCollection = null;
    }
    const reqSeq: number = ++this.ownerCollectionsSeq;
    void BiliUserApi.fetchUpCollectionsSummary(safeMid).then((cPage: UpCollectionsPage) => {
      if (this.pageDisposed || reqSeq !== this.ownerCollectionsSeq || this.ownerCollectionsMid !== safeMid) {
        return;
      }
      const ordered: UpCollectionItem[] = this.prioritizeLiveReplayCollections(cPage.items);
      this.ownerCollections = ordered;
      let replayCol: UpCollectionItem | null = null;
      for (let i = 0; i < ordered.length; i++) {
        if (ordered[i].isLiveReplay === true || (ordered[i].kind === 'series' && ordered[i].title.indexOf('直播回放') >= 0)) {
          replayCol = ordered[i];
          break;
        }
      }
      this.ownerHasLiveReplay = replayCol !== null;
      if (this.param.isLive === true || hasUgcSeason || videoBvid === '') {
        return;
      }
      // 若当前正在观看直播回放类视频且本身无 ugc_season，自动拉取该 UP 的「直播回放」系列近期回放用于页内选集与连播
      if (replayCol !== null && this.isLiveReplayVideoTitle(videoTitle)) {
        if (this.matchedSeriesCollection !== null &&
          this.matchedSeriesCollection.id === replayCol.id &&
          this.matchedSeriesEpisodes.length > 1) {
          return;
        }
        const targetReplay: UpCollectionItem = replayCol;
        const ownerNameSnap: string = this.detail !== null ? this.detail.ownerName : this.param.ownerName;
        const ownerFaceSnap: string = this.detail !== null ? this.detail.ownerFace : this.param.ownerFace;
        void BiliUserApi.fetchUpCollectionVideosPage(
          safeMid,
          targetReplay.id,
          targetReplay.kind,
          1,
          false,
          ownerNameSnap,
          ownerFaceSnap
        ).then((vPage: UpCollectionVideosPage) => {
          if (this.pageDisposed || reqSeq !== this.ownerCollectionsSeq || this.ownerCollectionsMid !== safeMid) {
            return;
          }
          if (!vPage.ok || vPage.items.length < 2) {
            return;
          }
          const eps: VideoSeasonEpisode[] = [];
          let hasCur: boolean = false;
          for (let i = 0; i < vPage.items.length; i++) {
            const v: VideoCardItem = vPage.items[i];
            if (v.bvid === videoBvid) {
              hasCur = true;
            }
            eps.push({
              bvid: v.bvid,
              aid: v.aid,
              cid: v.cid,
              title: v.title,
              cover: v.cover,
              duration: v.duration,
              viewCount: v.viewCount,
              isChargeOnly: v.isChargeOnly
            });
          }
          if (!hasCur && this.detail !== null && this.detail.bvid === videoBvid) {
            eps.unshift({
              bvid: this.detail.bvid,
              aid: this.detail.aid,
              cid: this.detail.cid,
              title: this.detail.title,
              cover: this.detail.cover,
              duration: this.detail.duration,
              viewCount: this.detail.viewCount,
              isChargeOnly: this.detail.isChargeOnly
            });
          }
          this.matchedSeriesCollection = targetReplay;
          this.matchedSeriesTitle = targetReplay.title !== '' ? targetReplay.title : '直播回放';
          this.matchedSeriesEpisodes = eps;
          void WatchProgressSync.ensureCloudSyncedForEpisodes(eps, false);
        });
      } else if (this.matchedSeriesCollection !== null) {
        // 已切至非该系列的普通视频时收起旧系列条，避免误导
        let stillInMatched: boolean = false;
        for (let i = 0; i < this.matchedSeriesEpisodes.length; i++) {
          if (this.matchedSeriesEpisodes[i].bvid === videoBvid) {
            stillInMatched = true;
            break;
          }
        }
        if (!stillInMatched) {
          this.matchedSeriesCollection = null;
          this.matchedSeriesTitle = '';
          this.matchedSeriesEpisodes = [];
        }
      }
    });
  }

  private openOwnerCollection(col: UpCollectionItem | null): void {
    const mid: number = this.detail !== null ? this.detail.ownerMid : this.param.ownerMid;
    if (mid <= 0) {
      return;
    }
    const p: UpSpaceRouteParam = {
      mid: mid,
      name: this.detail !== null ? this.detail.ownerName : this.param.ownerName,
      face: this.detail !== null ? this.detail.ownerFace : this.param.ownerFace,
      initialTab: 'collection',
      initialCollectionId: col !== null ? col.id : undefined,
      initialCollectionKind: col !== null ? col.kind : undefined,
      initialCollectionTitle: col !== null ? col.title : undefined
    };
    if (this.isFullscreen) {
      this.isFullscreen = false;
      this.infoPanelMounted = true;
      void SafeArea.setFullscreenPlayer(false, false, false, true);
    }
    this.stack.pushPathByName('up_space', p);
  }

  private openMatchedSeriesFullList(): void {
    if (this.matchedSeriesCollection !== null) {
      this.openOwnerCollection(this.matchedSeriesCollection);
    } else {
      this.openEpisodePicker('season');
    }
  }

  private requestOwnerCardStats(mid: number, force: boolean = false): void {
    if (!Number.isFinite(mid) || mid <= 0) {
      return;
    }
    const cleanMid: number = Math.floor(mid);
    if (!force && (cleanMid === this.ownerStatsMid || cleanMid === this.ownerStatsLoadingMid)) {
      return;
    }
    if (cleanMid !== this.ownerStatsMid) {
      this.ownerFans = -1;
      this.ownerVideos = -1;
      this.ownerOfficialVerify = -1;
      this.ownerStatsMid = 0;
      this.ownerFollowed = false;
      this.ownerFollowTouched = false;
    }
    const reqSeq: number = ++this.ownerStatsSeq;
    this.ownerStatsLoadingMid = cleanMid;
    void BiliUserApi.fetchOwnerCardStats(cleanMid).then((stats: OwnerCardStats | null) => {
      if (this.pageDisposed || reqSeq !== this.ownerStatsSeq) {
        return;
      }
      this.ownerStatsLoadingMid = 0;
      if (stats === null) {
        return;
      }
      if (this.detail !== null && (this.detail.isBangumi === true || (this.detail.ownerMid > 0 && this.detail.ownerMid !== cleanMid))) {
        return;
      }
      this.ownerStatsMid = cleanMid;
      this.ownerFans = stats.fans;
      this.ownerVideos = stats.videos;
      this.ownerOfficialVerify = stats.officialVerify ?? -1;
      if (!this.ownerFollowTouched && stats.hasFollowState && BiliHttp.hasLoginCookie()) {
        this.ownerFollowed = stats.following;
      }
    });
  }

  private topOverlaySafePad(): number {
    return geoTopOverlaySafePad(this.layoutVp());
  }

  /** 弹幕画布与顶部居中交互浮层安全顶距（叠加状态栏与平板/大屏顶部物理刘海/挖孔实时避让） */
  private danmakuTopSafePad(): number {
    return geoDanmakuTopSafePad({
      vp: this.layoutVp(),
      cutout: parseCutoutSnapshot(this.cutoutBoundsVp)
    });
  }

  /** 横屏全屏顶部控制栏避让系统下拉状态栏（SCBStatusBar 覆盖在窗口顶部且不触发 avoidAreaChange） */
  private landscapeFsTopBarSafePad(): number {
    return geoLandscapeFsTopBarSafePad(this.layoutVp(), this.sysStatusBarVp, SafeArea.isCurrentMultiWindow());
  }

  private topControlsBarPadTop(): number {
    const lay: PlayerControlLayoutConfig = this.playerLayout();
    return geoTopControlsBarPadTop(
      this.layoutVp(),
      this.sysStatusBarVp,
      SafeArea.isCurrentMultiWindow(),
      lay.fsTopBarPadVp,
      lay.portraitFsTopOffsetVp
    );
  }

  private audioOnlyCoverSize(): number {
    if (this.isFullscreen) {
      return this.stageH < 340 ? 108 : 140;
    }
    if (this.stageH < 235) {
      return 60;
    }
    if (this.stageH < 280) {
      return 76;
    }
    return 92;
  }

  private audioOnlyBottomAvoid(): number {
    if (this.isFullscreen || !this.controlsVisible || this.screenLocked) {
      return 0;
    }
    if (this.stageH < 235) {
      return 38;
    }
    if (this.stageH < 300) {
      return 32;
    }
    return 0;
  }

  private openCurrentInStory(): void {
    if (this.param.isLive === true || this.currentBvid === '') {
      return;
    }
    Haptics.tap();
    const authDetail: VideoDetailModel | null = resolveStoryHandoffDetail(
      this.detail,
      this.pendingDetailAfterHero,
      this.pendingDetailSeqAfterHero,
      this.currentBvid,
      this.videoSessionSeq,
      null
    );
    const d: VideoDetailModel | null = authDetail ?? resolveEffectiveDetailSnapshot(
      this.detail,
      this.pendingDetailAfterHero,
      this.pendingDetailSeqAfterHero,
      this.currentBvid,
      this.videoSessionSeq,
      false
    );
    const card: VideoCardItem = {
      id: 'story_from_player_' + this.currentBvid,
      bvid: this.currentBvid,
      aid: d !== null ? d.aid : this.param.aid,
      cid: this.currentCid,
      title: d !== null ? d.title : this.param.title,
      cover: d !== null && d.cover !== '' ? d.cover : this.param.cover,
      ownerName: d !== null && d.ownerName !== '' ? d.ownerName : this.param.ownerName,
      ownerMid: d !== null && d.ownerMid > 0 ? d.ownerMid : this.param.ownerMid,
      ownerFace: d !== null && d.ownerFace !== '' ? d.ownerFace : this.param.ownerFace,
      viewCount: d !== null && d.viewCount > 0 ? d.viewCount : (this.param.viewCount ?? 0),
      danmakuCount: d !== null ? d.danmakuCount : 0,
      likeCount: this.likeCount > 0 ? this.likeCount : (d !== null ? d.likeCount : 0),
      replyCount: this.commentServerTotal > 0
        ? this.commentServerTotal
        : (authDetail !== null ? authDetail.replyCount : (d !== null && d.replyCount > 0 ? d.replyCount : undefined)),
      favoriteCount: authDetail !== null
        ? authDetail.favoriteCount
        : (d !== null && d.favoriteCount > 0 ? d.favoriteCount : undefined),
      duration: Math.round(this.durationMs / 1000),
      pubdate: d !== null ? d.pubdate : 0,
      tname: d !== null ? d.tname : '',
      badgeText: '',
      isLive: false,
      roomId: 0,
      progressSec: Math.round(this.currentMs / 1000),
      width: this.videoW,
      height: this.videoH
    };
    this.pageActive = false;
    if (this.avCtrl !== null) {
      this.avCtrl.silenceAndPauseNow(false);
    }
    HeroTransition.clearPendingPlayerSource();
    HeroTransition.clearPendingStorySource();
    const sp: StoryRouteParam = { initialItems: [card], startIndex: 0 };
    pushFreshStoryRoute(this.stack, sp);
  }

  private triggerStackDoubleSeek(side: string, seekSec: number): void {
    this.gestureHud.triggerStackDoubleSeek(side, seekSec);
  }

  private resolveDefaultAspectMode(isPortrait: boolean): string { return playerResolveDefaultAspectMode(isPortrait); }

  private applyAspectMode(next: string): void {
    this.userOverrodeAspectInVideo = true;
    this.aspectMode = next;
    this.resetVideoZoom(false);
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.lockAspectRatio) {
      if (this.isPortraitVideo()) {
        cfg.portraitAspectRatio = next;
      } else {
        cfg.landscapeAspectRatio = next;
        cfg.savedAspectRatio = next;
      }
      PrefsStore.saveSettings(cfg);
    }
    Haptics.tick();
    Toast.playerInfo('画面比例：' + aspectLabelOf(next));
  }

  private cycleAspectRatio(): void {
    const idx: number = ASPECT_MODES.indexOf(this.aspectMode);
    const next: string = ASPECT_MODES[(idx + 1) % ASPECT_MODES.length];
    this.applyAspectMode(next);
  }

  private aspectLabel(): string {
    return aspectLabelOf(this.aspectMode);
  }

  private setLoopMode(mode: string): void {
    this.playLoopMode = mode;
    if (this.avCtrl !== null) {
      this.avCtrl.setLooping(mode === 'single');
    }
    const cfg: AppSettings = PrefsStore.settings();
    cfg.playLoopMode = mode;
    PrefsStore.saveSettings(cfg);
    Haptics.tick();
    Toast.playerInfo('播放模式：' + loopModeLabel(mode));
  }

  private currentProgressBarMode(): string {
    if (this.hidePlayerProgressBar) {
      return 'hidden';
    }
    return this.hiddenBottomProgress ? 'always' : 'controls_only';
  }

  private shouldShowHiddenBottomProgress(): boolean {
    return !this.hidePlayerProgressBar && this.hiddenBottomProgress;
  }

  /** 全屏/分栏底部常驻细进度条水平内缩：避让屏幕底部圆角裁切（非全屏小窗播放或自由多窗不缩进） */
  private hiddenBottomProgressHorizontalInset(isLeft: boolean): number {
    if (SafeArea.isCurrentMultiWindow()) {
      return 0;
    }
    const cornerR: number = isLeft ? this.screenCornerBL : this.screenCornerBR;
    if (cornerR <= 0) {
      return 0;
    }
    if (this.isFullscreen) {
      const distFromBottom: number = (this.isPortraitFullscreen() && this.portraitFsProgressPos === 'safe')
        ? this.bottomInset
        : 0;
      const raw: number = SafeArea.cornerHorizontalInsetVp(cornerR, distFromBottom);
      const maxInset: number = Math.min(56, Math.max(0, Math.floor(this.stageW * 0.16)));
      return Math.min(maxInset, raw);
    }
    if (this.isWideSplitLayout() && isLeft) {
      const raw: number = SafeArea.cornerHorizontalInsetVp(cornerR, 0);
      const maxInset: number = Math.min(48, Math.max(0, Math.floor(this.stageW * 0.14)));
      return Math.min(maxInset, raw);
    }
    return 0;
  }

  /** 播放控制栏底部的左右内边距：自动避让屏幕底部圆角，支持自定义边距覆盖 */
  private controlsBottomHorizontalPad(isLeft: boolean): number {
    const bottomPad: number = this.effectiveControlsBottomPad();
    const cornerR: number = isLeft ? this.screenCornerBL : this.screenCornerBR;
    const cornerNeed: number = SafeArea.cornerHorizontalInsetVp(cornerR, bottomPad);
    return resolveFsBottomSidePad(
      this.isFullscreen,
      this.isLandscapeFullscreen(),
      SafeArea.isCurrentMultiWindow(),
      cornerNeed,
      this.playerLayout()
    );
  }

  private setProgressBarMode(mode: string): void {
    const normalized: string = (mode === 'hidden' || mode === 'controls_only') ? mode : 'always';
    if (normalized === this.currentProgressBarMode()) {
      return;
    }
    Haptics.tick();
    if (normalized === 'hidden') {
      this.isDraggingSlider = false;
      this.sliderBarTouchActive = false;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (normalized === 'hidden') {
      cfg.hidePlayerProgressBar = true;
      cfg.hiddenBottomProgress = false;
    } else if (normalized === 'controls_only') {
      cfg.hidePlayerProgressBar = false;
      cfg.hiddenBottomProgress = false;
    } else {
      cfg.hidePlayerProgressBar = false;
      cfg.hiddenBottomProgress = true;
    }
    PrefsStore.saveSettings(cfg);
    if (normalized === 'hidden') {
      Toast.playerOk('已隐藏播放进度条（仍支持横滑调进度）');
    } else if (normalized === 'controls_only') {
      Toast.playerOk('已隐藏底部常驻细进度条（唤出控制栏时显示）');
    } else {
      Toast.playerOk('已恢复显示播放进度条');
    }
  }

  private toggleHideProgressBarQuick(): void {
    if (this.currentProgressBarMode() === 'hidden') {
      this.setProgressBarMode('always');
    } else {
      this.setProgressBarMode('hidden');
    }
  }

  private normalizeFsClockMode(): string {
    return normalizeFullscreenClockMode(this.fullscreenClockMode);
  }

  private fsStatusFlags(): FsStatusItemFlags {
    return fsStatusResolveFlags(this.fullscreenClockShowTime, this.fullscreenClockShowBattery, this.fullscreenClockShowNetwork);
  }

  private isFsStatusTimeEnabled(): boolean {
    return this.fsStatusFlags().time;
  }

  private isFsStatusBatteryEnabled(): boolean {
    return this.fsStatusFlags().battery;
  }

  private isFsStatusNetworkEnabled(): boolean {
    return this.fsStatusFlags().network;
  }

  private shouldShowFsClockInTopBar(): boolean {
    return this.isFullscreen && this.normalizeFsClockMode() !== 'off';
  }

  private fsStatusPlacement(): FsStatusResolvedPlacement {
    const autoInline: boolean = fsStatusShowInlineInTopBar({
      inTopBar: this.shouldShowFsClockInTopBar(),
      itemCount: fsStatusItemCount(this.fsStatusFlags()),
      cleanTitleBar: this.isCleanTitleBarMode(),
      stageW: this.stageW,
      wideFullscreenBar: this.isWideFullscreenBar()
    });
    return resolveFsStatusPlacement(this.shouldShowFsClockInTopBar(), autoInline, this.playerLayout());
  }

  private onlinePillPlacement(): OnlinePillResolvedPlacement {
    return resolveOnlinePillPlacement(
      this.shouldShowOnlineWatching(),
      this.isFullscreen || this.isWideSplitLayout(),
      this.pickedDanmaku !== null,
      this.showOnlinePillInlineInTopBar(),
      this.playerLayout()
    );
  }

  private showFsClockInlineInTopBar(): boolean {
    return this.fsStatusPlacement().topInline;
  }

  private showFsClockInSecondRow(): boolean {
    const p: FsStatusResolvedPlacement = this.fsStatusPlacement();
    return (p.topSecondRight || p.topSecondLeft) && this.pickedDanmaku === null;
  }

  private lockBtnVisibility(): LockButtonVisibility {
    const cfg: AppSettings = this.playbackRev >= 0 ? PrefsStore.settings() : PrefsStore.settings();
    return resolveLockButtonVisibility(
      cfg.showFullscreenLockBtn,
      cfg.fullscreenRightLock,
      cfg.playerLayout.lockBtnSide,
      this.screenLocked
    );
  }

  private shouldShowFsClockFloating(): boolean {
    return this.isFullscreen &&
      this.normalizeFsClockMode() === 'always' &&
      (!this.controlsVisible || this.screenLocked) &&
      !this.isVideoCollapsedActive() &&
      this.pickedDanmaku === null &&
      !this.heroActive &&
      !this.heroPopFrozen;
  }

  private fsClockFloatingPadding(): Padding {
    const layout: PlayerControlLayoutConfig = this.playerLayout();
    const isLandscape: boolean = this.isLandscapeFullscreen();
    const baseSide: number = isLandscape ? resolveFsTopSidePad(true, layout) : 12;
    const baseTop: number = this.topOverlaySafePad() + resolveFsClockFloatEdgePad(isLandscape, layout);
    const insets: FsClockFloatingCornerInsets = geoFsClockFloatingCornerInsets({
      vp: this.layoutVp(),
      foldable: SafeArea.isFoldableDevice(),
      cutout: parseCutoutSnapshot(this.cutoutBoundsVp),
      itemCount: fsStatusItemCount(this.fsStatusFlags()),
      wideBar: this.isWideFullscreenBar(),
      corner: layout.fsClockFloatPos,
      baseTopOverride: baseTop,
      baseSideOverride: baseSide
    });
    return {
      top: insets.top,
      left: insets.left,
      right: insets.right
    };
  }

  /** 释放全屏状态信息的整分钟定时器、电量广播订阅与网络监听 */
  private clearFsClockTimer(): void {
    this.fsStatus.release();
  }

  private syncFsClockTimer(refreshNow: boolean): void {
    if (this.fsStatus.onMinuteTick === null) {
      this.fsStatus.onMinuteTick = () => {
        this.syncFsClockTimer(true);
      };
    }
    const mode: string = this.normalizeFsClockMode();
    const shouldRun: boolean = fsStatusShouldRunTimer({
      mode: mode,
      isFullscreen: this.isFullscreen,
      pageDisposed: this.pageDisposed,
      pageActive: this.pageActive,
      appBackgrounded: this.appBackgrounded,
      controlsVisible: this.controlsVisible,
      screenLocked: this.screenLocked,
      videoCollapsedActive: this.isVideoCollapsedActive()
    });
    this.fsStatus.sync(this.fsStatusFlags(), mode !== 'off' && this.isFullscreen, shouldRun, refreshNow);
  }

  private onFullscreenClockModeChange(): void {
    this.syncFsClockTimer(true);
  }

  private onScreenLockedChange(): void {
    this.syncFsClockTimer(this.screenLocked && this.normalizeFsClockMode() === 'always');
  }

  private setFullscreenClockMode(mode: string): void {
    const normalized: string = normalizeFullscreenClockMode(mode);
    if (normalized === this.normalizeFsClockMode()) {
      return;
    }
    Haptics.tick();
    const cfg: AppSettings = PrefsStore.settings();
    cfg.fullscreenClockMode = normalized;
    PrefsStore.saveSettings(cfg);
    this.syncFsClockTimer(true);
    const itemsDesc: string = fullscreenStatusItemsSummary(
      this.isFsStatusTimeEnabled(),
      this.isFsStatusBatteryEnabled(),
      this.isFsStatusNetworkEnabled()
    );
    if (normalized === 'always') {
      Toast.playerOk('已开启全屏常驻显示（' + itemsDesc + '）');
    } else if (normalized === 'controls_only') {
      Toast.playerOk('已开启全屏控条显示（' + itemsDesc + '）');
    } else {
      Toast.playerOk('已关闭全屏状态信息显示');
    }
  }

  private toggleFullscreenStatusItem(item: 'time' | 'battery' | 'network'): void {
    const curTime: boolean = this.isFsStatusTimeEnabled();
    const curBat: boolean = this.isFsStatusBatteryEnabled();
    const curNet: boolean = this.isFsStatusNetworkEnabled();
    let nextTime: boolean = curTime;
    let nextBat: boolean = curBat;
    let nextNet: boolean = curNet;
    if (item === 'time') {
      nextTime = !curTime;
    } else if (item === 'battery') {
      nextBat = !curBat;
    } else {
      nextNet = !curNet;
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
    this.syncFsClockTimer(true);
    Toast.playerOk('已更新全屏显示：' + fullscreenStatusItemsSummary(nextTime, nextBat, nextNet));
  }

  private setFullscreenStatusSide(side: 'top_right' | 'top_left'): void {
    Haptics.tick();
    const cfg: AppSettings = PrefsStore.settings();
    cfg.playerLayout = applyFsStatusQuickSide(cfg.playerLayout, side);
    PrefsStore.saveSettings(cfg);
    Toast.playerOk(side === 'top_left'
      ? '已将全屏时间与状态切至左上角'
      : '已恢复全屏时间与状态在右上角显示');
  }

  private clearSleepTimer(): void {
    this.sessionScope.cancelPage('ui.sleep');
    this.sleepRemainSec = 0;
  }

  private setSleepTimer(minutes: number): void {
    this.clearSleepTimer();
    this.sleepModeMin = minutes;
    Haptics.tick();
    if (minutes === 0) {
      Toast.playerInfo('已关闭定时暂停');
      return;
    }
    if (minutes === -1) {
      Toast.playerInfo('定时关闭：播完当前集后暂停');
      return;
    }
    this.sleepRemainSec = minutes * 60;
    Toast.playerInfo('已设置 ' + minutes + ' 分钟后自动暂停');
    this.sessionScope.schedulePageInterval('ui.sleep', 1000, () => {
      if (this.sleepRemainSec > 1) {
        this.sleepRemainSec -= 1;
      } else {
        this.clearSleepTimer();
        this.sleepModeMin = 0;
        if (this.avCtrl !== null) {
          this.avCtrl.pause();
        }
        Toast.playerInfo('定时时间已到，已暂停播放');
      }
    });
  }

  private isCustomSleepActive(): boolean {
    return this.sleepModeMin > 0 && SLEEP_MINUTES.indexOf(this.sleepModeMin) < 0;
  }

  private adjustCustomSleepDraft(delta: number): void {
    const parsed: number = parseInt(this.sleepCustomInput.trim(), 10);
    const base: number = Number.isFinite(parsed) && parsed > 0 ? parsed : 45;
    const next: number = Math.max(1, Math.min(1440, base + delta));
    this.sleepCustomInput = String(next);
    Haptics.tick();
  }

  private applyCustomSleepTimer(): void {
    const raw: string = this.sleepCustomInput.trim();
    const mins: number = parseInt(raw, 10);
    if (!/^\d+$/.test(raw) || !Number.isFinite(mins) || mins < 1 || mins > 1440) {
      Toast.info('请输入 1 ~ 1440 分钟的整数');
      return;
    }
    this.sleepCustomEditorOpen = false;
    this.setSleepTimer(mins);
  }

  private async toggleAudioOnlyMode(): Promise<void> {
    const next: boolean = !this.audioOnlyMode;
    this.audioOnlyMode = next;
    if (this.param.isLive !== true && PrefsStore.settings().rememberAudioOnlyMode) {
      PrefsStore.saveRememberedAudioOnlyMode(next);
    }
    this.playError = '';
    if (next) {
      this.dismissPickedDanmaku();
      this.resetVideoZoom(false);
    } else if (this.param.isLive !== true) {
      this.dmHitBridge.setTimeMs(this.currentMs);
      this.danmakuSeekRev += 1;
      if (this.danmakuOn && this.currentCid > 0) {
        this.ensureDanmakuForMs(Math.max(0, this.currentMs), true);
      }
    }
    this.syncAutoSystemPiP();
    if (this.vrModeActive) {
      this.vrCtrl.setPaused(next);
    }
    this.syncColorDisplayState();
    this.colorHost.setPausedIfActive(next);
    Haptics.toggle(next);
    if (this.streamBundle !== null && this.avCtrl !== null) {
      this.isBuffering = true;
      const pos: number = this.currentMs;
      const safeQn: number = (this.currentQuality > 0 && this.currentQuality < 30000) ? this.currentQuality : 80;
      await this.avCtrl.playBundle(
        this.streamBundle,
        safeQn,
        this.streamBundle.durlFallbackUrl,
        pos,
        true,
        next,
        false,
        false,
        undefined,
        true
      );
      if (this.pageDisposed || this.audioOnlyMode !== next) {
        return;
      }
      Toast.playerOk(next ? '已切换「听视频」纯音频省流模式' : '已恢复视频画面');
    } else if (this.activeLocalFilePath !== '' && this.avCtrl !== null) {
      this.isBuffering = true;
      const pos: number = this.currentMs;
      await this.avCtrl.loadDirectUrl(this.activeLocalFilePath, pos, true, false, next);
      if (this.pageDisposed || this.audioOnlyMode !== next) {
        return;
      }
      Toast.playerOk(next ? '已切换「听视频」本地音频模式' : '已恢复本地视频画面');
    } else {
      Toast.playerOk(next ? '已切换「听视频」模式' : '已恢复视频画面');
    }
  }

  private hasPreloadedAudioStream(): boolean {
    return this.activeLocalFilePath !== '' || (this.streamBundle !== null &&
      (this.streamBundle.dashAudios.length > 0 || this.streamBundle.durlFallbackUrl !== ''));
  }

  private handleQuickAudioBtnTrigger(trigger: 'tap' | 'long_press'): void {
    const canMusic: boolean = playerCanHandoffToMusicPage(
      this.param.isLive === true,
      this.currentBvid,
      this.hasPreloadedAudioStream()
    );
    const act: PlayerQuickAudioAction = playerResolveQuickAudioAction(
      trigger,
      this.param.isLive === true,
      this.audioOnlyMode,
      this.playerAudioQuickTarget,
      canMusic
    );
    if (act === 'open_music_page') {
      this.handoffToBackgroundListen(true);
    } else if (act === 'toggle_in_player') {
      void this.toggleAudioOnlyMode();
    }
  }

  /** 将当前视频无缝移交至全局独立「听」引擎并退出视频页；openPlayerPage=true 时一步直达全屏听音乐页 */
  private handoffToBackgroundListen(openPlayerPage: boolean = false): void {
    if (this.popCommitted || this.openingInAppPip || this.pageDisposed) {
      return;
    }
    const canMusic: boolean = playerCanHandoffToMusicPage(
      this.param.isLive === true,
      this.currentBvid,
      this.hasPreloadedAudioStream()
    );
    if (!canMusic) {
      Toast.info('当前内容暂不支持转入听音乐页，已切换页内听视频');
      if (!this.audioOnlyMode) {
        void this.toggleAudioOnlyMode();
      }
      return;
    }
    Haptics.tap();
    this.moreSheetOpen = false;
    this.fsFloatingPanel = '';
    this.layoutAdjustOpen = false;
    this.resetTransientGestureState();
    this.persistCurrentProgressNow();
    this.progressPersistedOnExit = true;
    const pos: number = this.avCtrl !== null ? this.avCtrl.getCurrentPosMs() : this.currentMs;
    const card: VideoCardItem = {
      id: 'pl_' + this.currentBvid + '_' + String(this.currentCid),
      bvid: this.currentBvid,
      aid: this.currentAid,
      cid: this.currentCid,
      title: this.detail !== null && this.detail.title !== '' ? this.detail.title : this.param.title,
      cover: this.detail !== null && this.detail.cover !== '' ? this.detail.cover : this.param.cover,
      ownerName: this.detail !== null && this.detail.ownerName !== '' ? this.detail.ownerName : this.param.ownerName,
      ownerMid: this.detail !== null && this.detail.ownerMid > 0 ? this.detail.ownerMid : this.param.ownerMid,
      ownerFace: this.detail !== null && this.detail.ownerFace !== '' ? this.detail.ownerFace : this.param.ownerFace,
      viewCount: this.detail !== null ? this.detail.viewCount : 0,
      danmakuCount: 0,
      likeCount: 0,
      duration: this.detail !== null && this.detail.duration > 0 ? this.detail.duration : this.param.duration,
      pubdate: 0,
      tname: this.detail !== null ? this.detail.tname : '',
      badgeText: '',
      isLive: this.param.isLive === true,
      roomId: this.param.roomId ?? 0,
      progressSec: 0,
      localFilePath: this.activeLocalFilePath !== '' ? this.activeLocalFilePath : undefined,
      preferOffline: this.activeLocalFilePath !== '' ? true : undefined,
      offlineQualityLabel: this.activeOfflineQualityLabel !== '' ? this.activeOfflineQualityLabel : undefined
    };
    const queueRes: AudioHandoffQueueResult = playerBuildAudioHandoffQueue(
      card,
      this.currentCid,
      this.playlistItems,
      this.playlistIdx,
      this.detail !== null ? this.detail.pages : [],
      this.effectiveSeasonEpisodes(),
      this.detail !== null && this.detail.isBangumi === true,
      this.effectiveSeasonTitle()
    );
    if (this.heroPushRunning) {
      this.finishActiveHeroPushIfAny();
    }
    HeroTransition.clearPendingPlayerSource();
    const wasFullscreen: boolean = this.isFullscreen;
    this.popCommitted = true;
    this.pageActive = false;
    SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    if (wasFullscreen) {
      this.isFullscreen = false;
      this.screenLocked = false;
      void SafeArea.setFullscreenPlayer(false, false, false, true);
    }
    if (this.avCtrl !== null) {
      void this.avCtrl.teardownStandbyPiP();
      this.avCtrl.silenceAndPauseNow(true);
    }
    void AudioPlayerManager.shared().handoffFromVideoPlayer(
      card,
      pos,
      queueRes.cards,
      queueRes.index,
      this.streamBundle
    );
    this.stack.pop();
    if (openPlayerPage) {
      const delayMs: number = playerAudioHandoffOpenMusicDelayMs(wasFullscreen);
      if (delayMs <= 0) {
        AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_SHEET_OPEN, true);
      } else {
        setTimeout(() => {
          if (AppStorage.get<boolean>(StorageKeys.AUDIO_ACTIVE) === true) {
            AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_SHEET_OPEN, true);
          }
        }, delayMs);
      }
      Toast.playerOk('已转入「听音乐」模式');
    } else {
      Toast.playerOk('已转入全局「听」后台收听');
    }
  }

  private shouldKeepScreenOn(): boolean {
    return playerShouldKeepScreenOn({
      keepScreenOnEnabled: PrefsStore.settings().keepScreenOn,
      pageDisposed: this.pageDisposed,
      pageActive: this.pageActive,
      appBackgrounded: this.appBackgrounded,
      popCommitted: this.popCommitted,
      enteringPip: this.enteringPip,
      openingInAppPip: this.openingInAppPip,
      audioOnlyMode: this.audioOnlyMode,
      playError: this.playError,
      dataSaverHold: this.dataSaverHold,
      cellularConfirmHold: this.cellularConfirmHold,
      isPlaying: this.isPlaying,
      isBuffering: this.isBuffering,
      isFullscreen: this.isFullscreen
    });
  }

  private syncKeepScreenOnState(force: boolean = false): void {
    if (this.shouldKeepScreenOn()) {
      SafeArea.enterKeepScreenOn(this.keepScreenOnToken);
      if (force) {
        void SafeArea.syncKeepScreenOnAsync(true);
      }
    } else {
      SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
    }
  }

  private onKeepScreenOnDepChange(): void {
    this.syncKeepScreenOnState(false);
  }

  private onFullscreenStateChange(): void {
    if (this.isFullscreen) {
      SafeArea.refreshCutout();
    }
    this.syncKeepScreenOnState(false);
    this.syncPlayerBottomFabState(false);
    this.syncFsClockTimer(true);
    this.ensurePlayerKeyFocus(80);
  }

  private onSystemInsetsChange(): void {
    if (this.pageDisposed || !this.pageActive || this.isFullscreen || this.windowRotating ||
      this.isOrientationTransitioning || this.pendingEnterFsToLandscape || this.pendingExitFsToPortrait) {
      return;
    }
    this.refreshPanelMetrics(false);
  }

  private refreshPanelMetrics(force: boolean = false): void {
    if (!force && (this.isFullscreen || this.pendingEnterFsToLandscape || this.pendingExitFsToPortrait)) {
      return;
    }
    const next: PlayerPanelMetrics = computePlayerPanelMetrics({
      winW: this.winWidthVp > 100 ? this.winWidthVp : 390,
      winH: this.winHeightVp > 100 ? this.winHeightVp : 844,
      topInset: this.topInset,
      bottomInset: this.bottomInset,
      isLive: this.param.isLive === true,
      videoW: this.videoW,
      videoH: this.videoH,
      largeScreen: SafeArea.isLargeScreenFormFactor(),
      dualSettingOn: this.playerBottomDualColumn,
      hasCommentsTab: this.hasPanelTab('comments'),
      wideSplitRatio: this.playerWideSplitRatio,
      portraitSplitRatio: this.portraitSplitRatio,
      dragStageWidthVp: this.splitDragStageW
    });
    if (!playerPanelMetricsEqual(this.panelMetrics, next)) {
      this.panelMetrics = next;
    }
  }

  private syncPanelViewportIfVisible(): void {
    this.refreshPanelMetrics(false);
  }

  private onDanmakuSettingsRev(): void {
    this.syncDanmakuStateFromPrefs();
  }

  private onFilterSettingsRev(): void {
    this.syncAiCommentGuardFromPrefs();
  }

  private onPlaybackSettingsRev(): void {
    if (this.param.isLive !== true && this.currentBvid !== '') {
      this.loadSponsorSegments(this.currentBvid, this.currentCid, this.videoSessionSeq, false);
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (this.playLoopMode !== cfg.playLoopMode) {
      this.playLoopMode = cfg.playLoopMode;
      if (this.avCtrl !== null) {
        this.avCtrl.setLooping(this.playLoopMode === 'single');
      }
    }
    if (cfg.aiSummaryOn && this.aiError.indexOf('已在设置中关闭') >= 0) {
      this.aiError = '';
    }
    const officialTracksForSync: SubtitleTrackMeta[] = this.officialSubtitleTracks();
    const subSync: SubtitleExternalSyncResult = playerResolveSubtitleExternalSync(
      this.lastGlobalSubtitleOn,
      this.lastSubtitlePref,
      this.subtitleOn,
      this.activeSubIdx,
      this.userPickedSubtitleManually,
      officialTracksForSync.length > 0,
      cfg.subtitleOn,
      cfg.subtitlePref
    );
    this.lastGlobalSubtitleOn = subSync.nextLastGlobalSubtitleOn;
    this.lastSubtitlePref = subSync.nextLastSubtitlePref;
    this.userPickedSubtitleManually = subSync.nextUserPickedManually;
    if (subSync.subOnChanged) {
      this.subtitleOn = subSync.nextSubtitleOn;
      if (subSync.shouldClearCurrent) {
        this.activeSubIdx = -1;
        this.secondarySubIdx = -1;
        this.subtitleCues = [];
        this.secondarySubtitleCues = [];
        this.activeSubtitleText = '';
        this.activeSecondarySubText = '';
      }
    }
    if (subSync.shouldAutoApply) {
      this.applyAutoSubtitlePreference(officialTracksForSync, this.currentCid);
    }
    this.autoRotateMode = resolveAutoRotateMode(cfg);
    this.autoRotateLargeScreenFs = cfg.autoRotateLargeScreenFullscreen;
    this.autoRotateReturnComments = cfg.autoRotateReturnComments;
    this.autoSystemPipEnabled = cfg.autoSystemPipOnBackground;
    void SafeArea.syncPlayerAutoRotatePolicy(cfg.autoRotatePlayer, this.isFullscreen, this.isPortraitVideo());
    this.syncGravitySensorWatch();
    this.syncAutoSystemPiP();
    if (cfg.autoRotatePlayer) {
      this.syncAutoFullscreenFromWindow(true);
    }
    this.syncPanelTabsFromPrefs(cfg, this.pageActive && !this.isFullscreen);
    this.syncDualColumnLayoutState();
    this.syncKeepScreenOnState(true);
    this.colorHost.resetFailuresIfPrefChanged(cfg.sdrFullColorMode);
    this.syncColorDisplayState();
  }

  private onAppForegroundResume(): void {
    if (!this.pageActive || this.pageDisposed || this.openingInAppPip || this.popCommitted) {
      return;
    }
    this.appBackgrounded = false;
    this.resetTransientGestureState();
    if (!this.heroActive && this.heroPageOpacity < 1) {
      this.heroPageOpacity = 1;
      this.heroPageScale = 1;
      this.heroPageTy = 0;
    }
    if (!this.switchingVideoSession && !this.isDraggingSlider &&
      this.latestTimeUpdateSessionSeq === this.videoSessionSeq && this.latestTimeUpdateMs >= 0) {
      this.lastUiTimeSyncTs = Date.now();
      this.currentMs = this.latestTimeUpdateMs;
      if (!this.audioOnlyMode) {
        this.dmHitBridge.setTimeMs(this.latestTimeUpdateMs);
      }
      this.syncSubtitleAtMs(this.latestTimeUpdateMs);
      if (this.viewPoints.length > 0) {
        this.syncActiveChapterIndex(this.latestTimeUpdateMs);
      }
    }
    if (this.avCtrl !== null) {
      if (!this.avCtrl.isPipActive()) {
        this.enteringPip = false;
      }
      const liveSid: string = this.queryLiveSurfaceId();
      const effectivePlaying: boolean = this.avCtrl.isEffectiveUiPlaying();
      this.isPlaying = effectivePlaying;
      if (effectivePlaying || this.avCtrl.isUserPaused()) {
        this.playStartPending = false;
        this.silentPausedByDoubleTap = false;
      }
      if (!effectivePlaying) {
        this.isBuffering = false;
      }
      this.avCtrl.reconcileUiStateNow();
      void this.avCtrl.handleForegroundReturn(liveSid);
    }
    SafeArea.syncWindowBackground(this.isFullscreen ? '#000000' : this.playerPanelSurfaceBg(), false);
    SafeArea.scheduleSettledInsetsRefresh();
    this.syncKeepScreenOnState(true);
    this.colorHost.setPausedIfActive(this.audioOnlyMode);
    if (this.colorHost.wantWideGamut()) {
      SafeArea.enterWideGamut(this.wideGamutToken);
    }
    this.syncGravitySensorWatch();
    this.syncAutoSystemPiP();
    this.syncFsClockTimer(true);
  }

  private syncAiCommentGuardFromPrefs(): void {
    const prevLen: number = this.comments.length;
    const upMid: number = this.resolveCurrentOwnerMid();
    const res: CommentAiSyncResult = this.commentCtrl.syncAiFilterPrefs(
      upMid, this.comments, this.subReplies, this.commentFilteredOutCount, this.commentLoadError, this.subRoot
    );
    if (!res.changed) {
      return;
    }
    const blockOnly: boolean = res.blockOnlyChanged === true;
    if (!blockOnly) {
      this.unfoldedAiCommentIds = [];
    }
    if (res.subRootBlocked === true) {
      this.reopenSubSheetOnReturn = false;
      this.closeSubReplySheet(true);
    }
    const targetOid: string = this.loadedCommentOid !== '' ? this.loadedCommentOid : this.resolveCommentOid(this.currentBvid);
    if (res.needReload && targetOid !== '') {
      void this.loadVideoComments(targetOid, this.commentSortMode, this.videoSessionSeq);
      if (res.subRootBlocked !== true && this.subSheetOpen && !this.subSheetDismissing && this.subRoot !== null) {
        this.openSubReplies(this.subRoot, true, true);
      }
      return;
    }
    if (res.nextMain !== null) {
      this.comments = res.nextMain;
      if (res.nextMain.length === 0 && prevLen > 0) {
        this.commentFilteredOutCount = prevLen;
      }
      if (!blockOnly) {
        this.scheduleMainAvatarScan(this.comments, true);
      }
    }
    if (res.subRootBlocked !== true && res.nextSub !== null) {
      this.subReplies = res.nextSub;
      if (!blockOnly) {
        this.scheduleSubAvatarScan(this.subReplies, true);
      }
    }
    if (res.subRootBlocked !== true && this.subDialogReplies.length > 0) {
      this.subDialogReplies = blockOnly
        ? HomeFilterEngine.filterLocalBlockedComments(this.subDialogReplies)
        : HomeFilterEngine.reapplyCommentFilter(this.subDialogReplies, upMid, true);
    }
  }

  private isAiUnfolded(key: string): boolean {
    return this.unfoldedAiCommentIds.indexOf(key) >= 0;
  }

  private unfoldAiComment(key: string): void {
    this.unfoldedAiCommentIds = appendUniqueId(this.unfoldedAiCommentIds, key);
  }

  private isAiFolded(c: CommentItem, key: string): boolean {
    return AiCommentGuard.shouldFold(c, this.aiCommentFilterMode, this.aiCommentThreshold, this.isAiUnfolded(key));
  }

  private blockAiCommentUser(c: CommentItem, forceAsk: boolean = false): void {
    this.commentCtrl.blockAiCommentUser(c, this.loadedCommentOid, 1, (mid: number) => {
      this.comments = AiCommentGuard.removeMidFromList(this.comments, mid);
      this.subReplies = AiCommentGuard.removeMidFromList(this.subReplies, mid);
      this.subDialogReplies = AiCommentGuard.removeMidFromList(this.subDialogReplies, mid);
      if (this.subRoot !== null && this.subRoot.mid > 0 && this.subRoot.mid === mid) {
        this.reopenSubSheetOnReturn = false;
        this.closeSubReplySheet(true);
      }
    }, forceAsk);
  }

  private batchBlockAiCommentMids(mids: number[]): void {
    if (mids.length === 0) {
      return;
    }
    this.comments = AiCommentGuard.removeMidsFromList(this.comments, mids);
    this.subReplies = AiCommentGuard.removeMidsFromList(this.subReplies, mids);
    this.subDialogReplies = AiCommentGuard.removeMidsFromList(this.subDialogReplies, mids);
  }

  private scheduleMainAvatarScan(list: CommentItem[], resetScope: boolean): void {
    this.commentCtrl.scheduleMainAvatarScan(
      list, this.resolveCurrentOwnerMid(), () => this.comments, (next: CommentItem[]) => { this.comments = next; }, resetScope
    );
  }

  private scheduleSubAvatarScan(list: CommentItem[], resetScope: boolean): void {
    AiCommentGuard.scheduleGreyZoneScan(
      this.commentCtrl.aiSubScopeKey,
      list,
      this.resolveCurrentOwnerMid(),
      (rpid: string, newScore: number, newReason: string, mode: string) => {
        if (this.pageDisposed) {
          return;
        }
        const next: CommentItem[] | null = AiCommentGuard.applyAvatarHitToList(
          this.subReplies, rpid, newScore, newReason, mode
        );
        if (next !== null) {
          this.subReplies = next;
        }
        if (this.subDialogReplies.length > 0) {
          const nextDlg: CommentItem[] | null = AiCommentGuard.applyAvatarHitToList(
            this.subDialogReplies, rpid, newScore, newReason, mode
          );
          if (nextDlg !== null) {
            this.subDialogReplies = nextDlg;
          }
        }
      },
      resetScope,
      true
    );
  }

  private syncDanmakuStateFromPrefs(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const turnedOn: boolean = !this.danmakuOn && cfg.danmakuOn;
    if (this.danmakuOn !== cfg.danmakuOn) {
      this.danmakuOn = cfg.danmakuOn;
    }
    const nextPrefs: DanmakuPrefsSnapshot = danmakuPrefsFromSettings(cfg);
    if (!danmakuPrefsEqual(this.dmPrefs, nextPrefs)) {
      this.dmPrefs = nextPrefs;
    }
    if (!cfg.danmakuClickEnabled && this.pickedDanmaku !== null) {
      this.dismissPickedDanmaku();
    }
    if (this.param.isLive !== true && this.danmakuOn && !this.audioOnlyMode && this.currentCid > 0 &&
      (turnedOn || this.danmakus.length === 0)) {
      this.ensureDanmakuForMs(Math.max(0, this.currentMs), true);
    }
  }

  private resetDanmakuForCidChange(): void {
    this.danmakus = [];
    this.dmHitBridge.setItems([]);
    this.loadedDmSegments.clear();
    this.loadingDmSegments.clear();
    this.dmSegFailAt.clear();
    this.pendingDanmakuSegAfterTransition = null;
    this.pendingDanmakuCidAfterTransition = 0;
    this.resetDanmakuLikeCache();
  }

  private effectiveDanmakuArea(): number {
    return danmakuEffectiveArea(this.dmPrefs, this.param.isLive === true);
  }

  private danmakuBottomAvoidVp(): number {
    if (!this.dmPrefs.bottomAvoidSub) {
      return 10;
    }
    const hasSub: boolean = this.subtitleOn && !this.audioOnlyMode &&
      (this.activeSubtitleText !== '' || this.activeSecondarySubText !== '');
    if (hasSub) {
      const cap: number = Math.max(88, Math.round(this.effectiveStageH() * 0.55));
      const dynamicAvoid: number = this.effectiveSubtitleBottomPad() + 44;
      return Math.min(cap, Math.max(this.controlsVisible ? 104 : 62, dynamicAvoid));
    }
    return this.controlsVisible ? 52 : 10;
  }

  private saveDanmakuPrefs(): void {
    const cfg: AppSettings = PrefsStore.settings();
    danmakuWritePrefsToSettings(cfg, this.danmakuOn, this.dmPrefs);
    PrefsStore.saveSettings(cfg);
  }

  private resetDanmakuLikeCache(): void {
    this.dmLikeStats.clear();
    this.dmLikePending.clear();
    this.dmStatsFetched.clear();
    this.dmListQuery = '';
    this.dmListAnchorMs = 0;
    this.dismissPickedDanmaku();
    this.dmLikeRev += 1;
  }

  private canLikeDanmaku(dm: DanmakuItem): boolean {
    return this.param.isLive !== true && this.currentCid > 0 && BiliDanmakuApi.isRealDanmakuId(dm.id);
  }

  private isDanmakuLiked(dm: DanmakuItem): boolean {
    const _rev: number = this.dmLikeRev;
    if (_rev < 0) {
      return false;
    }
    const stat: DanmakuLikeStat | undefined = this.dmLikeStats.get(dm.id);
    if (stat !== undefined) {
      return stat.userLike;
    }
    return dm.isLiked === true;
  }

  private danmakuLikeCount(dm: DanmakuItem): number {
    const _rev: number = this.dmLikeRev;
    if (_rev < 0) {
      return 0;
    }
    const stat: DanmakuLikeStat | undefined = this.dmLikeStats.get(dm.id);
    if (stat !== undefined) {
      return stat.likes;
    }
    return dm.likeCount ?? 0;
  }

  private pickedDanmakuSidePad(): number {
    return this.isLandscapeFullscreen() ? 22 : 12;
  }

  private isSpeedLockedPillShowing(): boolean {
    const autoHide: boolean = this.playbackRev >= 0 ? PrefsStore.settings().speedLockPillAutoHide : false;
    const hintMode: string = this.playbackRev >= 0 ? PrefsStore.settings().speedLockHintMode : '';
    return this.gestureHud.isSpeedLockedPillShowing(autoHide, hintMode);
  }

  private speedLockUnlockModeNow(): string {
    const mode: string = this.playbackRev >= 0 ? PrefsStore.settings().speedLockUnlockMode : 'long_press';
    return (mode === 'slide_up' || mode === 'slide_down') ? mode : 'long_press';
  }

  private isSwipeUnlockActiveInLongPress(): boolean {
    return this.gestureHud.longPressEnteredFromLocked &&
      PrefsStore.settings().longPressSlideUpLock &&
      this.speedLockUnlockModeNow() !== 'long_press';
  }

  private pickedDanmakuTopY(): number {
    if (this.controlsVisible) {
      if (this.isSpeedLockedPillShowing() && this.showTopBarTitle()) {
        return this.topControlsBarPadTop() + (this.isLandscapeFullscreen() ? 92 : 84);
      }
      return this.topControlsBarPadTop() + (this.isLandscapeFullscreen() ? 50 : 46);
    }
    const baseTop: number = this.danmakuTopSafePad();
    if (this.isSpeedLockedPillShowing()) {
      return baseTop + (this.isLandscapeFullscreen() ? 56 : 46);
    }
    if (this.isVideoZoomed() && !this.isLandscapeFullscreen() && PrefsStore.settings().pinchZoomMode === 'piliplus') {
      return baseTop + 42;
    }
    return baseTop + (this.isLandscapeFullscreen() ? 18 : 14);
  }

  private dismissPickedDanmaku(): void {
    this.pickedDanmaku = null;
    this.pickedDanmakuAnchor = null;
    this.sessionScope.cancelSession('session.pickedDmHide');
    this.dmHitBridge.setPinnedDanmaku(null);
  }

  private schedulePickedDmAutoHide(delayMs: number = 5500): void {
    this.sessionScope.scheduleSession('session.pickedDmHide', delayMs, () => {
      this.dismissPickedDanmaku();
    });
  }

  private fetchDanmakuLikeStatsBatch(items: DanmakuItem[], force: boolean = false): void {
    if (this.param.isLive === true || this.currentCid <= 0 || items.length === 0) {
      return;
    }
    const cidSnap: number = this.currentCid;
    const ids: string[] = [];
    for (let i = 0; i < items.length && ids.length < 40; i++) {
      const id: string = items[i].id.trim();
      if (!BiliDanmakuApi.isRealDanmakuId(id)) {
        continue;
      }
      if (!force && this.dmStatsFetched.has(id)) {
        continue;
      }
      this.dmStatsFetched.add(id);
      ids.push(id);
    }
    if (ids.length === 0) {
      return;
    }
    void BiliDanmakuApi.fetchDanmakuLikeStats(cidSnap, ids).then((stats: Map<string, DanmakuLikeStat>) => {
      if (this.pageDisposed || cidSnap !== this.currentCid || stats.size === 0) {
        return;
      }
      stats.forEach((val: DanmakuLikeStat, key: string) => {
        if (!this.dmLikePending.has(key)) {
          this.dmLikeStats.set(key, val);
        }
      });
      this.dmLikeRev += 1;
    });
  }

  private toggleDanmakuLike(dm: DanmakuItem): void {
    if (!this.canLikeDanmaku(dm)) {
      Toast.info('该弹幕暂不支持点赞');
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再点赞弹幕');
      return;
    }
    const dmId: string = dm.id.trim();
    if (this.dmLikePending.has(dmId)) {
      return;
    }
    const prev: DanmakuLikeStat = this.dmLikeStats.get(dmId) ?? {
      likes: dm.likeCount ?? 0,
      userLike: dm.isLiked === true
    };
    const nextLike: boolean = !prev.userLike;
    const nextLikes: number = nextLike ? (prev.likes + 1) : Math.max(0, prev.likes - 1);

    this.dmLikePending.add(dmId);
    this.dmLikeStats.set(dmId, { likes: nextLikes, userLike: nextLike });
    this.dmStatsFetched.add(dmId);
    this.dmLikeRev += 1;

    if (this.pickedDanmaku !== null && this.pickedDanmaku.id === dm.id) {
      this.schedulePickedDmAutoHide(5500);
    }
    if (nextLike) {
      if (PrefsStore.settings().likeHaptics) {
        Haptics.confirm();
      }
    } else {
      Haptics.soft();
    }

    const cidSnap: number = this.currentCid;
    void BiliDanmakuApi.thumbupDanmaku(cidSnap, dmId, nextLike).then((res: DanmakuThumbupResult) => {
      this.dmLikePending.delete(dmId);
      if (this.pageDisposed || cidSnap !== this.currentCid) {
        return;
      }
      if (res.ok) {
        Toast.ok(nextLike ? '已点赞该弹幕' : '已取消弹幕点赞');
      } else {
        this.dmLikeStats.set(dmId, prev);
        this.dmLikeRev += 1;
        Toast.err(res.message);
      }
    });
  }

  private showPickedDanmaku(dm: DanmakuItem, anchor: PickedDanmakuAnchor | null = null): void {
    this.pickedDanmaku = dm;
    this.pickedDanmakuAnchor = anchor;
    this.dmHitBridge.setPinnedDanmaku(dm);
    this.schedulePickedDmAutoHide(5500);
    if (this.canLikeDanmaku(dm)) {
      this.fetchDanmakuLikeStatsBatch([dm], false);
    }
  }

  private visibleDanmakuListItems(): DanmakuItem[] {
    if (this.danmakus.length === 0) {
      return [];
    }
    const q: string = this.dmListQuery.trim().toLowerCase();
    if (q !== '') {
      const matched: DanmakuItem[] = [];
      for (let i = 0; i < this.danmakus.length && matched.length < 200; i++) {
        const it: DanmakuItem = this.danmakus[i];
        if (it.content.toLowerCase().indexOf(q) >= 0) {
          matched.push(it);
        }
      }
      return matched;
    }
    if (this.dmListFilter === 'all') {
      return this.danmakus.length > 300 ? this.danmakus.slice(0, 300) : this.danmakus;
    }
    // 'near'：优先展示打开列表或点按「当前附近」时锚定播放进度前后的弹幕，避免播放推进导致列表持续跳动误触
    const cur: number = this.dmListAnchorMs;
    const minMs: number = Math.max(0, cur - 30000);
    const maxMs: number = cur + 45000;
    const near: DanmakuItem[] = [];
    for (let i = 0; i < this.danmakus.length && near.length < 160; i++) {
      const it: DanmakuItem = this.danmakus[i];
      if (it.progressMs >= minMs && it.progressMs <= maxMs) {
        near.push(it);
      }
    }
    if (near.length >= 12) {
      return near;
    }
    // 窗口内弹幕偏少时，取距离当前进度最近的 60 条
    let pivot: number = 0;
    while (pivot < this.danmakus.length && this.danmakus[pivot].progressMs < cur) {
      pivot++;
    }
    const start: number = Math.max(0, pivot - 20);
    const end: number = Math.min(this.danmakus.length, start + 60);
    return this.danmakus.slice(start, end);
  }

  private openDanmakuListSheet(): void {
    if (this.param.isLive === true) {
      Toast.info('直播间请在下方实时聊天流互动');
      return;
    }
    Haptics.tap();
    this.dmListAnchorMs = this.currentMs;
    this.dmListSheetOpen = true;
    const curSeg: number = Math.max(1, Math.floor(this.currentMs / 360000) + 1);
    if (this.currentCid > 0 && (this.danmakus.length === 0 || !this.loadedDmSegments.has(curSeg))) {
      this.dmListLoading = true;
      void this.loadDanmakuSegment(this.currentCid, curSeg).then(() => {
        this.dmListLoading = false;
        this.fetchDanmakuLikeStatsBatch(this.visibleDanmakuListItems().slice(0, 36));
      }, () => {
        this.dmListLoading = false;
      });
    } else {
      this.fetchDanmakuLikeStatsBatch(this.visibleDanmakuListItems().slice(0, 36));
    }
  }

  private resetSubtitleAndAiContext(): void {
    this.subtitleTracks = [];
    this.activeSubIdx = -1;
    this.secondarySubIdx = -1;
    this.subtitleCues = [];
    this.secondarySubtitleCues = [];
    this.activeSubtitleText = '';
    this.activeSecondarySubText = '';
    this.userPickedSubtitleManually = false;
    this.lastManualSubIdx = -1;
    this.playerV2MetaLoadedCid = 0;
    const cfg: AppSettings = PrefsStore.settings();
    this.subtitleOn = cfg.subtitleOn;
    this.lastGlobalSubtitleOn = cfg.subtitleOn;
    this.lastSubtitlePref = cfg.subtitlePref;
    this.aiContextCues = [];
    this.aiContextSource = '';
    this.aiAsrLoading = false;
    this.aiAsrHint = '';
    this.aiAsrError = '';
    this.aiTranscriptTaskKey = '';
    this.aiTranscriptInFlight = null;
    this.asrSubtitleCues = [];
    this.asrSubtitleTruncated = false;
    this.asrSubtitleEstimatedTs = false;
    this.asrManualTaskKey = '';
    this.asrManualInFlight = null;
    this.activeOfflineSubtitleCues = [];
  }

  private hasAsrSubtitleTrack(): boolean {
    for (let i = 0; i < this.subtitleTracks.length; i++) {
      if (this.subtitleTracks[i].id === ASR_LOCAL_TRACK_ID) {
        return true;
      }
    }
    return false;
  }

  private officialSubtitleTracks(): SubtitleTrackMeta[] {
    const out: SubtitleTrackMeta[] = [];
    for (let i = 0; i < this.subtitleTracks.length; i++) {
      if (this.subtitleTracks[i].id !== ASR_LOCAL_TRACK_ID) {
        out.push(this.subtitleTracks[i]);
      }
    }
    return out;
  }

  private upsertAsrVirtualTrack(fromCache: boolean): number {
    const label: string = fromCache ? '语音转写（已缓存）' : '语音转写字幕';
    const meta: SubtitleTrackMeta = {
      id: ASR_LOCAL_TRACK_ID,
      lan: 'asr_local',
      lanDoc: label,
      url: ''
    };
    const next: SubtitleTrackMeta[] = this.subtitleTracks.slice();
    for (let i = 0; i < next.length; i++) {
      if (next[i].id === ASR_LOCAL_TRACK_ID) {
        next[i] = meta;
        this.subtitleTracks = next;
        return i;
      }
    }
    next.push(meta);
    this.subtitleTracks = next;
    return next.length - 1;
  }

  private openAsrSettingsFromPlayer(): void {
    this.subtitleSheetOpen = false;
    this.moreSheetOpen = false;
    this.fsFloatingPanel = '';
    if (this.isFullscreen) {
      this.isFullscreen = false;
      this.infoPanelMounted = true;
      this.panelFsOpacity = 1;
      void SafeArea.setFullscreenPlayer(false, false, false, true);
    }
    this.stack.pushPathByName('settings_ai', makeSettingsAnchorParam('asr_section'));
  }

  private applyAutoSubtitlePreference(tracks: SubtitleTrackMeta[], cid: number): void {
    const subPref: string = PrefsStore.settings().subtitlePref;
    const pickIdx: number = (this.subtitleOn && subPref !== 'manual')
      ? BiliVideoApi.pickAutoSubtitleIndex(tracks, subPref)
      : -1;
    if (pickIdx >= 0 && pickIdx < tracks.length) {
      this.activeSubIdx = pickIdx;
      void BiliVideoApi.fetchSubtitleCuesByUrl(tracks[pickIdx].url).then((cues: SubtitleCue[]) => {
        if (cid === this.currentCid && this.activeSubIdx === pickIdx) {
          this.subtitleCues = cues;
          this.syncSubtitleAtMs(this.currentMs);
          if (this.aiContextCues.length === 0 && cues.length > 0) {
            this.aiContextCues = cues;
            this.aiContextSource = 'official';
          }
        }
      });
    } else {
      this.activeSubIdx = -1;
      this.secondarySubIdx = -1;
      this.subtitleCues = [];
      this.secondarySubtitleCues = [];
      this.activeSubtitleText = '';
      this.activeSecondarySubText = '';
    }
  }

  private async preloadOfficialAiSubtitleIfAllowed(tracks: SubtitleTrackMeta[], cid: number): Promise<void> {
    if (tracks.length === 0 || cid <= 0 || this.aiContextCues.length > 0) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.aiSummaryOn || (!this.subtitleOn && !cfg.asrAlwaysForAi)) {
      return;
    }
    const zhIdx: number = BiliVideoApi.pickChineseSubtitleIndex(tracks);
    const pickIdx: number = zhIdx >= 0 ? zhIdx : 0;
    const cues: SubtitleCue[] = await BiliVideoApi.fetchSubtitleCuesByUrl(tracks[pickIdx].url);
    if (!this.pageDisposed && cid === this.currentCid && cues.length > 0 && this.aiContextCues.length === 0) {
      this.aiContextCues = cues;
      this.aiContextSource = 'official';
    }
  }

  private persistGlobalSubtitleOn(enabled: boolean): void {
    this.lastGlobalSubtitleOn = enabled;
    PrefsStore.setSubtitleOn(enabled);
  }

  private async selectSubtitleTrack(idx: number, hintLongPressMenu: boolean = false): Promise<void> {
    this.userPickedSubtitleManually = true;
    const hintSuffix: string = hintLongPressMenu ? ' · 长按选轨与样式' : '';
    const curGlobalSubOn: boolean = PrefsStore.settings().subtitleOn;
    if (idx < 0 || idx >= this.subtitleTracks.length) {
      if (this.activeSubIdx >= 0 && this.activeSubIdx < this.subtitleTracks.length) {
        this.lastManualSubIdx = this.activeSubIdx;
      }
      this.subtitleOn = false;
      this.activeSubIdx = -1;
      this.secondarySubIdx = -1;
      this.subtitleCues = [];
      this.secondarySubtitleCues = [];
      this.activeSubtitleText = '';
      this.activeSecondarySubText = '';
      const closePersist: SubtitleSelectionPersistenceResult = playerResolveSubtitleGlobalPersistence(
        idx,
        this.subtitleTracks.length,
        false,
        false,
        curGlobalSubOn
      );
      if (closePersist.shouldPersist) {
        this.persistGlobalSubtitleOn(closePersist.nextGlobalSubtitleOn);
      }
      Toast.playerInfo('已关闭字幕' + hintSuffix);
      return;
    }
    const reqCid: number = this.currentCid;
    const track: SubtitleTrackMeta = this.subtitleTracks[idx];
    const isAsrTrack: boolean = track.id === ASR_LOCAL_TRACK_ID || track.url === '__asr__';
    if (isAsrTrack) {
      let cues: SubtitleCue[] = this.asrSubtitleCues;
      if (cues.length === 0) {
        const cached: AsrCachedSubtitleRecord | null = AiClientApi.loadAsrSubtitleCache(this.currentBvid, reqCid);
        if (cached !== null && cached.cues.length > 0) {
          cues = cached.cues;
          this.asrSubtitleCues = cues;
          this.asrSubtitleTruncated = cached.truncated;
          this.asrSubtitleEstimatedTs = cached.estimatedTimestamps;
        }
      }
      if (cues.length === 0) {
        Toast.info('本地转写缓存不可用，请重新发起语音转写');
        return;
      }
      this.subtitleOn = true;
      this.activeSubIdx = idx;
      this.lastManualSubIdx = idx;
      if (this.secondarySubIdx === idx) {
        this.secondarySubIdx = -1;
        this.secondarySubtitleCues = [];
        this.activeSecondarySubText = '';
      }
      const asrPersist: SubtitleSelectionPersistenceResult = playerResolveSubtitleGlobalPersistence(
        idx,
        this.subtitleTracks.length,
        true,
        true,
        curGlobalSubOn
      );
      if (asrPersist.shouldPersist) {
        this.persistGlobalSubtitleOn(asrPersist.nextGlobalSubtitleOn);
      }
      this.subtitleCues = cues;
      this.syncSubtitleAtMs(this.currentMs);
      this.aiContextCues = cues;
      this.aiContextSource = 'asr';
      if (this.asrSubtitleEstimatedTs) {
        Toast.playerOk('主字幕：' + track.lanDoc + '（时间轴按语速估算，建议换用 Whisper 模型）');
      } else {
        Toast.playerOk('主字幕：' + track.lanDoc + hintSuffix);
      }
      return;
    }
    if (track.id === OFFLINE_CACHED_SUBTITLE_TRACK_ID || track.url === OFFLINE_CACHED_SUBTITLE_TRACK_URL) {
      if (this.activeOfflineSubtitleCues.length === 0) {
        Toast.info('本地缓存字幕不可用');
        return;
      }
      this.subtitleOn = true;
      this.activeSubIdx = idx;
      this.lastManualSubIdx = idx;
      if (this.secondarySubIdx === idx) {
        this.secondarySubIdx = -1;
        this.secondarySubtitleCues = [];
        this.activeSecondarySubText = '';
      }
      const offPersist: SubtitleSelectionPersistenceResult = playerResolveSubtitleGlobalPersistence(
        idx,
        this.subtitleTracks.length,
        false,
        false,
        curGlobalSubOn
      );
      if (offPersist.shouldPersist) {
        this.persistGlobalSubtitleOn(offPersist.nextGlobalSubtitleOn);
      }
      this.subtitleCues = this.activeOfflineSubtitleCues;
      this.syncSubtitleAtMs(this.currentMs);
      Toast.playerOk('主字幕：' + track.lanDoc + hintSuffix);
      return;
    }
    this.subtitleOn = true;
    this.activeSubIdx = idx;
    this.lastManualSubIdx = idx;
    if (this.secondarySubIdx === idx) {
      this.secondarySubIdx = -1;
      this.secondarySubtitleCues = [];
      this.activeSecondarySubText = '';
    }
    const openPersist: SubtitleSelectionPersistenceResult = playerResolveSubtitleGlobalPersistence(
      idx,
      this.subtitleTracks.length,
      false,
      false,
      curGlobalSubOn
    );
    if (openPersist.shouldPersist) {
      this.persistGlobalSubtitleOn(openPersist.nextGlobalSubtitleOn);
    }
    const cues: SubtitleCue[] = await BiliVideoApi.fetchSubtitleCuesByUrl(track.url);
    if (this.pageDisposed || reqCid !== this.currentCid || this.activeSubIdx !== idx) {
      return;
    }
    this.subtitleCues = cues;
    this.syncSubtitleAtMs(this.currentMs);
    if (this.aiContextCues.length === 0 && cues.length > 0) {
      this.aiContextCues = cues;
      this.aiContextSource = 'official';
    }
    Toast.playerOk('主字幕：' + track.lanDoc + hintSuffix);
  }

  private async selectSecondarySubtitleTrack(idx: number): Promise<void> {
    if (idx < 0 || idx >= this.subtitleTracks.length || idx === this.activeSubIdx) {
      this.secondarySubIdx = -1;
      this.secondarySubtitleCues = [];
      this.activeSecondarySubText = '';
      Toast.playerInfo('已关闭副字幕');
      return;
    }
    const reqCid: number = this.currentCid;
    const track: SubtitleTrackMeta = this.subtitleTracks[idx];
    if (track.id === ASR_LOCAL_TRACK_ID || track.url === '__asr__') {
      let cues: SubtitleCue[] = this.asrSubtitleCues;
      if (cues.length === 0) {
        const cached: AsrCachedSubtitleRecord | null = AiClientApi.loadAsrSubtitleCache(this.currentBvid, reqCid);
        if (cached !== null && cached.cues.length > 0) {
          cues = cached.cues;
          this.asrSubtitleCues = cues;
          this.asrSubtitleTruncated = cached.truncated;
          this.asrSubtitleEstimatedTs = cached.estimatedTimestamps;
        }
      }
      if (cues.length === 0) {
        Toast.info('本地转写缓存不可用，请重新发起语音转写');
        return;
      }
      this.subtitleOn = true;
      this.secondarySubIdx = idx;
      this.persistGlobalSubtitleOn(true);
      this.secondarySubtitleCues = cues;
      this.syncSubtitleAtMs(this.currentMs);
      Toast.playerOk('双语副字幕：' + track.lanDoc);
      return;
    }
    this.subtitleOn = true;
    this.secondarySubIdx = idx;
    this.persistGlobalSubtitleOn(true);
    const cues: SubtitleCue[] = await BiliVideoApi.fetchSubtitleCuesByUrl(track.url);
    if (this.pageDisposed || reqCid !== this.currentCid || this.secondarySubIdx !== idx) {
      return;
    }
    this.secondarySubtitleCues = cues;
    this.syncSubtitleAtMs(this.currentMs);
    Toast.playerOk('双语副字幕：' + track.lanDoc);
  }

  private syncSubtitleAtMs(ms: number): void {
    if (!this.subtitleOn) {
      if (this.activeSubtitleText !== '') {
        this.activeSubtitleText = '';
      }
      if (this.activeSecondarySubText !== '') {
        this.activeSecondarySubText = '';
      }
      return;
    }
    const sec: number = ms / 1000;
    const primary: string = findCueTextAtSec(this.subtitleCues, sec);
    if (primary !== this.activeSubtitleText) {
      this.activeSubtitleText = primary;
    }
    const secondary: string = findCueTextAtSec(this.secondarySubtitleCues, sec);
    if (secondary !== this.activeSecondarySubText) {
      this.activeSecondarySubText = secondary;
    }
  }

  private exportSubtitles(fmt: 'srt' | 'vtt'): void {
    playerExportSubtitles(this.subtitleCues, this.currentBvid, this.currentCid, fmt);
  }

  private tryAdvanceNextEpisode(mode: string): boolean {
    // 1. 优先连播外部播放队列（稍后再看 / 收藏夹 / 离线文件夹连播）
    if (this.playlistItems.length > 1 && this.playlistIdx >= 0) {
      const nextIdx: number = pickNextIndex(this.playlistIdx, this.playlistItems.length, mode);
      if (nextIdx >= 0) {
        const prevIdx: number = this.playlistIdx;
        this.playlistIdx = nextIdx;
        Toast.playerInfo((mode === 'random' ? '随机连播' : '正在连播') + '列表第 ' + (nextIdx + 1) + ' 项');
        this.switchToVideo(this.playlistItems[nextIdx], true, true, false, prevIdx);
        return true;
      }
    }
    // 2. 分 P 选集连播
    if (this.detail !== null && this.detail.pages.length > 1) {
      let curP: number = -1;
      for (let i = 0; i < this.detail.pages.length; i++) {
        if (this.detail.pages[i].cid === this.currentCid) {
          curP = i;
          break;
        }
      }
      const nextP: number = curP >= 0 ? pickNextIndex(curP, this.detail.pages.length, mode) : -1;
      if (nextP >= 0) {
        const targetPart: VideoPagePart = this.detail.pages[nextP];
        if (this.detail.isBangumi === true && this.detail.seasonEpisodes !== undefined && nextP < this.detail.seasonEpisodes.length) {
          this.switchSeasonEpisode(this.detail.seasonEpisodes[nextP]);
          return true;
        }
        Toast.playerInfo((mode === 'random' ? '随机连播' : '自动连播') + ' P' + targetPart.page);
        this.switchPart(targetPart);
        return true;
      }
    }
    // 3. 视频合集（ugc_season）或自动匹配的系列/直播回放连播
    const effSeasonEps: VideoSeasonEpisode[] = this.effectiveSeasonEpisodes();
    if (effSeasonEps.length > 1) {
      let curE: number = -1;
      for (let i = 0; i < effSeasonEps.length; i++) {
        if (this.isCurrentSeasonEpisode(effSeasonEps[i])) {
          curE = i;
          break;
        }
      }
      const nextE: number = curE >= 0 ? pickNextIndex(curE, effSeasonEps.length, mode) : -1;
      if (nextE >= 0) {
        this.switchSeasonEpisode(effSeasonEps[nextE]);
        return true;
      }
    }
    return false;
  }

  private effectiveSeasonEpisodes(): VideoSeasonEpisode[] {
    if (this.param.isLive === true) {
      return [];
    }
    if (this.detail !== null && this.detail.seasonEpisodes !== undefined && this.detail.seasonEpisodes.length > 0) {
      return this.detail.seasonEpisodes;
    }
    return this.matchedSeriesEpisodes;
  }

  private effectiveSeasonTitle(): string {
    if (this.detail !== null && this.detail.seasonEpisodes !== undefined && this.detail.seasonEpisodes.length > 0) {
      return this.detail.seasonTitle ?? '视频合集';
    }
    if (this.matchedSeriesEpisodes.length > 0) {
      return this.matchedSeriesTitle !== '' ? this.matchedSeriesTitle : '视频系列';
    }
    return '';
  }

  private effectiveSeasonBadgeText(): string {
    if (this.detail !== null && this.detail.isBangumi === true) {
      return '正片';
    }
    if (this.detail !== null && this.detail.seasonEpisodes !== undefined && this.detail.seasonEpisodes.length > 0) {
      return '合集';
    }
    if (this.matchedSeriesCollection !== null) {
      if (this.matchedSeriesCollection.isLiveReplay === true ||
        this.matchedSeriesCollection.title.indexOf('直播回放') >= 0) {
        return '直播回放';
      }
      return '系列';
    }
    return '合集';
  }

  private hasMultiParts(): boolean {
    return this.param.isLive !== true &&
      this.detail !== null &&
      this.detail.isBangumi !== true &&
      this.detail.pages.length > 1;
  }

  private currentPartIndex(): number {
    this.panelData.syncPages(this.detail !== null ? this.detail.pages : []);
    return this.panelData.resolveCurrentPartIdx(this.currentCid, this.hasMultiParts());
  }

  private hasSeasonEpisodes(): boolean {
    return this.effectiveSeasonEpisodes().length > 1;
  }

  private hasChapters(): boolean {
    return this.param.isLive !== true && this.viewPoints.length > 0;
  }

  private canSwitchEpisodeList(): boolean {
    return this.hasMultiParts() || this.hasSeasonEpisodes();
  }

  private pickerSheetTabCount(): number {
    let n: number = 0;
    if (this.hasMultiParts()) {
      n += 1;
    }
    if (this.hasSeasonEpisodes()) {
      n += 1;
    }
    if (this.hasChapters()) {
      n += 1;
    }
    return n;
  }

  private resolveActiveEpisodeSheetKind(): string {
    if (this.episodeSheetKind === 'chapters' && this.hasChapters()) {
      return 'chapters';
    }
    if (this.episodeSheetKind === 'parts' && this.hasMultiParts()) {
      return 'parts';
    }
    if (this.episodeSheetKind === 'season' && this.hasSeasonEpisodes()) {
      return 'season';
    }
    if (this.hasMultiParts()) {
      return 'parts';
    }
    if (this.hasSeasonEpisodes()) {
      return 'season';
    }
    return 'chapters';
  }

  private openEpisodePicker(preferKind: string = 'auto'): void {
    if (!this.canSwitchEpisodeList() && !this.hasChapters()) {
      return;
    }
    Haptics.tap();
    if (this.param.isLive !== true && this.currentBvid !== '' && !this.switchingVideoSession) {
      const livePos: number = this.avCtrl !== null ? this.avCtrl.getCurrentPosMs() : 0;
      const latestSessionPos: number = this.latestTimeUpdateSessionSeq === this.videoSessionSeq ? this.latestTimeUpdateMs : 0;
      const bestMs: number = Math.max(this.currentMs, latestSessionPos, livePos);
      if (this.viewPoints.length > 0 && !this.isDraggingSlider) {
        this.syncActiveChapterIndex(bestMs);
      }
      if (bestMs >= 1000) {
        const durSec: number = this.durationMs > 0
          ? Math.floor(this.durationMs / 1000)
          : (this.detail !== null && this.detail.duration > 0 ? this.detail.duration : 0);
        WatchProgressSync.updateLiveProgress(this.currentBvid, this.currentCid, bestMs / 1000, durSec, false, this.currentEpId);
      }
    }
    const effEps: VideoSeasonEpisode[] = this.effectiveSeasonEpisodes();
    if (effEps.length > 0) {
      void WatchProgressSync.ensureCloudSyncedForEpisodes(effEps, this.detail !== null && this.detail.isBangumi === true);
    }
    this.episodeSheetKind = preferKind;
    if (preferKind === 'chapters' || (!this.canSwitchEpisodeList() && this.hasChapters())) {
      this.chapterLocateNonce += 1;
    }
    this.episodeSheetOpen = true;
    this.scheduleAutoHideControls();
  }

  private hasPrevPartOrEp(): boolean {
    if (this.hasMultiParts()) {
      return this.currentPartIndex() > 0;
    }
    if (this.hasSeasonEpisodes()) {
      return this.currentSeasonEpisodeIndex() > 0;
    }
    return false;
  }

  private hasNextPartOrEp(): boolean {
    if (this.hasMultiParts() && this.detail !== null) {
      const idx: number = this.currentPartIndex();
      return idx >= 0 && idx < this.detail.pages.length - 1;
    }
    const eps: VideoSeasonEpisode[] = this.effectiveSeasonEpisodes();
    if (eps.length > 1) {
      const idx: number = this.currentSeasonEpisodeIndex();
      return idx >= 0 && idx < eps.length - 1;
    }
    return false;
  }

  private episodePickerBadgeText(): string {
    if (this.hasMultiParts() && this.detail !== null) {
      const idx: number = this.currentPartIndex();
      return '选集 P' + String(idx >= 0 ? idx + 1 : 1) + '/' + String(this.detail.pages.length);
    }
    const eps: VideoSeasonEpisode[] = this.effectiveSeasonEpisodes();
    if (eps.length > 1) {
      const idx: number = this.currentSeasonEpisodeIndex();
      return '选集 ' + String(idx >= 0 ? idx + 1 : 1) + '/' + String(eps.length);
    }
    return '选集';
  }

  private switchPrevPartOrEp(): void {
    if (this.hasMultiParts() && this.detail !== null) {
      const idx: number = this.currentPartIndex();
      if (idx > 0) {
        const pt: VideoPagePart = this.detail.pages[idx - 1];
        Toast.playerInfo('上一P：P' + pt.page + (pt.part !== '' ? (' ' + pt.part) : ''));
        this.switchPart(pt);
        this.scheduleAutoHideControls();
      } else {
        Toast.playerInfo('已经是第 1 P 了');
      }
      return;
    }
    const eps: VideoSeasonEpisode[] = this.effectiveSeasonEpisodes();
    if (eps.length > 1) {
      const idx: number = this.currentSeasonEpisodeIndex();
      if (idx > 0) {
        const ep: VideoSeasonEpisode = eps[idx - 1];
        Toast.playerInfo('上一集：' + ep.title);
        this.switchSeasonEpisode(ep);
        this.scheduleAutoHideControls();
      } else {
        Toast.playerInfo('已经是第 1 集了');
      }
    }
  }

  private switchNextPartOrEp(): void {
    if (this.hasMultiParts() && this.detail !== null) {
      const idx: number = this.currentPartIndex();
      if (idx >= 0 && idx < this.detail.pages.length - 1) {
        const pt: VideoPagePart = this.detail.pages[idx + 1];
        Toast.playerInfo('下一P：P' + pt.page + (pt.part !== '' ? (' ' + pt.part) : ''));
        this.switchPart(pt);
        this.scheduleAutoHideControls();
      } else {
        Toast.playerInfo('已经是最后一 P 了');
      }
      return;
    }
    const eps: VideoSeasonEpisode[] = this.effectiveSeasonEpisodes();
    if (eps.length > 1) {
      const idx: number = this.currentSeasonEpisodeIndex();
      if (idx >= 0 && idx < eps.length - 1) {
        const ep: VideoSeasonEpisode = eps[idx + 1];
        Toast.playerInfo('下一集：' + ep.title);
        this.switchSeasonEpisode(ep);
        this.scheduleAutoHideControls();
      } else {
        Toast.playerInfo('已经是最后一集了');
      }
    }
  }

  private resolveAvSessionTitle(): string {
    const detailMatches: boolean = this.detail !== null &&
      (this.detail.isBangumi === true || this.detail.bvid === '' || this.detail.bvid === this.currentBvid);
    const base: string = detailMatches && this.detail !== null && this.detail.title !== ''
      ? this.detail.title
      : this.param.title;
    if (detailMatches && this.hasMultiParts() && this.detail !== null) {
      const idx: number = this.currentPartIndex();
      if (idx >= 0 && idx < this.detail.pages.length) {
        const pt: VideoPagePart = this.detail.pages[idx];
        const pLabel: string = 'P' + String(pt.page > 0 ? pt.page : (idx + 1));
        return pt.part !== '' ? (pLabel + ' ' + pt.part + ' · ' + base) : (pLabel + ' · ' + base);
      }
    }
    return base;
  }

  private buildCurrentHistoryCard(): VideoCardItem | null {
    if (this.param.isLive === true || this.currentBvid === '') {
      return null;
    }
    const d: VideoDetailModel | null = this.detail;
    const matched: boolean = d !== null && d.bvid === this.currentBvid;
    return {
      id: 'hist_' + this.currentBvid + '_' + String(this.currentCid),
      bvid: this.currentBvid,
      aid: matched && d !== null && d.aid > 0 ? d.aid : this.currentAid,
      cid: this.currentCid,
      title: matched && d !== null && d.title !== '' ? d.title : this.param.title,
      cover: matched && d !== null && d.cover !== '' ? d.cover : this.param.cover,
      ownerName: matched && d !== null ? d.ownerName : this.param.ownerName,
      ownerMid: matched && d !== null ? d.ownerMid : this.param.ownerMid,
      ownerFace: matched && d !== null ? d.ownerFace : this.param.ownerFace,
      viewCount: matched && d !== null ? d.viewCount : (this.param.viewCount ?? 0),
      danmakuCount: matched && d !== null ? d.danmakuCount : 0,
      likeCount: matched && d !== null ? d.likeCount : 0,
      duration: matched && d !== null && d.duration > 0
        ? d.duration
        : (this.durationMs > 0 ? Math.floor(this.durationMs / 1000) : this.param.duration),
      pubdate: matched && d !== null ? d.pubdate : 0,
      tname: matched && d !== null ? d.tname : '',
      badgeText: '',
      isLive: false,
      roomId: 0,
      progressSec: Math.floor(this.currentMs / 1000),
      width: this.videoW > 0 ? this.videoW : undefined,
      height: this.videoH > 0 ? this.videoH : undefined
    };
  }

  private handleExternalSeekCommand(targetMs: number): void {
    if (this.pageDisposed || this.param.isLive === true) {
      return;
    }
    if (this.castState.protocol !== 'none') {
      void CastManager.shared().seekToSec(Math.max(0, Math.floor(targetMs / 1000)));
      return;
    }
    const maxMs: number = this.durationMs > 0 ? this.durationMs : Math.max(0, targetMs);
    const clamped: number = Math.max(0, Math.min(maxMs, Math.floor(targetMs)));
    this.currentMs = clamped;
    this.latestTimeUpdateMs = clamped;
    this.latestTimeUpdateSessionSeq = this.videoSessionSeq;
    this.dmHitBridge.setTimeMs(clamped);
    if (this.viewPoints.length > 0) {
      this.syncActiveChapterIndex(clamped);
    }
    this.danmakuSeekRev += 1;
    if (this.danmakuOn && this.currentCid > 0) {
      this.ensureDanmakuForMs(clamped, true);
    }
  }

  private handleExternalRelativeSeek(signedDeltaMs: number): void {
    if (this.pageDisposed || this.param.isLive === true || !Number.isFinite(signedDeltaMs) || signedDeltaMs === 0) {
      return;
    }
    if (this.castState.protocol !== 'none') {
      const deltaSec: number = Math.round(signedDeltaMs / 1000);
      const maxSec: number = this.castState.durationSec > 0 ? this.castState.durationSec : Math.max(0, this.castState.positionSec + Math.max(0, deltaSec));
      const targetSec: number = Math.max(0, Math.min(maxSec, this.castState.positionSec + deltaSec));
      void CastManager.shared().seekToSec(targetSec);
      return;
    }
    const ctrlPos: number = this.avCtrl !== null ? this.avCtrl.getCurrentPosMs() : 0;
    const baseMs: number = ctrlPos > 0 ? ctrlPos : this.currentMs;
    const rawTarget: number = baseMs + signedDeltaMs;
    const maxMs: number = this.durationMs > 0 ? this.durationMs : Math.max(0, rawTarget);
    const targetMs: number = Math.max(0, Math.min(maxMs, rawTarget));
    this.seekAndSync(targetMs);
    if (this.avCtrl !== null) {
      this.avCtrl.syncExternalSeekPosition(targetMs);
    }
  }

  private handleExternalPlayPrevious(): void {
    if (this.pageDisposed || this.param.isLive === true) {
      return;
    }
    // 1. 外部播放队列（稍后再看 / 收藏夹 / 离线文件夹连播）
    if (this.playlistItems.length > 1 && this.playlistIdx >= 0) {
      const prevIdx: number = this.playlistIdx > 0
        ? (this.playlistIdx - 1)
        : (this.playLoopMode === 'list' ? (this.playlistItems.length - 1) : -1);
      if (prevIdx >= 0) {
        this.playlistIdx = prevIdx;
        Toast.playerInfo('上一项：' + this.playlistItems[prevIdx].title);
        this.switchToVideo(this.playlistItems[prevIdx], true, false, true);
        return;
      }
    }
    // 2. 分 P 选集
    if (this.hasMultiParts() && this.detail !== null) {
      const idx: number = this.currentPartIndex();
      const prevIdx: number = idx > 0
        ? (idx - 1)
        : (this.playLoopMode === 'list' ? (this.detail.pages.length - 1) : -1);
      if (prevIdx >= 0) {
        const pt: VideoPagePart = this.detail.pages[prevIdx];
        Toast.playerInfo('上一P：P' + pt.page + (pt.part !== '' ? (' ' + pt.part) : ''));
        this.switchPart(pt, true);
        return;
      }
    }
    // 3. 视频合集 / 系列 / 番剧正片
    const prevSeasonEps: VideoSeasonEpisode[] = this.effectiveSeasonEpisodes();
    if (prevSeasonEps.length > 1) {
      const idx: number = this.currentSeasonEpisodeIndex();
      const prevIdx: number = idx > 0
        ? (idx - 1)
        : (this.playLoopMode === 'list' ? (prevSeasonEps.length - 1) : -1);
      if (prevIdx >= 0) {
        const ep: VideoSeasonEpisode = prevSeasonEps[prevIdx];
        Toast.playerInfo('上一集：' + ep.title);
        this.switchSeasonEpisode(ep, true);
        return;
      }
    }
    // 4. 页内已播放历史回退（优先复用完整视频返回栈，完整保留上一视频的相关推荐与浏览进度）
    if (this.videoHistoryStack.length > 0) {
      const prevTitle: string = this.videoHistoryStack[this.videoHistoryStack.length - 1].title;
      if (this.popVideoHistory(true, true)) {
        if (prevTitle !== '') {
          Toast.playerInfo('返回上一视频：' + prevTitle);
        }
        return;
      }
    }
    if (this.playedVideoHistory.length > 0) {
      const prevVideo: VideoCardItem | undefined = this.playedVideoHistory.pop();
      if (prevVideo !== undefined) {
        Toast.playerInfo('返回上一视频：' + prevVideo.title);
        this.switchToVideo(prevVideo, true, false, true);
        return;
      }
    }
    // 5. 处于第 1 集 / 首个视频时，从头重播当前视频
    this.seekAndSync(0);
    if (this.avCtrl !== null) {
      this.avCtrl.syncExternalSeekPosition(0);
      if (!this.isPlaying && this.isPlaybackPermitted()) {
        this.avCtrl.play();
      }
    }
    Toast.playerInfo('已回到本集开头');
  }

  private handleExternalPlayNext(): void {
    if (this.pageDisposed || this.param.isLive === true) {
      return;
    }
    // 1. 外部播放队列
    if (this.playlistItems.length > 1 && this.playlistIdx >= 0) {
      const nextIdx: number = (this.playlistIdx + 1) < this.playlistItems.length
        ? (this.playlistIdx + 1)
        : (this.playLoopMode === 'list' ? 0 : -1);
      if (nextIdx >= 0) {
        this.playlistIdx = nextIdx;
        Toast.playerInfo('下一项：' + this.playlistItems[nextIdx].title);
        this.switchToVideo(this.playlistItems[nextIdx], true, false, true);
        return;
      }
    }
    // 2. 分 P 选集
    if (this.hasMultiParts() && this.detail !== null) {
      const idx: number = this.currentPartIndex();
      const nextIdx: number = (idx >= 0 && idx + 1 < this.detail.pages.length)
        ? (idx + 1)
        : (this.playLoopMode === 'list' ? 0 : -1);
      if (nextIdx >= 0) {
        const pt: VideoPagePart = this.detail.pages[nextIdx];
        Toast.playerInfo('下一P：P' + pt.page + (pt.part !== '' ? (' ' + pt.part) : ''));
        this.switchPart(pt, true);
        return;
      }
    }
    // 3. 视频合集 / 系列 / 番剧正片
    const nextSeasonEps: VideoSeasonEpisode[] = this.effectiveSeasonEpisodes();
    if (nextSeasonEps.length > 1) {
      const idx: number = this.currentSeasonEpisodeIndex();
      const nextIdx: number = (idx >= 0 && idx + 1 < nextSeasonEps.length)
        ? (idx + 1)
        : (this.playLoopMode === 'list' ? 0 : -1);
      if (nextIdx >= 0) {
        const ep: VideoSeasonEpisode = nextSeasonEps[nextIdx];
        Toast.playerInfo('下一集：' + ep.title);
        this.switchSeasonEpisode(ep, true);
        return;
      }
    }
    // 4. 普通单集视频自动切入下一条相关推荐
    for (let i = 0; i < this.related.length; i++) {
      const cand: VideoCardItem = this.related[i];
      const candBv: string = cand.bvid !== '' ? cand.bvid : (cand.aid > 0 ? avToBv(cand.aid) : '');
      if (candBv !== '' && candBv !== this.currentBvid) {
        Toast.playerInfo('下一个视频：' + cand.title);
        this.switchToVideo(cand, true, true, true);
        return;
      }
    }
    Toast.playerInfo('已经是最后一集了');
  }

  private switchSeasonEpisode(ep: VideoSeasonEpisode, forceAutoPlay: boolean = false): void {
    this.episodeLocateNonce += 1;
    this.persistCurrentProgressNow();
    this.completedProgressKey = '';
    Haptics.tick();
    this.switchedInPlace = true;
    HeroTransition.clearPendingPlayerSource();
    this.currentEpId = ep.epId !== undefined ? ep.epId : 0;
    this.hasPlayerDuration = false;
    this.applySessionPos(0, true);
    this.durationMs = ep.duration > 0 ? ep.duration * 1000 : 0;
    if (this.avCtrl !== null) {
      this.avCtrl.abortCurrentLoad();
      const authorSnap: string = this.detail !== null ? this.detail.ownerName : this.param.ownerName;
      const coverSnap: string = ep.cover !== '' ? ep.cover : (this.detail !== null ? this.detail.cover : this.param.cover);
      this.avCtrl.setMetadata(ep.title, authorSnap, coverSnap, this.durationMs);
    }
    if (this.detail !== null && this.detail.isBangumi === true) {
      void this.loadBangumiSession(this.detail.seasonId ?? 0, this.currentEpId, ep.aid, forceAutoPlay);
      return;
    }
    this.liked = false;
    this.coined = false;
    this.coinedCount = 0;
    this.coinCountDelta = 0;
    this.faved = false;
    this.watchLater = false;
    this.likePending = false;
    this.coinPending = false;
    this.triplePending = false;
    this.watchLaterPending = false;
    this.seasonRelationSyncedBvid = '';
    this.stopCoinCharge();
    this.coinSheetOpen = false;
    this.actionBarSheetOpen = false;
    this.sessionExplicitLocalPath = '';
    void this.loadVideoSession(ep.bvid, ep.cid, ep.aid, true, forceAutoPlay);
  }

  private toggleCommentExpanded(rpid: string): void {
    Haptics.tick();
    this.expandedCommentIds = toggleIdInList(this.expandedCommentIds, rpid);
  }

  private resolveCommentOid(bvid: string = this.currentBvid, knownAid: number = 0): string {
    if (knownAid > 0) {
      return String(Math.floor(knownAid));
    }
    if (this.detail !== null && this.detail.aid > 0) {
      if (bvid !== '' && this.detail.bvid === bvid) {
        return String(this.detail.aid);
      }
      if (bvid === '' && this.currentAid > 0 && this.detail.aid === this.currentAid) {
        return String(this.detail.aid);
      }
    }
    if (this.currentAid > 0 && (bvid === '' || bvid === this.currentBvid)) {
      return String(this.currentAid);
    }
    if (this.param.aid > 0 && bvid !== '' && bvid === this.param.bvid) {
      return String(this.param.aid);
    }
    if (bvid !== '') {
      const av: number = bvToAv(bvid);
      if (av > 0) {
        return String(av);
      }
      return bvid;
    }
    return '';
  }

  private resetCommentStateForSwitch(startLoading: boolean): void {
    this.commentReqSeq += 1;
    this.commentCtrl.invalidateAllScopes();
    this.loadedCommentOid = '';
    this.loadingCommentOid = '';
    this.comments = [];
    this.commentServerTotal = 0;
    this.commentPage = 1;
    this.commentHasMore = true;
    this.commentLoadingMore = false;
    this.commentLoadError = '';
    this.commentClosed = false;
    this.commentFilteredOutCount = 0;
    this.commentsLoading = startLoading;
    this.expandedCommentIds = [];
    this.unfoldedAiCommentIds = [];
    this.clearSubSheetDismissFallbackTimer();
    this.subSheetDismissing = false;
    this.commentTextSelecting = false;
    resetPlayerCommentSubReplyTapGuard(this.commentSubTapGuard);
    this.subSheetSessionGen++;
    this.subSheetOpen = false;
    this.reopenSubSheetOnReturn = false;
    this.clearReopenSubSheetTimer();
    this.resetSubDialogState();
    this.subRoot = null;
    this.subReplies = [];
    this.subReplyTarget = null;
    this.subReplyDraft = '';
    this.subReplyPics = [];
    this.subReplyUploading = false;
    this.subEmoteOpen = false;
    this.subComposerOpen = false;
    this.subLoading = false;
    this.subLoadingMore = false;
    this.subHasMore = true;
    this.subSortMode = SUB_REPLY_SORT_DEFAULT;
    this.commentCtrl.invalidateSubSession();
    this.commentComposeOpen = false;
    this.commentDraft = '';
    this.commentPics = [];
    this.commentUploading = false;
    this.commentEmoteOpen = false;
  }

  private isSameCurrentVideo(aid: number, bvid: string): boolean {
    if (this.currentAid > 0 && aid > 0 && aid === this.currentAid) {
      return true;
    }
    if (this.currentBvid !== '' && bvid !== '' && bvid.toLowerCase() === this.currentBvid.toLowerCase()) {
      return true;
    }
    return false;
  }

  private resolveCurrentOwnerMid(): number {
    if (this.detail !== null && this.detail.ownerMid > 0 && this.isSameCurrentVideo(this.detail.aid, this.detail.bvid)) {
      return this.detail.ownerMid;
    }
    if (this.param.ownerMid > 0 && this.isSameCurrentVideo(this.param.aid, this.param.bvid)) {
      return this.param.ownerMid;
    }
    return 0;
  }

  private resolveCurrentStaffMids(): number[] {
    if (this.detail !== null &&
      this.detail.staffMids !== undefined &&
      this.detail.staffMids.length > 0 &&
      this.isSameCurrentVideo(this.detail.aid, this.detail.bvid)) {
      return this.detail.staffMids;
    }
    return [];
  }

  private isUpComment(c: CommentItem): boolean {
    if (c.isUpOwner) {
      return true;
    }
    if (c.mid <= 0) {
      return false;
    }
    const ownerMid: number = this.resolveCurrentOwnerMid();
    if (ownerMid > 0 && c.mid === ownerMid) {
      return true;
    }
    const staffs: number[] = this.resolveCurrentStaffMids();
    return staffs.length > 0 && staffs.indexOf(c.mid) >= 0;
  }

  private patchCommentUpFlag(c: CommentItem): CommentItem {
    const nextIsUp: boolean = this.isUpComment(c);
    let subsChanged: boolean = false;
    let nextSubs: CommentItem[] = c.subReplies;
    if (c.subReplies.length > 0) {
      const mapped: CommentItem[] = [];
      for (let i = 0; i < c.subReplies.length; i++) {
        const sr: CommentItem = c.subReplies[i];
        const patchedSr: CommentItem = this.patchCommentUpFlag(sr);
        if (patchedSr !== sr) {
          subsChanged = true;
        }
        mapped.push(patchedSr);
      }
      if (subsChanged) {
        nextSubs = mapped;
      }
    }
    let subHasUp: boolean = false;
    for (let i = 0; i < nextSubs.length; i++) {
      if (nextSubs[i].isUpOwner) {
        subHasUp = true;
        break;
      }
    }
    const nextUpReplied: boolean = c.upReplied === true || subHasUp;
    if (nextIsUp === c.isUpOwner && !subsChanged && nextUpReplied === (c.upReplied === true)) {
      return c;
    }
    return {
      rpid: c.rpid, oid: c.oid, type: c.type, mid: c.mid, uname: c.uname,
      avatar: c.avatar, level: c.level, content: c.content,
      likeCount: c.likeCount, replyCount: c.replyCount,
      isLiked: c.isLiked, isDisliked: c.isDisliked, ctime: c.ctime,
      location: c.location, isTop: c.isTop, isUpOwner: nextIsUp,
      subReplies: nextSubs, isGoods: c.isGoods, images: c.images, jumpLinks: c.jumpLinks,
      upLiked: c.upLiked, upReplied: nextUpReplied,
      sign: c.sign, vipStatus: c.vipStatus, officialVerify: c.officialVerify,
      aiBotScore: nextIsUp ? undefined : c.aiBotScore,
      aiBotReason: nextIsUp ? undefined : c.aiBotReason,
      aiBotRuleHit: nextIsUp ? undefined : c.aiBotRuleHit,
      rootRpid: c.rootRpid,
      parentRpid: c.parentRpid,
      dialogRpid: c.dialogRpid
    };
  }

  private reconcileCommentsUpOwner(): void {
    if (this.comments.length > 0) {
      let changed: boolean = false;
      const next: CommentItem[] = [];
      for (let i = 0; i < this.comments.length; i++) {
        const cur: CommentItem = this.comments[i];
        const patched: CommentItem = this.patchCommentUpFlag(cur);
        if (patched !== cur) {
          changed = true;
        }
        next.push(patched);
      }
      if (changed) {
        this.comments = next;
      }
    }
    if (this.subRoot !== null) {
      const patchedRoot: CommentItem = this.patchCommentUpFlag(this.subRoot);
      if (patchedRoot !== this.subRoot) {
        this.subRoot = patchedRoot;
      }
    }
    if (this.subReplies.length > 0) {
      let subChanged: boolean = false;
      const nextSub: CommentItem[] = [];
      for (let i = 0; i < this.subReplies.length; i++) {
        const cur: CommentItem = this.subReplies[i];
        const patched: CommentItem = this.patchCommentUpFlag(cur);
        if (patched !== cur) {
          subChanged = true;
        }
        nextSub.push(patched);
      }
      if (subChanged) {
        this.subReplies = nextSub;
      }
    }
  }

  private async loadVideoComments(cmtOid: string, mode: number, sessionSeq: number): Promise<void> {
    const cleanOid: string = cmtOid.trim();
    const reqSeq: number = ++this.commentReqSeq;
    this.resetCommentPanelHeaderState();
    this.lastCommentLoadMoreErrAt = 0;
    this.commentPage = 1;
    this.commentHasMore = true;
    this.commentLoadingMore = false;
    this.commentLoadError = '';
    this.commentClosed = false;
    this.commentFilteredOutCount = 0;
    this.expandedCommentIds = [];
    this.unfoldedAiCommentIds = [];
    this.commentCtrl.invalidateMainScope();
    if (cleanOid === '' || cleanOid === '0') {
      this.comments = [];
      this.commentServerTotal = 0;
      this.commentHasMore = false;
      this.loadingCommentOid = '';
      this.commentsLoading = false;
      return;
    }
    this.loadingCommentOid = cleanOid;
    this.commentsLoading = true;
    const seekRpid: string = this.pendingCommentJump !== null
      ? (this.pendingCommentJump.targetRpid !== '' ? this.pendingCommentJump.targetRpid : this.pendingCommentJump.rootId)
      : '';
    try {
      const list: CommentItem[] = await BiliVideoApi.fetchComments(
        cleanOid, 1, 1, mode, this.resolveCurrentOwnerMid(), this.resolveCurrentStaffMids(), seekRpid
      );
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || reqSeq !== this.commentReqSeq || mode !== this.commentSortMode) {
        return;
      }
      const meta: CommentFetchMeta = BiliVideoApi.getLastCommentFetchMeta(cleanOid, 1);
      this.comments = list;
      this.commentClosed = meta.closed;
      this.commentLoadError = meta.ok ? '' : (meta.errorMsg !== '' ? meta.errorMsg : '评论加载失败');
      this.commentFilteredOutCount = (meta.ok && !meta.closed && list.length === 0 && meta.rawCount > 0)
        ? meta.filteredOutCount
        : 0;
      this.commentHasMore = meta.ok && !meta.closed && meta.hasMore;
      this.loadedCommentOid = cleanOid;
      this.commentServerTotal = meta.serverTotalCount;
      this.loadingCommentOid = '';
      this.commentsLoading = false;
      this.syncCommentTabLabel();
      AvatarCache.prefetchComments(list, 24);
      this.scheduleMainAvatarScan(list, true);
      if (this.pendingCommentJump !== null) {
        void this.consumePendingCommentJump(cleanOid, sessionSeq);
      }
    } catch (_e) {
      if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && reqSeq === this.commentReqSeq) {
        this.commentLoadError = '评论加载异常';
        this.loadingCommentOid = '';
        this.commentsLoading = false;
      }
    }
  }

  private async consumePendingCommentJump(resolvedOid: string, sessionSeq: number): Promise<void> {
    const jump: CommentJumpTarget | null = this.pendingCommentJump;
    if (jump === null) {
      return;
    }
    this.pendingCommentJump = null;
    const oid: string = jump.oid !== '' ? jump.oid : resolvedOid;
    const ctype: number = jump.type > 0 ? jump.type : 1;
    const rootId: string = jump.rootId !== '' ? jump.rootId : jump.targetRpid;
    const targetId: string = jump.targetRpid !== '' ? jump.targetRpid : rootId;
    if (oid === '' || rootId === '') {
      return;
    }
    const thread: CommentThreadResult = await BiliVideoApi.fetchCommentThread(
      oid, ctype, rootId, targetId, this.resolveCurrentOwnerMid(), this.resolveCurrentStaffMids()
    );
    if (this.pageDisposed || !this.pageActive || sessionSeq !== this.videoSessionSeq) {
      return;
    }
    if (!thread.ok || thread.root === null) {
      Toast.info(thread.errorMsg !== '' ? thread.errorMsg : '未找到对应评论，可能已被删除');
      return;
    }
    const rootItem: CommentItem = thread.root;
    this.highlightMainRpid = rootItem.rpid;
    this.highlightSubRpid = targetId;
    // 确保主评论列表顶部也能看到该楼层
    this.comments = prependCommentIfMissing(this.comments, rootItem);
    this.subForceShowRoot = true;
    this.subRoot = rootItem;
    this.subSortMode = this.commentCtrl.bindExternalSubThread(SUB_REPLY_SORT_DEFAULT, 1);
    this.subReplies = thread.replies;
    this.subHasMore = thread.hasMore;
    this.subHasPrev = thread.hasPrev === true;
    this.subLoadingPrev = false;
    this.subLoadingMore = false;
    this.subLoading = false;
    this.subReplyDraft = '';
    this.subReplyPics = [];
    this.subReplyUploading = false;
    this.subEmoteOpen = false;
    const match: CommentJumpMatch = resolveCommentJumpMatch(thread.replies, rootItem.rpid, targetId);
    const matchedSub: CommentItem | null = match.matchedSub;
    this.subReplyTarget = (matchedSub !== null && jump.autoReply !== false) ? matchedSub : null;
    this.subComposerOpen = this.subReplyTarget !== null && isSubReplyFabMode(PrefsStore.settings().subReplyInputMode);
    AvatarCache.prefetchComments([rootItem].concat(thread.replies), 24);
    this.clearSubSheetDismissFallbackTimer();
    this.subSheetDismissing = false;
    resetPlayerCommentSubReplyTapGuard(this.commentSubTapGuard);
    const wasSubSheetOpen: boolean = this.subSheetOpen;
    if (!wasSubSheetOpen) {
      this.subSheetSessionGen++;
    }
    this.subSheetOpen = true;
    if (wasSubSheetOpen) {
      try {
        this.subListScroller.scrollToIndex(0, false);
      } catch (_se) {
      }
    }
    const targetListIdx: number = computeSubReplyTargetListIndex(
      thread.replies, rootItem.rpid, targetId, true, this.subHasPrev
    );
    if (targetListIdx >= 0) {
      this.sessionScope.scheduleSession('subSheet.scrollToTarget', 150, () => {
        if (!this.pageDisposed && this.subSheetOpen) {
          try {
            this.subListScroller.scrollToIndex(targetListIdx, false, ScrollAlign.CENTER);
          } catch (_e) {
          }
        }
      });
    }
  }

  private async reloadComments(mode: number): Promise<void> {
    this.commentSortMode = mode;
    this.resetCommentPanelHeaderState();
    const cmtOid: string = this.resolveCommentOid(this.currentBvid);
    await this.loadVideoComments(cmtOid, mode, this.videoSessionSeq);
  }

  private async loadMoreComments(): Promise<void> {
    if (this.commentsLoading || this.commentLoadingMore || !this.commentHasMore) {
      return;
    }
    if (this.lastCommentLoadMoreErrAt > 0 && (Date.now() - this.lastCommentLoadMoreErrAt) < 1500) {
      return;
    }
    const cmtOid: string = this.resolveCommentOid(this.currentBvid);
    if (cmtOid === '' || cmtOid === '0') {
      return;
    }
    const sessionSeq: number = this.videoSessionSeq;
    const reqSeq: number = this.commentReqSeq;
    const reqSort: number = this.commentSortMode;
    this.commentLoadingMore = true;
    try {
      const maxAutoSkip: number = 3;
      for (let attempt = 0; attempt < maxAutoSkip; attempt++) {
        const nextPage: number = this.commentPage + 1;
        const more: CommentItem[] = await BiliVideoApi.fetchComments(
          cmtOid, 1, nextPage, reqSort, this.resolveCurrentOwnerMid(), this.resolveCurrentStaffMids()
        );
        if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || reqSeq !== this.commentReqSeq || reqSort !== this.commentSortMode) {
          return;
        }
        const meta: CommentFetchMeta = BiliVideoApi.getLastCommentFetchMeta(cmtOid, 1);
        if (!meta.ok) {
          this.lastCommentLoadMoreErrAt = Date.now();
          this.commentLoadingMore = false;
          Toast.info('加载更多失败：' + (meta.errorMsg !== '' ? meta.errorMsg : '请稍后重试'));
          return;
        }
        this.lastCommentLoadMoreErrAt = 0;
        if (meta.serverTotalCount > 0) {
          this.commentServerTotal = meta.serverTotalCount;
        }
        this.commentPage = nextPage;
        if (more.length > 0) {
          const mergedRes: CommentMergeResult = mergeUniqueComments(this.comments, more);
          this.comments = mergedRes.merged;
          this.commentFilteredOutCount = 0;
          this.commentHasMore = meta.hasMore;
          AvatarCache.prefetchComments(more, 24);
          this.scheduleMainAvatarScan(more, false);
          if (mergedRes.added > 0 || !meta.hasMore) {
            break;
          }
        } else if (meta.hasMore) {
          if (this.comments.length === 0) {
            this.commentFilteredOutCount += meta.filteredOutCount;
          }
          this.commentHasMore = true;
        } else {
          this.commentHasMore = false;
          break;
        }
      }
      this.commentLoadingMore = false;
    } catch (_e) {
      if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && reqSeq === this.commentReqSeq) {
        this.lastCommentLoadMoreErrAt = Date.now();
        this.commentLoadingMore = false;
      }
    }
  }

  private activeUgcSeasonId(): number {
    if (this.detail === null || this.detail.seasonEpisodes === undefined || this.detail.seasonEpisodes.length === 0) {
      return 0;
    }
    const sid: number = this.detail.seasonId ?? 0;
    return canSubscribeUgcSeason(this.param.isLive === true, this.detail.isBangumi === true, sid)
      ? Math.floor(sid)
      : 0;
  }

  private effectiveSeasonFavCount(): number {
    if (this.detail === null || this.activeUgcSeasonId() <= 0) {
      return 0;
    }
    return computeSeasonFavDisplayCount(this.detail.seasonFavCount ?? 0, this.seasonSubCountDelta);
  }

  private resetSeasonSubscribeState(): void {
    this.seasonSubscribed = false;
    this.seasonSubPending = false;
    this.seasonSubSeasonId = 0;
    this.seasonSubCountDelta = 0;
    this.seasonRelationSyncedBvid = '';
    this.seasonRelationSyncedFav = false;
  }

  private reconcileSeasonSubscribeForDetail(detail: VideoDetailModel): void {
    const sid: number = canSubscribeUgcSeason(this.param.isLive === true, detail.isBangumi === true, detail.seasonId ?? 0)
      ? Math.floor(detail.seasonId ?? 0)
      : 0;
    if (sid <= 0) {
      this.resetSeasonSubscribeState();
      return;
    }
    if (sid !== this.seasonSubSeasonId) {
      this.seasonSubSeasonId = sid;
      this.seasonSubCountDelta = 0;
    }
    const myMid: number = BiliHttp.cookieMid();
    const serverOpt: boolean | undefined = (this.seasonRelationSyncedBvid !== '' && this.seasonRelationSyncedBvid === detail.bvid)
      ? this.seasonRelationSyncedFav
      : undefined;
    const resolved: boolean | undefined = sharedSeasonSubscribeCache.resolveEffectiveState(myMid, sid, serverOpt);
    this.seasonSubscribed = resolved === true;
  }

  private onSeasonFavTick(): void {
    const sid: number = this.activeUgcSeasonId();
    if (sid <= 0) {
      return;
    }
    const ev: SeasonFavChangeEvent | null = decodeSeasonFavChange(AppStorage.get<string>('seasonFavLastChange') ?? '');
    if (ev !== null && ev.seasonId === sid && ev.subscribed !== this.seasonSubscribed) {
      this.seasonSubscribed = ev.subscribed;
      this.seasonSubSeasonId = sid;
    }
  }

  private toggleSeasonSubscribe(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再订阅合集');
      return;
    }
    const sid: number = this.activeUgcSeasonId();
    if (sid <= 0 || this.seasonSubPending) {
      return;
    }
    const nextSub: boolean = !this.seasonSubscribed;
    const ownerMid: number = this.detail !== null ? this.detail.ownerMid : this.param.ownerMid;
    this.seasonSubPending = true;
    void BiliVideoApi.subscribeSeasonDetailed(sid, nextSub, this.currentBvid, ownerMid).then((res: SeasonSubscribeResult) => {
      this.seasonSubPending = false;
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        const prev: boolean = this.seasonSubscribed;
        if (this.activeUgcSeasonId() === sid) {
          this.seasonSubscribed = nextSub;
          this.seasonSubSeasonId = sid;
          if (prev !== nextSub && !res.alreadySynced) {
            this.seasonSubCountDelta += nextSub ? 1 : -1;
          }
        }
        AppStorage.setOrCreate('seasonFavLastChange', encodeSeasonFavChange(sid, nextSub));
        AppStorage.setOrCreate('seasonFavTick', Date.now());
        if (nextSub) {
          Haptics.success();
          Toast.ok('已订阅合集，可在「我的收藏 - 订阅」查看');
        } else {
          Haptics.soft();
          Toast.info('已取消订阅合集');
        }
      } else {
        Toast.err(res.message !== '' ? res.message : (nextSub ? '订阅合集失败，请稍后重试' : '取消订阅失败，请稍后重试'));
      }
    });
  }

  private toggleOwnerFollow(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    if (this.detail !== null && this.detail.isBangumi === true && (this.detail.seasonId ?? 0) > 0) {
      if (this.bangumiFollowPending) {
        return;
      }
      const sid: number = this.detail.seasonId ?? 0;
      const nextFollow: boolean = !this.bangumiFollowed;
      const isCinema: boolean = this.detail.tname === '影视' || this.detail.tname === '电影' ||
        this.detail.tname === '电视剧' || this.detail.tname === '纪录片' || this.detail.tname === '综艺';
      const actionNoun: string = isCinema ? '追剧' : '追番';
      this.bangumiFollowPending = true;
      void BiliVideoApi.followBangumi(sid, nextFollow).then((ok: boolean) => {
        this.bangumiFollowPending = false;
        if (this.pageDisposed) {
          return;
        }
        if (ok) {
          this.bangumiFollowed = nextFollow;
          this.bangumiFollowedSeasonId = sid;
          this.bangumiFollowTouched = true;
          this.bangumiFollowServerSyncedSid = sid;
          AppStorage.setOrCreate('bangumiFollowLastChange', String(sid) + ':' + (nextFollow ? '1' : '0'));
          AppStorage.setOrCreate('bangumiFollowTick', Date.now());
          Haptics.success();
          Toast.ok(nextFollow ? ('已加入' + actionNoun) : ('已取消' + actionNoun));
        } else {
          Toast.err(nextFollow ? (actionNoun + '失败，请稍后重试') : ('取消' + actionNoun + '失败，请稍后重试'));
        }
      });
      return;
    }
    const mid: number = this.detail !== null ? this.detail.ownerMid : this.param.ownerMid;
    if (mid <= 0) {
      return;
    }
    const next: boolean = !this.ownerFollowed;
    void BiliUserApi.modifyRelationDetailed(mid, next ? 1 : 2, 14).then((res: RelationActionResult) => {
      if (res.ok) {
        this.ownerFollowed = next;
        this.ownerFollowTouched = true;
        if (this.ownerFans >= 0) {
          this.ownerFans = Math.max(0, this.ownerFans + (next ? 1 : -1));
        }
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
    });
  }

  private toggleStaffMemberFollow(member: VideoStaffMember): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const mid: number = Number.isFinite(member.mid) ? Math.floor(member.mid) : 0;
    if (mid <= 0) {
      return;
    }
    const selfMid: number = BiliHttp.cookieMid();
    if (selfMid > 0 && mid === selfMid) {
      return;
    }
    if (this.staffFollowPendingMids.has(mid)) {
      return;
    }
    const authTag: string = BiliHttp.authIdentityTag();
    const ownerMid: number = this.resolvedCurrentOwnerProfile().mid;
    const curFollowed: boolean = resolveStaffMemberFollowed(
      mid,
      ownerMid,
      this.ownerFollowed,
      true,
      FollowedUpLabel.getCachedState(authTag, mid)
    );
    const next: boolean = !curFollowed;
    const displayName: string = PrefsStore.formatUpName(mid, member.name);
    this.staffFollowPendingMids.add(mid);
    this.staffFollowPendingRev += 1;
    void BiliUserApi.modifyRelationDetailed(mid, next ? 1 : 2, 14).then((res: RelationActionResult) => {
      this.staffFollowPendingMids.delete(mid);
      this.staffFollowPendingRev += 1;
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        if (ownerMid > 0 && mid === ownerMid) {
          this.ownerFollowed = next;
          this.ownerFollowTouched = true;
          if (this.ownerFans >= 0) {
            this.ownerFans = Math.max(0, this.ownerFans + (next ? 1 : -1));
          }
        }
        if (next) {
          Haptics.success();
          Toast.ok(displayName !== '' ? ('已关注 ' + displayName) : '已关注 UP 主');
        } else {
          Haptics.soft();
          Toast.info(displayName !== '' ? ('已取消关注 ' + displayName) : '已取消关注');
        }
      } else {
        Toast.err(res.message !== '' ? res.message : '操作失败');
      }
    });
  }

  private openUpSpaceProfile(mid: number, name: string, face: string): void {
    const cleanMid: number = Number.isFinite(mid) ? Math.floor(mid) : 0;
    if (cleanMid <= 0) {
      return;
    }
    Haptics.tap();
    if (this.isFullscreen) {
      this.isFullscreen = false;
      this.infoPanelMounted = true;
      this.panelFsOpacity = 1;
      void SafeArea.setFullscreenPlayer(false, false, false, true);
    }
    const p: UpSpaceRouteParam = {
      mid: cleanMid,
      name: name,
      face: face
    };
    this.stack.pushPathByName('up_space', p);
  }

  private onGlobalFollowRevChange(): void {
    if (this.pageDisposed || this.param.isLive === true) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      this.ownerFollowed = false;
      return;
    }
    const ownerMid: number = this.resolvedCurrentOwnerProfile().mid;
    if (ownerMid <= 0) {
      return;
    }
    const cached: boolean | undefined = FollowedUpLabel.getCachedState(BiliHttp.authIdentityTag(), ownerMid);
    if (cached !== undefined && cached !== this.ownerFollowed) {
      this.ownerFollowed = cached;
      this.ownerFollowTouched = true;
    }
  }

  private syncStaffFollowStates(staff: VideoStaffMember[]): void {
    if (this.pageDisposed || this.param.isLive === true || staff.length < 2 || !BiliHttp.hasLoginCookie()) {
      return;
    }
    const mids: number[] = extractStaffMids(staff);
    if (mids.length > 0) {
      void BiliUserApi.syncBatchFollowStates(mids, true);
    }
  }

  private currentEffectiveDurationSec(): number {
    if (this.durationMs > 0) {
      return this.durationMs / 1000;
    }
    if (this.detail !== null) {
      if (this.currentCid > 0) {
        for (let i = 0; i < this.detail.pages.length; i++) {
          if (this.detail.pages[i].cid === this.currentCid && this.detail.pages[i].duration > 0) {
            return this.detail.pages[i].duration;
          }
        }
      }
      if (this.detail.duration > 0) {
        return this.detail.duration;
      }
    }
    return this.param.duration > 0 ? this.param.duration : 0;
  }

  private refreshHighEnergyBars(): void {
    this.highEnergyBars = sampleHighEnergyBars(this.highEnergy, this.currentEffectiveDurationSec(), 72);
  }

  private shouldShowHighEnergyBar(): boolean {
    return this.danmakuRev >= 0 &&
      !this.hidePlayerProgressBar &&
      (this.controlsVisible || this.isDraggingSlider) &&
      PrefsStore.settings().danmakuHighEnergyMode !== 'off' &&
      this.highEnergyBars.length >= 2 &&
      this.param.isLive !== true;
  }

  private currentProgressRatio(): number {
    if (this.durationMs <= 0) {
      return 0;
    }
    const activeMs: number = this.isDraggingSlider ? this.dragPreviewMs : this.currentMs;
    return Math.max(0, Math.min(1, activeMs / this.durationMs));
  }

  private visibleSponsorBarSegments(): SponsorBarRenderSegment[] {
    if (this.param.isLive === true || this.durationMs <= 0 || this.sponsorSegments.length === 0) {
      return [];
    }
    const cfg: AppSettings = this.playbackRev >= 0 ? PrefsStore.settings() : PrefsStore.settings();
    return buildSponsorBarSegments(
      this.sponsorSegments,
      this.durationMs,
      cfg.sponsorActions,
      this.sponsorShowBarSegments,
      cfg.sponsorBlockOn
    );
  }

  private dragPreviewSponsorSegment(): SponsorSegment | null {
    if (!this.isDraggingSlider || this.param.isLive === true || this.sponsorSegments.length === 0) {
      return null;
    }
    const cfg: AppSettings = this.playbackRev >= 0 ? PrefsStore.settings() : PrefsStore.settings();
    return findSponsorSegmentAtMs(
      this.sponsorSegments,
      this.dragPreviewMs,
      cfg.sponsorActions,
      this.sponsorShowBarSegments,
      cfg.sponsorBlockOn
    );
  }

  private dragSponsorBadgeText(): string {
    const seg: SponsorSegment | null = this.dragPreviewSponsorSegment();
    if (seg === null) {
      return '';
    }
    const cfg: AppSettings = this.playbackRev >= 0 ? PrefsStore.settings() : PrefsStore.settings();
    return formatDragSponsorBadgeText(seg, cfg.sponsorActions);
  }

  private dragSponsorBadgeColor(): string {
    const seg: SponsorSegment | null = this.dragPreviewSponsorSegment();
    return seg !== null ? seg.color : '';
  }

  private tryBuildLocalHighEnergy(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const heMode: string = cfg.danmakuHighEnergyMode;
    if (heMode === 'off' || heMode === 'official') {
      return;
    }
    if (this.highEnergy !== null && this.highEnergy.source === 'pbp' && heMode !== 'gaussian') {
      return;
    }
    if (heMode === 'auto' && !cfg.danmakuGaussianCurve) {
      return;
    }
    if (this.danmakus.length < 8) {
      return;
    }
    const durSec: number = this.currentEffectiveDurationSec();
    if (durSec <= 5) {
      return;
    }
    const neededSegs: number = Math.max(1, Math.ceil(durSec / 360));
    if (this.loadedDmSegments.size < neededSegs) {
      if (neededSegs <= 5 && this.currentCid > 0 && !this.pageDisposed) {
        // 串行逐片补拉（每次拉完自动回调下一片），避免同时并发 5 片触发 B 站风控导致后半段分片失败
        for (let s = 1; s <= neededSegs; s++) {
          if (!this.loadedDmSegments.has(s)) {
            if (!this.loadingDmSegments.has(s)) {
              void this.loadDanmakuSegment(this.currentCid, s);
            }
            break;
          }
        }
      }
      return;
    }
    const localCurve: VideoHighEnergy | null = BiliDanmakuApi.computeGaussianHighEnergy(this.danmakus, durSec);
    if (localCurve !== null) {
      this.highEnergy = localCurve;
      this.refreshHighEnergyBars();
    }
  }

  private onDurationUpdated(): void {
    this.rebuildChapterMarkerRatios();
    if (this.highEnergy !== null && this.highEnergy.source === 'gaussian') {
      const durSec: number = this.currentEffectiveDurationSec();
      const prevDur: number = this.highEnergy.durationSec ?? 0;
      if (durSec > 5 && Math.abs(durSec - prevDur) >= 2) {
        const neededSegs: number = Math.max(1, Math.ceil(durSec / 360));
        if (this.loadedDmSegments.size >= neededSegs && this.danmakus.length >= 8) {
          this.highEnergy = BiliDanmakuApi.computeGaussianHighEnergy(this.danmakus, durSec);
        } else {
          this.highEnergy = null;
        }
      }
    } else if (this.highEnergy === null) {
      this.tryBuildLocalHighEnergy();
    }
    this.refreshHighEnergyBars();
  }

  private fetchOfficialHighEnergy(bvid: string, cid: number, aid: number = 0): void {
    const effectiveAid: number = aid > 0
      ? aid
      : (this.detail !== null && this.detail.bvid === bvid && this.detail.aid > 0
        ? this.detail.aid
        : (bvid === this.param.bvid ? this.param.aid : 0));
    void BiliVideoApi.fetchHighEnergy(cid, effectiveAid, bvid).then((he: VideoHighEnergy | null) => {
      if (cid !== this.currentCid) {
        return;
      }
      const modeNow: string = PrefsStore.settings().danmakuHighEnergyMode;
      if (modeNow === 'off' || modeNow === 'gaussian') {
        return;
      }
      if (he !== null && he.events.length > 0) {
        this.highEnergy = he;
        this.refreshHighEnergyBars();
      } else if (modeNow === 'auto' && PrefsStore.settings().danmakuGaussianCurve) {
        this.tryBuildLocalHighEnergy();
      }
    });
  }

  private syncHighEnergyForCurrentMode(): void {
    const heMode: string = PrefsStore.settings().danmakuHighEnergyMode;
    if (heMode === 'off') {
      if (this.highEnergy !== null || this.highEnergyBars.length > 0) {
        this.highEnergy = null;
        this.highEnergyBars = [];
      }
      return;
    }
    if (heMode === 'gaussian') {
      if (this.highEnergy === null || this.highEnergy.source !== 'gaussian') {
        this.highEnergy = null;
        this.highEnergyBars = [];
        this.tryBuildLocalHighEnergy();
      }
      return;
    }
    if (heMode === 'official' && this.highEnergy !== null && this.highEnergy.source !== 'pbp') {
      this.highEnergy = null;
      this.highEnergyBars = [];
    }
    if (this.highEnergy === null && this.currentCid > 0) {
      this.fetchOfficialHighEnergy(this.currentBvid, this.currentCid);
    }
  }

  private tryApplyDescChaptersFallback(): void {
    if (this.param.isLive === true || this.hasOfficialViewPoints || this.viewPoints.length > 0) {
      return;
    }
    if (this.detail === null || this.detail.desc === '') {
      return;
    }
    const durSec: number = this.chapterDurationSec();
    const parsed: VideoViewPoint[] = BiliVideoApi.parseDescChapters(this.detail.desc, durSec);
    if (parsed.length >= 2) {
      this.viewPoints = parsed;
      this.rebuildChapterMarkerRatios();
    }
  }

  private chapterDurationSec(): number {
    const baseSec: number = this.currentEffectiveDurationSec();
    if (baseSec > 0) {
      return baseSec;
    }
    if (this.viewPoints.length > 0) {
      const last: VideoViewPoint = this.viewPoints[this.viewPoints.length - 1];
      return Math.max(last.toSec, last.fromSec);
    }
    return 0;
  }

  private rebuildChapterMarkerRatios(): void {
    if (this.param.isLive === true || this.viewPoints.length === 0) {
      if (this.chapterRatios.length > 0) {
        this.chapterRatios = [];
      }
      this.activeChapterIdx = -1;
      return;
    }
    const durSec: number = this.chapterDurationSec();
    const ratios: number[] = [];
    if (durSec > 1) {
      for (let i = 0; i < this.viewPoints.length; i++) {
        const startSec: number = this.viewPoints[i].fromSec;
        if (startSec > 0 && startSec < durSec) {
          ratios.push(startSec / durSec);
        }
      }
    }
    this.chapterRatios = ratios;
    this.syncActiveChapterIndex(this.isDraggingSlider ? this.dragPreviewMs : this.currentMs);
  }

  private chapterIndexAtMs(ms: number): number { return playerChapterIndexAtMs(this.viewPoints, ms); }

  private syncActiveChapterIndex(ms: number): void {
    const nextIdx: number = this.chapterIndexAtMs(ms);
    if (nextIdx !== this.activeChapterIdx) {
      this.activeChapterIdx = nextIdx;
    }
  }

  private activeChapterStartRatio(): number {
    const idx: number = this.activeChapterIdx;
    if (idx < 0 || idx >= this.viewPoints.length) {
      return -1;
    }
    const durSec: number = this.chapterDurationSec();
    if (durSec <= 1) {
      return -1;
    }
    const fromSec: number = this.viewPoints[idx].fromSec;
    return (fromSec > 0 && fromSec < durSec) ? (fromSec / durSec) : -1;
  }

  private activeChapterPillLabel(): string {
    if (this.viewPoints.length === 0) {
      return '';
    }
    const idx: number = this.activeChapterIdx >= 0 && this.activeChapterIdx < this.viewPoints.length
      ? this.activeChapterIdx
      : 0;
    const prefix: string = this.activeChapterIdx >= 0
      ? (String(idx + 1) + '/' + String(this.viewPoints.length) + ' · ')
      : ('共 ' + String(this.viewPoints.length) + ' 节 · ');
    return prefix + this.viewPoints[idx].content;
  }

  private chapterRangeLabel(vp: VideoViewPoint, idx: number): string {
    const endSec: number = vp.toSec > vp.fromSec
      ? vp.toSec
      : ((idx + 1 < this.viewPoints.length && this.viewPoints[idx + 1].fromSec > vp.fromSec)
        ? this.viewPoints[idx + 1].fromSec
        : Math.max(vp.fromSec, Math.floor(this.chapterDurationSec())));
    const span: number = Math.max(0, endSec - vp.fromSec);
    if (span > 0) {
      return Format.duration(vp.fromSec) + ' - ' + Format.duration(endSec) + ' · ' + Format.duration(span);
    }
    return Format.duration(vp.fromSec);
  }

  private seekToChapter(vp: VideoViewPoint, closeSheet: boolean = false): void {
    Haptics.tick();
    this.chapterLocateNonce += 1;
    if (closeSheet) {
      this.episodeSheetOpen = false;
    }
    this.seekAndSync(vp.fromSec * 1000, true);
    Toast.playerInfo('跳转章节：' + vp.content);
    this.scheduleAutoHideControls();
  }

  private jumpRelativeChapter(delta: number): void {
    if (this.viewPoints.length === 0) {
      return;
    }
    const baseIdx: number = this.activeChapterIdx >= 0 ? this.activeChapterIdx : 0;
    const targetIdx: number = Math.max(0, Math.min(this.viewPoints.length - 1, baseIdx + delta));
    if (targetIdx === baseIdx && this.activeChapterIdx >= 0) {
      Toast.playerInfo(delta < 0 ? '已在第一节' : '已在最后一节');
      return;
    }
    this.seekToChapter(this.viewPoints[targetIdx], false);
  }

  private viewPointTitleAt(ms: number): string {
    const idx: number = this.chapterIndexAtMs(ms);
    if (idx < 0 || idx >= this.viewPoints.length) {
      return '';
    }
    return this.viewPoints[idx].content;
  }

  private viewPointBadgeAt(ms: number): string {
    const idx: number = this.chapterIndexAtMs(ms);
    if (idx < 0 || idx >= this.viewPoints.length) {
      return '';
    }
    return '第 ' + String(idx + 1) + '/' + String(this.viewPoints.length) + ' 节 · ' + this.viewPoints[idx].content;
  }

  private resetPreviewShotState(dispose: boolean = false): void {
    this.videoShot = null;
    this.dragPreviewSheetUrl = '';
    this.dragPreviewCol = 0;
    this.dragPreviewRow = 0;
    this.dragPreviewRev = 0;
    this.videoShotRequestedKey = '';
    this.lastPreviewFrameKey = '';
    this.videoShotCache.clear(!dispose);
  }

  private requestVideoShotMeta(bvid: string, cid: number, sessionSeq: number): void {
    if (bvid === '') {
      return;
    }
    const reqKey: string = bvid + ':' + String(cid > 0 ? cid : 0);
    if (this.videoShotRequestedKey === reqKey) {
      return;
    }
    if (cid <= 0 && this.videoShot !== null) {
      return;
    }
    this.videoShotRequestedKey = reqKey;
    void BiliVideoApi.fetchVideoShot(bvid, cid).then((vs: VideoShotInfo | null) => {
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || bvid !== this.currentBvid) {
        return;
      }
      if (cid > 0 && this.currentCid > 0 && cid !== this.currentCid) {
        return;
      }
      if (vs === null) {
        if (this.videoShotRequestedKey === reqKey) {
          this.videoShotRequestedKey = '';
        }
        return;
      }
      this.videoShot = vs;
      if (vs.images.length > 0) {
        if (this.isDraggingSlider) {
          this.syncDragPreviewFrame(this.dragPreviewMs);
        } else if (!NetUtil.isCellular()) {
          // 延后 4.5s 再静默预解码缩略图雪碧图，避免开播前几秒在主线程抢占网络与解码资源
          const firstSheet: string = vs.images[0];
          this.sessionScope.scheduleSession('session.videoShotWarm', 4500, () => {
            if (!this.pageDisposed && sessionSeq === this.videoSessionSeq &&
              this.videoShot === vs && !NetUtil.isCellular()) {
              void this.videoShotCache.ensureSheet(firstSheet, vs);
            }
          });
        }
      }
    });
  }

  private previewShotBoxW(): number {
    const shot: VideoShotInfo | null = this.videoShot;
    const rawRatio: number = (shot !== null && shot.imgXSize > 0 && shot.imgYSize > 0)
      ? (shot.imgXSize / shot.imgYSize)
      : (16 / 9);
    const ratio: number = Math.max(0.5, Math.min(2.5, rawRatio));
    const large: boolean = this.isFullscreen || this.stageH >= 280;
    const maxW: number = large ? 160 : 128;
    const maxH: number = large ? 96 : 76;
    const hAtMaxW: number = Math.round(maxW / ratio);
    if (hAtMaxW <= maxH) {
      return maxW;
    }
    return Math.max(48, Math.round(maxH * ratio));
  }

  private previewShotBoxH(): number {
    const shot: VideoShotInfo | null = this.videoShot;
    const rawRatio: number = (shot !== null && shot.imgXSize > 0 && shot.imgYSize > 0)
      ? (shot.imgXSize / shot.imgYSize)
      : (16 / 9);
    const ratio: number = Math.max(0.5, Math.min(2.5, rawRatio));
    const large: boolean = this.isFullscreen || this.stageH >= 280;
    const maxW: number = large ? 160 : 128;
    const maxH: number = large ? 96 : 76;
    return Math.min(maxH, Math.max(44, Math.round(maxW / ratio)));
  }

  private syncDragPreviewFrame(ms: number): void {
    const shot: VideoShotInfo | null = this.videoShot;
    if (shot === null) {
      if (this.currentBvid !== '' && this.param.isLive !== true) {
        this.requestVideoShotMeta(this.currentBvid, this.currentCid, this.videoSessionSeq);
      }
      this.dragPreviewSheetUrl = '';
      this.lastPreviewFrameKey = '';
      return;
    }
    const loc: VideoShotFrameLoc | null = resolveVideoShotFrame(shot, ms);
    if (loc === null) {
      this.dragPreviewSheetUrl = '';
      this.lastPreviewFrameKey = '';
      return;
    }
    const frameKey: string = String(loc.sheetIdx) + ':' + String(loc.col) + ':' + String(loc.row);
    if (frameKey === this.lastPreviewFrameKey &&
      this.dragPreviewSheetUrl === loc.sheetUrl &&
      this.videoShotCache.hasSheet(loc.sheetUrl)) {
      return;
    }
    if (this.videoShotCache.hasSheet(loc.sheetUrl)) {
      this.dragPreviewSheetUrl = loc.sheetUrl;
      this.dragPreviewCol = loc.col;
      this.dragPreviewRow = loc.row;
      this.dragPreviewRev += 1;
      this.lastPreviewFrameKey = frameKey;
      if (loc.nextSheetUrl !== '' && !this.videoShotCache.hasSheet(loc.nextSheetUrl) && !this.videoShotCache.isFailed(loc.nextSheetUrl)) {
        void this.videoShotCache.ensureSheet(loc.nextSheetUrl, shot);
      }
      return;
    }
    const reqSessionSeq: number = this.videoSessionSeq;
    void this.videoShotCache.ensureSheet(loc.sheetUrl, shot).then((ok: boolean) => {
      if (!ok || this.pageDisposed || reqSessionSeq !== this.videoSessionSeq || this.videoShot !== shot) {
        return;
      }
      if (!this.isDraggingSlider) {
        return;
      }
      const latestLoc: VideoShotFrameLoc | null = resolveVideoShotFrame(this.videoShot, this.dragPreviewMs);
      if (latestLoc === null || !this.videoShotCache.hasSheet(latestLoc.sheetUrl)) {
        return;
      }
      this.dragPreviewSheetUrl = latestLoc.sheetUrl;
      this.dragPreviewCol = latestLoc.col;
      this.dragPreviewRow = latestLoc.row;
      this.dragPreviewRev += 1;
      this.lastPreviewFrameKey = String(latestLoc.sheetIdx) + ':' + String(latestLoc.col) + ':' + String(latestLoc.row);
    });
  }

  private clearHideTimer(): void {
    this.sessionScope.cancelPage('ui.hideCtrl');
  }

  private onControlsVisibleChange(): void {
    if (this.controlsVisible) {
      if (!this.pageDisposed && !this.isVideoCollapsedActive() && !this.sessionScope.hasPageTimer('ui.hideCtrl')) {
        this.scheduleAutoHideControls();
      }
    } else {
      this.clearHideTimer();
    }
    this.syncFsClockTimer(this.controlsVisible);
  }

  private ensureAutoHideArmedIfNeeded(): void {
    if (this.pageDisposed || !this.pageActive || !this.controlsVisible || !this.isPlaying) {
      return;
    }
    if (this.isVideoCollapsedActive() || this.hasAnySheetOpen()) {
      return;
    }
    if (this.sliderBarTouchActive && !this.isDraggingSlider && (Date.now() - this.sliderBarTouchTs) > 650) {
      this.sliderBarTouchActive = false;
    }
    if (this.isDraggingSlider || this.sliderBarTouchActive || this.dragMode !== '' || this.isPinching || this.longPressBoosting) {
      return;
    }
    if (!this.sessionScope.hasPageTimer('ui.hideCtrl')) {
      this.scheduleAutoHideControls();
    }
  }

  private scheduleAutoHideControls(): void {
    this.clearHideTimer();
    if (this.pageDisposed) {
      return;
    }
    const timeoutMs: number = PrefsStore.settings().extendControlsDuration ? 12000 : 3600;
    this.sessionScope.schedulePage('ui.hideCtrl', timeoutMs, () => {
      if (this.pageDisposed || !this.controlsVisible) {
        return;
      }
      if (this.sliderBarTouchActive && !this.isDraggingSlider && (Date.now() - this.sliderBarTouchTs) > 650) {
        this.sliderBarTouchActive = false;
      }
      if (this.isDraggingSlider || this.sliderBarTouchActive || this.dragMode !== '' ||
        this.isPinching || this.longPressBoosting || this.hasAnySheetOpen()) {
        this.scheduleAutoHideControls();
        return;
      }
      if (this.isPlaying && !this.isVideoCollapsedActive()) {
        this.controlsVisible = false;
      }
    });
  }

  private toggleControls(): void {
    this.clearFsControlsRevealTimer();
    this.controlsVisible = !this.controlsVisible;
    if (this.controlsVisible) {
      this.scheduleAutoHideControls();
    }
    this.ensurePlayerKeyFocus();
  }

  private showVrFovHud(keepOpen: boolean): void {
    this.gestureHud.showVrFovHud(keepOpen);
  }

  private resetVrForVideoSwitch(): void {
    this.gestureHud.hideVrFovHudNow();
    this.vrCtrl.detach();
    this.vrCtrl.resetCameraState(false);
    this.vrVideoSurfaceId = '';
    this.vrDisplaySurfaceId = '';
    this.vrUserDisabledBvid = '';
    this.vrAutoToastBvid = '';
    this.isVrVideo = false;
    this.vrModeActive = false;
    this.vrProjectionMode = VR_PROJ_SPHERE;
    this.vrFovDeg = VR_FOV_DEFAULT;
    this.colorHost.resetVpeFailure();
    this.syncColorDisplayState();
  }

  private notifyDetectedVrVideo(bvid: string): void {
    if (this.pageDisposed || this.param.isLive === true) {
      return;
    }
    if (bvid !== '' && bvid !== this.currentBvid) {
      return;
    }
    this.isVrVideo = true;
    if (!this.vrModeActive && this.vrUserDisabledBvid !== this.currentBvid && !this.audioOnlyMode) {
      this.enableVrMode(true);
    }
  }

  private enableVrMode(autoTriggered: boolean): void {
    if (this.param.isLive === true || this.audioOnlyMode) {
      return;
    }
    if (!this.vrModeActive) {
      this.resetVideoZoom(false);
      this.vrCtrl.resetCameraState(false);
      this.vrProjectionMode = VR_PROJ_SPHERE;
      this.vrFovDeg = VR_FOV_DEFAULT;
      this.vrCtrl.setMirrored(this.videoMirrored);
      this.vrCtrl.setGyroEnabled(this.vrGyroOn);
      if (this.surfaceId !== '' && this.avCtrl !== null) {
        this.avCtrl.markSurfaceDetached(this.surfaceId);
      }
      this.vrModeActive = true;
      this.syncColorDisplayState();
      if (this.avCtrl !== null) {
        void this.avCtrl.teardownStandbyPiP();
      }
      if (this.currentBvid !== '' && this.vrUserDisabledBvid === this.currentBvid) {
        this.vrUserDisabledBvid = '';
      }
    }
    if (autoTriggered) {
      if (this.vrAutoToastBvid !== this.currentBvid) {
        this.vrAutoToastBvid = this.currentBvid;
        Toast.playerInfo('已开启 360° 全景模式，拖曳或转动手机环顾视角');
      }
    } else {
      Haptics.tick();
      Toast.playerOk('已开启 360° 全景视角');
    }
  }

  private disableVrMode(userManual: boolean): void {
    if (userManual) {
      this.vrUserDisabledBvid = this.currentBvid;
      Haptics.tick();
      Toast.playerInfo('已切换为普通平面画面');
    }
    this.gestureHud.hideVrFovHudNow();
    const oldVrSid: string = this.vrVideoSurfaceId;
    this.vrCtrl.detach();
    this.vrVideoSurfaceId = '';
    this.vrDisplaySurfaceId = '';
    if (oldVrSid !== '' && this.avCtrl !== null) {
      this.avCtrl.markSurfaceDetached(oldVrSid);
    }
    this.vrModeActive = false;
    this.syncColorDisplayState();
    this.syncAutoSystemPiP();
  }

  private toggleVrMode(): void {
    if (this.vrModeActive) {
      this.disableVrMode(true);
    } else {
      this.enableVrMode(false);
    }
  }

  private toggleVrGyro(): void {
    const next: boolean = !this.vrGyroOn;
    this.vrGyroOn = next;
    Haptics.tick();
    const ok: boolean = this.vrCtrl.setGyroEnabled(next);
    if (!next) {
      Toast.playerInfo('已关闭陀螺仪，可手势拖曳环顾');
    } else if (!ok) {
      Toast.playerInfo('当前设备不支持陀螺仪，请手势拖曳视角');
    } else {
      Toast.playerInfo('已开启陀螺仪体感视角');
    }
    this.scheduleAutoHideControls();
  }

  private recenterVrView(): void {
    Haptics.tick();
    this.vrCtrl.recenterAnimated();
    this.vrFovDeg = VR_FOV_DEFAULT;
    Toast.playerInfo('已回正全景视角');
    this.scheduleAutoHideControls();
  }

  private setVrProjection(mode: number): void {
    Haptics.tick();
    this.vrProjectionMode = mode;
    this.vrCtrl.setProjectionMode(mode);
    Toast.playerInfo('全景视图：' + vrProjectionLabel(mode));
    this.scheduleAutoHideControls();
  }

  private async onVrVideoSurfaceReady(videoSid: string, displaySid: string): Promise<void> {
    this.vrVideoSurfaceId = videoSid;
    this.vrDisplaySurfaceId = displaySid;
    this.vrCtrl.setMirrored(this.videoMirrored);
    this.vrCtrl.setProjectionMode(this.vrProjectionMode);
    this.vrCtrl.setGyroEnabled(this.vrGyroOn);
    this.vrCtrl.setPaused(this.audioOnlyMode || this.appBackgrounded);
    if (this.avCtrl !== null) {
      await this.avCtrl.init(videoSid);
      if (this.pageDisposed) {
        return;
      }
      if (this.initialSessionBooted && !this.appBackgrounded) {
        this.avCtrl.updateSurface(videoSid);
      }
    }
    if (this.param.isBangumi === true && ((this.param.seasonId ?? 0) > 0 || (this.param.epId ?? 0) > 0) && !this.initialSessionBooted) {
      this.initialSessionBooted = true;
      await this.loadBangumiSession(this.param.seasonId ?? 0, this.param.epId ?? 0);
    } else if (this.currentBvid !== '' && !this.initialSessionBooted) {
      this.initialSessionBooted = true;
      await this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
    }
  }

  private async onColorVideoSurfaceReady(videoSid: string, displaySid: string): Promise<void> {
    this.colorHost.onVideoSurfaceReady(videoSid, displaySid);
    if (this.vrModeActive || this.colorHost.isDirect()) {
      return;
    }
    this.colorHost.setPausedIfActive(this.audioOnlyMode || this.appBackgrounded);
    if (this.avCtrl !== null) {
      await this.avCtrl.init(videoSid);
      if (this.pageDisposed || this.avCtrl === null) {
        return;
      }
      if (this.initialSessionBooted && !this.appBackgrounded) {
        this.avCtrl.updateSurface(videoSid);
      }
    }
    if (this.param.isBangumi === true && ((this.param.seasonId ?? 0) > 0 || (this.param.epId ?? 0) > 0) && !this.initialSessionBooted) {
      this.initialSessionBooted = true;
      await this.loadBangumiSession(this.param.seasonId ?? 0, this.param.epId ?? 0);
    } else if (this.currentBvid !== '' && !this.initialSessionBooted) {
      this.initialSessionBooted = true;
      await this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
    }
  }

  private async onSurfaceReady(sid: string): Promise<void> {
    this.surfaceId = sid;
    if (this.vrModeActive || !this.colorHost.isDirect()) {
      return;
    }
    if (this.avCtrl !== null) {
      await this.avCtrl.init(sid);
      if (this.pageDisposed || this.avCtrl === null) {
        // 进入播放页后快速返回：页面已销毁时不再继续启动会话，避免后台空转拉流与请求
        return;
      }
      if (this.initialSessionBooted && !this.appBackgrounded) {
        void this.avCtrl.handleForegroundReturn(sid);
      }
      this.syncAutoSystemPiP();
    }
    if (this.param.isBangumi === true && ((this.param.seasonId ?? 0) > 0 || (this.param.epId ?? 0) > 0) && !this.initialSessionBooted) {
      this.initialSessionBooted = true;
      await this.loadBangumiSession(this.param.seasonId ?? 0, this.param.epId ?? 0);
    } else if (this.currentBvid !== '' && !this.initialSessionBooted) {
      this.initialSessionBooted = true;
      await this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
    }
  }

  private resolvePreferredSessionQuality(): number {
    const cfg: AppSettings = PrefsStore.settings();
    return resolveSessionPreferredQuality({
      isFullscreen: this.isFullscreen,
      isCellular: NetUtil.isCellular(),
      wifiQuality: cfg.wifiQuality,
      cellularQuality: cfg.cellularQuality,
      fullscreenQuality: cfg.fullscreenQuality,
      hdrPlayEnabled: cfg.hdrPlayEnabled,
      dvSupported: SafeArea.isDisplayDolbyVisionSupported(),
      hdrSupported: SafeArea.isDisplayHdrSupported(),
      smoothPriority: cfg.smoothPriority
    });
  }

  private async loadBangumiSession(
    seasonId: number,
    epId: number,
    preferredAid: number = 0,
    forceAutoPlay: boolean = false,
    overrideStartMs: number = -1
  ): Promise<void> {
    const sessionSeq: number = this.sessionScope.nextSession();
    this.cancelKeyboardRightHold(true);
    this.videoSessionSeq = sessionSeq;
    this.suppressCloudResume = overrideStartMs >= 0;
    this.silentPausedByDoubleTap = false;
    const adoptingLive: boolean = this.adoptedFromInAppPip;
    this.adoptedFromInAppPip = false;
    const restoredSnap: PlayerPipSessionSnapshot | null = this.restoredPipSnapshot;
    this.restoredPipSnapshot = null;
    const hasRestoredSnap: boolean = restoredSnap !== null &&
      (restoredSnap.epId === epId || (epId <= 0 && restoredSnap.cid === this.currentCid));
    if (!adoptingLive) {
      this.ensureLiveAvCtrl();
      this.portraitQualityBeforeFs = 0;
      this.sessionScope.cancelPage('fs.deferredQuality');
      if (!hasRestoredSnap) {
        this.streamBundle = null;
      }
    }
    this.clearPendingSecondaryLoads();
    if (!hasRestoredSnap) {
      this.resetVrForVideoSwitch();
    }
    if (!adoptingLive) {
      this.isBuffering = true;
      this.firstFrameReady = false;
      this.playStartPending = false;
      this.syncHdrDisplayState(false);
      this.hasPlayerDuration = false;
    }
    this.playError = '';
    if (!hasRestoredSnap) {
      this.danmakus = [];
      this.dmHitBridge.setItems([]);
      this.loadedDmSegments.clear();
      this.loadingDmSegments.clear();
      this.dmSegFailAt.clear();
      this.resetDanmakuLikeCache();
      this.resetSubtitleAndAiContext();
      this.viewPoints = [];
      this.hasOfficialViewPoints = false;
      this.chapterRatios = [];
      this.activeChapterIdx = -1;
      this.highEnergy = null;
      this.highEnergyBars = [];
      this.resetPreviewShotState(false);
      this.onlineTotal = '';
      this.clearOwnerCardStats();
      if (seasonId > 0 && seasonId !== this.bangumiFollowedSeasonId) {
        this.bangumiFollowed = (!this.switchedInPlace && this.param.isBangumi === true &&
          this.param.bangumiFollowed === true && (this.param.seasonId ?? 0) === seasonId);
        this.bangumiFollowedSeasonId = seasonId;
        this.bangumiFollowTouched = false;
        this.bangumiFollowServerSyncedSid = 0;
      }
      this.bangumiFollowPending = false;
      if (seasonId > 0) {
        this.syncBangumiFollowStatus(seasonId, sessionSeq);
      }
      this.currentAid = preferredAid > 0 ? Math.floor(preferredAid) : 0;
      this.resetCommentStateForSwitch(true);
    }

    let detail: VideoDetailModel | null = (hasRestoredSnap && restoredSnap !== null) ? restoredSnap.detail : null;
    let bgmStreamTask: Promise<PlayStreamBundle | null> | null = null;
    if (detail === null) {
      const bgmEntry: WarmBangumiEntry | null = this.prefetchedBangumiEntry ?? PlayPreloadCache.takeBangumi(seasonId, epId);
      this.prefetchedBangumiEntry = null;
      if (bgmEntry !== null) {
        this.prefetchedBangumiTask = null;
        bgmStreamTask = bgmEntry.streamTask;
        detail = await bgmEntry.detailTask;
      } else if (this.prefetchedBangumiTask !== null) {
        const bt: Promise<VideoDetailModel | null> = this.prefetchedBangumiTask;
        this.prefetchedBangumiTask = null;
        detail = await bt;
      } else {
        detail = await BiliVideoApi.fetchBangumiDetail(seasonId, epId);
      }
    } else {
      this.prefetchedBangumiEntry = null;
      this.prefetchedBangumiTask = null;
    }
    if (this.pageDisposed || sessionSeq !== this.videoSessionSeq) {
      return;
    }
    if (detail === null) {
      if (await this.tryStartOfflineFallback(
        this.currentBvid, this.currentCid, epId, preferredAid, false, forceAutoPlay, overrideStartMs,
        adoptingLive, hasRestoredSnap, restoredSnap, sessionSeq, true
      )) {
        return;
      }
      this.switchingVideoSession = false;
      this.isBuffering = false;
      this.commentsLoading = false;
      this.playError = '加载番剧信息失败，请稍后重试';
      return;
    }
    this.detail = detail;
    const resolvedSid: number = detail.seasonId ?? seasonId;
    if (resolvedSid > 0) {
      if (resolvedSid !== this.bangumiFollowedSeasonId) {
        this.bangumiFollowedSeasonId = resolvedSid;
        this.bangumiFollowTouched = false;
        this.bangumiFollowServerSyncedSid = 0;
      }
      if (!this.bangumiFollowTouched && this.bangumiFollowServerSyncedSid !== resolvedSid && detail.bangumiFollowed !== undefined) {
        this.bangumiFollowed = detail.bangumiFollowed;
      }
      if (resolvedSid !== seasonId) {
        this.syncBangumiFollowStatus(resolvedSid, sessionSeq);
      }
    }
    this.currentBvid = detail.bvid;
    this.currentAid = detail.aid;
    this.currentCid = detail.cid;
    this.likeCount = detail.likeCount;
    this.shareCount = detail.shareCount;
    if (!this.hasPlayerDuration || this.durationMs <= 0) {
      this.durationMs = detail.duration * 1000;
      this.onDurationUpdated();
    }
    let activeEpId: number = epId;
    if (activeEpId <= 0 && detail.seasonEpisodes !== undefined && detail.seasonEpisodes.length > 0) {
      activeEpId = detail.seasonEpisodes[0].epId ?? 0;
    }
    this.currentEpId = activeEpId;
    if (!PrefsStore.settings().incognitoMode && ((detail.seasonId ?? 0) > 0 || activeEpId > 0 || detail.bvid !== '')) {
      PrefsStore.pushLocalHistory({
        id: 'lh_bgm_' + String(detail.seasonId ?? activeEpId) + '_' + String(activeEpId),
        bvid: detail.bvid,
        aid: detail.aid,
        cid: detail.cid,
        title: detail.title,
        cover: detail.cover,
        ownerName: detail.ownerName,
        ownerMid: detail.ownerMid,
        ownerFace: detail.ownerFace,
        viewCount: detail.viewCount,
        danmakuCount: detail.danmakuCount,
        likeCount: detail.likeCount,
        duration: detail.duration,
        pubdate: Math.floor(Date.now() / 1000),
        tname: detail.tname,
        badgeText: detail.tname !== '' ? detail.tname : '番剧',
        isLive: false,
        roomId: 0,
        progressSec: detail.bvid !== '' ? PrefsStore.loadProgressSec(detail.bvid, detail.cid) : 0,
        historyBusiness: 'pgc',
        isBangumi: true,
        seasonId: detail.seasonId,
        epId: activeEpId > 0 ? activeEpId : undefined
      });
      AppStorage.setOrCreate('mineAssetsTick', Date.now());
      AppStorage.setOrCreate('mineHistoryTick', Date.now());
    }
    if (detail.bvid !== '') {
      PrefsStore.markVideoWatched(BiliHttp.authIdentityTag(), detail.bvid, !PrefsStore.settings().incognitoMode);
    }
    if (detail.seasonEpisodes !== undefined && detail.seasonEpisodes.length > 0) {
      void WatchProgressSync.ensureCloudSyncedForEpisodes(detail.seasonEpisodes, true);
    }

    if (adoptingLive) {
      this.switchingVideoSession = false;
      if (this.avCtrl !== null) {
        this.avCtrl.setMetadata(detail.title, detail.ownerName, detail.cover, this.durationMs);
      }
      if (this.streamBundle === null) {
        void BiliVideoApi.fetchBangumiPlayUrl(activeEpId, detail.cid, this.currentQuality).then((s: PlayStreamBundle | null) => {
          if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && s !== null) {
            this.streamBundle = s;
          }
        });
      }
    } else {
      let stream: PlayStreamBundle | null = bgmStreamTask !== null ? await bgmStreamTask : null;
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq) {
        return;
      }
      if (stream === null) {
        stream = await BiliVideoApi.fetchBangumiPlayUrl(activeEpId, detail.cid, this.currentQuality);
        if (this.pageDisposed || sessionSeq !== this.videoSessionSeq) {
          return;
        }
        if (stream !== null) {
          PlayPreloadCache.prewarmBundle(stream, this.currentQuality, true);
        }
      }
      this.streamBundle = stream;
      if (this.avCtrl !== null) {
        this.switchingVideoSession = false;
        this.isBuffering = true;
        this.avCtrl.setMetadata(detail.title, detail.ownerName, detail.cover, this.durationMs);
        if (stream !== null) {
          if (stream.durationMs > 0 && (!this.hasPlayerDuration || this.durationMs <= 0)) {
            this.durationMs = stream.durationMs;
            this.onDurationUpdated();
          }
          const bCfg: AppSettings = PrefsStore.settings();
          const allowAutoPlay: boolean = (forceAutoPlay || (bCfg.autoPlayOnEnter && (!bCfg.autoPlayWifiOnly || !NetUtil.isCellular()))) && this.isPlaybackPermitted();
          const bgmDurMs: number = resolveEffectiveVideoPartDurationMs(
            this.durationMs, 0, stream.durationMs, 0,
            detail.duration > 0 ? detail.duration : this.param.duration, 1
          );
          const paramStartPos: number = (!this.switchedInPlace && this.param.startMs !== undefined && this.param.startMs > 0)
            ? this.param.startMs
            : 0;
          const bgmDecision: ResumeStartDecision = resolveInitialResumeDecision({
            explicitStartMs: paramStartPos > 0 ? paramStartPos : undefined,
            explicitIsAutoResume: !this.switchedInPlace && this.param.startMsIsAutoResume === true,
            local: detail.bvid !== '' ? PrefsStore.loadProgressRecord(detail.bvid, detail.cid) : null,
            cloud: BiliHttp.hasLoginCookie()
              ? sharedWatchProgressIndex.lookupCloud(BiliHttp.authIdentityTag(), detail.bvid, detail.cid, activeEpId, false)
              : null,
            durationMs: bgmDurMs,
            overrideResumeMs: overrideStartMs
          });
          const startPosMs: number = reconcileResumeWithActualDuration(bgmDecision.resumeMs, bgmDurMs, bgmDecision.isAutoResume);
          if (bgmDecision.suppressCloudResume || (bgmDecision.resumeMs > 0 && startPosMs <= 0)) {
            this.suppressCloudResume = true;
          }
          this.sessionAppliedResumeMs = startPosMs > 0 ? startPosMs : (this.suppressCloudResume ? -1 : 0);
          this.applySessionPos(startPosMs, false, sessionSeq);
          const bgmReqQn: number = this.reconcileInitialFullscreenQuality(stream, this.currentQuality);
          this.avCtrl.setNextStartAutoResume(startPosMs > 0 && bgmDecision.isAutoResume);
          const picked = await this.avCtrl.playBundle(stream, bgmReqQn, stream.durlFallbackUrl, startPosMs, allowAutoPlay, this.audioOnlyMode);
          if (this.pageDisposed || sessionSeq !== this.videoSessionSeq) {
            return;
          }
          if (picked !== null && !this.audioOnlyMode && picked.id > 0 && picked.id < 30000) {
            this.currentQuality = picked.id;
            if (isDolbyVisionQuality(bgmReqQn) && !isDolbyVisionQuality(picked.id) &&
              !SafeArea.isDisplayDolbyVisionSupported() && this.hasTrackForQuality(126)) {
              const no125: boolean = picked.id !== 125 && PrefsStore.settings().hdrPlayEnabled &&
                SafeArea.isDisplayHdrSupported() && !this.hasTrackForQuality(125);
              Toast.playerInfo(no125
                ? ('当前设备暂不支持杜比视界且该片源无 HDR 真彩轨，已自动降级至 ' + qualityLabelOf(picked.id))
                : ('当前设备暂不支持杜比视界色彩映射，已自动降级至 ' + qualityLabelOf(picked.id)));
            }
          }
        } else {
          if (await this.tryStartOfflineFallback(
            detail.bvid, detail.cid, activeEpId, detail.aid, false, forceAutoPlay, overrideStartMs,
            false, hasRestoredSnap, restoredSnap, sessionSeq, true
          )) {
            return;
          }
          this.isBuffering = false;
          this.playError = '该剧集需大会员或当前地区不可播放';
        }
      }
    }
    const dispatchBgmSecondary = (): void => {
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq) {
        return;
      }
      if (detail !== null && detail.cid > 0) {
        if (this.danmakuOn) {
          this.ensureDanmakuForMs(Math.max(0, this.currentMs), true);
        }
        if (detail.bvid !== '') {
          if (!hasRestoredSnap || this.playerV2MetaLoadedCid !== detail.cid) {
            void this.loadAuxiliaryMeta(detail.bvid, detail.cid, detail.aid, sessionSeq);
          } else if (restoredSnap !== null && shouldRefreshPipVolatileMeta(restoredSnap.savedAt, Date.now())) {
            this.refreshVolatilePipMeta(detail.bvid, detail.cid, detail.aid, sessionSeq);
          }
          if (!hasRestoredSnap || this.sponsorLoadedKey === '') {
            this.loadSponsorSegments(detail.bvid, detail.cid, sessionSeq, false);
          }
        }
      }
      if (detail !== null && detail.aid > 0) {
        const bgmOid: string = String(detail.aid);
        if (!hasRestoredSnap || (this.comments.length === 0 && !this.commentClosed && this.loadedCommentOid !== bgmOid)) {
          void this.loadVideoComments(bgmOid, this.commentSortMode, sessionSeq);
        } else {
          this.commentsLoading = false;
        }
      } else {
        this.commentsLoading = false;
      }
    };
    if (this.heroPushRunning) {
      this.pendingSecondaryLoad = dispatchBgmSecondary;
      this.secondaryDeferredForHero = true;
    } else {
      dispatchBgmSecondary();
    }
  }

  private onAuthRefresh(): void {
    if (this.pageDisposed || this.param.isLive === true) {
      return;
    }
    this.likePending = false;
    this.coinPending = false;
    this.triplePending = false;
    this.watchLaterPending = false;
    if (!BiliHttp.hasLoginCookie()) {
      this.liked = false;
      this.coined = false;
      this.coinedCount = 0;
      this.coinCountDelta = 0;
      this.faved = false;
      this.watchLater = false;
      sharedWatchLaterStore.syncAccountTag('');
      this.bangumiFollowed = false;
      this.bangumiFollowServerSyncedSid = 0;
      this.ownerFollowed = false;
      this.staffFollowPendingMids.clear();
      this.staffFollowPendingRev += 1;
      this.resetSeasonSubscribeState();
      return;
    }
    const targetAid: number = this.currentAid > 0 ? this.currentAid : (this.detail !== null ? this.detail.aid : 0);
    this.syncVideoRelation(this.currentBvid, targetAid, this.videoSessionSeq);
    this.syncStaffFollowStates(this.resolvedCurrentStaff());
    const activeSid: number = this.detail !== null && this.detail.isBangumi === true
      ? (this.detail.seasonId ?? 0)
      : (this.param.isBangumi === true ? (this.param.seasonId ?? 0) : 0);
    if (activeSid > 0) {
      this.bangumiFollowTouched = false;
      this.bangumiFollowServerSyncedSid = 0;
      this.syncBangumiFollowStatus(activeSid, this.videoSessionSeq);
    }
  }

  private syncBangumiFollowStatus(seasonId: number, sessionSeq: number): void {
    const cleanSid: number = Math.floor(seasonId);
    if (this.pageDisposed || this.param.isLive === true || cleanSid <= 0 || !BiliHttp.hasLoginCookie()) {
      return;
    }
    const reqSeq: number = ++this.bangumiFollowSyncSeq;
    void BiliVideoApi.fetchBangumiUserStatus(cleanSid).then((st: BangumiUserStatus) => {
      if (this.pageDisposed || reqSeq !== this.bangumiFollowSyncSeq || sessionSeq !== this.videoSessionSeq) {
        return;
      }
      if (this.bangumiFollowTouched || this.bangumiFollowPending) {
        return;
      }
      if (st.ok && (st.login || st.followed)) {
        this.bangumiFollowed = st.followed;
        this.bangumiFollowedSeasonId = cleanSid;
        this.bangumiFollowServerSyncedSid = cleanSid;
      }
    });
  }

  private syncWatchLaterFromCache(bvid: string, aid: number): void {
    if (this.pageDisposed || this.param.isLive === true || this.watchLaterPending) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      this.watchLater = false;
      return;
    }
    const cleanBv: string = bvid.trim();
    const cleanAid: number = aid > 0 ? Math.floor(aid) : 0;
    if (cleanBv === '' && cleanAid <= 0) {
      return;
    }
    const authTag: string = BiliHttp.authIdentityTag();
    if (sharedWatchLaterStore.hasKnownState(authTag, cleanBv, cleanAid)) {
      this.watchLater = sharedWatchLaterStore.isInWatchLater(authTag, cleanBv, cleanAid);
    }
  }

  private onWatchLaterRevChange(): void {
    if (this.pageDisposed || this.param.isLive === true || this.watchLaterPending) {
      return;
    }
    const targetAid: number = this.currentAid > 0 ? this.currentAid : (this.detail !== null ? this.detail.aid : 0);
    this.syncWatchLaterFromCache(this.currentBvid, targetAid);
  }

  private syncVideoRelation(bvid: string, aid: number, sessionSeq: number): void {
    if (this.pageDisposed || this.param.isLive === true || !BiliHttp.hasLoginCookie()) {
      return;
    }
    const cleanBv: string = bvid.trim();
    const cleanAid: number = aid > 0 ? Math.floor(aid) : 0;
    if (cleanBv === '' && cleanAid <= 0) {
      return;
    }
    const reqSeq: number = ++this.relationSyncSeq;
    this.syncWatchLaterFromCache(cleanBv, cleanAid);
    void BiliUserApi.ensureWatchLaterSynced().then((synced: boolean) => {
      if (!synced || this.pageDisposed || reqSeq !== this.relationSyncSeq || sessionSeq !== this.videoSessionSeq) {
        return;
      }
      if (cleanBv !== '' && cleanBv !== this.currentBvid) {
        return;
      }
      this.syncWatchLaterFromCache(cleanBv, cleanAid);
    });
    void BiliVideoApi.fetchVideoRelation(cleanBv, cleanAid).then((rel: VideoRelationState | null) => {
      if (rel === null || this.pageDisposed || reqSeq !== this.relationSyncSeq || sessionSeq !== this.videoSessionSeq) {
        return;
      }
      if (cleanBv !== '' && cleanBv !== this.currentBvid) {
        return;
      }
      if (!this.likePending && !this.triplePending) {
        this.liked = rel.like;
        DynamicStatStore.syncVideoLikeState(cleanBv, cleanAid, rel.like, undefined, false);
      }
      if (!this.coinPending && !this.triplePending) {
        this.coinedCount = Math.max(0, rel.coin);
        this.coined = rel.coin > 0;
      }
      if (!this.favSubmitting && !this.triplePending) {
        this.faved = rel.favorite;
      }
      if (rel.hasSeasonFav === true && !this.seasonSubPending) {
        const srvFav: boolean = rel.seasonFav === true;
        this.seasonRelationSyncedBvid = cleanBv;
        this.seasonRelationSyncedFav = srvFav;
        const activeSid: number = this.activeUgcSeasonId();
        if (activeSid > 0) {
          const eff: boolean | undefined = sharedSeasonSubscribeCache.resolveEffectiveState(BiliHttp.cookieMid(), activeSid, srvFav);
          this.seasonSubscribed = eff === true;
          this.seasonSubSeasonId = activeSid;
        } else {
          this.seasonSubscribed = srvFav;
        }
      }
    });
  }

  private fetchCurrentVideoBgmIfEnabled(bvid: string, cid: number, aid: number, sessionSeq: number): void {
    const resolvedAid: number = aid > 0 ? aid : (this.currentAid > 0 ? this.currentAid : bvToAv(bvid));
    if (!shouldFetchVideoBgmList(this.showVideoBgmEntry, this.param.isLive === true, resolvedAid, cid)) {
      return;
    }
    this.bgmLoadedCid = cid;
    void BiliMusicApi.fetchVideoBgmList(resolvedAid, cid).then((tracks: VideoBgmTrack[]) => {
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || cid !== this.currentCid || (bvid !== '' && bvid !== this.currentBvid)) {
        return;
      }
      if (tracks.length > 0) {
        this.videoBgmTracks = mergeVideoBgmTrackLists(tracks, this.videoBgmTracks);
      }
    });
  }

  private onShowVideoBgmEntryChange(): void {
    if (!this.showVideoBgmEntry) {
      this.bgmSheetOpen = false;
      return;
    }
    if (this.pageDisposed || this.param.isLive === true || this.currentCid <= 0) {
      return;
    }
    if (this.bgmLoadedCid !== this.currentCid) {
      this.fetchCurrentVideoBgmIfEnabled(this.currentBvid, this.currentCid, this.currentAid, this.videoSessionSeq);
    }
  }

  private async loadAuxiliaryMeta(bvid: string, cid: number, aid: number = 0, sessionSeq: number = this.videoSessionSeq): Promise<void> {
    this.syncVideoRelation(bvid, aid, sessionSeq);
    if (this.detail !== null && this.detail.isBangumi !== true && this.detail.ownerMid > 0) {
      this.requestOwnerCardStats(this.detail.ownerMid);
    } else if (this.detail === null && this.param.isBangumi !== true && this.param.ownerMid > 0) {
      this.requestOwnerCardStats(this.param.ownerMid);
    }
    void BiliVideoApi.fetchOnlineTotal(bvid, cid).then((cnt: string) => {
      if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && bvid === this.currentBvid && cid === this.currentCid) {
        this.onlineTotal = normalizeOnlineWatchingText(cnt);
      }
    });
    void BiliVideoApi.fetchVideoTags(bvid).then((tags: string[]) => {
      if (bvid === this.currentBvid) {
        this.videoTags = tags;
      }
    });
    const bgmAid: number = aid > 0 ? aid : (this.currentAid > 0 ? this.currentAid : bvToAv(bvid));
    this.fetchCurrentVideoBgmIfEnabled(bvid, cid, bgmAid, sessionSeq);
    const heMode: string = PrefsStore.settings().danmakuHighEnergyMode;
    if (heMode === 'gaussian') {
      this.tryBuildLocalHighEnergy();
    } else if (heMode !== 'off') {
      this.fetchOfficialHighEnergy(bvid, cid, aid);
    }
    this.requestVideoShotMeta(bvid, cid, sessionSeq);
    void BiliVideoApi.fetchPlayerV2Meta(bvid, cid).then((meta: PlayerV2Meta) => {
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || cid !== this.currentCid || (bvid !== '' && bvid !== this.currentBvid)) {
        return;
      }
      this.playerV2MetaLoadedCid = cid;
      if (meta.bgmInfo !== undefined) {
        this.videoBgmTracks = mergeVideoBgmTrackLists(this.videoBgmTracks, [meta.bgmInfo]);
      }
      if (meta.viewPoints.length > 0) {
        this.hasOfficialViewPoints = true;
        this.viewPoints = meta.viewPoints;
        this.rebuildChapterMarkerRatios();
      } else {
        this.hasOfficialViewPoints = false;
        this.tryApplyDescChaptersFallback();
      }
      const officialTracks: SubtitleTrackMeta[] = meta.subtitles.slice();
      const mergedTracks: SubtitleTrackMeta[] = officialTracks.slice();
      if (this.activeOfflineSubtitleCues.length > 0) {
        mergedTracks.push({
          id: OFFLINE_CACHED_SUBTITLE_TRACK_ID,
          lan: 'offline_cached',
          lanDoc: '离线缓存字幕',
          url: OFFLINE_CACHED_SUBTITLE_TRACK_URL
        });
      }
      const cachedAsr: AsrCachedSubtitleRecord | null = AiClientApi.loadAsrSubtitleCache(bvid, cid);
      if (cachedAsr !== null && cachedAsr.cues.length > 0) {
        this.asrSubtitleCues = cachedAsr.cues;
        this.asrSubtitleTruncated = cachedAsr.truncated;
        this.asrSubtitleEstimatedTs = cachedAsr.estimatedTimestamps;
        mergedTracks.push({
          id: ASR_LOCAL_TRACK_ID,
          lan: 'asr_local',
          lanDoc: '语音转写（已缓存）',
          url: ''
        });
      }
      this.subtitleTracks = mergedTracks;
      if (meta.is360 === true) {
        this.notifyDetectedVrVideo(bvid);
      }
      // 云端进度兜底：当本地与路由均无续播点且刚起播在前 4 秒时，若云端存在有效未完播断点则自动同步续播；
      // 本地/云端已标记完播或真实时长尚未落定时严格禁止回拉，杜绝已看完或未看过视频被误拉至片尾
      const cloudPosMs: number = meta.lastPlayTimeMs ?? 0;
      const cloudCid: number = meta.lastPlayCid ?? 0;
      const cloudCompleted: boolean = meta.lastPlayCompleted === true;
      const detailLoadedForV2: boolean = this.detail !== null && this.detail.bvid === bvid;
      let partDurSecV2: number = 0;
      if (detailLoadedForV2 && this.detail !== null) {
        for (let pi = 0; pi < this.detail.pages.length; pi++) {
          if (this.detail.pages[pi].cid === cid && this.detail.pages[pi].duration > 0) {
            partDurSecV2 = this.detail.pages[pi].duration;
            break;
          }
        }
      }
      const effectiveDurMsV2: number = resolveEffectiveVideoPartDurationMs(
        this.durationMs,
        this.avCtrl !== null ? this.avCtrl.getCurrentDurationMs() : 0,
        this.streamBundle !== null ? this.streamBundle.durationMs : 0,
        partDurSecV2,
        detailLoadedForV2 && this.detail !== null ? this.detail.duration : 0,
        detailLoadedForV2 && this.detail !== null ? this.detail.pages.length : 2
      );
      if ((cloudCompleted || cloudPosMs >= 1000) && bvid !== '') {
        const metaDurSec: number = effectiveDurMsV2 > 0 ? Math.floor(effectiveDurMsV2 / 1000) : 0;
        WatchProgressSync.ingestSingleCloudProgress(
          bvid,
          cloudCid > 0 ? cloudCid : cid,
          cloudCompleted ? (metaDurSec > 0 ? metaDurSec : -1) : (cloudPosMs / 1000),
          metaDurSec,
          cloudCompleted,
          this.currentEpId
        );
      }
      if (cloudCompleted && this.sessionAppliedResumeMs === 0) {
        this.suppressCloudResume = true;
        this.sessionAppliedResumeMs = -1;
      }
      const isMultiPartVideo: boolean = detailLoadedForV2 && this.detail !== null && this.detail.pages.length > 1 && this.detail.isBangumi !== true;
      const localRecV2: WatchProgressRecord | null = bvid !== '' ? PrefsStore.loadProgressRecord(bvid, cid) : null;
      const cloudIdxRecV2: WatchProgressRecord | null = BiliHttp.hasLoginCookie()
        ? sharedWatchProgressIndex.lookupCloud(BiliHttp.authIdentityTag(), bvid, cid, this.currentEpId, false)
        : null;
      if (this.avCtrl !== null &&
        !this.pageDisposed &&
        !this.switchingVideoSession &&
        sessionSeq === this.videoSessionSeq &&
        this.param.isLive !== true &&
        shouldApplyCloudV2Resume({
          suppressCloudResume: this.suppressCloudResume,
          sessionAppliedResumeMs: this.sessionAppliedResumeMs,
          cloudPosMs: cloudPosMs,
          cloudCompleted: cloudCompleted,
          cloudCid: cloudCid,
          currentCid: cid,
          isMultiPartVideo: isMultiPartVideo,
          detailLoaded: detailLoadedForV2,
          currentPosMs: this.currentMs,
          durationMs: effectiveDurMsV2,
          localCompleted: localRecV2 !== null && localRecV2.completed,
          cloudIndexCompleted: cloudIdxRecV2 !== null && cloudIdxRecV2.completed
        })) {
        this.sessionAppliedResumeMs = cloudPosMs;
        this.applySessionPos(cloudPosMs, true, sessionSeq);
        this.avCtrl.seekTo(cloudPosMs);
        Toast.playerInfo('已同步上次进度 ' + Format.durationMs(cloudPosMs));
      }
      if (shouldApplyAutoSubtitleOnMeta(this.userPickedSubtitleManually, this.subtitleOn, this.activeSubIdx)) {
        this.applyAutoSubtitlePreference(officialTracks, cid);
      }
      if (this.aiSubMode === 'chat' && this.aiContextCues.length === 0 && officialTracks.length > 0) {
        void this.preloadOfficialAiSubtitleIfAllowed(officialTracks, cid);
      }
    });
  }

  private canOpenInAppMiniWindow(): boolean {
    const epId: number = this.currentEpId > 0 ? this.currentEpId : (this.param.epId ?? 0);
    if ((this.detail !== null && this.detail.isBangumi === true) ||
      (this.detail === null && !this.switchedInPlace && this.param.isBangumi === true)) {
      return epId > 0 || (this.currentBvid !== '' && this.currentCid > 0);
    }
    return this.currentBvid !== '' && this.currentCid > 0;
  }

  private shouldAutoOpenInAppMiniWindow(): boolean {
    const pipCfg: AppSettings = PrefsStore.settings();
    if (!pipCfg.inAppPipEnabled || !pipCfg.autoPip) {
      return false;
    }
    if (!this.canOpenInAppMiniWindow()) {
      return false;
    }
    if (this.castState.protocol !== 'none') {
      return false;
    }
    return this.isPlaying || (this.avCtrl !== null && this.avCtrl.getState() === 'playing');
  }

  private async openInAppMiniWindow(
    silentAuto: boolean = false,
    customToast: string = '',
    clearToHome: boolean = false
  ): Promise<void> {
    if (this.openingInAppPip || this.popCommitted || this.pageDisposed || !this.canOpenInAppMiniWindow()) {
      return;
    }
    const willHeroPip: boolean = !clearToHome && this.canHeroPopToMiniWindow();
    this.openingInAppPip = true;
    this.exitingToMiniWindow = true;
    this.heroPopTargetPip = willHeroPip;
    this.heroPopDeferTeardown = willHeroPip;
    this.popCommitted = true;
    this.unmountVolPanel();
    SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    if (this.avCtrl !== null) {
      this.avCtrl.setPipStateListener(null);
      void this.avCtrl.teardownStandbyPiP();
    }
    if (!silentAuto) {
      Haptics.tap();
    }
    const d: VideoDetailModel | null = this.detail;
    const effSeasonEps: VideoSeasonEpisode[] = this.effectiveSeasonEpisodes();
    const effSeasonTitle: string = this.effectiveSeasonTitle();
    const livePosNow: number = this.avCtrl !== null ? this.avCtrl.getCurrentPosMs() : 0;
    const rawPipStartMs: number = livePosNow > 0 ? livePosNow : this.currentMs;
    const pipEndedNow: boolean = this.completedProgressKey === (this.currentBvid + ':' + String(this.currentCid)) ||
      (this.avCtrl !== null && this.avCtrl.getState() === 'completed');
    const pipStartMs: number = isResumePositionCompleted(rawPipStartMs, this.durationMs, pipEndedNow) ? 0 : rawPipStartMs;
    this.progressPersistedOnExit = true;
    this.persistCurrentProgressNow();
    const effPipRelated: VideoCardItem[] = resolveEffectiveRelatedSnapshot(
      this.related,
      this.pendingRelatedAfterTransition,
      this.pendingRelatedBvidAfterTransition,
      this.pendingRelatedSeqAfterTransition,
      this.currentBvid,
      this.videoSessionSeq
    );
    const payload: InAppPipPayload = {
      bvid: this.currentBvid,
      aid: d !== null ? d.aid : this.param.aid,
      cid: this.currentCid,
      title: d !== null ? d.title : this.param.title,
      cover: d !== null ? d.cover : this.param.cover,
      ownerName: d !== null ? d.ownerName : this.param.ownerName,
      ownerMid: d !== null ? d.ownerMid : this.param.ownerMid,
      ownerFace: d !== null ? d.ownerFace : this.param.ownerFace,
      duration: Math.floor(this.durationMs / 1000),
      startMs: pipStartMs,
      quality: this.currentQuality,
      isLive: false,
      roomId: 0,
      isBangumi: d !== null ? d.isBangumi : this.param.isBangumi,
      seasonId: d !== null ? d.seasonId : this.param.seasonId,
      epId: this.currentEpId > 0 ? this.currentEpId : this.param.epId,
      videoWidth: this.videoW,
      videoHeight: this.videoH,
      is360: this.isVrVideo,
      pages: (d !== null && d.isBangumi !== true && d.pages.length > 1) ? d.pages.slice() : undefined,
      seasonEpisodes: effSeasonEps.length > 1 ? effSeasonEps.slice() : undefined,
      seasonTitle: effSeasonTitle !== '' ? effSeasonTitle : undefined,
      playlist: this.playlistItems.length > 1 ? this.playlistItems.slice() : undefined,
      playlistIndex: this.playlistItems.length > 1 ? this.playlistIdx : undefined,
      related: effPipRelated.length > 0 ? effPipRelated.slice(0, 20) : undefined,
      history: this.playedVideoHistory.length > 0 ? this.playedVideoHistory.slice(-20) : undefined,
      playLoopMode: this.playLoopMode,
      localFilePath: this.activeLocalFilePath !== '' ? this.activeLocalFilePath : undefined,
      preferOffline: (this.sessionPreferOffline || this.activeLocalFilePath !== '') ? true : undefined,
      offlineQualityLabel: this.activeOfflineQualityLabel !== '' ? this.activeOfflineQualityLabel : undefined
    };
    const snapKey: string = InAppPipManager.makeMediaKey(payload.bvid, payload.cid, 0, payload.epId ?? 0);
    PlayerPipSessionStore.saveSnapshot(this.capturePipSessionSnapshot(snapKey));
    this.pageActive = false;
    if (willHeroPip) {
      // 在移交 AVPlayer / 卸载页面 Surface 前异步冻结当前实时视频帧（不阻塞主线程），确保一镜到底平滑收敛到小窗
      await this.prepareHeroPopVisualsAsync(true);
    }
    let popped: boolean = false;
    try {
      let handoffCtrl: AvPlayerController | null = null;
      if (!this.audioOnlyMode && !this.vrModeActive && this.avCtrl !== null && this.avCtrl.canSeamlessHandoff()) {
        // 零中断移交活跃播放器给应用内小窗：不静音、不暂停、不重拉流，直接热切换渲染 Surface 保持连续播放
        handoffCtrl = this.avCtrl;
        this.avCtrl = null;
        handoffCtrl.detachCallbacks();
      } else if (this.avCtrl !== null) {
        const old: AvPlayerController = this.avCtrl;
        this.avCtrl = null;
        old.silenceAndPauseNow(true, willHeroPip);
        await old.release();
      }
      this.colorPlan = this.colorHost.detachForHandoff(handoffCtrl);
      SafeArea.leaveWideGamut(this.wideGamutToken);
      InAppPipManager.open(payload, handoffCtrl, this.streamBundle, this.isHdrActive, willHeroPip);
      if (customToast !== '') {
        Toast.playerInfo(customToast);
      } else if (!silentAuto) {
        Toast.playerOk('已切入应用内悬浮小窗（可拖曳 / 双指缩放）');
      }
      if (!this.pageDisposed) {
        popped = true;
        if (clearToHome && this.stack.size() > 1) {
          this.stack.clear(true);
        } else {
          this.stack.pop();
        }
      }
    } finally {
      if (!popped) {
        if (willHeroPip) {
          InAppPipManager.revealFromHero();
        }
        this.openingInAppPip = false;
        this.exitingToMiniWindow = false;
        this.heroPopTargetPip = false;
        this.popCommitted = false;
        this.heroPopFrozen = false;
        this.releaseHeroPopSnap();
      }
    }
  }

  private hasRestoredPipDetail(): boolean {
    return this.restoredPipSnapshot !== null && this.restoredPipSnapshot.detail !== null;
  }

  private adoptInAppPipHandoff(key: string, fromPip: boolean, cfg: AppSettings, rebindLiveSurface: boolean): boolean {
    const adopted: InAppPipHandoff | null = InAppPipManager.claimExpandHandoff(key);
    const pipSnap: PlayerPipSessionSnapshot | null = (adopted !== null || fromPip)
      ? PlayerPipSessionStore.takeSnapshot(key) : null;
    let adoptedCtrl: boolean = false;
    if (adopted !== null && !adopted.ctrl.isDisposed()) {
      if (rebindLiveSurface && this.avCtrl !== null && this.avCtrl !== adopted.ctrl) {
        const prevCtrl: AvPlayerController = this.avCtrl;
        this.avCtrl = null;
        prevCtrl.setPipStateListener(null);
        prevCtrl.silenceAndPauseNow(true);
        void prevCtrl.release();
      }
      this.adoptedFromInAppPip = true;
      this.avCtrl = adopted.ctrl;
      this.avCtrl.rebindCallbacks(this.buildPlayerCallbacks());
      if (rebindLiveSurface) {
        const liveSid: string = this.queryLiveSurfaceId();
        if (liveSid !== '') { this.avCtrl.updateSurface(liveSid); }
      }
      if (adopted.bundle !== null) { this.streamBundle = adopted.bundle; }
      this.isPlaying = adopted.ctrl.getState() === 'playing';
      this.firstFrameReady = true;
      this.isBuffering = false;
      const livePos: number = adopted.ctrl.getCurrentPosMs();
      if (livePos > 0) {
        this.currentMs = livePos;
        this.latestTimeUpdateMs = livePos;
        this.latestTimeUpdateSessionSeq = this.videoSessionSeq;
        this.dmHitBridge.setTimeMs(livePos);
        if (this.viewPoints.length > 0) {
          this.syncActiveChapterIndex(livePos);
        }
      }
      const liveDur: number = adopted.ctrl.getCurrentDurationMs();
      if (liveDur > 0) { this.durationMs = liveDur; this.hasPlayerDuration = true; }
      const vw: number = adopted.ctrl.getVideoWidth();
      const vh: number = adopted.ctrl.getVideoHeight();
      if (vw > 0 && vh > 0) { this.updateVideoDimensions(vw, vh); }
      const liveQn: number = adopted.ctrl.getActiveQualityId();
      if (liveQn > 0 && liveQn < 30000) { this.currentQuality = liveQn; }
      if (this.param.isLive !== true) {
        this.playbackSpeed = adopted.ctrl.getCurrentSpeed();
        this.dmHitBridge.setPlaybackSpeed(this.playbackSpeed);
        adopted.ctrl.setLooping(this.playLoopMode === 'single');
      }
      this.syncHdrDisplayState(adopted.isHdr || adopted.ctrl.isHdrActive());
      adoptedCtrl = true;
    }
    if (pipSnap !== null) {
      this.restoredPipSnapshot = pipSnap;
      this.applyRestoredPipSnapshot(pipSnap, cfg);
    }
    return adoptedCtrl;
  }

  private capturePipSessionSnapshot(key: string): PlayerPipSessionSnapshot {
    const cfg: AppSettings = PrefsStore.settings();
    const segs: number[] = [];
    this.loadedDmSegments.forEach((seg: number) => { segs.push(seg); });
    const isBangumiNow: boolean = (this.detail !== null && this.detail.isBangumi === true) ||
      (this.detail === null && this.param.isBangumi === true && !this.switchedInPlace);
    return {
      key: key, savedAt: Date.now(), bvid: this.currentBvid, aid: this.currentAid, cid: this.currentCid, epId: this.currentEpId,
      detail: resolveEffectiveDetailSnapshot(
        this.detail,
        this.pendingDetailAfterHero,
        this.pendingDetailSeqAfterHero,
        this.currentBvid,
        this.videoSessionSeq,
        isBangumiNow
      ),
      related: resolveEffectiveRelatedSnapshot(
        this.related,
        this.pendingRelatedAfterTransition,
        this.pendingRelatedBvidAfterTransition,
        this.pendingRelatedSeqAfterTransition,
        this.currentBvid,
        this.videoSessionSeq
      ),
      comments: this.comments.slice(),
      commentServerTotal: this.commentServerTotal, commentSortMode: this.commentSortMode,
      commentHasMore: this.commentHasMore, commentClosed: this.commentClosed,
      commentFilteredOutCount: this.commentFilteredOutCount, commentPage: this.commentPage, loadedCommentOid: this.loadedCommentOid,
      liked: this.liked, coined: this.coined, coinedCount: this.coinedCount, coinCountDelta: this.coinCountDelta,
      faved: this.faved, watchLater: this.watchLater, likeCount: this.likeCount, shareCount: this.shareCount,
      bangumiFollowed: this.bangumiFollowed, bangumiFollowedSeasonId: this.bangumiFollowedSeasonId,
      bangumiFollowServerSyncedSid: this.bangumiFollowServerSyncedSid,
      ownerFollowed: this.ownerFollowed, ownerFans: this.ownerFans, ownerVideos: this.ownerVideos, ownerStatsMid: this.ownerStatsMid,
      ownerOfficialVerify: this.ownerOfficialVerify,
      ownerCollections: this.ownerCollections.slice(), ownerHasLiveReplay: this.ownerHasLiveReplay,
      ownerCollectionsMid: this.ownerCollectionsMid, matchedSeriesTitle: this.matchedSeriesTitle,
      matchedSeriesEpisodes: this.matchedSeriesEpisodes.slice(), matchedSeriesCollection: this.matchedSeriesCollection,
      videoTags: this.videoTags.slice(), videoBgmTracks: this.videoBgmTracks.slice(), onlineTotal: this.onlineTotal,
      viewPoints: this.viewPoints.slice(), hasOfficialViewPoints: this.hasOfficialViewPoints,
      highEnergy: this.highEnergy, videoShot: this.videoShot, danmakus: this.danmakus.slice(), loadedDmSegments: segs,
      sponsorSegments: this.sponsorSegments.slice(), sponsorLoadedKey: this.sponsorLoadedKey,
      subtitle: {
        subtitleOn: this.subtitleOn, activeSubIdx: this.activeSubIdx, secondarySubIdx: this.secondarySubIdx,
        userPickedManually: this.userPickedSubtitleManually, globalSubtitleOnAtSave: cfg.subtitleOn,
        globalSubtitlePrefAtSave: cfg.subtitlePref,
        playerV2Loaded: this.playerV2MetaLoadedCid > 0 && this.playerV2MetaLoadedCid === this.currentCid,
        tracks: this.subtitleTracks.slice(), cues: this.subtitleCues.slice(),
        secondaryCues: this.secondarySubtitleCues.slice(), asrCues: this.asrSubtitleCues.slice(),
        asrTruncated: this.asrSubtitleTruncated, asrEstimatedTs: this.asrSubtitleEstimatedTs
      },
      aiContextCues: this.aiContextCues.slice(), aiContextSource: this.aiContextSource, aiSummary: this.aiSummary,
      activeTab: this.activeTab, dualRightTab: this.dualRightTab, descExpanded: this.descExpanded,
      playlistItems: this.playlistItems.slice(), playlistIdx: this.playlistIdx,
      videoHistoryStack: this.videoHistoryStack.slice(), switchedInPlace: this.switchedInPlace,
      isVrVideo: this.isVrVideo, vrModeActive: this.vrModeActive, aspectMode: this.aspectMode,
      userOverrodeAspectInVideo: this.userOverrodeAspectInVideo, audioOnlyMode: this.audioOnlyMode,
      localFilePath: this.activeLocalFilePath !== '' ? this.activeLocalFilePath : undefined,
      offlineQualityLabel: this.activeOfflineQualityLabel !== '' ? this.activeOfflineQualityLabel : undefined
    };
  }

  private applyRestoredPipSnapshot(snap: PlayerPipSessionSnapshot, cfg: AppSettings): void {
    this.detail = snap.detail;
    this.related = snap.related.slice();
    this.relatedEntered = this.related.length > 0;
    this.restoredRelatedBvid = this.related.length > 0 ? snap.bvid : '';
    this.comments = HomeFilterEngine.filterLocalBlockedComments(snap.comments.slice());
    this.commentServerTotal = snap.commentServerTotal; this.commentSortMode = snap.commentSortMode;
    this.commentHasMore = snap.commentHasMore; this.commentClosed = snap.commentClosed;
    this.commentFilteredOutCount = snap.commentFilteredOutCount; this.commentPage = snap.commentPage;
    this.loadedCommentOid = snap.loadedCommentOid;
    this.commentsLoading = snap.comments.length === 0 && !snap.commentClosed && snap.loadedCommentOid === '';
    this.liked = snap.liked; this.coined = snap.coined; this.coinedCount = snap.coinedCount;
    this.coinCountDelta = snap.coinCountDelta; this.faved = snap.faved;
    const wlTag: string = BiliHttp.hasLoginCookie() ? BiliHttp.authIdentityTag() : '';
    this.watchLater = wlTag !== '' && sharedWatchLaterStore.hasKnownState(wlTag, snap.bvid, snap.aid)
      ? sharedWatchLaterStore.isInWatchLater(wlTag, snap.bvid, snap.aid)
      : (snap.watchLater === true);
    this.likeCount = snap.likeCount; this.shareCount = snap.shareCount;
    this.bangumiFollowed = snap.bangumiFollowed; this.bangumiFollowedSeasonId = snap.bangumiFollowedSeasonId;
    this.bangumiFollowServerSyncedSid = snap.bangumiFollowServerSyncedSid;
    if (snap.detail !== null) {
      this.reconcileSeasonSubscribeForDetail(snap.detail);
    }
    this.ownerFollowed = snap.ownerFollowed; this.ownerFans = snap.ownerFans;
    this.ownerVideos = snap.ownerVideos; this.ownerStatsMid = snap.ownerStatsMid;
    this.ownerOfficialVerify = snap.ownerOfficialVerify ?? -1;
    if (snap.detail !== null) {
      this.syncStaffFollowStates(resolveEffectiveStaffList(snap.detail, snap.aid, snap.bvid));
    }
    this.ownerCollections = snap.ownerCollections.slice(); this.ownerHasLiveReplay = snap.ownerHasLiveReplay;
    this.ownerCollectionsMid = snap.ownerCollectionsMid; this.matchedSeriesTitle = snap.matchedSeriesTitle;
    this.matchedSeriesEpisodes = snap.matchedSeriesEpisodes.slice(); this.matchedSeriesCollection = snap.matchedSeriesCollection;
    this.videoTags = snap.videoTags.slice(); this.videoBgmTracks = snap.videoBgmTracks !== undefined ? snap.videoBgmTracks.slice() : []; this.bgmLoadedCid = this.videoBgmTracks.length > 0 ? snap.cid : 0; this.onlineTotal = snap.onlineTotal;
    this.viewPoints = snap.viewPoints.slice(); this.hasOfficialViewPoints = snap.hasOfficialViewPoints;
    if (this.viewPoints.length > 0) { this.rebuildChapterMarkerRatios(); }
    this.highEnergy = snap.highEnergy;
    if (this.highEnergy !== null) { this.refreshHighEnergyBars(); }
    this.videoShot = snap.videoShot;
    this.danmakus = snap.danmakus.slice();
    this.dmHitBridge.setItems(this.danmakus);
    this.loadedDmSegments.clear();
    for (let i = 0; i < snap.loadedDmSegments.length; i++) { this.loadedDmSegments.add(snap.loadedDmSegments[i]); }
    this.sponsorSegments = snap.sponsorSegments.slice(); this.sponsorLoadedKey = snap.sponsorLoadedKey;
    this.subtitleTracks = snap.subtitle.tracks.slice();
    this.asrSubtitleCues = snap.subtitle.asrCues.slice();
    this.asrSubtitleTruncated = snap.subtitle.asrTruncated;
    this.asrSubtitleEstimatedTs = snap.subtitle.asrEstimatedTs;
    this.playerV2MetaLoadedCid = snap.subtitle.playerV2Loaded ? snap.cid : 0;
    const subRes: ResolvedPipSubtitleRestore = resolvePipSubtitleRestore(snap.subtitle, cfg.subtitleOn, cfg.subtitlePref);
    this.subtitleOn = subRes.subtitleOn; this.activeSubIdx = subRes.activeSubIdx;
    this.secondarySubIdx = subRes.secondarySubIdx; this.userPickedSubtitleManually = subRes.userPickedManually;
    this.subtitleCues = subRes.preserveCues ? snap.subtitle.cues.slice() : [];
    this.secondarySubtitleCues = subRes.preserveCues ? snap.subtitle.secondaryCues.slice() : [];
    this.activeSubtitleText = ''; this.activeSecondarySubText = '';
    this.aiContextCues = snap.aiContextCues.slice(); this.aiContextSource = snap.aiContextSource; this.aiSummary = snap.aiSummary !== null ? normalizeAiSummaryItem(snap.aiSummary) : null;
    if (subRes.preserveCues) {
      this.syncSubtitleAtMs(this.currentMs);
    } else if (subRes.needAutoApply && this.officialSubtitleTracks().length > 0) {
      this.applyAutoSubtitlePreference(this.officialSubtitleTracks(), snap.cid);
    }
    this.descExpanded = snap.descExpanded;
    if (snap.playlistItems.length > 0) { this.playlistItems = snap.playlistItems.slice(); this.playlistIdx = snap.playlistIdx; }
    this.videoHistoryStack = snap.videoHistoryStack.slice(); this.videoHistoryDepth = this.videoHistoryStack.length;
    this.switchedInPlace = snap.switchedInPlace; this.isVrVideo = snap.isVrVideo; this.vrModeActive = snap.vrModeActive;
    if (snap.aspectMode !== '') { this.aspectMode = snap.aspectMode; this.userOverrodeAspectInVideo = snap.userOverrodeAspectInVideo; }
    this.audioOnlyMode = snap.audioOnlyMode;
    if (snap.localFilePath !== undefined && snap.localFilePath !== '') {
      this.activeLocalFilePath = snap.localFilePath;
      this.activeOfflineQualityLabel = snap.offlineQualityLabel ?? '';
    }
    this.syncColorDisplayState();
    if (snap.detail !== null && snap.detail.isBangumi === true) { this.panelTabs = buildPlayerPanelTabs(cfg, true); }
    if (this.hasPanelTab(snap.activeTab)) { this.activeTab = snap.activeTab; }
    this.dualRightTab = snap.dualRightTab;
    this.dualRightTab = this.effectiveDualRightTab();
    this.syncCommentTabLabel();
    this.panelSwiperInitIdx = this.panelTabIndexOf(this.activeTab);
    this.dualRightSwiperInitIdx = this.dualRightTabIndexOf(this.dualRightTab);
  }

  private refreshVolatilePipMeta(bvid: string, cid: number, aid: number, sessionSeq: number): void {
    this.syncVideoRelation(bvid, aid, sessionSeq);
    if (bvid !== '' && cid > 0) {
      void BiliVideoApi.fetchOnlineTotal(bvid, cid).then((cnt: string) => {
        if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && bvid === this.currentBvid && cid === this.currentCid) {
          this.onlineTotal = normalizeOnlineWatchingText(cnt);
        }
      });
    }
  }

  private reconcileRestoredPipSecondary(
    bvid: string, activeCid: number, cmtOid: string, sessionSeq: number, snap: PlayerPipSessionSnapshot
  ): void {
    if (this.pageDisposed || sessionSeq !== this.videoSessionSeq) { return; }
    this.secondaryDispatchedSessionSeq = sessionSeq;
    const aidForMeta: number = this.currentAid > 0 && this.currentBvid === bvid
      ? this.currentAid
      : (this.detail !== null && this.detail.bvid === bvid && this.detail.aid > 0 ? this.detail.aid : this.param.aid);
    if (this.related.length === 0) {
      this.restoredRelatedBvid = '';
      void BiliVideoApi.fetchRelated(bvid).then((list: VideoCardItem[]) => {
        if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid) {
          this.related = list;
          this.relatedEntered = list.length > 0;
        }
      });
    }
    const resolvedOid: string = this.resolveCommentOid(bvid, /^\d+$/.test(cmtOid) ? Number(cmtOid) : 0);
    if (this.comments.length === 0 && !this.commentClosed && (resolvedOid === '' || resolvedOid !== this.loadedCommentOid)) {
      if (resolvedOid === '' || resolvedOid !== this.loadingCommentOid) {
        void this.loadVideoComments(resolvedOid, this.commentSortMode, sessionSeq);
      }
    } else {
      this.commentsLoading = false;
    }
    if (this.playerV2MetaLoadedCid !== activeCid && activeCid > 0) {
      void this.loadAuxiliaryMeta(bvid, activeCid, aidForMeta, sessionSeq);
    } else if (shouldRefreshPipVolatileMeta(snap.savedAt, Date.now())) {
      this.refreshVolatilePipMeta(bvid, activeCid, aidForMeta, sessionSeq);
    }
    const ownerMid: number = this.detail !== null ? this.detail.ownerMid : this.param.ownerMid;
    if (ownerMid > 0 && this.detail !== null && this.detail.isBangumi !== true) {
      if (this.ownerStatsMid !== ownerMid) { this.requestOwnerCardStats(ownerMid); }
      if (this.ownerCollectionsMid !== ownerMid) {
        this.requestOwnerCollections(ownerMid, this.detail.bvid, this.detail.title,
          this.detail.seasonEpisodes !== undefined && this.detail.seasonEpisodes.length > 1);
      }
    }
    if (this.danmakuOn && activeCid > 0) { this.ensureDanmakuForMs(Math.max(0, this.currentMs), true); }
    if (this.sponsorLoadedKey === '') { this.loadSponsorSegments(bvid, activeCid, sessionSeq, false); }
  }

  private async tryStartOfflineFallback(
    bvid: string,
    cid: number,
    epId: number,
    resolvedAidInit: number,
    forceStartZero: boolean,
    forceAutoPlay: boolean,
    overrideResumeMs: number,
    adoptingLive: boolean,
    hasRestoredSnap: boolean,
    restoredSnap: PlayerPipSessionSnapshot | null,
    sessionSeq: number,
    onlineFailed: boolean
  ): Promise<boolean> {
    const caches: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
    const netConnected: boolean = NetUtil.getCompactNetworkStatus().connected;
    const dec: OfflinePlaybackDecision = resolveOfflinePlaybackCandidate({
      explicitFilePath: this.sessionExplicitLocalPath,
      preferOffline: onlineFailed ? false : this.sessionPreferOffline,
      bvid: bvid,
      cid: cid,
      epId: epId,
      caches: caches,
      isFileReady: (fp: string): boolean => VideoGalleryHelper.isLocalVideoReady(fp),
      networkConnected: netConnected,
      onlineFailed: onlineFailed
    });
    if (!dec.shouldPlayLocal) {
      return false;
    }
    await this.startLocalOfflineSession(
      dec, caches, bvid, cid, resolvedAidInit, forceStartZero, forceAutoPlay,
      overrideResumeMs, adoptingLive, hasRestoredSnap, restoredSnap, sessionSeq, netConnected
    );
    return true;
  }

  private async startLocalOfflineSession(
    decision: OfflinePlaybackDecision,
    allCaches: OfflineCacheItem[],
    bvid: string,
    preferredCid: number,
    resolvedAidInit: number,
    forceStartZero: boolean,
    forceAutoPlay: boolean,
    overrideResumeMs: number,
    adoptingLive: boolean,
    hasRestoredSnap: boolean,
    restoredSnap: PlayerPipSessionSnapshot | null,
    sessionSeq: number,
    netConnected: boolean
  ): Promise<void> {
    const hyd: OfflineSessionHydration = prepareOfflineSessionHydration(
      decision, allCaches, bvid, preferredCid, this.currentCid, resolvedAidInit, this.param
    );
    if (hyd.cid > 0) {
      this.currentCid = hyd.cid;
    }
    if (hyd.bvid !== '' && this.currentBvid === '') {
      this.currentBvid = hyd.bvid;
    }
    this.activeLocalFilePath = decision.localFilePath;
    this.activeOfflineQualityLabel = hyd.qualityLabel;
    this.dataSaverHold = false;
    this.cellularConfirmHold = false;
    this.playError = '';
    if (hyd.parsedQn > 0) {
      this.currentQuality = hyd.parsedQn;
    }
    if (this.detail === null || (hyd.bvid !== '' && this.detail.bvid !== hyd.bvid)) {
      this.detail = hyd.detail;
    }
    if (!this.hasPlayerDuration && hyd.durationSec > 0) {
      this.durationMs = hyd.durationSec * 1000;
      this.onDurationUpdated();
    }
    if (hyd.cachedSubtitleCues.length > 0 && this.subtitleCues.length === 0) {
      this.activeOfflineSubtitleCues = hyd.cachedSubtitleCues;
      const trackIdx: number = this.subtitleTracks.length;
      const nextTracks: SubtitleTrackMeta[] = this.subtitleTracks.slice();
      nextTracks.push({ id: OFFLINE_CACHED_SUBTITLE_TRACK_ID, lan: 'offline_cached', lanDoc: '离线缓存字幕', url: OFFLINE_CACHED_SUBTITLE_TRACK_URL });
      this.subtitleTracks = nextTracks;
      if (this.subtitleOn) {
        this.activeSubIdx = trackIdx;
        this.subtitleCues = hyd.cachedSubtitleCues;
        this.syncSubtitleAtMs(this.currentMs);
      }
    }
    const matchesParam: boolean = this.param.bvid === '' || this.param.bvid === hyd.bvid;
    const paramStart: number = matchesParam && this.param.startMs !== undefined && this.param.startMs > 0 ? this.param.startMs : 0;
    const resumeDecision: ResumeStartDecision = resolveInitialResumeDecision({
      explicitStartMs: paramStart > 0 ? paramStart : undefined,
      explicitIsAutoResume: matchesParam && this.param.startMsIsAutoResume === true,
      local: hyd.bvid !== '' ? PrefsStore.loadProgressRecord(hyd.bvid, hyd.cid) : null,
      cloud: null,
      durationMs: this.durationMs,
      forceStartZero: forceStartZero,
      overrideResumeMs: overrideResumeMs
    });
    const resumeMs: number = resumeDecision.resumeMs;
    this.suppressCloudResume = true;
    this.sessionAppliedResumeMs = resumeMs > 0 ? resumeMs : -1;
    if (!adoptingLive) {
      this.applySessionPos(resumeMs, forceStartZero || overrideResumeMs >= 0, sessionSeq);
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (!adoptingLive && this.avCtrl !== null) {
      const tAuthor: string = this.detail !== null && this.detail.ownerName !== '' ? this.detail.ownerName : this.param.ownerName;
      const tCover: string = this.detail !== null && this.detail.cover !== '' ? this.detail.cover : this.param.cover;
      this.avCtrl.setMetadata(this.resolveAvSessionTitle(), tAuthor, tCover, this.durationMs);
      const allowAutoPlay: boolean = (forceAutoPlay || cfg.autoPlayOnEnter) && this.isPlaybackPermitted();
      this.switchingVideoSession = false;
      this.isBuffering = true;
      this.avCtrl.setNextStartAutoResume(resumeDecision.isAutoResume);
      await this.avCtrl.loadDirectUrl(decision.localFilePath, resumeMs, allowAutoPlay, false, this.audioOnlyMode);
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq) {
        return;
      }
      if (hyd.toastText !== '') {
        Toast.playerInfo(hyd.toastText);
      }
    } else if (adoptingLive) {
      this.switchingVideoSession = false;
    }
    if (!netConnected || hyd.bvid === '' || hyd.bvid.startsWith('ep')) {
      this.commentsLoading = false;
      return;
    }
    this.attachParallelDetailTask(BiliVideoApi.fetchDetail(hyd.bvid), hyd.bvid, hyd.cid, sessionSeq);
    const cmtOid: string = this.resolveCommentOid(hyd.bvid, resolvedAidInit);
    if (hasRestoredSnap && restoredSnap !== null) {
      this.reconcileRestoredPipSecondary(hyd.bvid, hyd.cid, cmtOid, sessionSeq, restoredSnap);
    } else {
      this.scheduleSecondaryLoads(hyd.bvid, hyd.cid, cmtOid, cfg, false, sessionSeq);
    }
  }

  private async loadVideoSession(
    bvid: string,
    preferredCid: number,
    preferredAid: number = 0,
    forceStartZero: boolean = false,
    forceAutoPlay: boolean = false,
    overrideResumeMs: number = -1,
    overridePageIndex: number = 0
  ): Promise<void> {
    const prevBvid: string = this.currentBvid;
    const isVideoChanged: boolean = prevBvid !== '' && bvid !== prevBvid;
    const effPreferredCid: number = PlayPreloadCache.resolveKnownCid(bvid, preferredCid);
    const desiredPage: number = overridePageIndex > 1
      ? Math.floor(overridePageIndex)
      : (!isVideoChanged && this.param.pageIndex !== undefined && this.param.pageIndex > 1
        ? Math.floor(this.param.pageIndex)
        : 0);
    const adoptingLive: boolean = this.adoptedFromInAppPip && !isVideoChanged;
    this.adoptedFromInAppPip = false;
    const restoredSnap: PlayerPipSessionSnapshot | null = !isVideoChanged ? this.restoredPipSnapshot : null;
    this.restoredPipSnapshot = null;
    const hasRestoredSnap: boolean = restoredSnap !== null &&
      restoredSnap.bvid === bvid &&
      (effPreferredCid <= 0 || restoredSnap.cid === effPreferredCid);
    if (!adoptingLive) {
      this.ensureLiveAvCtrl();
      this.portraitQualityBeforeFs = 0;
      this.sessionScope.cancelPage('fs.deferredQuality');
      if (!hasRestoredSnap) {
        this.streamBundle = null;
      }
    }
    this.suppressCloudResume = forceStartZero || overrideResumeMs >= 0;
    const sessionSeq: number = this.sessionScope.nextSession();
    this.cancelKeyboardRightHold(true);
    this.videoSessionSeq = sessionSeq;
    this.silentPausedByDoubleTap = false;
    this.clearPendingSecondaryLoads();
    this.currentBvid = bvid;
    const resolvedAidInit: number = preferredAid > 0
      ? Math.floor(preferredAid)
      : (this.detail !== null && this.detail.bvid === bvid && this.detail.aid > 0
        ? this.detail.aid
        : (bvid === this.param.bvid && this.param.aid > 0 ? Math.floor(this.param.aid) : bvToAv(bvid)));
    this.currentAid = resolvedAidInit;
    if (isVideoChanged) {
      this.currentCid = effPreferredCid > 0 ? effPreferredCid : 0;
      this.resetVrForVideoSwitch();
      this.resetCommentStateForSwitch(true);
    } else if (this.comments.length === 0 && !this.commentClosed && (!hasRestoredSnap || this.loadedCommentOid === '')) {
      this.commentsLoading = true;
    }
    if (!adoptingLive) {
      this.isBuffering = true;
      this.firstFrameReady = false;
      this.playStartPending = false;
      this.syncHdrDisplayState(false);
      this.hasPlayerDuration = false;
    }
    this.playError = '';
    if (!hasRestoredSnap) {
      this.danmakus = [];
      this.dmHitBridge.setItems([]);
      this.loadedDmSegments.clear();
      this.loadingDmSegments.clear();
      this.dmSegFailAt.clear();
      this.resetDanmakuLikeCache();
      this.sponsorSegments = [];
      this.activeSponsorSeg = null;
      this.sponsorLoadedKey = '';
      this.sponsorDraftStartSec = -1;
      this.sponsorDraftEndSec = -1;
      this.sponsorSubmitting = false;
      this.sponsorVotingUuid = '';
      this.resetSubtitleAndAiContext();
      this.dismissPickedDanmaku();
      this.fsFloatingPanel = '';
      this.gestureHud.clearSpeedLockState();
      this.resetTransientGestureState();
      this.resetVideoZoom(false);
      if (this.portraitSplitRatio !== 0) {
        this.portraitSplitRatio = 0;
        this.refreshPanelMetrics(false);
      }
      this.viewPoints = [];
      this.hasOfficialViewPoints = false;
      this.chapterRatios = [];
      this.activeChapterIdx = -1;
      this.highEnergy = null;
      this.highEnergyBars = [];
      this.resetPreviewShotState(false);
      this.onlineTotal = '';
      this.videoTags = [];
      this.videoBgmTracks = [];
      this.bgmLoadedCid = 0;
      this.bgmSheetOpen = false;
      this.staffSheetOpen = false;
      this.staffFollowPendingMids.clear();
      this.staffFollowPendingRev += 1;
      this.aiSummaryReqSeq++;
      this.aiSummary = null;
      this.aiLoading = false;
      this.aiLoadingHint = '';
      this.aiError = '';
    } else {
      this.dismissPickedDanmaku();
      this.fsFloatingPanel = '';
      this.gestureHud.clearSpeedLockState();
      this.resetTransientGestureState();
      this.resetVideoZoom(false);
    }
    if (!adoptingLive && PrefsStore.settings().speedResetPerVideo && this.playbackSpeed !== 1.0) {
      this.playbackSpeed = 1.0;
      this.dmHitBridge.setPlaybackSpeed(1.0);
      if (this.avCtrl !== null) {
        this.avCtrl.setSpeed(1.0);
      }
    }

    const offlineCachesNow: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
    const netConnectedNow: boolean = NetUtil.getCompactNetworkStatus().connected;
    const offlineDecision: OfflinePlaybackDecision = resolveOfflinePlaybackCandidate({
      explicitFilePath: this.sessionExplicitLocalPath,
      preferOffline: this.sessionPreferOffline,
      bvid: bvid,
      cid: effPreferredCid > 0 ? effPreferredCid : this.currentCid,
      epId: this.currentEpId,
      caches: offlineCachesNow,
      isFileReady: (fp: string): boolean => VideoGalleryHelper.isLocalVideoReady(fp),
      networkConnected: netConnectedNow,
      onlineFailed: false
    });
    if (offlineDecision.shouldPlayLocal) {
      await this.startLocalOfflineSession(
        offlineDecision,
        offlineCachesNow,
        bvid,
        effPreferredCid,
        resolvedAidInit,
        forceStartZero,
        forceAutoPlay,
        overrideResumeMs,
        adoptingLive,
        hasRestoredSnap,
        restoredSnap,
        sessionSeq,
        netConnectedNow
      );
      return;
    }
    if (offlineDecision.missingExplicitFile) {
      this.activeLocalFilePath = '';
      this.activeOfflineQualityLabel = '';
      if (!netConnectedNow) {
        this.switchingVideoSession = false;
        this.isBuffering = false;
        this.commentsLoading = false;
        this.playError = '本地缓存文件已缺失或损坏，请联网后重新缓存';
        return;
      }
      this.sessionPreferOffline = false;
      this.sessionExplicitLocalPath = '';
      Toast.playerInfo('本地缓存文件已丢失，正在尝试在线播放');
    } else {
      this.activeLocalFilePath = '';
      this.activeOfflineQualityLabel = '';
    }

    // 优先复用小窗还原快照或 aboutToAppear 阶段已发出的预拉取任务，消除 Surface 等待与串行接口瀑布流
    let detail: VideoDetailModel | null = (hasRestoredSnap && restoredSnap !== null) ? restoredSnap.detail : null;
    let detailTaskInFlight: Promise<VideoDetailModel | null> | null = null;
    let streamTask: Promise<PlayStreamBundle | null> | null = null;
    let mp4Task: Promise<string> | null = null;
    let attemptedStreamCid: number = 0;
    const cfgPre: AppSettings = PrefsStore.settings();
    const preferFastDirect: boolean = cfgPre.playerEngine === 'direct_mp4' && !this.audioOnlyMode;
    if (detail !== null) {
      this.prefetchedBvid = '';
      this.prefetchedCid = 0;
      this.prefetchedDetailTask = null;
      this.prefetchedStreamTask = null;
      this.prefetchedMp4Task = null;
    } else if (this.prefetchedBvid === bvid && this.prefetchedDetailTask !== null) {
      const dt: Promise<VideoDetailModel | null> = this.prefetchedDetailTask;
      const prefCidNow: number = this.prefetchedCid;
      const cidMatched: boolean = (prefCidNow > 0 && (effPreferredCid <= 0 || effPreferredCid === prefCidNow)) ||
        (effPreferredCid <= 0 && this.prefetchedStreamTask !== null);
      const st: Promise<PlayStreamBundle | null> | null = cidMatched ? this.prefetchedStreamTask : null;
      const mt: Promise<string> | null = cidMatched ? this.prefetchedMp4Task : null;
      this.prefetchedBvid = '';
      this.prefetchedCid = 0;
      this.prefetchedDetailTask = null;
      this.prefetchedStreamTask = null;
      this.prefetchedMp4Task = null;
      streamTask = st;
      mp4Task = mt;
      const fastCid: number = effPreferredCid > 0 ? effPreferredCid : (prefCidNow > 0 ? prefCidNow : this.currentCid);
      if (streamTask !== null || mp4Task !== null) {
        attemptedStreamCid = prefCidNow > 0 ? prefCidNow : fastCid;
      }
      // 若 cid 已已知且流请求已在飞，或应用内小窗无缝还原时 cid 已知，直接并发应用 detail，严禁串行 await 阻塞次要加载
      if (streamTask !== null || mp4Task !== null || shouldParallelizeAdoptedDetailLoad(adoptingLive, false, fastCid)) {
        detailTaskInFlight = dt;
        if (fastCid > 0) {
          this.currentCid = fastCid;
        }
        this.attachParallelDetailTask(dt, bvid, fastCid, sessionSeq, desiredPage);
      } else {
        detail = await dt;
      }
    } else {
      // 页内切换相关视频 / 分 P / 播放列表时，优先消费手指按下瞬间或后台已预热的全局缓存任务
      const warmHit: WarmVideoEntry | null = PlayPreloadCache.take(bvid, effPreferredCid);
      if (warmHit !== null) {
        streamTask = warmHit.streamTask;
        mp4Task = warmHit.mp4Task;
        const fastCid: number = effPreferredCid > 0 ? effPreferredCid : (warmHit.cid > 0 ? warmHit.cid : this.currentCid);
        attemptedStreamCid = warmHit.cid > 0 ? warmHit.cid : fastCid;
        if (fastCid > 0) {
          this.currentCid = fastCid;
        }
        const dtWarm: Promise<VideoDetailModel | null> = warmHit.detailTask !== null
          ? warmHit.detailTask
          : BiliVideoApi.fetchDetail(bvid);
        detailTaskInFlight = dtWarm;
        this.attachParallelDetailTask(dtWarm, bvid, fastCid, sessionSeq, desiredPage);
      } else if (effPreferredCid > 0) {
        // cid 已知时，详情与播放流完全并行拉取，拿到流瞬间立即预热首段字节
        const reqQn: number = this.currentQuality;
        attemptedStreamCid = effPreferredCid;
        streamTask = BiliVideoApi.fetchPlayUrl(bvid, effPreferredCid, reqQn).then((b: PlayStreamBundle | null) => {
          if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid) {
            PlayPreloadCache.prewarmBundle(b, reqQn, true);
          }
          return b;
        });
        if (preferFastDirect) {
          mp4Task = BiliVideoApi.fetchDirectMp4Url(bvid, effPreferredCid, Math.min(this.currentQuality, 64));
        }
        const dt: Promise<VideoDetailModel | null> = BiliVideoApi.fetchDetail(bvid);
        detailTaskInFlight = dt;
        this.currentCid = effPreferredCid;
        this.attachParallelDetailTask(dt, bvid, effPreferredCid, sessionSeq, desiredPage);
      } else {
        detail = await BiliVideoApi.fetchDetail(bvid);
      }
    }

    if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
      return;
    }

    if (detail !== null && !(hasRestoredSnap && restoredSnap !== null && restoredSnap.detail === detail)) {
      const syncCidRes: VideoCidResolution = resolveAuthoritativeVideoCid(detail, effPreferredCid, desiredPage);
      if (syncCidRes.replacedStaleCid && effPreferredCid > 0) {
        PlayPreloadCache.recordStaleCidRedirect(bvid, effPreferredCid, syncCidRes.cid);
      }
      this.applyLoadedDetail(detail, syncCidRes.cid);
    } else if (effPreferredCid <= 0 && this.currentCid <= 0 && streamTask === null) {
      if (await this.tryStartOfflineFallback(
        bvid, 0, this.currentEpId, resolvedAidInit, forceStartZero, forceAutoPlay,
        overrideResumeMs, adoptingLive, hasRestoredSnap, restoredSnap, sessionSeq, true
      )) {
        return;
      }
      this.switchingVideoSession = false;
      this.isBuffering = false;
      this.commentsLoading = false;
      this.playError = '获取视频详情失败，请检查网络连接';
      return;
    }

    const activeCid: number = this.currentCid;
    const matchesInitialParam: boolean = !isVideoChanged && (this.param.bvid === '' || this.param.bvid === bvid);
    const paramStart: number = matchesInitialParam && this.param.startMs !== undefined && this.param.startMs > 0
      ? this.param.startMs
      : 0;
    let initDurMsEst: number = this.durationMs > 0 ? this.durationMs : (matchesInitialParam && this.param.duration > 0 ? this.param.duration * 1000 : 0);
    if (this.detail !== null && this.detail.bvid === bvid && this.detail.pages.length > 1 && activeCid > 0) {
      for (let pi = 0; pi < this.detail.pages.length; pi++) {
        if (this.detail.pages[pi].cid === activeCid && this.detail.pages[pi].duration > 0) {
          initDurMsEst = this.detail.pages[pi].duration * 1000;
          break;
        }
      }
    }
    const resumeDecision: ResumeStartDecision = resolveInitialResumeDecision({
      explicitStartMs: paramStart > 0 ? paramStart : undefined,
      explicitIsAutoResume: matchesInitialParam && this.param.startMsIsAutoResume === true,
      local: PrefsStore.loadProgressRecord(bvid, activeCid),
      cloud: BiliHttp.hasLoginCookie()
        ? sharedWatchProgressIndex.lookupCloud(BiliHttp.authIdentityTag(), bvid, activeCid, this.currentEpId, false)
        : null,
      durationMs: initDurMsEst,
      forceStartZero: forceStartZero,
      overrideResumeMs: overrideResumeMs
    });
    let resumeMs: number = resumeDecision.resumeMs;
    let resumeIsAuto: boolean = resumeDecision.isAutoResume;
    const shouldToastParamResume: boolean = paramStart > 0 && matchesInitialParam && !forceStartZero && overrideResumeMs < 0;
    if (resumeDecision.suppressCloudResume) {
      this.suppressCloudResume = true;
    }
    this.sessionAppliedResumeMs = resumeMs > 0 ? resumeMs : (this.suppressCloudResume ? -1 : 0);
    if (!adoptingLive) {
      this.applySessionPos(resumeMs, forceStartZero || overrideResumeMs >= 0, sessionSeq);
    }

    const cfg: AppSettings = PrefsStore.settings();
    if (adoptingLive) {
      this.switchingVideoSession = false;
      // 由应用内小窗无缝接管：仅补齐简介/评论/弹幕与清晰度元数据，严禁重起播打断正在连续播放的视频
      const resolvedCidAdopt: number = this.currentCid > 0 ? this.currentCid : activeCid;
      if (this.avCtrl !== null) {
        const detailMatchesA: boolean = this.detail !== null && this.detail.bvid === bvid;
        const tTitleA: string = this.resolveAvSessionTitle();
        const tAuthorA: string = detailMatchesA && this.detail !== null ? this.detail.ownerName : this.param.ownerName;
        const tCoverA: string = detailMatchesA && this.detail !== null ? this.detail.cover : this.param.cover;
        this.avCtrl.setMetadata(tTitleA, tAuthorA, tCoverA, this.durationMs);
      }
      if (this.streamBundle === null && resolvedCidAdopt > 0) {
        void BiliVideoApi.fetchPlayUrl(bvid, resolvedCidAdopt, this.currentQuality).then((s: PlayStreamBundle | null) => {
          if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid && s !== null) {
            this.streamBundle = s;
          }
        });
      }
      const cmtOidAdopt: string = this.resolveCommentOid(bvid, detail !== null ? detail.aid : resolvedAidInit);
      if (hasRestoredSnap && restoredSnap !== null) {
        this.reconcileRestoredPipSecondary(bvid, resolvedCidAdopt, cmtOidAdopt, sessionSeq, restoredSnap);
      } else {
        this.scheduleSecondaryLoads(bvid, resolvedCidAdopt, cmtOidAdopt, cfg, true, sessionSeq);
      }
      return;
    }
    const isCell: boolean = NetUtil.isCellular();
    this.dataSaverHold = false;
    this.cellularConfirmHold = false;

    // 省流量阅读模式 / 移动数据播放提醒拦截（评论、字幕与 AI 总结依然正常加载）
    if (isCell && !this.bypassNetworkHold) {
      const holdOid: string = this.resolveCommentOid(bvid, detail !== null ? detail.aid : resolvedAidInit);
      this.triggerSecondaryLoads(bvid, activeCid, holdOid, cfg, sessionSeq);
      if (cfg.dataSaverReadMode) {
        this.switchingVideoSession = false;
        this.isBuffering = false;
        this.dataSaverHold = true;
        return;
      }
      if (cfg.cellularWarn) {
        this.switchingVideoSession = false;
        this.isBuffering = false;
        this.cellularConfirmHold = true;
        return;
      }
    }

    // 最高优先级起播策略：
    // - 游客态或 <= 720P 场景：直走 C++ 原生同源 MP4 直链（零本机回环代理开销、零丢包、首帧秒开），同时后台保留 DASH 轨道用于清晰度切换；
    // - 登录 1080P/4K 场景：直走零缓冲 Keep-Alive 本机反代 DASH 流，绝不阻塞等待兜底 MP4。
    if (streamTask === null) {
      const reqQn2: number = this.currentQuality;
      attemptedStreamCid = activeCid;
      streamTask = BiliVideoApi.fetchPlayUrl(bvid, activeCid, reqQn2).then((b: PlayStreamBundle | null) => {
        if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid) {
          PlayPreloadCache.prewarmBundle(b, reqQn2, true);
        }
        return b;
      });
    }
    if (preferFastDirect && mp4Task === null) {
      if (attemptedStreamCid <= 0) {
        attemptedStreamCid = activeCid;
      }
      mp4Task = BiliVideoApi.fetchDirectMp4Url(bvid, activeCid, Math.min(this.currentQuality, 64));
    }

    let stream: PlayStreamBundle | null = null;
    let directMp4: string = '';
    if (preferFastDirect && mp4Task !== null) {
      // 极速路径：拿到 MP4 直链立即原生硬解起播，不等待 DASH 元数据返回；DASH 元数据随后静默补齐清晰度选项
      directMp4 = await mp4Task;
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
        return;
      }
      if (directMp4 !== '') {
        const bgStreamTask: Promise<PlayStreamBundle | null> = streamTask;
        void bgStreamTask.then((s: PlayStreamBundle | null) => {
          if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid && s !== null) {
            this.streamBundle = s;
            if (s.durationMs > 0 && !this.hasPlayerDuration) {
              this.durationMs = s.durationMs;
              this.onDurationUpdated();
            }
          }
        });
      } else {
        stream = await streamTask;
        if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
          return;
        }
        this.streamBundle = stream;
      }
    } else {
      stream = await streamTask;
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
        return;
      }
      if (stream !== null && stream.durationMs > 0 && !this.hasPlayerDuration) {
        this.durationMs = stream.durationMs;
        this.onDurationUpdated();
      }
      this.streamBundle = stream;
      directMp4 = stream !== null ? stream.durlFallbackUrl : '';
    }

    // 推荐流 / 历史 / 收藏等快照卡片携带的 cid 可能因 UP 主换源（常见于合集修订）失效返回 -404：
    // 在发兜底单流 MP4 或报「未能解析到可播放地址」前，先以权威 /x/web-interface/view 详情核验并自愈 cid。
    if (stream === null && directMp4 === '') {
      let authDetail: VideoDetailModel | null = resolveStoryHandoffDetail(
        this.detail,
        this.pendingDetailAfterHero,
        this.pendingDetailSeqAfterHero,
        bvid,
        sessionSeq,
        detail
      );
      if (authDetail === null && detailTaskInFlight !== null) {
        authDetail = await detailTaskInFlight.catch(() => null);
        if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
          return;
        }
      }
      if (authDetail === null) {
        authDetail = await BiliVideoApi.fetchDetail(bvid).catch(() => null);
        if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
          return;
        }
      }
      if (authDetail !== null) {
        detail = authDetail;
        const staleAttemptCid: number = attemptedStreamCid > 0 ? attemptedStreamCid : activeCid;
        const authCidRes: VideoCidResolution = resolveAuthoritativeVideoCid(authDetail, staleAttemptCid, desiredPage);
        if (this.detail === null || this.detail.bvid !== authDetail.bvid || authCidRes.replacedStaleCid) {
          this.applyLoadedDetail(authDetail, authCidRes.cid);
        }
        if (authDetail.isBangumi === true &&
          ((authDetail.seasonId ?? 0) > 0 || (authDetail.epId ?? 0) > 0 || this.currentEpId > 0)) {
          const bgmSid: number = authDetail.seasonId ?? 0;
          const bgmEp: number = this.currentEpId > 0 ? this.currentEpId : (authDetail.epId ?? 0);
          void this.loadBangumiSession(bgmSid, bgmEp, authDetail.aid, forceAutoPlay);
          return;
        }
        if (shouldRetryStreamWithAuthoritativeCid(staleAttemptCid, authCidRes)) {
          const freshCid: number = authCidRes.cid;
          if (staleAttemptCid > 0) {
            PlayPreloadCache.recordStaleCidRedirect(bvid, staleAttemptCid, freshCid);
          }
          DiagLog.record('PLAYER', 'stale_cid_recover bv=' + bvid + ' old=' + String(staleAttemptCid) + ' fresh=' + String(freshCid));
          if (shouldResetDanmakuOnCidChange(this.currentCid, freshCid)) {
            this.resetDanmakuForCidChange();
          }
          this.currentCid = freshCid;
          attemptedStreamCid = freshCid;
          let freshDurMsEst: number = authDetail.duration > 0 ? authDetail.duration * 1000 : initDurMsEst;
          for (let pi = 0; pi < authDetail.pages.length; pi++) {
            if (authDetail.pages[pi].cid === freshCid && authDetail.pages[pi].duration > 0) {
              freshDurMsEst = authDetail.pages[pi].duration * 1000;
              break;
            }
          }
          const freshResumeDecision: ResumeStartDecision = resolveInitialResumeDecision({
            explicitStartMs: paramStart > 0 ? paramStart : undefined,
            explicitIsAutoResume: matchesInitialParam && this.param.startMsIsAutoResume === true,
            local: PrefsStore.loadProgressRecord(bvid, freshCid),
            cloud: BiliHttp.hasLoginCookie()
              ? sharedWatchProgressIndex.lookupCloud(BiliHttp.authIdentityTag(), bvid, freshCid, this.currentEpId, false)
              : null,
            durationMs: freshDurMsEst,
            forceStartZero: forceStartZero,
            overrideResumeMs: overrideResumeMs
          });
          resumeMs = freshResumeDecision.resumeMs;
          resumeIsAuto = freshResumeDecision.isAutoResume;
          if (freshResumeDecision.suppressCloudResume) {
            this.suppressCloudResume = true;
          }
          this.sessionAppliedResumeMs = resumeMs > 0 ? resumeMs : (this.suppressCloudResume ? -1 : 0);
          this.applySessionPos(resumeMs, forceStartZero || overrideResumeMs >= 0, sessionSeq);

          const retryQn: number = this.currentQuality;
          if (preferFastDirect) {
            directMp4 = await BiliVideoApi.fetchDirectMp4Url(bvid, freshCid, Math.min(retryQn, 64));
            if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
              return;
            }
            const bgRetryStream: Promise<PlayStreamBundle | null> = BiliVideoApi.fetchPlayUrl(bvid, freshCid, retryQn);
            if (directMp4 !== '') {
              void bgRetryStream.then((s: PlayStreamBundle | null) => {
                if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid && s !== null) {
                  this.streamBundle = s;
                  if (s.durationMs > 0 && !this.hasPlayerDuration) {
                    this.durationMs = s.durationMs;
                    this.onDurationUpdated();
                  }
                }
              });
            } else {
              stream = await bgRetryStream;
              if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
                return;
              }
              this.streamBundle = stream;
              directMp4 = stream !== null ? stream.durlFallbackUrl : '';
            }
          } else {
            stream = await BiliVideoApi.fetchPlayUrl(bvid, freshCid, retryQn);
            if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
              return;
            }
            if (stream !== null) {
              PlayPreloadCache.prewarmBundle(stream, retryQn, true);
              if (stream.durationMs > 0 && !this.hasPlayerDuration) {
                this.durationMs = stream.durationMs;
                this.onDurationUpdated();
              }
            }
            this.streamBundle = stream;
            directMp4 = stream !== null ? stream.durlFallbackUrl : '';
          }
        }
      }
      const fallbackCid: number = this.currentCid > 0 ? this.currentCid : activeCid;
      if (stream === null && directMp4 === '' && fallbackCid > 0) {
        directMp4 = await BiliVideoApi.fetchDirectMp4Url(bvid, fallbackCid, 64);
        if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
          return;
        }
      }
    }

    const resolvedCidNow: number = this.currentCid > 0 ? this.currentCid : activeCid;
    const streamDurNow: number = (stream !== null && stream.durationMs > 0) ? stream.durationMs : this.durationMs;
    if (resumeMs > 0 && streamDurNow > 0) {
      const reconciledResumeMs: number = reconcileResumeWithActualDuration(resumeMs, streamDurNow, resumeIsAuto);
      if (reconciledResumeMs !== resumeMs) {
        resumeMs = reconciledResumeMs;
        if (resumeMs <= 0) {
          resumeIsAuto = false;
          this.suppressCloudResume = true;
          this.sessionAppliedResumeMs = -1;
        } else {
          this.sessionAppliedResumeMs = resumeMs;
        }
        this.applySessionPos(resumeMs, false, sessionSeq);
      }
    }
    if (resumeMs > 0 && shouldToastParamResume) {
      Toast.playerInfo('已从上次进度 ' + Format.durationMs(resumeMs) + ' 续播');
    }
    let willAutoPlay: boolean = false;
    if (this.avCtrl !== null) {
      const detailMatchesNow: boolean = this.detail !== null && this.detail.bvid === bvid;
      const tTitle: string = this.resolveAvSessionTitle();
      const tAuthor: string = detailMatchesNow && this.detail !== null ? this.detail.ownerName : this.param.ownerName;
      const tCover: string = detailMatchesNow && this.detail !== null ? this.detail.cover : this.param.cover;
      const allowAutoPlay: boolean = (forceAutoPlay || (cfg.autoPlayOnEnter && (!cfg.autoPlayWifiOnly || !NetUtil.isCellular()))) && this.isPlaybackPermitted();
      willAutoPlay = allowAutoPlay;
      if (detailMatchesNow || !this.switchedInPlace) {
        this.avCtrl.setMetadata(tTitle, tAuthor, tCover, this.durationMs);
      }

      // 若开启「Story 视频自动竖屏连刷」且流元数据本身即原生竖屏，在启动 AVPlayer 前直接移交已拉取的流并切入竖屏页；
      // 折叠屏展开态 / 平板宽窗自动保留在播放页内采用「左竖屏视频 + 右简介评论」分栏排版（顶栏仍保留一键进 Story 沉浸刷入口）；
      // 从相关推荐切入或返回历史视频时保留在播放页内，避免替换路由破坏逐级返回栈。
      if (cfg.storyAutoVertical &&
        playerShouldAllowAutoStoryWithAudioOnly(this.audioOnlyMode) &&
        !this.appBackgrounded &&
        !this.suppressStoryAutoRedirect &&
        this.param.forcePlayerPage !== true &&
        this.videoHistoryStack.length === 0 &&
        !this.isWideSplitViewportForPortrait() &&
        this.param.startMs === undefined &&
        stream !== null &&
        stream.dashVideos.length > 0) {
        const probeTr = stream.dashVideos[0];
        if (probeTr.width > 0 && probeTr.height > probeTr.width * 1.15) {
          let dNow: VideoDetailModel | null = resolveStoryHandoffDetail(
            this.detail,
            this.pendingDetailAfterHero,
            this.pendingDetailSeqAfterHero,
            bvid,
            sessionSeq,
            detail
          );
          if (dNow === null && this.param.ownerFace === '' && detailTaskInFlight !== null) {
            const waited: VideoDetailModel | null = await Promise.race<VideoDetailModel | null>([
              detailTaskInFlight.catch(() => null),
              new Promise<VideoDetailModel | null>((resolve: (v: VideoDetailModel | null) => void) => {
                setTimeout(() => resolve(null), 220);
              })
            ]);
            if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
              return;
            }
            if (waited !== null) {
              dNow = waited;
              this.detail = waited;
            } else {
              dNow = resolveStoryHandoffDetail(
                this.detail,
                this.pendingDetailAfterHero,
                this.pendingDetailSeqAfterHero,
                bvid,
                sessionSeq,
                detail
              );
            }
          }
          const singleCard: VideoCardItem = {
            id: 'story_' + bvid, bvid: bvid, aid: dNow !== null ? dNow.aid : this.param.aid, cid: resolvedCidNow,
            title: tTitle, cover: tCover,
            ownerName: (dNow !== null && dNow.ownerName !== '') ? dNow.ownerName : tAuthor,
            ownerMid: (dNow !== null && dNow.ownerMid > 0) ? dNow.ownerMid : this.param.ownerMid,
            ownerFace: (dNow !== null && dNow.ownerFace !== '') ? dNow.ownerFace : this.param.ownerFace,
            viewCount: (dNow !== null && dNow.viewCount > 0) ? dNow.viewCount : (this.param.viewCount ?? 0),
            danmakuCount: dNow !== null ? dNow.danmakuCount : 0,
            likeCount: dNow !== null ? dNow.likeCount : 0,
            replyCount: dNow !== null ? dNow.replyCount : undefined,
            favoriteCount: dNow !== null ? dNow.favoriteCount : undefined,
            duration: (dNow !== null && dNow.duration > 0) ? dNow.duration : this.param.duration,
            pubdate: dNow !== null ? dNow.pubdate : 0,
            tname: dNow !== null ? dNow.tname : '',
            badgeText: '竖屏', isLive: false, roomId: 0, progressSec: 0,
            width: probeTr.width, height: probeTr.height,
            argueMsg: dNow !== null ? dNow.argueMsg : this.param.argueMsg,
            argueLink: dNow !== null ? dNow.argueLink : this.param.argueLink,
            isAigc: dNow !== null ? dNow.isAigc : undefined
          };
          PlayPreloadCache.putReady(bvid, resolvedCidNow, this.currentQuality, dNow, stream, dNow === null ? detailTaskInFlight : null);
          if (this.avCtrl !== null) {
            const oldCtrl: AvPlayerController = this.avCtrl;
            this.avCtrl = null;
            oldCtrl.silenceAndPauseNow(true);
            await oldCtrl.release();
          }
          const sp: StoryRouteParam = { initialItems: [singleCard], startIndex: 0 };
          replaceFreshStoryRoute(this.stack, sp);
          return;
        }
      }

      this.switchingVideoSession = false;
      this.isBuffering = true;
      if (preferFastDirect && directMp4 !== '') {
        if (this.currentQuality > 64) {
          this.currentQuality = 64;
        }
        this.avCtrl.setNextStartAutoResume(resumeIsAuto);
        await this.avCtrl.loadDirectUrl(directMp4, resumeMs, allowAutoPlay, false, this.audioOnlyMode);
      } else if (stream !== null) {
        const reqQn: number = this.reconcileInitialFullscreenQuality(stream, this.currentQuality);
        const fallbackQn: number = Math.min(reqQn, 64);
        const mp4Resolver = (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(bvid, resolvedCidNow, fallbackQn);
        this.avCtrl.setNextStartAutoResume(resumeIsAuto);
        const picked = await this.avCtrl.playBundle(
          stream,
          reqQn,
          directMp4,
          resumeMs,
          allowAutoPlay,
          this.audioOnlyMode,
          false,
          true,
          mp4Resolver
        );
        if (picked !== null && sessionSeq === this.videoSessionSeq && !this.audioOnlyMode && picked.id > 0 && picked.id < 30000) {
          this.currentQuality = picked.id;
          if (isDolbyVisionQuality(reqQn) && !isDolbyVisionQuality(picked.id) &&
            !SafeArea.isDisplayDolbyVisionSupported() && this.hasTrackForQuality(126)) {
            const no125: boolean = picked.id !== 125 && PrefsStore.settings().hdrPlayEnabled &&
              SafeArea.isDisplayHdrSupported() && !this.hasTrackForQuality(125);
            Toast.playerInfo(no125
              ? ('当前设备暂不支持杜比视界且该片源无 HDR 真彩轨，已自动降级至 ' + qualityLabelOf(picked.id))
              : ('当前设备暂不支持杜比视界色彩映射，已自动降级至 ' + qualityLabelOf(picked.id)));
          }
        }
      } else if (directMp4 !== '') {
        this.avCtrl.setNextStartAutoResume(resumeIsAuto);
        await this.avCtrl.loadDirectUrl(directMp4, resumeMs, allowAutoPlay, false, this.audioOnlyMode);
      } else {
        if (await this.tryStartOfflineFallback(
          bvid, resolvedCidNow, this.currentEpId, resolvedAidInit, forceStartZero, forceAutoPlay,
          overrideResumeMs, false, hasRestoredSnap, restoredSnap, sessionSeq, true
        )) {
          return;
        }
        this.isBuffering = false;
        this.playError = '未能解析到可播放地址';
      }
    }

    if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
      return;
    }

    // 延后至首帧渲染完成后再释放推荐/评论/弹幕/标签/空降助手等 8+ 路并发请求，确保 100% 带宽与主线程留给视频首帧
    const cmtOid: string = this.resolveCommentOid(bvid, detail !== null ? detail.aid : resolvedAidInit);
    this.scheduleSecondaryLoads(
      bvid,
      resolvedCidNow,
      cmtOid,
      cfg,
      !willAutoPlay || this.playError !== '' || this.activeTab === 'comments' || this.isBottomDualColumnPanel(),
      sessionSeq
    );
  }

  private attachParallelDetailTask(
    dt: Promise<VideoDetailModel | null>,
    bvid: string,
    fallbackCid: number,
    sessionSeq: number,
    desiredPage: number = 0
  ): void {
    void dt.then((d: VideoDetailModel | null) => {
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
        return;
      }
      if (d !== null) {
        const cidRes: VideoCidResolution = resolveAuthoritativeVideoCid(d, fallbackCid, desiredPage);
        if (cidRes.replacedStaleCid && fallbackCid > 0) {
          PlayPreloadCache.recordStaleCidRedirect(bvid, fallbackCid, cidRes.cid);
        }
        this.applyLoadedDetail(d, cidRes.cid);
        return;
      }
      // 并发预取 detail 偶发失败时静默补拉一次，避免简介页信息与合集组件永久空白
      if (this.detail === null && this.pendingDetailAfterHero === null) {
        void BiliVideoApi.fetchDetail(bvid).then((retryDetail: VideoDetailModel | null) => {
          if (retryDetail !== null && !this.pageDisposed &&
            sessionSeq === this.videoSessionSeq && this.currentBvid === bvid) {
            const cidRes: VideoCidResolution = resolveAuthoritativeVideoCid(retryDetail, fallbackCid, desiredPage);
            if (cidRes.replacedStaleCid && fallbackCid > 0) {
              PlayPreloadCache.recordStaleCidRedirect(bvid, fallbackCid, cidRes.cid);
            }
            this.applyLoadedDetail(retryDetail, cidRes.cid);
          }
        }).catch(() => {});
      }
    }).catch(() => {
      if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid &&
        this.detail === null && this.pendingDetailAfterHero === null) {
        void BiliVideoApi.fetchDetail(bvid).then((retryDetail: VideoDetailModel | null) => {
          if (retryDetail !== null && !this.pageDisposed &&
            sessionSeq === this.videoSessionSeq && this.currentBvid === bvid) {
            const cidRes: VideoCidResolution = resolveAuthoritativeVideoCid(retryDetail, fallbackCid, desiredPage);
            if (cidRes.replacedStaleCid && fallbackCid > 0) {
              PlayPreloadCache.recordStaleCidRedirect(bvid, fallbackCid, cidRes.cid);
            }
            this.applyLoadedDetail(retryDetail, cidRes.cid);
          }
        }).catch(() => {});
      }
    });
  }

  private applyLoadedDetail(detail: VideoDetailModel, resolvedCid: number): void {
    const prevCid: number = this.currentCid;
    const authCidRes: VideoCidResolution = resolveAuthoritativeVideoCid(detail, resolvedCid);
    const nextCid: number = authCidRes.cid > 0 ? authCidRes.cid : prevCid;
    const replacedPrevStaleCid: boolean = prevCid > 0 && prevCid !== nextCid &&
      resolveAuthoritativeVideoCid(detail, prevCid).replacedStaleCid;
    const replacedAnyStaleCid: boolean = authCidRes.replacedStaleCid || replacedPrevStaleCid;
    if (authCidRes.replacedStaleCid && detail.bvid !== '' && resolvedCid > 0) {
      PlayPreloadCache.recordStaleCidRedirect(detail.bvid, resolvedCid, nextCid);
    } else if (replacedPrevStaleCid && detail.bvid !== '' && prevCid > 0) {
      PlayPreloadCache.recordStaleCidRedirect(detail.bvid, prevCid, nextCid);
    }
    if (detail.aid > 0 && detail.aid !== this.currentAid) {
      this.currentAid = detail.aid;
    }
    if (nextCid > 0 && nextCid !== this.currentCid) {
      if (shouldResetDanmakuOnCidChange(prevCid, nextCid)) {
        this.resetDanmakuForCidChange();
      }
      this.currentCid = nextCid;
    }
    if (this.playError !== '' && detail.isBangumi !== true && detail.bvid === this.currentBvid &&
      nextCid > 0 && nextCid !== prevCid && replacedAnyStaleCid) {
      void this.loadVideoSession(this.currentBvid, nextCid, this.currentAid);
    }
    if (this.avCtrl !== null && this.param.isLive !== true) {
      this.avCtrl.setMetadata(detail.title !== '' ? detail.title : this.resolveAvSessionTitle(), detail.ownerName, detail.cover, this.durationMs);
    }
    // 进场一镜到底、页内推荐切换或全屏旋转在途时延后提交重型简介/合集/分P 节点与本地历史落盘，避免动画中段突发大规模重建掉帧；
    // 非全屏系统悬浮小窗最大化等普通窗口尺寸变更不阻断首屏详情提交
    const deferDetailForAnim: boolean = (this.heroActive && !this.popCommitted) ||
      this.heroPushRunning ||
      this.inPlaceSwitchRunning ||
      this.windowRotating ||
      this.pendingEnterFsToLandscape ||
      this.pendingExitFsToPortrait;
    if (deferDetailForAnim && !this.pageDisposed) {
      this.pendingDetailAfterHero = detail;
      this.pendingDetailCidAfterHero = nextCid;
      this.pendingDetailSeqAfterHero = this.videoSessionSeq;
      return;
    }
    this.detail = detail;
    if (detail.isBangumi === true) {
      let resolvedEp: number = detail.epId !== undefined && detail.epId > 0 ? detail.epId : 0;
      if (resolvedEp <= 0 && detail.seasonEpisodes !== undefined) {
        for (let i = 0; i < detail.seasonEpisodes.length; i++) {
          const se: VideoSeasonEpisode = detail.seasonEpisodes[i];
          if ((se.cid > 0 && se.cid === this.currentCid) || (se.bvid !== '' && se.bvid === this.currentBvid)) {
            resolvedEp = se.epId ?? 0;
            break;
          }
        }
      }
      if (resolvedEp > 0 && resolvedEp !== this.currentEpId) {
        this.currentEpId = resolvedEp;
      }
      this.panelTabs = buildPlayerPanelTabs(PrefsStore.settings(), true);
      const detailSid: number = detail.seasonId ?? 0;
      if (detailSid > 0) {
        if (detailSid !== this.bangumiFollowedSeasonId) {
          this.bangumiFollowed = detail.bangumiFollowed === true;
          this.bangumiFollowedSeasonId = detailSid;
          this.bangumiFollowTouched = false;
          this.bangumiFollowServerSyncedSid = 0;
        } else if (!this.bangumiFollowTouched && this.bangumiFollowServerSyncedSid !== detailSid && detail.bangumiFollowed !== undefined) {
          this.bangumiFollowed = detail.bangumiFollowed;
        }
        this.syncBangumiFollowStatus(detailSid, this.videoSessionSeq);
      }
      if (this.playError !== '' && ((detail.seasonId ?? 0) > 0 || this.currentEpId > 0)) {
        void this.loadBangumiSession(detail.seasonId ?? 0, this.currentEpId, detail.aid, true);
        return;
      }
    }
    if (detail.isBangumi === true || detail.ownerMid <= 0) {
      this.clearOwnerCardStats();
    } else {
      this.requestOwnerCardStats(detail.ownerMid);
      this.syncStaffFollowStates(resolveEffectiveStaffList(detail, this.currentAid, this.currentBvid));
      this.requestOwnerCollections(
        detail.ownerMid,
        detail.bvid,
        detail.title,
        detail.seasonEpisodes !== undefined && detail.seasonEpisodes.length > 1
      );
    }
    this.reconcileSeasonSubscribeForDetail(detail);
    this.reconcileCommentsUpOwner();
    this.likeCount = detail.likeCount;
    this.shareCount = detail.shareCount;
    let partDurSec: number = 0;
    for (let i = 0; i < detail.pages.length; i++) {
      if (detail.pages[i].cid === this.currentCid && detail.pages[i].duration > 0) {
        partDurSec = detail.pages[i].duration;
        break;
      }
    }
    const effectiveDurSec: number = partDurSec > 0 ? partDurSec : detail.duration;
    if (effectiveDurSec > 0 && (!this.hasPlayerDuration || this.durationMs <= 0)) {
      this.durationMs = effectiveDurSec * 1000;
      this.onDurationUpdated();
    }
    if (detail.width !== undefined && detail.width > 0 && detail.height !== undefined && detail.height > 0) {
      this.updateVideoDimensions(detail.width, detail.height);
    }
    this.tryApplyDescChaptersFallback();
    if (detail.is360 === true) {
      this.notifyDetectedVrVideo(detail.bvid);
    }
    if (this.avCtrl !== null && this.param.isLive !== true) {
      this.avCtrl.setMetadata(this.resolveAvSessionTitle(), detail.ownerName, detail.cover, this.durationMs);
    }
    if (!PrefsStore.settings().incognitoMode) {
      PrefsStore.pushLocalHistory({
        id: 'lh_' + detail.bvid,
        bvid: detail.bvid,
        aid: detail.aid,
        cid: this.currentCid,
        title: detail.title,
        cover: detail.cover,
        ownerName: detail.ownerName,
        ownerMid: detail.ownerMid,
        ownerFace: detail.ownerFace,
        viewCount: detail.viewCount,
        danmakuCount: detail.danmakuCount,
        likeCount: detail.likeCount,
        duration: detail.duration,
        pubdate: detail.pubdate,
        tname: detail.tname,
        badgeText: detail.isBangumi === true ? (detail.tname !== '' ? detail.tname : '番剧') : '',
        isLive: false,
        roomId: 0,
        progressSec: PrefsStore.loadProgressSec(detail.bvid, this.currentCid),
        historyBusiness: detail.isBangumi === true ? 'pgc' : 'archive',
        isBangumi: detail.isBangumi === true ? true : undefined,
        seasonId: detail.isBangumi === true && (detail.seasonId ?? 0) > 0 ? detail.seasonId : undefined,
        epId: detail.isBangumi === true && this.currentEpId > 0 ? this.currentEpId : undefined,
        argueMsg: detail.argueMsg,
        argueLink: detail.argueLink,
        isAigc: detail.isAigc
      });
      AppStorage.setOrCreate('mineAssetsTick', Date.now());
      AppStorage.setOrCreate('mineHistoryTick', Date.now());
    }
    const watchKey: string = detail.bvid !== '' ? detail.bvid : (detail.aid > 0 ? 'av' + String(detail.aid) : '');
    if (watchKey !== '') {
      PrefsStore.markVideoWatched(BiliHttp.authIdentityTag(), watchKey, !PrefsStore.settings().incognitoMode);
    }
    if (detail.seasonEpisodes !== undefined && detail.seasonEpisodes.length > 0) {
      void WatchProgressSync.ensureCloudSyncedForEpisodes(detail.seasonEpisodes, detail.isBangumi === true);
    }
    // 兜底：若次要加载已派发但当时缺少有效 aid/cid 或刚从失效 cid 纠偏至权威 cid，自动补刷评论区、字幕/元数据与预览快照
    if (detail.bvid === this.currentBvid &&
      this.secondaryDispatchedSessionSeq === this.videoSessionSeq) {
      if (detail.aid > 0) {
        const detailOid: string = String(detail.aid);
        if (this.loadedCommentOid !== detailOid && this.loadingCommentOid !== detailOid) {
          void this.loadVideoComments(detailOid, this.commentSortMode, this.videoSessionSeq);
        }
      }
      if (replacedAnyStaleCid && nextCid > 0 && nextCid !== prevCid) {
        this.videoShot = null;
        this.onlineTotal = '';
        void this.loadAuxiliaryMeta(detail.bvid, this.currentCid, detail.aid, this.videoSessionSeq);
        this.loadSponsorSegments(detail.bvid, this.currentCid, this.videoSessionSeq, true);
      }
      if (this.currentCid > 0 && this.videoShot === null) {
        this.requestVideoShotMeta(detail.bvid, this.currentCid, this.videoSessionSeq);
      }
      if (this.currentCid > 0 && this.onlineTotal === '' && PrefsStore.settings().showOnlineWatching) {
        const fbCid: number = this.currentCid;
        const fbBv: string = detail.bvid;
        const fbSeq: number = this.videoSessionSeq;
        void BiliVideoApi.fetchOnlineTotal(fbBv, fbCid).then((cnt: string) => {
          if (!this.pageDisposed && fbSeq === this.videoSessionSeq && fbBv === this.currentBvid && fbCid === this.currentCid) {
            this.onlineTotal = normalizeOnlineWatchingText(cnt);
          }
        });
      }
      if (this.danmakuOn && this.currentCid > 0) {
        this.ensureDanmakuForMs(Math.max(0, this.currentMs), true);
      }
    }
  }

  private buildCurrentFeedbackCard(): VideoCardItem | null {
    return buildPlayerFeedbackCard({
      currentBvid: this.currentBvid, currentAid: this.currentAid, currentCid: this.currentCid,
      detail: this.detail, param: this.param, videoW: this.videoW, videoH: this.videoH,
      durationMs: this.durationMs, currentMs: this.currentMs, likeCount: this.likeCount,
      currentTrackId: this.currentTrackId
    });
  }

  private isCurrentVideoDisliked(): boolean {
    if (this.dislikedVideosTick < 0) { return false; }
    const card: VideoCardItem | null = this.buildCurrentFeedbackCard();
    return card !== null && PrefsStore.isDislikedVideo(card);
  }

  private handleCurrentVideoNotInterested(reason: VideoNotInterestedReason): void {
    this.moreSheetOpen = false;
    this.sleepCustomEditorOpen = false;
    this.dafeiyuToolboxToggleTick = 0;
    const card: VideoCardItem | null = this.buildCurrentFeedbackCard();
    if (card === null) {
      Toast.info('当前视频信息未就绪，请稍后再试');
      return;
    }
    const msg: string = applyVideoNotInterested(card, reason);
    const plan: PlayerNotInterestedNextPlan = pickNextPlayerVideoAfterNotInterested(
      card, reason, this.playlistItems, this.playlistIdx, this.related
    );
    this.related = plan.filteredRelated;
    Haptics.soft();
    if (PrefsStore.settings().notInterestedAutoNext) {
      if (plan.source === 'playlist' && plan.item !== null) {
        this.playlistIdx = plan.nextPlaylistIdx;
        Toast.ok(msg + '，已切换下一个视频');
        this.switchToVideo(plan.item, true, false, true);
        return;
      }
      if (plan.source === 'related' && plan.item !== null) {
        Toast.ok(msg + '，已切换下一个视频');
        this.switchToVideo(plan.item, true, false, true);
        return;
      }
      if (this.avCtrl !== null) { this.avCtrl.pause(); }
      if (!this.isFullscreen) {
        Toast.ok(msg);
        this.sessionScope.schedulePage('not_interested_exit', 220, () => {
          if (!this.pageDisposed && !this.popCommitted && !this.isFullscreen) {
            this.handleBackAction();
          }
        });
      } else {
        Toast.ok(msg + '，当前暂无下一个推荐');
      }
      return;
    }
    Toast.ok(msg);
  }

  private handleRelatedNotInterested(item: VideoCardItem, reason: VideoNotInterestedReason): void {
    const msg: string = applyVideoNotInterested(item, reason);
    this.related = filterListAfterNotInterested(this.related, item, reason);
    Haptics.soft();
    Toast.ok(msg);
  }

  private handleRelatedBlockUp(item: VideoCardItem): void {
    if (item.ownerMid <= 0) {
      return;
    }
    BlockUserCoordinator.requestBlockUser({
      mid: item.ownerMid,
      uname: item.ownerName,
      reSrc: 14,
      onLocalApplied: () => {
        HomeRcmdCache.removeByOwnerMid(item.ownerMid);
        this.related = this.related.filter((v: VideoCardItem) => v.ownerMid !== item.ownerMid);
      }
    });
  }

  private triggerSecondaryLoads(
    bvid: string,
    activeCid: number,
    cmtOid: string,
    cfg: AppSettings,
    sessionSeq: number
  ): void {
    if (this.pageDisposed || sessionSeq !== this.videoSessionSeq) {
      return;
    }
    this.secondaryDispatchedSessionSeq = sessionSeq;
    if (shouldSkipRelatedFetchOnSecondaryLoad(
      bvid,
      sessionSeq,
      this.restoredRelatedBvid,
      this.related.length,
      this.pendingRelatedAfterTransition,
      this.pendingRelatedBvidAfterTransition,
      this.pendingRelatedSeqAfterTransition
    )) {
      this.restoredRelatedBvid = '';
    } else {
      this.restoredRelatedBvid = '';
      void BiliVideoApi.fetchRelated(bvid).then((list: VideoCardItem[]) => {
        if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid) {
          if (this.isTransitionAnimationBusy()) {
            this.pendingRelatedAfterTransition = list;
            this.pendingRelatedBvidAfterTransition = bvid;
            this.pendingRelatedSeqAfterTransition = sessionSeq;
            this.pendingRelatedSkipEnterAnim = false;
            return;
          }
          this.related = list;
          if (list.length > 0 && !this.isFullscreen) {
            this.triggerRelatedEnterAnim(72);
          }
        }
      });
    }
    const resolvedOid: string = this.resolveCommentOid(bvid, /^\d+$/.test(cmtOid) ? Number(cmtOid) : 0);
    if (resolvedOid === '' || resolvedOid !== this.loadedCommentOid || this.comments.length === 0) {
      if (resolvedOid === '' || resolvedOid !== this.loadingCommentOid) {
        void this.loadVideoComments(resolvedOid, this.commentSortMode, sessionSeq);
      }
    } else {
      this.commentsLoading = false;
    }
    const aidForMeta: number = this.currentAid > 0 && this.currentBvid === bvid
      ? this.currentAid
      : (this.detail !== null && this.detail.bvid === bvid && this.detail.aid > 0
        ? this.detail.aid
        : (bvid === this.param.bvid ? this.param.aid : 0));
    void this.loadAuxiliaryMeta(bvid, activeCid, aidForMeta, sessionSeq);
    const aiActiveNow: boolean = this.isBottomDualColumnPanel()
      ? this.effectiveDualRightTab() === 'ai'
      : this.activeTab === 'ai';
    if (aiActiveNow) {
      this.maybeAutoLoadAiSummary();
    }
    if (this.danmakuOn || cfg.danmakuHighEnergyMode === 'gaussian' ||
      (cfg.danmakuHighEnergyMode === 'auto' && cfg.danmakuGaussianCurve)) {
      const startSeg: number = Math.max(1, Math.floor(Math.max(0, this.currentMs) / 360000) + 1);
      void this.loadDanmakuSegment(activeCid, startSeg);
      if (startSeg > 1 && (cfg.danmakuHighEnergyMode === 'gaussian' ||
        (cfg.danmakuHighEnergyMode === 'auto' && cfg.danmakuGaussianCurve))) {
        void this.loadDanmakuSegment(activeCid, 1);
      }
    }
    this.loadSponsorSegments(bvid, activeCid, sessionSeq, false);
  }

  private buildSponsorConfigSig(cfg: AppSettings): string { return playerBuildSponsorConfigSig(cfg); }

  private loadSponsorSegments(
    bvid: string,
    cid: number,
    sessionSeq: number,
    forceReload: boolean = false,
    skipCache: boolean = false
  ): void {
    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.sponsorBlockOn || bvid === '' || this.param.isLive === true) {
      this.sponsorSegments = [];
      this.activeSponsorSeg = null;
      this.sponsorLoadedKey = '';
      return;
    }
    const key: string = bvid + '|' + cid + '|' + this.buildSponsorConfigSig(cfg);
    if (!forceReload && key === this.sponsorLoadedKey) {
      return;
    }
    this.sponsorLoadedKey = key;
    const reqSeq: number = ++this.sponsorFetchSeq;
    const isMultiPart: boolean = this.detail !== null && this.detail.pages.length > 1 && this.detail.isBangumi !== true;
    void SponsorBlockApi.fetchSegments(bvid, cid, cfg.sponsorActions, cfg.sponsorBlockServer, !isMultiPart, skipCache)
      .then((segs: SponsorSegment[]) => {
        if (!this.pageDisposed &&
          reqSeq === this.sponsorFetchSeq &&
          sessionSeq === this.videoSessionSeq &&
          this.currentBvid === bvid) {
          this.sponsorSegments = segs;
          this.activeSponsorSeg = null;
          if (segs.length > 0 && this.isPlaying && !this.isDraggingSlider) {
            this.checkSponsorAtMs(this.currentMs);
          }
        }
      });
  }

  private openSponsorSubmitSheet(captureEndNow: boolean = false): void {
    if (this.param.isLive === true || this.currentBvid === '') {
      Toast.info('当前内容暂不支持空降片段提交');
      return;
    }
    if (captureEndNow && this.sponsorDraftStartSec >= 0) {
      const nowSec: number = Math.round(Math.max(0, this.currentMs) / 100) / 10;
      this.sponsorDraftEndSec = nowSec;
    }
    Haptics.tap();
    this.sponsorSheetOpen = true;
  }

  private async submitCurrentSponsorDraft(): Promise<void> {
    if (this.sponsorSubmitting || this.currentBvid === '' || this.param.isLive === true) {
      return;
    }
    const bvid: string = this.currentBvid;
    const cid: number = this.currentCid;
    const sessionSeq: number = this.videoSessionSeq;
    const startSec: number = this.sponsorDraftStartSec;
    const endSec: number = this.sponsorDraftEndSec;
    const category: string = this.sponsorDraftCategory;
    const actionType: string = this.sponsorDraftActionType;
    const durSec: number = this.durationMs > 0 ? (this.durationMs / 1000) : 0;
    const cfg: AppSettings = PrefsStore.settings();
    const uid: string = PrefsStore.ensureSponsorUserId();

    this.sponsorSubmitting = true;
    const res: SponsorSubmitResult = await SponsorBlockApi.submitSegment(
      bvid,
      cid,
      startSec,
      endSec,
      category,
      actionType,
      durSec,
      uid,
      cfg.sponsorBlockServer
    );
    this.sponsorSubmitting = false;
    if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
      return;
    }
    if (!res.ok) {
      Haptics.warn();
      Toast.err(res.message);
      return;
    }
    Haptics.success();
    Toast.ok(res.message);
    this.sponsorDraftStartSec = -1;
    this.sponsorDraftEndSec = -1;
    if (res.segments.length > 0) {
      const merged: SponsorSegment[] = this.sponsorSegments.slice();
      const seen: Set<string> = new Set<string>();
      for (let i = 0; i < merged.length; i++) {
        seen.add(merged[i].uuid);
      }
      for (let i = 0; i < res.segments.length; i++) {
        if (!seen.has(res.segments[i].uuid)) {
          seen.add(res.segments[i].uuid);
          merged.push(res.segments[i]);
        }
      }
      merged.sort((a: SponsorSegment, b: SponsorSegment) => a.startSec - b.startSec);
      this.sponsorSegments = merged;
    }
    if (cfg.sponsorBlockOn) {
      this.loadSponsorSegments(bvid, cid, sessionSeq, true, true);
    }
  }

  private async voteSponsorSegmentNow(uuid: string, voteType: number): Promise<void> {
    if (this.sponsorVotingUuid !== '' || uuid === '') {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const uid: string = PrefsStore.ensureSponsorUserId();
    const bvid: string = this.currentBvid;
    const cid: number = this.currentCid;
    const sessionSeq: number = this.videoSessionSeq;
    this.sponsorVotingUuid = uuid;
    const res: SponsorVoteResult = await SponsorBlockApi.voteSegment(uuid, uid, voteType, cfg.sponsorBlockServer);
    this.sponsorVotingUuid = '';
    if (this.pageDisposed) {
      return;
    }
    if (res.ok) {
      Haptics.soft();
      Toast.ok(res.message);
      if (voteType === 0 && cfg.sponsorBlockOn && bvid !== '') {
        this.loadSponsorSegments(bvid, cid, sessionSeq, true, true);
      }
    } else {
      Haptics.warn();
      Toast.err(res.message);
    }
  }

  private sponsorToolTileLabel(): string {
    if (this.sponsorDraftStartSec >= 0) {
      return '空降标记中';
    }
    if (this.sponsorSegments.length > 0) {
      return '空降(' + this.sponsorSegments.length + ')';
    }
    return '空降提交';
  }

  @Builder
  sponsorSubmitSheet() {
    PlayerSponsorSheetView({
      bvid: this.currentBvid,
      cid: this.currentCid,
      currentMs: this.currentMs,
      durationMs: this.durationMs,
      draftStartSec: this.sponsorDraftStartSec,
      draftEndSec: this.sponsorDraftEndSec,
      draftCategory: this.sponsorDraftCategory,
      draftActionType: this.sponsorDraftActionType,
      submitting: this.sponsorSubmitting,
      votingUuid: this.sponsorVotingUuid,
      segments: this.sponsorSegments,
      onSetStartSec: (sec: number) => {
        this.sponsorDraftStartSec = sec;
      },
      onSetEndSec: (sec: number) => {
        this.sponsorDraftEndSec = sec;
      },
      onSelectCategory: (cat: string) => {
        this.sponsorDraftCategory = cat;
      },
      onSelectActionType: (act: string) => {
        this.sponsorDraftActionType = act;
      },
      onClearDraft: () => {
        this.sponsorDraftStartSec = -1;
        this.sponsorDraftEndSec = -1;
      },
      onSubmit: () => {
        void this.submitCurrentSponsorDraft();
      },
      onSeekToSec: (sec: number) => {
        this.seekAndSync(Math.round(sec * 1000), false);
        Toast.playerInfo('已跳转至 ' + Format.duration(Math.round(sec)));
      },
      onVoteSegment: (uuid: string, voteType: number) => {
        void this.voteSponsorSegmentNow(uuid, voteType);
      },
      onKeepWatching: () => {
        this.sponsorSheetOpen = false;
        Toast.info('继续播放，片段结束时点击画面左下角胶囊即可标记终点');
      },
      onOpenSettings: () => {
        this.sponsorSheetOpen = false;
        if (this.isFullscreen) {
          this.isFullscreen = false;
          this.infoPanelMounted = true;
          this.panelFsOpacity = 1;
          void SafeArea.setFullscreenPlayer(false, false, false, true);
        }
        this.stack.pushPathByName('settings_sponsor', null);
      }
    })
  }

  private checkSponsorAtMs(ms: number, backgroundOnly: boolean = false): void {
    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.sponsorBlockOn || this.sponsorSegments.length === 0) {
      if (!backgroundOnly && this.activeSponsorSeg !== null) {
        this.activeSponsorSeg = null;
      }
      return;
    }
    const sec: number = ms / 1000;
    let hit: SponsorSegment | null = null;
    let hitAction: string = 'off';
    for (let i = 0; i < this.sponsorSegments.length; i++) {
      const s: SponsorSegment = this.sponsorSegments[i];
      const act: string = resolveSponsorAction(cfg.sponsorActions, s.category);
      if (act === 'off' || act === 'bar') {
        continue;
      }
      if (isSponsorSegmentHit(sec, s)) {
        hit = s;
        hitAction = act;
        break;
      }
    }
    if (hit !== null && hitAction === 'auto' && !hit.skipped) {
      hit.skipped = true;
      if (!backgroundOnly) {
        this.activeSponsorSeg = null;
      }
      this.seekAndSync(hit.endSec * 1000);
      if (!backgroundOnly) {
        Haptics.soft();
        Toast.playerInfo('空降助手已跳过：' + hit.label);
      }
    } else if (!backgroundOnly && hit !== null && hitAction === 'manual' && !hit.skipped) {
      this.activeSponsorSeg = hit;
    } else if (!backgroundOnly) {
      this.activeSponsorSeg = null;
    }
  }

  private mergeDanmakuItems(existing: DanmakuItem[], incoming: DanmakuItem[]): DanmakuItem[] {
    return playerMergeDanmakuItems(existing, incoming);
  }

  private ensureDanmakuForMs(ms: number, preloadNext: boolean = true): void {
    if (this.param.isLive === true || this.currentCid <= 0 || this.pageDisposed) {
      return;
    }
    if (!this.isFullscreenTransitionBusy() &&
      this.pendingDanmakuSegAfterTransition !== null &&
      this.pendingDanmakuCidAfterTransition === this.currentCid) {
      const deferred: DanmakuItem[] = this.pendingDanmakuSegAfterTransition;
      this.pendingDanmakuSegAfterTransition = null;
      this.pendingDanmakuCidAfterTransition = 0;
      if (deferred.length > 0) {
        const merged: DanmakuItem[] = this.mergeDanmakuItems(this.danmakus, deferred);
        this.danmakus = merged;
        this.dmHitBridge.setItems(merged);
        this.tryBuildLocalHighEnergy();
      }
    }
    const safeMs: number = Math.max(0, Number.isFinite(ms) ? ms : 0);
    const curSeg: number = Math.floor(safeMs / 360000) + 1;
    if (!this.loadedDmSegments.has(curSeg) && !this.loadingDmSegments.has(curSeg)) {
      void this.loadDanmakuSegment(this.currentCid, curSeg);
    }
    if (preloadNext) {
      const offsetInSegMs: number = safeMs % 360000;
      const nextSegStartMs: number = curSeg * 360000;
      const hasNextSeg: boolean = this.durationMs <= 0 || nextSegStartMs < this.durationMs;
      if (offsetInSegMs >= 270000 && hasNextSeg) {
        const nextSeg: number = curSeg + 1;
        if (!this.loadedDmSegments.has(nextSeg) && !this.loadingDmSegments.has(nextSeg)) {
          void this.loadDanmakuSegment(this.currentCid, nextSeg);
        }
      }
    }
  }

  private async loadDanmakuSegment(cid: number, segIdx: number): Promise<void> {
    if (cid <= 0 || segIdx <= 0 || cid !== this.currentCid || this.pageDisposed) {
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
    let res: DanmakuSegmentResult = { ok: false, items: [], statusCode: 0 };
    try {
      res = await BiliDanmakuApi.fetchSegmentResult(
        cid,
        segIdx,
        this.currentAid,
        () => this.pageDisposed || cid !== this.currentCid
      );
    } finally {
      if (cid === this.currentCid) {
        this.loadingDmSegments.delete(segIdx);
      }
    }
    if (this.pageDisposed || cid !== this.currentCid) {
      return;
    }
    if (!res.ok) {
      // 网络异常/风控失败绝不写入 loadedDmSegments，保留短暂退避后由进度心跳或手动跳转自动补拉重试
      this.dmSegFailAt.set(segIdx, Date.now());
      return;
    }
    this.dmSegFailAt.delete(segIdx);
    this.loadedDmSegments.add(segIdx);
    const segList: DanmakuItem[] = res.items;
    if (segList.length > 0) {
      if (this.isFullscreenTransitionBusy()) {
        if (this.pendingDanmakuCidAfterTransition === cid && this.pendingDanmakuSegAfterTransition !== null) {
          this.pendingDanmakuSegAfterTransition = this.mergeDanmakuItems(this.pendingDanmakuSegAfterTransition, segList);
        } else {
          this.pendingDanmakuCidAfterTransition = cid;
          this.pendingDanmakuSegAfterTransition = segList;
        }
        return;
      }
      const merged: DanmakuItem[] = this.mergeDanmakuItems(this.danmakus, segList);
      this.danmakus = merged;
      this.dmHitBridge.setItems(merged);
    }
    this.tryBuildLocalHighEnergy();
  }

  private onProgressTick(ms: number, backgroundOnly: boolean = false): void {
    const sec: number = ms / 1000;
    if (!backgroundOnly) {
      this.syncSubtitleAtMs(ms);
      if (this.viewPoints.length > 0 && !this.isDraggingSlider) {
        this.syncActiveChapterIndex(ms);
      }
      // 动态拉取当前 6 分钟弹幕分片并提前 90 秒预加载下一分片（仅开启弹幕且非纯听视频模式时拉取，避免无谓消耗主线程解析 protobuf）
      if (this.danmakuOn && !this.audioOnlyMode && this.currentCid > 0) {
        this.ensureDanmakuForMs(ms, true);
      }
    }

    // 每 12 秒保存一次断点进度并上报云端心跳（无痕模式下静默跳过）
    const tickDurSec: number = this.durationMs > 0
      ? Math.floor(this.durationMs / 1000)
      : (this.detail !== null && this.detail.duration > 0 ? this.detail.duration : 0);
    if (Math.abs(sec - this.lastHeartbeatSec) >= 12) {
      this.lastHeartbeatSec = sec;
      if (this.currentBvid !== '' && !PrefsStore.settings().incognitoMode) {
        WatchProgressSync.recordLocalProgress(this.currentBvid, this.currentCid, sec, tickDurSec, false, this.currentEpId);
        void BiliVideoApi.reportHeartbeat(this.currentBvid, this.currentCid, sec, tickDurSec, this.currentTrackId).then(() => {
          AppStorage.setOrCreate('mineHistoryTick', Date.now());
        });
      }
    }

    if (!backgroundOnly) {
      // 节流同步当前播放上下文至鸿蒙应用接续（Continuation）状态（1.5s 一次，消除 10Hz 对象分配与 AppStorage 广播）
      const nowTickMs: number = Date.now();
      if (this.episodeSheetOpen && this.currentBvid !== '' && sec >= 1 && (nowTickMs - this.lastLiveProgressSyncTs) >= 2000) {
        this.lastLiveProgressSyncTs = nowTickMs;
        WatchProgressSync.updateLiveProgress(this.currentBvid, this.currentCid, sec, tickDurSec, false, this.currentEpId);
      }
      if (this.currentBvid !== '' && (nowTickMs - this.lastContinueSyncTs) >= 1500) {
        this.lastContinueSyncTs = nowTickMs;
        const cont: ActiveContinuePayload = {
          bvid: this.currentBvid,
          aid: this.detail !== null ? this.detail.aid : this.param.aid,
          cid: this.currentCid,
          title: this.detail !== null ? this.detail.title : this.param.title,
          cover: this.detail !== null ? this.detail.cover : this.param.cover,
          ownerName: this.detail !== null ? this.detail.ownerName : this.param.ownerName,
          ownerMid: this.detail !== null ? this.detail.ownerMid : this.param.ownerMid,
          ownerFace: this.detail !== null ? this.detail.ownerFace : this.param.ownerFace,
          duration: Math.floor(this.durationMs / 1000),
          progressMs: ms
        };
        AppStorage.setOrCreate('activeContinuePlay', cont);
      }
    }

    // 空降助手 9 类独立策略检测（auto / manual / bar / off）
    this.checkSponsorAtMs(ms, backgroundOnly);
  }

  private handleSliderChange(val: number, mode: SliderChangeMode): void {
    if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
      if (this.switchingVideoSession || this.durationMs <= 0) {
        return;
      }
      const wasDragging: boolean = this.isDraggingSlider;
      if (mode === SliderChangeMode.Begin) {
        this.gestureHud.seekCancelArmed = false;
        this.sliderClickCommitted = false;
      }
      if (mode === SliderChangeMode.Begin || !wasDragging) {
        this.seekHaptics.begin(val, this.durationMs, this.durationMs);
      } else {
        const seekCfg: AppSettings = PrefsStore.settings();
        if (this.seekHaptics.update(val, Date.now(), seekCfg.haptics, seekCfg.seekHaptics)) {
          Haptics.tick();
        }
      }
      this.sliderBarTouchActive = true;
      this.sliderBarTouchTs = Date.now();
      this.isDraggingSlider = true;
      this.dragPreviewMs = val;
      this.syncActiveChapterIndex(val);
      this.syncDragPreviewFrame(val);
    } else if (mode === SliderChangeMode.Click) {
      const nowTs: number = Date.now();
      const acceptedClick: boolean = shouldAcceptPlayerSliderCommit({
        isEndMode: false,
        switchingVideoSession: this.switchingVideoSession,
        durationMs: this.durationMs,
        wasDraggingSlider: this.isDraggingSlider,
        sliderBarTouchActive: this.sliderBarTouchActive,
        sliderBarTouchTs: this.sliderBarTouchTs,
        nowTs: nowTs
      });
      this.sliderBarTouchActive = false;
      this.isDraggingSlider = false;
      this.seekHaptics.reset();
      if (!acceptedClick) {
        return;
      }
      this.sliderClickCommitted = true;
      const targetMs: number = Math.round(val);
      this.lastSliderSeekTs = nowTs;
      this.lastSliderSeekMs = targetMs;
      this.seekAndSync(val, true);
      this.scheduleAutoHideControls();
    } else if (mode === SliderChangeMode.End) {
      const nowTs: number = Date.now();
      const alreadyCommitted: boolean = this.sliderClickCommitted;
      const acceptedEnd: boolean = shouldAcceptPlayerSliderCommit({
        isEndMode: true,
        switchingVideoSession: this.switchingVideoSession,
        durationMs: this.durationMs,
        wasDraggingSlider: this.isDraggingSlider,
        sliderBarTouchActive: this.sliderBarTouchActive,
        sliderBarTouchTs: this.sliderBarTouchTs,
        nowTs: nowTs
      });
      this.sliderClickCommitted = false;
      this.sliderBarTouchActive = false;
      this.isDraggingSlider = false;
      this.seekHaptics.reset();
      if (!acceptedEnd) {
        return;
      }
      const targetMs: number = Math.round(val);
      if (alreadyCommitted && (nowTs - this.lastSliderSeekTs) < 200 && Math.abs(targetMs - this.lastSliderSeekMs) <= 250) {
        return;
      }
      this.lastSliderSeekTs = nowTs;
      this.lastSliderSeekMs = targetMs;
      this.seekAndSync(val, true);
      this.scheduleAutoHideControls();
    }
  }

  private handleSliderTouch(ev: TouchEvent): void {
    if (ev.type === TouchType.Down) {
      this.sliderBarTouchActive = true;
      this.sliderBarTouchTs = Date.now();
    } else if (ev.type === TouchType.Up) {
      this.sliderBarTouchActive = false;
      if (this.controlsVisible && this.isPlaying) {
        this.scheduleAutoHideControls();
      }
    } else if (ev.type === TouchType.Cancel) {
      this.sliderBarTouchActive = false;
      this.sliderClickCommitted = false;
      this.seekHaptics.reset();
      if (this.isDraggingSlider) {
        this.isDraggingSlider = false;
        this.gestureHud.seekCancelArmed = false;
      }
      if (this.controlsVisible && this.isPlaying) {
        this.scheduleAutoHideControls();
      }
    }
  }

  private seekAndSync(targetMs: number, fromUserSeek: boolean = false): void {
    let destMs: number = targetMs;
    const cfg: AppSettings = PrefsStore.settings();
    if (fromUserSeek && cfg.sponsorBlockOn && cfg.sponsorSeekAutoSkip && this.sponsorSegments.length > 0) {
      const targetSec: number = destMs / 1000;
      for (let i = 0; i < this.sponsorSegments.length; i++) {
        const s: SponsorSegment = this.sponsorSegments[i];
        const act: string = resolveSponsorAction(cfg.sponsorActions, s.category);
        if (act === 'auto' && isSponsorSegmentHit(targetSec, s)) {
          s.skipped = true;
          destMs = s.endSec * 1000;
          Haptics.soft();
          Toast.playerInfo('拖入空降片段，已自动跳过：' + s.label);
          break;
        }
      }
    }
    const clamped: number = Math.max(0, Math.min(this.durationMs > 0 ? this.durationMs : destMs, destMs));
    this.completedProgressKey = '';
    this.currentMs = clamped;
    this.latestTimeUpdateMs = clamped;
    this.latestTimeUpdateSessionSeq = this.videoSessionSeq;
    if (fromUserSeek && this.param.isLive !== true && this.currentBvid !== '' && clamped >= 1000) {
      const seekDurSec: number = this.durationMs > 0
        ? Math.floor(this.durationMs / 1000)
        : (this.detail !== null && this.detail.duration > 0 ? this.detail.duration : 0);
      WatchProgressSync.updateLiveProgress(this.currentBvid, this.currentCid, clamped / 1000, seekDurSec, false, this.currentEpId);
    }
    this.dmHitBridge.setTimeMs(clamped);
    if (this.pickedDanmaku !== null) {
      this.dismissPickedDanmaku();
    }
    this.syncActiveChapterIndex(clamped);
    this.danmakuSeekRev += 1;
    if (this.danmakuOn && this.currentCid > 0) {
      this.ensureDanmakuForMs(clamped, true);
    }
    if (this.avCtrl !== null) {
      this.avCtrl.seekTo(clamped);
    }
  }

  private scrollIntroToTop(): void {
    try {
      this.introScroller.scrollEdge(Edge.Top);
    } catch (_e) {
    }
    this.introScrolled = false;
    this.introScrollOffsetY = 0;
  }

  private scrollRelatedTabToTop(): void {
    try {
      this.relatedTabScroller.scrollEdge(Edge.Top);
    } catch (_e) {
    }
    this.relatedTabScrollOffsetY = 0;
  }

  private captureCurrentVideoHistoryEntry(overridePlaylistIdx?: number): PlayerHistoryEntry | null {
    if (this.param.isLive === true) {
      return null;
    }
    const d: VideoDetailModel | null = this.detail;
    const isBangumi: boolean = (d !== null && d.isBangumi === true) ||
      (d === null && this.param.isBangumi === true && !this.switchedInPlace);
    const seasonId: number = d !== null && d.seasonId !== undefined ? d.seasonId : (this.param.seasonId ?? 0);
    const epId: number = this.currentEpId > 0 ? this.currentEpId : (this.param.epId ?? 0);
    if (this.currentBvid === '' && !(isBangumi && (seasonId > 0 || epId > 0))) {
      return null;
    }
    const durationSec: number = this.durationMs > 0
      ? Math.floor(this.durationMs / 1000)
      : (d !== null && d.duration > 0 ? d.duration : this.param.duration);
    const livePos: number = this.avCtrl !== null ? this.avCtrl.getCurrentPosMs() : 0;
    const bestMs: number = Math.max(this.currentMs, livePos);
    const durMs: number = this.durationMs > 0 ? this.durationMs : (durationSec * 1000);
    const curSessionKey: string = this.currentBvid + ':' + String(this.currentCid);
    const doneNow: boolean = this.completedProgressKey === curSessionKey;
    // 已看完或接近播完返回时从头起播，避免回退后瞬间停在片尾触发播完连播
    const savedResumeMs: number = (bestMs >= 2000 && !isResumePositionCompleted(bestMs, durMs, doneNow)) ? bestMs : 0;
    const detailSnap: VideoDetailModel | null = resolveEffectiveDetailSnapshot(
      d,
      this.pendingDetailAfterHero,
      this.pendingDetailSeqAfterHero,
      this.currentBvid,
      this.videoSessionSeq,
      isBangumi
    );
    const relatedSnap: VideoCardItem[] = resolveEffectiveRelatedSnapshot(
      this.related,
      this.pendingRelatedAfterTransition,
      this.pendingRelatedBvidAfterTransition,
      this.pendingRelatedSeqAfterTransition,
      this.currentBvid,
      this.videoSessionSeq
    );
    const metaDetail: VideoDetailModel | null = detailSnap !== null ? detailSnap : d;
    return {
      bvid: this.currentBvid,
      aid: this.currentAid > 0 ? this.currentAid : (metaDetail !== null ? metaDetail.aid : this.param.aid),
      cid: this.currentCid > 0 ? this.currentCid : (metaDetail !== null ? metaDetail.cid : this.param.cid),
      title: metaDetail !== null && metaDetail.title !== '' ? metaDetail.title : this.param.title,
      cover: metaDetail !== null && metaDetail.cover !== '' ? metaDetail.cover : this.param.cover,
      ownerName: metaDetail !== null && metaDetail.ownerName !== '' ? metaDetail.ownerName : this.param.ownerName,
      ownerMid: metaDetail !== null && metaDetail.ownerMid > 0 ? metaDetail.ownerMid : this.param.ownerMid,
      ownerFace: metaDetail !== null && metaDetail.ownerFace !== '' ? metaDetail.ownerFace : this.param.ownerFace,
      duration: durationSec,
      viewCount: metaDetail !== null ? metaDetail.viewCount : (this.param.viewCount ?? 0),
      danmakuCount: metaDetail !== null ? metaDetail.danmakuCount : 0,
      likeCount: this.likeCount > 0 ? this.likeCount : (metaDetail !== null ? metaDetail.likeCount : 0),
      pubdate: metaDetail !== null ? metaDetail.pubdate : 0,
      tname: metaDetail !== null ? metaDetail.tname : '',
      resumeMs: savedResumeMs,
      videoWidth: this.videoW,
      videoHeight: this.videoH,
      is360: this.isVrVideo,
      isBangumi: isBangumi,
      seasonId: seasonId,
      epId: epId,
      playlistIdx: overridePlaylistIdx !== undefined ? overridePlaylistIdx : this.playlistIdx,
      activeTab: this.activeTab,
      dualRightTab: this.dualRightTab,
      introScrollY: Math.max(0, this.introScrollOffsetY),
      relatedScrollY: Math.max(0, this.relatedTabScrollOffsetY),
      wasRootVideo: !this.switchedInPlace,
      detailSnapshot: detailSnap,
      relatedSnapshot: relatedSnap,
      localFilePath: this.activeLocalFilePath !== '' ? this.activeLocalFilePath : undefined,
      preferOffline: (this.sessionPreferOffline || this.activeLocalFilePath !== '') ? true : undefined,
      offlineQualityLabel: this.activeOfflineQualityLabel !== '' ? this.activeOfflineQualityLabel : undefined
    };
  }

  private pushVideoHistoryEntry(entry: PlayerHistoryEntry | null): void {
    if (entry === null) {
      return;
    }
    if (this.videoHistoryStack.length >= MAX_VIDEO_HISTORY_DEPTH) {
      this.videoHistoryStack.shift();
    }
    this.videoHistoryStack.push(entry);
    pruneVideoHistorySnapshots(this.videoHistoryStack);
    this.videoHistoryDepth = this.videoHistoryStack.length;
  }

  private popVideoHistory(forceAutoPlay: boolean = false, keepTab: boolean = false): boolean {
    if (this.videoHistoryStack.length === 0) {
      return false;
    }
    const entry: PlayerHistoryEntry | undefined = this.videoHistoryStack.pop();
    this.videoHistoryDepth = this.videoHistoryStack.length;
    if (entry === undefined) {
      return false;
    }
    if (this.playedVideoHistory.length > 0 &&
      entry.bvid !== '' &&
      this.playedVideoHistory[this.playedVideoHistory.length - 1].bvid === entry.bvid) {
      this.playedVideoHistory.pop();
    }
    const prevCoverForAnim: string = this.resolvedStageCover();
    this.persistCurrentProgressNow();
    this.completedProgressKey = '';
    this.switchingVideoSession = true;
    this.videoCollapsed = false;
    this.videoCollapsedKeepWhilePlaying = false;
    this.resetPortraitExpandState(false);
    this.isPlaying = false;
    this.playStartPending = false;
    this.isBuffering = true;
    this.firstFrameReady = false;
    if (this.avCtrl !== null) {
      this.avCtrl.abortCurrentLoad();
    }
    HeroTransition.clearPendingPlayerSource();
    this.switchedInPlace = !entry.wasRootVideo;
    this.suppressStoryAutoRedirect = true;
    this.playlistIdx = entry.playlistIdx;
    this.currentEpId = entry.epId;
    this.activeLocalFilePath = '';
    this.activeOfflineQualityLabel = '';
    this.sessionPreferOffline = entry.preferOffline === true || (entry.localFilePath !== undefined && entry.localFilePath !== '');
    this.sessionExplicitLocalPath = entry.localFilePath ?? '';
    if (entry.videoWidth > 0 && entry.videoHeight > 0) {
      this.videoW = entry.videoWidth;
      this.videoH = entry.videoHeight;
    }
    this.liked = false;
    this.coined = false;
    this.coinedCount = 0;
    this.coinCountDelta = 0;
    this.faved = false;
    this.watchLater = false;
    this.likePending = false;
    this.coinPending = false;
    this.triplePending = false;
    this.watchLaterPending = false;
    this.resetSeasonSubscribeState();
    this.stopCoinCharge();
    this.coinSheetOpen = false;
    this.actionBarSheetOpen = false;
    this.staffSheetOpen = false;
    this.staffFollowPendingMids.clear();
    this.staffFollowPendingRev += 1;
    this.descExpanded = PrefsStore.settings().defaultExpandDesc;
    this.detail = buildStubDetailForHistory(entry);
    this.likeCount = entry.detailSnapshot !== null ? entry.detailSnapshot.likeCount : entry.likeCount;
    this.shareCount = entry.detailSnapshot !== null ? entry.detailSnapshot.shareCount : 0;
    if (entry.isBangumi) {
      this.clearOwnerCardStats();
    } else if (entry.ownerMid > 0 && entry.ownerMid !== this.ownerStatsMid) {
      this.requestOwnerCardStats(entry.ownerMid);
    } else if (entry.ownerMid <= 0) {
      this.clearOwnerCardStats();
    }
    if (!entry.isBangumi && entry.detailSnapshot !== null) {
      this.syncStaffFollowStates(resolveEffectiveStaffList(entry.detailSnapshot, entry.aid, entry.bvid));
    }
    this.currentQuality = this.resolvePreferredSessionQuality();
    this.hasPlayerDuration = false;
    this.durationMs = entry.duration > 0 ? entry.duration * 1000 : 0;
    this.applySessionPos(entry.resumeMs > 0 ? entry.resumeMs : 0, true);
    this.controlsVisible = true;
    this.scheduleAutoHideControls();
    this.sessionForceShowAiTab = false;
    this.panelTabs = buildPlayerPanelTabs(PrefsStore.settings(), entry.isBangumi);

    const hasRestoredRelated: boolean = entry.relatedSnapshot.length > 0;
    const restoreIntroY: number = resolveHistoryScrollRestoreY(
      entry.introScrollY,
      hasRestoredRelated && entry.detailSnapshot !== null
    );
    const restoreRelatedY: number = resolveHistoryScrollRestoreY(
      entry.relatedScrollY,
      hasRestoredRelated
    );

    // 立即零重拉还原上一视频的相关推荐快照并保持卡片稳态可见：
    // 消除此前“先清空再错峰回填 -> 被 clearPendingSecondaryLoads 误清 -> 二次拉网重排并丢失原推荐卡片”的卡顿与刷丢问题
    this.sessionScope.cancelSession('session.relatedEnter');
    if (hasRestoredRelated) {
      this.relatedEntered = true;
      this.related = entry.relatedSnapshot.slice();
      this.restoredRelatedBvid = entry.bvid;
    } else {
      this.related = [];
      this.restoredRelatedBvid = '';
    }

    if (!keepTab) {
      if (this.isBottomDualColumnPanel()) {
        const targetRightTab: string = (entry.dualRightTab !== undefined && entry.dualRightTab !== '')
          ? entry.dualRightTab
          : (entry.activeTab !== 'intro' ? entry.activeTab : this.effectiveDualRightTab());
        this.selectDualRightTab(targetRightTab, false, hasRestoredRelated);
        if (entry.activeTab === 'intro') {
          this.activeTab = 'intro';
          this.panelSwiperInitIdx = this.panelTabIndexOf('intro');
        }
      } else {
        this.selectPanelTab(entry.activeTab, false, true);
      }
    }

    if (restoreIntroY <= 0) {
      this.scrollIntroToTop();
    } else {
      this.introScrollOffsetY = restoreIntroY;
      this.introScrolled = restoreIntroY > 140;
    }
    if (restoreRelatedY <= 0) {
      this.scrollRelatedTabToTop();
    } else {
      this.relatedTabScrollOffsetY = restoreRelatedY;
    }

    // 启动纯 GPU 返回过渡动画使 isTransitionAnimationBusy=true，再加载上一视频流与评论
    this.startBackVideoSwitchAnim(prevCoverForAnim);
    if (entry.isBangumi && (entry.seasonId > 0 || entry.epId > 0)) {
      void this.loadBangumiSession(entry.seasonId, entry.epId, entry.aid, forceAutoPlay);
    } else {
      void this.loadVideoSession(entry.bvid, entry.cid, entry.aid, false, forceAutoPlay, entry.resumeMs);
    }

    // 在新 videoSessionSeq 建立后的下一帧恢复浏览滚动位置（避免被 loadVideoSession 内的 nextSession 取消）
    if (restoreIntroY > 0 || restoreRelatedY > 0) {
      const expectedSeq: number = this.videoSessionSeq;
      this.sessionScope.scheduleSession('session.restoreScroll', 16, () => {
        if (this.pageDisposed || expectedSeq !== this.videoSessionSeq) {
          return;
        }
        if (restoreIntroY > 0) {
          try {
            this.introScroller.scrollTo({ xOffset: 0, yOffset: restoreIntroY, animation: false });
          } catch (_e) {
          }
        }
        if (restoreRelatedY > 0) {
          try {
            this.relatedTabScroller.scrollTo({ xOffset: 0, yOffset: restoreRelatedY, animation: false });
          } catch (_e) {
          }
        }
      });
    }
    return true;
  }

  private switchToBangumiInPlace(link: ParsedBiliLink, titleHint: string): boolean {
    if (this.param.isLive === true || (link.epId <= 0 && link.seasonId <= 0)) {
      return false;
    }
    const safeSid: number = link.seasonId > 0 ? Math.floor(link.seasonId) : 0;
    const safeEp: number = link.epId > 0 ? Math.floor(link.epId) : 0;
    const safeStart: number = Number.isFinite(link.startMs) && link.startMs > 0 ? Math.floor(link.startMs) : 0;
    const isSameEp: boolean = this.detail !== null && this.detail.isBangumi === true &&
      safeEp > 0 && safeEp === this.currentEpId;
    if (isSameEp && safeStart > 0) {
      this.seekAndSync(safeStart);
      Toast.playerInfo('已跳转至 ' + Format.duration(Math.floor(safeStart / 1000)));
      return true;
    }
    const prevCoverForBgmAnim: string = this.resolvedStageCover();
    this.pushVideoHistoryEntry(this.captureCurrentVideoHistoryEntry());
    this.persistCurrentProgressNow();
    this.completedProgressKey = '';
    this.switchingVideoSession = true;
    this.videoCollapsed = false;
    this.videoCollapsedKeepWhilePlaying = false;
    this.resetPortraitExpandState(false);
    this.isPlaying = false;
    this.playStartPending = false;
    this.isBuffering = true;
    this.firstFrameReady = false;
    if (this.avCtrl !== null) {
      this.avCtrl.abortCurrentLoad();
    }
    this.switchedInPlace = true;
    this.suppressStoryAutoRedirect = true;
    this.pendingCommentJump = null;
    this.highlightMainRpid = '';
    this.highlightSubRpid = '';
    this.subForceShowRoot = false;
    HeroTransition.clearPendingPlayerSource();
    this.userOverrodeAspectInVideo = false;
    this.updateVideoDimensions(16, 9);
    this.aspectMode = this.resolveDefaultAspectMode(this.isPortraitVideo());
    this.liked = false;
    this.coined = false;
    this.coinedCount = 0;
    this.coinCountDelta = 0;
    this.faved = false;
    this.watchLater = false;
    this.likePending = false;
    this.coinPending = false;
    this.triplePending = false;
    this.watchLaterPending = false;
    this.resetSeasonSubscribeState();
    this.stopCoinCharge();
    this.coinSheetOpen = false;
    this.actionBarSheetOpen = false;
    this.bangumiFollowed = false;
    this.bangumiFollowedSeasonId = safeSid;
    this.bangumiFollowTouched = false;
    this.bangumiFollowPending = false;
    this.bangumiFollowServerSyncedSid = 0;
    this.descExpanded = PrefsStore.settings().defaultExpandDesc;
    this.currentBvid = '';
    this.currentAid = 0;
    this.currentCid = 0;
    this.currentEpId = safeEp;
    const displayTitle: string = titleHint !== ''
      ? titleHint
      : (safeEp > 0 ? ('番剧 ep' + safeEp) : ('番剧 ss' + safeSid));
    this.detail = {
      bvid: '',
      aid: 0,
      cid: 0,
      title: displayTitle,
      desc: '',
      cover: '',
      duration: 0,
      pubdate: 0,
      tname: '',
      ownerMid: 0,
      ownerName: '',
      ownerFace: '',
      viewCount: 0,
      danmakuCount: 0,
      replyCount: 0,
      favoriteCount: 0,
      coinCount: 0,
      shareCount: 0,
      likeCount: 0,
      pages: [],
      isBangumi: true,
      seasonId: safeSid > 0 ? safeSid : undefined
    };
    this.likeCount = 0;
    this.shareCount = 0;
    this.related = [];
    this.restoredRelatedBvid = '';
    this.clearOwnerCardStats();
    this.currentQuality = this.resolvePreferredSessionQuality();
    this.hasPlayerDuration = false;
    this.durationMs = 0;
    this.applySessionPos(safeStart, true);
    this.controlsVisible = true;
    this.scheduleAutoHideControls();
    this.scrollIntroToTop();
    this.scrollRelatedTabToTop();
    this.sessionForceShowAiTab = false;
    this.panelTabs = buildPlayerPanelTabs(PrefsStore.settings(), true);
    this.selectPanelTab('intro', false);
    this.startForwardVideoSwitchAnim(prevCoverForBgmAnim, '', null);
    PlayPreloadCache.warmBangumi(safeSid, safeEp, false);
    void this.loadBangumiSession(safeSid, safeEp, 0, true, safeStart > 0 ? safeStart : -1);
    return true;
  }

  private jumpToCommentTimestamp(ts: number, label: string = '', toastPrefix: string = '已空降至 '): void {
    this.lastCommentLinkTapAt = Date.now();
    const curState: string = this.avCtrl !== null ? this.avCtrl.getState() : '';
    const plan: CommentTimestampJumpPlan = playerPlanCommentTimestampJump(
      ts, label, this.param.isLive === true, this.durationMs, this.videoCollapsed,
      this.screenLocked, this.dataSaverHold || this.cellularConfirmHold,
      this.castState.protocol !== 'none', curState, toastPrefix
    );
    if (!plan.valid) {
      return;
    }
    Haptics.tick();
    if (plan.shouldExpandCollapsed) {
      this.setVideoCollapsed(false, true);
    }
    if (plan.shouldShowControls) {
      this.controlsVisible = true;
      this.scheduleAutoHideControls();
    }
    if (plan.shouldSeekCast) {
      this.currentMs = plan.targetMs;
      if (this.viewPoints.length > 0) {
        this.syncActiveChapterIndex(plan.targetMs);
      }
      void CastManager.shared().seekToSec(plan.clampedSec);
    } else if (plan.shouldBypassNetworkHold) {
      this.bypassNetworkHold = true;
      this.dataSaverHold = false;
      this.cellularConfirmHold = false;
      this.currentMs = plan.targetMs;
      if (this.viewPoints.length > 0) {
        this.syncActiveChapterIndex(plan.targetMs);
      }
      const isBangumi: boolean = (this.detail !== null && this.detail.isBangumi === true) ||
        (this.detail === null && this.param.isBangumi === true && !this.switchedInPlace);
      if (isBangumi) {
        const sid: number = this.detail !== null && this.detail.seasonId !== undefined ? this.detail.seasonId : (this.param.seasonId ?? 0);
        const epId: number = this.currentEpId > 0 ? this.currentEpId : (this.param.epId ?? 0);
        void this.loadBangumiSession(sid, epId, this.currentAid, true, plan.targetMs);
      } else {
        void this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid, false, true, plan.targetMs);
      }
    } else {
      this.seekAndSync(plan.targetMs);
      if (plan.shouldResumePlayback && this.avCtrl !== null) {
        this.avCtrl.play();
      }
    }
    Toast.playerInfo(plan.toastText);
  }

  private openCommentLink(link: CommentJumpLink, closeSubSheet: boolean = false): void {
    this.lastCommentLinkTapAt = Date.now();
    void BiliLinkNavigator.open({
      stack: this.stack,
      rawUrl: link.url !== '' ? link.url : link.key,
      titleHint: link.title,
      linkKind: link.kind,
      isPlayerOrStoryTop: true,
      onBeforeNavigate: () => {
        if (closeSubSheet) {
          this.reopenSubSheetOnReturn = this.subSheetOpen && !this.subSheetDismissing && this.subRoot !== null;
          this.closeSubReplySheet(false);
        }
      },
      onInPlaceVideo: (parsed: ParsedBiliLink, titleHint: string): boolean => {
        if (this.param.isLive === true || parsed.bvid === '') {
          return false;
        }
        this.reopenSubSheetOnReturn = false;
        const safeCid: number = Number.isFinite(parsed.cid) && parsed.cid > 0 ? Math.floor(parsed.cid) : 0;
        const safePage: number = Number.isFinite(parsed.pageIndex) && parsed.pageIndex > 1 ? Math.floor(parsed.pageIndex) : 0;
        const safeStart: number = Number.isFinite(parsed.startMs) && parsed.startMs > 0 ? Math.floor(parsed.startMs) : 0;
        const isSame: boolean = parsed.bvid === this.currentBvid && (safeCid <= 0 || safeCid === this.currentCid) && safePage <= 1;
        if (isSame && safeStart > 0) {
          this.seekAndSync(safeStart);
          Toast.playerInfo('已跳转至 ' + Format.duration(Math.floor(safeStart / 1000)));
          return true;
        }
        const card: VideoCardItem = {
          id: parsed.bvid,
          bvid: parsed.bvid,
          aid: parsed.aid > 0 ? parsed.aid : 0,
          cid: safeCid,
          title: titleHint !== '' ? titleHint : parsed.bvid,
          cover: '',
          ownerName: '',
          ownerMid: 0,
          ownerFace: '',
          viewCount: 0,
          danmakuCount: 0,
          likeCount: 0,
          duration: 0,
          pubdate: 0,
          tname: '',
          badgeText: '',
          isLive: false,
          roomId: 0,
          progressSec: 0
        };
        this.panelTabs = buildPlayerPanelTabs(PrefsStore.settings(), false);
        this.switchToVideo(card, false, true, true, undefined, safeStart > 0 ? safeStart : -1, safePage);
        return true;
      },
      onInPlaceBangumi: (parsed: ParsedBiliLink, titleHint: string): boolean => {
        const switched: boolean = this.switchToBangumiInPlace(parsed, titleHint);
        if (switched) {
          this.reopenSubSheetOnReturn = false;
        }
        return switched;
      }
    });
  }

  private switchToVideo(
    item: VideoCardItem,
    keepTab: boolean = false,
    pushHistory: boolean = true,
    forceAutoPlay: boolean = false,
    prevPlaylistIdx?: number,
    overrideResumeMs: number = -1,
    overridePageIndex: number = 0
  ): void {
    const targetBvid: string = item.bvid !== '' ? item.bvid : (item.aid > 0 ? avToBv(item.aid) : '');
    if (targetBvid === '') {
      return;
    }
    const prevCoverForAnim: string = this.resolvedStageCover();
    const switchSnap: HeroSourceSnapshot | null = HeroTransition.consumePendingPlayerSource(
      HeroTransition.playerMatchKey(targetBvid, 0, 0, 0)
    );
    this.videoCollapsed = false;
    this.videoCollapsedKeepWhilePlaying = false;
    const isSameVideo: boolean = targetBvid === this.currentBvid && (item.cid <= 0 || item.cid === this.currentCid);
    if (pushHistory && !isSameVideo) {
      this.pushVideoHistoryEntry(this.captureCurrentVideoHistoryEntry(prevPlaylistIdx));
      if (this.currentBvid !== '' && this.currentBvid !== targetBvid) {
        const snap: VideoCardItem | null = this.buildCurrentHistoryCard();
        if (snap !== null) {
          this.playedVideoHistory.push(snap);
          if (this.playedVideoHistory.length > 30) {
            this.playedVideoHistory.shift();
          }
        }
      }
    }
    this.persistCurrentProgressNow();
    this.completedProgressKey = '';
    this.switchingVideoSession = true;
    this.videoCollapsed = false;
    this.videoCollapsedKeepWhilePlaying = false;
    this.resetPortraitExpandState(false);
    this.isPlaying = false;
    this.playStartPending = false;
    this.isBuffering = true;
    this.firstFrameReady = false;
    if (this.avCtrl !== null) {
      this.avCtrl.abortCurrentLoad();
    }
    this.switchedInPlace = true;
    this.suppressStoryAutoRedirect = true;
    this.pendingCommentJump = null;
    this.highlightMainRpid = '';
    this.highlightSubRpid = '';
    this.subForceShowRoot = false;
    this.sessionForceShowAiTab = false;
    HeroTransition.clearPendingPlayerSource();
    this.userOverrodeAspectInVideo = false;
    if (item.width !== undefined && item.width > 0 && item.height !== undefined && item.height > 0) {
      this.updateVideoDimensions(item.width, item.height);
    } else {
      this.updateVideoDimensions(16, 9);
    }
    this.aspectMode = this.resolveDefaultAspectMode(this.isPortraitVideo());
    this.liked = false;
    this.coined = false;
    this.coinedCount = 0;
    this.coinCountDelta = 0;
    this.faved = false;
    this.watchLater = false;
    this.likePending = false;
    this.coinPending = false;
    this.triplePending = false;
    this.watchLaterPending = false;
    this.resetSeasonSubscribeState();
    this.stopCoinCharge();
    this.coinSheetOpen = false;
    this.actionBarSheetOpen = false;
    this.staffSheetOpen = false;
    this.staffFollowPendingMids.clear();
    this.staffFollowPendingRev += 1;
    this.descExpanded = PrefsStore.settings().defaultExpandDesc;
    this.currentEpId = item.epId ?? 0;
    this.activeLocalFilePath = '';
    this.activeOfflineQualityLabel = '';
    this.sessionPreferOffline = item.preferOffline === true || (item.localFilePath !== undefined && item.localFilePath.trim() !== '');
    this.sessionExplicitLocalPath = item.localFilePath !== undefined ? item.localFilePath.trim() : '';
    this.currentTrackId = item.trackId !== undefined ? item.trackId : '';
    this.detail = buildStubDetailForCard(item, targetBvid);
    this.likeCount = item.likeCount;
    this.shareCount = 0;
    this.related = [];
    this.restoredRelatedBvid = '';
    if (item.ownerMid > 0 && item.ownerMid !== this.ownerStatsMid) {
      this.requestOwnerCardStats(item.ownerMid);
    } else if (item.ownerMid <= 0) {
      this.clearOwnerCardStats();
    }
    this.currentQuality = this.resolvePreferredSessionQuality();
    this.hasPlayerDuration = false;
    this.durationMs = item.duration > 0 ? item.duration * 1000 : 0;
    this.applySessionPos(0, true);
    this.controlsVisible = true;
    this.scheduleAutoHideControls();
    this.scrollIntroToTop();
    this.scrollRelatedTabToTop();
    if (this.avCtrl !== null) {
      this.avCtrl.setMetadata(item.title, item.ownerName, item.cover, this.durationMs);
    }
    if (!keepTab) {
      this.selectPanelTab('intro', false);
    }
    this.startForwardVideoSwitchAnim(prevCoverForAnim, item.cover, switchSnap);
    void this.loadVideoSession(targetBvid, item.cid, item.aid, false, forceAutoPlay, overrideResumeMs, overridePageIndex);
  }

  private switchPart(part: VideoPagePart, forceAutoPlay: boolean = false): void {
    this.episodeLocateNonce += 1;
    if (part.cid === this.currentCid) {
      return;
    }
    // 切换分 P 前先按当前 cid 持久化上一 P 进度，新分 P 强制从 00:00 从头起播
    this.persistCurrentProgressNow();
    this.completedProgressKey = '';
    Haptics.tick();
    this.hasPlayerDuration = false;
    this.applySessionPos(0, true);
    this.durationMs = part.duration > 0 ? part.duration * 1000 : 0;
    this.sessionExplicitLocalPath = '';
    this.avCtrl?.abortCurrentLoad();
    void this.loadVideoSession(this.currentBvid, part.cid, this.currentAid, true, forceAutoPlay);
  }

  private async switchQuality(
    qn: number,
    autoFromFullscreen: boolean = false,
    expectedFullscreen?: boolean
  ): Promise<void> {
    if (autoFromFullscreen && this.activeLocalFilePath !== '') {
      return;
    }
    if (!autoFromFullscreen) {
      this.qualitySheetOpen = false;
      // 用户在全屏下手动指定清晰度后，退出全屏不再回切覆盖用户的显式选择
      if (this.isFullscreen) {
        this.portraitQualityBeforeFs = 0;
      }
    }
    const switchingFromOffline: boolean = this.activeLocalFilePath !== '';
    const prevQuality: number = this.currentQuality;
    const prevPlayError: string = this.playError;
    const forceResync: boolean = !autoFromFullscreen && (qn === prevQuality || switchingFromOffline);
    if (!switchingFromOffline && forceResync && this.avCtrl !== null && this.avCtrl.isActualResolutionMatched(qn) &&
      !this.isBuffering && prevPlayError === '') {
      return;
    }
    if (autoFromFullscreen && qn === prevQuality) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const dvSupported: boolean = SafeArea.isDisplayDolbyVisionSupported();
    const hdrSupported: boolean = SafeArea.isDisplayHdrSupported();
    const allowAutoHdr: boolean = autoFromFullscreen && !NetUtil.isCellular() &&
      cfg.hdrPlayEnabled && hdrSupported && cfg.smoothPriority !== 'on';
    const switchSeq: number = ++this.qualitySwitchSeq;
    const sessionSeq: number = this.videoSessionSeq;

    const isBangumi: boolean = (this.detail !== null && this.detail.isBangumi === true) ||
      (this.detail === null && !this.switchedInPlace && this.param.isBangumi === true);
    let stream: PlayStreamBundle | null = forceResync ? null : this.streamBundle;
    let hasTrack: boolean = false;
    if (stream !== null) {
      for (let i = 0; i < stream.dashVideos.length; i++) {
        if (stream.dashVideos[i].id === qn) {
          hasTrack = true;
          break;
        }
      }
    }
    // 自动全屏切换时，已有含 DASH 轨道的 streamBundle 即可直接判定真实可播档位，严禁因片源/账号无高画质反复重拉 playurl
    const needFetchStream: boolean = stream === null || (!hasTrack && (!autoFromFullscreen || stream.dashVideos.length === 0));
    if (needFetchStream) {
      if (isBangumi && (this.currentEpId > 0 || this.currentCid > 0)) {
        stream = await BiliVideoApi.fetchBangumiPlayUrl(this.currentEpId, this.currentCid, qn);
      } else {
        stream = await BiliVideoApi.fetchPlayUrl(this.currentBvid, this.currentCid, qn);
      }
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || switchSeq !== this.qualitySwitchSeq) {
        return;
      }
      if (expectedFullscreen !== undefined && this.isFullscreen !== expectedFullscreen) {
        return;
      }
      if (stream !== null) {
        this.streamBundle = stream;
      }
    }
    if (stream === null || this.avCtrl === null) {
      if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && switchSeq === this.qualitySwitchSeq && !autoFromFullscreen) {
        this.isBuffering = false;
        Toast.err(switchingFromOffline ? '当前处于离线本地播放，暂无法切换在线画质' : '切换清晰度失败，请稍后重试');
      }
      return;
    }

    // 底层无变更免重建闸门：预测最终轨道与当前在播清晰度完全一致且解码正常时，严禁重建 AVPlayer 引发卡顿与转圈
    const matchedNow: boolean = autoFromFullscreen
      ? (this.avCtrl.getActiveQualityId() === prevQuality)
      : this.avCtrl.isActualResolutionMatched(prevQuality);
    const noOpDecision: SwitchQualityNoOpDecision = evaluateSwitchQualityNoOp({
      requestedQn: qn,
      currentQuality: prevQuality,
      audioOnlyMode: this.audioOnlyMode,
      forceResync: forceResync,
      actualResolutionMatched: matchedNow,
      hasPlayError: prevPlayError !== '',
      bundle: stream,
      preferVideoCodec: cfg.preferVideoCodec,
      allowAutoHdr: allowAutoHdr,
      hdrPlayEnabled: cfg.hdrPlayEnabled,
      dvSupported: dvSupported,
      hdrSupported: hdrSupported,
      exactQuality: !autoFromFullscreen
    });
    if (noOpDecision.skipRebuild) {
      if (autoFromFullscreen) {
        if (expectedFullscreen === true && this.portraitQualityBeforeFs === prevQuality) {
          this.portraitQualityBeforeFs = 0;
        }
        return;
      }
      Haptics.tick();
      if (isDolbyVisionQuality(qn) && !dvSupported) {
        const no125: boolean = noOpDecision.resolvedQn !== 125 && cfg.hdrPlayEnabled &&
          hdrSupported && !this.hasTrackForQuality(125);
        Toast.playerInfo(this.hasTrackForQuality(126)
          ? (no125
            ? ('当前设备暂不支持杜比视界且该片源无 HDR 真彩轨，当前为 ' + qualityLabelOf(noOpDecision.resolvedQn))
            : ('当前设备暂不支持杜比视界色彩映射，当前为 ' + qualityLabelOf(noOpDecision.resolvedQn)))
          : ('当前设备暂不支持杜比视界，当前为 ' + qualityLabelOf(noOpDecision.resolvedQn)));
      } else if (noOpDecision.resolvedQn !== qn) {
        Toast.playerInfo('当前账号或片源暂不支持 ' + qualityLabelOf(qn) + '，当前为 ' + qualityLabelOf(noOpDecision.resolvedQn));
      }
      return;
    }

    const effectivePlayQn: number = autoFromFullscreen ? noOpDecision.resolvedQn : qn;
    if (!autoFromFullscreen) {
      Haptics.tick();
    }
    if (forceResync) {
      LocalMpdServer.shared().recycleMediaSession();
    }
    if (switchingFromOffline) {
      this.activeLocalFilePath = '';
      this.activeOfflineQualityLabel = '';
      this.sessionPreferOffline = false;
      this.sessionExplicitLocalPath = '';
    }
    this.currentQuality = effectivePlayQn;
    this.playError = '';
    this.isBuffering = true;

    const livePos: number = this.avCtrl.getCurrentPosMs();
    const pos: number = livePos > 0 ? livePos : this.currentMs;
    const bvidNow: string = this.currentBvid;
    const cidNow: number = this.currentCid;
    const fallbackQn: number = Math.min(effectivePlayQn, 64);
    const mp4Resolver = (!isBangumi && bvidNow !== '' && cidNow > 0)
      ? (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(bvidNow, cidNow, fallbackQn)
      : undefined;
    // 采用单轨精确清晰度 + 热池干净重建（forceRebuild=true），确保 1080P 立即生效且彻底规避 SwitchMode.SMOOTH 低清滞留与 reset 残留卡顿
    const picked = await this.avCtrl.playBundle(
      stream,
      effectivePlayQn,
      stream.durlFallbackUrl,
      pos,
      true,
      this.audioOnlyMode,
      false,
      false,
      mp4Resolver,
      true,
      true
    );
    if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || switchSeq !== this.qualitySwitchSeq) {
      return;
    }
    if (picked !== null && !this.audioOnlyMode && picked.id > 0 && picked.id < 30000) {
      this.currentQuality = picked.id;
      if (picked.id === effectivePlayQn) {
        if (isHdrQuality(effectivePlayQn) && !SafeArea.isDisplayHdrSupported()) {
          Toast.playerOk('已切换至 ' + qualityLabelOf(effectivePlayQn) + '（当前屏幕以 SDR 映射显示）');
        } else {
          Toast.playerOk('已切换至 ' + qualityLabelOf(effectivePlayQn));
        }
      } else if (isDolbyVisionQuality(effectivePlayQn) && !SafeArea.isDisplayDolbyVisionSupported()) {
        const no125: boolean = picked.id !== 125 && PrefsStore.settings().hdrPlayEnabled &&
          SafeArea.isDisplayHdrSupported() && !this.hasTrackForQuality(125);
        Toast.playerInfo(this.hasTrackForQuality(126)
          ? (no125
            ? ('当前设备暂不支持杜比视界且该片源无 HDR 真彩轨，已自动降级至 ' + qualityLabelOf(picked.id))
            : ('当前设备暂不支持杜比视界色彩映射，已自动降级至 ' + qualityLabelOf(picked.id)))
          : ('当前设备暂不支持杜比视界，已自动播放 ' + qualityLabelOf(picked.id)));
      } else if (!autoFromFullscreen) {
        Toast.playerInfo('当前账号或片源暂不支持 ' + qualityLabelOf(effectivePlayQn) + '，当前为 ' + qualityLabelOf(picked.id));
      } else if (picked.id !== prevQuality) {
        Toast.playerOk('已切换至 ' + qualityLabelOf(picked.id));
      }
    } else if (isDolbyVisionQuality(effectivePlayQn) && !SafeArea.isDisplayDolbyVisionSupported()) {
      Toast.playerInfo('当前设备暂不支持杜比视界色彩映射，已自动降级播放');
    } else {
      Toast.playerOk('已切换至 ' + qualityLabelOf(effectivePlayQn));
    }
  }

  private applySpeed(sp: number): void {
    this.speedSheetOpen = false;
    if (this.kbdRightCtrl.absorbAsHandled()) {
      this.sessionScope.cancelSession('kbd.rightHold');
    }
    if (this.longPressBoosting && this.gestureHud.keyboardSpeedBoosting) {
      this.longPressBoosting = false;
      this.gestureHud.clearLongPressActiveFlags();
      if (this.avCtrl !== null) {
        this.avCtrl.setLongPressBoostActive(false);
      }
    }
    this.gestureHud.clearSpeedLockState();
    this.speedBeforeBoost = sp;
    this.playbackSpeed = sp;
    this.dmHitBridge.setPlaybackSpeed(sp);
    Haptics.tick();
    if (this.avCtrl !== null) {
      this.avCtrl.setSpeed(sp);
    }
    Toast.playerInfo('倍速 ' + sp + 'x');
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
    void SafeArea.syncPlayerAutoRotatePolicy(cfg.autoRotatePlayer, this.isFullscreen, this.isPortraitVideo());
    this.syncGravitySensorWatch();
    Toast.playerInfo('横屏自动全屏：' + autoRotateModeLabel(this.autoRotateMode));
  }

  private toggleAutoRotateLargeScreenFs(): void {
    Haptics.tick();
    const cfg: AppSettings = PrefsStore.settings();
    cfg.autoRotateLargeScreenFullscreen = !cfg.autoRotateLargeScreenFullscreen;
    if (cfg.autoRotateLargeScreenFullscreen && !cfg.autoRotatePlayer) {
      cfg.autoRotatePlayer = true;
    }
    this.autoRotateMode = resolveAutoRotateMode(cfg);
    this.autoRotateLargeScreenFs = cfg.autoRotateLargeScreenFullscreen;
    this.gravitySuppressedTarget = '';
    PrefsStore.saveSettings(cfg);
    this.syncGravitySensorWatch();
    Toast.playerInfo(cfg.autoRotateLargeScreenFullscreen
      ? '大屏/折叠屏展开态：横置旋转自动全屏已开启'
      : '大屏/折叠屏展开态：已恢复横屏左右分栏');
  }

  private toggleAutoRotateReturnComments(): void {
    Haptics.tick();
    const cfg: AppSettings = PrefsStore.settings();
    cfg.autoRotateReturnComments = !cfg.autoRotateReturnComments;
    this.autoRotateReturnComments = cfg.autoRotateReturnComments;
    PrefsStore.saveSettings(cfg);
    Toast.playerInfo(cfg.autoRotateReturnComments
      ? '旋转退出全屏将自动切至评论区'
      : '旋转退出全屏将保留原详情页签');
  }

  private hasPanelTab(id: string): boolean {
    for (let i = 0; i < this.panelTabs.length; i++) {
      if (this.panelTabs[i].id === id) {
        return true;
      }
    }
    return false;
  }

  private updateVideoDimensions(w: number, h: number): void {
    if (w <= 0 || h <= 0) {
      return;
    }
    const wasPortrait: boolean = this.isPortraitVideo();
    this.videoW = w;
    this.videoH = h;
    if (this.avCtrl !== null) {
      this.avCtrl.syncPipContentSize(w, h);
    }
    this.syncColorDisplayState();
    const nowPortrait: boolean = this.isPortraitVideo();
    if (!this.userOverrodeAspectInVideo) {
      const defAspect: string = this.resolveDefaultAspectMode(nowPortrait);
      if (this.aspectMode !== defAspect) {
        this.aspectMode = defAspect;
      }
    }
    if ((this.portraitStageExpanded || this.portraitExpandDragging || this.portraitExpandDragH > 0) && !this.canExpandPortraitStage()) {
      this.resetPortraitExpandState(false);
    }
    if (wasPortrait !== nowPortrait && this.pageActive && !this.pageDisposed && !this.popCommitted) {
      const cfg: AppSettings = PrefsStore.settings();
      void SafeArea.syncPlayerAutoRotatePolicy(cfg.autoRotatePlayer, this.isFullscreen, nowPortrait);
      if (this.isFullscreen) {
        void SafeArea.syncLandscapeMultiWindowForPlayer(true, this.resolveEffectivePortraitFs(false, true));
      }
      this.syncGravitySensorWatch();
      if (!this.isFullscreen) {
        this.syncPanelViewportIfVisible();
      }
    }
  }

  private canAutoRotateFullscreen(): boolean {
    const cfg: AppSettings = PrefsStore.settings();
    return playerCanAutoRotateFullscreen({
      autoRotatePlayer: cfg.autoRotatePlayer,
      isPortraitVideo: this.isPortraitVideo(),
      isMultiWindow: SafeArea.isCurrentMultiWindow(),
      isLargeScreen: SafeArea.isLargeScreenFormFactor(),
      autoRotateLargeScreenFullscreen: cfg.autoRotateLargeScreenFullscreen
    });
  }

  private hasBlockingModalForAutoRotate(): boolean {
    const openImg: string | undefined = AppStorage.get<string>('bigImg');
    if (openImg !== undefined && openImg !== '') {
      return true;
    }
    return this.commentComposeOpen ||
      this.subSheetOpen ||
      this.noteSheetOpen ||
      this.moreSheetOpen ||
      this.dmSheetOpen ||
      this.dmSettingsSheetOpen ||
      this.dmListSheetOpen ||
      this.castSheetOpen ||
      this.downloadSheetOpen ||
      this.sponsorSheetOpen ||
      this.shareSheetOpen ||
      this.qualitySheetOpen ||
      this.speedSheetOpen ||
      this.coinSheetOpen ||
      this.actionBarSheetOpen ||
      this.subtitleSheetOpen ||
      this.bgmSheetOpen ||
      this.staffSheetOpen ||
      this.episodeSheetOpen ||
      this.favSheetOpen;
  }

  private syncGravitySensorWatch(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const shouldWatch: boolean = playerShouldWatchGravityRotation({
      pageActive: this.pageActive,
      pageDisposed: this.pageDisposed,
      appBackgrounded: this.appBackgrounded,
      exitingOrPip: this.enteringPip || this.openingInAppPip,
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
    if (!this.pageActive || this.pageDisposed || this.appBackgrounded ||
      this.enteringPip || this.openingInAppPip || this.popCommitted) {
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

  private onFoldChange(): void {
    if (!this.pageActive || this.pageDisposed || this.enteringPip || this.openingInAppPip || this.popCommitted) {
      return;
    }
    if (this.splitDragStageW > 0) {
      this.splitDragStageW = -1;
    }
    if (this.dualDragLeftW > 0) { this.dualDragLeftW = -1; }
    this.reconcileFoldOrientation(false);
    this.syncPanelViewportIfVisible();
    this.syncDualColumnLayoutState();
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

    const shouldFlushDeferred: boolean = this.pendingFoldModeReconcile && (nowLarge || nowFold === 'expanded' || nowFold === 'folded');
    if (!largeChanged && !modeChanged && !foldChanged && !shouldFlushDeferred) {
      return;
    }

    // 折叠屏开合过渡期间屏蔽自动旋转进退全屏误判，并同步最新窗口横竖态基线
    if (!fromLifecycle) {
      this.foldTransitionSuppressUntil = Date.now() + 1000;
    }
    if (this.winWidthVp > 0 && this.winHeightVp > 0) {
      this.lastWinLandscape = this.winWidthVp > this.winHeightVp;
    }

    if (!largeChanged && !modeChanged && !shouldFlushDeferred) {
      return;
    }

    // 切入内屏全屏显示模式（FOLD_DISPLAY_MODE_FULL=1）瞬间若窗口尺寸尚未完成切换（如 PXM 外屏->内屏首帧），
    // 暂缓至紧随其后的 windowSizeChange 或展开完成态统一校正，避免在旧外屏尺寸上误走小屏分支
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
      this.autoRotateSuppressUntil = Date.now() + 1000;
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
    this.sessionScope.cancelPage('fs.controlsReveal');
  }

  private scheduleFsControlsReveal(delayMs: number): void {
    this.sessionScope.schedulePage('fs.controlsReveal', delayMs, () => {
      if (this.pageDisposed || !this.pageActive || this.pendingEnterFsToLandscape || this.pendingExitFsToPortrait) {
        return;
      }
      this.controlsVisible = true;
      this.scheduleAutoHideControls();
    });
  }

  private clearPendingEnterFullscreen(): void {
    this.pendingEnterFsToLandscape = false;
    this.sessionScope.cancelPage('fs.pendingEnter');
  }

  private clearPendingExitFullscreen(): void {
    this.pendingExitFsToPortrait = false;
    this.sessionScope.cancelPage('fs.pendingExit');
  }

  private clearOrientationTransitionTimer(): void {
    this.isOrientationTransitioning = false;
    Motion.endTransitionPriority('player_fs');
    this.sessionScope.cancelPage('fs.orientationSettle');
  }

  private clearPostFsFlushTimer(): void {
    this.sessionScope.cancelPage('fs.postFlush');
  }

  private schedulePostFullscreenFlush(delayMs: number): void {
    this.sessionScope.schedulePage('fs.postFlush', Math.max(60, delayMs), () => {
      if (this.pageDisposed || !this.pageActive || this.isFullscreen || this.isTransitionAnimationBusy()) {
        return;
      }
      if ((this.activeTab === 'comments' || this.isBottomDualColumnPanel()) && this.pendingSecondaryLoad !== null) {
        this.flushPendingSecondaryLoads();
      }
      this.ensurePlayerKeyFocus();
    });
  }

  private onWindowRotatingChange(): void {
    if (this.pageDisposed || !this.pageActive) {
      return;
    }
    if (this.windowRotating) {
      if (this.pickedDanmaku !== null) {
        this.dismissPickedDanmaku();
      }
      // 在 WINDOW_WILL_ROTATE 首帧即刻冻结弹幕画布与 10Hz 进度刷新，升格动画优先级杜绝与系统旋转争抢主线程
      this.beginOrientationTransition(480);
      return;
    }
    const nextW: number = this.effectiveStageW();
    const nextH: number = this.effectiveStageH();
    if (Math.abs(nextW - this.stageW) >= 1) {
      this.stageW = nextW;
    }
    if (Math.abs(nextH - this.stageH) >= 1) {
      this.stageH = nextH;
    }
    const rotSyncPosMs: number = resolveDeferredTimeSyncMs(
      this.latestTimeUpdateMs,
      this.latestTimeUpdateSessionSeq,
      this.videoSessionSeq,
      this.currentMs,
      this.durationMs,
      this.isDraggingSlider,
      this.switchingVideoSession
    );
    if (rotSyncPosMs >= 0) {
      this.currentMs = rotSyncPosMs;
      if (this.viewPoints.length > 0) {
        this.syncActiveChapterIndex(rotSyncPosMs);
      }
    }
    if (!this.isFullscreen) {
      this.syncPanelViewportIfVisible();
    }
    this.flushPostHeroDeferredWork();
  }

  private beginOrientationTransition(durationMs: number = 380): void {
    this.isOrientationTransitioning = true;
    Motion.beginTransitionPriority('player_fs', durationMs + 160);
    this.sessionScope.schedulePage('fs.orientationSettle', durationMs, () => {
      this.isOrientationTransitioning = false;
      Motion.endTransitionPriority('player_fs');
      if (!this.pageDisposed) {
        const nextW: number = this.effectiveStageW();
        const nextH: number = this.effectiveStageH();
        if (Math.abs(nextW - this.stageW) >= 1) {
          this.stageW = nextW;
        }
        if (Math.abs(nextH - this.stageH) >= 1) {
          this.stageH = nextH;
        }
        const settleSyncPosMs: number = resolveDeferredTimeSyncMs(
          this.latestTimeUpdateMs,
          this.latestTimeUpdateSessionSeq,
          this.videoSessionSeq,
          this.currentMs,
          this.durationMs,
          this.isDraggingSlider,
          this.switchingVideoSession
        );
        if (settleSyncPosMs >= 0) {
          this.currentMs = settleSyncPosMs;
          if (this.viewPoints.length > 0) {
            this.syncActiveChapterIndex(settleSyncPosMs);
          }
        }
        if (!this.isFullscreen) {
          this.syncPanelViewportIfVisible();
        }
        this.flushPostHeroDeferredWork();
      }
    });
  }

  private buildFullscreenQualityPlan(
    enteringFullscreen: boolean,
    bundleOverride?: PlayStreamBundle | null
  ): FullscreenQualitySwitchPlan {
    const cfg: AppSettings = PrefsStore.settings();
    const isBangumiNow: boolean = (this.detail !== null && this.detail.isBangumi === true) ||
      (this.detail === null && !this.switchedInPlace && this.param.isBangumi === true);
    const hasActiveMedia: boolean = this.currentBvid !== '' ||
      (isBangumiNow && (this.currentEpId > 0 || this.currentCid > 0));
    const activeBundle: PlayStreamBundle | null = bundleOverride !== undefined ? bundleOverride : this.streamBundle;
    return planFullscreenQualitySwitch({
      enteringFullscreen: enteringFullscreen,
      isLive: this.param.isLive === true,
      audioOnlyMode: this.audioOnlyMode,
      hasActiveMedia: hasActiveMedia,
      currentQuality: this.currentQuality,
      portraitQualityBeforeFs: this.portraitQualityBeforeFs,
      fullscreenQualitySetting: cfg.fullscreenQuality,
      bundle: activeBundle,
      preferVideoCodec: cfg.preferVideoCodec,
      hdrPlayEnabled: cfg.hdrPlayEnabled,
      dvSupported: SafeArea.isDisplayDolbyVisionSupported(),
      hdrSupported: SafeArea.isDisplayHdrSupported(),
      isCellular: NetUtil.isCellular(),
      smoothPriority: cfg.smoothPriority
    });
  }

  private reconcileInitialFullscreenQuality(stream: PlayStreamBundle, baseReqQn: number): number {
    if (!this.isFullscreen || this.audioOnlyMode || this.param.isLive === true) {
      return baseReqQn;
    }
    const plan: FullscreenQualitySwitchPlan = this.buildFullscreenQualityPlan(true, stream);
    this.sessionScope.cancelPage('fs.deferredQuality');
    if (plan.shouldSwitch && plan.targetQn > 0) {
      if (this.portraitQualityBeforeFs <= 0 && baseReqQn > 0 && baseReqQn !== plan.targetQn) {
        this.portraitQualityBeforeFs = baseReqQn;
      }
      return plan.targetQn;
    }
    if (plan.skippedBecauseMatched) {
      this.portraitQualityBeforeFs = 0;
    }
    return baseReqQn;
  }

  private triggerFullscreenQualityTransition(enteringFullscreen: boolean): void {
    const plan: FullscreenQualitySwitchPlan = this.buildFullscreenQualityPlan(enteringFullscreen);
    if (enteringFullscreen) {
      if (plan.shouldSwitch && plan.targetQn > 0) {
        this.portraitQualityBeforeFs = plan.rememberPortraitQn;
        this.scheduleDeferredFullscreenQualitySwitch(plan.targetQn, true);
      } else if (plan.skippedBecauseMatched) {
        this.portraitQualityBeforeFs = 0;
      }
    } else {
      const restoreSource: number = this.portraitQualityBeforeFs;
      this.portraitQualityBeforeFs = 0;
      if (plan.shouldSwitch && plan.targetQn > 0 && restoreSource > 0) {
        this.scheduleDeferredFullscreenQualitySwitch(plan.targetQn, false);
      }
    }
  }

  private scheduleDeferredFullscreenQualitySwitch(targetQn: number, expectedFullscreen: boolean): void {
    const bvAtReq: string = this.currentBvid;
    const cidAtReq: number = this.currentCid;
    const epAtReq: number = this.currentEpId;
    const sessionAtReq: number = this.videoSessionSeq;
    this.sessionScope.schedulePage('fs.deferredQuality', 320, () => {
      if (this.pageDisposed || !this.pageActive || this.param.isLive === true || this.audioOnlyMode ||
        sessionAtReq !== this.videoSessionSeq || this.currentBvid !== bvAtReq ||
        this.currentCid !== cidAtReq || this.currentEpId !== epAtReq ||
        this.isFullscreen !== expectedFullscreen || targetQn <= 0) {
        return;
      }
      // 初始拉流尚未就绪时不并发双拉流，交由 loadVideoSession/loadBangumiSession 首播对齐全屏画质
      if (this.streamBundle === null && !this.firstFrameReady && this.avCtrl !== null &&
        this.avCtrl.getActiveStreamBundle() === null && this.avCtrl.getState() === 'idle') {
        return;
      }
      let finalTargetQn: number = targetQn;
      if (expectedFullscreen) {
        const livePlan: FullscreenQualitySwitchPlan = this.buildFullscreenQualityPlan(true);
        if (!livePlan.shouldSwitch || livePlan.targetQn <= 0) {
          if (livePlan.skippedBecauseMatched) {
            this.portraitQualityBeforeFs = 0;
          }
          return;
        }
        finalTargetQn = livePlan.targetQn;
      } else if (this.streamBundle !== null) {
        const cfg: AppSettings = PrefsStore.settings();
        const effRestore: number = resolveEffectiveTrackQualityFromBundle(this.streamBundle, targetQn, {
          preferVideoCodec: cfg.preferVideoCodec,
          allowAutoHdr: false,
          hdrPlayEnabled: cfg.hdrPlayEnabled,
          dvSupported: SafeArea.isDisplayDolbyVisionSupported(),
          hdrSupported: SafeArea.isDisplayHdrSupported(),
          exactQuality: true
        });
        if (effRestore > 0) {
          finalTargetQn = effRestore;
        }
      }
      if (finalTargetQn === this.currentQuality) {
        return;
      }
      void this.switchQuality(finalTargetQn, true, expectedFullscreen);
    });
  }

  private clearPendingFullscreenTimers(): void {
    this.clearPendingEnterFullscreen();
    this.clearPendingExitFullscreen();
    this.clearFsControlsRevealTimer();
    this.clearPostFsFlushTimer();
    this.sessionScope.cancelPage('fs.deferredQuality');
  }

  private settleHeroIfActiveForRotation(): void {
    if (!this.heroActive) {
      return;
    }
    if (this.heroPushDoneFn !== null) {
      const doneFn: () => void = this.heroPushDoneFn;
      this.heroPushDoneFn = null;
      try {
        doneFn();
      } catch (_e) {
        this.settleHeroImmediate();
      }
    } else if (!this.popCommitted) {
      this.settleHeroImmediate();
    }
  }

  private resolveEffectivePortraitFs(fromRotation: boolean, targetFullscreen: boolean): boolean {
    return playerResolveEffectivePortraitFs({
      fromRotation: fromRotation, targetFullscreen: targetFullscreen,
      sessionOverride: this.sessionFsOrientOverride,
      cfgFullscreenOrientation: PrefsStore.settings().fullscreenOrientation,
      isPortraitVideo: this.isPortraitVideo()
    });
  }

  private canSwitchFsOrientationNow(): boolean {
    return playerCanSwitchFsOrientation({
      isFullscreen: this.isFullscreen, isLive: this.param.isLive === true,
      multiWindow: SafeArea.isCurrentMultiWindow(), nearSquare: SafeArea.isCurrentNearSquare(),
      largeScreen: SafeArea.isLargeScreenFormFactor(),
      winW: this.winWidthVp, winH: this.winHeightVp, videoW: this.videoW, videoH: this.videoH
    });
  }

  private shouldShowPortraitToLandscapePill(): boolean {
    return playerCanShowPortraitToLandscapePill({
      switchEnabled: this.verticalLandscapeFsBtn, isFullscreen: this.isFullscreen,
      isPortraitFullscreen: this.isPortraitFullscreen(), isLive: this.param.isLive === true,
      audioOnlyMode: this.audioOnlyMode, controlsVisible: this.controlsVisible,
      screenLocked: this.screenLocked, canSwitchOrientation: this.canSwitchFsOrientationNow(),
      videoW: this.videoW, videoH: this.videoH,
      fsFloatingPanelOpen: this.fsFloatingPanel !== '', layoutAdjustOpen: this.layoutAdjustOpen
    });
  }

  private shouldShowControlBarOrientSwitch(): boolean {
    return playerCanShowControlBarOrientSwitch({
      switchEnabled: this.playerFsOrientSwitchBtn, isFullscreen: this.isFullscreen,
      isLandscapeFullscreen: this.isLandscapeFullscreen(), isPortraitFullscreen: this.isPortraitFullscreen(),
      isLive: this.param.isLive === true, canSwitchOrientation: this.canSwitchFsOrientationNow(),
      videoW: this.videoW, videoH: this.videoH
    });
  }

  private shouldShowControlBarOrientLabel(): boolean {
    return playerShouldShowOrientBtnLabel(
      this.isLandscapeFullscreen(), this.stageW, this.canSwitchEpisodeList(),
      playerCountBottomExtraPills(this.resolvedControlSlots())
    );
  }

  private portraitToLandscapePillTopY(): number {
    return playerComputePortraitFsLandscapeBtnTopY({
      stageW: this.effectiveStageW(), stageH: this.effectiveStageH(),
      videoW: this.videoW, videoH: this.videoH, aspectMode: this.aspectMode,
      topPadVp: this.topControlsBarPadTop(),
      bottomReserveVp: this.effectiveControlsBottomPad() + (this.useTwoRowBottomBar() ? 102 : 66)
    });
  }

  private resetOverlaysForFsOrientChange(): void {
    this.fsFloatingPanel = '';
    this.moreSheetOpen = false;
    this.layoutAdjustOpen = false;
    this.resetTransientGestureState();
    this.dismissPickedDanmaku();
  }

  private returnToStoryFromLandscapeFs(): void {
    if (this.popCommitted || this.pendingPopToStoryOnPortrait) {
      return;
    }
    const wasPlayingNow: boolean = this.isPlaying || (this.avCtrl !== null && this.avCtrl.isActivelyPlayingOrResuming());
    StoryFsReturnBridge.setPending(this.currentBvid, this.currentCid, this.currentMs, wasPlayingNow);
    this.fromStoryLandscapeFs = false;
    this.sessionFsOrientOverride = 'none';
    this.resetOverlaysForFsOrientChange();
    if (this.avCtrl !== null) {
      void this.avCtrl.teardownStandbyPiP();
      this.avCtrl.silenceAndPauseNow(true, true, false);
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (this.winWidthVp > this.winHeightVp && SafeArea.willRestorePortraitOnExitFullscreen()) {
      Haptics.soft();
      this.clearPendingFullscreenTimers();
      this.beginOrientationTransition(420);
      this.pendingPopToStoryOnPortrait = true;
      this.pendingExitFsToPortrait = true;
      this.pendingManualOrient = 'portrait';
      this.autoRotateSuppressUntil = Date.now() + 900;
      this.screenLocked = false;
      this.clearHideTimer();
      this.controlsVisible = false;
      void SafeArea.setFullscreenPlayer(false, false, false, cfg.autoRotatePlayer);
      this.sessionScope.schedulePage('fs.pendingExit', 700, () => { this.finishPendingExitFullscreen(); });
      return;
    }
    this.isFullscreen = false;
    this.popCommitted = true;
    this.pageActive = false;
    void SafeArea.setFullscreenPlayer(false, false, false, cfg.autoRotatePlayer);
    this.stack.pop(false);
  }

  private switchFullscreenOrientation(target: 'portrait' | 'landscape'): void {
    if (!this.isFullscreen || !this.canSwitchFsOrientationNow()) {
      return;
    }
    if (target === 'portrait' && this.fromStoryLandscapeFs) {
      this.returnToStoryFromLandscapeFs();
      return;
    }
    if ((target === 'portrait' && this.isPortraitFullscreen()) || (target === 'landscape' && this.isLandscapeFullscreen())) {
      return;
    }
    const isPortTarget: boolean = target === 'portrait';
    this.clearPendingFullscreenTimers();
    this.resetOverlaysForFsOrientChange();
    this.resetVideoZoom(false);
    Haptics.soft();
    this.sessionFsOrientOverride = target;
    this.beginOrientationTransition(420);
    this.pendingManualOrient = target;
    this.autoRotateSuppressUntil = Date.now() + 1000;
    this.gravitySuppressedTarget = isPortTarget ? 'landscape' : 'portrait';
    this.clearHideTimer();
    this.controlsVisible = false;
    void SafeArea.setFullscreenPlayer(true, isPortTarget, false, PrefsStore.settings().autoRotatePlayer);
    this.scheduleFsControlsReveal(300);
    Toast.playerInfo(isPortTarget ? '已切换竖屏全屏' : '已切换横屏全屏');
  }

  private executeCenterFsSwipeAction(action: PlayerCenterFsSwipeAction): void {
    if (action === 'to_portrait_fullscreen') {
      this.switchFullscreenOrientation('portrait');
    } else if (action === 'to_landscape_fullscreen') {
      this.switchFullscreenOrientation('landscape');
    } else if (action === 'enter_fullscreen' || action === 'exit_fullscreen') {
      this.toggleFullscreen();
    }
  }

  private commitEnterFullscreenUi(): void {
    this.resetTransientGestureState();
    this.dismissPickedDanmaku();
    this.panelFsOpacity = 0;
    this.isFullscreen = true;
    this.stageW = this.effectiveStageW();
    this.stageH = this.effectiveStageH();
    this.triggerFullscreenQualityTransition(true);
    this.clearHideTimer();
    this.controlsVisible = false;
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
    this.pendingManualOrient = '';
    this.autoRotateSuppressUntil = 0;
    this.modalBlockedOrientFlip = false;
    const wNow: number = Adaptive.currentWidthVp();
    const hNow: number = Adaptive.currentHeightVp();
    if (wNow > 0 && hNow > 0) {
      this.lastWinLandscape = wNow > hNow;
    } else if (this.winWidthVp > 0 && this.winHeightVp > 0) {
      this.lastWinLandscape = this.winWidthVp > this.winHeightVp;
    }
    this.commitEnterFullscreenUi();
  }

  private commitExitFullscreenUi(deferControlsMs: number = 0): void {
    this.resetTransientGestureState();
    this.dismissPickedDanmaku();
    this.panelSwiperInitIdx = this.panelTabIndexOf(this.activeTab);
    this.dualRightSwiperInitIdx = this.dualRightTabIndexOf(this.effectiveDualRightTab());
    this.infoPanelMounted = true;
    this.panelFsOpacity = 0;
    this.isFullscreen = false;
    this.screenLocked = false;
    this.syncPanelViewportIfVisible();
    this.stageW = this.effectiveStageW();
    this.stageH = this.effectiveStageH();
    this.syncKeepScreenOnState(false);
    this.syncDualColumnLayoutState();
    this.resetVideoZoom(false);
    // 旋转切出全屏时以 120Hz 非线性柔缓淡入下方信息区，并将次要网络/弹幕刷新错峰延后至旋转收束后，消除切出丢帧
    try {
      this.getUIContext().animateTo({
        duration: Motion.scaleDuration(210, this.animationSpeed, 80),
        delay: deferControlsMs > 0 ? Motion.scaleDelay(45, this.animationSpeed) : 0,
        curve: HeroTransition.fullscreenCurveFor(this.animationSpeed),
        expectedFrameRateRange: Motion.highPriorityFrameRate()
      }, () => {
        this.panelFsOpacity = 1;
      });
    } catch (_pe) {
      this.panelFsOpacity = 1;
    }
    this.schedulePostFullscreenFlush(deferControlsMs > 0 ? Math.max(240, deferControlsMs + 40) : 220);
    this.triggerFullscreenQualityTransition(false);
    if (deferControlsMs > 0) {
      this.controlsVisible = false;
      this.scheduleFsControlsReveal(deferControlsMs);
    } else {
      this.clearFsControlsRevealTimer();
      this.controlsVisible = true;
      this.scheduleAutoHideControls();
    }
  }

  private finishPendingExitFullscreen(): void {
    if (!this.pendingExitFsToPortrait) {
      return;
    }
    this.clearPendingExitFullscreen();
    if (this.pendingPopToStoryOnPortrait) {
      this.pendingPopToStoryOnPortrait = false;
      this.isFullscreen = false;
      if (!this.pageDisposed) {
        this.popCommitted = true;
        this.pageActive = false;
        this.stack.pop(false);
      }
      return;
    }
    if (this.pageDisposed || !this.isFullscreen) {
      return;
    }
    Adaptive.refreshFromWindow(false);
    this.beginOrientationTransition(280);
    this.pendingManualOrient = '';
    this.autoRotateSuppressUntil = 0;
    this.modalBlockedOrientFlip = false;
    const wNow: number = Adaptive.currentWidthVp();
    const hNow: number = Adaptive.currentHeightVp();
    if (wNow > 0 && hNow > 0) {
      this.lastWinLandscape = wNow > hNow;
    } else if (this.winWidthVp > 0 && this.winHeightVp > 0) {
      this.lastWinLandscape = this.winWidthVp > this.winHeightVp;
    }
    // 旋转期间暂缓 220ms 再轻柔显露控制栏，避免横竖屏按钮在旋转中段重排变形
    this.commitExitFullscreenUi(220);
  }

  private onWindowMetricsChange(): void {
    if (!this.pageActive || this.pageDisposed || this.enteringPip || this.openingInAppPip || this.popCommitted ||
      this.appBackgrounded || AvPlayerController.isAppInBackground() ||
      (this.avCtrl !== null && this.avCtrl.isPipActive())) {
      return;
    }
    if (this.heroActive) {
      this.settleHeroIfActiveForRotation();
    }
    if (this.splitDragStageW > 0) {
      this.splitDragStageW = -1;
    }
    if (this.dualDragLeftW > 0) { this.dualDragLeftW = -1; }
    const isNowLandscapeMetric: boolean = this.winWidthVp > this.winHeightVp && this.winHeightVp > 0;
    if (isNowLandscapeMetric !== this.lastWinLandscape) {
      this.beginOrientationTransition(320);
      if (this.hasBlockingModalForAutoRotate()) {
        this.modalBlockedOrientFlip = true;
      }
    }
    // 从竖屏手动进横屏全屏时，待 windowSizeChange 携带横屏尺寸到达的同一帧提交全屏态，由系统旋转动画一气呵成
    if (this.pendingEnterFsToLandscape && this.winWidthVp > 0 && this.winHeightVp > 0 && this.winWidthVp > this.winHeightVp) {
      this.finishPendingEnterFullscreen();
      return;
    }
    // 从横屏全屏切回竖屏时，待窗口真正完成旋转至竖态后再展开详情面板，彻底消除横屏先闪出详情页再旋转的割裂感
    if (this.pendingExitFsToPortrait && this.winWidthVp > 0 && this.winHeightVp > 0 && this.winWidthVp <= this.winHeightVp) {
      this.finishPendingExitFullscreen();
      return;
    }
    // 窗口尺寸变化可能早于 foldStatusChange 反映外屏<->内屏切换（如 PXM 459x672 -> 939x664），
    // 先对齐折叠态与横屏自动全屏策略，确认仍处于非全屏态后再同步详情面板视口，彻底消除手机物理横屏瞬间
    // 先按横屏宽重排隐藏详情区（销毁重建 20+ 相关视频卡）随即被切入全屏隐藏的无效重排掉帧
    this.reconcileFoldOrientation(false);
    this.syncAutoFullscreenFromWindow(false);
    if (!this.isFullscreen) {
      this.syncPanelViewportIfVisible();
    }
    const targetStageW: number = this.effectiveStageW();
    const targetStageH: number = this.effectiveStageH();
    if (Math.abs(targetStageW - this.stageW) >= 1) {
      this.stageW = targetStageW;
    }
    if (Math.abs(targetStageH - this.stageH) >= 1) {
      this.stageH = targetStageH;
    }
    this.syncDualColumnLayoutState();
  }

  private syncAutoFullscreenFromWindow(isInitial: boolean): void {
    if (!this.pageActive || this.pageDisposed || this.enteringPip || this.openingInAppPip || this.popCommitted ||
      this.appBackgrounded || AvPlayerController.isAppInBackground() ||
      (this.avCtrl !== null && this.avCtrl.isPipActive())) {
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
      this.applyFullscreenState(true, true);
    } else if (decision.action === 'exit') {
      this.applyFullscreenState(false, true);
    }
  }

  private reconcileAfterBlockingModalClosed(): void {
    if (!this.pageActive || this.pageDisposed || this.enteringPip || this.openingInAppPip || this.popCommitted ||
      this.appBackgrounded || AvPlayerController.isAppInBackground() ||
      (this.avCtrl !== null && this.avCtrl.isPipActive())) {
      return;
    }
    const decision: PlayerModalCloseAutoFsDecision = resolvePlayerAutoFullscreenAfterModalClose({
      winW: this.winWidthVp,
      winH: this.winHeightVp,
      nowMs: Date.now(),
      isFullscreen: this.isFullscreen,
      screenLocked: this.screenLocked,
      isLargeScreen: SafeArea.isLargeScreenFormFactor(),
      canAutoRotate: this.canAutoRotateFullscreen(),
      hasBlockingModal: this.hasBlockingModalForAutoRotate(),
      isPortraitFsPreferred: this.isPortraitFullscreen(),
      modalBlockedOrientFlip: this.modalBlockedOrientFlip,
      lastWinLandscape: this.lastWinLandscape,
      pendingManualOrient: this.pendingManualOrient,
      autoRotateSuppressUntil: this.autoRotateSuppressUntil,
      foldTransitionSuppressUntil: this.foldTransitionSuppressUntil
    });
    this.lastWinLandscape = decision.nextLastWinLandscape;
    if (decision.clearModalBlockedFlip) {
      this.modalBlockedOrientFlip = false;
    }
    if (decision.action === 'enter') {
      this.applyFullscreenState(true, true);
    } else if (decision.action === 'exit') {
      this.applyFullscreenState(false, true);
    } else {
      const openImg: string | undefined = AppStorage.get<string>('bigImg');
      if (shouldRestorePlayerKeyFocusOnModalClose(
        this.pageActive,
        this.pageDisposed,
        this.hasAnySheetOpen(),
        KeyboardShortcuts.isTextInputFocused(),
        openImg !== undefined && openImg !== ''
      )) {
        this.ensurePlayerKeyFocus(60);
      }
    }
  }

  private toggleScreenLock(): void {
    this.dismissPickedDanmaku();
    this.fsFloatingPanel = '';
    this.layoutAdjustOpen = false;
    this.resetTransientGestureState();
    Haptics.toggle(!this.screenLocked);
    this.screenLocked = !this.screenLocked;
    if (this.screenLocked) {
      this.controlsVisible = true;
    }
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
    Toast.playerInfo(this.screenLocked ? '屏幕已锁定，点击锁屏图标解锁' : '已解除屏幕锁定');
    this.scheduleAutoHideControls();
  }

  private applyFullscreenState(
    targetFullscreen: boolean,
    fromRotation: boolean,
    viaGravity: boolean = false,
    landscapeInverted: boolean = false
  ): void {
    this.clearPendingFullscreenTimers();
    this.fsFloatingPanel = '';
    this.modalBlockedOrientFlip = false;
    if (this.isFullscreen === targetFullscreen) {
      return;
    }
    if (!targetFullscreen && this.fromStoryLandscapeFs) {
      this.returnToStoryFromLandscapeFs();
      return;
    }
    if (!targetFullscreen) {
      this.sessionFsOrientOverride = 'none';
    }
    if (targetFullscreen && this.videoCollapsed) {
      this.videoCollapsed = false;
      this.videoCollapsedKeepWhilePlaying = false;
    }
    if (targetFullscreen && this.subSheetOpen) {
      this.reopenSubSheetOnReturn = false;
      this.closeSubReplySheet(true);
    }
    this.panelSwiperInitIdx = this.panelTabIndexOf(this.activeTab);
    this.dualRightSwiperInitIdx = this.dualRightTabIndexOf(this.effectiveDualRightTab());
    this.settleHeroIfActiveForRotation();
    const cfg: AppSettings = PrefsStore.settings();
    const isPortFs: boolean = this.resolveEffectivePortraitFs(fromRotation, targetFullscreen);
    const preserveOrient: boolean = fromRotation && !viaGravity;

    // 手动从竖屏进入横屏全屏：先下发窗口旋转至横屏并同步隐藏状态栏，待 windowSizeChange 送达横屏尺寸的同一帧提交全屏态，避免旋转前竖屏黑屏跳变
    if (targetFullscreen && !fromRotation && !isPortFs && !(this.winWidthVp > this.winHeightVp) && SafeArea.willEnterLandscapeOnFullscreen(isPortFs)) {
      Haptics.soft();
      this.beginOrientationTransition(420);
      this.pendingEnterFsToLandscape = true;
      this.pendingManualOrient = 'landscape';
      this.autoRotateSuppressUntil = Date.now() + 900;
      this.clearHideTimer();
      this.controlsVisible = false;
      void SafeArea.setFullscreenPlayer(true, isPortFs, false, cfg.autoRotatePlayer);
      this.sessionScope.schedulePage('fs.pendingEnter', 700, () => {
        this.finishPendingEnterFullscreen();
      });
      return;
    }

    // 手动从横屏全屏退出回竖屏：先下发窗口旋回竖屏，待窗口尺寸完成竖屏切换后再展示下方详情面板，避免先弹详情页再旋转闪烁
    if (!targetFullscreen && !fromRotation && this.winWidthVp > this.winHeightVp && SafeArea.willRestorePortraitOnExitFullscreen()) {
      Haptics.soft();
      this.clearPendingExitFullscreen();
      this.beginOrientationTransition(420);
      if (!SafeArea.isCurrentMultiWindow() && !isPortFs) {
        this.gravitySuppressedTarget = 'landscape';
      } else {
        this.gravitySuppressedTarget = '';
      }
      this.pendingExitFsToPortrait = true;
      this.pendingManualOrient = 'portrait';
      this.autoRotateSuppressUntil = Date.now() + 900;
      this.screenLocked = false;
      this.clearHideTimer();
      this.controlsVisible = false;
      void SafeArea.setFullscreenPlayer(false, isPortFs, false, cfg.autoRotatePlayer);
      this.sessionScope.schedulePage('fs.pendingExit', 700, () => {
        this.finishPendingExitFullscreen();
      });
      return;
    }

    const fsAnimDur: number = HeroTransition.fullscreenDuration();
    this.beginOrientationTransition(fsAnimDur + 70);
    if (!targetFullscreen && !fromRotation && !cfg.reduceMotion) {
      this.panelFsOpacity = 0;
    }
    const commitLayout = (): void => {
      if (!targetFullscreen) {
        this.infoPanelMounted = true;
      }
      this.isFullscreen = targetFullscreen;
      this.panelFsOpacity = targetFullscreen ? 0 : 1;
      if (!targetFullscreen) {
        this.syncPanelViewportIfVisible();
      }
      this.stageW = this.effectiveStageW();
      this.stageH = this.effectiveStageH();
    };
    if (!fromRotation && !cfg.reduceMotion) {
      try {
        this.getUIContext().animateTo({
          duration: fsAnimDur,
          curve: HeroTransition.fullscreenCurveFor(),
          expectedFrameRateRange: Motion.highPriorityFrameRate()
        }, commitLayout);
      } catch (_ae) {
        commitLayout();
      }
    } else {
      commitLayout();
    }
    if (this.isFullscreen) {
      this.triggerFullscreenQualityTransition(true);
    } else {
      this.screenLocked = false;
      this.resetVideoZoom(false);
      if (fromRotation && cfg.autoRotateReturnComments && this.param.isLive !== true && this.hasPanelTab('comments')) {
        this.selectPanelTab('comments', false);
      }
      // 错峰至全屏过渡动画完全落定后再释放次要请求与直播弹幕批量刷新，消除切出瞬间丢帧
      this.schedulePostFullscreenFlush(fsAnimDur + 40);
      this.triggerFullscreenQualityTransition(false);
    }
    if (!fromRotation) {
      Haptics.soft();
      if ((!SafeArea.isLargeScreenFormFactor() || cfg.autoRotateLargeScreenFullscreen) &&
        !SafeArea.isCurrentMultiWindow() && !isPortFs) {
        // 手动进退全屏时暂缓相反方向的重力感应抢切，待手机先回正/转横后再恢复自动跟随
        this.gravitySuppressedTarget = targetFullscreen ? 'portrait' : 'landscape';
      } else {
        this.gravitySuppressedTarget = '';
      }
    } else if (viaGravity) {
      this.gravitySuppressedTarget = '';
    }
    if (!preserveOrient) {
      const willForceOrient: boolean = !SafeArea.isCurrentMultiWindow() && (
        !SafeArea.isLargeScreenFormFactor() ||
        (targetFullscreen && !isPortFs && !(this.winWidthVp > this.winHeightVp) && !SafeArea.isCurrentNearSquare())
      );
      if (willForceOrient) {
        this.pendingManualOrient = targetFullscreen ? (isPortFs ? 'portrait' : 'landscape') : 'portrait';
        this.autoRotateSuppressUntil = Date.now() + 900;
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
    this.scheduleAutoHideControls();
  }

  private toggleFullscreen(): void {
    this.applyFullscreenState(!this.isFullscreen, false);
  }

  private commitPopWithHeroPrep(hadPushInFlight: boolean, popFn: () => void): void {
    const willHeroCard: boolean = this.canHeroPopToCard();
    this.heroPopDeferTeardown = willHeroCard;
    if (this.avCtrl !== null) {
      // 一镜到底退场首帧仅 0ms 静音停播，将后台长时任务销毁延后至退场结束后的 aboutToDisappear，避免 stopBackgroundRunning 阻塞转场启动
      this.avCtrl.silenceAndPauseNow(true, true, willHeroCard);
    }
    const finishPop = (): void => {
      if (this.pageDisposed) {
        return;
      }
      if (hadPushInFlight) {
        this.sessionScope.schedulePage('hero.deferredPop', 24, () => {
          if (!this.pageDisposed) {
            popFn();
          }
        });
      } else {
        popFn();
      }
    };
    if (willHeroCard) {
      // 返回列表卡片且已有封面底图时 0ms 直接冻结表面并启动退场，免去 42ms Surface 异步回读阻塞
      if (this.resolvedStageCover() !== '' || this.audioOnlyMode || !this.firstFrameReady) {
        this.releaseHeroPopSnap();
        this.heroPopSnapOpacity = 1;
        this.heroPopFrozen = true;
        finishPop();
      } else {
        void this.prepareHeroPopVisualsAsync(false).then(() => {
          finishPop();
        });
      }
    } else {
      finishPop();
    }
  }

  private handleBackAction(): void {
    if (this.openingInAppPip || this.popCommitted || this.pendingExitFsToPortrait || this.pendingEnterFsToLandscape) {
      return;
    }
    Haptics.soft();
    const openImg: string | undefined = AppStorage.get<string>('bigImg');
    if (openImg !== undefined && openImg !== '') {
      AppStorage.setOrCreate('bigImgCloseReq', Date.now());
      return;
    }
    if (this.layoutAdjustOpen) {
      this.layoutAdjustOpen = false;
      this.scheduleAutoHideControls();
      return;
    }
    if (this.fsFloatingPanel !== '') {
      this.fsFloatingPanel = '';
      this.scheduleAutoHideControls();
      return;
    }
    if (this.isFullscreen) {
      this.toggleFullscreen();
      return;
    }
    if (this.subSheetOpen && this.closeTopOpenSheet()) {
      return;
    }
    if (this.popVideoHistory()) {
      return;
    }
    if (this.shouldAutoOpenInAppMiniWindow()) {
      void this.openInAppMiniWindow(true);
      return;
    }
    const hadPushInFlight: boolean = this.heroPushRunning;
    if (hadPushInFlight) {
      this.finishActiveHeroPushIfAny();
    }
    this.popCommitted = true;
    this.pageActive = false;
    SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    if (this.avCtrl !== null) {
      void this.avCtrl.teardownStandbyPiP();
    }
    this.commitPopWithHeroPrep(hadPushInFlight, () => {
      this.stack.pop();
    });
  }

  private handleBackHomeAction(): void {
    if (this.openingInAppPip || this.popCommitted || this.pendingExitFsToPortrait) {
      return;
    }
    Haptics.soft();
    const openImg: string | undefined = AppStorage.get<string>('bigImg');
    if (openImg !== undefined && openImg !== '') {
      AppStorage.setOrCreate('bigImgCloseReq', Date.now());
      return;
    }
    if (this.layoutAdjustOpen) {
      this.layoutAdjustOpen = false;
      this.scheduleAutoHideControls();
      return;
    }
    if (this.fsFloatingPanel !== '') {
      this.fsFloatingPanel = '';
      this.scheduleAutoHideControls();
      return;
    }
    if (this.isFullscreen) {
      this.toggleFullscreen();
      return;
    }
    const stackCount: number = this.stack.size();
    const prevShellTab: number = AppStorage.get<number>('shellTab') ?? 0;
    const needClearStack: boolean = stackCount > 1;
    if (this.shouldAutoOpenInAppMiniWindow()) {
      AppStorage.setOrCreate('shellTab', 0);
      AppStorage.setOrCreate('dockHidden', false);
      void this.openInAppMiniWindow(true, '', needClearStack);
      return;
    }
    const hadPushInFlight: boolean = this.heroPushRunning;
    if (hadPushInFlight) {
      this.finishActiveHeroPushIfAny();
    }
    this.videoHistoryStack = [];
    this.videoHistoryDepth = 0;
    this.popCommitted = true;
    this.pageActive = false;
    if (this.avCtrl !== null) {
      void this.avCtrl.teardownStandbyPiP();
    }
    if (needClearStack || prevShellTab !== 0) {
      this.switchedInPlace = true;
    }
    AppStorage.setOrCreate('shellTab', 0);
    AppStorage.setOrCreate('dockHidden', false);
    this.commitPopWithHeroPrep(hadPushInFlight, () => {
      if (this.stack.size() > 1) {
        this.stack.clear(true);
      } else {
        this.stack.pop();
      }
    });
  }

  private bindAvPipStateListener(): void {
    if (this.avCtrl === null) {
      return;
    }
    this.avCtrl.setPipStateListener((active: boolean, _reason: string) => {
      if (this.pageDisposed) {
        return;
      }
      this.enteringPip = active;
      if (active) {
        SafeArea.stopGravityRotationWatch(this.playerOrientToken);
      } else {
        SafeArea.syncWindowBackground(this.isFullscreen ? '#000000' : this.playerPanelSurfaceBg(), false);
        const pipSettled: boolean = this.avCtrl === null || (!this.avCtrl.isPipActive() && !this.avCtrl.isPipRestoring());
        if (pipSettled) {
          SafeArea.scheduleSettledInsetsRefresh();
          if (this.pageActive && !this.appBackgrounded && !this.popCommitted) {
            this.syncGravitySensorWatch();
            this.syncAutoSystemPiP();
          }
        }
      }
    });
  }

  private shouldArmAutoSystemPiP(): boolean {
    const cfg: AppSettings = PrefsStore.settings();
    return cfg.autoSystemPipOnBackground &&
      this.pageActive &&
      !this.pageDisposed &&
      !this.popCommitted &&
      !this.openingInAppPip &&
      !this.audioOnlyMode &&
      !this.vrModeActive &&
      this.colorHost.isDirect() &&
      this.avCtrl !== null &&
      this.surfaceId !== '' &&
      this.isPlaying;
  }

  private syncAutoSystemPiP(): void {
    if (this.avCtrl === null) {
      return;
    }
    const enable: boolean = this.shouldArmAutoSystemPiP();
    if (enable && (this.avCtrl.isPipActive() || this.avCtrl.isPipRestoring())) {
      return;
    }
    if (enable && this.isFullscreenTransitionBusy()) {
      this.deferredPipSyncAfterTransition = true;
      return;
    }
    this.deferredPipSyncAfterTransition = false;
    void this.avCtrl.setAutoPiPEnabled(enable, enable ? this.xController : null, 'balabala_nav_root');
  }

  private toggleAutoSystemPipSetting(): void {
    Haptics.tick();
    const cfg: AppSettings = PrefsStore.settings();
    cfg.autoSystemPipOnBackground = !cfg.autoSystemPipOnBackground;
    this.autoSystemPipEnabled = cfg.autoSystemPipOnBackground;
    PrefsStore.saveSettings(cfg);
    if (!cfg.autoSystemPipOnBackground) {
      AvPlayerController.disarmAnyAutoPiPNow();
    }
    this.syncAutoSystemPiP();
    Toast.playerInfo(cfg.autoSystemPipOnBackground
      ? '已开启退后台自动系统画中画（需系统智慧多窗允许）'
      : '已关闭退后台自动系统画中画');
  }

  private triggerPiP(): void {
    Haptics.tap();
    if (this.avCtrl === null) {
      return;
    }
    if (this.vrModeActive || !this.colorHost.isDirect()) {
      const msg: string = this.vrModeActive ? '全景视频暂不支持系统画中画，已切入应用内小窗' : '当前全彩增强暂不支持系统画中画，已切入应用内小窗';
      if (PrefsStore.settings().inAppPipEnabled && this.canOpenInAppMiniWindow()) {
        void this.openInAppMiniWindow(false, msg);
      } else {
        Toast.info(this.vrModeActive ? '全景模式暂不支持系统画中画，可先退出全景或使用应用内小窗' : 'VPE 全彩增强暂不支持系统画中画，可改用系统 AI-HDR 或使用应用内小窗');
      }
      return;
    }
    this.enteringPip = true;
    this.unmountVolPanel();
    SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    void this.avCtrl.startPiP(this.xController, 'balabala_nav_root').then((ok: boolean) => {
      if (this.pageDisposed) {
        return;
      }
      if (!ok) {
        this.enteringPip = false;
        this.scheduleVolPanelWarmup(220);
        SafeArea.syncWindowBackground(this.isFullscreen ? '#000000' : this.playerPanelSurfaceBg(), false);
        if (PrefsStore.settings().inAppPipEnabled && this.canOpenInAppMiniWindow()) {
          void this.openInAppMiniWindow(false, '当前窗口暂不支持系统画中画，已切入应用内小窗');
        } else {
          this.syncGravitySensorWatch();
          Toast.info('当前设备或窗口模式暂不支持系统画中画');
        }
      }
    });
  }

  private hasCustomAiApi(): boolean {
    const cfg: AppSettings = PrefsStore.settings();
    return this.playbackRev >= 0 &&
      cfg.aiApiKey.trim() !== '' &&
      cfg.aiBaseUrl.trim() !== '' &&
      cfg.aiModel.trim() !== '';
  }

  private isAiSummaryEnabled(): boolean {
    return this.playbackRev >= 0 && PrefsStore.settings().aiSummaryOn;
  }

  private isAiPreferOfficial(): boolean {
    return this.playbackRev >= 0 && PrefsStore.settings().aiPreferOfficial;
  }

  private currentAiModelName(): string {
    if (this.playbackRev < 0) {
      return '';
    }
    return PrefsStore.settings().aiModel.trim();
  }

  private isSubtitleAllowedForAi(): boolean {
    if (this.subtitleOn) {
      return true;
    }
    return this.playbackRev >= 0 && PrefsStore.settings().asrAlwaysForAi;
  }

  private isAsrEnabled(): boolean {
    if (this.playbackRev < 0) {
      return false;
    }
    return PrefsStore.settings().asrEnabled;
  }

  private isAsrConfigured(): boolean {
    if (this.playbackRev < 0) {
      return false;
    }
    return AiClientApi.hasAsrConfig(PrefsStore.settings());
  }

  private isAsrKeyMissing(): boolean {
    if (this.playbackRev < 0) {
      return false;
    }
    const cfg: AppSettings = PrefsStore.settings();
    return cfg.asrEnabled && AiClientApi.effectiveAsrApiKey(cfg) === '';
  }

  private isAsrAvailableForAi(): boolean {
    if (this.playbackRev < 0) {
      return false;
    }
    const cfg: AppSettings = PrefsStore.settings();
    return cfg.aiSummaryOn && AiClientApi.hasAsrConfig(cfg) && (this.subtitleOn || cfg.asrAlwaysForAi);
  }

  private effectiveAiSubtitleCues(): SubtitleCue[] {
    if (this.aiContextCues.length > 0) {
      return this.aiContextCues;
    }
    if (this.subtitleOn && this.subtitleCues.length > 0) {
      return this.subtitleCues;
    }
    return [];
  }

  private switchAiSubMode(id: string): void {
    this.aiSubMode = id;
    const official: SubtitleTrackMeta[] = this.officialSubtitleTracks();
    if (id === 'chat' && this.aiContextCues.length === 0 && official.length > 0) {
      void this.preloadOfficialAiSubtitleIfAllowed(official, this.currentCid);
    }
  }

  private async resolveAsrAudioCandidates(
    reqBvid: string,
    reqCid: number,
    isStale: () => boolean
  ): Promise<AsrAudioSourceCandidate[]> {
    let audioCands: AsrAudioSourceCandidate[] = playerPickAsrAudioCandidates(this.streamBundle);
    if (audioCands.length === 0 && reqCid > 0) {
      const isBgm: boolean = (this.detail !== null && this.detail.isBangumi === true) || this.param.isBangumi === true;
      const fetchedBundle: PlayStreamBundle | null = (isBgm && this.currentEpId > 0)
        ? await BiliVideoApi.fetchBangumiPlayUrl(this.currentEpId, reqCid, 32)
        : await BiliVideoApi.fetchPlayUrl(reqBvid, reqCid, 32);
      if (isStale()) {
        return [];
      }
      audioCands = playerPickAsrAudioCandidates(fetchedBundle);
    }
    return audioCands;
  }

  private mountAsrCuesAsPrimarySubtitle(
    cues: SubtitleCue[],
    fromCache: boolean,
    truncated: boolean,
    estimatedTs: boolean,
    mountOnScreen: boolean
  ): void {
    this.asrSubtitleCues = cues;
    this.asrSubtitleTruncated = truncated;
    this.asrSubtitleEstimatedTs = estimatedTs;
    this.aiContextCues = cues;
    this.aiContextSource = 'asr';
    const trackIdx: number = this.upsertAsrVirtualTrack(fromCache);
    if (mountOnScreen) {
      this.userPickedSubtitleManually = true;
      this.subtitleOn = true;
      this.activeSubIdx = trackIdx;
      if (this.secondarySubIdx === trackIdx) {
        this.secondarySubIdx = -1;
        this.secondarySubtitleCues = [];
        this.activeSecondarySubText = '';
      }
      this.subtitleCues = cues;
      this.syncSubtitleAtMs(this.currentMs);
    }
  }

  /**
   * 手动调用自备语音转写 API（绕过官方字幕短路，兜底官方字幕缺失或识别错误）：
   * - 结果自动写入磁盘缓存（LRU 50 条）并注入虚拟轨 `asr_local`，同时回填 AI 问答上下文；
   * - 同视频并发请求自动去重，跨视频/切 P 通过 `videoSessionSeq` 防串台。
   */
  private async triggerManualAsrSubtitle(
    forceRefresh: boolean = false,
    mountOnScreen: boolean = true
  ): Promise<SubtitleCue[]> {
    if (this.param.isLive === true) {
      return [];
    }
    const reqBvid: string = this.currentBvid;
    const reqCid: number = this.currentCid;
    const reqSession: number = this.videoSessionSeq;
    if (reqBvid === '' || reqCid <= 0) {
      Toast.info('视频流尚未就绪，请稍后再试');
      return [];
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.asrEnabled || !AiClientApi.hasAsrConfig(cfg)) {
      Toast.info('请先在「设置 / AI 总结与语音转写」开启并配置转写接口');
      this.openAsrSettingsFromPlayer();
      return [];
    }

    if (!forceRefresh) {
      if (this.asrSubtitleCues.length > 0) {
        this.mountAsrCuesAsPrimarySubtitle(
          this.asrSubtitleCues,
          true,
          this.asrSubtitleTruncated,
          this.asrSubtitleEstimatedTs,
          mountOnScreen
        );
        Toast.ok(this.asrSubtitleEstimatedTs
          ? ('已切换至缓存转写字幕（' + this.asrSubtitleCues.length + ' 段，时间轴按语速估算）')
          : ('已切换至缓存转写字幕（' + this.asrSubtitleCues.length + ' 段）'));
        return this.asrSubtitleCues;
      }
      const cached: AsrCachedSubtitleRecord | null = AiClientApi.loadAsrSubtitleCache(reqBvid, reqCid);
      if (cached !== null && cached.cues.length > 0) {
        this.mountAsrCuesAsPrimarySubtitle(
          cached.cues,
          true,
          cached.truncated,
          cached.estimatedTimestamps,
          mountOnScreen
        );
        Toast.ok(cached.estimatedTimestamps
          ? ('已载入本地转写缓存（' + cached.cues.length + ' 段，时间轴按语速估算）')
          : ('已载入本地转写缓存（' + cached.cues.length + ' 段）'));
        return cached.cues;
      }
    }

    const taskKey: string = reqBvid + '_' + String(reqCid);
    if (this.asrManualInFlight !== null && this.asrManualTaskKey === taskKey) {
      Toast.info('语音转写进行中，请稍候...');
      return await this.asrManualInFlight;
    }

    const isStale = (): boolean =>
      this.pageDisposed || reqSession !== this.videoSessionSeq || reqCid !== this.currentCid || reqBvid !== this.currentBvid;

    const runner = async (): Promise<SubtitleCue[]> => {
      this.aiAsrLoading = true;
      this.aiAsrError = '';
      this.aiAsrHint = '正在准备音频流...';
      Toast.info('正在调用自备语音转写接口...');
      try {
        const audioCands: AsrAudioSourceCandidate[] = await this.resolveAsrAudioCandidates(reqBvid, reqCid, isStale);
        if (isStale()) {
          return [];
        }
        const durSec: number = this.durationMs > 0
          ? Math.round(this.durationMs / 1000)
          : (this.detail !== null && this.detail.duration > 0 ? this.detail.duration : 0);
        const asrRes: AsrTranscribeResult = await AiClientApi.transcribeVideoAudio(
          cfg,
          [],
          durSec,
          (stageHint: string) => {
            if (!isStale()) {
              this.aiAsrHint = stageHint;
            }
          },
          true,
          audioCands
        );
        if (isStale()) {
          return [];
        }
        if (asrRes.ok && asrRes.cues.length > 0) {
          const truncated: boolean = asrRes.truncated === true;
          const estimatedTs: boolean = asrRes.estimatedTimestamps === true;
          AiClientApi.saveAsrSubtitleCache({
            bvid: reqBvid,
            cid: reqCid,
            model: cfg.asrModel.trim(),
            updatedAt: Date.now(),
            truncated: truncated,
            estimatedTimestamps: estimatedTs,
            cues: asrRes.cues
          });
          this.mountAsrCuesAsPrimarySubtitle(asrRes.cues, false, truncated, estimatedTs, mountOnScreen);
          this.aiAsrError = '';
          Haptics.success();
          Toast.ok(formatAsrCompleteToast(
            asrRes.cues.length,
            truncated,
            estimatedTs,
            asrRes.limitMb ?? 50,
            mountOnScreen,
            asrRes.compressedTo64k === true
          ));
          return asrRes.cues;
        }
        this.aiAsrError = asrRes.error;
        if (asrRes.error !== '') {
          DiagLog.record('AI', 'Manual ASR failed bvid=' + reqBvid + ' err=' + asrRes.error);
        }
        Haptics.warn();
        Toast.err(asrRes.error !== '' ? asrRes.error : '语音转写失败');
        return [];
      } finally {
        if (!isStale()) {
          this.aiAsrLoading = false;
          this.aiAsrHint = '';
        }
      }
    };

    this.asrManualTaskKey = taskKey;
    const task: Promise<SubtitleCue[]> = runner();
    this.asrManualInFlight = task;
    try {
      return await task;
    } finally {
      if (this.asrManualInFlight === task) {
        this.asrManualInFlight = null;
      }
    }
  }

  /**
   * 统一获取供 AI 总结与 AI 字幕问答使用的视频文稿（与画面是否显示字幕解耦）：
   * 1) 优先复用当前视频已缓存的字幕/转写文稿；
   * 2) 当画面字幕已关闭但开启了「未开启画面字幕时仍供 AI 使用」时，仍后台静默读取官方 CC/AI 字幕；
   * 3) 若视频无官方字幕且开启了「无字幕语音转写」，自动拉取低码率音频流调用转写模型生成时间轴文稿。
   */
  private async resolveAiTranscriptCues(
    reqBvid: string,
    reqCid: number,
    reqSession: number,
    onHint?: (hint: string) => void
  ): Promise<SubtitleCue[]> {
    const taskKey: string = reqBvid + '_' + String(reqCid);
    if (this.aiContextCues.length > 0 && reqCid === this.currentCid && reqBvid === this.currentBvid) {
      return this.aiContextCues;
    }
    if (this.aiTranscriptInFlight !== null && this.aiTranscriptTaskKey === taskKey) {
      return await this.aiTranscriptInFlight;
    }

    const runner = async (): Promise<SubtitleCue[]> => {
      const cfg: AppSettings = PrefsStore.settings();
      const canUseHidden: boolean = this.subtitleOn || cfg.asrAlwaysForAi;
      if (!canUseHidden) {
        return [];
      }
      const isStale = (): boolean =>
        this.pageDisposed || reqSession !== this.videoSessionSeq || reqCid !== this.currentCid || reqBvid !== this.currentBvid;

      if (this.subtitleOn && this.subtitleCues.length > 0) {
        const activeIsAsr: boolean = this.activeSubIdx >= 0 && this.activeSubIdx < this.subtitleTracks.length &&
          this.subtitleTracks[this.activeSubIdx].id === ASR_LOCAL_TRACK_ID;
        this.aiContextCues = this.subtitleCues;
        this.aiContextSource = activeIsAsr ? 'asr' : 'official';
        return this.subtitleCues;
      }

      // 1) 静默拉取官方 CC / AI 字幕（不开启画面字幕渲染，避免与视频内嵌字幕重叠）
      let officialCues: SubtitleCue[] = [];
      const officialTracks: SubtitleTrackMeta[] = this.officialSubtitleTracks();
      if (officialTracks.length > 0) {
        const zhIdx: number = BiliVideoApi.pickChineseSubtitleIndex(officialTracks);
        const pickIdx: number = zhIdx >= 0 ? zhIdx : 0;
        officialCues = await BiliVideoApi.fetchSubtitleCuesByUrl(officialTracks[pickIdx].url);
      } else {
        officialCues = await AiClientApi.fetchBiliSubtitles(reqBvid, reqCid);
      }
      if (isStale()) {
        return [];
      }
      if (officialCues.length > 0) {
        this.aiContextCues = officialCues;
        this.aiContextSource = 'official';
        return officialCues;
      }

      // 2) 无官方字幕时，优先命中本地语音转写缓存，再按用户配置调用无字幕语音转写兜底
      if (this.asrSubtitleCues.length > 0) {
        this.aiContextCues = this.asrSubtitleCues;
        this.aiContextSource = 'asr';
        return this.asrSubtitleCues;
      }
      const cachedAsr: AsrCachedSubtitleRecord | null = AiClientApi.loadAsrSubtitleCache(reqBvid, reqCid);
      if (cachedAsr !== null && cachedAsr.cues.length > 0) {
        this.asrSubtitleCues = cachedAsr.cues;
        this.asrSubtitleTruncated = cachedAsr.truncated;
        this.asrSubtitleEstimatedTs = cachedAsr.estimatedTimestamps;
        this.upsertAsrVirtualTrack(true);
        this.aiContextCues = cachedAsr.cues;
        this.aiContextSource = 'asr';
        return cachedAsr.cues;
      }
      if (!cfg.aiSummaryOn || !AiClientApi.hasAsrConfig(cfg)) {
        return [];
      }
      this.aiAsrLoading = true;
      this.aiAsrError = '';
      this.aiAsrHint = '暂无官方字幕，正在准备音频流...';
      if (onHint !== undefined) {
        onHint(this.aiAsrHint);
      }

      try {
        const audioCands: AsrAudioSourceCandidate[] = await this.resolveAsrAudioCandidates(reqBvid, reqCid, isStale);
        if (isStale()) {
          return [];
        }
        const durSec: number = this.durationMs > 0
          ? Math.round(this.durationMs / 1000)
          : (this.detail !== null && this.detail.duration > 0 ? this.detail.duration : 0);
        const asrRes: AsrTranscribeResult = await AiClientApi.transcribeVideoAudio(
          cfg,
          [],
          durSec,
          (stageHint: string) => {
            if (!isStale()) {
              this.aiAsrHint = stageHint;
              if (onHint !== undefined) {
                onHint(stageHint);
              }
            }
          },
          false,
          audioCands
        );
        if (isStale()) {
          return [];
        }
        if (asrRes.ok && asrRes.cues.length > 0) {
          const truncated: boolean = asrRes.truncated === true;
          const estimatedTs: boolean = asrRes.estimatedTimestamps === true;
          AiClientApi.saveAsrSubtitleCache({
            bvid: reqBvid,
            cid: reqCid,
            model: cfg.asrModel.trim(),
            updatedAt: Date.now(),
            truncated: truncated,
            estimatedTimestamps: estimatedTs,
            cues: asrRes.cues
          });
          this.asrSubtitleCues = asrRes.cues;
          this.asrSubtitleTruncated = truncated;
          this.asrSubtitleEstimatedTs = estimatedTs;
          this.upsertAsrVirtualTrack(false);
          this.aiContextCues = asrRes.cues;
          this.aiContextSource = 'asr';
          this.aiAsrError = '';
          return asrRes.cues;
        }
        this.aiAsrError = asrRes.error;
        if (asrRes.error !== '') {
          DiagLog.record('AI', 'ASR fallback failed bvid=' + reqBvid + ' err=' + asrRes.error);
        }
        return [];
      } finally {
        if (!isStale()) {
          this.aiAsrLoading = false;
          this.aiAsrHint = '';
        }
      }
    };

    this.aiTranscriptTaskKey = taskKey;
    const task: Promise<SubtitleCue[]> = runner();
    this.aiTranscriptInFlight = task;
    try {
      return await task;
    } finally {
      if (this.aiTranscriptInFlight === task) {
        this.aiTranscriptInFlight = null;
      }
    }
  }

  private maybeAutoLoadAiSummary(): void {
    if (this.aiSubMode !== 'summary' || this.aiSummary !== null || this.aiLoading || this.aiError !== '' || this.currentBvid === '') {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.aiSummaryOn || !cfg.aiAutoGenerate) {
      return;
    }
    void this.loadAiSummary(false);
  }

  private async loadAiSummary(forceCustom: boolean = false): Promise<void> {
    if (this.aiLoading || this.currentBvid === '') {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.aiSummaryOn) {
      this.aiError = 'AI 总结已在设置中关闭，前往「设置 / AI 总结」即可重新开启';
      return;
    }
    const reqId: number = ++this.aiSummaryReqSeq;
    const reqSession: number = this.videoSessionSeq;
    const reqBvid: string = this.currentBvid;
    const reqCid: number = this.currentCid;
    this.aiLoading = true;
    this.aiError = '';
    const d: VideoDetailModel | null = this.detail;
    const title: string = d !== null ? d.title : this.param.title;
    const desc: string = d !== null ? d.desc : '';
    const cover: string = d !== null ? d.cover : this.param.cover;
    const upMid: number = d !== null && d.ownerMid > 0 ? d.ownerMid : this.param.ownerMid;
    const hasCustomApi: boolean =
      cfg.aiApiKey.trim() !== '' && cfg.aiBaseUrl.trim() !== '' && cfg.aiModel.trim() !== '';
    let res: AiSummaryItem | null = null;
    let officialMiss: boolean = false;
    let customFailed: boolean = false;

    const isStale = (): boolean =>
      this.pageDisposed || reqSession !== this.videoSessionSeq || reqBvid !== this.currentBvid || reqId !== this.aiSummaryReqSeq;

    if (forceCustom && hasCustomApi) {
      // 用户主动点击「改用 API」：跳过官方总结，直接调用自配模型（支持无官方字幕语音转写兜底）
      this.aiLoadingHint = '正在读取字幕或语音转写文稿...';
      const cues: SubtitleCue[] = await this.resolveAiTranscriptCues(reqBvid, reqCid, reqSession, (h: string) => {
        if (!isStale()) {
          this.aiLoadingHint = h;
        }
      });
      if (!isStale()) {
        if (this.aiContextCues.length === 0 && cues.length > 0) {
          this.aiContextCues = cues;
        }
        this.aiLoadingHint = this.aiContextSource === 'asr'
          ? '语音转写完成，正在调用自定义模型生成总结...'
          : '正在调用自定义模型生成总结...';
        res = await AiClientApi.generateCustomSummary(
          cfg,
          reqBvid,
          title,
          desc,
          cover,
          cues,
          this.aiContextSource !== '' ? this.aiContextSource : 'official'
        );
        if (res === null) {
          customFailed = true;
        }
      }
    } else if (cfg.aiPreferOfficial || !hasCustomApi) {
      // 默认策略：有 B 站官方 AI 总结时免费直取官方，无官方总结时再调用自定义模型 API（含无字幕语音转写兜底）
      this.aiLoadingHint = '正在获取 B 站官方 AI 总结...';
      res = await BiliVideoApi.fetchBiliAiSummary(reqBvid, reqCid, upMid, title, cover);
      if (res === null && !isStale()) {
        officialMiss = true;
        if (hasCustomApi) {
          this.aiLoadingHint = '暂无官方总结，正在获取字幕或语音转写...';
          const cues: SubtitleCue[] = await this.resolveAiTranscriptCues(reqBvid, reqCid, reqSession, (h: string) => {
            if (!isStale()) {
              this.aiLoadingHint = h;
            }
          });
          if (!isStale()) {
            if (this.aiContextCues.length === 0 && cues.length > 0) {
              this.aiContextCues = cues;
            }
            this.aiLoadingHint = this.aiContextSource === 'asr'
              ? '语音转写完成，正在调用自定义 API 生成总结...'
              : '暂无官方总结，正在调用自定义 API 生成...';
            res = await AiClientApi.generateCustomSummary(
              cfg,
              reqBvid,
              title,
              desc,
              cover,
              cues,
              this.aiContextSource !== '' ? this.aiContextSource : 'official'
            );
            if (res === null) {
              customFailed = true;
            }
          }
        }
      }
    } else {
      // 用户关闭「优先使用 B 站官方总结」：优先调用自配模型（含语音转写兜底），失败再回退 B 站官方总结
      this.aiLoadingHint = '正在读取字幕或语音转写文稿...';
      const cues: SubtitleCue[] = await this.resolveAiTranscriptCues(reqBvid, reqCid, reqSession, (h: string) => {
        if (!isStale()) {
          this.aiLoadingHint = h;
        }
      });
      if (!isStale()) {
        if (this.aiContextCues.length === 0 && cues.length > 0) {
          this.aiContextCues = cues;
        }
        this.aiLoadingHint = this.aiContextSource === 'asr'
          ? '语音转写完成，正在调用自定义模型生成总结...'
          : '正在调用自定义模型生成总结...';
        res = await AiClientApi.generateCustomSummary(
          cfg,
          reqBvid,
          title,
          desc,
          cover,
          cues,
          this.aiContextSource !== '' ? this.aiContextSource : 'official'
        );
        if (res === null && !isStale()) {
          customFailed = true;
          this.aiLoadingHint = '自定义模型未返回，正在尝试 B 站官方总结...';
          res = await BiliVideoApi.fetchBiliAiSummary(reqBvid, reqCid, upMid, title, cover);
          if (res === null) {
            officialMiss = true;
          }
        }
      }
    }

    if (isStale()) {
      if (reqId === this.aiSummaryReqSeq) {
        this.aiLoading = false;
        this.aiLoadingHint = '';
      }
      return;
    }

    this.aiLoading = false;
    this.aiLoadingHint = '';
    if (res !== null) {
      const safeRes: AiSummaryItem = normalizeAiSummaryItem(res);
      this.aiSummary = safeRes;
      PrefsStore.saveAiSummary(safeRes);
      Haptics.success();
    } else if (forceCustom && customFailed && this.aiSummary !== null) {
      Haptics.warn();
      Toast.err('自定义 AI 模型调用失败，已保留原官方总结');
    } else {
      if (hasCustomApi) {
        this.aiError = officialMiss
          ? '该视频暂无 B 站官方 AI 总结，且自定义模型调用失败或无返回，请前往「设置 / AI 总结」检查接口与密钥'
          : '自定义 AI 模型调用失败或无返回，请前往「设置 / AI 总结」检查接口与密钥';
      } else {
        this.aiError = '该视频暂无 B 站官方 AI 总结；可在「设置 / AI 总结」填入 DeepSeek / 百炼 / 硅基流动等密钥解锁全视频总结';
      }
    }
  }

  private openDownloadSheet(): void {
    if (this.currentBvid === '' && this.currentEpId <= 0) {
      return;
    }
    if (this.currentCid <= 0 && !this.hasMultiParts() && !this.hasSeasonEpisodes()) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    Haptics.tap();
    this.cacheFolders = PrefsStore.loadCacheFolders();
    if (this.downloadFolderId !== '') {
      let exists: boolean = false;
      for (let i = 0; i < this.cacheFolders.length; i++) {
        if (this.cacheFolders[i].id === this.downloadFolderId) {
          exists = true;
          break;
        }
      }
      if (!exists) {
        this.downloadFolderId = '';
      }
    }
    this.newCacheFolderDraft = '';
    this.downloadQn = cfg.defaultCacheQuality > 0 ? cfg.defaultCacheQuality : Math.min(80, this.currentQuality);
    if (this.downloadQn !== 80 && this.downloadQn !== 64 && this.downloadQn !== 32 && this.downloadQn !== 16) {
      this.downloadQn = 80;
    }
    this.downloadSheetOpen = true;
  }

  private resolveDownloadFolderName(folderId: string): string {
    if (folderId === '') {
      return '默认未归档';
    }
    for (let i = 0; i < this.cacheFolders.length; i++) {
      if (this.cacheFolders[i].id === folderId) {
        return this.cacheFolders[i].name;
      }
    }
    return '默认未归档';
  }

  private resolvedDownloadQn(): number {
    if (this.downloadQn > 0) {
      return this.downloadQn;
    }
    const cfg: AppSettings = PrefsStore.settings();
    return cfg.defaultCacheQuality > 0 ? cfg.defaultCacheQuality : Math.min(80, this.currentQuality);
  }

  private buildPartDownloadReq(pt: VideoPagePart, idx: number): OfflineDownloadRequest {
    const d: VideoDetailModel | null = this.detail;
    const mainTitle: string = (d !== null && d.title !== '' ? d.title : this.param.title).trim();
    const pageNo: number = pt.page > 0 ? pt.page : (idx + 1);
    const rawPart: string = pt.part.trim() !== '' ? pt.part.trim() : ('第 ' + String(pageNo) + ' P');
    const partLabel: string = 'P' + String(pageNo) + ' · ' + rawPart;
    const isCur: boolean = pt.cid === this.currentCid;
    const folderId: string = this.downloadFolderId;
    const coverUrl: string = (pt.firstFrame ?? '') !== ''
      ? (pt.firstFrame ?? '')
      : (d !== null ? d.cover : this.param.cover);
    return {
      bvid: this.currentBvid,
      cid: pt.cid,
      epId: 0,
      qn: this.resolvedDownloadQn(),
      title: mainTitle !== '' ? (partLabel + ' - ' + mainTitle) : partLabel,
      partTitle: partLabel,
      partIndex: pageNo,
      groupKey: 'bvid:' + this.currentBvid,
      groupTitle: mainTitle !== '' ? mainTitle : this.currentBvid,
      cover: coverUrl,
      ownerName: d !== null ? d.ownerName : this.param.ownerName,
      durationSec: pt.duration > 0 ? pt.duration : (isCur ? Math.floor(this.durationMs / 1000) : 0),
      folderId: folderId,
      folderName: this.resolveDownloadFolderName(folderId),
      fallbackDurlUrl: (isCur && this.streamBundle !== null) ? this.streamBundle.durlFallbackUrl : '',
      subtitleCuesJson: (isCur && this.subtitleCues.length > 0) ? JSON.stringify(this.subtitleCues) : ''
    };
  }

  private buildSeasonEpDownloadReq(ep: VideoSeasonEpisode, idx: number): OfflineDownloadRequest {
    const d: VideoDetailModel | null = this.detail;
    const sId: number = d !== null ? (d.seasonId ?? 0) : 0;
    const effTitle: string = this.effectiveSeasonTitle().trim();
    const sTitle: string = effTitle !== ''
      ? effTitle
      : (d !== null && d.title !== '' ? d.title : '视频合集');
    const epLabel: string = ep.title.trim() !== '' ? ep.title.trim() : ('第 ' + String(idx + 1) + ' 集');
    const isCur: boolean = this.isCurrentSeasonEpisode(ep);
    const folderId: string = this.downloadFolderId;
    const coverUrl: string = ep.cover !== '' ? ep.cover : (d !== null ? d.cover : this.param.cover);
    const groupKey: string = sId > 0
      ? ('season:' + String(sId))
      : (this.matchedSeriesCollection !== null
        ? ('series:' + String(this.matchedSeriesCollection.id))
        : ('season_title:' + sTitle));
    return {
      bvid: ep.bvid,
      cid: ep.cid,
      epId: ep.epId ?? 0,
      qn: this.resolvedDownloadQn(),
      title: epLabel,
      partTitle: epLabel,
      partIndex: idx + 1,
      groupKey: groupKey,
      groupTitle: sTitle,
      cover: coverUrl,
      ownerName: d !== null ? d.ownerName : this.param.ownerName,
      durationSec: ep.duration > 0 ? ep.duration : (isCur ? Math.floor(this.durationMs / 1000) : 0),
      folderId: folderId,
      folderName: this.resolveDownloadFolderName(folderId),
      fallbackDurlUrl: (isCur && this.streamBundle !== null) ? this.streamBundle.durlFallbackUrl : '',
      subtitleCuesJson: (isCur && this.subtitleCues.length > 0) ? JSON.stringify(this.subtitleCues) : ''
    };
  }

  private buildCurrentDownloadReq(): OfflineDownloadRequest {
    if (this.hasMultiParts() && this.detail !== null) {
      const idx: number = this.currentPartIndex();
      if (idx >= 0 && idx < this.detail.pages.length) {
        return this.buildPartDownloadReq(this.detail.pages[idx], idx);
      }
    }
    const dlSeasonEps: VideoSeasonEpisode[] = this.effectiveSeasonEpisodes();
    if (dlSeasonEps.length > 1) {
      const idx: number = this.currentSeasonEpisodeIndex();
      if (idx >= 0 && idx < dlSeasonEps.length) {
        return this.buildSeasonEpDownloadReq(dlSeasonEps[idx], idx);
      }
    }
    const d: VideoDetailModel | null = this.detail;
    const mainTitle: string = (d !== null && d.title !== '' ? d.title : this.param.title).trim();
    const folderId: string = this.downloadFolderId;
    return {
      bvid: this.currentBvid,
      cid: this.currentCid,
      epId: this.currentEpId,
      qn: this.resolvedDownloadQn(),
      title: mainTitle !== '' ? mainTitle : this.currentBvid,
      partTitle: '',
      partIndex: 1,
      groupKey: '',
      groupTitle: '',
      cover: d !== null ? d.cover : this.param.cover,
      ownerName: d !== null ? d.ownerName : this.param.ownerName,
      durationSec: Math.floor(this.durationMs / 1000),
      folderId: folderId,
      folderName: this.resolveDownloadFolderName(folderId),
      fallbackDurlUrl: this.streamBundle !== null ? this.streamBundle.durlFallbackUrl : '',
      subtitleCuesJson: this.subtitleCues.length > 0 ? JSON.stringify(this.subtitleCues) : ''
    };
  }

  private currentDownloadGroupKey(): string {
    if (this.hasMultiParts() && this.currentBvid !== '') {
      return 'bvid:' + this.currentBvid;
    }
    if (this.hasSeasonEpisodes() && this.detail !== null) {
      const sId: number = this.detail.seasonId ?? 0;
      if (sId > 0) {
        return 'season:' + String(sId);
      }
      if (this.matchedSeriesCollection !== null) {
        return 'series:' + String(this.matchedSeriesCollection.id);
      }
      const sTitle: string = this.effectiveSeasonTitle().trim();
      if (sTitle !== '') {
        return 'season_title:' + sTitle;
      }
    }
    return '';
  }

  private openOfflineCacheManager(): void {
    this.downloadSheetOpen = false;
    if (this.isFullscreen) {
      this.isFullscreen = false;
      this.infoPanelMounted = true;
      this.panelFsOpacity = 1;
      void SafeArea.setFullscreenPlayer(false, false, false, true);
    }
    const routeParam: OfflineHubRouteParam = {
      focusGroupKey: this.currentDownloadGroupKey(),
      focusBvid: this.currentBvid
    };
    this.stack.pushPathByName('hub_offline', routeParam);
  }

  private sanitizeMp4FileName(): string {
    const rawTitle: string = (this.detail !== null && this.detail.title !== '' ? this.detail.title : this.param.title).trim();
    const cleaned: string = rawTitle.replace(/[\\/:*?"<>|\r\n\t]/g, '_').replace(/\s+/g, ' ').trim();
    const base: string = cleaned !== '' ? cleaned.slice(0, 56) : this.currentBvid;
    return base + '_' + this.currentBvid + '.mp4';
  }

  private async downloadToSystemFolder(): Promise<void> {
    if (this.cachingOffline || this.currentBvid === '' || this.currentCid <= 0) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.wifiOnlyDownload && NetUtil.isCellular()) {
      Haptics.warn();
      Toast.err('当前已开启「仅 Wi-Fi 下载」，请连接 Wi-Fi 后下载');
      return;
    }
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return;
    }
    this.downloadSheetOpen = false;
    const qn: number = this.downloadQn;
    const bvid: string = this.currentBvid;
    const cid: number = this.currentCid;
    const epId: number = this.currentEpId;
    const fallbackUrl: string = this.streamBundle !== null ? this.streamBundle.durlFallbackUrl : '';
    const fileName: string = this.sanitizeMp4FileName();
    let targetUri: string = '';
    try {
      const saveOpts: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      saveOpts.newFileNames = [fileName];
      saveOpts.fileSuffixChoices = ['MP4 视频|.mp4'];
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
      const uris: Array<string> = await docPicker.save(saveOpts);
      if (uris.length === 0 || uris[0] === '') {
        return;
      }
      targetUri = uris[0];
    } catch (_e) {
      Toast.err('打开系统文件夹选择器失败');
      return;
    }

    this.cachingOffline = true;
    Haptics.tap();
    Toast.info('开始下载 ' + qualityLabelOf(qn).split(' ')[0] + ' 至所选文件夹...');
    let openedFd: fileIo.File | null = null;
    try {
      openedFd = fileIo.openSync(targetUri, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      const dlRes: StreamDownloadResult = await OfflineCacheManager.downloadStreamToFd(
        bvid,
        cid,
        qn,
        epId,
        openedFd.fd,
        fallbackUrl
      );
      fileIo.closeSync(openedFd.fd);
      openedFd = null;
      if (!dlRes.ok || dlRes.bytesWritten <= 0) {
        Toast.err(dlRes.statusCode === -1
          ? '未能获取可下载的视频流'
          : (dlRes.statusCode > 0 ? ('视频流下载失败（HTTP ' + dlRes.statusCode + '）') : '视频流下载失败，请检查网络后重试'));
        this.cachingOffline = false;
        return;
      }
      Haptics.success();
      Toast.ok('已保存至所选文件夹（' + Format.bytes(dlRes.bytesWritten) + '）');
    } catch (_e) {
      if (openedFd !== null) {
        try {
          fileIo.closeSync(openedFd.fd);
        } catch (_ce) {
        }
      }
      Toast.err('写入所选文件夹失败');
    }
    this.cachingOffline = false;
  }

  private async saveCurrentVideoToGallery(result: SaveButtonOnClickResult, error?: BusinessError<void>): Promise<void> {
    if (result === SaveButtonOnClickResult.CANCELED_BY_USER) {
      Toast.info('已取消保存到系统图库');
      return;
    }
    if (this.currentBvid === '' && this.currentEpId <= 0) {
      return;
    }
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      Toast.err('保存环境未就绪，请重试');
      return;
    }
    const safeBvid: string = this.currentBvid !== '' ? this.currentBvid : ('ep' + String(this.currentEpId));
    const caches: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
    let existing: OfflineCacheItem | null = null;
    for (let i = 0; i < caches.length; i++) {
      if (caches[i].bvid === safeBvid && caches[i].cid === this.currentCid) {
        existing = caches[i];
        break;
      }
    }
    if (existing !== null && VideoGalleryHelper.isLocalVideoReady(existing.filePath)) {
      Haptics.tap();
      const res: VideoGallerySaveResult = await VideoGalleryHelper.saveSingleFromSaveButton(
        ctx,
        VideoGalleryHelper.targetFromCacheItem(existing),
        result,
        error
      );
      if (res.ok) {
        PrefsStore.markOfflineCachesSavedToGallery(res.savedKeys);
      }
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        Haptics.success();
        Toast.ok(res.message);
      } else if (res.canceled) {
        Toast.info(res.message);
      } else {
        Toast.err(res.message);
      }
      return;
    }
    const grantAtMs: number = result === SaveButtonOnClickResult.SUCCESS ? Date.now() : 0;
    if (OfflineCacheManager.markTaskSaveToGallery(this.currentBvid, this.currentCid, grantAtMs)) {
      Haptics.tap();
      Toast.info('当前视频正在缓存，完成后将保存至系统图库');
      return;
    }
    const req: OfflineDownloadRequest = this.buildCurrentDownloadReq();
    req.saveToGallery = true;
    req.galleryGrantAtMs = grantAtMs;
    if (OfflineCacheManager.enqueue(req, true)) {
      Haptics.tap();
      Toast.info('开始缓存，完成后将直接保存至系统图库...');
    }
  }

  @Builder
  downloadSheet() {
    PlayerDownloadSheetView({
      downloadQn: this.downloadQn,
      cacheFolders: this.cacheFolders,
      selectedFolderId: this.downloadFolderId,
      newCacheFolderDraft: this.newCacheFolderDraft,
      hasMultiParts: this.hasMultiParts(),
      hasSeasonEpisodes: this.hasSeasonEpisodes(),
      isBangumi: this.detail !== null && this.detail.isBangumi === true,
      videoTitle: this.detail !== null && this.detail.title !== '' ? this.detail.title : this.param.title,
      videoCover: this.detail !== null && this.detail.cover !== '' ? this.detail.cover : this.param.cover,
      videoDurationSec: Math.floor(this.durationMs / 1000),
      seasonTitle: this.effectiveSeasonTitle() !== '' ? this.effectiveSeasonTitle() : '视频合集',
      currentBvid: this.currentBvid,
      currentCid: this.currentCid,
      currentPartIdx: this.currentPartIndex(),
      currentSeasonEpIdx: this.currentSeasonEpisodeIndex(),
      pagesDataRev: this.panelData.syncPages(this.detail !== null ? this.detail.pages : []),
      seasonDataRev: this.panelData.syncSeasonEpisodes(this.effectiveSeasonEpisodes()),
      panelData: this.panelData,
      isCurrentSeasonEpFn: (ep: VideoSeasonEpisode): boolean => this.isCurrentSeasonEpisode(ep),
      onClose: () => {
        this.downloadSheetOpen = false;
      },
      onSelectQn: (qn: number) => {
        this.downloadQn = qn;
      },
      onSelectFolder: (id: string) => {
        this.downloadFolderId = id;
      },
      onSaveToGallery: (result: SaveButtonOnClickResult, error?: BusinessError<void>) => {
        void this.saveCurrentVideoToGallery(result, error);
      },
      onSaveSystemFolder: () => {
        void this.downloadToSystemFolder();
      },
      onCacheCurrent: () => {
        OfflineCacheManager.enqueue(this.buildCurrentDownloadReq());
      },
      onCachePart: (pt: VideoPagePart, idx: number) => {
        OfflineCacheManager.enqueue(this.buildPartDownloadReq(pt, idx));
      },
      onCacheSeasonEp: (ep: VideoSeasonEpisode, idx: number) => {
        OfflineCacheManager.enqueue(this.buildSeasonEpDownloadReq(ep, idx));
      },
      onCacheAllParts: () => {
        if (this.detail === null || this.detail.pages.length === 0) {
          return;
        }
        const reqs: OfflineDownloadRequest[] = [];
        for (let i = 0; i < this.detail.pages.length; i++) {
          reqs.push(this.buildPartDownloadReq(this.detail.pages[i], i));
        }
        OfflineCacheManager.enqueueBatch(reqs, true);
      },
      onCacheAllSeasonEps: () => {
        const eps: VideoSeasonEpisode[] = this.effectiveSeasonEpisodes();
        if (eps.length === 0) {
          return;
        }
        const reqs: OfflineDownloadRequest[] = [];
        for (let i = 0; i < eps.length; i++) {
          reqs.push(this.buildSeasonEpDownloadReq(eps[i], i));
        }
        OfflineCacheManager.enqueueBatch(reqs, true);
      },
      onFolderDraftChange: (v: string) => {
        this.newCacheFolderDraft = v;
      },
      onCreateFolder: () => {
        const name: string = this.newCacheFolderDraft.trim();
        if (name === '') {
          Toast.info('请输入文件夹名称');
          return;
        }
        this.cacheFolders = PrefsStore.createCacheFolder(name);
        if (this.cacheFolders.length > 0) {
          this.downloadFolderId = this.cacheFolders[this.cacheFolders.length - 1].id;
        }
        this.newCacheFolderDraft = '';
        Haptics.success();
        Toast.ok('已新建并选中文件夹「' + name + '」');
      },
      onOpenViewCache: () => {
        this.openOfflineCacheManager();
      }
    })
  }

  private currentShareUrl(): string {
    if (this.detail !== null && this.detail.isBangumi === true && this.currentEpId > 0) {
      return 'https://www.bilibili.com/bangumi/play/ep' + String(this.currentEpId);
    }
    const bv: string = this.currentBvid !== '' ? this.currentBvid : this.param.bvid;
    return bv !== '' ? ('https://www.bilibili.com/video/' + bv) : '';
  }

  private currentShareTitle(): string {
    return this.detail !== null && this.detail.title !== '' ? this.detail.title : this.param.title;
  }

  private currentShareCover(): string {
    return this.detail !== null && this.detail.cover !== '' ? this.detail.cover : this.param.cover;
  }

  private currentShareOwnerName(): string {
    return this.detail !== null && this.detail.ownerName !== '' ? this.detail.ownerName : this.param.ownerName;
  }

  private loadShareWhisperContacts(force: boolean = false): void {
    if (this.param.isLive === true || !BiliHttp.hasLoginCookie()) {
      this.shareContactsLoading = false;
      return;
    }
    const authTag: string = BiliHttp.authIdentityTag();
    if (this.shareContactsAuthTag !== '' && this.shareContactsAuthTag !== authTag) {
      this.shareWhisperContacts = [];
      this.shareSelectedContactMid = 0;
    }
    if (this.shareContactsLoading && !force) {
      return;
    }
    this.shareContactsAuthTag = authTag;
    this.shareContactsLoading = true;
    const reqSeq: number = ++this.shareContactsReqSeq;
    void BiliUserApi.fetchWhisperShareContacts(12).then((list: WhisperSessionItem[]) => {
      if (this.pageDisposed || reqSeq !== this.shareContactsReqSeq) {
        return;
      }
      this.shareWhisperContacts = list;
      this.shareContactsLoading = false;
      if (this.shareSelectedContactMid > 0) {
        let stillExists: boolean = false;
        for (let i = 0; i < list.length; i++) {
          if (list[i].talkerId === this.shareSelectedContactMid) {
            stillExists = true;
            break;
          }
        }
        if (!stillExists) {
          this.shareSelectedContactMid = 0;
        }
      }
    }).catch(() => {
      if (!this.pageDisposed && reqSeq === this.shareContactsReqSeq) {
        this.shareContactsLoading = false;
      }
    });
  }

  private openShareSheet(): void {
    Haptics.tap();
    this.shareDraft = '';
    this.shareSelectedContactMid = 0;
    this.shareBusy = false;
    this.shareErrorMsg = '';
    this.shareSubmitSeq += 1;
    this.shareSheetOpen = true;
    this.loadShareWhisperContacts(false);
  }

  private bumpLocalShareStat(): void {
    this.shareCount = Math.max(0, this.shareCount) + 1;
    if (this.param.isLive !== true && (this.currentBvid !== '' || this.currentAid > 0)) {
      void BiliVideoApi.reportShare(this.currentBvid, this.currentAid);
    }
  }

  private submitShareToDynamic(): void {
    if (this.shareBusy) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const isBangumi: boolean = this.detail !== null && this.detail.isBangumi === true && this.currentEpId > 0;
    const aidVal: number = this.currentAid > 0 ? this.currentAid : (this.detail !== null ? this.detail.aid : this.param.aid);
    const rid: number = isBangumi ? this.currentEpId : aidVal;
    const dynType: number = isBangumi ? 4097 : 8;
    if (rid <= 0) {
      Toast.err('视频信息尚未就绪，请稍后重试');
      return;
    }
    this.shareBusy = true;
    this.shareErrorMsg = '';
    const submitSeq: number = ++this.shareSubmitSeq;
    const sessionSeq: number = this.videoSessionSeq;
    Haptics.confirm();
    void BiliUserApi.repostVideoToDynamic(rid, dynType, this.shareDraft).then((res: RepostVideoResult) => {
      if (this.pageDisposed || submitSeq !== this.shareSubmitSeq || sessionSeq !== this.videoSessionSeq) {
        return;
      }
      this.shareBusy = false;
      if (res.ok) {
        Haptics.success();
        this.bumpLocalShareStat();
        this.shareDraft = '';
        this.shareErrorMsg = '';
        this.shareSheetOpen = false;
        AppStorage.setOrCreate('dynamicFeedRefreshTick', Date.now());
        Toast.ok('已以视频卡片转发至 B 站动态');
      } else {
        const dynErr: string = res.message !== '' ? res.message : '转发动态失败';
        this.shareErrorMsg = dynErr;
        Toast.err(dynErr);
      }
    }).catch(() => {
      if (!this.pageDisposed && submitSeq === this.shareSubmitSeq && sessionSeq === this.videoSessionSeq) {
        this.shareBusy = false;
        this.shareErrorMsg = '网络异常，转发动态失败';
        Toast.err('网络异常，转发动态失败');
      }
    });
  }

  private submitShareToWhisper(target: WhisperSessionItem): void {
    if (this.shareBusy || target.talkerId <= 0) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const meta: WhisperShareMetaResolved = resolveWhisperShareCardMeta({
      hasDetail: this.detail !== null,
      switchedInPlace: this.switchedInPlace,
      detailIsBangumi: this.detail !== null && this.detail.isBangumi === true,
      paramIsBangumi: this.param.isBangumi === true,
      currentAid: this.currentAid,
      detailAid: this.detail !== null ? this.detail.aid : 0,
      paramAid: this.param.aid,
      currentBvid: this.currentBvid,
      detailBvid: this.detail !== null ? this.detail.bvid : '',
      paramBvid: this.param.bvid,
      currentEpId: this.currentEpId,
      paramEpId: this.param.epId ?? 0,
      detailSeasonId: this.detail !== null ? (this.detail.seasonId ?? 0) : 0,
      paramSeasonId: this.param.seasonId ?? 0,
      detailOwnerMid: this.detail !== null ? this.detail.ownerMid : 0,
      paramOwnerMid: this.param.ownerMid
    });
    const seasonIdVal: number = meta.seasonId;
    const aidVal: number = meta.aid > 0 ? meta.aid : bvToAv(this.currentBvid);
    const draftSnap: string = this.shareDraft;
    const submitSeq: number = ++this.shareSubmitSeq;
    const sessionSeq: number = this.videoSessionSeq;
    this.shareBusy = true;
    this.shareErrorMsg = '';
    Haptics.confirm();
    void BiliUserApi.sendWhisperVideoCardDetailed(
      target.talkerId,
      aidVal,
      meta.bvid,
      this.currentShareTitle(),
      this.currentShareCover(),
      this.currentShareOwnerName(),
      meta.ownerMid,
      draftSnap,
      meta.isBangumi,
      meta.epId,
      target.sessionType ?? 1,
      seasonIdVal
    ).then((res: WhisperSendResult) => {
      if (this.pageDisposed || submitSeq !== this.shareSubmitSeq || sessionSeq !== this.videoSessionSeq) {
        return;
      }
      this.shareBusy = false;
      if (res.ok) {
        Haptics.success();
        this.bumpLocalShareStat();
        this.shareDraft = '';
        this.shareErrorMsg = '';
        this.shareSelectedContactMid = 0;
        this.shareSheetOpen = false;
        const targetLabel: string = PrefsStore.formatUpName(target.talkerId, target.uname);
        if (draftSnap.trim() !== '' && res.extraTextOk === false) {
          Toast.info('视频卡片已发送给 ' + targetLabel + '（附言发送失败）');
        } else {
          Toast.ok('已转发视频卡片给 ' + targetLabel);
        }
      } else {
        const errMsg: string = res.message !== '' ? res.message : '私信转发失败，请稍后重试';
        this.shareErrorMsg = errMsg;
        Toast.err(errMsg);
      }
    }).catch(() => {
      if (!this.pageDisposed && submitSeq === this.shareSubmitSeq && sessionSeq === this.videoSessionSeq) {
        this.shareBusy = false;
        this.shareErrorMsg = '网络异常，私信转发失败';
        Toast.err('网络异常，私信转发失败');
      }
    });
  }

  private currentShareDurationSec(): number {
    return this.detail !== null && this.detail.duration > 0
      ? this.detail.duration
      : Math.floor(this.durationMs / 1000);
  }

  private triggerSystemShareCard(): void {
    const url: string = this.currentShareUrl();
    if (url === '') {
      Toast.info('分享链接尚未就绪');
      return;
    }
    Haptics.tap();
    this.shareSheetOpen = false;
    void ShareHelper.shareVideoCard(
      this.currentShareTitle(),
      this.currentShareOwnerName(),
      url,
      this.currentShareCover(),
      this.currentShareDurationSec(),
      this.currentBvid,
      this.detail !== null && this.detail.isBangumi === true,
      this.param.isLive === true
    ).then((ok: boolean) => {
      if (ok && !this.pageDisposed) {
        this.bumpLocalShareStat();
      }
    });
  }

  private triggerSharePosterCard(): void {
    const url: string = this.currentShareUrl();
    if (url === '') {
      Toast.info('分享链接尚未就绪');
      return;
    }
    Haptics.tap();
    this.shareSheetOpen = false;
    void ShareHelper.shareVideoPosterCard({
      title: this.currentShareTitle(),
      ownerName: this.currentShareOwnerName(),
      url: url,
      coverUrl: this.currentShareCover(),
      durationSec: this.currentShareDurationSec(),
      bvid: this.currentBvid,
      isBangumi: this.detail !== null && this.detail.isBangumi === true,
      isLive: this.param.isLive === true
    }).then((ok: boolean) => {
      if (ok && !this.pageDisposed) {
        this.bumpLocalShareStat();
      }
    });
  }

  @Builder
  shareSheet() {
    PlayerShareSheetView({
      title: this.currentShareTitle(),
      cover: this.currentShareCover(),
      ownerName: this.currentShareOwnerName(),
      bvid: this.currentBvid,
      durationSec: this.currentShareDurationSec(),
      shareCount: this.shareCount,
      isBangumi: (this.detail !== null && this.detail.isBangumi === true) ||
        (this.detail === null && !this.switchedInPlace && this.param.isBangumi === true),
      isLive: this.param.isLive === true,
      loggedIn: BiliHttp.hasLoginCookie(),
      shareDraft: this.shareDraft,
      busy: this.shareBusy,
      shareErrorMsg: this.shareErrorMsg,
      contactsLoading: this.shareContactsLoading,
      whisperContacts: this.shareWhisperContacts,
      selectedContactMid: this.shareSelectedContactMid,
      bottomInset: this.bottomInset,
      onDraftChange: (v: string) => {
        this.shareDraft = v;
        if (this.shareErrorMsg !== '') {
          this.shareErrorMsg = '';
        }
      },
      onRepostDynamic: () => {
        this.submitShareToDynamic();
      },
      onSelectContact: (mid: number) => {
        this.shareSelectedContactMid = mid;
        this.shareErrorMsg = '';
      },
      onSendWhisperCard: (s: WhisperSessionItem) => {
        this.submitShareToWhisper(s);
      },
      onReloadContacts: () => {
        this.loadShareWhisperContacts(true);
      },
      onSystemShare: () => {
        this.triggerSystemShareCard();
      },
      onSharePosterCard: () => {
        this.triggerSharePosterCard();
      },
      onCopyLink: () => {
        const link: string = this.currentShareUrl();
        if (link !== '' && Format.copyText(link)) {
          Haptics.success();
          this.bumpLocalShareStat();
          Toast.ok(this.param.isLive === true ? '已复制直播间链接' : '已复制视频链接');
        }
        this.shareSheetOpen = false;
      },
      onCopyTitleAndLink: () => {
        const link: string = this.currentShareUrl();
        const title: string = this.currentShareTitle();
        const text: string = title !== '' ? ('【' + title + '】' + link) : link;
        if (text !== '' && Format.copyText(text)) {
          Haptics.success();
          this.bumpLocalShareStat();
          Toast.ok('已复制标题与视频链接');
        }
        this.shareSheetOpen = false;
      },
      onCopyBvid: () => {
        if (this.currentBvid !== '' && Format.copyText(this.currentBvid)) {
          Haptics.success();
          Toast.ok('已复制 ' + this.currentBvid);
        }
        this.shareSheetOpen = false;
      },
      onOpenLogin: () => {
        this.shareSheetOpen = false;
        if (this.isFullscreen) {
          this.isFullscreen = false;
          this.infoPanelMounted = true;
          this.panelFsOpacity = 1;
          void SafeArea.setFullscreenPlayer(false, false, false, true);
        }
        this.stack.pushPathByName('login', null);
      }
    })
  }

  private handleLike(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞互动');
      return;
    }
    if (this.likePending || this.triplePending) {
      return;
    }
    const targetBvid: string = this.currentBvid;
    const targetAid: number = this.currentAid > 0 ? this.currentAid : (this.detail !== null ? this.detail.aid : 0);
    if (targetBvid === '' && targetAid <= 0) {
      Toast.err('未能解析视频 ID，暂无法点赞');
      return;
    }
    const sessionSeq: number = this.videoSessionSeq;
    const next: boolean = !this.liked;
    this.likePending = true;
    const reqSeq: number = ++this.likeReqSeq;
    if (next && PrefsStore.settings().likeHaptics) {
      Haptics.confirm();
    }
    void BiliVideoApi.likeVideoDetailed(targetBvid, next, targetAid).then((res: VideoActionResult) => {
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || targetBvid !== this.currentBvid) {
        return;
      }
      if (res.ok) {
        const finalLiked: boolean = res.liked !== undefined ? res.liked : next;
        const prevLiked: boolean = this.liked;
        this.liked = finalLiked;
        if (res.alreadySynced !== true && finalLiked !== prevLiked) {
          this.likeCount = Math.max(0, this.likeCount + (finalLiked ? 1 : -1));
        }
        DynamicStatStore.syncVideoLikeState(targetBvid, targetAid, finalLiked, this.likeCount, true);
        if (res.alreadySynced === true) {
          Toast.info(finalLiked ? '你已赞过该视频' : '已取消点赞');
        } else if (finalLiked) {
          Toast.ok('点赞成功');
        }
      } else {
        Toast.err(res.message !== '' ? res.message : '点赞失败，请稍后重试');
      }
    }).finally(() => {
      if (reqSeq === this.likeReqSeq) {
        this.likePending = false;
      }
    });
  }

  private handleCoin(multiply: number = 1, selectLike: boolean = true): void {
    this.coinSheetOpen = false;
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可投币');
      return;
    }
    if (this.coinPending || this.triplePending) {
      return;
    }
    const maxAllowed: number = this.maxCoinAllowedForCurrentVideo();
    const remaining: number = Math.max(0, maxAllowed - this.coinedCount);
    if (remaining <= 0) {
      Toast.info('该视频已投满硬币啦');
      return;
    }
    const finalCount: number = Math.min(remaining, multiply >= 2 ? 2 : 1);
    const targetBvid: string = this.currentBvid;
    const targetAid: number = this.currentAid > 0 ? this.currentAid : (this.detail !== null ? this.detail.aid : 0);
    const sessionSeq: number = this.videoSessionSeq;
    this.coinPending = true;
    const reqSeq: number = ++this.coinReqSeq;
    Haptics.confirm();
    void BiliVideoApi.coinVideoDetailed(targetBvid, finalCount, targetAid, selectLike).then((res: VideoActionResult) => {
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || targetBvid !== this.currentBvid) {
        return;
      }
      if (res.ok) {
        this.coined = true;
        this.coinedCount = Math.min(maxAllowed, this.coinedCount + finalCount);
        this.coinCountDelta += finalCount;
        if (selectLike) {
          if (!this.liked) {
            this.liked = true;
            this.likeCount = Math.max(0, this.likeCount + 1);
          }
          DynamicStatStore.syncVideoLikeState(targetBvid, targetAid, true, this.likeCount, true);
        }
        Haptics.success();
        Toast.ok('投币 +' + String(finalCount) + ' 成功');
      } else {
        if (res.code === 34005) {
          this.coined = true;
          this.coinedCount = maxAllowed;
        }
        Toast.err(res.message !== '' ? res.message : '投币失败（可能已投满）');
      }
    }).finally(() => {
      if (reqSeq === this.coinReqSeq) {
        this.coinPending = false;
      }
    });
  }

  private handleTriple(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可一键三连');
      return;
    }
    if (this.triplePending) {
      return;
    }
    const targetBvid: string = this.currentBvid;
    const targetAid: number = this.currentAid > 0 ? this.currentAid : (this.detail !== null ? this.detail.aid : 0);
    const sessionSeq: number = this.videoSessionSeq;
    this.triplePending = true;
    const reqSeq: number = ++this.tripleReqSeq;
    Haptics.confirm();
    void BiliVideoApi.tripleVideoDetailed(targetBvid, targetAid).then((res: VideoActionResult) => {
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || targetBvid !== this.currentBvid) {
        return;
      }
      if (res.ok) {
        const wasLiked: boolean = this.liked;
        const maxAllowed: number = this.maxCoinAllowedForCurrentVideo();
        const addedCoins: number = Math.max(0, maxAllowed - this.coinedCount);
        this.liked = true;
        this.coined = true;
        this.coinedCount = Math.max(this.coinedCount, maxAllowed);
        if (addedCoins > 0) {
          this.coinCountDelta += addedCoins;
        }
        this.faved = true;
        if (!wasLiked) {
          this.likeCount = Math.max(0, this.likeCount + 1);
        }
        DynamicStatStore.syncVideoLikeState(targetBvid, targetAid, true, this.likeCount, true);
        Haptics.success();
        Toast.ok('一键三连成功！');
      } else {
        Toast.err(res.message !== '' ? res.message : '三连失败，请稍后再试');
      }
    }).finally(() => {
      if (reqSeq === this.tripleReqSeq) {
        this.triplePending = false;
      }
    });
  }

  private handleWatchLater(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可加入稍后再看');
      return;
    }
    if (this.watchLaterPending) {
      return;
    }
    const targetBvid: string = this.currentBvid;
    const targetAid: number = this.currentAid > 0 ? this.currentAid : (this.detail !== null ? this.detail.aid : 0);
    if (targetBvid === '' && targetAid <= 0) {
      Toast.err('未能解析视频 ID，暂无法操作稍后再看');
      return;
    }
    const sessionSeq: number = this.videoSessionSeq;
    const nextAdd: boolean = !this.watchLater;
    this.watchLaterPending = true;
    const reqSeq: number = ++this.watchLaterReqSeq;
    const task: Promise<WatchLaterActionResult> = nextAdd
      ? BiliVideoApi.addWatchLaterDetailed(targetBvid, targetAid)
      : BiliVideoApi.removeWatchLaterDetailed(targetBvid, targetAid);
    void task.then((res: WatchLaterActionResult) => {
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq ||
        (targetBvid !== '' && targetBvid !== this.currentBvid)) {
        return;
      }
      if (res.ok) {
        this.watchLater = res.added;
        if (res.added) {
          Haptics.success();
          Toast.ok('已加入稍后再看');
        } else {
          Haptics.soft();
          Toast.ok('已移出稍后再看');
        }
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
      } else {
        Toast.err(res.message !== ''
          ? res.message
          : (nextAdd ? '加入稍后再看失败，请稍后重试' : '移出稍后再看失败，请稍后重试'));
      }
    }).finally(() => {
      if (reqSeq === this.watchLaterReqSeq) {
        this.watchLaterPending = false;
      }
    });
  }

  private currentTargetMatchesAid(aid: number): boolean {
    if (aid <= 0) {
      return false;
    }
    if (this.detail !== null && this.detail.aid > 0) {
      return this.detail.aid === aid;
    }
    if (this.currentAid > 0) {
      return this.currentAid === aid;
    }
    return this.param.aid === aid;
  }

  private favSheetListMaxHeight(): number {
    const h: number = this.sheetViewportHeightVp();
    if (h < 460) {
      return Math.max(132, Math.round(h * 0.42));
    }
    return Math.max(220, Math.min(360, Math.round(h * 0.48)));
  }

  private resolveCurrentUserMid(): number { return playerResolveCurrentUserMid(); }

  private openFavPickerSheet(mid: number, aid: number): void {
    if (aid <= 0) {
      Toast.err('未能解析视频 ID，暂无法收藏');
      return;
    }
    this.favSessionToken += 1;
    const token: number = this.favSessionToken;
    this.favTargetAid = aid;
    this.favTargetMid = mid;
    this.favLoading = true;
    this.favSubmitting = false;
    this.favLoadError = false;
    this.favLoadErrorMsg = '';
    this.favPendingCommitted = false;
    this.favInitialIds = [];
    this.favSelectedIds = [];
    this.favSheetOpen = true;
    if (mid <= 0) {
      this.favLoading = false;
      this.favLoadError = true;
      this.favLoadErrorMsg = '登录态缺少用户 ID，请重新登录';
      return;
    }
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
      if (this.currentTargetMatchesAid(aid)) {
        this.faved = initIds.length > 0;
      }
      // 异步补全所有尚未缓存封面的收藏夹首图（不限前 16 个），避免阻塞列表交互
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

  private toggleFavFolderSelection(f: FavFolderItem): void {
    if (this.favLoading || this.favSubmitting || f.id <= 0) {
      return;
    }
    const next: number[] = this.favSelectedIds.slice();
    const idx: number = next.indexOf(f.id);
    if (idx >= 0) {
      next.splice(idx, 1);
    } else {
      next.push(f.id);
    }
    this.favSelectedIds = next;
    Haptics.tick();
  }

  private commitFavSelection(closeAfterCommit: boolean): void {
    if (this.favPendingCommitted || this.favLoading || this.favSubmitting || this.favLoadError) {
      return;
    }
    const aid: number = this.favTargetAid;
    const diff: FavSelectionDiff = computeFavDiff(this.favInitialIds, this.favSelectedIds);
    if (aid <= 0 || (diff.addIds.length === 0 && diff.delIds.length === 0)) {
      this.favPendingCommitted = true;
      if (closeAfterCommit) {
        this.favSheetOpen = false;
      }
      return;
    }
    this.favPendingCommitted = true;
    const finalSelected: number[] = this.favSelectedIds.slice();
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
          if (this.currentTargetMatchesAid(aid)) {
            this.faved = finalSelected.length > 0;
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

  private flushFavSelectionOnDismiss(): void {
    this.commitFavSelection(false);
  }

  private openFavSheet(forcePicker: boolean = false): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可收藏到收藏夹');
      return;
    }
    Haptics.tap();
    const mid: number = this.resolveCurrentUserMid();
    const aid: number = this.detail !== null && this.detail.aid > 0
      ? this.detail.aid
      : (this.currentAid > 0 ? this.currentAid : this.param.aid);
    if (PrefsStore.settings().quickFavDefault && !forcePicker && mid > 0 && aid > 0) {
      void BiliUserApi.fetchFavFoldersDetailed(mid, aid).then((res: FavFoldersResult) => {
        if (this.pageDisposed) {
          return;
        }
        const list: FavFolderItem[] = res.folders;
        if (res.ok && list.length > 0) {
          this.favFolders = mergeFavFolderCovers(list, this.favFolders);
          const defaultFolder: FavFolderItem = list[0];
          const alreadyInDefault: boolean = defaultFolder.favState === 1;
          void BiliVideoApi.dealFavoriteFoldersDetailed(
            aid,
            alreadyInDefault ? [] : [defaultFolder.id],
            alreadyInDefault ? [defaultFolder.id] : []
          ).then((dealRes: DealFavoriteResult) => {
            if (dealRes.ok) {
              if (!this.pageDisposed && this.currentTargetMatchesAid(aid)) {
                let stillFaved: boolean = !alreadyInDefault;
                if (alreadyInDefault) {
                  for (let i = 1; i < list.length; i++) {
                    if (list[i].favState === 1) {
                      stillFaved = true;
                      break;
                    }
                  }
                }
                this.faved = stillFaved;
              }
              AppStorage.setOrCreate('mineAssetsTick', Date.now());
              Haptics.success();
              Toast.ok(alreadyInDefault
                ? ('已从「' + defaultFolder.title + '」移出')
                : ('已快速收藏至「' + defaultFolder.title + '」'));
            } else if (!this.pageDisposed) {
              this.openFavPickerSheet(mid, aid);
            }
          });
        } else {
          this.openFavPickerSheet(mid, aid);
        }
      });
      return;
    }
    this.openFavPickerSheet(mid, aid);
  }

  private saveNoteNow(): void {
    const txt: string = this.noteDraft.trim();
    if (txt === '') {
      return;
    }
    const note: VideoNoteItem = {
      id: 'note_' + Date.now(),
      bvid: this.currentBvid,
      title: this.detail !== null ? this.detail.title : this.param.title,
      cover: this.detail !== null ? this.detail.cover : this.param.cover,
      timestampSec: Math.floor(this.currentMs / 1000),
      content: txt,
      updatedAt: Date.now()
    };
    PrefsStore.saveNote(note);
    this.noteDraft = '';
    this.noteSheetOpen = false;
    Haptics.success();
    Toast.ok('笔记已保存至「我的 / 视频笔记」');
  }

  private sendDanmakuNow(): void {
    const txt: string = this.dmDraft.trim();
    if (txt === '') {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可发送弹幕');
      return;
    }
    Haptics.confirm();
    const sendMode: number = this.dmSendMode;
    const sendColor: number = this.dmSendColorDec;
    const sendFs: number = this.dmSendFontSize;
    void BiliDanmakuApi.sendDanmakuWithId(this.currentBvid, this.currentCid, txt, this.currentMs, sendMode, sendColor, sendFs)
      .then((res: DanmakuSendResult) => {
      if (res.ok) {
        const localDm: DanmakuItem = {
          id: res.dmidStr !== '' ? res.dmidStr : ('self_' + Date.now()),
          progressMs: this.currentMs + 80,
          mode: sendMode,
          fontSize: sendFs,
          colorHex: danmakuColorHexOf(sendColor),
          content: txt,
          weight: 10,
          isSelf: true
        };
        if (!this.danmakuOn) {
          this.danmakuOn = true;
          this.saveDanmakuPrefs();
          if (this.currentCid > 0) {
            const curSeg: number = Math.floor(this.currentMs / 360000) + 1;
            if (!this.loadedDmSegments.has(curSeg)) {
              void this.loadDanmakuSegment(this.currentCid, curSeg);
            }
          }
        }
        const next: DanmakuItem[] = this.danmakus.concat([localDm]);
        next.sort((a: DanmakuItem, b: DanmakuItem) => a.progressMs - b.progressMs);
        this.danmakus = next;
        this.dmHitBridge.setItems(next);
        this.dmHitBridge.pushLocal(localDm);
        this.dmDraft = '';
        this.dmSheetOpen = false;
        Toast.ok('弹幕发射成功');
      } else {
        Toast.err('发送弹幕失败');
      }
    });
  }

  private async pickMainCommentPics(): Promise<void> {
    if (this.commentUploading) {
      return;
    }
    const next: UploadedDynPic[] | null = await pickAndUploadCommentPics(
      this.commentPics,
      9,
      (u: boolean) => { this.commentUploading = u; }
    );
    if (next !== null) {
      this.commentPics = next;
    }
  }

  private async pickSubCommentPics(): Promise<void> {
    if (this.subReplyUploading) {
      return;
    }
    const next: UploadedDynPic[] | null = await pickAndUploadCommentPics(
      this.subReplyPics,
      9,
      (u: boolean) => { this.subReplyUploading = u; }
    );
    if (next !== null) {
      this.subReplyPics = next;
    }
  }

  private submitComment(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可发表评论');
      return;
    }
    if (this.commentUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const oid: string = this.resolveCommentOid(this.currentBvid);
    if (oid === '' || oid === '0') {
      Toast.err('当前视频信息加载中，请稍后再试');
      return;
    }
    const msg: string = this.commentDraft.trim();
    if (msg === '' && this.commentPics.length === 0) {
      return;
    }
    const pics: UploadedDynPic[] = this.commentPics.slice();
    const sessionSeq: number = this.videoSessionSeq;
    Haptics.confirm();
    this.commentCtrl.postComment(oid, 1, msg, '', '', pics, (ok: boolean) => {
      if (!ok || sessionSeq !== this.videoSessionSeq) {
        return;
      }
      this.commentDraft = '';
      this.commentPics = [];
      this.commentComposeOpen = false;
      this.commentSortMode = 2;
      void this.loadVideoComments(oid, 2, sessionSeq);
    });
  }

  private resetSubDialogState(): void {
    this.subDialogReqSeq += 1;
    this.subDialogOpen = false;
    this.subDialogId = '';
    this.subDialogAnchorRpid = '';
    this.subDialogReplies = [];
    this.subDialogLoading = false;
    this.subDialogLoadingMore = false;
    this.subDialogHasMore = false;
    this.subDialogNextMinFloor = 0;
    this.subDialogNextOffset = '';
  }

  private cloneCommentWithVote(cur: CommentItem, nextLike: boolean, nextDislike: boolean, nextLikeCount: number): CommentItem {
    return playerCloneCommentWithVote(cur, nextLike, nextDislike, nextLikeCount);
  }

  private cloneCommentWithReplyDelta(cur: CommentItem, delta: number, removeSubRpid: string = '', markUpReplied: boolean = false): CommentItem {
    return playerCloneCommentWithReplyDelta(cur, delta, removeSubRpid, markUpReplied);
  }

  private adjustMainCommentReplyCount(rootRpid: string, delta: number, removeSubRpid: string = '', markUpReplied: boolean = false): void {
    if (this.subRoot !== null && this.subRoot.rpid === rootRpid) {
      this.subRoot = this.cloneCommentWithReplyDelta(this.subRoot, delta, removeSubRpid, markUpReplied);
    }
    let changed: boolean = false;
    const nextMain: CommentItem[] = this.comments.slice();
    for (let i = 0; i < nextMain.length; i++) {
      if (nextMain[i].rpid === rootRpid) {
        nextMain[i] = this.cloneCommentWithReplyDelta(nextMain[i], delta, removeSubRpid, markUpReplied);
        changed = true;
        break;
      }
    }
    if (changed) {
      this.comments = nextMain;
    }
  }

  private confirmDeleteMainComment(c: CommentItem): void {
    if (!BiliVideoApi.canDeleteComment(c, this.resolveCurrentOwnerMid())) {
      return;
    }
    Haptics.tap();
    AppCtx.confirm('删除评论', '确定要删除这条评论吗？删除后无法恢复。', '删除', () => {
      this.commentCtrl.deleteComment(c, this.resolveCommentOid(this.currentBvid), 1, () => {
        this.comments = removeCommentByRpid(this.comments, c.rpid);
        if (this.commentServerTotal > 0) {
          this.commentServerTotal = Math.max(0, this.commentServerTotal - 1);
        }
        if (this.subRoot !== null && this.subRoot.rpid === c.rpid) {
          this.reopenSubSheetOnReturn = false;
          this.closeSubReplySheet(true);
          this.subRoot = null;
          this.subReplies = [];
          this.subReplyTarget = null;
        }
      });
    }, true);
  }

  private confirmDeleteSubReply(c: CommentItem): void {
    if (!BiliVideoApi.canDeleteComment(c, this.resolveCurrentOwnerMid())) {
      return;
    }
    Haptics.tap();
    AppCtx.confirm('删除回复', '确定要删除这条回复吗？删除后无法恢复。', '删除', () => {
      const root: CommentItem | null = this.subRoot;
      const fallbackOid: string = root !== null ? root.oid : this.resolveCommentOid(this.currentBvid);
      const fallbackType: number = root !== null && root.type > 0 ? root.type : 1;
      this.commentCtrl.deleteComment(c, fallbackOid, fallbackType, () => {
        this.subReplies = removeCommentByRpid(this.subReplies, c.rpid);
        this.subDialogReplies = removeCommentByRpid(this.subDialogReplies, c.rpid);
        if (this.subReplyTarget !== null && this.subReplyTarget.rpid === c.rpid) {
          this.subReplyTarget = null;
        }
        if (root !== null) {
          this.adjustMainCommentReplyCount(root.rpid, -1, c.rpid);
        }
        if (this.commentServerTotal > 0) {
          this.commentServerTotal = Math.max(0, this.commentServerTotal - 1);
        }
      });
    }, true);
  }

  private openSubReplies(
    c: CommentItem,
    forceReload: boolean = false,
    preserveSort: boolean = false,
    targetSub?: CommentItem
  ): void {
    if (this.subSheetDismissing) {
      return;
    }
    const anchorRpid: string = (targetSub !== undefined && targetSub.rpid !== '' && targetSub.rpid !== c.rpid)
      ? targetSub.rpid : '';
    if (!forceReload && this.subSheetOpen && this.subRoot !== null && this.subRoot.rpid === c.rpid &&
      !this.subDialogOpen && !this.subForceShowRoot && anchorRpid === this.highlightSubRpid) {
      return;
    }
    Haptics.tap();
    this.sessionScope.cancelSession('subSheet.scrollToTarget');
    this.resetSubDialogState();
    this.reopenSubSheetOnReturn = false;
    this.subForceShowRoot = false;
    this.highlightSubRpid = anchorRpid;
    this.subHasPrev = false;
    this.subLoadingPrev = false;
    this.subRoot = c;
    this.subReplyTarget = null;
    this.subReplyDraft = '';
    this.subReplyPics = [];
    this.subReplyUploading = false;
    this.subEmoteOpen = false;
    this.subComposerOpen = false;
    this.subReplies = HomeFilterEngine.filterLocalBlockedComments(c.subReplies.slice());
    AvatarCache.prefetchComments([c].concat(this.subReplies), 16);
    const wasSubSheetOpen: boolean = this.subSheetOpen;
    const openedAtMs: number = Date.now();
    if (!wasSubSheetOpen) {
      this.subSheetSessionGen++;
    }
    this.subSheetOpen = true;
    if (wasSubSheetOpen) {
      try {
        this.subListScroller.scrollToIndex(0, false);
      } catch (_se) {
      }
    }
    this.commentCtrl.loadSubRepliesFirstPage({
      root: c,
      fallbackUpMid: this.resolveCurrentOwnerMid(),
      extraUpMids: this.resolveCurrentStaffMids(),
      preserveSort: preserveSort,
      anchorRpid: anchorRpid,
      getActiveRootRpid: (): string => this.subRoot !== null ? this.subRoot.rpid : '',
      onStart: (effectiveSort: number) => {
        this.subSortMode = effectiveSort;
        this.subHasMore = true;
        this.subHasPrev = false;
        this.subLoadingPrev = false;
        this.subLoadingMore = false;
        this.subLoading = true;
      },
      onResult: (list: CommentItem[], hasMore: boolean, _effectiveSort: number, fetchOk?: boolean, hasPrev?: boolean) => {
        if (list.length > 0 || fetchOk === true) {
          this.subReplies = list;
          if (list.length > 0) {
            AvatarCache.prefetchComments(list, 20);
            this.scheduleSubAvatarScan(list, true);
          }
        }
        this.subHasMore = hasMore;
        this.subHasPrev = hasPrev === true;
        this.subLoading = false;
        if (anchorRpid !== '') {
          const showRoot: boolean = shouldShowSubReplyRoot(true, this.subForceShowRoot, PrefsStore.settings().subReplyShowRoot);
          const targetIdx: number = computeSubReplyTargetListIndex(
            this.subReplies, c.rpid, anchorRpid, showRoot, this.subHasPrev && this.subReplies.length > 0
          );
          if (targetIdx >= 0) {
            const delayMs: number = computeSubReplyScrollDelayMs(wasSubSheetOpen, openedAtMs, Date.now());
            this.sessionScope.scheduleSession('subSheet.scrollToTarget', delayMs, () => {
              if (!this.pageDisposed && this.subSheetOpen && !this.subDialogOpen &&
                this.subRoot !== null && this.subRoot.rpid === c.rpid) {
                try {
                  this.subListScroller.scrollToIndex(targetIdx, false, ScrollAlign.CENTER);
                } catch (_e) {
                }
              }
            });
          } else {
            this.highlightSubRpid = '';
          }
        }
      }
    });
  }

  private switchSubReplySort(mode: number): void {
    if (this.subRoot === null) {
      return;
    }
    this.sessionScope.cancelSession('subSheet.scrollToTarget');
    this.commentCtrl.switchSubReplySort({
      root: this.subRoot,
      nextMode: mode,
      fallbackUpMid: this.resolveCurrentOwnerMid(),
      extraUpMids: this.resolveCurrentStaffMids(),
      getActiveRootRpid: (): string => this.subRoot !== null ? this.subRoot.rpid : '',
      onStart: (effectiveSort: number) => {
        this.highlightSubRpid = '';
        this.subSortMode = effectiveSort;
        this.subHasMore = true;
        this.subHasPrev = false;
        this.subLoadingPrev = false;
        this.subLoadingMore = false;
        this.subLoading = true;
        this.subReplies = [];
      },
      onResult: (list: CommentItem[], hasMore: boolean) => {
        this.subReplies = list;
        if (list.length > 0) {
          AvatarCache.prefetchComments(list, 20);
          this.scheduleSubAvatarScan(list, true);
        }
        this.subHasMore = hasMore;
        this.subLoading = false;
        try {
          this.subListScroller.scrollToIndex(0, false);
        } catch (_se) {
        }
      }
    });
  }

  private openSubReplyDialog(c: CommentItem): void {
    if (this.subRoot === null) {
      return;
    }
    const root: CommentItem = this.subRoot;
    const dlgId: string = resolveCommentDialogId(c, root.rpid);
    if (dlgId === '') {
      Toast.info('该回复暂无关联对话');
      return;
    }
    const localSeed: CommentItem[] = [];
    const seenSeed: Set<string> = new Set<string>();
    for (let i = 0; i < this.subReplies.length; i++) {
      const it: CommentItem = this.subReplies[i];
      if (it.rpid === dlgId || (it.dialogRpid ?? '') === dlgId || (it.parentRpid ?? '') === dlgId) {
        if (!seenSeed.has(it.rpid)) {
          seenSeed.add(it.rpid);
          localSeed.push(it);
        }
      }
    }
    if (!seenSeed.has(c.rpid)) {
      localSeed.push(c);
    }
    localSeed.sort((a: CommentItem, b: CommentItem) => a.ctime - b.ctime);

    const seq: number = ++this.subDialogReqSeq;
    this.subDialogOpen = true;
    this.subDialogId = dlgId;
    this.subDialogAnchorRpid = c.rpid;
    this.subDialogReplies = HomeFilterEngine.filterLocalBlockedComments(localSeed);
    this.subDialogLoading = true;
    this.subDialogLoadingMore = false;
    this.subDialogHasMore = false;
    this.subDialogNextMinFloor = 0;
    this.subDialogNextOffset = '';

    void BiliVideoApi.fetchSubCommentDialog(
      root.oid, root.type, root.rpid, dlgId, 0, 20, this.resolveCurrentOwnerMid(), this.resolveCurrentStaffMids()
    ).then((page: CommentDialogPage) => {
      if (this.pageDisposed || seq !== this.subDialogReqSeq || !this.subDialogOpen ||
        this.subRoot === null || this.subRoot.rpid !== root.rpid) {
        return;
      }
      if (page.items.length > 0 || page.ok === true) {
        this.subDialogReplies = page.items;
        this.subDialogNextMinFloor = page.nextMinFloor;
        this.subDialogNextOffset = page.nextOffset;
        this.subDialogHasMore = page.hasMore;
        if (page.items.length > 0) {
          AvatarCache.prefetchComments(page.items, 20);
          this.scheduleSubAvatarScan(page.items, false);
        }
        let anchorIdx: number = -1;
        for (let i = 0; i < page.items.length; i++) {
          if (page.items[i].rpid === c.rpid) {
            anchorIdx = i;
            break;
          }
        }
        if (anchorIdx >= 3) {
          const targetIdx: number = anchorIdx + 1; // 0 号位为所属楼层提示条
          this.sessionScope.scheduleSession('subSheet.scrollToDialog', 120, () => {
            if (!this.pageDisposed && this.subSheetOpen && this.subDialogOpen && seq === this.subDialogReqSeq) {
              try {
                this.subDialogScroller.scrollToIndex(targetIdx, true, ScrollAlign.CENTER);
              } catch (_se) {
              }
            }
          });
        }
      } else if (this.subDialogReplies.length === 0 && !HomeFilterEngine.isCommentBlockedByLocalUser(c)) {
        this.subDialogReplies = [c];
      }
      this.subDialogLoading = false;
    });
  }

  private async loadMoreSubReplyDialog(): Promise<void> {
    if (this.subRoot === null || !this.subDialogOpen || this.subDialogId === '' ||
      this.subDialogLoading || this.subDialogLoadingMore || !this.subDialogHasMore) {
      return;
    }
    const root: CommentItem = this.subRoot;
    const dlgId: string = this.subDialogId;
    const seq: number = this.subDialogReqSeq;
    this.subDialogLoadingMore = true;
    const page: CommentDialogPage = await BiliVideoApi.fetchSubCommentDialog(
      root.oid,
      root.type,
      root.rpid,
      dlgId,
      this.subDialogNextMinFloor,
      20,
      this.resolveCurrentOwnerMid(),
      this.resolveCurrentStaffMids(),
      this.subDialogNextOffset
    );
    if (!this.pageDisposed && seq === this.subDialogReqSeq && this.subDialogOpen &&
      this.subRoot !== null && this.subRoot.rpid === root.rpid) {
      if (page.items.length > 0) {
        const seen: Set<string> = new Set<string>();
        for (let i = 0; i < this.subDialogReplies.length; i++) {
          seen.add(this.subDialogReplies[i].rpid);
        }
        const merged: CommentItem[] = this.subDialogReplies.slice();
        let added: number = 0;
        for (let i = 0; i < page.items.length; i++) {
          if (!seen.has(page.items[i].rpid)) {
            seen.add(page.items[i].rpid);
            merged.push(page.items[i]);
            added += 1;
          }
        }
        this.subDialogReplies = merged;
        if (page.nextMinFloor > this.subDialogNextMinFloor) {
          this.subDialogNextMinFloor = page.nextMinFloor;
        }
        this.subDialogNextOffset = page.nextOffset;
        this.subDialogHasMore = added > 0 && page.hasMore;
        this.scheduleSubAvatarScan(page.items, false);
      } else {
        this.subDialogHasMore = false;
      }
    }
    this.subDialogLoadingMore = false;
  }

  private syncVoteToSubAndDialog(rpid: string, nextLike: boolean, nextDislike: boolean, likeDelta: number): void {
    let subChanged: boolean = false;
    const nextSubs: CommentItem[] = this.subReplies.slice();
    for (let i = 0; i < nextSubs.length; i++) {
      if (nextSubs[i].rpid === rpid) {
        const cur: CommentItem = nextSubs[i];
        nextSubs[i] = this.cloneCommentWithVote(cur, nextLike, nextDislike, Math.max(0, cur.likeCount + likeDelta));
        subChanged = true;
      }
    }
    if (subChanged) {
      this.subReplies = nextSubs;
    }
    let dlgChanged: boolean = false;
    const nextDlgs: CommentItem[] = this.subDialogReplies.slice();
    for (let i = 0; i < nextDlgs.length; i++) {
      if (nextDlgs[i].rpid === rpid) {
        const cur: CommentItem = nextDlgs[i];
        nextDlgs[i] = this.cloneCommentWithVote(cur, nextLike, nextDislike, Math.max(0, cur.likeCount + likeDelta));
        dlgChanged = true;
      }
    }
    if (dlgChanged) {
      this.subDialogReplies = nextDlgs;
    }
  }

  private syncVoteToMainAndSubRoot(rpid: string, nextLike: boolean, nextDislike: boolean): void {
    if (this.subRoot !== null && this.subRoot.rpid === rpid) {
      const curRoot: CommentItem = this.subRoot;
      const rootDelta: number = (curRoot.isLiked === nextLike) ? 0 : (nextLike ? 1 : -1);
      this.subRoot = this.cloneCommentWithVote(curRoot, nextLike, nextDislike, Math.max(0, curRoot.likeCount + rootDelta));
    }
    let changed: boolean = false;
    const nextMain: CommentItem[] = this.comments.slice();
    for (let i = 0; i < nextMain.length; i++) {
      if (nextMain[i].rpid === rpid) {
        const cur: CommentItem = nextMain[i];
        const delta: number = (cur.isLiked === nextLike) ? 0 : (nextLike ? 1 : -1);
        nextMain[i] = this.cloneCommentWithVote(cur, nextLike, nextDislike, Math.max(0, cur.likeCount + delta));
        changed = true;
      }
    }
    if (changed) {
      this.comments = nextMain;
    }
  }

  private toggleSubRootLike(): void {
    if (this.subRoot === null) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞评论');
      return;
    }
    const c: CommentItem = this.subRoot;
    const nextLike: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLike).then((ok: boolean) => {
      if (ok && !this.pageDisposed) {
        this.syncVoteToMainAndSubRoot(c.rpid, nextLike, false);
      } else if (!ok) {
        Toast.err('点赞失败，请检查登录状态');
      }
    });
  }

  private toggleSubRootDislike(): void {
    if (this.subRoot === null) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可操作');
      return;
    }
    const c: CommentItem = this.subRoot;
    const nextDis: boolean = c.isDisliked !== true;
    Haptics.tick();
    void BiliVideoApi.dislikeComment(c.oid, c.type, c.rpid, nextDis).then((ok: boolean) => {
      if (ok && !this.pageDisposed) {
        this.syncVoteToMainAndSubRoot(c.rpid, nextDis ? false : c.isLiked, nextDis);
      } else if (!ok) {
        Toast.err('操作失败，请稍后重试');
      }
    });
  }

  private toggleSubDialogLike(c: CommentItem, _dIdx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞评论');
      return;
    }
    const nextLike: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLike).then((ok: boolean) => {
      if (ok) {
        this.syncVoteToSubAndDialog(c.rpid, nextLike, false, nextLike ? 1 : -1);
      } else {
        Toast.err('点赞失败，请检查登录状态');
      }
    });
  }

  private toggleSubDialogDislike(c: CommentItem, _dIdx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可操作');
      return;
    }
    const nextDis: boolean = c.isDisliked !== true;
    const likeDelta: number = (nextDis && c.isLiked) ? -1 : 0;
    Haptics.tick();
    void BiliVideoApi.dislikeComment(c.oid, c.type, c.rpid, nextDis).then((ok: boolean) => {
      if (ok) {
        this.syncVoteToSubAndDialog(c.rpid, nextDis ? false : c.isLiked, nextDis, likeDelta);
      } else {
        Toast.err('操作失败，请稍后重试');
      }
    });
  }

  private toggleSubReplyLike(c: CommentItem, _sIdx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞评论');
      return;
    }
    const nextLike: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLike).then((ok: boolean) => {
      if (ok) {
        this.syncVoteToSubAndDialog(c.rpid, nextLike, false, nextLike ? 1 : -1);
      } else {
        Toast.err('点赞失败，请检查登录状态');
      }
    });
  }

  private toggleSubReplyDislike(c: CommentItem, _sIdx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可操作');
      return;
    }
    const nextDis: boolean = c.isDisliked !== true;
    const likeDelta: number = (nextDis && c.isLiked) ? -1 : 0;
    Haptics.tick();
    void BiliVideoApi.dislikeComment(c.oid, c.type, c.rpid, nextDis).then((ok: boolean) => {
      if (ok) {
        this.syncVoteToSubAndDialog(c.rpid, nextDis ? false : c.isLiked, nextDis, likeDelta);
      } else {
        Toast.err('操作失败，请稍后重试');
      }
    });
  }

  private loadMoreSubReplies(): void {
    if (this.subRoot === null || this.subLoading || this.subLoadingMore || !this.subHasMore) {
      return;
    }
    void this.commentCtrl.loadMoreSubReplies({
      root: this.subRoot,
      fallbackUpMid: this.resolveCurrentOwnerMid(),
      extraUpMids: this.resolveCurrentStaffMids(),
      getActiveRootRpid: (): string => this.subRoot !== null ? this.subRoot.rpid : '',
      getCurrentList: (): CommentItem[] => this.subReplies,
      onStart: () => {
        this.subLoadingMore = true;
      },
      onMerged: (nextList: CommentItem[], newlyFetched: CommentItem[], hasMore: boolean) => {
        this.subReplies = nextList;
        this.subHasMore = hasMore;
        if (newlyFetched.length > 0) {
          AvatarCache.prefetchComments(newlyFetched, 20);
          this.scheduleSubAvatarScan(newlyFetched, false);
        }
      },
      onFinish: () => {
        this.subLoadingMore = false;
      }
    });
  }

  private loadPrevSubReplies(): void {
    if (this.subRoot === null || this.subLoading || this.subLoadingPrev || !this.subHasPrev) {
      return;
    }
    const activeRootRpid: string = this.subRoot.rpid;
    void this.commentCtrl.loadPrevSubReplies({
      root: this.subRoot,
      fallbackUpMid: this.resolveCurrentOwnerMid(),
      extraUpMids: this.resolveCurrentStaffMids(),
      getActiveRootRpid: (): string => this.subRoot !== null ? this.subRoot.rpid : '',
      getCurrentList: (): CommentItem[] => this.subReplies,
      onStart: () => {
        this.subLoadingPrev = true;
      },
      onPrepended: (nextList: CommentItem[], newlyFetched: CommentItem[], addedCount: number, hasPrev: boolean) => {
        this.subReplies = nextList;
        this.subHasPrev = hasPrev;
        if (newlyFetched.length > 0) {
          AvatarCache.prefetchComments(newlyFetched, 20);
          this.scheduleSubAvatarScan(newlyFetched, false);
        }
        if (addedCount > 0) {
          const showRoot: boolean = shouldShowSubReplyRoot(true, this.subForceShowRoot, PrefsStore.settings().subReplyShowRoot);
          const leading: number = (showRoot ? 1 : 0) + (hasPrev ? 1 : 0);
          const boundaryIdx: number = leading + addedCount;
          this.sessionScope.scheduleSession('subSheet.scrollToTarget', 40, () => {
            if (!this.pageDisposed && this.subSheetOpen && !this.subDialogOpen &&
              this.subRoot !== null && this.subRoot.rpid === activeRootRpid) {
              try {
                this.subListScroller.scrollToIndex(boundaryIdx, false, ScrollAlign.CENTER);
              } catch (_e) {
              }
            }
          });
        }
      },
      onFinish: () => {
        this.subLoadingPrev = false;
      }
    });
  }

  @Builder
  qualitySheet() {
    PlayerQualitySheetView({
      isLive: false,
      liveOptions: [],
      currentLiveQn: 150,
      acceptQuality: this.streamBundle !== null && this.streamBundle.acceptQuality.length > 0
        ? this.streamBundle.acceptQuality
        : [80, 64, 32, 16],
      currentQuality: this.currentQuality,
      hasDashVideos: this.streamBundle !== null && this.streamBundle.dashVideos.length > 0,
      isPlayingOffline: this.activeLocalFilePath !== '',
      offlineQualityLabel: this.activeOfflineQualityLabel,
      hasTrackForQnFn: (qn: number): boolean => this.hasTrackForQuality(qn),
      onSelectLiveQn: () => {},
      onSelectVodQn: (qn: number) => {
        void this.switchQuality(qn);
      },
      onSelectOffline: () => {
        this.qualitySheetOpen = false;
      }
    })
  }

  @Builder
  speedSheet() {
    PlayerSpeedSheetView({
      playbackSpeed: this.playbackSpeed,
      onSelectSpeed: (sp: number) => {
        this.applySpeed(sp);
      }
    })
  }

  @Builder
  coinSheet() {
    PlayerCoinSheetView({
      coinedCount: this.coinedCount,
      maxCoinAllowed: this.maxCoinAllowedForCurrentVideo(),
      coinPending: this.coinPending,
      alreadyLiked: this.liked,
      onConfirmCoin: (count: number, selectLike: boolean) => {
        this.handleCoin(count, selectLike);
      }
    })
  }

  @Builder
  noteSheet() {
    PlayerNoteSheetView({
      currentMs: this.currentMs,
      noteDraft: this.noteDraft,
      onDraftChange: (v: string) => {
        this.noteDraft = v;
      },
      onSave: () => {
        this.saveNoteNow();
      }
    })
  }

  private isGripLeft(): boolean {
    return SmartGrip.isLeft(this.smartGripOn, this.smartGripSide);
  }

  @Builder
  commentComposeSheet() {
    PlayerCommentComposeSheetView({
      commentPics: this.commentPics,
      commentUploading: this.commentUploading,
      commentEmoteOpen: this.commentEmoteOpen,
      commentDraft: this.commentDraft,
      onClose: () => {
        this.commentComposeOpen = false;
      },
      onRemovePic: (idx: number) => {
        const next: UploadedDynPic[] = this.commentPics.slice();
        next.splice(idx, 1);
        this.commentPics = next;
      },
      onPickPics: () => {
        Haptics.tap();
        void this.pickMainCommentPics();
      },
      onToggleEmote: () => {
        Haptics.tick();
        this.commentEmoteOpen = !this.commentEmoteOpen;
      },
      onPickEmote: (tok: string) => {
        this.commentDraft = this.commentDraft + tok;
      },
      onDraftChange: (v: string) => {
        this.commentDraft = v;
      },
      onSubmit: () => {
        this.submitComment();
      }
    })
  }

  @Builder
  dmComposeSheet() {
    PlayerDanmakuComposeSheetView({
      isLive: this.param.isLive === true,
      danmakuOn: this.danmakuOn,
      dmSendMode: this.dmSendMode,
      dmSendFontSize: this.dmSendFontSize,
      dmSendColorDec: this.dmSendColorDec,
      dmDraft: this.dmDraft,
      onOpenList: () => {
        this.dmSheetOpen = false;
        this.openDanmakuListSheet();
      },
      onOpenSettings: () => {
        Haptics.tap();
        this.dmSheetOpen = false;
        this.dmSettingsSheetOpen = true;
      },
      onToggleDanmaku: (on: boolean) => {
        Haptics.toggle(on);
        this.danmakuOn = on;
        if (!on) {
          this.dismissPickedDanmaku();
        }
        this.saveDanmakuPrefs();
        if (on && this.currentCid > 0) {
          this.ensureDanmakuForMs(Math.max(0, this.currentMs), true);
        }
      },
      onSelectMode: (mode: number) => {
        this.dmSendMode = mode;
      },
      onSelectFontSize: (fs: number) => {
        this.dmSendFontSize = fs;
      },
      onSelectColor: (dec: number) => {
        this.dmSendColorDec = dec;
      },
      onDraftChange: (v: string) => {
        this.dmDraft = v;
      },
      onSend: () => {
        this.sendDanmakuNow();
      }
    })
  }

  @Builder
  favPickSheet() {
    PlayerFavPickSheetView({
      favFolders: this.favFolders,
      selectedIds: this.favSelectedIds,
      initialIds: this.favInitialIds,
      loading: this.favLoading,
      submitting: this.favSubmitting,
      loadError: this.favLoadError,
      loadErrorMsg: this.favLoadErrorMsg,
      listMaxHeight: this.favSheetListMaxHeight(),
      onToggleFolder: (f: FavFolderItem) => {
        this.toggleFavFolderSelection(f);
      },
      onConfirm: () => {
        this.commitFavSelection(true);
      },
      onRetry: () => {
        this.openFavPickerSheet(this.favTargetMid > 0 ? this.favTargetMid : this.resolveCurrentUserMid(), this.favTargetAid);
      }
    })
  }

  private isCurrentSeasonEpisode(ep: VideoSeasonEpisode): boolean {
    if (ep.cid > 0 && this.currentCid > 0) {
      return ep.cid === this.currentCid;
    }
    return ep.bvid !== '' && ep.bvid === this.currentBvid;
  }

  private toggleEpisodeSortOrder(): void {
    this.episodeSortDesc = !this.episodeSortDesc;
    PrefsStore.saveBangumiEpisodeSortDesc(this.episodeSortDesc);
    Haptics.tick();
    Toast.info(this.episodeSortDesc ? '选集已切换为倒序' : '选集已切换为正序');
  }

  private seasonEpisodesHaveCover(): boolean {
    this.panelData.syncSeasonEpisodes(this.effectiveSeasonEpisodes());
    return this.panelData.seasonHasCover;
  }

  private currentSeasonEpisodeIndex(): number {
    this.panelData.syncSeasonEpisodes(this.effectiveSeasonEpisodes());
    return this.panelData.resolveCurrentSeasonEpIdx(this.currentBvid, this.currentCid);
  }

  private submitSubReply(): void {
    const raw: string = this.subReplyDraft.trim();
    if ((raw === '' && this.subReplyPics.length === 0) || this.subRoot === null) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可回复评论');
      return;
    }
    if (this.subReplyUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const root: CommentItem = this.subRoot;
    const childTarget: CommentItem | null = this.subReplyTarget;
    const textPart: string = raw !== '' ? raw : '[图片]';
    const finalMsg: string = formatSubReplyContent(textPart, childTarget);
    const parentId: string = childTarget !== null ? childTarget.rpid : root.rpid;
    const pics: UploadedDynPic[] = this.subReplyPics.slice();
    Haptics.confirm();
    this.commentCtrl.postComment(root.oid, root.type, finalMsg, root.rpid, parentId, pics, (ok: boolean) => {
      if (!ok) {
        return;
      }
      const posted: CommentItem | null = BiliVideoApi.lastPostedComment;
      this.subReplyDraft = '';
      this.subReplyPics = [];
      this.subReplyTarget = null;
      this.subEmoteOpen = false;
      this.subComposerOpen = false;
      this.adjustMainCommentReplyCount(root.rpid, 1, '', posted !== null && this.isUpComment(posted));
      this.commentCtrl.refreshSubRepliesAfterPost({
        root: root,
        posted: posted,
        fallbackUpMid: this.resolveCurrentOwnerMid(),
        extraUpMids: this.resolveCurrentStaffMids(),
        getActiveRootRpid: (): string => this.subRoot !== null ? this.subRoot.rpid : '',
        getCurrentList: (): CommentItem[] => this.subReplies,
        onResult: (nextList: CommentItem[], hasMore: boolean) => {
          if (nextList.length > 0) {
            this.subReplies = nextList;
            this.subHasMore = hasMore;
            this.subHasPrev = false;
            this.subLoadingPrev = false;
            this.scheduleSubAvatarScan(nextList, true);
          }
        }
      });
      if (this.subDialogOpen && this.subDialogId !== '') {
        const activeDlgId: string = this.subDialogId;
        const activeSeq: number = this.subDialogReqSeq;
        void BiliVideoApi.fetchSubCommentDialog(
          root.oid, root.type, root.rpid, activeDlgId, 0, 20, this.resolveCurrentOwnerMid(), this.resolveCurrentStaffMids()
        ).then((page: CommentDialogPage) => {
          if (!this.pageDisposed && this.subDialogOpen && activeSeq === this.subDialogReqSeq &&
            this.subRoot !== null && this.subRoot.rpid === root.rpid && page.items.length > 0) {
            this.subDialogReplies = page.items;
            this.subDialogNextMinFloor = page.nextMinFloor;
            this.subDialogNextOffset = page.nextOffset;
            this.subDialogHasMore = page.hasMore;
          }
        });
      }
    });
  }

  @Builder
  episodeListSheet() {
    PlayerEpisodeListSheetView({
      activeKind: this.resolveActiveEpisodeSheetKind(),
      tabCount: this.pickerSheetTabCount(),
      hasMultiParts: this.hasMultiParts(),
      hasSeasonEpisodes: this.hasSeasonEpisodes(),
      hasChapters: this.hasChapters(),
      isBangumi: this.detail !== null && this.detail.isBangumi === true,
      canSubscribeSeason: this.activeUgcSeasonId() > 0,
      seasonSubscribed: this.seasonSubscribed,
      seasonSubPending: this.seasonSubPending,
      seasonFavCount: this.effectiveSeasonFavCount(),
      videoTitle: this.detail !== null ? this.detail.title : '',
      seasonTitle: this.effectiveSeasonTitle() !== '' ? this.effectiveSeasonTitle() : '视频合集',
      currentBvid: this.currentBvid,
      currentCid: this.currentCid,
      currentQuality: this.currentQuality,
      currentPartIdx: this.currentPartIndex(),
      currentSeasonEpIdx: this.currentSeasonEpisodeIndex(),
      activeChapterIdx: this.activeChapterIdx,
      pagesDataRev: this.panelData.syncPages(this.detail !== null ? this.detail.pages : []),
      seasonDataRev: this.panelData.syncSeasonEpisodes(this.effectiveSeasonEpisodes()),
      metaDataRev: this.panelData.syncMeta(this.viewPoints, this.ownerCollections, this.videoTags, this.videoBgmTracks),
      chapterLocateNonce: this.chapterLocateNonce,
      episodeSortDesc: this.episodeSortDesc,
      panelData: this.panelData,
      chapterRangeLabelFn: (vp: VideoViewPoint, idx: number): string => this.chapterRangeLabel(vp, idx),
      isCurrentSeasonEpFn: (ep: VideoSeasonEpisode): boolean => this.isCurrentSeasonEpisode(ep),
      onClose: () => {
        this.episodeSheetOpen = false;
      },
      onSelectKind: (kind: string) => {
        this.episodeSheetKind = kind;
      },
      onSelectChapter: (vp: VideoViewPoint) => {
        this.seekToChapter(vp, true);
      },
      onSelectPart: (pt: VideoPagePart) => {
        this.episodeSheetOpen = false;
        this.switchPart(pt);
      },
      onSelectSeasonEp: (ep: VideoSeasonEpisode) => {
        this.episodeSheetOpen = false;
        this.switchSeasonEpisode(ep);
      },
      onToggleEpisodeSort: () => {
        this.toggleEpisodeSortOrder();
      },
      onToggleSeasonSubscribe: () => {
        this.toggleSeasonSubscribe();
      }
    })
  }

  @Builder
  subReplySheet() {
    PlayerSubReplySheetView({
      hasSubRoot: this.subRoot !== null,
      subRoot: this.subRoot !== null ? this.subRoot : EMPTY_COMMENT_ITEM,
      hasReplyTarget: this.subReplyTarget !== null,
      subReplyTarget: this.subReplyTarget !== null ? this.subReplyTarget : EMPTY_COMMENT_ITEM,
      subReplies: this.subReplies,
      subLoading: this.subLoading,
      subLoadingMore: this.subLoadingMore,
      subHasMore: this.subHasMore,
      subHasPrev: this.subHasPrev,
      subLoadingPrev: this.subLoadingPrev,
      subSortMode: this.subSortMode,
      subForceShowRoot: this.subForceShowRoot,
      highlightSubRpid: this.highlightSubRpid,
      subReplyDraft: this.subReplyDraft,
      subReplyPics: this.subReplyPics,
      subReplyUploading: this.subReplyUploading,
      subEmoteOpen: this.subEmoteOpen,
      subComposerOpen: this.subComposerOpen,
      compactSheet: this.isShortCommentViewport(),
      expandedCommentIds: this.expandedCommentIds,
      unfoldedAiCommentIds: this.unfoldedAiCommentIds,
      subDialogOpen: this.subDialogOpen,
      subDialogAnchorRpid: this.subDialogAnchorRpid,
      subDialogReplies: this.subDialogReplies,
      subDialogLoading: this.subDialogLoading,
      subDialogLoadingMore: this.subDialogLoadingMore,
      subDialogHasMore: this.subDialogHasMore,
      ownerMid: this.resolveCurrentOwnerMid(),
      enableTimestamps: this.param.isLive !== true,
      videoDurationSec: this.durationMs > 0 ? Math.floor(this.durationMs / 1000) : 0,
      scroller: this.subListScroller,
      dialogScroller: this.subDialogScroller,
      isUpCommentFn: (c: CommentItem): boolean => this.isUpComment(c),
      isAiFoldedFn: (c: CommentItem, key: string): boolean => this.isAiFolded(c, key),
      onClose: () => {
        this.reopenSubSheetOnReturn = false;
        this.closeSubReplySheet(true);
      },
      onUnfoldAi: (key: string) => {
        this.unfoldAiComment(key);
      },
      onBlockAiUser: (c: CommentItem) => {
        this.blockAiCommentUser(c, false);
      },
      onBlockUser: (c: CommentItem) => {
        this.blockAiCommentUser(c, true);
      },
      onOpenUpSpace: (c: CommentItem) => {
        const up: UpSpaceRouteParam | null = buildCommentUpSpaceRoute(c);
        if (up !== null) {
          Haptics.tap();
          this.reopenSubSheetOnReturn = this.subSheetOpen && !this.subSheetDismissing && this.subRoot !== null;
          this.closeSubReplySheet(false);
          if (this.isFullscreen) {
            this.isFullscreen = false;
            this.infoPanelMounted = true;
            void SafeArea.setFullscreenPlayer(false, false, false, true);
          }
          this.stack.pushPathByName('up_space', up);
        }
      },
      onOpenLink: (link: CommentJumpLink) => {
        this.openCommentLink(link, true);
      },
      onJumpTimestamp: (ts: number, label?: string) => {
        this.jumpToCommentTimestamp(ts, label ?? '');
      },
      onToggleExpanded: (key: string) => {
        this.toggleCommentExpanded(key);
      },
      onToggleRootLike: () => {
        this.toggleSubRootLike();
      },
      onToggleRootDislike: () => {
        this.toggleSubRootDislike();
      },
      onReplyRoot: () => {
        this.subReplyTarget = null;
      },
      onToggleLike: (c: CommentItem, idx: number) => {
        this.toggleSubReplyLike(c, idx);
      },
      onToggleDislike: (c: CommentItem, idx: number) => {
        this.toggleSubReplyDislike(c, idx);
      },
      onDeleteRoot: (c: CommentItem) => {
        this.confirmDeleteMainComment(c);
      },
      onDeleteSubReply: (c: CommentItem, _idx: number) => {
        this.confirmDeleteSubReply(c);
      },
      onDeleteDialogReply: (c: CommentItem, _idx: number) => {
        this.confirmDeleteSubReply(c);
      },
      onSelectReplyTarget: (c: CommentItem) => {
        this.subReplyTarget = c;
      },
      onClearReplyTarget: () => {
        this.subReplyTarget = null;
      },
      onSelectSubSort: (mode: number) => {
        this.switchSubReplySort(mode);
      },
      onLoadMore: () => {
        this.loadMoreSubReplies();
      },
      onLoadPrev: () => {
        this.loadPrevSubReplies();
      },
      onOpenDialog: (c: CommentItem) => {
        this.openSubReplyDialog(c);
      },
      onCloseDialog: () => {
        this.resetSubDialogState();
      },
      onLoadMoreDialog: () => {
        void this.loadMoreSubReplyDialog();
      },
      onToggleDialogLike: (c: CommentItem, idx: number) => {
        this.toggleSubDialogLike(c, idx);
      },
      onToggleDialogDislike: (c: CommentItem, idx: number) => {
        this.toggleSubDialogDislike(c, idx);
      },
      onRemovePic: (idx: number) => {
        const next: UploadedDynPic[] = this.subReplyPics.slice();
        next.splice(idx, 1);
        this.subReplyPics = next;
      },
      onPickPics: () => {
        Haptics.tap();
        void this.pickSubCommentPics();
      },
      onToggleEmote: () => {
        if (!this.subEmoteOpen) {
          this.cancelKeyboardRightHold(true);
        }
        Haptics.tick();
        this.subEmoteOpen = !this.subEmoteOpen;
      },
      onPickEmote: (tok: string) => {
        this.subReplyDraft = this.subReplyDraft + tok;
      },
      onDraftChange: (v: string) => {
        this.subReplyDraft = v;
      },
      onSubmit: () => {
        this.submitSubReply();
      },
      onOpenComposer: () => {
        this.cancelKeyboardRightHold(true);
        this.subComposerOpen = true;
      },
      onCloseComposer: () => {
        this.subEmoteOpen = false;
        this.subComposerOpen = false;
      },
      onPreImeKeyEvent: (ev: KeyEvent): boolean => this.handlePlayerPreImeKeyEvent(ev),
      onKeyEventForward: (ev: KeyEvent): boolean => this.handlePlayerKeyEvent(ev)
    })
  }

  private sheetViewportWidthVp(): number {
    if (this.isFullscreen && this.stageW > 100) {
      return Math.round(this.stageW);
    }
    return this.winWidthVp > 100 ? this.winWidthVp : 390;
  }

  private sheetViewportHeightVp(): number {
    if (this.isFullscreen && this.stageH > 100) {
      return Math.round(this.stageH);
    }
    return this.winHeightVp > 100 ? this.winHeightVp : 844;
  }

  /**
   * 播放工具类半模态统一配置：
   * - 横屏宽窗（w >= 600 && w > h）使用原生 SheetType.SIDE 右侧全高抽屉，彻底消除居中弹窗矮窗与下拉手势冲突；
   * - 宽屏竖态（折叠屏展开/平板竖屏）使用 SheetType.CENTER + FIT_CONTENT；
   * - 竖屏手机使用 SheetType.BOTTOM + 明确数值高度（上方留出播放器画幅），并完全交由 bindSheet 内置 SheetScroll 单层滚动。
   */
  private cachedSheetOpts(key: string, open: boolean, build: () => SheetOptions): SheetOptions {
    if (!open) {
      const prev: SheetOptions | undefined = this.sheetOptsCache.get(key);
      return prev !== undefined ? prev : IDLE_SHEET_OPTS;
    }
    const fresh: SheetOptions = build();
    const origDisappear: (() => void) | undefined = fresh.onDisappear;
    fresh.onDisappear = () => {
      if (origDisappear !== undefined) {
        origDisappear();
      }
      this.reconcileAfterBlockingModalClosed();
    };
    this.sheetOptsCache.set(key, fresh);
    return fresh;
  }

  private toolSheetOpts(
    onDisappear: () => void,
    titleText?: string,
    portraitMaxVp: number = 540,
    portraitRatio: number = 0.66
  ): SheetOptions {
    const w: number = this.sheetViewportWidthVp();
    const h: number = this.sheetViewportHeightVp();
    const landscapeSide: boolean = this.isFullscreen && w >= 600 && w > h;
    const portraitHeightVp: number = h < 460
      ? Math.max(220, Math.round(h * 0.86))
      : (w < 600 && w > h
        ? Math.max(220, Math.round(h * 0.86))
        : Math.max(260, Math.min(portraitMaxVp, Math.round(h * portraitRatio))));
    const sheetH: SheetSize | Length = landscapeSide ? SheetSize.LARGE : portraitHeightVp;
    const hasTitle: boolean = titleText !== undefined && titleText !== '';
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, sheetH, onDisappear, hasTitle, !landscapeSide, this.isFullscreen);
    if (landscapeSide) {
      opts.height = undefined;
      opts.preferType = SheetType.SIDE;
      opts.width = Math.max(320, Math.min(400, Math.round(w * 0.52)));
    } else {
      opts.preferType = SheetType.BOTTOM;
    }
    if (hasTitle && titleText !== undefined) {
      opts.title = { title: titleText };
    }
    return opts;
  }

  /** 轻量选择类面板（画质 / 倍速）：全屏横屏右侧抽屉，其余统一底部展开与手机端保持一致 */
  private compactSheetOpts(onDisappear: () => void, titleText: string): SheetOptions {
    const w: number = this.sheetViewportWidthVp();
    const h: number = this.sheetViewportHeightVp();
    const landscapeSide: boolean = this.isFullscreen && w >= 600 && w > h;
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, onDisappear, true, !landscapeSide, this.isFullscreen);
    if (landscapeSide) {
      opts.height = undefined;
      opts.preferType = SheetType.SIDE;
      opts.width = Math.max(300, Math.min(360, Math.round(w * 0.46)));
    } else {
      opts.preferType = SheetType.BOTTOM;
    }
    opts.title = { title: titleText };
    return opts;
  }

  /** 收藏夹多选弹窗：不注册 onWillDismiss 以保留系统原生跟手无回弹下滑关闭，在 onWillDisappear 立即触发幂等批量提交 */
  private favSheetOpts(): SheetOptions {
    const opts: SheetOptions = this.modalFitSheetOpts(() => {
      this.favSheetOpen = false;
      this.flushFavSelectionOnDismiss();
    });
    opts.dragBar = false;
    opts.onWillDisappear = () => {
      this.flushFavSelectionOnDismiss();
    };
    return opts;
  }

  /** 短输入表单类弹窗（笔记 / 评论输入 / 收藏 / 粉丝牌 / 下载）：统一底部展开，与手机端一致 */
  private modalFitSheetOpts(onDisappear: () => void): SheetOptions {
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, onDisappear, false, true, this.isFullscreen);
    opts.preferType = SheetType.BOTTOM;
    return opts;
  }

  /** 发弹幕界面（视频与直播）半模态配置：支持「高级视觉与光感」独立玻璃材质开关与输入法避让 */
  private dmComposeSheetOpts(onDisappear: () => void): SheetOptions {
    const glassActive: boolean = this.glassStrength >= 0 && this.danmakuComposeImmersive && this.hdsOn && this.materialQuality !== 'smooth';
    // 横屏矮视口（<=460vp）隐藏顶部 dragBar 腾出垂直空间，确保输入法弹起时标题栏与输入框完整可见不裁切
    const showDragBar: boolean = !(this.isFullscreen && this.sheetViewportHeightVp() <= 460);
    // 显式读取 themeDark / materialQuality / glassStrength 以确保 ArkUI 状态变更时同步刷新材质
    const _darkDep: boolean = this.themeDark;
    if (_darkDep && !glassActive) {
      return Mat.danmakuComposeSheetOpts(false, this.hdsOn, onDisappear, this.isFullscreen, showDragBar, this.glassStrength);
    }
    return Mat.danmakuComposeSheetOpts(glassActive, this.hdsOn, onDisappear, this.isFullscreen, showDragBar, this.glassStrength);
  }

  /** 长列表固定顶底栏面板（楼中楼评论 / 合集选集）：全屏横屏右侧全高抽屉，其余统一底部展开 */
  private listSheetOpts(onDisappear: () => void, portraitRatio: number): SheetOptions {
    const w: number = this.sheetViewportWidthVp();
    const h: number = this.sheetViewportHeightVp();
    const landscapeSide: boolean = this.isFullscreen && w >= 600 && w > h;
    const targetH: SheetSize | Length = landscapeSide
      ? SheetSize.LARGE
      : (h < 460
        ? Math.max(220, Math.round(h * 0.86))
        : Math.max(300, Math.min(640, Math.round(h * portraitRatio))));
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, targetH, onDisappear, false, !landscapeSide, this.isFullscreen);
    if (landscapeSide) {
      opts.height = undefined;
      opts.preferType = SheetType.SIDE;
      opts.width = Math.max(360, Math.min(440, Math.round(w * 0.52)));
    } else {
      opts.preferType = SheetType.BOTTOM;
    }
    return opts;
  }

  /**
   * 楼中楼半模态配置：
   * - 非全屏竖屏/堆叠布局：精确贴合视频画幅下方可用高度（totalH - topInset - activePortraitStageHeight），
   *   透明遮罩 + 允许直接操作上方视频，彻底避免遮挡正在播放的横屏视频画面；
   * - 非全屏宽屏左右分栏：以右侧抽屉精准覆盖右栏评论区，不遮挡左侧视频；
   * - 查看对话态侧滑/返回键优先退回楼中楼列表，而非直接关闭整个抽屉。
   */
  private subReplySheetOpts(): SheetOptions {
    const sessionGen: number = this.subSheetSessionGen;
    const onDisappear = (): void => {
      if (sessionGen !== this.subSheetSessionGen) {
        return;
      }
      this.clearSubSheetDismissFallbackTimer();
      this.subSheetDismissing = false;
      this.subSheetOpen = false;
      this.subEmoteOpen = false;
      this.subComposerOpen = false;
      if (!this.reopenSubSheetOnReturn) {
        this.resetSubDialogState();
      }
    };
    const w: number = this.sheetViewportWidthVp();
    const h: number = this.sheetViewportHeightVp();
    let opts: SheetOptions;
    if (!this.isFullscreen && this.isWideSplitLayout()) {
      const rightPanelW: number = geoSplitSubReplySheetWidth(w, this.splitStageWidth());
      opts = Mat.sheetOpts(this.hdsOn, SheetSize.LARGE, onDisappear, false, false);
      opts.height = undefined;
      opts.preferType = SheetType.SIDE;
      opts.width = rightPanelW;
      opts.maskColor = Color.Transparent;
      opts.enableOutsideInteractive = true;
    } else if (!this.isFullscreen) {
      const totalH: number = (this.rootBoxH > 100 && Math.abs(this.rootBoxH - h) <= 48) ? this.rootBoxH : h;
      const belowVideoH: number = Math.floor(totalH - this.topInset - this.activePortraitStageHeight());
      if (belowVideoH >= 240) {
        opts = Mat.sheetOpts(this.hdsOn, belowVideoH, onDisappear, false, true);
        opts.preferType = SheetType.BOTTOM;
        opts.maskColor = Color.Transparent;
        opts.enableOutsideInteractive = true;
      } else {
        opts = this.listSheetOpts(onDisappear, 0.62);
      }
    } else {
      opts = this.listSheetOpts(onDisappear, 0.74);
    }
    const isSideSheet: boolean = opts.preferType === SheetType.SIDE;
    opts.onWillSpringBackWhenDismiss = (springBackAction: SpringBackAction) => {
      // 注册 onWillDismiss 时系统默认在交互关闭松手前先回弹归位再触发 dismiss，导致下滑关闭瞬间向上抽搐；
      // 仅侧边抽屉处于表情栏/查看对话态（侧滑会被 onWillDismiss 拦截不关闭）时调用 springBack 归位
      if (isSideSheet && (this.subEmoteOpen || this.subDialogOpen ||
        (isSubReplyFabMode(PrefsStore.settings().subReplyInputMode) && this.subComposerOpen))) {
        springBackAction.springBack();
      }
    };
    opts.onWillDisappear = (): void => {
      // 仅写非 @State 标记（遵循 ArkUI 文档禁止在 onWillDisappear 中修改状态变量）
      if (sessionGen === this.subSheetSessionGen && !this.subSheetDismissing) {
        this.beginSubSheetDismiss();
      }
    };
    opts.onWillDismiss = (action: DismissSheetAction) => {
      const isBackGesture: boolean = action.reason === DismissReason.PRESS_BACK || action.reason === DismissReason.SLIDE;
      if (isBackGesture) {
        const step: SubReplyBackStep = resolveSubReplyBackStep(
          this.subEmoteOpen,
          this.subComposerOpen,
          PrefsStore.settings().subReplyInputMode,
          this.subDialogOpen
        );
        if (step === 'close_emote') {
          Haptics.tick();
          this.subEmoteOpen = false;
          return;
        }
        if (step === 'close_composer') {
          Haptics.tick();
          this.subComposerOpen = false;
          return;
        }
        if (step === 'close_dialog') {
          Haptics.tick();
          this.resetSubDialogState();
          return;
        }
      }
      // 在退场动画开始瞬间同步锁存关闭态与 isShow=false，避免 enableOutsideInteractive 期间
      // 折叠视频/状态刷新重求 bindSheet(true, newOpts) 导致已退场弹窗被二次拉起闪屏
      this.beginSubSheetDismiss();
      action.dismiss();
      this.subSheetOpen = false;
    };
    return opts;
  }

  @Builder
  dmSettingsSheet() {
    DanmakuQuickPanel({
      isLive: this.param.isLive === true,
      isStory: false,
      bottomInset: this.bottomInset,
      onSettingsChanged: () => {
        this.syncDanmakuStateFromPrefs();
      }
    })
  }

  @Builder
  dmListSheet() {
    PlayerDanmakuListSheetView({
      totalCount: this.danmakus.length,
      visibleItems: this.visibleDanmakuListItems(),
      dmListFilter: this.dmListFilter,
      dmListQuery: this.dmListQuery,
      dmListLoading: this.dmListLoading,
      dmLikeRev: this.dmLikeRev,
      canLikeFn: (dm: DanmakuItem): boolean => this.canLikeDanmaku(dm),
      isLikedFn: (dm: DanmakuItem): boolean => this.isDanmakuLiked(dm),
      likeCountFn: (dm: DanmakuItem): number => this.danmakuLikeCount(dm),
      onOpenCompose: () => {
        Haptics.tap();
        this.dmListSheetOpen = false;
        this.dmSheetOpen = true;
      },
      onSwitchFilter: (filter: string) => {
        Haptics.tick();
        this.dmListFilter = filter;
        if (filter === 'near') {
          this.dmListAnchorMs = this.currentMs;
        }
        this.fetchDanmakuLikeStatsBatch(this.visibleDanmakuListItems().slice(0, 36));
      },
      onQueryChange: (q: string) => {
        this.dmListQuery = q;
        this.fetchDanmakuLikeStatsBatch(this.visibleDanmakuListItems().slice(0, 24));
      },
      onSeekToMs: (ms: number) => {
        Haptics.tick();
        this.seekAndSync(ms, false);
        Toast.playerInfo('已跳转至 ' + Format.durationMs(ms));
      },
      onToggleLike: (dm: DanmakuItem) => {
        this.toggleDanmakuLike(dm);
      },
      onScrollRange: (start: number, end: number) => {
        const curItems: DanmakuItem[] = this.visibleDanmakuListItems();
        if (curItems.length > 0 && end >= start) {
          const from: number = Math.max(0, start);
          const to: number = Math.min(curItems.length, end + 6);
          this.fetchDanmakuLikeStatsBatch(curItems.slice(from, to));
        }
      }
    })
  }

  private buildCastRequest(): CastMediaRequest {
    const d: VideoDetailModel | null = this.detail;
    const durSec: number = this.durationMs > 0
      ? Math.floor(this.durationMs / 1000)
      : (d !== null ? d.duration : this.param.duration);
    const resolvedAid: number = this.currentAid > 0
      ? this.currentAid
      : (d !== null && d.aid > 0
        ? d.aid
        : (this.param.aid > 0 ? this.param.aid : bvToAv(this.currentBvid)));
    return {
      bvid: this.currentBvid,
      aid: resolvedAid,
      cid: this.currentCid,
      title: d !== null && d.title !== '' ? d.title : this.param.title,
      cover: d !== null && d.cover !== '' ? d.cover : this.param.cover,
      durationSec: durSec,
      startSec: Math.floor(this.currentMs / 1000),
      qn: this.currentQuality,
      danmaku: this.danmakuOn,
      isLive: false,
      roomId: 0,
      epId: this.currentEpId > 0 ? this.currentEpId : (this.param.epId ?? 0),
      seasonId: d !== null && (d.seasonId ?? 0) > 0 ? (d.seasonId ?? 0) : (this.param.seasonId ?? 0),
      fallbackDirectUrl: this.streamBundle !== null ? this.streamBundle.durlFallbackUrl : '',
      speed: this.playbackSpeed
    };
  }

  private openCastSheet(): void {
    Haptics.tap();
    this.castSheetOpen = true;
    void CastManager.shared().scanDevices();
    if (this.avCtrl !== null) {
      this.castSessionReady = this.avCtrl.getAvSession() !== null && this.avCtrl.getAvSessionType() === 'video';
      void this.avCtrl.ensureSessionReady(true).then((sess: avSession.AVSession | null) => {
        if (!this.pageDisposed) {
          this.castSessionReady = true;
          // 若系统播控已在远端投播态（例如镜像转投播或上次未断开），主动检测同步
          if (sess !== null && CastManager.shared().snapshot().protocol === 'none') {
            try {
              const outDev: avSession.OutputDeviceInfo = sess.getOutputDeviceSync();
              if (outDev.devices !== undefined && outDev.devices.length > 0 &&
                outDev.devices[0].castCategory === avSession.AVCastCategory.CATEGORY_REMOTE) {
                if (this.avCtrl !== null) {
                  this.avCtrl.pause();
                  this.avCtrl.setRemoteCastActive(true);
                }
                void CastManager.shared().handleSystemOutputDeviceChange(
                  sess,
                  avSession.ConnectionState.STATE_CONNECTED,
                  outDev,
                  this.buildCastRequest()
                );
              }
            } catch (_ge) {
            }
          }
        }
      });
    } else {
      this.castSessionReady = true;
    }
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
        if (this.avCtrl !== null) {
          this.avCtrl.setRemoteCastActive(false);
        }
        void CastManager.shared().stopCasting();
      },
      onSelectDevice: (dev: CastDevice) => {
        if (this.castState.connectingDeviceId !== '') {
          return;
        }
        Haptics.confirm();
        if (this.avCtrl !== null) {
          this.avCtrl.pause();
        }
        void CastManager.shared().castToDevice(dev, this.buildCastRequest()).then((ok: boolean) => {
          if (ok) {
            if (this.avCtrl !== null) {
              this.avCtrl.setRemoteCastActive(true);
            }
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
      isLive: false,
      isFullscreen: this.isFullscreen,
      isPortraitFullscreen: this.isPortraitFullscreen(),
      canSwitchFsOrientation: this.canSwitchFsOrientationNow(),
      verticalLandscapeFsBtn: this.verticalLandscapeFsBtn,
      playerFsOrientSwitchBtn: this.playerFsOrientSwitchBtn,
      currentQualityLabel: this.resolvedQualityBadgeText(),
      isHdrActive: this.isHdrActive,
      sdrFullColorMode: this.playbackRev >= 0 ? PrefsStore.settings().sdrFullColorMode : SDR_FULL_COLOR_OFF,
      sdrFullColorEffective: this.colorPlan.effectiveMode,
      aiHdrSupported: SafeArea.isDisplayAiHdrSupported(),
      vpeHardwareSupported: isVpeSdr2HdrHardwareSupported(),
      playbackSpeed: this.playbackSpeed,
      videoW: this.videoW,
      videoH: this.videoH,
      aspectMode: this.aspectMode,
      audioOnlyMode: this.audioOnlyMode,
      screenLocked: this.screenLocked,
      keepScreenOn: this.playbackRev >= 0 ? PrefsStore.settings().keepScreenOn : true,
      vrModeActive: this.vrModeActive,
      isVideoZoomed: this.isVideoZoomed(),
      videoScale: this.videoScale,
      isCasting: this.castState.protocol !== 'none',
      videoMirrored: this.videoMirrored,
      sponsorTileLabel: this.sponsorToolTileLabel(),
      sponsorTileActive: this.sponsorDraftStartSec >= 0 || this.sponsorSegments.length > 0,
      aiSummaryActive: this.isBottomDualColumnPanel()
        ? this.effectiveDualRightTab() === 'ai'
        : this.activeTab === 'ai',
      dafeiyuTileLabel: this.dafeiyuToolTileLabel(),
      aiCommentFilterMode: this.aiCommentFilterMode,
      autoSystemPipEnabled: this.autoSystemPipEnabled,
      commentOid: this.loadedCommentOid !== '' ? this.loadedCommentOid : (this.currentAid > 0 ? String(this.currentAid) : ''),
      dafeiyuToolboxToggleTick: this.dafeiyuToolboxToggleTick,
      vrFovDeg: this.vrFovDeg,
      vrProjectionMode: this.vrProjectionMode,
      vrGyroOn: this.vrGyroOn,
      subtitleTracks: this.subtitleTracks,
      hasSubtitleCues: this.subtitleCues.length > 0,
      subtitleOn: this.subtitleOn,
      activeSubIdx: this.activeSubIdx,
      secondarySubIdx: this.secondarySubIdx,
      subtitleBottomOffsetFs: this.playbackRev >= 0 ? PrefsStore.settings().subtitleBottomOffsetFs : 9,
      playerSubtitleBtnMode: this.playerSubtitleBtnMode,
      playerSubtitleBtnTapMode: this.playerSubtitleBtnTapMode,
      centerPlayBtn: this.centerPlayBtn,
      asrConfigured: this.isAsrConfigured(),
      asrLoading: this.aiAsrLoading,
      asrStatusHint: this.aiAsrHint,
      hasAsrTrack: this.hasAsrSubtitleTrack(),
      autoRotateMode: this.autoRotateMode,
      autoRotateLargeScreenFs: this.autoRotateLargeScreenFs,
      autoRotateReturnComments: this.autoRotateReturnComments,
      progressBarMode: this.currentProgressBarMode(),
      fullscreenClockMode: this.normalizeFsClockMode(),
      fullscreenClockShowTime: this.isFsStatusTimeEnabled(),
      fullscreenClockShowBattery: this.isFsStatusBatteryEnabled(),
      fullscreenClockShowNetwork: this.isFsStatusNetworkEnabled(),
      fullscreenStatusSide: resolveFsStatusQuickSide(this.playerLayout()),
      playLoopMode: this.playLoopMode,
      sleepRemainSec: this.sleepRemainSec,
      sleepModeMin: this.sleepModeMin,
      sleepCustomEditorOpen: this.sleepCustomEditorOpen,
      sleepCustomInput: this.sleepCustomInput,
      bottomInset: this.bottomInset,
      liked: this.liked,
      coined: this.coined,
      coinedCount: this.coinedCount,
      coinCharging: this.coinCharging,
      faved: this.faved,
      watchLater: this.watchLater,
      tripleCharging: this.tripleCharging,
      likeCount: this.likeCount,
      coinCount: (this.detail !== null ? this.detail.coinCount : 0) + this.coinCountDelta,
      favoriteCount: this.detail !== null ? this.detail.favoriteCount : 0,
      shareCount: this.shareCount,
      showNotInterested: this.currentBvid !== '' || this.currentAid > 0,
      notInterestedMarked: this.isCurrentVideoDisliked(),
      notInterestedAutoNext: this.playbackRev >= 0 ? PrefsStore.settings().notInterestedAutoNext : true,
      currentVideoKey: resolvePlayerMoreFeedbackMeta(this.currentBvid, this.currentAid, this.detail, this.param).videoKey,
      currentVideoTitle: resolvePlayerMoreFeedbackMeta(this.currentBvid, this.currentAid, this.detail, this.param).title,
      currentOwnerName: resolvePlayerMoreFeedbackMeta(this.currentBvid, this.currentAid, this.detail, this.param).ownerName,
      currentOwnerMid: resolvePlayerMoreFeedbackMeta(this.currentBvid, this.currentAid, this.detail, this.param).ownerMid,
      currentZoneName: resolvePlayerMoreFeedbackMeta(this.currentBvid, this.currentAid, this.detail, this.param).zoneName,
      onOpenQualitySheet: () => {
        Haptics.tap();
        this.moreSheetOpen = false;
        this.qualitySheetOpen = true;
      },
      onApplySpeed: (sp: number) => {
        this.moreSheetOpen = false;
        this.applySpeed(sp);
      },
      onSetSdrFullColorMode: (mode: string) => {
        this.applySdrFullColorMode(mode);
      },
      onApplyAspectMode: (m: string) => {
        this.applyAspectMode(m);
      },
      onApplyVideoScalePreset: (sc: number) => {
        this.applyVideoScalePreset(sc);
      },
      onOpenCast: () => {
        this.moreSheetOpen = false;
        this.openCastSheet();
      },
      onToggleAudioOnly: () => {
        this.moreSheetOpen = false;
        void this.toggleAudioOnlyMode();
      },
      onOpenMusicPlayer: () => {
        this.moreSheetOpen = false;
        this.handoffToBackgroundListen(true);
      },
      onToggleVrMode: () => {
        this.moreSheetOpen = false;
        this.toggleVrMode();
      },
      onToggleMirror: () => {
        Haptics.tick();
        this.videoMirrored = !this.videoMirrored;
        this.vrCtrl.setMirrored(this.videoMirrored);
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
        this.syncKeepScreenOnState(true);
        Toast.playerOk(nextOn ? '已开启播放时保持屏幕常亮' : '已关闭播放常亮，将按系统时间息屏');
      },
      onOpenDmSettings: () => {
        this.moreSheetOpen = false;
        this.dmSettingsSheetOpen = true;
      },
      onOpenDanmakuList: () => {
        this.moreSheetOpen = false;
        this.openDanmakuListSheet();
      },
      onOpenNoteSheet: () => {
        Haptics.tap();
        this.moreSheetOpen = false;
        this.noteSheetOpen = true;
      },
      onOpenAiSummary: () => {
        this.openAiSummaryFromMoreSheet();
      },
      onOpenSponsorSubmit: () => {
        this.moreSheetOpen = false;
        this.openSponsorSubmitSheet(false);
      },
      onToggleDafeiyuToolbox: () => {
        Haptics.tick();
        this.dafeiyuToolboxToggleTick += 1;
      },
      onOpenInAppMiniWindow: () => {
        this.moreSheetOpen = false;
        void this.openInAppMiniWindow();
      },
      onTriggerPiP: () => {
        this.moreSheetOpen = false;
        this.triggerPiP();
      },
      onToggleAutoSystemPip: () => {
        this.toggleAutoSystemPipSetting();
      },
      onOpenShareSheet: () => {
        this.moreSheetOpen = false;
        this.openShareSheet();
      },
      onCopyLink: () => {
        const link: string = 'https://www.bilibili.com/video/' + this.currentBvid;
        if (Format.copyText(link)) {
          Haptics.success();
          Toast.ok('已复制视频链接');
        }
        this.moreSheetOpen = false;
      },
      onOpenCoverPreview: () => {
        const cov: string = this.detail !== null && this.detail.cover !== '' ? this.detail.cover : this.param.cover;
        if (cov !== '') {
          this.moreSheetOpen = false;
          HeroTransition.openBigImage(this.getUIContext(), cov, '', 0);
        }
      },
      onCaptureVideoFrame: () => {
        void this.captureCurrentVideoFrame(true);
      },
      onOpenLayoutCustom: () => {
        this.moreSheetOpen = false;
        this.fsFloatingPanel = '';
        if (this.isFullscreen || this.isWideSplitLayout()) {
          this.controlsVisible = true;
          this.clearHideTimer();
          this.layoutAdjustOpen = true;
        } else {
          this.stack.pushPathByName('settings_player_layout', null);
        }
      },
      onSwitchFullscreenOrientation: () => {
        this.moreSheetOpen = false;
        this.switchFullscreenOrientation(this.isPortraitFullscreen() ? 'landscape' : 'portrait');
      },
      onToggleVerticalLandscapeFsBtn: () => { playerToggleVerticalLandscapeFsSetting(); },
      onTogglePlayerFsOrientSwitchBtn: () => { playerToggleFsOrientSwitchSetting(); },
      onOpenActionBarCustom: () => {
        this.moreSheetOpen = false;
        this.fsFloatingPanel = '';
        this.actionBarSheetOpen = true;
      },
      onStartTripleCharge: (holdMs: number) => {
        this.startTripleCharge(holdMs);
      },
      onStopTripleCharge: () => {
        this.stopTripleCharge();
      },
      onLike: () => {
        this.handleLike();
      },
      onOpenCoinSheet: () => {
        this.moreSheetOpen = false;
        this.openCoinSheet();
      },
      onStartCoinCharge: () => {
        this.startCoinCharge();
      },
      onStopCoinCharge: () => {
        this.stopCoinCharge();
      },
      onOpenFavSheet: () => {
        this.moreSheetOpen = false;
        this.openFavSheet(false);
      },
      onLongPressFavSheet: () => {
        this.moreSheetOpen = false;
        this.openFavSheet(true);
      },
      onTriple: () => {
        this.handleTriple();
      },
      onAddWatchLater: () => {
        this.handleWatchLater();
      },
      onBatchBlockAiMids: (mids: number[]) => {
        this.batchBlockAiCommentMids(mids);
      },
      onOpenDafeiyuSettings: () => {
        this.moreSheetOpen = false;
        this.dafeiyuToolboxToggleTick = 0;
        if (this.isFullscreen) {
          this.isFullscreen = false;
          this.infoPanelMounted = true;
          this.panelFsOpacity = 1;
          void SafeArea.setFullscreenPlayer(false, false, false, true);
        }
        this.stack.pushPathByName('settings_dafeiyu', null);
      },
      onSetVrProjection: (pm: number) => {
        this.setVrProjection(pm);
      },
      onToggleVrGyro: () => {
        this.toggleVrGyro();
      },
      onRecenterVrView: () => {
        this.recenterVrView();
      },
      onExportSubtitles: (fmt: 'srt' | 'vtt') => {
        this.exportSubtitles(fmt);
      },
      onSelectSubtitleTrack: (idx: number) => {
        void this.selectSubtitleTrack(idx);
      },
      onSelectSecondarySubtitleTrack: (idx: number) => {
        void this.selectSecondarySubtitleTrack(idx);
      },
      onTriggerAsr: (forceRefresh: boolean) => {
        void this.triggerManualAsrSubtitle(forceRefresh, true);
      },
      onOpenAsrSettings: () => {
        this.openAsrSettingsFromPlayer();
      },
      onOpenSubtitleStyleSheet: () => {
        this.openSubtitleSheet('style');
      },
      onSetPlayerSubtitleBtnMode: (mode: string) => {
        playerSetSubtitleBtnMode(mode);
      },
      onSetPlayerSubtitleBtnTapMode: (mode: string) => {
        playerSetSubtitleBtnTapMode(mode);
      },
      onToggleCenterPlayBtn: () => {
        playerToggleCenterPlayBtn();
      },
      onSetAutoRotateMode: (rm: string) => {
        this.setAutoRotateMode(rm);
      },
      onToggleAutoRotateLargeScreenFs: () => {
        this.toggleAutoRotateLargeScreenFs();
      },
      onToggleAutoRotateReturnComments: () => {
        this.toggleAutoRotateReturnComments();
      },
      onToggleHideProgressBar: () => {
        this.toggleHideProgressBarQuick();
      },
      onSetProgressBarMode: (pm: string) => {
        this.setProgressBarMode(pm);
      },
      onSetFullscreenClockMode: (cm: string) => {
        this.setFullscreenClockMode(cm);
      },
      onToggleFullscreenStatusItem: (item: 'time' | 'battery' | 'network') => {
        this.toggleFullscreenStatusItem(item);
      },
      onSetFullscreenStatusSide: (side: 'top_right' | 'top_left') => {
        this.setFullscreenStatusSide(side);
      },
      onSetLoopMode: (lm: string) => {
        this.setLoopMode(lm);
      },
      onSelectSleepPreset: (sm: number) => {
        this.sleepCustomEditorOpen = false;
        this.setSleepTimer(sm);
      },
      onToggleSleepCustomEditor: () => {
        Haptics.tap();
        this.sleepCustomEditorOpen = !this.sleepCustomEditorOpen;
        if (this.sleepCustomEditorOpen) {
          if (this.isCustomSleepActive()) {
            this.sleepCustomInput = String(this.sleepModeMin);
          } else if (this.sleepCustomInput.trim() === '') {
            this.sleepCustomInput = '45';
          }
        }
      },
      onAdjustCustomSleepDraft: (delta: number) => {
        this.adjustCustomSleepDraft(delta);
      },
      onSleepCustomInputChange: (val: string) => {
        this.sleepCustomInput = val;
      },
      onApplyCustomSleepTimer: () => {
        this.applyCustomSleepTimer();
      },
      onToggleNotInterestedAutoNext: (enabled: boolean) => {
        setNotInterestedAutoNextPref(enabled);
      },
      onSubmitNotInterested: (reason: VideoNotInterestedReason) => {
        this.handleCurrentVideoNotInterested(reason);
      }
    })
  }

  /** 是否启用播放画面悬浮控制按钮沉浸光感（默认关闭保留原始黑色模糊，需外观皮肤为沉浸光感且非流畅档；HDR/全彩活跃期绕开视频上方模糊以保持 HWC 硬件直通） */
  private isPlayerControlsImmersiveActive(): boolean {
    if (shouldBypassVideoStageBlurForHdr(this.isHdrActive, this.colorPlan.effectiveMode)) {
      return false;
    }
    return this.glassStrength >= 0 && this.playerGlassTier.length > 0 && this.playerControlsImmersive && this.hdsOn && this.materialQuality !== 'smooth';
  }

  /** 是否在视频画面控制区域挂载 API 26 原生 ImmersiveMaterial TabBar 作用域 */
  private useNativeVideoCtrlGlass(): boolean {
    return !this.isMinimalControlChrome() && this.isPlayerControlsImmersiveActive() && Mat.useNativeGlass(this.hdsOn, true, this.materialQuality);
  }

  private ctrlBottomRow2Layout(): PlayerBottomRow2Layout {
    const slots: ResolvedPlayerControlSlots = this.resolvedControlSlots();
    const canEp: boolean = this.canSwitchEpisodeList();
    const qualityTxt: string = this.resolvedQualityBadgeText();
    const layout: PlayerControlLayoutConfig = this.playerLayout();
    return geoPlayerBottomRow2Layout({
      stageW: this.effectiveStageW(),
      sidePadLeft: this.controlsBottomHorizontalPad(true),
      sidePadRight: this.controlsBottomHorizontalPad(false),
      isFullscreen: this.isFullscreen,
      isWideFullscreenBar: this.isWideFullscreenBar(),
      canSwitchEpisode: canEp,
      episodeBadgeLen: canEp ? this.episodePickerBadgeText().length : 0,
      hasMergedDanmaku: slots.bottomMergedDanmaku,
      hasSendDmOnly: !slots.bottomMergedDanmaku && slots.bottomSendDmOnly,
      hasQuality: this.param.isLive !== true && slots.bottomQuality,
      qualityBadgeLen: qualityTxt.length,
      hasSpeed: this.param.isLive !== true && slots.bottomSpeed,
      hasSubtitle: this.param.isLive !== true && slots.bottomSubtitle,
      hasAspect: this.param.isLive !== true && slots.bottomAspect,
      hasCast: this.param.isLive !== true && slots.bottomCast,
      hasScreenshot: this.param.isLive !== true && slots.bottomScreenshot,
      hasOrientSwitch: this.shouldShowControlBarOrientSwitch(),
      orientHasLabel: this.shouldShowControlBarOrientLabel(),
      controlScalePct: layout.controlScalePct,
      minimalChrome: layout.controlChromeStyle === 'minimal'
    });
  }

  private ctrlVerticalMetrics(): PlayerControlVerticalMetrics {
    const hasOnlineRow: boolean = this.onlinePillPlacement().topSecondLeft ||
      this.onlinePillPlacement().topSecondRight ||
      this.showFsClockInSecondRow();
    const twoRow: boolean = this.useTwoRowBottomBar();
    const row2: PlayerBottomRow2Layout = this.ctrlBottomRow2Layout();
    const layout: PlayerControlLayoutConfig = this.playerLayout();
    return geoPlayerControlVerticalMetrics({
      stageH: this.effectiveStageH(),
      isFullscreen: this.isFullscreen,
      isWideFullscreenBar: this.isWideFullscreenBar(),
      topPadVp: this.topControlsBarPadTop(),
      bottomPadVp: this.effectiveControlsBottomPad(),
      ctrlTopRowH: Math.max(this.ctrlTopBackSize(), this.ctrlTopActionSize()),
      hasTopSecondRow: hasOnlineRow,
      hasVrRow: this.vrModeActive && !this.audioOnlyMode,
      hasChapters: this.hasChapters() && !this.audioOnlyMode,
      hasHighEnergy: this.shouldShowHighEnergyBar(),
      useTwoRowBottomBar: twoRow,
      hideProgressBar: this.hidePlayerProgressBar,
      useNativeGlass: this.useNativeVideoCtrlGlass(),
      ctrlBotPlaySize: twoRow ? row2.playSize : this.ctrlBotPlaySize(),
      ctrlBotFsHeight: twoRow ? row2.fsBtnHeight : this.ctrlBotFsSize(),
      controlScalePct: layout.controlScalePct,
      minimalChrome: layout.controlChromeStyle === 'minimal'
    });
  }

  private playerTopCtrlHostHeight(): number {
    return this.ctrlVerticalMetrics().topHostHeight;
  }

  private playerBottomRow2HostHeight(): number {
    return this.ctrlVerticalMetrics().row2HostHeight;
  }

  @Builder
  onlineWatchingPill(allowShrink: boolean, inScope: boolean = false) {
    Row({ space: this.isWideFullscreenBar() ? 5 : 4 }) {
      Row()
        .width(this.ctrlMetrics().onlineDotSize)
        .height(this.ctrlMetrics().onlineDotSize)
        .borderRadius(this.ctrlMetrics().onlineDotSize / 2)
        .backgroundColor('#34D399')
        .flexShrink(0)
      Text(this.onlineTotal.trim() + '人在看')
        .fontSize(this.ctrlMetrics().onlineFont)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.ctrlFg(inScope, '#E6FFFFFF', true))
        .textShadow(this.ctrlMinTextShadow())
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ minWidth: 0 })
        .flexShrink(allowShrink ? 1 : 0)
    }
    .id('player_online_watching_pill')
    .padding({
      left: this.ctrlMetrics().onlinePadH,
      right: this.ctrlMetrics().onlinePadH,
      top: this.ctrlMetrics().onlinePadV,
      bottom: this.ctrlMetrics().onlinePadV
    })
    .borderRadius(Tokens.rPill)
    .backgroundColor(this.ctrlBg(inScope, '#55000000'))
    .backgroundEffect(this.ctrlEffect(inScope, true))
    .border(this.ctrlBorder(inScope))
    .shadow(this.ctrlShadow(inScope))
    .systemMaterial(this.ctrlMaterial(false, inScope))
    .alignItems(VerticalAlign.Center)
    .constraintSize({ minWidth: 0, maxWidth: this.ctrlMetrics().onlineMaxWidth })
    .flexShrink(allowShrink ? 1 : 0)
  }

  /** 底栏二合一弹幕控制胶囊：将原顶栏「弹幕开关 + 样式设置」与底栏「发弹幕」合并为一处，彻底释放顶部标题空间 */
  @Builder
  mergedBottomDanmakuPill(inScope: boolean = false) {
    Row({ space: 0 }) {
      Text(this.danmakuOn ? '弹' : '弹关')
        .fontSize(this.ctrlBottomRow2Layout().pillFont)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.danmakuOn ? Tokens.accent : this.ctrlSubFg(inScope, '#CCFFFFFF'))
        .textShadow(this.ctrlMinTextShadow())
        .maxLines(1)
        .padding({
          left: this.ctrlBottomRow2Layout().mergedDmPadLeft,
          right: this.ctrlBottomRow2Layout().mergedDmPadRight,
          top: this.ctrlBottomRow2Layout().pillPadV,
          bottom: this.ctrlBottomRow2Layout().pillPadV
        })
        .onClick(() => {
          this.toggleDanmakuQuick();
        })
        .gesture(
          LongPressGesture({ repeat: false, duration: 350 })
            .onAction(() => {
              Haptics.tap();
              this.dmSettingsSheetOpen = true;
            })
        )

      if (this.ctrlBottomRow2Layout().showMergedDmGear) {
        Row()
          .width(0.5)
          .height(this.isWideFullscreenBar() ? 15 : 12)
          .backgroundColor(Mat.videoCtrlDivider(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality))

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.gearshape'))
            .fontSize(this.ctrlBottomRow2Layout().compactTier >= 3 ? Math.min(13, this.ctrlTopGearIcon()) : this.ctrlTopGearIcon())
            .maxFontScale(1.15)
            .fontColor([this.ctrlIconColor(inScope, '#E6FFFFFF')])
            .symbolShadow(this.ctrlMinSymbolShadow())
        }
        .width(this.ctrlBottomRow2Layout().mergedDmGearSize)
        .height(this.ctrlBottomRow2Layout().mergedDmGearHeight)
        .accessibilityText('弹幕设置')
        .onClick(() => {
          Haptics.tap();
          this.dmSettingsSheetOpen = true;
        })
      }

      Row()
        .width(0.5)
        .height(this.isWideFullscreenBar() ? 15 : 12)
        .backgroundColor(Mat.videoCtrlDivider(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality))

      Row({ space: 5 }) {
        SymbolGlyph($r('sys.symbol.message'))
          .fontSize(this.ctrlBottomRow2Layout().pillIcon)
          .maxFontScale(1.15)
          .fontColor([this.ctrlIconColor(inScope, '#E6FFFFFF')])
          .symbolShadow(this.ctrlMinSymbolShadow())
        if (this.ctrlBottomRow2Layout().showSendDmLabel) {
          Text('发弹幕')
            .fontSize(this.ctrlBottomRow2Layout().pillFont)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.ctrlFg(inScope, '#E6FFFFFF'))
            .textShadow(this.ctrlMinTextShadow())
            .maxLines(1)
        }
      }
      .padding({
        left: this.ctrlBottomRow2Layout().mergedDmMsgPadLeft,
        right: this.ctrlBottomRow2Layout().mergedDmMsgPadRight,
        top: this.ctrlBottomRow2Layout().pillPadV,
        bottom: this.ctrlBottomRow2Layout().pillPadV
      })
      .alignItems(VerticalAlign.Center)
      .accessibilityText('发送弹幕')
      .onClick(() => {
        Haptics.tap();
        this.dmSheetOpen = true;
      })
    }
    .borderRadius(Tokens.rPill)
    .backgroundColor(this.ctrlBg(inScope, '#66000000'))
    .backgroundEffect(this.ctrlEffect(inScope))
    .border(this.ctrlBorder(inScope, { width: 0.5, color: '#29FFFFFF' }))
    .shadow(this.ctrlShadow(inScope))
    .systemMaterial(this.ctrlMaterial(true, inScope))
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
  }

  private shouldShowCenterPlayOrb(): boolean {
    return !this.screenLocked && !this.isUiPlaying() && !this.isBuffering && this.playError === '' && !this.audioOnlyMode &&
      !this.dataSaverHold && !this.cellularConfirmHold &&
      this.centerPlayBtn && !(this.silentPausedByDoubleTap && this.doubleTapSilentPause && !this.controlsVisible);
  }

  @Builder
  playerCenterPlayOrb(inScope: boolean) {
    if (this.centerPlayBtnMinimal || this.isMinimalControlChrome()) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.play_fill'))
          .fontSize(this.ctrlMetrics().centerPlayMinimalIcon)
          .maxFontScale(1.15)
          .fontColor(['#F2FFFFFF'])
          .symbolShadow(Mat.videoMinimalSymbolShadow())
      }
      .id('player_center_play_minimal')
      .accessibilityText('播放')
      .width(this.ctrlMetrics().centerPlayOrbSize)
      .height(this.ctrlMetrics().centerPlayOrbSize)
      .clip(false)
      .backgroundColor(Color.Transparent)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.88 })
      .transition(Motion.playOrbTransition(this.animationSpeed))
      .onClick(() => {
        Haptics.tap();
        this.handleUserPlayPause(true);
      })
    } else {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.play_fill'))
          .fontSize(this.ctrlMetrics().centerPlayOrbIcon)
          .maxFontScale(1.15)
          .fontColor([Mat.videoCtrlIcon(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, '#F2FFFFFF')])
      }
      .id('player_center_play_orb')
      .accessibilityText('播放')
      .width(this.ctrlMetrics().centerPlayOrbSize)
      .height(this.ctrlMetrics().centerPlayOrbSize)
      .borderRadius(this.ctrlMetrics().centerPlayOrbSize / 2)
      .backgroundColor(Mat.videoCtrlBg(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, '#73000000'))
      .backgroundEffect(Mat.videoCtrlEffect(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality))
      .border(Mat.videoCtrlBorder(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, { width: 1, color: '#40FFFFFF' }))
      .shadow(Mat.videoCtrlShadow(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality))
      .systemMaterial(Mat.videoCtrl(this.isPlayerControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
      .transition(inScope ? TransitionEffect.IDENTITY : Motion.playOrbTransition(this.animationSpeed))
      .onClick(() => {
        Haptics.tap();
        this.handleUserPlayPause(true);
      })
    }
  }

  @Builder
  playerCenterPlayTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.playerCenterPlayOrb(true)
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
  playerLockOrb(inScope: boolean, side: 'left' | 'right') {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph(this.screenLocked ? $r('sys.symbol.lock_fill') : $r('sys.symbol.lock_open'))
        .fontSize(this.ctrlMetrics().lockOrbIcon)
        .maxFontScale(1.15)
        .fontColor([this.screenLocked
          ? Tokens.accent
          : this.ctrlIconColor(inScope, '#FFFFFF')])
        .symbolShadow(this.ctrlMinSymbolShadow())
    }
    .id(side === 'right' ? 'player_lock_btn_right' : 'player_lock_btn_left')
    .accessibilityText(this.screenLocked ? '解锁屏幕' : '锁定屏幕')
    .width(this.ctrlMetrics().lockOrbSize)
    .height(this.ctrlMetrics().lockOrbSize)
    .borderRadius(this.ctrlMetrics().lockOrbSize / 2)
    .backgroundColor(this.isMinimalControlChrome()
      ? '#40000000'
      : Mat.videoCtrlBg(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, '#73000000'))
    .backgroundEffect(this.ctrlEffect(inScope))
    .border(this.ctrlBorder(inScope))
    .shadow(this.ctrlShadow(inScope))
    .systemMaterial(this.ctrlMaterial(true, inScope))
    .responseRegion({ x: -6, y: -6, width: this.ctrlMetrics().lockOrbSize + 12, height: this.ctrlMetrics().lockOrbSize + 12 })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
    .onClick(() => {
      this.toggleScreenLock();
    })
  }

  @Builder
  playerLockOrbTabBar(side: 'left' | 'right') {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.playerLockOrb(true, side)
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
  playerTopOverlayInner(inScope: boolean) {
    Column({ space: this.ctrlVerticalMetrics().topColumnSpace }) {
      Row({ space: this.ctrlMetrics().topRowSpace }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(this.ctrlTopBackIcon())
            .maxFontScale(1.15)
            .fontColor([this.ctrlIconColor(inScope, '#FFFFFF')])
            .symbolShadow(this.ctrlMinSymbolShadow())
        }
        .id('player_back_btn')
        .accessibilityText('返回上一页')
        .width(this.ctrlTopBackSize())
        .height(this.ctrlTopBackSize())
        .borderRadius(this.ctrlTopBackSize() / 2)
        .backgroundColor(this.ctrlBg(inScope, '#55000000'))
        .backgroundEffect(this.ctrlEffect(inScope))
        .border(this.ctrlBorder(inScope))
        .shadow(this.ctrlShadow(inScope))
        .systemMaterial(this.ctrlMaterial(true, inScope))
        .responseRegion({ x: -6, y: -6, width: this.ctrlTopBackSize() + 12, height: this.ctrlTopBackSize() + 12 })
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          this.handleBackAction();
        })

        if (this.shouldShowHomeButton()) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.house'))
              .fontSize(this.ctrlMetrics().topHomeIcon)
              .maxFontScale(1.15)
              .fontColor([this.ctrlIconColor(inScope, '#FFFFFF')])
              .symbolShadow(this.ctrlMinSymbolShadow())
          }
          .id('player_back_home_btn')
          .accessibilityText('返回首页')
          .width(this.ctrlMetrics().topHomeSize)
          .height(this.ctrlMetrics().topHomeSize)
          .borderRadius(this.ctrlMetrics().topHomeSize / 2)
          .backgroundColor(this.ctrlBg(inScope, '#55000000'))
          .backgroundEffect(this.ctrlEffect(inScope))
          .border(this.ctrlBorder(inScope))
          .shadow(this.ctrlShadow(inScope))
          .systemMaterial(this.ctrlMaterial(true, inScope))
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            this.handleBackHomeAction();
          })
        }

        // 全屏状态胶囊（左上角模式：置于返回/首页键右侧、标题左侧；窄屏或经典拥挤顶栏自动回落二行左，同步极简态与缩放）
        if (this.fsStatusPlacement().topInlineLeft) {
          PlayerFsClockTopBarPill({
            status: this.fsStatus,
            showTime: this.isFsStatusTimeEnabled(),
            showBattery: this.isFsStatusBatteryEnabled(),
            showNetwork: this.isFsStatusNetworkEnabled(),
            wideBar: this.isWideFullscreenBar(),
            singleItemFont: this.ctrlTopPillFont(),
            pillPadV: this.ctrlTopPillPadV(),
            inScope: inScope,
            immersiveActive: this.isPlayerControlsImmersiveActive(),
            themeDark: this.themeDark,
            materialQuality: this.materialQuality,
            minimalChrome: this.isMinimalControlChrome(),
            controlScale: this.ctrlMetrics().scale
          })
        }

        if (this.showTopBarTitle()) {
          Text(this.detail !== null ? this.detail.title : this.param.title)
            .fontSize(this.ctrlTopTitleFont())
            .maxFontScale(1.18)
            .fontWeight(this.isFullscreen ? FontWeight.Bold : FontWeight.Medium)
            .fontColor('#FFFFFF')
            .textShadow(this.ctrlMinTextShadow())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .layoutWeight(1)
          if (this.onlinePillPlacement().topInline) {
            this.onlineWatchingPill(false, inScope)
          }
        } else {
          if (this.onlinePillPlacement().topInline) {
            this.onlineWatchingPill(true, inScope)
          }
          Blank()
        }

        if (this.resolvedControlSlots().topDanmakuCount) {
          Text(Format.count(this.danmakus.length) + ' 弹幕')
            .fontSize(this.ctrlMetrics().topDanmakuCountFont)
            .maxFontScale(1.15)
            .fontColor(this.ctrlFg(inScope, '#E6FFFFFF'))
            .textShadow(this.ctrlMinTextShadow())
            .maxLines(1)
            .padding({ left: this.ctrlMetrics().topDanmakuCountPadH, right: this.ctrlMetrics().topDanmakuCountPadH, top: this.ctrlMetrics().topDanmakuCountPadV, bottom: this.ctrlMetrics().topDanmakuCountPadV })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.ctrlBg(inScope, '#55000000'))
            .backgroundEffect(this.ctrlEffect(inScope))
            .border(this.ctrlBorder(inScope))
            .shadow(this.ctrlShadow(inScope))
            .systemMaterial(this.ctrlMaterial(true, inScope))
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
            .onClick(() => {
              this.openDanmakuListSheet();
            })
        }

        if (this.param.isLive !== true && this.isPortraitVideo() && !this.isFullscreen) {
          Text('竖屏刷')
            .fontSize(this.ctrlTopPillFont())
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .textShadow(this.ctrlMinTextShadow())
            .maxLines(1)
            .padding({ left: this.ctrlTopPillPadH(), right: this.ctrlTopPillPadH(), top: this.ctrlTopPillPadV(), bottom: this.ctrlTopPillPadV() })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.ctrlBg(inScope, '#73000000'))
            .backgroundEffect(this.ctrlEffect(inScope))
            .border(this.ctrlBorder(inScope))
            .shadow(this.ctrlShadow(inScope))
            .systemMaterial(this.ctrlMaterial(true, inScope))
            .flexShrink(0)
            .onClick(() => {
              this.openCurrentInStory();
            })
        }

        // 二合一弹幕开关 + 直达样式设置胶囊（按栏位自定义动态呈现）
        if (this.resolvedControlSlots().topDanmakuCtrl) {
          Row({ space: 0 }) {
            Text(this.danmakuOn ? '弹' : '弹关')
              .id('player_top_dm_toggle_btn')
              .fontSize(this.ctrlTopPillFont())
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.danmakuOn ? Tokens.accent : this.ctrlSubFg(inScope, '#CCFFFFFF'))
              .textShadow(this.ctrlMinTextShadow())
              .maxLines(1)
              .padding({
                left: this.ctrlTopPillPadH() + 1,
                right: this.isWideFullscreenBar() ? Math.min(9, this.ctrlTopPillPadH()) : Math.min(6, this.ctrlTopPillPadH()),
                top: this.ctrlTopPillPadV(),
                bottom: this.ctrlTopPillPadV()
              })
              .onClick(() => {
                this.toggleDanmakuQuick();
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
              .height(this.isWideFullscreenBar() ? 16 : 12)
              .backgroundColor(Mat.videoCtrlDivider(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality))
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.gearshape'))
                .fontSize(this.ctrlTopGearIcon())
                .maxFontScale(1.15)
                .fontColor([this.ctrlIconColor(inScope, '#E6FFFFFF')])
                .symbolShadow(this.ctrlMinSymbolShadow())
            }
            .id('player_top_dm_settings_btn')
            .width(this.ctrlTopGearSize())
            .height(this.ctrlTopGearSize())
            .padding({ right: 2 })
            .onClick(() => {
              Haptics.tap();
              this.dmSettingsSheetOpen = true;
            })
          }
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.ctrlBg(inScope, '#66000000'))
          .backgroundEffect(this.ctrlEffect(inScope))
          .border(this.ctrlBorder(inScope))
          .shadow(this.ctrlShadow(inScope))
          .systemMaterial(this.ctrlMaterial(true, inScope))
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
        }

        if (this.isVrVideo || this.vrModeActive) {
            Text('360°')
              .fontSize(this.ctrlTopPillFont())
              .maxFontScale(1.15)
              .fontWeight(this.vrModeActive ? FontWeight.Bold : (this.isFullscreen ? FontWeight.Medium : FontWeight.Normal))
              .fontColor(this.vrModeActive ? '#FFFFFF' : this.ctrlFg(inScope, '#FFFFFF'))
              .textShadow(this.vrModeActive ? Mat.videoNoShadow() : this.ctrlMinTextShadow())
              .maxLines(1)
              .padding({ left: this.ctrlTopPillPadH(), right: this.ctrlTopPillPadH(), top: this.ctrlTopPillPadV(), bottom: this.ctrlTopPillPadV() })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.vrModeActive ? '#CCFB7299' : this.ctrlBg(inScope, '#66000000'))
              .backgroundEffect(this.vrModeActive ? undefined : this.ctrlEffect(inScope))
              .border(this.vrModeActive ? { width: 0, color: Color.Transparent } : this.ctrlBorder(inScope))
              .shadow(this.vrModeActive ? undefined : this.ctrlShadow(inScope))
              .systemMaterial(this.vrModeActive ? Mat.empty() : this.ctrlMaterial(true, inScope))
              .flexShrink(0)
              .onClick(() => {
                this.toggleVrMode();
              })
          }

          if (this.resolvedControlSlots().topQuality) {
            Text(this.resolvedQualityBadgeText())
              .id('player_top_quality_btn')
              .fontSize(this.ctrlTopPillFont())
              .maxFontScale(1.15)
              .fontWeight(this.isHdrActive ? FontWeight.Bold : (this.isFullscreen ? FontWeight.Medium : FontWeight.Normal))
              .fontColor(this.isHdrActive ? '#FFD666' : this.ctrlFg(inScope, '#FFFFFF'))
              .textShadow(this.ctrlMinTextShadow())
              .maxLines(1)
              .padding({
                left: this.ctrlTopPillPadH(),
                right: this.ctrlTopPillPadH(),
                top: this.ctrlTopPillPadV(),
                bottom: this.ctrlTopPillPadV()
              })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.ctrlBg(inScope, '#66000000'))
              .backgroundEffect(this.ctrlEffect(inScope))
              .border(this.ctrlBorder(inScope))
              .shadow(this.ctrlShadow(inScope))
              .systemMaterial(this.ctrlMaterial(true, inScope))
              .flexShrink(0)
              .onClick(() => {
                this.fsQualityAnchorX = 0;
                this.openQualityControl();
              })
          }

          if (this.resolvedControlSlots().topSpeed) {
            Text(formatSpeedBadgeText(this.playbackSpeed))
              .id('player_top_speed_btn')
              .fontSize(this.ctrlTopPillFont())
              .maxFontScale(1.15)
              .fontWeight(this.isFullscreen ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.ctrlFg(inScope, '#FFFFFF'))
              .textShadow(this.ctrlMinTextShadow())
              .maxLines(1)
              .padding({
                left: this.ctrlTopPillPadH(),
                right: this.ctrlTopPillPadH(),
                top: this.ctrlTopPillPadV(),
                bottom: this.ctrlTopPillPadV()
              })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.ctrlBg(inScope, '#66000000'))
              .backgroundEffect(this.ctrlEffect(inScope))
              .border(this.ctrlBorder(inScope))
              .shadow(this.ctrlShadow(inScope))
              .systemMaterial(this.ctrlMaterial(true, inScope))
              .flexShrink(0)
              .onClick(() => {
                this.fsSpeedAnchorX = 0;
                this.openSpeedControl();
              })
          }

          if (this.resolvedControlSlots().topSubtitle) {
              PlayerSubtitleCtrlPill({
                btnId: 'player_top_subtitle_btn',
                label: playerSubtitleCtrlBtnLabel(this.aiAsrLoading, true, this.stageW, this.isPortraitTopSubtitleCompact()),
                active: this.isSubtitleCtrlBtnActive() || this.fsFloatingPanel === 'subtitle',
                available: this.hasSubtitleOrAsrAvailable(),
                boldInactive: this.isFullscreen,
                fontSize: this.ctrlTopPillFont(),
                padH: this.ctrlTopPillPadH(),
                padV: this.ctrlTopPillPadV(),
                immersive: this.isPlayerControlsImmersiveActive(),
                inScope: inScope, themeDark: this.themeDark, materialQuality: this.materialQuality,
                minimalChrome: this.isMinimalControlChrome(),
                onTap: () => { this.handleSubtitleCtrlBtnTrigger('tap', true); },
                onLongTap: () => { this.handleSubtitleCtrlBtnTrigger('long_press', true); }
              })
          }

          if (this.resolvedControlSlots().topAspect) {
              Text(this.aspectLabel())
                .fontSize(this.ctrlTopPillFont())
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.ctrlFg(inScope, '#FFFFFF'))
                .textShadow(this.ctrlMinTextShadow())
                .maxLines(1)
                .padding({ left: this.ctrlTopPillPadH(), right: this.ctrlTopPillPadH(), top: this.ctrlTopPillPadV(), bottom: this.ctrlTopPillPadV() })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.ctrlBg(inScope, '#66000000'))
                .backgroundEffect(this.ctrlEffect(inScope))
                .border(this.ctrlBorder(inScope))
                .shadow(this.ctrlShadow(inScope))
                .systemMaterial(this.ctrlMaterial(true, inScope))
                .flexShrink(0)
                .onClick(() => {
                  this.cycleAspectRatio();
                })
          }

        // 顶栏投屏按钮（按栏位自定义动态呈现，投屏连接中自动亮起提醒）
        if (this.resolvedControlSlots().topCast) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.TV_tv'))
              .fontSize(this.ctrlMetrics().topActionIcon)
              .maxFontScale(1.15)
              .fontColor([this.castState.protocol !== 'none' ? Tokens.accent : this.ctrlIconColor(inScope, '#FFFFFF')])
              .symbolShadow(this.ctrlMinSymbolShadow())
          }
          .id('player_top_cast_btn')
          .width(this.ctrlTopActionSize())
          .height(this.ctrlTopActionSize())
          .borderRadius(this.ctrlTopActionSize() / 2)
          .backgroundColor(this.castState.protocol !== 'none' ? '#801F0F16' : this.ctrlBg(inScope, '#55000000'))
          .backgroundEffect(this.castState.protocol !== 'none' ? undefined : this.ctrlEffect(inScope))
          .border(this.castState.protocol !== 'none' ? { width: 0, color: Color.Transparent } : this.ctrlBorder(inScope))
          .shadow(this.castState.protocol !== 'none' ? undefined : this.ctrlShadow(inScope))
          .systemMaterial(this.castState.protocol !== 'none' ? Mat.empty() : this.ctrlMaterial(true, inScope))
          .flexShrink(0)
          .onClick(() => {
            this.openCastSheet();
          })
        }

        // 全屏系统时间胶囊（默认关闭；开启后在顶栏「更多」左侧显示，窄屏经典顶栏自动回落至第二行避免挤压）
        if (this.showFsClockInlineInTopBar()) {
          PlayerFsClockTopBarPill({
            status: this.fsStatus,
            showTime: this.isFsStatusTimeEnabled(),
            showBattery: this.isFsStatusBatteryEnabled(),
            showNetwork: this.isFsStatusNetworkEnabled(),
            wideBar: this.isWideFullscreenBar(),
            singleItemFont: this.ctrlTopPillFont(),
            pillPadV: this.ctrlTopPillPadV(),
            inScope: inScope,
            immersiveActive: this.isPlayerControlsImmersiveActive(),
            themeDark: this.themeDark,
            materialQuality: this.materialQuality,
            minimalChrome: this.isMinimalControlChrome(),
            controlScale: this.ctrlMetrics().scale
          })
        }

        // 可选顶栏「听音乐 / 听视频」快捷圆钮（默认关闭保持顶栏简洁；长按临时切换另一落点）
        if (playerShouldShowQuickAudioBtn(this.param.isLive === true, this.playerQuickAudioBtn)) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.audioOnlyMode ? $r('sys.symbol.headphones_fill') : $r('sys.symbol.headphones'))
              .fontSize(this.ctrlMetrics().topActionIcon)
              .maxFontScale(1.15)
              .fontColor([this.audioOnlyMode ? Tokens.accent : this.ctrlIconColor(inScope, '#FFFFFF')])
              .symbolShadow(this.ctrlMinSymbolShadow())
          }
          .id('player_top_audio_btn')
          .accessibilityText(this.audioOnlyMode
            ? '返回视频画面'
            : (this.playerAudioQuickTarget === 'music_page' ? '转为听音乐模式' : '切换听视频纯音频'))
          .width(this.ctrlTopActionSize())
          .height(this.ctrlTopActionSize())
          .borderRadius(this.ctrlTopActionSize() / 2)
          .backgroundColor(this.audioOnlyMode ? '#801F0F16' : this.ctrlBg(inScope, '#55000000'))
          .backgroundEffect(this.audioOnlyMode ? undefined : this.ctrlEffect(inScope))
          .border(this.audioOnlyMode ? { width: 0, color: Color.Transparent } : this.ctrlBorder(inScope))
          .shadow(this.audioOnlyMode ? undefined : this.ctrlShadow(inScope))
          .systemMaterial(this.audioOnlyMode ? Mat.empty() : this.ctrlMaterial(true, inScope))
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            this.handleQuickAudioBtnTrigger('tap');
          })
          .gesture(
            LongPressGesture({ repeat: false, duration: 380 })
              .onAction(() => {
                this.handleQuickAudioBtnTrigger('long_press');
              })
          )
        }

        if (this.resolvedControlSlots().topScreenshot) {
          PlayerScreenshotCtrlBtn({
            btnId: 'player_top_screenshot_btn',
            btnSize: this.ctrlTopActionSize(),
            iconSize: this.ctrlMetrics().topActionIcon,
            legacyBg: '#55000000',
            immersive: this.isPlayerControlsImmersiveActive(),
            inScope: inScope,
            themeDark: this.themeDark,
            materialQuality: this.materialQuality,
            minimalChrome: this.isMinimalControlChrome(),
            glassStrength: this.glassStrength,
            onTap: () => {
              void this.captureCurrentVideoFrame(false);
            }
          })
        }

        // 播放器「更多工具箱」
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
            .fontSize(this.ctrlMetrics().topMoreIcon)
            .maxFontScale(1.15)
            .fontColor([this.ctrlIconColor(inScope, '#FFFFFF')])
            .symbolShadow(this.ctrlMinSymbolShadow())
        }
        .id('player_more_btn')
        .accessibilityText('更多播放选项')
        .width(this.ctrlTopActionSize())
        .height(this.ctrlTopActionSize())
        .borderRadius(this.ctrlTopActionSize() / 2)
        .backgroundColor(this.ctrlBg(inScope, '#55000000'))
        .backgroundEffect(this.ctrlEffect(inScope))
        .border(this.ctrlBorder(inScope))
        .shadow(this.ctrlShadow(inScope))
        .systemMaterial(this.ctrlMaterial(true, inScope))
        .responseRegion({ x: -6, y: -6, width: this.ctrlTopActionSize() + 12, height: this.ctrlTopActionSize() + 12 })
        .flexShrink(0)
        .onClick(() => {
          Haptics.tap();
          this.dafeiyuToolboxToggleTick = 0;
          this.moreSheetOpen = true;
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.onlinePillPlacement().topSecondLeft || this.onlinePillPlacement().topSecondRight ||
        this.showFsClockInSecondRow()) {
        Row({ space: 6 }) {
          if (this.onlinePillPlacement().topSecondLeft) {
            this.onlineWatchingPill(false, inScope)
          }
          if (this.fsStatusPlacement().topSecondLeft && this.pickedDanmaku === null) {
            PlayerFsClockTopBarPill({ status: this.fsStatus, showTime: this.isFsStatusTimeEnabled(), showBattery: this.isFsStatusBatteryEnabled(), showNetwork: this.isFsStatusNetworkEnabled(), wideBar: this.isWideFullscreenBar(), singleItemFont: this.ctrlTopPillFont(), pillPadV: this.ctrlTopPillPadV(), inScope: inScope, immersiveActive: this.isPlayerControlsImmersiveActive(), themeDark: this.themeDark, materialQuality: this.materialQuality, minimalChrome: this.isMinimalControlChrome(), controlScale: this.ctrlMetrics().scale })
          }
          Blank()
          if (this.onlinePillPlacement().topSecondRight) {
            this.onlineWatchingPill(false, inScope)
          }
          if (this.fsStatusPlacement().topSecondRight && this.pickedDanmaku === null) {
            PlayerFsClockTopBarPill({ status: this.fsStatus, showTime: this.isFsStatusTimeEnabled(), showBattery: this.isFsStatusBatteryEnabled(), showNetwork: this.isFsStatusNetworkEnabled(), wideBar: this.isWideFullscreenBar(), singleItemFont: this.ctrlTopPillFont(), pillPadV: this.ctrlTopPillPadV(), inScope: inScope, immersiveActive: this.isPlayerControlsImmersiveActive(), themeDark: this.themeDark, materialQuality: this.materialQuality, minimalChrome: this.isMinimalControlChrome(), controlScale: this.ctrlMetrics().scale })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)
        .padding({
          left: (this.onlinePillPlacement().topSecondLeft && this.isCleanTitleBarMode())
            ? (this.ctrlTopBackSize() + (this.shouldShowHomeButton() ? (this.ctrlMetrics().topHomeSize + this.ctrlMetrics().topRowSpace) : 0) + this.ctrlMetrics().topRowSpace)
            : 0
        })
      }

      // 360° 全景快捷操控条（切换投影 / 陀螺仪 / 视角回正，紧凑玻璃胶囊不遮挡画面中心）
      if (this.vrModeActive && !this.audioOnlyMode) {
        Row({ space: this.isFullscreen ? 8 : 6 }) {
          Text(vrProjectionLabel(this.vrProjectionMode))
            .fontSize(this.isFullscreen ? 13.5 : 11)
            .fontWeight(FontWeight.Medium)
            .fontColor(Mat.videoCtrlFg(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF'))
            .padding({ left: this.isFullscreen ? 12 : 9, right: this.isFullscreen ? 12 : 9, top: this.isFullscreen ? 6 : 4, bottom: this.isFullscreen ? 6 : 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.videoCtrlBg(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, '#80000000'))
            .backgroundEffect(Mat.videoCtrlEffect(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality))
            .border(Mat.videoCtrlBorder(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }))
            .shadow(Mat.videoCtrlShadow(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality))
            .systemMaterial(Mat.videoCtrl(this.isPlayerControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
            .onClick(() => {
              this.setVrProjection((this.vrProjectionMode + 1) % 3);
            })
          Row({ space: 5 }) {
            Circle()
              .width(this.isFullscreen ? 7 : 6)
              .height(this.isFullscreen ? 7 : 6)
              .fill(this.vrGyroOn ? Tokens.accent : '#80FFFFFF')
            Text('陀螺仪')
              .fontSize(this.isFullscreen ? 13.5 : 11)
              .fontColor(this.vrGyroOn
                ? '#FFFFFF'
                : Mat.videoCtrlFg(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF'))
          }
          .padding({ left: this.isFullscreen ? 11 : 8, right: this.isFullscreen ? 12 : 9, top: this.isFullscreen ? 6 : 4, bottom: this.isFullscreen ? 6 : 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.vrGyroOn
            ? '#73FB7299'
            : Mat.videoCtrlBg(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, '#80000000'))
          .backgroundEffect(this.vrGyroOn ? undefined : Mat.videoCtrlEffect(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality))
          .border(this.vrGyroOn
            ? { width: 0.5, color: '#99FB7299' }
            : Mat.videoCtrlBorder(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }))
          .shadow(this.vrGyroOn ? undefined : Mat.videoCtrlShadow(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality))
          .systemMaterial(this.vrGyroOn ? Mat.empty() : Mat.videoCtrl(this.isPlayerControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.toggleVrGyro();
          })
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(this.isFullscreen ? 13.5 : 11)
              .fontColor([Mat.videoCtrlIcon(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF')])
            Text('回正')
              .fontSize(this.isFullscreen ? 13.5 : 11)
              .fontColor(Mat.videoCtrlFg(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF'))
          }
          .padding({ left: this.isFullscreen ? 11 : 8, right: this.isFullscreen ? 12 : 9, top: this.isFullscreen ? 6 : 4, bottom: this.isFullscreen ? 6 : 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.videoCtrlBg(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, '#80000000'))
          .backgroundEffect(Mat.videoCtrlEffect(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality))
          .border(Mat.videoCtrlBorder(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }))
          .shadow(Mat.videoCtrlShadow(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality))
          .systemMaterial(Mat.videoCtrl(this.isPlayerControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.recenterVrView();
          })
        }
        .padding({ left: 2, top: 2 })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({
      left: resolveFsTopSidePad(this.isLandscapeFullscreen(), this.playerLayout()),
      right: resolveFsTopSidePad(this.isLandscapeFullscreen(), this.playerLayout()),
      top: this.topControlsBarPadTop(),
      bottom: this.ctrlVerticalMetrics().topPadBottom
    })
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  playerTopOverlayTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Column() {
        this.playerTopOverlayInner(true)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Start)
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  playerChapterBarInner(inScope: boolean) {
    Row({ space: 6 }) {
      Row({ space: 5 }) {
        SymbolGlyph($r('sys.symbol.list_bullet'))
          .fontSize(this.ctrlMetrics().chapterIcon)
          .fontColor([Tokens.accent])
          .symbolShadow(this.ctrlMinSymbolShadow())
        Text(this.activeChapterPillLabel())
          .fontSize(this.ctrlMetrics().chapterFont)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.ctrlFg(inScope, '#FFFFFF'))
          .textShadow(this.ctrlMinTextShadow())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: this.isFullscreen ? 320 : 210 })
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(this.ctrlMetrics().chapterFont)
          .fontColor([this.isMinimalControlChrome() ? '#CCFFFFFF' : Mat.videoCtrlSubIcon(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, '#B3FFFFFF')])
          .symbolShadow(this.ctrlMinSymbolShadow())
      }
      .id('player_overlay_chapter_pill')
      .padding({ left: this.ctrlMetrics().chapterPadH, right: Math.max(4, this.ctrlMetrics().chapterPadH - 1), top: this.ctrlMetrics().chapterPadV, bottom: this.ctrlMetrics().chapterPadV })
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.ctrlBg(inScope, '#73000000'))
      .backgroundEffect(this.ctrlEffect(inScope))
      .border(this.ctrlBorder(inScope, { width: 0.5, color: '#33FFFFFF' }))
      .shadow(this.ctrlShadow(inScope))
      .systemMaterial(this.ctrlMaterial(true, inScope))
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .onClick(() => {
        this.openEpisodePicker('chapters');
      })

      if (this.viewPoints.length > 1 && this.stageW >= 440) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(this.ctrlMetrics().chapterIcon)
            .fontColor([this.ctrlIconColor(inScope, '#FFFFFF')])
            .symbolShadow(this.ctrlMinSymbolShadow())
            .opacity(this.activeChapterIdx > 0 ? 1 : 0.38)
        }
        .width(this.ctrlMetrics().chapterNavSize)
        .height(this.ctrlMetrics().chapterNavSize)
        .borderRadius(this.ctrlMetrics().chapterNavSize / 2)
        .backgroundColor(this.ctrlBg(inScope, '#59000000'))
        .backgroundEffect(this.ctrlEffect(inScope))
        .border(this.ctrlBorder(inScope, { width: 0.5, color: '#29FFFFFF' }))
        .shadow(this.ctrlShadow(inScope))
        .systemMaterial(this.ctrlMaterial(true, inScope))
        .onClick(() => {
          this.jumpRelativeChapter(-1);
        })
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(this.ctrlMetrics().chapterIcon)
            .fontColor([this.ctrlIconColor(inScope, '#FFFFFF')])
            .symbolShadow(this.ctrlMinSymbolShadow())
            .opacity((this.activeChapterIdx < this.viewPoints.length - 1) ? 1 : 0.38)
        }
        .width(this.ctrlMetrics().chapterNavSize)
        .height(this.ctrlMetrics().chapterNavSize)
        .borderRadius(this.ctrlMetrics().chapterNavSize / 2)
        .backgroundColor(this.ctrlBg(inScope, '#59000000'))
        .backgroundEffect(this.ctrlEffect(inScope))
        .border(this.ctrlBorder(inScope, { width: 0.5, color: '#29FFFFFF' }))
        .shadow(this.ctrlShadow(inScope))
        .systemMaterial(this.ctrlMaterial(true, inScope))
        .onClick(() => {
          this.jumpRelativeChapter(1);
        })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  playerChapterBarTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Row() {
        this.playerChapterBarInner(true)
      }
      .width('100%')
      .height('100%')
      .alignItems(VerticalAlign.Center)
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  playerSendDmPillInner(inScope: boolean) {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.message'))
        .fontSize(this.ctrlBotPillIcon())
        .maxFontScale(1.15)
        .fontColor([this.ctrlIconColor(inScope, '#E6FFFFFF')])
        .symbolShadow(this.ctrlMinSymbolShadow())
      if (this.stageW >= 520) {
        Text('发弹幕')
          .fontSize(this.ctrlBotPillFont())
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.ctrlFg(inScope, '#E6FFFFFF'))
          .textShadow(this.ctrlMinTextShadow())
          .maxLines(1)
      }
    }
    .padding({ left: this.ctrlBotPillPadH(), right: this.ctrlBotPillPadH(), top: this.ctrlBotPillPadV(), bottom: this.ctrlBotPillPadV() })
    .borderRadius(Tokens.rPill)
    .backgroundColor(this.ctrlBg(inScope, '#55000000'))
    .backgroundEffect(this.ctrlEffect(inScope))
    .border(this.ctrlBorder(inScope))
    .shadow(this.ctrlShadow(inScope))
    .systemMaterial(this.ctrlMaterial(true, inScope))
    .flexShrink(0)
    .onClick(() => {
      Haptics.tap();
      this.dmSheetOpen = true;
    })
  }

  @Builder
  playerSendDmPillTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.playerSendDmPillInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  playerTwoRowBottomActionsInner(inScope: boolean) {
    Row({ space: this.ctrlBottomRow2Layout().rowSpace }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.isUiPlaying() ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
          .fontSize(this.ctrlBottomRow2Layout().playIcon)
          .maxFontScale(1.15)
          .fontColor(['#FFFFFF'])
          .symbolShadow(this.ctrlMinSymbolShadow())
          .symbolEffect(Motion.replaceEffect(), this.isUiPlaying() ? 1 : 0)
      }
      .id('player_bottom_play_pause_btn')
      .accessibilityText(this.isUiPlaying() ? '暂停' : '播放')
      .width(this.ctrlBottomRow2Layout().playSize)
      .height(this.ctrlBottomRow2Layout().playSize)
      .flexShrink(0)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.86 })
      .responseRegion({ x: -6, y: -6, width: this.ctrlBottomRow2Layout().playSize + 12, height: this.ctrlBottomRow2Layout().playSize + 12 })
      .onClick(() => {
        Haptics.tap();
        this.handleUserPlayPause(false);
        this.scheduleAutoHideControls();
      })

      if (this.canSwitchEpisodeList() && this.ctrlBottomRow2Layout().showEpisodePrevNext) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.backward_end_fill'))
            .fontSize(this.ctrlBottomRow2Layout().epIcon)
            .maxFontScale(1.15)
            .fontColor([this.ctrlIconColor(inScope, '#FFFFFF')])
            .symbolShadow(this.ctrlMinSymbolShadow())
            .opacity(this.hasPrevPartOrEp() ? 1 : 0.36)
        }
        .width(this.ctrlBottomRow2Layout().epBtnSize)
        .height(this.ctrlBottomRow2Layout().epBtnSize)
        .borderRadius(this.ctrlBottomRow2Layout().epBtnSize / 2)
        .backgroundColor(this.ctrlBg(inScope, '#38000000'))
        .backgroundEffect(this.ctrlEffect(inScope))
        .border(this.ctrlBorder(inScope))
        .shadow(this.ctrlShadow(inScope))
        .systemMaterial(this.ctrlMaterial(true, inScope))
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
        .onClick(() => {
          this.switchPrevPartOrEp();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.forward_end_fill'))
            .fontSize(this.ctrlBottomRow2Layout().epIcon)
            .maxFontScale(1.15)
            .fontColor([this.ctrlIconColor(inScope, '#FFFFFF')])
            .symbolShadow(this.ctrlMinSymbolShadow())
            .opacity(this.hasNextPartOrEp() ? 1 : 0.36)
        }
        .width(this.ctrlBottomRow2Layout().epBtnSize)
        .height(this.ctrlBottomRow2Layout().epBtnSize)
        .borderRadius(this.ctrlBottomRow2Layout().epBtnSize / 2)
        .backgroundColor(this.ctrlBg(inScope, '#38000000'))
        .backgroundEffect(this.ctrlEffect(inScope))
        .border(this.ctrlBorder(inScope))
        .shadow(this.ctrlShadow(inScope))
        .systemMaterial(this.ctrlMaterial(true, inScope))
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
        .onClick(() => {
          this.switchNextPartOrEp();
        })
      }

      if (this.resolvedControlSlots().bottomMergedDanmaku) {
        this.mergedBottomDanmakuPill(inScope)
      } else if (this.resolvedControlSlots().bottomSendDmOnly) {
        this.playerSendDmPillInner(inScope)
      }

      Blank()

      if (this.canSwitchEpisodeList()) {
        Row({ space: this.isFullscreen ? 5 : 4 }) {
          SymbolGlyph($r('sys.symbol.rectangle_stack'))
            .fontSize(this.ctrlBottomRow2Layout().pillIcon)
            .maxFontScale(1.15)
            .fontColor([this.ctrlIconColor(inScope, '#FFFFFF')])
            .symbolShadow(this.ctrlMinSymbolShadow())
          Text(this.ctrlBottomRow2Layout().compactEpisodeLabel ? '选集' : this.episodePickerBadgeText())
            .fontSize(this.ctrlBottomRow2Layout().pillFont)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.ctrlFg(inScope, '#FFFFFF'))
            .textShadow(this.ctrlMinTextShadow())
            .maxLines(1)
        }
        .padding({ left: this.ctrlBottomRow2Layout().pillPadH, right: this.ctrlBottomRow2Layout().pillPadH, top: this.ctrlBottomRow2Layout().pillPadV, bottom: this.ctrlBottomRow2Layout().pillPadV })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.ctrlBg(inScope, '#66000000'))
        .backgroundEffect(this.ctrlEffect(inScope))
        .border(this.ctrlBorder(inScope, { width: 0.5, color: '#33FFFFFF' }))
        .shadow(this.ctrlShadow(inScope))
        .systemMaterial(this.ctrlMaterial(true, inScope))
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
        .onClick(() => {
          this.openEpisodePicker(this.hasMultiParts() ? 'parts' : 'season');
        })
      }

      if (this.param.isLive !== true) {
        if (this.resolvedControlSlots().bottomQuality) {
          Text(this.resolvedQualityBadgeText())
            .id('player_fs_quality_btn')
            .fontSize(this.ctrlBottomRow2Layout().pillFont)
            .maxFontScale(1.15)
            .fontWeight(this.isHdrActive || this.fsFloatingPanel === 'quality' ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.isHdrActive
              ? '#FFD666'
              : (this.fsFloatingPanel === 'quality' ? Tokens.accent : this.ctrlFg(inScope, '#FFFFFF')))
            .textShadow(this.ctrlMinTextShadow())
            .maxLines(1)
            .padding({
              left: this.ctrlBottomRow2Layout().pillPadH,
              right: this.ctrlBottomRow2Layout().pillPadH,
              top: this.ctrlBottomRow2Layout().pillPadV,
              bottom: this.ctrlBottomRow2Layout().pillPadV
            })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.ctrlBg(inScope, '#66000000'))
            .backgroundEffect(this.ctrlEffect(inScope))
            .border(this.isMinimalControlChrome()
              ? { width: 0, color: Color.Transparent }
              : (this.fsFloatingPanel === 'quality'
                ? { width: 0.8, color: Tokens.accent }
                : this.ctrlBorder(inScope)))
            .shadow(this.ctrlShadow(inScope))
            .systemMaterial(this.ctrlMaterial(true, inScope))
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
            .onAreaChange((_o: Area, n: Area) => {
              const x: number = Number(n.position.x);
              const w: number = Number(n.width);
              if (Number.isFinite(x) && Number.isFinite(w) && w > 0) {
                this.fsQualityAnchorX = this.controlsBottomHorizontalPad(true) + x + w / 2;
              }
            })
            .onClick(() => {
              this.openQualityControl();
            })
        }

        if (this.resolvedControlSlots().bottomSpeed) {
        Text(formatSpeedBadgeText(this.playbackSpeed))
          .id('player_fs_speed_btn')
          .fontSize(this.ctrlBottomRow2Layout().pillFont)
          .maxFontScale(1.15)
          .fontWeight(Math.abs(this.playbackSpeed - 1.0) > 0.01 || this.fsFloatingPanel === 'speed' ? FontWeight.Bold : FontWeight.Medium)
          .fontColor((Math.abs(this.playbackSpeed - 1.0) > 0.01 || this.fsFloatingPanel === 'speed')
            ? Tokens.accent
            : this.ctrlFg(inScope, '#FFFFFF'))
          .textShadow(this.ctrlMinTextShadow())
          .maxLines(1)
          .padding({
            left: this.ctrlBottomRow2Layout().pillPadH,
            right: this.ctrlBottomRow2Layout().pillPadH,
            top: this.ctrlBottomRow2Layout().pillPadV,
            bottom: this.ctrlBottomRow2Layout().pillPadV
          })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.ctrlBg(inScope, '#66000000'))
          .backgroundEffect(this.ctrlEffect(inScope))
          .border(this.isMinimalControlChrome()
            ? { width: 0, color: Color.Transparent }
            : (this.fsFloatingPanel === 'speed'
              ? { width: 0.8, color: Tokens.accent }
              : this.ctrlBorder(inScope)))
          .shadow(this.ctrlShadow(inScope))
          .systemMaterial(this.ctrlMaterial(true, inScope))
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
          .onAreaChange((_o: Area, n: Area) => {
            const x: number = Number(n.position.x);
            const w: number = Number(n.width);
            if (Number.isFinite(x) && Number.isFinite(w) && w > 0) {
              this.fsSpeedAnchorX = this.controlsBottomHorizontalPad(true) + x + w / 2;
            }
          })
          .onClick(() => {
            this.openSpeedControl();
          })
        }

        if (this.resolvedControlSlots().bottomSubtitle) {
          PlayerSubtitleCtrlPill({
            btnId: 'player_fs_subtitle_btn',
            label: this.ctrlBottomRow2Layout().compactSubtitleLabel
              ? (this.aiAsrLoading ? '转写中' : '字幕')
              : playerSubtitleCtrlBtnLabel(this.aiAsrLoading, false, this.stageW),
            active: this.isSubtitleCtrlBtnActive() || this.fsFloatingPanel === 'subtitle',
            available: this.hasSubtitleOrAsrAvailable(),
            boldInactive: true,
            fontSize: this.ctrlBottomRow2Layout().pillFont,
            padH: this.ctrlBottomRow2Layout().pillPadH,
            padV: this.ctrlBottomRow2Layout().pillPadV,
            immersive: this.isPlayerControlsImmersiveActive(),
            inScope: inScope, themeDark: this.themeDark, materialQuality: this.materialQuality,
            minimalChrome: this.isMinimalControlChrome(),
            onMeasureX: (x: number, w: number) => { this.fsSubtitleAnchorX = this.controlsBottomHorizontalPad(true) + x + w / 2; },
            onTap: () => { this.handleSubtitleCtrlBtnTrigger('tap', false); },
            onLongTap: () => { this.handleSubtitleCtrlBtnTrigger('long_press', false); }
          })
        }

        if (this.resolvedControlSlots().bottomAspect) {
          Text(this.aspectLabel())
            .id('player_fs_aspect_btn')
            .fontSize(this.ctrlBottomRow2Layout().pillFont)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.ctrlFg(inScope, '#FFFFFF'))
            .textShadow(this.ctrlMinTextShadow())
            .maxLines(1)
            .padding({ left: this.ctrlBottomRow2Layout().pillPadH, right: this.ctrlBottomRow2Layout().pillPadH, top: this.ctrlBottomRow2Layout().pillPadV, bottom: this.ctrlBottomRow2Layout().pillPadV })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.ctrlBg(inScope, '#66000000'))
            .backgroundEffect(this.ctrlEffect(inScope))
            .border(this.ctrlBorder(inScope))
            .shadow(this.ctrlShadow(inScope))
            .systemMaterial(this.ctrlMaterial(true, inScope))
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
            .onClick(() => { this.cycleAspectRatio(); })
        }

        if (this.resolvedControlSlots().bottomCast) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.TV_tv'))
              .fontSize(this.ctrlBottomRow2Layout().pillIcon)
              .fontColor([this.castState.protocol !== 'none' ? Tokens.accent : this.ctrlIconColor(inScope, '#FFFFFF')])
              .symbolShadow(this.ctrlMinSymbolShadow())
          }
          .id('player_fs_cast_btn')
          .width(this.ctrlBottomRow2Layout().epBtnSize)
          .height(this.ctrlBottomRow2Layout().epBtnSize)
          .borderRadius(this.ctrlBottomRow2Layout().epBtnSize / 2)
          .backgroundColor(this.castState.protocol !== 'none' ? '#801F0F16' : this.ctrlBg(inScope, '#66000000'))
          .backgroundEffect(this.castState.protocol !== 'none' ? undefined : this.ctrlEffect(inScope))
          .border(this.castState.protocol !== 'none' ? { width: 0, color: Color.Transparent } : this.ctrlBorder(inScope))
          .shadow(this.castState.protocol !== 'none' ? undefined : this.ctrlShadow(inScope))
          .systemMaterial(this.castState.protocol !== 'none' ? Mat.empty() : this.ctrlMaterial(true, inScope))
          .flexShrink(0)
          .onClick(() => { this.openCastSheet(); })
        }

        if (this.resolvedControlSlots().bottomScreenshot) {
          PlayerScreenshotCtrlBtn({
            btnId: 'player_fs_screenshot_btn',
            btnSize: this.ctrlBottomRow2Layout().epBtnSize,
            iconSize: this.ctrlBottomRow2Layout().pillIcon,
            legacyBg: '#66000000',
            immersive: this.isPlayerControlsImmersiveActive(),
            inScope: inScope,
            themeDark: this.themeDark,
            materialQuality: this.materialQuality,
            minimalChrome: this.isMinimalControlChrome(),
            glassStrength: this.glassStrength,
            onTap: () => {
              void this.captureCurrentVideoFrame(false);
            }
          })
        }
      }

      if (this.shouldShowControlBarOrientSwitch()) {
        PlayerFsOrientCtrlBtn({
          btnId: 'player_fs_orient_switch_btn',
          targetPortrait: !this.isPortraitFullscreen(),
          showLabel: this.ctrlBottomRow2Layout().showOrientLabel,
          btnSize: this.ctrlBottomRow2Layout().epBtnSize, iconSize: this.ctrlBottomRow2Layout().pillIcon, fontSize: this.ctrlBottomRow2Layout().pillFont,
          padH: this.ctrlBottomRow2Layout().pillPadH, padV: this.ctrlBottomRow2Layout().pillPadV,
          immersive: this.isPlayerControlsImmersiveActive(), inScope: inScope,
          themeDark: this.themeDark, materialQuality: this.materialQuality,
          minimalChrome: this.isMinimalControlChrome(),
          onTap: () => { this.switchFullscreenOrientation(this.isPortraitFullscreen() ? 'landscape' : 'portrait'); }
        })
      }

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.isFullscreen
          ? $r('sys.symbol.arrow_down_right_and_arrow_up_left')
          : $r('sys.symbol.arrow_up_left_and_arrow_down_right'))
          .fontSize(this.ctrlBottomRow2Layout().fsIcon)
          .maxFontScale(1.15)
          .fontColor(['#FFFFFF'])
          .symbolShadow(this.ctrlMinSymbolShadow())
      }
      .id('player_fs_toggle_btn')
      .width(this.ctrlBottomRow2Layout().fsBtnWidth)
      .height(this.ctrlBottomRow2Layout().fsBtnHeight)
      .borderRadius(this.ctrlBottomRow2Layout().fsBtnHeight / 2)
      .responseRegion({ x: -6, y: -6, width: this.ctrlBottomRow2Layout().fsBtnWidth + 12, height: this.ctrlBottomRow2Layout().fsBtnHeight + 12 })
      .flexShrink(0)
      .onClick(() => {
        this.toggleFullscreen();
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  playerTwoRowBottomActionsTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Row() {
        this.playerTwoRowBottomActionsInner(true)
      }
      .width('100%')
      .height('100%')
      .padding({ top: this.ctrlVerticalMetrics().row2HostNegMargin, bottom: this.ctrlVerticalMetrics().row2HostNegMargin })
      .alignItems(VerticalAlign.Center)
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  playerZoomResetPillInner(inScope: boolean) {
    Row({ space: 5 }) {
      SymbolGlyph($r('sys.symbol.arrow_clockwise'))
        .fontSize(12)
        .maxFontScale(1.15)
        .fontColor([Mat.videoCtrlIcon(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF')])
      Text(formatVideoScale(this.videoScale) + ' · 还原')
        .fontSize(11.5)
        .maxFontScale(1.15)
        .maxLines(1)
        .fontWeight(FontWeight.Medium)
        .fontColor(Mat.videoCtrlFg(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF'))
    }
    .padding({ left: 11, right: 12, top: 6, bottom: 6 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.videoCtrlBg(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, '#B8000000'))
    .backgroundEffect(Mat.videoCtrlEffect(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality))
    .border(Mat.videoCtrlBorder(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }))
    .shadow(Mat.videoCtrlShadow(this.isPlayerControlsImmersiveActive(), inScope, this.materialQuality))
    .systemMaterial(Mat.videoCtrl(this.isPlayerControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
    .onClick(() => {
      Haptics.soft();
      this.resetVideoZoom(true);
      if (this.controlsVisible) {
        this.scheduleAutoHideControls();
      }
    })
  }

  @Builder
  playerZoomResetTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.playerZoomResetPillInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  private toggleMainCommentLike(c: CommentItem, _cIdx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞评论');
      return;
    }
    const nextLike: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLike).then((ok: boolean) => {
      if (ok && !this.pageDisposed) {
        this.syncVoteToMainAndSubRoot(c.rpid, nextLike, false);
      } else if (!ok) {
        Toast.err('点赞失败，请检查登录状态');
      }
    });
  }

  private toggleMainCommentDislike(c: CommentItem, _cIdx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可操作');
      return;
    }
    const nextDis: boolean = c.isDisliked !== true;
    Haptics.tick();
    void BiliVideoApi.dislikeComment(c.oid, c.type, c.rpid, nextDis).then((ok: boolean) => {
      if (ok && !this.pageDisposed) {
        this.syncVoteToMainAndSubRoot(c.rpid, nextDis ? false : c.isLiked, nextDis);
      } else if (!ok) {
        Toast.err('操作失败，请稍后重试');
      }
    });
  }

  private dafeiyuToolTileLabel(): string {
    if (this.aiCommentFilterMode === 'off') {
      return '大肥鱼·关';
    }
    const _tick: number = this.dafeiyuStatsTick;
    if (_tick < 0) {
      return '大肥鱼净化';
    }
    const oid: string = this.loadedCommentOid !== '' ? this.loadedCommentOid : (this.currentAid > 0 ? String(this.currentAid) : '');
    const cnt: number = AiCommentGuard.getScopeSnapshot(oid, 1).totalCount;
    return cnt > 0 ? ('已净化 ' + cnt) : '大肥鱼净化';
  }

  /** 是否启用播放页信息区原生沉浸光感（需用户手动开启 + 视觉皮肤为沉浸光感 + 非流畅档） */
  private isPlayerPanelImmersiveActive(): boolean {
    return this.playerPanelImmersive && this.hdsOn && this.materialQuality !== 'smooth';
  }

  /** 沉浸光感单栏评论区下滑时自动隐藏悬浮顶栏，避免顶部功能胶囊跟随遮挡视野 */
  private isPlayerPanelHeaderHidden(): boolean {
    return this.isPlayerPanelImmersiveActive() &&
      !this.isBottomDualColumnPanel() &&
      this.activeTab === 'comments' &&
      this.commentPanelHeaderHidden;
  }

  private commentTabLabel(): string {
    return playerCommentTabLabel({
      commentClosed: this.commentClosed,
      loadedCommentOid: this.loadedCommentOid,
      currentAid: this.currentAid,
      commentServerTotal: this.commentServerTotal,
      detailAid: this.detail !== null ? this.detail.aid : 0,
      detailReplyCount: this.detail !== null ? this.detail.replyCount : 0,
      commentsLoading: this.commentsLoading,
      loadedCommentCount: this.comments.length
    });
  }

  private syncCommentTabLabel(): void {
    const label: string = this.commentTabLabel();
    if (!playerPanelTabDisplayChanged(this.panelTabs, this.panelTabDisplay, this.dualRightTabDisplay, label)) {
      return;
    }
    const built: PanelTabDisplayResult = playerBuildPanelTabDisplay(this.panelTabs, label);
    this.panelTabDisplay = built.display;
    this.dualRightTabDisplay = built.dualRight;
    const validRight: string = this.effectiveDualRightTab();
    if (this.dualRightTab !== validRight) {
      this.dualRightTab = validRight;
    }
    this.dualRightSwiperInitIdx = this.dualRightTabIndexOf(validRight);
  }

  private bottomFabKind(): BottomFabKind {
    return playerBottomFabKind({
      bottomDualColumn: this.isBottomDualColumnPanel(),
      dualRightTab: this.effectiveDualRightTab(),
      activeTab: this.activeTab,
      isLive: this.param.isLive === true,
      compactPanelHeight: this.isCompactPanelHeight(),
      smartGripOn: this.smartGripOn,
      introScrolled: this.introScrolled
    });
  }

  private isCommentComposeFabVisible(): boolean {
    return this.bottomFabKind() === 'compose';
  }

  private isQuickCommentsFabVisible(): boolean {
    return this.bottomFabKind() === 'quick';
  }

  private hasPlayerBottomFab(): boolean {
    return this.bottomFabKind() !== 'none';
  }

  private clearPlayerBottomFabTimers(): void {
    this.sessionScope.cancelPagePrefix('fab.');
  }

  private onPlayerBottomFabDepsChange(_propName: string): void {
    this.syncPlayerBottomFabState(false);
  }

  /**
   * 同步右下/左下悬浮圆钮的保活挂载与原位淡入淡出状态：
   * - 严禁直接通过 if + TransitionEffect.move(END) 在 Stack(BottomEnd) 中销毁节点（切页重排时易脱离对齐漂移至评论模块左上角）；
   * - 离场期间保持节点尺寸与图标不变、立即关闭热区并在固定角标锚点原位淡出，待透明度归零后再静默卸载以释放材质开销。
   */
  private syncPlayerBottomFabState(immediate: boolean = false): void {
    if (this.pageDisposed) {
      return;
    }
    const composeVis: boolean = this.isCommentComposeFabVisible();
    const quickVis: boolean = !composeVis && this.isQuickCommentsFabVisible();
    const shouldShow: boolean = composeVis || quickVis;

    if (shouldShow) {
      const nextKind: string = composeVis ? 'compose' : 'quick';
      if (this.fabOrbKind !== nextKind) {
        this.fabOrbKind = nextKind;
      }
      this.sessionScope.cancelPage('fab.unmount');
      if (immediate) {
        this.sessionScope.cancelPage('fab.show');
        this.fabHostMounted = true;
        this.fabVisualVisible = true;
        return;
      }
      if (!this.fabHostMounted) {
        this.fabVisualVisible = false;
        this.fabHostMounted = true;
        this.sessionScope.schedulePage('fab.show', 16, () => {
          if (!this.pageDisposed && this.hasPlayerBottomFab()) {
            this.fabVisualVisible = true;
          }
        });
      } else {
        this.sessionScope.cancelPage('fab.show');
        if (!this.fabVisualVisible) {
          this.fabVisualVisible = true;
        }
      }
    } else {
      this.sessionScope.cancelPage('fab.show');
      if (immediate || !this.fabHostMounted) {
        this.sessionScope.cancelPage('fab.unmount');
        this.fabVisualVisible = false;
        this.fabHostMounted = false;
        return;
      }
      if (this.fabVisualVisible) {
        this.fabVisualVisible = false;
      }
      if (!this.sessionScope.hasPageTimer('fab.unmount')) {
        this.sessionScope.schedulePage('fab.unmount', 180, () => {
          if (!this.pageDisposed && !this.hasPlayerBottomFab()) {
            this.fabHostMounted = false;
          }
        });
      }
    }
  }

  private playerBottomFabOrbSize(): number {
    if (this.isShortCommentViewport() && !this.isCompactPanelHeight()) {
      return this.fabOrbKind === 'compose' ? 46 : 44;
    }
    return this.fabOrbKind === 'compose' ? 56 : 52;
  }

  /** 角标沉浸光感 Tabs 容器边长：为原生 ImmersiveMaterial 环形阴影预留四周余量，同时将热区严格限定在右下/左下角 */
  private playerBottomFabHostSize(): number {
    return this.playerBottomFabOrbSize() + 30;
  }

  private playerPanelHeaderTopPad(): number {
    if (this.panelMetrics.wideSplit) {
      return this.panelMetrics.topInset + 8;
    }
    if (this.shouldShowPortraitExpandHandle()) {
      return 4;
    }
    return this.panelMetrics.shortPanel ? 6 : 8;
  }

  private playerPanelSurfaceBg(): string {
    return resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark) ? this.pal.surface : this.pal.bg;
  }

  private playerPanelHeaderHeight(pane: PanelHeaderDualPane = 'none'): number {
    const topPad: number = this.playerPanelHeaderTopPad();
    const effTab: string = (pane === 'right' || this.isBottomDualColumnPanel())
      ? this.effectiveDualRightTab()
      : this.activeTab;
    return resolvePlayerPanelHeaderHeightVp(
      topPad,
      effTab,
      this.shouldUseScrollableCommentSortBar(),
      pane
    );
  }

  private hasTopBarMask(): boolean {
    return normalizeTopBarMaskStyle(this.topBarMaskStyle) !== 'none';
  }

  private playerPanelHeaderSecondRow(): string {
    return panelHeaderSecondRow(
      this.isBottomDualColumnPanel(),
      this.effectiveDualRightTab(),
      this.activeTab,
      this.shouldUseScrollableCommentSortBar()
    );
  }

  /**
   * 播放页信息区顶部模糊/渐变遮罩几何与模式（受「高级视觉与光感 → 顶部栏遮罩样式」控制）：
   * - 顶栏悬浮可见时：完整覆盖视频下沿至悬浮胶囊底部的空隙与羽化收尾带，消除文字从胶囊上方硬切露头；
   * - 评论区下滑隐藏悬浮顶栏时：保持遮罩常显并收缩为贴近视频底边/状态栏的柔和边缘过渡带（edgeOnly=true），避免评论图文硬撞视频底边。
   */
  private playerPanelTopMaskSpec(): PlayerPanelTopMaskSpec {
    return resolvePlayerPanelTopMaskSpec(
      this.topBarMaskStyle,
      this.playerPanelHeaderHeight(this.isBottomDualColumnPanel() ? 'right' : 'none'),
      this.isPlayerPanelHeaderHidden(),
      this.panelMetrics.wideSplit,
      this.panelMetrics.topInset,
      this.playerPanelHeaderSecondRow() !== 'none'
    );
  }

  /** 下方双栏左简介列独立单行遮罩规格（仅覆盖单行简介胶囊，严禁受右栏双行高度牵连模糊/遮挡 UP 主行） */
  private playerDualLeftTopMaskSpec(): PlayerPanelTopMaskSpec {
    return resolvePlayerPanelTopMaskSpec(
      this.topBarMaskStyle,
      this.playerPanelHeaderHeight('left'),
      false,
      false,
      this.panelMetrics.topInset,
      false
    );
  }

  private playerPanelContentTopPadFor(tabId: string): number {
    return resolvePlayerPanelContentTopPadVp(
      this.isPlayerPanelImmersiveActive(),
      this.playerPanelHeaderTopPad(),
      tabId,
      this.shouldUseScrollableCommentSortBar()
    );
  }

  /**
   * 播放页信息区悬浮沉浸光感顶栏（挂载于信息区顶部横向 Tabs BarPosition.End 作用域内）：
   * - 100% 激活 API 26 原生硬件 ImmersiveMaterial 实时折射光感，严格锚定于 y >= 0 不跨入黑色视频舞台；
   * - 折叠屏下方双栏时拆分为左（单行简介）/右（单或双行评论 AI）独立 Tabs 宿主，高度严格 <= 对应列 contentTopPad，彻底消除整宽双行 TabBar 拦截左栏 UP 主头像/ID 点击。
   */
  @Builder
  playerPanelFloatingHeader(dualPane: PanelHeaderDualPane = 'none') {
    PlayerPanelFloatingHeader({
      hdsOn: this.hdsOn,
      themeDark: this.themeDark,
      materialQuality: this.materialQuality,
      glassStrength: this.glassStrength,
      topBarGlassMask: this.hasTopBarMask(),
      hidden: dualPane === 'none' ? this.isPlayerPanelHeaderHidden() : false,
      dualColumn: this.panelMetrics.bottomDual,
      dualPane: dualPane,
      dualLeftWidth: this.bottomDualLeftWidth(),
      compactDualLeft: this.isCompactDualLeft(),
      wideSplit: this.panelMetrics.wideSplit,
      topInset: this.panelMetrics.topInset,
      headerTopPad: this.playerPanelHeaderTopPad(),
      isLive: this.param.isLive === true,
      panelTabs: this.panelTabDisplay,
      activeTab: this.activeTab,
      scrollPanelTabs: this.shouldScrollSinglePanelTabs(),
      compactPanelTabs: this.shouldUseCompactPanelTabs(),
      collapseSingleDanmakuLabel: this.shouldCollapseSinglePanelDanmakuLabel(),
      dualRightTabs: this.dualRightTabDisplay,
      dualRightTab: this.effectiveDualRightTab(),
      scrollDualRightTabs: this.shouldScrollDualRightTabs(),
      compactDualRightTabs: this.shouldUseCompactDualRightTabs(),
      showDualRightDanmakuLabel: this.showDualRightDanmakuLabel(),
      showRelatedHint: PrefsStore.settings().showRelatedVideos && this.related.length > 0 && !this.isCompactDualLeft(),
      caching: this.cachingOffline || this.offlineCacheBusy,
      secondRow: dualPane === 'left' ? 'none' : this.playerPanelHeaderSecondRow(),
      commentSortMode: this.commentSortMode,
      canToggleCollapse: this.canShowVideoCollapseToggle(),
      collapsedActive: this.isPanelVideoCollapsedActive(),
      compactActionLabels: this.isBottomDualColumnPanel() ? this.isCompactDualRight() : this.isCompactSplitPanel(),
      compactPanelHeight: this.isCompactPanelHeight(),
      aiSubMode: this.aiSubMode,
      showResummarize: this.aiSubMode === 'summary' && this.aiSummary !== null && !this.aiLoading,
      onIntroTap: () => {
        this.scrollIntroToTop();
      },
      onSelectPanelTab: (id: string) => {
        this.selectPanelTab(id, true);
      },
      onSelectDualRightTab: (id: string) => {
        this.selectDualRightTab(id, true);
      },
      onDownload: () => {
        this.openDownloadSheet();
      },
      onSendDanmaku: () => {
        this.dmSheetOpen = true;
      },
      onSelectSort: (mode: number) => {
        void this.reloadComments(mode);
      },
      onToggleCollapse: () => {
        this.setVideoCollapsed(!this.videoCollapsed, true, true);
      },
      onNote: () => {
        this.noteSheetOpen = true;
      },
      onWriteComment: () => {
        this.commentComposeOpen = true;
      },
      onSelectAiSub: (id: string) => {
        this.switchAiSubMode(id);
      },
      onResummarize: () => {
        void this.loadAiSummary();
      }
    })
  }

  /** 播放页右下角（或左手握姿左下角）悬浮发布 / 直达评论圆形光感按钮（单节点保活 + 原位淡入缩放，杜绝切页退场时漂移至左上角） */
  @Builder
  playerBottomFabOrb(immersive: boolean) {
    Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.fabOrbKind === 'compose'
          ? $r('sys.symbol.square_and_pencil_fill')
          : $r('sys.symbol.message_fill'))
          .fontSize((this.isShortCommentViewport() && !this.isCompactPanelHeight()) ? 18 : 21)
        .fontColor([this.fabOrbKind === 'compose'
          ? (immersive
            ? Mat.floatingIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier)
            : this.pal.fg)
          : this.pal.accent])
    }
    .width(this.playerBottomFabOrbSize())
    .height(this.playerBottomFabOrbSize())
    .borderRadius(this.playerBottomFabOrbSize() / 2)
    .backgroundColor(immersive
      ? Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality)
      : (this.hdsOn ? Color.Transparent : this.pal.surface))
    .backgroundEffect(immersive
      ? Mat.floatingEffect(this.hdsOn, true, true, this.themeDark, this.materialQuality, this.glassStrength)
      : Mat.glassEffect(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
    .border(immersive
      ? Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength)
      : Mat.glassRimBorder(this.hdsOn, this.themeDark, this.glassStrength))
    .shadow(immersive
      ? Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality)
      : Mat.glassFloatShadow(this.hdsOn, this.themeDark))
    .systemMaterial(immersive
      ? Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier)
      : Mat.empty())
    .animation(null)
    .opacity(this.fabVisualVisible ? 1 : 0)
    .scale({
      x: this.fabVisualVisible ? 1 : 0.86,
      y: this.fabVisualVisible ? 1 : 0.86,
      centerX: '50%',
      centerY: '50%'
    })
    .animation({
      duration: Motion.scaleDuration(this.fabVisualVisible ? 180 : 140, this.animationSpeed, 55),
      curve: Motion.std
    })
    .hitTestBehavior(this.fabVisualVisible ? HitTestMode.Default : HitTestMode.None)
    .enabled(this.fabVisualVisible)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .id('player_bottom_fab_orb')
    .accessibilityText(this.fabOrbKind === 'compose' ? '发表评论' : '直达评论区')
    .onClick(() => {
      if (!this.fabVisualVisible) {
        return;
      }
      Haptics.tap();
      if (this.fabOrbKind === 'compose') {
        this.commentComposeOpen = true;
      } else {
        this.selectPanelTab('comments', true);
      }
    })
  }

  /** 角标尺寸横向 Tabs BarPosition.End 底部 TabBar 作用域内悬浮发布圆钮（激活 API 26 原生 ImmersiveMaterial 且热区严格收束在角标区域） */
  @Builder
  playerPanelBottomFabBar() {
    Stack({ alignContent: Alignment.Center }) {
      this.playerBottomFabOrb(true)
    }
    .width('100%')
    .height('100%')
    .padding(this.isFabAnchoredLeft()
      ? { left: 16, right: 14, top: 14, bottom: 16 }
      : { left: 14, right: 16, top: 14, bottom: 16 })
    .clip(false)
    .backgroundColor(Color.Transparent)
    .hitTestBehavior(this.fabVisualVisible ? HitTestMode.Transparent : HitTestMode.None)
  }

  private resolvedCurrentOwnerProfile(): PlayerOwnerProfileSnapshot {
    return resolvePlayerOwnerProfile(this.currentAid, this.currentBvid, this.detail, this.param);
  }

  private resolvedCurrentStaff(): VideoStaffMember[] {
    return resolveEffectiveStaffList(this.detail, this.currentAid, this.currentBvid);
  }

  @Builder
  playerIntroTabContent(isDual: boolean) {
    PlayerIntroTabView({
      hasDetail: this.detail !== null,
      isLive: this.param.isLive === true,
      isBangumi: this.detail !== null ? this.detail.isBangumi === true : this.param.isBangumi === true,
      ownerMid: this.resolvedCurrentOwnerProfile().mid,
      ownerName: this.resolvedCurrentOwnerProfile().name,
      ownerFace: this.resolvedCurrentOwnerProfile().face,
      ownerOfficialVerify: this.ownerOfficialVerify,
      ownerSubtitle: this.ownerSubtitleText(),
      ownerFollowed: this.ownerFollowed,
      bangumiFollowed: this.bangumiFollowed,
      staffDataRev: this.panelData.syncStaff(this.resolvedCurrentStaff()),
      staffFollowPendingRev: this.staffFollowPendingRev,
      title: this.detail !== null ? this.detail.title : this.param.title,
      desc: this.detail !== null ? this.detail.desc : '',
      argueMsg: this.detail !== null && this.detail.argueMsg !== undefined
        ? this.detail.argueMsg
        : (this.param.argueMsg ?? ''),
      argueLink: this.detail !== null && this.detail.argueLink !== undefined
        ? this.detail.argueLink
        : (this.param.argueLink ?? ''),
      isAigc: this.detail !== null && this.detail.isAigc === true,
      isChargeOnly: this.chargeVideoRev >= 0 && (
        this.detail !== null && this.detail.bvid === this.currentBvid
          ? this.detail.isChargeOnly === true
          : (this.param.isChargeOnly === true || (this.currentBvid !== '' && ChargeContentLabel.getCachedVideoCharge(this.currentBvid)))
      ),
      isChargePreview: this.detail !== null && this.detail.bvid === this.currentBvid && this.detail.isChargePreview === true,
      isChargeQa: this.detail !== null && this.detail.bvid === this.currentBvid && this.detail.isChargeQa === true,
      descExpanded: this.descExpanded,
      viewCount: resolvePlayerIntroViewCount(
        (this.detail !== null && (this.currentBvid === '' || this.detail.bvid === this.currentBvid)) ? this.detail.viewCount : 0,
        this.param.viewCount
      ),
      danmakuCount: this.detail !== null ? this.detail.danmakuCount : 0,
      pubdate: this.detail !== null ? this.detail.pubdate : 0,
      liked: this.liked,
      coined: this.coined,
      coinedCount: this.coinedCount,
      coinCharging: this.coinCharging,
      faved: this.faved,
      watchLater: this.watchLater,
      tripleCharging: this.tripleCharging,
      likeCount: this.likeCount,
      coinCount: (this.detail !== null ? this.detail.coinCount : 0) + this.coinCountDelta,
      favoriteCount: this.detail !== null ? this.detail.favoriteCount : 0,
      shareCount: this.shareCount,
      currentBvid: this.currentBvid,
      currentCid: this.currentCid,
      currentQuality: this.currentQuality,
      pagesDataRev: this.panelData.syncPages(this.detail !== null ? this.detail.pages : []),
      currentPartIdx: this.currentPartIndex(),
      metaDataRev: this.panelData.syncMeta(this.viewPoints, this.ownerCollections, this.videoTags, this.videoBgmTracks),
      activeChapterIdx: this.activeChapterIdx,
      seasonTitle: this.effectiveSeasonTitle(),
      seasonBadgeText: this.effectiveSeasonBadgeText(),
      seasonCanOpenAll: this.matchedSeriesCollection !== null &&
        (this.detail === null || this.detail.seasonEpisodes === undefined || this.detail.seasonEpisodes.length === 0),
      seasonCanSubscribe: this.activeUgcSeasonId() > 0,
      seasonSubscribed: this.seasonSubscribed,
      seasonSubPending: this.seasonSubPending,
      seasonFavCount: this.effectiveSeasonFavCount(),
      seasonDataRev: this.panelData.syncSeasonEpisodes(this.effectiveSeasonEpisodes()),
      currentSeasonEpIdx: this.currentSeasonEpisodeIndex(),
      seasonHasCover: this.seasonEpisodesHaveCover(),
      episodeSortDesc: this.episodeSortDesc,
      isPanelVisible: !this.isFullscreen && !this.windowRotating && !this.isOrientationTransitioning && (isDual || this.activeTab === 'intro'),
      episodeLocateNonce: this.episodeLocateNonce,
      chapterLocateNonce: this.chapterLocateNonce,
      relatedDataRev: this.panelData.syncRelated(this.related),
      relatedCols: isDual ? 1 : this.panelMetrics.relatedCols,
      relatedEntered: this.relatedEntered,
      panelWinW: this.panelMetrics.winW,
      isCompactSplit: isDual ? this.isCompactDualLeft() : this.panelMetrics.compactSplit,
      isWideSplit: isDual ? true : this.panelMetrics.wideSplit,
      contentTopPad: this.playerPanelContentTopPadFor('intro'),
      bottomInset: this.panelMetrics.bottomInset,
      panelData: this.panelData,
      pendingStaffFollowMids: this.staffFollowPendingMids,
      scroller: this.introScroller,
      onOpenOwnerSpace: () => {
        const owner: PlayerOwnerProfileSnapshot = this.resolvedCurrentOwnerProfile();
        this.openUpSpaceProfile(owner.mid, owner.name, owner.face);
      },
      onToggleOwnerFollow: () => {
        this.toggleOwnerFollow();
      },
      onOpenStaffSpace: (member: VideoStaffMember) => {
        this.openUpSpaceProfile(member.mid, member.name, member.face);
      },
      onToggleStaffFollow: (member: VideoStaffMember) => {
        this.toggleStaffMemberFollow(member);
      },
      onOpenAllStaff: () => {
        if (this.resolvedCurrentStaff().length >= 2) {
          this.staffSheetOpen = true;
        }
      },
      onOpenDanmakuList: () => {
        this.openDanmakuListSheet();
      },
      onOpenNoticeLink: (url: string) => {
        void BiliLinkNavigator.open({
          stack: this.stack,
          rawUrl: url,
          titleHint: '内容说明'
        });
      },
      onOpenDescLink: (link: CommentJumpLink) => {
        this.openCommentLink(link, false);
      },
      onOpenChargeQa: () => {
        const mid: number = this.detail !== null ? this.detail.ownerMid : this.param.ownerMid;
        if (mid > 0) {
          void BiliLinkNavigator.open({
            stack: this.stack,
            rawUrl: 'https://www.bilibili.com/h5/upower/qa-list?mid=' + String(mid) + '&navhide=1&from=united.player-video-detail.0.0',
            titleHint: '充电专属问答'
          });
        }
      },
      onToggleDescExpanded: () => {
        Haptics.tick();
        this.getUIContext().animateTo(Motion.readingOpts(), () => {
          this.descExpanded = !this.descExpanded;
        });
      },
      onStartTripleCharge: (holdMs: number) => {
        this.startTripleCharge(holdMs);
      },
      onStopTripleCharge: () => {
        this.stopTripleCharge();
      },
      onLike: () => {
        this.handleLike();
      },
      onOpenCoinSheet: () => {
        this.openCoinSheet();
      },
      onStartCoinCharge: () => {
        this.startCoinCharge();
      },
      onStopCoinCharge: () => {
        this.stopCoinCharge();
      },
      onOpenFavSheet: () => {
        this.openFavSheet(false);
      },
      onLongPressFavSheet: () => {
        this.openFavSheet(true);
      },
      onTriple: () => {
        this.handleTriple();
      },
      onAddWatchLater: () => {
        this.handleWatchLater();
      },
      onOpenShareSheet: () => {
        this.openShareSheet();
      },
      onOpenEpisodePicker: (kind: string) => {
        this.openEpisodePicker(kind);
      },
      onSwitchPart: (pt: VideoPagePart) => {
        this.switchPart(pt);
      },
      onJumpViewPoint: (vp: VideoViewPoint) => {
        Haptics.tick();
        this.chapterLocateNonce += 1;
        this.seekAndSync(vp.fromSec * 1000, true);
        Toast.playerInfo('跳转分段：' + vp.content);
      },
      onSeekToChapter: (vp: VideoViewPoint) => {
        this.seekToChapter(vp, false);
      },
      onSwitchSeasonEpisode: (ep: VideoSeasonEpisode) => {
        this.switchSeasonEpisode(ep);
      },
      onToggleEpisodeSort: () => {
        this.toggleEpisodeSortOrder();
      },
      onOpenOwnerCollection: (col: UpCollectionItem | null) => {
        this.openOwnerCollection(col);
      },
      onOpenSeasonFullList: () => {
        this.openMatchedSeriesFullList();
      },
      onToggleSeasonSubscribe: () => {
        this.toggleSeasonSubscribe();
      },
      onOpenBgmSheet: (musicId: string) => {
        if (!this.showVideoBgmEntry || this.videoBgmTracks.length === 0) {
          return;
        }
        this.bgmSheetInitialId = musicId;
        this.bgmSheetOpen = true;
      },
      onOpenTagSearch: (tag: string) => {
        HeroTransition.clearPendingSearchSource();
        const sp: SearchRouteParam = { initialKeyword: tag };
        this.stack.pushPathByName('search', sp);
      },
      onOpenRelatedVideo: (v: VideoCardItem) => {
        this.switchToVideo(v);
      },
      onBlockRelatedUp: (v: VideoCardItem) => {
        this.handleRelatedBlockUp(v);
      },
      onNotInterestedRelated: (v: VideoCardItem, reason: VideoNotInterestedReason) => {
        this.handleRelatedNotInterested(v, reason);
      },
      onIntroScroll: (yOffset: number) => {
        this.introScrollOffsetY = Number.isFinite(yOffset) && yOffset > 0 ? yOffset : 0;
        const sc: boolean = yOffset > 140;
        if (sc !== this.introScrolled) {
          this.introScrolled = sc;
        }
        this.ensureAutoHideArmedIfNeeded();
      },
      shouldBlockScrollForStageDrag: (scrollOffset: number, scrollSource: ScrollSource): boolean => {
        return this.shouldBlockPanelScrollForPortraitExpand(scrollOffset, scrollSource);
      }
    })
  }

  @Builder
  playerCommentTabContent(isDual: boolean) {
    PlayerCommentTabView({
      isLive: this.param.isLive === true,
      isCompactSplit: isDual ? this.isCompactDualRight() : this.panelMetrics.compactSplit,
      isCompactHeight: this.panelMetrics.compactHeight,
      isShortPanel: this.panelMetrics.shortPanel,
      scrollableSortBar: this.panelMetrics.scrollableSortBar,
      isPanelImmersive: this.isPlayerPanelImmersiveActive(),
      videoCollapsed: this.isPanelVideoCollapsedActive(),
      canToggleVideoCollapse: this.canShowVideoCollapseToggle(),
      contentTopPad: this.playerPanelContentTopPadFor('comments'),
      bottomInset: this.panelMetrics.bottomInset,
      commentSortMode: this.commentSortMode,
      commentsLoading: this.commentsLoading,
      commentsDataRev: this.panelData.syncComments(this.comments, this.expandedCommentIds, this.unfoldedAiCommentIds),
      commentClosed: this.commentClosed,
      commentLoadError: this.commentLoadError,
      commentFilteredOutCount: this.commentFilteredOutCount,
      commentHasMore: this.commentHasMore,
      commentLoadingMore: this.commentLoadingMore,
      commentServerTotal: this.commentServerTotal,
      detailReplyCount: this.detail !== null ? this.detail.replyCount : 0,
      highlightMainRpid: this.highlightMainRpid,
      aiCommentFilterMode: this.aiCommentFilterMode,
      aiCommentThreshold: this.aiCommentThreshold,
      ownerMid: this.resolveCurrentOwnerMid(),
      videoDurationSec: this.durationMs > 0 ? Math.floor(this.durationMs / 1000) : 0,
      panelData: this.panelData,
      scroller: this.commentListScroller,
      isUpCommentFn: (c: CommentItem): boolean => this.isUpComment(c),
      onSelectSort: (mode: number) => {
        void this.reloadComments(mode);
      },
      onOpenNoteSheet: () => {
        this.noteSheetOpen = true;
      },
      onOpenCommentCompose: () => {
        this.commentComposeOpen = true;
      },
      onToggleVideoCollapse: () => {
        this.setVideoCollapsed(!this.videoCollapsed, true, true);
      },
      onReloadComments: () => {
        void this.reloadComments(this.commentSortMode);
      },
      onLoadMoreComments: () => {
        void this.loadMoreComments();
      },
      onOpenFilterSettings: () => {
        this.stack.pushPathByName('settings_dyn_comment', null);
      },
      onUnfoldAiComment: (rpid: string) => {
        this.unfoldAiComment(rpid);
      },
      onBlockAiCommentUser: (c: CommentItem) => {
        this.blockAiCommentUser(c, false);
      },
      onBlockCommentUser: (c: CommentItem) => {
        this.blockAiCommentUser(c, true);
      },
      onOpenUpSpace: (c: CommentItem) => {
        const up: UpSpaceRouteParam | null = buildCommentUpSpaceRoute(c);
        if (up !== null) {
          if (this.isFullscreen) {
            this.isFullscreen = false;
            this.infoPanelMounted = true;
            void SafeArea.setFullscreenPlayer(false, false, false, true);
          }
          this.stack.pushPathByName('up_space', up);
        }
      },
      onOpenCommentLink: (link: CommentJumpLink) => {
        this.openCommentLink(link, false);
      },
      onToggleCommentExpanded: (rpid: string) => {
        this.toggleCommentExpanded(rpid);
      },
      onJumpTimestamp: (ts: number, label?: string) => {
        this.jumpToCommentTimestamp(ts, label ?? '');
      },
      onLikeComment: (c: CommentItem, cIdx: number) => {
        this.toggleMainCommentLike(c, cIdx);
      },
      onDislikeComment: (c: CommentItem, cIdx: number) => {
        this.toggleMainCommentDislike(c, cIdx);
      },
      onDeleteComment: (c: CommentItem, _cIdx: number) => {
        this.confirmDeleteMainComment(c);
      },
      onOpenSubReplies: (c: CommentItem, targetSub?: CommentItem) => {
        if (playerShouldIgnoreCommentSubReplyOpen(this.commentSubTapGuard, this.subSheetDismissing, Date.now())) {
          return;
        }
        this.openSubReplies(c, false, false, targetSub);
      },
      onTapCommentCard: (c: CommentItem) => {
        const now: number = Date.now();
        if ((now - this.lastCommentLinkTapAt) < 280 || (now - this.lastCommentLongPressAt) < 450 ||
          playerShouldIgnoreCommentSubReplyOpen(this.commentSubTapGuard, this.subSheetDismissing, now)) {
          return;
        }
        this.openSubReplies(c);
      },
      onLongPressCopyComment: (c: CommentItem) => {
        if (!shouldEnableWholeCommentLongPress(PrefsStore.settings().commentCopyMode)) {
          return;
        }
        this.lastCommentLongPressAt = Date.now();
        if (Format.copyText(c.content)) {
          Haptics.success();
          Toast.ok(resolveCommentCopyToastText('main'));
        }
      },
      onTextSelectionActiveChange: (active: boolean) => {
        this.commentTextSelecting = active;
      },
      onListTouch: (ev: TouchEvent) => {
        this.handleCommentTouch(ev);
      },
      onListWillScroll: (scrollOffset: number, scrollSource: ScrollSource) => {
        this.handleCommentWillScroll(scrollOffset, scrollSource);
      },
      shouldBlockScrollForStageDrag: (scrollOffset: number, scrollSource: ScrollSource): boolean => {
        return this.shouldBlockPanelScrollForPortraitExpand(scrollOffset, scrollSource);
      },
      onListReachStart: () => {
        this.handleCommentReachStart();
      },
      onListScrollStop: () => {
        this.commentCollapseDragAccum = 0;
        this.commentExpandPullAccum = 0;
        clearCommentHeaderScrollAccum(this.commentHeaderScroll);
      }
    })
  }

  @Builder
  playerRelatedTabContent(isDual: boolean) {
    PlayerRelatedTabView({
      relatedDataRev: this.panelData.syncRelated(this.related),
      isCompactSplit: isDual ? this.isCompactDualRight() : this.panelMetrics.compactSplit,
      relatedEntered: this.relatedEntered,
      contentTopPad: this.playerPanelContentTopPadFor('related'),
      bottomInset: this.panelMetrics.bottomInset,
      panelData: this.panelData,
      scroller: this.relatedTabScroller,
      onOpenVideo: (v: VideoCardItem) => {
        this.switchToVideo(v);
      },
      onBlockUp: (v: VideoCardItem) => {
        this.handleRelatedBlockUp(v);
      },
      onNotInterested: (v: VideoCardItem, reason: VideoNotInterestedReason) => {
        this.handleRelatedNotInterested(v, reason);
      },
      onRelatedScroll: (yOffset: number) => {
        this.relatedTabScrollOffsetY = Number.isFinite(yOffset) && yOffset > 0 ? yOffset : 0;
      },
      shouldBlockScrollForStageDrag: (scrollOffset: number, scrollSource: ScrollSource): boolean => {
        return this.shouldBlockPanelScrollForPortraitExpand(scrollOffset, scrollSource);
      }
    })
  }

  @Builder
  playerAiTabContent() {
    PlayerAiTabView({
      isPanelImmersive: this.isPlayerPanelImmersiveActive(),
      isCompactHeight: this.panelMetrics.compactHeight,
      contentTopPad: this.playerPanelContentTopPadFor('ai'),
      bottomInset: this.panelMetrics.bottomInset,
      aiSubMode: this.aiSubMode,
      hasAiSummary: this.aiSummary !== null,
      aiSummaryText: this.aiSummary !== null ? this.aiSummary.summary : '',
      aiDataRev: this.panelData.syncAiData(
        this.aiSummary !== null ? this.aiSummary.outline : [],
        this.effectiveAiSubtitleCues()
      ),
      aiSummarySource: this.aiSummary !== null && this.aiSummary.source !== undefined ? this.aiSummary.source : '',
      hasCustomAiApi: this.hasCustomAiApi(),
      aiSummaryEnabled: this.isAiSummaryEnabled(),
      aiPreferOfficial: this.isAiPreferOfficial(),
      aiModelName: this.currentAiModelName(),
      aiLoading: this.aiLoading,
      aiLoadingHint: this.aiLoadingHint,
      aiError: this.aiError,
      currentBvid: this.currentBvid,
      videoTitle: this.detail !== null ? this.detail.title : this.param.title,
      videoDesc: this.detail !== null ? this.detail.desc : '',
      aiTranscriptSource: this.aiContextSource,
      hasOfficialSubtitleTracks: this.officialSubtitleTracks().length > 0,
      subtitleTrackCount: this.subtitleTracks.length,
      asrAvailable: this.isAsrAvailableForAi(),
      asrConfigured: this.isAsrConfigured(),
      asrEnabled: this.isAsrEnabled(),
      asrKeyMissing: this.isAsrKeyMissing(),
      subtitleAllowedForAi: this.isSubtitleAllowedForAi(),
      asrLoading: this.aiAsrLoading,
      asrStatusHint: this.aiAsrHint,
      panelData: this.panelData,
      scroller: this.aiTabScroller,
      onSelectSubMode: (id: string) => {
        this.switchAiSubMode(id);
      },
      onLoadAiSummary: () => {
        void this.loadAiSummary(false);
      },
      onUseCustomAiSummary: () => {
        void this.loadAiSummary(true);
      },
      onSeekSecFromChat: (sec: number) => { this.jumpToCommentTimestamp(sec, '', '已跳转至 '); },
      onSeekSecFromOutline: (sec: number) => { this.jumpToCommentTimestamp(sec, '', '已跳转至 '); },
      onLoadSubtitlesForAi: () => {
        if (this.effectiveAiSubtitleCues().length === 0 && this.subtitleTracks.length > 0) {
          const official: SubtitleTrackMeta[] = this.officialSubtitleTracks();
          if (official.length === 0 && this.asrSubtitleCues.length > 0) {
            this.aiContextCues = this.asrSubtitleCues;
            this.aiContextSource = 'asr';
            return;
          }
          if (official.length === 0) {
            return;
          }
          const zhIdx: number = BiliVideoApi.pickChineseSubtitleIndex(official);
          const pickIdx: number = zhIdx >= 0 ? zhIdx : 0;
          const reqSession: number = this.videoSessionSeq;
          void BiliVideoApi.fetchSubtitleCuesByUrl(official[pickIdx].url).then((cues: SubtitleCue[]) => {
            if (!this.pageDisposed && reqSession === this.videoSessionSeq && cues.length > 0) {
              this.aiContextCues = cues;
              this.aiContextSource = 'official';
              if (this.subtitleOn && this.activeSubIdx >= 0 && this.subtitleCues.length === 0) {
                this.subtitleCues = cues;
                this.syncSubtitleAtMs(this.currentMs);
              }
            }
          });
        }
      },
      onOpenAiSettings: () => {
        this.stack.pushPathByName('settings_ai', null);
      },
      onPrepareTranscript: async (): Promise<SubtitleCue[]> => {
        return await this.resolveAiTranscriptCues(this.currentBvid, this.currentCid, this.videoSessionSeq);
      },
      onForceAsrTranscript: async (forceRefresh: boolean): Promise<SubtitleCue[]> => {
        return await this.triggerManualAsrSubtitle(forceRefresh, true);
      },
      shouldBlockScrollForStageDrag: (scrollOffset: number, scrollSource: ScrollSource): boolean => {
        return this.shouldBlockPanelScrollForPortraitExpand(scrollOffset, scrollSource);
      }
    })
  }

  /** 下方双栏顶栏（非沉浸模式）：左 48% 简介与推荐标题胶囊，右 52% 评论/AI 切换与缓存/发弹幕 */
  @Builder
  playerDualBottomHeader() {
    PlayerDualBottomHeader({
      dualLeftWidth: this.bottomDualLeftWidth(),
      showRelatedHint: PrefsStore.settings().showRelatedVideos && this.related.length > 0 && !this.isCompactDualLeft(),
      compactDualLeft: this.isCompactDualLeft(),
      compactDualRight: this.isCompactDualRight(),
      tightHeight: this.isCompactPanelHeight() || this.isShortCommentViewport(),
      dualRightTabs: this.dualRightTabDisplay,
      dualRightTab: this.effectiveDualRightTab(),
      scrollDualRightTabs: this.shouldScrollDualRightTabs(),
      compactDualRightTabs: this.shouldUseCompactDualRightTabs(),
      showDanmakuLabel: this.showDualRightDanmakuLabel(),
      caching: this.cachingOffline || this.offlineCacheBusy,
      onIntroTap: () => {
        this.scrollIntroToTop();
      },
      onSelectDualRightTab: (id: string) => {
        this.selectDualRightTab(id, true);
      },
      onDownload: () => {
        this.openDownloadSheet();
      },
      onSendDanmaku: () => {
        this.dmSheetOpen = true;
      }
    })
  }

  /** 下方双栏内容区（左 48% 简介+相关推荐，右 52% 评论区/其余页签，各自独立滚动；沉浸光感下左右分持独立单/双行 Tabs 顶栏防互遮） */
  @Builder
  playerDualBottomContent(fillHeight: boolean) {
    Row() {
      Stack({ alignContent: Alignment.Top }) {
        this.playerIntroTabContent(true)

        if (fillHeight && this.hasTopBarMask()) {
          TopGradientBlurBackdrop({
            maskHeightVp: this.playerDualLeftTopMaskSpec().maskHeightVp,
            topInset: this.playerDualLeftTopMaskSpec().topInset,
            doubleRow: this.playerDualLeftTopMaskSpec().doubleRow,
            immersive: false,
            edgeOnly: this.playerDualLeftTopMaskSpec().edgeOnly
          })
            .zIndex(2)
        }

        if (fillHeight) {
          Tabs({ barPosition: BarPosition.End, barModifier: this.panelHeaderBarModifier }) {
            TabContent() {
              Column()
                .width('100%')
                .height('100%')
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.None)
            }
            .tabBar(this.playerPanelFloatingHeader('left'))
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
          .height(this.playerPanelHeaderHeight('left'))
          .clip(false)
          .backgroundColor(Color.Transparent)
          .zIndex(3)
          .hitTestBehavior(HitTestMode.Transparent)
        }
      }
      .id('player_dual_left_col')
      .width(this.bottomDualLeftWidth())
      .flexShrink(0)
      .height('100%')
      .clip(true)

      Row()
        .width(0.5)
        .height('100%')
        .backgroundColor(this.pal.lineSoft)

      Stack({ alignContent: Alignment.Top }) {
        if (this.dualRightTabDisplay.length <= 1) {
          if (this.dualRightTabDisplay.length === 1 && this.dualRightTabDisplay[0].id === 'ai') {
            this.playerAiTabContent()
          } else if (this.dualRightTabDisplay.length === 1 && this.dualRightTabDisplay[0].id === 'related') {
            this.playerRelatedTabContent(true)
          } else {
            this.playerCommentTabContent(true)
          }
        } else {
          Swiper(this.dualRightSwiperCtrl) {
            ForEach(this.dualRightTabDisplay, (tab: SegmentOption) => {
              if (tab.id === 'comments') {
                this.playerCommentTabContent(true)
              } else if (tab.id === 'related') {
                this.playerRelatedTabContent(true)
              } else {
                this.playerAiTabContent()
              }
            }, (tab: SegmentOption) => 'dtab_' + tab.id)
          }
          .index(this.dualRightSwiperInitIdx)
          .loop(false)
          .indicator(false)
          .cachedCount(1)
          .effectMode(EdgeEffect.Spring)
          .duration(Motion.swiperDuration(260, this.animationSpeed))
          .curve(Motion.smoothDecelFor(this.animationSpeed))
          .disableSwipe(this.shouldDisablePanelSwipe())
          .onGestureRecognizerJudgeBegin((_event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
            if (current.isBuiltIn() && current.getType() === GestureControl.GestureType.PAN_GESTURE &&
              this.shouldRejectPanelSwipeGesture()) {
              return GestureJudgeResult.REJECT;
            }
            return GestureJudgeResult.CONTINUE;
          })
          .onAnimationStart((_fromIdx: number, targetIdx: number) => {
            if (targetIdx >= 0 && targetIdx < this.dualRightTabDisplay.length) {
              this.dualRightSwiperInitIdx = targetIdx;
              const nextId: string = this.dualRightTabDisplay[targetIdx].id;
              if (this.dualRightTab !== nextId) {
                this.applyDualRightTab(nextId, true);
                if (nextId === 'comments' && this.pendingSecondaryLoad !== null) {
                  this.flushPendingSecondaryLoads();
                }
                if (nextId === 'related' && this.related.length > 0) {
                  this.triggerRelatedEnterAnim(60);
                }
                if (nextId === 'ai') {
                  this.maybeAutoLoadAiSummary();
                }
              }
            }
          })
          .onChange((idx: number) => {
            if (idx >= 0 && idx < this.dualRightTabDisplay.length) {
              this.dualRightSwiperInitIdx = idx;
              const nextId: string = this.dualRightTabDisplay[idx].id;
              if (this.dualRightTab !== nextId) {
                Haptics.tick();
                this.applyDualRightTab(nextId, true);
                if (nextId === 'comments' && this.pendingSecondaryLoad !== null) {
                  this.flushPendingSecondaryLoads();
                }
                if (nextId === 'related' && this.related.length > 0) {
                  this.triggerRelatedEnterAnim(60);
                }
                if (nextId === 'ai') {
                  this.maybeAutoLoadAiSummary();
                }
              }
            }
          })
          .width('100%')
          .height('100%')
        }

        if (fillHeight && this.hasTopBarMask()) {
          TopGradientBlurBackdrop({
            maskHeightVp: this.playerPanelTopMaskSpec().maskHeightVp,
            topInset: this.playerPanelTopMaskSpec().topInset,
            doubleRow: this.playerPanelTopMaskSpec().doubleRow,
            immersive: false,
            edgeOnly: this.playerPanelTopMaskSpec().edgeOnly
          })
            .zIndex(2)
        }

        if (fillHeight) {
          Tabs({ barPosition: BarPosition.End, barModifier: this.panelHeaderBarModifier }) {
            TabContent() {
              Column()
                .width('100%')
                .height('100%')
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.None)
            }
            .tabBar(this.playerPanelFloatingHeader('right'))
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
          .height(this.playerPanelHeaderHeight('right'))
          .clip(false)
          .backgroundColor(Color.Transparent)
          .zIndex(3)
          .hitTestBehavior(HitTestMode.Transparent)
        }
      }
      .id('player_dual_right_col')
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .height('100%')
      .clip(true)
    }
    .id('player_dual_bottom_body')
    .width('100%')
    .layoutWeight(fillHeight ? 0 : 1)
    .height(fillHeight ? '100%' : undefined)
  }

  @Builder
  playerPanelSwiper(fillHeight: boolean) {
    Swiper(this.panelSwiperCtrl) {
      ForEach(this.panelTabs, (tab: SegmentOption) => {
        if (tab.id === 'intro') {
          this.playerIntroTabContent(false)
        } else if (tab.id === 'comments') {
          this.playerCommentTabContent(false)
        } else if (tab.id === 'related') {
          this.playerRelatedTabContent(false)
        } else {
          // AI 总结 + AI 字幕流式多轮问答（对齐 PiliNara）
          this.playerAiTabContent()
        }
      }, (tab: SegmentOption) => 'ptab_' + tab.id)
    }
    .index(this.panelSwiperInitIdx)
    .loop(false)
    .indicator(false)
    .cachedCount(this.heroPanelPreloadReady ? 1 : 0)
    .effectMode(EdgeEffect.Spring)
    .duration(Motion.swiperDuration(260, this.animationSpeed))
    .curve(Motion.smoothDecelFor(this.animationSpeed))
    .disableSwipe(this.shouldDisablePanelSwipe())
    .onGestureRecognizerJudgeBegin((_event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
      if (current.isBuiltIn() && current.getType() === GestureControl.GestureType.PAN_GESTURE &&
        this.shouldRejectPanelSwipeGesture()) {
        return GestureJudgeResult.REJECT;
      }
      return GestureJudgeResult.CONTINUE;
    })
    .onAnimationStart((_fromIdx: number, targetIdx: number) => {
      if (targetIdx >= 0 && targetIdx < this.panelTabs.length) {
        this.panelSwiperInitIdx = targetIdx;
        const nextId: string = this.panelTabs[targetIdx].id;
        if (this.activeTab !== nextId) {
          this.applyActivePanelTab(nextId, true);
          if (nextId === 'comments' && this.pendingSecondaryLoad !== null) {
            this.flushPendingSecondaryLoads();
          }
          if (nextId === 'related' && this.related.length > 0) {
            this.triggerRelatedEnterAnim(60);
          }
          if (nextId === 'ai') {
            this.maybeAutoLoadAiSummary();
          }
        }
      }
    })
    .onChange((idx: number) => {
      if (idx >= 0 && idx < this.panelTabs.length) {
        this.panelSwiperInitIdx = idx;
        const nextId: string = this.panelTabs[idx].id;
        if (this.activeTab !== nextId) {
          Haptics.tick();
          this.applyActivePanelTab(nextId, true);
          if (nextId === 'comments' && this.pendingSecondaryLoad !== null) {
            this.flushPendingSecondaryLoads();
          }
          if (nextId === 'related' && this.related.length > 0) {
            this.triggerRelatedEnterAnim(60);
          }
          if (nextId === 'ai') {
            this.maybeAutoLoadAiSummary();
          }
        }
      }
    })
    .layoutWeight(fillHeight ? 0 : 1)
    .height(fillHeight ? '100%' : undefined)
    .width('100%')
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

        Stack({ alignContent: Alignment.TopStart }) {
        Column() {
        // 状态栏黑色顶衬（保活节点，随全屏/左右分栏无缝收放高度，避免反复挂载卸载引发旋转抖动）
        Row()
          .width('100%')
          .height((this.isFullscreen || this.isWideSplitLayout()) ? 0 : this.topInset)
          .backgroundColor('#000000')

        Flex({ direction: this.isWideSplitLayout() ? FlexDirection.Row : FlexDirection.Column }) {
        // 1. 原生视频舞台（直板机/方形内屏置顶，宽横屏展开态左侧分栏；单树保活避免开合重建表面）
        Stack({ alignContent: Alignment.Center }) {
          if (!this.shouldHideVideoSurfaceForHero()) {
            if (this.vrModeActive) {
              VrSurfaceView({
                surfaceKey: 'balabala_vr_surface',
                vrCtrl: this.vrCtrl,
                hdrActive: this.isHdrActive,
                onVideoSurfaceReady: (vSid: string, dSid: string) => {
                  void this.onVrVideoSurfaceReady(vSid, dSid);
                },
                onVideoSurfaceDestroyed: (vSid: string) => {
                  this.vrVideoSurfaceId = '';
                  this.vrDisplaySurfaceId = '';
                  if (this.avCtrl !== null) {
                    this.avCtrl.markSurfaceDetached(vSid);
                  }
                },
                onVrInitFailed: () => {
                  Toast.info('当前设备暂不支持全景渲染，已回退普通画面');
                  this.disableVrMode(false);
                }
              })
                .width('100%')
                .height('100%')
            } else if (this.colorPlan.surfaceKind === 'vpe') {
              ColorSurfaceView({
                surfaceKey: 'balabala_color_vpe', colorCtrl: this.colorHost.ctrl, surfaceKind: 'vpe',
                hdrBrightnessVal: this.colorPlan.hdrBrightness, hdrTypeVal: this.colorPlan.hdrType,
                onVideoSurfaceReady: (vSid: string, dSid: string) => { void this.onColorVideoSurfaceReady(vSid, dSid); },
                onVideoSurfaceDestroyed: (vSid: string) => { this.colorHost.onVideoSurfaceDestroyed(vSid, this.avCtrl); },
                onColorInitFailed: (kind: 'vpe') => { this.handleColorPipelineFallback(kind, false); }
              })
                .scale({ x: this.videoMirrored ? -this.videoScale : this.videoScale, y: this.videoScale })
                .translate({ x: this.videoPanX, y: this.videoPanY })
                .animation((this.isZoomInteracting || this.isOrientationTransitioning || this.windowRotating) ? null : Motion.flagshipSpring(0, this.animationSpeed))
                .width(this.renderVideoBox().w).height(this.renderVideoBox().h)
            } else {
              XComponent({
                id: 'balabala_video_surface',
                type: XComponentType.SURFACE,
                controller: this.xController
              })
                .scale({
                  x: this.videoMirrored ? -this.videoScale : this.videoScale,
                  y: this.videoScale
                })
                .translate({ x: this.videoPanX, y: this.videoPanY })
                .animation((this.isZoomInteracting || this.isOrientationTransitioning || this.windowRotating) ? null : Motion.flagshipSpring(0, this.animationSpeed))
                .width(this.renderVideoBox().w)
                .height(this.renderVideoBox().h)
                .backgroundColor('#000000')
                .hdrBrightness(this.colorPlan.hdrBrightness, this.colorPlan.hdrType)
                .onLoad(() => {
                  applyOpaqueVideoSurfaceConfig(this.xController);
                  const sid: string = this.xController.getXComponentSurfaceId();
                  void this.onSurfaceReady(sid);
                })
                .onDestroy(() => {
                  const oldSid: string = this.surfaceId;
                  this.surfaceId = '';
                  if (this.avCtrl !== null) {
                    this.avCtrl.markSurfaceDetached(oldSid);
                  }
                })
            }
          }

          // 首帧前封面占位，以及一镜到底退场冻结时作为无缝底图
          if ((!this.firstFrameReady || this.heroPopFrozen) && !this.audioOnlyMode) {
            Image(this.resolvedStageCover())
              .width('100%')
              .height('100%')
              .objectFit(this.stageCoverFit())
              .syncLoad(this.isLocalStageCover())
              .scale({ x: this.switchInStageScale, y: this.switchInStageScale })
              .translate({ x: this.switchInStageTx, y: 0 })
          }

          // 播放页内切换视频/返回上一视频时的离场封面层（纯 GPU 平滑滑出）
          if (this.switchOutCover !== '' && !this.audioOnlyMode) {
            Image(this.switchOutCover)
              .width('100%')
              .height('100%')
              .objectFit(this.switchOutFit)
              .backgroundColor('#000000')
              .scale({ x: this.switchOutScale, y: this.switchOutScale })
              .translate({ x: this.switchOutTx, y: 0 })
              .opacity(this.switchOutOpacity)
              .hitTestBehavior(HitTestMode.None)
          }

          // 一镜到底退场瞬间捕获的实时视频冻结帧（规避 XComponentType.SURFACE 缩放/释放闪黑）
          if (this.heroPopFrozen && this.heroPopSnap !== null && !this.audioOnlyMode) {
            Image(this.heroPopSnap)
              .width(this.renderVideoBox().w)
              .height(this.renderVideoBox().h)
              .objectFit(ImageFit.Fill)
              .syncLoad(true)
              .scale({
                x: this.videoMirrored ? -this.videoScale : this.videoScale,
                y: this.videoScale
              })
              .translate({ x: this.videoPanX, y: this.videoPanY })
              .opacity(this.heroPopSnapOpacity)
          }

          // 原生 60Hz 弹幕画布层（一镜到底进场首帧延后至落定后分阶段挂载，关闭弹幕时直接卸载全屏 Canvas 图层节省 GPU 合成与显存开销）
          if (this.heroDanmakuMounted && this.danmakuOn && !this.audioOnlyMode && !this.dataSaverHold && !this.isVideoCollapsedActive()) {
            DanmakuOverlay({
              isLive: false,
              isPlaying: this.isPlaying,
              pausedForTransition: this.heroActive || this.isOrientationTransitioning || this.windowRotating,
              dmEnabled: this.danmakuOn && !this.audioOnlyMode && !this.dataSaverHold && !this.isVideoCollapsedActive(),
              seekRevision: this.danmakuSeekRev,
              opacityLevel: this.dmPrefs.opacity,
              fontScale: this.dmPrefs.fontScale,
              displayArea: this.effectiveDanmakuArea(),
              speedScale: this.dmPrefs.speed,
              lineHeightScale: this.dmPrefs.lineHeight,
              strokeStyle: this.dmPrefs.strokeStyle,
              strokeWidth: this.dmPrefs.strokeWidth,
              fontWeightMode: this.dmPrefs.fontWeight,
              fontFamily: this.dmPrefs.fontFamily,
              topMargin: this.dmPrefs.topMargin,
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
              .opacity(this.heroPopFrozen ? 0 : ((this.controlsVisible && this.pickedDanmaku === null) ? 0.55 : 1.0) * this.heroOverlayOpacity)
              .animation((this.heroActive || this.heroPopFrozen || this.isOrientationTransitioning || this.windowRotating) ? null : Motion.fadeOpts(160, this.animationSpeed))
              .hitTestBehavior(HitTestMode.None)
          }

          // CC / AI 外挂双语字幕实时叠加层（独立组件监听 settingsRev 响应全部自定义样式与位置）
          if (this.subtitleOn && (this.activeSubtitleText !== '' || this.activeSecondarySubText !== '') && !this.audioOnlyMode) {
            PlayerSubtitleOverlay({
              activeSubtitleText: this.activeSubtitleText,
              activeSecondarySubText: this.activeSecondarySubText,
              isFullscreen: this.isFullscreen,
              isLandscapeFs: this.isLandscapeFullscreen(),
              isWideSplit: this.isWideSplitLayout(),
              stageH: this.effectiveStageH(),
              controlsActive: this.controlsVisible && !this.screenLocked && !this.isVideoCollapsedActive(),
              controlsFloorPad: this.subtitleControlsFloorPad(),
              overlayOpacity: this.heroPopFrozen ? 0 : this.heroOverlayOpacity
            })
          }

          // 全自定义手势交互层（锁屏时仅响应单击呼出解锁钮；支持三区双击累加、中区竖滑进退全屏、长按上滑锁定+左右调速、横滑上滑取消与智感拇指侧映射）
          Row()
            .width('100%')
            .height('100%')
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
                  // 若本次按下刚命中底部进度条 Slider（外层透传兜底），严禁误清本次拖拽态或抢占手势
                  if (this.sliderBarTouchActive && (Date.now() - this.sliderBarTouchTs) < 120) {
                    this.panDownValid = false;
                    return;
                  }
                  // 新单指起手自愈：若前次双指缩放/系统手势中断漏发结束回调，立即解除残留锁态防止拖屏失效
                  if (this.isPinching) {
                    this.finishPinchZoom();
                  }
                  if (this.dragMode !== '' || this.isDraggingSlider) {
                    this.cancelDragForPinch();
                  }
                  this.panDownX = x;
                  this.panDownY = y;
                  this.panDownValid = Number.isFinite(x) && Number.isFinite(y);
                } else {
                  this.panDownValid = false;
                }
                this.lastTouchX = x;
                this.lastTouchY = y;
                this.longPressStartX = x;
                this.longPressStartY = y;
                this.gestureHud.longPressLockArmed = false;
              } else if (ev.type === TouchType.Move) {
                this.lastTouchX = x;
                this.lastTouchY = y;
                if (this.longPressBoosting && !this.gestureHud.keyboardSpeedBoosting) {
                  const cfg: AppSettings = PrefsStore.settings();
                  if (cfg.longPressSlideUpLock) {
                    const dy: number = y - this.longPressStartY;
                    const swipeUnlock: boolean = this.isSwipeUnlockActiveInLongPress();
                    const vertRes: LongPressVerticalResult = playerComputeLongPressVerticalArm(
                      dy,
                      swipeUnlock,
                      this.speedLockUnlockModeNow()
                    );
                    this.gestureHud.longPressDragOffsetY = vertRes.dragOffsetY;
                    if (swipeUnlock) {
                      if (vertRes.armed !== this.gestureHud.longPressUnlockArmed) {
                        this.gestureHud.longPressUnlockArmed = vertRes.armed;
                        Haptics.tick();
                      }
                    } else if (vertRes.armed !== this.gestureHud.longPressLockArmed) {
                      this.gestureHud.longPressLockArmed = vertRes.armed;
                      Haptics.tick();
                    }
                  }
                  if (cfg.longPressSlideSpeed) {
                    const speedStep: ClampedLongPressSpeedStep = playerComputeClampedLongPressSpeedStep(
                      x,
                      this.longPressStartX,
                      this.longPressBaseSpeedIdx,
                      this.longPressCurrentSpeedIdx,
                      LONG_SLIDE_SPEEDS
                    );
                    this.longPressStartX = speedStep.nextAnchorX;
                    const nextIdx: number = speedStep.nextIdx;
                    if (nextIdx !== this.longPressCurrentSpeedIdx) {
                      this.longPressCurrentSpeedIdx = nextIdx;
                      const nextSp: number = LONG_SLIDE_SPEEDS[nextIdx];
                      if (nextSp !== this.playbackSpeed) {
                        this.playbackSpeed = nextSp;
                        this.dmHitBridge.setPlaybackSpeed(nextSp);
                        if (this.avCtrl !== null) {
                          this.avCtrl.setSpeed(nextSp);
                        }
                        Haptics.tick();
                      }
                    }
                  }
                }
              } else if (ev.type === TouchType.Up) {
                // 最后一根手指离屏时兜底收敛可能因系统打断漏发的捏合/长按残留态
                if (ev.touches.length <= 1) {
                  if (this.isPinching) {
                    this.finishPinchZoom();
                  }
                  this.panDownValid = false;
                }
              }
            })
            .onGestureRecognizerJudgeBegin((_event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
              if (this.sliderBarTouchActive) {
                return GestureJudgeResult.REJECT;
              }
              const gType: GestureControl.GestureType = current.getType();
              if (gType === GestureControl.GestureType.LONG_PRESS_GESTURE) {
                const cfg: AppSettings = PrefsStore.settings();
                if (this.screenLocked || this.isPinching || this.gestureHud.keyboardSpeedBoosting || !cfg.longPressBoostOn || !this.isPlaying || this.param.isLive === true) {
                  return GestureJudgeResult.REJECT;
                }
              } else if (gType === GestureControl.GestureType.PINCH_GESTURE) {
                if (!playerCanPinchZoom(
                  this.screenLocked,
                  this.audioOnlyMode,
                  this.vrModeActive || PrefsStore.settings().pinchZoomOn,
                  this.dataSaverHold || this.cellularConfirmHold
                )) {
                  return GestureJudgeResult.REJECT;
                }
              }
              return GestureJudgeResult.CONTINUE;
            })
            .gesture(
              GestureGroup(GestureMode.Parallel,
                GestureGroup(GestureMode.Exclusive,
                  TapGesture({ count: 2 })
                    .onAction((e: GestureEvent) => {
                      if (this.screenLocked || this.isPinching) {
                        return;
                      }
                      const cfg: AppSettings = PrefsStore.settings();
                      if (this.param.isLive === true || cfg.doubleTapAction === 'none') {
                        return;
                      }
                      Haptics.tap();
                      if (cfg.doubleTapAction === 'seek_10' && this.durationMs > 0) {
                        const seekSec: number = Math.max(5, cfg.doubleTapSeekSec);
                        const tapFinger: FingerInfo | undefined = (e.fingerList !== undefined && e.fingerList.length > 0) ? e.fingerList[0] : undefined;
                        const tapX: number = tapFinger !== undefined ? tapFinger.localX : (this.stageW * 0.5);
                        if (tapX < this.stageW * 0.33) {
                          this.seekAndSync(this.currentMs - seekSec * 1000, true);
                          if (cfg.doubleTapStackSeek) {
                            this.triggerStackDoubleSeek('left', seekSec);
                          } else {
                            Toast.playerInfo('快退 ' + seekSec + ' 秒');
                          }
                          return;
                        } else if (tapX > this.stageW * 0.67) {
                          this.seekAndSync(this.currentMs + seekSec * 1000, true);
                          if (cfg.doubleTapStackSeek) {
                            this.triggerStackDoubleSeek('right', seekSec);
                          } else {
                            Toast.playerInfo('快进 ' + seekSec + ' 秒');
                          }
                          return;
                        }
                      }
                      this.togglePlayPauseWithSilentPolicy();
                    }),
                  TapGesture({ count: 1 })
                    .onAction((e: GestureEvent) => {
                      if (this.isPinching) {
                        return;
                      }
                      const hadPickedDm: boolean = this.pickedDanmaku !== null;
                      let hitDm: DanmakuItem | null = null;
                      let hitAnchor: PickedDanmakuAnchor | null = null;
                      if (!hadPickedDm && !this.screenLocked && PrefsStore.settings().danmakuClickEnabled && this.danmakuOn && !this.audioOnlyMode) {
                        const singleFinger: FingerInfo | undefined = (e.fingerList !== undefined && e.fingerList.length > 0) ? e.fingerList[0] : undefined;
                        if (singleFinger !== undefined) {
                          const tx: number = singleFinger.localX;
                          const topPad: number = this.danmakuTopSafePad();
                          const ty: number = singleFinger.localY - this.danmakuTopSafePad();
                          const hitMatch: DanmakuHitMatch | null = this.dmHitBridge.hitTestMatch(tx, ty);
                          if (hitMatch !== null) {
                            hitDm = hitMatch.item;
                            hitAnchor = { x: hitMatch.x, y: hitMatch.y + topPad, width: hitMatch.width, height: hitMatch.height, tapX: tx };
                          }
                        }
                      }
                      const tapAction: PickedDanmakuStageTapAction = decideStageTapWithPickedDanmaku(hadPickedDm, hitDm !== null);
                      if (tapAction === 'dismiss_only') {
                        this.dismissPickedDanmaku();
                        return;
                      }
                      if (tapAction === 'pick_danmaku' && hitDm !== null) {
                        Haptics.tick();
                        this.showPickedDanmaku(hitDm, hitAnchor);
                        return;
                      }
                      this.toggleControls();
                    }),
                  LongPressGesture({ repeat: false, duration: PrefsStore.settings().longPressDelayMs })
                    .onAction(() => {
                      if (this.screenLocked || this.isPinching || this.gestureHud.keyboardSpeedBoosting) {
                        return;
                      }
                      const cfg: AppSettings = PrefsStore.settings();
                      if (!cfg.longPressBoostOn || !this.isPlaying || this.param.isLive === true) {
                        return;
                      }
                      Haptics.long();
                      // 若当前已处于「上滑锁定倍速」状态，保留最初锁前原速，绝不被锁定倍速覆盖
                      const wasLocked: boolean = this.gestureHud.speedLockedBySlide;
                      if (!wasLocked) {
                        this.speedBeforeBoost = this.playbackSpeed;
                      }
                      // 长按真正生效瞬间以当前指尖位置重新锚定，避免 300~500ms 蓄力期间轻微滚动立刻误切倍速
                      this.longPressStartX = this.lastTouchX;
                      this.longPressStartY = this.lastTouchY;
                      this.longPressBoosting = true;
                      this.gestureHud.beginLongPress(wasLocked);
                      const startSp: number = wasLocked
                        ? this.playbackSpeed
                        : (this.playbackSpeed > this.speedBeforeBoost ? this.playbackSpeed : cfg.longPressSpeed);
                      const baseIdx: number = playerFindNearestLongSlideSpeedIdx(startSp, LONG_SLIDE_SPEEDS);
                      this.longPressBaseSpeedIdx = baseIdx;
                      this.longPressCurrentSpeedIdx = baseIdx;
                      this.playbackSpeed = startSp;
                      this.dmHitBridge.setPlaybackSpeed(startSp);
                      if (this.avCtrl !== null) {
                        this.avCtrl.setLongPressBoostActive(true);
                        this.avCtrl.setSpeed(startSp);
                      }
                    })
                    .onActionEnd(() => {
                      if (this.longPressBoosting && !this.gestureHud.keyboardSpeedBoosting) {
                        const cfg: AppSettings = PrefsStore.settings();
                        const hintMode: SpeedLockHintMode = normalizeSpeedLockHintMode(cfg.speedLockHintMode, cfg.speedLockPillAutoHide);
                        const outcome: LongPressEndOutcome = playerResolveLongPressEndOutcome({
                          swipeUnlockMode: this.isSwipeUnlockActiveInLongPress(),
                          unlockArmed: this.gestureHud.longPressUnlockArmed,
                          lockArmed: this.gestureHud.longPressLockArmed,
                          slideUpLockEnabled: cfg.longPressSlideUpLock,
                          playbackSpeed: this.playbackSpeed,
                          speedBeforeBoost: this.speedBeforeBoost,
                          hintMode: hintMode,
                          wasLocked: this.gestureHud.longPressEnteredFromLocked,
                          speedChangedDuringHold: this.longPressCurrentSpeedIdx !== this.longPressBaseSpeedIdx
                        });
                        this.longPressBoosting = false;
                        this.gestureHud.clearLongPressActiveFlags();
                        if (this.avCtrl !== null) {
                          this.avCtrl.setLongPressBoostActive(false);
                        }
                        if (outcome.keepSpeedLocked) {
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
                          if (this.avCtrl !== null) {
                            this.avCtrl.setSpeed(outcome.nextSpeed);
                          }
                          if (outcome.action === 'unlock') {
                            Haptics.soft();
                          }
                        }
                        if (outcome.toastMessage !== '') {
                          Toast.playerInfo(outcome.toastMessage);
                        }
                        const liveMs: number = this.dmHitBridge.getTimeMs();
                        if (liveMs > 0 && !this.isDraggingSlider) {
                          this.currentMs = liveMs;
                        }
                      }
                    })
                    .onActionCancel(() => {
                      if (this.longPressBoosting && !this.gestureHud.keyboardSpeedBoosting) {
                        const keepLocked: boolean = this.isSwipeUnlockActiveInLongPress();
                        this.longPressBoosting = false;
                        this.gestureHud.clearLongPressActiveFlags();
                        if (keepLocked) {
                          const cfg: AppSettings = PrefsStore.settings();
                          const hintMode: SpeedLockHintMode = normalizeSpeedLockHintMode(cfg.speedLockHintMode, cfg.speedLockPillAutoHide);
                          this.gestureHud.speedLockedBySlide = true;
                          this.gestureHud.speedLockPillVisible = hintMode === 'pill_keep';
                          if (this.avCtrl !== null) {
                            this.avCtrl.setLongPressBoostActive(false);
                          }
                        } else {
                          this.gestureHud.clearSpeedLockState();
                          this.playbackSpeed = this.speedBeforeBoost;
                          this.dmHitBridge.setPlaybackSpeed(this.speedBeforeBoost);
                          if (this.avCtrl !== null) {
                            this.avCtrl.setLongPressBoostActive(false);
                            this.avCtrl.setSpeed(this.speedBeforeBoost);
                          }
                        }
                        const liveMs: number = this.dmHitBridge.getTimeMs();
                        if (liveMs > 0 && !this.isDraggingSlider) {
                          this.currentMs = liveMs;
                        }
                      }
                    }),
                  PanGesture({ fingers: 1, direction: PanDirection.All, distance: 8 })
                    .onActionStart((e: GestureEvent) => {
                      if (this.screenLocked || this.isPinching) {
                        this.dragMode = '';
                        return;
                      }
                      const curStageW: number = this.effectiveStageW();
                      const curStageH: number = this.effectiveStageH();
                      const pt: number[] = this.resolvePanStartPoint(e, curStageW, curStageH);
                      const startX: number = pt[0];
                      const startY: number = pt[1];
                      // 360° 全景模式下，单指全向拖曳直接旋转全景镜头（仅保留 12vp 系统返回侧边防误触）
                      if (this.vrModeActive && !this.audioOnlyMode && !this.dataSaverHold && !this.cellularConfirmHold) {
                        if (Date.now() - this.lastPinchEndMs < 160 || startX < 12 || startX > curStageW - 12) {
                          this.dragMode = '';
                          return;
                        }
                        this.dragMode = 'vr_look';
                        this.vrPanLastX = 0;
                        this.vrPanLastY = 0;
                        this.vrCtrl.onDragStart();
                        return;
                      }
                      // 无论缩小（如 0.25x）还是放大状态，单指拖动均可直接平移画面
                      if (this.isVideoZoomed() && !this.audioOnlyMode) {
                        this.dragMode = 'pan';
                        this.isZoomInteracting = true;
                        this.panBaseX = this.videoPanX;
                        this.panBaseY = this.videoPanY;
                        this.panStartOffsetX = e.offsetX;
                        this.panStartOffsetY = e.offsetY;
                        return;
                      }
                      // 双指缩放刚松手短时间内抑制单指顺滑误触（避免先后抬指触发寻址/亮音）
                      if (Date.now() - this.lastPinchEndMs < VIDEO_ZOOM_POST_PINCH_GUARD_MS) {
                        this.dragMode = '';
                        return;
                      }
                      this.gestureHud.hideZoomHudNow();
                      // 适度系统边缘防误触（封顶 20vp，修复横屏/平板按百分比 8~10% 导致左右 70~96vp 巨大死区吞掉拖动的问题）
                      if (playerIsInEdgeDeadzone(startX, startY, curStageW, curStageH)) {
                        this.dragMode = '';
                        return;
                      }
                      this.gestureStartMs = this.currentMs;
                      this.fsSwipeAlreadyTriggered = false;
                      this.fsSwipePendingAction = 'none';
                      this.gestureHud.resetTransientOverlays();
                      this.panPendingStartX = startX;
                      this.panPendingStartY = startY;
                      this.beginDirectionalPanMode(startX, startY, e.offsetX, e.offsetY, curStageW, curStageH, true);
                    })
                    .onActionUpdate((e: GestureEvent) => {
                      if (this.isPinching) {
                        return;
                      }
                      if (this.dragMode === 'pending') {
                        if (Math.abs(e.offsetX) >= 14 || Math.abs(e.offsetY) >= 14) {
                          this.beginDirectionalPanMode(
                            this.panPendingStartX,
                            this.panPendingStartY,
                            e.offsetX,
                            e.offsetY,
                            this.effectiveStageW(),
                            this.effectiveStageH(),
                            false
                          );
                        }
                        if (this.dragMode === 'pending' || this.dragMode === '') {
                          return;
                        }
                      }
                      if (this.dragMode === 'vr_look') {
                        const dx: number = e.offsetX - this.vrPanLastX;
                        const dy: number = e.offsetY - this.vrPanLastY;
                        this.vrPanLastX = e.offsetX;
                        this.vrPanLastY = e.offsetY;
                        this.vrCtrl.onDragDelta(dx, dy, this.stageW, this.stageH, true);
                      } else if (this.dragMode === 'pan') {
                        const box: VideoRenderBox = this.renderVideoBox();
                        const clampedPan: VideoPanPoint = playerClampVideoPan(
                          this.panBaseX + (e.offsetX - this.panStartOffsetX),
                          this.panBaseY + (e.offsetY - this.panStartOffsetY),
                          box.w,
                          box.h,
                          this.effectiveStageW(),
                          this.effectiveStageH(),
                          this.videoScale
                        );
                        this.videoPanX = clampedPan.x;
                        this.videoPanY = clampedPan.y;
                      } else if (this.dragMode === 'portrait_expand') {
                        const res: PanelTouchMoveOutcome = this.portraitExpandTracker.updateVideoStageDrag(this.portraitExpandBounds(), e.offsetY);
                        if (res.shouldTickHaptic) { Haptics.tick(); }
                        this.updateHandlePortraitExpandDrag(res.stageH);
                      } else if (this.dragMode === 'fullscreen') {
                        const cfg: AppSettings = PrefsStore.settings();
                        const swRes: PlayerCenterFsSwipeOutcome = playerResolveCenterFsSwipeIntent({
                          isFullscreen: this.isFullscreen,
                          isLandscapeFullscreen: this.isLandscapeFullscreen(),
                          isPortraitFullscreen: this.isPortraitFullscreen(),
                          isPortraitVideo: this.isPortraitVideo(),
                          canSwitchOrientation: this.canSwitchFsOrientationNow(),
                          centerSwipeMode: cfg.centerSwipeFullscreen,
                          swipeDownPortraitOn: cfg.landscapeFsSwipeDownPortrait,
                          offsetY: e.offsetY
                        });
                        this.gestureHud.fsSwipeHudIsDown = swRes.isDown;
                        if (cfg.swipeFullscreenOnRelease) {
                          if (swRes.armed !== this.gestureHud.fsSwipeArmed) {
                            this.gestureHud.fsSwipeArmed = swRes.armed;
                            Haptics.tick();
                          }
                          this.fsSwipePendingAction = swRes.action;
                          this.gestureHud.fsSwipeHudText = swRes.hudText;
                        } else if (swRes.armed && swRes.action !== 'none' && !this.fsSwipeAlreadyTriggered) {
                          this.fsSwipeAlreadyTriggered = true;
                          this.fsSwipePendingAction = 'none';
                          this.gestureHud.clearFsSwipeHud();
                          this.dragMode = '';
                          this.executeCenterFsSwipeAction(swRes.action);
                        }
                      } else if (this.dragMode === 'seek' && this.durationMs > 0) {
                        const cfg: AppSettings = PrefsStore.settings();
                        let cancelToggled: boolean = false;
                        if (cfg.slideSeekCancelUp) {
                          const cancelNow: boolean = e.offsetY <= -48;
                          if (cancelNow !== this.gestureHud.seekCancelArmed) {
                            this.gestureHud.seekCancelArmed = cancelNow;
                            cancelToggled = true;
                            Haptics.tick();
                          }
                        }
                        if (!this.gestureHud.seekCancelArmed) {
                          const deltaMs: number = this.computeSlideSeekDeltaMs(e.offsetX, cfg.slideSeekRange);
                          this.dragPreviewMs = Math.max(0, Math.min(this.durationMs, this.gestureStartMs + deltaMs));
                          if (cancelToggled) {
                            this.seekHaptics.reanchor(this.dragPreviewMs, Date.now());
                          } else if (this.seekHaptics.update(this.dragPreviewMs, Date.now(), cfg.haptics, cfg.seekHaptics)) {
                            Haptics.tick();
                          }
                          this.syncDragPreviewFrame(this.dragPreviewMs);
                        }
                      } else if (this.dragMode === 'brightness') {
                        const bStep: BrightnessStepResult = playerComputeBrightnessStep(
                          this.gestureStartBright,
                          e.offsetY,
                          this.brightPanStartOffsetY,
                          this.effectiveStageH(),
                          this.isFullscreen
                        );
                        this.gestureStartBright = bStep.nextAnchorVal;
                        this.brightPanStartOffsetY = bStep.nextAnchorOffsetY;
                        this.brightnessVal = bStep.brightness;
                        this.hasCustomBrightness = true;
                        void SafeArea.setScreenBrightness(bStep.brightness);
                        const brightCfg: AppSettings = PrefsStore.settings();
                        if (this.brightHaptics.update(bStep.brightness, brightCfg.haptics, brightCfg.brightnessHaptics)) {
                          Haptics.tick();
                        }
                        this.gestureHud.setBrightnessHud(bStep.brightness);
                      } else if (this.dragMode === 'volume') {
                        // 灵敏无极连续音量映射（0%~100% 线性跟手 + 边界重锚零死区 + 预热系统音量面板实时同步）
                        const dragSpan: number = this.volumeGestureDragSpan();
                        const vStep: ClampedVerticalDragStep = playerComputeClampedVerticalStep(
                          this.volState.volStartRatio,
                          e.offsetY,
                          this.volState.volPanStartOffsetY,
                          dragSpan,
                          0.0,
                          1.0
                        );
                        this.volState.reanchorGesture(vStep.nextAnchorVal, vStep.nextAnchorOffsetY);
                        this.applySteplessVolume(vStep.value, true);
                      }
                    })
                    .onActionEnd((e: GestureEvent) => {
                      if (this.dragMode === 'vr_look') {
                        this.vrCtrl.onDragEnd(e.velocityX, e.velocityY, this.stageW, this.stageH, true);
                      } else if (this.dragMode === 'seek' && this.isDraggingSlider) {
                        const cancelled: boolean = this.gestureHud.seekCancelArmed;
                        this.isDraggingSlider = false;
                        this.gestureHud.seekCancelArmed = false;
                        if (cancelled) {
                          Toast.playerInfo('已取消进度跳转');
                        } else {
                          this.seekAndSync(this.dragPreviewMs, true);
                        }
                      } else if (this.dragMode === 'portrait_expand') {
                        const fin: PortraitExpandDragFinishResult = this.portraitExpandTracker.finishVideoStageDrag(
                          this.portraitExpandBounds(), Number.isFinite(e.velocityY) ? e.velocityY : 0, Date.now()
                        );
                        this.finishPortraitExpandDrag(fin.targetExpanded, fin.changed);
                      } else if (this.dragMode === 'fullscreen') {
                        const pendingAct: PlayerCenterFsSwipeAction = (this.gestureHud.fsSwipeArmed && !this.fsSwipeAlreadyTriggered)
                          ? this.fsSwipePendingAction : 'none';
                        this.fsSwipeAlreadyTriggered = false;
                        this.fsSwipePendingAction = 'none';
                        this.gestureHud.clearFsSwipeHud();
                        if (pendingAct !== 'none') {
                          this.executeCenterFsSwipeAction(pendingAct);
                        }
                      }
                      if (this.dragMode === 'volume') {
                        this.finishVolPanelSession(true);
                      }
                      if (this.dragMode === 'pan' && !this.isPinching) {
                        this.isZoomInteracting = false;
                      }
                      this.dragMode = '';
                      this.brightHaptics.reset();
                      this.seekHaptics.reset();
                      this.volState.resetGestureHaptics();
                      this.gestureHud.clearCenterBarHud();
                      if (this.controlsVisible && this.isPlaying) {
                        this.scheduleAutoHideControls();
                      }
                    })
                    .onActionCancel(() => {
                      if (this.dragMode === 'vr_look') {
                        this.vrCtrl.onDragCancel();
                      }
                      if (this.dragMode === 'portrait_expand') {
                        this.cancelPortraitExpandDrag();
                      }
                      if (this.isDraggingSlider) {
                        this.isDraggingSlider = false;
                      }
                      this.fsSwipeAlreadyTriggered = false;
                      this.fsSwipePendingAction = 'none';
                      this.gestureHud.resetTransientOverlays();
                      this.finishVolPanelSession(this.dragMode === 'volume');
                      if (this.dragMode === 'pan' && !this.isPinching) {
                        this.isZoomInteracting = false;
                      }
                      this.dragMode = '';
                      this.brightHaptics.reset();
                      this.seekHaptics.reset();
                      this.volState.resetGestureHaptics();
                      if (this.controlsVisible && this.isPlaying) {
                        this.scheduleAutoHideControls();
                      }
                    })
                ),
                PinchGesture({ fingers: 2, distance: 12 })
                  .onActionStart(() => {
                    if (this.vrModeActive && !this.screenLocked && !this.audioOnlyMode &&
                      !this.dataSaverHold && !this.cellularConfirmHold) {
                      this.cancelDragForPinch();
                      this.isPinching = true;
                      this.vrCtrl.onPinchStart();
                      this.showVrFovHud(true);
                      return;
                    }
                    if (!playerCanPinchZoom(
                      this.screenLocked,
                      this.audioOnlyMode,
                      PrefsStore.settings().pinchZoomOn,
                      this.dataSaverHold || this.cellularConfirmHold
                    )) {
                      this.isPinching = false;
                      return;
                    }
                    this.cancelDragForPinch();
                    this.isPinching = true;
                    this.isZoomInteracting = true;
                    this.pinchBaseScale = this.videoScale;
                    this.pinchBasePanX = this.videoPanX;
                    this.pinchBasePanY = this.videoPanY;
                    this.pinchHitEdge = false;
                    this.pinchLastSide = this.videoScale < 1.0 ? -1 : (this.videoScale > 1.0 ? 1 : 0);
                    this.gestureHud.showZoomHud(0);
                  })
                  .onActionUpdate((e: GestureEvent) => {
                    if (this.vrModeActive && this.isPinching && !this.screenLocked && !this.audioOnlyMode) {
                      if (!Number.isFinite(e.scale) || e.scale <= 0) {
                        return;
                      }
                      const nextFov: number = this.vrCtrl.onPinchUpdate(e.scale);
                      this.vrFovDeg = Math.round(nextFov);
                      this.showVrFovHud(true);
                      return;
                    }
                    if (!this.isPinching || !playerCanPinchZoom(this.screenLocked, this.audioOnlyMode, PrefsStore.settings().pinchZoomOn)) {
                      return;
                    }
                    const box: VideoRenderBox = this.renderVideoBox();
                    const step: VideoPinchStepResult = playerComputePinchZoomStep({
                      baseScale: this.pinchBaseScale,
                      basePanX: this.pinchBasePanX,
                      basePanY: this.pinchBasePanY,
                      gestureScale: e.scale,
                      renderW: box.w,
                      renderH: box.h,
                      stageW: this.effectiveStageW(),
                      stageH: this.effectiveStageH(),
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
                    this.gestureHud.zoomHudVisible = true;
                  })
                  .onActionEnd(() => {
                    if (this.vrModeActive) {
                      this.isPinching = false;
                      this.lastPinchEndMs = Date.now();
                      this.showVrFovHud(false);
                      return;
                    }
                    this.finishPinchZoom();
                  })
                  .onActionCancel(() => {
                    if (this.vrModeActive) {
                      this.isPinching = false;
                      this.lastPinchEndMs = Date.now();
                      this.showVrFovHud(false);
                      return;
                    }
                    this.finishPinchZoom();
                  })
              )
            )

          // 听视频（纯音频省流模式）专辑视觉封面舞台（置于全屏手势层之上，背景与装饰元素透传手势，仅「切换回视频画面」按钮拦截点击）
          if (this.audioOnlyMode && this.playError === '') {
            Column({ space: this.isFullscreen ? 10 : (this.stageH < 235 ? 6 : 8) }) {
              Image(this.detail !== null && this.detail.cover !== '' ? this.detail.cover : this.param.cover)
                .width(this.audioOnlyCoverSize())
                .height(this.audioOnlyCoverSize())
                .borderRadius(this.audioOnlyCoverSize() / 2)
                .objectFit(ImageFit.Cover)
                .border({ width: 2, color: Tokens.accent })
                .hitTestBehavior(HitTestMode.None)
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.headphones'))
                  .fontSize(14)
                  .fontColor([Tokens.accent])
                  .hitTestBehavior(HitTestMode.None)
                Text('听视频模式')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#E6FFFFFF')
                  .hitTestBehavior(HitTestMode.None)
              }
              .hitTestBehavior(HitTestMode.None)
              if (!this.screenLocked) {
                Row({ space: 8 }) {
                  Text('返回视频')
                    .id('player_audio_stage_return_video')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#66FFFFFF')
                    .border({ width: 0.5, color: '#40FFFFFF' })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .hitTestBehavior(HitTestMode.Block)
                    .onClick(() => {
                      void this.toggleAudioOnlyMode();
                    })
                  Text('听音乐页')
                    .id('player_audio_stage_open_music')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accentInk)
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .hitTestBehavior(HitTestMode.Block)
                    .onClick(() => {
                      this.handoffToBackgroundListen(true);
                    })
                  Text('后台收听')
                    .id('player_audio_stage_bg_listen')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#4DFFFFFF')
                    .border({ width: 0.5, color: '#40FFFFFF' })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .hitTestBehavior(HitTestMode.Block)
                    .onClick(() => {
                      this.handoffToBackgroundListen(false);
                    })
                }
                .alignItems(VerticalAlign.Center)
                .hitTestBehavior(HitTestMode.Transparent)
              }
            }
            .width('100%')
            .height('100%')
            .padding({ bottom: this.audioOnlyBottomAvoid() })
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .backgroundColor('#E60B0D12')
            .hitTestBehavior(HitTestMode.None)
          }

          // 省流阅读模式 / 移动数据确认拦截层
          if (this.dataSaverHold || this.cellularConfirmHold) {
            Column({ space: 10 }) {
              Text(this.dataSaverHold ? '省流阅读模式已生效' : '当前处于移动数据网络')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
              Text(this.dataSaverHold
                ? '暂不加载视频与弹幕，下方评论与 AI 总结可正常浏览'
                : '继续播放将消耗移动流量（已按流量默认画质准备）')
                .fontSize(Tokens.fsCaption)
                .fontColor('#D9FFFFFF')
                .textAlign(TextAlign.Center)
                .padding({ left: 16, right: 16 })
              Text('继续加载并播放')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .padding({ left: 18, right: 18, top: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accent)
                .onClick(() => {
                  Haptics.tap();
                  this.bypassNetworkHold = true;
                  this.dataSaverHold = false;
                  this.cellularConfirmHold = false;
                  void this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
                })
            }
            .padding(16)
            .borderRadius(Tokens.rCard)
            .backgroundColor('#BF000000')
          }

          // 暂停时的中央大播放按钮（受「手势操控 / 中央播放按钮 / 仅保留三角」及「双击暂停不呼出控制栏」控制；听视频模式隐藏以免遮挡专辑封面）
          if (this.shouldShowCenterPlayOrb()) {
            if (!this.centerPlayBtnMinimal && !this.isMinimalControlChrome() && this.useNativeVideoCtrlGlass()) {
              WithTheme({ colorMode: ThemeColorMode.DARK }) {
                Tabs({ barPosition: BarPosition.End }) {
                  TabContent() {
                    Column()
                      .width('100%')
                      .height('100%')
                      .backgroundColor(Color.Transparent)
                      .hitTestBehavior(HitTestMode.None)
                  }
                  .tabBar(this.playerCenterPlayTabBar())
                }
                .vertical(false)
                .scrollable(false)
                .barOverlap(true)
                .barBackgroundColor(Color.Transparent)
                .barBackgroundBlurStyle(BlurStyle.NONE)
                .barWidth('100%')
                .barHeight('100%')
                .divider(null)
                .width(this.ctrlMetrics().centerPlayOrbSize + 24)
                .height(this.ctrlMetrics().centerPlayOrbSize + 24)
                .clip(false)
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.Transparent)
                .transition(Motion.playOrbOpacityTransition(this.animationSpeed))
              }
            } else {
              this.playerCenterPlayOrb(false)
            }
          }

          // 加载中 / 播放报错 / 长按倍速 / 亮度音量 HUD / 拖拽预览状态浮层
          if (this.isBuffering && this.playError === '' && !this.dataSaverHold && !this.cellularConfirmHold) {
            LoadingProgress().width(36).height(36).color('#FFFFFF').hitTestBehavior(HitTestMode.None)
          }

          if (this.playError !== '') {
            Column({ space: 8 }) {
              Text(this.playError)
                .fontSize(Tokens.fsCaption)
                .fontColor('#FFFFFF')
                .textAlign(TextAlign.Center)
                .padding({ left: 16, right: 16 })
              Row({ space: 10 }) {
                Text('重试播放')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .padding({ left: 16, right: 16, top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .onClick(() => {
                    Haptics.tap();
                    if (this.detail !== null && this.detail.isBangumi === true) {
                      void this.loadBangumiSession(this.detail.seasonId ?? (this.param.seasonId ?? 0), this.currentEpId, this.currentAid);
                    } else {
                      void this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
                    }
                  })
                if (this.audioOnlyMode) {
                  Text('切回视频画面')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#59FFFFFF')
                    .border({ width: 0.5, color: '#40FFFFFF' })
                    .onClick(() => {
                      void this.toggleAudioOnlyMode();
                    })
                }
              }
            }
            .padding(14)
            .borderRadius(Tokens.rCard)
            .backgroundColor('#B3000000')
          }

          PlayerSpeedHudOverlay({
            hud: this.gestureHud,
            playbackSpeed: this.playbackSpeed,
            speedBeforeBoost: this.speedBeforeBoost,
            stageW: this.stageW,
            topPadLongPress: geoSpeedHudTopPad(
              this.controlsVisible,
              this.showTopBarTitle(),
              this.isFullscreen,
              this.isLandscapeFullscreen(),
              this.topControlsBarPadTop(),
              this.danmakuTopSafePad(),
              false
            ),
            topPadLockedPill: geoSpeedHudTopPad(
              this.controlsVisible,
              this.showTopBarTitle(),
              this.isFullscreen,
              this.isLandscapeFullscreen(),
              this.topControlsBarPadTop(),
              this.danmakuTopSafePad(),
              true
            ),
            topPadKeyboardBoost: resolveKeyboardBoostHudTopPad(
              this.controlsVisible, this.isFullscreen, this.topControlsBarPadTop(),
              geoSpeedHudTopPad(false, this.showTopBarTitle(), this.isFullscreen, this.isLandscapeFullscreen(), this.topControlsBarPadTop(), this.danmakuTopSafePad(), true)
            ),
            useNativeGlass: this.useNativeVideoCtrlGlass(),
            immersiveActive: this.isPlayerControlsImmersiveActive(),
            themeDark: this.themeDark,
            materialQuality: this.materialQuality,
            glassStrength: this.glassStrength,
            settingsRev: this.playbackRev,
            onRestoreLockedSpeed: () => { this.restoreLockedPlaybackSpeed(); },
            onLockKeyboardSpeed: () => { this.lockKeyboardRightSpeedBoost(); }
          })

          PlayerCenterGestureHudOverlay({
            hud: this.gestureHud,
            vrModeActive: this.vrModeActive,
            vrFovDeg: this.vrFovDeg,
            videoScale: this.videoScale,
            isDraggingSlider: this.isDraggingSlider,
            dragPreviewMs: this.dragPreviewMs,
            durationMs: this.durationMs,
            dragPreviewSheetUrl: this.dragPreviewSheetUrl,
            dragPreviewCol: this.dragPreviewCol,
            dragPreviewRow: this.dragPreviewRow,
            dragPreviewRev: this.dragPreviewRev,
            previewShotBoxW: this.previewShotBoxW(),
            previewShotBoxH: this.previewShotBoxH(),
            viewPointBadgeText: this.isDraggingSlider ? this.viewPointBadgeAt(this.dragPreviewMs) : '',
            sponsorBadgeText: this.isDraggingSlider ? this.dragSponsorBadgeText() : '',
            sponsorBadgeColor: this.isDraggingSlider ? this.dragSponsorBadgeColor() : '',
            showSlideSeekCancelHint: this.dragMode === 'seek' && PrefsStore.settings().slideSeekCancelUp,
            useNativeGlass: this.useNativeVideoCtrlGlass(),
            immersiveActive: this.isPlayerControlsImmersiveActive(),
            themeDark: this.themeDark,
            materialQuality: this.materialQuality,
            glassStrength: this.glassStrength,
            isFullscreen: this.isFullscreen,
            videoShotCache: this.videoShotCache
          })

          // 全屏/已锁屏防误触锁屏钮（支持自定义左/右/两侧方位、纵向百分比与距边距离；已锁屏时始终保底展示解锁键防死锁）
          if (this.controlsVisible && (this.isFullscreen || this.screenLocked) && (this.lockBtnVisibility().showLeft || this.lockBtnVisibility().showRight)) {
            if (this.useNativeVideoCtrlGlass()) {
              if (this.lockBtnVisibility().showLeft) {
                WithTheme({ colorMode: ThemeColorMode.DARK }) {
                  Tabs({ barPosition: BarPosition.End }) {
                    TabContent() {
                      Column()
                        .width('100%')
                        .height('100%')
                        .backgroundColor(Color.Transparent)
                        .hitTestBehavior(HitTestMode.None)
                    }
                    .tabBar(this.playerLockOrbTabBar('left'))
                  }
                  .vertical(false)
                  .scrollable(false)
                  .barOverlap(true)
                  .barBackgroundColor(Color.Transparent)
                  .barBackgroundBlurStyle(BlurStyle.NONE)
                  .barWidth('100%')
                  .barHeight('100%')
                  .divider(null)
                  .width(this.ctrlMetrics().lockOrbSize + 24)
                  .height(this.ctrlMetrics().lockOrbSize + 24)
                  .clip(false)
                  .backgroundColor(Color.Transparent)
                  .position({
                    x: Math.max(0, this.playerLayout().lockBtnEdgePadVp - 12),
                    y: this.isFullscreen ? (this.playerLayout().lockBtnPosY + '%') : '50%'
                  })
                  .translate({ y: this.isFullscreen ? -12 : -(this.ctrlMetrics().lockOrbSize / 2 + 12) })
                  .hitTestBehavior(HitTestMode.Transparent)
                }
              }

              if (this.lockBtnVisibility().showRight) {
                WithTheme({ colorMode: ThemeColorMode.DARK }) {
                  Tabs({ barPosition: BarPosition.End }) {
                    TabContent() {
                      Column()
                        .width('100%')
                        .height('100%')
                        .backgroundColor(Color.Transparent)
                        .hitTestBehavior(HitTestMode.None)
                    }
                    .tabBar(this.playerLockOrbTabBar('right'))
                  }
                  .vertical(false)
                  .scrollable(false)
                  .barOverlap(true)
                  .barBackgroundColor(Color.Transparent)
                  .barBackgroundBlurStyle(BlurStyle.NONE)
                  .barWidth('100%')
                  .barHeight('100%')
                  .divider(null)
                  .width(this.ctrlMetrics().lockOrbSize + 24)
                  .height(this.ctrlMetrics().lockOrbSize + 24)
                  .clip(false)
                  .backgroundColor(Color.Transparent)
                  .position({
                    x: '100%',
                    y: this.isFullscreen ? (this.playerLayout().lockBtnPosY + '%') : '50%'
                  })
                  .translate({ x: -(this.ctrlMetrics().lockOrbSize + 12 + this.playerLayout().lockBtnEdgePadVp), y: this.isFullscreen ? -12 : -(this.ctrlMetrics().lockOrbSize / 2 + 12) })
                  .hitTestBehavior(HitTestMode.Transparent)
                }
              }
            } else {
              if (this.lockBtnVisibility().showLeft) {
                Row() {
                  this.playerLockOrb(false, 'left')
                }
                .position({
                  x: this.playerLayout().lockBtnEdgePadVp,
                  y: this.isFullscreen ? (this.playerLayout().lockBtnPosY + '%') : '50%'
                })
                .translate({ y: this.isFullscreen ? 0 : -(this.ctrlMetrics().lockOrbSize / 2) })
              }

              if (this.lockBtnVisibility().showRight) {
                Row() {
                  this.playerLockOrb(false, 'right')
                }
                .position({
                  x: '100%',
                  y: this.isFullscreen ? (this.playerLayout().lockBtnPosY + '%') : '50%'
                })
                .translate({ x: -(this.ctrlMetrics().lockOrbSize + this.playerLayout().lockBtnEdgePadVp), y: this.isFullscreen ? 0 : -(this.ctrlMetrics().lockOrbSize / 2) })
              }
            }
          }

          // 空降助手手动跳过悬浮胶囊（支持自定义左右侧与纵向位置）
          if (this.activeSponsorSeg !== null) {
            Row() {
              Row({ space: 6 }) {
                Text('跳过 ' + this.activeSponsorSeg.label)
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                SymbolGlyph($r('sys.symbol.forward_end_fill'))
                  .fontSize(13)
                  .fontColor(['#FFFFFF'])
              }
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#CC10B981')
              .onClick(() => {
                if (this.activeSponsorSeg !== null) {
                  Haptics.soft();
                  this.activeSponsorSeg.skipped = true;
                  this.seekAndSync(this.activeSponsorSeg.endSec * 1000);
                  this.activeSponsorSeg = null;
                }
              })
            }
            .width('100%')
            .justifyContent((this.isFullscreen && this.playerLayout().sponsorPillSide === 'right') ? FlexAlign.End : FlexAlign.Start)
            .padding({ left: 14, right: 14 })
            .position({
              x: 0,
              y: this.isFullscreen
                ? (this.playerLayout().sponsorPillPosY + '%')
                : Math.max(44, Math.min(140, Math.round(this.stageH - 44)))
            })
            .hitTestBehavior(HitTestMode.Transparent)
            .transition(Motion.pillFloatTransition(this.animationSpeed))
          }

          // 空降片段自主打点进行中悬浮胶囊（先标起点后继续观看，结束时点一下自动记录终点并打开提交页）
          if (this.sponsorDraftStartSec >= 0 && this.sponsorDraftEndSec < 0 &&
            this.activeSponsorSeg === null && !this.screenLocked && !this.isVideoCollapsedActive() && this.param.isLive !== true) {
            Row() {
              Row({ space: 6 }) {
                Row({ space: 5 }) {
                  SymbolGlyph($r('sys.symbol.paperplane_fill'))
                    .fontSize(12)
                    .fontColor(['#FFFFFF'])
                  Text('起点 ' + Format.duration(Math.floor(this.sponsorDraftStartSec)) + ' · 标终点')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                }
                .onClick(() => {
                  this.openSponsorSubmitSheet(true);
                })

                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.xmark'))
                    .fontSize(10.5)
                    .fontColor(['#CCFFFFFF'])
                }
                .width(18)
                .height(18)
                .borderRadius(9)
                .backgroundColor('#33FFFFFF')
                .onClick(() => {
                  Haptics.soft();
                  this.sponsorDraftStartSec = -1;
                  this.sponsorDraftEndSec = -1;
                  Toast.playerInfo('已取消空降打点');
                })
              }
              .padding({ left: 11, right: 7, top: 6.5, bottom: 6.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#D9111827')
              .border({ width: 0.6, color: Tokens.accent })
            }
            .width('100%')
            .justifyContent((this.isFullscreen && this.playerLayout().sponsorPillSide === 'right') ? FlexAlign.End : FlexAlign.Start)
            .padding({ left: 14, right: 14 })
            .position({
              x: 0,
              y: this.isFullscreen
                ? (this.playerLayout().sponsorPillPosY + '%')
                : Math.max(44, Math.min(138, Math.round(this.stageH - 44)))
            })
            .hitTestBehavior(HitTestMode.Transparent)
            .transition(Motion.pillFloatTransition(this.animationSpeed))
          }

          // 隐藏控条时的底部极细进度线 + 空降助手彩色片段标记（按屏幕底部圆角自动水平内缩避让，竖屏全屏支持切换贴底/避让底部安全区）
          if (!this.controlsVisible && this.param.isLive !== true && this.durationMs > 0 && this.shouldShowHiddenBottomProgress()) {
            Row() {
              Stack({ alignContent: Alignment.Start }) {
                Row()
                  .width('100%')
                  .height(2.5)
                  .backgroundColor('#3DFFFFFF')
                Row()
                  .width('100%')
                  .height(2.5)
                  .backgroundColor(Tokens.accent)
                  .scale({
                    x: Math.min(1, Math.max(0, this.currentMs / this.durationMs)),
                    y: 1,
                    centerX: 0,
                    centerY: 0
                  })
                if (this.visibleSponsorBarSegments().length > 0) {
                  SponsorTrackSegmentsView({
                    segments: this.visibleSponsorBarSegments(),
                    progressRatio: 0,
                    trackThickness: 2.5,
                    thumbRadius: 0,
                    avoidThumb: false,
                    compactLine: true
                  })
                    .id('player_sponsor_track_mini')
                    .width('100%')
                    .height(2.5)
                }
              }
              .width('100%')
              .height(2.5)
              .borderRadius((this.hiddenBottomProgressHorizontalInset(true) > 0 || this.hiddenBottomProgressHorizontalInset(false) > 0) ? 1.5 : 0)
              .clip(true)
            }
            .width('100%')
            .height(2.5)
            .padding({
              left: this.hiddenBottomProgressHorizontalInset(true),
              right: this.hiddenBottomProgressHorizontalInset(false)
            })
            .position({ x: 0, y: '100%' })
            .translate({
              y: (this.isPortraitFullscreen() && this.portraitFsProgressPos === 'safe')
                ? -(this.bottomInset + 2.5)
                : -2.5
            })
            .hitTestBehavior(HitTestMode.None)
          }

          // 全屏常驻系统时间微胶囊（支持自定义四角停靠与距边距离，穿透全部手势）
          if (this.shouldShowFsClockFloating()) {
            Row() {
              if (this.playerLayout().fsClockFloatPos === 'top_right' || this.playerLayout().fsClockFloatPos === 'bottom_right') {
                Blank()
              }
              PlayerFsClockFloatingBadge({ status: this.fsStatus, showTime: this.isFsStatusTimeEnabled(), showBattery: this.isFsStatusBatteryEnabled(), showNetwork: this.isFsStatusNetworkEnabled(), wideBar: this.isWideFullscreenBar() })
            }
            .width('100%')
            .padding(this.fsClockFloatingPadding())
            .position({ x: 0, y: (this.playerLayout().fsClockFloatPos === 'bottom_right' || this.playerLayout().fsClockFloatPos === 'bottom_left') ? '100%' : 0 })
            .translate({
              y: (this.playerLayout().fsClockFloatPos === 'bottom_right' || this.playerLayout().fsClockFloatPos === 'bottom_left')
                ? -(26 + (this.isPortraitFullscreen() ? this.bottomInset : 0) + resolveFsClockFloatEdgePad(this.isLandscapeFullscreen(), this.playerLayout()))
                : 0
            })
            .hitTestBehavior(HitTestMode.None)
          }

          // 顶部与底部播放控制条（采用顶/底独立 Stack 锚定，杜绝高界面缩放或短舞台下底栏被顶栏向下挤出裁切；锁屏或评论收起为顶栏时隐藏以免误触）
          if (this.controlsVisible && !this.screenLocked && !this.isVideoCollapsedActive()) {
            Stack({ alignContent: Alignment.Top }) {
              // 底部控制区：独立锚定舞台底边，Slider 始终保持在 Tabs 作用域外杜绝拖动冲突
              Stack({ alignContent: Alignment.Bottom }) {
                Column({ space: this.ctrlVerticalMetrics().bottomColumnSpace }) {
                  if ((this.fsStatusPlacement().bottomLeft || this.fsStatusPlacement().bottomRight) && this.pickedDanmaku === null) {
                    Row() {
                      if (this.fsStatusPlacement().bottomLeft) {
                        PlayerFsClockTopBarPill({ status: this.fsStatus, showTime: this.isFsStatusTimeEnabled(), showBattery: this.isFsStatusBatteryEnabled(), showNetwork: this.isFsStatusNetworkEnabled(), wideBar: this.isWideFullscreenBar(), singleItemFont: this.ctrlTopPillFont(), pillPadV: this.ctrlTopPillPadV(), inScope: false, immersiveActive: this.isPlayerControlsImmersiveActive(), themeDark: this.themeDark, materialQuality: this.materialQuality, minimalChrome: this.isMinimalControlChrome(), controlScale: this.ctrlMetrics().scale })
                      }
                      Blank()
                      if (this.fsStatusPlacement().bottomRight) {
                        PlayerFsClockTopBarPill({ status: this.fsStatus, showTime: this.isFsStatusTimeEnabled(), showBattery: this.isFsStatusBatteryEnabled(), showNetwork: this.isFsStatusNetworkEnabled(), wideBar: this.isWideFullscreenBar(), singleItemFont: this.ctrlTopPillFont(), pillPadV: this.ctrlTopPillPadV(), inScope: false, immersiveActive: this.isPlayerControlsImmersiveActive(), themeDark: this.themeDark, materialQuality: this.materialQuality, minimalChrome: this.isMinimalControlChrome(), controlScale: this.ctrlMetrics().scale })
                      }
                    }
                    .width('100%').padding({ bottom: 4 }).hitTestBehavior(HitTestMode.Transparent)
                  }

                  if (this.hasChapters() && !this.audioOnlyMode) {
                    if (this.useNativeVideoCtrlGlass()) {
                      WithTheme({ colorMode: ThemeColorMode.DARK }) {
                        Tabs({ barPosition: BarPosition.End }) {
                          TabContent() {
                            Column()
                              .width('100%')
                              .height('100%')
                              .backgroundColor(Color.Transparent)
                              .hitTestBehavior(HitTestMode.None)
                          }
                          .tabBar(this.playerChapterBarTabBar())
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
                        .height(this.ctrlVerticalMetrics().chapterHostHeight)
                        .clip(false)
                        .backgroundColor(Color.Transparent)
                        .margin({ bottom: this.ctrlVerticalMetrics().chapterBottomGap })
                        .hitTestBehavior(HitTestMode.Transparent)
                      }
                    } else {
                      Column() {
                        this.playerChapterBarInner(false)
                      }
                      .width('100%')
                      .padding({ bottom: this.ctrlVerticalMetrics().chapterBottomGap })
                      .hitTestBehavior(HitTestMode.Transparent)
                    }
                  }

                  if (this.useTwoRowBottomBar()) {
                    if (this.playerLayout().fsBottomRowOrder === 'actions_top') {
                      if (this.useNativeVideoCtrlGlass()) {
                        WithTheme({ colorMode: ThemeColorMode.DARK }) {
                          Tabs({ barPosition: BarPosition.End }) {
                            TabContent() {
                              Column().width('100%').height('100%').backgroundColor(Color.Transparent).hitTestBehavior(HitTestMode.None)
                            }.tabBar(this.playerTwoRowBottomActionsTabBar())
                          }
                          .vertical(false).scrollable(false).barOverlap(true)
                          .barBackgroundColor(Color.Transparent).barBackgroundBlurStyle(BlurStyle.NONE)
                          .barWidth('100%').barHeight('100%').divider(null)
                          .width('100%').height(this.playerBottomRow2HostHeight()).margin({ top: -this.ctrlVerticalMetrics().row2HostNegMargin, bottom: -this.ctrlVerticalMetrics().row2HostNegMargin })
                          .clip(false).backgroundColor(Color.Transparent).hitTestBehavior(HitTestMode.Transparent)
                        }
                      } else {
                        this.playerTwoRowBottomActionsInner(false)
                      }
                    }

                    // Row 1：全宽进度条与时间轴（含高能波形与章节分段节点标记；开启隐藏进度条后整行收起）
                    if (!this.hidePlayerProgressBar) {
                      Row({ space: this.isFullscreen ? 10 : 8 }) {
                        Text(Format.durationMs(this.isDraggingSlider ? this.dragPreviewMs : this.currentMs))
                          .fontSize(this.ctrlBotTimeFont())
                          .maxFontScale(1.15)
                          .fontWeight(this.isFullscreen ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor('#FFFFFF')
                          .maxLines(1)
                          .flexShrink(0)

                        Stack({ alignContent: Alignment.Center }) {
                          if (this.shouldShowHighEnergyBar()) {
                            Row() {
                              HighEnergyWaveView({
                                samples: this.highEnergyBars,
                                progressRatio: this.currentProgressRatio(),
                                accentColor: Tokens.accent
                              })
                            }
                            .width('100%')
                            .height(this.ctrlVerticalMetrics().highEnergyWaveHeight)
                            .padding({ left: 6, right: 6 })
                            .position({ x: 0, y: 0 })
                            .hitTestBehavior(HitTestMode.BLOCK_DESCENDANTS)
                          }

                          Slider({
                            value: playerClampSliderValueMs(this.isDraggingSlider ? this.dragPreviewMs : this.currentMs, this.durationMs),
                            min: 0,
                            max: Math.max(1000, this.durationMs),
                            style: SliderStyle.OutSet
                          })
                            .width('100%')
                            .trackColor('#59FFFFFF')
                            .selectedColor(Tokens.accent)
                            .blockColor('#FFFFFF')
                            .trackThickness(this.ctrlMetrics().sliderTrackThickness)
                            .blockSize({ width: this.ctrlMetrics().sliderBlockSize, height: this.ctrlMetrics().sliderBlockSize })
                            .onChange((val: number, mode: SliderChangeMode) => {
                              this.handleSliderChange(val, mode);
                            })
                            .onTouch((ev: TouchEvent) => {
                              this.handleSliderTouch(ev);
                            })

                          if (this.visibleSponsorBarSegments().length > 0) {
                            Row() {
                              SponsorTrackSegmentsView({
                                segments: this.visibleSponsorBarSegments(),
                                progressRatio: this.currentProgressRatio(),
                                trackThickness: this.ctrlMetrics().sliderTrackThickness,
                                thumbRadius: this.ctrlMetrics().sliderBlockSize / 2,
                                avoidThumb: true,
                                compactLine: false
                              })
                            }
                            .id('player_sponsor_track_two_row')
                            .width('100%')
                            .height(Math.max(12, this.ctrlMetrics().sliderBlockSize))
                            .padding({ left: this.ctrlMetrics().sliderBlockSize / 2, right: this.ctrlMetrics().sliderBlockSize / 2 })
                            .hitTestBehavior(HitTestMode.BLOCK_DESCENDANTS)
                          }

                          if (this.chapterRatios.length > 0) {
                            Row() {
                              ChapterTrackMarkersView({
                                markerRatios: this.chapterRatios,
                                progressRatio: this.currentProgressRatio(),
                                activeChapterRatio: this.activeChapterStartRatio(),
                                accentColor: Tokens.accent
                              })
                            }
                            .width('100%')
                            .height(12)
                            .padding({ left: 6, right: 6 })
                            .hitTestBehavior(HitTestMode.BLOCK_DESCENDANTS)
                          }
                        }
                        .layoutWeight(1)
                        .height(this.ctrlVerticalMetrics().sliderRowHeight)
                        .clip(false)
                        .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)

                        Text(Format.durationMs(this.durationMs))
                          .fontSize(this.ctrlBotTimeFont())
                          .maxFontScale(1.15)
                          .fontWeight(this.isFullscreen ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor('#CCFFFFFF')
                          .maxLines(1)
                          .flexShrink(0)
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)
                    }

                    // Row 2：播放/暂停 + (上一P/下一P) + 合并弹幕胶囊(弹开关+设置+发弹幕) + 选集/倍速/清晰度 + 全屏切换
                    if (this.playerLayout().fsBottomRowOrder !== 'actions_top') {
                      if (this.useNativeVideoCtrlGlass()) {
                        WithTheme({ colorMode: ThemeColorMode.DARK }) {
                          Tabs({ barPosition: BarPosition.End }) {
                            TabContent() {
                              Column()
                                .width('100%')
                                .height('100%')
                                .backgroundColor(Color.Transparent)
                                .hitTestBehavior(HitTestMode.None)
                            }
                            .tabBar(this.playerTwoRowBottomActionsTabBar())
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
                          .height(this.playerBottomRow2HostHeight())
                          .margin({ top: -this.ctrlVerticalMetrics().row2HostNegMargin, bottom: -this.ctrlVerticalMetrics().row2HostNegMargin })
                          .clip(false)
                          .backgroundColor(Color.Transparent)
                          .hitTestBehavior(HitTestMode.Transparent)
                        }
                      } else {
                        this.playerTwoRowBottomActionsInner(false)
                      }
                    }
                  } else {
                    Row({ space: this.isWideFullscreenBar() ? 10 : 8 }) {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph(this.isUiPlaying() ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                          .fontSize(this.ctrlBotPlayIcon())
                          .maxFontScale(1.15)
                          .fontColor(['#FFFFFF'])
                          .symbolShadow(this.ctrlMinSymbolShadow())
                          .symbolEffect(Motion.replaceEffect(), this.isUiPlaying() ? 1 : 0)
                      }
                      .id('player_classic_play_pause_btn')
                      .accessibilityText(this.isUiPlaying() ? '暂停' : '播放')
                      .width(this.ctrlBotPlaySize())
                      .height(this.ctrlBotPlaySize())
                      .flexShrink(0)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.86 })
                      .responseRegion({ x: -6, y: -6, width: this.ctrlBotPlaySize() + 12, height: this.ctrlBotPlaySize() + 12 })
                      .onClick(() => {
                        Haptics.tap();
                        this.handleUserPlayPause(false);
                        this.scheduleAutoHideControls();
                      })

                      if (this.isFullscreen) {
                        if (this.useNativeVideoCtrlGlass()) {
                          WithTheme({ colorMode: ThemeColorMode.DARK }) {
                            Tabs({ barPosition: BarPosition.End }) {
                              TabContent() {
                                Column()
                                  .width('100%')
                                  .height('100%')
                                  .backgroundColor(Color.Transparent)
                                  .hitTestBehavior(HitTestMode.None)
                              }
                              .tabBar(this.playerSendDmPillTabBar())
                            }
                            .vertical(false)
                            .scrollable(false)
                            .barOverlap(true)
                            .barBackgroundColor(Color.Transparent)
                            .barBackgroundBlurStyle(BlurStyle.NONE)
                            .barWidth('100%')
                            .barHeight('100%')
                            .divider(null)
                            .width(scaleControlDim(this.stageW >= 520 ? (this.isWideFullscreenBar() ? 104 : 92) : 44, this.ctrlMetrics().scale, 32, 134))
                            .height(scaleControlDim(this.isWideFullscreenBar() ? 44 : 38, this.ctrlMetrics().scale, 28, 56))
                            .clip(false)
                            .flexShrink(0)
                            .backgroundColor(Color.Transparent)
                            .hitTestBehavior(HitTestMode.Transparent)
                          }
                        } else {
                          this.playerSendDmPillInner(false)
                        }
                      }

                      if (!this.hidePlayerProgressBar) {
                        Text(Format.durationMs(this.isDraggingSlider ? this.dragPreviewMs : this.currentMs))
                          .fontSize(this.ctrlBotTimeFont())
                          .maxFontScale(1.15)
                          .fontWeight(this.isFullscreen ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor('#FFFFFF')
                          .maxLines(1)
                          .flexShrink(0)

                        Stack({ alignContent: Alignment.Center }) {
                          // B 站同款平滑高能进度条曲线：底边紧贴 Slider 滑轨顶沿，左右 6vp 缩进与滑轨严格同宽
                          if (this.shouldShowHighEnergyBar()) {
                            Row() {
                              HighEnergyWaveView({
                                samples: this.highEnergyBars,
                                progressRatio: this.currentProgressRatio(),
                                accentColor: Tokens.accent
                              })
                            }
                            .width('100%')
                            .height(this.ctrlVerticalMetrics().highEnergyWaveHeight)
                            .padding({ left: 6, right: 6 })
                            .position({ x: 0, y: 0 })
                            .hitTestBehavior(HitTestMode.BLOCK_DESCENDANTS)
                          }

                          Slider({
                            value: playerClampSliderValueMs(this.isDraggingSlider ? this.dragPreviewMs : this.currentMs, this.durationMs),
                            min: 0,
                            max: Math.max(1000, this.durationMs),
                            style: SliderStyle.OutSet
                          })
                            .width('100%')
                            .trackColor('#59FFFFFF')
                            .selectedColor(Tokens.accent)
                            .blockColor('#FFFFFF')
                            .trackThickness(this.ctrlMetrics().sliderTrackThickness)
                            .blockSize({ width: this.ctrlMetrics().sliderBlockSize, height: this.ctrlMetrics().sliderBlockSize })
                            .onChange((val: number, mode: SliderChangeMode) => {
                              this.handleSliderChange(val, mode);
                            })
                            .onTouch((ev: TouchEvent) => {
                              this.handleSliderTouch(ev);
                            })

                          if (this.visibleSponsorBarSegments().length > 0) {
                            Row() {
                              SponsorTrackSegmentsView({
                                segments: this.visibleSponsorBarSegments(),
                                progressRatio: this.currentProgressRatio(),
                                trackThickness: this.ctrlMetrics().sliderTrackThickness,
                                thumbRadius: this.ctrlMetrics().sliderBlockSize / 2,
                                avoidThumb: true,
                                compactLine: false
                              })
                            }
                            .id('player_sponsor_track_classic')
                            .width('100%')
                            .height(Math.max(12, this.ctrlMetrics().sliderBlockSize))
                            .padding({ left: this.ctrlMetrics().sliderBlockSize / 2, right: this.ctrlMetrics().sliderBlockSize / 2 })
                            .hitTestBehavior(HitTestMode.BLOCK_DESCENDANTS)
                          }

                          if (this.chapterRatios.length > 0) {
                            Row() {
                              ChapterTrackMarkersView({
                                markerRatios: this.chapterRatios,
                                progressRatio: this.currentProgressRatio(),
                                activeChapterRatio: this.activeChapterStartRatio(),
                                accentColor: Tokens.accent
                              })
                            }
                            .width('100%')
                            .height(12)
                            .padding({ left: 6, right: 6 })
                            .hitTestBehavior(HitTestMode.BLOCK_DESCENDANTS)
                          }
                        }
                        .layoutWeight(1)
                        .height(this.ctrlVerticalMetrics().sliderRowHeight)
                        .clip(false)
                        .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)

                        Text(Format.durationMs(this.durationMs))
                          .fontSize(this.ctrlBotTimeFont())
                          .maxFontScale(1.15)
                          .fontWeight(this.isFullscreen ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor('#CCFFFFFF')
                          .maxLines(1)
                          .flexShrink(0)
                      } else {
                        Blank()
                      }

                      if (this.shouldShowControlBarOrientSwitch()) {
                        PlayerFsOrientCtrlBtn({
                          btnId: 'player_fs_orient_switch_btn_classic',
                          targetPortrait: !this.isPortraitFullscreen(), showLabel: false,
                          btnSize: this.ctrlBotFsSize(), iconSize: this.ctrlBotPillIcon(), fontSize: this.ctrlBotPillFont(),
                          padH: 8, padV: 5, immersive: this.isPlayerControlsImmersiveActive(), inScope: false,
                          themeDark: this.themeDark, materialQuality: this.materialQuality,
                          minimalChrome: this.isMinimalControlChrome(),
                          onTap: () => { this.switchFullscreenOrientation(this.isPortraitFullscreen() ? 'landscape' : 'portrait'); }
                        })
                      }

                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph(this.isFullscreen
                          ? $r('sys.symbol.arrow_down_right_and_arrow_up_left')
                          : $r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                          .fontSize(this.ctrlBotFsIcon())
                          .maxFontScale(1.15)
                          .fontColor(['#FFFFFF'])
                          .symbolShadow(this.ctrlMinSymbolShadow())
                      }
                      .id('player_fs_toggle_btn_classic')
                      .width(this.ctrlBotFsSize())
                      .height(this.ctrlBotFsSize())
                      .borderRadius(this.ctrlBotFsSize() / 2)
                      .responseRegion({ x: -6, y: -6, width: this.ctrlBotFsSize() + 12, height: this.ctrlBotFsSize() + 12 })
                      .flexShrink(0)
                      .onClick(() => {
                        this.toggleFullscreen();
                      })
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }
                }
                .width('100%')
                .padding({
                  left: this.controlsBottomHorizontalPad(true),
                  right: this.controlsBottomHorizontalPad(false),
                  top: this.ctrlVerticalMetrics().bottomPadTop,
                  bottom: this.ctrlVerticalMetrics().bottomPadBottom
                })
                .linearGradient({
                  angle: 180,
                  colors: [['#00000000', 0.0], [(this.isPlayerControlsImmersiveActive() && !this.isMinimalControlChrome()) ? '#59000000' : '#B8000000', 1.0]]
                })
                .hitTestBehavior(HitTestMode.Transparent)
              }
              .width('100%')
              .height('100%')
              .hitTestBehavior(HitTestMode.Transparent)

              // 顶部条（独立锚定舞台顶边且位于顶层，返回与核心按钮始终可点；开启光感控制按钮时在原生 TabBar 作用域内激活实时折射）
              if (this.useNativeVideoCtrlGlass()) {
                Stack({ alignContent: Alignment.Top }) {
                  Row()
                    .width('100%')
                    .height(this.playerTopCtrlHostHeight())
                    .linearGradient({
                      angle: 180,
                      colors: [['#4D000000', 0.0], ['#00000000', 1.0]]
                    })
                    .hitTestBehavior(HitTestMode.None)

                  WithTheme({ colorMode: ThemeColorMode.DARK }) {
                    Tabs({ barPosition: BarPosition.End }) {
                      TabContent() {
                        Column()
                          .width('100%')
                          .height('100%')
                          .backgroundColor(Color.Transparent)
                          .hitTestBehavior(HitTestMode.None)
                      }
                      .tabBar(this.playerTopOverlayTabBar())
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
                    .height(this.playerTopCtrlHostHeight())
                    .clip(false)
                    .backgroundColor(Color.Transparent)
                    .hitTestBehavior(HitTestMode.Transparent)
                  }
                }
                .width('100%')
                .height(this.playerTopCtrlHostHeight())
                .hitTestBehavior(HitTestMode.Transparent)
              } else {
                Column() {
                  this.playerTopOverlayInner(false)
                }
                .width('100%')
                .linearGradient({
                  angle: 180,
                  colors: [[(this.isPlayerControlsImmersiveActive() && !this.isMinimalControlChrome()) ? '#4D000000' : '#A6000000', 0.0], ['#00000000', 1.0]]
                })
                .hitTestBehavior(HitTestMode.Transparent)
              }
            }
            .width('100%')
            .height('100%')
            .opacity(this.heroOverlayOpacity)
            .hitTestBehavior(HitTestMode.Transparent)
          }

          // 竖屏全屏观看横屏视频时，在视频底边正下方呈现「横屏全屏」胶囊按钮（受 verticalLandscapeFsBtn 控制，默认开启）
          if (this.shouldShowPortraitToLandscapePill() && this.portraitToLandscapePillTopY() >= 0) {
            PlayerPortraitToLandscapeOverlay({
              btnId: 'player_portrait_to_landscape_fs_btn',
              label: '横屏全屏',
              accessLabel: '切换横屏全屏播放',
              topY: this.portraitToLandscapePillTopY(),
              overlayOpacity: this.heroOverlayOpacity,
              immersive: this.isPlayerControlsImmersiveActive(),
              themeDark: this.themeDark,
              materialQuality: this.materialQuality,
              onTap: () => { this.switchFullscreenOrientation('landscape'); }
            })
          }

          // 点选弹幕快捷互动浮卡与全舞台外部点击关闭层（置于顶底播控之上，点击别处即刻关闭并恢复该条弹幕继续滚动）
          if (this.pickedDanmaku !== null && !this.screenLocked && !this.isVideoCollapsedActive()) {
            PlayerPickedDanmakuOverlay({
              progressMs: this.pickedDanmaku.progressMs,
              isLive: this.param.isLive === true,
              senderName: this.pickedDanmaku.senderName ?? '',
              content: this.pickedDanmaku.content,
              hasSenderHash: this.pickedDanmaku.senderHash !== undefined && this.pickedDanmaku.senderHash !== '',
              canLike: this.canLikeDanmaku(this.pickedDanmaku),
              isLiked: this.isDanmakuLiked(this.pickedDanmaku),
              likeCount: this.danmakuLikeCount(this.pickedDanmaku),
              stageW: this.effectiveStageW(),
              stageH: this.effectiveStageH(),
              sidePad: this.pickedDanmakuSidePad(),
              topY: this.pickedDanmakuTopY(),
              topSafePad: this.danmakuTopSafePad(),
              anchorValid: this.pickedDanmakuAnchor !== null,
              anchorX: this.pickedDanmakuAnchor !== null ? this.pickedDanmakuAnchor.x : 0,
              anchorY: this.pickedDanmakuAnchor !== null ? this.pickedDanmakuAnchor.y : 0,
              anchorW: this.pickedDanmakuAnchor !== null ? this.pickedDanmakuAnchor.width : 0,
              anchorH: this.pickedDanmakuAnchor !== null ? this.pickedDanmakuAnchor.height : 0,
              anchorTapX: this.pickedDanmakuAnchor !== null ? this.pickedDanmakuAnchor.tapX : -1,
              animationSpeed: this.animationSpeed,
              onDismiss: () => {
                this.dismissPickedDanmaku();
              },
              onKeepAlive: () => {
                this.schedulePickedDmAutoHide(5500);
              },
              onToggleLike: () => {
                if (this.pickedDanmaku !== null) {
                  this.toggleDanmakuLike(this.pickedDanmaku);
                }
              },
              onCopy: () => {
                if (this.pickedDanmaku !== null && Format.copyText(this.pickedDanmaku.content)) {
                  Haptics.success();
                  Toast.ok('已复制弹幕');
                }
                this.dismissPickedDanmaku();
              },
              onBlockWord: () => {
                if (this.pickedDanmaku !== null) {
                  const nextPrefs: DanmakuPrefsSnapshot | null = danmakuWithBlockedWord(this.dmPrefs, this.pickedDanmaku.content);
                  if (nextPrefs !== null) {
                    this.dmPrefs = nextPrefs;
                    this.saveDanmakuPrefs();
                    Haptics.soft();
                    Toast.ok('已屏蔽该弹幕词');
                  }
                }
                this.dismissPickedDanmaku();
              },
              onBlockUser: () => {
                if (this.pickedDanmaku !== null && this.pickedDanmaku.senderHash !== undefined) {
                  const nextPrefs: DanmakuPrefsSnapshot | null = danmakuWithBlockedHash(this.dmPrefs, this.pickedDanmaku.senderHash);
                  if (nextPrefs !== null) {
                    this.dmPrefs = nextPrefs;
                    this.saveDanmakuPrefs();
                    Haptics.soft();
                    Toast.ok('已屏蔽该弹幕发送者');
                  }
                }
                this.dismissPickedDanmaku();
              },
              onOpenList: () => {
                this.dismissPickedDanmaku();
                this.openDanmakuListSheet();
              },
              onDisableClick: () => {
                const nextCfg: AppSettings = PrefsStore.settings();
                nextCfg.danmakuClickEnabled = false;
                PrefsStore.saveSettings(nextCfg);
                this.dismissPickedDanmaku();
                Haptics.soft();
                Toast.ok('已关闭点击弹幕操作，可在弹幕设置中重新开启');
              }
            })
              .width('100%')
              .height('100%')
          }

          // 全屏/宽屏磨砂玻璃悬浮控制面板（倍速 / 分辨率 / 字幕，锚定底栏对应按钮正上方）
          if (this.fsFloatingPanel !== '' && this.canShowFsFloatingPanel() && !this.screenLocked && !this.isVideoCollapsedActive()) {
            PlayerFsFloatingPanel({
              panelKind: this.fsFloatingPanel,
              stageW: this.effectiveStageW(),
              stageH: this.effectiveStageH(),
              topSafePad: this.isLandscapeFullscreen()
                ? Math.max(this.topControlsBarPadTop(), this.danmakuTopSafePad())
                : this.danmakuTopSafePad(),
              bottomOffset: this.fsFloatingPanelBottomOffset(),
              anchorCenterX: this.fsFloatingPanelAnchorX(),
              isLive: false,
              liveOptions: [],
              currentLiveQn: 150,
              acceptQuality: this.streamBundle !== null && this.streamBundle.acceptQuality.length > 0
                ? this.streamBundle.acceptQuality
                : [80, 64, 32, 16],
              currentQuality: this.currentQuality,
              hasDashVideos: this.streamBundle !== null && this.streamBundle.dashVideos.length > 0,
              isPlayingOffline: this.activeLocalFilePath !== '',
              offlineQualityLabel: this.activeOfflineQualityLabel,
              playbackSpeed: this.playbackSpeed,
              subtitleTracks: this.subtitleTracks,
              subtitleOn: this.subtitleOn,
              activeSubIdx: this.activeSubIdx,
              secondarySubIdx: this.secondarySubIdx,
              subtitleBottomOffsetFs: this.playbackRev >= 0 ? PrefsStore.settings().subtitleBottomOffsetFs : 9,
              asrConfigured: this.isAsrConfigured(),
              asrLoading: this.aiAsrLoading,
              asrStatusHint: this.aiAsrHint,
              hasAsrTrack: this.hasAsrSubtitleTrack(),
              hasTrackForQnFn: (qn: number): boolean => this.hasTrackForQuality(qn),
              onSelectSpeed: (sp: number) => {
                this.applySpeed(sp);
              },
              onSelectLiveQn: () => {},
              onSelectVodQn: (qn: number) => {
                void this.switchQuality(qn);
              },
              onSelectSubtitleTrack: (idx: number) => {
                void this.selectSubtitleTrack(idx);
              },
              onSelectSecondarySubtitleTrack: (idx: number) => {
                void this.selectSecondarySubtitleTrack(idx);
              },
              onTriggerAsr: (forceRefresh: boolean) => {
                void this.triggerManualAsrSubtitle(forceRefresh, true);
              },
              onAdjustSubtitlePosFs: (deltaPct: number) => {
                playerAdjustSubtitlePosFs(deltaPct);
              },
              onOpenSubtitleSettings: () => {
                this.openSubtitleSheet('style');
              },
              onDismiss: () => {
                this.fsFloatingPanel = '';
                this.scheduleAutoHideControls();
              }
            })
              .width('100%')
              .height('100%')
          }

          // 全屏 / 宽屏界面控件位置实时悬浮微调卡
          if (this.layoutAdjustOpen && (this.isFullscreen || this.isWideSplitLayout()) && !this.screenLocked && !this.isVideoCollapsedActive()) {
            PlayerLayoutQuickOverlay({
              stageW: this.effectiveStageW(), stageH: this.effectiveStageH(),
              autoTopPadVp: this.landscapeFsTopBarSafePad() > 0 ? this.landscapeFsTopBarSafePad() : 10,
              playbackRev: this.playbackRev,
              onOpenFullEditor: () => {
                this.layoutAdjustOpen = false;
                if (this.isFullscreen) {
                  this.isFullscreen = false; this.infoPanelMounted = true; this.panelFsOpacity = 1;
                  void SafeArea.setFullscreenPlayer(false, false, false, true);
                }
                this.stack.pushPathByName('settings_player_layout', null);
              },
              onDismiss: () => { this.layoutAdjustOpen = false; this.scheduleAutoHideControls(); }
            }).width('100%').height('100%')
          }

          // 双指缩放一键复位胶囊（支持缩小与放大双向复位；PiliPlus 模式常驻，自由模式随控制栏显隐）
          if (playerShouldShowZoomResetPill(
            this.videoScale,
            this.screenLocked,
            this.audioOnlyMode,
            this.isPinching,
            PrefsStore.settings().pinchZoomMode,
            this.controlsVisible,
            this.longPressBoosting
          )) {
            Row() {
              if (this.useNativeVideoCtrlGlass()) {
                WithTheme({ colorMode: ThemeColorMode.DARK }) {
                  Tabs({ barPosition: BarPosition.End }) {
                    TabContent() {
                      Column()
                        .width('100%')
                        .height('100%')
                        .backgroundColor(Color.Transparent)
                        .hitTestBehavior(HitTestMode.None)
                    }
                    .tabBar(this.playerZoomResetTabBar())
                  }
                  .vertical(false)
                  .scrollable(false)
                  .barOverlap(true)
                  .barBackgroundColor(Color.Transparent)
                  .barBackgroundBlurStyle(BlurStyle.NONE)
                  .barWidth('100%')
                  .barHeight('100%')
                  .divider(null)
                  .width(136)
                  .height(40)
                  .clip(false)
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.Transparent)
                }
              } else {
                this.playerZoomResetPillInner(false)
              }
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .position({
              x: 0,
              y: geoZoomResetPillTopY(
                this.controlsVisible,
                this.isSpeedLockedPillShowing(),
                this.showTopBarTitle(),
                this.isFullscreen,
                this.topControlsBarPadTop(),
                this.danmakuTopSafePad()
              )
            })
            .hitTestBehavior(HitTestMode.Transparent)
          }

          // 视频未播放时上滑评论区收起的紧凑顶栏（仅保留返回 / 立即播放 / 标题 / 展开，不遮挡底层保活 Surface）
          if (this.isVideoCollapsedActive()) {
            Row({ space: 10 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.chevron_left'))
                  .fontSize(20)
                  .fontColor(['#FFFFFF'])
              }
              .id('player_collapsed_back_btn')
              .accessibilityText('返回上一页')
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor('#26FFFFFF')
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                this.handleBackAction();
              })

              Row({ space: 5 }) {
                SymbolGlyph(this.isUiPlaying() ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                  .fontSize(12.5)
                  .fontColor(['#FFFFFF'])
                  .symbolEffect(Motion.replaceEffect(), this.isUiPlaying() ? 1 : 0)
                Text(this.isUiPlaying()
                  ? '暂停播放'
                  : (this.dataSaverHold || this.cellularConfirmHold || !this.firstFrameReady ? '立即播放' : '继续播放'))
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .maxLines(1)
              }
              .id('player_collapsed_play_btn')
              .padding({ left: 12, right: 14, top: 6.5, bottom: 6.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.isUiPlaying() ? '#33FFFFFF' : Tokens.accent)
              .alignItems(VerticalAlign.Center)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                if (this.isUiPlaying()) {
                  Haptics.tap();
                  this.handleUserPlayPause(false);
                } else {
                  this.resumeOrStartFromCollapsedBar();
                }
              })

              Text(this.detail !== null && this.detail.title !== '' ? this.detail.title : this.param.title)
                .fontSize(12.5)
                .fontColor('#D9FFFFFF')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
                .onClick(() => {
                  Haptics.tick();
                  this.setVideoCollapsed(false, true);
                })

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.chevron_down'))
                  .fontSize(16)
                  .fontColor(['#E6FFFFFF'])
              }
              .id('player_collapsed_expand_btn')
              .accessibilityText('展开视频窗口')
              .width(32)
              .height(32)
              .borderRadius(16)
              .backgroundColor('#26FFFFFF')
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                this.setVideoCollapsed(false, true);
              })
            }
            .width('100%')
            .height('100%')
            .padding({ left: 12, right: 12 })
            .backgroundColor('#000000')
            .border({ width: { bottom: 0.5 }, color: '#1FFFFFFF' })
            .alignItems(VerticalAlign.Center)
            .zIndex(50)
            .onClick(() => {})
            .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed)))
          }
        }
        .width(this.isWideSplitLayout() ? this.splitStageWidth() : '100%')
        .height((this.isFullscreen || this.isWideSplitLayout()) ? '100%' : this.activePortraitStageHeight())
        .backgroundColor('#000000')
        .clip(true)
        .onAreaChange((_o: Area, n: Area) => {
          if (this.isVideoCollapsedActive() || this.windowRotating || this.isOrientationTransitioning) {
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

        // 2. 下半区（全屏切换时以 Visibility.None 保活整棵子树，彻底消除旋转首帧销毁/重建 100+ 节点引起的掉帧，并保留评论滚动进度）
        if (!this.isFullscreen || this.infoPanelMounted) {
          if (this.isPlayerPanelImmersiveActive()) {
            Stack({ alignContent: this.isFabAnchoredLeft() ? Alignment.BottomStart : Alignment.BottomEnd }) {
              Column() {
                if (this.shouldShowPortraitExpandHandle()) {
                  PlayerPortraitExpandHandle({
                    handleId: 'player_portrait_expand_handle',
                    expanded: this.portraitStageExpanded,
                    dragging: this.portraitExpandDragging,
                    expandProgress: this.portraitExpandProgress(),
                    currentStageH: this.activePortraitStageHeight(),
                    bounds: this.portraitExpandBounds(),
                    onExpandDragStart: () => { this.beginHandlePortraitExpandDrag(); },
                    onExpandDragUpdate: (nextH: number) => { this.updateHandlePortraitExpandDrag(nextH); },
                    onExpandDragEnd: (targetExp: boolean, changed: boolean) => { this.finishPortraitExpandDrag(targetExp, changed); },
                    onExpandDragCancel: () => { this.cancelPortraitExpandDrag(); },
                    onToggle: () => { this.setPortraitStageExpanded(!this.portraitStageExpanded, true); }
                  })
                }
                Stack({ alignContent: Alignment.Top }) {
                  if (this.isBottomDualColumnPanel()) {
                    this.playerDualBottomContent(true)
                  } else {
                    this.playerPanelSwiper(true)
                    if (this.hasTopBarMask()) {
                      TopGradientBlurBackdrop({
                        maskHeightVp: this.playerPanelTopMaskSpec().maskHeightVp,
                        topInset: this.playerPanelTopMaskSpec().topInset,
                        doubleRow: this.playerPanelTopMaskSpec().doubleRow,
                        immersive: false,
                        edgeOnly: this.playerPanelTopMaskSpec().edgeOnly
                      })
                        .zIndex(2)
                    }

                    // 信息区顶部悬浮沉浸光感栏：常驻横向 Tabs(BarPosition.End) 材质作用域并严格锚定于 y >= 0，
                    // 避免 Navigation.hideTitleBar(_, true) 上滑跨入黑色视频舞台及 Gone/Visible 重建导致液态玻璃黑白闪烁
                    Tabs({ barPosition: BarPosition.End, barModifier: this.panelHeaderBarModifier }) {
                      TabContent() {
                        Column()
                          .width('100%')
                          .height('100%')
                          .backgroundColor(Color.Transparent)
                          .hitTestBehavior(HitTestMode.None)
                      }
                      .tabBar(this.playerPanelFloatingHeader('none'))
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
                    .height(this.playerPanelHeaderHeight('none'))
                    .clip(false)
                    .backgroundColor(Color.Transparent)
                    .zIndex(3)
                    .hitTestBehavior(this.isPlayerPanelHeaderHidden() ? HitTestMode.None : HitTestMode.Transparent)
                    .enabled(!this.isPlayerPanelHeaderHidden())
                  }
                }
                .layoutWeight(1)
                .width('100%')
                .clip(true)
                .onTouch((ev: TouchEvent) => {
                  this.handlePortraitPanelTouch(ev);
                })
              }
              .width('100%')
              .height('100%')
              .backgroundColor(this.playerPanelSurfaceBg())
              .borderRadius(this.shouldShowPortraitExpandHandle() ? { topLeft: 14, topRight: 14 } : 0)
              .clip(true)

              // 独立角标尺寸 Tabs 承载沉浸光感发评论圆钮：保留 API 26 原生 TabBar 材质作用域，
              // 离场时原地淡出后静默卸载（禁用 Stack 离场 transition），杜绝切页重排导致按钮漂移至评论模块左上角
              if (this.fabHostMounted) {
                Tabs({ barPosition: BarPosition.End }) {
                  TabContent() {
                    Column()
                      .width('100%')
                      .height('100%')
                      .backgroundColor(Color.Transparent)
                      .hitTestBehavior(HitTestMode.None)
                  }
                  .tabBar(this.playerPanelBottomFabBar())
                }
                .vertical(false)
                .scrollable(false)
                .barOverlap(true)
                .barBackgroundColor(Color.Transparent)
                .barBackgroundBlurStyle(BlurStyle.NONE)
                .barWidth('100%')
                .barHeight('100%')
                .divider(null)
                .width(this.playerBottomFabHostSize())
                .height(this.playerBottomFabHostSize())
                .clip(false)
                .backgroundColor(Color.Transparent)
                .margin({ bottom: this.panelMetrics.bottomInset })
                .hitTestBehavior(this.fabVisualVisible ? HitTestMode.Transparent : HitTestMode.None)
                .enabled(this.fabVisualVisible)
                .transition(TransitionEffect.IDENTITY)
              }
            }
            .layoutWeight(1)
            .width('100%')
            .height(this.panelMetrics.wideSplit ? '100%' : undefined)
            .backgroundColor(this.shouldShowPortraitExpandHandle() ? '#000000' : Color.Transparent)
            .border({ width: { left: this.panelMetrics.wideSplit ? 0.5 : 0 }, color: this.pal.lineSoft })
            .opacity(this.switchPanelOpacity * this.panelFsOpacity)
            .translate({ x: this.switchPanelTx, y: this.switchPanelTy })
            .hitTestBehavior(this.shouldBlockInfoPanelHitTest() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)
            .onTouch((ev: TouchEvent) => {
              if (ev.type === TouchType.Down && this.pickedDanmaku !== null) {
                this.dismissPickedDanmaku();
              }
            })
            .visibility(this.isFullscreen ? Visibility.None : Visibility.Visible)
          } else {
            Stack({ alignContent: this.isFabAnchoredLeft() ? Alignment.BottomStart : Alignment.BottomEnd }) {
              Column() {
                if (this.shouldShowPortraitExpandHandle()) {
                  PlayerPortraitExpandHandle({
                    handleId: 'player_portrait_expand_handle_classic',
                    expanded: this.portraitStageExpanded,
                    dragging: this.portraitExpandDragging,
                    expandProgress: this.portraitExpandProgress(),
                    currentStageH: this.activePortraitStageHeight(),
                    bounds: this.portraitExpandBounds(),
                    onExpandDragStart: () => { this.beginHandlePortraitExpandDrag(); },
                    onExpandDragUpdate: (nextH: number) => { this.updateHandlePortraitExpandDrag(nextH); },
                    onExpandDragEnd: (targetExp: boolean, changed: boolean) => { this.finishPortraitExpandDrag(targetExp, changed); },
                    onExpandDragCancel: () => { this.cancelPortraitExpandDrag(); },
                    onToggle: () => { this.setPortraitStageExpanded(!this.portraitStageExpanded, true); }
                  })
                }
                Column() {
                  if (this.panelMetrics.wideSplit) {
                    Row()
                      .width('100%')
                      .height(this.panelMetrics.topInset)
                      .linearGradient(this.pal.isDark
                        ? { direction: GradientDirection.Bottom, colors: [[this.pal.bg, 0.0], [this.pal.bg, 1.0]] }
                        : { direction: GradientDirection.Bottom, colors: [['#1A000000', 0.0], ['#00000000', 1.0]] })
                  }
                  if (this.isBottomDualColumnPanel()) {
                    this.playerDualBottomHeader()
                    this.playerDualBottomContent(false)
                  } else {
                    Row({ space: 6 }) {
                      Row() {
                        SlidingSegment({
                          options: this.panelTabDisplay,
                          selected: this.activeTab,
                          compact: true,
                          scrollable: this.shouldScrollSinglePanelTabs(),
                          sizePreset: this.shouldUseCompactPanelTabs() ? 'compact' : '',
                          onSelect: (id: string) => {
                            this.selectPanelTab(id, true);
                          }
                        })
                      }
                      .layoutWeight(1)
                      .constraintSize({ minWidth: 0 })
                      if (this.param.isLive !== true) {
                        Row({ space: 6 }) {
                          Stack({ alignContent: Alignment.Center }) {
                            if (this.cachingOffline || this.offlineCacheBusy) {
                              LoadingProgress().width(14).height(14).color(this.pal.accent)
                            } else {
                              SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                                .fontSize(15)
                                .fontColor([this.pal.accent])
                            }
                          }
                          .width(28)
                          .height(28)
                          .borderRadius(14)
                          .backgroundColor(this.pal.accentSoft)
                          .accessibilityText('离线缓存')
                          .onClick(() => {
                            this.openDownloadSheet();
                          })

                          Row({ space: 4 }) {
                            SymbolGlyph($r('sys.symbol.message'))
                              .fontSize(14)
                              .fontColor([this.pal.accent])
                            if (!this.shouldCollapseSinglePanelDanmakuLabel()) {
                              Text('发弹幕')
                                .fontSize(Tokens.fsCaption)
                                .fontWeight(FontWeight.Medium)
                                .fontColor(this.pal.accent)
                                .maxLines(1)
                            }
                          }
                          .width(this.shouldCollapseSinglePanelDanmakuLabel() ? 28 : undefined)
                          .height(this.shouldCollapseSinglePanelDanmakuLabel() ? 28 : undefined)
                          .justifyContent(FlexAlign.Center)
                          .alignItems(VerticalAlign.Center)
                          .padding(this.shouldCollapseSinglePanelDanmakuLabel()
                            ? { left: 0, right: 0, top: 0, bottom: 0 }
                            : { left: 10, right: 10, top: 6, bottom: 6 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(this.pal.accentSoft)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                          .accessibilityText('发送弹幕')
                          .onClick(() => {
                            Haptics.tap();
                            this.dmSheetOpen = true;
                          })
                        }
                        .flexShrink(0)
                      }
                    }
                    .width('100%')
                    .padding({
                      left: this.isCompactSplitPanel() ? 10 : Tokens.pagePad,
                      right: this.isCompactSplitPanel() ? 10 : Tokens.pagePad,
                      top: this.shouldShowPortraitExpandHandle() ? 4 : ((this.isCompactPanelHeight() || this.isShortCommentViewport()) ? 6 : 10),
                      bottom: (this.isCompactPanelHeight() || this.isShortCommentViewport()) ? 5 : 8
                    })
                    .border({ width: { bottom: 0.5 }, color: this.pal.lineSoft })

                    this.playerPanelSwiper(false)
                  }
                }
                .layoutWeight(1)
                .width('100%')
                .onTouch((ev: TouchEvent) => {
                  this.handlePortraitPanelTouch(ev);
                })
              }
              .width('100%')
              .height('100%')
              .backgroundColor(this.playerPanelSurfaceBg())
              .borderRadius(this.shouldShowPortraitExpandHandle() ? { topLeft: 14, topRight: 14 } : 0)
              .clip(true)

              // 评论页：悬浮液态玻璃圆形发评论键（固定锚点容器 + 原位淡入缩放，彻底杜绝切页退场塌缩或漂移至左上角）
              if (this.fabHostMounted) {
                Stack({ alignContent: Alignment.Center }) {
                  this.playerBottomFabOrb(false)
                }
                .width(this.playerBottomFabOrbSize())
                .height(this.playerBottomFabOrbSize())
                .hitTestBehavior(this.fabVisualVisible ? HitTestMode.Transparent : HitTestMode.None)
                .enabled(this.fabVisualVisible)
                .transition(TransitionEffect.IDENTITY)
                .margin(this.isFabAnchoredLeft()
                  ? { left: this.isShortCommentViewport() ? 12 : 16, bottom: this.panelMetrics.bottomInset + (this.isShortCommentViewport() ? 10 : 16) }
                  : { right: this.isShortCommentViewport() ? 12 : 16, bottom: this.panelMetrics.bottomInset + (this.isShortCommentViewport() ? 10 : 16) })
              }
            }
            .layoutWeight(1)
            .width('100%')
            .height(this.panelMetrics.wideSplit ? '100%' : undefined)
            .backgroundColor(this.shouldShowPortraitExpandHandle() ? '#000000' : Color.Transparent)
            .border({ width: { left: this.panelMetrics.wideSplit ? 0.5 : 0 }, color: this.pal.lineSoft })
            .opacity(this.switchPanelOpacity * this.panelFsOpacity)
            .translate({ x: this.switchPanelTx, y: this.switchPanelTy })
            .hitTestBehavior(this.shouldBlockInfoPanelHitTest() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)
            .onTouch((ev: TouchEvent) => {
              if (ev.type === TouchType.Down && this.pickedDanmaku !== null) {
                this.dismissPickedDanmaku();
              }
            })
            .visibility(this.isFullscreen ? Visibility.None : Visibility.Visible)
          }
        }
        }
        .layoutWeight(1)
        .width('100%')
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.isFullscreen ? '#000000' : this.playerPanelSurfaceBg())

        if (this.shouldShowSplitResizeHandle()) {
          PlayerSplitResizeHandle({
            handleId: 'player_split_resize_handle',
            stageWidth: this.splitStageWidth(),
            winWidth: this.winWidthVp,
            winHeight: this.winHeightVp,
            topInset: this.topInset,
            themeDark: this.themeDark,
            isDefaultRatio: this.isPortraitSplitLayout()
              ? this.portraitSplitRatio <= 0
              : this.playerWideSplitRatio <= 0,
            resolveDragStep: (startW: number, dx: number, hasLeft: boolean): SplitDragStepResult => {
              return geoResolveSplitDragStep(this.layoutVp(), startW, dx, hasLeft);
            },
            onResizeStart: () => {
              this.fsFloatingPanel = '';
              this.dismissPickedDanmaku();
            },
            onResizeUpdate: (nextW: number, _ratio: number, _snapped: boolean) => {
              this.splitDragStageW = nextW;
              if (Math.abs(nextW - this.stageW) >= 1) {
                this.stageW = nextW;
              }
              this.refreshPanelMetrics(false);
              this.clampVideoPan();
            },
            onResizeEnd: (finalRatio: number, snapped: boolean) => {
              this.commitSplitResize(finalRatio, snapped);
            },
            onResizeCancel: () => {
              this.splitDragStageW = -1;
              const nextW: number = this.effectiveStageW();
              if (Math.abs(nextW - this.stageW) >= 1) {
                this.stageW = nextW;
              }
              this.refreshPanelMetrics(false);
              this.clampVideoPan();
            },
            onResizeReset: () => {
              this.resetSplitResizeToDefault();
            }
          })
        } else if (this.shouldShowDualSplitResizeHandle()) {
          Stack({ alignContent: Alignment.TopStart }) {
            PlayerSplitResizeHandle({
              handleId: 'player_dual_split_resize_handle',
              stageWidth: this.bottomDualLeftWidth(),
              winWidth: this.panelMetrics.winW,
              winHeight: this.dualSplitAreaHeight(),
              topInset: 0,
              contentTopSafe: this.dualSplitHandleTopSafe(),
              themeDark: this.themeDark,
              isDefaultRatio: this.playerDualSplitRatio <= 0,
              hintText: '按住左右拖动调评论区大小 · 双击重置',
              a11yText: '双栏评论区大小调节条，按住左右拖动可调整简介与评论区宽度，双击恢复默认比例',
              resolveDragStep: (startW: number, dx: number, hasLeft: boolean): SplitDragStepResult => {
                return geoResolveBottomDualDragStep(this.panelMetrics.winW, startW, dx, hasLeft);
              },
              onResizeStart: () => {
                this.fsFloatingPanel = '';
                this.dismissPickedDanmaku();
              },
              onResizeUpdate: (nextW: number, _ratio: number, _snapped: boolean) => {
                this.dualDragLeftW = nextW;
              },
              onResizeEnd: (finalRatio: number, snapped: boolean) => {
                this.commitDualSplitResize(finalRatio, snapped);
              },
              onResizeCancel: () => {
                this.dualDragLeftW = -1;
              },
              onResizeReset: () => {
                this.resetDualSplitResizeToDefault();
              }
            })
          }
          .width('100%')
          .height(this.dualSplitAreaHeight())
          .position({ x: 0, y: this.dualSplitAreaTop() })
          .clip(true)
          .hitTestBehavior(HitTestMode.Transparent)
        }
        }
        .width('100%')
        .height('100%')
        .scale({ x: this.heroPageScale, y: this.heroPageScale })
        .translate({ y: this.heroPageTy })
        .opacity(this.heroActive ? this.heroPageOpacity : 1)
        .renderGroup(this.heroActive)

        // 一镜到底纯 GPU 独立共享封面飞行层（尺寸固定 + 飞行期 renderGroup 单次离屏合批，彻底消除逐帧重绘与布局重排）
        if (this.heroFlyActive) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.heroPopTargetPip && this.heroPopSnap !== null) {
              Image(this.heroPopSnap)
                .width('100%')
                .height('100%')
                .objectFit(ImageFit.Contain)
                .syncLoad(true)
            } else {
              Image(this.heroFlyCover !== '' ? this.heroFlyCover : this.resolvedStageCover())
                .width('100%')
                .height('100%')
                .objectFit(this.heroFlyFit)
                .syncLoad(this.isLocalStageCover())
            }
          }
          .width(this.heroFlyW)
          .height(this.heroFlyH)
          .backgroundColor('#121212')
          .borderRadius(this.heroFlyRadius)
          .clip(true)
          .scale({ x: this.heroFlyScaleX, y: this.heroFlyScaleY, centerX: 0, centerY: 0 })
          .translate({ x: this.heroFlyTx, y: this.heroFlyTy })
          .opacity(this.heroFlyOpacity)
          .renderGroup(true)
          .hitTestBehavior(HitTestMode.None)
        }

        // 推荐视频点击切换纯 GPU 共享封面飞升层（从被点推荐卡片平滑放大飞入视频舞台）
        if (this.switchFlyActive && this.switchFlyCover !== '') {
          Image(this.switchFlyCover)
            .width(this.switchFlyW)
            .height(this.switchFlyH)
            .objectFit(this.switchFlyFit)
            .backgroundColor('#121212')
            .borderRadius(this.switchFlyRadius)
            .clip(true)
            .scale({ x: this.switchFlyScaleX, y: this.switchFlyScaleY, centerX: 0, centerY: 0 })
            .translate({ x: this.switchFlyTx, y: this.switchFlyTy })
            .opacity(this.switchFlyOpacity)
            .hitTestBehavior(HitTestMode.None)
        }

        // 独立隔离的鸿蒙系统媒体音量面板宿主（前台可见期预热常驻消除冷挂载延迟，离页/退后台立即卸载）
        PlayerVolumePanelHost({ model: this.volPanel })

        // 各 bindSheet 按首次打开惰性挂载并锁存锚点（关闭态保活退场动画，彻底消除进页首帧挂载 16 个空闲弹窗耗时与 AceSheet 报错）
        if (this.qualitySheetOpen || (this.mountedSheetsMask & 1) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.qualitySheetOpen, this.qualitySheet(), this.cachedSheetOpts('quality', this.qualitySheetOpen, () => this.compactSheetOpts(() => {
              this.qualitySheetOpen = false;
            }, '选择画质清晰度')))
            .onAppear(() => {
              this.mountedSheetsMask |= 1;
            })
        }
        if (this.speedSheetOpen || (this.mountedSheetsMask & 2) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.speedSheetOpen, this.speedSheet(), this.cachedSheetOpts('speed', this.speedSheetOpen, () => this.compactSheetOpts(() => {
              this.speedSheetOpen = false;
            }, '播放倍速')))
            .onAppear(() => {
              this.mountedSheetsMask |= 2;
            })
        }
        if (this.noteSheetOpen || (this.mountedSheetsMask & 4) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.noteSheetOpen, this.noteSheet(), this.cachedSheetOpts('note', this.noteSheetOpen, () => this.modalFitSheetOpts(() => {
              this.noteSheetOpen = false;
            })))
            .onAppear(() => {
              this.mountedSheetsMask |= 4;
            })
        }
        if (this.dmSheetOpen || (this.mountedSheetsMask & 8) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.dmSheetOpen, this.dmComposeSheet(), this.cachedSheetOpts('dm', this.dmSheetOpen, () => this.dmComposeSheetOpts(() => {
              this.dmSheetOpen = false;
            })))
            .onAppear(() => {
              this.mountedSheetsMask |= 8;
            })
        }
        if (this.favSheetOpen || (this.mountedSheetsMask & 16) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.favSheetOpen, this.favPickSheet(), this.cachedSheetOpts('fav', this.favSheetOpen, () => this.favSheetOpts()))
            .onAppear(() => {
              this.mountedSheetsMask |= 16;
            })
        }
        if (this.subSheetOpen || (this.mountedSheetsMask & 32) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.subSheetOpen, this.subReplySheet(), this.cachedSheetOpts('sub', this.subSheetOpen && !this.subSheetDismissing, () => this.subReplySheetOpts()))
            .onAppear(() => {
              this.mountedSheetsMask |= 32;
            })
        }
        if (this.episodeSheetOpen || (this.mountedSheetsMask & 64) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.episodeSheetOpen, this.episodeListSheet(), this.cachedSheetOpts('episode', this.episodeSheetOpen, () => this.listSheetOpts(() => {
              this.episodeSheetOpen = false;
            }, 0.66)))
            .onAppear(() => {
              this.mountedSheetsMask |= 64;
            })
        }
        if (this.dmSettingsSheetOpen || (this.mountedSheetsMask & 128) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.dmSettingsSheetOpen, this.dmSettingsSheet(), this.cachedSheetOpts('dmSettings', this.dmSettingsSheetOpen, () => this.toolSheetOpts(() => {
              this.dmSettingsSheetOpen = false;
            }, undefined, 560, 0.68)))
            .onAppear(() => {
              this.mountedSheetsMask |= 128;
            })
        }
        if (this.dmListSheetOpen || (this.mountedSheetsMask & 256) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.dmListSheetOpen, this.dmListSheet(), this.cachedSheetOpts('dmList', this.dmListSheetOpen, () => this.listSheetOpts(() => {
              this.dmListSheetOpen = false;
            }, 0.72)))
            .onAppear(() => {
              this.mountedSheetsMask |= 256;
            })
        }
        if (this.moreSheetOpen || (this.mountedSheetsMask & 512) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.moreSheetOpen, this.moreOptionsSheet(), this.cachedSheetOpts('more', this.moreSheetOpen, () => this.toolSheetOpts(() => {
              this.moreSheetOpen = false;
              this.sleepCustomEditorOpen = false;
              this.dafeiyuToolboxToggleTick = 0;
            }, '播放工具箱', 520, 0.66)))
            .onAppear(() => {
              this.mountedSheetsMask |= 512;
            })
        }
        if (this.commentComposeOpen || (this.mountedSheetsMask & 1024) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.commentComposeOpen, this.commentComposeSheet(), this.cachedSheetOpts('commentCompose', this.commentComposeOpen, () => this.modalFitSheetOpts(() => {
              this.commentComposeOpen = false;
            })))
            .onAppear(() => {
              this.mountedSheetsMask |= 1024;
            })
        }
        if (this.castSheetOpen || (this.mountedSheetsMask & 4096) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.castSheetOpen, this.castSheet(), this.cachedSheetOpts('cast', this.castSheetOpen, () => this.toolSheetOpts(() => {
              this.castSheetOpen = false;
            }, '电视投屏', 520, 0.66)))
            .onAppear(() => {
              this.mountedSheetsMask |= 4096;
            })
        }
        if (this.downloadSheetOpen || (this.mountedSheetsMask & 8192) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.downloadSheetOpen, this.downloadSheet(), this.cachedSheetOpts('download', this.downloadSheetOpen, () => this.listSheetOpts(() => {
              this.downloadSheetOpen = false;
            }, 0.68)))
            .onAppear(() => {
              this.mountedSheetsMask |= 8192;
            })
        }
        if (this.sponsorSheetOpen || (this.mountedSheetsMask & 16384) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.sponsorSheetOpen, this.sponsorSubmitSheet(), this.cachedSheetOpts('sponsor', this.sponsorSheetOpen, () => this.toolSheetOpts(() => {
              this.sponsorSheetOpen = false;
            }, '空降助手 · 提交片段', 540, 0.74)))
            .onAppear(() => {
              this.mountedSheetsMask |= 16384;
            })
        }
        if (this.shareSheetOpen || (this.mountedSheetsMask & 32768) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.shareSheetOpen, this.shareSheet(), this.cachedSheetOpts('share', this.shareSheetOpen, () => this.toolSheetOpts(() => {
              this.shareSheetOpen = false;
            }, '转发与分享', 580, 0.76)))
            .onAppear(() => {
              this.mountedSheetsMask |= 32768;
            })
        }
        if (this.subtitleSheetOpen || (this.mountedSheetsMask & 65536) !== 0) {
          PlayerSubtitleSheetHost({
            open: $subtitleSheetOpen, initialTab: this.subtitleSheetInitialTab,
            subtitleTracks: this.subtitleTracks, hasSubtitleCues: this.subtitleCues.length > 0,
            subtitleOn: this.subtitleOn, activeSubIdx: this.activeSubIdx, secondarySubIdx: this.secondarySubIdx,
            asrLoading: this.aiAsrLoading, asrHint: this.aiAsrHint, asrError: this.aiAsrError,
            bottomInset: this.bottomInset,
            buildSheetOpts: (open: boolean) => this.cachedSheetOpts('subtitle', open, () => this.toolSheetOpts(() => {
              this.subtitleSheetOpen = false; this.scheduleAutoHideControls();
            }, undefined, 580, 0.72)),
            onSelectSubtitleTrack: (idx: number) => { void this.selectSubtitleTrack(idx); },
            onSelectSecondarySubtitleTrack: (idx: number) => { void this.selectSecondarySubtitleTrack(idx); },
            onGenerateAsrSubtitle: () => { void this.triggerManualAsrSubtitle(this.hasAsrSubtitleTrack(), true); },
            onOpenAsrSettings: () => { this.openAsrSettingsFromPlayer(); },
            onExportSubtitles: (fmt: 'srt' | 'vtt') => { this.exportSubtitles(fmt); }
          }).onAppear(() => { this.mountedSheetsMask |= 65536; })
        }
        if (this.coinSheetOpen || (this.mountedSheetsMask & 131072) !== 0) {
          Row().width(0).height(0)
            .bindSheet($$this.coinSheetOpen, this.coinSheet(), this.cachedSheetOpts('coin', this.coinSheetOpen, () => this.compactSheetOpts(() => {
              this.coinSheetOpen = false;
            }, '给 UP 主投币')))
            .onAppear(() => {
              this.mountedSheetsMask |= 131072;
            })
        }
        if (this.actionBarSheetOpen || (this.mountedSheetsMask & 262144) !== 0) {
          PlayerActionBarSheetHost({
            open: $actionBarSheetOpen,
            hdsOn: this.hdsOn,
            showMoreSettingsLink: true,
            buildSheetOpts: (open: boolean) => this.cachedSheetOpts('actionBar', open, () => this.toolSheetOpts(() => {
              this.actionBarSheetOpen = false;
              this.scheduleAutoHideControls();
            }, undefined, 620, 0.78)),
            onOpenMoreSettings: () => {
              this.actionBarSheetOpen = false;
              if (this.isFullscreen) {
                this.isFullscreen = false;
                this.infoPanelMounted = true;
                this.panelFsOpacity = 1;
                void SafeArea.setFullscreenPlayer(false, false, false, true);
              }
              this.stack.pushPathByName('settings_player', makeSettingsAnchorParam('action_bar'));
            }
          }).onAppear(() => {
            this.mountedSheetsMask |= 262144;
          })
        }
        if (this.bgmSheetOpen || (this.mountedSheetsMask & 524288) !== 0) {
          PlayerMusicSheetHost({
            open: $bgmSheetOpen,
            initialMusicId: this.bgmSheetInitialId,
            metaDataRev: this.panelData.syncMeta(this.viewPoints, this.ownerCollections, this.videoTags, this.videoBgmTracks),
            bottomInset: this.bottomInset,
            panelData: this.panelData,
            buildSheetOpts: (open: boolean) => this.cachedSheetOpts('bgm', open, () => this.listSheetOpts(() => {
              this.bgmSheetOpen = false;
            }, 0.78)),
            onClose: () => {
              this.bgmSheetOpen = false;
            },
            onOpenVideo: (v: VideoCardItem) => {
              this.bgmSheetOpen = false;
              this.switchToVideo(v);
            },
            onListenVideo: (v: VideoCardItem) => {
              this.bgmSheetOpen = false;
              AudioPlayerManager.shared().openVideoCardInMusicPlayer(v, '发现视频音乐', 0);
              Toast.ok('已在「听音乐」中播放');
            },
            onSearchMusic: (keyword: string) => {
              this.bgmSheetOpen = false;
              HeroTransition.clearPendingSearchSource();
              const sp: SearchRouteParam = { initialKeyword: keyword };
              this.stack.pushPathByName('search', sp);
            },
            onOpenArtistSpace: (artist: VideoBgmArtist) => {
              this.bgmSheetOpen = false;
              if (artist.mid > 0) {
                const upParam: UpSpaceRouteParam = {
                  mid: artist.mid,
                  name: artist.name,
                  face: artist.face
                };
                this.stack.pushPathByName('up_space', upParam);
              }
            },
            onOpenWebDetail: (url: string, title: string) => {
              this.bgmSheetOpen = false;
              const wp: WebRouteParam = { url: url, title: title };
              this.stack.pushPathByName('web_view', wp);
            }
          }).onAppear(() => {
            this.mountedSheetsMask |= 524288;
          })
        }
        if (this.staffSheetOpen || (this.mountedSheetsMask & 1048576) !== 0) {
          PlayerStaffSheetHost({
            open: $staffSheetOpen,
            staffDataRev: this.panelData.syncStaff(this.resolvedCurrentStaff()),
            ownerMid: this.resolvedCurrentOwnerProfile().mid,
            ownerFollowed: this.ownerFollowed,
            staffFollowPendingRev: this.staffFollowPendingRev,
            bottomInset: this.bottomInset,
            panelData: this.panelData,
            pendingFollowMids: this.staffFollowPendingMids,
            buildSheetOpts: (open: boolean) => this.cachedSheetOpts('staff', open, () => this.listSheetOpts(() => {
              this.staffSheetOpen = false;
            }, 0.56)),
            onClose: () => {
              this.staffSheetOpen = false;
            },
            onOpenStaffSpace: (member: VideoStaffMember) => {
              this.staffSheetOpen = false;
              this.openUpSpaceProfile(member.mid, member.name, member.face);
            },
            onToggleStaffFollow: (member: VideoStaffMember) => {
              this.toggleStaffMemberFollow(member);
            }
          }).onAppear(() => {
            this.mountedSheetsMask |= 1048576;
          })
        }
        // 专用零视觉侵入叶节点键盘焦点锚点（避免容器焦点被子级 onClick/Swiper/Slider 吞噬或触控后失焦）
        Text('')
          .id(this.keyAnchorId)
          .width(1)
          .height(1)
          .opacity(0)
          .focusable(true)
          .defaultFocus(true)
          .focusBox({ strokeWidth: LengthMetrics.vp(0) })
          .hitTestBehavior(HitTestMode.None)
          .onKeyPreIme((ev: KeyEvent): boolean => this.handlePlayerPreImeKeyEvent(ev))
          .onKeyEvent((ev: KeyEvent): boolean => this.handlePlayerKeyEvent(ev))

        // 无焦点依赖的平板/外接键盘方向键快捷控制锚点（右方向键交由 onKeyPreIme/onKeyEvent 区分短按快进与长按 0.5 秒倍速；
        // 全屏与非全屏统一支持 ← / ↑ / ↓，评论详情纯阅读态保持响应，其他弹窗/评论输入/大图/音频覆盖层/输入态自动卸载）
        if (this.canMountPlayerDirectionShortcuts()) {
          Row()
            .width(0)
            .height(0)
            .hitTestBehavior(HitTestMode.None)
            .keyboardShortcut(FunctionKey.DPAD_LEFT, [], () => {
              this.handlePlayerShortcutAction('seek_back');
            })
            .keyboardShortcut(FunctionKey.DPAD_UP, [], () => {
              this.handlePlayerShortcutAction('vol_up');
            })
            .keyboardShortcut(FunctionKey.DPAD_DOWN, [], () => {
              this.handlePlayerShortcutAction('vol_down');
            })
        }
      }
      .id('balabala_player_key_host')
      .width('100%')
      .height('100%')
      .focusable(true)
      .onKeyPreIme((ev: KeyEvent): boolean => this.handlePlayerPreImeKeyEvent(ev))
      .onKeyEvent((ev: KeyEvent): boolean => this.handlePlayerKeyEvent(ev))
      .backgroundColor(this.heroActive ? Color.Transparent : (this.isFullscreen ? '#000000' : this.playerPanelSurfaceBg()))
      .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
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
    .ignoreLayoutSafeArea(
      [LayoutSafeAreaType.SYSTEM],
      [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM, LayoutSafeAreaEdge.START, LayoutSafeAreaEdge.END]
    )
    .backgroundColor(this.heroActive ? Color.Transparent : (this.isFullscreen ? '#000000' : this.playerPanelSurfaceBg()))
    .onReady((ctx: NavDestinationContext) => {
      this.navDestCtx = ctx;
      const sz: number = this.stack.size();
      this.ownStackIndex = sz > 0 ? sz - 1 : -1;
      this.navStackDepth = sz > 0 ? sz : 1;
      this.willDisappearPending = false;
      const destId: string = ctx.navDestinationId !== undefined ? ctx.navDestinationId : '';
      if (destId !== '') {
        this.navDestId = destId;
        this.registerHeroHandlers(destId);
      }
      if (ctx.pathInfo !== undefined && ctx.pathInfo.param !== undefined && ctx.pathInfo.param !== null) {
        this.reconcileReusedRouteParam(ctx.pathInfo.param as PlayerRouteParam);
      }
    })
    .onNewParam((incoming: Object) => {
      if (incoming !== undefined && incoming !== null) {
        this.reconcileReusedRouteParam(incoming as PlayerRouteParam);
      }
    })
    .onWillShow(() => {
      this.willHideNavPending = false;
      this.willDisappearPending = false;
      this.checkRouteParamMismatchOnShow();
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
    .onShown((_reason?: VisibilityChangeReason) => {
      const szShown: number = this.stack.size();
      if (szShown > 0) {
        this.navStackDepth = szShown;
      }
      this.willHideNavPending = false;
      this.willDisappearPending = false;
      this.appBackgrounded = false;
      this.pageActive = true;
      this.enteringPip = false;
      this.openingInAppPip = false;
      if (!this.isFullscreen && this.panelFsOpacity < 1) {
        this.panelFsOpacity = 1;
      }
      this.resetTransientGestureState();
      if (!this.initialOnShownCompleted && this.heroPushSurfaceDeferred) {
        // 首次一镜到底进场时 aboutToAppear 已完成同源初始化，跳过冗余的窗口/偏好/焦点同步 IPC，落定后再错峰补齐
        this.initialOnShownCompleted = true;
        this.deferredPostPushShownSync = true;
        this.registerPlayerShortcuts();
        this.ensurePlayerKeyFocus(60);
        this.ensureAutoHideArmedIfNeeded();
        this.syncFsClockTimer(true);
        return;
      }
      this.initialOnShownCompleted = true;
      const reboundOnShow: boolean = this.checkRouteParamMismatchOnShow();
      if (!reboundOnShow && (this.heroPopFrozen || this.exitingToMiniWindow || this.heroPopTargetPip || this.popCommitted)) {
        this.resetHeroExitState();
      }
      if (!reboundOnShow && !this.pageDisposed && !this.popCommitted && (this.avCtrl === null || this.avCtrl.isDisposed())) {
        // 兜底：若系统复用旧实例或取消退场导致 avCtrl 已被释放/置 disposed，立即重建控制器并绑定最新 Surface 重载当前内容，彻底杜绝二次重进黑屏卡死
        this.resetHeroExitState();
        if (this.navDestId !== '') {
          this.registerHeroHandlers(this.navDestId);
        }
        this.ensureLiveAvCtrl();
        DiagLog.record('NAV', 'player_onShown_revive bv=' + this.currentBvid);
        if (this.param.isBangumi === true && ((this.param.seasonId ?? 0) > 0 || (this.param.epId ?? 0) > 0)) {
          void this.loadBangumiSession(this.param.seasonId ?? 0, this.currentEpId > 0 ? this.currentEpId : (this.param.epId ?? 0));
        } else if (this.currentBvid !== '') {
          void this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
        }
      }
      if (InAppPipManager.isActive()) {
        InAppPipManager.close();
      }
      SafeArea.scheduleSettledInsetsRefresh();
      SafeArea.enterDarkSurface(this.darkBarToken);
      if (this.colorHost.wantWideGamut()) {
        SafeArea.enterWideGamut(this.wideGamutToken);
      }
      if (this.vrModeActive) {
        this.vrCtrl.setPaused(this.audioOnlyMode);
      }
      this.colorHost.setPausedIfActive(this.audioOnlyMode);
      if (this.avCtrl !== null) {
        if (!this.switchingVideoSession && !this.isDraggingSlider &&
          this.latestTimeUpdateSessionSeq === this.videoSessionSeq && this.latestTimeUpdateMs >= 0) {
          this.lastUiTimeSyncTs = Date.now();
          this.currentMs = this.latestTimeUpdateMs;
          if (this.viewPoints.length > 0) {
            this.syncActiveChapterIndex(this.latestTimeUpdateMs);
          }
          if (!this.audioOnlyMode) {
            this.dmHitBridge.setTimeMs(this.latestTimeUpdateMs);
          }
        }
        const liveSid: string = this.queryLiveSurfaceId();
        const effectivePlaying: boolean = this.avCtrl.isEffectiveUiPlaying();
        this.isPlaying = effectivePlaying;
        if (effectivePlaying || this.avCtrl.isUserPaused()) {
          this.playStartPending = false;
          this.silentPausedByDoubleTap = false;
        }
        if (!effectivePlaying) {
          this.isBuffering = false;
        }
        this.avCtrl.reconcileUiStateNow();
        void this.avCtrl.handleForegroundReturn(liveSid);
        const shouldResumeNavReturn: boolean = this.resumeOnNavReturn;
        this.resumeOnNavReturn = false;
        if (shouldResumeNavReturn && !this.pageDisposed && !this.popCommitted && !this.enteringPip &&
          !this.avCtrl.isUserPaused() &&
          !this.dataSaverHold && !this.cellularConfirmHold && this.castState.protocol === 'none') {
          if (!this.avCtrl.isEffectiveUiPlaying()) {
            const resumed: boolean = this.avCtrl.play();
            if (!resumed) {
              this.handleUserPlayPause(true);
            }
          }
        }
      } else {
        this.resumeOnNavReturn = false;
      }
      const restoringSubSheet: boolean = this.reopenSubSheetOnReturn &&
        this.subRoot !== null &&
        !this.pageDisposed &&
        !this.popCommitted;
      this.reopenSubSheetOnReturn = false;
      if (restoringSubSheet) {
        this.sessionScope.schedulePage('subSheet.reopen', 80, () => {
          if (!this.pageDisposed && this.pageActive && !this.popCommitted && this.subRoot !== null) {
            this.clearSubSheetDismissFallbackTimer();
            this.subSheetDismissing = false;
            resetPlayerCommentSubReplyTapGuard(this.commentSubTapGuard);
            if (!this.subSheetOpen) {
              this.subSheetSessionGen++;
            }
            this.subSheetOpen = true;
          }
        });
      }
      if ((!this.heroDanmakuMounted || this.deferredPostPushShownSync || this.pendingDetailAfterHero !== null || this.secondaryDeferredForHero || this.pendingWideGamutAfterHero ||
        this.pendingRelatedAfterTransition !== null || this.pendingDanmakuSegAfterTransition !== null ||
        this.deferredPipSyncAfterTransition) &&
        !this.heroActive && !this.isTransitionAnimationBusy()) {
        this.flushPostHeroDeferredWork();
      }
      if (this.pendingSecondaryLoad !== null) {
        this.flushPendingSecondaryLoads();
      }
      if (this.param.isLive !== true && this.currentCid > 0) {
        this.syncHighEnergyForCurrentMode();
      }
      this.syncDanmakuStateFromPrefs();
      this.syncAiCommentGuardFromPrefs();
      if (this.param.isLive !== true && this.currentBvid !== '') {
        this.loadSponsorSegments(this.currentBvid, this.currentCid, this.videoSessionSeq, false);
      }
      this.syncKeepScreenOnState(true);
      const shownCfg: AppSettings = PrefsStore.settings();
      if (this.playLoopMode !== shownCfg.playLoopMode) {
        this.playLoopMode = shownCfg.playLoopMode;
        if (this.avCtrl !== null) {
          this.avCtrl.setLooping(this.playLoopMode === 'single');
        }
      }
      if (shownCfg.aiSummaryOn && this.aiError.indexOf('已在设置中关闭') >= 0) {
        this.aiError = '';
      }
      this.syncPanelTabsFromPrefs(shownCfg, true);
      this.autoRotateMode = resolveAutoRotateMode(shownCfg);
      this.autoRotateLargeScreenFs = shownCfg.autoRotateLargeScreenFullscreen;
      this.autoRotateReturnComments = shownCfg.autoRotateReturnComments;
      this.autoSystemPipEnabled = shownCfg.autoSystemPipOnBackground;
      if (!this.userOverrodeAspectInVideo) {
        const defAspect: string = this.resolveDefaultAspectMode(this.isPortraitVideo());
        if (this.aspectMode !== defAspect) {
          this.aspectMode = defAspect;
        }
      }
      SafeArea.enterPlayerOrientationScope(this.playerOrientToken);
      Adaptive.refreshFromWindow(true);
      const shownStageW: number = this.effectiveStageW();
      const shownStageH: number = this.effectiveStageH();
      if (Math.abs(shownStageW - this.stageW) >= 1) {
        this.stageW = shownStageW;
      }
      if (Math.abs(shownStageH - this.stageH) >= 1) {
        this.stageH = shownStageH;
      }
      this.syncPanelViewportIfVisible();
      this.reconcileFoldOrientation(true);
      this.syncDualColumnLayoutState();
      void SafeArea.syncPlayerAutoRotatePolicy(
        PrefsStore.settings().autoRotatePlayer,
        this.isFullscreen,
        this.isPortraitVideo()
      );
      void SafeArea.syncLandscapeMultiWindowForPlayer(
        this.isFullscreen,
        this.resolveEffectivePortraitFs(false, this.isFullscreen)
      );
      this.syncAutoFullscreenFromWindow(true);
      this.syncGravitySensorWatch();
      this.syncAutoSystemPiP();
      this.registerPlayerShortcuts();
      if (!this.hasAnySheetOpen() && !restoringSubSheet) {
        this.ensurePlayerKeyFocus(40);
      }
      this.ensureAutoHideArmedIfNeeded();
      this.syncFsClockTimer(true);
      if (this.volState.sysVolReady || this.deferredServicesBooted) {
        this.scheduleVolPanelWarmup(220);
      } else {
        this.ensureDeferredPlayerServices();
      }
    })
    .onHidden((reason?: VisibilityChangeReason) => {
      if (reason !== VisibilityChangeReason.CONTENT_COVER) {
        this.unregisterPlayerShortcuts();
      }
      const navWillHide: boolean = this.willHideNavPending;
      this.willHideNavPending = false;
      if (reason === VisibilityChangeReason.CONTENT_COVER) {
        // 查看评论大图等全屏模态遮挡时保留当前播放状态，但清空在途手势态防止回退后拖屏卡死
        this.resetTransientGestureState();
        return;
      }
      this.resetTransientGestureState();
      this.dismissPickedDanmaku();
      const isNavTransition: boolean = reason === VisibilityChangeReason.TRANSITION;
      const isAppBackground: boolean = reason === VisibilityChangeReason.APP_STATE ||
        (!isNavTransition && AvPlayerController.isAppInBackground()) ||
        (!isNavTransition && !this.willDisappearPending && this.isStillTopDestination()) ||
        (reason === undefined && !navWillHide && !this.willDisappearPending);
      if (isAppBackground) {
        // 应用退至后台或息屏：区分「后台播放/听视频模式」与「站内路由跳转」，禁止误调用 silenceAndPauseNow
        this.appBackgrounded = true;
        this.unmountVolPanel();
        this.clearFsClockTimer();
        SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
        SafeArea.stopGravityRotationWatch(this.playerOrientToken);
        if (this.vrModeActive) {
          this.vrCtrl.setPaused(true);
        }
        this.colorHost.setPausedIfActive(true);
        SafeArea.leaveWideGamut(this.wideGamutToken);
        if (!this.enteringPip && this.avCtrl !== null && AvPlayerController.isActiveOrSessionOwner(this.avCtrl)) {
          if (this.canBackgroundPlay() || this.castState.protocol !== 'none') {
            this.avCtrl.prepareForBackgroundPlay();
          } else {
            this.avCtrl.pauseForBackgroundDisabled();
          }
        }
        return;
      }
      this.pageActive = false;
      this.modalBlockedOrientFlip = false;
      this.screenLocked = false;
      this.unmountVolPanel();
      this.clearFsClockTimer();
      this.clearReopenSubSheetTimer();
      SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
      SafeArea.stopGravityRotationWatch(this.playerOrientToken);
      if (this.vrModeActive) {
        this.vrCtrl.setPaused(true);
      }
      this.colorHost.setPausedIfActive(true);
      const deferForHeroPop: boolean = this.popCommitted && (this.heroPopDeferTeardown || this.heroActive);
      if (!deferForHeroPop) {
        // 一镜到底退场动画期间将屏幕方向/底栏通知/首页缓存恢复/色域与状态栏切换延后至 aboutToDisappear，
        // 彻底避免在退场首帧唤醒底层首页与触发窗口 IPC 导致前几帧掉帧
        SafeArea.leavePlayerOrientationScope(this.playerOrientToken);
        if (!SafeArea.isPlayerOrientationManaged()) {
          HomeRcmdCache.onPlayerRouteExited();
        }
        void SafeArea.releasePlayerPortraitLock();
        SafeArea.leaveWideGamut(this.wideGamutToken);
        SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
      }
      const coveredByChild: boolean = !this.willDisappearPending &&
        !this.popCommitted &&
        !this.openingInAppPip &&
        !this.exitingToMiniWindow &&
        this.isCoveredByChildDestination();
      if (!this.enteringPip && this.avCtrl !== null) {
        this.resumeOnNavReturn = coveredByChild &&
          !this.dataSaverHold &&
          !this.cellularConfirmHold &&
          this.castState.protocol === 'none' &&
          (this.isPlaying || this.avCtrl.isActivelyPlayingOrResuming());
        if (!deferForHeroPop) {
          void this.avCtrl.teardownStandbyPiP();
          this.avCtrl.silenceAndPauseNow(false);
        }
      } else {
        this.resumeOnNavReturn = false;
      }
    })
    .onBackPressed(() => {
      if (this.openingInAppPip || this.popCommitted || this.pendingExitFsToPortrait || this.pendingEnterFsToLandscape) {
        return true;
      }
      const openImg: string | undefined = AppStorage.get<string>('bigImg');
      if (openImg !== undefined && openImg !== '') {
        AppStorage.setOrCreate('bigImgCloseReq', Date.now());
        return true;
      }
      if (this.pickedDanmaku !== null) {
        Haptics.soft();
        this.dismissPickedDanmaku();
        return true;
      }
      if (this.screenLocked) {
        this.controlsVisible = true;
        this.scheduleAutoHideControls();
        Toast.playerInfo('屏幕已锁定，请先点击锁屏图标解锁');
        return true;
      }
      if (this.isFullscreen) {
        this.toggleFullscreen();
        return true;
      }
      if (this.popVideoHistory()) {
        Haptics.soft();
        return true;
      }
      if (this.shouldAutoOpenInAppMiniWindow()) {
        void this.openInAppMiniWindow(true);
        return true;
      }
      const hadPushInFlight: boolean = this.heroPushRunning;
      if (hadPushInFlight) {
        this.finishActiveHeroPushIfAny();
      }
      this.popCommitted = true;
      this.pageActive = false;
      if (this.avCtrl !== null) {
        void this.avCtrl.teardownStandbyPiP();
      }
      const willHeroCard: boolean = this.canHeroPopToCard();
      if (willHeroCard || hadPushInFlight) {
        this.commitPopWithHeroPrep(hadPushInFlight, () => {
          this.stack.pop();
        });
        return true;
      }
      if (this.avCtrl !== null) {
        this.avCtrl.silenceAndPauseNow(true, true);
      }
      return false;
    })
  }
}
