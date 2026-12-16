/**
 * BalaBala Pure-Logic & Configuration Regression Suite
 *
 * Runs directly against unmodified `.ets` production modules via Node v24 native TypeScript execution:
 *   node --import ./tests/ets_loader.mjs --test tests/regression.test.mts
 *
 * Locks down historically fragile cross-ticket invariants:
 * 1. HomeFilterEngine: UP blacklist/whitelist/followed exemption, regex/keyword blocking, charge-only filter, tier presets;
 * 2. BiliLinkParser + module.json5: BV/av math, schemes, nested h5awaken unwrapping, shortlinks, Want extraction, zero leading '/' in skills;
 * 3. DockConfig: v1->v2 migration, anti-deadlock primary tab & settings fallback guarantees, spacer/orb bounds;
 * 4. AvPlayerController + BiliVideoApi: Dolby Vision (126 -> 125 HDR Vivid/HDR10 -> 120 4K SDR) strict fallback order & zero-stretch aspect ratio math;
 * 5. PlayerPureHelpers + PlayerModels + Motion: seek delta curve, Hero flyer transform, panel tabs visibility, BloomWaveTracker stagger.
 */
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import zlib from 'node:zlib';

import {
  aes128CbcDecryptPkcs7,
  aes128CbcEncryptPkcs7,
  appendNirvanaUriMarker,
  base64UrlDecode,
  BILI_NIRVANA_URN_V3,
  buildBiliProjectionJsonObject,
  buildNvaHandshakeRequest,
  buildNvaPlayUrlPayload,
  decideCastChannelPlan,
  deflateRawStored,
  encodeBiliProjectionExt,
  encodeNvaCommandFrame,
  encodeNvaPingFrame,
  encodeNvaReplyFrame,
  generateNvaClientUuid,
  generateNvaSessionId,
  NVA_PROJECTION_PATH,
  NvaFrameStreamParser,
  parseNirvanaPlayInfoContent,
  parseNvaHandshakeResponse,
  parseUpnpDeviceDescriptionXml,
  resolveDlnaControlUrl,
  stripNirvanaUriMarker,
  utf8EncodeBytes
} from '../entry/src/main/ets/core/cast/BiliCastProtocol.ets';

import {
  appendBytesField,
  appendIntField,
  appendStringField,
  appendVarintField,
  BILI_GRPC_BASE,
  BILI_GRPC_REPLY_DETAIL_LIST,
  BILI_GRPC_REPLY_DIALOG_LIST,
  BILI_GRPC_REPLY_MAIN_LIST,
  buildAppGrpcHeaders,
  buildGrpcTraceId,
  buildReplyGrpcHeaders,
  decodeBase64Pure,
  decodeDetailListReply,
  decodeDialogListReply,
  decodeGrpcStatusFromHeaders,
  decodeMainListReply,
  decodeUtf8Pure,
  encodeBase64Pure,
  encodeDetailListReq,
  encodeDialogListReq,
  encodeMainListReq,
  encodeUtf8Pure,
  frameGrpcPayload,
  gunzipPure,
  readLengthDelimited,
  readVarint,
  replyCursorChannelTag,
  shouldUseGuestReplyGrpc,
  unframeGrpcPayload
} from '../entry/src/main/ets/core/api/BiliReplyGrpcCodec.ets';

import {
  BILI_GRPC_IM_SEND_MSG,
  BILI_GRPC_IM_SHARE_LIST,
  BILI_IM_GRPC_FALLBACK_BASE,
  BILI_IM_GRPC_PRIMARY_BASE,
  buildSafeWhisperEmoteRegistration,
  buildWhisperVideoCardContent,
  decodeImSendMsgReply,
  decodeImShareListReply,
  encodeImSendMsgReq,
  encodeImShareListReq,
  formatImSendErrorMessage,
  generateImDevId,
  IM_MSG_TYPE_RECALL,
  IM_MSG_TYPE_SHARE_V2,
  IM_MSG_TYPE_TEXT,
  IM_NEW_FACE_VERSION,
  IM_SHARE_SOURCE_BANGUMI_EP,
  IM_SHARE_SOURCE_BANGUMI_SEASON,
  IM_SHARE_SOURCE_VIDEO,
  isImAuthFailureCode,
  isImBusinessRejectCode,
  isShareableWhisperSession,
  mergeWhisperShareContacts,
  normalizeImEmoteUrl,
  normalizeShareThumbUrl,
  parseWhisperEInfosJson
} from '../entry/src/main/ets/core/api/BiliImGrpcCodec.ets';
import { parseWhisperMessageContent } from '../entry/src/main/ets/core/api/WhisperMessageParser.ets';
import {
  classifyLocalOrProxyAudioUri,
  computeEffectiveAvVolume,
  computePitchDriftAction,
  isPitchEligibleNativeState,
  isVariablePlaybackSpeed,
  normalizePitchPlaybackSpeed,
  PITCH_OPEN_TIMEOUT_MS,
  PITCH_STATE_ERROR,
  PITCH_STATE_OPENING,
  PITCH_STATE_PLAYING,
  shouldActivatePitchAudioSidecar,
  shouldFallbackOnSidecarStatus,
  shouldSidecarPlayNow
} from '../entry/src/main/ets/core/player/PitchAudioSyncRules.ets';
import {
  buildSearchLandingResetPlan,
  isStaleSearchResponse,
  resolveInitialSearchLandingVisited,
  resolveSearchBackAction,
  shouldConsumeSearchBackAction
} from '../entry/src/main/ets/feature/search/SearchBackRules.ets';
import {
  buildLiveSendDanmakuForm,
  computeLiveOverlayStickerSize,
  computeLiveStickerDisplaySize,
  extractInlineEmoteUrlMap,
  isLiveEmoteLocked,
  isLiveEmoteWideBanner,
  isLiveInlineEmotePkg,
  isLiveSelfEchoMatch,
  mapLiveSendRejectReason,
  mergeLiveDanmakusWithSelfDedup,
  normalizeLiveEmoteUrl,
  parseGetEmoticonsPayload,
  parseLiveHistoryEmotePayload,
  parseLiveSendResponse,
  parseLiveWsDanmakuPayload,
  resolveLiveEmoteLockHint,
  tokenizeLiveDanmakuText
} from '../entry/src/main/ets/core/live/LiveEmoteProtocol.ets';

import {
  BigImageSizeCache,
  resolveBigImageMainCompleteSize,
  resolveBigImageThumbCompleteSize,
  shouldApplyBigImageThumbSize,
  shouldRetargetHeroImageBox
} from '../entry/src/main/ets/common/BigImageSizeRules.ets';
import {
  extractBiliUriFromShareRecords,
  extractIncomingUriFromWant,
  extractRedirectUrlFromHtml,
  isShortLinkHostUrl,
  parseBiliLink
} from '../entry/src/main/ets/common/BiliLinkParser.ets';
import {
  EMPTY_WATCH_PROGRESS_DISPLAY,
  WatchProgressMemoryIndex,
  countWatchedDisplays,
  formatSeasonWatchedHeader,
  formatWatchProgressPercentWidth,
  isResumePositionCompleted,
  isWatchProgressCompleted,
  mergeWatchProgressRecords,
  normalizeWatchBvid,
  reconcileResumeWithActualDuration,
  resolveCardResumeStartMs,
  resolveEffectiveVideoPartDurationMs,
  resolveInitialResumeDecision,
  resolveWatchProgressDisplay,
  shouldApplyCloudV2Resume
} from '../entry/src/main/ets/core/storage/WatchProgressHelper.ets';
import {
  DOCK_ACTIVE_BG_DEFAULT,
  DOCK_ALIGN_DEFAULT,
  DOCK_BOTTOM_MARGIN_MIN_VP,
  DOCK_BOTTOM_OFFSET_DEFAULT,
  DOCK_BOTTOM_OFFSET_MAX,
  DOCK_BOTTOM_OFFSET_MIN,
  DOCK_BOTTOM_OFFSET_PRESETS,
  DOCK_LABEL_MODE_DEFAULT,
  DOCK_LABEL_MODE_ICON_ONLY,
  DOCK_MAX_CAPSULE_ITEMS,
  DOCK_MAX_SPACERS,
  DOCK_MAX_TOP_ITEMS,
  DOCK_WIDTH_DEFAULT,
  detectDockPresetId,
  dockBottomOffsetBadge,
  dockBottomOffsetSummary,
  isDockStyleTweaksDefault,
  migrateLegacyDockToV2,
  normalizeDockBottomOffset,
  normalizeDockLayoutV2,
  normalizeDockWidth,
  resolveDockBaseBottomMarginVp,
  resolveDockBottomMarginVp,
  resolveDockCollapseTranslateYVp,
  resolveDockContentReserveVp,
  shouldInsertDockSplitPreviewSpacer,
  shouldShowDockActiveBg
} from '../entry/src/main/ets/common/DockConfig.ets';
import {
  compareDynamicBaselineId,
  DOCK_DYNAMIC_BADGE_COUNT,
  DOCK_DYNAMIC_BADGE_DEFAULT,
  DOCK_DYNAMIC_BADGE_DOT,
  DOCK_DYNAMIC_BADGE_OFF,
  dockDynamicBadgeModeDesc,
  dockDynamicBadgeModeLabel,
  DYN_UNREAD_CLEAR_GUARD_MS,
  DYN_UNREAD_POLL_MIN_INTERVAL_MS,
  DynamicUnreadStateTracker,
  formatDynamicUnreadBadgeText,
  isNewerDynamicBaseline,
  normalizeDockDynamicBadgeMode,
  normalizeDynamicBaselineId,
  parseDynamicPortalUpdateFallback,
  parseDynamicUpdateApiResult,
  resolveDynamicBadgeRenderState,
  shouldPollDynamicUnread
} from '../entry/src/main/ets/common/DynamicUnreadPolicy.ets';
import {
  computeAnchorIndexWithDivider,
  computeDividerY,
  computeGridSlotWithDivider,
  computeWindowBoundsWithDivider,
  HOME_REFRESH_DEFAULT_BATCH_SIZE,
  HOME_REFRESH_DIVIDER_HEIGHT_VP,
  HOME_REFRESH_DIVIDER_TEXT,
  HOME_REFRESH_ROWS_DEFAULT,
  homeRefreshRowsOptionDesc,
  homeRefreshRowsOptionLabel,
  homeRefreshRowsShortLabel,
  homeRefreshRowsSubtitle,
  normalizeHomeRefreshRows,
  recomputeDividerCountAfterFilter,
  resolveEffectiveDividerIndex,
  resolveHomeRefreshBatchCount,
  shouldAnimateKeepOldMerge,
  shouldRunMorphPositionAnim
} from '../entry/src/main/ets/common/HomeRefreshPolicy.ets';
import { InAppPipManager } from '../entry/src/main/ets/common/InAppPip.ets';
import {
  computePipControlLayout,
  computePipSeekTargetMs,
  formatPipControlsSummary,
  formatPipSeekDeltaLabel,
  mergeDetailIntoPipPayload,
  pipShouldKeepScreenOn,
  resolvePipAutoComplete,
  resolvePipControlsPresetId,
  resolvePipEpisodeSwitch,
  resolvePipExpandPageIndex,
  resolvePipQueueStatus,
  resolvePipSeekStepSec
} from '../entry/src/main/ets/common/InAppPipHelpers.ets';
import { KeepScreenOnCoordinator } from '../entry/src/main/ets/common/KeepScreenOnGuard.ets';
import { HeroTransition } from '../entry/src/main/ets/common/HeroTransition.ets';
import { ANIM_SPEED_BALANCED, ANIM_SPEED_ELEGANT, ANIM_SPEED_FAST, BloomWaveTracker, Motion, MOTION_CLASSIC, MOTION_VIVID } from '../entry/src/main/ets/common/Motion.ets';
import {
  darkFloatingGlassTintAlpha,
  floatingGlassInvertAllowed,
  stableFloatingGlassTintAlpha,
  videoMinimalSymbolShadowSpec,
  videoStageBlurTintAlpha,
  videoStageGlassInvertAllowed,
  videoStageGlassTintAlpha
} from '../entry/src/main/ets/common/GlassPolicy.ets';
import { ArrayDataSource, computeVariableViewportWindow } from '../entry/src/main/ets/common/ArrayDataSource.ets';
import {
  applyOptimisticCommentDislike,
  applyOptimisticCommentLike,
  buildSubReplyPreviewStateSig,
  COMMENT_SUB_PREVIEW_DEFAULT,
  COMMENT_SUB_PREVIEW_MAX,
  COMMENT_SUB_PREVIEW_OFF,
  commentSubPreviewSettingValueText,
  computeReverseSubReplyPagePlan,
  decrementSubReplyCount,
  deduplicateRowKeys,
  formatSubReplyAiFoldText,
  formatSubReplyContent,
  formatSubReplyEntryLabel,
  formatSubReplyPreviewBody,
  hasOwnerReplied,
  isCommentByOwner,
  isLongCommentText,
  MAIN_COMMENT_LOAD_MORE_MAX_AUTO_SKIP,
  MAIN_COMMENT_SCROLL_PRELOAD_VP,
  MAX_CONSECUTIVE_EMPTY_SUB_PAGES,
  mergeUniqueComments,
  normalizeCommentSubPreviewCount,
  normalizeSubReplySortMode,
  prependCommentIfMissing,
  removeCommentByRpid,
  resolveCommentDeleteTarget,
  resolveCommentJumpMatch,
  resolveEffectiveSubReplySort,
  resolveMainCommentFirstPageState,
  resolveMainCommentFooterKind,
  resolveMainCommentLoadMoreStep,
  resolvePreferredSubReplyTimeSort,
  resolveSubReplyLoadMoreOutcome,
  resolveSubReplyPostedRefreshList,
  resolveSubReplyPreviewPlan,
  revertOptimisticCommentDislike,
  revertOptimisticCommentLike,
  shouldFoldSubReplyPreview,
  shouldTagSubReplyPreview,
  shouldTriggerScrollLoadMore,
  sortSubRepliesLocal,
  SUB_REPLY_SORT_DEFAULT,
  SUB_REPLY_SORT_HOT,
  SUB_REPLY_SORT_TIME_ASC,
  SUB_REPLY_SORT_TIME_DESC,
  subReplySortSettingValueText,
  subReplySortStatusLabel,
  toggleIdInList,
  toggleSubReplyTimeSort
} from '../entry/src/main/ets/core/comment/CommentThreadHelpers.ets';
import {
  filterRelationUsersLocal,
  matchesRelationUser,
  mergeRelationSearchResults,
  normalizeRelationSearchQuery,
  RELATIONS_SEARCH_DEBOUNCE_MS,
  resolveRelationsEmptyCopy,
  resolveRelationsFooterSummary,
  resolveRelationSearchStrategy
} from '../entry/src/main/ets/feature/mine/RelationsSearchHelpers.ets';
import {
  classifyExternalDraftChange,
  computeClampedCaretOffset,
  computeEditorSpansLength,
  EmoteInputSpanLike,
  EmoteTokenSourceRegistry,
  extractAppendedDraftSuffix,
  findInlineEmoteMatchesInText,
  normalizeEmoteSourceKey,
  parseEmoteInputParts,
  resolveEmoteSpanSizeVp,
  serializeEmoteInputSpans
} from '../entry/src/main/ets/common/EmoteInputCodec.ets';
import { EmoteRichInputController } from '../entry/src/main/ets/common/EmoteRichInput.ets';
import { BiliEmoteApi } from '../entry/src/main/ets/core/api/BiliEmoteApi.ets';
import {
  COMMENT_SPACING_COMPACT,
  COMMENT_SPACING_DEFAULT,
  COMMENT_SPACING_OPTIONS,
  COMMENT_SPACING_RELAXED,
  COMMENT_SPACING_STANDARD,
  COMMENT_SPACING_TIGHT,
  commentCardSpacingFullLabel,
  commentCardSpacingLabel,
  normalizeCommentCardSpacing,
  resolveCardCommentSpacing,
  resolveFlatCommentSpacing,
  resolvePlayerCommentSpacing,
  resolveSubReplyPreviewSpacing,
  resolveSubReplyRootSpacing
} from '../entry/src/main/ets/core/comment/CommentSpacingPolicy.ets';
import { CommentThreadController } from '../entry/src/main/ets/core/comment/CommentThreadController.ets';
import {
  computeLiveAnchorSubtitle,
  DEFAULT_LIVE_QUALITIES,
  formatLiveMedalBadge,
  formatLiveSenderPrefix,
  isLiveDanmakuBlocked,
  mergeLiveSuperChat,
  pruneExpiredLiveSuperChats,
  resolveLiveChatRowMetrics,
  resolveLiveQualityBadge,
  resolveLiveQualityOptions
} from '../entry/src/main/ets/feature/live/LivePlayerHelpers.ets';
import { PlayerSessionScope, TimerBag, TimerScheduler } from '../entry/src/main/ets/feature/player/PlayerSessionScope.ets';
import {
  emptyCutoutRect,
  parseCutoutSnapshot,
  SafeArea,
  serializeCutoutSnapshot
} from '../entry/src/main/ets/common/SafeArea.ets';
import { StorageKeys } from '../entry/src/main/ets/common/StorageKeys.ets';
import {
  buildLiveFeedbackCard,
  buildPlayerFeedbackCard,
  matchesNotInterestedFilter,
  pickNextPlayerVideoAfterNotInterested,
  planStoryNotInterested,
  resolveNotInterestedReasonId,
  resolveNotInterestedZone,
  resolvePlayerMoreFeedbackMeta,
  videoFeedbackKeyOf
} from '../entry/src/main/ets/common/VideoNotInterestedPolicy.ets';
import {
  extractAppFollowAndBadge,
  extractWebFollowAndBadge,
  FOLLOW_LOCAL_GUARD_MS,
  FollowedUpLabel,
  isFollowBadgeText,
  parseBatchRelationsData
} from '../entry/src/main/ets/common/FollowedUpLabel.ets';
import {
  buildThemeAppearanceSnapshot,
  currentThemeAppearanceSnapshot,
  publishThemeAppearancePatch,
  resetThemeAppearanceCacheForTest,
  themeAppearanceEqual
} from '../entry/src/main/ets/common/ThemeAppearance.ets';
import { classifyPrefsFieldDomain, computeChangedPrefsDomains } from '../entry/src/main/ets/core/storage/PrefsDomains.ets';
import { defaultAppSettings } from '../entry/src/main/ets/core/storage/PrefsStore.ets';
import {
  AVPLAYER_MAX_INPLACE_RESETS,
  AVPLAYER_MAX_POOL_REUSE_RESETS,
  evaluatePrematureCompletedState,
  PlaybackTransport,
  sanitizeStartupStartPosMs,
  shouldDropStartupSeekNearEnd,
  shouldIgnoreSuddenEofTimeJump,
  shouldRebuildAvPlayerAfterResets,
  shouldRecycleAvPlayerToPool
} from '../entry/src/main/ets/core/player/PlaybackTransport.ets';
import {
  computeAvSessionCommandMask,
  decideAvSessionInitType,
  decideBgTask9800005Recovery,
  decideForegroundReturn,
  isSameMediaMetadata,
  resolveAvSessionCoverUrl,
  resolveAvSessionSkipIntervalMs,
  shouldDowngradeSessionToAudio,
  shouldRebuildSessionForCast
} from '../entry/src/main/ets/core/player/SystemMediaBridge.ets';
import { decodeDanmakuSegmentChunked } from '../entry/src/main/ets/core/danmaku/DanmakuProto.ets';
import {
  formatSdrColorApplyToast,
  formatSdrColorFallbackToast,
  isVpeResolutionEligible,
  normalizeSdrFullColorMode,
  pureColorPlanEqual,
  resolvePureColorPlan,
  resolveScopedSdrColorMode,
  SDR_FULL_COLOR_AI_HDR,
  SDR_FULL_COLOR_GL_VIVID,
  SDR_FULL_COLOR_OFF,
  SDR_FULL_COLOR_VPE_BT2020,
  sdrFullColorShortLabel,
  sdrFullColorStatusHint
} from '../entry/src/main/ets/core/player/VideoColorRules.ets';
import {
  looksLikeAiSummaryJson,
  normalizeAiSummaryItem,
  parseAiSummaryPayload,
  repairMalformedJson,
  unescapeLooseJsonStr
} from '../entry/src/main/ets/core/api/AiSummaryParser.ets';
import {
  extractMessageContentAndReasoning,
  parseSummaryResponseBody,
  splitInlineThinkTags
} from '../entry/src/main/ets/core/api/AiClientApi.ets';
import {
  ASR_FALLBACK_413_LIMIT_BYTES,
  ASR_MAX_SOURCE_DOWNLOAD_BYTES,
  ASR_MAX_UPLOAD_BYTES_DEFAULT,
  ASR_MAX_UPLOAD_BYTES_OPENAI,
  ASR_TARGET_BITRATE_BPS,
  computeAsrDownloadTimeoutMs,
  computeAsrUploadTimeoutMs,
  computeEffectiveAsrDurationSec,
  decideAsrAudioCompression,
  estimateEffectiveAudioBitrateBps,
  formatAsrCompleteToast,
  formatAsrLimitMb,
  isRetryableAsrHttpStatus,
  resolveAsrMaxUploadBytes,
  resolveAsrSourceDownloadCapBytes,
  shouldAcceptTranscodedOutput
} from '../entry/src/main/ets/core/api/AsrAudioPolicy.ets';
import { isDolbyVisionCodec, isDolbyVisionQuality, isDolbyVisionTrack, isHdrCodec, isHdrQuality, isHdrTrack, BiliVideoApi, BiliCommentApi, canViewSubDialog, resolveCommentDialogId, formatBangumiDetailTitle, formatBangumiEpisodeTitle, isPureBangumiEpisodeNumber, resolveBangumiEpisodeUnit, resolveBangumiUnitByTypeLabel } from '../entry/src/main/ets/core/api/BiliVideoApi.ets';
import { asNum, asObj, asStr, parseDashTrack, signBiliAppParams } from '../entry/src/main/ets/core/api/BiliApiJson.ets';
import { BiliUserApi, BiliDynamicApi, BiliMessageApi, BiliFavoriteApi, BiliUpSpaceApi } from '../entry/src/main/ets/core/api/BiliUserApi.ets';
import {
  buildDynamicThumbTarget,
  collectFilteredDynamicPages,
  detectRawDynamicIsGoods,
  hasRichTextGoodsNode,
  mapDynamicThumbErrorMessage,
  shouldUseArchiveLikeForDynamic
} from '../entry/src/main/ets/core/api/BiliDynamicApi.ets';
import {
  extractCommentJumpMeta,
  hasCommercialUrlInText,
  isBiliSiteUrlOrId,
  isCommercialShortPath,
  isCommercialUrl
} from '../entry/src/main/ets/common/CommentLinkHelper.ets';
import { AiCommentGuard } from '../entry/src/main/ets/core/filter/AiCommentGuard.ets';
import {
  cloneDynamicItemWithStat,
  computeResolvedLikeCount,
  DYN_STAT_MAX_ENTRIES,
  DYN_STAT_MUTATION_GUARD_MS,
  DynamicStatRegistry,
  DynamicStatStore,
  isPartialOpusDynamic,
  isRelativeDynamicPubTime
} from '../entry/src/main/ets/feature/dynamic/DynamicStatStore.ets';
import {
  applyImportedFilterRulesToSettings,
  BACKUP_SCHEMA_V1,
  BACKUP_SCHEMA_VERSION,
  buildBackupExportFileName,
  buildCloudBackupBundleJson,
  buildFilterRulesBundleJson,
  FILTER_RULES_SCHEMA_V1,
  formatBackupExportTimeLabel,
  inspectCloudBackupJson,
  inspectFilterRulesJson,
  mergeBackupNumberLists,
  mergeBackupSettingsJsonPayload,
  mergeBackupStringLists,
  sanitizeBackupFontPath
} from '../entry/src/main/ets/core/storage/PrefsBackupHelper.ets';
import {
  extractDisplayFileNameFromUri,
  MAX_BACKUP_FILE_BYTES,
  sanitizeExportFileName
} from '../entry/src/main/ets/core/storage/SettingsBackupFileHelper.ets';
import {
  API_PATH_COLLECTED_LIST,
  API_PATH_FAV_SEASON_LIST,
  API_PATH_FOLDER_FAV,
  API_PATH_FOLDER_UNFAV,
  API_PATH_SEASON_FAV,
  API_PATH_SEASON_UNFAV,
  canSubscribeUgcSeason,
  canSubscribeUpCollection,
  COLLECTED_FOLDER_TYPE,
  COLLECTED_UGC_SEASON_TYPE,
  computeCollectedListHasMore,
  computeSeasonFavDisplayCount,
  computeSeasonVideosHasMore,
  decodeCollectedFavChange,
  decodeSeasonFavChange,
  encodeCollectedFavChange,
  encodeSeasonFavChange,
  filterAndOrderSeasonVideos,
  formatSeasonSubscribeLabel,
  isCollectedUgcSeasonType,
  isSeasonSubscribeIdempotentSuccess,
  mapSeasonSubscribeErrorMessage,
  parseSeasonFavFromRelation,
  SEASON_SUB_LOCAL_GUARD_MS,
  SeasonSubscribeCache,
  shouldShowPlayerSeasonCard
} from '../entry/src/main/ets/core/api/SeasonSubscribeHelper.ets';
import {
  buildWebSmsLoginForm,
  buildWebSmsSendForm,
  evaluateWebSmsLoginResponse,
  isFreshSessionCaptured,
  isSafePassportVerifyUrl,
  normalizeSmsCid,
  normalizeSmsCode,
  normalizeSmsTel,
  validateSmsPhone,
  WEB_SMS_LOGIN_PATH,
  WEB_SMS_SEND_PATH
} from '../entry/src/main/ets/core/api/BiliAuthApi.ets';
import { formatHttpCatchError, parseHttpJsonBody } from '../entry/src/main/ets/core/net/BiliHttp.ets';
import {
  computeDynamicFilterSignature,
  HomeFilterEngine,
  isLiveNotificationDynamic,
  isSoftAdText,
  matchAnyPattern,
  matchFilterPattern
} from '../entry/src/main/ets/core/filter/HomeFilterEngine.ets';
import { avToBv, bvToAv } from '../entry/src/main/ets/core/net/Md5.ets';
import { NetUtil } from '../entry/src/main/ets/core/net/NetUtil.ets';
import {
  DEFAULT_WEBDAV_FILE_NAME,
  DEFAULT_WEBDAV_REMOTE_DIR,
  fixJianguoyunDavPrefix,
  isWebDavMkcolDirectOkStatus,
  isWebDavPropfindOkStatus,
  mergeRestoredWebDavConfig,
  resolveWebDavPath,
  shouldProbeExistsAfterMkcolStatus
} from '../entry/src/main/ets/core/net/WebDavPathHelper.ets';
import { AvPlayerController, computeVideoRenderBox } from '../entry/src/main/ets/core/player/AvPlayerController.ets';
import { defaultHomeFilterConfig, PrefsStore } from '../entry/src/main/ets/core/storage/PrefsStore.ets';
import {
  buildPlayerPanelTabs,
  formatVideoScale,
  MAX_HEAVY_VIDEO_HISTORY_SNAPSHOTS,
  PlayerHistoryEntry,
  pruneVideoHistorySnapshots,
  resolveEffectiveDetailSnapshot,
  resolveEffectiveRelatedSnapshot,
  resolveHistoryScrollRestoreY,
  shouldPreservePendingRelatedOnSecondaryClear,
  shouldSkipRelatedFetchOnSecondaryLoad
} from '../entry/src/main/ets/feature/player/PlayerModels.ets';
import {
  BRIGHTNESS_HAPTIC_MAX,
  BRIGHTNESS_HAPTIC_MIN,
  BrightnessHapticTracker,
  normalizeSpeedLockHintMode,
  PlayerGestureHudModel,
  playerClassifyPanIntent,
  playerComputeBrightnessStep,
  playerComputeClampedVerticalStep,
  playerComputeLongPressSpeedStep,
  playerComputeLongPressVerticalArm,
  playerComputeZoomHudMetrics,
  playerEdgeMarginVp,
  playerEvalBrightnessHaptic,
  playerIsInEdgeDeadzone,
  playerResolveBrightnessHapticStep,
  playerResolveLongPressEndOutcome,
  SPEED_LOCK_PILL_AUTO_HIDE_MS,
  SpeedLockHintMode
} from '../entry/src/main/ets/feature/player/PlayerGestureEngine.ets';
import type { VideoCardItem, VideoDetailModel } from '../entry/src/main/ets/common/Types.ets';
import { Format } from '../entry/src/main/ets/common/Format.ets';
import { tokenizeRichText } from '../entry/src/main/ets/common/CommentLinkHelper.ets';
import { parseMarkdownInlines } from '../entry/src/main/ets/common/MarkdownText.ets';
import {
  playerComputeFlyerTransform,
  playerComputeSlideSeekDeltaMs,
  playerPickAsrAudioCandidates,
  playerPickAsrAudioUrls,
  playerPlanCommentTimestampJump
} from '../entry/src/main/ets/feature/player/PlayerPureHelpers.ets';
import {
  playerCanShowControlBarOrientSwitch,
  playerCanShowPortraitToLandscapePill,
  playerCanSwitchFsOrientation,
  playerComputePortraitFsLandscapeBtnTopY,
  playerCountBottomExtraPills,
  playerIsLandscapeVideo,
  playerResolveCenterFsSwipeIntent,
  playerResolveEffectivePortraitFs,
  playerShouldShowOrientBtnLabel,
  STORY_FS_RETURN_TTL_MS,
  storyComputeLandscapeFsBtnTopY,
  StoryFsReturnBridge,
  storyShouldShowLandscapeFsBtn
} from '../entry/src/main/ets/feature/player/PlayerFsOrientSwitchRules.ets';
import {
  DUAL_SPLIT_DEFAULT_RATIO,
  DUAL_SPLIT_DRAG_MIN_LEFT_VP,
  DUAL_SPLIT_DRAG_MIN_RIGHT_VP,
  geoActivePortraitStageHeight,
  geoBottomDualAreaHeight,
  geoBottomDualAreaTop,
  geoBottomDualBounds,
  geoBottomDualLeftWidth,
  geoBottomDualRightWidth,
  geoEffectiveStageH,
  geoEffectiveStageW,
  geoFormatSplitRatioText,
  geoFsClockFloatingCornerInsets,
  geoFsClockFloatingInsets,
  geoIsBottomDualColumnEligible,
  geoIsCompactPanelHeight,
  geoIsCompactSplitPanelRaw,
  geoIsLandscapeFullscreen,
  geoIsPortraitSplitLayout,
  geoIsShortCommentViewport,
  geoIsVideoCollapsedActive,
  geoIsWideSplitLayout,
  geoPortraitStageHeight,
  geoResolveBottomDualDragStep,
  geoResolveSplitDragStep,
  geoShouldUseCompactPanelTabs,
  geoShouldUseScrollableCommentSortBar,
  geoSinglePanelAvailWidth,
  geoSpeedHudTopPad,
  geoSplitStageBounds,
  geoSplitStageWidth,
  geoSplitSubReplySheetWidth,
  geoTopControlsBarPadTop,
  geoTopOverlaySafePad,
  geoZoomResetPillTopY,
  normalizeDualSplitRatio,
  normalizeWideSplitRatio,
  WIDE_SPLIT_DEFAULT_MAX_RIGHT_VP,
  WIDE_SPLIT_DEFAULT_MIN_RIGHT_VP,
  WIDE_SPLIT_DEFAULT_RATIO,
  WIDE_SPLIT_DRAG_MIN_LEFT_VP,
  WIDE_SPLIT_DRAG_MIN_RIGHT_VP
} from '../entry/src/main/ets/feature/player/PlayerLayoutGeometry.ets';
import {
  buildPlayerLayoutPreset,
  defaultPlayerControlLayout,
  detectPlayerLayoutPreset,
  isPlayerControlLayoutDefault,
  normalizePlayerControlLayout,
  playerLayoutSummaryText,
  resolveFsBottomPad,
  resolveFsBottomSidePad,
  resolveFsClockFloatEdgePad,
  resolveFsStatusPlacement,
  resolveFsTopSidePad,
  resolveLiveFsTopPad,
  resolveLockButtonVisibility,
  resolveOnlinePillPlacement,
  resolvePlayerControlSlots
} from '../entry/src/main/ets/feature/player/PlayerControlLayout.ets';
import {
  fsStatusItemCount,
  fsStatusNextMinuteDelayMs,
  fsStatusResolveFlags,
  fsStatusShouldRunTimer,
  fsStatusShowInlineInTopBar,
  PlayerFsStatusModel
} from '../entry/src/main/ets/feature/player/PlayerFsStatus.ets';
import {
  clearCommentHeaderScrollAccum,
  COMMENT_HEADER_HIDE_ACCUM_VP,
  COMMENT_HEADER_HIDE_FROM_TOP_VP,
  COMMENT_HEADER_SHOW_ACCUM_VP,
  COMMENT_HEADER_TOGGLE_COOLDOWN_MS,
  COMMENT_HEADER_TOP_RESET_VP,
  createCommentHeaderScrollState,
  panelHeaderSecondRow,
  panelHeaderSortModeOf,
  resetCommentHeaderScrollState,
  stepCommentHeaderScroll
} from '../entry/src/main/ets/feature/player/PlayerPanelHeader.ets';
import {
  playerBottomFabKind,
  playerBuildPanelTabDisplay,
  playerCommentTabCount,
  playerCommentTabLabel,
  playerEffectiveDualRightTab,
  liveShouldKeepScreenOn,
  playerPanelTabDisplayChanged,
  playerShouldBlockInfoPanelHitTest,
  playerShouldDisablePanelSwipe,
  playerShouldKeepScreenOn,
  playerShouldRejectPanelSwipeGesture,
  playerShouldShowDualSplitResizeHandle,
  playerShouldShowSplitResizeHandle,
  playerTabIndexOf
} from '../entry/src/main/ets/feature/player/PlayerWatchRules.ets';
import {
  PLAYER_AUDIO_QUICK_TARGET_IN_PLAYER,
  PLAYER_AUDIO_QUICK_TARGET_MUSIC_PAGE,
  normalizePlayerAudioQuickTarget,
  playerAudioHandoffOpenMusicDelayMs,
  playerAudioQuickTargetLabel,
  playerAudioQuickTargetShortLabel,
  playerBuildAudioHandoffQueue,
  playerCanHandoffToMusicPage,
  playerResolveInitialAudioOnlyMode,
  playerResolveQuickAudioAction,
  playerShouldAllowAutoFullscreenWithAudioOnly,
  playerShouldAllowAutoStoryWithAudioOnly,
  playerShouldShowQuickAudioBtn
} from '../entry/src/main/ets/feature/player/PlayerAudioModeRules.ets';
import {
  playerCanMountVolPanelNow,
  playerComputeFineGainForActualStep,
  playerComputeSteplessVolumeTarget,
  playerComputeVolumeDragSpan,
  playerResolveStreamVolumeAction,
  playerResolveVolPanelSyncDecision,
  playerShouldApplyFineGain,
  playerShouldKeepVolPanelWarm,
  PlayerVolumeState,
  VOL_EXTERNAL_SYNC_IDLE_MS
} from '../entry/src/main/ets/feature/player/PlayerVolumeRules.ets';
import {
  STORY_SPEED_HYSTERESIS_VP,
  STORY_SPEED_STEP_VP,
  storyFindSpeedIdx,
  storyLongPressStartSpeed,
  storyPanSeekCancelArmed,
  storyPanSeekDeltaMs,
  storyPanSeekTargetMs,
  storyShouldKeepScreenOn,
  storyTwoFingerHoldBroken
} from '../entry/src/main/ets/feature/story/StoryGestureRules.ets';
import {
  STORY_CURSOR_IDLE_RESET_MS,
  STORY_FEED_PREFETCH_WINDOW,
  STORY_HEARTBEAT_DEDUP_WINDOW_MS,
  STORY_HISTORY_MIN_WATCH_MS,
  STORY_PERIODIC_HEARTBEAT_INTERVAL_SEC,
  storyBuildLocalHistoryItem,
  storyDecideOnCompleted,
  storyDeduplicateInitialItems,
  storyNeedsPreloadAfterAppend,
  storyNormalizeVideoKey,
  storyPickFreshItems,
  storyResolveHistoryReport,
  storySelectStaleFallback,
  storyShouldDrainDeferredLoadMore,
  storyShouldReleaseEntryAnchor,
  storyShouldResetCursorSession,
  storyShouldRetryOnAllDuplicates,
  storyShouldRetryOnEmptyResponse,
  storyShouldTopUpFeed,
  storyShouldTriggerPeriodicHeartbeat
} from '../entry/src/main/ets/feature/story/StoryFeedRules.ets';
import {
  HISTORY_DELETE_GUARD_MS,
  HISTORY_LOCAL_MERGE_WINDOW_SEC,
  historyEffectiveWatchTs,
  historyItemKey,
  mergeCloudHistoryWithRecentLocal,
  resolveHistoryEmptyGuide
} from '../entry/src/main/ets/feature/mine/HistoryHelpers.ets';
import { STORY_SPEEDS } from '../entry/src/main/ets/feature/story/StorySlideAndHelpers.ets';
import {
  StoryCommentSheetController,
  storyFormatCommentHeaderTitle,
  storyMergeUniqueComments,
  storyShouldReloadCommentsOnFilterChange
} from '../entry/src/main/ets/feature/story/StoryCommentSheet.ets';
import {
  STORY_COMMENT_DETENT_HALF,
  STORY_COMMENT_HALF_RATIO,
  StoryCommentSheetHostState,
  storyComputeCommentStagePose,
  storyComputeSubReplyLayerStyle,
  storySheetBodyStartOffsetVp,
  storySheetBodyStartOpacity
} from '../entry/src/main/ets/feature/story/StoryCommentMotion.ets';
import {
  computeStoryCommentSortDragProgress,
  computeStorySortPillRect,
  isStoryCommentSwipeClickBlocked,
  resolveStoryCommentDragPrefetchSort,
  shouldAcceptStoryCommentSortTarget,
  shouldRejectStoryCommentSortSwipe,
  shouldStorySortPaneLazyLoad,
  STORY_CMT_SWIPE_CLICK_GUARD_MS,
  STORY_CMT_SWIPE_DIR_RATIO,
  STORY_CMT_SWIPE_EDGE_GUARD_VP,
  STORY_CMT_SWIPE_PREFETCH_THRESHOLD_VP,
  STORY_COMMENT_SORT_HOT,
  STORY_COMMENT_SORT_MODES,
  STORY_COMMENT_SORT_TIME,
  storyIndexToSortMode,
  storyNormalizeCommentSortMode,
  storySortModeToIndex,
  storyVisualSortMode
} from '../entry/src/main/ets/feature/story/StoryCommentSortSwipe.ets';
import {
  STORY_HERO_MODE_CARD,
  STORY_HERO_MODE_NONE,
  STORY_HERO_MODE_ORB,
  StoryHeroFlyModel,
  storyCanHeroPopToCard,
  storyComputeCardFlyerPlan,
  storyComputeHeroStageRect,
  storyComputeSlideShiftUp,
  storyResolveHeroEntryMatchKey
} from '../entry/src/main/ets/feature/story/StoryHeroTransition.ets';
import {
  pushFreshPlayerRoute,
  replaceFreshStoryRoute
} from '../entry/src/main/ets/common/NavRouteHelper.ets';
import {
  danmakuEffectiveArea,
  danmakuIsLiveMessageBlocked,
  danmakuPrefsEqual,
  danmakuPrefsFromSettings,
  danmakuWithBlockedHash,
  danmakuWithBlockedWord,
  danmakuWritePrefsToSettings
} from '../entry/src/main/ets/core/danmaku/DanmakuPrefsModel.ets';
import { shouldDeferBackgroundViewport } from '../entry/src/main/ets/common/Adaptive.ets';
import { buildStableSeasonCarouselItems } from '../entry/src/main/ets/feature/player/PlayerIntroTab.ets';
import {
  makePipSessionKey,
  PIP_SESSION_SNAPSHOT_TTL_MS,
  PIP_SESSION_VOLATILE_REFRESH_MS,
  PlayerPipSessionStore,
  resolvePipSubtitleRestore,
  shouldApplyAutoSubtitleOnMeta,
  shouldParallelizeAdoptedDetailLoad,
  shouldRefreshLivePipMeta,
  shouldRefreshPipVolatileMeta
} from '../entry/src/main/ets/feature/player/PlayerPipSessionStore.ets';
import {
  DOUBLE_BACK_EXIT_TOAST_TEXT,
  DOUBLE_BACK_EXIT_WINDOW_MS,
  EXIT_CONFIRM_DIALOG,
  EXIT_CONFIRM_DIRECT,
  EXIT_CONFIRM_DOUBLE_BACK,
  evaluateRootBackExit,
  exitConfirmModeShortLabel,
  exitConfirmModeSubtitle,
  exitConfirmModeToastFeedback,
  normalizeExitConfirmMode
} from '../entry/src/main/ets/common/ExitConfirmPolicy.ets';
import { matchSettingsSearchRank, SETTINGS_SEARCH_INDEX } from '../entry/src/main/ets/feature/settings/SettingsRegistry.ets';
import {
  ALL_MINE_MODULES,
  DEFAULT_MINE_MODULES,
  formatMineHistoryDurationBadge,
  isLegacyDefaultMineModules,
  LEGACY_DEFAULT_MINE_MODULES,
  migrateMineModulesForHistoryDefault,
  migrateSimpleMineIdsForHistoryModule,
  MINE_HISTORY_PREVIEW_LIMIT,
  MINE_MODULE_BANGUMI,
  MINE_MODULE_FAVORITES,
  MINE_MODULE_HISTORY,
  MINE_MODULE_OFFLINE,
  MINE_MODULE_WATCH_LATER,
  mineHistoryBangumiTag,
  mineHistoryCardHasMoreActions,
  mineHistoryCardStableKey,
  mineHistoryLiveBadgeText,
  mineHistoryProgressRatio,
  mineModuleSimpleGateId,
  mineModuleTitle,
  moveMineModule,
  normalizeMineModules,
  orderedMineModuleIds,
  resolveVisibleMineModules,
  simpleMineIdToModuleId,
  toggleMineModule
} from '../entry/src/main/ets/feature/mine/MineModulesConfig.ets';
import {
  ALL_MINE_SHORTCUTS,
  chunkMineShortcutRows,
  DEFAULT_MINE_SHORTCUTS,
  formatMineShortcutCountDisplay,
  MINE_SHORTCUT_AI,
  MINE_SHORTCUT_BANGUMI,
  MINE_SHORTCUT_FAVORITES,
  MINE_SHORTCUT_FOLLOWING,
  MINE_SHORTCUT_HISTORY,
  MINE_SHORTCUT_MESSAGES,
  MINE_SHORTCUT_NOTES,
  MINE_SHORTCUT_OFFLINE,
  MINE_SHORTCUT_WATCH_LATER,
  mineShortcutShowCount,
  moveMineShortcut,
  normalizeMineShortcuts,
  orderedMineShortcutIds,
  resolveMineShortcutColumns,
  resolveVisibleMineShortcuts,
  simpleMineIdToShortcutId,
  sumFavoriteMediaCounts,
  toggleMineShortcut
} from '../entry/src/main/ets/feature/mine/MineShortcutsConfig.ets';
import { LivePanelDataStore, PlayerPanelDataStore } from '../entry/src/main/ets/feature/player/PlayerPanelDataStore.ets';
import {
  computePlayerPanelMetrics,
  playerPanelMetricsEqual
} from '../entry/src/main/ets/feature/player/PlayerLayoutGeometry.ets';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
import {
  computeFollowNeighborOffsetX,
  computeFollowNeighborTopY,
  computeFollowPreviewItemLimit,
  dampedSwipeCommitThresholdVp,
  directSwipeCommitThresholdVp,
  DYN_SWIPE_DAMPED,
  DYN_SWIPE_DIRECT,
  DYN_SWIPE_FOLLOW,
  dynamicSwipeModeShortLabel,
  dynamicSwipeModeSubtitle,
  dynamicSwipeModeToastFeedback,
  evaluateDynamicSwipeDrag,
  evaluateDynamicSwipeRelease,
  followSwipeCommitThresholdVp,
  normalizeDynamicSwipeMode,
  resolveDynamicSwipeTarget,
  resolveFollowPageStrideVp
} from '../entry/src/main/ets/feature/dynamic/DynamicSwipePolicy.ets';
import {
  ACTION_BAR_COIN,
  ACTION_BAR_FAV,
  ACTION_BAR_LIKE,
  ACTION_BAR_SHARE,
  ACTION_BAR_TRIPLE,
  ACTION_BAR_WATCH_LATER,
  ALL_PLAYER_ACTION_BAR_ITEMS,
  DEFAULT_PLAYER_ACTION_BAR_ITEMS,
  buildPlayerActionBarPreset,
  defaultPlayerActionBarConfig,
  detectPlayerActionBarPreset,
  movePlayerActionBarItem,
  normalizePlayerActionBarConfig,
  orderedPlayerActionBarItemIds,
  playerActionBarConfigSignature,
  playerActionBarSummaryText,
  resolvePlayerActionBarLayout,
  togglePlayerActionBarItem
} from '../entry/src/main/ets/feature/player/PlayerActionBarConfig.ets';
import {
  ACCOUNT_BLACKLIST_LOCAL_GUARD_MS,
  AccountBlacklistCache,
  canModifyAccountBlacklist,
  decodeBlacklistChange,
  encodeBlacklistChange,
  isAccountBlacklistedAttribute,
  isAccountBlacklistIdempotentSuccess,
  isRelationRiskControlError,
  mapRelationErrorMessage,
  mergeAccountBlacklistToLocalEntries,
  normalizeAccountBlockSyncMode,
  RELATION_ATTR_BLACKLIST,
  resolveRemoteBlockSyncOutcome,
  resolveRemoteUnblockOutcome
} from '../entry/src/main/ets/core/api/AccountBlacklistHelper.ets';
import {
  normalizeSubtitleBtnMode,
  normalizeSubtitleBtnTapMode,
  playerPickChineseTrackIndex,
  playerPickPreferredSubtitleTrack,
  playerResolveSubtitleBtnAction,
  playerResolveSubtitleExternalSync,
  playerResolveSubtitleGlobalPersistence,
  playerShouldOverflowPortraitTopSubtitle,
  playerShouldShowSubtitleCtrlBtn,
  playerShouldShowSubtitlePillInTopBar,
  playerSubtitleCtrlBtnLabel,
  subtitleCtrlBtnModeLabel,
  subtitleCtrlBtnModeShortLabel,
  subtitleCtrlBtnTapModeLabel,
  subtitleCtrlBtnTapModeShortLabel
} from '../entry/src/main/ets/feature/player/PlayerSubtitleRules.ets';

import {
  StoryActionCountStore,
  storyAdjustActionCount,
  storyBuildActionAccessibility,
  storyFavCountDelta,
  storyFormatActionLabel,
  storyHasPendingActionMeta,
  storyLikeCountDelta,
  storyMergeDetailCount,
  storyNormalizeCount,
  storyResolveActionCount,
  storyResolveCommentSheetTotal
} from '../entry/src/main/ets/feature/story/StoryActionCountRules.ets';
import {
  StorySubtitleCache,
  storyComputeSubtitlePlacement,
  storyResolveSubtitleBtnAction,
  storyShouldShowTopSubtitlePill,
  storySubtitleStatusText,
  storyTopBarFitsSubtitlePill,
  storyTopSubtitlePillLabel
} from '../entry/src/main/ets/feature/story/StorySubtitleRules.ets';
import {
  FAV_SWIPE_CLICK_GUARD_MS,
  FAV_SWIPE_DIR_RATIO,
  FAV_SWIPE_EDGE_GUARD_VP,
  FAV_TAB_IDS,
  computeFavDragProgress,
  isFavSwipeClickBlocked,
  resolveFavTabId,
  resolveFavTabIndex,
  shouldAcceptFavSwiperTarget,
  shouldRejectFavSwipePan,
  shouldUseFastFavTabAnimation
} from '../entry/src/main/ets/feature/mine/FavoritesTabSwipeHelper.ets';
import {
  addSearchHistoryItem,
  computeSearchHistoryTextMaxWidth,
  normalizeSearchHistoryList,
  parseSearchHistoryJson,
  removeSearchHistoryItem,
  resolveHistoryEditModeAfterMutation,
  SEARCH_HISTORY_MAX_ITEMS,
  shouldSuppressHistoryTapAfterLongPress,
  updateSearchHistoryItem
} from '../entry/src/main/ets/feature/search/SearchHistoryHelpers.ets';
import { computeSegmentScrollTarget } from '../entry/src/main/ets/common/SlidingSegmentHelpers.ets';
import {
  playerClampSliderValueMs,
  resolveDeferredTimeSyncMs,
  shouldAcceptPlayerSliderCommit,
  shouldAcceptSimpleSliderEnd
} from '../entry/src/main/ets/feature/player/PlayerSliderClockRules.ets';
import {
  buildPlayerSeasonCompactViewModel,
  formatPlayerSeasonPreviewToggleLabel,
  formatPlayerSeasonProgressText,
  resolvePlayerSeasonBadgeText,
  resolvePlayerSeasonCardMode,
  resolvePlayerSeasonCompactRowAction,
  resolvePlayerSeasonCompactTrailing,
  resolvePlayerSeasonDisplayTitle,
  shouldBuildSeasonCarouselItems
} from '../entry/src/main/ets/feature/player/PlayerSeasonCardHelpers.ets';

const REPO_ROOT = path.resolve(__dirname, '..');

function makeVideoCard(overrides: Record<string, unknown> = {}): any {
  return {
    bvid: 'BV1xx411c7mD',
    aid: 10001,
    cid: 20001,
    title: 'HarmonyOS NEXT 原生开发实录',
    cover: 'https://i0.hdslb.com/bfs/archive/test.jpg',
    duration: 360,
    durationText: '06:00',
    viewCount: 50000,
    danmakuCount: 300,
    likeCount: 3500,
    ownerName: '测试UP主',
    ownerMid: 123456,
    ownerFace: '',
    pubdate: Math.floor(Date.now() / 1000) - 3600,
    pubText: '1小时前',
    tname: '数码',
    rcmdReason: '',
    badgeText: '',
    isChargeOnly: false,
    isLive: false,
    ...overrides
  };
}

function makeTrack(id: number, codecs: string, width: number = 3840, height: number = 2160): any {
  return {
    id,
    label: String(id),
    baseUrl: `https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/test_${id}.m4s`,
    backupUrls: [],
    bandwidth: id * 100000,
    mimeType: 'video/mp4',
    codecs,
    width,
    height,
    frameRate: '60.0',
    initRange: '0-999',
    indexRange: '1000-1999'
  };
}

describe('1. HomeFilterEngine video/ad/UP filtering invariants', () => {
  it('matches plain case-insensitive substrings and /regex/flags with graceful fallback', () => {
    assert.equal(matchFilterPattern('今日恰饭商单评测', '恰饭'), true);
    assert.equal(matchFilterPattern('今日广告推广', 'AD'), false);
    assert.equal(matchFilterPattern('【拼多多】百亿补贴真香', '/(拼多多|百亿补贴)/'), true);
    assert.equal(matchFilterPattern('broken [regex test', '/[unclosed/'), false);
    assert.equal(matchAnyPattern('限时领券立减', ['无关词', '/领券|返利/']), true);
  });

  it('always blocks blacklisted UP mids and UP names even when global filter switch is disabled', () => {
    PrefsStore.dislikedVideoCount = () => 0;
    PrefsStore.loadFollowedMids = () => [];
    const cfg = defaultHomeFilterConfig();
    cfg.enabled = false;
    cfg.blockedUps = [
      { mid: 999001, name: '黑名单数字UP', addedAt: 1 },
      { mid: 0, name: '营销号工作室', addedAt: 1 }
    ];
    const items = [
      makeVideoCard({ bvid: 'BV1a', ownerMid: 999001, ownerName: '改名也拦' }),
      makeVideoCard({ bvid: 'BV1b', ownerMid: 888002, ownerName: '某某营销号工作室出品' }),
      makeVideoCard({ bvid: 'BV1c', ownerMid: 777003, ownerName: '正常技术UP' })
    ];
    const out = HomeFilterEngine.filterVideos(items, cfg, [666004], [], 'rcmd');
    assert.deepEqual(
      out.map((v: any) => v.bvid),
      ['BV1c']
    );
  });

  it('blocks charge-only videos and regex ad keywords while exempting whitelisted or followed UPs', () => {
    PrefsStore.dislikedVideoCount = () => 0;
    PrefsStore.loadFollowedMids = () => [555111];
    const cfg = HomeFilterEngine.applyTierPreset(defaultHomeFilterConfig(), 'strict'); // >=10000 views, >=4% like rate
    cfg.enabled = true;
    cfg.blockChargeOnly = true;
    cfg.exemptFollowedUps = true;
    cfg.blockedKeywords = ['恰饭', '/(广告|推广|商单)/i'];
    cfg.whitelistUps = [{ mid: 444222, name: '白名单UP', addedAt: 1 }];

    const items = [
      makeVideoCard({ bvid: 'BV1_charge', isChargeOnly: true, title: '充电专属幕后' }),
      makeVideoCard({ bvid: 'BV1_badge_charge', badgeText: '充电专属', title: '普通标题' }),
      makeVideoCard({ bvid: 'BV1_ad', title: '本集含商单推广体验' }),
      makeVideoCard({ bvid: 'BV1_low_views', viewCount: 300, likeCount: 50, title: '低播放测试' }),
      // Followed UP should survive even with keyword + low views when exemptFollowedUps is true
      makeVideoCard({ bvid: 'BV1_followed', ownerMid: 555111, viewCount: 100, likeCount: 2, title: '关注UP的商单日常' }),
      // Whitelisted UP should also survive
      makeVideoCard({ bvid: 'BV1_whitelist', ownerMid: 444222, viewCount: 50, likeCount: 1, title: '白名单恰饭说明' }),
      makeVideoCard({ bvid: 'BV1_clean', viewCount: 50000, likeCount: 3000, title: '鸿蒙渲染管线深度解析' })
    ];

    const out = HomeFilterEngine.filterVideos(items, cfg, [], [], 'rcmd');
    assert.deepEqual(
      out.map((v: any) => v.bvid),
      ['BV1_followed', 'BV1_whitelist', 'BV1_clean']
    );
  });
});

describe('2. BiliLinkParser & module.json5 deep-link invariants', () => {
  it('round-trips BV <-> av IDs and parses video/bangumi/shortlink/h5awaken URLs', () => {
    const bvid = avToBv(170001);
    assert.ok(bvid.startsWith('BV1'));
    assert.equal(bvToAv(bvid), 170001);

    const directNum = parseBiliLink('bilibili://video/170001?page=2&t=1m30s');
    assert.ok(directNum);
    assert.equal(directNum.kind, 'video');
    assert.equal(directNum.aid, 170001);
    assert.equal(directNum.bvid, bvid);
    assert.equal(directNum.startMs, 90000);

    const wrappedUrl = encodeURIComponent(
      encodeURIComponent(`https://www.bilibili.com/video/${bvid}?p=3&t=45`)
    );
    const awakened = parseBiliLink(`bilibili://main/h5awaken?url=${wrappedUrl}`);
    assert.ok(awakened);
    assert.equal(awakened.kind, 'video');
    assert.equal(awakened.bvid, bvid);
    assert.equal(awakened.startMs, 45000);

    const shortLink = parseBiliLink('【分享视频】 https://b23.tv/AbCd123 快来看看');
    assert.ok(shortLink);
    assert.equal(shortLink.kind, 'shortlink');
    assert.equal(shortLink.shortUrl, 'https://b23.tv/AbCd123');
    assert.equal(isShortLinkHostUrl('https://acg.tv/xyz99'), true);

    const fromWant = extractIncomingUriFromWant({
      parameters: {
        nested: { jump: `https://m.bilibili.com/bangumi/play/ep123456` }
      }
    } as any);
    assert.equal(fromWant, 'https://m.bilibili.com/bangumi/play/ep123456');
    const bgm = parseBiliLink(fromWant);
    assert.ok(bgm);
    assert.equal(bgm.kind, 'bangumi');
    assert.equal(bgm.epId, 123456);
  });

  it('parses WeChat/QQ bridge links (d.bilibili.com, bili_ref, preUrl, android_schema, .html, multi-URL rich text, bare b23.tv) and ShareKit records (#354)', () => {
    const bvid = avToBv(170001);

    // 1. WeChat/QQ HarmonyOS H5 fallback bridge d.bilibili.com/download_app.html
    const dBili = parseBiliLink(
      'https://d.bilibili.com/download_app.html?download_url=store%3A%2F%2Fappgallery.huawei.com%2Fapp%2Fdetail%3Fid%3Dyylx.danmaku.bili&schema=bilibili%3A%2F%2Fvideo%2F170001%3Fp%3D2&bili_ref=bilibili%3A%2F%2Fvideo%2F170001%3Fp%3D2'
    );
    assert.ok(dBili);
    assert.equal(dBili.kind, 'video');
    assert.equal(dBili.aid, 170001);
    assert.equal(dBili.bvid, bvid);
    assert.equal(dBili.pageIndex, 2);

    // 2. d.bilibili.com with preUrl only (no schema)
    const preUrlLink = parseBiliLink(
      `https://d.bilibili.com/download_app.html?preUrl=${encodeURIComponent(`https://www.bilibili.com/video/av170001.html?t=15`)}`
    );
    assert.ok(preUrlLink);
    assert.equal(preUrlLink.kind, 'video');
    assert.equal(preUrlLink.aid, 170001);
    assert.equal(preUrlLink.startMs, 15000);

    // 3. QQ/WeChat YingYongBao wrapper with android_schema
    const yyb = parseBiliLink(
      'https://a.app.qq.com/o/simple.jsp?pkgname=tv.danmaku.bili&ckey=CK1385399615180&android_schema=bilibili%3A%2F%2Fvideo%2F170001'
    );
    assert.ok(yyb);
    assert.equal(yyb.kind, 'video');
    assert.equal(yyb.aid, 170001);

    // 4. Bilibili H5 .html suffix URLs (av/ep/ss/cv)
    const avHtml = parseBiliLink('https://m.bilibili.com/video/av170001.html?share_source=weixin');
    assert.ok(avHtml);
    assert.equal(avHtml.kind, 'video');
    assert.equal(avHtml.bvid, bvid);

    const epHtml = parseBiliLink('https://m.bilibili.com/bangumi/play/ep123456.html');
    assert.ok(epHtml);
    assert.equal(epHtml.kind, 'bangumi');
    assert.equal(epHtml.epId, 123456);

    const cvHtml = parseBiliLink('https://www.bilibili.com/read/cv98765.html');
    assert.ok(cvHtml);
    assert.equal(cvHtml.kind, 'article');
    assert.equal(cvHtml.articleId, '98765');

    // 5. tab3 nested mall.bilibili.com redirect wrapper
    const tab3Inner = encodeURIComponent('bilibili://video/170001');
    const tab3Outer = encodeURIComponent(`https://mall.bilibili.com/page-redirect/tab3-video-detail.html?url=${tab3Inner}`);
    const tab3 = parseBiliLink(`bilibili://mall/web?msource=h5&url=${tab3Outer}`);
    assert.ok(tab3);
    assert.equal(tab3.kind, 'video');
    assert.equal(tab3.aid, 170001);

    // 6. Multi-URL WeChat/QQ rich text (non-Bili image URL before b23.tv) & bare shortlink
    const multiUrl = parseBiliLink('封面 https://i0.hdslb.com/bfs/archive/abc.jpg 分享链接 https://b23.tv/WeChat99 快来看看');
    assert.ok(multiUrl);
    assert.equal(multiUrl.kind, 'shortlink');
    assert.equal(multiUrl.shortUrl, 'https://b23.tv/WeChat99');

    const leadingNonBiliUrl = parseBiliLink('https://res.wx.qq.com/icon.png https://www.bilibili.com/video/' + bvid);
    assert.ok(leadingNonBiliUrl);
    assert.equal(leadingNonBiliUrl.kind, 'video');
    assert.equal(leadingNonBiliUrl.bvid, bvid);

    const bareShort = parseBiliLink('【推荐视频】 b23.tv/Bare777 很好看');
    assert.ok(bareShort);
    assert.equal(bareShort.kind, 'shortlink');
    assert.equal(bareShort.shortUrl, 'https://b23.tv/Bare777');

    // 7. medialist / list / festival video links
    const medialist = parseBiliLink('https://www.bilibili.com/medialist/play/ml12345?business=space&oid=170001&otype=2');
    assert.ok(medialist);
    assert.equal(medialist.kind, 'video');
    assert.equal(medialist.aid, 170001);

    // 8. extractIncomingUriFromWant must NOT let non-Bili want.uri shadow valid parameters (or arrays)
    const fromThumbAndParam = extractIncomingUriFromWant({
      action: 'ohos.want.action.sendData',
      uri: 'file://media/thumb.jpg',
      parameters: {
        stream: ['file://media/thumb.jpg', 'https://b23.tv/FromShareArr']
      }
    } as any);
    assert.equal(fromThumbAndParam, 'https://b23.tv/FromShareArr');

    // 9. ShareKit SharedRecord extraction including extraData
    const fromRecords = extractBiliUriFromShareRecords([
      { content: '普通标题', uri: 'file://thumb.png', extraData: { jump: 'https://d.bilibili.com/download_app.html?bili_ref=bilibili%3A%2F%2Fvideo%2F170001' } }
    ]);
    assert.ok(fromRecords.includes('d.bilibili.com'));
    assert.equal(parseBiliLink(fromRecords)?.aid, 170001);

    // 10. HTML redirect fallback (meta refresh & canonical)
    assert.equal(
      extractRedirectUrlFromHtml('<meta http-equiv="refresh" content="0;url=https://www.bilibili.com/video/' + bvid + '">', 'https://b23.tv/x'),
      'https://www.bilibili.com/video/' + bvid
    );
    assert.equal(
      extractRedirectUrlFromHtml('<link rel="canonical" href="https://m.bilibili.com/video/' + bvid + '">', 'https://b23.tv/x'),
      'https://m.bilibili.com/video/' + bvid
    );
  });

  it('guards module.json5 bundle/UIMaterial/skills invariants (zero leading/trailing slash in pathStartWith, WeChat/QQ hosts, sendData fallback)', () => {
    const appJson = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, 'AppScope', 'app.json5'), 'utf-8'));
    assert.equal(appJson.app.bundleName, 'com.balabala.app');

    const modRaw = fs.readFileSync(path.join(REPO_ROOT, 'entry', 'src', 'main', 'module.json5'), 'utf-8');
    const modJson = JSON.parse(modRaw);
    const metas = modJson.module.metadata ?? [];
    const uiMat = metas.find((m: any) => m.name === 'ohos.arkui.UIMaterial.state');
    assert.ok(uiMat && uiMat.value === 'enable', 'module.json5 must keep ohos.arkui.UIMaterial.state=enable');

    const allUris: any[] = [];
    let sendSkill: any = null;
    for (const ab of modJson.module.abilities ?? []) {
      for (const sk of ab.skills ?? []) {
        if ((sk.actions ?? []).includes('ohos.want.action.sendData')) {
          sendSkill = sk;
        }
        for (const u of sk.uris ?? []) {
          allUris.push(u);
          for (const field of ['path', 'pathStartWith', 'pathRegex']) {
            if (typeof u[field] === 'string' && u[field].length > 0) {
              assert.equal(
                u[field].startsWith('/'),
                false,
                `module.json5 skills uri ${field}="${u[field]}" must NOT start with leading '/'`
              );
              assert.equal(
                u[field].endsWith('/'),
                false,
                `module.json5 skills uri ${field}="${u[field]}" must NOT end with trailing '/'`
              );
            }
          }
        }
      }
    }

    // Critical WeChat/QQ Bilibili wake-up & share domains must be registered
    assert.ok(allUris.some((u: any) => u.scheme === 'bilibili'), 'must register bilibili:// scheme');
    assert.ok(allUris.some((u: any) => u.scheme === 'https' && u.host === 'd.bilibili.com'), 'must register https://d.bilibili.com wake-up bridge');
    assert.ok(allUris.some((u: any) => u.scheme === 'https' && u.host === 'b23.tv'), 'must register https://b23.tv');
    assert.ok(allUris.some((u: any) => u.scheme === 'https' && u.host === 'm.bilibili.com' && u.pathStartWith === 's/video'), 'must register m.bilibili.com/s/video');
    assert.ok(allUris.some((u: any) => u.scheme === 'https' && u.host === 'www.bilibili.com' && u.pathStartWith === 'list'), 'must register www.bilibili.com/list');
    assert.ok(allUris.some((u: any) => u.scheme === 'https' && u.host === 'mall.bilibili.com' && u.pathStartWith === 'page-redirect/tab3-'), 'must register mall.bilibili.com tab3 redirect');

    assert.ok(sendSkill, 'must keep ohos.want.action.sendData skill');
    const sendUtds = (sendSkill.uris ?? []).map((u: any) => u.utd);
    for (const reqUtd of ['general.hyperlink', 'general.plain-text', 'general.text', 'general.html']) {
      assert.ok(sendUtds.includes(reqUtd), `sendData must declare UTD ${reqUtd}`);
    }
    for (const su of sendSkill.uris ?? []) {
      assert.ok((su.maxFileSupported ?? 0) >= 5, `sendData ${su.utd} maxFileSupported must allow multi-record shares`);
    }

    // Contract check: EntryAbility, SearchPage, BiliLinkNavigator, MessagesPage sibling unification
    const entryAbilitySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry', 'src', 'main', 'ets', 'entryability', 'EntryAbility.ets'), 'utf-8');
    assert.ok(entryAbilitySrc.includes('const handled: boolean = this.processIncomingUri'), 'EntryAbility must check processIncomingUri return value before returning');
    assert.ok(entryAbilitySrc.includes('extractBiliUriFromShareRecords'), 'EntryAbility must use extractBiliUriFromShareRecords for ShareKit records');
    const searchSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry', 'src', 'main', 'ets', 'feature', 'search', 'SearchPage.ets'), 'utf-8');
    assert.ok(searchSrc.includes('parseBiliLink(clean)'), 'SearchPage sibling entry point must unify with parseBiliLink');
    const navSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry', 'src', 'main', 'ets', 'common', 'BiliLinkNavigator.ets'), 'utf-8');
    assert.ok(navSrc.includes('chainedResolved'), 'BiliLinkNavigator must support chained shortlink resolution');
    const msgSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry', 'src', 'main', 'ets', 'feature', 'mine', 'MessagesPage.ets'), 'utf-8');
    assert.ok(msgSrc.includes('isShortLinkHostUrl(rawUri)'), 'MessagesPage must unify shortlink detection via isShortLinkHostUrl');
  });
});

describe('3. DockConfig v2 migration & anti-deadlock invariants', () => {
  it('prevents primary-tab deadlock and caps spacers/orbs/top items', () => {
    const emptyAttempt = normalizeDockLayoutV2([], ['spacer', 'spacer'], [], 'icon_text', 'center');
    assert.ok(
      emptyAttempt.capsuleItems.includes('home') || emptyAttempt.bottomSlots.some((s: string) => s.includes('home')),
      'Removing all primary tabs must auto-restore at least one primary tab (home)'
    );

    const noisy = normalizeDockLayoutV2(
      ['home', 'dynamic', 'listen', 'mine', 'fav', 'history', 'cache', 'watch_later'],
      ['capsule', 'spacer:1', 'spacer:2', 'orb:search', 'spacer:3', 'spacer:4', 'orb:home'],
      ['story', 'message', 'settings', 'bangumi'],
      'icon_only',
      'split'
    );
    assert.ok(noisy.capsuleItems.length <= DOCK_MAX_CAPSULE_ITEMS);
    assert.ok(noisy.topItems.length <= DOCK_MAX_TOP_ITEMS);
    const spacerCnt = noisy.bottomSlots.filter((s: string) => s.startsWith('spacer')).length;
    assert.ok(spacerCnt <= DOCK_MAX_SPACERS);
    // Adjacent spacers must be collapsed and duplicate orb:home (already in capsule) dropped
    assert.equal(noisy.bottomSlots.includes('orb:home'), false);
    for (let i = 1; i < noisy.bottomSlots.length; i++) {
      assert.equal(
        noisy.bottomSlots[i].startsWith('spacer') && noisy.bottomSlots[i - 1].startsWith('spacer'),
        false,
        'Adjacent spacers must be merged'
      );
    }

    const migrated = migrateLegacyDockToV2(['home', 'dynamic', 'mine'], ['capsule', 'story', 'search'], 'both', 'dock_orb', 'center');
    assert.ok(migrated.bottomSlots.includes('capsule'));
    assert.ok(migrated.bottomSlots.includes('orb:story'));
    assert.ok(migrated.bottomSlots.includes('orb:search'));
    assert.ok(migrated.topItems.includes('search'));
  });
});

describe('4. AvPlayerController Dolby Vision -> HDR10/Vivid -> 4K SDR & render box invariants', () => {
  it('enforces 126 (Dolby Vision) -> 125 (HDR Vivid/HDR10) -> 120 (4K SDR) downgrade priority', () => {
    assert.equal(isDolbyVisionQuality(126), true);
    assert.equal(isDolbyVisionQuality(125), false);
    assert.equal(isHdrQuality(125), true);
    assert.equal(isDolbyVisionCodec('dvh1.05.06'), true);
    assert.equal(isHdrCodec('hev1.2.4.L153.B0'), true);

    const tracksFull = [
      makeTrack(126, 'dvh1.05.06'),
      makeTrack(125, 'hev1.2.4.L153.B0'),
      makeTrack(120, 'hev1.1.6.L150.90'),
      makeTrack(80, 'avc1.640028', 1920, 1080)
    ];

    // Case A: Display supports HDR (Vivid/HDR10) but NOT Dolby Vision -> 126 MUST downgrade to 125 (NEVER skip 125 to 120!)
    SafeArea.isDisplayDolbyVisionSupported = () => false;
    SafeArea.isDisplayHdrSupported = () => true;
    const ctrl = Object.create(AvPlayerController.prototype);
    const pickedHdr = ctrl.pickBestVideoTrack(tracksFull, 126, 'auto', false, true, false);
    assert.equal(pickedHdr.id, 125, 'Dolby Vision 126 on HDR screen must downgrade to 125 HDR first');
    assert.equal(isDolbyVisionTrack(pickedHdr), false);
    assert.equal(isHdrTrack(pickedHdr), true);

    // Case B: Stream has NO 125 track ([126, 120, 80]) -> 126 naturally falls through to 120 4K SDR
    const tracksNo125 = [
      makeTrack(126, 'dvh1.05.06'),
      makeTrack(120, 'hev1.1.6.L150.90'),
      makeTrack(80, 'avc1.640028', 1920, 1080)
    ];
    const pickedFallback120 = ctrl.pickBestVideoTrack(tracksNo125, 126, 'auto', false, true, false);
    assert.equal(pickedFallback120.id, 120);

    // Case C: Display does NOT support HDR or user turned off HDR -> 126 downgrades to 120 SDR (skipping 125 HDR)
    SafeArea.isDisplayHdrSupported = () => false;
    const pickedSdrScreen = ctrl.pickBestVideoTrack(tracksFull, 126, 'auto', false, true, false);
    assert.equal(pickedSdrScreen.id, 120);
  });

  it('computes zero-stretch video render boxes across fit/fill/stretch/16:9/4:3/1:1', () => {
    const fitBox = computeVideoRenderBox(1000, 500, 1920, 1080, 'fit');
    assert.ok(Math.abs(fitBox.w / fitBox.h - 16 / 9) < 0.02);
    assert.ok(fitBox.w <= 1000 && fitBox.h <= 500);

    const fillBox = computeVideoRenderBox(1000, 500, 1920, 1080, 'fill');
    assert.ok(Math.abs(fillBox.w / fillBox.h - 16 / 9) < 0.02);
    assert.ok(fillBox.w >= 1000 && fillBox.h >= 500);

    const stretchBox = computeVideoRenderBox(1000, 500, 1920, 1080, 'stretch');
    assert.equal(stretchBox.w, 1000);
    assert.equal(stretchBox.h, 500);
  });
});

describe('5. PlayerPureHelpers, PlayerModels & Motion invariants', () => {
  it('computes symmetric damped slide-seek delta and valid Hero flyer transforms', () => {
    assert.equal(playerComputeSlideSeekDeltaMs(100, 100, 120000, 360, '60'), 0);
    const fwd = playerComputeSlideSeekDeltaMs(260, 100, 120000, 520, '60');
    const bwd = playerComputeSlideSeekDeltaMs(-60, 100, 120000, 520, '60');
    assert.ok(fwd > 0 && fwd < 60000);
    assert.equal(fwd, -bwd);

    const flyer = playerComputeFlyerTransform(
      { left: 16, top: 120, width: 170, height: 108 },
      14,
      { left: 0, top: 0, width: 380, height: 214 },
      false
    );
    assert.ok(flyer.scaleX > 0.1 && flyer.scaleX <= 1.0);
    assert.ok(flyer.radius >= 0 && flyer.radius <= 56);
    assert.equal(formatVideoScale(0.25), '0.25x');
    assert.equal(formatVideoScale(1.0), '1.0x');
  });

  it('respects hideVideoComments / hideBangumiComments / aiSummaryOn in buildPlayerPanelTabs and BloomWaveTracker', () => {
    const tabs = buildPlayerPanelTabs(
      {
        hideVideoComments: true,
        hideBangumiComments: false,
        aiSummaryOn: false,
        infoPanelTabs: ['comments', 'related', 'ai']
      } as any,
      false
    );
    assert.deepEqual(
      tabs.map((t: any) => t.id),
      ['intro', 'related']
    );

    const tracker = new BloomWaveTracker();
    tracker.record('c0', { globalPosition: { y: 120 }, height: 100 } as any);
    tracker.record('c1', { globalPosition: { y: 320 }, height: 100 } as any);
    assert.equal(tracker.distanceOf('c0', 96), 0);
    assert.equal(tracker.distanceOf('c1', 96), 200);
  });
});

describe('6. Motion speed scaling, NetUtil CDN classification & AGC privacy default', () => {
  it('scales animation duration monotonically across fast < balanced < elegant', () => {
    const fastMs = Motion.scaleDuration(300, ANIM_SPEED_FAST);
    const balMs = Motion.scaleDuration(300, ANIM_SPEED_BALANCED);
    const elegMs = Motion.scaleDuration(300, ANIM_SPEED_ELEGANT);
    assert.ok(fastMs < balMs && balMs < elegMs, `expected ${fastMs} < ${balMs} < ${elegMs}`);
  });

  it('classifies PCDN vs official direct-traffic CDN hosts and preserves AGC privacy default', () => {
    assert.equal(NetUtil.extractHost('https://upos-tf-all-hw.bilivideo.com/upgcxcode/a.m4s'), 'upos-tf-all-hw.bilivideo.com');
    assert.equal(NetUtil.isDirectTrafficWhitelistHost('https://upos-tf-all-hw.bilivideo.com/upgcxcode/a.m4s'), true);
    assert.equal(NetUtil.isPcdnUrl('https://xy123x45.mcdn.bilivideo.cn:8082/v1/resource/a.m4s'), true);
    assert.equal(PrefsStore.isPrivacyAccepted(), true);
  });
});

describe('7. PlayerGestureEngine state-machine & anti-regression invariants', () => {
  it('caps edge deadzone strictly at <= 20vp even on wide landscape/tablet stages', () => {
    const margins = playerEdgeMarginVp(1200, 720);
    assert.equal(margins[0], 20);
    assert.equal(margins[1], 20);
    assert.equal(playerIsInEdgeDeadzone(15, 300, 1200, 720), true);
    assert.equal(playerIsInEdgeDeadzone(25, 300, 1200, 720), false);
  });

  it('arbitrates pan direction across seek / center fullscreen / left brightness / right volume / SmartGrip', () => {
    const base = {
      startX: 100,
      startY: 200,
      offsetX: 0,
      offsetY: -30,
      stageW: 900,
      stageH: 420,
      allowPending: true,
      isLive: false,
      durationMs: 120000,
      slideSeekOn: true,
      centerSwipeFullscreen: 'down_enter_up_exit',
      verticalGestureMode: 'left_bright_right_vol',
      smartGripInvertActive: false,
      smartGripThumbLeft: false,
      leftSlideBrightness: true,
      rightSlideVolume: true
    };
    assert.equal(playerClassifyPanIntent({ ...base, offsetX: 30, offsetY: 12 }), 'seek');
    assert.equal(playerClassifyPanIntent({ ...base, startX: 450 }), 'fullscreen');
    assert.equal(playerClassifyPanIntent({ ...base, startX: 120 }), 'brightness');
    assert.equal(playerClassifyPanIntent({ ...base, startX: 780 }), 'volume');
    // SmartGrip left-hand thumb inverts left side to volume and right side to brightness
    assert.equal(playerClassifyPanIntent({ ...base, startX: 120, smartGripInvertActive: true, smartGripThumbLeft: true }), 'volume');
    assert.equal(playerClassifyPanIntent({ ...base, startX: 780, smartGripInvertActive: true, smartGripThumbLeft: true }), 'brightness');
  });

  it('enforces single-feedback invariant on slide-up speed lock (never fires duplicate toast alongside pill)', () => {
    const locked = playerResolveLongPressEndOutcome({
      swipeUnlockMode: false,
      unlockArmed: false,
      lockArmed: true,
      slideUpLockEnabled: true,
      playbackSpeed: 2.0,
      speedBeforeBoost: 1.0
    });
    assert.equal(locked.action, 'lock');
    assert.equal(locked.keepSpeedLocked, true);
    assert.equal(locked.showSpeedLockPill, true);
    assert.equal(locked.toastMessage, '', 'Slide-up speed lock must NOT emit a second Toast while lock pill is shown');

    const unlocked = playerResolveLongPressEndOutcome({
      swipeUnlockMode: true,
      unlockArmed: true,
      lockArmed: false,
      slideUpLockEnabled: true,
      playbackSpeed: 2.0,
      speedBeforeBoost: 1.25
    });
    assert.equal(unlocked.action, 'unlock');
    assert.equal(unlocked.nextSpeed, 1.25);
    assert.equal(unlocked.keepSpeedLocked, false);
    assert.ok(unlocked.toastMessage.includes('1.25x'));
  });

  it('computes hysteresis speed steps, vertical arming, brightness clamp, zoom bar symmetry & atomic HUD reset', () => {
    assert.equal(playerComputeLongPressSpeedStep(20, 4, 4), 4);
    assert.equal(playerComputeLongPressSpeedStep(38, 4, 4), 5);
    assert.equal(playerComputeLongPressSpeedStep(-38, 4, 4), 3);

    const armUp = playerComputeLongPressVerticalArm(-50, false, 'long_press');
    assert.equal(armUp.armed, true);
    assert.ok(armUp.dragOffsetY >= -12 && armUp.dragOffsetY < 0);

    const bHigh = playerComputeBrightnessStep(0.9, -400, 0, 400, true);
    assert.equal(bHigh.brightness, 1.0);
    assert.equal(bHigh.pct, 100);
    const bLow = playerComputeBrightnessStep(0.1, 400, 0, 400, true);
    assert.equal(bLow.brightness, 0.02);

    const z1 = playerComputeZoomHudMetrics(1.0);
    assert.equal(z1.barWidth, 0);
    const zMin = playerComputeZoomHudMetrics(0.25);
    assert.equal(zMin.barWidth, 52);
    assert.equal(zMin.barStartX, 0);
    const zMax = playerComputeZoomHudMetrics(4.0);
    assert.equal(zMax.barWidth, 52);
    assert.equal(zMax.barStartX, 52);

    const hud = new PlayerGestureHudModel();
    hud.setBrightnessHud(0.64);
    hud.seekCancelArmed = true;
    hud.fsSwipeHudText = '松手进入全屏';
    hud.resetTransientOverlays();
    assert.equal(hud.gestureHudText, '');
    assert.equal(hud.gestureHudKind, '');
    assert.equal(hud.seekCancelArmed, false);
    assert.equal(hud.fsSwipeHudText, '');
    hud.disposeTimers();
  });
});

function makeVp(overrides: Record<string, unknown> = {}): any {
  return {
    winW: 390,
    winH: 844,
    stageW: 390,
    stageH: 219,
    panelWinW: 390,
    panelWinH: 844,
    topInset: 38,
    isFullscreen: false,
    isLive: false,
    videoW: 1920,
    videoH: 1080,
    largeScreen: false,
    ...overrides
  };
}

describe('8. PlayerLayoutGeometry multi-device layout invariants', () => {
  SafeArea.isTabletOrDesktopDevice = () => false;

  it('phone portrait: 16:9 stage height, no split, scrollable comment sort bar (#237)', () => {
    const vp = makeVp();
    assert.equal(geoIsWideSplitLayout(vp), false);
    assert.equal(geoPortraitStageHeight(390, 844, 38), 219);
    assert.equal(geoEffectiveStageW(vp), 390);
    assert.equal(geoEffectiveStageH(vp), 219);
    assert.equal(geoTopOverlaySafePad(vp), 0);
    assert.equal(geoTopControlsBarPadTop(vp, 0, false), 4);
    assert.equal(geoIsCompactPanelHeight(vp), false);
    assert.equal(geoIsShortCommentViewport(vp), false);
    assert.equal(geoShouldUseScrollableCommentSortBar(geoIsCompactPanelHeight(vp), false), true);
  });

  it('flagship phone landscape (823x374) never flips into wide/portrait split even for portrait videos', () => {
    assert.equal(geoIsWideSplitLayout(makeVp({ winW: 823, winH: 374 })), false);
    assert.equal(geoIsWideSplitLayout(makeVp({ winW: 823, winH: 374, videoW: 1080, videoH: 1920 })), false);
    assert.equal(geoIsPortraitSplitLayout(makeVp({ winW: 823, winH: 374, videoW: 1080, videoH: 1920 })), false);
  });

  it('phone landscape fullscreen avoids system status bar overlay and drops pad in multi-window', () => {
    const vp = makeVp({ winW: 844, winH: 390, isFullscreen: true });
    assert.equal(geoIsLandscapeFullscreen(vp), true);
    assert.equal(geoEffectiveStageW(vp), 844);
    assert.equal(geoEffectiveStageH(vp), 390);
    assert.equal(geoTopControlsBarPadTop(vp, 0, false), 42);
    assert.equal(geoTopControlsBarPadTop(vp, 60, false), 58);
    assert.equal(geoTopControlsBarPadTop(vp, 0, true), 10);
  });

  it('tablet landscape: left/right split aligns with official 67.5:32.5 default and preserves legacy 58:42 ratio', () => {
    const vp = makeVp({ winW: 1280, winH: 800, panelWinW: 1280, panelWinH: 800, largeScreen: true });
    assert.equal(geoIsWideSplitLayout(vp), true);
    assert.equal(geoSplitStageWidth(vp), 864);
    assert.equal(geoEffectiveStageW(vp), 864);
    assert.equal(geoEffectiveStageH(vp), 800);
    assert.equal(geoTopOverlaySafePad(vp), 38);
    assert.equal(geoSinglePanelAvailWidth(vp), 416);
    assert.equal(geoIsCompactSplitPanelRaw(vp), false);
    // Legacy 58:42 user preference remains selectable
    const legacy = makeVp({ winW: 1280, winH: 800, panelWinW: 1280, panelWinH: 800, largeScreen: true, wideSplitRatio: 0.58 });
    assert.equal(geoSplitStageWidth(legacy), 742);
    assert.equal(geoSinglePanelAvailWidth(legacy), 538);
  });

  it('Mate X unfolded: portrait video splits by real aspect, landscape video stays single column', () => {
    const portrait = makeVp({ winW: 710, winH: 780, panelWinW: 710, panelWinH: 780, largeScreen: true, videoW: 1080, videoH: 1920 });
    assert.equal(geoIsPortraitSplitLayout(portrait), true);
    const leftW = geoSplitStageWidth(portrait);
    assert.equal(leftW, 439);
    assert.ok(710 - leftW >= 262, 'right info column must keep >= 262vp readable width');

    const landscape = makeVp({ winW: 710, winH: 780, panelWinW: 710, panelWinH: 780, largeScreen: true });
    assert.equal(geoIsWideSplitLayout(landscape), false);
    assert.equal(geoPortraitStageHeight(710, 780, 38), 390);
  });

  it('Mate X bottom dual-column keeps comment sort bar pinned in right column (#221)', () => {
    const vp = makeVp({ winW: 710, winH: 780, panelWinW: 710, panelWinH: 780, largeScreen: true });
    assert.equal(geoIsBottomDualColumnEligible(vp, true, true), true);
    assert.equal(geoIsBottomDualColumnEligible(vp, false, true), false);
    assert.equal(geoIsBottomDualColumnEligible(vp, true, false), false);
    assert.equal(geoIsBottomDualColumnEligible({ ...vp, isLive: true }, true, true), false);
    assert.equal(geoIsCompactPanelHeight(vp), false);
    assert.equal(geoIsShortCommentViewport(vp), true);
    assert.equal(geoShouldUseScrollableCommentSortBar(geoIsCompactPanelHeight(vp), true), false);
    assert.equal(geoBottomDualRightWidth(710), 369);
  });

  it('Pura X 1:1 outer screen (326x326): short stage, compact panel, scrollable sort bar, no dual column', () => {
    const vp = makeVp({ winW: 326, winH: 326, panelWinW: 326, panelWinH: 326 });
    assert.equal(geoPortraitStageHeight(326, 326, 38), 138);
    assert.equal(geoIsCompactPanelHeight(vp), true);
    assert.equal(geoIsCompactSplitPanelRaw(vp), true);
    assert.equal(geoIsBottomDualColumnEligible(vp, true, true), false);
    assert.equal(geoShouldUseScrollableCommentSortBar(true, true), true);
  });

  it('collapsed video shrinks container to 48vp but keeps full XComponent render height; live never collapses', () => {
    const vp = makeVp();
    assert.equal(geoIsVideoCollapsedActive(vp, true), true);
    assert.equal(geoActivePortraitStageHeight(vp, true), 48);
    assert.equal(geoEffectiveStageH(vp), 219);
    assert.equal(geoIsVideoCollapsedActive({ ...vp, isLive: true }, true), false);
    assert.equal(geoIsVideoCollapsedActive({ ...vp, isFullscreen: true }, true), false);
  });

  it('panel tab compaction thresholds and unknown-window fallbacks stay stable', () => {
    assert.equal(geoShouldUseCompactPanelTabs(false, 3, 370), true);
    assert.equal(geoShouldUseCompactPanelTabs(false, 3, 390), false);
    assert.equal(geoShouldUseCompactPanelTabs(false, 4, 450), true);
    assert.equal(geoShouldUseCompactPanelTabs(true, 2, 900), true);
    assert.equal(geoEffectiveStageW(makeVp({ winW: 0, stageW: 0 })), 390);
    assert.equal(geoEffectiveStageW(makeVp({ winW: 0, stageW: 412 })), 412);
  });
});

describe('9. PlayerFsStatus fullscreen clock/battery/network invariants', () => {
  it('never renders an empty pill: all items off falls back to time only', () => {
    assert.deepEqual(fsStatusResolveFlags(false, false, false), { time: true, battery: false, network: false });
    assert.deepEqual(fsStatusResolveFlags(false, true, false), { time: false, battery: true, network: false });
    assert.equal(fsStatusItemCount(fsStatusResolveFlags(true, true, true)), 3);
  });

  it('only keeps system watchers alive while visible in fullscreen and foreground', () => {
    const gate = {
      mode: 'controls_only',
      isFullscreen: true,
      pageDisposed: false,
      pageActive: true,
      appBackgrounded: false,
      controlsVisible: true,
      screenLocked: false,
      videoCollapsedActive: false
    };
    assert.equal(fsStatusShouldRunTimer(gate), true);
    assert.equal(fsStatusShouldRunTimer({ ...gate, controlsVisible: false }), false);
    assert.equal(fsStatusShouldRunTimer({ ...gate, screenLocked: true }), false);
    assert.equal(fsStatusShouldRunTimer({ ...gate, mode: 'always', controlsVisible: false, screenLocked: true }), true);
    assert.equal(fsStatusShouldRunTimer({ ...gate, appBackgrounded: true }), false);
    assert.equal(fsStatusShouldRunTimer({ ...gate, isFullscreen: false }), false);
    assert.equal(fsStatusShouldRunTimer({ ...gate, mode: 'off' }), false);
    assert.equal(fsStatusShouldRunTimer({ ...gate, pageDisposed: true }), false);
  });

  it('moves the pill to the second row on narrow top bars instead of squeezing buttons', () => {
    const base = { inTopBar: true, itemCount: 1, cleanTitleBar: false, stageW: 700, wideFullscreenBar: false };
    assert.equal(fsStatusShowInlineInTopBar(base), false);
    assert.equal(fsStatusShowInlineInTopBar({ ...base, wideFullscreenBar: true }), true);
    assert.equal(fsStatusShowInlineInTopBar({ ...base, itemCount: 2, stageW: 779 }), false);
    assert.equal(fsStatusShowInlineInTopBar({ ...base, itemCount: 2, stageW: 780 }), true);
    assert.equal(fsStatusShowInlineInTopBar({ ...base, itemCount: 3, stageW: 919 }), false);
    assert.equal(fsStatusShowInlineInTopBar({ ...base, itemCount: 3, stageW: 920 }), true);
    assert.equal(fsStatusShowInlineInTopBar({ ...base, cleanTitleBar: true, itemCount: 3, stageW: 520 }), true);
    assert.equal(fsStatusShowInlineInTopBar({ ...base, inTopBar: false, wideFullscreenBar: true }), false);
  });

  it('schedules clock ticks on the next minute boundary and builds readable accessibility text', () => {
    assert.equal(fsStatusNextMinuteDelayMs(60000 * 5), 60050);
    assert.equal(fsStatusNextMinuteDelayMs(60000 * 5 + 59990), 120);
    const m = new PlayerFsStatusModel();
    m.timeText = '21:05';
    m.networkLabel = 'Wi-Fi';
    m.batteryAvailable = true;
    m.batterySoc = 18;
    m.batteryCharging = true;
    assert.equal(m.accessibilityText({ time: true, network: true, battery: true }), '系统时间 21:05，网络 Wi-Fi，电量 18% 充电中');
    m.release();
  });
});

describe('10. PlayerPanelHeader second-row routing invariants', () => {
  it('shows sticky comment sort row only when the sort bar is not already inline in the comment list', () => {
    assert.equal(panelHeaderSecondRow(false, 'comments', 'comments', false), 'comments');
    assert.equal(panelHeaderSecondRow(false, 'comments', 'comments', true), 'none');
    assert.equal(panelHeaderSecondRow(false, 'comments', 'intro', false), 'none');
    assert.equal(panelHeaderSecondRow(false, 'intro', 'ai', true), 'ai');
  });

  it('follows the right-column tab in bottom dual-column mode, not the single-panel tab', () => {
    assert.equal(panelHeaderSecondRow(true, 'comments', 'intro', false), 'comments');
    assert.equal(panelHeaderSecondRow(true, 'ai', 'comments', false), 'ai');
    assert.equal(panelHeaderSecondRow(true, 'related', 'comments', false), 'none');
  });

  it('maps comment sort segment ids to API sort modes (2 = newest, otherwise hot = 3)', () => {
    assert.equal(panelHeaderSortModeOf('2'), 2);
    assert.equal(panelHeaderSortModeOf('3'), 3);
    assert.equal(panelHeaderSortModeOf(''), 3);
  });
});

describe('11. PlayerWatchRules @Watch-driven decision invariants', () => {
  const cc = {
    commentClosed: false,
    loadedCommentOid: '1001',
    currentAid: 1001,
    commentServerTotal: 0,
    detailAid: 1001,
    detailReplyCount: 0,
    commentsLoading: false,
    loadedCommentCount: 0
  };

  it('comment tab count never leaks the previous video after switching', () => {
    assert.equal(playerCommentTabCount({ ...cc, commentServerTotal: 2572 }), 2572);
    // switched to aid 2002, comments still belong to 1001 and detail not loaded yet -> no number
    assert.equal(playerCommentTabCount({ ...cc, currentAid: 2002, commentServerTotal: 2572, detailAid: 1001, detailReplyCount: 2500, loadedCommentCount: 20 }), 0);
    // new detail arrived for 2002 -> use its reply count
    assert.equal(playerCommentTabCount({ ...cc, currentAid: 2002, commentServerTotal: 2572, detailAid: 2002, detailReplyCount: 88 }), 88);
    // only loaded rows available and not loading -> fall back to loaded row count
    assert.equal(playerCommentTabCount({ ...cc, detailReplyCount: 0, loadedCommentCount: 19 }), 19);
    assert.equal(playerCommentTabCount({ ...cc, commentsLoading: true, loadedCommentCount: 19 }), 0);
    assert.equal(playerCommentTabCount({ ...cc, commentClosed: true, commentServerTotal: 50 }), 0);
    assert.equal(playerCommentTabLabel({ ...cc, commentClosed: true, commentServerTotal: 50 }), '评论');
    assert.ok(playerCommentTabLabel({ ...cc, commentServerTotal: 1507 }).startsWith('评论 '));
  });

  it('panel tab display only rewrites when labels or ids really change, and dual-right drops intro', () => {
    const tabs = [{ id: 'intro', label: '简介' }, { id: 'comments', label: '评论' }, { id: 'ai', label: 'AI 总结' }];
    const built = playerBuildPanelTabDisplay(tabs, '评论 12');
    assert.deepEqual(built.display.map((t: any) => t.label), ['简介', '评论 12', 'AI 总结']);
    assert.deepEqual(built.dualRight.map((t: any) => t.id), ['comments', 'ai']);
    assert.equal(playerPanelTabDisplayChanged(tabs, built.display, built.dualRight, '评论 12'), false);
    assert.equal(playerPanelTabDisplayChanged(tabs, built.display, built.dualRight, '评论 13'), true);
    assert.equal(playerPanelTabDisplayChanged(tabs.slice(0, 2), built.display, built.dualRight, '评论 12'), true);
  });

  it('dual-right tab falls back to comments, then first tab, when current tab disappears', () => {
    const right = [{ id: 'comments', label: '评论' }, { id: 'ai', label: 'AI' }];
    assert.equal(playerEffectiveDualRightTab(right, 'ai'), 'ai');
    assert.equal(playerEffectiveDualRightTab(right, 'related'), 'comments');
    assert.equal(playerEffectiveDualRightTab([{ id: 'ai', label: 'AI' }], 'comments'), 'ai');
    assert.equal(playerEffectiveDualRightTab([], 'ai'), 'comments');
    assert.equal(playerTabIndexOf(right, 'ai'), 1);
    assert.equal(playerTabIndexOf(right, 'missing'), 0);
  });

  it('keeps screen on only while really watching video in the foreground', () => {
    const ks = {
      pageDisposed: false, pageActive: true, appBackgrounded: false, popCommitted: false,
      enteringPip: false, openingInAppPip: false, audioOnlyMode: false, playError: '',
      dataSaverHold: false, cellularConfirmHold: false, isPlaying: true, isBuffering: false, isFullscreen: false
    };
    assert.equal(playerShouldKeepScreenOn(ks), true);
    assert.equal(playerShouldKeepScreenOn({ ...ks, isPlaying: false }), false);
    assert.equal(playerShouldKeepScreenOn({ ...ks, isPlaying: false, isFullscreen: true }), true);
    assert.equal(playerShouldKeepScreenOn({ ...ks, audioOnlyMode: true }), false);
    assert.equal(playerShouldKeepScreenOn({ ...ks, playError: 'network' }), false);
    assert.equal(playerShouldKeepScreenOn({ ...ks, appBackgrounded: true }), false);
    assert.equal(playerShouldKeepScreenOn({ ...ks, enteringPip: true }), false);
    assert.equal(playerShouldKeepScreenOn({ ...ks, cellularConfirmHold: true }), false);
    assert.equal(playerShouldKeepScreenOn({ ...ks, popCommitted: true }), false);
  });

  it('bottom FAB shows compose on comments, quick-comment only for one-hand grip after scrolling intro', () => {
    const f = { bottomDualColumn: false, dualRightTab: 'comments', activeTab: 'comments', isLive: false, compactPanelHeight: false, smartGripOn: false, introScrolled: false };
    assert.equal(playerBottomFabKind(f), 'compose');
    assert.equal(playerBottomFabKind({ ...f, isLive: true }), 'none');
    assert.equal(playerBottomFabKind({ ...f, compactPanelHeight: true }), 'none');
    assert.equal(playerBottomFabKind({ ...f, activeTab: 'intro' }), 'none');
    assert.equal(playerBottomFabKind({ ...f, activeTab: 'intro', smartGripOn: true, introScrolled: true }), 'quick');
    assert.equal(playerBottomFabKind({ ...f, bottomDualColumn: true, activeTab: 'intro', dualRightTab: 'comments' }), 'compose');
    assert.equal(playerBottomFabKind({ ...f, bottomDualColumn: true, activeTab: 'intro', dualRightTab: 'ai', smartGripOn: true, introScrolled: true }), 'none');
  });
});

describe('12. Story vertical feed gesture invariants', () => {
  it('long-press starts at 2x, keeps locked speed, and slides across [1, 1.5, 2, 3] with 52vp steps', () => {
    assert.equal(storyLongPressStartSpeed(false, 1.0, 1.0), 2.0);
    assert.equal(storyLongPressStartSpeed(true, 3.0, 1.0), 3.0);
    assert.equal(storyLongPressStartSpeed(false, 1.5, 1.0), 1.5);
    assert.equal(storyFindSpeedIdx(STORY_SPEEDS, 2.0), 2);
    assert.equal(storyFindSpeedIdx(STORY_SPEEDS, 1.25), 2);
    const base = 2;
    assert.equal(playerComputeLongPressSpeedStep(30, base, base, STORY_SPEEDS, STORY_SPEED_STEP_VP, STORY_SPEED_HYSTERESIS_VP), 2);
    assert.equal(playerComputeLongPressSpeedStep(40, base, base, STORY_SPEEDS, STORY_SPEED_STEP_VP, STORY_SPEED_HYSTERESIS_VP), 3);
    assert.equal(playerComputeLongPressSpeedStep(-40, base, base, STORY_SPEEDS, STORY_SPEED_STEP_VP, STORY_SPEED_HYSTERESIS_VP), 1);
    assert.equal(playerComputeLongPressSpeedStep(-200, base, base, STORY_SPEEDS, STORY_SPEED_STEP_VP, STORY_SPEED_HYSTERESIS_VP), 0);
    // player defaults unchanged
    assert.equal(playerComputeLongPressSpeedStep(38, 4, 4), 5);
  });

  it('slide-up speed lock in Story also shows only the lock pill, never a duplicate toast', () => {
    const locked = playerResolveLongPressEndOutcome({
      swipeUnlockMode: false, unlockArmed: false, lockArmed: true, slideUpLockEnabled: true, playbackSpeed: 2.0, speedBeforeBoost: 1.0
    });
    assert.equal(locked.action, 'lock');
    assert.equal(locked.toastMessage, '');
  });

  it('two-finger immersive hold breaks on finger drift or pinch, tolerates small jitter', () => {
    const a = { x0: 100, y0: 300, x1: 300, y1: 300 };
    assert.equal(storyTwoFingerHoldBroken(a, { x0: 105, y0: 305, x1: 296, y1: 302 }, 18, 12), false);
    assert.equal(storyTwoFingerHoldBroken(a, { x0: 125, y0: 300, x1: 300, y1: 300 }, 18, 12), true);
    assert.equal(storyTwoFingerHoldBroken(a, { x0: 92, y0: 300, x1: 308, y1: 300 }, 18, 12), true);
  });

  it('horizontal pan-seek caps at 60s per reference width, clamps to duration, and arms cancel on upward drag', () => {
    assert.equal(storyPanSeekDeltaMs(0, 400, 120000), 0);
    const full = storyPanSeekDeltaMs(520, 400, 600000);
    assert.equal(Math.round(full), 60000);
    assert.ok(Math.abs(storyPanSeekDeltaMs(520, 400, 30000) - 30000) < 1);
    assert.equal(storyPanSeekDeltaMs(-260, 400, 600000), -storyPanSeekDeltaMs(260, 400, 600000));
    assert.equal(storyPanSeekTargetMs(5000, -2000, 400, 120000), 0);
    assert.equal(storyPanSeekTargetMs(110000, 2000, 400, 120000), 120000);
    assert.equal(storyPanSeekCancelArmed(-47), false);
    assert.equal(storyPanSeekCancelArmed(-48), true);
  });

  it('shared PlayerGestureHudModel drives Story lock-pill, pan-cancel and VR FOV lifecycles cleanly', () => {
    const hud = new PlayerGestureHudModel();
    hud.beginLongPress(false);
    assert.equal(hud.longPressBoosting, true);
    assert.equal(hud.longPressEnteredFromLocked, false);
    hud.longPressLockArmed = true;
    hud.longPressDragOffsetY = -12;
    hud.clearLongPressActiveFlags();
    assert.equal(hud.longPressBoosting, false);
    assert.equal(hud.longPressLockArmed, false);
    assert.equal(hud.longPressDragOffsetY, 0);

    hud.speedLockedBySlide = true;
    hud.scheduleSpeedLockPillAutoHide(true, 900);
    assert.equal(hud.isSpeedLockedPillShowing(true), true);
    assert.equal(hud.isSpeedLockedPillShowing(false), true);

    hud.beginLongPress(true);
    assert.equal(hud.longPressEnteredFromLocked, true);
    assert.equal(hud.speedLockedBySlide, false);
    hud.resetSpeedLockAll();
    assert.equal(hud.longPressBoosting, false);
    assert.equal(hud.longPressEnteredFromLocked, false);
    assert.equal(hud.speedLockedBySlide, false);
    assert.equal(hud.speedLockPillVisible, false);

    hud.seekCancelArmed = true;
    hud.showVrFovHud(true);
    assert.equal(hud.vrFovHudVisible, true);
    hud.hideVrFovHudNow();
    assert.equal(hud.vrFovHudVisible, false);
    hud.disposeTimers();
  });
});

describe('13. Story feed dedup, anchor release and top-up invariants', () => {
  const key = (s: string) => s.toLowerCase();
  it('drops duplicates against existing list and within the same batch, keeping server order', () => {
    assert.deepEqual(storyPickFreshItems(['BV1a', 'BV1b'], ['bv1b', 'BV1c', 'BV1C', 'BV1d'], key), ['BV1c', 'BV1d']);
    assert.deepEqual(storyPickFreshItems([], ['x', 'x'], key), ['x']);
  });

  it('releases the entry anchor after the first fresh batch or when the related pool runs dry', () => {
    assert.equal(storyShouldReleaseEntryAnchor(1001, 1, 5, 8), true);
    assert.equal(storyShouldReleaseEntryAnchor(1001, 0, 5, 8), false);
    assert.equal(storyShouldReleaseEntryAnchor(1001, 0, 0, 2), true);
    assert.equal(storyShouldReleaseEntryAnchor(0, 1, 5, 1), false);
  });

  it('retries at most twice on empty or fully-duplicated batches and tops up once near the end', () => {
    assert.equal(storyShouldRetryOnEmptyResponse(1001, 0, true), true);
    assert.equal(storyShouldRetryOnEmptyResponse(1001, 2, true), false);
    assert.equal(storyShouldRetryOnEmptyResponse(0, 0, true), false);
    assert.equal(storyShouldRetryOnAllDuplicates(1, true), true);
    assert.equal(storyShouldRetryOnAllDuplicates(2, true), false);
    assert.equal(storyShouldRetryOnAllDuplicates(0, false), false);
    assert.equal(storyShouldTopUpFeed(true, 2, 18, 20, 0), true);
    assert.equal(storyShouldTopUpFeed(true, 2, 10, 20, 0), false);
    assert.equal(storyShouldTopUpFeed(true, 5, 18, 20, 0), false);
    assert.equal(storyShouldTopUpFeed(true, 2, 18, 20, 1), false);
    assert.equal(storyNeedsPreloadAfterAppend(9, 10), true);
    assert.equal(storyNeedsPreloadAfterAppend(5, 10), false);
  });
});

describe('14. StoryCommentSheet pagination, filter reload & controller back-stack invariants', () => {
  const makeComment = (rpid: string): any => ({ rpid, oid: '100', type: 1, mid: 1, uname: 'u', content: 'c', subReplies: [] });

  it('merges paginated main comments and sub-replies without duplicates while preserving order', () => {
    const res = storyMergeUniqueComments([makeComment('1'), makeComment('2')], [makeComment('2'), makeComment('3'), makeComment('3'), makeComment('4')]);
    assert.deepEqual(res.merged.map((c: any) => c.rpid), ['1', '2', '3', '4']);
    assert.equal(res.added, 2);
    const dupOnly = storyMergeUniqueComments([makeComment('1')], [makeComment('1')]);
    assert.equal(dupOnly.added, 0);
    assert.equal(dupOnly.merged.length, 1);
  });

  it('formats comment sheet header title and decides when filter changes require a network reload', () => {
    assert.equal(storyFormatCommentHeaderTitle(128, 20), '评论 128');
    assert.equal(storyFormatCommentHeaderTitle(0, 15), '评论 15');
    assert.equal(storyFormatCommentHeaderTitle(0, 0), '评论 ');
    assert.equal(storyShouldReloadCommentsOnFilterChange('hide', 'a', 'a', 10, 0, ''), true);
    assert.equal(storyShouldReloadCommentsOnFilterChange('fold', 'a', 'b', 10, 0, ''), true);
    assert.equal(storyShouldReloadCommentsOnFilterChange('fold', 'a', 'a', 0, 5, ''), true);
    assert.equal(storyShouldReloadCommentsOnFilterChange('fold', 'a', 'a', 0, 0, 'err'), true);
    assert.equal(storyShouldReloadCommentsOnFilterChange('fold', 'a', 'a', 10, 0, ''), false);
  });

  it('controller safely no-ops when detached and honors token-guarded attach/detach & back delegation', () => {
    const ctrl = new StoryCommentSheetController();
    assert.equal(ctrl.hasSubOrEmote(), false);
    assert.equal(ctrl.handleDismissBackGesture(), false);
    assert.equal(ctrl.handleBackPress(), false);

    let closedSub = 0;
    let dismissed = 0;
    const t1 = ctrl.attach({
      hasSubOrEmote: () => true,
      handleDismissBackGesture: () => { closedSub += 1; return true; },
      handleBackPress: () => { closedSub += 1; return true; },
      resetOnDismiss: () => { dismissed += 1; }
    });
    assert.equal(ctrl.hasSubOrEmote(), true);
    assert.equal(ctrl.handleDismissBackGesture(), true);
    assert.equal(ctrl.handleBackPress(), true);
    ctrl.resetOnDismiss();
    assert.equal(closedSub, 2);
    assert.equal(dismissed, 1);

    // A newer mount's token prevents a stale unmount from detaching the new instance
    const t2 = ctrl.attach({
      hasSubOrEmote: () => false,
      handleDismissBackGesture: () => false,
      handleBackPress: () => false,
      resetOnDismiss: () => {}
    });
    ctrl.detach(t1);
    assert.equal(ctrl.hasSubOrEmote(), false);
    ctrl.detach(t2);
    assert.equal(ctrl.handleBackPress(), false);
  });
});

describe('15. Shared DanmakuPrefsModel Player/Story sync & blocking invariants', () => {
  it('syncs and round-trips danmaku preferences without aliasing blocked arrays', () => {
    const cfg = PrefsStore.settings();
    cfg.danmakuOpacity = 0.6;
    cfg.danmakuFontScale = 1.15;
    cfg.danmakuArea = 0.5;
    cfg.danmakuLiveArea = 0.25;
    cfg.danmakuSpeed = 1.25;
    cfg.danmakuLineHeight = 1.4;
    cfg.danmakuStrokeStyle = 'shadow';
    cfg.danmakuStrokeWidth = 2.0;
    cfg.danmakuFontWeight = 'bold';
    cfg.danmakuFontFamily = 'sans';
    cfg.danmakuTopMargin = 8;
    cfg.danmakuDensity = 'sparse';
    cfg.danmakuMinWeight = 4;
    cfg.danmakuAdaptiveSize = false;
    cfg.danmakuUniformWhite = true;
    cfg.danmakuBottomAvoidSub = false;
    cfg.danmakuLiveShowUser = true;
    cfg.danmakuLiveChatFontSize = 15;
    cfg.danmakuLiveShowMedal = false;
    cfg.danmakuLiveShowScBanner = false;
    cfg.danmakuBlockScroll = true;
    cfg.danmakuBlockTop = true;
    cfg.danmakuBlockBottom = true;
    cfg.danmakuBlockColor = true;
    cfg.danmakuMergeDup = false;
    cfg.danmakuMergeScaleOn = false;
    cfg.danmakuMergeThreshold = 5;
    cfg.danmakuMergeRate = 0.3;
    cfg.danmakuBlockedWords = ['剧透'];
    cfg.danmakuBlockedHashes = ['abc123'];

    const snap = danmakuPrefsFromSettings(cfg);
    assert.equal(snap.opacity, 0.6);
    assert.equal(snap.lineHeight, 1.4);
    assert.equal(snap.strokeStyle, 'shadow');
    assert.equal(snap.liveShowScBanner, false);
    assert.equal(snap.blockBottom, true);
    assert.notEqual(snap.blockedWords, cfg.danmakuBlockedWords);
    assert.notEqual(snap.blockedHashes, cfg.danmakuBlockedHashes);

    assert.equal(danmakuEffectiveArea(snap, true), 0.25);
    assert.equal(danmakuEffectiveArea(snap, false), 0.5);
    cfg.danmakuLiveArea = 0;
    assert.equal(danmakuEffectiveArea(danmakuPrefsFromSettings(cfg), true), 0.5);

    const out = PrefsStore.settings();
    danmakuWritePrefsToSettings(out, false, snap);
    assert.equal(out.danmakuOn, false);
    assert.equal(out.danmakuOpacity, 0.6);
    assert.equal(out.danmakuLineHeight, 1.4);
    assert.deepEqual(out.danmakuBlockedWords, ['剧透']);
    assert.deepEqual(out.danmakuBlockedHashes, ['abc123']);
  });

  it('appends blocked words/hashes immutably, ignores blanks/duplicates, and enforces live self-exemption', () => {
    const cfg = PrefsStore.settings();
    cfg.danmakuBlockedWords = [];
    cfg.danmakuBlockedHashes = [];
    const base = danmakuPrefsFromSettings(cfg);

    assert.equal(danmakuWithBlockedWord(base, '   '), null);
    const withWord = danmakuWithBlockedWord(base, '  刷屏  ');
    assert.ok(withWord !== null);
    assert.deepEqual(withWord.blockedWords, ['刷屏']);
    assert.deepEqual(base.blockedWords, []);
    assert.equal(danmakuWithBlockedWord(withWord, '刷屏'), null);

    assert.equal(danmakuWithBlockedHash(withWord, ''), null);
    const withHash = danmakuWithBlockedHash(withWord, 'live_999');
    assert.ok(withHash !== null);
    assert.deepEqual(withHash.blockedHashes, ['live_999']);
    assert.equal(danmakuWithBlockedHash(withHash, 'live_999'), null);

    // Live blocking checks uid hash + word pattern, while always exempting self
    assert.equal(danmakuIsLiveMessageBlocked(withHash, false, 999, '正常弹幕'), true);
    assert.equal(danmakuIsLiveMessageBlocked(withHash, false, 100, '不要刷屏啊'), true);
    assert.equal(danmakuIsLiveMessageBlocked(withHash, false, 100, '正常弹幕'), false);
    assert.equal(danmakuIsLiveMessageBlocked(withHash, true, 999, '不要刷屏啊'), false);
  });
});



describe('Floating glass contrast policy (dark theme never uses native color invert)', () => {
  it('disables invert in dark theme and on low-compute devices, keeps it for light theme >= 60%', () => {
    assert.equal(floatingGlassInvertAllowed(true, 80, false), false);
    assert.equal(floatingGlassInvertAllowed(true, 100, false), false);
    assert.equal(floatingGlassInvertAllowed(false, 80, true), false);
    assert.equal(floatingGlassInvertAllowed(false, 59, false), false);
    assert.equal(floatingGlassInvertAllowed(false, 60, false), true);
    assert.equal(floatingGlassInvertAllowed(false, 100, false), true);
  });

  it('keeps a readable dark tint that thins out as strength rises', () => {
    const at60 = darkFloatingGlassTintAlpha(60, false);
    const at80 = darkFloatingGlassTintAlpha(80, false);
    const at100 = darkFloatingGlassTintAlpha(100, false);
    assert.ok(at60 > at80 && at80 > at100);
    assert.ok(at100 >= 0x46, 'even 100% strength keeps a smoky backing for light text');
    assert.ok(darkFloatingGlassTintAlpha(80, true) > at80);
    assert.ok(darkFloatingGlassTintAlpha(40, true) <= 0x80);
  });
});
// ---------------------------------------------------------------------------------------------
// Stale async response ratchet: any async method under feature/ that mutates `this.*` state after
// an `await` must re-check a staleness guard (pageDisposed / request seq / identity compare) first.
// Known one-shot user actions (pickers, submit buttons, settings probes) are allowlisted; new loaders
// that forget the guard fail this test, so "old response overwrites new list" bugs cannot regress.
// ---------------------------------------------------------------------------------------------
const STALE_GUARD_RE: RegExp =
  /pageDisposed|disposed|!this\.pageActive|isPlaybackPermitted|routeToken|isStale|[!=]==\s*this\.\w+|this\.\w+\s*[!=]==\s*\w+/;
const METHOD_HEAD_RE: RegExp =
  /^  (?:private |public |protected |static )*(?:async )?(\w+)\s*\([^\n]*\)\s*(?::\s*[^{\n]+)?\{\s*$/gm;

function findUnguardedAsyncMutations(src: string): string[] {
  const heads: Array<{ pos: number; name: string }> = [];
  let m: RegExpExecArray | null;
  METHOD_HEAD_RE.lastIndex = 0;
  while ((m = METHOD_HEAD_RE.exec(src)) !== null) {
    heads.push({ pos: m.index, name: m[1] });
  }
  const out: string[] = [];
  for (let i = 0; i < heads.length; i++) {
    const body: string = src.slice(heads[i].pos, i + 1 < heads.length ? heads[i + 1].pos : src.length);
    if (!/^  (?:private |public |protected )?async /.test(body)) {
      continue;
    }
    const idx: number = body.indexOf('await ');
    if (idx < 0) {
      continue;
    }
    const after: string = body.slice(idx);
    if (!/this\.\w+\s*=[^=]/.test(after)) {
      continue;
    }
    if (!STALE_GUARD_RE.test(after)) {
      out.push(heads[i].name);
    }
  }
  return out;
}

function listEtsFiles(dir: string): string[] {
  const out: string[] = [];
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    const full: string = path.join(dir, ent.name);
    if (ent.isDirectory()) {
      out.push(...listEtsFiles(full));
    } else if (ent.name.endsWith('.ets')) {
      out.push(full);
    }
  }
  return out;
}

const STALE_ASYNC_ALLOWLIST: Set<string> = new Set<string>([
  // One-shot user-initiated actions (pickers / submit / probes): a single in-flight call per tap, no overlap risk.
  'ai/AiChatSheet.ets::triggerManualAsr',
  'article/ArticleDetailPage.ets::pickArticleCommentPics',
  'article/ArticleDetailPage.ets::pickArticleSubCommentPics',
  'dynamic/DynamicDetailPage.ets::pickMainCommentPics',
  'dynamic/DynamicDetailPage.ets::pickSubCommentPics',
  'dynamic/DynamicTabPage.ets::pickComposeImages',
  'dynamic/DynamicTabPage.ets::pickDynCommentPics',
  'mine/MessagesPage.ets::handleToggleSessionTop',
  'mine/MessagesPage.ets::pickThreadPics',
  'mine/RelationsPage.ets::executeFollowChange',
  'mine/RelationsPage.ets::executeRemoveFollower',
  'mine/WhisperChatPage.ets::handleSend',
  'player/PlayerPage.ets::downloadToSystemFolder',
  'player/PlayerPage.ets::pickMainCommentPics',
  'player/PlayerPage.ets::pickSubCommentPics',
  'settings/SettingsAiSummaryPage.ets::runTest',
  'settings/SettingsAppIconPage.ets::pickIcon',
  'settings/SettingsDanmakuPage.ets::importCustomDanmakuFont',
  'settings/SettingsFeedbackPage.ets::doSubmit',
  'settings/SettingsFeedbackPage.ets::openDetail',
  'settings/SettingsFeedbackPage.ets::pickScreenshots',
  'settings/SettingsFeedbackPage.ets::pickVideo',
  'settings/SettingsPage.ets::openClipboardBiliLink',
  'settings/SettingsPlayerPages.ets::runCdnSpeedTest',
  'settings/SettingsPlayerPages.ets::runDirectTrafficProbe',
  'settings/SettingsWebDavPage.ets::confirmEncryptedWebDavUpload',
  'settings/SettingsWebDavPage.ets::confirmWebDavDecryptRestore',
  'settings/SettingsWebDavPage.ets::executeWebDavUpload',
  'settings/SettingsWebDavPage.ets::runDownload',
  'settings/SettingsWebDavPage.ets::runTest',
  // Single non-overlapping loaders (fire once per page appear / fixed target; no reset-vs-more race).
  'listen/ListenTabPage.ets::loadFavFolders',
  'listen/ListenTabPage.ets::loadRadioLives',
  'listen/ListenTabPage.ets::loadWatchLater',
  'mine/FavDetailPage.ets::loadAllRemaining',
  'mine/WatchLaterPage.ets::load',
  'mine/WhisperChatPage.ets::loadMessages',
  'settings/SettingsFeedbackPage.ets::loadMine'
]);

describe('Stale async response ratchet (feature pages must guard state writes after await)', () => {
  it('has no new unguarded async state mutations beyond the reviewed allowlist', () => {
    const here: string = path.dirname(fileURLToPath(import.meta.url));
    const featureDir: string = path.resolve(here, '../entry/src/main/ets/feature');
    const found: string[] = [];
    for (const file of listEtsFiles(featureDir)) {
      const rel: string = path.relative(featureDir, file).split(path.sep).join('/');
      for (const name of findUnguardedAsyncMutations(fs.readFileSync(file, 'utf-8'))) {
        found.push(rel + '::' + name);
      }
    }
    const unexpected: string[] = found.filter((k: string) => !STALE_ASYNC_ALLOWLIST.has(k));
    if (process.env.PRINT_STALE_ASYNC === '1') {
      console.log(JSON.stringify(found.sort(), null, 2));
    }
    assert.deepEqual(unexpected, [], 'Add a staleness guard (pageDisposed / reqSeq / identity check) after await: ' + unexpected.join(', '));
    const stale: string[] = Array.from(STALE_ASYNC_ALLOWLIST).filter((k: string) => found.indexOf(k) < 0);
    assert.deepEqual(stale, [], 'Remove fixed entries from STALE_ASYNC_ALLOWLIST: ' + stale.join(', '));
  });
});

class FakeTimerScheduler implements TimerScheduler {
  nextId: number = 1;
  timeouts: Map<number, { fn: () => void; delayMs: number }> = new Map();
  intervals: Map<number, { fn: () => void; intervalMs: number }> = new Map();
  cancelledTimeouts: number[] = [];
  cancelledIntervals: number[] = [];

  scheduleTimeout(fn: () => void, delayMs: number): number {
    const id: number = this.nextId++;
    this.timeouts.set(id, { fn, delayMs });
    return id;
  }

  cancelTimeout(id: number): void {
    this.timeouts.delete(id);
    this.cancelledTimeouts.push(id);
  }

  scheduleInterval(fn: () => void, intervalMs: number): number {
    const id: number = this.nextId++;
    this.intervals.set(id, { fn, intervalMs });
    return id;
  }

  cancelInterval(id: number): void {
    this.intervals.delete(id);
    this.cancelledIntervals.push(id);
  }

  fireTimeout(id: number): void {
    const item = this.timeouts.get(id);
    if (item !== undefined) {
      this.timeouts.delete(id);
      item.fn();
    }
  }

  fireAllTimeouts(): void {
    for (const id of Array.from(this.timeouts.keys())) {
      this.fireTimeout(id);
    }
  }

  tickInterval(id: number): void {
    const item = this.intervals.get(id);
    if (item !== undefined) {
      item.fn();
    }
  }
}

describe('PlayerSessionScope & TimerBag lifecycle and session-switch cancellation', () => {
  it('replaces duplicate keys, cancels prefixes, and supports re-entrant rescheduling', () => {
    const sched = new FakeTimerScheduler();
    const bag = new TimerBag(sched);
    const hits: string[] = [];

    bag.schedule('hero.guard', 460, () => hits.push('old-guard'));
    bag.schedule('hero.guard', 200, () => {
      hits.push('new-guard');
      assert.equal(bag.has('hero.guard'), false, 'entry removed before callback fires');
      bag.schedule('hero.guard', 50, () => hits.push('re-armed'));
    });
    bag.schedule('hero.fallback', 500, () => hits.push('fallback'));
    bag.schedule('ui.hide', 1000, () => hits.push('hide'));

    assert.equal(bag.activeCount(), 3);
    assert.equal(sched.cancelledTimeouts.length, 1);

    bag.cancelPrefix('hero.');
    assert.equal(bag.activeCount(), 1);
    assert.equal(bag.has('ui.hide'), true);

    bag.schedule('hero.guard', 10, () => {
      hits.push('stage1');
      bag.schedule('hero.guard', 20, () => hits.push('stage2'));
    });
    sched.fireAllTimeouts();
    assert.deepEqual(hits, ['hide', 'stage1']);
    assert.equal(bag.has('hero.guard'), true);
    sched.fireAllTimeouts();
    assert.deepEqual(hits, ['hide', 'stage1', 'stage2']);
    assert.equal(bag.activeCount(), 0);
  });

  it('clears session timers on nextSession while keeping page timers alive, and drops everything on dispose', () => {
    const sched = new FakeTimerScheduler();
    const scope = new PlayerSessionScope(sched);
    const hits: string[] = [];

    const s1: number = scope.nextSession();
    assert.equal(scope.isCurrent(s1), true);

    scope.schedulePage('hero.postSettle', 24, () => hits.push('page-hero'));
    scope.schedulePageInterval('ui.sleep', 1000, () => hits.push('sleep-tick'));
    scope.scheduleSession('session.nextPrewarm', 10000, () => hits.push('s1-prewarm'));
    scope.scheduleSessionInterval('session.coinTick', 130, () => hits.push('s1-coin'));

    assert.equal(scope.activePageTimerCount(), 2);
    assert.equal(scope.activeSessionTimerCount(), 2);

    const s2: number = scope.nextSession();
    assert.equal(s2, s1 + 1);
    assert.equal(scope.isCurrent(s1), false);
    assert.equal(scope.isCurrent(s2), true);
    assert.equal(scope.activeSessionTimerCount(), 0, 'video switch atomically clears all session timers');
    assert.equal(scope.activePageTimerCount(), 2, 'page timers survive in-place video switch');

    scope.scheduleSession('session.nextPrewarm', 10000, () => hits.push('s2-prewarm'));
    const sleepId = Array.from(sched.intervals.keys())[0];
    sched.tickInterval(sleepId);
    sched.fireAllTimeouts();
    assert.deepEqual(hits, ['sleep-tick', 'page-hero', 's2-prewarm']);

    scope.schedulePage('ui.hideCtrl', 3600, () => hits.push('after-dispose-page'));
    scope.scheduleSession('session.pickedDmHide', 5500, () => hits.push('after-dispose-session'));
    scope.dispose();

    assert.equal(scope.isDisposed(), true);
    assert.equal(scope.isCurrent(s2), false);
    assert.equal(scope.activePageTimerCount(), 0);
    assert.equal(scope.activeSessionTimerCount(), 0);
    assert.equal(sched.timeouts.size, 0);
    assert.equal(sched.intervals.size, 0);

    // Scheduling after dispose is a strict no-op
    scope.schedulePage('late.page', 10, () => hits.push('late-page'));
    scope.scheduleSession('late.session', 10, () => hits.push('late-session'));
    assert.equal(sched.timeouts.size, 0);
    assert.deepEqual(hits, ['sleep-tick', 'page-hero', 's2-prewarm']);
  });
});

describe('ArrayDataSource incremental sync and variable-height viewport windowing', () => {
  it('emits no-op on identical list, onDataAdd on tail pagination, onDataChange on item update, and reload on reorder/delete', () => {
    interface Row { id: string; likes: number; }
    const events: string[] = [];
    const listener = {
      onDataReloaded: () => events.push('reload'),
      onDataAdd: (idx: number) => events.push('add:' + idx),
      onDataChange: (idx: number) => events.push('change:' + idx),
      onDataDelete: (idx: number) => events.push('del:' + idx),
      onDataMove: (f: number, t: number) => events.push('move:' + f + '->' + t),
      onDatasetChange: () => events.push('dataset')
    };
    const keyOf = (r: Row): string => r.id;
    const a: Row = { id: 'a', likes: 1 };
    const b: Row = { id: 'b', likes: 2 };
    const c: Row = { id: 'c', likes: 3 };
    const ds = new ArrayDataSource<Row>();
    ds.registerDataChangeListener(listener as unknown as DataChangeListener);

    // Initial populate -> reload
    ds.sync([a, b], keyOf);
    assert.deepEqual(events, ['reload']);
    assert.equal(ds.totalCount(), 2);

    // Identical refs & keys -> silent no-op
    events.length = 0;
    ds.sync([a, b], keyOf);
    assert.deepEqual(events, []);

    // Tail pagination append -> surgical onDataAdd only
    events.length = 0;
    ds.sync([a, b, c], keyOf);
    assert.deepEqual(events, ['add:2']);
    assert.equal(ds.getData(2).id, 'c');

    // In-place item mutation (like toggle) -> surgical onDataChange
    events.length = 0;
    const b2: Row = { id: 'b', likes: 3 };
    ds.sync([a, b2, c], keyOf);
    assert.deepEqual(events, ['change:1']);
    assert.equal(ds.getData(1).likes, 3);

    // Reorder/delete -> full reload
    events.length = 0;
    ds.sync([c, a], keyOf);
    assert.deepEqual(events, ['reload']);
    assert.equal(ds.totalCount(), 2);
  });

  it('computes accurate visible slice and top/bottom spacer heights for long variable-height columns', () => {
    // Short list below threshold mounts everything with zero spacers
    const shortWin = computeVariableViewportWindow([100, 120, 140], 10, 0, 800, 400, 14);
    assert.deepEqual(shortWin, { startIdx: 0, endIdx: 3, topSpacerVp: 0, bottomSpacerVp: 0 });

    // 40 cards of 200vp + 10vp gap = 210vp pitch -> total 8390vp
    const heights: number[] = new Array<number>(40).fill(200);
    const mid = computeVariableViewportWindow(heights, 10, 3000, 800, 400, 14);
    assert.ok(mid.startIdx > 8 && mid.startIdx <= 13, 'unmounts cards well above viewport: ' + mid.startIdx);
    assert.ok(mid.endIdx >= 19 && mid.endIdx < 26, 'unmounts cards well below viewport: ' + mid.endIdx);
    assert.ok(mid.topSpacerVp > 2000, 'top spacer preserves scroll offset');
    assert.ok(mid.bottomSpacerVp > 2000, 'bottom spacer preserves scrollbar height');

    // Total height (topSpacer + gap + mountedCards + gap + bottomSpacer) matches original total height
    const mountedCount = mid.endIdx - mid.startIdx;
    const mountedH = mountedCount * 200 + (mountedCount - 1) * 10;
    const reconstructedTotal = mid.topSpacerVp + 10 + mountedH + 10 + mid.bottomSpacerVp;
    const exactTotal = 40 * 200 + 39 * 10;
    assert.equal(reconstructedTotal, exactTotal);
  });
});

describe('Unified CommentThreadHelpers (Player / Story / Dynamic / Article)', () => {
  const mkComment = (rpid: string, overrides: Partial<CommentItem> = {}): CommentItem => ({
    rpid,
    oid: '10001',
    type: 1,
    mid: 42,
    uname: 'User' + rpid,
    avatar: '',
    level: 5,
    content: 'hello ' + rpid,
    likeCount: 10,
    replyCount: 3,
    isLiked: false,
    ctime: 1700000000,
    location: '',
    isTop: false,
    isUpOwner: false,
    subReplies: [],
    aiBotScore: 0.72,
    aiBotReason: 'pattern',
    dialogRpid: 'dlg_' + rpid,
    ...overrides
  });

  it('applies optimistic like/dislike with mutual exclusion, preserves optional metadata, and cleanly reverts', () => {
    const list: CommentItem[] = [mkComment('1', { isDisliked: true, likeCount: 5 }), mkComment('2')];
    const liked = applyOptimisticCommentLike(list, '1');
    assert.equal(liked.found, true);
    assert.equal(liked.nextLiked, true);
    assert.equal(liked.list[0].isLiked, true);
    assert.equal(liked.list[0].isDisliked, false, 'liking clears dislike');
    assert.equal(liked.list[0].likeCount, 6);
    assert.equal(liked.list[0].aiBotScore, 0.72, 'optional AI metadata preserved');
    assert.equal(liked.list[0].dialogRpid, 'dlg_1', 'dialogRpid preserved');

    const reverted = revertOptimisticCommentLike(liked.list, '1', liked.prevLiked, liked.prevLikeCount, liked.prevDisliked);
    assert.equal(reverted[0].isLiked, false);
    assert.equal(reverted[0].isDisliked, true);
    assert.equal(reverted[0].likeCount, 5);

    const liked2 = applyOptimisticCommentLike([mkComment('3', { likeCount: 1 })], '3');
    const dis = applyOptimisticCommentDislike(liked2.list, '3');
    assert.equal(dis.list[0].isDisliked, true);
    assert.equal(dis.list[0].isLiked, false, 'disliking clears like');
    assert.equal(dis.list[0].likeCount, 1, 'disliking decrements prior like');
    const revDis = revertOptimisticCommentDislike(dis.list, '3', dis.prevDisliked, dis.prevLiked, dis.prevLikeCount);
    assert.equal(revDis[0].isLiked, true);
    assert.equal(revDis[0].likeCount, 2);
  });

  it('merges paginated comments, formats sub-replies, resolves delete/jump targets, and tracks owner replies', () => {
    const c1 = mkComment('1', { mid: 99, subReplies: [mkComment('11', { mid: 777 })] });
    const c2 = mkComment('2', { mid: 777, isUpOwner: false });
    const merged = mergeUniqueComments([c1], [c1, c2]);
    assert.equal(merged.added, 1);
    assert.deepEqual(merged.merged.map((x: CommentItem) => x.rpid), ['1', '2']);

    assert.equal(formatSubReplyContent('nice', null), 'nice');
    assert.equal(formatSubReplyContent('nice', c2), '回复 @User2 :nice');
    assert.equal(isCommentByOwner(c2, 777), true);
    assert.equal(hasOwnerReplied(c1, 777), true);
    assert.equal(hasOwnerReplied(c2, 777), false);

    assert.deepEqual(resolveCommentDeleteTarget(mkComment('x', { oid: '', type: 0 }), '555', 17), { oid: '555', type: 17 });
    const jump = resolveCommentJumpMatch([c1, c2], 'root', '2');
    assert.equal(jump.matchedIdx, 1);
    assert.equal(jump.matchedSub?.rpid, '2');

    const withPrepend = prependCommentIfMissing([c1], c2);
    assert.deepEqual(withPrepend.map((x: CommentItem) => x.rpid), ['2', '1']);
    assert.equal(prependCommentIfMissing(withPrepend, c1).length, 2);
    assert.equal(removeCommentByRpid(withPrepend, '2').length, 1);
    assert.equal(decrementSubReplyCount([c1], '1')[0].replyCount, 2);
    assert.deepEqual(toggleIdInList(['a'], 'b'), ['a', 'b']);
    assert.deepEqual(toggleIdInList(['a', 'b'], 'a'), ['b']);
    assert.equal(isLongCommentText('a'.repeat(140)), true);
    assert.equal(isLongCommentText('short'), false);
  });
});

describe('20. Split API domain facades (BiliApiJson, BiliVideoApi, BiliUserApi)', () => {
  it('coerces JSON fields safely, parses DASH tracks, and signs app params deterministically', () => {
    assert.deepEqual(asObj({ a: 1 }), { a: 1 });
    assert.equal(asObj([1, 2]), null);
    assert.equal(asObj('x'), null);
    assert.equal(asNum('42', 7), 42);
    assert.equal(asNum('bad', 7), 7);
    assert.equal(asStr(123), '123');
    assert.equal(asStr(undefined), '');

    const signed = signBiliAppParams({ mid: '12345', pn: '1' });
    assert.equal(signed['mid'], '12345');
    assert.equal(signed['mobi_app'], 'android');
    assert.equal(typeof signed['sign'], 'string');
    assert.equal(signed['sign'].length, 32);

    const track = parseDashTrack({
      id: 125,
      base_url: 'https://cdn.example/v.m4s',
      backup_url: ['https://bak.example/v.m4s'],
      bandwidth: 8000000,
      mime_type: 'video/mp4',
      codecs: 'hev1.2.4.L150.90',
      width: 3840,
      height: 2160,
      frame_rate: '60',
      segment_base: { initialization: '0-999', index_range: '1000-2000' }
    });
    assert.ok(track !== null);
    assert.equal(track.id, 125);
    assert.equal(track.label, 'HDR 真彩');
    assert.equal(track.initRange, '0-999');
    assert.equal(track.backupUrls.length, 1);
    assert.equal(parseDashTrack({ id: 80 }), null);
  });

  it('preserves BiliVideoApi/BiliUserApi facade re-exports, live lastCommentError sync, and sub-dialog helpers', () => {
    assert.equal(typeof BiliVideoApi.fetchComments, 'function');
    assert.equal(typeof BiliVideoApi.fetchBangumiDetail, 'function');
    assert.equal(typeof BiliVideoApi.fetchLivePlayInfo, 'function');
    assert.equal(typeof BiliVideoApi.likeVideoDetailed, 'function');
    assert.equal(typeof BiliUserApi.fetchDynamicFeed, 'function');
    assert.equal(typeof BiliUserApi.fetchWhisperSessionsResult, 'function');
    assert.equal(typeof BiliUserApi.fetchFavFoldersDetailed, 'function');
    assert.equal(typeof BiliUserApi.fetchUpSpaceInfo, 'function');
    assert.equal(typeof BiliDynamicApi.fetchDynamicFeed, 'function');
    assert.equal(typeof BiliMessageApi.fetchWhisperSessionsResult, 'function');
    assert.equal(typeof BiliFavoriteApi.fetchFavFoldersDetailed, 'function');
    assert.equal(typeof BiliUpSpaceApi.fetchUpSpaceInfo, 'function');

    BiliCommentApi.lastCommentError = 'err-sync-test';
    assert.equal(BiliVideoApi.lastCommentError, 'err-sync-test');
    BiliVideoApi.lastCommentError = '';
    assert.equal(BiliCommentApi.lastCommentError, '');

    const c: CommentItem = {
      rpid: '200',
      oid: '1',
      type: 1,
      mid: 1,
      uname: 'u',
      avatar: '',
      content: 'hi',
      likeCount: 0,
      replyCount: 0,
      isLiked: false,
      ctime: 0,
      location: '',
      isTop: false,
      isUpOwner: false,
      subReplies: [],
      parentRpid: '100',
      dialogRpid: '100'
    };
    assert.equal(resolveCommentDialogId(c, '10'), '100');
    assert.equal(canViewSubDialog(c, '10', [c]), true);
  });
});

describe('21. Domain-scoped PrefsStore revision channels & ThemeAppearance single derived source', () => {
  it('routes every single domain edit to its narrow channel without leaking across domains', () => {
    const base = defaultAppSettings();
    assert.equal(computeChangedPrefsDomains(null, base).any, true);
    assert.equal(computeChangedPrefsDomains(base, defaultAppSettings()).any, false);

    const dm = defaultAppSettings();
    dm.danmakuOpacity = 0.55;
    const dmDiff = computeChangedPrefsDomains(base, dm);
    assert.deepEqual(dmDiff, {
      appearance: false, danmaku: true, playback: false, filter: false, general: false, upRemarks: false, any: true
    });

    const pb = defaultAppSettings();
    pb.wifiQuality = 125;
    const pbDiff = computeChangedPrefsDomains(base, pb);
    assert.deepEqual(pbDiff, {
      appearance: false, danmaku: false, playback: true, filter: false, general: false, upRemarks: false, any: true
    });

    const flt = defaultAppSettings();
    flt.aiCommentThreshold = 42;
    const fltDiff = computeChangedPrefsDomains(base, flt);
    assert.deepEqual(fltDiff, {
      appearance: false, danmaku: false, playback: false, filter: true, general: false, upRemarks: false, any: true
    });

    const app = defaultAppSettings();
    app.materialQuality = 'soft';
    const appDiff = computeChangedPrefsDomains(base, app);
    assert.deepEqual(appDiff, {
      appearance: true, danmaku: false, playback: false, filter: false, general: false, upRemarks: false, any: true
    });

    const gen = defaultAppSettings();
    gen.mineShowWatchLaterPreview = false;
    const genDiff = computeChangedPrefsDomains(base, gen);
    assert.deepEqual(genDiff, {
      appearance: false, danmaku: false, playback: false, filter: false, general: true, upRemarks: false, any: true
    });

    const rm = defaultAppSettings();
    rm.upRemarks = { '42': 'TestUP' };
    const rmDiff = computeChangedPrefsDomains(base, rm);
    assert.deepEqual(rmDiff, {
      appearance: false, danmaku: false, playback: false, filter: false, general: false, upRemarks: true, any: true
    });

    // Sanity check key field classifications
    assert.equal(classifyPrefsFieldDomain('pureBlackDark'), 'appearance');
    assert.equal(classifyPrefsFieldDomain('danmakuBlockedWords'), 'danmaku');
    assert.equal(classifyPrefsFieldDomain('subtitleBottomOffsetFs'), 'playback');
    assert.equal(classifyPrefsFieldDomain('dafeiyuTier'), 'filter');
    assert.equal(classifyPrefsFieldDomain('mineCardOrder'), 'general');
  });

  it('isolates in-place mutations on PrefsStore.settings() and bumps only the modified domain rev', () => {
    const initial = defaultAppSettings();
    PrefsStore.saveSettings(initial);
    const revBefore = {
      dm: Number(AppStorage.get(StorageKeys.DANMAKU_REV) ?? 0),
      pb: Number(AppStorage.get(StorageKeys.PLAYBACK_REV) ?? 0),
      flt: Number(AppStorage.get(StorageKeys.FILTER_REV) ?? 0),
      gen: Number(AppStorage.get(StorageKeys.GENERAL_REV) ?? 0),
      up: Number(AppStorage.get(StorageKeys.UP_REMARK_REV) ?? 0),
      app: Number(AppStorage.get(StorageKeys.APPEARANCE_REV) ?? 0),
      all: Number(AppStorage.get(StorageKeys.SETTINGS_REV) ?? 0)
    };

    // Mutate the live reference returned by PrefsStore.settings() just like settings pages do
    const live = PrefsStore.settings();
    live.danmakuOpacity = 0.62;
    PrefsStore.saveSettings(live);

    assert.ok(Number(AppStorage.get(StorageKeys.DANMAKU_REV)) > revBefore.dm, 'danmakuRev bumped');
    assert.ok(Number(AppStorage.get(StorageKeys.SETTINGS_REV)) > revBefore.all, 'settingsRev bumped');
    assert.equal(Number(AppStorage.get(StorageKeys.PLAYBACK_REV)), revBefore.pb, 'playbackRev untouched');
    assert.equal(Number(AppStorage.get(StorageKeys.FILTER_REV)), revBefore.flt, 'filterRev untouched');
    assert.equal(Number(AppStorage.get(StorageKeys.GENERAL_REV)), revBefore.gen, 'generalRev untouched');
    assert.equal(Number(AppStorage.get(StorageKeys.UP_REMARK_REV)), revBefore.up, 'upRemarkRev untouched');
    assert.equal(Number(AppStorage.get(StorageKeys.APPEARANCE_REV)), revBefore.app, 'appearanceRev untouched');
  });

  it('derives ThemeAppearanceSnapshot atomically and suppresses no-op appearance churn', () => {
    resetThemeAppearanceCacheForTest();
    const s1 = buildThemeAppearanceSnapshot(null, {
      themeMode: 'dark',
      themeDark: true,
      pureBlackDark: true,
      materialQuality: 'smooth',
      dockGlassStrength: 150,
      accentId: 'blue',
      accentHex: '#5B8CFF'
    });
    assert.equal(s1.hdsOn, false, 'smooth quality derives hdsOn=false');
    assert.equal(s1.themeBg, '#000000', 'dark + pureBlack derives OLED black');
    assert.equal(s1.dockGlassStrength, 100, 'glass strength clamped to 100');
    assert.equal(s1.rev, 1);

    const s2 = buildThemeAppearanceSnapshot(s1, { materialQuality: 'smooth', themeDark: true });
    assert.equal(themeAppearanceEqual(s1, s2), true);
    assert.equal(s2.rev, 1, 'identical patch keeps rev unchanged');

    assert.equal(publishThemeAppearancePatch({ themeMode: 'light', themeDark: false, materialQuality: 'exquisite' }), true);
    const snap = currentThemeAppearanceSnapshot();
    assert.equal(snap.themeDark, false);
    assert.equal(snap.hdsOn, true);
    assert.equal(snap.themeBg, '#F4F6F9');
    assert.equal(publishThemeAppearancePatch({ themeMode: 'light', themeDark: false, materialQuality: 'exquisite' }), false);
  });
});

describe('22. PlaybackTransport & SystemMediaBridge state machines (Dolby/HDR, Premature EOF, #329/#396 bg-resume)', () => {
  const mkTrack = (id: number, codecs: string, w: number = 3840, h: number = 2160): any => ({
    id,
    label: String(id),
    baseUrl: `https://cdn.example/${id}_${codecs}.m4s`,
    backupUrls: [],
    bandwidth: id * 10000,
    mimeType: 'video/mp4',
    codecs,
    width: w,
    height: h,
    frameRate: '60',
    initRange: '0-100',
    indexRange: '101-200'
  });

  it('enforces strict 126 -> 125 -> 120 Dolby Vision/HDR fallback and keeps 125 on Stage 1 proxy retry', () => {
    const cfg = defaultAppSettings();
    cfg.hdrPlayEnabled = true;
    const t126 = mkTrack(126, 'dvh1.05.06');
    const t125Av1 = mkTrack(125, 'av01.0.12M.10.0.110.09.16.09.0');
    const t125Hevc = mkTrack(125, 'hev1.2.4.L153.90');
    const t120Hevc = mkTrack(120, 'hev1.1.6.L150.90');
    const t80Avc = mkTrack(80, 'avc1.640032', 1920, 1080);
    const pool = [t126, t125Av1, t125Hevc, t120Hevc, t80Avc];

    // Non-DV HDR screen: requesting 126 MUST degrade to 125 HEVC, NOT skip to 120
    const pickedHdr = PlaybackTransport.pickBestVideoTrack(pool, 126, 'auto', false, true, false, false, true);
    assert.equal(pickedHdr.id, 125);
    assert.equal(PlaybackTransport.codecFamilyOf(pickedHdr.codecs), 'hevc10');

    // SDR screen: requesting 126 degrades cleanly to 120 SDR
    const pickedSdr = PlaybackTransport.pickBestVideoTrack(pool, 126, 'auto', false, true, false, false, false);
    assert.equal(pickedSdr.id, 120);

    // Runtime HDR fallback chain: 126 -> 125 HEVC -> 120 SDR
    const fb1 = PlaybackTransport.pickHdrFallbackTrack(pool, t126, 'auto', cfg, true);
    assert.equal(fb1?.id, 125);
    const fb2 = PlaybackTransport.pickHdrFallbackTrack(pool, t125Av1, 'auto', cfg, true);
    assert.equal(fb2?.id, 125);
    assert.equal(PlaybackTransport.codecFamilyOf(fb2!.codecs), 'hevc10');
    const fb3 = PlaybackTransport.pickHdrFallbackTrack(pool, t125Hevc, 'auto', cfg, true);
    assert.equal(fb3?.id, 120);

    // Stage 1 proxy retry on 125 keeps 125 HEVC instead of dropping to 1080P AVC
    const bundle: any = { dashVideos: pool, dashAudios: [], directUrl: '', durationMs: 600000, availableQualities: [] };
    const s1 = PlaybackTransport.pickStage1SafeTrack(bundle, [t125Av1], null, cfg, false, 125, false, true);
    assert.equal(s1.id, 125);
    assert.equal(PlaybackTransport.codecFamilyOf(s1.codecs), 'hevc10');
  });

  it('catches mid-stream and snap-to-duration premature EOF without blocking genuine completion', () => {
    const base = {
      liveStreamMode: false,
      totalDurMs: 600000,
      hadUpstreamErr: false,
      nativeCurMs: 120000,
      lastKnownPosMs: 120000,
      seekPending: false,
      seekTargetMs: -1,
      firstFrameEmitted: true,
      lastPosWallTs: 100000,
      currentSpeed: 1.0,
      resumeAnchorPosMs: -1,
      resumeStartedTs: 0,
      resumeGuardUntilTs: 0,
      nowTs: 102000
    };
    assert.equal(evaluatePrematureCompletedState(base), 120000, 'mid-stream EOF recovers at 120s');
    assert.equal(
      evaluatePrematureCompletedState({ ...base, nativeCurMs: 600000 }),
      120000,
      'snap-to-duration EOF within 2s wall time recovers at 120s'
    );
    assert.equal(
      evaluatePrematureCompletedState({
        ...base,
        nativeCurMs: 600000,
        lastKnownPosMs: 598000,
        resumeAnchorPosMs: 90000,
        resumeStartedTs: 100000,
        resumeGuardUntilTs: 108000,
        nowTs: 102000
      }),
      90000,
      'lock-screen resume guard blocks false EOF jump'
    );
    assert.equal(
      evaluatePrematureCompletedState({ ...base, nativeCurMs: 597500, lastKnownPosMs: 597500 }),
      -1,
      'genuine end-of-video completes normally'
    );
    assert.equal(evaluatePrematureCompletedState({ ...base, liveStreamMode: true }), -1, 'live stream bypasses VOD EOF guard');
  });

  it('enforces foreground-return, AVSession cast-video invariant, and 9800005 bg-task recovery rules', () => {
    const fgBase = {
      needSurface: true,
      hasSurface: true,
      nativeState: 'paused',
      needRebuild: false,
      hasRecoverableSource: true,
      userPausedIntent: false,
      bgInterruptedByAudioFocus: false,
      pausedForBgDisabled: false,
      autoResumeOnForeground: true,
      wasPlayingBeforeBg: true,
      needsForegroundRecover: false
    };
    // #396 listen-video mode (no surface needed) resumes cleanly when returning to foreground
    assert.equal(decideForegroundReturn({ ...fgBase, needSurface: false, hasSurface: false }).action, 'resume_playing');
    // Video mode waiting for XComponent surface defers resume cleanly
    assert.equal(decideForegroundReturn({ ...fgBase, hasSurface: false }).action, 'defer_surface');
    // Explicit user pause or audio focus loss never auto-resumes
    assert.equal(decideForegroundReturn({ ...fgBase, userPausedIntent: true }).action, 'stay_paused');
    assert.equal(decideForegroundReturn({ ...fgBase, bgInterruptedByAudioFocus: true }).action, 'stay_paused');
    // Paused for bgPlay=false honors autoResumeOnForeground toggle
    assert.equal(decideForegroundReturn({ ...fgBase, pausedForBgDisabled: true, autoResumeOnForeground: false }).action, 'stay_paused');
    assert.equal(decideForegroundReturn({ ...fgBase, pausedForBgDisabled: true, autoResumeOnForeground: true }).action, 'resume_playing');
    // Dead local proxy rebuilds source if resuming, or marks rebuild-on-play if paused
    assert.equal(decideForegroundReturn({ ...fgBase, needRebuild: true }).action, 'rebuild_source');
    assert.equal(decideForegroundReturn({ ...fgBase, needRebuild: true, userPausedIntent: true }).action, 'mark_rebuild_paused');

    // Cast picker invariant: requireVideoForCast ALWAYS demands 'video' session
    assert.equal(decideAvSessionInitType(true, true, true, true, false), 'video');
    assert.equal(shouldRebuildSessionForCast(true, false, 'audio'), true);
    assert.equal(shouldRebuildSessionForCast(true, false, 'video'), false);
    assert.equal(decideAvSessionInitType(false, true, false, true, false), 'audio');
    assert.equal(shouldDowngradeSessionToAudio(true, false, true, 'video'), false);
    assert.equal(shouldDowngradeSessionToAudio(false, false, true, 'video'), true);

    // 9800005 recovery never kills active bg keep-alive task in background unless confirmed suspended-only
    assert.equal(
      decideBgTask9800005Recovery({ hasActiveTasksAfter: false, appInBackground: true, confirmedSuspendedOnly: false, querySucceeded: false, wasRunningBefore: true }),
      'preserve_bg_state'
    );
    assert.equal(
      decideBgTask9800005Recovery({ hasActiveTasksAfter: false, appInBackground: true, confirmedSuspendedOnly: true, querySucceeded: true, wasRunningBefore: true }),
      'stop_and_retry'
    );

    // AVSession command mask & skip interval
    assert.equal(computeAvSessionCommandMask(true, true, true), 0);
    assert.equal(computeAvSessionCommandMask(false, true, true), 31);
    assert.equal(resolveAvSessionSkipIntervalMs(15, 10), 15000);
    assert.equal(resolveAvSessionSkipIntervalMs(15000, 10), 15000);
    assert.equal(resolveAvSessionSkipIntervalMs(undefined, 30), 30000);
  });
});

// ============================================================================
// Suite 23: LivePlayerPage Decoupling & LivePlayerHelpers Pure Logic
// ============================================================================
describe('Suite 23: LivePlayerPage Decoupling & LivePlayerHelpers', () => {
  it('resolves live quality options, badges, danmaku filters, SC lifecycle, and anchor subtitles', () => {
    assert.deepEqual(resolveLiveQualityOptions([]), DEFAULT_LIVE_QUALITIES);
    const custom = [{ qn: 10000, desc: '原画PRO' }, { qn: 250, desc: '超清' }];
    assert.deepEqual(resolveLiveQualityOptions(custom), custom);
    assert.equal(resolveLiveQualityBadge(custom, 10000), '原画PRO');
    assert.equal(resolveLiveQualityBadge(custom, 400), '蓝光');
    assert.equal(resolveLiveQualityBadge([], 30000), '杜比');

    const dm = { id: '1', uid: 7788, uname: 'test', content: '买一送一 广告', colorHex: '#FFFFFF' };
    assert.equal(isLiveDanmakuBlocked(dm, ['广告'], []), true);
    assert.equal(isLiveDanmakuBlocked(dm, [], ['live_7788']), true);
    assert.equal(isLiveDanmakuBlocked({ ...dm, isSelf: true }, ['广告'], ['live_7788']), false, 'self danmaku is never blocked');
    assert.equal(isLiveDanmakuBlocked(dm, ['无关'], ['live_9999']), false);

    const dismissed = new Set<string>(['sc_ban']);
    const sc1 = { id: 'sc_1', uname: 'A', uid: 1, face: '', price: 30, message: 'hi', bgColor: '#2A60B2', timeSec: 60 };
    const scBan = { ...sc1, id: 'sc_ban' };
    const sc2 = { ...sc1, id: 'sc_2', price: 100 };
    const m0 = mergeLiveSuperChat([], scBan, 1000, dismissed);
    assert.equal(m0.length, 0, 'dismissed SC is ignored');
    const m1 = mergeLiveSuperChat([], sc1, 1000, dismissed, 8000, 2);
    assert.equal(m1.length, 1);
    assert.equal(m1[0].expiresAtMs, 9000);
    const m2 = mergeLiveSuperChat(m1, sc2, 2000, dismissed, 8000, 2);
    assert.deepEqual(m2.map((x) => x.id), ['sc_2', 'sc_1']);
    assert.deepEqual(pruneExpiredLiveSuperChats(m2, 9500).map((x) => x.id), ['sc_2']);

    assert.equal(computeLiveAnchorSubtitle('英雄联盟', 125000, '冲分', '主播A', 123), '英雄联盟 · 12.5万粉丝');
    assert.equal(computeLiveAnchorSubtitle('', -1, '深夜电台', '主播A', 123), '深夜电台');
    assert.equal(computeLiveAnchorSubtitle('', -1, '主播A', '主播A', 123), '点击查看主播个人主页');
    assert.equal(computeLiveAnchorSubtitle('', -1, '', '', 0), '正在加载主播信息...');
  });

  it('enforces PlayerPage/LivePlayerPage decoupling and Index route dispatch invariants', () => {
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const liveSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');
    const indexSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/pages/Index.ets'), 'utf8');

    assert.equal(playerSrc.includes('LiveWsClient'), false, 'PlayerPage must not import LiveWsClient');
    assert.equal(playerSrc.includes('PlayerLivePanelView'), false, 'PlayerPage must not render PlayerLivePanelView');
    assert.equal(playerSrc.includes('PlayerLiveSuperChatBanner'), false, 'PlayerPage must not render PlayerLiveSuperChatBanner');
    assert.equal(playerSrc.includes('PlayerFansMedalSheetView'), false, 'PlayerPage must not render PlayerFansMedalSheetView');

    assert.equal(indexSrc.includes("import { LivePlayerPage } from '../feature/live/LivePlayerPage';"), true, 'Index must import LivePlayerPage');
    assert.equal(indexSrc.includes('LivePlayerPage({ param: param as PlayerRouteParam })'), true, 'Index must dispatch isLive to LivePlayerPage');

    assert.equal(liveSrc.includes('new PlayerSessionScope()'), true, 'LivePlayerPage must manage timers via PlayerSessionScope');
    assert.equal(/\bset(?:Timeout|Interval)\s*\(/.test(liveSrc), false, 'LivePlayerPage must not use raw setTimeout/setInterval');
    for (const anchor of ['live_player_more_btn', 'player_fs_toggle_btn_live', 'live_play_pause_btn', 'live_player_back_btn', 'live_fs_anchor_pill']) {
      assert.equal(liveSrc.includes(`'${anchor}'`), true, `LivePlayerPage missing QA anchor: ${anchor}`);
    }
  });
});

// ============================================================================
// Suite 24: Root Exit Confirmation Modes & Double-Back Policy (#422)
// ============================================================================
describe('Suite 24: Root Exit Confirmation Modes & Double-Back Policy (#422)', () => {
  it('defaults to dialog mode and migrates legacy exitConfirmDialog cleanly', () => {
    const def = defaultAppSettings();
    assert.equal(def.exitConfirmMode, EXIT_CONFIRM_DIALOG);
    assert.equal(def.exitConfirmDialog, true);

    assert.equal(normalizeExitConfirmMode(undefined, true), EXIT_CONFIRM_DIALOG);
    assert.equal(normalizeExitConfirmMode('', true), EXIT_CONFIRM_DIALOG);
    assert.equal(normalizeExitConfirmMode(undefined, false), EXIT_CONFIRM_DIRECT);
    assert.equal(normalizeExitConfirmMode('unknown_val', false), EXIT_CONFIRM_DIRECT);
    assert.equal(normalizeExitConfirmMode('double_back', true), EXIT_CONFIRM_DOUBLE_BACK);
    assert.equal(normalizeExitConfirmMode('double_back', false), EXIT_CONFIRM_DOUBLE_BACK);
    assert.equal(normalizeExitConfirmMode('dialog', false), EXIT_CONFIRM_DIALOG);
    assert.equal(normalizeExitConfirmMode('direct', true), EXIT_CONFIRM_DIRECT);

    assert.equal(classifyPrefsFieldDomain('exitConfirmMode'), 'general');
    assert.equal(classifyPrefsFieldDomain('exitConfirmDialog'), 'general');
    const changed = computeChangedPrefsDomains(
      { ...def, exitConfirmMode: EXIT_CONFIRM_DIALOG },
      { ...def, exitConfirmMode: EXIT_CONFIRM_DOUBLE_BACK }
    );
    assert.equal(changed.general, true);
    assert.equal(changed.playback, false);
    assert.equal(changed.appearance, false);
  });

  it('evaluates dialog, direct, and double-back timing window & clock-rollback invariants', () => {
    assert.deepEqual(evaluateRootBackExit(EXIT_CONFIRM_DIALOG, 10000, 0), {
      action: 'dialog',
      nextLastBackAt: 0
    });
    assert.deepEqual(evaluateRootBackExit(EXIT_CONFIRM_DIRECT, 10000, 0), {
      action: 'exit_now',
      nextLastBackAt: 0
    });

    // Double-back: 1st swipe warns and arms timer
    const first = evaluateRootBackExit(EXIT_CONFIRM_DOUBLE_BACK, 10000, 0, DOUBLE_BACK_EXIT_WINDOW_MS);
    assert.deepEqual(first, { action: 'toast_warn', nextLastBackAt: 10000 });

    // 2nd swipe within window exits immediately and clears timer
    const secondQuick = evaluateRootBackExit(EXIT_CONFIRM_DOUBLE_BACK, 10800, first.nextLastBackAt, DOUBLE_BACK_EXIT_WINDOW_MS);
    assert.deepEqual(secondQuick, { action: 'exit_now', nextLastBackAt: 0 });

    // Exact boundary (delta === windowMs) still exits
    const secondExact = evaluateRootBackExit(EXIT_CONFIRM_DOUBLE_BACK, 12000, 10000, DOUBLE_BACK_EXIT_WINDOW_MS);
    assert.deepEqual(secondExact, { action: 'exit_now', nextLastBackAt: 0 });

    // Expired window (delta > windowMs) warns again and re-arms
    const secondExpired = evaluateRootBackExit(EXIT_CONFIRM_DOUBLE_BACK, 12001, 10000, DOUBLE_BACK_EXIT_WINDOW_MS);
    assert.deepEqual(secondExpired, { action: 'toast_warn', nextLastBackAt: 12001 });

    // Clock rollback never causes accidental exit
    const rollback = evaluateRootBackExit(EXIT_CONFIRM_DOUBLE_BACK, 9500, 10000, DOUBLE_BACK_EXIT_WINDOW_MS);
    assert.deepEqual(rollback, { action: 'toast_warn', nextLastBackAt: 9500 });

    // Labels, subtitles, and toast texts are non-empty and distinct
    assert.equal(exitConfirmModeShortLabel(EXIT_CONFIRM_DIALOG), '确认弹框');
    assert.equal(exitConfirmModeShortLabel(EXIT_CONFIRM_DOUBLE_BACK), '两次侧滑退出');
    assert.equal(exitConfirmModeShortLabel(EXIT_CONFIRM_DIRECT), '直接退出');
    assert.ok(DOUBLE_BACK_EXIT_TOAST_TEXT.includes('退出'));
    assert.ok(exitConfirmModeSubtitle(EXIT_CONFIRM_DOUBLE_BACK).includes('2 秒'));
    assert.ok(exitConfirmModeToastFeedback(EXIT_CONFIRM_DOUBLE_BACK).includes('连续两次侧滑退出'));
  });

  it('exposes exit confirm search keywords and QA anchors in SettingsPage/Index', () => {
    const item = SETTINGS_SEARCH_INDEX.find((x) => x.id === 'sr_exit_confirm');
    assert.ok(item !== undefined, 'sr_exit_confirm must exist in SettingsRegistry');
    assert.ok(matchSettingsSearchRank(item!, '侧滑退出', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '连续两次', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '退出弹框', false, false) > 0);

    const settingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPage.ets'), 'utf8');
    const indexSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/pages/Index.ets'), 'utf8');
    assert.equal(settingsSrc.includes("'settings_exit_confirm_row'"), true, 'SettingsPage missing settings_exit_confirm_row anchor');
    assert.equal(settingsSrc.includes("'settings_exit_confirm_sheet'"), true, 'SettingsPage missing settings_exit_confirm_sheet anchor');
    assert.equal(indexSrc.includes('evaluateRootBackExit('), true, 'Index must delegate root back exit to evaluateRootBackExit');
  });
});

// ============================================================================
// Suite 25: Sub-Reply Sort Modes, Time-Asc Switch, Reverse Pagination & Unified Controller (#355)
// ============================================================================
describe('Suite 25: Sub-Reply Sort Modes, Time-Asc Switch, Reverse Pagination & Unified Controller (#355)', () => {
  const mkSub = (rpid: string, ctime: number, likeCount: number): CommentItem => ({
    rpid,
    oid: '170001',
    type: 1,
    mid: 100,
    uname: 'U' + rpid,
    avatar: '',
    level: 4,
    content: 'reply ' + rpid,
    likeCount,
    replyCount: 0,
    isLiked: false,
    ctime,
    location: '',
    isTop: false,
    isUpOwner: false,
    subReplies: []
  });

  it('defaults to preserving legacy behavior, normalizes on save, and routes subReplyTimeAsc strictly to filter domain', () => {
    const def = defaultAppSettings();
    assert.equal(def.subReplySortMode, SUB_REPLY_SORT_DEFAULT);
    assert.equal(def.subReplyTimeAsc, false, 'default must preserve existing descending time behavior');

    assert.equal(classifyPrefsFieldDomain('subReplySortMode'), 'filter');
    assert.equal(classifyPrefsFieldDomain('subReplyTimeAsc'), 'filter');
    const changed = computeChangedPrefsDomains(
      { ...def, subReplyTimeAsc: false },
      { ...def, subReplyTimeAsc: true }
    );
    assert.equal(changed.filter, true);
    assert.equal(changed.playback, false);
    assert.equal(changed.appearance, false);
    assert.equal(changed.general, false);

    // Sync through PrefsStore.saveSettings updates AppStorage keys & normalizes invalid sort modes
    const live = PrefsStore.settings();
    live.subReplyTimeAsc = true;
    live.subReplySortMode = SUB_REPLY_SORT_TIME_ASC;
    PrefsStore.saveSettings(live);
    assert.equal(AppStorage.get(StorageKeys.SUB_REPLY_TIME_ASC), true);
    assert.equal(AppStorage.get(StorageKeys.SUB_REPLY_SORT_MODE), SUB_REPLY_SORT_TIME_ASC);

    const invalid = PrefsStore.settings();
    invalid.subReplySortMode = 99;
    PrefsStore.saveSettings(invalid);
    assert.equal(PrefsStore.settings().subReplySortMode, SUB_REPLY_SORT_DEFAULT);
    assert.equal(AppStorage.get(StorageKeys.SUB_REPLY_SORT_MODE), SUB_REPLY_SORT_DEFAULT);

    // Restore default after test
    PrefsStore.saveSettings(defaultAppSettings());
  });

  it('normalizes, resolves, and toggles sub-reply sort modes accurately', () => {
    assert.equal(normalizeSubReplySortMode(0), SUB_REPLY_SORT_DEFAULT);
    assert.equal(normalizeSubReplySortMode(1), SUB_REPLY_SORT_TIME_ASC);
    assert.equal(normalizeSubReplySortMode(2), SUB_REPLY_SORT_TIME_DESC);
    assert.equal(normalizeSubReplySortMode(3), SUB_REPLY_SORT_HOT);
    assert.equal(normalizeSubReplySortMode(99), SUB_REPLY_SORT_DEFAULT);
    assert.equal(normalizeSubReplySortMode(undefined), SUB_REPLY_SORT_DEFAULT);

    // Global resolution respects subReplyTimeAsc for legacy storedMode=2 without breaking default=0 or hot=3
    assert.equal(resolveEffectiveSubReplySort(0, false), SUB_REPLY_SORT_DEFAULT);
    assert.equal(resolveEffectiveSubReplySort(0, true), SUB_REPLY_SORT_DEFAULT);
    assert.equal(resolveEffectiveSubReplySort(3, true), SUB_REPLY_SORT_HOT);
    assert.equal(resolveEffectiveSubReplySort(2, false), SUB_REPLY_SORT_TIME_DESC);
    assert.equal(resolveEffectiveSubReplySort(2, true), SUB_REPLY_SORT_TIME_ASC);
    assert.equal(resolveEffectiveSubReplySort(1, false), SUB_REPLY_SORT_TIME_ASC);
    // Explicit override always wins over global settings
    assert.equal(resolveEffectiveSubReplySort(0, false, SUB_REPLY_SORT_TIME_ASC), SUB_REPLY_SORT_TIME_ASC);
    assert.equal(resolveEffectiveSubReplySort(1, true, SUB_REPLY_SORT_TIME_DESC), SUB_REPLY_SORT_TIME_DESC);

    // In-drawer toggle on 「按时间」
    assert.equal(resolvePreferredSubReplyTimeSort(false), SUB_REPLY_SORT_TIME_DESC);
    assert.equal(resolvePreferredSubReplyTimeSort(true), SUB_REPLY_SORT_TIME_ASC);
    assert.equal(toggleSubReplyTimeSort(SUB_REPLY_SORT_DEFAULT, false), SUB_REPLY_SORT_TIME_DESC);
    assert.equal(toggleSubReplyTimeSort(SUB_REPLY_SORT_HOT, true), SUB_REPLY_SORT_TIME_ASC);
    assert.equal(toggleSubReplyTimeSort(SUB_REPLY_SORT_TIME_DESC, false), SUB_REPLY_SORT_TIME_ASC);
    assert.equal(toggleSubReplyTimeSort(SUB_REPLY_SORT_TIME_ASC, true), SUB_REPLY_SORT_TIME_DESC);

    assert.equal(subReplySortStatusLabel(SUB_REPLY_SORT_DEFAULT), '默认排序');
    assert.equal(subReplySortStatusLabel(SUB_REPLY_SORT_HOT), '按热度优先');
    assert.equal(subReplySortStatusLabel(SUB_REPLY_SORT_TIME_DESC), '最新在前');
    assert.equal(subReplySortStatusLabel(SUB_REPLY_SORT_TIME_ASC), '最早置顶');
    assert.equal(subReplySortSettingValueText(2, false), '按时间最新');
    assert.equal(subReplySortSettingValueText(2, true), '按时间最早');
    assert.equal(subReplySortSettingValueText(1, false), '按时间最早');
  });

  it('sorts sub-replies stably in asc/desc/hot/default modes and computes exact reverse pagination plans', () => {
    const raw: CommentItem[] = [
      mkSub('b', 2000, 50),
      mkSub('a', 1000, 5),
      mkSub('c', 3000, 50),
      mkSub('d', 1500, 120)
    ];
    assert.deepEqual(sortSubRepliesLocal(raw, SUB_REPLY_SORT_DEFAULT).map((x) => x.rpid), ['b', 'a', 'c', 'd']);
    assert.deepEqual(sortSubRepliesLocal(raw, SUB_REPLY_SORT_TIME_ASC).map((x) => x.rpid), ['a', 'd', 'b', 'c']);
    assert.deepEqual(sortSubRepliesLocal(raw, SUB_REPLY_SORT_TIME_DESC).map((x) => x.rpid), ['c', 'b', 'd', 'a']);
    assert.deepEqual(sortSubRepliesLocal(raw, SUB_REPLY_SORT_HOT).map((x) => x.rpid), ['d', 'b', 'c', 'a']);
    // Non-mutating guarantee
    assert.deepEqual(raw.map((x) => x.rpid), ['b', 'a', 'c', 'd']);

    // Reverse pagination plan over ascending /x/v2/reply/reply pages
    assert.deepEqual(computeReverseSubReplyPagePlan(12, 20, 1), { totalPages: 1, targetPn: 1, hasMore: false });
    assert.deepEqual(computeReverseSubReplyPagePlan(12, 20, 2), { totalPages: 1, targetPn: 0, hasMore: false });
    assert.deepEqual(computeReverseSubReplyPagePlan(20, 20, 1), { totalPages: 1, targetPn: 1, hasMore: false });
    assert.deepEqual(computeReverseSubReplyPagePlan(21, 20, 1), { totalPages: 2, targetPn: 2, hasMore: true });
    assert.deepEqual(computeReverseSubReplyPagePlan(21, 20, 2), { totalPages: 2, targetPn: 1, hasMore: false });
    assert.deepEqual(computeReverseSubReplyPagePlan(619, 20, 1), { totalPages: 31, targetPn: 31, hasMore: true });
    assert.deepEqual(computeReverseSubReplyPagePlan(619, 20, 31), { totalPages: 31, targetPn: 1, hasMore: false });
    assert.deepEqual(computeReverseSubReplyPagePlan(619, 20, 32), { totalPages: 31, targetPn: 0, hasMore: false });
  });

  it('handles filtered-empty pagination resilience, post-refresh echoing, and CommentThreadController sub-session state', () => {
    const existing: CommentItem[] = [mkSub('1', 1000, 10)];
    const page2: CommentItem[] = [mkSub('2', 2000, 5)];
    const okMerge = resolveSubReplyLoadMoreOutcome(existing, page2, true, 1);
    assert.deepEqual(okMerge.merged.map((x) => x.rpid), ['1', '2']);
    assert.equal(okMerge.added, 1);
    assert.equal(okMerge.advancePage, true);
    assert.equal(okMerge.hasMore, true);
    assert.equal(okMerge.nextEmptyStreak, 0);

    // Filtered empty page with apiHasMore=true advances up to MAX_CONSECUTIVE_EMPTY_SUB_PAGES then halts cleanly
    const empty1 = resolveSubReplyLoadMoreOutcome(existing, [], true, 0);
    assert.equal(empty1.advancePage, true);
    assert.equal(empty1.hasMore, true);
    assert.equal(empty1.nextEmptyStreak, 1);
    const empty2 = resolveSubReplyLoadMoreOutcome(existing, [], true, empty1.nextEmptyStreak);
    assert.equal(empty2.advancePage, true);
    assert.equal(empty2.hasMore, true);
    assert.equal(empty2.nextEmptyStreak, MAX_CONSECUTIVE_EMPTY_SUB_PAGES);
    const empty3 = resolveSubReplyLoadMoreOutcome(existing, [], true, empty2.nextEmptyStreak);
    assert.equal(empty3.advancePage, false);
    assert.equal(empty3.hasMore, false);

    // Duplicate-only page with apiHasMore=false terminates immediately
    const dupEnd = resolveSubReplyLoadMoreOutcome(existing, [mkSub('1', 1000, 10)], false, 0);
    assert.equal(dupEnd.advancePage, false);
    assert.equal(dupEnd.hasMore, false);

    // Post refresh echoes newly sent reply even when asc/default first page does not contain it
    const posted = mkSub('999', 9999, 0);
    const postEcho = resolveSubReplyPostedRefreshList(page2, existing, posted);
    assert.deepEqual(postEcho.map((x) => x.rpid), ['999', '2']);
    const postDedup = resolveSubReplyPostedRefreshList([posted, page2[0]], existing, posted);
    assert.deepEqual(postDedup.map((x) => x.rpid), ['999', '2']);
    const postFallback = resolveSubReplyPostedRefreshList([], existing, posted);
    assert.deepEqual(postFallback.map((x) => x.rpid), ['999', '1']);

    // CommentThreadController sub-session state transitions
    const ctrl = new CommentThreadController('unit_sub');
    assert.equal(ctrl.getSubSortMode(), SUB_REPLY_SORT_DEFAULT);
    assert.equal(ctrl.bindExternalSubThread(SUB_REPLY_SORT_TIME_ASC, 2), SUB_REPLY_SORT_TIME_ASC);
    assert.equal(ctrl.getSubSortMode(), SUB_REPLY_SORT_TIME_ASC);
    assert.equal(ctrl.getSubPage(), 2);
    assert.equal(ctrl.bindExternalSubThread(99, 0), SUB_REPLY_SORT_DEFAULT);
    assert.equal(ctrl.getSubPage(), 1);
    // Switching to identical sort returns false without firing network
    const switchedSame = ctrl.switchSubReplySort({
      root: mkSub('1', 1000, 1),
      nextMode: SUB_REPLY_SORT_DEFAULT,
      fallbackUpMid: 0,
      getActiveRootRpid: () => '1',
      onStart: () => { assert.fail('onStart must not fire when sort is unchanged'); },
      onResult: () => { assert.fail('onResult must not fire when sort is unchanged'); }
    });
    assert.equal(switchedSame, false);
    ctrl.invalidateSubSession();
    assert.equal(ctrl.getSubPage(), 1);
    ctrl.dispose();
  });

  it('registers SettingsRegistry keywords and unifies SubReplySortBar + CommentThreadController across all 5 sibling comment pages', () => {
    const item = SETTINGS_SEARCH_INDEX.find((x) => x.id === 'sr_sub_reply_sort');
    assert.ok(item !== undefined, 'sr_sub_reply_sort must exist in SettingsRegistry');
    assert.ok(matchSettingsSearchRank(item!, '楼中楼升序', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '最早置顶', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '楼中楼排序', false, false) > 0);

    const dynCfgSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDynCommentPage.ets'), 'utf8');
    assert.equal(dynCfgSrc.includes("'settings_sub_reply_sort_row'"), true);
    assert.equal(dynCfgSrc.includes("'settings_sub_reply_time_asc_toggle'"), true);

    const playerSubSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerSubReplySheet.ets'), 'utf8');
    const playerPageSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const storySubSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryCommentSheet.ets'), 'utf8');
    const dynSubSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicDetailPage.ets'), 'utf8');
    const artSubSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/article/ArticleDetailPage.ets'), 'utf8');
    const msgSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/MessagesPage.ets'), 'utf8');

    assert.equal(playerSubSrc.includes("idPrefix: 'player'"), true);
    assert.equal(storySubSrc.includes("idPrefix: 'story'"), true);
    assert.equal(dynSubSrc.includes("idPrefix: 'dyn'"), true);
    assert.equal(artSubSrc.includes("idPrefix: 'article'"), true);
    assert.equal(msgSrc.includes("idPrefix: 'msg'"), true);

    // All 5 sibling entry points must delegate sub-reply state machine to CommentThreadController (no copy-pasted subReqSeq)
    for (const [label, src] of [
      ['PlayerPage', playerPageSrc],
      ['StoryCommentSheet', storySubSrc],
      ['DynamicDetailPage', dynSubSrc],
      ['ArticleDetailPage', artSubSrc],
      ['MessagesPage', msgSrc]
    ] as Array<[string, string]>) {
      assert.equal(src.includes('switchSubReplySort('), true, `${label} must delegate sort switching to CommentThreadController`);
      assert.equal(src.includes('loadMoreSubReplies('), true, `${label} must delegate load-more to CommentThreadController`);
      assert.equal(src.includes('refreshSubRepliesAfterPost('), true, `${label} must delegate post-refresh to CommentThreadController`);
      assert.equal(/\bprivate\s+subReqSeq\b/.test(src), false, `${label} must not duplicate raw subReqSeq outside CommentThreadController`);
    }
    assert.equal(typeof BiliVideoApi.getLastSubCommentsHasMore, 'function');
  });
});

// ============================================================================
// Suite 26: Web SMS Login Protocol, Brother QR Session Safety & BiliHttp Non-JSON Hardening (#398)
// ============================================================================
describe('Suite 26: Web SMS login protocol, brother QR session safety & BiliHttp non-JSON hardening (#398)', () => {
  it('uses Bilibili official /web/sms/send and /web/login/sms paths (never inverted /web/sms/login)', () => {
    assert.equal(WEB_SMS_SEND_PATH, '/x/passport-login/web/sms/send');
    assert.equal(WEB_SMS_LOGIN_PATH, '/x/passport-login/web/login/sms');

    const authSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliAuthApi.ets'), 'utf8');
    assert.equal(authSrc.includes('/x/passport-login/web/sms/login'), false, 'Inverted /web/sms/login path returns HTTP 404 HTML');
    assert.equal(authSrc.includes('/x/passport-login/web/login/sms'), true, 'Must use official /web/login/sms path');
  });

  it('normalizes and validates country codes, pasted phone numbers, SMS codes, and verify URLs', () => {
    assert.equal(normalizeSmsCid('+86'), '86');
    assert.equal(normalizeSmsCid('  '), '86');
    assert.equal(normalizeSmsCid('+852'), '852');

    assert.equal(normalizeSmsTel(' 138 0013-8000 ', '86'), '13800138000');
    assert.equal(normalizeSmsTel('+86 138-0013-8000', '86'), '13800138000');
    assert.equal(normalizeSmsTel('0086 13800138000', '86'), '13800138000');
    assert.equal(normalizeSmsTel('+852 9123 4567', '852'), '91234567');
    assert.equal(normalizeSmsCode(' 559 328 '), '559328');

    assert.equal(validateSmsPhone('13800138000', '86'), '');
    assert.equal(validateSmsPhone('+86 138 0013 8000', '86'), '');
    assert.notEqual(validateSmsPhone('12345678901', '86'), '');
    assert.notEqual(validateSmsPhone('1380013800', '86'), '');
    assert.notEqual(validateSmsPhone('1380013800a', '86'), '');
    assert.equal(validateSmsPhone('91234567', '852'), '');
    assert.equal(validateSmsPhone('912345678', '886'), '');
    assert.notEqual(validateSmsPhone('1234', '852'), '');

    assert.equal(isSafePassportVerifyUrl('https://passport.bilibili.com/h5-app/passport/risk/verify?tmp_token=1'), true);
    assert.equal(isSafePassportVerifyUrl('HTTPS://PASSPORT.BILIBILI.COM/h5-app/passport/risk/verify?tmp_token=2'), true);
    assert.equal(isSafePassportVerifyUrl('https://passport.bilibili.com@evil.example.com/verify'), false);
    assert.equal(isSafePassportVerifyUrl('https://passport.bilibili.com/h5-app/risk verify'), false);
    assert.equal(isSafePassportVerifyUrl('https://evil.example.com/passport'), false);
    assert.equal(isSafePassportVerifyUrl('javascript:alert(1)'), false);
  });

  it('builds complete send & login form payloads with go_url and keep=true', () => {
    const sendForm = buildWebSmsSendForm('+86', '138 0013-8000', 'tok1', 'ch1', 'val1', 'val1|jordan');
    assert.deepEqual(sendForm, {
      cid: '86',
      tel: '13800138000',
      source: 'main_web',
      token: 'tok1',
      challenge: 'ch1',
      validate: 'val1',
      seccode: 'val1|jordan'
    });

    const loginForm = buildWebSmsLoginForm('86', '+86 13800138000', ' 559328 ', ' capKey ');
    assert.deepEqual(loginForm, {
      cid: '86',
      tel: '13800138000',
      code: '559328',
      source: 'main_web',
      captcha_key: 'capKey',
      go_url: 'https://www.bilibili.com/',
      keep: 'true'
    });
  });

  it('never leaks SyntaxError or [object Object] on HTML 404/412, HTTP 5xx JSON, or rcp BusinessError', () => {
    const html404 = parseHttpJsonBody('<!DOCTYPE HTML><html><body>404 Not Found</body></html>', 404);
    assert.equal(html404.ok, false);
    assert.equal(html404.statusCode, 404);
    assert.equal(html404.raw, null);
    assert.equal(html404.message.includes('SyntaxError'), false);
    assert.equal(html404.message.includes('404'), true);

    const html412 = parseHttpJsonBody('<html>blocked</html>', 412);
    assert.equal(html412.ok, false);
    assert.equal(html412.statusCode, 412);
    assert.equal(html412.message.includes('412'), true);

    const json502 = parseHttpJsonBody('{"error":"bad gateway"}', 502);
    assert.equal(json502.ok, false);
    assert.equal(json502.statusCode, 502);
    assert.equal(json502.message.includes('502'), true, 'HTTP 5xx JSON without message must surface HTTP status instead of empty/code 0');

    const json403ZeroMsg = parseHttpJsonBody('{"code":0,"message":"0"}', 403);
    assert.equal(json403ZeroMsg.ok, false);
    assert.equal(json403ZeroMsg.message.includes('403'), true);

    const arrayBody = parseHttpJsonBody('[1,2,3]', 200);
    assert.equal(arrayBody.ok, false);
    assert.equal(arrayBody.raw, null);

    const bizErr = parseHttpJsonBody('{"code":86205,"message":"验证码失效，请重新获取","ttl":1,"data":null}', 200);
    assert.equal(bizErr.ok, false);
    assert.equal(bizErr.statusCode, 200);
    assert.equal(bizErr.code, 86205);
    assert.equal(bizErr.message, '验证码失效，请重新获取');

    assert.equal(formatHttpCatchError(new SyntaxError('Unexpected Text in JSON: Invalid Token')).includes('SyntaxError'), false);
    assert.equal(formatHttpCatchError({ code: 1007900028, message: 'Timeout was reached' }), '网络请求超时，请稍后重试');
    assert.equal(formatHttpCatchError({ code: 1007900006 }), '网络错误（code 1007900006）');
    assert.equal(formatHttpCatchError({}), '网络请求失败，请稍后重试');
  });

  it('strictly evaluates SMS & brother QR session capture including risk-check status !== 0 and multi-account switch safety', () => {
    assert.equal(isFreshSessionCaptured(true, false, false), true);
    assert.equal(isFreshSessionCaptured(true, true, true), true);
    assert.equal(isFreshSessionCaptured(true, false, true), false);
    assert.equal(isFreshSessionCaptured(false, true, false), false);

    const okRes = parseHttpJsonBody('{"code":0,"message":"0","data":{"is_new":false,"status":0,"url":"https://www.bilibili.com"}}', 200);
    assert.equal(evaluateWebSmsLoginResponse(okRes, true, true, false).ok, true);
    assert.equal(evaluateWebSmsLoginResponse(okRes, true, true, true).ok, true);

    // Switching accounts when already logged in MUST capture a fresh SESSDATA (never reuse stale account cookie)
    const staleSwitch = evaluateWebSmsLoginResponse(okRes, true, false, true);
    assert.equal(staleSwitch.ok, false);
    assert.ok(staleSwitch.message.includes('新账号登录凭据'));

    // Missing cookie despite code=0/status=0 must fail cleanly
    const noCookie = evaluateWebSmsLoginResponse(okRes, false, false, false);
    assert.equal(noCookie.ok, false);
    assert.ok(noCookie.message.includes('凭据'));

    // Secondary risk verification (status !== 0) MUST fail with needsWebVerify=true even if an old account cookie exists
    const riskRes = parseHttpJsonBody('{"code":0,"message":"0","data":{"status":1,"url":"https://passport.bilibili.com/h5-app/passport/risk/verify?tmp_token=abc","message":""}}', 200);
    const riskOut = evaluateWebSmsLoginResponse(riskRes, true, false, true);
    assert.equal(riskOut.ok, false);
    assert.equal(riskOut.needsWebVerify, true);
    assert.equal(riskOut.verifyUrl, 'https://passport.bilibili.com/h5-app/passport/risk/verify?tmp_token=abc');

    // API error code (expired SMS code 86205) surfaces server message directly
    const expiredRes = parseHttpJsonBody('{"code":86205,"message":"验证码失效，请重新获取","ttl":1,"data":null}', 200);
    const expiredOut = evaluateWebSmsLoginResponse(expiredRes, true, false, false);
    assert.equal(expiredOut.ok, false);
    assert.equal(expiredOut.message, '验证码失效，请重新获取');
  });

  it('enforces unified BiliHttp JSON/catch helpers, brother pollWebQr session guard, and LoginPage QA anchors', () => {
    const httpSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/net/BiliHttp.ets'), 'utf8');
    const authSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliAuthApi.ets'), 'utf8');
    const loginSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/LoginPage.ets'), 'utf8');

    // All 4 BiliHttp JSON transport methods delegate to finalizeJsonResponse + handleJsonCatch
    const finalizeCalls = httpSrc.split('BiliHttp.finalizeJsonResponse(').length - 1;
    const catchCalls = httpSrc.split('BiliHttp.handleJsonCatch(').length - 1;
    assert.ok(finalizeCalls >= 4, 'All 4 JSON transport methods must delegate to finalizeJsonResponse');
    assert.ok(catchCalls >= 4, 'All 4 JSON transport methods must delegate to handleJsonCatch');
    assert.equal(httpSrc.includes('lastErr = String('), false, 'downloadMediaToFd must normalize errors via formatHttpCatchError');

    // Both SMS login and brother Web QR login share isFreshSessionCaptured
    const freshGuardCalls = authSrc.split('isFreshSessionCaptured(').length - 1;
    assert.ok(freshGuardCalls >= 3, 'Both evaluateWebSmsLoginResponse and pollWebQr must enforce isFreshSessionCaptured');

    // LoginPage preserves QA anchors, reloads active h5TargetUrl, clears stale error on edit, and guards stack.pop
    for (const anchor of [
      'login_mode_segment',
      'login_sms_country_btn',
      'login_sms_phone_input',
      'login_sms_code_input',
      'login_sms_send_btn',
      'login_sms_status_text',
      'login_sms_verify_jump_btn',
      'login_sms_submit_btn',
      'login_sms_to_web_btn'
    ]) {
      assert.equal(loginSrc.includes(`'${anchor}'`), true, `LoginPage missing QA anchor: ${anchor}`);
    }
    assert.equal(loginSrc.includes('reloadWebLoginFresh(targetUrl: string = this.h5TargetUrl)'), true, 'Reloading web view must preserve active verify URL');
    assert.equal(loginSrc.includes('this.clearStaleSmsError()'), true, 'Editing phone/code/country must clear stale SMS error & verify CTA');
  });
});

describe('Suite 27: Rotation Smoothness, Zero-Copy Panel/Live Stores & Virtualization (#403)', () => {
  it('PlayerPanelDataStore & LivePanelDataStore avoid redundant rev bumps and cache 659-episode & 1200-cue lookups', () => {
    const store = new PlayerPanelDataStore();
    // Empty arrays never bump rev
    assert.equal(store.syncSeasonEpisodes([]), 0);
    assert.equal(store.syncPages([]), 0);
    assert.equal(store.syncRelated([]), 0);
    assert.equal(store.syncMeta([], [], []), 0);
    assert.equal(store.syncComments([], [], []), 0);
    assert.equal(store.syncAiData([], []), 0);

    // Populate a 659-episode UGC season mirroring BV1GkTYzEEX1 (active at index 602)
    const eps = [];
    for (let i = 0; i < 659; i++) {
      eps.push({
        bvid: i === 602 ? 'BV1GkTYzEEX1' : ('BV1ep' + i),
        aid: 100000 + i,
        cid: 200000 + i,
        title: 'Episode ' + (i + 1),
        cover: i === 0 ? 'https://i0.hdslb.com/bfs/archive/ep0.jpg' : '',
        duration: 1327
      });
    }
    const rev1 = store.syncSeasonEpisodes(eps);
    assert.equal(rev1, 1);
    assert.equal(store.seasonHasCover, true);
    assert.equal(store.resolveCurrentSeasonEpIdx('BV1GkTYzEEX1', 200602), 602);
    // Repeated sync with same reference stays O(1) and does NOT bump rev
    assert.equal(store.syncSeasonEpisodes(eps), 1);
    assert.equal(store.resolveCurrentSeasonEpIdx('BV1GkTYzEEX1', 200602), 602);

    // Same reference for pages/related/comments/AI cues never bumps rev
    const pts = [
      { cid: 11, page: 1, part: 'P1', duration: 60 },
      { cid: 22, page: 2, part: 'P2', duration: 90 }
    ];
    assert.equal(store.syncPages(pts), 1);
    assert.equal(store.syncPages(pts), 1);
    assert.equal(store.resolveCurrentPartIdx(22, true), 1);
    assert.equal(store.resolveCurrentPartIdx(22, false), -1);

    const rel = [makeVideoCard({ id: 'r1', bvid: 'BV1r1' })];
    assert.equal(store.syncRelated(rel), 1);
    assert.equal(store.syncRelated(rel), 1);

    const cmts = [{
      rpid: '101', oid: '1', type: 1, mid: 1, uname: 'u', avatar: '', content: 'hi',
      likeCount: 1, replyCount: 0, isLiked: false, ctime: 0, location: '',
      isTop: false, isUpOwner: false, subReplies: []
    }];
    assert.equal(store.syncComments(cmts, [], []), 1);
    assert.equal(store.syncComments(cmts, [], []), 1);
    assert.equal(store.syncComments(cmts, ['101'], []), 2);

    // AI outline + 1200 subtitle cues zero-copy sync
    const outline = [{ title: 'Intro', timestamp: 0, points: ['Point A'] }];
    const cues = Array.from({ length: 1200 }, (_v, i) => ({
      fromSec: i * 2,
      toSec: i * 2 + 1.8,
      content: 'Line ' + i
    }));
    assert.equal(store.syncAiData(outline, cues), 1);
    assert.equal(store.syncAiData(outline, cues), 1);
    assert.equal(store.subtitleCues.length, 1200);
    assert.equal(store.syncAiData(outline, cues.slice(0, 10)), 2);

    // Brother LivePanelDataStore zero-copy sync for 180 live danmakus & SuperChats
    const liveStore = new LivePanelDataStore();
    assert.equal(liveStore.syncLiveDanmakus([]), 0);
    assert.equal(liveStore.syncLiveSuperChats([]), 0);
    const liveDms = Array.from({ length: 180 }, (_v, i) => ({
      id: 'ldm_' + i,
      uid: 1000 + i,
      uname: 'user_' + i,
      content: 'msg ' + i,
      colorHex: '#FFFFFF',
      medalName: '',
      medalLevel: 0,
      tsMs: i * 100
    }));
    const liveScs = [{
      id: 'sc_1',
      uid: 2001,
      uname: 'vip',
      face: '',
      price: 30,
      message: 'hello',
      bgColor: '#2A60B2',
      tsMs: 1000
    }];
    assert.equal(liveStore.syncLiveDanmakus(liveDms), 1);
    assert.equal(liveStore.syncLiveDanmakus(liveDms), 1);
    assert.equal(liveStore.syncLiveSuperChats(liveScs), 1);
    assert.equal(liveStore.syncLiveSuperChats(liveScs), 1);
    assert.equal(liveStore.syncLiveDanmakus(liveDms.slice(1)), 2);
  });

  it('ArrayDataSource.sync with sameItem suppresses onDataReloaded for wrapped rows and supports incremental tail append', () => {
    interface WrappedEp { epRef: object; idx: number; active: boolean; idKey: string; key: string; }
    const events: string[] = [];
    const listener = {
      onDataReloaded: () => events.push('reload'),
      onDataAdd: (idx: number) => events.push('add:' + idx),
      onDataChange: (idx: number) => events.push('change:' + idx),
      onDataDelete: (idx: number) => events.push('del:' + idx),
      onDataMove: (f: number, t: number) => events.push('move:' + f + '->' + t),
      onDatasetChange: () => events.push('dataset')
    };
    const ds = new ArrayDataSource<WrappedEp>();
    ds.registerDataChangeListener(listener as unknown as DataChangeListener);
    const refs = Array.from({ length: 659 }, (_v, i) => ({ id: i }));
    const makeRows = (activeIdx: number, count: number = refs.length): WrappedEp[] =>
      refs.slice(0, count).map((r, i) => ({
        epRef: r,
        idx: i,
        active: i === activeIdx,
        idKey: 'ep_' + i,
        key: 'ep_' + i + '_' + (i === activeIdx ? '1' : '0')
      }));
    const sameItem = (a: WrappedEp, b: WrappedEp): boolean =>
      a.epRef === b.epRef && a.idx === b.idx && a.active === b.active && a.key === b.key;

    // First sync populates
    ds.sync(makeRows(602, 657), (r) => r.idKey, sameItem);
    assert.deepEqual(events, ['reload']);

    // Re-syncing newly allocated wrapper objects with identical payloads emits ZERO events
    events.length = 0;
    ds.sync(makeRows(602, 657), (r) => r.idKey, sameItem);
    assert.deepEqual(events, []);

    // Tail append (pagination / incoming live chat batch) emits ONLY onDataAdd (NOT reload!)
    events.length = 0;
    ds.sync(makeRows(602, 659), (r) => r.idKey, sameItem);
    assert.deepEqual(events, ['add:657', 'add:658']);

    // Switching active episode from 602 to 603 emits surgical onDataChange on only 2 indices (NOT reload!)
    events.length = 0;
    ds.sync(makeRows(603, 659), (r) => r.idKey, sameItem);
    assert.deepEqual(events, ['change:602', 'change:603']);
  });

  it('PlayerPanelMetrics stays invariant across portrait <-> landscape fullscreen round-trip and adapts on fold/tablet/live', () => {
    SafeArea.isTabletOrDesktopDevice = () => false;
    const portraitBefore = computePlayerPanelMetrics({
      winW: 390, winH: 844, topInset: 38, bottomInset: 28,
      isLive: false, videoW: 1440, videoH: 1080, largeScreen: false,
      dualSettingOn: false, hasCommentsTab: true
    });
    const portraitAfter = computePlayerPanelMetrics({
      winW: 390, winH: 844, topInset: 38, bottomInset: 28,
      isLive: false, videoW: 1440, videoH: 1080, largeScreen: false,
      dualSettingOn: false, hasCommentsTab: true
    });
    assert.equal(playerPanelMetricsEqual(portraitBefore, portraitAfter), true);
    assert.equal(portraitBefore.wideSplit, false);
    assert.equal(portraitBefore.bottomDual, false);
    assert.equal(portraitBefore.relatedCols, 1);

    // Unfolding to Mate X dual-column changes metrics cleanly
    const mateX = computePlayerPanelMetrics({
      winW: 710, winH: 780, topInset: 38, bottomInset: 28,
      isLive: false, videoW: 1440, videoH: 1080, largeScreen: true,
      dualSettingOn: true, hasCommentsTab: true
    });
    assert.equal(playerPanelMetricsEqual(portraitBefore, mateX), false);
    assert.equal(mateX.bottomDual, true);
    assert.equal(mateX.scrollableSortBar, false);
    assert.equal(mateX.shortPanel, true);

    // Tablet landscape enables wide split for both VOD and Live rooms (default 67.5:32.5, legacy 58:42 & live drag)
    const tabletLand = computePlayerPanelMetrics({
      winW: 1280, winH: 800, topInset: 38, bottomInset: 20,
      isLive: false, videoW: 1440, videoH: 1080, largeScreen: true,
      dualSettingOn: false, hasCommentsTab: true
    });
    assert.equal(tabletLand.wideSplit, true);
    assert.equal(tabletLand.singleAvailW, 416);
    assert.equal(tabletLand.compactSplit, false);

    const tabletLegacy = computePlayerPanelMetrics({
      winW: 1280, winH: 800, topInset: 38, bottomInset: 20,
      isLive: false, videoW: 1440, videoH: 1080, largeScreen: true,
      dualSettingOn: false, hasCommentsTab: true, wideSplitRatio: 0.58
    });
    assert.equal(tabletLegacy.singleAvailW, 538);

    const tabletDraggedCompact = computePlayerPanelMetrics({
      winW: 1280, winH: 800, topInset: 38, bottomInset: 20,
      isLive: false, videoW: 1440, videoH: 1080, largeScreen: true,
      dualSettingOn: false, hasCommentsTab: true, dragStageWidthVp: 960
    });
    assert.equal(tabletDraggedCompact.singleAvailW, 320);
    assert.equal(tabletDraggedCompact.compactSplit, true);

    const liveTablet = computePlayerPanelMetrics({
      winW: 1280, winH: 800, topInset: 38, bottomInset: 20,
      isLive: true, videoW: 1920, videoH: 1080, largeScreen: true,
      dualSettingOn: false, hasCommentsTab: false, dragStageWidthVp: 960
    });
    assert.equal(liveTablet.wideSplit, true);
    assert.equal(liveTablet.bottomDual, false);
    assert.equal(liveTablet.compactSplit, true);
  });

  it('guards against @Prop array deep-copy regressions, live panel destroy/rebuild, and missing Danmaku transition pause', () => {
    const introSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerIntroTab.ets'), 'utf8');
    const cmtSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerCommentTab.ets'), 'utf8');
    const aiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerAiTab.ets'), 'utf8');
    const dlSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerDownloadSheet.ets'), 'utf8');
    const epSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerEpisodeShareSheets.ets'), 'utf8');
    const liveViewSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerLiveView.ets'), 'utf8');
    const livePageSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');
    const dmSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/danmaku/DanmakuOverlay.ets'), 'utf8');

    assert.equal(/@Prop[^\n]*seasonEpisodes\s*:/.test(introSrc), false, 'PlayerIntroTabView must not @Prop-copy seasonEpisodes');
    assert.equal(/@Prop[^\n]*related\s*:/.test(introSrc), false, 'PlayerIntroTabView/PlayerRelatedTabView must not @Prop-copy related');
    assert.equal(/@Prop[^\n]*pages\s*:/.test(introSrc), false, 'PlayerIntroTabView must not @Prop-copy pages');
    assert.equal(introSrc.includes('LazyForEach(this.pagesSource'), true, 'PlayerIntroTabView must virtualize multi-P list');
    assert.equal(introSrc.includes('LazyForEach(this.seasonEpSource'), true, 'PlayerIntroTabView must virtualize season carousel');
    assert.equal(introSrc.includes('.height(40)'), true, 'PlayerIntroTabView multi-P horizontal List must keep >= 40vp height to avoid font-scale clipping');

    assert.equal(/@Prop[^\n]*comments\s*:/.test(cmtSrc), false, 'PlayerCommentTabView must not @Prop-copy comments');
    assert.equal(cmtSrc.includes('LazyForEach(this.commentSource'), true, 'PlayerCommentTabView must virtualize comment list');

    assert.equal(/@Prop[^\n]*subtitleCues\s*:/.test(aiSrc), false, 'PlayerAiTabView must not @Prop-copy subtitleCues');
    assert.equal(/@Prop[^\n]*aiSummaryOutline\s*:/.test(aiSrc), false, 'PlayerAiTabView must not @Prop-copy aiSummaryOutline');

    assert.equal(/@Prop[^\n]*seasonEpisodes\s*:/.test(dlSrc), false, 'PlayerDownloadSheetView must not @Prop-copy seasonEpisodes');
    assert.equal(/@Prop[^\n]*pages\s*:/.test(dlSrc), false, 'PlayerDownloadSheetView must not @Prop-copy pages');
    assert.equal(dlSrc.includes('LazyForEach(this.seasonSource'), true, 'PlayerDownloadSheetView must virtualize season list');
    assert.equal(dlSrc.includes('LazyForEach(this.partsSource'), true, 'PlayerDownloadSheetView must virtualize parts list');

    assert.equal(/@Prop[^\n]*seasonEpisodes\s*:/.test(epSrc), false, 'PlayerEpisodeListSheetView must not @Prop-copy seasonEpisodes');
    assert.equal(/@Prop[^\n]*pages\s*:/.test(epSrc), false, 'PlayerEpisodeListSheetView must not @Prop-copy pages');

    // Brother live player guards: zero-copy store, LazyForEach live chat, persistent Visibility.None (no fullscreen destroy/rebuild)
    assert.equal(/@Prop[^\n]*liveDanmakus\s*:/.test(liveViewSrc), false, 'PlayerLivePanelView must not @Prop-copy liveDanmakus');
    assert.equal(/@Prop[^\n]*liveSuperChats\s*:/.test(liveViewSrc), false, 'PlayerLivePanelView must not @Prop-copy liveSuperChats');
    assert.equal(liveViewSrc.includes('LazyForEach(this.liveDanmakuSource'), true, 'PlayerLivePanelView must virtualize live chat list');
    assert.equal(/if\s*\(\s*!this\.isFullscreen\s*\)\s*\{\s*PlayerLivePanelView/.test(livePageSrc), false, 'LivePlayerPage must keep PlayerLivePanelView mounted with Visibility.None instead of tearing down on fullscreen');
    assert.equal(livePageSrc.includes('.visibility(this.isFullscreen ? Visibility.None : Visibility.Visible)'), true, 'LivePlayerPage must toggle panel via Visibility.None');
    assert.equal(livePageSrc.includes('livePanelMetrics') && livePageSrc.includes('livePanelData'), true, 'LivePlayerPage must freeze livePanelMetrics and use LivePanelDataStore');

    assert.equal(dmSrc.includes('if (this.pausedForTransition)') && dmSrc.includes('computeStyleFingerprint'), true, 'DanmakuOverlay.onStyleChanged must guard transition pause & style fingerprint');
  });
});

// ============================================================================
// Suite 28: In-App PiP Snapshot (VOD + Live), Subtitle Persistence & System PiP Maximize (#404)
// ============================================================================
describe('Suite 28: In-App PiP Snapshot (VOD + Live), Subtitle Persistence & System PiP Maximize (#404)', () => {
  const sampleTracks = [
    { id: 'sub_zh', lan: 'ai-zh', lanDoc: '中文（自动生成）', url: 'https://example.com/zh.json' },
    { id: 'sub_en', lan: 'en-US', lanDoc: 'English', url: 'https://example.com/en.json' }
  ];
  const sampleCues = [{ fromSec: 1, toSec: 4, content: '测试字幕' }];

  it('preserves manually closed subtitles across In-App PiP minimize/maximize cycles', () => {
    // User manually tapped "关闭字幕" while global cfg.subtitleOn is still true
    const closedSubState = {
      subtitleOn: false,
      activeSubIdx: -1,
      secondarySubIdx: -1,
      userPickedManually: true,
      globalSubtitleOnAtSave: true,
      globalSubtitlePrefAtSave: 'zh',
      playerV2Loaded: true,
      tracks: sampleTracks,
      cues: [],
      secondaryCues: [],
      asrCues: [],
      asrTruncated: false,
      asrEstimatedTs: false
    };
    const restored = resolvePipSubtitleRestore(closedSubState, true, 'zh');
    assert.deepEqual(restored, {
      subtitleOn: false,
      activeSubIdx: -1,
      secondarySubIdx: -1,
      userPickedManually: true,
      preserveCues: false,
      needAutoApply: false
    });
    assert.equal(
      shouldApplyAutoSubtitleOnMeta(restored.userPickedManually, restored.subtitleOn, restored.activeSubIdx),
      false,
      'fetchPlayerV2Meta must never re-open manually closed subtitles'
    );

    // User manually chose English track + Chinese secondary track
    const manualTrackState = {
      ...closedSubState,
      subtitleOn: true,
      activeSubIdx: 1,
      secondarySubIdx: 0,
      cues: sampleCues,
      secondaryCues: sampleCues
    };
    const restoredEn = resolvePipSubtitleRestore(manualTrackState, true, 'zh');
    assert.equal(restoredEn.subtitleOn, true);
    assert.equal(restoredEn.activeSubIdx, 1);
    assert.equal(restoredEn.secondarySubIdx, 0);
    assert.equal(restoredEn.userPickedManually, true);
    assert.equal(restoredEn.preserveCues, true);
    assert.equal(restoredEn.needAutoApply, false);
    assert.equal(shouldApplyAutoSubtitleOnMeta(true, true, 1), false);

    // Global setting explicitly toggled off while minimized -> obeys new global setting
    const globalTurnedOff = resolvePipSubtitleRestore(manualTrackState, false, 'zh');
    assert.equal(globalTurnedOff.subtitleOn, false);
    assert.equal(globalTurnedOff.activeSubIdx, -1);
    assert.equal(globalTurnedOff.preserveCues, false);

    // Global setting explicitly toggled on while minimized -> re-enables auto apply if no track active
    const globalTurnedOn = resolvePipSubtitleRestore({ ...closedSubState, globalSubtitleOnAtSave: false }, true, 'zh');
    assert.equal(globalTurnedOn.subtitleOn, true);
    assert.equal(globalTurnedOn.needAutoApply, true);

    // Untouched video with global pref changed while minimized -> re-applies auto preference
    const untouchedAuto = {
      ...closedSubState,
      subtitleOn: true,
      activeSubIdx: 0,
      userPickedManually: false,
      cues: sampleCues
    };
    const prefChanged = resolvePipSubtitleRestore(untouchedAuto, true, 'first');
    assert.equal(prefChanged.needAutoApply, true);
    assert.equal(prefChanged.activeSubIdx, -1);
    assert.equal(shouldApplyAutoSubtitleOnMeta(false, true, -1), true);
  });

  it('stores, claims, evicts LRU, and expires In-App PiP session snapshots for both VOD and brother Live rooms', () => {
    PlayerPipSessionStore.clearSnapshot();
    const k1 = makePipSessionKey('BV1conan001', 1001);
    const k2 = makePipSessionKey('BV1conan002', 1002);
    const k3 = makePipSessionKey('', 1003, 0, 888);
    assert.equal(k1, 'bv|BV1conan001|1001');
    assert.equal(k3, 'ep|888|1003');
    assert.equal(makePipSessionKey('', 0, 999, 0), 'live|999');

    const makeSnap = (key: string, bvid: string, cid: number): any => ({
      key, savedAt: 0, bvid, aid: 1, cid, epId: 0,
      detail: {
        bvid, aid: 1, cid, title: 'T', desc: '', cover: '', ownerName: 'UP', ownerMid: 1, ownerFace: '',
        viewCount: 100, danmakuCount: 10, likeCount: 5, coinCount: 2, favoriteCount: 3, shareCount: 1,
        duration: 600, pubdate: 1700000000, tname: '动画', pages: []
      },
      related: [], comments: [], commentServerTotal: 341, commentSortMode: 3, commentHasMore: true,
      commentClosed: false, commentFilteredOutCount: 0, commentPage: 1, loadedCommentOid: '1',
      liked: false, coined: false, coinedCount: 0, coinCountDelta: 0, faved: false, likeCount: 5, shareCount: 1,
      bangumiFollowed: false, bangumiFollowedSeasonId: 0, bangumiFollowServerSyncedSid: 0,
      ownerFollowed: false, ownerFans: 765000, ownerVideos: 668, ownerStatsMid: 1,
      ownerCollections: [], ownerHasLiveReplay: false, ownerCollectionsMid: 0,
      matchedSeriesTitle: '', matchedSeriesEpisodes: [], matchedSeriesCollection: null,
      videoTags: ['柯南'], onlineTotal: '2', viewPoints: [], hasOfficialViewPoints: false,
      highEnergy: null, videoShot: null, danmakus: [], loadedDmSegments: [1],
      sponsorSegments: [], sponsorLoadedKey: '',
      subtitle: {
        subtitleOn: false, activeSubIdx: -1, secondarySubIdx: -1, userPickedManually: true,
        globalSubtitleOnAtSave: true, globalSubtitlePrefAtSave: 'zh', playerV2Loaded: true,
        tracks: sampleTracks, cues: [], secondaryCues: [], asrCues: [], asrTruncated: false, asrEstimatedTs: false
      },
      aiContextCues: [], aiContextSource: '', aiSummary: null,
      activeTab: 'intro', dualRightTab: 'comments', descExpanded: false,
      playlistItems: [], playlistIdx: -1, videoHistoryStack: [], switchedInPlace: false,
      isVrVideo: false, vrModeActive: false, aspectMode: 'fit', userOverrodeAspectInVideo: false, audioOnlyMode: false
    });

    const t0 = 1_000_000;
    PlayerPipSessionStore.saveSnapshot(makeSnap(k1, 'BV1conan001', 1001), t0);
    assert.equal(PlayerPipSessionStore.hasSnapshot(k1, t0 + 1000), true);

    // LRU cap = 2: saving k2 and k3 evicts k1
    PlayerPipSessionStore.saveSnapshot(makeSnap(k2, 'BV1conan002', 1002), t0 + 10);
    PlayerPipSessionStore.saveSnapshot(makeSnap(k3, '', 1003), t0 + 20);
    assert.equal(PlayerPipSessionStore.peekSnapshot(k1, t0 + 30), null);
    assert.ok(PlayerPipSessionStore.peekSnapshot(k2, t0 + 30) !== null);

    // takeSnapshot consumes entry once
    const taken = PlayerPipSessionStore.takeSnapshot(k2, t0 + 40);
    assert.ok(taken !== null && taken.commentServerTotal === 341);
    assert.equal(PlayerPipSessionStore.peekSnapshot(k2, t0 + 50), null);

    // TTL expiration
    assert.equal(PlayerPipSessionStore.peekSnapshot(k3, t0 + 20 + PIP_SESSION_SNAPSHOT_TTL_MS + 1), null);

    // Parallel fallback & volatile refresh policies
    assert.equal(shouldParallelizeAdoptedDetailLoad(true, false, 1001), true);
    assert.equal(shouldParallelizeAdoptedDetailLoad(true, true, 1001), false);
    assert.equal(shouldParallelizeAdoptedDetailLoad(true, false, 0), false);
    assert.equal(shouldRefreshPipVolatileMeta(t0, t0 + PIP_SESSION_VOLATILE_REFRESH_MS - 1), false);
    assert.equal(shouldRefreshPipVolatileMeta(t0, t0 + PIP_SESSION_VOLATILE_REFRESH_MS), true);

    // Brother LivePlayerPage snapshot store: LRU=2, TTL, single-claim, unified clearSnapshot(), meta refresh rule
    const makeLiveSnap = (roomId: number): any => ({
      key: makePipSessionKey('', 0, roomId),
      savedAt: 0,
      roomId,
      liveRealRoomId: roomId,
      liveMetaLoadedRoomId: roomId,
      liveAnchorMid: 5000 + roomId,
      liveAnchorName: 'Anchor ' + roomId,
      liveAnchorFace: 'https://i0.hdslb.com/face.jpg',
      liveRoomTitle: 'Live ' + roomId,
      liveRoomCover: 'https://i0.hdslb.com/cover.jpg',
      liveAreaName: '游戏',
      ownerFans: 120000,
      ownerFollowed: true,
      ownerHasLiveReplay: true,
      liveQualities: [{ qn: 10000, desc: '原画' }],
      currentLiveQn: 10000,
      livePopularity: 88888,
      liveDanmakus: [{ id: 'dm1', uid: 1, uname: 'u', content: 'hi', colorHex: '#FFFFFF', medalName: '', medalLevel: 0, tsMs: t0 }],
      liveSuperChats: [],
      liveScBannerDismissedId: '',
      liveScDismissedIds: ['sc_old'],
      danmakuOn: false,
      aspectMode: 'fill',
      videoMirrored: true,
      audioOnlyMode: false
    });
    const lk1 = makePipSessionKey('', 0, 101);
    const lk2 = makePipSessionKey('', 0, 102);
    const lk3 = makePipSessionKey('', 0, 103);
    PlayerPipSessionStore.saveLiveSnapshot(makeLiveSnap(101), t0);
    PlayerPipSessionStore.saveLiveSnapshot(makeLiveSnap(102), t0 + 10);
    PlayerPipSessionStore.saveLiveSnapshot(makeLiveSnap(103), t0 + 20);
    assert.equal(PlayerPipSessionStore.hasLiveSnapshot(lk1, t0 + 30), false, 'Live snapshot LRU=2 must evict oldest room');
    assert.equal(PlayerPipSessionStore.hasLiveSnapshot(lk2, t0 + 30), true);

    const liveTaken = PlayerPipSessionStore.takeLiveSnapshot(lk2, t0 + 40);
    assert.ok(liveTaken !== null && liveTaken.danmakuOn === false && liveTaken.liveDanmakus.length === 1);
    assert.equal(PlayerPipSessionStore.peekLiveSnapshot(lk2, t0 + 50), null);
    assert.equal(PlayerPipSessionStore.peekLiveSnapshot(lk3, t0 + 20 + PIP_SESSION_SNAPSHOT_TTL_MS + 1), null);

    // Unified clearSnapshot(key) and clearSnapshot() clear live snapshots too
    PlayerPipSessionStore.saveLiveSnapshot(makeLiveSnap(201), t0);
    PlayerPipSessionStore.clearSnapshot(makePipSessionKey('', 0, 201));
    assert.equal(PlayerPipSessionStore.hasLiveSnapshot(makePipSessionKey('', 0, 201), t0 + 10), false);
    PlayerPipSessionStore.saveLiveSnapshot(makeLiveSnap(202), t0);
    PlayerPipSessionStore.clearSnapshot();
    assert.equal(PlayerPipSessionStore.hasLiveSnapshot(makePipSessionKey('', 0, 202), t0 + 10), false);

    assert.equal(shouldRefreshLivePipMeta(false, t0, t0 + 100), true);
    assert.equal(shouldRefreshLivePipMeta(true, t0, t0 + PIP_SESSION_VOLATILE_REFRESH_MS - 1), false);
    assert.equal(shouldRefreshLivePipMeta(true, t0, t0 + PIP_SESSION_VOLATILE_REFRESH_MS), true);
  });

  it('eliminates 659-episode carousel full reloads (while catching badge/duration updates), dmPrefs churn, and multi-window bg broadcasts', () => {
    // 1. 659-episode carousel stability on repeated sync (e.g. panelWinW / inset update on maximize)
    const eps = [];
    for (let i = 0; i < 659; i++) {
      eps.push({ title: `Ep ${i + 1}`, bvid: `BV1ep${i}`, aid: i + 1, cid: 50000 + i, duration: 1200, cover: `https://img/${i}.jpg`, badge: '' });
    }
    const ds = new ArrayDataSource<any>();
    let reloads = 0;
    let changes = 0;
    ds.registerDataChangeListener({
      onDataReloaded: () => { reloads += 1; },
      onDataAdd: () => {},
      onDataAdded: () => {},
      onDataChange: () => { changes += 1; },
      onDataChanged: () => { changes += 1; },
      onDataDelete: () => {},
      onDataDeleted: () => {},
      onDataMove: () => {},
      onDataMoved: () => {},
      onDatasetChange: () => {}
    } as any);

    const first = buildStableSeasonCarouselItems([], eps as any, false, true, 'BV1ep603', 50603);
    ds.sync(first, (it: any) => it.key);
    assert.equal(reloads, 1);

    // Same props re-synced (window resize / PiP restore) -> 0 reloads, 0 changes, 100% ref reuse!
    const second = buildStableSeasonCarouselItems(first, eps as any, false, true, 'BV1ep603', 50603);
    assert.equal(second[603], first[603]);
    ds.sync(second, (it: any) => it.key);
    assert.equal(reloads, 1, 'identical season sync must emit zero onDataReloaded');
    assert.equal(changes, 0, 'identical season sync must emit zero onDataChange');

    // Badge or duration change on one episode invalidates only that wrapper ref while preserving all other 658 refs
    const epsUpdated = eps.slice();
    epsUpdated[10] = { ...eps[10], badge: '会员', duration: 1500 };
    const third = buildStableSeasonCarouselItems(second, epsUpdated as any, false, true, 'BV1ep603', 50603);
    assert.notEqual(third[10], second[10]);
    assert.equal(third[10].ep.badge, '会员');
    assert.equal(third[603], second[603]);

    // 2. DanmakuPrefsSnapshot structural equality prevents @State dmPrefs churn on onShown
    const cfg = defaultAppSettings();
    const snapA = danmakuPrefsFromSettings(cfg);
    const snapB = danmakuPrefsFromSettings(cfg);
    assert.equal(danmakuPrefsEqual(snapA, snapB), true);
    const snapDiff = danmakuPrefsFromSettings({ ...cfg, danmakuOpacity: cfg.danmakuOpacity - 0.1 });
    assert.equal(danmakuPrefsEqual(snapA, snapDiff), false);
    const snapWordDiff = danmakuPrefsFromSettings({ ...cfg, danmakuBlockedWords: ['剧透'] });
    assert.equal(danmakuPrefsEqual(snapA, snapWordDiff), false);
    const snapHashDiff = danmakuPrefsFromSettings({ ...cfg, danmakuBlockedHashes: ['deadbeef'] });
    assert.equal(danmakuPrefsEqual(snapA, snapHashDiff), false);

    // 3. Background viewport broadcast deferred whenever player is on top (including multi-window maximize)
    assert.equal(shouldDeferBackgroundViewport(false, false, true, true), true);
    assert.equal(shouldDeferBackgroundViewport(true, false, true, true), false);
    assert.equal(shouldDeferBackgroundViewport(false, true, true, true), false);
    assert.equal(shouldDeferBackgroundViewport(false, false, false, true), false);
  });

  it('enforces whole-repo wiring across PlayerPage, LivePlayerPage, StoryPage, InAppPip, and harmonized PlayerIntroTab', () => {
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const liveSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const pipSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/InAppPip.ets'), 'utf8');
    const introSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerIntroTab.ets'), 'utf8');

    // VOD PlayerPage wiring
    assert.equal(playerSrc.includes('PlayerPipSessionStore.saveSnapshot('), true);
    assert.equal(playerSrc.includes('PlayerPipSessionStore.takeSnapshot('), true);
    assert.equal(playerSrc.includes('shouldApplyAutoSubtitleOnMeta('), true);
    assert.equal(playerSrc.includes('this.avCtrl.isPipRestoring()'), true);
    assert.equal(playerSrc.includes('danmakuPrefsEqual('), true);

    // Brother LivePlayerPage unified In-App PiP snapshot & danmakuPrefsEqual wiring
    assert.equal(liveSrc.includes('PlayerPipSessionStore.saveLiveSnapshot('), true);
    assert.equal(liveSrc.includes('PlayerPipSessionStore.takeLiveSnapshot('), true);
    assert.equal(liveSrc.includes('shouldRefreshLivePipMeta('), true);
    assert.equal(liveSrc.includes('danmakuPrefsEqual('), true);

    // Brother StoryPage danmakuPrefsEqual guard
    assert.equal(storySrc.includes('danmakuPrefsEqual('), true);

    // InAppPip unified cleanup, fromInAppPip flag, and System PiP restoring guards (foreground resume + syncAutoSystemPiP)
    assert.equal(pipSrc.includes('fromInAppPip: true'), true);
    assert.equal(pipSrc.includes('PlayerPipSessionStore.clearSnapshot('), true);
    const pipRestoringHits = pipSrc.split('this.avCtrl.isPipRestoring()').length - 1;
    assert.ok(pipRestoringHits >= 2, 'InAppPip must guard both onAppForegroundResume and syncAutoSystemPiP with isPipRestoring()');

    // Harmonized PlayerIntroTab keeps #403 PlayerPanelDataStore AND #404 buildStableSeasonCarouselItems
    assert.equal(introSrc.includes('buildStableSeasonCarouselItems('), true);
    assert.equal(introSrc.includes('this.panelData.seasonEpisodes'), true);
  });
});

// ============================================================================
// Suite 29: WebDAV Remote Directory Resolution, Protocol Hardening & 404 Guards (#406)
// ============================================================================
describe('Suite 29: WebDAV Remote Directory Resolution, Protocol Hardening & 404 Guards (#406)', () => {
  it('defaults webDavRemoteDir to empty string and routes edits exclusively to general domain', () => {
    const def = defaultAppSettings();
    assert.equal(def.webDavRemoteDir, '');
    assert.equal(def.webDavFileName, DEFAULT_WEBDAV_FILE_NAME);
    assert.equal(classifyPrefsFieldDomain('webDavRemoteDir'), 'general');

    const changed = computeChangedPrefsDomains(
      { ...def, webDavRemoteDir: '' },
      { ...def, webDavRemoteDir: 'Sync/BalaBala' }
    );
    assert.equal(changed.general, true);
    assert.equal(changed.appearance, false);
    assert.equal(changed.playback, false);
    assert.equal(changed.danmaku, false);
    assert.equal(changed.filter, false);
    assert.equal(changed.upRemarks, false);
  });

  it('joins base URL + multi-level remoteDir + fileName, encodes non-ASCII segments, and builds sequential MKCOL chain', () => {
    const multi = resolveWebDavPath('https://dav.jianguoyun.com/dav', '/Sync/BalaBala/', 'custom.json');
    assert.equal(multi.ok, true);
    assert.equal(multi.level, 'none');
    assert.equal(multi.normalizedBaseUrl, 'https://dav.jianguoyun.com/dav/');
    assert.equal(multi.normalizedRemoteDir, 'Sync/BalaBala');
    assert.equal(multi.dirUrl, 'https://dav.jianguoyun.com/dav/Sync/BalaBala/');
    assert.equal(multi.fileUrl, 'https://dav.jianguoyun.com/dav/Sync/BalaBala/custom.json');
    assert.deepEqual(multi.mkcolUrls, [
      'https://dav.jianguoyun.com/dav/Sync/',
      'https://dav.jianguoyun.com/dav/Sync/BalaBala/'
    ]);

    // Legacy full-directory URL with empty remoteDir keeps 100% compatibility and still builds nested MKCOL chain
    const legacySingle = resolveWebDavPath('https://dav.jianguoyun.com/dav/MyDir/', '', '');
    assert.equal(legacySingle.ok, true);
    assert.equal(legacySingle.level, 'none');
    assert.equal(legacySingle.dirUrl, 'https://dav.jianguoyun.com/dav/MyDir/');
    assert.equal(legacySingle.fileUrl, 'https://dav.jianguoyun.com/dav/MyDir/balabala_backup.json');
    assert.deepEqual(legacySingle.mkcolUrls, ['https://dav.jianguoyun.com/dav/MyDir/']);

    const legacyNested = resolveWebDavPath('https://dav.jianguoyun.com/dav/Apps/BalaBala', '', '');
    assert.equal(legacyNested.ok, true);
    assert.deepEqual(legacyNested.mkcolUrls, [
      'https://dav.jianguoyun.com/dav/Apps/',
      'https://dav.jianguoyun.com/dav/Apps/BalaBala/'
    ]);

    // Non-ASCII & space encoding without double-encoding already-escaped segments
    const cjk = resolveWebDavPath('https://alist.example.com/dav/%E6%88%91%E7%9A%84/', '备份 目录/BalaBala', '配置.json');
    assert.equal(cjk.ok, true);
    assert.equal(
      cjk.fileUrl,
      'https://alist.example.com/dav/%E6%88%91%E7%9A%84/%E5%A4%87%E4%BB%BD%20%E7%9B%AE%E5%BD%95/BalaBala/%E9%85%8D%E7%BD%AE.json'
    );
    assert.equal(cjk.displayFileUrl, 'https://alist.example.com/dav/我的/备份 目录/BalaBala/配置.json');
    assert.deepEqual(cjk.mkcolUrls, [
      'https://alist.example.com/dav/%E6%88%91%E7%9A%84/',
      'https://alist.example.com/dav/%E6%88%91%E7%9A%84/%E5%A4%87%E4%BB%BD%20%E7%9B%AE%E5%BD%95/',
      'https://alist.example.com/dav/%E6%88%91%E7%9A%84/%E5%A4%87%E4%BB%BD%20%E7%9B%AE%E5%BD%95/BalaBala/'
    ]);

    // Nextcloud / custom non-/dav/ server starts MKCOL strictly after base URL
    const nextcloud = resolveWebDavPath('https://nc.example.com/remote.php/dav/files/alice/', 'Apps/BalaBala', 'bk.json');
    assert.equal(nextcloud.ok, true);
    assert.deepEqual(nextcloud.mkcolUrls, [
      'https://nc.example.com/remote.php/dav/files/alice/Apps/',
      'https://nc.example.com/remote.php/dav/files/alice/Apps/BalaBala/'
    ]);

    // Backslash in remoteDir normalizes cleanly with info notice
    const winSlash = resolveWebDavPath('https://dav.jianguoyun.com/dav/', '\\Backup\\BalaBala\\', 'balabala_backup.json');
    assert.equal(winSlash.ok, true);
    assert.equal(winSlash.level, 'info');
    assert.equal(winSlash.normalizedRemoteDir, 'Backup/BalaBala');
    assert.equal(winSlash.dirUrl, 'https://dav.jianguoyun.com/dav/Backup/BalaBala/');

    // Protocol status classifiers (PROPFIND ok, direct MKCOL ok, Alist virtual-mount fallback probe)
    assert.equal(isWebDavPropfindOkStatus(207), true);
    assert.equal(isWebDavPropfindOkStatus(404), false);
    assert.equal(isWebDavMkcolDirectOkStatus(201), true);
    assert.equal(isWebDavMkcolDirectOkStatus(405), true);
    assert.equal(isWebDavMkcolDirectOkStatus(409), false);
    assert.equal(shouldProbeExistsAfterMkcolStatus(403), true);
    assert.equal(shouldProbeExistsAfterMkcolStatus(409), true);
    assert.equal(shouldProbeExistsAfterMkcolStatus(500), true);
    assert.equal(shouldProbeExistsAfterMkcolStatus(401), false);
  });

  it('flags Jianguoyun /dav/ root risk, missing /dav/ prefix, duplicate segment, and rejects invalid paths', () => {
    const jgyRoot = resolveWebDavPath('https://dav.jianguoyun.com/dav/', '', 'balabala_backup.json');
    assert.equal(jgyRoot.ok, true);
    assert.equal(jgyRoot.isJianguoyunRootRisk, true);
    assert.equal(jgyRoot.level, 'warn');
    assert.deepEqual(jgyRoot.mkcolUrls, []);

    const jgyNoDav = resolveWebDavPath('https://dav.jianguoyun.com/', DEFAULT_WEBDAV_REMOTE_DIR, 'balabala_backup.json');
    assert.equal(jgyNoDav.ok, true);
    assert.equal(jgyNoDav.missingJianguoyunDavPrefix, true);
    assert.equal(jgyNoDav.level, 'warn');
    assert.equal(fixJianguoyunDavPrefix('https://dav.jianguoyun.com/'), 'https://dav.jianguoyun.com/dav/');
    assert.equal(fixJianguoyunDavPrefix('https://dav.jianguoyun.com/BalaBala'), 'https://dav.jianguoyun.com/dav/BalaBala/');
    assert.equal(fixJianguoyunDavPrefix('https://dav.jianguoyun.com/dav/'), 'https://dav.jianguoyun.com/dav/');

    const dupDav = resolveWebDavPath('https://dav.jianguoyun.com/dav/', '/dav/BalaBala', 'balabala_backup.json');
    assert.equal(dupDav.ok, true);
    assert.equal(dupDav.hasDuplicateDirSegment, true);
    assert.equal(dupDav.level, 'warn');

    const dupLeaf = resolveWebDavPath('https://dav.jianguoyun.com/dav/BalaBala/', 'BalaBala', 'balabala_backup.json');
    assert.equal(dupLeaf.ok, true);
    assert.equal(dupLeaf.hasDuplicateDirSegment, true);
    assert.equal(dupLeaf.level, 'warn');

    const jsonInDir = resolveWebDavPath('https://dav.jianguoyun.com/dav/', 'BalaBala/backup.json', 'balabala_backup.json');
    assert.equal(jsonInDir.ok, true);
    assert.equal(jsonInDir.level, 'warn');

    assert.equal(resolveWebDavPath('dav.jianguoyun.com/dav/', 'BalaBala').ok, false);
    assert.equal(resolveWebDavPath('https://dav.jianguoyun.com/dav/?a=1', 'BalaBala').ok, false);
    assert.equal(resolveWebDavPath('https://dav.jianguoyun.com/dav/', 'https://dav.jianguoyun.com/dav/BalaBala').ok, false);
    assert.equal(resolveWebDavPath('https://dav.jianguoyun.com/dav/', '../secret').ok, false);
    assert.equal(resolveWebDavPath('https://dav.jianguoyun.com/dav/', 'a/./b').ok, false);
    assert.equal(resolveWebDavPath('https://dav.jianguoyun.com/dav/', 'bad*dir').ok, false);
    assert.equal(resolveWebDavPath('https://dav.jianguoyun.com/dav/', 'BalaBala', 'sub/backup.json').ok, false);
    assert.equal(resolveWebDavPath('', '../escape').ok, false);
    assert.equal(resolveWebDavPath('', '../escape').level, 'error');
    assert.equal(resolveWebDavPath('', 'BalaBala').isEmptyUrl, true);
  });

  it('preserves local WebDAV URL and remoteDir cleanly across legacy & split backup restores', () => {
    assert.deepEqual(
      mergeRestoredWebDavConfig('', '', 'https://dav.jianguoyun.com/dav/', 'BalaBala'),
      { webDavUrl: 'https://dav.jianguoyun.com/dav/', webDavRemoteDir: 'BalaBala' }
    );
    assert.deepEqual(
      mergeRestoredWebDavConfig('https://dav.jianguoyun.com/dav/BalaBala/', '', 'https://dav.jianguoyun.com/dav/', 'BalaBala'),
      { webDavUrl: 'https://dav.jianguoyun.com/dav/', webDavRemoteDir: 'BalaBala' }
    );
    assert.deepEqual(
      mergeRestoredWebDavConfig('https://dav.jianguoyun.com/dav', '', 'https://dav.jianguoyun.com/dav/', 'Sync/BalaBala'),
      { webDavUrl: 'https://dav.jianguoyun.com/dav', webDavRemoteDir: 'Sync/BalaBala' }
    );
    assert.deepEqual(
      mergeRestoredWebDavConfig('https://other.example.com/dav/OldDir/', '', 'https://dav.jianguoyun.com/dav/', 'BalaBala'),
      { webDavUrl: 'https://other.example.com/dav/OldDir/', webDavRemoteDir: '' }
    );
    assert.deepEqual(
      mergeRestoredWebDavConfig('https://alist.example.com/dav/', 'NewDir', 'https://dav.jianguoyun.com/dav/', 'BalaBala'),
      { webDavUrl: 'https://alist.example.com/dav/', webDavRemoteDir: 'NewDir' }
    );
  });

  it('wires SettingsRegistry search keywords, QA anchors, PrefsStore persistence, and WebDavClient remoteDir + formatHttpCatchError', () => {
    const item = SETTINGS_SEARCH_INDEX.find((x) => x.id === 'sr_webdav');
    assert.ok(item !== undefined, 'sr_webdav must exist in SettingsRegistry');
    assert.equal(item!.anchorId, 'webdav_server');
    assert.ok(matchSettingsSearchRank(item!, '远程目录', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '坚果云', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, 'WebDAV', false, false) > 0);

    const pageSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsWebDavPage.ets'), 'utf8');
    const clientSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/net/WebDavClient.ets'), 'utf8');
    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');

    for (const anchor of [
      'webdav_preset_jianguoyun',
      'webdav_url_input',
      'webdav_remote_dir_input',
      'webdav_user_input',
      'webdav_pass_input',
      'webdav_filename_input',
      'webdav_path_preview_card',
      'webdav_path_preview_dir',
      'webdav_path_preview_file',
      'webdav_fill_default_dir_btn',
      'webdav_fix_dav_prefix_btn',
      'webdav_test_conn_row',
      'webdav_upload_row',
      'webdav_download_row'
    ]) {
      assert.equal(pageSrc.includes(`'${anchor}'`), true, `SettingsWebDavPage missing QA anchor: ${anchor}`);
    }
    assert.equal(pageSrc.includes('this.cfg.webDavRemoteDir'), true);
    assert.equal(clientSrc.includes('resolveWebDavPath('), true);
    assert.equal(clientSrc.includes('ensureDirectoryChain('), true);
    assert.equal(clientSrc.includes('probeDirectoryStatus('), true);
    assert.equal(clientSrc.includes('formatHttpCatchError('), true, 'WebDavClient must format rcp catch errors via shared formatHttpCatchError');
    assert.equal(clientSrc.includes('String(e)'), false, 'WebDavClient must not leak [object Object] via raw String(e)');
    assert.equal(prefsSrc.includes('webDavRemoteDir: string;'), true);
    assert.equal(prefsSrc.includes("mergeStr('webDavRemoteDir'"), true);
    assert.equal(prefsSrc.includes('mergeRestoredWebDavConfig('), true);
  });
});

// ============================================================================
// Suite 30: Tri-Fold / Large-Screen Wide Split Ratio, Drag-to-Resize & #403 PanelMetrics Fusion (#408)
// ============================================================================
describe('Suite 30: Tri-Fold / Large-Screen Wide Split Ratio, Drag-to-Resize & Fold Adaptation (#408)', () => {
  SafeArea.isTabletOrDesktopDevice = () => false;

  it('aligns Mate XT tri-fold and large-screen defaults to official 67.5:32.5 while protecting narrow and ultra-wide screens', () => {
    // Huawei Mate XT unfolded (3184x2232 px @ 3.0x = 1061x744 vp; @ 3.25x = 980x687 vp)
    const xt3 = makeVp({ winW: 1061, winH: 744, panelWinW: 1061, panelWinH: 744, largeScreen: true });
    assert.equal(geoIsWideSplitLayout(xt3), true);
    assert.equal(geoSplitStageWidth(xt3), 716);
    assert.equal(geoSinglePanelAvailWidth(xt3), 345);
    assert.equal(geoIsCompactSplitPanelRaw(xt3), true);
    assert.equal(geoFormatSplitRatioText(716, 1061), '67% : 33%');
    assert.equal(geoSplitSubReplySheetWidth(1061, 716), 345);

    const xt325 = makeVp({ winW: 980, winH: 687, panelWinW: 980, panelWinH: 687, largeScreen: true });
    assert.equal(geoSplitStageWidth(xt325), 662);
    assert.equal(geoSinglePanelAvailWidth(xt325), 318);

    // Pura X Max landscape (939x664) keeps 67.5% with >= 300vp right panel
    const pxm = makeVp({ winW: 939, winH: 664, panelWinW: 939, panelWinH: 664, largeScreen: true });
    assert.equal(geoSplitStageWidth(pxm), 634);
    assert.equal(geoSinglePanelAvailWidth(pxm), 305);

    // Narrower wide-split (840x710) floors default right column at WIDE_SPLIT_DEFAULT_MIN_RIGHT_VP (300vp)
    const narrowWide = makeVp({ winW: 840, winH: 710, panelWinW: 840, panelWinH: 710, largeScreen: true });
    assert.equal(geoSplitStageWidth(narrowWide), 840 - WIDE_SPLIT_DEFAULT_MIN_RIGHT_VP);
    assert.equal(geoSinglePanelAvailWidth(narrowWide), WIDE_SPLIT_DEFAULT_MIN_RIGHT_VP);

    // 2in1 ultra-wide (1920x1080) caps default right column at WIDE_SPLIT_DEFAULT_MAX_RIGHT_VP (460vp)
    const desktop = makeVp({ winW: 1920, winH: 1080, panelWinW: 1920, panelWinH: 1080, largeScreen: true });
    assert.equal(geoSplitStageWidth(desktop), 1920 - WIDE_SPLIT_DEFAULT_MAX_RIGHT_VP);
    assert.equal(geoSinglePanelAvailWidth(desktop), WIDE_SPLIT_DEFAULT_MAX_RIGHT_VP);
    assert.equal(WIDE_SPLIT_DEFAULT_RATIO, 0.675);
  });

  it('resolves press-and-drag resizing with safe clamps, smooth fine-tuning, magnetic snap-to-default, and portrait isolation', () => {
    const xt = makeVp({ winW: 1061, winH: 744, panelWinW: 1061, panelWinH: 744, largeScreen: true });
    const bounds = geoSplitStageBounds(xt);
    assert.equal(bounds.isPortraitSplit, false);
    assert.equal(bounds.defaultLeftW, 716);
    assert.equal(bounds.minLeftW, Math.max(WIDE_SPLIT_DRAG_MIN_LEFT_VP, Math.round(1061 * 0.48)));
    assert.equal(bounds.maxLeftW, 1061 - WIDE_SPLIT_DRAG_MIN_RIGHT_VP);

    // Small fine-tune drag away from default does NOT stick back to default
    const fineStep = geoResolveSplitDragStep(xt, bounds.defaultLeftW, 10, false);
    assert.equal(fineStep.snappedToDefault, false);
    assert.equal(fineStep.stageW, 726);
    assert.equal(fineStep.ratio > 0, true);
    assert.equal(fineStep.hasLeftDefaultDetent, false);

    // Dragging far right clamps to maxLeftW (protects right column >= 276vp)
    const farRight = geoResolveSplitDragStep(xt, bounds.defaultLeftW, 300, false);
    assert.equal(farRight.stageW, bounds.maxLeftW);
    assert.equal(farRight.hitMaxBound, true);
    assert.equal(farRight.hasLeftDefaultDetent, true);
    assert.ok(1061 - farRight.stageW >= WIDE_SPLIT_DRAG_MIN_RIGHT_VP);

    // Dragging far left clamps to minLeftW (protects video stage >= 48% / 400vp)
    const farLeft = geoResolveSplitDragStep(xt, bounds.defaultLeftW, -500, false);
    assert.equal(farLeft.stageW, bounds.minLeftW);
    assert.equal(farLeft.hitMinBound, true);

    // Returning within +-8vp of default after leaving detent snaps magnetically to ratio=0 (auto default)
    const snapped = geoResolveSplitDragStep(xt, bounds.defaultLeftW, 5, true);
    assert.equal(snapped.snappedToDefault, true);
    assert.equal(snapped.stageW, bounds.defaultLeftW);
    assert.equal(snapped.ratio, 0);

    // Active dragStageWidthVp overrides persisted ratio synchronously and stays clamped
    const liveDrag = makeVp({ ...xt, wideSplitRatio: 0.58, dragStageWidthVp: 760 });
    assert.equal(geoSplitStageWidth(liveDrag), 760);
    assert.equal(geoSplitStageWidth(makeVp({ ...xt, dragStageWidthVp: 9999 })), bounds.maxLeftW);

    // Saved landscape wideSplitRatio never breaks portrait-video aspect split on Mate X (710x780)
    const mateXPortrait = makeVp({
      winW: 710, winH: 780, panelWinW: 710, panelWinH: 780,
      largeScreen: true, videoW: 1080, videoH: 1920, wideSplitRatio: 0.74
    });
    assert.equal(geoIsPortraitSplitLayout(mateXPortrait), true);
    assert.equal(geoSplitStageWidth(mateXPortrait), 439);
    // Session portraitSplitRatio works within portrait bounds
    const mateXPortraitDragged = makeVp({ ...mateXPortrait, portraitSplitRatio: 0.5 });
    assert.equal(geoSplitStageWidth(mateXPortraitDragged), 355);
  });

  it('adapts cleanly across tri-fold fold/unfold transitions and clamps saved ratio on narrower screens', () => {
    const savedRatio = 0.72;
    // 1. Triple-screen unfolded (1061x744)
    const triple = makeVp({ winW: 1061, winH: 744, panelWinW: 1061, panelWinH: 744, largeScreen: true, wideSplitRatio: savedRatio });
    assert.equal(geoIsWideSplitLayout(triple), true);
    assert.equal(geoSplitStageWidth(triple), 764);

    // 2. Folded to M-state dual-screen (710x780) -> exits wide split, full width top stage
    const dual = makeVp({ winW: 710, winH: 780, panelWinW: 710, panelWinH: 780, largeScreen: true, wideSplitRatio: savedRatio });
    assert.equal(geoIsWideSplitLayout(dual), false);
    assert.equal(geoEffectiveStageW(dual), 710);

    // 3. Folded to single-screen phone (390x844) -> normal portrait layout
    const single = makeVp({ winW: 390, winH: 844, panelWinW: 390, panelWinH: 844, largeScreen: false, wideSplitRatio: savedRatio });
    assert.equal(geoIsWideSplitLayout(single), false);
    assert.equal(geoEffectiveStageW(single), 390);

    // 4. Narrower wide-split window (840x700) clamps saved 0.72 so right panel never drops below 276vp
    const narrow = makeVp({ winW: 840, winH: 700, panelWinW: 840, panelWinH: 700, largeScreen: true, wideSplitRatio: savedRatio });
    assert.equal(geoIsWideSplitLayout(narrow), true);
    assert.equal(geoSplitStageWidth(narrow), 840 - WIDE_SPLIT_DRAG_MIN_RIGHT_VP);
  });

  it('normalizes playerWideSplitRatio, routes strictly to playback domain, and syncs AppStorage', () => {
    assert.equal(normalizeWideSplitRatio(0), 0);
    assert.equal(normalizeWideSplitRatio(-0.5), 0);
    assert.equal(normalizeWideSplitRatio(Number.NaN), 0);
    assert.equal(normalizeWideSplitRatio(0.2), 0.48);
    assert.equal(normalizeWideSplitRatio(0.95), 0.78);
    assert.equal(normalizeWideSplitRatio(0.6954), 0.695);

    const before = PrefsStore.settings();
    assert.equal(before.playerWideSplitRatio, 0);

    const revBefore = {
      appearance: AppStorage.get<number>('appearanceRev') ?? 0,
      danmaku: AppStorage.get<number>('danmakuRev') ?? 0,
      playback: AppStorage.get<number>('playbackRev') ?? 0,
      filter: AppStorage.get<number>('filterRev') ?? 0,
      general: AppStorage.get<number>('generalRev') ?? 0,
      upRemark: AppStorage.get<number>('upRemarkRev') ?? 0
    };

    const next = PrefsStore.settings();
    next.playerWideSplitRatio = 0.7186;
    PrefsStore.saveSettings(next);

    assert.equal(PrefsStore.settings().playerWideSplitRatio, 0.719);
    assert.equal(AppStorage.get<number>('playerWideSplitRatio'), 0.719);
    assert.equal((AppStorage.get<number>('playbackRev') ?? 0) > revBefore.playback, true);
    assert.equal(AppStorage.get<number>('appearanceRev') ?? 0, revBefore.appearance);
    assert.equal(AppStorage.get<number>('danmakuRev') ?? 0, revBefore.danmaku);
    assert.equal(AppStorage.get<number>('filterRev') ?? 0, revBefore.filter);
    assert.equal(AppStorage.get<number>('generalRev') ?? 0, revBefore.general);
    assert.equal(AppStorage.get<number>('upRemarkRev') ?? 0, revBefore.upRemark);

    // Restore default 0 cleanly
    const reset = PrefsStore.settings();
    reset.playerWideSplitRatio = 0;
    PrefsStore.saveSettings(reset);
    assert.equal(AppStorage.get<number>('playerWideSplitRatio'), 0);
  });

  it('exposes SettingsRegistry keywords, fuses #403 PlayerPanelMetrics live drag, and unifies PlayerSplitResizeHandle across VOD and Live', () => {
    const item = SETTINGS_SEARCH_INDEX.find((x) => x.id === 'sr_player_panel_tabs');
    assert.ok(item !== undefined, 'sr_player_panel_tabs must exist in SettingsRegistry');
    assert.ok(matchSettingsSearchRank(item!, '三折叠', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '分栏比例', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '评论区占比', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '拖动调节', false, false) > 0);

    const settingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPlayerPages.ets'), 'utf8');
    assert.equal(settingsSrc.includes("'settings_wide_split_ratio_row'"), true);

    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const liveSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');
    const dividerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerSplitDivider.ets'), 'utf8');

    assert.equal(playerSrc.includes("handleId: 'player_split_resize_handle'"), true);
    assert.equal(liveSrc.includes("handleId: 'live_split_resize_handle'"), true);
    assert.equal(playerSrc.includes('dragStageWidthVp: this.splitDragStageW'), true, 'PlayerPage must forward dragStageWidthVp into layoutVp and refreshPanelMetrics');
    assert.equal(liveSrc.includes('dragStageWidthVp: this.splitDragStageW'), true, 'LivePlayerPage must forward dragStageWidthVp into viewportSnapshot and refreshLivePanelMetrics');
    assert.equal(dividerSrc.includes('PanGesture'), true);
    assert.equal(dividerSrc.includes('TapGesture({ count: 2 })'), true);
    assert.equal(dividerSrc.includes('clearTimeout(this.tipTimer)'), true);
  });
});

// ============================================================================
// Suite 31: Guest Full Comments via Bilibili gRPC Codec, Routing & Setting (#409)
// ============================================================================
describe('Suite 31: Guest Full Comments via Bilibili gRPC Codec, Routing & Setting (#409)', () => {
  function pbVarint(raw: bigint | number): number[] {
    let v: bigint = typeof raw === 'bigint' ? raw : BigInt(Math.floor(raw));
    if (v < 0n) {
      v = (v + 0x10000000000000000n) & 0xffffffffffffffffn;
    }
    const out: number[] = [];
    while (v > 0x7fn) {
      out.push(Number((v & 0x7fn) | 0x80n));
      v >>= 7n;
    }
    out.push(Number(v));
    return out;
  }

  function pbInt(field: number, val: bigint | number): number[] {
    return pbVarint((field << 3) | 0).concat(pbVarint(val));
  }

  function pbBytes(field: number, bytes: number[] | Uint8Array): number[] {
    const arr: number[] = Array.isArray(bytes) ? bytes : Array.from(bytes);
    return pbVarint((field << 3) | 2).concat(pbVarint(arr.length), arr);
  }

  function pbStr(field: number, s: string): number[] {
    return pbBytes(field, Buffer.from(s, 'utf8'));
  }

  it('round-trips pure UTF-8 (including 4-byte surrogate pairs), Base64, RFC 1952 GZIP, and 5-byte gRPC frames', () => {
    const sample: string = 'BalaBala 评论测试 ASCII-123 \uD83D\uDE00\uD83C\uDF89 中日韩文本';
    const utf8: Uint8Array = encodeUtf8Pure(sample);
    assert.deepEqual(Buffer.from(utf8), Buffer.from(sample, 'utf8'));
    assert.equal(decodeUtf8Pure(utf8), sample);

    const b64: string = encodeBase64Pure(utf8);
    assert.equal(b64, Buffer.from(utf8).toString('base64'));
    assert.deepEqual(Buffer.from(decodeBase64Pure(b64)), Buffer.from(utf8));
    assert.deepEqual(Buffer.from(decodeBase64Pure(b64.replace(/=+$/, ''))), Buffer.from(utf8));

    // GZIP with both normal payload and extra FNAME header flag
    const bigText: string = sample.repeat(60);
    const rawPayload: Uint8Array = encodeUtf8Pure(bigText);
    const gzBuf: Buffer = zlib.gzipSync(Buffer.from(rawPayload));
    const inflated: Uint8Array | null = gunzipPure(new Uint8Array(gzBuf));
    assert.ok(inflated !== null);
    assert.equal(decodeUtf8Pure(inflated), bigText);

    // Uncompressed gRPC frame round-trip
    const framed: ArrayBuffer = frameGrpcPayload(rawPayload);
    const unframed = unframeGrpcPayload(framed);
    assert.equal(unframed.ok, true);
    assert.equal(unframed.compressed, false);
    assert.ok(unframed.payload !== null);
    assert.equal(decodeUtf8Pure(unframed.payload), bigText);

    // GZIP-compressed gRPC frame (flag=1) round-trip
    const gzFrame = Buffer.alloc(5 + gzBuf.length);
    gzFrame[0] = 1;
    gzFrame.writeUInt32BE(gzBuf.length, 1);
    gzBuf.copy(gzFrame, 5);
    const unframedGz = unframeGrpcPayload(new Uint8Array(gzFrame));
    assert.equal(unframedGz.ok, true);
    assert.equal(unframedGz.compressed, true);
    assert.ok(unframedGz.payload !== null);
    assert.equal(decodeUtf8Pure(unframedGz.payload), bigText);

    // Truncated / invalid flag frames must fail gracefully
    assert.equal(unframeGrpcPayload(new Uint8Array([0, 0, 0, 10, 1, 2])).ok, false);
    assert.equal(unframeGrpcPayload(new Uint8Array([2, 0, 0, 0, 0])).ok, false);
  });

  it('encodes MainListReq / DetailListReq / DialogListReq with 64-bit bigint IDs and builds anonymous gRPC headers', () => {
    const bigDynOid: string = '1012345678901234567';
    const mainBytes: Uint8Array | null = encodeMainListReq(bigDynOid, 17, 3, 'next_tok_1', '326972522416');
    assert.ok(mainBytes !== null && mainBytes.byteLength > 20);
    assert.equal(encodeMainListReq('', 1, 3), null);
    assert.equal(encodeMainListReq('not_a_num', 1, 3), null);

    const detBytes: Uint8Array | null = encodeDetailListReq(bigDynOid, 17, '326972522416', 3, 'sub_off_2', '326972529999');
    assert.ok(detBytes !== null && detBytes.byteLength > 20);
    assert.equal(encodeDetailListReq('170001', 1, '', 3), null);

    const dlgBytes: Uint8Array | null = encodeDialogListReq('170001', 1, '1353715029', '1796347201', 'dlg_off_1');
    assert.ok(dlgBytes !== null && dlgBytes.byteLength > 15);
    assert.equal(encodeDialogListReq('170001', 1, '1353715029', '0'), null);

    const traceId: string = buildGrpcTraceId(1700000000000);
    assert.match(traceId, /^[0-9a-f]{32}:[0-9a-f]{16}:0:0$/);

    const hdrs: Record<string, string> = buildReplyGrpcHeaders('XY1234567890ABCDEF1234567890ABCDEF123');
    assert.equal(hdrs['content-type'], 'application/grpc');
    assert.equal(hdrs['grpc-encoding'], 'gzip');
    assert.equal(hdrs['grpc-accept-encoding'], 'gzip,identity');
    assert.equal(hdrs['authorization'], undefined, 'Guest gRPC headers must never leak authorization');
    assert.equal(hdrs['cookie'], undefined, 'Guest gRPC headers must never attach Web cookies');
    assert.ok(hdrs['x-bili-metadata-bin'].length > 10);
    assert.ok(hdrs['x-bili-device-bin'].length > 10);
    assert.ok(hdrs['x-bili-fawkes-req-bin'].length > 5);
    assert.ok(hdrs['x-bili-network-bin'].length > 0);
    assert.ok(hdrs['x-bili-locale-bin'].length > 5);
    assert.equal(BILI_GRPC_BASE, 'https://grpc.biliapi.net');
    assert.equal(BILI_GRPC_REPLY_MAIN_LIST, '/bilibili.main.community.reply.v1.Reply/MainList');
    assert.equal(BILI_GRPC_REPLY_DETAIL_LIST, '/bilibili.main.community.reply.v1.Reply/DetailList');
    assert.equal(BILI_GRPC_REPLY_DIALOG_LIST, '/bilibili.main.community.reply.v1.Reply/DialogList');
  });

  it('decodes MainListReply / DetailListReply / DialogListReply including signed officialVerify, bigints, emotes, pictures, urls, and tops', () => {
    const buildReplyMsg = (opts: {
      id: bigint;
      oid: bigint;
      mid: bigint;
      uname: string;
      msg: string;
      like: number;
      rcount: number;
      officialMode: 'unverified' | 'personal_zero_empty_msg' | 'org_one';
      vipStatus?: number;
      upLike?: boolean;
      upReply?: boolean;
      isUpTop?: boolean;
      location?: string;
      subs?: number[][];
      withMedia?: boolean;
    }): number[] => {
      const m2Basic = pbInt(1, opts.mid)
        .concat(pbStr(2, opts.uname), pbStr(4, 'https://i0.hdslb.com/bfs/face/test.jpg'), pbInt(5, 6));
      const m2Official = opts.officialMode === 'personal_zero_empty_msg'
        ? []
        : pbInt(1, opts.officialMode === 'org_one' ? 1 : -1);
      const m2Vip = pbInt(2, opts.vipStatus ?? 0);
      const memberV2 = pbBytes(1, m2Basic).concat(pbBytes(2, m2Official), pbBytes(3, m2Vip));

      let content = pbStr(1, opts.msg);
      if (opts.withMedia) {
        const emoteVal = pbInt(1, 2).concat(pbStr(2, 'https://i0.hdslb.com/bfs/emote/doge.png'), pbStr(8, '[大笑]'));
        const emoteEntry = pbStr(1, '[大笑]').concat(pbBytes(2, emoteVal));
        const urlExtra = pbInt(1, 0).concat(pbInt(4, 0), pbInt(5, 1));
        const urlVal = pbStr(1, '商品链接').concat(pbStr(13, 'https://mall.bilibili.com/item'), pbBytes(10, urlExtra));
        const urlEntry = pbStr(1, 'https://b23.tv/mall-123').concat(pbBytes(2, urlVal));
        const picMsg = pbStr(1, 'http://i0.hdslb.com/bfs/new_dyn/pic1.jpg');
        content = content.concat(pbBytes(3, emoteEntry), pbBytes(5, urlEntry), pbBytes(9, picMsg));
      }

      let ctrl = pbInt(1, 0);
      if (opts.upLike) ctrl = ctrl.concat(pbInt(2, 1));
      if (opts.upReply) ctrl = ctrl.concat(pbInt(3, 1));
      if (opts.isUpTop) ctrl = ctrl.concat(pbInt(12, 1));
      if (opts.location) ctrl = ctrl.concat(pbStr(25, opts.location));

      let out: number[] = [];
      for (const s of (opts.subs ?? [])) {
        out = out.concat(pbBytes(1, s));
      }
      out = out.concat(
        pbInt(2, opts.id),
        pbInt(3, opts.oid),
        pbInt(4, 1),
        pbInt(5, opts.mid),
        pbInt(9, opts.like),
        pbInt(10, 1734000000),
        pbInt(11, opts.rcount),
        pbBytes(12, content),
        pbBytes(14, ctrl),
        pbBytes(15, memberV2)
      );
      return out;
    };

    const bigOid: bigint = 1012345678901234567n;
    const sub1 = buildReplyMsg({ id: 9001n, oid: bigOid, mid: 122541n, uname: 'UP主', msg: '回复1', like: 5, rcount: 0, officialMode: 'personal_zero_empty_msg' });
    const sub2 = buildReplyMsg({ id: 9002n, oid: bigOid, mid: 20002n, uname: '路人2', msg: '回复2', like: 2, rcount: 0, officialMode: 'unverified' });
    const sub3 = buildReplyMsg({ id: 9003n, oid: bigOid, mid: 20003n, uname: '路人3', msg: '回复3', like: 1, rcount: 0, officialMode: 'unverified' });
    const sub4 = buildReplyMsg({ id: 9004n, oid: bigOid, mid: 20004n, uname: '路人4', msg: '回复4', like: 0, rcount: 0, officialMode: 'unverified' });

    const upTopMsg = buildReplyMsg({
      id: 8000n, oid: bigOid, mid: 122541n, uname: 'UP主', msg: '置顶评论', like: 999, rcount: 4,
      officialMode: 'personal_zero_empty_msg', vipStatus: 1, isUpTop: true, location: 'IP属地：上海'
    });
    const normalMsg = buildReplyMsg({
      id: 8001n, oid: bigOid, mid: 3546952513882688n, uname: '普通用户', msg: '带图带表情 [大笑]', like: 88, rcount: 4,
      officialMode: 'unverified', upLike: true, upReply: true, subs: [sub1, sub2, sub3, sub4], withMedia: true
    });
    const orgMsg = buildReplyMsg({
      id: 8002n, oid: bigOid, mid: 99999n, uname: '机构号', msg: '官方说明', like: 12, rcount: 0,
      officialMode: 'org_one'
    });

    const cursorMsg = pbInt(1, 2).concat(pbInt(4, 0));
    const subjMsg = pbInt(1, 122541n).concat(pbInt(16, 184092));
    const pagMsg = pbStr(1, '{"type":1,"direction":1,"session_id":"abc"}');

    const mainPayload = new Uint8Array(
      pbBytes(1, cursorMsg)
        .concat(pbBytes(2, normalMsg), pbBytes(2, orgMsg), pbBytes(3, subjMsg), pbBytes(4, upTopMsg), pbBytes(20, pagMsg))
    );
    const main = decodeMainListReply(mainPayload);
    assert.equal(main.upMidStr, '122541');
    assert.equal(main.serverTotal, 184092);
    assert.equal(main.isEnd, false);
    assert.equal(main.nextCursor, 2);
    assert.equal(main.nextOffset, '{"type":1,"direction":1,"session_id":"abc"}');
    assert.equal(main.topReplies.length, 1);
    assert.equal(main.topReplies[0].isTop, true);
    assert.equal(main.topReplies[0].officialVerify, 0, 'Proto3 empty MemberV2.official message must decode as verify_type=0');
    assert.equal(main.topReplies[0].location, 'IP属地：上海');
    assert.equal(main.replies.length, 2);
    assert.equal(main.replies[0].rpid, '8001');
    assert.equal(main.replies[0].oid, '1012345678901234567');
    assert.equal(main.replies[0].midStr, '3546952513882688');
    assert.equal(main.replies[0].officialVerify, -1, 'Signed int64 -1 must never overflow into positive verified state');
    assert.equal(main.replies[0].subReplies.length, 3, 'MainList preview sub-replies cap at 3');
    assert.equal(main.replies[0].emotes.length, 1);
    assert.equal(main.replies[0].emotes[0].size, 2);
    assert.equal(main.replies[0].pictures.length, 1);
    assert.equal(main.replies[0].urls.length, 1);
    assert.equal(main.replies[0].urls[0].goodsCmControl, 1);
    assert.equal(main.replies[1].officialVerify, 1);

    // DetailList must NOT cap root.subReplies at 3
    const detailPayload = new Uint8Array(
      pbBytes(1, cursorMsg).concat(pbBytes(2, subjMsg), pbBytes(3, normalMsg), pbInt(6, 3), pbBytes(8, pbStr(1, 'det_off_2')))
    );
    const detail = decodeDetailListReply(detailPayload);
    assert.ok(detail.root !== null);
    assert.equal(detail.replies.length, 4, 'DetailList must return all sub-replies on root without 3-item cap');
    assert.equal(detail.nextOffset, 'det_off_2');
    assert.equal(detail.mode, 3);

    // DialogList
    const dialogPayload = new Uint8Array(
      pbBytes(1, pbInt(1, 69).concat(pbInt(4, 0))).concat(pbBytes(2, subjMsg), pbBytes(3, sub1), pbBytes(3, sub2), pbBytes(5, pbStr(1, 'dlg_off_2')))
    );
    const dlg = decodeDialogListReply(dialogPayload);
    assert.equal(dlg.replies.length, 2);
    assert.equal(dlg.nextCursor, 69);
    assert.equal(dlg.nextOffset, 'dlg_off_2');
    assert.equal(dlg.isEnd, false);
  });

  it('decodes Bilibili gRPC error status details including 12006, closed 12002, and negative -404', () => {
    // Real captured wire base64 for 12006 (unpadded!)
    const st12006 = decodeGrpcStatusFromHeaders({
      'grpc-status': '2',
      'grpc-status-details-bin': 'CAISBTEyMDA2Gj8KJ3R5cGUuZ29vZ2xlYXBpcy5jb20vYmlsaWJpbGkucnBjLlN0YXR1cxIUCOZdEg/msqHmnInor6Xor4Torro'
    });
    assert.equal(st12006.grpcStatus, 2);
    assert.equal(st12006.bizCode, 12006);
    assert.equal(st12006.message, '没有该评论');

    // Real captured wire base64 for -404
    const st404 = decodeGrpcStatusFromHeaders({
      'grpc-status': '2',
      'grpc-status-details-bin': 'CAISBC00MDQaRAondHlwZS5nb29nbGVhcGlzLmNvbS9iaWxpYmlsaS5ycGMuU3RhdHVzEhkI7Pz/////////ARIM5ZWl6YO95pyo5pyJ'
    });
    assert.equal(st404.bizCode, -404);
    assert.equal(st404.message, '啥都木有');

    // Synthetic 12002 (comment closed)
    const innerClosed = pbInt(1, 12002).concat(pbStr(2, '评论区已关闭'));
    const anyClosed = pbStr(1, 'type.googleapis.com/bilibili.rpc.Status').concat(pbBytes(2, innerClosed));
    const outerClosed = pbInt(1, 2).concat(pbStr(2, '12002'), pbBytes(3, anyClosed));
    const stClosed = decodeGrpcStatusFromHeaders({
      'grpc-status': '2',
      'grpc-status-details-bin': Buffer.from(outerClosed).toString('base64')
    });
    assert.equal(stClosed.bizCode, 12002);
    assert.equal(stClosed.message, '评论区已关闭');
  });

  it('routes guest gRPC policy, 3-state cursor isolation, brother dialog footer hint, PrefsStore/PrefsDomains defaults, and wiring invariants', () => {
    assert.equal(shouldUseGuestReplyGrpc(false, true), true);
    assert.equal(shouldUseGuestReplyGrpc(false, false), false);
    assert.equal(shouldUseGuestReplyGrpc(true, true), false);
    assert.equal(shouldUseGuestReplyGrpc(true, false), false);

    // 3-state cursor channel tag prevents logged-in / guest-gRPC / guest-Web cursor contamination
    assert.equal(replyCursorChannelTag(true, true), '1');
    assert.equal(replyCursorChannelTag(true, false), '1');
    assert.equal(replyCursorChannelTag(false, true), 'g');
    assert.equal(replyCursorChannelTag(false, false), '0');

    const def = defaultAppSettings();
    assert.equal(def.guestFullComments, true, 'guestFullComments must default to true so guests see full comments out of the box');
    assert.equal(classifyPrefsFieldDomain('guestFullComments'), 'filter');
    const changed = computeChangedPrefsDomains(def, Object.assign({}, def, { guestFullComments: false }));
    assert.equal(changed.any, true);
    assert.equal(changed.filter, true);
    assert.equal(changed.appearance, false);
    assert.equal(changed.danmaku, false);
    assert.equal(changed.playback, false);
    assert.equal(changed.general, false);

    const cmtApiSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliCommentApi.ets'), 'utf8');
    const dynSetSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDynCommentPage.ets'), 'utf8');
    const regSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsRegistry.ets'), 'utf8');
    const httpSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/net/BiliHttp.ets'), 'utf8');
    const subSheetSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerSubReplySheet.ets'), 'utf8');

    assert.equal(httpSrc.includes('static async postRawBytes('), true);
    assert.equal(cmtApiSrc.includes("acceptedSource !== 'grpc_main'"), true, 'Must guard hot cold-start Web fallback from overwriting grpc_main cursor');
    assert.equal(cmtApiSrc.includes('replyCursorChannelTag('), true, 'BiliCommentApi must isolate cursors via 3-state replyCursorChannelTag');
    assert.equal(cmtApiSrc.includes('BILI_GRPC_REPLY_MAIN_LIST'), true);
    assert.equal(cmtApiSrc.includes('BILI_GRPC_REPLY_DETAIL_LIST'), true);
    assert.equal(cmtApiSrc.includes('BILI_GRPC_REPLY_DIALOG_LIST'), true);
    assert.equal(dynSetSrc.includes("'settings_guest_full_comments_toggle'"), true);
    assert.equal(regSrc.includes("'sr_guest_full_comments'"), true);
    assert.equal(subSheetSrc.includes('!PrefsStore.settings().guestFullComments'), true, 'PlayerSubReplySheet must not show guest login nag when gRPC full comments already loaded the full dialog');
  });
});

// ============================================================================
// Suite 32: Sub-Reply Sheet Horizontal Swipe, Hit-Test Guard & Wide-Split Handle Coordination (#410 x #408)
// ============================================================================
describe('Suite 32: Sub-reply sheet horizontal swipe, hit-test guard & wide-split handle coordination (#410)', () => {
  it('computes reactive disableSwipe, live gesture judge rejection, info-panel BLOCK_DESCENDANTS, and split-handle subSheet yield accurately', () => {
    // Baseline: no sheet open -> panel swipe and info panel hit-test stay enabled
    assert.equal(playerShouldDisablePanelSwipe({ subSheetOpen: false, anySheetOpen: false }), false);
    assert.equal(playerShouldRejectPanelSwipeGesture({ subSheetOpen: false, subSheetDismissing: false, anySheetOpen: false }), false);
    assert.equal(playerShouldBlockInfoPanelHitTest({ subSheetOpen: false, isFullscreen: false }), false);

    // Sub-reply sheet open in non-fullscreen -> disable Swiper, reject pan gesture, and block info-panel hit-test
    assert.equal(playerShouldDisablePanelSwipe({ subSheetOpen: true, anySheetOpen: true }), true);
    assert.equal(playerShouldRejectPanelSwipeGesture({ subSheetOpen: true, subSheetDismissing: false, anySheetOpen: true }), true);
    assert.equal(playerShouldBlockInfoPanelHitTest({ subSheetOpen: true, isFullscreen: false }), true);

    // Sub-reply sheet dismissing (~250ms transition where subSheetOpen=false, subSheetDismissing=true):
    // Reactive attributes must already be false (never depend on non-@State subSheetDismissing),
    // while live gesture judge continues rejecting stray horizontal swipes until onDisappear clears subSheetDismissing
    assert.equal(playerShouldDisablePanelSwipe({ subSheetOpen: false, anySheetOpen: false }), false);
    assert.equal(playerShouldBlockInfoPanelHitTest({ subSheetOpen: false, isFullscreen: false }), false);
    assert.equal(playerShouldRejectPanelSwipeGesture({ subSheetOpen: false, subSheetDismissing: true, anySheetOpen: false }), true);

    // Fullscreen sub-reply sheet: info panel is Visibility.None, no need to set BLOCK_DESCENDANTS; Swiper stays disabled
    assert.equal(playerShouldBlockInfoPanelHitTest({ subSheetOpen: true, isFullscreen: true }), false);
    assert.equal(playerShouldDisablePanelSwipe({ subSheetOpen: true, anySheetOpen: true }), true);

    // Other modal sheets open -> Swiper stays disabled while info-panel BLOCK_DESCENDANTS is scoped to enableOutsideInteractive subSheet
    assert.equal(playerShouldDisablePanelSwipe({ subSheetOpen: false, anySheetOpen: true }), true);
    assert.equal(playerShouldRejectPanelSwipeGesture({ subSheetOpen: false, subSheetDismissing: false, anySheetOpen: true }), true);
    assert.equal(playerShouldBlockInfoPanelHitTest({ subSheetOpen: false, isFullscreen: false }), false);

    // Cross-ticket (#408 x #410): wide-split resize handle hides while side sub-reply drawer is open or during fullscreen/rotation/lock
    const baseVis = {
      isFullscreen: false,
      isWideSplit: true,
      heroActive: false,
      screenLocked: false,
      windowRotating: false,
      orientationTransitioning: false,
      subSheetOpen: false
    };
    assert.equal(playerShouldShowSplitResizeHandle(baseVis), true);
    assert.equal(playerShouldShowSplitResizeHandle({ ...baseVis, subSheetOpen: true }), false);
    assert.equal(playerShouldShowSplitResizeHandle({ ...baseVis, isFullscreen: true }), false);
    assert.equal(playerShouldShowSplitResizeHandle({ ...baseVis, isWideSplit: false }), false);
    assert.equal(playerShouldShowSplitResizeHandle({ ...baseVis, windowRotating: true }), false);
    assert.equal(playerShouldShowSplitResizeHandle({ ...baseVis, screenLocked: true }), false);
  });

  it('wires both PlayerPage panel Swipers, both InfoPanel branches, and shared split-handle visibility without reading non-@State subSheetDismissing in reactive props', () => {
    const playerSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const liveSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');

    // Both panelSwiperCtrl (portrait / wide split) and dualRightSwiperCtrl (foldable bottom dual-column) must wire disableSwipe + gesture judge
    const disableSwipeCount: number = playerSrc.split('.disableSwipe(this.shouldDisablePanelSwipe())').length - 1;
    const rejectGestureCount: number = playerSrc.split('this.shouldRejectPanelSwipeGesture()').length - 1;
    const hitBlockCount: number = playerSrc.split('.hitTestBehavior(this.shouldBlockInfoPanelHitTest() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)').length - 1;

    assert.equal(disableSwipeCount, 2, 'Both panelSwiperCtrl and dualRightSwiperCtrl must bind .disableSwipe(this.shouldDisablePanelSwipe())');
    assert.equal(rejectGestureCount, 2, 'Both panelSwiperCtrl and dualRightSwiperCtrl must guard built-in PAN_GESTURE with shouldRejectPanelSwipeGesture()');
    assert.equal(hitBlockCount, 2, 'Both immersive and classic InfoPanel Stack branches must guard hitTestBehavior with BLOCK_DESCENDANTS');

    // Both VOD and Live players share playerShouldShowSplitResizeHandle
    assert.equal(playerSrc.includes('playerShouldShowSplitResizeHandle('), true);
    assert.equal(liveSrc.includes('playerShouldShowSplitResizeHandle('), true);

    // Reactive helpers must NOT touch non-@State subSheetDismissing (which would stick disabled after onDisappear)
    const disableFnMatch = playerSrc.match(/private shouldDisablePanelSwipe\(\): boolean \{[\s\S]*?\n  \}/);
    const hitFnMatch = playerSrc.match(/private shouldBlockInfoPanelHitTest\(\): boolean \{[\s\S]*?\n  \}/);
    assert.ok(disableFnMatch !== null && !disableFnMatch[0].includes('subSheetDismissing'), 'shouldDisablePanelSwipe must remain strictly @State-driven');
    assert.ok(hitFnMatch !== null && !hitFnMatch[0].includes('subSheetDismissing'), 'shouldBlockInfoPanelHitTest must remain strictly @State-driven');
  });
});

// ============================================================================
// Suite 33: UGC Season Subscription, Collected Seasons Sync & SMS Expired-Code Guard (#399)
// ============================================================================
describe('Suite 33: UGC Season Subscription, Collected Seasons Sync & SMS Expired-Code Guard (#399)', () => {
  it('strictly restricts subscription eligibility to UGC seasons (never live, bangumi, or legacy series)', () => {
    assert.equal(canSubscribeUgcSeason(false, false, 12345), true);
    assert.equal(canSubscribeUgcSeason(true, false, 12345), false);
    assert.equal(canSubscribeUgcSeason(false, true, 12345), false);
    assert.equal(canSubscribeUgcSeason(false, false, 0), false);
    assert.equal(canSubscribeUgcSeason(false, false, -7), false);

    assert.equal(canSubscribeUpCollection('season', 9876), true);
    assert.equal(canSubscribeUpCollection('series', 9876), false);
    assert.equal(canSubscribeUpCollection('season', 0), false);

    assert.equal(isCollectedUgcSeasonType(COLLECTED_UGC_SEASON_TYPE), true);
    assert.equal(isCollectedUgcSeasonType(11), false);
    assert.equal(isCollectedUgcSeasonType(0), false);

    // 1-episode UGC season still surfaces the season card so users can subscribe; bangumi/series still need >1 eps
    assert.equal(shouldShowPlayerSeasonCard(false, 5, true), false);
    assert.equal(shouldShowPlayerSeasonCard(true, 1, true), true);
    assert.equal(shouldShowPlayerSeasonCard(true, 0, true), false);
    assert.equal(shouldShowPlayerSeasonCard(true, 1, false), false);
    assert.equal(shouldShowPlayerSeasonCard(true, 2, false), true);
  });

  it('isolates per-account season cache and guards against stale server bounce for 20s after user toggle', () => {
    const cache = new SeasonSubscribeCache(32, SEASON_SUB_LOCAL_GUARD_MS);
    assert.equal(cache.getCachedState(1001, 555), undefined);

    cache.rememberServerState(1001, 555, false, 10000);
    assert.equal(cache.getCachedState(1001, 555), false);
    // Different account must not inherit user 1001 state
    assert.equal(cache.getCachedState(2002, 555), undefined);

    // User subscribes at t=12000 -> stale server response (false) at t=20000 must be suppressed
    cache.rememberUserAction(1001, 555, true, 12000);
    assert.equal(cache.hasRecentUserOverride(1001, 555, 20000), true);
    assert.equal(cache.resolveEffectiveState(1001, 555, false, 20000), true);
    assert.equal(cache.rememberServerState(1001, 555, false, 25000), true);

    // After 20s guard expires (t=32000), fresh server state takes precedence cleanly
    assert.equal(cache.hasRecentUserOverride(1001, 555, 32000), false);
    assert.equal(cache.resolveEffectiveState(1001, 555, false, 32000), false);
    assert.equal(cache.getCachedState(1001, 555), false);
  });

  it('handles idempotent codes, error mapping, display labels, fav count & cross-page sync payload round-trip', () => {
    assert.equal(isSeasonSubscribeIdempotentSuccess(true, 11201), true);
    assert.equal(isSeasonSubscribeIdempotentSuccess(true, 11012), true);
    assert.equal(isSeasonSubscribeIdempotentSuccess(true, 11202), false);
    assert.equal(isSeasonSubscribeIdempotentSuccess(false, 11202), true);
    assert.equal(isSeasonSubscribeIdempotentSuccess(false, 11201), false);

    assert.ok(mapSeasonSubscribeErrorMessage(-101, 200, '', true).includes('重新登录'));
    assert.ok(mapSeasonSubscribeErrorMessage(-111, 200, '', true).includes('校验失效'));
    assert.ok(mapSeasonSubscribeErrorMessage(-352, 200, '', true).includes('风控'));
    assert.ok(mapSeasonSubscribeErrorMessage(-509, 200, '', true).includes('频繁'));
    assert.ok(mapSeasonSubscribeErrorMessage(11010, 200, '', true).includes('暂不可订阅'));
    assert.ok(mapSeasonSubscribeErrorMessage(0, 0, '', false).includes('网络异常'));
    assert.equal(mapSeasonSubscribeErrorMessage(999, 200, '自定义错误', true), '自定义错误');

    assert.equal(formatSeasonSubscribeLabel(false, false), '订阅合集');
    assert.equal(formatSeasonSubscribeLabel(false, true), '订阅');
    assert.equal(formatSeasonSubscribeLabel(true, false), '已订阅');
    assert.equal(formatSeasonSubscribeLabel(true, true), '已订阅');

    assert.equal(computeSeasonFavDisplayCount(10, 1), 11);
    assert.equal(computeSeasonFavDisplayCount(0, -1), 0);
    assert.equal(computeSeasonFavDisplayCount(1, -5), 0);

    const encoded = encodeSeasonFavChange(888123, true);
    assert.equal(encoded, '888123:1');
    assert.deepEqual(decodeSeasonFavChange(encoded), { seasonId: 888123, subscribed: true });
    assert.deepEqual(decodeSeasonFavChange(encodeSeasonFavChange(888123, false)), { seasonId: 888123, subscribed: false });
    assert.equal(decodeSeasonFavChange(''), null);
    assert.equal(decodeSeasonFavChange('0:1'), null);
    assert.equal(decodeSeasonFavChange('123:2'), null);
    assert.equal(decodeSeasonFavChange('abc:1'), null);
  });

  it('absorbs #399 SMS expired-code captchaKey reset into unified #398 evaluateWebSmsLoginResponse without duplicating parsers', () => {
    // Expired verification code (86205 / 1007) triggers shouldClearCaptchaKey=true
    const exp86205 = evaluateWebSmsLoginResponse(
      parseHttpJsonBody('{"code":86205,"message":"验证码失效，请重新获取","ttl":1,"data":null}', 200),
      false, false, false
    );
    assert.equal(exp86205.ok, false);
    assert.equal(exp86205.shouldClearCaptchaKey, true);
    assert.equal(exp86205.message, '验证码失效，请重新获取');

    const exp1007 = evaluateWebSmsLoginResponse(
      parseHttpJsonBody('{"code":1007,"message":"","ttl":1,"data":null}', 200),
      false, false, false
    );
    assert.equal(exp1007.ok, false);
    assert.equal(exp1007.shouldClearCaptchaKey, true);
    assert.ok(exp1007.message.includes('失效'));

    // Wrong code (1006) keeps captchaKey so user can fix a typo
    const wrong1006 = evaluateWebSmsLoginResponse(
      parseHttpJsonBody('{"code":1006,"message":"","ttl":1,"data":null}', 200),
      false, false, false
    );
    assert.equal(wrong1006.ok, false);
    assert.equal(wrong1006.shouldClearCaptchaKey, false);
    assert.ok(wrong1006.message.includes('验证码错误'));

    // Missing/bad params (-400) provides clear fallback message without clearing captchaKey
    const bad400 = evaluateWebSmsLoginResponse(
      parseHttpJsonBody('{"code":-400,"message":"","ttl":1,"data":null}', 200),
      false, false, false
    );
    assert.equal(bad400.ok, false);
    assert.equal(bad400.shouldClearCaptchaKey, false);
    assert.ok(bad400.message.includes('重新获取'));

    const loginSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/LoginPage.ets'), 'utf8');
    assert.equal(loginSrc.includes('res.shouldClearCaptchaKey === true'), true, 'LoginPage.submitSmsLogin must clear expired smsCaptchaKey');
  });

  it('locks down official API paths, platform=web parameter, PiP restore sync (#399 x #404), and QA anchors', () => {
    const actionApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliVideoActionApi.ets'), 'utf8');
    const favApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliFavoriteApi.ets'), 'utf8');
    const introSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerIntroTab.ets'), 'utf8');
    const epSheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerEpisodeShareSheets.ets'), 'utf8');
    const upSpaceSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/up/UpSpacePage.ets'), 'utf8');
    const favPageSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/FavoritesPage.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');

    assert.equal(API_PATH_SEASON_FAV, '/x/v3/fav/season/fav');
    assert.equal(API_PATH_SEASON_UNFAV, '/x/v3/fav/season/unfav');
    assert.equal(API_PATH_COLLECTED_LIST, '/x/v3/fav/folder/collected/list');
    assert.equal(
      actionApiSrc.includes('API_PATH_SEASON_FAV') || actionApiSrc.includes("'/x/v3/fav/season/fav'"),
      true,
      'Missing official season fav endpoint'
    );
    assert.equal(
      actionApiSrc.includes('API_PATH_SEASON_UNFAV') || actionApiSrc.includes("'/x/v3/fav/season/unfav'"),
      true,
      'Missing official season unfav endpoint'
    );
    assert.equal(
      actionApiSrc.includes('parseSeasonFavFromRelation(') || actionApiSrc.includes("data['season_fav']"),
      true,
      'archive/relation must parse data.season_fav'
    );
    assert.equal(
      favApiSrc.includes('API_PATH_COLLECTED_LIST') || favApiSrc.includes("'/x/v3/fav/folder/collected/list'"),
      true,
      'Missing collected/list endpoint'
    );
    assert.equal(favApiSrc.includes("'platform': 'web'"), true, 'collected/list must pass platform=web to include UGC seasons');

    assert.equal(introSrc.includes("'player_season_subscribe_btn'"), true, 'PlayerIntroTab missing player_season_subscribe_btn anchor');
    assert.equal(epSheetSrc.includes("'player_episode_sheet_season_sub_btn'"), true, 'PlayerEpisodeShareSheets missing player_episode_sheet_season_sub_btn anchor');
    assert.equal(upSpaceSrc.includes("'upspace_col_season_sub_btn'"), true, 'UpSpacePage missing upspace_col_season_sub_btn anchor');
    assert.equal(upSpaceSrc.includes("'upspace_filter_season_sub_btn'"), true, 'UpSpacePage missing upspace_filter_season_sub_btn anchor');
    assert.equal(favPageSrc.includes("'fav_collected_list'"), true, 'FavoritesPage missing fav_collected_list anchor');

    // Cross-ticket (#399 x #404): restoring from In-App PiP snapshot reconciles UGC season subscription state
    const restoreMatch = playerSrc.match(/private applyRestoredPipSnapshot\([\s\S]*?\n  \}/);
    assert.ok(restoreMatch !== null && restoreMatch[0].includes('this.reconcileSeasonSubscribeForDetail(snap.detail)'), 'applyRestoredPipSnapshot must reconcile season subscribe state');
  });
});

// ============================================================================
// Suite 34: PlayerControlLayout Customizable Spatial Positions, Slots & Live Brother Sync (#400)
// ============================================================================
describe('Suite 34: PlayerControlLayout Customizable Spatial Positions, Slots & Live Brother Sync (#400)', () => {
  it('preserves default SCBStatusBar safety and allows custom landscape/portrait top offsets', () => {
    const lsVp = makeVp({ winW: 844, winH: 390, isFullscreen: true, topInset: 38 });
    const ptFsVp = makeVp({ winW: 390, winH: 844, isFullscreen: true, topInset: 38 });
    const ptHalfVp = makeVp({ winW: 390, winH: 844, isFullscreen: false, topInset: 38 });

    // Auto mode (-1) matches legacy #344 behavior
    assert.equal(geoTopControlsBarPadTop(lsVp, 0, false, -1, 0), 42);
    assert.equal(geoTopControlsBarPadTop(lsVp, 60, false, -1, 0), 58);
    assert.equal(geoTopControlsBarPadTop(lsVp, 0, true, -1, 0), 10);

    // Custom landscape top pad lifts top bar cleanly (#400) and clamps to 4..72
    assert.equal(geoTopControlsBarPadTop(lsVp, 48, false, 10, 0), 10);
    assert.equal(geoTopControlsBarPadTop(lsVp, 48, false, 0, 0), 4);
    assert.equal(geoTopControlsBarPadTop(lsVp, 48, false, 120, 0), 72);

    // Portrait fullscreen honors clamped vertical offset without affecting portrait half-screen
    assert.equal(geoTopControlsBarPadTop(ptFsVp, 38, false, 10, 0), 42);
    assert.equal(geoTopControlsBarPadTop(ptFsVp, 38, false, 10, -10), 32);
    assert.equal(geoTopControlsBarPadTop(ptFsVp, 38, false, 10, 20), 62);
    assert.equal(geoTopControlsBarPadTop(ptHalfVp, 38, false, 10, -10), 4);
  });

  it('normalizes malformed configs, detects all 4 presets, and resolves spatial helpers', () => {
    const norm = normalizePlayerControlLayout({
      fsTopBarPadVp: 2,
      portraitFsTopOffsetVp: -99,
      fsTopSidePadVp: 99,
      fsBottomPadVp: 1,
      fsBottomSidePadVp: 3,
      fsBottomRowOrder: 'actions_top',
      lockBtnSide: 'right',
      lockBtnPosY: 95,
      lockBtnEdgePadVp: 2,
      fsStatusPos: 'bottom_left',
      fsClockFloatPos: 'bottom_right',
      fsClockFloatEdgeVp: 80,
      onlinePillPos: 'top_inline',
      sponsorPillSide: 'right',
      sponsorPillPosY: 5,
      danmakuCtrlPos: 'top',
      qualityBtnPos: 'hidden',
      speedBtnPos: 'invalid_val',
      danmakuCountPos: 'top'
    });
    assert.equal(norm.fsTopBarPadVp, 4);
    assert.equal(norm.portraitFsTopOffsetVp, -16);
    assert.equal(norm.fsTopSidePadVp, 64);
    assert.equal(norm.fsBottomPadVp, 4);
    assert.equal(norm.fsBottomSidePadVp, 6);
    assert.equal(norm.fsBottomRowOrder, 'actions_top');
    assert.equal(norm.lockBtnSide, 'right');
    assert.equal(norm.lockBtnPosY, 78);
    assert.equal(norm.lockBtnEdgePadVp, 6);
    assert.equal(norm.fsStatusPos, 'bottom_left');
    assert.equal(norm.fsClockFloatPos, 'bottom_right');
    assert.equal(norm.fsClockFloatEdgeVp, 64);
    assert.equal(norm.onlinePillPos, 'top_inline');
    assert.equal(norm.sponsorPillSide, 'right');
    assert.equal(norm.sponsorPillPosY, 20);
    assert.equal(norm.danmakuCtrlPos, 'top');
    assert.equal(norm.qualityBtnPos, 'hidden');
    assert.equal(norm.speedBtnPos, 'auto');
    assert.equal(norm.danmakuCountPos, 'top');

    // Presets round-trip cleanly
    const compact = buildPlayerLayoutPreset('compact_top');
    assert.equal(compact.layout.fsTopBarPadVp, 10);
    assert.equal(detectPlayerLayoutPreset(compact.layout, compact.controlBarStyle), 'compact_top');
    assert.ok(playerLayoutSummaryText(compact.layout, compact.controlBarStyle).includes('贴顶紧凑'));

    const oneHand = buildPlayerLayoutPreset('one_hand');
    assert.equal(oneHand.layout.fsBottomRowOrder, 'actions_top');
    assert.equal(oneHand.layout.lockBtnPosY, 54);
    assert.equal(detectPlayerLayoutPreset(oneHand.layout, oneHand.controlBarStyle), 'one_hand');

    const classicTop = buildPlayerLayoutPreset('classic_top');
    assert.equal(classicTop.controlBarStyle, 'classic');
    assert.equal(classicTop.layout.fsTopBarPadVp, 10);
    assert.equal(detectPlayerLayoutPreset(classicTop.layout, classicTop.controlBarStyle), 'classic_top');

    const def = defaultPlayerControlLayout();
    assert.equal(isPlayerControlLayoutDefault(def), true);
    assert.equal(resolveFsTopSidePad(true, def), 22);
    assert.equal(resolveFsTopSidePad(false, def), 10);
    assert.equal(resolveFsBottomPad(false, true, 20, def), 14);
    assert.equal(resolveFsBottomPad(true, false, 20, def), 30);
    assert.equal(resolveFsBottomSidePad(true, true, false, 28, def), 28);
    assert.equal(resolveFsBottomSidePad(true, true, false, 28, norm), 6);
    assert.equal(resolveLiveFsTopPad(true, true, 38, def), 14);
    assert.equal(resolveLiveFsTopPad(true, true, 38, compact.layout), 10);
    assert.equal(resolveFsClockFloatEdgePad(true, def), 10);
    assert.equal(resolveFsClockFloatEdgePad(true, compact.layout), 8);

    // Lock visibility modes
    assert.deepEqual(resolveLockButtonVisibility(true, false, 'auto'), { showLeft: true, showRight: false });
    assert.deepEqual(resolveLockButtonVisibility(true, true, 'auto'), { showLeft: true, showRight: true });
    assert.deepEqual(resolveLockButtonVisibility(true, false, 'right'), { showLeft: false, showRight: true });
    assert.deepEqual(resolveLockButtonVisibility(false, true, 'both'), { showLeft: false, showRight: false });

    // Status & online placements
    assert.equal(resolveFsStatusPlacement(true, false, compact.layout).topInline, true);
    assert.equal(resolveFsStatusPlacement(true, true, { ...def, fsStatusPos: 'bottom_right' }).bottomRight, true);
    assert.equal(resolveOnlinePillPlacement(true, true, false, false, compact.layout).topInline, true);
    assert.equal(resolveOnlinePillPlacement(true, true, false, true, { ...def, onlinePillPos: 'hidden' }).topInline, false);
  });

  it('resolves control bar item slots accurately across clean, classic, portrait half-screen and custom overrides', () => {
    const def = defaultPlayerControlLayout();
    const cleanSlots = resolvePlayerControlSlots(def, {
      isFullscreen: true, isWideSplit: false, isLive: false, stageW: 844,
      isCleanStyle: true, hasDanmaku: true, canSwitchEpisode: false,
      subtitleEnabled: true, subtitleInTopDefault: false, vrModeActive: false, isCasting: false
    });
    assert.equal(cleanSlots.topDanmakuCtrl, false);
    assert.equal(cleanSlots.topQuality, false);
    assert.equal(cleanSlots.bottomMergedDanmaku, true);
    assert.equal(cleanSlots.bottomQuality, true);
    assert.equal(cleanSlots.bottomSpeed, true);
    assert.equal(cleanSlots.bottomSubtitle, true);
    assert.equal(cleanSlots.useTwoRowBottomBar, true);

    const classicSlots = resolvePlayerControlSlots(def, {
      isFullscreen: true, isWideSplit: false, isLive: false, stageW: 844,
      isCleanStyle: false, hasDanmaku: true, canSwitchEpisode: false,
      subtitleEnabled: true, subtitleInTopDefault: true, vrModeActive: false, isCasting: false
    });
    assert.equal(classicSlots.topDanmakuCount, true);
    assert.equal(classicSlots.topDanmakuCtrl, true);
    assert.equal(classicSlots.topQuality, true);
    assert.equal(classicSlots.topAspect, true);
    assert.equal(classicSlots.topCast, true);
    assert.equal(classicSlots.bottomSendDmOnly, true);
    assert.equal(classicSlots.useTwoRowBottomBar, false);

    // Custom override: move aspect & cast to bottom, hide cast unless actively casting
    const custom = defaultPlayerControlLayout();
    custom.aspectBtnPos = 'bottom';
    custom.castBtnPos = 'hidden';
    custom.speedBtnPos = 'top';
    const customSlots = resolvePlayerControlSlots(custom, {
      isFullscreen: true, isWideSplit: false, isLive: false, stageW: 844,
      isCleanStyle: false, hasDanmaku: true, canSwitchEpisode: false,
      subtitleEnabled: true, subtitleInTopDefault: true, vrModeActive: false, isCasting: true
    });
    assert.equal(customSlots.bottomAspect, true);
    assert.equal(customSlots.topAspect, false);
    assert.equal(customSlots.topCast, true, 'active casting still surfaces top indicator even when hidden');
    assert.equal(customSlots.topSpeed, true);
    assert.equal(customSlots.bottomSpeed, false);
    assert.equal(customSlots.useTwoRowBottomBar, true, 'any custom bottom pill activates two-row bottom bar');

    // Portrait half-screen stays compact regardless of fullscreen custom slots
    const halfSlots = resolvePlayerControlSlots(custom, {
      isFullscreen: false, isWideSplit: false, isLive: false, stageW: 390,
      isCleanStyle: true, hasDanmaku: true, canSwitchEpisode: false,
      subtitleEnabled: false, subtitleInTopDefault: false, vrModeActive: false, isCasting: false
    });
    assert.equal(halfSlots.topDanmakuCtrl, true);
    assert.equal(halfSlots.bottomAspect, false);
    assert.equal(halfSlots.useTwoRowBottomBar, false);
  });

  it('routes playerLayout edits to narrow playback domain and exposes search/route/brother/QA anchors', () => {
    assert.equal(classifyPrefsFieldDomain('playerLayout'), 'playback');
    const base = defaultAppSettings();
    const next = defaultAppSettings();
    next.playerLayout.fsTopBarPadVp = 10;
    const diff = computeChangedPrefsDomains(base, next);
    assert.deepEqual(diff, {
      appearance: false, danmaku: false, playback: true, filter: false, general: false, upRemarks: false, any: true
    });

    const item = SETTINGS_SEARCH_INDEX.find((x) => x.id === 'sr_player_layout_custom');
    assert.ok(item !== undefined, 'sr_player_layout_custom must exist in SettingsRegistry');
    assert.equal(item!.route, 'settings_player_layout');
    assert.ok(matchSettingsSearchRank(item!, '顶栏上移', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '控件位置', false, false) > 0);

    const indexSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/pages/Index.ets'), 'utf8');
    const moreSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerMoreOptionsSheet.ets'), 'utf8');
    const layoutPageSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPlayerLayoutPage.ets'), 'utf8');
    const liveSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');
    assert.equal(indexSrc.includes("name === 'settings_player_layout'"), true);
    assert.equal(moreSrc.includes("'player_more_layout_tile'"), true);
    assert.equal(layoutPageSrc.includes("'player_layout_top_pad_slider'"), true);
    assert.equal(liveSrc.includes('resolveLiveFsTopPad('), true, 'LivePlayerPage must sync fullscreen top padding with playerLayout');
    assert.equal(liveSrc.includes('resolveFsBottomPad('), true, 'LivePlayerPage must sync fullscreen bottom padding with playerLayout');
  });
});

// ============================================================================
// Suite 35: In-App Mini Window (PiP) Configurable Controls, Seek, Prev/Next & #404 Coexistence (#401)
// ============================================================================
describe('Suite 35: In-App Mini Window (PiP) Configurable Controls, Seek, Prev/Next & #404 Coexistence (#401)', () => {
  const makeCard = (idx: number, cid: number = 0) => ({
    id: 'card_' + String(idx),
    bvid: 'BV1test0000' + String(idx),
    aid: 10000 + idx,
    cid: cid,
    title: '视频标题 ' + String(idx),
    cover: 'https://example.com/' + String(idx) + '.jpg',
    ownerName: 'UP主' + String(idx),
    ownerMid: 100 + idx,
    ownerFace: '',
    viewCount: 100,
    danmakuCount: 10,
    likeCount: 5,
    duration: 180 + idx * 10,
    pubdate: 0,
    tname: '',
    badgeText: '',
    isLive: false,
    roomId: 0,
    progressSec: 0
  });

  const makeBasePayload = (overrides: Record<string, unknown> = {}) => ({
    bvid: 'BV1main00001',
    aid: 9001,
    cid: 5001,
    title: '主视频标题',
    cover: 'https://example.com/main.jpg',
    ownerName: '原作者',
    ownerMid: 77,
    ownerFace: '',
    duration: 300,
    startMs: 12000,
    quality: 80,
    isLive: false,
    roomId: 0,
    ...overrides
  });

  it('persists, classifies under playback domain, and syncs AppStorage for PiP control visibility switches', () => {
    const def = defaultAppSettings();
    assert.equal(def.inAppPipShowSeekBtns, true);
    assert.equal(def.inAppPipShowEpisodeBtns, true);
    assert.equal(def.inAppPipShowTimeInfo, true);

    assert.equal(classifyPrefsFieldDomain('inAppPipShowSeekBtns'), 'playback');
    assert.equal(classifyPrefsFieldDomain('inAppPipShowEpisodeBtns'), 'playback');
    assert.equal(classifyPrefsFieldDomain('inAppPipShowTimeInfo'), 'playback');

    const changed = computeChangedPrefsDomains(
      { ...def, inAppPipShowSeekBtns: true },
      { ...def, inAppPipShowSeekBtns: false }
    );
    assert.equal(changed.playback, true);
    assert.equal(changed.appearance, false);
    assert.equal(changed.danmaku, false);
    assert.equal(changed.filter, false);
    assert.equal(changed.general, false);

    // Full saveSettings -> AppStorage closure
    const next = PrefsStore.settings();
    next.inAppPipShowSeekBtns = false;
    next.inAppPipShowEpisodeBtns = true;
    next.inAppPipShowTimeInfo = false;
    PrefsStore.saveSettings(next);
    assert.equal(AppStorage.get(StorageKeys.IN_APP_PIP_SHOW_SEEK_BTNS), false);
    assert.equal(AppStorage.get(StorageKeys.IN_APP_PIP_SHOW_EPISODE_BTNS), true);
    assert.equal(AppStorage.get(StorageKeys.IN_APP_PIP_SHOW_TIME_INFO), false);

    // Restore defaults
    PrefsStore.saveSettings(defaultAppSettings());
    assert.equal(AppStorage.get(StorageKeys.IN_APP_PIP_SHOW_SEEK_BTNS), true);
    assert.equal(AppStorage.get(StorageKeys.IN_APP_PIP_SHOW_EPISODE_BTNS), true);
    assert.equal(AppStorage.get(StorageKeys.IN_APP_PIP_SHOW_TIME_INFO), true);
  });

  it('formats summary text and resolves presets across all 8 toggle combinations', () => {
    assert.equal(formatPipControlsSummary(false, false, false), '仅播放暂停');
    assert.equal(resolvePipControlsPresetId(false, false, false), 'minimal');

    assert.equal(formatPipControlsSummary(true, true, true), '全部显示');
    assert.equal(resolvePipControlsPresetId(true, true, true), 'all');

    assert.equal(formatPipControlsSummary(true, false, true), '快进快退 · 时间');
    assert.equal(resolvePipControlsPresetId(true, false, true), 'seek_only');

    assert.equal(formatPipControlsSummary(false, true, true), '上下集 · 时间');
    assert.equal(resolvePipControlsPresetId(false, true, true), 'episode_only');

    assert.equal(formatPipControlsSummary(true, false, false), '仅快进快退');
    assert.equal(resolvePipControlsPresetId(true, false, false), 'custom');

    assert.equal(formatPipControlsSummary(false, true, false), '仅上下集');
    assert.equal(formatPipControlsSummary(false, false, true), '仅时间');
    assert.equal(formatPipControlsSummary(true, true, false), '快进快退 · 上下集');
    assert.equal(resolvePipControlsPresetId(true, true, false), 'custom');
  });

  it('resolves seek step aligned with SymbolGlyph (10/15/30) and clamps seek target strictly', () => {
    assert.equal(resolvePipSeekStepSec(5), 10);
    assert.equal(resolvePipSeekStepSec(10), 10);
    assert.equal(resolvePipSeekStepSec(15), 15);
    assert.equal(resolvePipSeekStepSec(20), 15);
    assert.equal(resolvePipSeekStepSec(30), 30);
    assert.equal(resolvePipSeekStepSec(60), 30);
    assert.equal(resolvePipSeekStepSec(Number.NaN), 10);

    assert.equal(computePipSeekTargetMs(25000, 120000, 10000), 35000);
    assert.equal(computePipSeekTargetMs(5000, 120000, -10000), 0);
    assert.equal(computePipSeekTargetMs(115000, 120000, 15000), 120000);
    assert.equal(computePipSeekTargetMs(20000, 0, -30000), 0);
    assert.equal(computePipSeekTargetMs(20000, 0, 10000), 30000);

    assert.equal(formatPipSeekDeltaLabel(10), '+10s');
    assert.equal(formatPipSeekDeltaLabel(-20), '-20s');
    assert.equal(formatPipSeekDeltaLabel(0), '');
  });

  it('keeps zero horizontal/vertical overflow across all toggle combinations, devices, aspects, and scales', () => {
    const viewports = [
      [390, 844],
      [412, 915],
      [720, 820],
      [1024, 768]
    ];
    const aspects = [
      [21, 9],
      [16, 9],
      [4, 3],
      [1, 1],
      [9, 16]
    ];
    const scales = [0.85, 1.0, 1.35, 1.55];
    const combos: Array<[boolean, boolean, boolean]> = [
      [false, false, false],
      [false, false, true],
      [true, false, true],
      [false, true, true],
      [true, true, false],
      [true, true, true]
    ];

    for (const [winW, winH] of viewports) {
      for (const [vw, vh] of aspects) {
        for (const scale of scales) {
          const sz = InAppPipManager.computeCardSize(winW, winH, scale, vw, vh);
          for (const [showSeek, showEp, showTime] of combos) {
            const layout = computePipControlLayout(sz.w, sz.h, false, showSeek, showEp, showTime);
            const pairs = (showSeek ? 1 : 0) + (showEp ? 1 : 0);
            assert.equal(layout.sideButtonPairs, pairs);
            if (!showTime) {
              assert.equal(layout.showFooter, false, 'showTimeInfo=false must suppress footer');
            }
            if (pairs === 0) {
              assert.equal(layout.mode, 'minimal');
              assert.equal(layout.sideBtnSize, 0);
            } else if (pairs === 1) {
              assert.equal(layout.mode, 'singleRow', `3-button card ${sz.w}x${sz.h} must stay singleRow`);
              const rowW = layout.sideBtnSize * 2 + layout.playBtnSize + layout.btnGap * 2;
              assert.ok(rowW <= sz.w - 10, `3-button rowW=${rowW} overflowed cardW=${sz.w}`);
            } else if (sz.w < 164) {
              assert.equal(layout.mode, 'twoRow', `narrow 5-button card ${sz.w}x${sz.h} must use twoRow`);
              const row1W = layout.sideBtnSize * 2 + layout.playBtnSize + layout.btnGap * 2;
              const row2W = layout.sideBtnSize * 2 + (layout.btnGap + 4);
              assert.ok(row1W <= sz.w - 10, `twoRow row1W=${row1W} overflowed cardW=${sz.w}`);
              assert.ok(row2W <= sz.w - 10, `twoRow row2W=${row2W} overflowed cardW=${sz.w}`);
            } else {
              assert.equal(layout.mode, 'singleRow', `wide 5-button card ${sz.w}x${sz.h} must use singleRow`);
              const rowW = layout.sideBtnSize * 4 + layout.playBtnSize + layout.btnGap * 4;
              assert.ok(rowW <= sz.w - 12, `singleRow rowW=${rowW} overflowed cardW=${sz.w}`);
            }
            const minUsedH = layout.topBarH + layout.transportHostH + (layout.showFooter ? 16 : 3);
            assert.ok(minUsedH <= sz.h, `height ${minUsedH} overflowed cardH=${sz.h} for ${sz.w}x${sz.h}`);
          }

          const liveLayout = computePipControlLayout(sz.w, sz.h, true, true, true, true);
          assert.equal(liveLayout.mode, 'live');
          assert.equal(liveLayout.sideBtnSize, 0);
          assert.equal(liveLayout.showFooter, false);
        }
      }
    }
  });

  it('switches playlist, multi-part, season/bangumi, and standalone related/history queues with strict priority', () => {
    const pMulti = makeBasePayload({
      cid: 5001,
      pages: [
        { cid: 5001, page: 1, part: '序章', duration: 120 },
        { cid: 5002, page: 2, part: '展开', duration: 240 },
        { cid: 5003, page: 3, part: '终章', duration: 300 }
      ]
    });
    const st1 = resolvePipQueueStatus(pMulti);
    assert.equal(st1.kind, 'parts');
    assert.equal(st1.hasPrev, false);
    assert.equal(st1.hasNext, true);
    assert.equal(st1.indexLabel, 'P1/3');
    assert.equal(resolvePipExpandPageIndex(pMulti), 1);

    const toP2 = resolvePipEpisodeSwitch(pMulti, 1);
    assert.equal(toP2.switched, true);
    assert.equal(toP2.nextPayload?.cid, 5002);
    assert.equal(resolvePipExpandPageIndex(toP2.nextPayload!), 2);

    const pBangumi = makeBasePayload({
      isBangumi: true,
      seasonId: 88,
      epId: 1002,
      cid: 6002,
      seasonEpisodes: [
        { bvid: 'BV1ep1', aid: 1, cid: 6001, epId: 1001, title: '第1话', cover: '', duration: 1400 },
        { bvid: 'BV1ep2', aid: 2, cid: 6002, epId: 1002, title: '第2话', cover: '', duration: 1420 },
        { bvid: 'BV1ep3', aid: 3, cid: 0, epId: 1003, title: '第3话', cover: '', duration: 1450 }
      ]
    });
    const bgNext = resolvePipEpisodeSwitch(pBangumi, 1);
    assert.equal(bgNext.switched, true);
    assert.equal(bgNext.nextPayload?.epId, 1003);
    assert.equal(bgNext.needsDetailHydrate, true);

    const playlist = [makeCard(1, 7001), makeCard(2, 0), makeCard(3, 7003)];
    const pList = makeBasePayload({
      bvid: playlist[0].bvid,
      aid: playlist[0].aid,
      cid: 7001,
      playlist,
      playlistIndex: 0,
      pages: [
        { cid: 7001, page: 1, part: 'A', duration: 100 },
        { cid: 7002, page: 2, part: 'B', duration: 100 }
      ]
    });
    assert.equal(resolvePipQueueStatus(pList).kind, 'playlist');
    const listNext = resolvePipEpisodeSwitch(pList, 1);
    assert.equal(listNext.switched, true);
    assert.equal(listNext.nextPayload?.playlistIndex, 1);
    const hydrated = mergeDetailIntoPipPayload(listNext.nextPayload!, {
      bvid: playlist[1].bvid,
      aid: playlist[1].aid,
      cid: 7002,
      title: '完整标题',
      desc: '',
      cover: '',
      ownerName: 'UP',
      ownerMid: 102,
      ownerFace: '',
      viewCount: 0,
      danmakuCount: 0,
      likeCount: 0,
      coinCount: 0,
      favCount: 0,
      shareCount: 0,
      duration: 210,
      pubdate: 0,
      tname: '',
      pages: [
        { cid: 7002, page: 1, part: 'P1', duration: 100 },
        { cid: 7099, page: 2, part: 'P2', duration: 110 }
      ]
    });
    assert.equal(hydrated.cid, 7002);
    assert.equal(resolvePipQueueStatus(hydrated).kind, 'playlist');

    const rel1 = makeCard(11, 8011);
    const pSolo = makeBasePayload({ related: [rel1] });
    const soloNext = resolvePipEpisodeSwitch(pSolo, 1);
    assert.equal(soloNext.switched, true);
    assert.equal(soloNext.nextPayload?.bvid, rel1.bvid);
    const soloBack = resolvePipEpisodeSwitch(soloNext.nextPayload!, -1);
    assert.equal(soloBack.switched, true);
    assert.equal(soloBack.nextPayload?.bvid, pSolo.bvid);

    assert.equal(resolvePipAutoComplete(makeBasePayload({ playLoopMode: 'single' }), true).action, 'replay');
    assert.equal(resolvePipAutoComplete(makeBasePayload({ playLoopMode: 'pause', related: [rel1] }), true).action, 'stop');
    assert.equal(resolvePipAutoComplete(pSolo, true).action, 'switch');
    assert.equal(resolvePipAutoComplete(pSolo, false).action, 'stop');
  });

  it('registers SettingsRegistry keywords, preserves QA anchors, and coexists cleanly with #404 PiP snapshots', () => {
    const item = SETTINGS_SEARCH_INDEX.find((x) => x.id === 'sr_player_pip');
    assert.ok(item !== undefined, 'sr_player_pip must exist in SettingsRegistry');
    assert.ok(matchSettingsSearchRank(item!, '小窗播控', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '小窗快进', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '小窗上下集', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '极简小窗', false, false) > 0);

    const pipSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/InAppPip.ets'), 'utf8');
    const settingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPlayerPages.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');

    for (const anchor of [
      "'pip_prev_btn'",
      "'pip_rewind_btn'",
      "'pip_play_pause_btn'",
      "'pip_forward_btn'",
      "'pip_next_btn'",
      "'pip_expand_btn'",
      "'pip_close_btn'",
      "'pip_footer_info'"
    ]) {
      assert.equal(pipSrc.includes(anchor), true, `InAppPip.ets missing anchor ${anchor}`);
    }
    for (const anchor of [
      "'settings_pip_controls_row'",
      "'settings_pip_controls_sheet'",
      "'pip_ctrl_preset_minimal'",
      "'pip_ctrl_preset_seek'",
      "'pip_ctrl_preset_episode'",
      "'pip_ctrl_preset_all'",
      "'pip_ctrl_toggle_seek'",
      "'pip_ctrl_toggle_episode'",
      "'pip_ctrl_toggle_time'"
    ]) {
      assert.equal(settingsSrc.includes(anchor), true, `SettingsPlayerPages.ets missing anchor ${anchor}`);
    }
    assert.equal(pipSrc.includes('ThemeColorMode.DARK'), true, 'InAppPip video controls must keep DARK optical scope');
    assert.equal(pipSrc.includes('StorageKeys.IN_APP_PIP_SHOW_SEEK_BTNS'), true, 'InAppPip must bind IN_APP_PIP_SHOW_SEEK_BTNS');
    assert.equal(pipSrc.includes('StorageKeys.IN_APP_PIP_SHOW_EPISODE_BTNS'), true, 'InAppPip must bind IN_APP_PIP_SHOW_EPISODE_BTNS');
    assert.equal(pipSrc.includes('StorageKeys.IN_APP_PIP_SHOW_TIME_INFO'), true, 'InAppPip must bind IN_APP_PIP_SHOW_TIME_INFO');
    assert.equal(playerSrc.includes('seasonEpisodes: effSeasonEps.length > 1'), true, 'PlayerPage.openInAppMiniWindow must pass seasonEpisodes');

    // Cross-ticket (#401 x #404): InAppPip preserves system-PiP restore guards and evicts stale snapshot on in-PiP episode switch
    assert.equal(pipSrc.includes('fromInAppPip: true'), true, 'InAppPip expandToPlayer must preserve #404 fromInAppPip: true');
    assert.equal(pipSrc.includes('isPipRestoring()'), true, 'InAppPip must preserve #404 isPipRestoring() guards');
    assert.equal(pipSrc.includes('pendingFgReturnAfterPipStop'), true, 'InAppPip must preserve #404 pendingFgReturnAfterPipStop');
    assert.equal(pipSrc.includes('PlayerPipSessionStore.clearSnapshot(prevKey)'), true, 'Switching episode inside InAppPip must evict stale #404 snapshot');
  });
});

// ============================================================================
// Suite 36: Home Refresh Row Count & New/Old Content Divider (#402)
// ============================================================================
describe('Suite 36: Home Refresh Row Count & New/Old Content Divider (#402)', () => {
  it('preserves default 20-item refresh behavior & isolates settings to general domain', () => {
    const def = defaultAppSettings();
    assert.equal(def.homeRefreshRows, HOME_REFRESH_ROWS_DEFAULT);
    assert.equal(def.homeRefreshRows, 0);
    assert.equal(def.homeRefreshDivider, false);
    assert.equal(def.keepOldRcmdOnRefresh, false);

    assert.equal(normalizeHomeRefreshRows(undefined), 0);
    assert.equal(normalizeHomeRefreshRows(null), 0);
    assert.equal(normalizeHomeRefreshRows(Number.NaN), 0);
    assert.equal(normalizeHomeRefreshRows(-3), 0);
    assert.equal(normalizeHomeRefreshRows(0), 0);
    assert.equal(normalizeHomeRefreshRows(1), 2);
    assert.equal(normalizeHomeRefreshRows(4.9), 4);
    assert.equal(normalizeHomeRefreshRows(6), 6);
    assert.equal(normalizeHomeRefreshRows(10), 10);
    assert.equal(normalizeHomeRefreshRows(25), 10);

    assert.equal(classifyPrefsFieldDomain('homeRefreshRows'), 'general');
    assert.equal(classifyPrefsFieldDomain('homeRefreshDivider'), 'general');
    const changed = computeChangedPrefsDomains(
      { ...def, homeRefreshRows: 0, homeRefreshDivider: false },
      { ...def, homeRefreshRows: 6, homeRefreshDivider: true }
    );
    assert.equal(changed.general, true);
    assert.equal(changed.appearance, false);
    assert.equal(changed.playback, false);
    assert.equal(changed.danmaku, false);
    assert.equal(changed.filter, false);
  });

  it('resolves exact row-aligned batch counts across phone, foldable, tablet & hero banner', () => {
    // Default (0) always stays at legacy 20
    assert.equal(resolveHomeRefreshBatchCount(0, 2, 0), HOME_REFRESH_DEFAULT_BATCH_SIZE);
    assert.equal(resolveHomeRefreshBatchCount(0, 5, 5), HOME_REFRESH_DEFAULT_BATCH_SIZE);

    // Phone dual-column (cols=2)
    assert.equal(resolveHomeRefreshBatchCount(2, 2, 0), 4);
    assert.equal(resolveHomeRefreshBatchCount(3, 2, 0), 6);
    assert.equal(resolveHomeRefreshBatchCount(4, 2, 0), 8);
    assert.equal(resolveHomeRefreshBatchCount(6, 2, 0), 12);
    assert.equal(resolveHomeRefreshBatchCount(10, 2, 0), 20);

    // Phone dual-column + immersive hero banner (5 hero slots + 4*2 grid slots = 13)
    assert.equal(resolveHomeRefreshBatchCount(4, 2, 5), 13);
    assert.equal(resolveHomeRefreshBatchCount(6, 2, 5), 17);

    // Phone single-column (list / large) & triple-column (grid3)
    assert.equal(resolveHomeRefreshBatchCount(4, 1, 0), 4);
    assert.equal(resolveHomeRefreshBatchCount(6, 3, 0), 18);

    // Tablet 4-col / 5-col cap aligns down to whole rows with zero trailing orphan
    assert.equal(resolveHomeRefreshBatchCount(6, 4, 0), 24);
    assert.equal(resolveHomeRefreshBatchCount(8, 4, 0), 28); // 7 full rows, not 30 (7.5 rows)
    assert.equal(resolveHomeRefreshBatchCount(8, 5, 0), 30); // 6 full rows
    assert.equal(resolveHomeRefreshBatchCount(8, 4, 5), 29); // 5 hero + 6*4 grid = 29 <= 30
  });

  it('computes divider visibility, filter recomputation, geometry, anchors & window bounds', () => {
    // Effective divider index guards
    assert.equal(resolveEffectiveDividerIndex(false, 8, 0, 28), 0);
    assert.equal(resolveEffectiveDividerIndex(true, 0, 0, 28), 0);
    assert.equal(resolveEffectiveDividerIndex(true, 8, 0, 8), 0);
    assert.equal(resolveEffectiveDividerIndex(true, 8, 0, 28), 8);
    assert.equal(resolveEffectiveDividerIndex(true, 13, 5, 33), 8); // 5 hero + 8 grid before divider
    assert.equal(resolveEffectiveDividerIndex(true, 5, 5, 25), 0);  // all new items inside hero

    // Recompute split after removing cards (not-interested / block UP)
    const prevIds = ['n1', 'n2', 'n3', 'n4', 'o1', 'o2', 'o3', 'o4'];
    assert.equal(recomputeDividerCountAfterFilter(prevIds, 4, ['n1', 'n3', 'n4', 'o1', 'o2', 'o3', 'o4']), 3);
    assert.equal(recomputeDividerCountAfterFilter(prevIds, 4, ['n1', 'n2', 'n3', 'n4', 'o2', 'o4']), 4);
    assert.equal(recomputeDividerCountAfterFilter(prevIds, 4, ['o1', 'o2', 'o3']), 0);
    assert.equal(recomputeDividerCountAfterFilter(prevIds, 4, ['n1', 'n2']), 0);

    // Even split geometry (8 items in 2-col, cardH=180, gapY=11 -> rowStep=191)
    const divYEven = computeDividerY(8, 2, 180, 11);
    assert.equal(divYEven, 4 * 191 - 11); // 753
    const lastTop = computeGridSlotWithDivider(7, 2, 180, 11, 8);
    assert.deepEqual(lastTop, { col: 1, row: 3, y: 3 * 191, belowDivider: false });
    assert.equal(lastTop.y + 180, divYEven);
    const firstOld = computeGridSlotWithDivider(8, 2, 180, 11, 8);
    assert.deepEqual(firstOld, { col: 0, row: 0, y: divYEven + HOME_REFRESH_DIVIDER_HEIGHT_VP, belowDivider: true });
    const secondOld = computeGridSlotWithDivider(9, 2, 180, 11, 8);
    assert.deepEqual(secondOld, { col: 1, row: 0, y: divYEven + HOME_REFRESH_DIVIDER_HEIGHT_VP, belowDivider: true });

    // Odd split geometry (7 items in 2-col after card deletion, or 8 items switched to 3-col)
    const divYOdd = computeDividerY(7, 2, 180, 11);
    assert.equal(divYOdd, 4 * 191 - 11);
    const oddFirstOld = computeGridSlotWithDivider(7, 2, 180, 11, 7);
    assert.equal(oddFirstOld.col, 0);
    assert.equal(oddFirstOld.y, divYOdd + HOME_REFRESH_DIVIDER_HEIGHT_VP);
    const div3Col = computeDividerY(8, 3, 150, 8);
    assert.equal(div3Col, 3 * 158 - 8); // ceil(8/3)=3 rows
    const old3Col = computeGridSlotWithDivider(8, 3, 150, 8, 8);
    assert.equal(old3Col.col, 0);
    assert.equal(old3Col.y, div3Col + HOME_REFRESH_DIVIDER_HEIGHT_VP);

    // Anchor index & window bounds across divider
    assert.equal(computeAnchorIndexWithDivider(200, 24, 2, 180, 11, 8), 2);
    assert.equal(computeAnchorIndexWithDivider(divYEven + HOME_REFRESH_DIVIDER_HEIGHT_VP + 10, 24, 2, 180, 11, 8), 8);
    const boundsMid = computeWindowBoundsWithDivider(divYEven, 800, 420, 560, 28, 2, 180, 11, 8);
    assert.ok(boundsMid[0] <= 4 && boundsMid[1] >= 16, 'window around divider must include both top and bottom cards');

    // UI labels & descriptions
    assert.equal(homeRefreshRowsShortLabel(0, 2), '默认（20 条）');
    assert.equal(homeRefreshRowsShortLabel(6, 2), '6 行（12 条）');
    assert.equal(homeRefreshRowsShortLabel(6, 3), '6 行（18 条）');
    assert.equal(homeRefreshRowsOptionLabel(0), '默认（每次 20 条）');
    assert.equal(homeRefreshRowsOptionLabel(4), '4 行');
    assert.ok(homeRefreshRowsSubtitle(4, 2).includes('8 条'));
    assert.ok(homeRefreshRowsOptionDesc(6, 2).includes('12 条'));
    assert.ok(HOME_REFRESH_DIVIDER_TEXT.includes('刚刚看到这里'));
  });

  it('registers search keywords & QA anchors in SettingsHomeSearchPages and HomeFeedCanvas', () => {
    const item = SETTINGS_SEARCH_INDEX.find((x) => x.id === 'sr_home_refresh_rows');
    assert.ok(item !== undefined, 'sr_home_refresh_rows must exist in SettingsRegistry');
    assert.equal(item!.route, 'settings_home_feed');
    assert.equal(item!.anchorId, 'refresh');
    assert.ok(matchSettingsSearchRank(item!, '刷新行数', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '隔断', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '刚刚看到这里', false, false) > 0);

    const settingsHomeSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsHomeSearchPages.ets'), 'utf8');
    const feedCanvasSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/home/HomeFeedCanvas.ets'), 'utf8');
    for (const anchor of [
      'settings_home_keep_old_rcmd_row',
      'settings_home_refresh_divider_row',
      'settings_home_refresh_rows_row',
      'settings_home_refresh_rows_sheet'
    ]) {
      assert.equal(settingsHomeSrc.includes(`'${anchor}'`), true, `SettingsHomeSearchPages missing QA anchor: ${anchor}`);
    }
    assert.equal(feedCanvasSrc.includes("'home_rcmd_refresh_divider'"), true, 'HomeFeedCanvas missing home_rcmd_refresh_divider anchor');
    assert.equal(feedCanvasSrc.includes('resolveHomeRefreshBatchCount('), true, 'HomeFeedCanvas must delegate batch count to resolveHomeRefreshBatchCount');
  });
});

// ============================================================================
// Suite 37: Foldable Fullscreen Status Cutout Avoidance x #400 4-Corner x #408 Multi-Window (#411)
// ============================================================================
describe('Suite 37: Foldable Fullscreen Status Cutout Avoidance x #400 4-Corner x #408 Multi-Window (#411)', () => {
  it('round-trips WindowCutoutSnapshot serialization and safely rejects empty or malformed payloads', () => {
    const emptySnap = {
      winW: 939,
      winH: 664,
      top: emptyCutoutRect(),
      right: emptyCutoutRect(),
      left: emptyCutoutRect(),
      bottom: emptyCutoutRect()
    };
    assert.equal(serializeCutoutSnapshot(emptySnap), '');
    assert.equal(parseCutoutSnapshot(''), null);
    assert.equal(parseCutoutSnapshot('bad|payload'), null);
    assert.equal(parseCutoutSnapshot('0,664|888,10,22,22|0,0,0,0|0,0,0,0|0,0,0,0'), null);
    assert.equal(parseCutoutSnapshot('939,664|0,0,0,0|0,0,0,0|0,0,0,0|0,0,0,0'), null);

    const snap = {
      winW: 939,
      winH: 664,
      top: { left: 888, top: 10, width: 22, height: 22 },
      right: emptyCutoutRect(),
      left: emptyCutoutRect(),
      bottom: emptyCutoutRect()
    };
    const encoded = serializeCutoutSnapshot(snap);
    assert.equal(encoded, '939,664|888,10,22,22|0,0,0,0|0,0,0,0|0,0,0,0');
    assert.deepEqual(parseCutoutSnapshot(encoded), snap);
  });

  it('shifts Pura X Max unfolded top-right floating badge left of the camera for both topRect and rightRect classifications', () => {
    const pxmVp = makeVp({ winW: 939, winH: 664, stageW: 939, stageH: 664, isFullscreen: true, largeScreen: true });

    // Case A: HarmonyOS classifies top-right punch-hole in topRect
    const topRectCutout = {
      winW: 939,
      winH: 664,
      top: { left: 888, top: 10, width: 22, height: 22 },
      right: emptyCutoutRect(),
      left: emptyCutoutRect(),
      bottom: emptyCutoutRect()
    };
    const resTop1 = geoFsClockFloatingInsets({ vp: pxmVp, foldable: true, cutout: topRectCutout, itemCount: 1, wideBar: true });
    assert.equal(resTop1.top, 10);
    assert.equal(resTop1.right, 59); // (939 - 888) + 8 = 59 -> badge right edge at 880, 8vp left of camera 888
    assert.ok(939 - resTop1.right <= topRectCutout.top.left - 8);

    const resTop3 = geoFsClockFloatingInsets({ vp: pxmVp, foldable: true, cutout: topRectCutout, itemCount: 3, wideBar: true });
    assert.equal(resTop3.top, 10);
    assert.equal(resTop3.right, 59);

    // Case B: HarmonyOS classifies near-edge top-right punch-hole in rightRect
    const rightRectCutout = {
      winW: 939,
      winH: 664,
      top: emptyCutoutRect(),
      right: { left: 904, top: 14, width: 22, height: 22 },
      left: emptyCutoutRect(),
      bottom: emptyCutoutRect()
    };
    const resRight = geoFsClockFloatingInsets({ vp: pxmVp, foldable: true, cutout: rightRectCutout, itemCount: 2, wideBar: true });
    assert.equal(resRight.top, 10);
    assert.equal(resRight.right, 43); // (939 - 904) + 8 = 43 -> badge right edge at 896, 8vp left of camera 904
    assert.ok(939 - resRight.right <= rightRectCutout.right.left - 8);
  });

  it('handles Mate X unfolded landscape/portrait, far-from-edge cutouts, full-width strips, and rotation cleanly', () => {
    // Mate X landscape with camera at 3/4 width (far from right edge):
    const mateLand = makeVp({ winW: 780, winH: 710, stageW: 780, stageH: 710, isFullscreen: true, largeScreen: true });
    const farCamera = {
      winW: 780,
      winH: 710,
      top: { left: 574, top: 10, width: 22, height: 22 },
      right: emptyCutoutRect(),
      left: emptyCutoutRect(),
      bottom: emptyCutoutRect()
    };
    assert.deepEqual(
      geoFsClockFloatingInsets({ vp: mateLand, foldable: true, cutout: farCamera, itemCount: 1, wideBar: true }),
      { top: 10, right: 22 }
    );
    assert.deepEqual(
      geoFsClockFloatingInsets({ vp: mateLand, foldable: true, cutout: farCamera, itemCount: 3, wideBar: true }),
      { top: 40, right: 22 }
    );

    // Mate X portrait fullscreen: baseTop = topInset(38) + 6 = 44 already clears camera y=10..32
    const matePort = makeVp({ winW: 710, winH: 780, stageW: 710, stageH: 780, topInset: 38, isFullscreen: true, largeScreen: true });
    const matePortCutout = {
      winW: 710,
      winH: 780,
      top: { left: 660, top: 10, width: 22, height: 22 },
      right: emptyCutoutRect(),
      left: emptyCutoutRect(),
      bottom: emptyCutoutRect()
    };
    assert.deepEqual(
      geoFsClockFloatingInsets({ vp: matePort, foldable: true, cutout: matePortCutout, itemCount: 2, wideBar: false }),
      { top: 44, right: 12 }
    );

    // Unfolded foldable rotated 180 deg (camera bottom-left) or 90 deg (top-left): zero top-right shift
    const pxmVp = makeVp({ winW: 939, winH: 664, stageW: 939, stageH: 664, isFullscreen: true, largeScreen: true });
    const rotatedAway = {
      winW: 939,
      winH: 664,
      top: emptyCutoutRect(),
      right: emptyCutoutRect(),
      left: { left: 10, top: 10, width: 22, height: 22 },
      bottom: { left: 10, top: 632, width: 22, height: 22 }
    };
    assert.deepEqual(
      geoFsClockFloatingInsets({ vp: pxmVp, foldable: true, cutout: rotatedAway, itemCount: 3, wideBar: true }),
      { top: 10, right: 22 }
    );

    // Folded outer screen in landscape (camera centered vertically on right edge): does not intersect top-right badge
    const outerLand = makeVp({ winW: 844, winH: 390, stageW: 844, stageH: 390, isFullscreen: true, largeScreen: false });
    const outerRightCenter = {
      winW: 844,
      winH: 390,
      top: emptyCutoutRect(),
      right: { left: 810, top: 180, width: 24, height: 30 },
      left: emptyCutoutRect(),
      bottom: emptyCutoutRect()
    };
    assert.deepEqual(
      geoFsClockFloatingInsets({ vp: outerLand, foldable: true, cutout: outerRightCenter, itemCount: 3, wideBar: false }),
      { top: 10, right: 22 }
    );

    // Defensive fallback: full-width top strip drops down instead of pushing off screen
    const fullStrip = {
      winW: 939,
      winH: 664,
      top: { left: 0, top: 0, width: 939, height: 34 },
      right: emptyCutoutRect(),
      left: emptyCutoutRect(),
      bottom: emptyCutoutRect()
    };
    assert.deepEqual(
      geoFsClockFloatingInsets({ vp: pxmVp, foldable: true, cutout: fullStrip, itemCount: 2, wideBar: true }),
      { top: 42, right: 22 }
    );

    // Stale cutout snapshot guard during fold transition
    const staleOuter = {
      winW: 459,
      winH: 672,
      top: { left: 410, top: 10, width: 22, height: 22 },
      right: emptyCutoutRect(),
      left: emptyCutoutRect(),
      bottom: emptyCutoutRect()
    };
    assert.deepEqual(
      geoFsClockFloatingInsets({ vp: pxmVp, foldable: true, cutout: staleOuter, itemCount: 2, wideBar: true }),
      { top: 10, right: 22 }
    );
  });

  it('fuses #400 4-corner placement & custom edge/side offsets with #411 foldable cutout avoidance and preserves #408/#411 contracts', () => {
    const pxmVp = makeVp({ winW: 939, winH: 664, stageW: 939, stageH: 664, isFullscreen: true, largeScreen: true });
    const topRightCutout = {
      winW: 939,
      winH: 664,
      top: { left: 888, top: 10, width: 22, height: 22 },
      right: emptyCutoutRect(),
      left: emptyCutoutRect(),
      bottom: emptyCutoutRect()
    };
    const topLeftCutout = {
      winW: 939,
      winH: 664,
      top: { left: 16, top: 10, width: 22, height: 22 },
      right: emptyCutoutRect(),
      left: emptyCutoutRect(),
      bottom: emptyCutoutRect()
    };

    // #400 top_right with custom compact top edge (8vp) & side pad (16vp) still clears top-right camera (right=59)
    assert.deepEqual(
      geoFsClockFloatingCornerInsets({
        vp: pxmVp, foldable: true, cutout: topRightCutout, itemCount: 2, wideBar: true,
        corner: 'top_right', baseTopOverride: 8, baseSideOverride: 16
      }),
      { top: 8, left: 16, right: 59 }
    );

    // #400 top_left symmetrically shifts right past top-left camera (16+22+8 = 46)
    assert.deepEqual(
      geoFsClockFloatingCornerInsets({
        vp: pxmVp, foldable: true, cutout: topLeftCutout, itemCount: 2, wideBar: true,
        corner: 'top_left', baseTopOverride: 10, baseSideOverride: 22
      }),
      { top: 10, left: 46, right: 22 }
    );

    // #400 bottom corners never get pushed by top camera cutouts
    assert.deepEqual(
      geoFsClockFloatingCornerInsets({
        vp: pxmVp, foldable: true, cutout: topRightCutout, itemCount: 2, wideBar: true,
        corner: 'bottom_right', baseTopOverride: 10, baseSideOverride: 22
      }),
      { top: 0, left: 22, right: 22 }
    );

    // Non-foldable straight phone or tablet NEVER shifts even if a cutout rect is supplied
    const phoneVp = makeVp({ winW: 844, winH: 390, stageW: 844, stageH: 390, isFullscreen: true, largeScreen: false });
    const phoneCutout = {
      winW: 844,
      winH: 390,
      top: { left: 790, top: 8, width: 24, height: 24 },
      right: emptyCutoutRect(),
      left: emptyCutoutRect(),
      bottom: emptyCutoutRect()
    };
    assert.deepEqual(
      geoFsClockFloatingInsets({ vp: phoneVp, foldable: false, cutout: phoneCutout, itemCount: 3, wideBar: false }),
      { top: 10, right: 22 }
    );

    // LivePlayerPage sibling: controls hidden (baseTopOverride=12) avoids Pura X Max camera; controls visible (56) stays below top bar
    const pxmLive = makeVp({ winW: 939, winH: 664, stageW: 939, stageH: 664, isFullscreen: true, isLive: true, largeScreen: true });
    assert.deepEqual(
      geoFsClockFloatingInsets({ vp: pxmLive, foldable: true, cutout: topRightCutout, itemCount: 2, wideBar: true, baseTopOverride: 12 }),
      { top: 12, right: 59 }
    );
    assert.deepEqual(
      geoFsClockFloatingInsets({ vp: pxmLive, foldable: true, cutout: topRightCutout, itemCount: 2, wideBar: true, baseTopOverride: 56 }),
      { top: 56, right: 22 }
    );

    // Structural wiring contract across SafeArea, Adaptive (#408 + #411), PlayerPage (#400 + #411), and LivePlayerPage
    const safeAreaSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/SafeArea.ets'), 'utf8');
    const adaptiveSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/Adaptive.ets'), 'utf8');
    const playerSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const liveSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');

    assert.equal(safeAreaSrc.includes('StorageKeys.CUTOUT_BOUNDS_VP'), true);
    assert.equal(safeAreaSrc.includes('static refreshCutout('), true);
    assert.equal(safeAreaSrc.includes('static isFoldableDevice(): boolean'), true);
    assert.equal(safeAreaSrc.includes('return SafeArea.resolvedIsFoldable();'), true, 'isFoldableDevice must reuse cached resolvedIsFoldable');
    assert.equal(adaptiveSrc.includes('SafeArea.refreshCutout()'), true);
    assert.equal(adaptiveSrc.includes('Adaptive.scheduleMultiWinInsetsRefresh()'), true, 'Adaptive must preserve #408 multi-window refresh alongside #411 refreshCutout');
    assert.equal(playerSrc.includes('StorageKeys.CUTOUT_BOUNDS_VP'), true);
    assert.equal(playerSrc.includes('geoFsClockFloatingCornerInsets('), true);
    assert.equal(liveSrc.includes('StorageKeys.CUTOUT_BOUNDS_VP'), true);
    assert.equal(liveSrc.includes('geoFsClockFloatingInsets('), true);
  });
});

// ============================================================================
// Suite 38: Official Bilibili TV Cast (NirvanaControl SOAP + NVA/1.0 Binary) (#412)
// ============================================================================
describe('Suite 38: Official Bilibili TV Cast (NirvanaControl SOAP + NVA/1.0 Binary) (#412)', () => {
  const PROTO_KEY = Buffer.from('1pzhA828t4i.6Oq@', 'utf8');

  function decodeWithNodeCryptoAndZlib(encoded: string): Record<string, unknown> {
    const rawCipher = base64UrlDecode(encoded);
    assert.ok(rawCipher !== null && rawCipher.length > 0, 'encoded longDescription must be valid base64url');
    assert.equal(encoded.includes('='), false, 'base64url must not include padding =');
    const decipher = crypto.createDecipheriv('aes-128-cbc', PROTO_KEY, PROTO_KEY);
    const compressed = Buffer.concat([decipher.update(Buffer.from(rawCipher)), decipher.final()]);
    const inflated = zlib.inflateRawSync(compressed);
    return JSON.parse(inflated.toString('utf8')) as Record<string, unknown>;
  }

  it('encodes UGC / PGC / Live Nirvana projection metadata interoperable with OpenSSL AES-128-CBC + Node raw inflate', () => {
    for (const len of [0, 1, 15, 16, 17, 31, 32, 300]) {
      const sample = new Uint8Array(len);
      for (let i = 0; i < len; i++) {
        sample[i] = (i * 37 + 13) & 0xFF;
      }
      const keyU8 = utf8EncodeBytes('1pzhA828t4i.6Oq@');
      const pureEnc = aes128CbcEncryptPkcs7(sample, keyU8, keyU8);
      const nodeCipher = crypto.createCipheriv('aes-128-cbc', PROTO_KEY, PROTO_KEY);
      const nodeEnc = Buffer.concat([nodeCipher.update(Buffer.from(sample)), nodeCipher.final()]);
      assert.deepEqual(Buffer.from(pureEnc), nodeEnc, `AES-128-CBC mismatch at len=${len}`);
      const pureDec = aes128CbcDecryptPkcs7(pureEnc, keyU8, keyU8);
      assert.ok(pureDec !== null);
      assert.deepEqual(Buffer.from(pureDec), Buffer.from(sample), `AES-128-CBC decrypt mismatch at len=${len}`);
    }

    const testText = utf8EncodeBytes('{"hello":"云视听小电视弹幕测试","cid":123456}');
    const rawDeflated = deflateRawStored(testText);
    assert.deepEqual(zlib.inflateRawSync(Buffer.from(rawDeflated)), Buffer.from(testText));

    // UGC VOD payload (even if ugc_season passes non-zero seasonId): ct=0 must zero sid/seasonId, zero credentials
    const ugcEncoded = encodeBiliProjectionExt({
      aid: 170001, cid: 279786, epId: 0, seasonId: 7415847, roomId: 0,
      isLive: false, startSec: 125.9, qn: 80, danmaku: true, speed: 1.25
    });
    const ugcJson = decodeWithNodeCryptoAndZlib(ugcEncoded);
    assert.equal(ugcJson.aid, 170001);
    assert.equal(ugcJson.cid, 279786);
    assert.equal(ugcJson.oid, 170001);
    assert.equal(ugcJson.ct, 0);
    assert.equal(ugcJson.sid, 0);
    assert.equal(ugcJson.seasonId, 0);
    assert.equal(ugcJson.an, false);
    assert.equal(ugcJson.io, true);
    assert.equal(ugcJson.mv, 6240000);
    assert.equal(ugcJson.sk, '125');
    assert.equal(ugcJson.seekTs, 125);
    assert.equal(ugcJson.qn, 80);
    assert.equal(ugcJson.userDesireSpeed, 1.25);
    assert.equal(ugcJson.danmakuSwitchSave, true);
    assert.equal(ugcJson.proj_type, 1);
    assert.equal('access_key' in ugcJson, false);
    assert.equal('accessKey' in ugcJson, false);
    assert.equal('cookie' in ugcJson, false);

    // PGC Bangumi payload
    const pgcEncoded = encodeBiliProjectionExt({
      aid: 99001, cid: 88002, epId: 77003, seasonId: 66004, roomId: 0,
      isLive: false, startSec: 42, qn: 112, danmaku: false, speed: 1.0
    });
    const pgcJson = decodeWithNodeCryptoAndZlib(pgcEncoded);
    assert.equal(pgcJson.ct, 1);
    assert.equal(pgcJson.oid, 77003);
    assert.equal(pgcJson.eid, 77003);
    assert.equal(pgcJson.epId, 77003);
    assert.equal(pgcJson.sid, 66004);
    assert.equal(pgcJson.seasonId, 66004);
    assert.equal(pgcJson.io, false);
    assert.equal(pgcJson.danmakuSwitchSave, false);

    // Live room payload (ct=3 + canonical roomId)
    const liveEncoded = encodeBiliProjectionExt({
      aid: 0, cid: 0, epId: 0, seasonId: 0, roomId: 21452505,
      isLive: true, startSec: 999, qn: 150, danmaku: true, speed: 1.0
    });
    const liveJson = decodeWithNodeCryptoAndZlib(liveEncoded);
    assert.equal(liveJson.ct, 3);
    assert.equal(liveJson.oid, 21452505);
    assert.equal(liveJson.roomId, 21452505);
    assert.equal(liveJson.aid, 0);
    assert.equal(liveJson.cid, 0);
    assert.equal(liveJson.seekTs, 0);
    assert.equal(liveJson.sk, '0');
    assert.equal(liveJson.io, true);

    assert.equal(buildBiliProjectionJsonObject({
      aid: 100, cid: 0, epId: 0, seasonId: 0, roomId: 0,
      isLive: false, startSec: 0, qn: 80, danmaku: true, speed: 1.0
    }), null);
    assert.equal(encodeBiliProjectionExt({
      aid: 0, cid: 0, epId: 0, seasonId: 0, roomId: 0,
      isLive: true, startSec: 0, qn: 150, danmaku: true, speed: 1.0
    }), '');
  });

  it('appends and strips _nva_ext_= URI marker idempotently while preserving proxy/CDN query order', () => {
    const proxyUrl = 'http://192.168.1.5:54321/cast_1.mp4';
    const tagged = appendNirvanaUriMarker(proxyUrl);
    assert.equal(tagged, 'http://192.168.1.5:54321/cast_1.mp4?_nva_ext_=');
    assert.equal(appendNirvanaUriMarker(tagged), tagged);
    assert.equal(stripNirvanaUriMarker(tagged), proxyUrl);

    const cdnUrl = 'https://upos.example.com/v.mp4?e=123&uipk=5&nbs=1';
    const taggedCdn = appendNirvanaUriMarker(cdnUrl);
    assert.equal(taggedCdn, 'https://upos.example.com/v.mp4?e=123&uipk=5&nbs=1&_nva_ext_=');
    assert.equal(appendNirvanaUriMarker(taggedCdn), taggedCdn);
    assert.equal(stripNirvanaUriMarker(taggedCdn), cdnUrl);
  });

  it('encodes/decodes real NVA/1.0 SETUP handshake and 0xE0/0xC0/0xE4 binary frames bit-for-bit', () => {
    const clientUuid = generateNvaClientUuid();
    const sessionId = generateNvaSessionId();
    assert.match(clientUuid, /^Y[0-9A-Z]{35}$/);
    assert.match(sessionId, /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);

    const req = buildNvaHandshakeRequest('SETUP', NVA_PROJECTION_PATH, '192.168.1.223', 9958, sessionId, clientUuid);
    assert.ok(req.startsWith('SETUP /nva/projection NVA/1.0\r\n'));
    assert.ok(req.includes('Session: ' + sessionId + '\r\n'));
    assert.ok(req.includes('NvaVersion: 1\r\n'));
    assert.ok(req.includes('Connection: Keep-Alive\r\n'));
    assert.ok(req.includes('UUID: ' + clientUuid + '\r\n'));
    assert.ok(req.includes('Host: 192.168.1.223:9958\r\n\r\n'));

    const respHead = Buffer.from(
      'NVA/1.0 200 OK\r\n' +
      'NvaVersion: 1\r\n' +
      'Session: ' + sessionId + '\r\n' +
      'Connection: Keep-Alive\r\n' +
      'UUID: XY12345ABCDE12345ABCDE12345ABCDE12345\r\n' +
      'Content-Length: 0\r\n\r\n',
      'utf8'
    );
    const trailingPing = Buffer.from(encodeNvaPingFrame(1));
    const hs = parseNvaHandshakeResponse(new Uint8Array(Buffer.concat([respHead, trailingPing])));
    assert.equal(hs.complete, true);
    assert.equal(hs.ok, true);
    assert.equal(hs.session, sessionId);
    assert.equal(hs.uuid, 'XY12345ABCDE12345ABCDE12345ABCDE12345');
    assert.equal(hs.remaining.length, 6);

    const getVol = encodeNvaCommandFrame(1, 'GetVolume', null);
    assert.equal(
      Buffer.from(getVol).toString('hex'),
      'e002000000010107436f6d6d616e6409476574566f6c756d65'
    );
    assert.equal(Buffer.from(encodeNvaReplyFrame(2, null)).toString('hex'), 'c00000000002');
    assert.equal(
      Buffer.from(encodeNvaReplyFrame(1, { 'volume': 33 })).toString('hex'),
      'c001000000010000000d7b22766f6c756d65223a33337d'
    );

    const playUrlObj = buildNvaPlayUrlPayload('http://192.168.1.5:54321/cast_1.mp4', '测试视频', {
      aid: 1001, cid: 2002, epId: 0, seasonId: 0, roomId: 0,
      isLive: false, startSec: 30, qn: 80, danmaku: true, speed: 1.0
    });
    const parsedUrl = new URL(String(playUrlObj['url']));
    const nvaExt = JSON.parse(parsedUrl.searchParams.get('nva_ext') ?? '{}') as Record<string, unknown>;
    assert.equal(nvaExt.ver, 2);
    const nvaContent = nvaExt.content as Record<string, unknown>;
    assert.equal(nvaContent.aid, '1001');
    assert.equal(nvaContent.cid, '2002');
    assert.equal(nvaContent.io, true);
    assert.equal(nvaContent.mv, 6240000);

    const streamBytes = Buffer.concat([
      Buffer.from(hs.remaining),
      Buffer.from(encodeNvaReplyFrame(1, { 'volume': 33 })),
      Buffer.from(encodeNvaCommandFrame(2, 'OnProgress', { 'duration': 91, 'position': 14 })),
      Buffer.from(encodeNvaCommandFrame(3, 'OnDanmakuSwitch', { 'open': false }))
    ]);
    const parser = new NvaFrameStreamParser();
    const collected = [];
    for (let i = 0; i < streamBytes.length; i += 3) {
      const slice = streamBytes.subarray(i, Math.min(streamBytes.length, i + 3));
      collected.push(...parser.push(new Uint8Array(slice)));
    }
    assert.equal(collected.length, 4);
    assert.equal(collected[0].kind, 'ping');
    assert.equal(collected[0].counter, 1);
    assert.equal(collected[1].kind, 'reply');
    assert.equal(collected[1].params?.['volume'], 33);
    assert.equal(collected[2].kind, 'command');
    assert.equal(collected[2].method, 'OnProgress');
    assert.equal(collected[2].params?.['position'], 14);
    assert.equal(collected[3].method, 'OnDanmakuSwitch');
    assert.equal(collected[3].params?.['open'], false);
  });

  it('parses real 云视听小电视 / Macast / Lebo XML, guards cross-host NirvanaControl, and decodes GetPlayInfo units', () => {
    const biliTvXml = `<?xml version="1.0"?>
      <root xmlns="urn:schemas-upnp-org:device-1-0">
        <device>
          <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
          <UDN>uuid:XY29518260702D28298A945E60000000000</UDN>
          <friendlyName>客厅的小电视</friendlyName>
          <manufacturer>Bilibili Inc.</manufacturer>
          <modelDescription>云视听小电视</modelDescription>
          <modelName>MiTV</modelName>
          <ottVersion>109000</ottVersion>
          <serviceList>
            <service>
              <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
              <controlURL>/bilibili/AVTransport/XY29518260702D28298A945E60000000000/control.xml</controlURL>
            </service>
            <service>
              <serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType>
              <controlURL>/bilibili/RenderingControl/XY29518260702D28298A945E60000000000/control.xml</controlURL>
            </service>
            <service>
              <serviceType>urn:app-bilibili-com:service:NirvanaControl:3</serviceType>
              <controlURL>/bilibili/NirvanaControl/XY29518260702D28298A945E60000000000/control.xml</controlURL>
            </service>
          </serviceList>
        </device>
      </root>`;
    const biliDev = parseUpnpDeviceDescriptionXml(
      biliTvXml,
      'http://192.168.1.50:9958/bilibili/description.xml',
      'Linux/3.0.0, UPnP/1.0, Platinum/1.0.5.13'
    );
    assert.ok(biliDev !== null);
    assert.equal(biliDev.hasNirvanaService, true);
    assert.equal(biliDev.isBiliTv, true);
    assert.equal(biliDev.isMacastNva, false);
    assert.equal(biliDev.supportsNvaTcp, true);
    assert.equal(biliDev.ottVersion, 109000);
    assert.equal(biliDev.nvaPort, 9958);
    assert.equal(
      biliDev.nirvanaControlUrl,
      'http://192.168.1.50:9958/bilibili/NirvanaControl/XY29518260702D28298A945E60000000000/control.xml'
    );

    const macastXml = `<root><device>
      <UDN>uuid:XYMACAST001</UDN><friendlyName>我的小电视</friendlyName>
      <modelName>Macast</modelName><ottVersion>106400</ottVersion>
      <serviceList>
        <service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType><controlURL>AVTransport/action</controlURL></service>
        <service><serviceType>urn:app-bilibili-com:service:NirvanaControl:3</serviceType><controlURL>NirvanaControl/action</controlURL></service>
      </serviceList></device></root>`;
    const macastDev = parseUpnpDeviceDescriptionXml(macastXml, 'http://192.168.1.88:18707/description.xml', 'Macast');
    assert.ok(macastDev !== null);
    assert.equal(macastDev.isMacastNva, true);
    assert.equal(macastDev.nvaPort, 18707);

    const forgedXml = `<root><device>
      <UDN>uuid:TV01</UDN><friendlyName>普通电视</friendlyName>
      <serviceList>
        <service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType><controlURL>/avt</controlURL></service>
        <service><serviceType>urn:app-bilibili-com:service:NirvanaControl:3</serviceType><controlURL>http://192.168.1.99:9958/hijack</controlURL></service>
      </serviceList></device></root>`;
    const forgedDev = parseUpnpDeviceDescriptionXml(forgedXml, 'http://192.168.1.10:49152/description.xml', '');
    assert.ok(forgedDev !== null);
    assert.equal(forgedDev.hasNirvanaService, false);
    assert.equal(forgedDev.nirvanaControlUrl, '');

    assert.equal(
      resolveDlnaControlUrl('http://192.168.1.20:49152/dlna/desc.xml', '_urn:schemas-upnp-org:service:AVTransport_control'),
      'http://192.168.1.20:49152/dlna/_urn:schemas-upnp-org:service:AVTransport_control'
    );

    const infoTv190 = parseNirvanaPlayInfoContent(JSON.stringify({
      playerStatus: 4, position: 145000, duration: 300000, danmakuStatus: 1,
      playItem: { aid: 170001, cid: 279786, epId: 0, seasonId: 0 }
    }));
    assert.ok(infoTv190 !== null);
    assert.equal(infoTv190.playerStatus, 4);
    assert.equal(infoTv190.positionSec, 145);
    assert.equal(infoTv190.durationSec, 300);
    assert.equal(infoTv190.danmakuOn, true);
    assert.equal(infoTv190.cid, 279786);

    const infoLegacyStr = parseNirvanaPlayInfoContent(JSON.stringify({
      playerStatus: 5, position: '145', duration: 300000, danmakuStatus: 0, cid: '279786'
    }));
    assert.ok(infoLegacyStr !== null);
    assert.equal(infoLegacyStr.positionSec, 145);
    assert.equal(infoLegacyStr.danmakuOn, false);
  });

  it('routes channel selection cleanly across 云视听小电视 / Macast / Manual IP / Plain DLNA and guards source contracts', () => {
    const biliVodPlan = decideCastChannelPlan(
      { avTransportUrl: 'http://tv/avt', hasNirvanaService: true, isMacastNva: false, supportsNvaTcp: true, isBiliTv: true },
      { aid: 170001, cid: 279786, epId: 0, roomId: 0, isLive: false }
    );
    assert.equal(biliVodPlan.primary, 'nirvana_soap');
    assert.equal(biliVodPlan.fallback, 'nva_tcp');
    assert.equal(biliVodPlan.useNvaControlForSeek, true);

    const biliLivePlan = decideCastChannelPlan(
      { avTransportUrl: 'http://tv/avt', hasNirvanaService: true, isMacastNva: false, supportsNvaTcp: true, isBiliTv: true },
      { aid: 0, cid: 0, epId: 0, roomId: 21452505, isLive: true }
    );
    assert.equal(biliLivePlan.primary, 'nirvana_soap');
    assert.equal(biliLivePlan.useNvaControlForSeek, false);

    const macastPlan = decideCastChannelPlan(
      { avTransportUrl: 'http://pc:18707/avt', hasNirvanaService: true, isMacastNva: true, supportsNvaTcp: true, isBiliTv: true },
      { aid: 170001, cid: 279786, epId: 0, roomId: 0, isLive: false }
    );
    assert.equal(macastPlan.primary, 'nva_tcp');
    assert.equal(macastPlan.fallback, 'dlna_plain');

    const manualPlan = decideCastChannelPlan(
      { avTransportUrl: '', hasNirvanaService: false, isMacastNva: false, supportsNvaTcp: true, isBiliTv: true },
      { aid: 170001, cid: 279786, epId: 0, roomId: 0, isLive: false }
    );
    assert.equal(manualPlan.primary, 'nva_tcp');
    assert.equal(manualPlan.fallback, 'none');

    const plainPlan = decideCastChannelPlan(
      { avTransportUrl: 'http://sony/avt', hasNirvanaService: false, isMacastNva: false, supportsNvaTcp: false, isBiliTv: false },
      { aid: 170001, cid: 279786, epId: 0, roomId: 0, isLive: false }
    );
    assert.equal(plainPlan.primary, 'dlna_plain');
    assert.equal(plainPlan.fallback, 'none');

    const nvaSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/cast/BiliNvaCastClient.ets'), 'utf8');
    const dlnaSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/cast/DlnaCastClient.ets'), 'utf8');
    const mgrSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/cast/CastManager.ets'), 'utf8');
    const sheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerCastSheet.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const liveSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');

    assert.equal(nvaSrc.includes('POST /projection/play'), false, 'BiliNvaCastClient must not use fake HTTP POST /projection/play');
    assert.equal(nvaSrc.includes('playPos'), false, 'BiliNvaCastClient must use seekTs in seconds, not fake playPos');
    assert.equal(nvaSrc.includes('encodeNvaCommandFrame') && nvaSrc.includes('SwitchDanmaku'), true);
    assert.equal(dlnaSrc.includes('BILI_NIRVANA_URN_V3') && dlnaSrc.includes('SetDanmakuSwitch') && dlnaSrc.includes('upnp:longDescription'), true);
    assert.equal(mgrSrc.includes('/bilibili/description.xml') && mgrSrc.includes('supportsDanmaku'), true);
    assert.equal(sheetSrc.includes('cast_danmaku_toggle_btn') && sheetSrc.includes("protocol === 'nirvana'"), true);
    assert.equal(playerSrc.includes('bvToAv(this.currentBvid)') && playerSrc.includes('speed: this.playbackSpeed'), true);
    assert.equal(liveSrc.includes('CastManager.shared().castToDevice('), true, 'LivePlayerPage shares CastManager official live Nirvana channel');
    assert.equal(BILI_NIRVANA_URN_V3, 'urn:app-bilibili-com:service:NirvanaControl:3');
  });
});

// ============================================================================
// Suite 39: Mine Top Shortcuts Customization, Balanced Multi-Device Grid & Reactive Count Invariants (#415)
// ============================================================================
describe('Suite 39: Mine Top Shortcuts Customization, Balanced Multi-Device Grid & Reactive Count Invariants (#415)', () => {
  it('defaults to legacy 4 shortcuts, normalizes legacy/invalid/empty lists, and supports add/remove/reorder', () => {
    const def = defaultAppSettings();
    assert.deepEqual(def.mineShortcuts, ['history', 'offline', 'ai_summary', 'notes']);
    assert.deepEqual(normalizeMineShortcuts(undefined), DEFAULT_MINE_SHORTCUTS);
    assert.deepEqual(normalizeMineShortcuts(null), DEFAULT_MINE_SHORTCUTS);
    assert.deepEqual(normalizeMineShortcuts([]), [], 'explicit empty array must be preserved so user can hide all shortcuts');
    assert.deepEqual(
      normalizeMineShortcuts(['mine_favorites', 'watch_later', 'mine_history', 'mine_history', 'bogus_id', 'fav']),
      [MINE_SHORTCUT_FAVORITES, MINE_SHORTCUT_WATCH_LATER, MINE_SHORTCUT_HISTORY]
    );

    let cur = toggleMineShortcut(DEFAULT_MINE_SHORTCUTS, MINE_SHORTCUT_FAVORITES, true);
    cur = toggleMineShortcut(cur, MINE_SHORTCUT_WATCH_LATER, true);
    cur = toggleMineShortcut(cur, MINE_SHORTCUT_NOTES, false);
    assert.deepEqual(cur, [
      MINE_SHORTCUT_HISTORY,
      MINE_SHORTCUT_OFFLINE,
      MINE_SHORTCUT_AI,
      MINE_SHORTCUT_FAVORITES,
      MINE_SHORTCUT_WATCH_LATER
    ]);

    cur = moveMineShortcut(cur, MINE_SHORTCUT_WATCH_LATER, -1);
    assert.equal(cur[3], MINE_SHORTCUT_WATCH_LATER);
    assert.equal(cur[4], MINE_SHORTCUT_FAVORITES);
    assert.deepEqual(moveMineShortcut(cur, MINE_SHORTCUT_HISTORY, -1), cur);
    assert.deepEqual(moveMineShortcut(cur, MINE_SHORTCUT_FAVORITES, 1), cur);

    const ordered = orderedMineShortcutIds([MINE_SHORTCUT_WATCH_LATER, MINE_SHORTCUT_FAVORITES]);
    assert.equal(ordered.length, ALL_MINE_SHORTCUTS.length);
    assert.equal(ordered[0], MINE_SHORTCUT_WATCH_LATER);
    assert.equal(ordered[1], MINE_SHORTCUT_FAVORITES);
    assert.equal(ordered.includes(MINE_SHORTCUT_BANGUMI), true);
    assert.equal(ordered.includes(MINE_SHORTCUT_MESSAGES), true);
    assert.equal(ordered.includes(MINE_SHORTCUT_FOLLOWING), true);
  });

  it('applies simple-mode gate only to legacy 4 shortcuts without blocking newly added favorites/watch_later', () => {
    const custom = [
      MINE_SHORTCUT_HISTORY,
      MINE_SHORTCUT_FAVORITES,
      MINE_SHORTCUT_WATCH_LATER,
      MINE_SHORTCUT_AI
    ];
    assert.deepEqual(resolveVisibleMineShortcuts(custom, false, []), custom);
    assert.deepEqual(
      resolveVisibleMineShortcuts(custom, true, ['mine_history']),
      [MINE_SHORTCUT_HISTORY, MINE_SHORTCUT_FAVORITES, MINE_SHORTCUT_WATCH_LATER]
    );
    assert.equal(simpleMineIdToShortcutId('mine_history'), MINE_SHORTCUT_HISTORY);
    assert.equal(simpleMineIdToShortcutId('mine_offline'), MINE_SHORTCUT_OFFLINE);
    assert.equal(simpleMineIdToShortcutId('mine_ai'), MINE_SHORTCUT_AI);
    assert.equal(simpleMineIdToShortcutId('mine_notes'), MINE_SHORTCUT_NOTES);
    assert.equal(simpleMineIdToShortcutId('mine_favorites'), '');
  });

  it('chunks 1..9 shortcuts into balanced rows across phone (2-col) and foldable/tablet wide screens', () => {
    for (let n = 1; n <= 9; n++) {
      const ids = ALL_MINE_SHORTCUTS.slice(0, n);
      const rows = chunkMineShortcutRows(ids, false);
      assert.equal(resolveMineShortcutColumns(n, false), 2);
      assert.equal(rows.reduce((s, r) => s + r.ids.length, 0), n);
      for (const r of rows) {
        assert.ok(r.ids.length >= 1 && r.ids.length <= 2);
      }
    }
    assert.deepEqual(chunkMineShortcutRows(ALL_MINE_SHORTCUTS.slice(0, 4), true).map(r => r.ids.length), [4]);
    assert.deepEqual(chunkMineShortcutRows(ALL_MINE_SHORTCUTS.slice(0, 5), true).map(r => r.ids.length), [3, 2]);
    assert.deepEqual(chunkMineShortcutRows(ALL_MINE_SHORTCUTS.slice(0, 6), true).map(r => r.ids.length), [3, 3]);
    assert.deepEqual(chunkMineShortcutRows(ALL_MINE_SHORTCUTS.slice(0, 7), true).map(r => r.ids.length), [4, 3]);
    assert.deepEqual(chunkMineShortcutRows(ALL_MINE_SHORTCUTS.slice(0, 8), true).map(r => r.ids.length), [4, 4]);
    assert.deepEqual(chunkMineShortcutRows(ALL_MINE_SHORTCUTS.slice(0, 9), true).map(r => r.ids.length), [3, 3, 3]);
  });

  it('formats pure-integer counts safely for NumericTextTransition and routes mineShortcuts strictly to general domain', () => {
    assert.equal(mineShortcutShowCount(MINE_SHORTCUT_HISTORY), false);
    assert.deepEqual(formatMineShortcutCountDisplay(MINE_SHORTCUT_HISTORY, 0, false), { showCount: false, count: 0, plusSign: false, unitText: '' });
    assert.deepEqual(formatMineShortcutCountDisplay(MINE_SHORTCUT_HISTORY, 12, false), { showCount: false, count: 0, plusSign: false, unitText: '' });
    assert.deepEqual(formatMineShortcutCountDisplay(MINE_SHORTCUT_HISTORY, 12, true), { showCount: false, count: 0, plusSign: false, unitText: '' });
    assert.deepEqual(formatMineShortcutCountDisplay(MINE_SHORTCUT_HISTORY, 0, true), { showCount: false, count: 0, plusSign: false, unitText: '' });
    assert.deepEqual(formatMineShortcutCountDisplay(MINE_SHORTCUT_FAVORITES, 42, false), { showCount: true, count: 42, plusSign: false, unitText: '个' });
    assert.deepEqual(formatMineShortcutCountDisplay(MINE_SHORTCUT_WATCH_LATER, 15, false), { showCount: true, count: 15, plusSign: false, unitText: '个' });
    assert.deepEqual(formatMineShortcutCountDisplay(MINE_SHORTCUT_BANGUMI, 28, false), { showCount: true, count: 28, plusSign: false, unitText: '部' });
    assert.deepEqual(formatMineShortcutCountDisplay(MINE_SHORTCUT_MESSAGES, 0, false), { showCount: true, count: 0, plusSign: false, unitText: '条' });
    assert.deepEqual(formatMineShortcutCountDisplay(MINE_SHORTCUT_MESSAGES, 5, false), { showCount: true, count: 5, plusSign: false, unitText: '未读' });
    assert.deepEqual(formatMineShortcutCountDisplay(MINE_SHORTCUT_FOLLOWING, 108, false), { showCount: true, count: 108, plusSign: false, unitText: '人' });
    assert.equal(sumFavoriteMediaCounts([12, 0, -3, 30, Number.NaN]), 42);

    assert.equal(classifyPrefsFieldDomain('mineShortcuts'), 'general');
    const base = defaultAppSettings();
    const modified = { ...base, mineShortcuts: [...base.mineShortcuts, MINE_SHORTCUT_FAVORITES] };
    const diff = computeChangedPrefsDomains(base, modified);
    assert.equal(diff.general, true);
    assert.equal(diff.appearance, false);
    assert.equal(diff.playback, false);
    assert.equal(diff.danmaku, false);
    assert.equal(diff.filter, false);
  });

  it('exposes search index keywords, eliminates parameterized @Builder count freezes, and harmonizes #399/#415 QA anchors', () => {
    const shortcutHits = SETTINGS_SEARCH_INDEX.filter(
      it => matchSettingsSearchRank(it, '快捷按钮 收藏 稍后再看', false, false) > 0
    );
    assert.ok(shortcutHits.some(it => it.route === 'settings_mine_display' && it.anchorId === 'mine_shortcuts'));

    const mineSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/MineTabPage.ets'), 'utf8');
    const compSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/MineShortcutComponents.ets'), 'utf8');
    const dispSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsMineDisplayPage.ets'), 'utf8');
    const simpleSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsSimpleModePage.ets'), 'utf8');
    const favPageSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/FavoritesPage.ets'), 'utf8');
    const favDetailSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/FavDetailPage.ets'), 'utf8');

    assert.equal(mineSrc.includes('bentoTileCompact('), false);
    assert.equal(mineSrc.includes('bentoTileWide('), false);
    assert.equal(mineSrc.includes('MineShortcutTile({'), true);
    assert.equal(mineSrc.includes("id('mine_bento_customize_btn')"), true);
    assert.equal(mineSrc.includes('this.applyHistoryItems('), true);
    assert.equal(mineSrc.includes('fetchWatchLaterWithCount('), true);

    assert.equal(compSrc.includes(".id('mine_bento_' + this.tileId)"), true);
    assert.equal(compSrc.includes(".id('mine_sheet_shortcuts_reset_btn')"), true);
    assert.equal(compSrc.includes(".id('mine_sheet_shortcut_' + scId)"), true);
    assert.equal(compSrc.includes(".id('mine_sheet_more_display_btn')"), true);

    assert.equal(dispSrc.includes(".id('mine_shortcuts_reset_btn')"), true);
    assert.equal(dispSrc.includes(".id('mine_shortcut_row_' + scId)"), true);
    assert.equal(dispSrc.includes("recordAnchor('mine_shortcuts'"), true);
    assert.equal(simpleSrc.includes('simpleMineIdToShortcutId('), true);

    // Cross-ticket (#399 x #415): FavoritesPage & FavDetailPage emit mineAssetsTick while preserving #399 readOnly & collected tab
    assert.equal(favPageSrc.includes("'mineAssetsTick'") && favPageSrc.includes("'fav_collected_list'"), true);
    assert.equal(favDetailSrc.includes("'mineAssetsTick'") && favDetailSrc.includes('this.param.readOnly === true'), true);
  });
});

// ============================================================================
// Suite 40: SDR Full-Color Video Enhancement Rules, Unified Stage Host & Multi-Surface Wiring (#340)
// ============================================================================
describe('Suite 40: SDR Full-Color Video Enhancement Rules, Unified Stage Host & Multi-Surface Wiring (#340)', () => {
  it('normalizes modes, enforces VPE 300..3000 edge bounds, formats apply/fallback toasts, and preserves off default', () => {
    assert.equal(normalizeSdrFullColorMode(''), SDR_FULL_COLOR_OFF);
    assert.equal(normalizeSdrFullColorMode('unknown'), SDR_FULL_COLOR_OFF);
    assert.equal(normalizeSdrFullColorMode('ai_hdr'), SDR_FULL_COLOR_AI_HDR);
    assert.equal(normalizeSdrFullColorMode('vpe_bt2020'), SDR_FULL_COLOR_VPE_BT2020);
    assert.equal(normalizeSdrFullColorMode('gl_vivid'), SDR_FULL_COLOR_GL_VIVID);

    assert.equal(sdrFullColorShortLabel('off'), '关闭');
    assert.equal(sdrFullColorShortLabel('ai_hdr'), '系统 AI-HDR');
    assert.equal(sdrFullColorShortLabel('vpe_bt2020'), 'VPE BT.2020');
    assert.equal(sdrFullColorShortLabel('gl_vivid'), 'GL 全彩模拟');

    assert.equal(resolveScopedSdrColorMode('gl_vivid', false), SDR_FULL_COLOR_OFF);
    assert.equal(resolveScopedSdrColorMode('gl_vivid', true), SDR_FULL_COLOR_GL_VIVID);

    assert.equal(isVpeResolutionEligible(0, 0), true);
    assert.equal(isVpeResolutionEligible(1920, 1080), true);
    assert.equal(isVpeResolutionEligible(3000, 3000), true);
    assert.equal(isVpeResolutionEligible(300, 300), true);
    assert.equal(isVpeResolutionEligible(3840, 2160), false);
    assert.equal(isVpeResolutionEligible(299, 1080), false);

    assert.equal(formatSdrColorApplyToast('off', 'off', false), '已关闭全彩视频增强');
    assert.equal(formatSdrColorApplyToast('vpe_bt2020', 'native_hdr', true), '已保存设置（当前为原生 HDR，保持原生画质）');
    assert.equal(formatSdrColorApplyToast('vpe_bt2020', 'ai_hdr', false), '当前视频/设备不支持所选管线，已自动回退：系统 AI-HDR');
    assert.equal(formatSdrColorApplyToast('gl_vivid', 'gl_vivid', false), '已开启全彩增强：GL 全彩模拟');
    assert.equal(formatSdrColorFallbackToast('vpe', 'ai_hdr'), '硬件 VPE 升转不可用，已回退系统 AI-HDR');
    assert.equal(formatSdrColorFallbackToast('vpe', 'off'), '硬件 VPE 升转不可用，已回退原生画面');
    assert.equal(formatSdrColorFallbackToast('gl', 'off'), 'GL 全彩增强不可用，已回退原生画面');
  });

  it('resolves AI-HDR, VPE BT.2020 (with 4K/hw/runtime fallback), GL Vivid, native HDR priority & VR/audio isolation', () => {
    const base = {
      rawMode: SDR_FULL_COLOR_OFF,
      nativeHdrActive: false,
      vrActive: false,
      audioOnly: false,
      videoW: 1920,
      videoH: 1080,
      aiHdrSupported: true,
      vpeHardwareSupported: true,
      vpeRuntimeFailed: false,
      glRuntimeFailed: false
    };

    const offPlan = resolvePureColorPlan(base);
    assert.deepEqual(offPlan, {
      surfaceKind: 'direct', hdrBrightness: 0.0, hdrKind: 'default', wantWideGamut: false, effectiveMode: 'off'
    });
    assert.equal(pureColorPlanEqual(offPlan, { ...offPlan }), true);

    const aiOk = resolvePureColorPlan({ ...base, rawMode: SDR_FULL_COLOR_AI_HDR, aiHdrSupported: true });
    assert.deepEqual(aiOk, {
      surfaceKind: 'direct', hdrBrightness: 1.0, hdrKind: 'aihdr', wantWideGamut: true, effectiveMode: 'ai_hdr'
    });
    assert.equal(pureColorPlanEqual(offPlan, aiOk), false);
    const aiNo = resolvePureColorPlan({ ...base, rawMode: SDR_FULL_COLOR_AI_HDR, aiHdrSupported: false });
    assert.equal(aiNo.effectiveMode, 'off');
    assert.equal(aiNo.hdrBrightness, 0.0);
    assert.equal(aiNo.hdrKind, 'default');
    assert.equal(aiNo.wantWideGamut, false);

    const vpe1080 = resolvePureColorPlan({ ...base, rawMode: SDR_FULL_COLOR_VPE_BT2020 });
    assert.deepEqual(vpe1080, {
      surfaceKind: 'vpe', hdrBrightness: 1.0, hdrKind: 'default', wantWideGamut: true, effectiveMode: 'vpe_bt2020'
    });
    const vpe4kFallbackAi = resolvePureColorPlan({ ...base, rawMode: SDR_FULL_COLOR_VPE_BT2020, videoW: 3840, videoH: 2160 });
    assert.equal(vpe4kFallbackAi.surfaceKind, 'direct');
    assert.equal(vpe4kFallbackAi.hdrKind, 'aihdr');
    assert.equal(vpe4kFallbackAi.effectiveMode, 'ai_hdr');

    const vpeRuntimeFallbackOff = resolvePureColorPlan({
      ...base, rawMode: SDR_FULL_COLOR_VPE_BT2020, vpeRuntimeFailed: true, aiHdrSupported: false
    });
    assert.equal(vpeRuntimeFallbackOff.surfaceKind, 'direct');
    assert.equal(vpeRuntimeFallbackOff.effectiveMode, 'off');

    const glOk = resolvePureColorPlan({
      ...base, rawMode: SDR_FULL_COLOR_GL_VIVID, aiHdrSupported: false, vpeHardwareSupported: false
    });
    assert.deepEqual(glOk, {
      surfaceKind: 'gl', hdrBrightness: 0.0, hdrKind: 'default', wantWideGamut: true, effectiveMode: 'gl_vivid'
    });
    const glFail = resolvePureColorPlan({ ...base, rawMode: SDR_FULL_COLOR_GL_VIVID, glRuntimeFailed: true });
    assert.equal(glFail.surfaceKind, 'direct');
    assert.equal(glFail.effectiveMode, 'off');

    const nativeWin = resolvePureColorPlan({ ...base, rawMode: SDR_FULL_COLOR_GL_VIVID, nativeHdrActive: true });
    assert.deepEqual(nativeWin, {
      surfaceKind: 'direct', hdrBrightness: 1.0, hdrKind: 'default', wantWideGamut: true, effectiveMode: 'native_hdr'
    });
    const vrIso = resolvePureColorPlan({ ...base, rawMode: SDR_FULL_COLOR_VPE_BT2020, vrActive: true });
    assert.equal(vrIso.surfaceKind, 'direct');
    assert.equal(vrIso.effectiveMode, 'off');
    const audioIso = resolvePureColorPlan({ ...base, rawMode: SDR_FULL_COLOR_AI_HDR, audioOnly: true });
    assert.equal(audioIso.surfaceKind, 'direct');
    assert.equal(audioIso.effectiveMode, 'off');

    assert.equal(sdrFullColorStatusHint('gl_vivid', 'gl_vivid', true), '原生 HDR 优先生效中');
    assert.equal(sdrFullColorStatusHint('vpe_bt2020', 'ai_hdr', false), '当前回退：系统 AI-HDR');
    assert.equal(sdrFullColorStatusHint('off', 'off', false), '默认关闭 · 原生 SDR');
  });

  it('routes sdrFullColor prefs to playback domain and enforces unified VideoColorStageHost & handoff contracts across all 4 player surfaces', () => {
    assert.equal(classifyPrefsFieldDomain('sdrFullColorMode'), 'playback');
    assert.equal(classifyPrefsFieldDomain('sdrFullColorStory'), 'playback');
    assert.equal(classifyPrefsFieldDomain('sdrFullColorPip'), 'playback');
    const prevObj = { sdrFullColorMode: 'off', sdrFullColorStory: true, sdrFullColorPip: true };
    const nextObj = { sdrFullColorMode: 'gl_vivid', sdrFullColorStory: true, sdrFullColorPip: true };
    const domains = computeChangedPrefsDomains(prevObj, nextObj);
    assert.equal(domains.playback, true);
    assert.equal(domains.general, false);
    assert.equal(domains.appearance, false);

    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    const colorCtrlSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/player/VideoColorController.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const liveSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const pipSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/InAppPip.ets'), 'utf8');
    const moreSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerMoreOptionsSheet.ets'), 'utf8');
    const setSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPlayerPages.ets'), 'utf8');
    const regSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsRegistry.ets'), 'utf8');

    assert.equal(prefsSrc.includes("sdrFullColorMode: 'off'"), true, 'Default sdrFullColorMode must stay off');
    assert.equal(colorCtrlSrc.includes('export class VideoColorStageHost'), true, 'Shared VideoColorStageHost must unify single-stage color lifecycle');
    assert.equal(colorCtrlSrc.includes('detachForHandoff(ctrl: AvPlayerController | null)'), true, 'VideoColorStageHost must expose detachForHandoff for seamless PiP handoff');

    assert.equal(playerSrc.includes('ColorSurfaceView({') && playerSrc.includes('.hdrBrightness(this.colorPlan.hdrBrightness, this.colorPlan.hdrType)'), true);
    assert.equal(playerSrc.includes('this.colorHost.detachForHandoff(handoffCtrl)'), true, 'PlayerPage must detach colorHost before InAppPip handoff');
    assert.equal(playerSrc.includes('if (!this.colorHost.isDirect()) {'), true, 'PlayerPage.queryLiveSurfaceId must honor non-direct color surface');

    assert.equal(liveSrc.includes('ColorSurfaceView({') && liveSrc.includes('.hdrBrightness(this.colorPlan.hdrBrightness, this.colorPlan.hdrType)'), true);
    assert.equal(liveSrc.includes('this.colorHost.detachForHandoff(handoffCtrl)'), true, 'LivePlayerPage must detach colorHost before InAppPip handoff');

    assert.equal(storySrc.includes("@Watch('onPlaybackSettingsRev') playbackRev"), true);
    assert.equal(storySrc.includes('resolveScopedSdrColorMode('), true);
    assert.equal(storySrc.includes('existingSlot.colorCtrl.setPaused(this.appBackgrounded)'), true, 'StoryPage must unpause colorCtrl when reactivating an existing slot');

    assert.equal(pipSrc.includes('ColorSurfaceView({') && pipSrc.includes('resolveScopedSdrColorMode('), true);
    assert.equal(pipSrc.includes('this.colorHost.detachForHandoff(liveCtrl)'), true, 'InAppPip must detach colorHost before expanding handoff');
    assert.equal(pipSrc.includes('this.makePayloadSessionKey(this.payload)'), true, 'InAppPip must preserve makePayloadSessionKey with epId');

    assert.equal(moreSrc.includes('player_more_sdr_color_'), true);
    assert.equal(setSrc.includes("'settings_sdr_full_color_row'") && setSrc.includes("'sdr_color_story_toggle'") && setSrc.includes("'sdr_color_pip_toggle'"), true);
    assert.equal(setSrc.includes('this.pageDisposed'), true, 'SettingsPlayerPages must guard async AI-HDR query against disposed page');
    assert.equal(regSrc.includes("'sr_sdr_full_color'"), true);
  });
});

// ============================================================================
// Suite 41: Brightness Gesture Haptic Feedback, Hysteresis, Brother Live Wiring & Settings Sync (#346)
// ============================================================================
describe('Suite 41: Brightness Gesture Haptic Feedback, Hysteresis, Brother Live Wiring & Settings Sync (#346)', () => {
  it('maps [0.02, 1.0] brightness monotonically to 17 haptic steps (0 low edge / 1..15 middle / 16 high edge)', () => {
    assert.equal(playerResolveBrightnessHapticStep(-0.5), 0);
    assert.equal(playerResolveBrightnessHapticStep(0.02), 0);
    assert.equal(playerResolveBrightnessHapticStep(0.024), 0);
    assert.equal(playerResolveBrightnessHapticStep(0.025), 1);
    assert.equal(playerResolveBrightnessHapticStep(0.995), 15);
    assert.equal(playerResolveBrightnessHapticStep(0.996), 16);
    assert.equal(playerResolveBrightnessHapticStep(1.0), 16);
    assert.equal(playerResolveBrightnessHapticStep(1.5), 16);
    assert.equal(playerResolveBrightnessHapticStep(Number.NaN), playerResolveBrightnessHapticStep(0.5));

    const visited = new Set<number>();
    let prev: number = 0;
    for (let i = 0; i <= 200; i++) {
      const b: number = 0.02 + (0.98 * i) / 200;
      const step: number = playerResolveBrightnessHapticStep(b);
      assert.ok(step >= prev, `Expected monotonic step at brightness=${b}: ${step} < ${prev}`);
      prev = step;
      visited.add(step);
    }
    assert.equal(visited.size, 17, 'Sweep must cover all 17 steps (0..16)');
  });

  it('enforces hysteresis anti-jitter, edge-confirmation without repeated buzz, toggle gating, and reset safety', () => {
    const tracker = new BrightnessHapticTracker();
    assert.equal(tracker.update(0.5, true, true), false);
    assert.equal(tracker.getLastStep(), playerResolveBrightnessHapticStep(0.5));

    tracker.reset();
    assert.equal(tracker.getLastStep(), -1);

    tracker.begin(0.5);
    assert.equal(tracker.getLastStep(), 8);
    assert.equal(tracker.update(0.51, true, true), false);
    assert.equal(tracker.update(0.56, true, true), true);
    assert.equal(tracker.getLastStep(), 9);
    assert.equal(tracker.update(0.57, true, true), false);

    const jitterRes = playerEvalBrightnessHaptic(0.545, 9, 0.56, true, true);
    assert.equal(jitterRes.shouldTick, false);
    assert.equal(jitterRes.nextStep, 9);

    tracker.begin(0.988);
    assert.equal(tracker.update(1.0, true, true), true);
    assert.equal(tracker.getLastStep(), 16);
    assert.equal(tracker.update(1.0, true, true), false);
    assert.equal(tracker.update(0.997, true, true), false);

    tracker.begin(0.032);
    assert.equal(tracker.update(0.02, true, true), true);
    assert.equal(tracker.getLastStep(), 0);
    assert.equal(tracker.update(0.02, true, true), false);
    assert.equal(tracker.update(0.022, true, true), false);

    tracker.begin(0.5);
    assert.equal(tracker.update(0.6, true, false), false);
    assert.equal(tracker.update(0.7, false, true), false);
    assert.equal(tracker.getLastStep(), playerResolveBrightnessHapticStep(0.7));
    assert.equal(tracker.update(0.7, true, true), false);
  });

  it('defaults brightnessHaptics to true, routes strictly to playback domain, and wires VOD/Live/Settings/Registry/QA anchors', () => {
    const def = defaultAppSettings();
    assert.equal(def.brightnessHaptics, true);
    assert.equal(classifyPrefsFieldDomain('brightnessHaptics'), 'playback');
    const changed = computeChangedPrefsDomains(def, Object.assign({}, def, { brightnessHaptics: false }));
    assert.equal(changed.playback, true);
    assert.equal(changed.appearance, false);
    assert.equal(changed.danmaku, false);
    assert.equal(changed.filter, false);
    assert.equal(changed.general, false);

    const prefsSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    const storageKeysSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/StorageKeys.ets'), 'utf8');
    const playerSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const liveSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');
    const appearSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsAppearancePages.ets'), 'utf8');
    const gestureSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsGesturePage.ets'), 'utf8');
    const regSrc: string = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsRegistry.ets'), 'utf8');

    assert.equal(storageKeysSrc.includes("BRIGHTNESS_HAPTICS: string = 'brightnessHaptics'"), true);
    assert.equal(prefsSrc.includes("mergeBool('brightnessHaptics', def.brightnessHaptics)"), true);
    assert.equal(prefsSrc.includes('AppStorage.setOrCreate(StorageKeys.BRIGHTNESS_HAPTICS, cfg.brightnessHaptics)'), true);

    assert.equal(playerSrc.includes('this.brightHaptics.begin(this.brightnessVal)'), true);
    assert.equal(playerSrc.includes('this.brightHaptics.update(bStep.brightness, brightCfg.haptics, brightCfg.brightnessHaptics)'), true);
    assert.ok(playerSrc.split('this.brightHaptics.reset()').length - 1 >= 3, 'PlayerPage must reset brightHaptics on pinch/cancel/end');

    assert.equal(liveSrc.includes('this.brightHaptics.begin(this.brightnessVal)'), true);
    assert.equal(liveSrc.includes('this.brightHaptics.update(nextVal, brightCfg.haptics, brightCfg.brightnessHaptics)'), true);
    assert.ok(liveSrc.split('this.brightHaptics.reset()').length - 1 >= 5, 'LivePlayerPage must reset brightHaptics on end/cancel/rotate/disappear/hidden');

    assert.equal(appearSrc.includes(".id('settings_appearance_brightness_haptics_toggle')"), true);
    assert.equal(gestureSrc.includes(".id('settings_gesture_brightness_haptics_toggle')"), true);
    assert.equal(gestureSrc.includes('c.brightnessHaptics = v; }, false'), true, 'Toggling brightnessHaptics in GesturePage must not overwrite gesturePreset');
    assert.equal(regSrc.includes("id: 'sr_brightness_haptics'"), true);
  });
});

// ============================================================================
// Suite 42: AI Summary JSON Repair, Candidate Ranking & Raw-JSON Anti-Leak (#348)
// ============================================================================
describe('Suite 42: AI Summary JSON Repair, Candidate Ranking & Raw-JSON Anti-Leak (#348)', () => {
  it('recovers BOTH chapters and all 5 points from the exact 600-char truncated JSON in #348', () => {
    const exactTicket600 =
      '{"summary":"视频复盘国产算力卡十年发展，对比昇腾950DT与B200的性能和成本差距，指出中芯产能逼近97.3%红线是核心瓶颈，并分析国产算力格局，认为中国AI不会停摆，但仍需经历痛苦爬坡期。","outline":[{"title":"国产算力卡十年三阶段","timestamp":0,"points":[{"timestamp":68,"content":"2016年AI热潮下，寒武纪推出商用深度学习处理器，华为发布昇腾310/910，早期主要面向端侧推理。"},{"timestamp":97,"content":"2019年断供后进入去美重组期，沐曦、燧原等GPU公司成立，但软件难用，大厂机房以测试为主。"},{"timestamp":133,"content":"2023—2024年禁令升级，A800/H800及特供版被限，互联网大厂启动国产迁移，昇腾910B扛起大梁并站稳商业市场。"},{"timestamp":167,"content":"2025—2026年进入商业化深水区，重点转向降低推理成本，寒武纪思元等国产卡开始承接真实线上流量。"}]},{"title":"昇腾950DT与B200实测差距","timestamp":188,"points":[{"timestamp":211,"content":"物理规格差距显著：昇腾950DT单卡峰值算力不到B';

    assert.equal(exactTicket600.length, 600);
    assert.equal(looksLikeAiSummaryJson(exactTicket600), true);

    const parsed = parseAiSummaryPayload(exactTicket600, 'BV1z9kpzXEgH', '国产算力卡复盘', '', 'custom');
    assert.ok(parsed !== null, 'must parse exact #348 truncated JSON');
    assert.equal(looksLikeAiSummaryJson(parsed!.summary), false);
    assert.ok(parsed!.summary.startsWith('视频复盘国产算力卡十年发展'));
    assert.equal(parsed!.outline.length, 2, 'must preserve chapter 2 instead of truncating at lastBrace');
    assert.equal(parsed!.outline[0].title, '国产算力卡十年三阶段');
    assert.equal(parsed!.outline[0].points.length, 4);
    assert.equal(parsed!.outline[0].pointItems![0].timestamp, 68);
    assert.equal(parsed!.outline[1].title, '昇腾950DT与B200实测差距');
    assert.equal(parsed!.outline[1].timestamp, 188);
    assert.equal(parsed!.outline[1].points.length, 1);
    assert.equal(parsed!.outline[1].pointItems![0].timestamp, 211);
  });

  it('disambiguates embedded unescaped quotes across colon, comma, digit, bracket and array elements', () => {
    const c1 = '{"summary":"作者评价"B200": 性能领先5倍","outline":[{"title":"对比","timestamp":0,"points":[{"timestamp":10,"content":"结论"昇腾": 仍需追赶"}]}]}';
    const p1 = parseAiSummaryPayload(c1, 'BV1a', 't', '');
    assert.ok(p1 !== null);
    assert.equal(p1!.summary, '作者评价"B200": 性能领先5倍');
    assert.equal(p1!.outline[0].points[0], '结论"昇腾": 仍需追赶');

    const c2 = '{"summary":"对比"昇腾950DT", "B200"的差距","outline":[{"title":"对比","timestamp":0,"points":["提到"A", "B"两项技术","第二条要点"]}]}';
    const p2 = parseAiSummaryPayload(c2, 'BV1b', 't', '');
    assert.ok(p2 !== null);
    assert.equal(p2!.summary, '对比"昇腾950DT", "B200"的差距');
    assert.deepEqual(p2!.outline[0].points, ['提到"A", "B"两项技术', '第二条要点']);

    const c3 = '{"summary":"提出"降本增效", 2025年实现盈利","outline":[{"title":"商业化","timestamp":0,"points":[{"timestamp":10,"content":"演示数组[1, "a"]与对象{k: "v"}结构"}]}]}';
    const p3 = parseAiSummaryPayload(c3, 'BV1c', 't', '');
    assert.ok(p3 !== null);
    assert.equal(p3!.summary, '提出"降本增效", 2025年实现盈利');
    assert.equal(p3!.outline[0].points[0], '演示数组[1, "a"]与对象{k: "v"}结构');
  });

  it('repairs truncation at first key, decimal/literal, incomplete \\u escape, invalid path escape & missing commas', () => {
    const pFirstKey = parseAiSummaryPayload(
      '{"summary":"总结内容","outline":[{"title":"第一章","timestamp":0,"points":[{"timestamp":10,"content":"要点1"},{"ti',
      'BV1d', 't', ''
    );
    assert.ok(pFirstKey !== null);
    assert.equal(pFirstKey!.outline[0].points.length, 1);

    const pNum = parseAiSummaryPayload(
      '{"summary":"总结内容","outline":[{"title":"第一章","timestamp":0,"points":[{"timestamp":10,"content":"要点1"},{"timestamp":12.',
      'BV1e', 't', ''
    );
    assert.ok(pNum !== null);
    assert.equal(pNum!.outline[0].points.length, 1);

    const pUnicodeCut = parseAiSummaryPayload(
      '{"summary":"总结内容","outline":[{"title":"第一章","timestamp":0,"points":[{"timestamp":10,"content":"要点\\u4e',
      'BV1f', 't', ''
    );
    assert.ok(pUnicodeCut !== null);
    assert.equal(pUnicodeCut!.outline[0].points[0], '要点');

    const pPath = parseAiSummaryPayload(
      '{"summary":"讲解 C:\\\\users\\\\test 目录","outline":[{"title":"路径","timestamp":0,"points":[{"timestamp":10,"content":"打开 C:\\users\\demo 文件夹"}]}]}',
      'BV1g', 't', ''
    );
    assert.ok(pPath !== null);
    assert.equal(pPath!.summary, '讲解 C:\\users\\test 目录');
    assert.equal(pPath!.outline[0].points[0], '打开 C:\\users\\demo 文件夹');
    assert.equal(unescapeLooseJsonStr('C:\\\\users\\\\test\\nline'), 'C:\\users\\test\nline');

    const pMissingComma = parseAiSummaryPayload(
      '{"summary":"核心总结"\n"outline":[{"title":"第一章","timestamp":0,"points":[{"timestamp":10,"content":"要点1"}\n{"timestamp":20,"content":"要点2"}]}]}',
      'BV1h', 't', ''
    );
    assert.ok(pMissingComma !== null);
    assert.equal(pMissingComma!.summary, '核心总结');
    assert.deepEqual(pMissingComma!.outline[0].points, ['要点1', '要点2']);
  });

  it('handles non-standard LLM formats (double-encoded, backslash-escaped, single-quoted, fullwidth, raw array, nested JSON)', () => {
    const doubleTrunc = '"{\\"summary\\":\\"视频复盘\\",\\"outline\\":[{\\"title\\":\\"第一章\\",\\"timestamp\\":0,\\"points\\":[{\\"timestamp\\":10,\\"content\\":\\"要点1\\"}]}';
    assert.equal(looksLikeAiSummaryJson(doubleTrunc), true);
    const pDouble = parseAiSummaryPayload(doubleTrunc, 'BV1i', 't', '');
    assert.ok(pDouble !== null);
    assert.equal(pDouble!.summary, '视频复盘');
    assert.equal(pDouble!.outline.length, 1);

    const escapedRaw = '{\\"summary\\":\\"核心总结\\",\\"outline\\":[{\\"title\\":\\"第一章\\",\\"timestamp\\":0,\\"points\\":[{\\"timestamp\\":10,\\"content\\":\\"要点1\\"}]}]}';
    assert.equal(looksLikeAiSummaryJson(escapedRaw), true);
    const pEsc = parseAiSummaryPayload(escapedRaw, 'BV1j', 't', '');
    assert.ok(pEsc !== null && pEsc!.summary === '核心总结' && pEsc!.outline.length === 1);

    const pyDict = "{'summary': 'It\\'s a great talk', 'outline': [{'title': '第一章', 'timestamp': 0, 'points': [{'timestamp': 10, 'content': '要点1', 'ok': True, 'extra': None}]}]}";
    assert.equal(looksLikeAiSummaryJson(pyDict), true);
    const pPy = parseAiSummaryPayload(pyDict, 'BV1k', 't', '');
    assert.ok(pPy !== null && pPy!.summary === "It's a great talk" && pPy!.outline[0].points[0] === '要点1');

    const fullwidth = '{"summary"："核心总结"，"outline"：[{"title"："第一章"，"timestamp"：0，"points"：[{"timestamp"：10，"content"："要点1"}]}]}';
    assert.equal(looksLikeAiSummaryJson(fullwidth), true);
    const pFw = parseAiSummaryPayload(fullwidth, 'BV1l', 't', '');
    assert.ok(pFw !== null && pFw!.summary === '核心总结' && pFw!.outline[0].points[0] === '要点1');

    const rawArr = '[{"title":"第一章","timestamp":0,"points":[{"timestamp":10,"content":"要点1"}]}]';
    assert.equal(looksLikeAiSummaryJson(rawArr), true);
    const pArr = parseAiSummaryPayload(rawArr, 'BV1m', 't', '');
    assert.ok(pArr !== null && pArr!.outline.length === 1 && pArr!.outline[0].points[0] === '要点1');

    const nested = '{"summary":"{\\"summary\\":\\"真实总结\\",\\"outline\\":[{\\"title\\":\\"第一章\\",\\"timestamp\\":0,\\"points\\":[\\"要点1\\"]}]}"}';
    const pNested = parseAiSummaryPayload(nested, 'BV1n', 't', '');
    assert.ok(pNested !== null);
    assert.equal(pNested!.summary, '真实总结');
    assert.equal(pNested!.outline.length, 1);

    const preamble = '好的，以下是本视频的结构化总结：\n{\n  "summary": "总结内容",\n  "chapters": [{"title": "第一章", "timestamp": 0, "points": ["要点1"]}]\n}';
    assert.equal(looksLikeAiSummaryJson(preamble), true);
    const pPre = parseAiSummaryPayload(preamble, 'BV1o', 't', '');
    assert.ok(pPre !== null && pPre!.summary === '总结内容' && pPre!.outline.length === 1);

    assert.equal(looksLikeAiSummaryJson('视频复盘国产算力卡十年发展，对比昇腾与B200性能差距。'), false);
    assert.equal(looksLikeAiSummaryJson('### 核心结论\n- [01:08] 介绍 API 的 summary 接口与 {x} 示例'), false);
    assert.equal(repairMalformedJson(''), '');
  });

  it('normalizes legacy cached items unconditionally (even with non-empty outline or unrecoverable JSON)', () => {
    const dirtyWithOutline = normalizeAiSummaryItem({
      bvid: 'BV1p',
      title: 't',
      cover: '',
      summary: '{"summary":"干净结论","outline":[{"title":"第一章","timestamp":0,"points":["要点1"]}]}',
      outline: [{ title: '旧章节', timestamp: 0, points: ['旧要点'] }],
      updatedAt: 12345,
      source: 'custom'
    });
    assert.equal(dirtyWithOutline.summary, '干净结论');
    assert.equal(dirtyWithOutline.updatedAt, 12345);

    const brokenEmpty = normalizeAiSummaryItem({
      bvid: 'BV1q',
      title: 't',
      cover: '',
      summary: '{"summary":',
      outline: [],
      updatedAt: 100,
      source: 'custom'
    });
    assert.equal(looksLikeAiSummaryJson(brokenEmpty.summary), false);
    assert.ok(brokenEmpty.summary.includes('格式异常'));

    const badShape = normalizeAiSummaryItem({
      bvid: 'BV1r',
      title: 't',
      cover: '',
      summary: '正常摘要',
      outline: undefined as any,
      updatedAt: 100,
      source: 'official'
    });
    assert.equal(badShape.summary, '正常摘要');
    assert.deepEqual(badShape.outline, []);
  });

  it('parses orphan </think> tags, array content parts, SSE fallback and locks down anti-leak wiring', () => {
    const orphanSplit = splitInlineThinkTags(
      '先整理草稿 {"summary":"草稿"} 结束思考\n</THINK>\n{"summary":"正式总结","outline":[{"title":"第一章","timestamp":0,"points":["要点1"]}]}',
      true
    );
    assert.ok(orphanSplit.reasoning.includes('先整理草稿'));
    assert.ok(orphanSplit.content.startsWith('{"summary":"正式总结"'));

    const streamOrphan = splitInlineThinkTags('内部推理内容</think>最终回答', false);
    assert.equal(streamOrphan.reasoning, '内部推理内容');
    assert.equal(streamOrphan.content, '最终回答');

    const partsRes = extractMessageContentAndReasoning({
      content: [
        { type: 'thinking', thinking: '思考片段' },
        { type: 'text', text: '{"summary":"多模态块总结","outline":[]}' }
      ]
    } as any);
    assert.equal(partsRes.reasoning, '思考片段');
    assert.equal(partsRes.content, '{"summary":"多模态块总结","outline":[]}');

    const sseBody = [
      'data: {"choices":[{"delta":{"reasoning_content":"先想一下"}}]}',
      'data: {"choices":[{"delta":{"content":"```json5\\n{\\"summary\\":\\"SSE兜底总结\\","}}]}',
      'data: {"choices":[{"delta":{"content":"\\"outline\\":[{\\"title\\":\\"章1\\",\\"timestamp\\":0,\\"points\\":[\\"点1\\"]}]}\\n```\\n希望有帮助"},"finish_reason":"stop"}]}',
      'data: [DONE]'
    ].join('\n');
    const ssePass = parseSummaryResponseBody(sseBody, 200);
    assert.equal(ssePass.finishReason, 'stop');
    assert.equal(ssePass.reasoning, '先想一下');
    const sseParsed = parseAiSummaryPayload(ssePass.content, 'BV1s', 't', '');
    assert.ok(sseParsed !== null && sseParsed!.summary === 'SSE兜底总结' && sseParsed!.outline.length === 1);

    const aiClientSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/AiClientApi.ets'), 'utf8');
    const playerPageSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const playerAiTabSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerAiTab.ets'), 'utf8');
    assert.equal(aiClientSrc.includes('if (!looksLikeAiSummaryJson(extracted))'), true, 'extractAnswerFromReasoning fallback must block raw JSON');
    assert.equal(aiClientSrc.includes('decodeRcpResponseUtf8('), true, 'AiClientApi must explicitly decode UTF-8 response bodies');
    assert.equal(aiClientSrc.includes('shouldRetryIncompleteJson'), true, 'generateCustomSummary must retry truncated/broken JSON once');
    assert.equal(playerPageSrc.includes('const safeRes: AiSummaryItem = normalizeAiSummaryItem(res);'), true, 'PlayerPage must normalize aiSummary before state assignment');
    assert.equal(playerAiTabSrc.includes('if (looksLikeAiSummaryJson(this.aiSummaryText))'), true, 'PlayerAiTab must normalize raw JSON regardless of outline length');
  });
});

// ============================================================================
// Suite 43: Player Multi-Video Switch/Back Performance & Resource Reclamation (#350)
// ============================================================================
describe('Suite 43: Player Multi-Video Switch/Back Performance & Resource Reclamation (#350)', () => {
  function makeHistoryEntry(idx: number): PlayerHistoryEntry {
    return {
      bvid: `BV1TEST${String(idx).padStart(5, '0')}`,
      aid: 1000 + idx,
      cid: 2000 + idx,
      title: `Video ${idx}`,
      cover: `https://i0.hdslb.com/bfs/archive/${idx}.jpg`,
      ownerName: `UP_${idx}`,
      ownerMid: 3000 + idx,
      ownerFace: '',
      duration: 180,
      viewCount: 100,
      danmakuCount: 10,
      likeCount: 5,
      pubdate: 1700000000,
      tname: 'test',
      resumeMs: idx * 1000,
      videoWidth: 1920,
      videoHeight: 1080,
      is360: false,
      isBangumi: false,
      seasonId: 0,
      epId: 0,
      playlistIdx: -1,
      activeTab: 'intro',
      wasRootVideo: idx === 0,
      detailSnapshot: {
        bvid: `BV1TEST${String(idx).padStart(5, '0')}`,
        aid: 1000 + idx,
        cid: 2000 + idx,
        title: `Video ${idx}`,
        desc: 'heavy description',
        cover: '',
        ownerName: `UP_${idx}`,
        ownerMid: 3000 + idx,
        ownerFace: '',
        viewCount: 100,
        danmakuCount: 10,
        likeCount: 5,
        coinCount: 1,
        favoriteCount: 2,
        shareCount: 3,
        replyCount: 4,
        duration: 180,
        pubdate: 1700000000,
        tname: 'test',
        pages: []
      },
      relatedSnapshot: [{
        id: `rel_${idx}`,
        bvid: `BV1REL${idx}`,
        aid: 9000 + idx,
        cid: 8000 + idx,
        title: `Rel ${idx}`,
        cover: '',
        ownerName: 'RelUp',
        ownerMid: 1,
        ownerFace: '',
        viewCount: 1,
        danmakuCount: 0,
        likeCount: 0,
        duration: 60,
        pubdate: 0,
        tname: '',
        badgeText: '',
        isLive: false,
        roomId: 0,
        progressSec: 0
      }]
    };
  }

  it('prunes deep videoHistoryStack heavy snapshots while retaining recent top entries and scalar metadata', () => {
    const stack: PlayerHistoryEntry[] = [];
    for (let i = 0; i < 12; i++) {
      stack.push(makeHistoryEntry(i));
    }
    const pruned = pruneVideoHistorySnapshots(stack);
    assert.equal(pruned, 12 - MAX_HEAVY_VIDEO_HISTORY_SNAPSHOTS);
    for (let i = 0; i < 12 - MAX_HEAVY_VIDEO_HISTORY_SNAPSHOTS; i++) {
      assert.equal(stack[i].detailSnapshot, null);
      assert.equal(stack[i].relatedSnapshot.length, 0);
      assert.equal(stack[i].bvid, `BV1TEST${String(i).padStart(5, '0')}`);
      assert.equal(stack[i].resumeMs, i * 1000);
    }
    for (let i = 12 - MAX_HEAVY_VIDEO_HISTORY_SNAPSHOTS; i < 12; i++) {
      assert.notEqual(stack[i].detailSnapshot, null);
      assert.equal(stack[i].relatedSnapshot.length, 1);
    }
    assert.equal(pruneVideoHistorySnapshots(stack), 0);
  });

  it('enforces AVPlayer reset cap for periodic clean rebuild and pool eligibility', () => {
    assert.equal(shouldRebuildAvPlayerAfterResets(0, false, false, 'playing'), false);
    assert.equal(shouldRebuildAvPlayerAfterResets(AVPLAYER_MAX_INPLACE_RESETS - 1, false, false, 'paused'), false);
    assert.equal(shouldRebuildAvPlayerAfterResets(AVPLAYER_MAX_INPLACE_RESETS, false, false, 'paused'), true);
    assert.equal(shouldRebuildAvPlayerAfterResets(0, true, false, 'idle'), true);
    assert.equal(shouldRebuildAvPlayerAfterResets(0, false, true, 'idle'), true);
    assert.equal(shouldRebuildAvPlayerAfterResets(0, false, false, 'error'), true);
    assert.equal(shouldRebuildAvPlayerAfterResets(0, false, false, 'released'), true);

    assert.equal(shouldRecycleAvPlayerToPool(0, false, false), true);
    assert.equal(shouldRecycleAvPlayerToPool(AVPLAYER_MAX_POOL_REUSE_RESETS, false, false), true);
    assert.equal(shouldRecycleAvPlayerToPool(AVPLAYER_MAX_POOL_REUSE_RESETS + 1, false, false), false);
    assert.equal(shouldRecycleAvPlayerToPool(0, true, false), false);
    assert.equal(shouldRecycleAvPlayerToPool(0, false, true), false);
  });

  it('deduplicates AVSession metadata and uses compact thumbnail cover URL', () => {
    assert.equal(isSameMediaMetadata('T1', 'A1', 'https://a/b.jpg', 120000, 'T1', 'A1', 'https://a/b.jpg', 120000), true);
    assert.equal(isSameMediaMetadata('T1', 'A1', 'https://a/b.jpg', 0, 'T1', 'A1', 'https://a/b.jpg', -5), true);
    assert.equal(isSameMediaMetadata('T1', 'A1', 'https://a/b.jpg', 120000, 'T2', 'A1', 'https://a/b.jpg', 120000), false);
    assert.equal(isSameMediaMetadata('T1', 'A1', 'https://a/b.jpg', 120000, 'T1', 'A1', 'https://a/c.jpg', 120000), false);

    assert.equal(resolveAvSessionCoverUrl(''), '');
    const thumb = resolveAvSessionCoverUrl('https://i0.hdslb.com/bfs/archive/abc123.jpg');
    assert.ok(thumb.includes('@480w'), `expected 480w thumbnail for AVSession cover, got ${thumb}`);
  });

  it('deduplicates LazyForEach row keys deterministically and clears both PlayerPanelDataStore and LivePanelDataStore completely', () => {
    assert.deepEqual(deduplicateRowKeys(['k1', 'k2', 'k3']), ['k1', 'k2', 'k3']);
    assert.deepEqual(deduplicateRowKeys(['k1', 'k2', 'k1', 'k1', '']), ['k1', 'k2', 'k1_d1', 'k1_d2', 'row_4']);

    const store = new PlayerPanelDataStore();
    store.syncRelated([makeHistoryEntry(1).relatedSnapshot[0]]);
    store.syncPages([{ cid: 11, page: 1, part: 'P1', duration: 60 }]);
    store.syncSeasonEpisodes([{ bvid: 'BV1A', cid: 11, title: 'E1', cover: 'https://x/1.jpg', duration: 60 }]);
    assert.equal(store.related.length, 1);
    assert.equal(store.pages.length, 1);
    assert.equal(store.seasonHasCover, true);
    store.clear();
    assert.equal(store.related.length, 0);
    assert.equal(store.pages.length, 0);
    assert.equal(store.seasonEpisodes.length, 0);
    assert.equal(store.seasonHasCover, false);

    const liveStore = new LivePanelDataStore();
    liveStore.syncLiveDanmakus([{ id: '1', uid: 1, uname: 'u', text: 'hi', color: '#fff', ts: 1 } as any]);
    liveStore.syncLiveSuperChats([{ id: 'sc1', uid: 1, uname: 'u', face: '', message: 'sc', price: 30, bgColor: '#000', headColor: '#000', startTs: 1, endTs: 99 } as any]);
    assert.equal(liveStore.liveDanmakus.length, 1);
    assert.equal(liveStore.liveSuperChats.length, 1);
    liveStore.clear();
    assert.equal(liveStore.liveDanmakus.length, 0);
    assert.equal(liveStore.liveSuperChats.length, 0);
  });

  it('aborts chunked danmaku decode cleanly when stale and keeps proxy/player/sibling teardown invariants', async () => {
    const emptyRes = await decodeDanmakuSegmentChunked(new ArrayBuffer(0));
    assert.deepEqual(emptyRes, []);
    const abortedRes = await decodeDanmakuSegmentChunked(new Uint8Array([0x0a, 0x02, 0x08, 0x01]).buffer, () => true);
    assert.deepEqual(abortedRes, []);

    const dashSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/player/DashMpdBuilder.ets'), 'utf8');
    assert.equal(dashSrc.includes('cancelSession(sid: number)'), true, 'LocalMpdServer must expose cancelSession');
    assert.equal(dashSrc.includes('releaseIdleResources(): void'), true, 'LocalMpdServer must expose releaseIdleResources');
    assert.equal(dashSrc.includes("conn.off('message')"), true, 'LocalMpdServer must detach TCPSocketConnection listeners');

    const avSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/player/AvPlayerController.ets'), 'utf8');
    assert.equal(avSrc.includes('this.detachCallbacks();'), true, 'AvPlayerController.release must detach callbacks');
    assert.equal(avSrc.includes('LocalMpdServer.shared().releaseIdleResources();'), true, 'AvPlayerController.release must trim idle proxy resources');

    const dmSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/danmaku/DanmakuProto.ets'), 'utf8');
    assert.equal(dmSrc.includes('new taskpool.Task('), false, 'DanmakuProto must not flood TaskPool/SharedHeap on repeated switches');
    assert.equal(dmSrc.includes('decodeDanmakuSegmentChunked('), true, 'DanmakuProto must use time-sliced chunked decode');

    const introSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerIntroTab.ets'), 'utf8');
    assert.equal(introSrc.includes('if (PrefsStore.settings().showRelatedVideos) {\r\n        LazyForEach(this.relatedSource') ||
      introSrc.includes('if (PrefsStore.settings().showRelatedVideos) {\n        LazyForEach(this.relatedSource'), true,
      'PlayerIntroTab must keep related LazyForEach mounted across video switches to preserve @Reusable pool');

    const pipSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/InAppPip.ets'), 'utf8');
    assert.equal(pipSrc.includes('this.avCtrl.abortCurrentLoad();'), true, 'InAppPip.applySwitchedPayload must abort prior DASH load on episode switch');

    const liveSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');
    assert.equal(liveSrc.includes('this.livePanelData.clear();'), true, 'LivePlayerPage.teardownLiveResources must clear LivePanelDataStore');
  });
});

function makeDynamicFeedItem(overrides: Record<string, any> = {}): any {
  return {
    id: 'dyn_1',
    type: 'DYNAMIC_TYPE_DRAW',
    authorMid: 1001,
    authorName: '测试UP',
    authorFace: '',
    pubTime: '刚刚',
    pubAction: '发布了动态',
    text: '普通图文动态',
    images: [],
    videoBvid: '',
    videoAid: 0,
    videoTitle: '',
    videoCover: '',
    videoDurationText: '',
    videoPlayText: '',
    likeCount: 0,
    commentCount: 0,
    forwardCount: 0,
    isLiked: false,
    commentOid: '',
    commentType: 17,
    origAuthorName: '',
    origText: '',
    origVideoBvid: '',
    origVideoTitle: '',
    origVideoCover: '',
    isGoods: false,
    isChargeOnly: false,
    liveRoomId: 0,
    liveTitle: '',
    liveCover: '',
    liveArea: '',
    liveStatus: 0,
    ...overrides
  };
}

// ============================================================================
// Suite 44: Dynamic Feed Live Notification Filter & Pagination Invariants (#363)
// ============================================================================
describe('Suite 44: Dynamic Feed Live Notification Filter (blockDynLive) & Pagination Invariants (#363)', () => {
  it('classifies live notification dynamics precisely without false-blocking forwards or live reserves', () => {
    const liveRcmd = makeDynamicFeedItem({
      id: 'd_rcmd',
      type: 'DYNAMIC_TYPE_LIVE_RCMD',
      pubAction: '直播了',
      liveRoomId: 223344,
      liveTitle: '晚间直播开始啦'
    });
    const liveRcmdZeroRoom = makeDynamicFeedItem({
      id: 'd_rcmd0',
      type: 'DYNAMIC_TYPE_LIVE_RCMD',
      liveRoomId: 0
    });
    const liveCard = makeDynamicFeedItem({
      id: 'd_live',
      type: 'DYNAMIC_TYPE_LIVE',
      liveRoomId: 556677
    });
    const unknownWithRoom = makeDynamicFeedItem({
      id: 'd_room',
      type: '',
      liveRoomId: 778899
    });
    const forwardOfLive = makeDynamicFeedItem({
      id: 'd_fwd_live',
      type: 'DYNAMIC_TYPE_FORWARD',
      text: '大家快来看今晚联动！',
      liveRoomId: 0,
      origAuthorName: '联动好友',
      origItem: liveRcmd
    });
    const liveReservePost = makeDynamicFeedItem({
      id: 'd_reserve',
      type: 'DYNAMIC_TYPE_WORD',
      text: '明晚八点直播预告',
      liveRoomId: 0,
      reserve: {
        rid: 99,
        title: '直播预约：明晚八点开播',
        desc1: '明天 20:00',
        desc1Style: 0,
        desc2: '',
        desc2Visible: false,
        desc3: '',
        desc3JumpUrl: '',
        reserveTotal: 100,
        state: 0,
        stype: 2,
        upMid: 1001,
        jumpUrl: '',
        hasButton: true,
        btnType: 2,
        btnStatus: 1,
        btnCheckText: '已预约',
        btnUncheckText: '预约',
        btnToast: '',
        btnDisable: false,
        btnJumpText: '',
        btnJumpUrl: '',
        dynId: 'd_reserve',
        fetchedAt: 0
      }
    });
    const normalVideo = makeDynamicFeedItem({
      id: 'd_av',
      type: 'DYNAMIC_TYPE_AV',
      videoBvid: 'BV1xx411c7mD'
    });

    assert.equal(isLiveNotificationDynamic(liveRcmd), true);
    assert.equal(isLiveNotificationDynamic(liveRcmdZeroRoom), true);
    assert.equal(isLiveNotificationDynamic(liveCard), true);
    assert.equal(isLiveNotificationDynamic(unknownWithRoom), true);
    assert.equal(isLiveNotificationDynamic(forwardOfLive), false);
    assert.equal(isLiveNotificationDynamic(liveReservePost), false);
    assert.equal(isLiveNotificationDynamic(normalVideo), false);
  });

  it('keeps live notifications by default and filters them (including whitelisted UPs) when blockDynLive is enabled', () => {
    const origSettingsFn = PrefsStore.settings;
    const origBlockedMidsFn = PrefsStore.loadBlockedMids;
    try {
      const baseCfg = defaultAppSettings();
      assert.equal(baseCfg.blockDynLive, false, 'blockDynLive must default to false to preserve existing UX');
      baseCfg.homeFilter.whitelistUps = [{ mid: 2002, name: '白名单主播' }];
      PrefsStore.loadBlockedMids = () => [];

      const feed = [
        makeDynamicFeedItem({ id: 'live_rcmd_1', type: 'DYNAMIC_TYPE_LIVE_RCMD', authorMid: 1001, liveRoomId: 10001 }),
        makeDynamicFeedItem({ id: 'live_wl_2', type: 'DYNAMIC_TYPE_LIVE_RCMD', authorMid: 2002, liveRoomId: 10002 }),
        makeDynamicFeedItem({ id: 'live_card_3', type: 'DYNAMIC_TYPE_LIVE', authorMid: 1003, liveRoomId: 10003 }),
        makeDynamicFeedItem({
          id: 'fwd_live_4',
          type: 'DYNAMIC_TYPE_FORWARD',
          authorMid: 1004,
          text: '围观直播',
          origItem: makeDynamicFeedItem({ id: 'orig_l', type: 'DYNAMIC_TYPE_LIVE_RCMD', liveRoomId: 10004 })
        }),
        makeDynamicFeedItem({ id: 'video_5', type: 'DYNAMIC_TYPE_AV', authorMid: 1005, videoBvid: 'BV1test' }),
        makeDynamicFeedItem({ id: 'draw_6', type: 'DYNAMIC_TYPE_DRAW', authorMid: 1006, text: '今天天气不错' })
      ];

      PrefsStore.settings = () => baseCfg;
      const keepAll = HomeFilterEngine.filterDynamics(feed, false);
      assert.deepEqual(
        keepAll.map((d: any) => d.id),
        ['live_rcmd_1', 'live_wl_2', 'live_card_3', 'fwd_live_4', 'video_5', 'draw_6']
      );

      const hideLiveCfg = { ...baseCfg, blockDynLive: true };
      PrefsStore.settings = () => hideLiveCfg;
      const filtered = HomeFilterEngine.filterDynamics(feed, false);
      assert.deepEqual(
        filtered.map((d: any) => d.id),
        ['fwd_live_4', 'video_5', 'draw_6']
      );

      const hideLiveAndVideoCfg = { ...baseCfg, blockDynLive: true, blockDynVideo: true };
      PrefsStore.settings = () => hideLiveAndVideoCfg;
      const filteredBoth = HomeFilterEngine.filterDynamics(feed, false);
      assert.deepEqual(
        filteredBoth.map((d: any) => d.id),
        ['fwd_live_4', 'draw_6']
      );
    } finally {
      PrefsStore.settings = origSettingsFn;
      PrefsStore.loadBlockedMids = origBlockedMidsFn;
    }
  });

  it('preserves pagination offset, hasMore, and monotonic pageNum across mixed, full-filtered, and loop-guarded pages', async () => {
    const keepItem = makeDynamicFeedItem({ id: 'keep_1', type: 'DYNAMIC_TYPE_DRAW' });

    const mixed = await collectFilteredDynamicPages('', 1, 3, async (off: string, pg: number) => {
      assert.equal(off, '');
      assert.equal(pg, 1);
      return { items: [keepItem], rawCount: 10, offset: 'off_p1', hasMore: true, error: '', noData: false };
    });
    assert.equal(mixed.items.length, 1);
    assert.equal(mixed.offset, 'off_p1');
    assert.equal(mixed.hasMore, true);
    assert.equal(mixed.pageNum, 1);
    assert.equal(mixed.attempts, 1);
    assert.equal(mixed.filteredAll, false);

    const seenReqs: Array<[string, number]> = [];
    const advanced = await collectFilteredDynamicPages('', 1, 3, async (off: string, pg: number) => {
      seenReqs.push([off, pg]);
      if (pg === 1) {
        return { items: [], rawCount: 12, offset: 'off_p1', hasMore: true, error: '', noData: false };
      }
      return { items: [keepItem], rawCount: 12, offset: 'off_p2', hasMore: true, error: '', noData: false };
    });
    assert.deepEqual(seenReqs, [['', 1], ['off_p1', 2]]);
    assert.equal(advanced.items.length, 1);
    assert.equal(advanced.offset, 'off_p2');
    assert.equal(advanced.hasMore, true);
    assert.equal(advanced.pageNum, 2);
    assert.equal(advanced.rawCount, 24);
    assert.equal(advanced.attempts, 2);
    assert.equal(advanced.filteredAll, false);

    const allFiltered = await collectFilteredDynamicPages('off_p2', 3, 3, async (_off: string, pg: number) => {
      return { items: [], rawCount: 8, offset: 'off_p' + String(pg), hasMore: true, error: '', noData: false };
    });
    assert.equal(allFiltered.items.length, 0);
    assert.equal(allFiltered.offset, 'off_p5');
    assert.equal(allFiltered.hasMore, true);
    assert.equal(allFiltered.pageNum, 5);
    assert.equal(allFiltered.rawCount, 24);
    assert.equal(allFiltered.attempts, 3);
    assert.equal(allFiltered.filteredAll, true);

    const stagnant = await collectFilteredDynamicPages('same_off', 2, 3, async () => {
      return { items: [], rawCount: 5, offset: 'same_off', hasMore: true, error: '', noData: false };
    });
    assert.equal(stagnant.attempts, 1);
    assert.equal(stagnant.filteredAll, true);

    const failed = await collectFilteredDynamicPages('off_p1', 2, 3, async () => {
      return { items: [], rawCount: 0, offset: '', hasMore: false, error: '网络异常', noData: false };
    });
    assert.equal(failed.error, '网络异常');
    assert.equal(failed.filteredAll, false);
    assert.equal(failed.attempts, 1);
  });

  it('routes blockDynLive strictly to filter domain, changes filter signature, round-trips backup, and wires UI/search/QA contracts', () => {
    const def = defaultAppSettings();
    const toggled = { ...def, blockDynLive: true };

    assert.equal(classifyPrefsFieldDomain('blockDynLive'), 'filter');
    const diff = computeChangedPrefsDomains(def, toggled);
    assert.deepEqual(diff, {
      appearance: false,
      danmaku: false,
      playback: false,
      filter: true,
      general: false,
      upRemarks: false,
      any: true
    });

    assert.notEqual(
      computeDynamicFilterSignature(def),
      computeDynamicFilterSignature(toggled),
      'toggling blockDynLive must change DynamicTabPage filter signature to invalidate feedCache and reload'
    );

    const exported = buildFilterRulesBundleJson(toggled, []);
    const restored = defaultAppSettings();
    const importRes = applyImportedFilterRulesToSettings(exported, restored);
    assert.equal(importRes.ok, true);
    assert.equal(restored.blockDynLive, true);

    for (const q of ['直播通知', '隐藏直播通知', '关闭直播通知', '动态 直播']) {
      const hits = SETTINGS_SEARCH_INDEX.filter(
        it => matchSettingsSearchRank(it, q, false, false) > 0
      );
      assert.ok(
        hits.some(it => it.route === 'settings_dyn_comment' && it.anchorId === 'dyn_filter'),
        `Settings search query "${q}" must hit settings_dyn_comment#dyn_filter`
      );
    }

    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    const settingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDynCommentPage.ets'), 'utf8');
    const dynTabSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicTabPage.ets'), 'utf8');
    const dynApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliDynamicApi.ets'), 'utf8');

    assert.equal(prefsSrc.includes('blockDynLive: boolean'), true);
    assert.equal(prefsSrc.includes('blockDynLive: false'), true);
    assert.equal(prefsSrc.includes("mergeBool('blockDynLive', def.blockDynLive)"), true);
    assert.equal(prefsSrc.includes('AppStorage.setOrCreate(StorageKeys.BLOCK_DYN_LIVE, cfg.blockDynLive)'), true);

    assert.equal(settingsSrc.includes("id('settings_block_dyn_live_toggle')"), true);
    assert.equal(settingsSrc.includes('c.blockDynLive = v'), true);

    assert.equal(dynTabSrc.includes('computeDynamicFilterSignature(cfg)'), true);
    assert.equal(dynTabSrc.includes('page.filteredAll === true'), true);
    assert.equal(dynTabSrc.includes('this.dynShowUpBar && this.selectedUpIdx === 0 && this.liveUps.length > 0'), true);
    assert.equal(dynApiSrc.includes('collectFilteredDynamicPages('), true);
  });
});

// ============================================================================
// Suite 45: Reactive Chip Selector Unification & Multi-Param @Builder Elimination (#365)
// ============================================================================
describe('Suite 45: Dock Custom Visual/Interaction Chips Reactivity, Unification & Default Reset (#365)', () => {
  it('normalizes dockWidth cleanly and checks default state across all 5 visual/interaction tweak fields', () => {
    assert.equal(DOCK_WIDTH_DEFAULT, 'auto');
    assert.equal(normalizeDockWidth('auto'), 'auto');
    assert.equal(normalizeDockWidth('standard'), 'standard');
    assert.equal(normalizeDockWidth('compact'), 'compact');
    assert.equal(normalizeDockWidth('mini'), 'mini');
    assert.equal(normalizeDockWidth(''), 'auto');
    assert.equal(normalizeDockWidth('invalid_width'), 'auto');

    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, DOCK_WIDTH_DEFAULT, DOCK_ALIGN_DEFAULT, false, false),
      true
    );
    assert.equal(isDockStyleTweaksDefault('unknown', 'unknown', 'unknown', false, false), true);

    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_ICON_ONLY, DOCK_WIDTH_DEFAULT, DOCK_ALIGN_DEFAULT, false, false),
      false
    );
    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, 'standard', DOCK_ALIGN_DEFAULT, false, false),
      false
    );
    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, 'compact', DOCK_ALIGN_DEFAULT, false, false),
      false
    );
    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, 'mini', DOCK_ALIGN_DEFAULT, false, false),
      false
    );
    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, DOCK_WIDTH_DEFAULT, 'right', false, false),
      false
    );
    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, DOCK_WIDTH_DEFAULT, 'left', false, false),
      false
    );
    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, DOCK_WIDTH_DEFAULT, 'split', false, false),
      false
    );
    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, DOCK_WIDTH_DEFAULT, DOCK_ALIGN_DEFAULT, true, false),
      false
    );
    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, DOCK_WIDTH_DEFAULT, DOCK_ALIGN_DEFAULT, false, true),
      false
    );
  });

  it('routes all 5 dock visual/interaction tweak fields strictly to general prefs domain', () => {
    const fields = ['dockLabelMode', 'dockWidth', 'dockBarAlign', 'dockAutoHide', 'dockCustomSmartGrip'];
    for (const f of fields) {
      assert.equal(classifyPrefsFieldDomain(f), 'general', `${f} must stay in general domain`);
    }
    const base = defaultAppSettings();
    const tweaked = {
      ...base,
      dockLabelMode: DOCK_LABEL_MODE_ICON_ONLY,
      dockWidth: 'compact',
      dockBarAlign: 'right',
      dockAutoHide: true,
      dockCustomSmartGrip: true
    };
    const diff = computeChangedPrefsDomains(base, tweaked);
    assert.equal(diff.general, true);
    assert.equal(diff.appearance, false);
    assert.equal(diff.playback, false);
    assert.equal(diff.danmaku, false);
    assert.equal(diff.filter, false);
  });

  it('eliminates pass-by-value @Builder freezes across DockCustom, PlayerLayout, ShellTopBar, and PlayerPanelHeader', () => {
    const dockPageSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDockCustomPage.ets'),
      'utf8'
    );
    const layoutPageSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPlayerLayoutPage.ets'),
      'utf8'
    );
    const widgetsSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsWidgets.ets'),
      'utf8'
    );
    const prefsSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'),
      'utf8'
    );
    const shellTopSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'entry/src/main/ets/feature/shell/ShellTopBar.ets'),
      'utf8'
    );
    const panelHeaderSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPanelHeader.ets'),
      'utf8'
    );

    assert.equal(dockPageSrc.includes('chipSelectorRow('), false);
    assert.equal(dockPageSrc.includes("idPrefix: 'dock_chip_lblmode'"), true);
    assert.equal(dockPageSrc.includes("idPrefix: 'dock_chip_dockw'"), true);
    assert.equal(dockPageSrc.includes("idPrefix: 'dock_chip_align'"), true);
    assert.equal(dockPageSrc.includes(".id('dock_style_reset_btn')"), true);
    assert.equal(dockPageSrc.includes(".id('dock_custom_reset_btn')"), true);
    assert.equal(dockPageSrc.includes(".id('dock_custom_master_card')"), true);
    assert.equal(dockPageSrc.includes('resetStyleTweaksToDefault()'), true);

    // Unified PlayerLayoutChipRow -> SettingsChipSelectorRow (eliminates duplicate component & unstable ForEach key)
    assert.equal(layoutPageSrc.includes('struct PlayerLayoutChipRow'), false);
    assert.equal(layoutPageSrc.includes('SettingsChipSelectorRow({'), true);

    assert.equal(widgetsSrc.includes('export struct SettingsChipSelectorRow'), true);
    assert.equal(widgetsSrc.includes('@Prop selectedId: string'), true);
    assert.equal(widgetsSrc.includes('@Prop subtitle: string'), true);
    assert.equal(widgetsSrc.includes('if (this.selectedId === opt.id)'), true);
    assert.equal(widgetsSrc.includes('.animation(Motion.flagshipSnappy('), true);

    assert.equal(prefsSrc.includes("normalizeDockWidth(mergeStr('dockWidth', def.dockWidth))"), true);
    assert.equal(prefsSrc.includes('normalizeDockWidth(next.dockWidth)'), true);

    // Sibling multi-param @Builder reactivity fixes
    assert.equal(shellTopSrc.includes('customTopBarActions(items: string[]'), false);
    assert.equal(shellTopSrc.includes('customTopBarActions(tabTag: number)'), true);
    assert.equal(panelHeaderSrc.includes('downloadAndDanmakuChips(showDanmakuLabel: boolean)'), false);
    assert.equal(panelHeaderSrc.includes('private downloadAndDanmakuChips()'), true);
  });
});

// ============================================================================
// Suite 46: Slide-Up Speed Lock Single-Feedback Invariant, Hint Modes & Top-Bar Avoidance (#370)
// ============================================================================
describe('Suite 46: Slide-Up Speed Lock Single-Feedback Invariant, Hint Modes & Top-Bar Avoidance (#370)', () => {
  it('migrates legacy speedLockPillAutoHide cleanly and normalizes all 3 SpeedLockHintMode values', () => {
    assert.equal(normalizeSpeedLockHintMode(undefined, false), 'pill_keep');
    assert.equal(normalizeSpeedLockHintMode(undefined, true), 'pill_auto_hide');
    assert.equal(normalizeSpeedLockHintMode('', false), 'pill_keep');
    assert.equal(normalizeSpeedLockHintMode('', true), 'pill_auto_hide');
    assert.equal(normalizeSpeedLockHintMode('invalid_mode', true), 'pill_auto_hide');
    assert.equal(normalizeSpeedLockHintMode('pill_keep', true), 'pill_keep');
    assert.equal(normalizeSpeedLockHintMode('pill_auto_hide', false), 'pill_auto_hide');
    assert.equal(normalizeSpeedLockHintMode('toast_only', false), 'toast_only');
    assert.equal(normalizeSpeedLockHintMode('toast_only', true), 'toast_only');
    assert.equal(SPEED_LOCK_PILL_AUTO_HIDE_MS, 900);
  });

  it('strictly enforces single-feedback mutual exclusion across every mode, gesture state, and edge case', () => {
    const modes: SpeedLockHintMode[] = ['pill_keep', 'pill_auto_hide', 'toast_only'];
    const bools: boolean[] = [false, true];
    for (const hintMode of modes) {
      for (const swipeUnlockMode of bools) {
        for (const unlockArmed of bools) {
          for (const lockArmed of bools) {
            for (const wasLocked of bools) {
              for (const speedChangedDuringHold of bools) {
                const outcome = playerResolveLongPressEndOutcome({
                  swipeUnlockMode,
                  unlockArmed,
                  lockArmed,
                  slideUpLockEnabled: true,
                  playbackSpeed: 2.0,
                  speedBeforeBoost: 1.0,
                  hintMode,
                  wasLocked,
                  speedChangedDuringHold
                });
                assert.equal(
                  outcome.showSpeedLockPill && outcome.toastMessage !== '',
                  false,
                  `Duplicate feedback detected for mode=${hintMode} swipeUnlock=${swipeUnlockMode} unlock=${unlockArmed} lock=${lockArmed}`
                );
              }
            }
          }
        }
      }
    }

    const pillKeep = playerResolveLongPressEndOutcome({
      swipeUnlockMode: false, unlockArmed: false, lockArmed: true, slideUpLockEnabled: true,
      playbackSpeed: 2.0, speedBeforeBoost: 1.0, hintMode: 'pill_keep'
    });
    assert.equal(pillKeep.action, 'lock');
    assert.equal(pillKeep.showSpeedLockPill, true);
    assert.equal(pillKeep.pillAutoHide, false);
    assert.equal(pillKeep.toastMessage, '');

    const pillAuto = playerResolveLongPressEndOutcome({
      swipeUnlockMode: false, unlockArmed: false, lockArmed: true, slideUpLockEnabled: true,
      playbackSpeed: 2.0, speedBeforeBoost: 1.0, hintMode: 'pill_auto_hide'
    });
    assert.equal(pillAuto.action, 'lock');
    assert.equal(pillAuto.showSpeedLockPill, true);
    assert.equal(pillAuto.pillAutoHide, true);
    assert.equal(pillAuto.toastMessage, '');

    const toastOnly = playerResolveLongPressEndOutcome({
      swipeUnlockMode: false, unlockArmed: false, lockArmed: true, slideUpLockEnabled: true,
      playbackSpeed: 2.0, speedBeforeBoost: 1.0, hintMode: 'toast_only'
    });
    assert.equal(toastOnly.action, 'lock');
    assert.equal(toastOnly.keepSpeedLocked, true);
    assert.equal(toastOnly.showSpeedLockPill, false);
    assert.equal(toastOnly.pillAutoHide, false);
    assert.equal(toastOnly.toastMessage, '已锁定 2x 倍速');

    const keepChanged = playerResolveLongPressEndOutcome({
      swipeUnlockMode: true, unlockArmed: false, lockArmed: false, slideUpLockEnabled: true,
      playbackSpeed: 3.0, speedBeforeBoost: 1.0, hintMode: 'toast_only', wasLocked: true, speedChangedDuringHold: true
    });
    assert.equal(keepChanged.action, 'keep_locked');
    assert.equal(keepChanged.showSpeedLockPill, false);
    assert.equal(keepChanged.toastMessage, '已锁定 3x 倍速');

    const keepSame = playerResolveLongPressEndOutcome({
      swipeUnlockMode: true, unlockArmed: false, lockArmed: false, slideUpLockEnabled: true,
      playbackSpeed: 2.0, speedBeforeBoost: 1.0, hintMode: 'toast_only', wasLocked: true, speedChangedDuringHold: false
    });
    assert.equal(keepSame.action, 'keep_locked');
    assert.equal(keepSame.showSpeedLockPill, false);
    assert.equal(keepSame.toastMessage, '');

    const restoreFromLocked = playerResolveLongPressEndOutcome({
      swipeUnlockMode: false, unlockArmed: false, lockArmed: false, slideUpLockEnabled: true,
      playbackSpeed: 2.0, speedBeforeBoost: 1.25, hintMode: 'toast_only', wasLocked: true
    });
    assert.equal(restoreFromLocked.action, 'restore');
    assert.equal(restoreFromLocked.showSpeedLockPill, false);
    assert.equal(restoreFromLocked.toastMessage, '已恢复 1.25x 倍速');

    const restoreNormalBoost = playerResolveLongPressEndOutcome({
      swipeUnlockMode: false, unlockArmed: false, lockArmed: false, slideUpLockEnabled: true,
      playbackSpeed: 2.0, speedBeforeBoost: 1.0, hintMode: 'toast_only', wasLocked: false
    });
    assert.equal(restoreNormalBoost.action, 'restore');
    assert.equal(restoreNormalBoost.toastMessage, '');
  });

  it('controls PlayerGestureHudModel pill visibility across all 3 modes and hides cleanly without unlocking', () => {
    const hud = new PlayerGestureHudModel();
    hud.speedLockedBySlide = true;
    hud.speedLockPillVisible = true;
    assert.equal(hud.isSpeedLockedPillShowing(false, 'pill_keep'), true);
    assert.equal(hud.isSpeedLockedPillShowing(true, 'pill_auto_hide'), true);
    assert.equal(hud.isSpeedLockedPillShowing(false, 'toast_only'), false);
    assert.equal(hud.isSpeedLockedPillShowing(true, 'toast_only'), false);

    hud.hideSpeedLockPillOnly();
    assert.equal(hud.speedLockedBySlide, true);
    assert.equal(hud.speedLockPillVisible, false);
    assert.equal(hud.isSpeedLockedPillShowing(true, 'pill_auto_hide'), false);
    assert.equal(hud.isSpeedLockedPillShowing(false, 'pill_keep'), true);
    hud.disposeTimers();
  });

  it('avoids top-bar title overlap in fullscreen/wide-split while preserving portrait half-screen alignment', () => {
    assert.equal(geoSpeedHudTopPad(true, true, true, true, 42, 0, true), 90);
    assert.equal(geoSpeedHudTopPad(true, true, true, true, 42, 0, false), 90);
    assert.equal(geoSpeedHudTopPad(true, true, false, false, 38, 34, true), 80);
    assert.equal(geoSpeedHudTopPad(true, false, false, false, 4, 0, true), 8);
    assert.equal(geoSpeedHudTopPad(false, true, true, true, 42, 0, true), 42);
    assert.equal(geoSpeedHudTopPad(false, true, true, false, 48, 44, true), 52);

    assert.equal(geoZoomResetPillTopY(true, true, true, true, 42, 0), 134);
    assert.equal(geoZoomResetPillTopY(true, false, true, true, 42, 0), 94);
    assert.equal(geoZoomResetPillTopY(false, true, true, true, 42, 0), 52);
    assert.equal(geoZoomResetPillTopY(false, false, true, true, 42, 0), 8);
  });

  it('isolates speedLockHintMode in playback domain, exposes search keywords, and guards Player/Story/Settings contracts', () => {
    const def = defaultAppSettings();
    assert.equal(def.speedLockHintMode, 'pill_keep');
    assert.equal(def.speedLockPillAutoHide, false);
    assert.equal(classifyPrefsFieldDomain('speedLockHintMode'), 'playback');

    const modified = { ...def, speedLockHintMode: 'toast_only' };
    const diff = computeChangedPrefsDomains(def, modified);
    assert.equal(diff.playback, true);
    assert.equal(diff.appearance, false);
    assert.equal(diff.danmaku, false);
    assert.equal(diff.filter, false);
    assert.equal(diff.general, false);

    const hits = SETTINGS_SEARCH_INDEX.filter(
      it => matchSettingsSearchRank(it, '倍速锁定 关闭顶部框 仅底部轻提示', false, false) > 0
    );
    assert.ok(hits.some(it => it.route === 'settings_gesture' && it.anchorId === 'long_zoom'));

    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const playerOverlaySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerGestureOverlay.ets'), 'utf8');
    const storyOverlaySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryGestureOverlay.ets'), 'utf8');
    const gestureSettingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsGesturePage.ets'), 'utf8');

    assert.equal(playerSrc.includes("Toast.ok('已锁定"), false);
    assert.equal(storySrc.includes("Toast.ok('已锁定"), false);
    assert.equal(playerSrc.includes('outcome.showSpeedLockPill') && playerSrc.includes('SPEED_LOCK_PILL_AUTO_HIDE_MS'), true);
    assert.equal(storySrc.includes('outcome.showSpeedLockPill') && storySrc.includes('SPEED_LOCK_PILL_AUTO_HIDE_MS'), true);
    assert.equal(playerOverlaySrc.includes(".id('player_speed_locked_pill')"), true);
    assert.equal(storyOverlaySrc.includes(".id('story_speed_locked_pill')"), true);
    assert.equal(gestureSettingsSrc.includes(".id('settings_gesture_speed_lock_hint_row')"), true);
    assert.equal(gestureSettingsSrc.includes(".id('settings_gesture_speed_lock_hint_sheet')"), true);
  });
});

// ============================================================================
// Suite 47: Player Comment Immersive Glass Hide/Show Stability (#416)
// ============================================================================
describe('Suite 47: Player Comment Immersive Glass Hide/Show Stability (#416)', () => {
  it('computes monotonic theme-stable floating glass tint alpha for light and dark themes', () => {
    const light60 = stableFloatingGlassTintAlpha(false, 60, false);
    const light80 = stableFloatingGlassTintAlpha(false, 80, false);
    const light100 = stableFloatingGlassTintAlpha(false, 100, false);
    assert.ok(light60 > light80 && light80 > light100, 'light stable tint thins smoothly as strength increases');
    assert.ok(light100 >= 0x26, 'even at 100% strength keeps minimal light backing for dark text');
    assert.ok(stableFloatingGlassTintAlpha(false, 80, true) > light80, 'soft quality boosts light backing');
    assert.ok(stableFloatingGlassTintAlpha(false, 40, true) <= 0x6E, 'light backing caps cleanly');
    assert.equal(stableFloatingGlassTintAlpha(true, 80, false), darkFloatingGlassTintAlpha(80, false));
  });

  it('transitions comment floating header visibility with hysteresis, bounce cooldown, and immediate top reset', () => {
    const st = createCommentHeaderScrollState();
    assert.equal(st.hidden, false);

    assert.equal(stepCommentHeaderScroll(st, COMMENT_HEADER_HIDE_FROM_TOP_VP - 2, 30, 1000), false);
    assert.equal(st.hidden, false);

    assert.equal(stepCommentHeaderScroll(st, 120, COMMENT_HEADER_HIDE_ACCUM_VP, 1100), true);
    assert.equal(st.hidden, true);
    assert.equal(st.downAccum, 0);
    assert.equal(st.upAccum, 0);

    assert.equal(stepCommentHeaderScroll(st, 120, -(COMMENT_HEADER_SHOW_ACCUM_VP + 8), 1100 + COMMENT_HEADER_TOGGLE_COOLDOWN_MS - 40), false);
    assert.equal(st.hidden, true);

    assert.equal(stepCommentHeaderScroll(st, 120, -COMMENT_HEADER_SHOW_ACCUM_VP, 1100 + COMMENT_HEADER_TOGGLE_COOLDOWN_MS + 10), true);
    assert.equal(st.hidden, false);

    assert.equal(stepCommentHeaderScroll(st, 200, COMMENT_HEADER_HIDE_ACCUM_VP, 2000), true);
    assert.equal(st.hidden, true);
    assert.equal(stepCommentHeaderScroll(st, COMMENT_HEADER_TOP_RESET_VP, -2, 2050), true);
    assert.equal(st.hidden, false);

    assert.equal(stepCommentHeaderScroll(st, 200, COMMENT_HEADER_HIDE_ACCUM_VP, 2500), true);
    assert.equal(stepCommentHeaderScroll(st, 180, -10, 2800), false);
    assert.equal(st.upAccum, 10);
    clearCommentHeaderScrollAccum(st);
    assert.equal(st.upAccum, 0);
    assert.equal(st.hidden, true);

    assert.equal(resetCommentHeaderScrollState(st), true);
    assert.equal(st.hidden, false);
    assert.equal(resetCommentHeaderScrollState(st), false);
  });

  it('guards against Navigation.hideTitleBar cross-video-stage slide and colorInvert flicker in PlayerPage & PlayerPanelHeader', () => {
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const headerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPanelHeader.ets'), 'utf8');
    const matSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/Mat.ets'), 'utf8');

    assert.equal(playerSrc.includes('hideTitleBar(this.isPlayerPanelHeaderHidden()'), false,
      'PlayerPage must not use Navigation.hideTitleBar(_, true) which slides glass capsules into the black video stage');
    assert.equal(playerSrc.includes('panelNavStack'), false,
      'unused nested panelNavStack Navigation host should be removed');
    assert.equal(playerSrc.includes('stepCommentHeaderScroll('), true,
      'PlayerPage must route comment scroll hide/show through the pure state machine');
    assert.equal(headerSrc.includes('stableGlass: true'), true,
      'PlayerPanelFloatingHeader SlidingSegments must lock stable glass polarity to prevent black/white invert flicker');
    assert.equal(headerSrc.includes('Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true)'), true,
      'PanelGlassChip must use stablePolarity=true native ImmersiveMaterial');
    assert.equal(matSrc.includes('stableCapsuleCache'), true,
      'Mat must cache stable-polarity native capsules independently of auto-invert capsules');
  });
});


describe('Suite 48: Dynamic Feed Card-Following Horizontal Swipe, UP Bar Mid-Binding & Stability (#351)', () => {
  it('defaults to direct mode, migrates legacy dynSwipeDirectSwitch cleanly, and isolates dynSwipeMode to general domain', () => {
    const def = defaultAppSettings();
    assert.equal(def.dynSwipeMode, DYN_SWIPE_DIRECT);
    assert.equal(def.dynSwipeDirectSwitch, true);

    assert.equal(normalizeDynamicSwipeMode('', true), DYN_SWIPE_DIRECT);
    assert.equal(normalizeDynamicSwipeMode('', false), DYN_SWIPE_DAMPED);
    assert.equal(normalizeDynamicSwipeMode(undefined, false), DYN_SWIPE_DAMPED);
    assert.equal(normalizeDynamicSwipeMode('invalid', true), DYN_SWIPE_DIRECT);
    assert.equal(normalizeDynamicSwipeMode(DYN_SWIPE_FOLLOW, false), DYN_SWIPE_FOLLOW);
    assert.equal(normalizeDynamicSwipeMode(DYN_SWIPE_DAMPED, true), DYN_SWIPE_DAMPED);
    assert.equal(normalizeDynamicSwipeMode(DYN_SWIPE_DIRECT, false), DYN_SWIPE_DIRECT);

    assert.equal(dynamicSwipeModeShortLabel(DYN_SWIPE_DIRECT), '直接切换');
    assert.equal(dynamicSwipeModeShortLabel(DYN_SWIPE_DAMPED), '阻尼预览');
    assert.equal(dynamicSwipeModeShortLabel(DYN_SWIPE_FOLLOW), '卡片跟手');
    assert.ok(dynamicSwipeModeSubtitle(DYN_SWIPE_FOLLOW).includes('紧贴接续'));
    assert.ok(dynamicSwipeModeSubtitle(DYN_SWIPE_DAMPED).includes('上一位/下一位'));
    assert.ok(dynamicSwipeModeToastFeedback(DYN_SWIPE_FOLLOW).includes('卡片跟手'));

    assert.equal(classifyPrefsFieldDomain('dynSwipeMode'), 'general');
    const modified = { ...def, dynSwipeMode: DYN_SWIPE_FOLLOW, dynSwipeDirectSwitch: false };
    const diff = computeChangedPrefsDomains(def, modified);
    assert.equal(diff.general, true);
    assert.equal(diff.filter, false);
    assert.equal(diff.appearance, false);
    assert.equal(diff.playback, false);
    assert.equal(diff.danmaku, false);
  });

  it('preserves direct immediate-switch and damped preview-pill modes without regressing either behavior', () => {
    const directThr = directSwipeCommitThresholdVp(390);
    const dampedThr = dampedSwipeCommitThresholdVp(390);
    assert.ok(directThr >= 34 && directThr <= 54);
    assert.ok(dampedThr >= 54 && dampedThr <= 82);

    // direct mode commits immediately past threshold without showing neighbor pane or preview pill
    const directMid = evaluateDynamicSwipeDrag(DYN_SWIPE_DIRECT, -20, 0, 5, 390, false, false);
    assert.equal(directMid.shouldCommitImmediately, false);
    assert.equal(directMid.dragOffsetX, -20);
    assert.equal(directMid.showNeighborPane, false);
    assert.equal(directMid.showEdgeOverlay, false);
    assert.equal(directMid.paneOpacity, 1);

    const directHit = evaluateDynamicSwipeDrag(DYN_SWIPE_DIRECT, -60, 0, 5, 390, false, false);
    assert.equal(directHit.shouldCommitImmediately, true);
    assert.equal(directHit.targetIdx, 1);
    assert.equal(directHit.commitFromDragX, -60);

    // damped mode applies elastic damping, dims pane slightly, shows edge preview pill, and arms on threshold
    const dampedPre = evaluateDynamicSwipeDrag(DYN_SWIPE_DAMPED, -40, 1, 5, 390, false, false);
    assert.equal(dampedPre.shouldCommitImmediately, false);
    assert.equal(dampedPre.armed, false);
    assert.equal(dampedPre.showEdgeOverlay, true);
    assert.equal(dampedPre.showNeighborPane, false);
    assert.ok(dampedPre.dragOffsetX < 0 && Math.abs(dampedPre.dragOffsetX) < 40);
    assert.ok(dampedPre.paneOpacity < 1 && dampedPre.paneOpacity >= 0.74);

    const dampedArmed = evaluateDynamicSwipeDrag(DYN_SWIPE_DAMPED, -90, 1, 5, 390, false, false);
    assert.equal(dampedArmed.armed, true);
    assert.equal(dampedArmed.targetIdx, 2);
    assert.equal(dampedArmed.shouldCommitImmediately, false);
  });

  it('tracks 1:1 continuous card-following positions, neighbor adjacency, prefetch & boundary rubber-band in follow mode', () => {
    const stride = resolveFollowPageStrideVp(390, 390);
    assert.equal(stride, 390);
    assert.equal(resolveFollowPageStrideVp(0, 710), 710);
    assert.equal(resolveFollowPageStrideVp(0, 0), 390);

    // Never auto-commits mid-drag even when dragged 85% across the screen!
    const leftDrag = evaluateDynamicSwipeDrag(DYN_SWIPE_FOLLOW, -330, 0, 5, 390, true, false);
    assert.equal(leftDrag.shouldCommitImmediately, false);
    assert.equal(leftDrag.dragOffsetX, -330);
    assert.equal(leftDrag.neighborOffsetX, 60);
    assert.equal(leftDrag.neighborOffsetX - leftDrag.dragOffsetX, 390);
    assert.equal(leftDrag.showNeighborPane, true);
    assert.equal(leftDrag.showEdgeOverlay, false);
    assert.equal(leftDrag.paneOpacity, 1);
    assert.equal(leftDrag.targetIdx, 1);
    assert.equal(leftDrag.shouldPrefetchTarget, true);

    // Over-dragging past full page width clamps cleanly so neighbor stops at x=0
    const overDrag = evaluateDynamicSwipeDrag(DYN_SWIPE_FOLLOW, -480, 0, 5, 390, false, false);
    assert.equal(overDrag.dragOffsetX, -390);
    assert.equal(overDrag.neighborOffsetX, 0);

    // Right drag from UP 2 brings UP 1 from the left edge seamlessly
    const rightDrag = evaluateDynamicSwipeDrag(DYN_SWIPE_FOLLOW, 150, 2, 5, 390, false, false);
    assert.equal(rightDrag.dragDirection, -1);
    assert.equal(rightDrag.targetIdx, 1);
    assert.equal(rightDrag.dragOffsetX, 150);
    assert.equal(rightDrag.neighborOffsetX, -240);
    assert.equal(rightDrag.dragOffsetX - rightDrag.neighborOffsetX, 390);
    assert.equal(computeFollowNeighborOffsetX(150, -1, 390), -240);

    // Boundary (index 0 dragging right, or last index dragging left) uses rubber-band + boundary hint pill
    const leftBound = evaluateDynamicSwipeDrag(DYN_SWIPE_FOLLOW, 200, 0, 5, 390, false, false);
    assert.equal(leftBound.targetIdx, -1);
    assert.equal(leftBound.showNeighborPane, false);
    assert.equal(leftBound.showEdgeOverlay, true);
    assert.ok(leftBound.dragOffsetX > 0 && leftBound.dragOffsetX <= 44);

    const rightBound = evaluateDynamicSwipeDrag(DYN_SWIPE_FOLLOW, -200, 5, 5, 390, true, false);
    assert.equal(rightBound.targetIdx, -1);
    assert.equal(rightBound.showNeighborPane, false);
    assert.equal(rightBound.shouldLoadMoreUps, true);
    assert.ok(rightBound.dragOffsetX < 0 && rightBound.dragOffsetX >= -44);

    // Viewport-aligned neighbor top Y handles both top-of-list (0) and scrolled-down feeds
    assert.equal(computeFollowNeighborTopY(0, 92, 206), 0);
    assert.equal(computeFollowNeighborTopY(80, 92, 206), 0);
    assert.equal(computeFollowNeighborTopY(500, 92, 206), 386);
    assert.equal(computeFollowPreviewItemLimit(1), 5);
    assert.equal(computeFollowPreviewItemLimit(2), 6);
    assert.equal(computeFollowPreviewItemLimit(5), 12);
    assert.equal(resolveDynamicSwipeTarget(0, 3, -1), -1);
    assert.equal(resolveDynamicSwipeTarget(0, 3, 1), 1);
    assert.equal(resolveDynamicSwipeTarget(3, 3, 1), -1);
  });

  it('decides follow-mode release snap vs bounce-back across thresholds, fast flicks, reversed flicks & wide screens', () => {
    const phoneThr = followSwipeCommitThresholdVp(390);
    const tabletThr = followSwipeCommitThresholdVp(1024);
    assert.ok(phoneThr >= 84 && phoneThr <= 156);
    assert.equal(tabletThr, 156);

    // Past threshold -> snaps cleanly to -stride
    const commitDist = evaluateDynamicSwipeRelease(DYN_SWIPE_FOLLOW, -130, -80, -130, 1, 0, 5, 390, false);
    assert.equal(commitDist.commit, true);
    assert.equal(commitDist.targetIdx, 1);
    assert.equal(commitDist.finalDragOffsetX, -390);
    assert.ok(commitDist.snapDurationMs >= 140 && commitDist.snapDurationMs <= 290);

    // Pulled past threshold but flicked back toward origin -> cancels and bounces back to 0
    const reversedCancel = evaluateDynamicSwipeRelease(DYN_SWIPE_FOLLOW, -140, 380, -140, 1, 0, 5, 390, false);
    assert.equal(reversedCancel.commit, false);
    assert.equal(reversedCancel.targetIdx, -1);
    assert.equal(reversedCancel.finalDragOffsetX, 0);

    // Short fast flick in same direction -> commits smoothly
    const fastFlick = evaluateDynamicSwipeRelease(DYN_SWIPE_FOLLOW, -36, -650, -36, 1, 1, 5, 390, false);
    assert.equal(fastFlick.commit, true);
    assert.equal(fastFlick.targetIdx, 2);
    assert.equal(fastFlick.finalDragOffsetX, -390);

    // Small slow drag below threshold -> bounces back to 0
    const smallBounce = evaluateDynamicSwipeRelease(DYN_SWIPE_FOLLOW, -45, -40, -45, 1, 1, 5, 390, false);
    assert.equal(smallBounce.commit, false);
    assert.equal(smallBounce.finalDragOffsetX, 0);

    // Cancelled gesture always bounces back even past threshold
    const cancelled = evaluateDynamicSwipeRelease(DYN_SWIPE_FOLLOW, -220, -200, -220, 1, 1, 5, 390, true);
    assert.equal(cancelled.commit, false);
    assert.equal(cancelled.finalDragOffsetX, 0);
  });

  it('registers SettingsRegistry search terms, StorageKeys, PrefsStore wiring & QA anchors for #351', () => {
    const followHits = SETTINGS_SEARCH_INDEX.filter(
      it => matchSettingsSearchRank(it, '卡片跟手 动态 左右滑', false, false) > 0
    );
    assert.ok(followHits.some(it => it.route === 'settings_dyn_comment' && it.anchorId === 'dyn_filter'));

    const dampedHits = SETTINGS_SEARCH_INDEX.filter(
      it => matchSettingsSearchRank(it, '阻尼预览 上一位 下一位', false, false) > 0
    );
    assert.ok(dampedHits.some(it => it.route === 'settings_dyn_comment' && it.anchorId === 'dyn_filter'));

    assert.equal(StorageKeys.DYN_SWIPE_MODE, 'dynSwipeMode');

    const dynSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicTabPage.ets'), 'utf8');
    const setSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDynCommentPage.ets'), 'utf8');
    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');

    assert.equal(dynSrc.includes(".id('dyn_feed_swipe_stage')"), true);
    assert.equal(dynSrc.includes(".id('dyn_follow_neighbor_pane')"), true);
    assert.equal(dynSrc.includes(".id('dyn_swipe_preview_overlay')"), true);
    assert.equal(dynSrc.includes('commitFollowSwitch('), true);
    assert.equal(dynSrc.includes('runFollowSnapAnimation('), true);
    assert.equal(dynSrc.includes('StorageKeys.DYN_SWIPE_MODE'), true);

    assert.equal(setSrc.includes(".id('settings_dyn_swipe_mode_row')"), true);
    assert.equal(setSrc.includes(".id('settings_dyn_swipe_mode_sheet')"), true);
    assert.equal(setSrc.includes('DYN_SWIPE_FOLLOW'), true);
    assert.equal(setSrc.includes('DYN_SWIPE_DAMPED'), true);
    assert.equal(setSrc.includes('DYN_SWIPE_DIRECT'), true);

    assert.equal(prefsSrc.includes('dynSwipeMode: DynamicSwipeMode'), true);
    assert.equal(prefsSrc.includes('normalizeDynamicSwipeMode('), true);
    assert.equal(prefsSrc.includes('StorageKeys.DYN_SWIPE_MODE'), true);

    // Runtime anti-regression guards discovered during HarmonyOS emulator verification:
    // 1) UP bar LazyForEach must bind selection/clicks by stable mid (not stale closure index after seed->portal reorder)
    assert.equal(dynSrc.includes('this.selectedMid === upEntry.up.mid'), true);
    assert.equal(dynSrc.includes('this.selectUpByMid(upEntry.up.mid)'), true);
    assert.equal(dynSrc.includes('this.selectedUpIdx === upEntry.index + 1'), false);
    // 2) DynamicFeedCard uses multi-param by-value @Builders, so it must not be recycled via @Reusable/.reuseId across distinct posts
    const cardSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicCardView.ets'), 'utf8');
    assert.equal(dynSrc.includes(".reuseId('dyn_feed_card_"), false);
    assert.equal(cardSrc.includes('@Reusable'), false);
  });

  it('cross-ticket #351 x #363: preserves page.pageNum and page.filteredAll in follow prefetch & commit', () => {
    const dynTabSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicTabPage.ets'), 'utf8');
    const filteredAllMatches = dynTabSrc.match(/page\.filteredAll === true/g) ?? [];
    assert.ok(filteredAllMatches.length >= 4, 'DynamicTabPage must preserve filteredAll handling in loadFeed, prefetchUpFeedForKey, and commitFollowSwitch');
    assert.equal(dynTabSrc.includes("this.followNeighborError = page.filteredAll === true ? '' : page.error;"), true);
  });
});


describe('Suite 49: Customizable Video Detail Action Bar, Anti-Misclick Geometry & Live Preview (#353)', () => {
  it('defaults to legacy 6 items in original order and safely normalizes corrupt, duplicate, or empty configs', () => {
    const def = defaultPlayerActionBarConfig();
    assert.deepEqual(def.items, DEFAULT_PLAYER_ACTION_BAR_ITEMS);
    assert.equal(def.spacing, 'standard');
    assert.equal(def.tripleLongPressOnly, false);
    assert.equal(detectPlayerActionBarPreset(def), 'default');
    assert.equal(playerActionBarSummaryText(def), '默认 6 项 · 标准');

    assert.deepEqual(normalizePlayerActionBarConfig(null), def);
    assert.deepEqual(normalizePlayerActionBarConfig(undefined), def);
    assert.deepEqual(normalizePlayerActionBarConfig('invalid' as unknown as Object), def);

    const messy = normalizePlayerActionBarConfig({
      items: ['fav', 'invalid_id', 'like', 'fav', 'triple', ''],
      spacing: 'relaxed',
      tripleLongPressOnly: true
    } as unknown as Object);
    assert.deepEqual(messy.items, [ACTION_BAR_FAV, ACTION_BAR_LIKE, ACTION_BAR_TRIPLE]);
    assert.equal(messy.spacing, 'relaxed');
    assert.equal(messy.tripleLongPressOnly, true);

    const hiddenAll = normalizePlayerActionBarConfig({
      items: [],
      spacing: 'bogus',
      tripleLongPressOnly: 'yes'
    } as unknown as Object);
    assert.deepEqual(hiddenAll.items, []);
    assert.equal(hiddenAll.spacing, 'standard');
    assert.equal(hiddenAll.tripleLongPressOnly, false);
    assert.equal(playerActionBarSummaryText(hiddenAll), '已隐藏全部');
  });

  it('supports toggling, reordering, stable ordered listing, and detecting all 4 presets', () => {
    let items = togglePlayerActionBarItem(DEFAULT_PLAYER_ACTION_BAR_ITEMS, ACTION_BAR_TRIPLE, false);
    items = togglePlayerActionBarItem(items, ACTION_BAR_WATCH_LATER, false);
    assert.deepEqual(items, [ACTION_BAR_LIKE, ACTION_BAR_COIN, ACTION_BAR_FAV, ACTION_BAR_SHARE]);

    items = movePlayerActionBarItem(items, ACTION_BAR_COIN, 2);
    assert.deepEqual(items, [ACTION_BAR_LIKE, ACTION_BAR_SHARE, ACTION_BAR_FAV, ACTION_BAR_COIN]);
    assert.deepEqual(movePlayerActionBarItem(items, ACTION_BAR_LIKE, -1), items);
    assert.deepEqual(movePlayerActionBarItem(items, ACTION_BAR_COIN, 1), items);

    const ordered = orderedPlayerActionBarItemIds([ACTION_BAR_SHARE, ACTION_BAR_LIKE]);
    assert.equal(ordered.length, ALL_PLAYER_ACTION_BAR_ITEMS.length);
    assert.equal(ordered[0], ACTION_BAR_SHARE);
    assert.equal(ordered[1], ACTION_BAR_LIKE);
    assert.equal(ordered.includes(ACTION_BAR_TRIPLE), true);

    for (const pid of ['default', 'anti_misclick', 'classic_triple', 'grid_large'] as const) {
      const spec = buildPlayerActionBarPreset(pid);
      assert.equal(detectPlayerActionBarPreset(spec.config), pid);
      assert.ok(playerActionBarConfigSignature(spec.config).length > 4);
    }

    const customCfg = {
      items: [ACTION_BAR_LIKE, ACTION_BAR_FAV, ACTION_BAR_TRIPLE],
      spacing: 'relaxed' as const,
      tripleLongPressOnly: true
    };
    assert.equal(detectPlayerActionBarPreset(customCfg), 'custom');
    assert.equal(playerActionBarSummaryText(customCfg), '3 项 · 宽松 · 三连长按');
  });

  it('computes anti-misclick geometry cleanly across 0..6 items, phone, narrow small-window, foldable compact split, and tablet widths', () => {
    const emptyPlan = resolvePlayerActionBarLayout({ items: [], spacing: 'standard', tripleLongPressOnly: false }, 358, false);
    assert.equal(emptyPlan.rows.length, 0);

    // 1..3 remaining items cap width cleanly on wide screens and keep generous dead-space gaps
    const oneItemTablet = resolvePlayerActionBarLayout(
      { items: [ACTION_BAR_LIKE], spacing: 'relaxed', tripleLongPressOnly: false },
      620,
      false
    );
    assert.equal(oneItemTablet.rows.length, 1);
    assert.equal(oneItemTablet.fixedItemWidthVp, 152);
    assert.equal(oneItemTablet.estimatedItemWidthVp, 152);

    const twoItemsPhone = resolvePlayerActionBarLayout(
      { items: [ACTION_BAR_LIKE, ACTION_BAR_FAV], spacing: 'relaxed', tripleLongPressOnly: false },
      358,
      false
    );
    assert.equal(twoItemsPhone.rows.length, 1);
    assert.equal(twoItemsPhone.colGapVp, 18);
    assert.equal(twoItemsPhone.fixedItemWidthVp, 144);
    assert.equal(twoItemsPhone.distinctTileBg, true);

    const threeItemsAnti = resolvePlayerActionBarLayout(buildPlayerActionBarPreset('classic_triple').config, 358, false);
    assert.equal(threeItemsAnti.rows.length, 1);
    assert.equal(threeItemsAnti.colGapVp, 12);
    assert.ok(threeItemsAnti.estimatedItemWidthVp >= 96);

    const fourItemsAnti = resolvePlayerActionBarLayout(buildPlayerActionBarPreset('anti_misclick').config, 358, false);
    assert.equal(fourItemsAnti.rows.length, 1);
    assert.equal(fourItemsAnti.colGapVp, 10);
    assert.ok(fourItemsAnti.estimatedItemWidthVp >= 74);

    // Grid mode splits 5 items -> 3+2 and 6 items -> 3+3 with large hit targets
    const grid5 = resolvePlayerActionBarLayout(
      { items: [ACTION_BAR_LIKE, ACTION_BAR_COIN, ACTION_BAR_FAV, ACTION_BAR_SHARE, ACTION_BAR_WATCH_LATER], spacing: 'grid', tripleLongPressOnly: true },
      358,
      false
    );
    assert.deepEqual(grid5.rows.map(r => r.ids.length), [3, 2]);
    assert.ok(grid5.estimatedItemWidthVp >= 100);
    assert.equal(grid5.distinctTileBg, true);

    const grid6 = resolvePlayerActionBarLayout(buildPlayerActionBarPreset('grid_large').config, 358, false);
    assert.deepEqual(grid6.rows.map(r => r.ids.length), [3, 3]);
    assert.ok(grid6.estimatedItemWidthVp >= 100);

    // Narrow small-window / foldable split auto-wraps relaxed 6-item bar to protect >= 48vp hit targets
    const relaxedNarrow = resolvePlayerActionBarLayout(
      { items: DEFAULT_PLAYER_ACTION_BAR_ITEMS.slice(), spacing: 'relaxed', tripleLongPressOnly: false },
      290,
      true
    );
    assert.equal(relaxedNarrow.autoWrapped, true);
    assert.deepEqual(relaxedNarrow.rows.map(r => r.ids.length), [3, 3]);
    assert.ok(relaxedNarrow.estimatedItemWidthVp >= 76);

    // Standard 6-item bar on extreme narrow split (< 280vp) also protects touch targets via auto-wrap
    const standardExtremeNarrow = resolvePlayerActionBarLayout(defaultPlayerActionBarConfig(), 260, true);
    assert.equal(standardExtremeNarrow.autoWrapped, true);
    assert.deepEqual(standardExtremeNarrow.rows.map(r => r.ids.length), [3, 3]);
    assert.ok(standardExtremeNarrow.estimatedItemWidthVp >= 70);

    // Standard 6-item bar on regular 390vp phone stays single row with positive anti-misclick gap and full labels
    const standardPhone = resolvePlayerActionBarLayout(defaultPlayerActionBarConfig(), 358, false);
    assert.equal(standardPhone.autoWrapped, false);
    assert.equal(standardPhone.rows.length, 1);
    assert.equal(standardPhone.colGapVp, 4);
    assert.ok(standardPhone.estimatedItemWidthVp >= 50);
    assert.equal(standardPhone.useShortLabels, false);

    // Compact foldable dual-column (316vp) shortens '稍后再看' -> '稍后' to avoid ellipsis
    const compactDual = resolvePlayerActionBarLayout(defaultPlayerActionBarConfig(), 316, true);
    assert.equal(compactDual.useShortLabels, true);
  });

  it('routes playerActionBar strictly to playback prefs domain, wires search index, and preserves QA anchors', () => {
    assert.equal(classifyPrefsFieldDomain('playerActionBar'), 'playback');
    const base = defaultAppSettings();
    const modified = { ...base, playerActionBar: buildPlayerActionBarPreset('anti_misclick').config };
    const diff = computeChangedPrefsDomains(base, modified);
    assert.equal(diff.playback, true);
    assert.equal(diff.appearance, false);
    assert.equal(diff.danmaku, false);
    assert.equal(diff.filter, false);
    assert.equal(diff.general, false);

    const searchHits = SETTINGS_SEARCH_INDEX.filter(
      it => matchSettingsSearchRank(it, '三连 误触 间距 自定义', false, false) > 0
    );
    assert.ok(searchHits.some(it => it.route === 'settings_player' && it.anchorId === 'action_bar'));

    const simpleHits = SETTINGS_SEARCH_INDEX.filter(
      it => matchSettingsSearchRank(it, '三连 互动栏', true, true) > 0
    );
    assert.ok(simpleHits.some(it => it.route === 'settings_player' && it.anchorId === 'action_bar'));

    const introSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerIntroTab.ets'), 'utf8');
    const barSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerActionBar.ets'), 'utf8');
    const moreSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerMoreOptionsSheet.ets'), 'utf8');
    const settingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPlayerPages.ets'), 'utf8');

    assert.equal(introSrc.includes("idPrefix: 'player_intro'"), true);
    assert.equal(moreSrc.includes("idPrefix: 'player_more_action'"), true);
    assert.equal(moreSrc.includes("id('player_more_action_bar_custom_btn')"), true);
    assert.equal(barSrc.includes(".id(this.idPrefix + '_' + id + '_btn')"), true);
    assert.equal(barSrc.includes("id('action_bar_custom_reset_btn')"), true);
    assert.equal(barSrc.includes("id('action_bar_triple_lp_toggle')"), true);
    assert.equal(settingsSrc.includes("id('settings_action_bar_row')"), true);
    assert.equal(settingsSrc.includes("id('settings_action_bar_entry_simple')"), true);
  });

  it('unification guard: PlayerActionBar uses stable spacing ForEach key without selection-state suffix', () => {
    const barSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerActionBar.ets'), 'utf8');
    assert.equal(barSrc.includes("=> 'ab_sp_' + mode)"), true);
    assert.equal(barSrc.includes("'ab_sp_' + mode + '_'"), false);
  });
});


// ============================================================================
// Suite 50: Account Blacklist Sync, Risk-Control Guards & Multi-Entry Contracts (#358)
// ============================================================================
describe('Suite 50: Account Blacklist Sync, Risk-Control Guards & Multi-Entry Contracts (#358)', () => {
  it('normalizes sync mode safely to local_only by default and enforces login/self guards', () => {
    assert.equal(normalizeAccountBlockSyncMode('local_only'), 'local_only');
    assert.equal(normalizeAccountBlockSyncMode('ask'), 'ask');
    assert.equal(normalizeAccountBlockSyncMode(''), 'local_only');
    assert.equal(normalizeAccountBlockSyncMode('auto_sync'), 'local_only');

    assert.equal(RELATION_ATTR_BLACKLIST, 128);
    assert.equal(isAccountBlacklistedAttribute(128), true);
    assert.equal(isAccountBlacklistedAttribute(2), false);
    assert.equal(isAccountBlacklistedAttribute(6), false);
    assert.equal(isAccountBlacklistedAttribute(0), false);
    assert.equal(isAccountBlacklistedAttribute(Number.NaN), false);

    assert.equal(canModifyAccountBlacklist(10086, 12345, false).allowed, false);
    assert.ok(canModifyAccountBlacklist(10086, 12345, false).reason.includes('登录'));
    assert.equal(canModifyAccountBlacklist(0, 12345, true).allowed, false);
    assert.equal(canModifyAccountBlacklist(-5, 12345, true).allowed, false);
    assert.equal(canModifyAccountBlacklist(12345, 12345, true).allowed, false);
    assert.ok(canModifyAccountBlacklist(12345, 12345, true).reason.includes('自己'));
    assert.equal(canModifyAccountBlacklist(10086, 12345, true).allowed, true);
  });

  it('handles idempotent codes, risk-control errors, and rollback reconciliation accurately', () => {
    assert.equal(isAccountBlacklistIdempotentSuccess(true, 22120), true);
    assert.equal(isAccountBlacklistIdempotentSuccess(true, 22005), false);
    assert.equal(isAccountBlacklistIdempotentSuccess(false, 22005), true);
    assert.equal(isAccountBlacklistIdempotentSuccess(false, 22120), false);

    assert.equal(isRelationRiskControlError(-352, 200), true);
    assert.equal(isRelationRiskControlError(-412, 200), true);
    assert.equal(isRelationRiskControlError(-509, 200), true);
    assert.equal(isRelationRiskControlError(0, 412), true);
    assert.equal(isRelationRiskControlError(22008, 200), false);

    assert.ok(mapRelationErrorMessage(22003, 200, '', 1).includes('解除账号拉黑'));
    assert.ok(mapRelationErrorMessage(22008, 200, '', 5).includes('上限'));
    assert.ok(mapRelationErrorMessage(22013, 200, '', 5).includes('注销'));
    assert.ok(mapRelationErrorMessage(-352, 200, '', 5).includes('风控'));
    assert.ok(mapRelationErrorMessage(-509, 200, '', 5).includes('频繁'));
    assert.ok(mapRelationErrorMessage(-101, 200, '', 5).includes('登录'));
    assert.ok(mapRelationErrorMessage(0, 0, '', 5).includes('网络异常'));

    // Remote block success & idempotent success
    const okBlock = resolveRemoteBlockSyncOutcome(
      { ok: true, code: 0, blocked: true, alreadySynced: false, message: '', isQuotaFull: false, isRiskControl: false },
      true
    );
    assert.equal(okBlock.finalAccountBlocked, true);
    assert.equal(okBlock.finalLocalBlocked, true);
    assert.equal(okBlock.isErrorToast, false);

    const idemBlock = resolveRemoteBlockSyncOutcome(
      { ok: true, code: 22120, blocked: true, alreadySynced: true, message: '', isQuotaFull: false, isRiskControl: false },
      true
    );
    assert.equal(idemBlock.finalAccountBlocked, true);
    assert.ok(idemBlock.toastMessage.includes('已在 B 站账号黑名单'));

    // Remote block failure rolls back accountBlocked to false while preserving local block
    const failBlock = resolveRemoteBlockSyncOutcome(
      { ok: false, code: 22008, blocked: false, alreadySynced: false, message: 'B 站账号黑名单已达人数上限', isQuotaFull: true, isRiskControl: false },
      true
    );
    assert.equal(failBlock.finalAccountBlocked, false);
    assert.equal(failBlock.finalLocalBlocked, true);
    assert.equal(failBlock.isErrorToast, true);
    assert.ok(failBlock.toastMessage.includes('保留本地屏蔽'));

    // Remote unblock success (keep local vs remove local) and failure rollback
    const okUnblockBoth = resolveRemoteUnblockOutcome(
      { ok: true, code: 0, blocked: false, alreadySynced: false, message: '', isQuotaFull: false, isRiskControl: false },
      true,
      true
    );
    assert.equal(okUnblockBoth.finalAccountBlocked, false);
    assert.equal(okUnblockBoth.finalLocalBlocked, false);

    const okUnblockKeepLocal = resolveRemoteUnblockOutcome(
      { ok: true, code: 0, blocked: false, alreadySynced: false, message: '', isQuotaFull: false, isRiskControl: false },
      true,
      false
    );
    assert.equal(okUnblockKeepLocal.finalAccountBlocked, false);
    assert.equal(okUnblockKeepLocal.finalLocalBlocked, true);

    const failUnblock = resolveRemoteUnblockOutcome(
      { ok: false, code: -509, blocked: true, alreadySynced: false, message: '操作过于频繁', isQuotaFull: false, isRiskControl: true },
      true,
      true
    );
    assert.equal(failUnblock.finalAccountBlocked, true);
    assert.equal(failUnblock.finalLocalBlocked, true);
    assert.equal(failUnblock.isErrorToast, true);
  });

  it('deduplicates remote-to-local import, encodes cross-page events, and guards 20s server cache rebound', () => {
    const merged = mergeAccountBlacklistToLocalEntries(
      [
        { mid: 101, uname: 'Alpha', face: '', sign: '', mtime: 1 },
        { mid: 102, uname: 'Beta', face: '', sign: '', mtime: 2 },
        { mid: 102, uname: 'BetaDup', face: '', sign: '', mtime: 3 },
        { mid: 103, uname: 'Gamma', face: '', sign: '', mtime: 4 },
        { mid: 0, uname: 'Invalid', face: '', sign: '', mtime: 5 }
      ],
      [{ mid: 101, name: 'Alpha' }],
      [103]
    );
    assert.deepEqual(merged.added, [{ mid: 102, name: 'Beta' }]);
    assert.equal(merged.skippedCount, 4);

    const encoded = encodeBlacklistChange(88888, true, 'Test:User');
    assert.deepEqual(decodeBlacklistChange(encoded), { mid: 88888, blocked: true, uname: 'Test:User' });
    assert.equal(decodeBlacklistChange(''), null);
    assert.equal(decodeBlacklistChange('bad:1:x'), null);
    assert.equal(decodeBlacklistChange('123:9:x'), null);

    const cache = new AccountBlacklistCache(64, ACCOUNT_BLACKLIST_LOCAL_GUARD_MS);
    cache.rememberUserAction(1000, 9001, true, 10000);
    assert.equal(cache.hasRecentUserOverride(1000, 9001, 25000), true);
    // Stale server false within 20s is suppressed
    assert.equal(cache.resolveEffectiveState(1000, 9001, false, 25000), true);
    // Account isolation: different selfMid is unaffected
    assert.equal(cache.getCachedState(2000, 9001), undefined);
    // After 20s guard expires, server state takes effect
    assert.equal(cache.resolveEffectiveState(1000, 9001, false, 31000), false);

    // Newly unblocked user is suppressed from /x/relation/blacks ghost list for 20s
    cache.rememberUserAction(1000, 9002, false, 50000);
    assert.equal(cache.shouldSuppressListedUser(1000, 9002, 60000), true);
    assert.equal(cache.shouldSuppressListedUser(1000, 9002, 71000), false);
  });

  it('persists accountBlockSyncMode in narrow filter domain and preserves all API, UI & risk-control contracts', () => {
    const def = defaultAppSettings();
    assert.equal(def.accountBlockSyncMode, 'local_only');
    assert.equal(classifyPrefsFieldDomain('accountBlockSyncMode'), 'filter');
    const diff = computeChangedPrefsDomains(def, { ...def, accountBlockSyncMode: 'ask' });
    assert.equal(diff.filter, true);
    assert.equal(diff.appearance, false);
    assert.equal(diff.playback, false);
    assert.equal(diff.danmaku, false);
    assert.equal(diff.general, false);

    const searchHits = SETTINGS_SEARCH_INDEX.filter(
      it => matchSettingsSearchRank(it, 'B站黑名单 同步拉黑', false, false) > 0
    );
    assert.ok(searchHits.some(it => it.id === 'sr_account_blacklist' && it.route === 'settings_blacklist' && it.anchorId === 'bl_account'));

    const upApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliUpSpaceApi.ets'), 'utf8');
    const settingsBlSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsBlacklistPage.ets'), 'utf8');
    const upSpaceSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/up/UpSpacePage.ets'), 'utf8');
    const relationsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/RelationsPage.ets'), 'utf8');
    const bannerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/DafeiyuCommentBanner.ets'), 'utf8');
    const commentTabSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerCommentTab.ets'), 'utf8');
    const subReplySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerSubReplySheet.ets'), 'utf8');
    const storyCmtSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryCommentSheet.ets'), 'utf8');
    const dynDetailSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicDetailPage.ets'), 'utf8');
    const artDetailSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/article/ArticleDetailPage.ets'), 'utf8');

    // Official API paths & anti-risk headers
    assert.equal(upApiSrc.includes("'/x/relation/modify'"), true);
    assert.equal(upApiSrc.includes("'/x/relation/blacks'"), true);
    assert.equal(upApiSrc.includes("'/x/relation'"), true);
    assert.equal(upApiSrc.includes("'origin': 'https://space.bilibili.com'"), true);
    assert.equal(upApiSrc.includes('await BiliHttp.ensureBuvid()'), true);

    // QA anchors across SettingsBlacklistPage, UpSpacePage, RelationsPage, and comment sheets
    for (const anchor of [
      'blacklist_sync_ask_toggle',
      'blacklist_account_refresh_btn',
      'blacklist_account_import_btn',
      'blacklist_account_remove_',
      'blacklist_local_sync_'
    ]) {
      assert.equal(settingsBlSrc.includes(anchor), true, `SettingsBlacklistPage missing anchor: ${anchor}`);
    }
    for (const anchor of [
      'up_space_block_btn',
      'up_space_local_block_btn',
      'up_space_account_block_btn',
      'up_space_account_unblock_btn',
      'up_space_blacklist_settings_btn'
    ]) {
      assert.equal(upSpaceSrc.includes(anchor), true, `UpSpacePage missing anchor: ${anchor}`);
    }
    for (const anchor of [
      'relations_manage_block_btn',
      'relations_unblock_btn_',
      'relations_blacklist_settings_btn'
    ]) {
      assert.equal(relationsSrc.includes(anchor), true, `RelationsPage missing anchor: ${anchor}`);
    }
    assert.equal(commentTabSrc.includes('comment_block_btn_'), true);
    assert.equal(subReplySrc.includes('sub_comment_block_btn_'), true);
    assert.equal(subReplySrc.includes('dlg_comment_block_btn_'), true);
    assert.equal(storyCmtSrc.includes('story_comment_block_btn_'), true);
    assert.equal(dynDetailSrc.includes('dyn_comment_block_btn_'), true);
    assert.equal(artDetailSrc.includes('article_comment_block_btn_'), true);

    // Risk-control contract: Dafeiyu batch block stays local-only (never bulk-calls modifyAccountBlacklist)
    assert.equal(bannerSrc.includes('modifyAccountBlacklist'), false);
    assert.equal(bannerSrc.includes('批量操作为防风控仅写入本地'), true);
  });

  it('brother-entry guard: PlayerPage and LivePlayerPage follow actions use modifyRelationDetailed for blacklist 22003 messaging', () => {
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const liveSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');
    assert.equal(playerSrc.includes('BiliUserApi.modifyRelationDetailed(mid, next ? 1 : 2, 14)'), true);
    assert.equal(liveSrc.includes('BiliUpSpaceApi.modifyRelationDetailed(mid, nextFollow ? 1 : 2, 11)'), true);
  });
});


// ============================================================================
// Suite 51: AI Subtitle Control Bar Default Visibility, One-Tap Toggle & Layout Adaptation (#360)
// ============================================================================
describe('Suite 51: AI Subtitle Control Bar Default Visibility, One-Tap Toggle & Layout Adaptation (#360)', () => {
  it('defaults to showing AI subtitle button on all screens (including portrait half-screen) with one-tap toggle', () => {
    const def = defaultAppSettings();
    assert.equal(def.playerSubtitleBtnMode, 'all');
    assert.equal(def.playerSubtitleBtnTapMode, 'toggle');

    assert.equal(normalizeSubtitleBtnMode(''), 'all');
    assert.equal(normalizeSubtitleBtnMode('unknown'), 'all');
    assert.equal(normalizeSubtitleBtnMode('all'), 'all');
    assert.equal(normalizeSubtitleBtnMode('fullscreen'), 'fullscreen');
    assert.equal(normalizeSubtitleBtnMode('has_sub'), 'has_sub');
    assert.equal(normalizeSubtitleBtnMode('off'), 'off');

    assert.equal(normalizeSubtitleBtnTapMode(''), 'toggle');
    assert.equal(normalizeSubtitleBtnTapMode('toggle'), 'toggle');
    assert.equal(normalizeSubtitleBtnTapMode('menu'), 'menu');

    assert.ok(subtitleCtrlBtnModeLabel('all').includes('默认'));
    assert.equal(subtitleCtrlBtnModeShortLabel('all'), '全部画面');
    assert.ok(subtitleCtrlBtnTapModeLabel('toggle').includes('默认'));
    assert.equal(subtitleCtrlBtnTapModeShortLabel('toggle'), '一键开关');
    assert.equal(subtitleCtrlBtnTapModeShortLabel('menu'), '打开面板');

    // Stage visibility: portrait half-screen is now enabled by default ('all') and for 'has_sub' when available
    assert.equal(playerShouldShowSubtitleCtrlBtn(false, false, 'all', false), true);
    assert.equal(playerShouldShowSubtitleCtrlBtn(true, false, 'all', true), false, 'live never shows subtitle button');
    assert.equal(playerShouldShowSubtitleCtrlBtn(false, true, 'all', true), false, 'audio-only never shows subtitle button');
    assert.equal(playerShouldShowSubtitleCtrlBtn(false, false, 'off', true), false);
    assert.equal(playerShouldShowSubtitleCtrlBtn(false, false, 'has_sub', false), false);
    assert.equal(playerShouldShowSubtitleCtrlBtn(false, false, 'has_sub', true), true);

    assert.equal(playerShouldShowSubtitlePillInTopBar(false, false, false, 'all', true), true);
    assert.equal(playerShouldShowSubtitlePillInTopBar(false, false, false, 'has_sub', true), true);
    assert.equal(playerShouldShowSubtitlePillInTopBar(false, false, false, 'fullscreen', true), false);
    assert.equal(playerShouldShowSubtitlePillInTopBar(false, true, false, 'fullscreen', true), true);
    assert.equal(playerShouldShowSubtitlePillInTopBar(true, true, false, 'all', true), false, 'clean fullscreen places pill in bottom bar by default');
  });

  it('arbitrates tap vs long-press actions safely across toggle/menu modes, track recall, and ASR billing guard', () => {
    const tracks = [
      { id: '1', lan: 'en-US', lanDoc: 'English', url: 'https://example.com/en.json' },
      { id: '2', lan: 'ai-zh', lanDoc: '中文（自动生成）', url: 'https://example.com/ai-zh.json' },
      { id: '3', lan: 'zh-CN', lanDoc: '中文（简体）', url: 'https://example.com/zh.json' }
    ];
    // Official zh preferred over ai-zh, ai-zh preferred over foreign
    assert.equal(playerPickChineseTrackIndex(tracks), 2);
    assert.equal(playerPickChineseTrackIndex(tracks.slice(0, 2)), 1);
    assert.equal(playerPickChineseTrackIndex(tracks.slice(0, 1)), -1);

    // Preferred track honors lastManualIdx recall first, then subtitlePref
    assert.equal(playerPickPreferredSubtitleTrack(tracks, 'zh', 0), 0);
    assert.equal(playerPickPreferredSubtitleTrack(tracks, 'zh', -1), 2);
    assert.equal(playerPickPreferredSubtitleTrack(tracks, 'first', -1), 0);
    assert.equal(playerPickPreferredSubtitleTrack(tracks.slice(0, 1), 'zh', -1), 0);
    assert.equal(playerPickPreferredSubtitleTrack([], 'zh', -1), -1);

    // Toggle mode (default): tap turns ON/OFF directly, long-press opens track/style menu
    assert.deepEqual(
      playerResolveSubtitleBtnAction('tap', 'toggle', false, false, false, false, -1, tracks, 'zh', -1, false),
      { kind: 'turn_on', trackIdx: 2 }
    );
    assert.deepEqual(
      playerResolveSubtitleBtnAction('tap', 'toggle', false, false, false, true, 2, tracks, 'zh', 2, false),
      { kind: 'turn_off', trackIdx: -1 }
    );
    assert.deepEqual(
      playerResolveSubtitleBtnAction('tap', 'toggle', false, false, false, false, -1, tracks, 'zh', 0, false),
      { kind: 'turn_on', trackIdx: 0 }
    );
    assert.deepEqual(
      playerResolveSubtitleBtnAction('long_press', 'toggle', false, false, false, true, 2, tracks, 'zh', 2, false),
      { kind: 'open_menu', trackIdx: -1 }
    );

    // Toggle mode billing safety: single-tap with zero official tracks opens menu even if ASR is configured
    assert.deepEqual(
      playerResolveSubtitleBtnAction('tap', 'toggle', false, false, false, false, -1, [], 'zh', -1, true),
      { kind: 'open_menu', trackIdx: -1 }
    );
    assert.deepEqual(
      playerResolveSubtitleBtnAction('tap', 'toggle', false, false, true, false, -1, [], 'zh', -1, true),
      { kind: 'asr_busy', trackIdx: -1 }
    );

    // Menu mode (legacy): tap opens menu, long-press toggles ON/OFF or triggers ASR when configured
    assert.deepEqual(
      playerResolveSubtitleBtnAction('tap', 'menu', false, false, false, false, -1, tracks, 'zh', -1, true),
      { kind: 'open_menu', trackIdx: -1 }
    );
    assert.deepEqual(
      playerResolveSubtitleBtnAction('long_press', 'menu', false, false, false, false, -1, tracks, 'zh', -1, false),
      { kind: 'turn_on', trackIdx: 2 }
    );
    assert.deepEqual(
      playerResolveSubtitleBtnAction('long_press', 'menu', false, false, false, false, -1, [], 'zh', -1, true),
      { kind: 'trigger_asr', trackIdx: -1 }
    );
    assert.deepEqual(
      playerResolveSubtitleBtnAction('tap', 'toggle', true, false, false, false, -1, tracks, 'zh', -1, true),
      { kind: 'none', trackIdx: -1 }
    );
  });

  it('honors subtitleBtnPos on portrait half-screen and spills crowded narrow top bars to bottom bar without overflow', () => {
    const def = defaultPlayerControlLayout();
    // Standard 390vp portrait half-screen fits subtitle cleanly in top bar
    assert.equal(playerShouldOverflowPortraitTopSubtitle(390, false, false, false, false), false);
    assert.equal(playerShouldOverflowPortraitTopSubtitle(390, true, false, false, false), false);
    // 360vp narrow phone with Home + Portrait Story pill + Classic Cast overflows top bar -> triggers spill
    assert.equal(playerShouldOverflowPortraitTopSubtitle(360, true, true, false, true), true);
    assert.equal(playerSubtitleCtrlBtnLabel(false, true, 420, false), 'AI字幕');
    assert.equal(playerSubtitleCtrlBtnLabel(false, true, 390, false), '字幕');
    assert.equal(playerSubtitleCtrlBtnLabel(false, true, 420, true), '字幕');
    assert.equal(playerSubtitleCtrlBtnLabel(true, true, 420, false), '转写中');

    // Auto portrait half-screen: top bar when roomy, bottom bar when crowded
    const halfTop = resolvePlayerControlSlots(def, {
      isFullscreen: false, isWideSplit: false, isLive: false, stageW: 390,
      isCleanStyle: true, hasDanmaku: true, canSwitchEpisode: false,
      subtitleEnabled: true, subtitleInTopDefault: true, vrModeActive: false, isCasting: false,
      portraitTopCrowded: false
    });
    assert.equal(halfTop.topSubtitle, true);
    assert.equal(halfTop.bottomSubtitle, false);
    assert.equal(halfTop.useTwoRowBottomBar, false);

    const halfCrowded = resolvePlayerControlSlots(def, {
      isFullscreen: false, isWideSplit: false, isLive: false, stageW: 360,
      isCleanStyle: false, hasDanmaku: true, canSwitchEpisode: false,
      subtitleEnabled: true, subtitleInTopDefault: true, vrModeActive: false, isCasting: true,
      portraitTopCrowded: true
    });
    assert.equal(halfCrowded.topSubtitle, false);
    assert.equal(halfCrowded.bottomSubtitle, true);
    assert.equal(halfCrowded.useTwoRowBottomBar, true);

    // Explicit subtitleBtnPos overrides work on portrait half-screen too
    const bottomCfg = defaultPlayerControlLayout();
    bottomCfg.subtitleBtnPos = 'bottom';
    const halfBottom = resolvePlayerControlSlots(bottomCfg, {
      isFullscreen: false, isWideSplit: false, isLive: false, stageW: 390,
      isCleanStyle: true, hasDanmaku: true, canSwitchEpisode: false,
      subtitleEnabled: true, subtitleInTopDefault: true, vrModeActive: false, isCasting: false
    });
    assert.equal(halfBottom.topSubtitle, false);
    assert.equal(halfBottom.bottomSubtitle, true);
    assert.equal(halfBottom.useTwoRowBottomBar, true);

    const hiddenCfg = defaultPlayerControlLayout();
    hiddenCfg.subtitleBtnPos = 'hidden';
    const halfHidden = resolvePlayerControlSlots(hiddenCfg, {
      isFullscreen: false, isWideSplit: false, isLive: false, stageW: 390,
      isCleanStyle: true, hasDanmaku: true, canSwitchEpisode: false,
      subtitleEnabled: true, subtitleInTopDefault: true, vrModeActive: false, isCasting: false
    });
    assert.equal(halfHidden.topSubtitle, false);
    assert.equal(halfHidden.bottomSubtitle, false);
    assert.equal(halfHidden.useTwoRowBottomBar, false);
  });

  it('routes playerSubtitleBtnTapMode to narrow playback domain and locks down search/migration/QA anchors', () => {
    assert.equal(classifyPrefsFieldDomain('playerSubtitleBtnMode'), 'playback');
    assert.equal(classifyPrefsFieldDomain('playerSubtitleBtnTapMode'), 'playback');
    const base = defaultAppSettings();
    const next = { ...base, playerSubtitleBtnTapMode: 'menu' };
    assert.deepEqual(computeChangedPrefsDomains(base, next), {
      appearance: false, danmaku: false, playback: true, filter: false, general: false, upRemarks: false, any: true
    });

    const hit = SETTINGS_SEARCH_INDEX.find((it) => it.id === 'sr_player_subtitle_btn');
    assert.ok(hit !== undefined);
    assert.ok(matchSettingsSearchRank(hit!, 'AI字幕 一键开关 播放控件', false, false) > 0);
    assert.ok(matchSettingsSearchRank(hit!, '无需二级菜单', false, false) > 0);

    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const subSheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerSubtitleSheet.ets'), 'utf8');
    const moreSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerMoreOptionsSheet.ets'), 'utf8');
    const spSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPlayerPages.ets'), 'utf8');
    const sdSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDanmakuPage.ets'), 'utf8');
    const layoutSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPlayerLayoutPage.ets'), 'utf8');

    assert.equal(prefsSrc.includes("migrated_subtitle_btn_all_v1"), true);
    assert.equal(prefsSrc.includes('StorageKeys.PLAYER_SUBTITLE_BTN_TAP_MODE'), true);
    assert.equal(playerSrc.includes('handleSubtitleCtrlBtnTrigger('), true);
    assert.equal(playerSrc.includes('this.resolvedControlSlots().topSubtitle'), true);
    assert.equal(playerSrc.includes('portraitTopCrowded: this.isPortraitTopBarCrowdedForSubtitle()'), true);
    assert.equal(subSheetSrc.includes("'sub_sheet_btn_tap_'"), true);
    assert.equal(moreSrc.includes("'player_more_sub_btn_tap_'"), true);
    assert.equal(spSrc.includes("'settings_player_subtitle_btn_tap'"), true);
    assert.equal(sdSrc.includes("'settings_danmaku_subtitle_btn_tap'"), true);
    assert.equal(layoutSrc.includes("'pl_sub_scope'"), true);
    assert.equal(layoutSrc.includes("'pl_sub_tap'"), true);
  });

  it('cross-ticket #360 x #365: SettingsPlayerLayoutPage uses SettingsChipSelectorRow (zero PlayerLayoutChipRow) and stable subtitle chip keys', () => {
    const layoutPageSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPlayerLayoutPage.ets'), 'utf8');
    assert.equal(layoutPageSrc.includes('struct PlayerLayoutChipRow'), false);
    assert.equal(layoutPageSrc.includes('PlayerLayoutChipRow('), false);
    assert.equal(layoutPageSrc.includes("idPrefix: 'pl_slot_sub'"), true);
    assert.equal(layoutPageSrc.includes("idPrefix: 'pl_sub_scope'"), true);
    assert.equal(layoutPageSrc.includes("idPrefix: 'pl_sub_tap'"), true);
    const subSheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerSubtitleSheet.ets'), 'utf8');
    const moreSheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerMoreOptionsSheet.ets'), 'utf8');
    assert.equal(subSheetSrc.includes("=> 'psbm_' + m)"), true);
    assert.equal(subSheetSrc.includes("=> 'psbt_' + tm)"), true);
    assert.equal(moreSheetSrc.includes("=> 'msbm_' + m)"), true);
    assert.equal(moreSheetSrc.includes("=> 'msbt_' + tm)"), true);
  });
});


// ============================================================================
// Suite 52: Story Action Rail Reply & Favorite Counts, Comment Sync & Detail Dedup (#352)
// ============================================================================
describe('Suite 52: Story Action Rail Reply & Favorite Counts, Comment Sync & Detail Dedup (#352)', () => {
  function makeStoryCard(overrides: Record<string, unknown> = {}): Record<string, unknown> {
    return {
      id: 'story_BV1xx_1',
      bvid: 'BV1xx',
      aid: 10001,
      cid: 20001,
      title: 'Test Story',
      cover: '',
      ownerName: 'Tester',
      ownerMid: 42,
      ownerFace: 'https://example.com/face.jpg',
      viewCount: 5000,
      danmakuCount: 12,
      likeCount: 0,
      duration: 38,
      pubdate: 0,
      tname: '竖屏',
      badgeText: 'Story',
      isLive: false,
      roomId: 0,
      progressSec: 0,
      ...overrides
    };
  }

  function makeDetail(overrides: Record<string, unknown> = {}): Record<string, unknown> {
    return {
      bvid: 'BV1xx',
      aid: 10001,
      cid: 20001,
      title: 'Test Story',
      desc: '',
      cover: '',
      duration: 38,
      pubdate: 0,
      tname: '竖屏',
      ownerMid: 42,
      ownerName: 'Tester',
      ownerFace: 'https://example.com/face.jpg',
      viewCount: 5000,
      danmakuCount: 12,
      replyCount: 356,
      favoriteCount: 12800,
      coinCount: 100,
      shareCount: 50,
      likeCount: 4200,
      pages: [],
      ...overrides
    };
  }

  it('formats action counts and accessibility labels with smooth Chinese fallback when zero, loading, or invalid', () => {
    assert.equal(storyNormalizeCount(undefined), 0);
    assert.equal(storyNormalizeCount(-5), 0);
    assert.equal(storyNormalizeCount(Number.NaN), 0);
    assert.equal(storyNormalizeCount(123.9), 123);

    assert.equal(storyFormatActionLabel(0, '评论'), '评论');
    assert.equal(storyFormatActionLabel(-1, '收藏'), '收藏');
    assert.equal(storyFormatActionLabel(Number.NaN, '点赞'), '点赞');
    assert.equal(storyFormatActionLabel(88, '评论'), '88');
    assert.equal(storyFormatActionLabel(12345, '收藏'), '1.2万');
    assert.equal(storyFormatActionLabel(120000000, '点赞'), '1.2亿');

    assert.equal(storyBuildActionAccessibility('评论', 0), '评论');
    assert.equal(storyBuildActionAccessibility('评论', 520), '评论 520');
    assert.equal(storyBuildActionAccessibility('收藏', 15000), '收藏 1.5万');
  });

  it('computes like/favorite deltas accurately including idempotent like and multi-folder favorite switches', () => {
    assert.equal(storyLikeCountDelta(false, true, false), 1);
    assert.equal(storyLikeCountDelta(true, false, false), -1);
    assert.equal(storyLikeCountDelta(false, true, true), 0);
    assert.equal(storyLikeCountDelta(true, true, false), 0);

    assert.equal(storyFavCountDelta(false, true), 1);
    assert.equal(storyFavCountDelta(true, false), -1);
    assert.equal(storyFavCountDelta(true, true), 0);
    assert.equal(storyFavCountDelta(false, false), 0);

    assert.equal(storyAdjustActionCount(0, -1), 0);
    assert.equal(storyAdjustActionCount(1, -1), 0);
    assert.equal(storyAdjustActionCount(10, 1), 11);
  });

  it('resolves comment sheet authoritative totals while protecting existing counts on load failure or full filter', () => {
    assert.equal(storyResolveCommentSheetTotal(false, false, 0, 0, 0), -1);
    assert.equal(storyResolveCommentSheetTotal(true, true, 500, 20, 20), 0);
    assert.equal(storyResolveCommentSheetTotal(true, false, 1280, 20, 20), 1280);
    assert.equal(storyResolveCommentSheetTotal(true, false, 0, 15, 15), 15);
    assert.equal(storyResolveCommentSheetTotal(true, false, 0, 0, 0), 0);
    assert.equal(storyResolveCommentSheetTotal(true, false, 0, 0, 18), -1);
  });

  it('merges detail counts, preserves authoritative comment totals and local deltas against stale detail responses', () => {
    const store = new StoryActionCountStore();
    const cardA = makeStoryCard({ id: 'story_A', bvid: 'BV1A', aid: 101, likeCount: 0 });
    const cardB = makeStoryCard({ id: 'story_B', bvid: 'BV1B', aid: 102, likeCount: 99, replyCount: 20, favoriteCount: 30 });
    const list = [cardA, cardB];

    // App recommend card lacks reply/favorite initially; cardB already has both
    assert.equal(store.needsDetailMeta(cardA as never), true);
    assert.equal(store.needsDetailMeta(cardB as never), false);
    assert.equal(storyHasPendingActionMeta(cardA as never, false, false, false), true);
    assert.equal(storyHasPendingActionMeta(cardA as never, false, false, true), false);

    // Detail backfill populates like/reply/favorite and triggers visual update
    assert.equal(store.applyDetail(cardA as never, makeDetail({ bvid: 'BV1A', aid: 101, likeCount: 4200, replyCount: 356, favoriteCount: 12800 }) as never), true);
    assert.equal(store.getLikeCount(cardA as never), 4200);
    assert.equal(store.getReplyCount(cardA as never), 356);
    assert.equal(store.getFavoriteCount(cardA as never), 12800);
    assert.equal(store.needsDetailMeta(cardA as never), false);

    // Authoritative comment sync matches strictly by oid without leaking to cardB
    const oidOf = (it: { aid: number; bvid: string }): string => (it.aid > 0 ? String(it.aid) : it.bvid);
    assert.equal(store.applyCommentServerTotal(list as never, '101', 410, false, oidOf as never), true);
    assert.equal(store.getReplyCount(cardA as never), 410);
    assert.equal(store.getReplyCount(cardB as never), 20);

    // Stale detail arriving later must NOT overwrite authoritative comment total or local like/fav deltas
    assert.equal(store.applyLocalLikeDelta(cardA as never, 1), true);
    assert.equal(store.applyLocalFavDelta(list as never, 'BV1A', 101, -1), true);
    assert.equal(store.getLikeCount(cardA as never), 4201);
    assert.equal(store.getFavoriteCount(cardA as never), 12799);
    assert.equal(store.applyDetail(cardA as never, makeDetail({ bvid: 'BV1A', aid: 101, likeCount: 4200, replyCount: 350, favoriteCount: 12800 }) as never), false);
    assert.equal(store.getLikeCount(cardA as never), 4201);
    assert.equal(store.getReplyCount(cardA as never), 410);
    assert.equal(store.getFavoriteCount(cardA as never), 12799);

    // Closed comments reset reply count to 0 and stay 0 even if card had old count
    assert.equal(store.applyCommentServerTotal(list as never, '102', 999, true, oidOf as never), true);
    assert.equal(store.getReplyCount(cardB as never), 0);

    // Unliking down to 0 stays 0 without falling back to stale item value
    const cardZero = makeStoryCard({ id: 'story_Z', bvid: 'BV1Z', aid: 103, likeCount: 1 });
    assert.equal(storyResolveActionCount(0, 1, true), 0);
    assert.equal(store.applyLocalLikeDelta(cardZero as never, -1), true);
    assert.equal(store.getLikeCount(cardZero as never), 0);

    // Zero detail never downgrades positive feed count
    const mergeZero = storyMergeDetailCount(0, 50, undefined, false);
    assert.equal(mergeZero.shouldUpdate, false);
    assert.equal(mergeZero.nextValue, 50);
  });

  it('wires feed parsers, PlayerPage/HomeRcmdCache handoffs, StoryCommentSheet callback, and reactive StoryPage rail', () => {
    const typesSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/Types.ets'), 'utf8');
    const feedSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliFeedApi.ets'), 'utf8');
    const cacheSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/HomeRcmdCache.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const sheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryCommentSheet.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');

    assert.equal(typesSrc.includes('replyCount?: number;'), true);
    assert.equal(typesSrc.includes('favoriteCount?: number;'), true);

    assert.equal(feedSrc.includes('parseOptionalCount(rawStoryReply)'), true);
    assert.equal(feedSrc.includes('parseOptionalCount(rawStoryFav)'), true);
    assert.equal(feedSrc.includes("'pull': (isInitialPull || safeDisplayId <= 1) ? '1' : '0'"), true);

    assert.equal(cacheSrc.includes('replyCount: src.replyCount'), true);
    assert.equal(cacheSrc.includes('favoriteCount: src.favoriteCount'), true);

    assert.equal(playerSrc.includes('replyCount: this.commentServerTotal > 0'), true);
    assert.equal(playerSrc.includes('favoriteCount: dNow !== null ? dNow.favoriteCount : undefined'), true);

    assert.equal(sheetSrc.includes('onServerTotalChange: (oid: string, total: number, closed: boolean) => void'), true);
    assert.equal(sheetSrc.includes('storyResolveCommentSheetTotal('), true);

    assert.equal(storySrc.includes("Text('评论')"), false, 'storyActionRail must not hardcode static comment label');
    assert.equal(storySrc.includes("Text('收藏')"), false, 'storyActionRail must not hardcode static favorite label');
    assert.equal(storySrc.includes("storyFormatActionLabel(this.slideReplyCount(item, this.itemMetaRev), '评论')"), true);
    assert.equal(storySrc.includes("storyFormatActionLabel(this.slideFavoriteCount(item, this.itemMetaRev), '收藏')"), true);
    assert.equal(storySrc.includes("storyFormatActionLabel(this.slideLikeCount(item, this.itemMetaRev), '点赞')"), true);
    assert.equal(storySrc.includes('onServerTotalChange: (oid: string, total: number, closed: boolean) =>'), true);
    assert.equal(storySrc.includes('fetchSlideDetailOnce('), true);
  });

  it('brother-entry & cross-wave #352 x #358: parses related video reply/favorite stats and keeps StoryCommentSheet block anchors', () => {
    const videoApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliVideoApi.ets'), 'utf8');
    const sheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryCommentSheet.ets'), 'utf8');
    assert.equal(videoApiSrc.includes("stat['reply'] !== undefined"), true);
    assert.equal(videoApiSrc.includes("stat['favorite'] !== undefined"), true);
    assert.equal(sheetSrc.includes('story_comment_block_btn_'), true);
    assert.equal(sheetSrc.includes('onServerTotalChange'), true);
  });
});


// ============================================================================
// Suite 53: FavoritesPage Horizontal Swipe Tab Switching & Gesture Guards (#364)
// ============================================================================
describe('Suite 53: FavoritesPage Horizontal Swipe Tab Switching & Gesture Guards (#364)', () => {
  it('maps all 4 favorites tab IDs and indices bidirectionally with safe fallbacks', () => {
    assert.deepEqual(FAV_TAB_IDS, ['folder', 'collected', 'bangumi', 'cinema']);
    assert.equal(resolveFavTabIndex('folder'), 0);
    assert.equal(resolveFavTabIndex('collected'), 1);
    assert.equal(resolveFavTabIndex('bangumi'), 2);
    assert.equal(resolveFavTabIndex('cinema'), 3);
    assert.equal(resolveFavTabIndex(''), 0);
    assert.equal(resolveFavTabIndex('unknown_tab'), 0);

    assert.equal(resolveFavTabId(0), 'folder');
    assert.equal(resolveFavTabId(1), 'collected');
    assert.equal(resolveFavTabId(2), 'bangumi');
    assert.equal(resolveFavTabId(3), 'cinema');
    assert.equal(resolveFavTabId(-3), 'folder');
    assert.equal(resolveFavTabId(99), 'cinema');
    assert.equal(resolveFavTabId(Number.NaN), 'folder');
    assert.equal(resolveFavTabId(2.8), 'bangumi');
  });

  it('rejects system-back edges, vertical/diagonal list scrolls, and modal-sheet drags while allowing horizontal swipes across device widths', () => {
    assert.equal(FAV_SWIPE_EDGE_GUARD_VP, 24);
    assert.equal(FAV_SWIPE_DIR_RATIO, 1.3);

    // System edge back gestures rejected on phone (390vp), foldable unfolded (720vp), and tablet (1100vp)
    for (const width of [390, 720, 1100]) {
      assert.equal(shouldRejectFavSwipePan(10, width, 40, 0, false), true);
      assert.equal(shouldRejectFavSwipePan(23.9, width, 40, 0, false), true);
      assert.equal(shouldRejectFavSwipePan(width - 10, width, -40, 0, false), true);
      assert.equal(shouldRejectFavSwipePan(width - 23.9, width, -40, 0, false), true);
      // Just inside the 24vp bezel is accepted on every form factor (no percentage deadzone bloat)
      assert.equal(shouldRejectFavSwipePan(26, width, 40, 5, false), false);
      assert.equal(shouldRejectFavSwipePan(width - 26, width, -40, 5, false), false);
    }

    // Vertical & diagonal list scrolls rejected
    assert.equal(shouldRejectFavSwipePan(180, 390, 0, -35, false), true);
    assert.equal(shouldRejectFavSwipePan(180, 390, 12, 10, false), true);
    assert.equal(shouldRejectFavSwipePan(180, 390, -12.9, 10, false), true);

    // Clear horizontal swipes accepted
    assert.equal(shouldRejectFavSwipePan(180, 390, -13, 10, false), false);
    assert.equal(shouldRejectFavSwipePan(180, 390, 36, -8, false), false);
    assert.equal(shouldRejectFavSwipePan(null, 390, -30, 4, false), false);

    // Modal create-folder sheet open always blocks background swipe
    assert.equal(shouldRejectFavSwipePan(180, 390, -50, 0, true), true);
  });

  it('computes clamped real-time dragProgress for SlidingSegment sync across all widths and boundaries', () => {
    assert.equal(computeFavDragProgress(0, -195, 390, 4), 0.5);
    assert.equal(computeFavDragProgress(1, -390, 390, 4), 2);
    assert.equal(computeFavDragProgress(2, 195, 390, 4), 1.5);
    assert.equal(computeFavDragProgress(1, -360, 720, 4), 1.5);

    // Overscroll clamps cleanly to [0, 3]
    assert.equal(computeFavDragProgress(0, 120, 390, 4), 0);
    assert.equal(computeFavDragProgress(3, -120, 390, 4), 3);

    // Invalid width falls back to 390vp; NaN offset holds current index
    assert.equal(computeFavDragProgress(1, -195, 0, 4), 1.5);
    assert.equal(computeFavDragProgress(2, Number.NaN, 390, 4), 2);
    assert.equal(computeFavDragProgress(Number.NaN, -50, 390, 4), 0);
  });

  it('filters intermediate multi-tab jump targets, selects animation mode, and guards post-swipe ghost clicks', () => {
    assert.equal(shouldAcceptFavSwiperTarget(-1, 2), true);
    assert.equal(shouldAcceptFavSwiperTarget(3, 1), false);
    assert.equal(shouldAcceptFavSwiperTarget(3, 2), false);
    assert.equal(shouldAcceptFavSwiperTarget(3, 3), true);

    assert.equal(shouldUseFastFavTabAnimation(0, 1), false);
    assert.equal(shouldUseFastFavTabAnimation(2, 1), false);
    assert.equal(shouldUseFastFavTabAnimation(0, 2), true);
    assert.equal(shouldUseFastFavTabAnimation(0, 3), true);
    assert.equal(shouldUseFastFavTabAnimation(3, 0), true);

    assert.equal(FAV_SWIPE_CLICK_GUARD_MS, 180);
    assert.equal(isFavSwipeClickBlocked(true, 0, 1000), true);
    assert.equal(isFavSwipeClickBlocked(false, 0, 100), false);
    assert.equal(isFavSwipeClickBlocked(false, 1000, 1179), true);
    assert.equal(isFavSwipeClickBlocked(false, 1000, 1180), false);
    assert.equal(isFavSwipeClickBlocked(false, 1000, 950), false);
  });

  it('enforces FavoritesPage Swiper wiring, decoupled bangumi/cinema panes, pure ID keys, and preserved QA anchors', () => {
    const favSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/FavoritesPage.ets'), 'utf8');

    // Swiper + SlidingSegment dragProgress + gesture guards + lifecycle reset
    assert.equal(favSrc.includes('Swiper(this.tabSwiperCtrl)'), true);
    assert.equal(favSrc.includes('dragProgress: this.dragProgress'), true);
    assert.equal(favSrc.includes('.onGestureRecognizerJudgeBegin('), true);
    assert.equal(favSrc.includes('.onGestureSwipe('), true);
    assert.equal(favSrc.includes('.onAnimationStart('), true);
    assert.equal(favSrc.includes('.onAnimationEnd('), true);
    assert.equal(favSrc.includes('.onChange('), true);
    assert.equal(favSrc.includes('.onHidden('), true);
    assert.equal(favSrc.includes('shouldRejectFavSwipePan('), true);
    assert.equal(favSrc.includes('computeFavDragProgress('), true);
    assert.equal(favSrc.includes('isSwipeClickBlocked()'), true);

    // Decoupled 4 panes & independent bangumi/cinema footers + Hero IDs (no cross-pane contamination)
    assert.equal(favSrc.includes('this.folderTabPane()'), true);
    assert.equal(favSrc.includes('this.collectedTabPane()'), true);
    assert.equal(favSrc.includes('this.bangumiTabPane()'), true);
    assert.equal(favSrc.includes('this.cinemaTabPane()'), true);
    assert.equal(favSrc.includes('bangumiListFooter()'), true);
    assert.equal(favSrc.includes('cinemaListFooter()'), true);
    assert.equal(favSrc.includes('followListFooter('), false, 'Legacy shared activeTab-dependent followListFooter must be removed');
    assert.equal(favSrc.includes("'hl_fav_bgm_'") && favSrc.includes("'hl_fav_cin_'"), true);

    // Pure stable ForEach keys (no cover URL, mediaCount, or progressSec concatenation)
    assert.equal(favSrc.includes("'fav_folder_' + String(f.id)"), true);
    assert.equal(favSrc.includes("f.cover + '_' + f.mediaCount"), false);
    assert.equal(favSrc.includes("'bgm_' + item.id") && favSrc.includes("'cin_' + item.id"), true);
    assert.equal(favSrc.includes("item.id + '_' + item.progressSec"), false);

    // Preserved & added QA anchors + real-time sync hooks
    for (const anchor of [
      'fav_tab_segment',
      'fav_create_folder_btn',
      'fav_tab_swiper',
      'fav_pane_folder',
      'fav_pane_collected',
      'fav_pane_bangumi',
      'fav_pane_cinema',
      'fav_folder_list',
      'fav_collected_list',
      'fav_bangumi_list',
      'fav_cinema_list'
    ]) {
      assert.equal(favSrc.includes(`'${anchor}'`), true, `FavoritesPage missing QA anchor '${anchor}'`);
    }
    assert.equal(StorageKeys.SEASON_FAV_TICK, 'seasonFavTick');
    assert.equal(
      favSrc.includes("'bangumiFollowTick'") &&
      (favSrc.includes("'seasonFavTick'") || favSrc.includes('StorageKeys.SEASON_FAV_TICK')) &&
      favSrc.includes("'mineAssetsTick'"),
      true
    );
  });

  it('cross-ticket #364 x #375: FavoritesPage SlidingSegment dragProgress coexists cleanly with minimal-reveal scroll', () => {
    const segSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/SlidingSegment.ets'), 'utf8');
    const favSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/FavoritesPage.ets'), 'utf8');
    assert.equal(favSrc.includes('dragProgress: this.dragProgress'), true);
    assert.equal(segSrc.includes('computeSegmentScrollTarget(') && segSrc.includes('this.dragProgress >= 0 && !this.scrollable'), true);
  });
});


describe('Suite 54: Search History Single Delete, Edit/Rename, Persistence & Long-Press Guard (#372)', () => {
  it('normalizes, parses, deduplicates, adds, and caps search history cleanly', () => {
    assert.deepEqual(normalizeSearchHistoryList(null), []);
    assert.deepEqual(normalizeSearchHistoryList('not-an-array'), []);
    assert.deepEqual(parseSearchHistoryJson(''), []);
    assert.deepEqual(parseSearchHistoryJson('{broken json'), []);
    assert.deepEqual(
      normalizeSearchHistoryList(['  鸿蒙  ', '', '   ', 123 as unknown as string, 'B站', '鸿蒙', '科技']),
      ['鸿蒙', 'B站', '科技']
    );

    let list: string[] = [];
    for (let i = 1; i <= 20; i++) {
      list = addSearchHistoryItem(list, `kw_${i}`);
    }
    assert.equal(list.length, SEARCH_HISTORY_MAX_ITEMS);
    assert.equal(list[0], 'kw_20');
    assert.equal(list[list.length - 1], 'kw_5');

    const promoted = addSearchHistoryItem(list, '  kw_10  ');
    assert.equal(promoted.length, SEARCH_HISTORY_MAX_ITEMS);
    assert.equal(promoted[0], 'kw_10');
    assert.equal(promoted.filter(x => x === 'kw_10').length, 1);
    assert.deepEqual(addSearchHistoryItem(promoted, '   '), promoted);
  });

  it('removes single search history items in place and preserves remaining order', () => {
    const base = ['鸿蒙NEXT', '鬼畜', '数码测评', '番剧推荐'];
    assert.deepEqual(removeSearchHistoryItem(base, '鬼畜'), ['鸿蒙NEXT', '数码测评', '番剧推荐']);
    assert.deepEqual(removeSearchHistoryItem(base, '鸿蒙NEXT'), ['鬼畜', '数码测评', '番剧推荐']);
    assert.deepEqual(removeSearchHistoryItem(base, '番剧推荐'), ['鸿蒙NEXT', '鬼畜', '数码测评']);
    assert.deepEqual(removeSearchHistoryItem(base, '不存在'), base);
    assert.deepEqual(removeSearchHistoryItem(base, '   '), base);
    assert.deepEqual(removeSearchHistoryItem(['仅此一条'], '仅此一条'), []);
  });

  it('updates single search history items in place, merges duplicates, and guards blank/missing inputs', () => {
    const base = ['鸿蒙', '鬼畜', '数码'];

    const renamed = updateSearchHistoryItem(base, '鬼畜', '  鬼畜全明星  ');
    assert.equal(renamed.status, 'updated');
    assert.equal(renamed.changed, true);
    assert.deepEqual(renamed.list, ['鸿蒙', '鬼畜全明星', '数码']);

    // Editing a later item to match an earlier existing item keeps the more recent (earlier) slot without duplicates
    const mergedLaterToEarlier = updateSearchHistoryItem(base, '数码', '鸿蒙');
    assert.equal(mergedLaterToEarlier.status, 'merged');
    assert.equal(mergedLaterToEarlier.changed, true);
    assert.deepEqual(mergedLaterToEarlier.list, ['鸿蒙', '鬼畜']);

    // Editing an earlier item to match a later existing item keeps the earlier slot and drops the trailing duplicate
    const mergedEarlierToLater = updateSearchHistoryItem(base, '鸿蒙', '数码');
    assert.equal(mergedEarlierToLater.status, 'merged');
    assert.equal(mergedEarlierToLater.changed, true);
    assert.deepEqual(mergedEarlierToLater.list, ['数码', '鬼畜']);

    const unchanged = updateSearchHistoryItem(base, '鬼畜', '  鬼畜 ');
    assert.equal(unchanged.status, 'unchanged');
    assert.equal(unchanged.changed, false);
    assert.deepEqual(unchanged.list, base);

    const blank = updateSearchHistoryItem(base, '鬼畜', '   ');
    assert.equal(blank.status, 'empty');
    assert.equal(blank.changed, false);
    assert.deepEqual(blank.list, base);

    const missing = updateSearchHistoryItem(base, '不存在', '新词');
    assert.equal(missing.status, 'not_found');
    assert.equal(missing.changed, false);
    assert.deepEqual(missing.list, base);
  });

  it('auto-exits edit mode on empty history and suppresses post-long-press click leakage', () => {
    assert.equal(resolveHistoryEditModeAfterMutation(['鸿蒙'], true), true);
    assert.equal(resolveHistoryEditModeAfterMutation([], true), false);
    assert.equal(resolveHistoryEditModeAfterMutation(['鸿蒙'], false), false);

    assert.equal(shouldSuppressHistoryTapAfterLongPress(0, 1000), false);
    assert.equal(shouldSuppressHistoryTapAfterLongPress(1000, 1120), true);
    assert.equal(shouldSuppressHistoryTapAfterLongPress(1000, 1599), true);
    assert.equal(shouldSuppressHistoryTapAfterLongPress(1000, 1600), false);
    assert.equal(shouldSuppressHistoryTapAfterLongPress(1000, 2000), false);

    // Chip text max width strictly reserves edit-mode badge + paddings + right margin across all screen classes
    const cases = [
      { winW: 326, pad: 12 },
      { winW: 390, pad: 16 },
      { winW: 436, pad: 16 },
      { winW: 700, pad: 20 },
      { winW: 1080, pad: 24 }
    ];
    for (const c of cases) {
      const flexW = c.winW - c.pad * 2;
      const normalTextW = computeSearchHistoryTextMaxWidth(c.winW, c.pad, false);
      const editTextW = computeSearchHistoryTextMaxWidth(c.winW, c.pad, true);
      assert.ok(editTextW < normalTextW, `editTextW must reserve badge width for winW=${c.winW}`);
      assert.ok(normalTextW + 26 + 8 <= flexW, `normal chip must not overflow flexW=${flexW}`);
      assert.ok(editTextW + 42 + 8 <= flexW, `edit chip + xmark badge must not overflow flexW=${flexW}`);
    }
  });

  it('persists add, single delete, single edit, and clearAll synchronously through PrefsStore', () => {
    const store = new Map<string, string>();
    let flushSyncCalls = 0;
    const mockPref = {
      getSync: (k: string, def: string) => (store.has(k) ? store.get(k)! : def),
      putSync: (k: string, v: string) => { store.set(k, v); },
      flush: () => Promise.resolve(),
      flushSync: () => { flushSyncCalls += 1; }
    };
    const prefsAny = PrefsStore as unknown as Record<string, unknown>;
    const prevPref = prefsAny['pref'];
    try {
      prefsAny['pref'] = mockPref;
      assert.deepEqual(PrefsStore.loadSearchHistory(), []);

      PrefsStore.addSearchHistory('黑神话');
      PrefsStore.addSearchHistory('鸿蒙开发');
      PrefsStore.addSearchHistory('数码评测');
      assert.deepEqual(PrefsStore.loadSearchHistory(), ['数码评测', '鸿蒙开发', '黑神话']);
      assert.equal(flushSyncCalls, 3);

      const afterDelete = PrefsStore.removeSearchHistory('鸿蒙开发');
      assert.deepEqual(afterDelete, ['数码评测', '黑神话']);
      assert.deepEqual(PrefsStore.loadSearchHistory(), ['数码评测', '黑神话']);
      assert.equal(flushSyncCalls, 4);

      const afterEdit = PrefsStore.updateSearchHistory('黑神话', '黑神话悟空');
      assert.equal(afterEdit.status, 'updated');
      assert.deepEqual(afterEdit.list, ['数码评测', '黑神话悟空']);
      assert.deepEqual(PrefsStore.loadSearchHistory(), ['数码评测', '黑神话悟空']);
      assert.equal(flushSyncCalls, 5);

      const noChange = PrefsStore.updateSearchHistory('黑神话悟空', '   ');
      assert.equal(noChange.status, 'empty');
      assert.equal(flushSyncCalls, 5);

      PrefsStore.clearSearchHistory();
      assert.deepEqual(PrefsStore.loadSearchHistory(), []);
      assert.equal(flushSyncCalls, 6);
    } finally {
      prefsAny['pref'] = prevPref;
    }
  });

  it('locks down SearchPage & SearchHistorySheet contracts, stable ForEach keys, sheet options, and QA anchors', () => {
    const searchSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/search/SearchPage.ets'), 'utf8');
    const sheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/search/SearchHistorySheet.ets'), 'utf8');
    const helpersSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/search/SearchHistoryHelpers.ets'), 'utf8');
    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');

    // Stable key without index or mutable counts
    assert.equal(searchSrc.includes('}, (kw: string) => kw)'), true);
    // Long-press gesture + click suppression + independent SheetType.BOTTOM with keyboardAvoidMode
    assert.equal(searchSrc.includes('LongPressGesture({ repeat: false, duration: 420 })'), true);
    assert.equal(searchSrc.includes('shouldSuppressHistoryTapAfterLongPress('), true);
    assert.equal(searchSrc.includes('opts.preferType = SheetType.BOTTOM;'), true);
    assert.equal(searchSrc.includes('SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE'), true);
    assert.equal(searchSrc.includes('this.closedHistorySheetOpts'), true);
    assert.equal(searchSrc.includes('PrefsStore.removeSearchHistory('), true);
    assert.equal(searchSrc.includes('PrefsStore.updateSearchHistory('), true);
    assert.equal(prefsSrc.includes('static removeSearchHistory('), true);
    assert.equal(prefsSrc.includes('static updateSearchHistory('), true);

    const searchAnchors = [
      'search_history_section',
      'search_history_edit_btn',
      'search_history_clear_btn',
      'search_history_edit_clear_btn',
      'search_history_done_btn',
      'search_history_edit_hint',
      'search_history_chip_'
    ];
    for (const anchor of searchAnchors) {
      assert.equal(searchSrc.includes(`'${anchor}'`), true, `SearchPage missing QA anchor: ${anchor}`);
    }

    const sheetAnchors = [
      'search_history_sheet_root',
      'search_history_sheet_fill_btn',
      'search_history_sheet_rename_btn',
      'search_history_sheet_copy_btn',
      'search_history_sheet_batch_btn',
      'search_history_sheet_delete_btn',
      'search_history_sheet_cancel_btn',
      'search_history_rename_back_btn',
      'search_history_rename_input',
      'search_history_rename_clear_btn',
      'search_history_rename_cancel_btn',
      'search_history_rename_save_btn'
    ];
    for (const anchor of sheetAnchors) {
      assert.equal(sheetSrc.includes(`'${anchor}'`), true, `SearchHistorySheet missing QA anchor: ${anchor}`);
    }

    // Zero literal emoji / decorative symbols gate
    const emojiRe = /[\u2600-\u27BF]|[\uD800-\uDBFF][\uDC00-\uDFFF]/;
    assert.equal(emojiRe.test(helpersSrc), false, 'SearchHistoryHelpers must not contain literal emoji');
    assert.equal(emojiRe.test(sheetSrc), false, 'SearchHistorySheet must not contain literal emoji');
    assert.equal(emojiRe.test(searchSrc), false, 'SearchPage must not contain literal emoji');
  });

  it('cross-wave #372 x #358: SearchPage preserves BlockUserCoordinator wiring alongside history edit/rename sheet', () => {
    const searchSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/search/SearchPage.ets'), 'utf8');
    assert.equal(searchSrc.includes('BlockUserCoordinator.requestBlockUser('), true);
    assert.equal(searchSrc.includes('SearchHistorySheetContent('), true);
  });
});


describe('Suite 55: SlidingSegment Minimal-Reveal Scroll & Player Info Tabs Stability (#375)', () => {
  it('keeps an already-visible player info tab (e.g. related) stationary instead of jumping to center', () => {
    // Exact measured geometry from Pura 90 Pro Max immersive 120% overflow:
    // [简介 (0..42.6), 评论 690 (44.0..112.6), 推荐 (114.0..156.6), AI 总结 (158.1..216.4)]
    // viewportW = 204.8vp, trackPad = 3.5vp -> innerViewW = 197.8vp, contentW = 216.4vp, maxScroll = 18.6vp
    const relatedAtStart = computeSegmentScrollTarget({
      itemX: 114.0,
      itemW: 42.6,
      viewportW: 204.8,
      contentW: 216.4,
      trackPad: 3.5,
      currentScrollX: 0
    });
    assert.equal(relatedAtStart, null, 'fully visible 推荐 tab must not jump toward capsule center');

    // Tapping clipped AI 总结 at the right reveals it cleanly at exact maxScroll (no overscroll)
    const aiTarget = computeSegmentScrollTarget({
      itemX: 158.1,
      itemW: 58.3,
      viewportW: 204.8,
      contentW: 216.4,
      trackPad: 3.5,
      currentScrollX: 0
    });
    assert.ok(aiTarget !== null && Math.abs(aiTarget - 18.6) < 0.01);

    // Once scrolled to maxScroll = 18.6, tapping visible 推荐 again still stays stationary
    const relatedAtEnd = computeSegmentScrollTarget({
      itemX: 114.0,
      itemW: 42.6,
      viewportW: 204.8,
      contentW: 216.4,
      trackPad: 3.5,
      currentScrollX: 18.6
    });
    assert.equal(relatedAtEnd, null);

    // Tapping clipped 简介 on the left scrolls back cleanly to 0
    const introTarget = computeSegmentScrollTarget({
      itemX: 0,
      itemW: 42.6,
      viewportW: 204.8,
      contentW: 216.4,
      trackPad: 3.5,
      currentScrollX: 18.6
    });
    assert.equal(introTarget, 0);
  });

  it('never triggers scrollTo when content fits without overflow, and resets stale scroll offsets after shrink', () => {
    // All 4 tabs fit inside capsule (contentW = 200 <= innerViewW = 200)
    assert.equal(
      computeSegmentScrollTarget({
        itemX: 160,
        itemW: 40,
        viewportW: 207,
        contentW: 200,
        trackPad: 3.5,
        currentScrollX: 0
      }),
      null
    );

    // After switching videos and comment label shrinks so maxScroll drops to 0, stale scrollX resets to 0
    assert.equal(
      computeSegmentScrollTarget({
        itemX: 160,
        itemW: 40,
        viewportW: 207,
        contentW: 200,
        trackPad: 3.5,
        currentScrollX: 28
      }),
      0
    );

    // Unmeasured / malformed dimensions return null safely
    assert.equal(
      computeSegmentScrollTarget({
        itemX: 100,
        itemW: 40,
        viewportW: 0,
        contentW: 200,
        trackPad: 3.5,
        currentScrollX: 0
      }),
      null
    );
    assert.equal(
      computeSegmentScrollTarget({
        itemX: 100,
        itemW: 40,
        viewportW: 220,
        contentW: 0,
        trackPad: 3.5,
        currentScrollX: 0
      }),
      null
    );
    assert.equal(
      computeSegmentScrollTarget({
        itemX: Number.NaN,
        itemW: 40,
        viewportW: 220,
        contentW: 300,
        trackPad: 3.5,
        currentScrollX: 0
      }),
      null
    );
  });

  it('handles long brother tab strips (ShellTopBar/UpSpace) with minimal reveal, strict clamp, and ultra-wide item safety', () => {
    // Long strip: viewportW = 308, trackPad = 4 -> innerViewW = 300, contentW = 900, maxScroll = 600
    // 1. Interior visible tab stays put
    assert.equal(
      computeSegmentScrollTarget({
        itemX: 160,
        itemW: 52,
        viewportW: 308,
        contentW: 900,
        trackPad: 4,
        currentScrollX: 0
      }),
      null
    );

    // 2. Tab obscured by right fade chevron (innerRightFade = 22 -> visibleRight = 278) nudges minimally
    const rightEdgeNudge = computeSegmentScrollTarget({
      itemX: 242,
      itemW: 52,
      viewportW: 308,
      contentW: 900,
      trackPad: 4,
      currentScrollX: 0
    });
    assert.ok(rightEdgeNudge !== null && rightEdgeNudge > 0 && rightEdgeNudge < 30,
      'must nudge minimally to clear right fade instead of jumping to center');

    // 3. Offscreen programmatic selection brings tab cleanly into view within [0, maxScroll]
    const offscreenRight = computeSegmentScrollTarget({
      itemX: 650,
      itemW: 52,
      viewportW: 308,
      contentW: 900,
      trackPad: 4,
      currentScrollX: 0
    });
    assert.ok(offscreenRight !== null && offscreenRight >= 402 && offscreenRight <= 440);

    // 4. Last tab clamps strictly to maxScroll (600) with zero overscroll
    assert.equal(
      computeSegmentScrollTarget({
        itemX: 848,
        itemW: 52,
        viewportW: 308,
        contentW: 900,
        trackPad: 4,
        currentScrollX: 0
      }),
      600
    );

    // 5. Degenerate ultra-wide item wider than innerViewW anchors its left edge so label prefix stays readable
    assert.equal(
      computeSegmentScrollTarget({
        itemX: 120,
        itemW: 240,
        viewportW: 208,
        contentW: 400,
        trackPad: 4,
        currentScrollX: 0
      }),
      120
    );
  });

  it('enforces SlidingSegment scroll safety and minWidth:0 flex constraints across all player header variants', () => {
    const segSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/SlidingSegment.ets'), 'utf8');
    const hdrSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPanelHeader.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');

    assert.equal(segSrc.includes('computeSegmentScrollTarget('), true);
    assert.equal(segSrc.includes('canOverScroll: false'), true);
    assert.equal(segSrc.includes('.align(Alignment.Start)'), true);
    assert.equal(segSrc.includes('box.w * 0.5 - this.viewportW * 0.5'), false,
      'old unconditional centering formula must not remain in SlidingSegment');

    // PlayerDualBottomHeader & PlayerPage classic header both guard layoutWeight(1) with constraintSize({ minWidth: 0 })
    const dualHeaderBlock = hdrSrc.slice(hdrSrc.indexOf('export struct PlayerDualBottomHeader'));
    assert.equal(dualHeaderBlock.includes('.constraintSize({ minWidth: 0 })'), true);
    const classicIdx = playerSrc.indexOf('options: this.panelTabDisplay,');
    assert.ok(classicIdx > 0);
    const classicTail = playerSrc.slice(classicIdx, classicIdx + 650);
    assert.equal(classicTail.includes('.constraintSize({ minWidth: 0 })'), true);
  });

  it('cross-wave #375 x #416 & brother audit: preserves stableGlass props in SlidingSegment and minWidth:0 across UpSpace scrollable strips', () => {
    const segSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/SlidingSegment.ets'), 'utf8');
    const upSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/up/UpSpacePage.ets'), 'utf8');
    assert.equal(segSrc.includes('@Prop stableGlass: boolean = false;'), true);
    assert.equal(segSrc.includes('@Prop glassOpacity: number = 1;'), true);
    assert.equal(segSrc.includes('computeSegmentScrollTarget('), true);
    const minWidthMatches = upSrc.match(/\.constraintSize\(\{ minWidth: 0 \}\)/g) ?? [];
    assert.ok(minWidthMatches.length >= 4, 'UpSpacePage scrollable SlidingSegment wrappers must enforce minWidth: 0');
  });
});

// ============================================================================
// Suite 56: BigImage onComplete loadingStatus=0 Guard, Hero Retarget Dedupe & Size LRU (#347)
// ============================================================================
describe('Suite 56: BigImage onComplete loadingStatus=0 Guard, Hero Retarget Dedupe & Size LRU (#347)', () => {
  it('never trusts ArkUI loadingStatus=0 fullscreen contentWidth/contentHeight in main or thumb callbacks', () => {
    // Reproduces #347 live hilog trace: 2556x1179 wide screenshot reports cw=1308, ch=2880 on loadingStatus=0
    const mainSt0WithPrev = resolveBigImageMainCompleteSize(2556, 1179, 1308, 2880, 0, false, true);
    assert.equal(mainSt0WithPrev.isDecoded, false);
    assert.equal(mainSt0WithPrev.usedDrawnSize, false);
    assert.equal(mainSt0WithPrev.width, 0);
    assert.equal(mainSt0WithPrev.height, 0);

    // Without prior thumb size, loadingStatus=0 falls back to true raw source size (not 1308x2880)
    const mainSt0NoPrev = resolveBigImageMainCompleteSize(2556, 1179, 1308, 2880, 0, false, false);
    assert.equal(mainSt0NoPrev.isDecoded, false);
    assert.equal(mainSt0NoPrev.usedDrawnSize, false);
    assert.equal(mainSt0NoPrev.width, 2556);
    assert.equal(mainSt0NoPrev.height, 1179);

    // EXIF 90/270-degree rotated original photo swaps raw axes on loadingStatus=0
    const mainSt0ExifSwap = resolveBigImageMainCompleteSize(4000, 3000, 1308, 2880, 0, true, false);
    assert.equal(mainSt0ExifSwap.width, 3000);
    assert.equal(mainSt0ExifSwap.height, 4000);

    // loadingStatus=1 accepts true ImageFit.Contain drawn contentWidth/contentHeight
    const mainSt1 = resolveBigImageMainCompleteSize(2556, 1179, 1308, 603, 1, false, true);
    assert.equal(mainSt1.isDecoded, true);
    assert.equal(mainSt1.usedDrawnSize, true);
    assert.equal(mainSt1.width, 1308);
    assert.equal(mainSt1.height, 603);

    // loadingStatus=1 with zero contentWidth falls back cleanly to oriented raw dimensions
    const mainSt1Fallback = resolveBigImageMainCompleteSize(4000, 3000, 0, 0, 1, true, true);
    assert.equal(mainSt1Fallback.isDecoded, true);
    assert.equal(mainSt1Fallback.usedDrawnSize, false);
    assert.equal(mainSt1Fallback.width, 3000);
    assert.equal(mainSt1Fallback.height, 4000);

    // Thumb underlay loadingStatus=0 must also ignore bogus 1308x2880 and use 720x332 source size
    const thumbSt0 = resolveBigImageThumbCompleteSize(720, 332, 1308, 2880, 0);
    assert.equal(thumbSt0.isDecoded, false);
    assert.equal(thumbSt0.usedDrawnSize, false);
    assert.equal(thumbSt0.width, 720);
    assert.equal(thumbSt0.height, 332);

    const thumbSt1 = resolveBigImageThumbCompleteSize(720, 332, 1308, 603, 1);
    assert.equal(thumbSt1.isDecoded, true);
    assert.equal(thumbSt1.usedDrawnSize, true);
    assert.equal(thumbSt1.width, 1308);
    assert.equal(thumbSt1.height, 603);
  });

  it('guards thumb aspect updates, Hero retarget dedupe, and bounded LRU natural size cache', () => {
    // Thumb update policy: accept first size, ignore same-ratio st=1, accept EXIF-rotated st=1, ignore after hdLoaded
    assert.equal(shouldApplyBigImageThumbSize(0, 0, 720, 332, false, false), true);
    assert.equal(shouldApplyBigImageThumbSize(720, 332, 1308, 603, true, false), false);
    assert.equal(shouldApplyBigImageThumbSize(4000, 3000, 1308, 1744, true, false), true);
    assert.equal(shouldApplyBigImageThumbSize(4000, 3000, 1308, 1744, false, false), false);
    assert.equal(shouldApplyBigImageThumbSize(720, 332, 1308, 1744, true, true), false);

    // Hero retarget policy: never race before 16ms open animation starts; skip within 1.5vp when radius=0
    assert.equal(shouldRetargetHeroImageBox(71, 579, 84, 84, 8, 0, 325, 374, 172, false), false);
    assert.equal(shouldRetargetHeroImageBox(0, 325, 374, 172, 0, 0, 325.3, 374, 172.8, true), false);
    assert.equal(shouldRetargetHeroImageBox(0, 325, 374, 172, 8, 0, 325, 374, 172, true), true);
    assert.equal(shouldRetargetHeroImageBox(0, 224, 374, 374, 0, 0, 325, 374, 172, true), true);

    // Bounded LRU cache refreshes recency on get and evicts oldest entry
    const cache = new BigImageSizeCache(2);
    cache.record('', 100, 100);
    cache.record('https://example.com/bad.jpg', 0, 100);
    assert.equal(cache.size(), 0);
    cache.record('https://example.com/a.jpg', 720, 332);
    cache.record('https://example.com/b.jpg', 1080, 1920);
    assert.deepEqual(cache.get('https://example.com/a.jpg'), { width: 720, height: 332 });
    cache.record('https://example.com/c.jpg', 800, 800);
    assert.equal(cache.size(), 2);
    assert.equal(cache.get('https://example.com/b.jpg'), null);
    assert.deepEqual(cache.get('https://example.com/a.jpg'), { width: 720, height: 332 });
    assert.deepEqual(cache.get('https://example.com/c.jpg'), { width: 800, height: 800 });
  });

  it('wires BigImageZoomPane, CommentPicHelper, HeroTransition, and Index to shared #347 size rules', () => {
    const paneSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/BigImageZoomPane.ets'), 'utf8');
    const helperSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/CommentPicHelper.ets'), 'utf8');
    const heroSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/HeroTransition.ets'), 'utf8');
    const indexSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/pages/Index.ets'), 'utf8');

    assert.equal(paneSrc.includes('resolveBigImageMainCompleteSize('), true, 'BigImageZoomPane must delegate main onComplete sizing');
    assert.equal(paneSrc.includes('resolveBigImageThumbCompleteSize('), true, 'BigImageZoomPane must delegate thumb onComplete sizing');
    assert.equal(paneSrc.includes('shouldApplyBigImageThumbSize('), true, 'BigImageZoomPane must guard thumb size updates');
    assert.equal(helperSrc.includes('HeroTransition.recordImageNaturalSize('), true, 'CommentImageStrip must pre-record natural image sizes');
    assert.equal(heroSrc.includes('BigImageSizeCache'), true, 'HeroTransition must back size cache with BigImageSizeCache');
    assert.equal(indexSrc.includes('HeroTransition.getCachedImageNaturalSize('), true, 'Index must seed Hero open target from cached natural size');
    assert.equal(indexSrc.includes('shouldRetargetHeroImageBox('), true, 'Index must guard Hero retargeting via shouldRetargetHeroImageBox');
    assert.equal(indexSrc.includes('this.bigImgHeroOpenStarted = false;'), true, 'Index must reset bigImgHeroOpenStarted cleanly');
  });
});

// ============================================================================
// Suite 57: Outer-List Sub-Reply Preview Card, Normalization, AI Folding & 4-Surface Unification (#366)
// ============================================================================
describe('Suite 57: Outer-List Sub-Reply Preview Card, Normalization, AI Folding & 4-Surface Unification (#366)', () => {
  const mkPreviewSub = (
    rpid: string,
    content: string,
    opts?: {
      mid?: number;
      uname?: string;
      isUpOwner?: boolean;
      images?: string[];
      aiBotScore?: number;
      aiBotReason?: string;
      aiBotRuleHit?: boolean;
    }
  ): CommentItem => ({
    rpid,
    oid: '10086',
    type: 1,
    mid: opts?.mid ?? 200,
    uname: opts?.uname ?? ('User' + rpid),
    avatar: '',
    level: 4,
    content,
    likeCount: 5,
    replyCount: 0,
    isLiked: false,
    ctime: 1700000000,
    location: '',
    isTop: false,
    isUpOwner: opts?.isUpOwner ?? false,
    subReplies: [],
    images: opts?.images,
    aiBotScore: opts?.aiBotScore,
    aiBotReason: opts?.aiBotReason,
    aiBotRuleHit: opts?.aiBotRuleHit
  });

  it('normalizes commentSubPreviewCount tiers (0 | 2 | 3), defaults to 2, and routes strictly to filter domain', () => {
    assert.equal(normalizeCommentSubPreviewCount(undefined), COMMENT_SUB_PREVIEW_DEFAULT);
    assert.equal(normalizeCommentSubPreviewCount(null), COMMENT_SUB_PREVIEW_DEFAULT);
    assert.equal(normalizeCommentSubPreviewCount(Number.NaN), COMMENT_SUB_PREVIEW_DEFAULT);
    assert.equal(normalizeCommentSubPreviewCount(0), COMMENT_SUB_PREVIEW_OFF);
    assert.equal(normalizeCommentSubPreviewCount(-3), COMMENT_SUB_PREVIEW_OFF);
    assert.equal(normalizeCommentSubPreviewCount(1), COMMENT_SUB_PREVIEW_DEFAULT);
    assert.equal(normalizeCommentSubPreviewCount(2), COMMENT_SUB_PREVIEW_DEFAULT);
    assert.equal(normalizeCommentSubPreviewCount(3), COMMENT_SUB_PREVIEW_MAX);
    assert.equal(normalizeCommentSubPreviewCount(9), COMMENT_SUB_PREVIEW_MAX);

    assert.equal(commentSubPreviewSettingValueText(0), '关闭');
    assert.equal(commentSubPreviewSettingValueText(2), '预览 2 条');
    assert.equal(commentSubPreviewSettingValueText(3), '预览 3 条');
    assert.equal(commentSubPreviewSettingValueText(undefined), '预览 2 条');

    const def = defaultAppSettings();
    assert.equal(def.commentSubPreviewCount, 2);
    assert.equal(classifyPrefsFieldDomain('commentSubPreviewCount'), 'filter');

    const dom = computeChangedPrefsDomains(
      { ...def, commentSubPreviewCount: 2 },
      { ...def, commentSubPreviewCount: 3 }
    );
    assert.equal(dom.filter, true);
    assert.equal(dom.appearance, false);
    assert.equal(dom.playback, false);
    assert.equal(dom.danmaku, false);
    assert.equal(dom.general, false);

    const prevSaved = PrefsStore.settings();
    try {
      const s = PrefsStore.settings();
      s.commentSubPreviewCount = 99;
      PrefsStore.saveSettings(s);
      assert.equal(PrefsStore.settings().commentSubPreviewCount, 3);
      assert.equal(AppStorage.get('commentSubPreviewCount'), 3);

      const off = PrefsStore.settings();
      off.commentSubPreviewCount = 0;
      PrefsStore.saveSettings(off);
      assert.equal(PrefsStore.settings().commentSubPreviewCount, 0);
      assert.equal(AppStorage.get('commentSubPreviewCount'), 0);
    } finally {
      PrefsStore.saveSettings(prevSaved);
    }
  });

  it('resolves outer preview truncation, deduplication, UP-replied labels, and graceful degradation', () => {
    const s1 = mkPreviewSub('101', '第一条楼中楼');
    const s2 = mkPreviewSub('102', '第二条楼中楼', { mid: 888, uname: 'UP本人' });
    const s3 = mkPreviewSub('103', '第三条楼中楼');
    const sDup = mkPreviewSub('102', '重复项');

    const emptyPlan = resolveSubReplyPreviewPlan([], 0, 2, false, 888);
    assert.equal(emptyPlan.visible, false);
    assert.equal(emptyPlan.hasPreviewItems, false);
    assert.equal(emptyPlan.entryLabel, '');

    const p2 = resolveSubReplyPreviewPlan([s1, s2, s3], 12, 2, false, 888);
    assert.equal(p2.visible, true);
    assert.equal(p2.hasPreviewItems, true);
    assert.equal(p2.totalCount, 12);
    assert.equal(p2.upReplied, true);
    assert.deepEqual(p2.previewItems.map((x) => x.rpid), ['101', '102']);
    assert.equal(p2.entryLabel, 'UP主等人共 12 条回复');

    const p3 = resolveSubReplyPreviewPlan([s1, s2, sDup, s3], 3, 3, false, 999);
    assert.deepEqual(p3.previewItems.map((x) => x.rpid), ['101', '102', '103']);
    assert.equal(p3.upReplied, false);
    assert.equal(p3.entryLabel, '共 3 条回复');

    const pOff = resolveSubReplyPreviewPlan([s1, s2], 5, 0, true, 888);
    assert.equal(pOff.visible, true);
    assert.equal(pOff.hasPreviewItems, false);
    assert.equal(pOff.previewItems.length, 0);
    assert.equal(pOff.entryLabel, 'UP主等人共 5 条回复');

    const pNoSubs = resolveSubReplyPreviewPlan([], 1, 2, true, 888);
    assert.equal(pNoSubs.visible, true);
    assert.equal(pNoSubs.hasPreviewItems, false);
    assert.equal(pNoSubs.entryLabel, 'UP主共 1 条回复');

    const pLag = resolveSubReplyPreviewPlan([s1], 0, 2, false, 888);
    assert.equal(pLag.visible, true);
    assert.equal(pLag.totalCount, 1);
    assert.equal(pLag.entryLabel, '共 1 条回复');

    assert.equal(formatSubReplyEntryLabel(0, false), '');
    assert.equal(formatSubReplyEntryLabel(1, true), 'UP主共 1 条回复');
    assert.equal(formatSubReplyEntryLabel(2, true), 'UP主等人共 2 条回复');
    assert.equal(formatSubReplyEntryLabel(7, false), '共 7 条回复');
  });

  it('formats preview body (newline collapse + image hints), handles AI fold/tag, and tracks state signature', () => {
    const multiLine = mkPreviewSub('201', '第一行\r\n\n第二行\n第三行');
    assert.equal(formatSubReplyPreviewBody(multiLine), '第一行 第二行 第三行');

    const withImg = mkPreviewSub('202', '看看这张图', { images: ['https://i0.hdslb.com/1.jpg'] });
    assert.equal(formatSubReplyPreviewBody(withImg), '看看这张图 [图片]');

    const imgOnly = mkPreviewSub('203', '   ', { images: ['https://i0.hdslb.com/2.jpg'] });
    assert.equal(formatSubReplyPreviewBody(imgOnly), '[图片]');

    const aiRule = mkPreviewSub('204', '水评', { aiBotRuleHit: true, aiBotReason: '鲸鱼关键词', aiBotScore: 100 });
    const aiScore = mkPreviewSub('205', '长文总结腔', { aiBotScore: 72.4, aiBotReason: '模板腔' });
    const normal = mkPreviewSub('206', '正常回复', { aiBotScore: 15 });

    assert.equal(shouldFoldSubReplyPreview(aiRule, 'fold', 55), true);
    assert.equal(shouldFoldSubReplyPreview(aiScore, 'fold', 55), true);
    assert.equal(shouldFoldSubReplyPreview(normal, 'fold', 55), false);
    assert.equal(shouldFoldSubReplyPreview(aiRule, 'tag', 55), false);
    assert.equal(shouldFoldSubReplyPreview(aiRule, 'off', 55), false);

    assert.equal(shouldTagSubReplyPreview(aiRule, 'tag', 55), true);
    assert.equal(shouldTagSubReplyPreview(aiScore, 'tag', 55), true);
    assert.equal(shouldTagSubReplyPreview(normal, 'tag', 55), false);
    assert.equal(shouldTagSubReplyPreview(aiRule, 'fold', 55), false);

    assert.equal(formatSubReplyAiFoldText(aiRule), '已折叠大肥鱼回复（鲸鱼关键词）');
    assert.equal(formatSubReplyAiFoldText(aiScore), '已折叠疑似 AI 回复（模板腔 · 72%）');

    const sigBefore = buildSubReplyPreviewStateSig([normal], 'fold', 55);
    const sigAfterHit = buildSubReplyPreviewStateSig([aiScore], 'fold', 55);
    const sigEmpty = buildSubReplyPreviewStateSig([], 'fold', 55);
    assert.notEqual(sigBefore, sigAfterHit);
    assert.equal(sigEmpty, 'sp0');
  });

  it('registers SettingsRegistry keywords, preserves 2c89f2b/#351/#358/#363 coexistence, and unifies SubReplyPreviewCard across all 4 surfaces', () => {
    const item = SETTINGS_SEARCH_INDEX.find((x) => x.id === 'sr_sub_reply_preview');
    assert.ok(item !== undefined, 'sr_sub_reply_preview must exist in SettingsRegistry');
    assert.ok(matchSettingsSearchRank(item!, '楼中楼预览', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '外层预览', false, false) > 0);

    const dynCfgSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDynCommentPage.ets'), 'utf8');
    assert.equal(dynCfgSrc.includes("'settings_sub_reply_preview_row'"), true);
    assert.equal(dynCfgSrc.includes("'settings_dyn_swipe_mode_row'"), true, '#351 swipe mode row must remain');
    assert.equal(dynCfgSrc.includes("'settings_block_dyn_live_toggle'"), true, '#363 block dyn live toggle must remain');
    const previewRowIdx = dynCfgSrc.indexOf("'settings_sub_reply_preview_row'");
    const previewRowBlock = dynCfgSrc.slice(Math.max(0, previewRowIdx - 420), previewRowIdx);
    assert.equal(previewRowBlock.includes('entered: this.entered'), true, '2c89f2b bloom entered prop required on preview row');
    assert.equal(previewRowBlock.includes("cardDelay: this.cardDelayOf('c_cmt_ui', 220)"), true, '2c89f2b bloom cardDelay required on preview row');

    const richSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/RichEmoteText.ets'), 'utf8');
    assert.equal(richSrc.includes('@Prop prefixText: string'), true, 'RichEmoteText must support prefixText for author span isolation');

    const surfaces: Array<[string, string, string, string]> = [
      ['PlayerCommentTab', 'entry/src/main/ets/feature/player/PlayerCommentTab.ets', "idPrefix: 'comment'", 'comment_block_btn_'],
      ['DynamicDetailPage', 'entry/src/main/ets/feature/dynamic/DynamicDetailPage.ets', "idPrefix: 'dyn_comment'", 'dyn_comment_block_btn_'],
      ['ArticleDetailPage', 'entry/src/main/ets/feature/article/ArticleDetailPage.ets', "idPrefix: 'article_comment'", 'article_comment_block_btn_'],
      ['StoryCommentSheet', 'entry/src/main/ets/feature/story/StoryCommentSheet.ets', "idPrefix: 'story_comment'", 'story_comment_block_btn_']
    ];
    for (const [label, relPath, expectedPrefix, blockId] of surfaces) {
      const src = fs.readFileSync(path.join(REPO_ROOT, relPath), 'utf8');
      assert.equal(src.includes('SubReplyPreviewCard({'), true, `${label} must render shared SubReplyPreviewCard`);
      assert.equal(src.includes(expectedPrefix), true, `${label} must pass distinct ${expectedPrefix} to prevent duplicate .id()`);
      assert.equal(src.includes('buildSubReplyPreviewStateSig('), true, `${label} must include preview state sig in row key`);
      assert.equal(src.includes(blockId), true, `${label} must preserve #358 ${blockId} alongside SubReplyPreviewCard`);
    }
  });
});

// ============================================================================
// Suite 58: Story Comment Sheet & Sub-Reply Motion Choreography (#367)
// ============================================================================
describe('Suite 58: Story Comment Sheet & Sub-Reply Motion Choreography (#367)', () => {
  it('links sheet & sub-panel open/close motion helpers cleanly to global motionMode and 3-tier animationSpeed', () => {
    const openVivid = Motion.sheetOpenAnim(MOTION_VIVID, ANIM_SPEED_BALANCED);
    const openClassicFast = Motion.sheetOpenAnim(MOTION_CLASSIC, ANIM_SPEED_FAST);
    const openClassicBal = Motion.sheetOpenAnim(MOTION_CLASSIC, ANIM_SPEED_BALANCED);
    const openClassicEleg = Motion.sheetOpenAnim(MOTION_CLASSIC, ANIM_SPEED_ELEGANT);
    assert.ok(openVivid.curve !== undefined && openVivid.expectedFrameRateRange !== undefined);
    assert.ok((openClassicFast.duration ?? 0) < (openClassicBal.duration ?? 0));
    assert.ok((openClassicBal.duration ?? 0) < (openClassicEleg.duration ?? 0));

    const closeFast = Motion.sheetCloseAnim(MOTION_VIVID, ANIM_SPEED_FAST);
    const closeBal = Motion.sheetCloseAnim(MOTION_VIVID, ANIM_SPEED_BALANCED);
    const closeEleg = Motion.sheetCloseAnim(MOTION_VIVID, ANIM_SPEED_ELEGANT);
    assert.ok((closeFast.duration ?? 0) < (closeBal.duration ?? 0) && (closeBal.duration ?? 0) < (closeEleg.duration ?? 0));

    let finished = false;
    const subOpenVivid = Motion.subPanelOpenAnim(MOTION_VIVID, ANIM_SPEED_BALANCED);
    const subClose = Motion.subPanelCloseAnim(MOTION_VIVID, ANIM_SPEED_BALANCED, () => {
      finished = true;
    });
    assert.ok(subOpenVivid.curve !== undefined);
    assert.ok(typeof subClose.onFinish === 'function');
    if (subClose.onFinish) {
      subClose.onFinish();
    }
    assert.equal(finished, true);

    const fbFast = Motion.subPanelCloseFallbackMs(MOTION_VIVID, ANIM_SPEED_FAST);
    const fbBal = Motion.subPanelCloseFallbackMs(MOTION_VIVID, ANIM_SPEED_BALANCED);
    const fbEleg = Motion.subPanelCloseFallbackMs(MOTION_VIVID, ANIM_SPEED_ELEGANT);
    assert.ok(fbFast < fbBal && fbBal < fbEleg);
    assert.ok(fbBal > (subClose.duration ?? 0));
  });

  it('fits Story video stage strictly inside the visible top band on portrait phone half-sheet and recesses safely on expanded/wide/VR', () => {
    const idle = storyComputeCommentStagePose({
      commentOpen: false,
      expandedFull: false,
      stageW: 390,
      stageH: 844,
      topInset: 40,
      renderW: 390,
      renderH: 693,
      baseShiftUp: 0,
      isSquareOrWide: false,
      isVrActive: false,
      isFlagshipMotion: true
    });
    assert.deepEqual(idle, { scale: 1, translateY: 0, chromeOpacity: 1, mode: 'idle' });

    const verticalHalf = storyComputeCommentStagePose({
      commentOpen: true,
      expandedFull: false,
      stageW: 390,
      stageH: 844,
      topInset: 40,
      renderW: 390,
      renderH: 693,
      baseShiftUp: 0,
      isSquareOrWide: false,
      isVrActive: false,
      isFlagshipMotion: true
    });
    assert.equal(verticalHalf.mode, 'top_preview');
    assert.equal(verticalHalf.chromeOpacity, 0);
    assert.ok(verticalHalf.scale >= 0.20 && verticalHalf.scale < 0.40);
    assert.ok(verticalHalf.translateY < -200);
    const vCenterY = 844 * 0.5 + verticalHalf.translateY;
    const vHalfH = (693 * verticalHalf.scale) * 0.5;
    assert.ok(vCenterY - vHalfH >= 43.5, `top ${vCenterY - vHalfH} overlapped status bar`);
    assert.ok(vCenterY + vHalfH <= 844 * (1 - STORY_COMMENT_HALF_RATIO) - 5.5, `bottom ${vCenterY + vHalfH} overlapped sheet`);

    const horizHalf = storyComputeCommentStagePose({
      commentOpen: true,
      expandedFull: false,
      stageW: 390,
      stageH: 844,
      topInset: 40,
      renderW: 390,
      renderH: 219,
      baseShiftUp: 56,
      isSquareOrWide: false,
      isVrActive: false,
      isFlagshipMotion: true
    });
    assert.equal(horizHalf.mode, 'top_preview');
    assert.ok(horizHalf.scale > 0.70 && horizHalf.scale <= 0.92);
    const hCenterY = 844 * 0.5 - 56 * horizHalf.scale + horizHalf.translateY;
    const hHalfH = (219 * horizHalf.scale) * 0.5;
    assert.ok(hCenterY - hHalfH >= 43.5 && hCenterY + hHalfH <= 844 * (1 - STORY_COMMENT_HALF_RATIO) - 5.5);

    for (const cfg of [
      { expandedFull: true, stageW: 390, stageH: 844, isSquareOrWide: false, isVrActive: false, isFlagshipMotion: true, expectedScale: 0.94 },
      { expandedFull: false, stageW: 720, stageH: 780, isSquareOrWide: true, isVrActive: false, isFlagshipMotion: true, expectedScale: 0.94 },
      { expandedFull: false, stageW: 390, stageH: 420, isSquareOrWide: false, isVrActive: false, isFlagshipMotion: false, expectedScale: 0.97 },
      { expandedFull: false, stageW: 390, stageH: 844, isSquareOrWide: false, isVrActive: true, isFlagshipMotion: true, expectedScale: 0.94 }
    ]) {
      const p = storyComputeCommentStagePose({
        commentOpen: true,
        expandedFull: cfg.expandedFull,
        stageW: cfg.stageW,
        stageH: cfg.stageH,
        topInset: 40,
        renderW: 390,
        renderH: 693,
        baseShiftUp: 0,
        isSquareOrWide: cfg.isSquareOrWide,
        isVrActive: cfg.isVrActive,
        isFlagshipMotion: cfg.isFlagshipMotion
      });
      assert.equal(p.mode, 'recessed');
      assert.equal(p.scale, cfg.expectedScale);
      assert.equal(p.translateY, 0);
      assert.equal(p.chromeOpacity, 0);
    }
  });

  it('computes glass-safe sub-reply layer parallax without crossfade overlap or bleed-through', () => {
    assert.equal(STORY_COMMENT_DETENT_HALF, '74%');

    const s0 = storyComputeSubReplyLayerStyle(0, 390, true);
    assert.equal(s0.mainTranslateX, 0);
    assert.equal(s0.mainScale, 1);
    assert.equal(s0.mainOpacity, 1);
    assert.equal(s0.subTranslateX, 390);
    assert.equal(s0.subOpacity, 0);
    assert.equal(s0.showDividerRim, false);

    const sEarly = storyComputeSubReplyLayerStyle(0.2, 390, true);
    assert.ok(sEarly.mainTranslateX < 0 && sEarly.mainOpacity > 0.4 && sEarly.mainOpacity < 0.6);
    assert.ok(sEarly.subOpacity > 0.3 && sEarly.subOpacity < 0.6);
    assert.equal(sEarly.showDividerRim, true);

    const sMid = storyComputeSubReplyLayerStyle(0.5, 390, true);
    assert.ok(sMid.mainTranslateX < 0 && sMid.mainScale < 1);
    assert.equal(sMid.mainOpacity, 0);
    assert.equal(sMid.subTranslateX, 195);
    assert.equal(sMid.subOpacity, 1);
    assert.equal(sMid.showDividerRim, true);

    const s1 = storyComputeSubReplyLayerStyle(1, 390, true);
    assert.equal(s1.mainOpacity, 0);
    assert.equal(s1.subTranslateX, 0);
    assert.equal(s1.subOpacity, 1);
    assert.equal(s1.showDividerRim, false);

    const sClassic = storyComputeSubReplyLayerStyle(1, 390, false);
    assert.ok(Math.abs(sClassic.mainTranslateX) < Math.abs(s1.mainTranslateX));
    assert.ok(storySheetBodyStartOffsetVp(true) > storySheetBodyStartOffsetVp(false));
    assert.ok(storySheetBodyStartOpacity(true) >= 0.85 && storySheetBodyStartOpacity(false) >= 0.9);
  });

  it('guards Story comment sheet dismiss/reopen race via StoryCommentSheetHostState and enforces #367 x #366 x #352 x #358 contracts', async () => {
    const host = new StoryCommentSheetHostState();
    assert.equal(host.requestOpen(false), true);
    assert.equal(host.sessionGen, 1);

    let fallbackFired = false;
    assert.equal(host.beginDismiss(() => false, () => { fallbackFired = true; }, 500), true);
    assert.equal(host.dismissing, true);
    assert.equal(host.requestOpen(false), false);
    assert.equal(host.pendingReopen, true);

    let reopenCount = 0;
    assert.equal(host.handleDisappear(0, () => true, () => { reopenCount += 1; }, 5), false);
    assert.equal(host.dismissing, true);

    assert.equal(host.handleDisappear(1, () => true, () => { reopenCount += 1; }, 5), true);
    assert.equal(host.dismissing, false);
    await new Promise(resolve => setTimeout(resolve, 25));
    assert.equal(reopenCount, 1);
    assert.equal(fallbackFired, false);
    host.dispose();

    const sheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryCommentSheet.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const motionSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryCommentMotion.ets'), 'utf8');

    assert.equal(sheetSrc.includes('Motion.subPanelOpenAnim('), true);
    assert.equal(sheetSrc.includes('Motion.subPanelCloseAnim('), true);
    assert.equal(sheetSrc.includes('Motion.sheetOpenAnim('), true);
    assert.equal(sheetSrc.includes('animateToImmediately({ duration: 0 }'), true);
    assert.equal(sheetSrc.includes('SubReplyPreviewCard({'), true, '#366 SubReplyPreviewCard must coexist in StoryCommentSheet');
    assert.equal(sheetSrc.includes('this.cardBg()'), false, 'dead cardBg helper must stay removed');
    assert.equal(sheetSrc.includes('onServerTotalChange'), true, '#352 onServerTotalChange must coexist');
    assert.equal(sheetSrc.includes('story_comment_block_btn_'), true, '#358 block btn must coexist');
    assert.equal(sheetSrc.includes("id('story_cmt_sort_hot_btn')"), true);
    assert.equal(sheetSrc.includes("id('story_cmt_expand_btn')"), true);
    assert.equal(sheetSrc.includes("id('story_cmt_close_btn')"), true);
    assert.equal(sheetSrc.includes("id('story_sub_back_btn')"), true);
    assert.equal(sheetSrc.includes("id('story_sub_close_btn')"), true);
    const subCloseBlock = sheetSrc.slice(sheetSrc.indexOf("id('story_sub_close_btn')"), sheetSrc.indexOf("id('story_sub_close_btn')") + 240);
    assert.equal(subCloseBlock.includes('this.subRoot = null'), false);

    assert.equal(storySrc.includes('opts.detentSelection'), false, 'API 26 bindSheet ignores programmatic detentSelection alongside detents');
    assert.equal(storySrc.includes('ScrollSizeMode.CONTINUOUS'), true);
    assert.equal(storySrc.includes('cachedStoryCommentSheetOpts()'), true);
    assert.equal(storySrc.includes('storyComputeCommentStagePose('), true);
    assert.equal(storySrc.includes('onWillSpringBackWhenDismiss'), true);
    assert.equal(storySrc.includes('applyCommentServerTotal('), true, '#352 comment total callback must remain wired in StoryPage');

    const emojiRe = /[\u2600-\u27BF]|[\uD83C-\uDBFF][\uDC00-\uDFFF]/;
    for (const [label, src] of [
      ['StoryCommentMotion.ets', motionSrc],
      ['StoryCommentSheet.ets', sheetSrc],
      ['StoryPage.ets', storySrc]
    ]) {
      assert.equal(emojiRe.test(src), false, `Literal emoji found in ${label}`);
    }
  });
});

// ============================================================================
// Suite 59: Home Recommend Followed-UP Badge Extraction, Cache Reconciliation & Multi-Layout Consistency (#376)
// ============================================================================
describe('Suite 59: Home Recommend Followed-UP Badge Extraction, Cache Reconciliation & Multi-Layout Consistency (#376)', () => {
  const makeRcmdCard = (overrides: Record<string, unknown> = {}) => ({
    id: 'rcmd_1',
    bvid: 'BV1xx411c7m9',
    aid: 1001,
    cid: 2001,
    title: '测试推荐视频',
    cover: 'https://i0.hdslb.com/bfs/archive/demo.jpg',
    ownerName: '测试UP主',
    ownerMid: 88801,
    ownerFace: '',
    viewCount: 12000,
    danmakuCount: 120,
    likeCount: 600,
    duration: 240,
    pubdate: 1700000000,
    tname: '科技',
    badgeText: '',
    isLive: false,
    roomId: 0,
    progressSec: 0,
    ...overrides
  });

  it('classifies follow-specific badge texts strictly without misclassifying social or live labels', () => {
    assert.equal(isFollowBadgeText('已关注'), true);
    assert.equal(isFollowBadgeText(' 新关注 '), true);
    assert.equal(isFollowBadgeText('已关注UP'), true);
    assert.equal(isFollowBadgeText('已关注的UP'), true);
    assert.equal(isFollowBadgeText('关注的UP'), true);

    assert.equal(isFollowBadgeText(''), false);
    assert.equal(isFollowBadgeText(undefined), false);
    assert.equal(isFollowBadgeText('关注直播'), false);
    assert.equal(isFollowBadgeText('你的关注也看过'), false);
    assert.equal(isFollowBadgeText('关注的人赞过'), false);
    assert.equal(isFollowBadgeText('2万点赞'), false);
    assert.equal(isFollowBadgeText('充电专属'), false);
  });

  it('extracts Web and App recommend follow signals consistently across empty content, reason_type=1, and hot badges', () => {
    const wEmpty = extractWebFollowAndBadge({
      is_followed: 1,
      rcmd_reason: { reason_type: 1, content: '' }
    });
    assert.equal(wEmpty.explicitFollowed, true);
    assert.equal(wEmpty.hadFollowReason, true);
    assert.equal(wEmpty.cleanBadgeText, '');

    const wText = extractWebFollowAndBadge({
      is_followed: 1,
      rcmd_reason: { reason_type: 1, content: '已关注' }
    });
    assert.equal(wText.explicitFollowed, true);
    assert.equal(wText.cleanBadgeText, '');

    const wNull = extractWebFollowAndBadge({ is_followed: 1, rcmd_reason: null });
    assert.equal(wNull.explicitFollowed, true);
    assert.equal(wNull.cleanBadgeText, '');

    const wBoth = extractWebFollowAndBadge({
      is_followed: 1,
      rcmd_reason: { reason_type: 3, content: '2万点赞' }
    });
    assert.equal(wBoth.explicitFollowed, true);
    assert.equal(wBoth.cleanBadgeText, '2万点赞');

    const wHot = extractWebFollowAndBadge({
      is_followed: 0,
      rcmd_reason: { reason_type: 3, content: '百万播放' }
    });
    assert.equal(wHot.explicitFollowed, false);
    assert.equal(wHot.cleanBadgeText, '百万播放');

    const wPop = extractWebFollowAndBadge({ rcmd_reason: { content: '编辑推荐' } });
    assert.equal(wPop.explicitFollowed, undefined);
    assert.equal(wPop.cleanBadgeText, '编辑推荐');

    const aFollow = extractAppFollowAndBadge({ rcmd_reason_style: { text: '已关注' } });
    assert.equal(aFollow.explicitFollowed, true);
    assert.equal(aFollow.cleanBadgeText, '');

    const aFollowAndHot = extractAppFollowAndBadge({
      rcmd_reason_style: { text: '新关注' },
      badge_style: { text: '百万播放' }
    });
    assert.equal(aFollowAndHot.explicitFollowed, true);
    assert.equal(aFollowAndHot.cleanBadgeText, '百万播放');

    const aStringRcmd = extractAppFollowAndBadge({ rcmd_reason: '已关注' });
    assert.equal(aStringRcmd.explicitFollowed, true);
    assert.equal(aStringRcmd.cleanBadgeText, '');

    const aUnknown = extractAppFollowAndBadge({ rcmd_reason_style: { text: '1万点赞' } });
    assert.equal(aUnknown.explicitFollowed, undefined);
    assert.equal(aUnknown.cleanBadgeText, '1万点赞');

    const aExplicitFlag = extractAppFollowAndBadge({ is_followed: 1 });
    assert.equal(aExplicitFlag.explicitFollowed, true);
    assert.equal(aExplicitFlag.cleanBadgeText, '');
  });

  it('parses /x/relation/relations batch payloads accurately and ignores null degraded responses', () => {
    const map = parseBatchRelationsData(
      {
        '101': { mid: 101, attribute: 2 },
        '102': { mid: 102, attribute: 6 },
        '103': { mid: 103, attribute: 0 },
        '104': { mid: 104, attribute: 128 }
      },
      [101, 102, 103, 104, 105]
    );
    assert.equal(map.get(101), true);
    assert.equal(map.get(102), true);
    assert.equal(map.get(103), false);
    assert.equal(map.get(104), false);
    assert.equal(map.get(105), false);

    const emptyObjMap = parseBatchRelationsData({}, [201, 202]);
    assert.equal(emptyObjMap.get(201), false);
    assert.equal(emptyObjMap.get(202), false);

    const degradedMap = parseBatchRelationsData(null, [301, 302]);
    assert.equal(degradedMap.size, 0);
  });

  it('reconciles cached/live follow states with 30s user-action guard, TTL dedup, and strict account isolation', () => {
    FollowedUpLabel.clearAll();
    const authA = 'u_10001';
    const authB = 'u_20002';
    const t0 = 1_700_000_000_000;

    FollowedUpLabel.hydrateFromStoredMids(authA, [88801, 88802]);
    assert.equal(FollowedUpLabel.isHydratedFor(authA), true);
    assert.equal(FollowedUpLabel.isKnownFollowed(authA, 88801), true);

    const batchCards = [
      makeRcmdCard({ id: 'c1', ownerMid: 88801 }),
      makeRcmdCard({ id: 'c2', ownerMid: 88802, badgeText: '已关注' }),
      makeRcmdCard({ id: 'c3', ownerMid: 88803 }),
      makeRcmdCard({ id: 'c4', ownerMid: 88804, isLive: true })
    ];
    assert.deepEqual(FollowedUpLabel.collectUnverifiedMids(authA, batchCards as never, 600_000, t0), [88801, 88802, 88803]);

    const delta = FollowedUpLabel.rememberBatchAuthoritativeRelations(
      authA,
      new Map([[88801, true], [88802, false], [88803, true]]),
      t0
    );
    assert.equal(delta.changed, true);
    assert.deepEqual(delta.added.sort(), [88801, 88803]);
    assert.deepEqual(delta.removed, [88802]);
    assert.deepEqual(FollowedUpLabel.collectUnverifiedMids(authA, batchCards as never, 600_000, t0 + 1000), []);

    const staleCard = makeRcmdCard({ ownerMid: 88802, badgeText: '已关注', isFollowed: true });
    assert.equal(
      FollowedUpLabel.resolveCardFollowState(staleCard as never, {
        authTag: authA,
        guestRcmdMode: false,
        showRcmdReason: true,
        enableFollowBadge: true
      }),
      false
    );

    FollowedUpLabel.markUserRelationChange(authA, 88802, true, t0 + 2000);
    assert.equal(FollowedUpLabel.isKnownFollowed(authA, 88802), true);
    FollowedUpLabel.rememberAuthoritativeRelation(authA, 88802, false, t0 + 10000);
    assert.equal(FollowedUpLabel.isKnownFollowed(authA, 88802), true);

    FollowedUpLabel.rememberAuthoritativeRelation(authA, 88802, false, t0 + 2000 + FOLLOW_LOCAL_GUARD_MS + 10);
    assert.equal(FollowedUpLabel.isKnownFollowed(authA, 88802), false);

    const revBefore = Number(globalThis.AppStorage.get(StorageKeys.FOLLOW_UP_REV) ?? 0);
    assert.equal(FollowedUpLabel.syncAccountScope(authB), true);
    assert.equal(FollowedUpLabel.isKnownFollowed(authB, 88801), false);
    assert.equal(Number(globalThis.AppStorage.get(StorageKeys.FOLLOW_UP_REV) ?? 0) > revBefore, true);

    FollowedUpLabel.clearAll();
  });

  it('resolves top-left badge plans consistently across grid2, grid3, list, large, hero, charge, portrait, guest, and settings', () => {
    FollowedUpLabel.clearAll();
    const auth = 'u_30003';
    FollowedUpLabel.rememberPositiveFollow(auth, 99001);

    const followedWithHot = makeRcmdCard({ ownerMid: 99001, badgeText: '2万点赞', isFollowed: true });
    const pGrid2 = FollowedUpLabel.resolveTopLeftBadges(followedWithHot as never, {
      authTag: auth,
      guestRcmdMode: false,
      showRcmdReason: true,
      enableFollowBadge: true,
      isChargeCard: false,
      isChargeBadgeText: false,
      compactGrid: false,
      isCompactCover: false,
      coverWidthVp: 176
    });
    assert.equal(pGrid2.showFollow, true);
    assert.equal(pGrid2.followCompact, false);
    assert.equal(pGrid2.secondaryBadgeText, '2万点赞');

    const pGrid3 = FollowedUpLabel.resolveTopLeftBadges(followedWithHot as never, {
      authTag: auth,
      guestRcmdMode: false,
      showRcmdReason: true,
      enableFollowBadge: true,
      isChargeCard: false,
      isChargeBadgeText: false,
      compactGrid: true,
      isCompactCover: true,
      coverWidthVp: 116
    });
    assert.equal(pGrid3.showFollow, true);
    assert.equal(pGrid3.followCompact, true);
    assert.equal(pGrid3.secondaryBadgeText, '');

    const pList = FollowedUpLabel.resolveTopLeftBadges(followedWithHot as never, {
      authTag: auth,
      guestRcmdMode: false,
      showRcmdReason: true,
      enableFollowBadge: true,
      isChargeCard: false,
      isChargeBadgeText: false,
      compactGrid: false,
      isCompactCover: true,
      coverWidthVp: 148
    });
    assert.equal(pList.showFollow, true);
    assert.equal(pList.secondaryBadgeText, '');

    const pChargeFollow = FollowedUpLabel.resolveTopLeftBadges(followedWithHot as never, {
      authTag: auth,
      guestRcmdMode: false,
      showRcmdReason: true,
      enableFollowBadge: true,
      isChargeCard: true,
      isChargeBadgeText: false,
      compactGrid: false,
      isCompactCover: false,
      coverWidthVp: 176
    });
    assert.equal(pChargeFollow.showCharge, true);
    assert.equal(pChargeFollow.chargeCompact, true);
    assert.equal(pChargeFollow.showFollow, true);
    assert.equal(pChargeFollow.secondaryBadgeText, '');

    const pPortrait = FollowedUpLabel.resolveTopLeftBadges(
      makeRcmdCard({ ownerMid: 99001, badgeText: '竖屏', isFollowed: true }) as never,
      {
        authTag: auth,
        guestRcmdMode: false,
        showRcmdReason: true,
        enableFollowBadge: true,
        isChargeCard: false,
        isChargeBadgeText: false,
        compactGrid: false,
        isCompactCover: false,
        coverWidthVp: 176
      }
    );
    assert.equal(pPortrait.showFollow, true);
    assert.equal(pPortrait.secondaryBadgeText, '');

    const pOff = FollowedUpLabel.resolveTopLeftBadges(followedWithHot as never, {
      authTag: auth,
      guestRcmdMode: false,
      showRcmdReason: false,
      enableFollowBadge: true,
      isChargeCard: false,
      isChargeBadgeText: false,
      compactGrid: false,
      isCompactCover: false,
      coverWidthVp: 176
    });
    assert.equal(pOff.showFollow, false);
    assert.equal(pOff.secondaryBadgeText, '');

    const pRank = FollowedUpLabel.resolveTopLeftBadges(
      makeRcmdCard({ ownerMid: 99001, badgeText: 'TOP 1', isFollowed: true }) as never,
      {
        authTag: auth,
        guestRcmdMode: false,
        showRcmdReason: false,
        enableFollowBadge: false,
        isChargeCard: false,
        isChargeBadgeText: false,
        compactGrid: false,
        isCompactCover: false,
        coverWidthVp: 176
      }
    );
    assert.equal(pRank.showFollow, false);
    assert.equal(pRank.secondaryBadgeText, 'TOP 1');

    const pGuest = FollowedUpLabel.resolveTopLeftBadges(
      makeRcmdCard({ ownerMid: 99001, badgeText: '已关注', isFollowed: true }) as never,
      {
        authTag: auth,
        guestRcmdMode: true,
        showRcmdReason: true,
        enableFollowBadge: true,
        isChargeCard: false,
        isChargeBadgeText: false,
        compactGrid: false,
        isCompactCover: false,
        coverWidthVp: 176
      }
    );
    assert.equal(pGuest.showFollow, false);
    assert.equal(pGuest.secondaryBadgeText, '');

    const hfCfg = defaultHomeFilterConfig();
    hfCfg.enabled = true;
    hfCfg.minViews = 500000;
    hfCfg.exemptFollowedUps = true;
    const lowViewFollowed = makeRcmdCard({ id: 'f1', ownerMid: 77701, viewCount: 100, isFollowed: true });
    const lowViewStranger = makeRcmdCard({ id: 'f2', ownerMid: 77702, viewCount: 100, isFollowed: false });
    const lowViewBlockedFollowed = makeRcmdCard({ id: 'f3', ownerMid: 77703, viewCount: 100, isFollowed: true });
    const kept = HomeFilterEngine.filterVideos(
      [lowViewFollowed, lowViewStranger, lowViewBlockedFollowed] as never,
      hfCfg,
      [77703],
      [],
      'rcmd'
    );
    assert.deepEqual(kept.map((v) => v.id), ['f1']);

    FollowedUpLabel.clearAll();
  });

  it('guards #376 wiring contracts and cross-wave #376 x #358 blacklist unfollow synchronization', () => {
    const feedApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliFeedApi.ets'), 'utf8');
    assert.equal(feedApiSrc.includes('extractWebFollowAndBadge('), true);
    assert.equal(feedApiSrc.includes('extractAppFollowAndBadge('), true);
    assert.equal(feedApiSrc.includes('syncBatchFollowStates('), true);

    const upApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliUpSpaceApi.ets'), 'utf8');
    assert.equal(upApiSrc.includes('/x/relation/relations'), true);
    assert.equal(upApiSrc.includes('FollowedUpLabel.markUserRelationChange('), true);
    assert.equal(upApiSrc.includes('act === 1 || act === 2 || act === 5'), true,
      'modifyRelationDetailed must clear follow cache on act=5 blacklist as well as unfollow');
    const blackIdx = upApiSrc.indexOf('static async modifyAccountBlacklist(');
    assert.ok(blackIdx > 0);
    const blackBody = upApiSrc.slice(blackIdx, blackIdx + 2800);
    assert.equal(blackBody.includes('FollowedUpLabel.markUserRelationChange(authTag, cleanFid, false)'), true,
      'modifyAccountBlacklist(block=true) must clear FollowedUpLabel immediately');
    assert.equal(blackBody.includes('PrefsStore.setFollowedMid(cleanFid, false, authTag)'), true,
      'modifyAccountBlacklist(block=true) must clear persisted followed mid immediately');

    const morphSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/home/MorphVideoCard.ets'), 'utf8');
    assert.equal(morphSrc.includes('StorageKeys.FOLLOW_UP_REV'), true);
    assert.equal(morphSrc.includes("params['enableFollowBadge']"), true, 'aboutToReuse must sync enableFollowBadge');
    assert.equal(morphSrc.includes('FollowedUpLabel.resolveTopLeftBadges('), true);

    const canvasSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/home/HomeFeedCanvas.ets'), 'utf8');
    assert.equal(canvasSrc.includes("enableFollowBadge: this.tabId === 'rcmd'"), true);
    assert.equal(canvasSrc.includes('this.syncRcmdFollowStatesAsync('), true);
    assert.equal(canvasSrc.includes('(item: VideoCardItem) => item.id'), true, 'ForEach key must stay pure item.id');

    const cacheSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/HomeRcmdCache.ets'), 'utf8');
    assert.equal(cacheSrc.includes('isFollowed: src.isFollowed'), true, 'cloneVideoCard must preserve isFollowed');

    const httpSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/net/BiliHttp.ets'), 'utf8');
    assert.equal(httpSrc.includes('FollowedUpLabel.clearAll()'), true, 'logout must clear in-memory follow cache');
    assert.equal(httpSrc.includes('PrefsStore.clearFollowedMids()'), true, 'logout must clear persisted follow cache');
  });
});

// ============================================================================
// Suite 60: Dynamic Feed Card Stat Reactivity, Cross-Page Sync & Anti-Freeze Guards (#379)
// ============================================================================
describe('Suite 60: Dynamic Feed Card Stat Reactivity, Cross-Page Sync & Anti-Freeze Guards (#379)', () => {
  const makeDyn = (overrides: Record<string, unknown> = {}) => ({
    id: '900001',
    type: 'DYNAMIC_TYPE_DRAW',
    authorMid: 10086,
    authorName: 'UPTuber',
    authorFace: 'https://example.com/face.jpg',
    pubTime: '16分钟前',
    pubAction: '发布了动态',
    text: '测试动态正文',
    images: ['https://example.com/1.jpg'],
    videoBvid: '',
    videoAid: 0,
    videoTitle: '',
    videoCover: '',
    videoDurationText: '',
    videoPlayText: '',
    videoDanmakuText: '',
    likeCount: 75,
    commentCount: 37,
    forwardCount: 3,
    isLiked: false,
    commentOid: '900001',
    commentType: 11,
    origAuthorName: '',
    origText: '',
    origVideoBvid: '',
    origVideoTitle: '',
    origVideoCover: '',
    ...overrides
  });

  it('refreshes server counts bidirectionally along with pubTime, video stats, and live status', () => {
    const reg = new DynamicStatRegistry();
    reg.syncAccountMid(42);
    const v1 = makeDyn({
      pubTime: '16分钟前',
      likeCount: 75,
      commentCount: 37,
      forwardCount: 3,
      isLiked: false,
      videoPlayText: '1.2万',
      videoDanmakuText: '88',
      liveStatus: 1,
      origItem: makeDyn({ id: '900000', liveStatus: 1 })
    });
    assert.equal(reg.recordServerItem(v1 as never, 1000), true);

    const v2 = makeDyn({
      pubTime: '22分钟前',
      likeCount: 118,
      commentCount: 35,
      forwardCount: 9,
      isLiked: true,
      videoPlayText: '1.8万',
      videoDanmakuText: '120',
      liveStatus: 0,
      origItem: makeDyn({ id: '900000', liveStatus: 0 })
    });
    assert.equal(reg.recordServerItem(v2 as never, 60000), true);

    const resolved = reg.applyToItem(v1 as never);
    assert.notEqual(resolved, v1);
    assert.equal(resolved.likeCount, 118);
    assert.equal(resolved.commentCount, 35);
    assert.equal(resolved.forwardCount, 9);
    assert.equal(resolved.isLiked, true);
    assert.equal(resolved.pubTime, '22分钟前');
    assert.equal(resolved.videoPlayText, '1.8万');
    assert.equal(resolved.videoDanmakuText, '120');
    assert.equal(resolved.liveStatus, 0);
    assert.equal(resolved.origItem?.liveStatus, 0);

    const resolvedAgain = reg.applyToItem(v2 as never);
    assert.equal(resolvedAgain, v2);
  });

  it('protects local like/comment/forward mutations for 15s against replica lag, then yields to server truth', () => {
    const reg = new DynamicStatRegistry();
    const base = makeDyn({ likeCount: 75, commentCount: 37, forwardCount: 3, isLiked: false });
    reg.recordServerItem(base as never, 1000);

    reg.recordLikeMutation('900001', true, 76, 37, 3, base as never, 2000);
    assert.equal(reg.recordCommentDelta('900001', 1, base as never, 2000), 38);
    assert.equal(reg.recordForwardDelta('900001', 1, base as never, 2000), 4);

    const lagging = makeDyn({ likeCount: 75, commentCount: 37, forwardCount: 3, isLiked: false });
    reg.recordServerItem(lagging as never, 5000);
    const guarded = reg.applyToItem(base as never);
    assert.equal(guarded.isLiked, true);
    assert.equal(guarded.likeCount, 76);
    assert.equal(guarded.commentCount, 38);
    assert.equal(guarded.forwardCount, 4);

    assert.equal(reg.recordCommentDelta('900001', -1, base as never, 6000), 37);
    reg.recordCommentServerTotal('900001', 38, base as never, 8000);
    assert.equal(reg.applyToItem(base as never).commentCount, 37);

    const afterWindow = makeDyn({ likeCount: 99, commentCount: 52, forwardCount: 7, isLiked: false });
    reg.recordServerItem(afterWindow as never, 6000 + DYN_STAT_MUTATION_GUARD_MS + 100);
    const fresh = reg.applyToItem(base as never);
    assert.equal(fresh.isLiked, false);
    assert.equal(fresh.likeCount, 99);
    assert.equal(fresh.commentCount, 52);
    assert.equal(fresh.forwardCount, 7);
  });

  it('merges detail snapshots accurately, keeps relative feed pubTime intact, preserves stats over partial opus fallback, isolates accounts, and caps memory', () => {
    assert.equal(isRelativeDynamicPubTime('刚刚'), true);
    assert.equal(isRelativeDynamicPubTime('31分钟前'), true);
    assert.equal(isRelativeDynamicPubTime('2小时前'), true);
    assert.equal(isRelativeDynamicPubTime('昨天 18:20'), true);
    assert.equal(isRelativeDynamicPubTime('2026年12月15日 10:20'), false);
    assert.equal(isRelativeDynamicPubTime('2026-12-15 10:20'), false);

    const reg = new DynamicStatRegistry();
    reg.syncAccountMid(101);
    const prevCard = makeDyn({
      pubTime: '31分钟前',
      likeCount: 80,
      commentCount: 40,
      forwardCount: 5,
      isLiked: true,
      text: 'short'
    });
    reg.recordServerItem(prevCard as never, 9000);
    const detailFull = makeDyn({
      pubTime: '2026年12月15日 10:20',
      likeCount: 79,
      commentCount: 42,
      forwardCount: 6,
      isLiked: false,
      text: 'full detailed text'
    });
    const merged = reg.mergeDetailItem(prevCard as never, detailFull as never, 10000);
    assert.equal(merged.text, 'full detailed text');
    assert.equal(merged.pubTime, '2026年12月15日 10:20', 'detail page retains exact full.pubTime');
    assert.equal(merged.likeCount, 79);
    assert.equal(merged.isLiked, false);
    assert.equal(merged.commentCount, 42);
    assert.equal(merged.forwardCount, 6);
    // Feed card keeps relative pubTime in shared registry instead of jumping to absolute date on back
    const backToFeed = reg.applyToItem(prevCard as never);
    assert.equal(backToFeed.pubTime, '31分钟前');
    assert.equal(backToFeed.likeCount, 79);
    assert.equal(backToFeed.commentCount, 42);

    const opusPartial = makeDyn({
      type: 'DYNAMIC_TYPE_OPUS',
      commentOid: '',
      likeCount: 81,
      commentCount: 0,
      forwardCount: 0,
      isLiked: false
    });
    assert.equal(isPartialOpusDynamic(opusPartial as never), true);
    reg.recordServerItem(opusPartial as never, 12000);
    const afterOpus = reg.applyToItem(opusPartial as never);
    assert.equal(afterOpus.likeCount, 81);
    assert.equal(afterOpus.commentCount, 42);
    assert.equal(afterOpus.forwardCount, 6);

    assert.equal(reg.syncAccountMid(202), true);
    assert.equal(reg.size(), 0);

    for (let i = 0; i < DYN_STAT_MAX_ENTRIES + 25; i++) {
      reg.recordServerItem(makeDyn({ id: 'dyn_' + String(i), likeCount: i }) as never, 20000 + i);
    }
    assert.equal(reg.size(), DYN_STAT_MAX_ENTRIES);
    assert.equal(reg.getEntry('dyn_0'), undefined);
    assert.ok(reg.getEntry('dyn_' + String(DYN_STAT_MAX_ENTRIES + 24)) !== undefined);

    assert.equal(StorageKeys.DYN_STAT_REV, 'dynStatRev');
    const revBefore = Number(AppStorage.get(StorageKeys.DYN_STAT_REV) ?? 0);
    DynamicStatStore.clear();
    DynamicStatStore.recordServerItem(makeDyn({ id: 'store_smoke', likeCount: 12, commentCount: 4 }) as never);
    assert.ok(Number(AppStorage.get(StorageKeys.DYN_STAT_REV) ?? 0) > revBefore);
    const cloned = cloneDynamicItemWithStat(makeDyn({ id: 'store_smoke' }) as never, {
      likeCount: 15, commentCount: 6, forwardCount: 2, isLiked: true
    });
    assert.equal(cloned.likeCount, 15);
    assert.equal(cloned.commentCount, 6);
    assert.equal(cloned.forwardCount, 2);
    assert.equal(cloned.isLiked, true);
  });

  it('guards DynamicCardView, DynamicReserveCard, DynamicTabPage, DynamicDetailPage & UpSpacePage against @Builder by-value freeze', () => {
    const cardSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicCardView.ets'), 'utf8');
    const reserveSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicReserveCard.ets'), 'utf8');
    const tabSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicTabPage.ets'), 'utf8');
    const detailSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicDetailPage.ets'), 'utf8');
    const upSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/up/UpSpacePage.ets'), 'utf8');

    assert.equal(cardSrc.includes('actionBar(listCompact: boolean)'), true);
    assert.equal(cardSrc.includes('actionBar(item: DynamicFeedItem'), false);
    assert.equal(cardSrc.includes('Format.count(this.curItem().likeCount)'), true);
    assert.equal(cardSrc.includes('Format.count(this.curItem().commentCount)'), true);
    assert.equal(cardSrc.includes('Format.count(this.curItem().forwardCount)'), true);
    assert.equal(cardSrc.includes('this.onToggleLike(this.curItem(), this.curIndex())'), true);
    assert.equal(cardSrc.includes('this.onOpenDetail(this.curItem(), true)'), true);
    assert.equal(cardSrc.includes('StorageKeys.DYN_STAT_REV'), true);
    assert.equal(cardSrc.includes('DynamicStatStore.applyToItem('), true);
    assert.equal(cardSrc.includes('this.curListPubTime()'), true);
    assert.equal(cardSrc.includes('this.curVerticalPubTime('), true);
    assert.equal(cardSrc.includes('@Reusable'), false);

    assert.equal(reserveSrc.includes('infoColumn()'), true);
    assert.equal(reserveSrc.includes('actionButton()'), true);
    assert.equal(reserveSrc.includes('infoColumn(r: DynamicReserveInfo)'), false);
    assert.equal(reserveSrc.includes('actionButton(r: DynamicReserveInfo'), false);

    assert.equal(tabSrc.includes('DynamicStatStore.recordServerItems('), true);
    assert.equal(tabSrc.includes('this.likingDynIds.has(dynId)'), true);
    assert.equal(tabSrc.includes('this.applyLocalStatPatchById('), true);
    assert.equal(tabSrc.includes('DynamicStatStore.recordLikeMutation('), true);
    assert.equal(tabSrc.includes('DynamicStatStore.recordForwardDelta('), true);

    assert.equal(detailSrc.includes('DynamicStatStore.mergeDetailItem('), true);
    assert.equal(detailSrc.includes('Math.max(full.likeCount, prev.likeCount)'), false);
    assert.equal(detailSrc.includes('full.isLiked || prev.isLiked'), false);
    assert.equal(detailSrc.includes('DynamicStatStore.recordCommentServerTotal('), true);
    assert.equal(detailSrc.includes('DynamicStatStore.recordLikeMutation('), true);
    assert.equal(detailSrc.includes('DynamicStatStore.recordCommentDelta('), true);
    assert.equal(detailSrc.includes('DynamicStatStore.recordForwardDelta('), true);

    assert.equal(upSrc.includes('StorageKeys.DYN_STAT_REV'), true);
    assert.equal(upSrc.includes('DynamicStatStore.recordServerItems('), true);
    assert.equal(upSrc.includes('this.resolvedDynItem(d).likeCount'), true);
    assert.equal(upSrc.includes('this.resolvedDynItem(d).commentCount'), true);
    assert.equal(upSrc.includes('this.resolvedDynItem(d).forwardCount'), true);
  });
});

// ============================================================================
// Suite 61: Animation Speed Full-Chain Reactivity, Perceptible Spread & Swiper/Hero Wiring (#380)
// ============================================================================
describe('Suite 61: Animation Speed Full-Chain Reactivity, Perceptible Spread & Swiper/Hero Wiring (#380)', () => {
  it('enforces >= 3.0x perceptible duration/delay spread between fast and elegant while keeping balanced at 1.0x', () => {
    assert.equal(Motion.speedFactor(ANIM_SPEED_BALANCED), 1.0);
    assert.equal(Motion.delayFactor(ANIM_SPEED_BALANCED), 1.0);
    assert.ok(Motion.speedFactor(ANIM_SPEED_FAST) <= 0.55);
    assert.ok(Motion.speedFactor(ANIM_SPEED_ELEGANT) >= 1.65);
    assert.ok(Motion.speedFactor(ANIM_SPEED_ELEGANT) / Motion.speedFactor(ANIM_SPEED_FAST) >= 3.0);
    assert.ok(Motion.delayFactor(ANIM_SPEED_ELEGANT) / Motion.delayFactor(ANIM_SPEED_FAST) >= 3.0);

    const tabF = Motion.tabSwitchAnim(ANIM_SPEED_FAST).duration as number;
    const tabB = Motion.tabSwitchAnim(ANIM_SPEED_BALANCED).duration as number;
    const tabE = Motion.tabSwitchAnim(ANIM_SPEED_ELEGANT).duration as number;
    assert.ok(tabF < tabB && tabB < tabE, `tabSwitch ${tabF} / ${tabB} / ${tabE}`);
    assert.ok(tabE / tabF >= 3.0, `expected tabSwitch ratio >= 3.0, got ${tabE / tabF}`);

    const swF = Motion.swiperDuration(260, ANIM_SPEED_FAST);
    const swB = Motion.swiperDuration(260, ANIM_SPEED_BALANCED);
    const swE = Motion.swiperDuration(260, ANIM_SPEED_ELEGANT);
    assert.ok(swF < swB && swB < swE, `swiper ${swF} / ${swB} / ${swE}`);
    assert.equal(swB, 260);
    assert.ok(swE / swF >= 3.0, `expected swiper ratio >= 3.0, got ${swE / swF}`);

    // Cross-wave #367 Story comment sheet/sub-panel anims also achieve >= 3.0x spread
    const scF = Motion.sheetCloseAnim(MOTION_VIVID, ANIM_SPEED_FAST).duration as number;
    const scE = Motion.sheetCloseAnim(MOTION_VIVID, ANIM_SPEED_ELEGANT).duration as number;
    assert.ok(scE / scF >= 3.0, `expected sheetClose ratio >= 3.0, got ${scE / scF}`);
    const spF = Motion.subPanelCloseAnim(MOTION_VIVID, ANIM_SPEED_FAST).duration as number;
    const spE = Motion.subPanelCloseAnim(MOTION_VIVID, ANIM_SPEED_ELEGANT).duration as number;
    assert.ok(spE / spF >= 3.0, `expected subPanelClose ratio >= 3.0, got ${spE / spF}`);

    const openF = HeroTransition.playerOpenDuration(ANIM_SPEED_FAST);
    const openB = HeroTransition.playerOpenDuration(ANIM_SPEED_BALANCED);
    const openE = HeroTransition.playerOpenDuration(ANIM_SPEED_ELEGANT);
    assert.ok(openF < openB && openB < openE, `playerOpen ${openF} / ${openB} / ${openE}`);
    assert.ok(openE / openF >= 3.0, `expected playerOpen ratio >= 3.0, got ${openE / openF}`);

    const closeF = HeroTransition.playerCloseDuration(false, ANIM_SPEED_FAST);
    const closeB = HeroTransition.playerCloseDuration(false, ANIM_SPEED_BALANCED);
    const closeE = HeroTransition.playerCloseDuration(false, ANIM_SPEED_ELEGANT);
    assert.ok(closeF < closeB && closeB < closeE);
    assert.ok(closeE / closeF >= 3.0);

    const fsF = HeroTransition.fullscreenDuration(ANIM_SPEED_FAST);
    const fsB = HeroTransition.fullscreenDuration(ANIM_SPEED_BALANCED);
    const fsE = HeroTransition.fullscreenDuration(ANIM_SPEED_ELEGANT);
    assert.ok(fsF < fsB && fsB < fsE);
    assert.ok(fsE / fsF >= 3.0);

    assert.ok(Motion.navTransitionTimeoutMs(ANIM_SPEED_ELEGANT) > Motion.navTransitionTimeoutMs(ANIM_SPEED_BALANCED));
    assert.ok(Motion.navTransitionTimeoutMs(ANIM_SPEED_ELEGANT) >= 1500);
  });

  it('reacts immediately to AppStorage animationSpeed changes and returns distinct curves per speed tier', () => {
    const prev = AppStorage.get('animationSpeed');
    try {
      AppStorage.setOrCreate('animationSpeed', ANIM_SPEED_FAST);
      assert.equal(Motion.currentAnimSpeed(), ANIM_SPEED_FAST);
      const fastOpen = HeroTransition.playerOpenDuration();
      const fastTab = Motion.tabSwitchAnim().duration as number;
      const fastSnappy = Motion.flagshipSnappy().curve;
      const fastFollow = Motion.flagshipFollow().curve;
      const fastSpin = Motion.iconTapSpinAnim('vivid').curve;
      const fastSmooth = Motion.smoothDecelFor();
      const fastHeroCurve = HeroTransition.playerOpenCurveFor();
      const fastSearchSpring = HeroTransition.searchOpenSpringFor();

      AppStorage.setOrCreate('animationSpeed', ANIM_SPEED_ELEGANT);
      assert.equal(Motion.currentAnimSpeed(), ANIM_SPEED_ELEGANT);
      const elegOpen = HeroTransition.playerOpenDuration();
      const elegTab = Motion.tabSwitchAnim().duration as number;
      const elegSnappy = Motion.flagshipSnappy().curve;
      const elegFollow = Motion.flagshipFollow().curve;
      const elegSpin = Motion.iconTapSpinAnim('vivid').curve;
      const elegSmooth = Motion.smoothDecelFor();
      const elegHeroCurve = HeroTransition.playerOpenCurveFor();
      const elegSearchSpring = HeroTransition.searchOpenSpringFor();

      assert.ok(elegOpen > fastOpen * 3.0);
      assert.ok(elegTab > fastTab * 3.0);
      assert.notEqual(fastSnappy, elegSnappy);
      assert.notEqual(fastFollow, elegFollow);
      assert.notEqual(fastSpin, elegSpin);
      assert.notEqual(fastSmooth, elegSmooth);
      assert.notEqual(fastHeroCurve, elegHeroCurve);
      assert.notEqual(fastSearchSpring, elegSearchSpring);

      assert.equal(Motion.animSpeedLabel(ANIM_SPEED_FAST), '快速');
      assert.equal(Motion.animSpeedLabel(ANIM_SPEED_BALANCED), '均衡');
      assert.equal(Motion.animSpeedLabel(ANIM_SPEED_ELEGANT), '优雅');
      assert.equal(Motion.normalizeAnimSpeed('unknown_tier'), ANIM_SPEED_BALANCED);
    } finally {
      if (prev === undefined) {
        AppStorage.delete('animationSpeed');
      } else {
        AppStorage.setOrCreate('animationSpeed', prev);
      }
    }
  });

  it('routes animationSpeed strictly to appearance domain and guards reactive UI wiring, brother Swipers & live preview anchors', () => {
    assert.equal(defaultAppSettings().animationSpeed, ANIM_SPEED_BALANCED);
    assert.equal(classifyPrefsFieldDomain('animationSpeed'), 'appearance');
    const base = defaultAppSettings();
    const next = { ...base, animationSpeed: ANIM_SPEED_FAST };
    assert.deepEqual(computeChangedPrefsDomains(base, next), {
      appearance: true, danmaku: false, playback: false, filter: false, general: false, upRemarks: false, any: true
    });

    const hit = SETTINGS_SEARCH_INDEX.find((it) => it.id === 'sr_motion_anim');
    assert.ok(hit !== undefined);
    assert.ok(matchSettingsSearchRank(hit!, '动画速度', false, false) > 0);

    const reactiveFiles = [
      'entry/src/main/ets/common/SlidingSegment.ets',
      'entry/src/main/ets/common/GlassToastHost.ets',
      'entry/src/main/ets/common/Chrome.ets',
      'entry/src/main/ets/common/MotionWidgets.ets',
      'entry/src/main/ets/common/InAppPip.ets',
      'entry/src/main/ets/feature/shell/ShellPage.ets',
      'entry/src/main/ets/feature/shell/ShellTopBar.ets',
      'entry/src/main/ets/feature/home/HomeTabPage.ets',
      'entry/src/main/ets/feature/home/HomeFeedCanvas.ets',
      'entry/src/main/ets/feature/home/MorphVideoCard.ets',
      'entry/src/main/ets/feature/home/VideoCardView.ets',
      'entry/src/main/ets/feature/dynamic/DynamicTabPage.ets',
      'entry/src/main/ets/feature/listen/AudioMiniBar.ets',
      'entry/src/main/ets/feature/player/PlayerPage.ets',
      'entry/src/main/ets/feature/player/PlayerPanelHeader.ets',
      'entry/src/main/ets/feature/player/PlayerFsFloatingPanel.ets',
      'entry/src/main/ets/feature/story/StoryPage.ets',
      'entry/src/main/ets/feature/story/StoryCommentSheet.ets',
      'entry/src/main/ets/feature/search/SearchPage.ets',
      'entry/src/main/ets/feature/up/UpSpacePage.ets',
      'entry/src/main/ets/feature/mine/FavoritesPage.ets',
      'entry/src/main/ets/feature/mine/HistoryPage.ets',
      'entry/src/main/ets/feature/mine/MessagesPage.ets',
      'entry/src/main/ets/feature/settings/SettingsWidgets.ets',
      'entry/src/main/ets/feature/settings/SettingsAdvancedVisualPage.ets',
      'entry/src/main/ets/pages/Index.ets'
    ];
    for (const rel of reactiveFiles) {
      const src = fs.readFileSync(path.join(REPO_ROOT, rel), 'utf8');
      assert.equal(
        src.includes("@StorageProp('animationSpeed')") || src.includes("@StorageLink('animationSpeed')"),
        true,
        `expected @StorageProp/@StorageLink('animationSpeed') in ${rel}`
      );
    }

    const swiperFiles = [
      'entry/src/main/ets/feature/home/HomeTabPage.ets',
      'entry/src/main/ets/feature/home/HomeFeedCanvas.ets',
      'entry/src/main/ets/feature/player/PlayerPage.ets',
      'entry/src/main/ets/feature/story/StoryPage.ets',
      'entry/src/main/ets/feature/up/UpSpacePage.ets',
      'entry/src/main/ets/feature/mine/FavoritesPage.ets',
      'entry/src/main/ets/feature/mine/HistoryPage.ets',
      'entry/src/main/ets/feature/mine/MessagesPage.ets'
    ];
    for (const rel of swiperFiles) {
      const src = fs.readFileSync(path.join(REPO_ROOT, rel), 'utf8');
      assert.equal(src.includes('Motion.swiperDuration('), true, `expected Motion.swiperDuration in ${rel}`);
      assert.equal(/\.duration\((260|280)\)/.test(src), false, `found hardcoded Swiper duration in ${rel}`);
    }

    const storyCommentSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryCommentSheet.ets'), 'utf8');
    assert.equal(storyCommentSrc.includes('Motion.readingOpts(this.animationSpeed)'), true);
    assert.equal(storyCommentSrc.includes('Motion.panelTransition(this.motionMode, this.animationSpeed)'), true);

    const storyHeroSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryHeroTransition.ets'), 'utf8');
    assert.equal(storyHeroSrc.includes('Motion.smoothDecelFor()'), true);

    const avSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsAdvancedVisualPage.ets'), 'utf8');
    assert.equal(avSrc.includes("'settings_av_anim_speed_row'"), true);
    assert.equal(avSrc.includes("'anim_speed_opt_'"), true);
    assert.equal(avSrc.includes("'anim_speed_preview_replay'"), true);
    assert.equal(avSrc.includes('Motion.animSpeedBadgeText('), true);
    assert.equal(avSrc.includes("=> 'as_' + opt.id)"), true);

    const indexSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/pages/Index.ets'), 'utf8');
    assert.equal(indexSrc.includes('Motion.navTransitionTimeoutMs()'), true);
  });
});

// ============================================================================
// Suite 62: Card-to-Story Hero Transition when storyAutoAllVideos is enabled (#381)
// ============================================================================
describe('Suite 62: Card-to-Story Hero Transition when storyAutoAllVideos is enabled (#381)', () => {
  it('computes slide shiftUp and stage target rects accurately across phone/foldable/tablet & landscape/portrait/unknown-dim/fill', () => {
    const landRect = storyComputeHeroStageRect(390, 844, 40, 20, 1920, 1080, 'fit', false, false, {
      left: 10, top: 280, width: 178, height: 103
    });
    assert.equal(landRect.left, 0);
    assert.equal(landRect.width, 390);
    assert.equal(landRect.height, 219);
    const landShift = storyComputeSlideShiftUp(844, 219, 40, 20, 'fit', false, false);
    assert.equal(landShift, 48);
    assert.ok(Math.abs(landRect.top - ((844 - 219) * 0.5 - landShift)) < 0.01);

    const portRect = storyComputeHeroStageRect(390, 844, 40, 20, 1080, 1920, 'fit', false, false, {
      left: 202, top: 280, width: 178, height: 103
    });
    assert.equal(portRect.left, 0);
    assert.equal(portRect.width, 390);
    assert.equal(portRect.height, 693);
    assert.ok(portRect.top >= 40, 'Portrait stage top must respect topInset');

    const unknownRect = storyComputeHeroStageRect(390, 844, 40, 20, 0, 0, 'fit', false, false, {
      left: 12, top: 300, width: 148, height: 92
    });
    assert.equal(unknownRect.left, 0);
    assert.equal(unknownRect.width, 390);
    assert.equal(unknownRect.height, 219);
    assert.ok(Math.abs(unknownRect.top - landRect.top) < 0.01);

    const fillRect = storyComputeHeroStageRect(390, 844, 40, 20, 1920, 1080, 'fill', false, false, null);
    assert.deepEqual(fillRect, { left: 0, top: 0, width: 390, height: 844 });
    assert.equal(storyComputeSlideShiftUp(844, 219, 40, 20, 'fill', false, false), 0);
    assert.equal(storyComputeSlideShiftUp(844, 219, 40, 20, 'fit', true, false), 0);
    assert.equal(storyComputeSlideShiftUp(844, 219, 40, 20, 'fit', false, true), 0);

    const foldPort = storyComputeHeroStageRect(840, 760, 32, 16, 1080, 1920, 'fit', false, false, {
      left: 20, top: 180, width: 240, height: 140
    });
    assert.equal(foldPort.height, 760);
    assert.ok(foldPort.left > 180 && foldPort.left < 230);

    const tabLand = storyComputeHeroStageRect(1200, 750, 28, 16, 1920, 1080, 'fit', false, false, {
      left: 40, top: 200, width: 260, height: 150
    });
    assert.equal(tabLand.width, 1200);
    assert.equal(tabLand.height, 675);
  });

  it('selects pure GPU scale for matching aspect and undistorted box-morph for aspect-mismatched portrait/fill stages', () => {
    const src = { left: 10, top: 280, width: 178, height: 103 };
    const landDst = { left: 0, top: 264.5, width: 390, height: 219 };
    const gpuPlan = storyComputeCardFlyerPlan(src, 12, landDst);
    assert.equal(gpuPlan.useBoxMorph, false);
    assert.ok(Math.abs(gpuPlan.scaleX - 178 / 390) < 0.001);
    assert.ok(Math.abs(gpuPlan.scaleY - 103 / 219) < 0.001);
    assert.equal(gpuPlan.tx, 10);
    assert.equal(gpuPlan.ty, 280);
    assert.ok(gpuPlan.radius > 12 && gpuPlan.radius <= 56);

    const portDst = { left: 0, top: 40.5, width: 390, height: 693 };
    const morphPlan = storyComputeCardFlyerPlan(src, 12, portDst);
    assert.equal(morphPlan.useBoxMorph, true);
    assert.equal(morphPlan.scaleX, 1);
    assert.equal(morphPlan.scaleY, 1);
    assert.equal(morphPlan.tx, 10);
    assert.equal(morphPlan.ty, 280);
    assert.equal(morphPlan.radius, 12);
  });

  it('enforces card-pop eligibility across stack depths, swipe-away, rotation, and disabled toggle', () => {
    const bvKey = storyResolveHeroEntryMatchKey('BV1xx411c7mD', 0, 0);
    assert.equal(bvKey, 'bv:BV1xx411c7mD');
    const aidKey = storyResolveHeroEntryMatchKey('', 170001, 0);
    assert.ok(aidKey.startsWith('bv:BV'));

    const snap = {
      nodeId: 'hl_mvc_1',
      matchKey: bvKey,
      rect: { left: 10, top: 280, width: 178, height: 103 },
      radiusVp: 12,
      winW: 390,
      winH: 844,
      capturedAt: Date.now()
    };
    assert.equal(storyCanHeroPopToCard(STORY_HERO_MODE_CARD, snap, true, 0, 0, bvKey, 390, 844), true);
    assert.equal(storyCanHeroPopToCard(STORY_HERO_MODE_CARD, snap, true, 1, 0, 'bv:BV1other00000', 390, 844), false);
    assert.equal(storyCanHeroPopToCard(STORY_HERO_MODE_CARD, snap, true, 0, 0, 'bv:BV1other00000', 390, 844), false);
    assert.equal(storyCanHeroPopToCard(STORY_HERO_MODE_CARD, snap, true, 0, 0, bvKey, 844, 390), false);
    assert.equal(storyCanHeroPopToCard(STORY_HERO_MODE_CARD, snap, false, 0, 0, bvKey, 390, 844), false);
    assert.equal(storyCanHeroPopToCard(STORY_HERO_MODE_ORB, snap, true, 0, 0, bvKey, 390, 844), false);
    assert.equal(storyCanHeroPopToCard(STORY_HERO_MODE_NONE, snap, true, 0, 0, bvKey, 390, 844), false);

    const flyModel = new StoryHeroFlyModel();
    const srcRect = { left: 10, top: 280, width: 178, height: 103 };
    const landDst = { left: 0, top: 264.5, width: 390, height: 219 };
    const gpuPlan = storyComputeCardFlyerPlan(srcRect, 12, landDst);
    flyModel.armCardPushStart('file:///local/cover.jpg', srcRect, landDst, gpuPlan);
    assert.equal(flyModel.active, true);
    assert.equal(flyModel.syncLoadCover, true);
    assert.equal(flyModel.useBoxMorph, false);
    assert.equal(flyModel.boxW, 390);
    assert.equal(flyModel.boxH, 219);
    assert.equal(flyModel.tx, 10);
    flyModel.applyCardPushEnd(landDst);
    assert.equal(flyModel.scaleX, 1);
    assert.equal(flyModel.scaleY, 1);
    assert.equal(flyModel.tx, 0);
    assert.equal(flyModel.ty, 264.5);
    assert.equal(flyModel.radius, 0);

    const portDst = { left: 0, top: 40.5, width: 390, height: 693 };
    const morphPlan = storyComputeCardFlyerPlan(srcRect, 12, portDst);
    flyModel.armCardPopStart('https://example.com/cover.jpg', portDst, morphPlan);
    assert.equal(flyModel.syncLoadCover, false);
    assert.equal(flyModel.useBoxMorph, true);
    assert.equal(flyModel.boxW, 390);
    assert.equal(flyModel.boxH, 693);
    flyModel.applyCardPopEnd(srcRect, 12, morphPlan);
    assert.equal(flyModel.boxW, 178);
    assert.equal(flyModel.boxH, 103);
    assert.equal(flyModel.tx, 10);
    assert.equal(flyModel.ty, 280);
    assert.equal(flyModel.radius, 12);

    flyModel.reset();
    assert.equal(flyModel.active, false);
    assert.equal(flyModel.coverSrc, '');
    assert.equal(flyModel.useBoxMorph, false);
  });

  it('preserves pending card HeroSourceSnapshot when pushFreshPlayerRoute redirects to Story under storyAutoAllVideos', () => {
    const prevCfg = { ...PrefsStore.settings() };
    try {
      const nextCfg = { ...prevCfg, storyAutoAllVideos: true, longTakeTransitionOn: true };
      PrefsStore.saveSettings(nextCfg);
      AppStorage.setOrCreate('playerWinWidthVp', 390);
      AppStorage.setOrCreate('playerWinHeightVp', 844);

      const mockUiCtx = {
        getComponentUtils: () => ({
          getRectangleById: (_id: string) => ({
            size: { width: 534, height: 309 },
            scale: { x: 1, y: 1 },
            translate: { x: 0, y: 0 },
            windowOffset: { x: 30, y: 840 }
          })
        }),
        px2vp: (v: number) => v / 3
      };

      const targetBvid = 'BV1StoryHero381';
      const matchKey = HeroTransition.playerMatchKey(targetBvid);
      HeroTransition.captureForStory(mockUiCtx as never, 'dock_story_orb', 24);
      HeroTransition.captureForPlayer(mockUiCtx as never, 'hl_mvc_381', 12, matchKey);

      const pushed: Array<{ name: string; param: unknown }> = [];
      const mockStack = {
        pushPath: (info: { name: string; param: unknown }) => {
          pushed.push(info);
        },
        replacePath: (_info: { name: string; param: unknown }) => {}
      };

      pushFreshPlayerRoute(mockStack as never, {
        bvid: targetBvid,
        aid: 0,
        cid: 0,
        title: 'Test Video',
        cover: 'https://i0.hdslb.com/bfs/archive/test381.jpg',
        ownerName: 'UP',
        ownerMid: 1001,
        ownerFace: '',
        duration: 120,
        videoWidth: 1920,
        videoHeight: 1080
      });

      assert.equal(pushed.length, 1);
      assert.equal(pushed[0].name, 'story');
      assert.equal(HeroTransition.consumePendingStorySource(), null);
      const claimed = HeroTransition.consumePendingPlayerSource(matchKey);
      assert.ok(claimed !== null, 'pendingPlayer card snapshot must NOT be cleared on Story redirect');
      assert.equal(claimed!.nodeId, 'hl_mvc_381');
      assert.equal(claimed!.rect.left, 10);
      assert.equal(claimed!.rect.top, 280);
      assert.equal(claimed!.rect.width, 178);
      assert.equal(claimed!.rect.height, 103);

      HeroTransition.captureForPlayer(mockUiCtx as never, 'hl_mvc_381', 12, matchKey);
      HeroTransition.captureForStory(mockUiCtx as never, 'dock_story_orb', 24);
      replaceFreshStoryRoute(mockStack as never, { initialItems: [], startIndex: 0 });
      assert.equal(HeroTransition.consumePendingPlayerSource(matchKey), null);
      assert.equal(HeroTransition.consumePendingStorySource(), null);
    } finally {
      HeroTransition.clearPendingPlayerSource();
      HeroTransition.clearPendingStorySource();
      PrefsStore.saveSettings(prevCfg);
    }
  });

  it('guards HomeFeedCanvas, NavRouteHelper, StoryPage (all back paths) & Index hero-handoff contracts (#381)', () => {
    const homeCanvasSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/home/HomeFeedCanvas.ets'), 'utf8');
    const navHelperSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/NavRouteHelper.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const indexSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/pages/Index.ets'), 'utf8');

    const homeDirectIdx = homeCanvasSrc.indexOf('if (enterStoryDirectly)');
    assert.ok(homeDirectIdx > 0);
    const homeDirectBlock = homeCanvasSrc.slice(homeDirectIdx, homeDirectIdx + 360);
    assert.equal(homeDirectBlock.includes('HeroTransition.clearPendingPlayerSource()'), false);
    assert.equal(homeDirectBlock.includes('HeroTransition.clearPendingStorySource()'), true);

    const navDirectIdx = navHelperSrc.indexOf('if (shouldRedirectPlayerParamToStory(param))');
    assert.ok(navDirectIdx > 0);
    const navDirectBlock = navHelperSrc.slice(navDirectIdx, navDirectIdx + 360);
    assert.equal(navDirectBlock.includes('HeroTransition.clearPendingPlayerSource()'), false);
    assert.equal(navDirectBlock.includes('HeroTransition.clearPendingStorySource()'), true);

    assert.equal(storySrc.includes('consumePendingPlayerSource('), true);
    assert.equal(storySrc.includes('StoryHeroFlyOverlay('), true);
    assert.equal(storySrc.includes('storyComputeHeroStageRect('), true);
    assert.equal(storySrc.includes('storyCanHeroPopToCard('), true);
    assert.equal(indexSrc.includes('handler.onPopEnded(ok);'), true);

    // Both KeyboardShortcuts back handler and NavDestination.onBackPressed must call canHeroPop()
    const canHeroPopMatches = storySrc.match(/if \(this\.canHeroPop\(\)\)/g) ?? [];
    assert.equal(canHeroPopMatches.length, 2, 'Both StoryPage back handlers must use canHeroPop()');
  });
});

// ============================================================================
// Suite 63: Video-Stage Glass Contrast Policy & Brightness/Volume HUD Readability (#382)
// ============================================================================
function srgbRelativeLuminance(r8: number, g8: number, b8: number): number {
  const linearize = (v: number): number => {
    const c = v / 255;
    return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
  };
  return 0.2126 * linearize(r8) + 0.7152 * linearize(g8) + 0.0722 * linearize(b8);
}

function contrastWhiteOverTintedWhite(alpha8: number, rTint: number, gTint: number, bTint: number): number {
  const a = alpha8 / 255;
  const r = 255 * (1 - a) + rTint * a;
  const g = 255 * (1 - a) + gTint * a;
  const b = 255 * (1 - a) + bTint * a;
  const lBg = srgbRelativeLuminance(r, g, b);
  return (1.0 + 0.05) / (lBg + 0.05);
}

describe('Suite 63: Video-Stage Glass Contrast Policy & Brightness/Volume HUD Readability (#382)', () => {
  it('disables native colorInvert on video-stage glass across all strengths and compute tiers', () => {
    for (const strength of [0, 25, 59, 60, 80, 95, 100]) {
      assert.equal(videoStageGlassInvertAllowed(strength, false), false);
      assert.equal(videoStageGlassInvertAllowed(strength, true), false);
    }
  });

  it('maintains WCAG AA white-on-white contrast for HUD glass and graphic contrast for video controls even at 100% strength', () => {
    const hud0 = videoStageGlassTintAlpha(0, false, false, true);
    const hud50 = videoStageGlassTintAlpha(50, false, false, true);
    const hud60 = videoStageGlassTintAlpha(60, false, false, true);
    const hud80 = videoStageGlassTintAlpha(80, false, false, true);
    const hud100 = videoStageGlassTintAlpha(100, false, false, true);
    assert.ok(hud0 > hud50 && hud50 > hud60 && hud60 > hud80 && hud80 > hud100,
      'HUD tint alpha must thin smoothly as strength rises');
    assert.ok(hud100 >= 0x96, 'even at 100% strength HUD glass must retain >= 0x96 smoky obsidian backing');

    const hudCr100 = contrastWhiteOverTintedWhite(hud100, 0x0F, 0x14, 0x20);
    assert.ok(hudCr100 >= 4.5, `HUD 100% contrast ratio on white must be >= 4.5, got ${hudCr100.toFixed(2)}`);

    const btn60 = videoStageGlassTintAlpha(60, false, false, false);
    const btn80 = videoStageGlassTintAlpha(80, false, false, false);
    const btn100 = videoStageGlassTintAlpha(100, false, false, false);
    assert.ok(btn60 > btn80 && btn80 > btn100);
    assert.ok(hud100 > btn100, 'numeric HUD pills must have stronger smoky backing than interactive icon buttons');
    const btnCr100 = contrastWhiteOverTintedWhite(btn100, 0x14, 0x1A, 0x26);
    assert.ok(btnCr100 >= 3.0, `button 100% contrast ratio on white must meet WCAG 3.0:1, got ${btnCr100.toFixed(2)}`);

    assert.ok(videoStageGlassTintAlpha(80, true, false, true) > hud80);
    assert.ok(videoStageGlassTintAlpha(100, false, true, true) >= 0xB8);
    assert.equal(videoStageGlassTintAlpha(Number.NaN, false, false, true), hud80);
    assert.equal(videoStageGlassTintAlpha(999, false, false, true), hud100);
    assert.equal(videoStageGlassTintAlpha(-20, false, false, true), hud0);
  });

  it('keeps non-native Rosen blur fallback tint above contrast floor at 100% strength', () => {
    const blurHud0 = videoStageBlurTintAlpha(0, false, true);
    const blurHud80 = videoStageBlurTintAlpha(80, false, true);
    const blurHud100 = videoStageBlurTintAlpha(100, false, true);
    assert.ok(blurHud0 > blurHud80 && blurHud80 > blurHud100);
    assert.ok(blurHud100 >= 0xA0, 'HUD Rosen blur fallback must keep >= 0xA0 smoky backing at 100%');
    assert.ok(contrastWhiteOverTintedWhite(blurHud100, 0x0F, 0x14, 0x20) >= 5.0);

    const blurBtn100 = videoStageBlurTintAlpha(100, false, false);
    assert.ok(blurBtn100 >= 0x78, 'video button Rosen blur fallback must keep >= 0x78 backing at 100%');
    assert.ok(videoStageBlurTintAlpha(80, true, true) > blurHud80);
  });

  it('locks down Mat, PlayerGestureOverlay, PlayerFsStatus, PlayerPage, StoryGestureOverlay, StoryPage & LivePlayerPage wiring', () => {
    const matSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/Mat.ets'), 'utf8');
    const playerOverlaySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerGestureOverlay.ets'), 'utf8');
    const playerFsStatusSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerFsStatus.ets'), 'utf8');
    const playerPageSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const storyOverlaySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryGestureOverlay.ets'), 'utf8');
    const storyPageSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const liveSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');

    assert.equal(matSrc.includes('videoStageGlassInvertAllowed('), true);
    assert.equal(matSrc.includes('videoStageGlassTintAlpha('), true);
    assert.equal(matSrc.includes('videoStageBlurTintAlpha('), true);
    const makeVideoBlock = matSrc.slice(
      matSrc.indexOf('private static makeVideoStageGlass('),
      matSrc.indexOf('static bar(')
    );
    assert.equal(makeVideoBlock.includes('tint: string | undefined = undefined'), false,
      'makeVideoStageGlass must never leave materialColor undefined at high glassStrength');

    assert.equal(playerOverlaySrc.includes('@Prop glassStrength: number = GLASS_STRENGTH_DEFAULT;'), true);
    assert.equal(playerOverlaySrc.includes('@Prop isFullscreen: boolean = false;'), true);
    assert.equal(playerOverlaySrc.includes(".id('player_gesture_hud')"), true);
    assert.equal(playerOverlaySrc.includes(".id('player_gesture_hud_pct')"), true);
    assert.equal(playerOverlaySrc.includes('const HUD_TEXT_SHADOW: Array<ShadowOptions>'), true);
    assert.equal(playerOverlaySrc.includes('this.isFullscreen ? 248 : 228'), true);
    assert.equal(playerOverlaySrc.includes('this.isFullscreen ? 14 : 13'), true);

    const centerStart = playerPageSrc.indexOf('PlayerCenterGestureHudOverlay({');
    const centerEnd = playerPageSrc.indexOf('})', centerStart);
    assert.ok(centerStart > 0 && centerEnd > centerStart);
    const centerOverlayCall = playerPageSrc.slice(centerStart, centerEnd + 2);
    assert.equal(centerOverlayCall.includes('glassStrength: this.glassStrength'), true);
    assert.equal(centerOverlayCall.includes('isFullscreen: this.isFullscreen'), true);

    // Brother HUD overlays: PlayerFsStatus, Story & LivePlayerPage stay aligned
    assert.equal(playerFsStatusSrc.includes("@StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;"), true);
    assert.equal(playerFsStatusSrc.includes('this.glassStrength, true)'), true);
    assert.equal(storyOverlaySrc.includes('@Prop glassStrength: number = GLASS_STRENGTH_DEFAULT;'), true);
    assert.equal(storyOverlaySrc.includes('const STORY_HUD_TEXT_SHADOW: Array<ShadowOptions>'), true);
    assert.equal(storyPageSrc.includes('glassStrength: this.glassStrength'), true);
    assert.equal(liveSrc.includes(".id('live_gesture_hud')"), true);
    assert.equal(liveSrc.includes(".backgroundColor('#BD000000')"), true);
  });
});

// ============================================================================
// Suite 64: Horizontal Drag Comment Resize Toggle, Bottom Dual-Column Geometry & Contracts (#383)
// ============================================================================
describe('Suite 64: Horizontal Drag Comment Resize Toggle, Bottom Dual-Column Geometry & Contracts (#383)', () => {
  it('normalizes playerDualSplitRatio and computes safe bottom dual-column bounds across foldable and tablet widths', () => {
    assert.equal(DUAL_SPLIT_DEFAULT_RATIO, 0.48);
    assert.equal(normalizeDualSplitRatio(0), 0);
    assert.equal(normalizeDualSplitRatio(-0.3), 0);
    assert.equal(normalizeDualSplitRatio(Number.NaN), 0);
    assert.equal(normalizeDualSplitRatio(0.1), 0.34);
    assert.equal(normalizeDualSplitRatio(0.95), 0.64);
    assert.equal(normalizeDualSplitRatio(0.4156), 0.416);

    // Mate X unfolded (710vp): default 48%:52% -> left 341, right 369
    const mateX = geoBottomDualBounds(710);
    assert.equal(mateX.defaultLeftW, 341);
    assert.equal(mateX.minLeftW, Math.max(DUAL_SPLIT_DRAG_MIN_LEFT_VP, Math.round(710 * 0.34)));
    assert.equal(mateX.maxLeftW, Math.min(Math.round(710 * 0.64), 710 - DUAL_SPLIT_DRAG_MIN_RIGHT_VP));
    assert.equal(geoBottomDualLeftWidth(710), 341);
    assert.equal(geoBottomDualRightWidth(710), 369);

    // Custom persisted ratio widens right comment area cleanly
    assert.equal(geoBottomDualLeftWidth(710, 0.38), 270);
    assert.equal(geoBottomDualRightWidth(710, 0.38), 440);
    // Live drag width overrides persisted ratio and stays strictly clamped
    assert.equal(geoBottomDualLeftWidth(710, 0.58, 280), 280);
    assert.equal(geoBottomDualLeftWidth(710, 0, 50), mateX.minLeftW);
    assert.equal(geoBottomDualLeftWidth(710, 0, 999), mateX.maxLeftW);

    // Minimum dual-column width (600vp): both columns stay protected (>=240vp / >=260vp)
    const minDual = geoBottomDualBounds(600);
    assert.equal(minDual.defaultLeftW, 288);
    assert.equal(minDual.minLeftW, 240);
    assert.equal(minDual.maxLeftW, 340);
    assert.ok(600 - minDual.maxLeftW >= DUAL_SPLIT_DRAG_MIN_RIGHT_VP);

    // Tablet portrait (800vp): full [34%, 64%] drag range
    const tablet = geoBottomDualBounds(800);
    assert.equal(tablet.defaultLeftW, 384);
    assert.equal(tablet.minLeftW, 272);
    assert.equal(tablet.maxLeftW, 512);

    // Pathological narrow width never inverts minLeftW <= defaultLeftW <= maxLeftW
    const narrow = geoBottomDualBounds(400);
    assert.ok(narrow.minLeftW <= narrow.defaultLeftW && narrow.defaultLeftW <= narrow.maxLeftW);
  });

  it('resolves bottom dual-column drag steps with boundary clamping, smooth fine-tuning, magnetic default snap, and stage-below bounds', () => {
    const w = 710;
    const bounds = geoBottomDualBounds(w);

    // Small fine-tune drag away from default does NOT stick back to default
    const fineStep = geoResolveBottomDualDragStep(w, bounds.defaultLeftW, -10, false);
    assert.equal(fineStep.snappedToDefault, false);
    assert.equal(fineStep.stageW, bounds.defaultLeftW - 10);
    assert.equal(fineStep.ratio > 0, true);
    assert.equal(fineStep.hasLeftDefaultDetent, false);

    // Dragging left maximizes right comment panel while protecting left >= 240vp
    const maxComments = geoResolveBottomDualDragStep(w, bounds.defaultLeftW, -300, false);
    assert.equal(maxComments.stageW, bounds.minLeftW);
    assert.equal(maxComments.hitMinBound, true);
    assert.equal(maxComments.hasLeftDefaultDetent, true);
    assert.ok(maxComments.rightPct >= 65);

    // Dragging right clamps cleanly to protect right comment panel >= 260vp
    const maxIntro = geoResolveBottomDualDragStep(w, bounds.defaultLeftW, 300, false);
    assert.equal(maxIntro.stageW, bounds.maxLeftW);
    assert.equal(maxIntro.hitMaxBound, true);
    assert.ok(w - maxIntro.stageW >= DUAL_SPLIT_DRAG_MIN_RIGHT_VP);

    // Returning within +-8vp after leaving detent magnetically snaps back to ratio=0 (48%:52%)
    const snapped = geoResolveBottomDualDragStep(w, bounds.defaultLeftW, -6, true);
    assert.equal(snapped.snappedToDefault, true);
    assert.equal(snapped.stageW, bounds.defaultLeftW);
    assert.equal(snapped.ratio, 0);
    assert.equal(geoFormatSplitRatioText(snapped.stageW, w), '48% : 52%');

    // Bottom dual area strictly sits below status bar + active portrait stage and expands when video collapses
    const dualVp = makeVp({ winW: 710, winH: 780, panelWinW: 710, panelWinH: 780, topInset: 40, largeScreen: true });
    const topNormal = geoBottomDualAreaTop(dualVp, false);
    const heightNormal = geoBottomDualAreaHeight(dualVp, false);
    assert.equal(topNormal, 40 + geoActivePortraitStageHeight(dualVp, false));
    assert.equal(heightNormal, 780 - topNormal);

    const topCollapsed = geoBottomDualAreaTop(dualVp, true);
    const heightCollapsed = geoBottomDualAreaHeight(dualVp, true);
    assert.equal(topCollapsed, 40 + 48);
    assert.equal(heightCollapsed, 780 - 88);
    assert.ok(heightCollapsed > heightNormal);
  });

  it('enforces setting toggle gating and strict mutual exclusivity between wide-split and bottom-dual resize handles', () => {
    const wideBase = {
      isFullscreen: false,
      isWideSplit: true,
      heroActive: false,
      screenLocked: false,
      windowRotating: false,
      orientationTransitioning: false,
      subSheetOpen: false
    };
    assert.equal(playerShouldShowSplitResizeHandle({ ...wideBase, dragResizeEnabled: false }), false);
    assert.equal(playerShouldShowSplitResizeHandle({ ...wideBase, dragResizeEnabled: true }), true);
    assert.equal(playerShouldShowSplitResizeHandle({ ...wideBase, dragResizeEnabled: true, subSheetOpen: true }), false);

    const dualBase = {
      isFullscreen: false,
      isWideSplit: false,
      isBottomDual: true,
      dragResizeEnabled: true,
      heroActive: false,
      screenLocked: false,
      windowRotating: false,
      orientationTransitioning: false,
      subSheetOpen: false
    };
    assert.equal(playerShouldShowDualSplitResizeHandle(dualBase), true);
    assert.equal(playerShouldShowDualSplitResizeHandle({ ...dualBase, dragResizeEnabled: false }), false);
    assert.equal(playerShouldShowDualSplitResizeHandle({ ...dualBase, isWideSplit: true }), false);
    assert.equal(playerShouldShowDualSplitResizeHandle({ ...dualBase, isBottomDual: false }), false);
    assert.equal(playerShouldShowDualSplitResizeHandle({ ...dualBase, isFullscreen: true }), false);
    assert.equal(playerShouldShowDualSplitResizeHandle({ ...dualBase, subSheetOpen: true }), false);
    assert.equal(playerShouldShowDualSplitResizeHandle({ ...dualBase, windowRotating: true }), false);
    assert.equal(playerShouldShowDualSplitResizeHandle({ ...dualBase, screenLocked: true }), false);
    assert.equal(playerShouldShowDualSplitResizeHandle({ ...dualBase, heroActive: true }), false);

    // Mutual exclusivity: wide-split and bottom-dual handles can never both be true simultaneously
    for (const isWide of [false, true]) {
      for (const isDual of [false, true]) {
        const showWide = playerShouldShowSplitResizeHandle({ ...wideBase, isWideSplit: isWide, dragResizeEnabled: true });
        const showDual = playerShouldShowDualSplitResizeHandle({ ...dualBase, isWideSplit: isWide, isBottomDual: isDual });
        assert.equal(showWide && showDual, false);
      }
    }
  });

  it('defaults playerSplitDragResizeOn to false, persists ratio in narrow playback domain, and syncs AppStorage', () => {
    const initial = PrefsStore.settings();
    assert.equal(initial.playerSplitDragResizeOn, false, 'must preserve existing static-divider behavior by default');
    assert.equal(initial.playerDualSplitRatio, 0, 'must default to 48:52 ratio (0)');

    const revBefore = {
      appearance: AppStorage.get<number>('appearanceRev') ?? 0,
      danmaku: AppStorage.get<number>('danmakuRev') ?? 0,
      playback: AppStorage.get<number>('playbackRev') ?? 0,
      filter: AppStorage.get<number>('filterRev') ?? 0,
      general: AppStorage.get<number>('generalRev') ?? 0,
      upRemark: AppStorage.get<number>('upRemarkRev') ?? 0
    };

    const next = PrefsStore.settings();
    next.playerSplitDragResizeOn = true;
    next.playerDualSplitRatio = 0.3914;
    PrefsStore.saveSettings(next);

    assert.equal(PrefsStore.settings().playerSplitDragResizeOn, true);
    assert.equal(PrefsStore.settings().playerDualSplitRatio, 0.391);
    assert.equal(AppStorage.get<boolean>('playerSplitDragResizeOn'), true);
    assert.equal(AppStorage.get<number>('playerDualSplitRatio'), 0.391);
    assert.equal((AppStorage.get<number>('playbackRev') ?? 0) > revBefore.playback, true);
    assert.equal(AppStorage.get<number>('appearanceRev') ?? 0, revBefore.appearance);
    assert.equal(AppStorage.get<number>('danmakuRev') ?? 0, revBefore.danmaku);
    assert.equal(AppStorage.get<number>('filterRev') ?? 0, revBefore.filter);
    assert.equal(AppStorage.get<number>('generalRev') ?? 0, revBefore.general);
    assert.equal(AppStorage.get<number>('upRemarkRev') ?? 0, revBefore.upRemark);

    // Restore clean defaults
    const restore = PrefsStore.settings();
    restore.playerSplitDragResizeOn = false;
    restore.playerDualSplitRatio = 0;
    PrefsStore.saveSettings(restore);
    assert.equal(AppStorage.get<boolean>('playerSplitDragResizeOn'), false);
    assert.equal(AppStorage.get<number>('playerDualSplitRatio'), 0);
  });

  it('wires Settings UI, SettingsRegistry search, PlayerPanelHeader dynamic width, VOD & Live players, #380 speed scaling, and drag reset cleanup', () => {
    const item = SETTINGS_SEARCH_INDEX.find((x) => x.id === 'sr_player_panel_tabs');
    assert.ok(item !== undefined);
    assert.ok(matchSettingsSearchRank(item!, '左右滑动', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '评论区大小', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '下方双栏比例', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '拖拽手柄', false, false) > 0);

    const settingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPlayerPages.ets'), 'utf8');
    const hdrSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPanelHeader.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const liveSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');
    const dividerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerSplitDivider.ets'), 'utf8');

    assert.equal(settingsSrc.includes("'settings_split_drag_resize_toggle'"), true);
    assert.equal(settingsSrc.includes("'settings_dual_split_ratio_row'"), true);
    assert.equal(settingsSrc.includes('c.playerSplitDragResizeOn = v'), true);
    assert.equal(settingsSrc.includes('c.playerDualSplitRatio = nextRatio'), true);

    assert.equal(hdrSrc.includes('@Prop dualLeftWidth: number = 0;'), true);
    assert.equal(hdrSrc.includes('dualLeftInnerWidth()'), true);
    assert.equal(dividerSrc.includes('@Prop contentTopSafe: number = 0;'), true);
    assert.equal(dividerSrc.includes('handleTopY()'), true);
    assert.equal(dividerSrc.includes('Motion.scaleDuration('), true, 'PlayerSplitDivider must keep #380 animationSpeed scaling');

    assert.equal(playerSrc.includes("handleId: 'player_dual_split_resize_handle'"), true);
    assert.equal(playerSrc.includes('dragResizeEnabled: this.playerSplitDragResizeOn'), true);
    assert.equal(playerSrc.includes('dualLeftWidth: this.bottomDualLeftWidth()'), true);
    assert.equal(playerSrc.includes('.width(this.bottomDualLeftWidth())'), true);
    assert.equal(playerSrc.includes('this.dualDragLeftW = -1'), true);
    assert.equal(liveSrc.includes('dragResizeEnabled: this.playerSplitDragResizeOn'), true);
  });
});

// ============================================================================
// Suite 65: UGC Collection Subscription Consolidation (#417 x #399 x #364 x #376)
// ============================================================================
describe('Suite 65: UGC Collection Subscription Consolidation (#417 x #399 x #364 x #376)', () => {
  it('parses season_fav across bool/num/string payloads, enforces idempotent codes + message fallbacks, and supports 2-part/3-part codecs', () => {
    assert.deepEqual(parseSeasonFavFromRelation(null), { known: false, subscribed: false });
    assert.deepEqual(parseSeasonFavFromRelation({ like: true } as any), { known: false, subscribed: false });
    assert.deepEqual(parseSeasonFavFromRelation({ season_fav: true } as any), { known: true, subscribed: true });
    assert.deepEqual(parseSeasonFavFromRelation({ season_fav: false } as any), { known: true, subscribed: false });
    assert.deepEqual(parseSeasonFavFromRelation({ season_fav: 1 } as any), { known: true, subscribed: true });
    assert.deepEqual(parseSeasonFavFromRelation({ season_fav: 0 } as any), { known: true, subscribed: false });
    assert.deepEqual(parseSeasonFavFromRelation({ season_fav: 'true' } as any), { known: true, subscribed: true });
    assert.deepEqual(parseSeasonFavFromRelation({ season_fav: '0' } as any), { known: true, subscribed: false });
    assert.deepEqual(parseSeasonFavFromRelation({ season_fav: 'invalid' } as any), { known: false, subscribed: false });

    assert.equal(API_PATH_SEASON_FAV, '/x/v3/fav/season/fav');
    assert.equal(API_PATH_SEASON_UNFAV, '/x/v3/fav/season/unfav');
    assert.equal(API_PATH_COLLECTED_LIST, '/x/v3/fav/folder/collected/list');
    assert.equal(API_PATH_FAV_SEASON_LIST, '/x/space/fav/season/list');
    assert.equal(API_PATH_FOLDER_FAV, '/x/v3/fav/folder/fav');
    assert.equal(API_PATH_FOLDER_UNFAV, '/x/v3/fav/folder/unfav');

    // Strengthened idempotent checks (preserving #399 11012 + absorbing #417 11011 & server message fallback)
    assert.equal(isSeasonSubscribeIdempotentSuccess(true, 11201, ''), true);
    assert.equal(isSeasonSubscribeIdempotentSuccess(true, 11011, ''), true);
    assert.equal(isSeasonSubscribeIdempotentSuccess(true, 11012, ''), true);
    assert.equal(isSeasonSubscribeIdempotentSuccess(true, 99999, '已收藏过该合集'), true);
    assert.equal(isSeasonSubscribeIdempotentSuccess(true, 99999, '该合集已订阅'), true);
    assert.equal(isSeasonSubscribeIdempotentSuccess(false, 11202, ''), true);
    assert.equal(isSeasonSubscribeIdempotentSuccess(false, 99999, '用户未订阅'), true);
    assert.equal(isSeasonSubscribeIdempotentSuccess(false, 99999, '尚未收藏'), true);
    assert.equal(isSeasonSubscribeIdempotentSuccess(false, 99999, '普通失败'), false);

    // Unified 3-part codec (type=21 season & type=11 collected folder) + 2-part backward compatibility
    assert.equal(COLLECTED_FOLDER_TYPE, 11);
    assert.equal(COLLECTED_UGC_SEASON_TYPE, 21);
    const encSeason = encodeCollectedFavChange(12345, true, COLLECTED_UGC_SEASON_TYPE);
    assert.equal(encSeason, '21:12345:1');
    assert.deepEqual(decodeCollectedFavChange(encSeason), {
      itemType: COLLECTED_UGC_SEASON_TYPE,
      id: 12345,
      subscribed: true
    });
    assert.deepEqual(decodeSeasonFavChange(encSeason), { seasonId: 12345, subscribed: true });

    const encFolder = encodeCollectedFavChange(67890, false, COLLECTED_FOLDER_TYPE);
    assert.equal(encFolder, '11:67890:0');
    assert.deepEqual(decodeCollectedFavChange(encFolder), {
      itemType: COLLECTED_FOLDER_TYPE,
      id: 67890,
      subscribed: false
    });
    assert.equal(decodeSeasonFavChange(encFolder), null, 'season-only decoder must ignore folder (type=11) events');

    // Legacy 2-part format decodes cleanly as UGC season
    assert.deepEqual(decodeCollectedFavChange(encodeSeasonFavChange(888123, true)), {
      itemType: COLLECTED_UGC_SEASON_TYPE,
      id: 888123,
      subscribed: true
    });
    assert.equal(decodeCollectedFavChange('bad'), null);
    assert.equal(decodeCollectedFavChange('21:0:1'), null);
  });

  it('stops pagination cleanly on /x/space/fav/season/list pn=1 full-return quirk and filters/orders season videos non-destructively', () => {
    assert.equal(computeSeasonVideosHasMore(38, 38, 38, 20, 38, false), false);
    assert.equal(computeSeasonVideosHasMore(20, 20, 20, 20, 45, false), true);
    assert.equal(computeSeasonVideosHasMore(20, 20, 0, 20, 45, true), false);
    assert.equal(computeCollectedListHasMore(1, 20, 20, 20, 35, true), true);
    assert.equal(computeCollectedListHasMore(2, 20, 15, 35, 35, false), false);

    const sampleItems = [
      { id: '1', bvid: 'BV1aaa', aid: 1, cid: 1, title: 'HarmonyOS 入门', cover: '', ownerName: 'UP甲', ownerMid: 1, ownerFace: '', viewCount: 0, danmakuCount: 0, likeCount: 0, duration: 10, pubdate: 0, tname: '', badgeText: '', isLive: false, roomId: 0, progressSec: 0 },
      { id: '2', bvid: 'BV1bbb', aid: 2, cid: 2, title: 'ArkTS 进阶', cover: '', ownerName: 'UP乙', ownerMid: 2, ownerFace: '', viewCount: 0, danmakuCount: 0, likeCount: 0, duration: 20, pubdate: 0, tname: '', badgeText: '', isLive: false, roomId: 0, progressSec: 0 }
    ];
    const filtered = filterAndOrderSeasonVideos(sampleItems as any, 'arkts', false);
    assert.equal(filtered.length, 1);
    assert.equal(filtered[0].bvid, 'BV1bbb');
    const reversed = filterAndOrderSeasonVideos(sampleItems as any, '', true);
    assert.equal(reversed[0].bvid, 'BV1bbb');
    assert.equal(sampleItems[0].bvid, 'BV1aaa', 'must not mutate input list');
  });

  it('consolidates #417 gaps into #399 stack without duplicate modules/tabs while enforcing logout cache clear & read-only FavDetail', () => {
    assert.equal(
      fs.existsSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/SeasonSubHelpers.ets')),
      false,
      'Must consolidate into SeasonSubscribeHelper.ets instead of creating duplicate SeasonSubHelpers.ets'
    );

    const httpSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/net/BiliHttp.ets'), 'utf8');
    const favApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliFavoriteApi.ets'), 'utf8');
    const userApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliUserApi.ets'), 'utf8');
    const favPageSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/FavoritesPage.ets'), 'utf8');
    const favDetailSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/FavDetailPage.ets'), 'utf8');
    const mineTabSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/MineTabPage.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');

    // Account logout/switch clears sharedSeasonSubscribeCache alongside followed cache
    assert.equal(httpSrc.includes('sharedSeasonSubscribeCache.clear()'), true);

    // BiliFavoriteApi & BiliUserApi expose season detail paging & folder subscribe/unsubscribe sync
    assert.equal(favApiSrc.includes('API_PATH_FAV_SEASON_LIST'), true);
    assert.equal(favApiSrc.includes('fetchFavSeasonVideosPage('), true);
    assert.equal(favApiSrc.includes('setCollectedFolderSubscribedDetailed('), true);
    assert.equal(favApiSrc.includes('encodeCollectedFavChange('), true);
    assert.equal(favApiSrc.includes('StorageKeys.SEASON_FAV_TICK'), true);
    assert.equal(userApiSrc.includes('fetchFavSeasonVideosPage('), true);
    assert.equal(userApiSrc.includes('setCollectedFolderSubscribedDetailed('), true);

    // FavoritesPage preserves #364 Swiper & #399 collected tab, adds mid<=0 fallback + cover onError + unified folder/season sync
    assert.equal(favPageSrc.includes("id: 'collected'"), true);
    assert.equal(favPageSrc.includes("id: 'sub'"), false, 'Must not create duplicate sub tab alongside collected tab');
    assert.equal(favPageSrc.includes('decodeCollectedFavChange('), true);
    assert.equal(favPageSrc.includes('failedCollectedCoverKeys'), true);
    assert.equal(favPageSrc.includes('item.isSeason ? COLLECTED_UGC_SEASON_TYPE : COLLECTED_FOLDER_TYPE'), true);

    // FavDetailPage supports read-only collected folders (type=11) & subscribed UGC seasons (type=21) + #380 animationSpeed
    assert.equal(favDetailSrc.includes("id('fav_detail_season_sub_btn')"), true);
    assert.equal(favDetailSrc.includes('fetchFavSeasonVideosPage('), true);
    assert.equal(favDetailSrc.includes('setCollectedFolderSubscribedDetailed('), true);
    assert.equal(favDetailSrc.includes('StorageKeys.SEASON_FAV_TICK'), true);
    assert.equal(favDetailSrc.includes("@StorageProp('animationSpeed')"), true);
    assert.equal(favDetailSrc.includes(': Mat.empty())'), true, 'FavDetailPage systemMaterial fallback must use Mat.empty() instead of undefined');

    // PlayerPage activeUgcSeasonId guards empty seasonEpisodes; MineTabPage mentions 订阅合集
    const activeSidBlock = playerSrc.slice(
      playerSrc.indexOf('private activeUgcSeasonId('),
      playerSrc.indexOf('private activeUgcSeasonId(') + 320
    );
    assert.equal(activeSidBlock.includes('seasonEpisodes.length === 0'), true);
    assert.equal(mineTabSrc.includes('订阅合集'), true);
  });
});

// ============================================================================
// Suite 66: Story Deduplication, Sync Persistence, Cursor Continuity & #381 Hero Guard (#420)
// ============================================================================
describe('Suite 66: Story Deduplication, Sync Persistence, Cursor Continuity & #381 Hero Guard (#420)', () => {
  it('normalizes BV1 prefix case while preserving Base58 payload case and deduplicates initialItems cleanly', () => {
    assert.equal(storyNormalizeVideoKey('  bv1AbCdEfG  '), 'BV1AbCdEfG');
    assert.equal(storyNormalizeVideoKey('bV1xYz1234'), 'BV1xYz1234');
    assert.equal(storyNormalizeVideoKey('BV1AbCdEfG'), 'BV1AbCdEfG');
    assert.equal(storyNormalizeVideoKey('av12345'), 'av12345');
    assert.equal(storyNormalizeVideoKey(''), '');

    // Mixed-case prefix collides, while distinct Base58 payload case stays distinct
    const picked = storyPickFreshItems(
      ['BV1AbCdEfG'],
      ['bv1AbCdEfG', 'BV1abcdefg', 'bV1abcdefg', 'BV1ZZZ999'],
      (s: string) => s
    );
    assert.deepEqual(picked, ['BV1abcdefg', 'BV1ZZZ999']);

    // Initial seed list deduplication keeps startIdx aligned when earlier duplicate is dropped
    const initRes = storyDeduplicateInitialItems(
      ['BV1a', 'bv1a', 'BV1b', 'BV1c'],
      2,
      (s: string) => s
    );
    assert.deepEqual(initRes.items, ['BV1a', 'BV1b', 'BV1c']);
    assert.equal(initRes.startIdx, 1);

    const initOutOfBounds = storyDeduplicateInitialItems(['BV1a', 'bv1a'], 5, (s: string) => s);
    assert.deepEqual(initOutOfBounds.items, ['BV1a']);
    assert.equal(initOutOfBounds.startIdx, 0);
  });

  it('keeps server display_id cursor across short Story re-entries and resets on cold start / idle / rollback / wrap', () => {
    const t0 = 1_700_000_000_000;
    assert.equal(storyShouldResetCursorSession(0, t0, 0), true, 'cold start must reset');
    assert.equal(storyShouldResetCursorSession(t0, t0 + 10_000, 0), true, 'prevSeq <= 0 must reset');
    assert.equal(storyShouldResetCursorSession(t0, t0 + 5 * 60_000, 4), false, 'short re-entry (<15m) must continue cursor');
    assert.equal(
      storyShouldResetCursorSession(t0, t0 + STORY_CURSOR_IDLE_RESET_MS - 1, 12),
      false,
      'just under idle window must continue cursor'
    );
    assert.equal(
      storyShouldResetCursorSession(t0, t0 + STORY_CURSOR_IDLE_RESET_MS, 12),
      true,
      'reaching 15m idle must reset cursor'
    );
    assert.equal(storyShouldResetCursorSession(t0, t0 - 1000, 5), true, 'clock rollback must reset cursor');
    assert.equal(storyShouldResetCursorSession(t0, t0 + 1000, 9999), true, 'seq wrap >= 9999 must reset cursor');
  });

  it('retries once on near-tail empty response, drains deferred loadMore, and avoids endless queue-end replay', () => {
    assert.equal(STORY_FEED_PREFETCH_WINDOW, 4);
    assert.equal(storyShouldRetryOnEmptyResponse(0, 0, true, false), false);
    assert.equal(storyShouldRetryOnEmptyResponse(0, 0, true, true), true);
    assert.equal(storyShouldRetryOnEmptyResponse(0, 1, true, true), false);
    assert.equal(storyShouldRetryOnEmptyResponse(0, 0, false, true), false);

    assert.equal(storyShouldDrainDeferredLoadMore(true, true, 8, 10), true);
    assert.equal(storyShouldDrainDeferredLoadMore(true, true, 2, 10), false);
    assert.equal(storyShouldDrainDeferredLoadMore(true, false, 9, 10), false);
    assert.equal(storyShouldDrainDeferredLoadMore(false, true, 9, 10), false);

    assert.equal(storyDecideOnCompleted(3, 10), 'advance');
    assert.equal(storyDecideOnCompleted(9, 10), 'load_and_loop');
    assert.equal(storyDecideOnCompleted(0, 1), 'load_and_loop');
  });

  it('prevents localHistory items with seenTs=0 from bypassing 6h cooldown in stale fallback', () => {
    const nowSec = 2_000_000;
    const cooldownSec = 6 * 3600;
    const seenMap = new Map<string, number>([
      ['BV1cooledOld', nowSec - cooldownSec - 600],
      ['BV1recentHot', nowSec - 120]
    ]);
    const localHist = new Set<string>(['BV1localJustWatched']);
    const candidates = ['BV1localJustWatched', 'BV1recentHot', 'BV1cooledOld', 'bv1cooledOld', 'BV1inSession'];
    const exclude = new Set<string>(['BV1inSession']);

    // Non-empty session: ONLY truly cooled item returned; localHistory item (seenTs=0) MUST NOT bypass cooldown
    const res1 = storySelectStaleFallback(
      candidates,
      (k) => k,
      (k) => seenMap.get(k) ?? 0,
      localHist,
      exclude,
      nowSec,
      cooldownSec,
      6
    );
    assert.deepEqual(res1, ['BV1cooledOld']);

    // Non-empty session with NO cooled items -> returns empty (never recycles recently watched/localHistory videos)
    const res2 = storySelectStaleFallback(
      ['BV1localJustWatched', 'BV1recentHot'],
      (k) => k,
      (k) => seenMap.get(k) ?? 0,
      localHist,
      exclude,
      nowSec,
      cooldownSec,
      6
    );
    assert.deepEqual(res2, []);

    // Cold empty entry (exclude empty) with NO cooled items -> releases emergency fallback sorted oldest-first (localHistory last)
    const res3 = storySelectStaleFallback(
      ['BV1localJustWatched', 'BV1recentHot'],
      (k) => k,
      (k) => seenMap.get(k) ?? 0,
      localHist,
      new Set<string>(),
      nowSec,
      cooldownSec,
      6
    );
    assert.deepEqual(res3, ['BV1recentHot', 'BV1localJustWatched']);
  });

  it('persists per-identity Story seen tables synchronously and migrates legacy v1 without wiping on guest toggle', () => {
    const store = new Map<string, string>();
    let flushSyncCalls = 0;
    let flushAsyncCalls = 0;
    const mockPref = {
      getSync: (key: string, def: any) => (store.has(key) ? store.get(key) : def),
      putSync: (key: string, val: any) => { store.set(key, String(val)); },
      flushSync: () => { flushSyncCalls += 1; },
      flush: () => {
        flushAsyncCalls += 1;
        return Promise.resolve();
      }
    };

    const ps = PrefsStore as any;
    const origPref = ps.pref;
    const origLoaded = ps.recentSeenLoaded;
    const origId = ps.recentSeenIdentity;
    const origDirty = ps.recentSeenDirty;
    const origStory = new Map(ps.recentSeenStory);
    const origRcmd = new Map(ps.recentSeenRcmd);

    try {
      ps.pref = mockPref;
      PrefsStore.clearRecentSeen();
      flushSyncCalls = 0;

      // 1. Seed legacy v1 payload for u_42 and verify seamless cold migration
      const nowSec = Math.floor(Date.now() / 1000);
      store.set('recent_feed_seen_v1', JSON.stringify({ id: 'u_42', story: [{ k: 'bv1LegacyOne', t: nowSec - 60 }], rcmd: [] }));
      ps.recentSeenLoaded = false;
      ps.recentSeenIdentity = '';

      const migratedSet = PrefsStore.getRecentSeenKeys('story', 'u_42');
      assert.equal(migratedSet.has('BV1LegacyOne'), true, 'legacy v1 entry must migrate and normalize prefix');

      // 2. Mark new Story item and verify flushRecentSeenImmediate uses flushSync()
      PrefsStore.markVideoWatched('u_42', 'bv1FreshWatch', true);
      PrefsStore.flushRecentSeenImmediate();
      assert.ok(flushSyncCalls >= 1, 'flushRecentSeenImmediate must invoke synchronous flushSync()');
      assert.ok(store.has('recent_feed_seen_v2_u_42'), 'u_42 seen table must be written to its own per-identity key');

      // 3. Switch to guest mode (toggling guestRcmdMode), mark guest item, then switch back to u_42
      PrefsStore.markRecentSeen('story', 'guest', ['BV1GuestOnly'], true);
      PrefsStore.flushRecentSeenImmediate();
      const guestSet = PrefsStore.getRecentSeenKeys('story', 'guest');
      assert.equal(guestSet.has('BV1GuestOnly'), true);
      assert.equal(guestSet.has('BV1FreshWatch'), false, 'guest must not inherit logged-in seen table');

      // Simulate cold restart back into u_42
      ps.recentSeenLoaded = false;
      ps.recentSeenIdentity = '';
      ps.recentSeenStory.clear();
      ps.recentSeenRcmd.clear();
      const restoredUserSet = PrefsStore.getRecentSeenKeys('story', 'u_42');
      assert.equal(restoredUserSet.has('BV1LegacyOne'), true);
      assert.equal(restoredUserSet.has('BV1FreshWatch'), true, 'u_42 Story seen history must survive guest toggle & cold restart');
      assert.equal(restoredUserSet.has('BV1GuestOnly'), false, 'u_42 must not inherit guest seen table');

      // 3b. Identity upgrade s_tmp -> u_42 merges existing u_42 disk bucket instead of overwriting it
      ps.recentSeenLoaded = false;
      ps.recentSeenIdentity = '';
      ps.recentSeenStory.clear();
      ps.recentSeenRcmd.clear();
      PrefsStore.markRecentSeen('story', 's_tmp', ['BV1BeforeMidReady'], true);
      const upgradedSet = PrefsStore.getRecentSeenKeys('story', 'u_42');
      assert.equal(upgradedSet.has('BV1BeforeMidReady'), true);
      assert.equal(upgradedSet.has('BV1FreshWatch'), true, 's_xxx -> u_mid upgrade must merge existing u_mid disk history');

      // 4. clearRecentSeen wipes all tracked per-identity slots
      PrefsStore.clearRecentSeen();
      assert.equal(store.get('recent_feed_seen_v2_u_42'), '');
      assert.equal(store.get('recent_feed_seen_v2_guest'), '');
      assert.equal(flushAsyncCalls >= 0, true);
    } finally {
      if (ps.recentSeenFlushTimer >= 0) {
        clearTimeout(ps.recentSeenFlushTimer);
        ps.recentSeenFlushTimer = -1;
      }
      ps.pref = origPref;
      ps.recentSeenLoaded = origLoaded;
      ps.recentSeenIdentity = origId;
      ps.recentSeenDirty = origDirty;
      ps.recentSeenStory = origStory;
      ps.recentSeenRcmd = origRcmd;
    }
  });

  it('enforces whole-repo Story routing, Swiper index sync, #381 heroEntrySeedIdx isolation, lifecycle flush, cursor continuity, and PlayerPage watch sync', () => {
    const shellSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/shell/ShellPage.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const abilitySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/entryability/EntryAbility.ets'), 'utf8');
    const feedApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliFeedApi.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');

    // ShellPage bottom-dock Story entry must route through LaunchMode.NEW_INSTANCE pushFreshStoryRoute
    assert.equal(shellSrc.includes('pushFreshStoryRoute('), true);
    assert.equal(shellSrc.includes("pushPathByName('story'"), false);

    // StoryPage keeps Swiper.index in sync with active slide, dedups initialItems, handles queue-end load,
    // AND isolates immutable heroEntrySeedIdx (#381 x #420) so card-pop never mis-fires after swiping away
    assert.equal(storySrc.includes('this.initialIndex = idx;'), true);
    assert.equal(storySrc.includes('private heroEntrySeedIdx: number = 0;'), true);
    assert.equal(storySrc.includes('this.heroEntrySeedIdx'), true);
    assert.equal(storySrc.includes('storyDeduplicateInitialItems<VideoCardItem>('), true);
    assert.equal(storySrc.includes('initRes.startIdx'), true);
    assert.equal(storySrc.includes('initRes.startIndex'), false);
    assert.equal(storySrc.includes('storyDecideOnCompleted('), true);
    assert.equal(storySrc.includes('storyShouldDrainDeferredLoadMore('), true);
    assert.equal(storySrc.includes('nearQueueEnd'), true);

    // EntryAbility synchronously flushes recent-seen on background, hidden, and destroy
    const flushHits = abilitySrc.split('PrefsStore.flushRecentSeenImmediate()').length - 1;
    assert.ok(flushHits >= 3, 'EntryAbility must flush recent-seen on willBackground, background/hidden, and destroy');

    // BiliFeedApi uses continuous cursor rule, pure stale fallback, and never sends pull='true'
    assert.equal(feedApiSrc.includes('storyShouldResetCursorSession('), true);
    assert.equal(feedApiSrc.includes('storySelectStaleFallback<VideoCardItem>('), true);
    assert.equal(feedApiSrc.includes("pull === 'true'") || feedApiSrc.includes("pull = 'true'"), false);

    // PlayerPage writes watched timestamp immediately into recentSeenStory/Rcmd
    assert.equal(playerSrc.includes('PrefsStore.markVideoWatched('), true);
  });
});

// ============================================================================
// Suite 67: Story & Player Not-Interested Feedback, Auto-Next, Home Sync & #397 Divider Guard (#421)
// ============================================================================
describe('Suite 67: Story & Player Not-Interested Feedback, Auto-Next, Home Sync & #397 Divider Guard (#421)', () => {
  const makeCard = (overrides: Record<string, any> = {}): any => ({
    id: overrides.id ?? 'c_1',
    bvid: overrides.bvid ?? 'BV1xx411c7mD',
    aid: overrides.aid ?? 170001,
    cid: overrides.cid ?? 1001,
    title: overrides.title ?? 'Test Video',
    cover: overrides.cover ?? 'https://example.com/c.jpg',
    ownerName: overrides.ownerName ?? 'AuthorA',
    ownerMid: overrides.ownerMid ?? 100,
    ownerFace: overrides.ownerFace ?? '',
    viewCount: overrides.viewCount ?? 1000,
    danmakuCount: overrides.danmakuCount ?? 10,
    likeCount: overrides.likeCount ?? 50,
    duration: overrides.duration ?? 120,
    pubdate: overrides.pubdate ?? 1700000000,
    tname: overrides.tname ?? '科技',
    badgeText: overrides.badgeText ?? '',
    isLive: overrides.isLive ?? false,
    roomId: overrides.roomId ?? 0,
    progressSec: overrides.progressSec ?? 0,
    tid: overrides.tid,
    trackId: overrides.trackId
  });

  it('guards synthetic Story zone placeholder and maps Bilibili reason IDs accurately', () => {
    assert.equal(resolveNotInterestedZone('科技', false), '科技');
    assert.equal(resolveNotInterestedZone('  数码  ', false), '数码');
    assert.equal(resolveNotInterestedZone('竖屏', false), '');
    assert.equal(resolveNotInterestedZone('', false), '');
    assert.equal(resolveNotInterestedZone('游戏', true), '');

    assert.equal(resolveNotInterestedReasonId('content'), 1);
    assert.equal(resolveNotInterestedReasonId('zone'), 3);
    assert.equal(resolveNotInterestedReasonId('up'), 4);
    assert.equal(resolveNotInterestedReasonId('watched'), 13);

    const storyPlaceholder = makeCard({ id: 's1', bvid: 'BV1s1', aid: 101, tname: '竖屏', ownerMid: 10 });
    const otherStory = makeCard({ id: 's2', bvid: 'BV1s2', aid: 102, tname: '竖屏', ownerMid: 20 });
    assert.equal(matchesNotInterestedFilter(otherStory, storyPlaceholder, 'zone'), false);
    assert.equal(matchesNotInterestedFilter(storyPlaceholder, storyPlaceholder, 'zone'), true);
  });

  it('builds complete Player & Live feedback cards with bvToAv fallback and guards stale param metadata in resolvePlayerMoreFeedbackMeta', () => {
    const bv = avToBv(456789);
    const param: any = {
      bvid: bv,
      aid: 0,
      cid: 222,
      title: 'Param Title',
      cover: 'https://example.com/p.jpg',
      ownerName: 'ParamUp',
      ownerMid: 888,
      ownerFace: '',
      duration: 95,
      tname: '知识',
      tid: 201,
      trackId: 'trk_home_123'
    };
    const cardFromParam = buildPlayerFeedbackCard({
      currentBvid: bv,
      currentAid: 0,
      currentCid: 222,
      detail: null,
      param: param,
      videoW: 1920,
      videoH: 1080,
      durationMs: 95000,
      currentMs: 12000,
      likeCount: 66,
      currentTrackId: ''
    });
    assert.ok(cardFromParam !== null);
    assert.equal(cardFromParam.aid, 456789);
    assert.equal(cardFromParam.tname, '知识');
    assert.equal(cardFromParam.tid, 201);
    assert.equal(cardFromParam.trackId, 'trk_home_123');
    assert.equal(cardFromParam.ownerMid, 888);

    // Same video falls back to param while detail loads; switched video with null detail must NOT leak stale param metadata
    const metaSame = resolvePlayerMoreFeedbackMeta(bv, 456789, null, param);
    assert.equal(metaSame.videoKey, bv);
    assert.equal(metaSame.title, 'Param Title');
    assert.equal(metaSame.ownerMid, 888);
    assert.equal(metaSame.zoneName, '知识');

    const metaSwitched = resolvePlayerMoreFeedbackMeta('BV1OtherVideo99', 999, null, param);
    assert.equal(metaSwitched.videoKey, 'BV1OtherVideo99');
    assert.equal(metaSwitched.title, '');
    assert.equal(metaSwitched.ownerMid, 0);
    assert.equal(metaSwitched.zoneName, '');

    const liveCard = buildLiveFeedbackCard(998877, 'Live Title', 'https://example.com/l.jpg', 5566, 'AnchorA');
    assert.ok(liveCard !== null);
    assert.equal(liveCard.isLive, true);
    assert.equal(videoFeedbackKeyOf(liveCard), 'live_998877');
    assert.equal(buildLiveFeedbackCard(0, 'Bad', '', 0, ''), null);
  });

  it('picks next Player video skipping self, blocked UP, and blocked zone across playlist & related', () => {
    const cur = makeCard({ id: 'cur', bvid: 'BV1cur', aid: 1, ownerMid: 10, tname: '科技' });
    const sameUp = makeCard({ id: 'r1', bvid: 'BV1up', aid: 2, ownerMid: 10, tname: '日常' });
    const sameZone = makeCard({ id: 'r2', bvid: 'BV1zn', aid: 3, ownerMid: 20, tname: '科技' });
    const good = makeCard({ id: 'r3', bvid: 'BV1ok', aid: 4, ownerMid: 30, tname: '音乐' });

    const upPlan = pickNextPlayerVideoAfterNotInterested(cur, 'up', [], -1, [sameUp, cur, good]);
    assert.equal(upPlan.source, 'related');
    assert.equal(upPlan.item?.bvid, 'BV1ok');
    assert.equal(upPlan.filteredRelated.length, 1);

    const zonePlan = pickNextPlayerVideoAfterNotInterested(cur, 'zone', [], -1, [sameZone, good]);
    assert.equal(zonePlan.source, 'related');
    assert.equal(zonePlan.item?.bvid, 'BV1ok');

    const playlist = [cur, sameUp, good];
    const plPlan = pickNextPlayerVideoAfterNotInterested(cur, 'up', playlist, 0, [sameZone]);
    assert.equal(plPlan.source, 'playlist');
    assert.equal(plPlan.nextPlaylistIdx, 2);
    assert.equal(plPlan.item?.bvid, 'BV1ok');

    const emptyPlan = pickNextPlayerVideoAfterNotInterested(cur, 'up', [], -1, [sameUp]);
    assert.equal(emptyPlan.source, 'none');
    assert.equal(emptyPlan.item, null);
  });

  it('plans Story not-interested future pruning, seed release, and tail loadMore advance safely', () => {
    const a = makeCard({ id: 'a', bvid: 'BV1a', aid: 11, ownerMid: 100 });
    const b = makeCard({ id: 'b', bvid: 'BV1b', aid: 12, ownerMid: 200 });
    const cSameUp = makeCard({ id: 'c', bvid: 'BV1c', aid: 13, ownerMid: 200 });
    const d = makeCard({ id: 'd', bvid: 'BV1d', aid: 14, ownerMid: 300 });

    // Only indices strictly > currentIndex are removed (descending), never shifting currentIndex
    const planUp = planStoryNotInterested([a, b, cSameUp, d], 1, 'up', true, 12, 'BV1b');
    assert.deepEqual(planUp.removeFutureIndicesDesc, [2]);
    assert.equal(planUp.shouldAdvanceNow, true);
    assert.equal(planUp.nextIndex, 2);
    assert.equal(planUp.shouldAwaitLoadMore, false);
    assert.equal(planUp.shouldClearEntrySeed, true);
    assert.equal(planUp.remainingAfterCurrent, 1);

    // At tail: pause & await loadMoreFeed
    const planTail = planStoryNotInterested([a, b, cSameUp], 1, 'up', true, 12, 'BV1b');
    assert.deepEqual(planTail.removeFutureIndicesDesc, [2]);
    assert.equal(planTail.shouldAdvanceNow, false);
    assert.equal(planTail.shouldAwaitLoadMore, true);
    assert.equal(planTail.nextIndex, -1);

    // autoNext disabled: still prunes future matching items & clears seed, but stays on current slide
    const planStay = planStoryNotInterested([a, b, cSameUp, d], 1, 'up', false, 12, 'BV1b');
    assert.deepEqual(planStay.removeFutureIndicesDesc, [2]);
    assert.equal(planStay.shouldAdvanceNow, false);
    assert.equal(planStay.shouldAwaitLoadMore, false);
    assert.equal(planStay.shouldClearEntrySeed, true);
  });

  it('defaults notInterestedAutoNext to true in playback domain and enforces whole-repo wiring, #397 divider sync & sibling completeness (#421)', () => {
    const def = defaultAppSettings();
    assert.equal(def.notInterestedAutoNext, true);
    assert.equal(classifyPrefsFieldDomain('notInterestedAutoNext'), 'playback');
    const changed = computeChangedPrefsDomains(def, { ...def, notInterestedAutoNext: false });
    assert.equal(changed.playback, true);
    assert.equal(changed.appearance, false);
    assert.equal(changed.danmaku, false);

    const moreSheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerMoreOptionsSheet.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const liveSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const homeSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/home/HomeFeedCanvas.ets'), 'utf8');
    const feedApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliFeedApi.ets'), 'utf8');
    const videoApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliVideoApi.ets'), 'utf8');
    const regSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsRegistry.ets'), 'utf8');
    const mineNavSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/MineNavHelper.ets'), 'utf8');
    const morphSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/home/MorphVideoCard.ets'), 'utf8');
    const cardViewSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/home/VideoCardView.ets'), 'utf8');
    const coverMoreSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/home/VideoCoverMoreButton.ets'), 'utf8');
    const previewSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/home/VideoDetailPreviewHost.ets'), 'utf8');

    assert.equal(moreSheetSrc.includes('player_more_not_interested_btn'), true);
    assert.equal(moreSheetSrc.includes('live_more_not_interested_btn'), true);
    assert.equal(moreSheetSrc.includes('VideoNotInterestedPanel'), true);
    assert.equal(playerSrc.includes('handleCurrentVideoNotInterested('), true);
    assert.equal(playerSrc.includes('pickNextPlayerVideoAfterNotInterested('), true);
    assert.equal(playerSrc.includes('resolvePlayerMoreFeedbackMeta('), true);
    assert.equal(playerSrc.includes('setNotInterestedAutoNextPref('), true);
    assert.equal(liveSrc.includes('handleCurrentLiveNotInterested('), true);
    assert.equal(liveSrc.includes('setNotInterestedAutoNextPref('), true);
    assert.equal(storySrc.includes("id('story_more_btn')"), true);
    assert.equal(storySrc.includes('StoryMoreSheetView'), true);
    assert.equal(storySrc.includes('handleStoryNotInterested('), true);
    assert.equal(storySrc.includes('this.moreSheetOpen'), true);
    assert.equal(storySrc.includes('setNotInterestedAutoNextPref('), true);

    // #397 x #421: HomeFeedCanvas live pruning recomputes refreshDividerCount alongside HomeRcmdCache
    assert.equal(homeSrc.includes("@StorageLink('dislikedVideosTick')"), true);
    assert.equal(homeSrc.includes('pruneExternallyDislikedItems('), true);
    const pruneStart = homeSrc.indexOf('private pruneExternallyDislikedItems(');
    const pruneEnd = homeSrc.indexOf('private handleNotInterested(', pruneStart);
    assert.ok(pruneStart > 0 && pruneEnd > pruneStart);
    const pruneBlock = homeSrc.slice(pruneStart, pruneEnd);
    assert.equal(pruneBlock.includes('recomputeDividerCountAfterFilter('), true, 'pruneExternallyDislikedItems must keep #397 refreshDividerCount aligned');
    assert.equal(pruneBlock.includes('HomeRcmdCache.setSessionItems(remaining, this.refreshDividerCount)'), true);

    // Bilibili V2 zone fallback & synthetic '竖屏' guard across all 4 home card surfaces & MineNavHelper
    assert.equal(feedApiSrc.includes("tname_v2"), true);
    assert.equal(videoApiSrc.includes("tname_v2"), true);
    assert.equal(morphSrc.includes("!== '竖屏'"), true);
    assert.equal(cardViewSrc.includes("!== '竖屏'"), true);
    assert.equal(coverMoreSrc.includes("!== '竖屏'"), true);
    assert.equal(previewSrc.includes("!== '竖屏'"), true);
    assert.equal(mineNavSrc.includes('trackId: item.trackId'), true);
    assert.equal(regSrc.includes('sr_player_not_interested_auto_next'), true);
  });
});

// ============================================================================
// Suite 68: Audio-Only Mode, One-Tap Music Handoff, #381/#421 Reconciliation & 4-Card Parity (#384)
// ============================================================================
describe('Suite 68: Audio-Only Mode, One-Tap Music Handoff, #381/#421 Reconciliation & 4-Card Parity (#384)', () => {
  it('normalizes target modes, preserves default-off quick button, and hides on live rooms', () => {
    assert.equal(normalizePlayerAudioQuickTarget('in_player'), PLAYER_AUDIO_QUICK_TARGET_IN_PLAYER);
    assert.equal(normalizePlayerAudioQuickTarget('music_page'), PLAYER_AUDIO_QUICK_TARGET_MUSIC_PAGE);
    assert.equal(normalizePlayerAudioQuickTarget('unexpected'), PLAYER_AUDIO_QUICK_TARGET_IN_PLAYER);
    assert.equal(playerAudioQuickTargetShortLabel('in_player'), '本页听视频');
    assert.equal(playerAudioQuickTargetShortLabel('music_page'), '转听音乐页');
    assert.ok(playerAudioQuickTargetLabel('in_player').includes('默认'));
    assert.ok(playerAudioQuickTargetLabel('music_page').includes('听音乐'));

    assert.equal(playerShouldShowQuickAudioBtn(false, false), false);
    assert.equal(playerShouldShowQuickAudioBtn(false, true), true);
    assert.equal(playerShouldShowQuickAudioBtn(true, true), false, 'live rooms must never show VOD quick audio button');
  });

  it('arbitrates tap vs long-press quick audio actions with audio-only return and fallback safety', () => {
    assert.equal(playerResolveQuickAudioAction('tap', false, false, 'in_player', true), 'toggle_in_player');
    assert.equal(playerResolveQuickAudioAction('long_press', false, false, 'in_player', true), 'open_music_page');

    assert.equal(playerResolveQuickAudioAction('tap', false, false, 'music_page', true), 'open_music_page');
    assert.equal(playerResolveQuickAudioAction('long_press', false, false, 'music_page', true), 'toggle_in_player');

    assert.equal(playerResolveQuickAudioAction('tap', false, true, 'music_page', true), 'toggle_in_player');
    assert.equal(playerResolveQuickAudioAction('long_press', false, true, 'in_player', true), 'open_music_page');

    assert.equal(playerResolveQuickAudioAction('tap', false, false, 'music_page', false), 'toggle_in_player');
    assert.equal(playerResolveQuickAudioAction('long_press', false, true, 'in_player', false), 'toggle_in_player');
    assert.equal(playerResolveQuickAudioAction('tap', true, false, 'music_page', true), 'none');
  });

  it('resolves remembered audio-only startup state, honors forceVideoMode return, and suppresses auto fullscreen/Story', () => {
    assert.equal(playerResolveInitialAudioOnlyMode(false, false, false, true), false);
    assert.equal(playerResolveInitialAudioOnlyMode(false, false, true, true), true);
    assert.equal(playerResolveInitialAudioOnlyMode(false, false, true, false), false);
    assert.equal(playerResolveInitialAudioOnlyMode(false, true, true, true), false);
    assert.equal(playerResolveInitialAudioOnlyMode(true, false, true, true), false);

    assert.equal(playerShouldAllowAutoFullscreenWithAudioOnly(true), false);
    assert.equal(playerShouldAllowAutoFullscreenWithAudioOnly(false), true);
    assert.equal(playerShouldAllowAutoStoryWithAudioOnly(true), false);
    assert.equal(playerShouldAllowAutoStoryWithAudioOnly(false), true);
  });

  it('reconciles #384 x #381 routing: forceVideoMode & remembered audio-only suppress storyAutoAllVideos hijack', () => {
    const prevSettings = PrefsStore.settings();
    const prevRemembered = PrefsStore.loadRememberedAudioOnlyMode();
    const pushed: Array<{ name: string; param: any }> = [];
    const mockStack: any = {
      pushPathByName: (name: string, param: any) => { pushed.push({ name, param }); },
      pushPath: (info: any) => { pushed.push({ name: info.name, param: info.param }); }
    };
    const baseParam: any = {
      bvid: 'BV1xx411c7mD', aid: 100, cid: 202, title: '测试视频', cover: 'https://c/1.jpg',
      ownerName: 'UP', ownerMid: 7, ownerFace: 'https://f/1.jpg', duration: 180
    };
    try {
      const cfg = defaultAppSettings();
      cfg.storyAutoAllVideos = true;
      cfg.rememberAudioOnlyMode = false;
      PrefsStore.saveSettings(cfg);
      PrefsStore.saveRememberedAudioOnlyMode(false);

      // 1. Baseline #381: storyAutoAllVideos=true routes normal video to Story
      pushed.length = 0;
      pushFreshPlayerRoute(mockStack, baseParam, false);
      assert.equal(pushed[0].name, 'story');

      // 2. Returning via "看视频" (forceVideoMode=true) must go to PlayerPage, never Story
      pushed.length = 0;
      pushFreshPlayerRoute(mockStack, { ...baseParam, forceVideoMode: true }, false);
      assert.equal(pushed[0].name, 'player');

      // 3. Remembered audio-only active suppresses storyAutoAllVideos so PlayerPage opens in audio-only
      cfg.rememberAudioOnlyMode = true;
      PrefsStore.saveSettings(cfg);
      PrefsStore.saveRememberedAudioOnlyMode(true);
      pushed.length = 0;
      pushFreshPlayerRoute(mockStack, baseParam, false);
      assert.equal(pushed[0].name, 'player');

      // 4. Remembered audio-only enabled but last state was video -> Story redirect still works
      PrefsStore.saveRememberedAudioOnlyMode(false);
      pushed.length = 0;
      pushFreshPlayerRoute(mockStack, baseParam, false);
      assert.equal(pushed[0].name, 'story');
    } finally {
      PrefsStore.saveSettings(prevSettings);
      PrefsStore.saveRememberedAudioOnlyMode(prevRemembered);
    }
  });

  it('builds continuous audio handoff queues across playlist, multi-P, collection, bangumi, and single video', () => {
    const baseCard = {
      id: 'c1', bvid: 'BV1xx411c7mD', aid: 100, cid: 202, title: '主视频', cover: 'https://c/1.jpg',
      ownerName: 'UP', ownerMid: 7, ownerFace: 'https://f/1.jpg', viewCount: 10, danmakuCount: 0,
      likeCount: 0, duration: 180, pubdate: 0, tname: '音乐', badgeText: '', isLive: false, roomId: 0, progressSec: 0
    };

    const pl = [
      { ...baseCard, id: 'p0', bvid: 'BV1aa1111111', cid: 101, title: '曲目1' },
      { ...baseCard, id: 'p1', bvid: 'BV1xx411c7mD', cid: 202, title: '曲目2' }
    ];
    const qPl = playerBuildAudioHandoffQueue(baseCard, 202, pl, 1, [], [], false, '');
    assert.equal(qPl.cards.length, 2);
    assert.equal(qPl.index, 1);

    const parts = [
      { cid: 201, page: 1, part: '序章', duration: 90 },
      { cid: 202, page: 2, part: '主歌', duration: 180 },
      { cid: 203, page: 3, part: '', duration: 120 }
    ];
    const qMultiP = playerBuildAudioHandoffQueue(baseCard, 202, [], -1, parts, [], false, '');
    assert.equal(qMultiP.cards.length, 3);
    assert.equal(qMultiP.index, 1);
    assert.equal(qMultiP.cards[1].cid, 202);
    assert.equal(qMultiP.cards[2].title, '主视频 P3');

    const eps = [
      { bvid: 'BV1aa1111111', aid: 1, cid: 11, title: '第一集', cover: '', duration: 60 },
      { bvid: 'BV1xx411c7mD', aid: 100, cid: 202, title: '第二集', cover: '', duration: 180 }
    ];
    const qCol = playerBuildAudioHandoffQueue(baseCard, 202, [], -1, [], eps, false, '深夜播客');
    assert.equal(qCol.cards.length, 2);
    assert.equal(qCol.index, 1);
    assert.equal(qCol.cards[0].tname, '深夜播客');

    const qBgm = playerBuildAudioHandoffQueue(baseCard, 202, [], -1, [], eps, true, '番剧');
    assert.equal(qBgm.cards.length, 1);
    assert.equal(qBgm.index, 0);

    assert.equal(playerCanHandoffToMusicPage(true, 'BV1xx411c7mD', true), false);
    assert.equal(playerCanHandoffToMusicPage(false, '', false), false);
    assert.equal(playerCanHandoffToMusicPage(false, '', true), true);
    assert.equal(playerCanHandoffToMusicPage(false, 'BV1xx411c7mD', false), true);
    assert.equal(playerAudioHandoffOpenMusicDelayMs(false), 0);
    assert.ok(playerAudioHandoffOpenMusicDelayMs(true) >= 120);
  });

  it('accounts for optional quick audio button when checking portrait top bar overflow', () => {
    const withoutAudio: boolean = playerShouldOverflowPortraitTopSubtitle(330, true, false, false, false, false);
    const withAudio: boolean = playerShouldOverflowPortraitTopSubtitle(330, true, false, false, false, true);
    assert.equal(withoutAudio, false);
    assert.equal(withAudio, true);
  });

  it('locks down PrefsStore, PrefsDomains, SettingsRegistry, SettingsPlayerPages, PlayerPage, StoryPage/#421 & all 4 brother card contracts', () => {
    assert.equal(classifyPrefsFieldDomain('playerQuickAudioBtn'), 'playback');
    assert.equal(classifyPrefsFieldDomain('playerAudioQuickTarget'), 'playback');
    assert.equal(classifyPrefsFieldDomain('rememberAudioOnlyMode'), 'playback');

    const audioRegItem = SETTINGS_SEARCH_INDEX.find((x) => x.id === 'sr_player_audio_mode');
    assert.ok(audioRegItem !== undefined, 'sr_player_audio_mode must exist in SettingsRegistry');
    assert.equal(audioRegItem!.route, 'settings_player');
    assert.equal(audioRegItem!.anchorId, 'behavior');
    assert.ok(matchSettingsSearchRank(audioRegItem!, '听音乐', false, false) > 0);
    assert.ok(matchSettingsSearchRank(audioRegItem!, '记住听视频', false, false) > 0);
    assert.ok(matchSettingsSearchRank(audioRegItem!, '仅音频', false, false) > 0);

    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    assert.equal(prefsSrc.includes('playerQuickAudioBtn: false,'), true);
    assert.equal(prefsSrc.includes('playerAudioQuickTarget: PLAYER_AUDIO_QUICK_TARGET_IN_PLAYER,'), true);
    assert.equal(prefsSrc.includes('rememberAudioOnlyMode: false,'), true);
    assert.equal(prefsSrc.includes('StorageKeys.PLAYER_QUICK_AUDIO_BTN'), true);
    assert.equal(prefsSrc.includes('StorageKeys.PLAYER_AUDIO_QUICK_TARGET'), true);
    assert.equal(prefsSrc.includes('StorageKeys.REMEMBER_AUDIO_ONLY_MODE'), true);
    assert.equal(prefsSrc.includes('static loadRememberedAudioOnlyMode(): boolean'), true);
    assert.equal(prefsSrc.includes('static saveRememberedAudioOnlyMode(enabled: boolean): void'), true);

    const settingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPlayerPages.ets'), 'utf8');
    assert.equal(settingsSrc.includes(".id('settings_player_quick_audio_btn')"), true);
    assert.equal(settingsSrc.includes(".id('settings_player_audio_quick_target')"), true);
    assert.equal(settingsSrc.includes(".id('settings_player_remember_audio_only')"), true);
    assert.equal(settingsSrc.includes("this.sheetKind === 'audioQuickTarget'"), true);

    const moreSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerMoreOptionsSheet.ets'), 'utf8');
    assert.equal(moreSrc.includes("label: '转听音乐'"), true);
    assert.equal(moreSrc.includes(".id('player_more_music_tile')"), true);
    assert.equal(moreSrc.includes(".id(this.isLive ? 'live_more_audio_only_tile' : 'player_more_audio_only_tile')"), true);

    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    assert.equal(playerSrc.includes(".id('player_top_audio_btn')"), true);
    assert.equal(playerSrc.includes(".id('player_audio_stage_open_music')"), true);
    assert.equal(playerSrc.includes('handoffToBackgroundListen(openPlayerPage: boolean = false)'), true);
    assert.equal(playerSrc.includes('this.avCtrl.teardownStandbyPiP()'), true);
    assert.equal(playerSrc.includes('this.avCtrl.silenceAndPauseNow(true)'), true);
    assert.equal(playerSrc.includes('loadDirectUrl(directMp4, resumeMs, allowAutoPlay, false, this.audioOnlyMode)'), true);

    const audioMgrSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/player/AudioPlayerManager.ets'), 'utf8');
    assert.equal(audioMgrSrc.includes('forceVideoMode: true'), true);
    assert.equal(audioMgrSrc.includes('openVideoCardInMusicPlayer('), true);

    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    assert.equal(storySrc.includes(".id('story_top_audio_btn')"), true);
    assert.equal(storySrc.includes(".id('story_sheet_listen_music_btn')"), true);
    assert.equal(storySrc.includes('handoffCurrentToMusicPlayer()'), true);
    const handoffIdx = storySrc.indexOf('private handoffCurrentToMusicPlayer()');
    const handoffEnd = storySrc.indexOf('private isCurrentStoryDisliked()', handoffIdx);
    assert.ok(handoffIdx > 0 && handoffEnd > handoffIdx);
    const handoffBlock = storySrc.slice(handoffIdx, handoffEnd);
    assert.equal(handoffBlock.includes('this.moreSheetOpen = false;'), true, '#384 x #421: must close moreSheetOpen on handoff');
    assert.equal(handoffBlock.includes('this.clearStallWatchdog();'), true, '#384 x #421: must clear stall watchdog on handoff');
    assert.equal(handoffBlock.includes('this.pendingAdvanceAfterDislikeIdx = -1;'), true, '#384 x #421: must reset dislike pending advance on handoff');
    assert.equal(storySrc.includes('onOpenMusicPlayer: () => { this.moreSheetOpen = false; this.handoffCurrentToMusicPlayer(); }'), true);

    const storyMoreSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryMoreSheet.ets'), 'utf8');
    assert.equal(storyMoreSrc.includes("id('story_more_listen_music_btn')"), true);
    assert.equal(storyMoreSrc.includes('onOpenMusicPlayer: () => void'), true);

    const homeCanvasSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/home/HomeFeedCanvas.ets'), 'utf8');
    assert.equal(homeCanvasSrc.includes('playerResolveInitialAudioOnlyMode('), true, '#384 x #381: HomeFeedCanvas must honor remembered audio-only mode');

    // All 4 brother video card surfaces (3 popup menus + detail preview modal) must expose "用听音乐播放"
    for (const rel of [
      'entry/src/main/ets/feature/home/VideoCoverMoreButton.ets',
      'entry/src/main/ets/feature/home/VideoCardView.ets',
      'entry/src/main/ets/feature/home/MorphVideoCard.ets',
      'entry/src/main/ets/feature/home/VideoDetailPreviewHost.ets'
    ]) {
      const cardSrc = fs.readFileSync(path.join(REPO_ROOT, rel), 'utf8');
      assert.equal(cardSrc.includes("'用听音乐播放'"), true, `${rel} must expose 用听音乐播放`);
      assert.equal(cardSrc.includes('openVideoCardInMusicPlayer('), true, `${rel} must delegate to AudioPlayerManager.openVideoCardInMusicPlayer`);
    }
  });
});

// ============================================================================
// Suite 69: Commercial Shortlink/Goods Detection, Soft-Ad Kouling Rules & Opus Fallback (#385)
// ============================================================================
describe('Suite 69: Commercial Shortlink/Goods Detection, Soft-Ad Kouling Rules & Opus Fallback (#385)', () => {
  it('detects official cm-yaoyue / cm-cmt / mall shortlinks, goods_cm_control, prefetched cache & excludes gaoneng from site links', () => {
    assert.equal(isCommercialShortPath('/cm-yaoyue-0-3kINE'), true);
    assert.equal(isCommercialShortPath('/cm-cmt-1-1SyUNIjE8zw'), true);
    assert.equal(isCommercialShortPath('/mall-bFd5-6zRCm'), true);
    assert.equal(isCommercialShortPath('/goods-abc'), true);
    assert.equal(isCommercialShortPath('/shop-xyz'), true);
    assert.equal(isCommercialShortPath('/abc1234'), false);

    assert.equal(isCommercialUrl('https://b23.tv/cm-yaoyue-0-3kINE'), true);
    assert.equal(isCommercialUrl('https://b23.tv/cm-cmt-1-1SyUNIjE8zw'), true);
    assert.equal(isCommercialUrl('https://gaoneng.bilibili.com/tetris/page/?pageId=123'), true);
    assert.equal(isCommercialUrl('https://cm.bilibili.com/ad/123'), true);
    assert.equal(isCommercialUrl('https://equity.tmall.com/tm?agentId=c8f6'), true);
    assert.equal(isCommercialUrl('https://uland.taobao.com/ccoupon/edetail?e=abc'), true);
    assert.equal(isCommercialUrl('https://union-click.jd.com/jdc?p=abc'), true);
    assert.equal(isCommercialUrl('tbopen://m.taobao.com/tbopen/index.html'), true);
    assert.equal(isCommercialUrl('openapp.jdmobile://virtual?params=123'), true);
    assert.equal(isCommercialUrl('https://www.bilibili.com/video/BV14hCPzSEm1'), false);
    assert.equal(isCommercialUrl('https://b23.tv/BV14hCPzSEm1'), false);
    assert.equal(isCommercialUrl('https://notjd.com/item/1'), false);

    assert.equal(isBiliSiteUrlOrId('https://gaoneng.bilibili.com/tetris/page/?pageId=123'), false);
    assert.equal(isBiliSiteUrlOrId('https://cm.bilibili.com/landing'), false);
    assert.equal(isBiliSiteUrlOrId('https://b23.tv/cm-yaoyue-0-3kINE'), false);
    assert.equal(isBiliSiteUrlOrId('https://www.bilibili.com/video/BV14hCPzSEm1'), true);
    assert.equal(isBiliSiteUrlOrId('https://b23.tv/abc1234'), true);

    assert.equal(hasCommercialUrlInText('推荐看 https://b23.tv/cm-cmt-1-1SyUNIjE8zw'), true);
    assert.equal(hasCommercialUrlInText('跳转 https://gaoneng.bilibili.com/tetris/page/?pageId=1'), true);
    assert.equal(hasCommercialUrlInText('普通视频 https://b23.tv/abc1234'), false);

    const yaoyueRes = extractCommentJumpMeta({
      message: 'https://b23.tv/cm-yaoyue-0-3kINE 零食优惠券',
      jump_url: {
        'https://b23.tv/cm-yaoyue-0-3kINE': {
          title: '粉丝专属零食优惠券',
          prefix_icon: 'https://i0.hdslb.com/bfs/activity-plat/static/FpFTK6bncr.png',
          app_url_schema: '',
          pc_url: 'https://equity.tmall.com/tm?agentId=c8f6',
          icon_position: 0,
          extra: {
            goods_prefetched_cache: '{"is_ad_loc":true}',
            goods_cm_control: 1,
            is_word_search: false
          }
        }
      }
    });
    assert.equal(yaoyueRes.isGoods, true);
    assert.equal(yaoyueRes.jumpLinks.length, 0);

    const cmtAdRes = extractCommentJumpMeta({
      message: 'https://b23.tv/cm-cmt-1-1SyUNIjE8zw 鱼油优惠券',
      jump_url: {
        'https://b23.tv/cm-cmt-1-1SyUNIjE8zw': {
          title: '粉丝专属鱼油优惠券',
          prefix_icon: 'https://i0.hdslb.com/bfs/activity-plat/static/FpFTK6bncr.png',
          app_url_schema: '',
          pc_url: 'https://gaoneng.bilibili.com/tetris/page/?pageId=1230920445718982656',
          icon_position: 0,
          extra: {
            goods_prefetched_cache: '{"ad_loc":true}',
            goods_cm_control: 1,
            is_word_search: false
          }
        }
      }
    });
    assert.equal(cmtAdRes.isGoods, true);
    assert.equal(cmtAdRes.jumpLinks.length, 0);

    const metaOnlyRes = extractCommentJumpMeta({
      message: '点这里看详情',
      jump_url: {
        '点这里': {
          title: '好物推荐',
          pc_url: '',
          extra: { goods_cm_control: 1, goods_prefetched_cache: '{"ad":1}', is_word_search: false }
        }
      }
    });
    assert.equal(metaOnlyRes.isGoods, true);
    assert.equal(metaOnlyRes.jumpLinks.length, 0);

    const normalRes = extractCommentJumpMeta({
      message: '原视频 BV14hCPzSEm1',
      jump_url: {
        'BV14hCPzSEm1': {
          title: '新三国up锐评神探狄仁杰30',
          pc_url: 'https://www.bilibili.com/video/BV14hCPzSEm1',
          extra: { is_word_search: false }
        }
      }
    });
    assert.equal(normalRes.isGoods, false);
    assert.equal(normalRes.jumpLinks.length, 1);
    assert.equal(normalRes.jumpLinks[0].kind, 'video');
  });

  it('detects dynamic rich_text_nodes goods and commercial cards even when additional is absent', () => {
    const richGoodsNodes = [
      { type: 'RICH_TEXT_NODE_TYPE_TEXT', text: '正宗四川春见耙耙柑', jump_url: '', goods: null },
      {
        type: 'RICH_TEXT_NODE_TYPE_GOODS',
        text: '【手剥】正宗四川春见耙耙...',
        jump_url: 'https://uland.taobao.com/ccoupon/edetail?e=test',
        goods: { type: '1', jump_url: 'https://uland.taobao.com/ccoupon/edetail?e=test' }
      }
    ];
    assert.equal(hasRichTextGoodsNode(richGoodsNodes), true);
    assert.equal(
      detectRawDynamicIsGoods({
        additional: null as unknown as Object,
        desc: { rich_text_nodes: richGoodsNodes }
      }),
      true
    );
    assert.equal(
      detectRawDynamicIsGoods({
        additional: null as unknown as Object,
        major: { opus: { summary: { rich_text_nodes: richGoodsNodes } } }
      }),
      true
    );
    assert.equal(
      detectRawDynamicIsGoods({
        additional: null as unknown as Object,
        major: { common: { jump_url: 'https://b23.tv/cm-yaoyue-0-3kINE' } }
      }),
      true
    );
    assert.equal(
      detectRawDynamicIsGoods({
        additional: null as unknown as Object,
        desc: {
          rich_text_nodes: [
            { type: 'RICH_TEXT_NODE_TYPE_TEXT', text: '复联5主创见面会', jump_url: '', goods: null },
            { type: 'RICH_TEXT_NODE_TYPE_WEB', text: '视频链接', jump_url: 'https://www.bilibili.com/video/BV14hCPzSEm1', goods: null }
          ]
        }
      }),
      false
    );
  });

  it('matches high-confidence Taobao kouling and takeout secret-code soft ads with zero false positives', () => {
    assert.equal(isSoftAdText('109抢李宁棉服，特价200单！！\n长按copy本段话打开手淘下蛋75( CZ193 c2pI6NXMkej(://'), true);
    assert.equal(isSoftAdText('1Copy这条信息桃宝下单！！9$VgkA6OpitHN$:// CZ6135'), true);
    assert.equal(isSoftAdText('纯捡漏的价格！109价格有货的话就先拍！\nCopy这条信息桃宝下单！！( CZ007 GuC46PMc8Jl)/'), true);
    assert.equal(isSoftAdText('Copy这条信息桃宝下单！！( CZ007 GuC46PMc8Jl)'), true);
    assert.equal(isSoftAdText('复制整段打开淘宝领券 88\uFFE5 HU9046 aB12Cd34Ef5\uFFE5'), true);
    assert.equal(isSoftAdText('美团/淘宝APP闪购嗖：233233，直接领29-20神券，亲测有效'), true);
    assert.equal(isSoftAdText('美\u56E3和闪购25-25的券。快去美\u56E3嗖：332211'), true);
    assert.equal(isSoftAdText('周末加码！全是30-25的大额神券！332211这个密令今天加码！'), true);
    assert.equal(isSoftAdText('周三外卖节！全是25-25的大额神券！332211这个密令今天加码！'), true);
    assert.equal(isSoftAdText('点这里领券 https://m.tb.cn/h.g123456'), true);

    assert.equal(isSoftAdText('有幸受邀参加复联5主创见面会暨片段观影礼，见到了雷神美队和唐尼，感谢阿B'), false);
    assert.equal(isSoftAdText('我在淘宝买了同款，看原视频(BV14hCPzSEm1)/'), false);
    assert.equal(isSoftAdText('复制这段 token (a1b2c3d4e5f) 填进配置文件即可'), false);
    assert.equal(isSoftAdText('美团外卖今天送了40分钟，差评'), false);
    assert.equal(isSoftAdText('直播间口令 654321 快来一起开黑'), false);
    assert.equal(isSoftAdText('B站拜年祭口令红包活动开启啦'), false);
    assert.equal(isSoftAdText('淘宝搜了一下手机壳大概 100-200 左右'), false);
    assert.equal(isSoftAdText('短文本'), false);
  });

  it('enforces soft-ad filtering across dynamics and UP-pinned comments while preserving default-off and blacklist/whitelist invariants', () => {
    const prevSettings = PrefsStore.settings();
    const prevBlockedMids = PrefsStore.loadBlockedMids();
    try {
      const base = defaultAppSettings();
      assert.equal(base.blockSoftAdDyn, false);
      assert.equal(base.blockSoftAdComment, false);
      PrefsStore.saveSettings(base);
      PrefsStore.saveBlockedMids([]);

      const dynNormal = {
        id: 'd_norm', type: 'DYNAMIC_TYPE_DRAW', authorMid: 8878219, authorName: '折棒', authorFace: '',
        pubTime: '1小时前', pubAction: '发布了动态', text: '复联5主创见面会观影礼', images: [],
        videoBvid: '', videoAid: 0, videoTitle: '', videoCover: '', videoDurationText: '', videoPlayText: '',
        likeCount: 100, commentCount: 10, forwardCount: 2, isLiked: false, commentOid: '1', commentType: 11,
        origAuthorName: '', origText: '', origVideoBvid: '', origVideoTitle: '', origVideoCover: '',
        isGoods: false, isChargeOnly: false
      };
      const dynSoftAd = {
        ...dynNormal,
        id: 'd_soft',
        text: '美团/淘宝APP闪购嗖：233233，直接领29-20神券，亲测有效'
      };
      const dynFwdSoftAd = {
        ...dynNormal,
        id: 'd_fwd_soft',
        type: 'DYNAMIC_TYPE_FORWARD',
        text: '转发分享一下',
        origText: '1Copy这条信息桃宝下单！！9$VgkA6OpitHN$:// CZ6135'
      };
      const dynBlockedUp = {
        ...dynNormal,
        id: 'd_blocked',
        authorMid: 999001,
        authorName: '黑名单UP'
      };

      assert.equal(HomeFilterEngine.filterDynamics([dynNormal, dynSoftAd, dynFwdSoftAd], false).length, 3);

      const dynCfg = defaultAppSettings();
      dynCfg.blockSoftAdDyn = true;
      dynCfg.dynBlockedKeywords = ['见面会'];
      dynCfg.homeFilter.blockedUps = [{ mid: 999001, name: '黑名单UP' }];
      dynCfg.homeFilter.whitelistUps = [{ mid: 8878219, name: '折棒' }];
      PrefsStore.saveSettings(dynCfg);

      const dynKept = HomeFilterEngine.filterDynamics([dynNormal, dynSoftAd, dynFwdSoftAd, dynBlockedUp], false);
      assert.deepEqual(dynKept.map(d => d.id), ['d_norm']);

      const cmtUpPinnedAd = {
        rpid: 'c_ad_top', oid: '117735220576635', type: 1, mid: 8878219, uname: '折棒', avatar: '', level: 6,
        content: 'Copy这条信息桃宝下单！！( CZ007 GuC46PMc8Jl)/',
        likeCount: 50, replyCount: 2, isLiked: false, isDisliked: false, ctime: 1700000000, location: '',
        isTop: true, isUpOwner: true, subReplies: [], isGoods: false
      };
      const cmtUpPinnedNormal = {
        ...cmtUpPinnedAd,
        rpid: 'c_norm_top',
        content: '本期视频耗时三天剪辑，感谢大家支持！'
      };
      const cmtWithSubAd = {
        ...cmtUpPinnedNormal,
        rpid: 'c_parent',
        mid: 12345,
        isTop: false,
        isUpOwner: false,
        content: '这期讲解很清晰，已三连收藏',
        subReplies: [{
          ...cmtUpPinnedAd,
          rpid: 'c_sub_ad',
          isTop: false,
          content: '周末加码！全是30-25的大额神券！332211这个密令今天加码！'
        }]
      };

      PrefsStore.saveSettings(defaultAppSettings());
      const cmtOff = HomeFilterEngine.filterComments([cmtUpPinnedAd, cmtUpPinnedNormal, cmtWithSubAd], 8878219, false);
      assert.equal(cmtOff.length, 3);
      assert.equal(cmtOff[2].subReplies.length, 1);

      const cmtCfg = defaultAppSettings();
      cmtCfg.blockSoftAdComment = true;
      cmtCfg.exemptTopComment = true;
      cmtCfg.exemptUpOwnerComment = true;
      cmtCfg.replyBlockedKeywords = ['剪辑'];
      PrefsStore.saveSettings(cmtCfg);
      const cmtOn = HomeFilterEngine.filterComments([cmtUpPinnedAd, cmtUpPinnedNormal, cmtWithSubAd], 8878219, false);
      assert.deepEqual(cmtOn.map(c => c.rpid), ['c_norm_top', 'c_parent']);
      assert.equal(cmtOn[1].subReplies.length, 0, 'soft-ad sub-reply must also be removed recursively');
    } finally {
      PrefsStore.saveSettings(prevSettings);
      PrefsStore.saveBlockedMids(prevBlockedMids);
    }
  });

  it('routes blockSoftAdDyn/blockSoftAdComment to filter domain, updates signatures/backup/search & locks brother contracts', () => {
    const def = defaultAppSettings();
    const dynOn = { ...def, blockSoftAdDyn: true };
    const cmtOn = { ...def, blockSoftAdComment: true };

    assert.equal(classifyPrefsFieldDomain('blockSoftAdDyn'), 'filter');
    assert.equal(classifyPrefsFieldDomain('blockSoftAdComment'), 'filter');
    assert.deepEqual(computeChangedPrefsDomains(def, dynOn), {
      appearance: false, danmaku: false, playback: false, filter: true, general: false, upRemarks: false, any: true
    });
    assert.deepEqual(computeChangedPrefsDomains(def, cmtOn), {
      appearance: false, danmaku: false, playback: false, filter: true, general: false, upRemarks: false, any: true
    });

    assert.notEqual(computeDynamicFilterSignature(def), computeDynamicFilterSignature(dynOn));
    assert.notEqual(AiCommentGuard.dropFilterSignature(def), AiCommentGuard.dropFilterSignature(cmtOn));

    const bothOn = { ...def, blockSoftAdDyn: true, blockSoftAdComment: true };
    const exported = buildFilterRulesBundleJson(bothOn, []);
    const restored = defaultAppSettings();
    assert.equal(applyImportedFilterRulesToSettings(exported, restored).ok, true);
    assert.equal(restored.blockSoftAdDyn, true);
    assert.equal(restored.blockSoftAdComment, true);

    for (const q of ['淘口令', '软广', '密令', '置顶广告', '商业短链']) {
      const hits = SETTINGS_SEARCH_INDEX.filter(
        it => matchSettingsSearchRank(it, q, false, false) > 0
      );
      assert.ok(
        hits.some(it => it.route === 'settings_dyn_comment'),
        `Settings search query "${q}" must hit settings_dyn_comment`
      );
    }

    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    const dynApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliDynamicApi.ets'), 'utf8');
    const cmtApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliCommentApi.ets'), 'utf8');
    const dynSettingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDynCommentPage.ets'), 'utf8');
    const dfySettingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDafeiyuPage.ets'), 'utf8');
    const upSpaceSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/up/UpSpacePage.ets'), 'utf8');
    const dynTabSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicTabPage.ets'), 'utf8');

    assert.equal(prefsSrc.includes("mergeBool('blockSoftAdDyn', def.blockSoftAdDyn)"), true);
    assert.equal(prefsSrc.includes("mergeBool('blockSoftAdComment', def.blockSoftAdComment)"), true);
    assert.equal(prefsSrc.includes('AppStorage.setOrCreate(StorageKeys.BLOCK_SOFT_AD_DYN, cfg.blockSoftAdDyn)'), true);
    assert.equal(prefsSrc.includes('AppStorage.setOrCreate(StorageKeys.BLOCK_SOFT_AD_COMMENT, cfg.blockSoftAdComment)'), true);

    const opusFallbackIdx = dynApiSrc.indexOf('private static async fetchUpOpusSinglePage');
    const detailIdx = dynApiSrc.indexOf('static async fetchDynamicDetail');
    assert.ok(opusFallbackIdx > 0 && detailIdx > opusFallbackIdx);
    const opusBlock = dynApiSrc.slice(opusFallbackIdx, detailIdx);
    assert.equal(opusBlock.includes('HomeFilterEngine.filterDynamics(opOut, true)'), true);
    assert.equal(opusBlock.includes('collectFilteredDynamicPages('), true);

    assert.equal(cmtApiSrc.includes("'goods_cm_control': u.goodsCmControl"), true);
    assert.equal(cmtApiSrc.includes("'goods_prefetched_cache': u.goodsPrefetchedCache"), true);
    assert.equal(cmtApiSrc.includes('!blockSoftAd || !isSoftAdText('), true);

    assert.equal(dynSettingsSrc.includes("id('settings_block_soft_ad_dyn_toggle')"), true);
    assert.equal(dynSettingsSrc.includes("id('settings_block_soft_ad_comment_toggle')"), true);
    assert.equal(dfySettingsSrc.includes("id('settings_dafeiyu_ad_filter_link')"), true);

    assert.equal(upSpaceSrc.includes("@StorageLink('filterRev') @Watch('onFilterRev')"), true);
    assert.equal(upSpaceSrc.includes('computeDynamicFilterSignature('), true);
    assert.equal(dynTabSrc.includes('AiCommentGuard.dropFilterSignature('), true);
  });
});

// ============================================================================
// Suite 70: Dock Custom Split-Preview Token Reactivity, OLED Pure-Black Sync & Sibling @Builder Audit (#386)
// ============================================================================
describe('Suite 70: Dock Custom Split-Preview Token Reactivity, OLED Pure-Black Sync & Sibling @Builder Audit (#386)', () => {
  it('computes split-preview Blank placement strictly by live slotToken index across reorders and presets', () => {
    assert.equal(shouldInsertDockSplitPreviewSpacer(['capsule', 'orb:search'], 'capsule', 'center'), false);
    assert.equal(shouldInsertDockSplitPreviewSpacer(['capsule', 'orb:search'], 'capsule', 'right'), false);
    assert.equal(shouldInsertDockSplitPreviewSpacer(['capsule', 'orb:search'], 'capsule', 'left'), false);
    assert.equal(shouldInsertDockSplitPreviewSpacer(['capsule', 'spacer:1', 'orb:search'], 'capsule', 'split'), false);
    assert.equal(shouldInsertDockSplitPreviewSpacer(['capsule'], 'capsule', 'split'), false);
    assert.equal(shouldInsertDockSplitPreviewSpacer(['capsule', 'orb:search'], 'orb:missing', 'split'), false);

    assert.equal(shouldInsertDockSplitPreviewSpacer(['capsule', 'orb:search'], 'capsule', 'split'), true);
    assert.equal(shouldInsertDockSplitPreviewSpacer(['capsule', 'orb:search'], 'orb:search', 'split'), false);
    assert.equal(shouldInsertDockSplitPreviewSpacer(['orb:search', 'capsule'], 'orb:search', 'split'), true);
    assert.equal(shouldInsertDockSplitPreviewSpacer(['orb:search', 'capsule'], 'capsule', 'split'), false);

    assert.equal(shouldInsertDockSplitPreviewSpacer(['capsule', 'orb:story', 'orb:search'], 'capsule', 'split'), true);
    assert.equal(shouldInsertDockSplitPreviewSpacer(['capsule', 'orb:story', 'orb:search'], 'orb:story', 'split'), false);
    assert.equal(shouldInsertDockSplitPreviewSpacer(['capsule', 'orb:story', 'orb:search'], 'orb:search', 'split'), false);

    assert.equal(shouldInsertDockSplitPreviewSpacer(['orb:search', 'orb:story', 'capsule'], 'orb:search', 'split'), false);
    assert.equal(shouldInsertDockSplitPreviewSpacer(['orb:search', 'orb:story', 'capsule'], 'orb:story', 'split'), true);
    assert.equal(shouldInsertDockSplitPreviewSpacer(['orb:search', 'orb:story', 'capsule'], 'capsule', 'split'), false);

    assert.equal(shouldInsertDockSplitPreviewSpacer(['orb:search', 'capsule', 'orb:story'], 'orb:search', 'split'), true);
    assert.equal(shouldInsertDockSplitPreviewSpacer(['orb:search', 'capsule', 'orb:story'], 'capsule', 'split'), true);
    assert.equal(shouldInsertDockSplitPreviewSpacer(['orb:search', 'capsule', 'orb:story'], 'orb:story', 'split'), false);
  });

  it('locks down pureBlackDark sync, token-based split preview, and remaining sibling pass-by-value @Builder fixes', () => {
    const dockPageSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDockCustomPage.ets'),
      'utf8'
    );
    const widgetsSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsWidgets.ets'),
      'utf8'
    );
    const reserveSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicReserveCard.ets'),
      'utf8'
    );
    const dynTabSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicTabPage.ets'),
      'utf8'
    );
    const mediaSheetsSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerMediaSheets.ets'),
      'utf8'
    );

    assert.equal(dockPageSrc.includes("@StorageLink('pureBlackDark') pureBlackDark: boolean = false;"), true);
    assert.equal(dockPageSrc.includes('shouldInsertDockSplitPreviewSpacer('), true);
    assert.equal(dockPageSrc.includes('ForEach(this.displayBottomSlots(), (slotToken: string) => {'), true);
    assert.equal(dockPageSrc.includes('this.shouldInsertSplitPreviewSpacer(this.displayBottomSlots(), slotToken)'), true);

    const chipStruct = widgetsSrc.slice(widgetsSrc.indexOf('export struct SettingsChipSelectorRow'));
    assert.equal(chipStruct.includes("@StorageLink('pureBlackDark') pureBlackDark: boolean = false;"), true);
    assert.equal(chipStruct.includes('this.pureBlackDark'), true);

    assert.equal(reserveSrc.includes('infoColumn(r: DynamicReserveInfo)'), false);
    assert.equal(reserveSrc.includes('actionButton(r: DynamicReserveInfo'), false);
    assert.equal(reserveSrc.includes('infoColumn()'), true);
    assert.equal(reserveSrc.includes('actionButton()'), true);

    assert.equal(dynTabSrc.includes('upLiveBannerFor(upIdx: number'), false);
    assert.equal(dynTabSrc.includes('upLiveBannerFor(previewOnly: boolean)'), true);
    assert.equal(dynTabSrc.includes('this.liveBannerUp(previewOnly)'), true);

    assert.equal(mediaSheetsSrc.includes('coinOptionCard(amount: number, subtitle: string, enabled: boolean)'), false);
    assert.equal(mediaSheetsSrc.includes('coinOptionCard(amount: number)'), true);
    assert.equal(mediaSheetsSrc.includes('this.isCoinAmountEnabled(amount)'), true);
    assert.equal(mediaSheetsSrc.includes('this.coinAmountSubtitle(amount)'), true);
  });
});

// ============================================================================
// Suite 71: Comment Card Spacing Adjustment, Persistence & Full 10-Surface Consistency (#388)
// ============================================================================
describe('Suite 71: Comment Card Spacing Adjustment, Persistence & Full 10-Surface Consistency (#388)', () => {
  it('normalizes commentCardSpacing modes, preserves standard default, and isolates domain changes to filter', () => {
    assert.equal(COMMENT_SPACING_DEFAULT, COMMENT_SPACING_STANDARD);
    assert.equal(COMMENT_SPACING_OPTIONS.length, 4);
    assert.equal(normalizeCommentCardSpacing(undefined), COMMENT_SPACING_STANDARD);
    assert.equal(normalizeCommentCardSpacing(null), COMMENT_SPACING_STANDARD);
    assert.equal(normalizeCommentCardSpacing(''), COMMENT_SPACING_STANDARD);
    assert.equal(normalizeCommentCardSpacing('bogus'), COMMENT_SPACING_STANDARD);
    assert.equal(normalizeCommentCardSpacing('tight'), COMMENT_SPACING_TIGHT);
    assert.equal(normalizeCommentCardSpacing('compact'), COMMENT_SPACING_COMPACT);
    assert.equal(normalizeCommentCardSpacing('standard'), COMMENT_SPACING_STANDARD);
    assert.equal(normalizeCommentCardSpacing('relaxed'), COMMENT_SPACING_RELAXED);

    assert.equal(commentCardSpacingLabel('tight'), '极紧凑');
    assert.equal(commentCardSpacingLabel('compact'), '紧凑');
    assert.equal(commentCardSpacingLabel('standard'), '标准');
    assert.equal(commentCardSpacingLabel('relaxed'), '宽松');
    assert.equal(commentCardSpacingLabel(undefined), '标准');
    assert.equal(commentCardSpacingFullLabel('standard'), '标准（默认）');

    const def = defaultAppSettings();
    assert.equal(def.commentCardSpacing, 'standard');
    assert.equal(classifyPrefsFieldDomain('commentCardSpacing'), 'filter');

    const dom = computeChangedPrefsDomains(
      { ...def, commentCardSpacing: 'standard' },
      { ...def, commentCardSpacing: 'compact' }
    );
    assert.equal(dom.filter, true);
    assert.equal(dom.appearance, false);
    assert.equal(dom.playback, false);
    assert.equal(dom.danmaku, false);
    assert.equal(dom.general, false);
    assert.equal(dom.upRemarks, false);

    const prevSaved = PrefsStore.settings();
    try {
      const s1 = PrefsStore.settings();
      s1.commentCardSpacing = 'tight';
      PrefsStore.saveSettings(s1);
      assert.equal(PrefsStore.settings().commentCardSpacing, 'tight');
      assert.equal(AppStorage.get('commentCardSpacing'), 'tight');

      const sInvalid = PrefsStore.settings();
      (sInvalid as unknown as Record<string, string>).commentCardSpacing = 'unknown_tier';
      PrefsStore.saveSettings(sInvalid);
      assert.equal(PrefsStore.settings().commentCardSpacing, 'standard');
      assert.equal(AppStorage.get('commentCardSpacing'), 'standard');
    } finally {
      PrefsStore.saveSettings(prevSaved);
    }
  });

  it('preserves exact legacy standard metrics pixel-for-pixel and scales monotonically across all 4 tiers', () => {
    const pStdNormal = resolvePlayerCommentSpacing('standard', false, false, 14);
    assert.deepEqual(pStdNormal, {
      listPadH: 14,
      listPadTop: 8,
      listSpace: 10,
      cardPadH: 12,
      cardPadTop: 12,
      cardPadBottom: 12,
      cardRadius: 16,
      rowGap: 10,
      avatarSize: 34,
      contentGap: 5,
      actionMinHeight: 36,
      actionPadV: 7
    });

    const pStdSplit = resolvePlayerCommentSpacing('standard', true, false, 14);
    assert.equal(pStdSplit.listPadH, 10);
    assert.equal(pStdSplit.cardPadH, 12);

    const pStdShort = resolvePlayerCommentSpacing('standard', false, true, 14);
    assert.equal(pStdShort.listSpace, 7);
    assert.equal(pStdShort.listPadTop, 4);
    assert.equal(pStdShort.cardPadH, 10);
    assert.equal(pStdShort.cardPadTop, 9);
    assert.equal(pStdShort.cardPadBottom, 8);
    assert.equal(pStdShort.rowGap, 8);
    assert.equal(pStdShort.avatarSize, 30);
    assert.equal(pStdShort.contentGap, 4);

    const combos: Array<[boolean, boolean]> = [[false, false], [true, false], [false, true], [true, true]];
    for (const [split, compactLayout] of combos) {
      const mTight = resolvePlayerCommentSpacing('tight', split, compactLayout, 14);
      const mComp = resolvePlayerCommentSpacing('compact', split, compactLayout, 14);
      const mStd = resolvePlayerCommentSpacing('standard', split, compactLayout, 14);
      const mRel = resolvePlayerCommentSpacing('relaxed', split, compactLayout, 14);
      const keys: Array<keyof typeof mStd> = [
        'listPadH', 'listPadTop', 'listSpace', 'cardPadH', 'cardPadTop',
        'cardPadBottom', 'cardRadius', 'rowGap', 'avatarSize', 'contentGap',
        'actionMinHeight', 'actionPadV'
      ];
      for (const k of keys) {
        assert.ok(mTight[k] <= mComp[k] && mComp[k] <= mStd[k] && mStd[k] <= mRel[k],
          `Player spacing ${k} must be monotonic for split=${split}, compact=${compactLayout}`);
      }
      assert.ok(mTight.actionMinHeight >= 30, 'Tight mode must preserve >= 30vp touch target height');
      assert.ok(mTight.avatarSize >= 28, 'Tight mode avatar must remain readable');
      assert.ok(mTight.listPadH + mTight.cardPadH < mStd.listPadH + mStd.cardPadH,
        'Tight mode must genuinely reduce horizontal box spacing');
      assert.ok(mTight.cardPadTop + mTight.cardPadBottom + mTight.listSpace < mStd.cardPadTop + mStd.cardPadBottom + mStd.listSpace,
        'Tight mode must genuinely reduce vertical box spacing');
    }

    const dStd = resolveCardCommentSpacing('standard', 12, 10, 34, 4);
    assert.equal(dStd.cardPadH, 12);
    assert.equal(dStd.listSpace, 10);
    assert.equal(dStd.avatarSize, 34);
    assert.equal(dStd.actionPadTop, 4);
    const dTight = resolveCardCommentSpacing('tight', 12, 10, 34, 4);
    const dComp = resolveCardCommentSpacing('compact', 12, 10, 34, 4);
    const dRel = resolveCardCommentSpacing('relaxed', 12, 10, 34, 4);
    assert.ok(dTight.cardPadH < dComp.cardPadH && dComp.cardPadH < dStd.cardPadH && dStd.cardPadH < dRel.cardPadH);
    assert.ok(dTight.listSpace < dComp.listSpace && dComp.listSpace < dStd.listSpace && dStd.listSpace < dRel.listSpace);

    const aStd = resolveCardCommentSpacing('standard', 10, 10, 32, 4);
    assert.equal(aStd.cardPadH, 10);
    assert.equal(aStd.avatarSize, 32);

    const fStd = resolveFlatCommentSpacing('standard', 18, 8, 6, 4, 32, 38, 8);
    assert.equal(fStd.padH, 18);
    assert.equal(fStd.listSpace, 8);
    assert.equal(fStd.padTop, 6);
    assert.equal(fStd.padBottom, 4);
    assert.equal(fStd.avatarSize, 32);
    assert.equal(fStd.actionMinHeight, 38);
    assert.equal(fStd.secondaryActionMinHeight, 36);
    const fTight = resolveFlatCommentSpacing('tight', 18, 8, 6, 4, 32, 38, 8);
    const fComp = resolveFlatCommentSpacing('compact', 18, 8, 6, 4, 32, 38, 8);
    const fRel = resolveFlatCommentSpacing('relaxed', 18, 8, 6, 4, 32, 38, 8);
    assert.ok(fTight.padH < fComp.padH && fComp.padH < fStd.padH && fStd.padH < fRel.padH);
    assert.ok(fTight.listSpace < fComp.listSpace && fComp.listSpace < fStd.listSpace && fStd.listSpace < fRel.listSpace);
    assert.ok(fTight.actionMinHeight >= 30 && fTight.secondaryActionMinHeight >= 30);

    // DynamicTabPage inline comment sheet baseline pixel-exact check
    const dynSheetStd = resolveFlatCommentSpacing('standard', 16, 10, 4, 4, 34, 34, 6);
    assert.equal(dynSheetStd.padH, 16);
    assert.equal(dynSheetStd.listSpace, 10);
    assert.equal(dynSheetStd.padTop, 4);
    assert.equal(dynSheetStd.padBottom, 4);
    assert.equal(dynSheetStd.avatarSize, 34);
    assert.equal(dynSheetStd.actionMinHeight, 34);

    const spStd = resolveSubReplyPreviewSpacing('standard', false);
    assert.deepEqual(spStd, {
      boxPadH: 10, boxPadV: 8, itemGap: 5, topMargin: 2, entryPadLeft: 9, entryPadRight: 8, entryPadV: 5
    });
    const spCompactStd = resolveSubReplyPreviewSpacing('standard', true);
    assert.equal(spCompactStd.boxPadH, 9);
    assert.equal(spCompactStd.boxPadV, 7);
    assert.equal(spCompactStd.itemGap, 4);
    const spTight = resolveSubReplyPreviewSpacing('tight', false);
    const spRel = resolveSubReplyPreviewSpacing('relaxed', false);
    assert.ok(spTight.boxPadH < spStd.boxPadH && spStd.boxPadH < spRel.boxPadH);
    assert.ok(spTight.boxPadV < spStd.boxPadV && spStd.boxPadV < spRel.boxPadV);

    const srStd = resolveSubReplyRootSpacing('standard', 18);
    assert.equal(srStd.padH, 18);
    assert.equal(srStd.rootPadTop, 12);
    assert.equal(srStd.rootPadBottom, 14);
    assert.equal(srStd.dividerHeight, 8);
    assert.equal(srStd.actionMinHeight, 38);
    const srTight = resolveSubReplyRootSpacing('tight', 18);
    const srRel = resolveSubReplyRootSpacing('relaxed', 18);
    assert.ok(srTight.padH < srStd.padH && srStd.padH < srRel.padH);
    assert.ok(srTight.rootPadTop < srStd.rootPadTop && srStd.rootPadTop < srRel.rootPadTop);
    assert.ok(srTight.actionMinHeight >= 30 && srTight.deleteMinHeight >= 30);
  });

  it('registers SettingsRegistry search keywords and wires CommentSpacingPolicy across all 10 comment surfaces', () => {
    const item = SETTINGS_SEARCH_INDEX.find((x) => x.id === 'sr_comment_card_spacing');
    assert.ok(item !== undefined, 'sr_comment_card_spacing must exist in SettingsRegistry');
    assert.equal(item!.route, 'settings_dyn_comment');
    assert.equal(item!.anchorId, 'comment_ui');
    assert.ok(matchSettingsSearchRank(item!, '评论间距', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '信息框', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '紧凑', false, false) > 0);

    const dynCfgSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDynCommentPage.ets'), 'utf8');
    assert.equal(dynCfgSrc.includes("'settings_comment_card_spacing_row'"), true);
    assert.equal(dynCfgSrc.includes('CommentSpacingSheet({'), true);
    const rowIdx = dynCfgSrc.indexOf("'settings_comment_card_spacing_row'");
    const rowBlock = dynCfgSrc.slice(Math.max(0, rowIdx - 420), rowIdx);
    assert.equal(rowBlock.includes('entered: this.entered'), true, 'bloom entered prop required on spacing row');
    assert.equal(rowBlock.includes("cardDelay: this.cardDelayOf('c_cmt_ui', 220)"), true, 'bloom cardDelay required on spacing row');

    const sheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/CommentSpacingSheet.ets'), 'utf8');
    assert.equal(sheetSrc.includes("'settings_comment_card_spacing_sheet'"), true);
    assert.equal(sheetSrc.includes("'settings_comment_spacing_opt_' + opt.id"), true);
    assert.equal(sheetSrc.includes("'settings_comment_spacing_reset_btn'"), true);

    const wiredSurfaces: string[] = [
      'entry/src/main/ets/feature/player/PlayerCommentTab.ets',
      'entry/src/main/ets/feature/player/PlayerSubReplySheet.ets',
      'entry/src/main/ets/feature/story/StoryCommentSheet.ets',
      'entry/src/main/ets/feature/dynamic/DynamicDetailPage.ets',
      'entry/src/main/ets/feature/dynamic/DynamicTabPage.ets',
      'entry/src/main/ets/feature/article/ArticleDetailPage.ets',
      'entry/src/main/ets/feature/mine/MessagesPage.ets',
      'entry/src/main/ets/common/SubReplyPreviewCard.ets',
      'entry/src/main/ets/common/SubReplyRootBlock.ets',
      'entry/src/main/ets/common/SubReplySortBar.ets'
    ];
    for (const relPath of wiredSurfaces) {
      const src = fs.readFileSync(path.join(REPO_ROOT, relPath), 'utf8');
      assert.equal(src.includes('StorageKeys.COMMENT_CARD_SPACING'), true, `${relPath} must bind StorageKeys.COMMENT_CARD_SPACING`);
      assert.equal(src.includes('CommentSpacingPolicy'), true, `${relPath} must import CommentSpacingPolicy`);
    }
  });
});

// ============================================================================
// Suite 72: Story Comment Sheet Horizontal Swipe Sort Switching & Conflict Guards (#393)
// ============================================================================
describe('Suite 72: Story Comment Sheet Horizontal Swipe Sort Switching & Conflict Guards (#393)', () => {
  it('maps hot (3) and time (2) sort modes bidirectionally with safe normalization', () => {
    assert.deepEqual(STORY_COMMENT_SORT_MODES, [3, 2]);
    assert.equal(STORY_COMMENT_SORT_HOT, 3);
    assert.equal(STORY_COMMENT_SORT_TIME, 2);

    assert.equal(storyNormalizeCommentSortMode(3), 3);
    assert.equal(storyNormalizeCommentSortMode(2), 2);
    assert.equal(storyNormalizeCommentSortMode(0), 3);
    assert.equal(storyNormalizeCommentSortMode(99), 3);

    assert.equal(storySortModeToIndex(3), 0);
    assert.equal(storySortModeToIndex(2), 1);
    assert.equal(storySortModeToIndex(-1), 0);

    assert.equal(storyIndexToSortMode(0), 3);
    assert.equal(storyIndexToSortMode(1), 2);
    assert.equal(storyIndexToSortMode(2), 2);
    assert.equal(storyIndexToSortMode(-1), 3);
    assert.equal(storyIndexToSortMode(Number.NaN), 3);
  });

  it('rejects sub-reply overlay drags, system back edges (<=20vp), and vertical/diagonal scrolls across form factors', () => {
    assert.equal(STORY_CMT_SWIPE_EDGE_GUARD_VP, 20);
    assert.ok(STORY_CMT_SWIPE_EDGE_GUARD_VP <= 20, 'edge deadzone must stay capped at <= 20vp');
    assert.equal(STORY_CMT_SWIPE_DIR_RATIO, 1.35);

    assert.equal(shouldRejectStoryCommentSortSwipe(180, 390, -50, 0, -300, 0, true), true);

    for (const width of [390, 720, 1100]) {
      assert.equal(shouldRejectStoryCommentSortSwipe(10, width, 40, 0, 0, 0, false), true);
      assert.equal(shouldRejectStoryCommentSortSwipe(19.9, width, 40, 0, 0, 0, false), true);
      assert.equal(shouldRejectStoryCommentSortSwipe(width - 10, width, -40, 0, 0, 0, false), true);
      assert.equal(shouldRejectStoryCommentSortSwipe(width - 19.9, width, -40, 0, 0, 0, false), true);
      assert.equal(shouldRejectStoryCommentSortSwipe(22, width, 40, 5, 0, 0, false), false);
      assert.equal(shouldRejectStoryCommentSortSwipe(width - 22, width, -40, 5, 0, 0, false), false);
    }

    assert.equal(shouldRejectStoryCommentSortSwipe(250, 1100, -40, 4, 0, 0, false), false);
    assert.equal(shouldRejectStoryCommentSortSwipe(850, 1100, 40, 4, 0, 0, false), false);

    assert.equal(shouldRejectStoryCommentSortSwipe(180, 390, 0, 36, 0, 0, false), true);
    assert.equal(shouldRejectStoryCommentSortSwipe(180, 390, 13, 10, 0, 0, false), true);
    assert.equal(shouldRejectStoryCommentSortSwipe(180, 390, -13.4, 10, 0, 0, false), true);
    assert.equal(shouldRejectStoryCommentSortSwipe(180, 390, 0, 0, 80, 120, false), true);

    assert.equal(shouldRejectStoryCommentSortSwipe(180, 390, -14, 10, 0, 0, false), false);
    assert.equal(shouldRejectStoryCommentSortSwipe(180, 390, 42, -8, 0, 0, false), false);
    assert.equal(shouldRejectStoryCommentSortSwipe(180, 390, 0, 0, -240, 40, false), false);
    assert.equal(shouldRejectStoryCommentSortSwipe(null, 390, -30, 4, 0, 0, false), false);
  });

  it('computes follow-finger drag progress, prefetch intent, header pill interpolation, and click/lazy-load guards', () => {
    assert.equal(STORY_CMT_SWIPE_PREFETCH_THRESHOLD_VP, 6);
    assert.equal(computeStoryCommentSortDragProgress(0, -195, 390), 0.5);
    assert.equal(computeStoryCommentSortDragProgress(0, -390, 390), 1);
    assert.equal(computeStoryCommentSortDragProgress(1, 195, 390), 0.5);
    assert.equal(computeStoryCommentSortDragProgress(1, 390, 390), 0);
    assert.equal(computeStoryCommentSortDragProgress(0, 100, 390), 0);
    assert.equal(computeStoryCommentSortDragProgress(1, -100, 390), 1);
    assert.equal(computeStoryCommentSortDragProgress(0, -195, 0), 0.5);
    assert.equal(computeStoryCommentSortDragProgress(1, Number.NaN, 390), 1);

    assert.equal(resolveStoryCommentDragPrefetchSort(0, -8), STORY_COMMENT_SORT_TIME);
    assert.equal(resolveStoryCommentDragPrefetchSort(0, -5), 0);
    assert.equal(resolveStoryCommentDragPrefetchSort(0, 20), 0);
    assert.equal(resolveStoryCommentDragPrefetchSort(1, 8), STORY_COMMENT_SORT_HOT);
    assert.equal(resolveStoryCommentDragPrefetchSort(1, 5), 0);
    assert.equal(resolveStoryCommentDragPrefetchSort(1, -20), 0);

    assert.equal(storyVisualSortMode(3, -1), 3);
    assert.equal(storyVisualSortMode(2, -1), 2);
    assert.equal(storyVisualSortMode(3, 0.49), 3);
    assert.equal(storyVisualSortMode(3, 0.5), 2);
    assert.deepEqual(computeStorySortPillRect(0, 52, 24, 56, 52, 24, 3, -1), { x: 0, w: 52, h: 24 });
    assert.deepEqual(computeStorySortPillRect(0, 52, 24, 56, 52, 24, 2, -1), { x: 56, w: 52, h: 24 });
    assert.deepEqual(computeStorySortPillRect(0, 52, 24, 56, 52, 24, 3, 0.5), { x: 28, w: 52, h: 24 });

    assert.equal(shouldAcceptStoryCommentSortTarget(-1, 1), true);
    assert.equal(shouldAcceptStoryCommentSortTarget(1, 0), false);
    assert.equal(shouldAcceptStoryCommentSortTarget(1, 1), true);
    assert.equal(STORY_CMT_SWIPE_CLICK_GUARD_MS, 180);
    assert.equal(isStoryCommentSwipeClickBlocked(true, 0, 1000), true);
    assert.equal(isStoryCommentSwipeClickBlocked(false, 1000, 1179), true);
    assert.equal(isStoryCommentSwipeClickBlocked(false, 1000, 1180), false);
    assert.equal(isStoryCommentSwipeClickBlocked(false, 0, 1000), false);

    assert.equal(shouldStorySortPaneLazyLoad(false, false, '', 0, false, '12345'), true);
    assert.equal(shouldStorySortPaneLazyLoad(true, false, '', 20, false, '12345'), false);
    assert.equal(shouldStorySortPaneLazyLoad(true, false, '网络错误', 0, false, '12345'), true);
    assert.equal(shouldStorySortPaneLazyLoad(true, false, '网络错误', 10, false, '12345'), false);
    assert.equal(shouldStorySortPaneLazyLoad(false, true, '', 0, false, '12345'), false);
    assert.equal(shouldStorySortPaneLazyLoad(false, false, '', 0, true, '12345'), false);
    assert.equal(shouldStorySortPaneLazyLoad(false, false, '', 0, false, ''), false);
  });

  it('enforces StoryCommentSheet dual-pane Swiper, #388 spacing + #380 animationSpeed fusion, sort-isolated API metadata & timestamp bar nested-scroll guard', () => {
    const sheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryCommentSheet.ets'), 'utf8');
    const swipeSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryCommentSortSwipe.ets'), 'utf8');
    const apiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliCommentApi.ets'), 'utf8');
    const videoApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliVideoApi.ets'), 'utf8');
    const richSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/RichEmoteText.ets'), 'utf8');

    assert.equal(sheetSrc.includes('Swiper(this.sortSwiperCtrl)'), true);
    assert.equal(sheetSrc.includes(".id('story_cmt_sort_swiper')"), true);
    assert.equal(sheetSrc.includes("'story_cmt_list_hot'"), true);
    assert.equal(sheetSrc.includes("'story_cmt_list_time'"), true);
    assert.equal(sheetSrc.includes('hotListScroller'), true);
    assert.equal(sheetSrc.includes('timeListScroller'), true);
    assert.equal(sheetSrc.includes('shouldRejectStoryCommentSortSwipe('), true);
    assert.equal(sheetSrc.includes('computeStoryCommentSortDragProgress('), true);
    assert.equal(sheetSrc.includes('resolveStoryCommentDragPrefetchSort('), true);
    assert.equal(sheetSrc.includes('isStoryCommentSwipeClickBlocked('), true);
    assert.equal(sheetSrc.includes('.disableSwipe(this.subPanelOpen || this.subRoot !== null)'), true);
    assert.equal(sheetSrc.includes('BiliVideoApi.getLastCommentFetchMeta(oid, 1, reqSort)'), true);
    assert.equal(sheetSrc.includes('resetSortSwipeTransientState()'), true);
    // Cross-ticket fusion invariants: #393 x #380 animationSpeed & #393 x #388 spacing inside StoryCommentSortPane
    assert.equal(sheetSrc.includes('Motion.swiperDuration(240, this.animationSpeed)'), true);
    assert.equal(sheetSrc.includes('Motion.flagshipSnappy(0, this.animationSpeed)'), true);
    const paneIdx = sheetSrc.indexOf('struct StoryCommentSortPane');
    assert.ok(paneIdx > 0);
    const paneSrc = sheetSrc.slice(paneIdx);
    assert.equal(paneSrc.includes('StorageKeys.COMMENT_CARD_SPACING'), true, 'StoryCommentSortPane must bind COMMENT_CARD_SPACING (#388)');
    assert.equal(paneSrc.includes('List({ space: this.mainSpacing().listSpace, scroller: this.scroller })'), true);

    assert.equal(apiSrc.includes('static getLastCommentFetchMeta(oid: string, type: number = 1, sort?: number)'), true);
    assert.equal(apiSrc.includes('putCommentMetaForMode('), true);
    assert.equal(videoApiSrc.includes('static getLastCommentFetchMeta(oid: string, type: number = 1, sort?: number)'), true);

    assert.equal(richSrc.includes('judgeBarPan('), true);
    assert.equal(richSrc.includes('scrollForward: NestedScrollMode.SELF_FIRST'), true);
    assert.equal(richSrc.includes('enableScrollInteraction(this.canScrollHoriz())'), true);

    const emojiRe = /[\u2600-\u27BF]|[\uD83C-\uDBFF][\uDC00-\uDFFF]/;
    for (const [label, src] of [
      ['StoryCommentSheet.ets', sheetSrc],
      ['StoryCommentSortSwipe.ets', swipeSrc],
      ['BiliCommentApi.ets', apiSrc],
      ['RichEmoteText.ets', richSrc]
    ]) {
      assert.equal(emojiRe.test(src), false, `Literal emoji found in ${label}`);
    }
  });
});

// ============================================================================
// Suite 73: Mine Default History Row, Safe Upgrade Migration & Zero-Flicker Card Invariants (#437)
// ============================================================================
describe('Suite 73: Mine Default History Row, Safe Upgrade Migration & Zero-Flicker Card Invariants (#437)', () => {
  it('enables history row at top of DEFAULT_MINE_MODULES, normalizes lists, and supports toggle/reorder', () => {
    const def = defaultAppSettings();
    assert.deepEqual(DEFAULT_MINE_MODULES, [MINE_MODULE_HISTORY, MINE_MODULE_WATCH_LATER, MINE_MODULE_FAVORITES]);
    assert.deepEqual(def.mineModules, [MINE_MODULE_HISTORY, MINE_MODULE_WATCH_LATER, MINE_MODULE_FAVORITES]);
    assert.equal(def.simpleMineVisibleIds.includes('mine_history_module'), true);

    assert.deepEqual(normalizeMineModules(undefined), DEFAULT_MINE_MODULES);
    assert.deepEqual(normalizeMineModules(null), DEFAULT_MINE_MODULES);
    assert.deepEqual(normalizeMineModules([]), [], 'explicit empty module list must be preserved');
    assert.deepEqual(
      normalizeMineModules(['favorites', 'history', 'history', 'bogus_mod', 'offline']),
      [MINE_MODULE_FAVORITES, MINE_MODULE_HISTORY, MINE_MODULE_OFFLINE]
    );

    let cur = toggleMineModule(DEFAULT_MINE_MODULES, MINE_MODULE_BANGUMI, true);
    cur = toggleMineModule(cur, MINE_MODULE_WATCH_LATER, false);
    assert.deepEqual(cur, [MINE_MODULE_HISTORY, MINE_MODULE_FAVORITES, MINE_MODULE_BANGUMI]);

    cur = moveMineModule(cur, MINE_MODULE_BANGUMI, -1);
    assert.deepEqual(cur, [MINE_MODULE_HISTORY, MINE_MODULE_BANGUMI, MINE_MODULE_FAVORITES]);
    assert.deepEqual(moveMineModule(cur, MINE_MODULE_HISTORY, -1), cur);
    assert.deepEqual(moveMineModule(cur, MINE_MODULE_FAVORITES, 1), cur);

    const ordered = orderedMineModuleIds([MINE_MODULE_FAVORITES, MINE_MODULE_HISTORY]);
    assert.equal(ordered.length, ALL_MINE_MODULES.length);
    assert.equal(ordered[0], MINE_MODULE_FAVORITES);
    assert.equal(ordered[1], MINE_MODULE_HISTORY);
    assert.equal(mineModuleTitle(MINE_MODULE_HISTORY), '历史记录');
  });

  it('migrates untouched legacy default mineModules non-destructively once and never overrides custom layouts', () => {
    assert.equal(isLegacyDefaultMineModules(LEGACY_DEFAULT_MINE_MODULES), true);
    assert.equal(isLegacyDefaultMineModules([MINE_MODULE_FAVORITES, MINE_MODULE_WATCH_LATER]), false);
    assert.equal(isLegacyDefaultMineModules([]), false);

    const legacyRes = migrateMineModulesForHistoryDefault(['watch_later', 'favorites'], false);
    assert.equal(legacyRes.migrated, true);
    assert.deepEqual(legacyRes.modules, [MINE_MODULE_HISTORY, MINE_MODULE_WATCH_LATER, MINE_MODULE_FAVORITES]);

    const postUserOff = migrateMineModulesForHistoryDefault(['watch_later', 'favorites'], true);
    assert.equal(postUserOff.migrated, false);
    assert.deepEqual(postUserOff.modules, ['watch_later', 'favorites']);

    for (const custom of [
      ['favorites', 'watch_later'],
      ['favorites'],
      [],
      ['watch_later', 'favorites', 'history'],
      ['watch_later', 'favorites', 'bangumi']
    ]) {
      const r = migrateMineModulesForHistoryDefault(custom, false);
      assert.equal(r.migrated, true);
      assert.deepEqual(r.modules, custom);
    }

    const smLegacy = migrateSimpleMineIdsForHistoryModule(
      ['mine_profile', 'mine_history', 'mine_watch_later', 'mine_favorites'],
      false
    );
    assert.equal(smLegacy.migrated, true);
    assert.deepEqual(smLegacy.ids, [
      'mine_profile',
      'mine_history',
      'mine_history_module',
      'mine_watch_later',
      'mine_favorites'
    ]);

    const smHidden = migrateSimpleMineIdsForHistoryModule(
      ['mine_profile', 'mine_watch_later', 'mine_favorites'],
      false
    );
    assert.equal(smHidden.migrated, false);
    assert.equal(smHidden.ids.includes('mine_history_module'), false);

    const smAfter = migrateSimpleMineIdsForHistoryModule(
      ['mine_profile', 'mine_history', 'mine_watch_later', 'mine_favorites'],
      true
    );
    assert.equal(smAfter.migrated, false);
    assert.equal(smAfter.ids.includes('mine_history_module'), false);
  });

  it('applies simple-mode gating consistently to history/watch_later/favorites modules and bidirectional sync ids', () => {
    const mods = [MINE_MODULE_HISTORY, MINE_MODULE_WATCH_LATER, MINE_MODULE_FAVORITES, MINE_MODULE_BANGUMI];
    assert.deepEqual(resolveVisibleMineModules(mods, false, []), mods);
    assert.deepEqual(
      resolveVisibleMineModules(mods, true, ['mine_history_module', 'mine_favorites']),
      [MINE_MODULE_HISTORY, MINE_MODULE_FAVORITES, MINE_MODULE_BANGUMI]
    );
    assert.deepEqual(
      resolveVisibleMineModules(mods, true, ['mine_watch_later']),
      [MINE_MODULE_WATCH_LATER, MINE_MODULE_BANGUMI]
    );
    assert.equal(mineModuleSimpleGateId(MINE_MODULE_HISTORY), 'mine_history_module');
    assert.equal(mineModuleSimpleGateId(MINE_MODULE_WATCH_LATER), 'mine_watch_later');
    assert.equal(mineModuleSimpleGateId(MINE_MODULE_FAVORITES), 'mine_favorites');
    assert.equal(mineModuleSimpleGateId(MINE_MODULE_BANGUMI), '');
    assert.equal(simpleMineIdToModuleId('mine_history_module'), MINE_MODULE_HISTORY);
    assert.equal(simpleMineIdToModuleId('mine_watch_later'), MINE_MODULE_WATCH_LATER);
    assert.equal(simpleMineIdToModuleId('mine_favorites'), MINE_MODULE_FAVORITES);
    assert.equal(simpleMineIdToModuleId('mine_history'), '');
  });

  it('computes pure stable history card keys, progress ratios, live/PGC badges, and duration labels', () => {
    const baseItem = {
      id: 'his_BV1xx_1700000_0',
      bvid: 'BV1xx',
      aid: 123,
      cid: 456,
      title: 'Test Video',
      cover: 'https://example.com/a.jpg',
      ownerName: 'UP',
      ownerMid: 1001,
      ownerFace: '',
      viewCount: 0,
      danmakuCount: 0,
      likeCount: 0,
      duration: 600,
      pubdate: 1700000,
      tname: '',
      badgeText: '',
      isLive: false,
      roomId: 0,
      progressSec: 120
    };
    const shiftedItem = { ...baseItem, id: 'his_BV1xx_1700099_4', progressSec: 360 };
    assert.equal(mineHistoryCardStableKey(baseItem), 'v_BV1xx');
    assert.equal(mineHistoryCardStableKey(shiftedItem), 'v_BV1xx', 'stable key must ignore viewAtSec/index/progressSec');

    const pgcItem = { ...baseItem, bvid: '', isBangumi: true, seasonId: 44123, epId: 998877, ownerMid: 0 };
    assert.equal(mineHistoryCardStableKey(pgcItem), 'pgc_ss_44123');
    assert.equal(mineHistoryCardHasMoreActions(false, '', 0), false);
    assert.equal(mineHistoryCardHasMoreActions(false, 'BV1xx', 0), true);
    assert.equal(mineHistoryCardHasMoreActions(true, '', 1001), true);
    assert.equal(mineHistoryCardHasMoreActions(true, '', 0), false);

    const liveItem = { ...baseItem, bvid: '', isLive: true, roomId: 21452505, liveStatus: 1 };
    assert.equal(mineHistoryCardStableKey(liveItem), 'live_21452505');
    assert.equal(mineHistoryLiveBadgeText(1, '直播'), '直播中');
    assert.equal(mineHistoryLiveBadgeText(2, ''), '轮播中');
    assert.equal(mineHistoryLiveBadgeText(0, '直播'), '未开播');

    assert.equal(mineHistoryProgressRatio(0, 600), 0);
    assert.equal(mineHistoryProgressRatio(1, 600), 0.04);
    assert.equal(mineHistoryProgressRatio(300, 600), 0.5);
    assert.equal(mineHistoryProgressRatio(900, 600), 1);

    const fmt = (sec: number): string => {
      const m = Math.floor(sec / 60);
      const s = sec % 60;
      return String(m).padStart(2, '0') + ':' + String(s).padStart(2, '0');
    };
    assert.equal(formatMineHistoryDurationBadge(125, 600, '', fmt), '02:05 / 10:00');
    assert.equal(formatMineHistoryDurationBadge(0, 600, '', fmt), '10:00');
    assert.equal(formatMineHistoryDurationBadge(598, 600, '', fmt), '已看完');
    assert.equal(formatMineHistoryDurationBadge(600, 600, '已看完', fmt), '已看完');
    assert.equal(formatMineHistoryDurationBadge(0, 0, '', fmt), '');

    assert.equal(mineHistoryBangumiTag(true, '番剧', ''), '番剧');
    assert.equal(mineHistoryBangumiTag(true, '已看完', '国创'), '国创');
    assert.equal(mineHistoryBangumiTag(true, '已看完', ''), '番剧');
    assert.equal(mineHistoryBangumiTag(false, '番剧', ''), '');
    assert.equal(MINE_HISTORY_PREVIEW_LIMIT, 10);
  });

  it('locks down MineTabPage, MineHistoryCard, PrefsStore migration, SettingsMineDisplayPage & SettingsRegistry contracts (#437)', () => {
    const mineSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/MineTabPage.ets'), 'utf8');
    const cardSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/MineHistoryCard.ets'), 'utf8');
    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    const dispSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsMineDisplayPage.ets'), 'utf8');
    const simpleSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsSimpleModePage.ets'), 'utf8');

    assert.equal(mineSrc.includes('MineHistoryCard({'), true);
    assert.equal(mineSrc.includes("=> 'mh_' + entry.stableKey)"), true);
    assert.equal(mineSrc.includes("'mh_' + item.id + '_' + item.progressSec"), false, 'history ForEach must not include progressSec or viewAtSec/index');
    assert.equal(mineSrc.includes('pushVideoFromCard(this.stack, item)'), true);
    assert.equal(mineSrc.includes(".id('mine_history_section')"), true);
    assert.equal(mineSrc.includes(".id('mine_history_all_btn')"), true);
    assert.equal(mineSrc.includes(".id('mine_history_scroll')"), true);
    assert.equal(mineSrc.includes("makeSettingsAnchorParam('mine_modules')"), true);

    assert.equal(cardSrc.includes('@Observed'), true);
    assert.equal(cardSrc.includes('@ObjectLink entry: MineHistoryEntry;'), true);
    assert.equal(cardSrc.includes(".id('mine_history_card_' + this.entry.stableKey)"), true);
    assert.equal(cardSrc.includes("'hl_mine_hist_' + this.entry.stableKey"), true);

    assert.equal(prefsSrc.includes("'migrated_mine_history_module_v1'"), true);
    assert.equal(prefsSrc.includes('migrateMineModulesForHistoryDefault('), true);
    assert.equal(prefsSrc.includes('migrateSimpleMineIdsForHistoryModule('), true);
    assert.equal(prefsSrc.includes('next.mineModules = normalizeMineModules(next.mineModules);'), true);

    assert.equal(dispSrc.includes(".id('mine_module_row_' + modId)"), true);
    assert.equal(dispSrc.includes('mineModuleSimpleGateId('), true);
    assert.equal(simpleSrc.includes('simpleMineIdToModuleId('), true);
    assert.equal(classifyPrefsFieldDomain('mineModules'), 'general');

    const histHits = SETTINGS_SEARCH_INDEX.filter(
      it => matchSettingsSearchRank(it, '最近历史 历史记录行', false, false) > 0
    );
    assert.ok(histHits.some(it => it.route === 'settings_mine_display' && it.anchorId === 'mine_modules'));
  });
});

// ============================================================================
// Suite 74: Comment Timestamp Parsing, Markdown/Chapter Styles & Unified Jump Controls (#438)
// ============================================================================
describe('Suite 74: Comment Timestamp Parsing, Markdown/Chapter Styles & Unified Jump Controls (#438)', () => {
  it('parses colon-adjacent, prefixed, slash-separated, and full-width comment timestamps', () => {
    const chapterText = '00:00：开场介绍\n01:23: 核心实测\n02:45：2026年展望\n03:10：45个要点\n04:05：1.总结';
    const pts = Format.extractTimestamps(chapterText, 600);
    assert.deepEqual(
      pts.map((p) => ({ sec: p.sec, raw: p.rawText, label: p.label })),
      [
        { sec: 0, raw: '00:00', label: '开场介绍' },
        { sec: 83, raw: '01:23', label: '核心实测' },
        { sec: 165, raw: '02:45', label: '2026年展望' },
        { sec: 190, raw: '03:10', label: '45个要点' },
        { sec: 245, raw: '04:05', label: '1.总结' }
      ]
    );

    const prefixed = '空降：01:23\n高能:02:30\nBGM:03:15\nP1:04:00\nP2：05:10';
    const prefPts = Format.extractTimestamps(prefixed, 600);
    assert.deepEqual(
      prefPts.map((p) => ({ sec: p.sec, raw: p.rawText })),
      [
        { sec: 83, raw: '01:23' },
        { sec: 150, raw: '02:30' },
        { sec: 195, raw: '03:15' },
        { sec: 240, raw: '04:00' },
        { sec: 310, raw: '05:10' }
      ]
    );

    const slashed = Format.extractTimestamps('名场面 01:23/02:45/04:10', 600);
    assert.deepEqual(slashed.map((p) => p.sec), [83, 165, 250]);

    const fullWidth = Format.extractTimestamps('空降：０１：２３ 精彩回放', 600);
    assert.equal(fullWidth.length, 1);
    assert.equal(fullWidth[0].sec, 83);
    assert.equal(fullWidth[0].rawText, '０１：２３');
    assert.equal(fullWidth[0].label, '精彩回放');

    const longVideo = Format.extractTimestamps('01:02:03：终章回顾', 7200);
    assert.equal(longVideo.length, 1);
    assert.equal(longVideo[0].sec, 3723);
    assert.equal(longVideo[0].label, '终章回顾');
  });

  it('handles Markdown wrappers and bracketed ranges cleanly without raw syntax artifacts', () => {
    const mdComment = [
      '### 00:00 概览',
      '- **01:23**：**核心实测**',
      '> `02:30` 关键结论',
      '[03:00]-[04:15] 对比评测',
      '**04:15**-**05:00**：**尾声**'
    ].join('\n');
    const pts = Format.extractTimestamps(mdComment, 600);
    assert.deepEqual(
      pts.map((p) => ({ sec: p.sec, label: p.label })),
      [
        { sec: 0, label: '概览' },
        { sec: 83, label: '核心实测' },
        { sec: 150, label: '关键结论' },
        { sec: 180, label: '对比评测' },
        { sec: 255, label: '尾声' }
      ]
    );
  });

  it('rejects timecodes, dates, IPs, hex chains, URLs, invalid seconds, and out-of-duration stamps', () => {
    assert.deepEqual(Format.scanTimestamps('SMPTE 01:02:03:04 frame', 36000), []);
    assert.deepEqual(Format.scanTimestamps('日期 2026:01:23 存档', 36000), []);
    assert.deepEqual(Format.scanTimestamps('地址 127.0.0.1:22 服务', 36000), []);
    assert.deepEqual(Format.scanTimestamps('MAC aa:bb:12:34 地址', 36000), []);
    assert.deepEqual(Format.scanTimestamps('比例 1:23:5 异常', 36000), []);
    assert.deepEqual(Format.scanTimestamps('版本 01:23.45 数值', 36000), []);
    assert.deepEqual(Format.scanTimestamps('无效秒数 12:99', 36000), []);
    assert.deepEqual(Format.scanTimestamps('路径 video/01:23 测试', 36000), []);
    assert.deepEqual(Format.scanTimestamps('链接 https://b23.tv/12:34 详情', 36000), []);
    assert.deepEqual(Format.scanTimestamps('长视频 01:23:45 节点', 600), []);
    assert.deepEqual(Format.scanTimestamps('超长节点 05:00', 120), []);
  });

  it('tokenizes inline comment timestamps alongside emotes and Markdown bold timestamps', () => {
    const segs = tokenizeRichText('空降：01:23：高能预警 [doge] 02:45 重点', [], true, true, 600);
    const timeSegs = segs.filter((s) => s.segKind === 'time_text');
    assert.equal(timeSegs.length, 2);
    assert.equal(timeSegs[0].text, '01:23');
    assert.equal(timeSegs[0].timeSec, 83);
    assert.equal(timeSegs[0].linkTitle, '高能预警');
    assert.equal(timeSegs[1].text, '02:45');
    assert.equal(timeSegs[1].timeSec, 165);
    assert.equal(timeSegs[1].linkTitle, '重点');

    const disabled = tokenizeRichText('01:23：高能预警', [], true, false, 600);
    assert.equal(disabled.some((s) => s.segKind === 'time_text'), false);

    const mdBold = parseMarkdownInlines('重点看 **01:23 核心片段** 和 __02:45__', true);
    const mdTs = mdBold.filter((sp) => sp.kind === 'timestamp');
    assert.deepEqual(
      mdTs.map((sp) => ({ text: sp.text, sec: sp.sec })),
      [
        { text: '01:23', sec: 83 },
        { text: '02:45', sec: 165 }
      ]
    );
  });

  it('plans comment & AI timestamp jumps across controls reveal, collapsed expand, cast, network-hold, and completed resume', () => {
    const livePlan = playerPlanCommentTimestampJump(83, '高能', true, 300000, false, false, false, false, 'playing');
    assert.equal(livePlan.valid, false);

    const badPlan = playerPlanCommentTimestampJump(-5, '', false, 300000, false, false, false, false, 'playing');
    assert.equal(badPlan.valid, false);

    const normal = playerPlanCommentTimestampJump(83.8, ' 高能 ', false, 300000, true, false, false, false, 'playing');
    assert.equal(normal.valid, true);
    assert.equal(normal.clampedSec, 83);
    assert.equal(normal.targetMs, 83000);
    assert.equal(normal.shouldExpandCollapsed, true);
    assert.equal(normal.shouldShowControls, true);
    assert.equal(normal.shouldBypassNetworkHold, false);
    assert.equal(normal.shouldSeekCast, false);
    assert.equal(normal.shouldResumePlayback, false);
    assert.equal(normal.toastText, '已空降至 1:23 · 高能');

    const aiJump = playerPlanCommentTimestampJump(69, '', false, 159000, false, false, false, false, 'paused', '已跳转至 ');
    assert.equal(aiJump.shouldResumePlayback, true);
    assert.equal(aiJump.shouldShowControls, true);
    assert.equal(aiJump.toastText, '已跳转至 1:09');

    const lockedClamped = playerPlanCommentTimestampJump(999, '', false, 159000, false, true, false, false, 'completed');
    assert.equal(lockedClamped.clampedSec, 159);
    assert.equal(lockedClamped.shouldShowControls, false);
    assert.equal(lockedClamped.shouldResumePlayback, true);

    const holdPlan = playerPlanCommentTimestampJump(69, '', false, 159000, false, false, true, false, 'idle');
    assert.equal(holdPlan.shouldBypassNetworkHold, true);
    assert.equal(holdPlan.shouldResumePlayback, false);

    const castPlan = playerPlanCommentTimestampJump(69, '', false, 159000, false, false, false, true, 'paused');
    assert.equal(castPlan.shouldSeekCast, true);
    assert.equal(castPlan.shouldBypassNetworkHold, false);
    assert.equal(castPlan.shouldResumePlayback, false);
  });

  it('locks down #438 wiring across RichEmoteText, SubReplyRootBlock, PlayerSubReplySheet, StoryCommentSheet, PlayerPage, StoryPage & AvPlayerController', () => {
    const richSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/RichEmoteText.ets'), 'utf8');
    const rootSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/SubReplyRootBlock.ets'), 'utf8');
    const subSheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerSubReplySheet.ets'), 'utf8');
    const storySheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryCommentSheet.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const avSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/player/AvPlayerController.ets'), 'utf8');

    assert.equal(richSrc.includes('TextDecorationType.Underline'), true);
    assert.equal(rootSrc.includes('@Prop externalActiveSec: number = -1;'), true);
    assert.equal(subSheetSrc.includes('private triggerTimestampJump('), true);
    assert.equal(storySheetSrc.includes("externalActiveSec: this.lastJumpedKey === (this.oid + '_main_' + c.rpid)"), true);
    assert.equal(playerSrc.includes('playerPlanCommentTimestampJump('), true);
    assert.equal(playerSrc.includes('if (plan.shouldShowControls)'), true);
    assert.equal(playerSrc.includes('if (plan.shouldSeekCast)'), true);
    assert.equal(playerSrc.includes('if (plan.shouldBypassNetworkHold)'), true);
    assert.equal(playerSrc.includes('if (plan.shouldResumePlayback && this.avCtrl !== null)'), true);
    assert.equal(playerSrc.includes("onSeekSecFromChat: (sec: number) => { this.jumpToCommentTimestamp(sec, '', '已跳转至 '); }"), true);
    assert.equal(playerSrc.includes("onSeekSecFromOutline: (sec: number) => { this.jumpToCommentTimestamp(sec, '', '已跳转至 '); }"), true);
    assert.equal(storySrc.includes('this.dmHitBridge.setTimeMs(targetMs);'), true);
    assert.equal(storySrc.includes('if (shouldResume)'), true);
    assert.equal(avSrc.includes('if (this.pausedPosSnapshotMs >= 0)'), true);
  });
});

// ============================================================================
// Suite 75: Vertical/Landscape Bidirectional Fullscreen Switch & Pull-Down Gesture (#440)
// ============================================================================
describe('Suite 75: Vertical/Landscape Bidirectional Fullscreen Switch & Pull-Down Gesture (#440)', () => {
  it('defaults both new switches to false, routes strictly to playback domain, and syncs AppStorage', () => {
    const def = defaultAppSettings();
    assert.equal(def.playerFsOrientSwitchBtn, false, 'playerFsOrientSwitchBtn must default false to preserve existing UI');
    assert.equal(def.landscapeFsSwipeDownPortrait, false, 'landscapeFsSwipeDownPortrait must default false to preserve existing swipe-to-exit');

    assert.equal(classifyPrefsFieldDomain('playerFsOrientSwitchBtn'), 'playback');
    assert.equal(classifyPrefsFieldDomain('landscapeFsSwipeDownPortrait'), 'playback');

    const diff1 = computeChangedPrefsDomains(
      { ...def, playerFsOrientSwitchBtn: false },
      { ...def, playerFsOrientSwitchBtn: true }
    );
    assert.equal(diff1.playback, true);
    assert.equal(diff1.appearance, false);
    assert.equal(diff1.danmaku, false);
    assert.equal(diff1.filter, false);
    assert.equal(diff1.general, false);

    const diff2 = computeChangedPrefsDomains(
      { ...def, landscapeFsSwipeDownPortrait: false },
      { ...def, landscapeFsSwipeDownPortrait: true }
    );
    assert.equal(diff2.playback, true);
    assert.equal(diff2.appearance, false);
    assert.equal(diff2.general, false);

    const next = PrefsStore.settings();
    next.playerFsOrientSwitchBtn = true;
    next.landscapeFsSwipeDownPortrait = true;
    PrefsStore.saveSettings(next);
    assert.equal(AppStorage.get(StorageKeys.PLAYER_FS_ORIENT_SWITCH_BTN), true);
    assert.equal(AppStorage.get(StorageKeys.LANDSCAPE_FS_SWIPE_DOWN_PORTRAIT), true);

    PrefsStore.saveSettings(defaultAppSettings());
    assert.equal(AppStorage.get(StorageKeys.PLAYER_FS_ORIENT_SWITCH_BTN), false);
    assert.equal(AppStorage.get(StorageKeys.LANDSCAPE_FS_SWIPE_DOWN_PORTRAIT), false);
  });

  it('gates Story landscape fullscreen pill strictly and computes safe non-overlapping Y across viewports', () => {
    assert.equal(playerIsLandscapeVideo(1920, 1080), true);
    assert.equal(playerIsLandscapeVideo(1440, 1080), true);
    assert.equal(playerIsLandscapeVideo(1080, 1080), false);
    assert.equal(playerIsLandscapeVideo(1080, 1920), false);
    assert.equal(playerIsLandscapeVideo(0, 0), false);

    const baseStory = {
      switchEnabled: true,
      videoW: 1920,
      videoH: 1080,
      stageW: 390,
      stageH: 844,
      pureImmersiveMode: false,
      commentSheetOpen: false,
      heroActive: false,
      heroPopFrozen: false,
      playError: ''
    };
    assert.equal(storyShouldShowLandscapeFsBtn(baseStory), true);
    assert.equal(storyShouldShowLandscapeFsBtn({ ...baseStory, switchEnabled: false }), false);
    assert.equal(storyShouldShowLandscapeFsBtn({ ...baseStory, videoW: 1080, videoH: 1920 }), false);
    assert.equal(storyShouldShowLandscapeFsBtn({ ...baseStory, videoW: 1080, videoH: 1080 }), false);
    assert.equal(storyShouldShowLandscapeFsBtn({ ...baseStory, stageW: 844, stageH: 390 }), false);
    assert.equal(storyShouldShowLandscapeFsBtn({ ...baseStory, pureImmersiveMode: true }), false);
    assert.equal(storyShouldShowLandscapeFsBtn({ ...baseStory, commentSheetOpen: true }), false);
    assert.equal(storyShouldShowLandscapeFsBtn({ ...baseStory, heroActive: true }), false);
    assert.equal(storyShouldShowLandscapeFsBtn({ ...baseStory, heroPopFrozen: true }), false);
    assert.equal(storyShouldShowLandscapeFsBtn({ ...baseStory, playError: '超时' }), false);

    const stdY = storyComputeLandscapeFsBtnTopY({
      stageW: 390, stageH: 844, renderH: 219, shiftUpVp: 50,
      topInset: 44, bottomInset: 28, aspectMode: 'fit', vrActive: false,
      compactViewport: false, ultraShortViewport: false
    });
    assert.equal(stdY, 498);
    assert.ok(stdY >= 44 + 56 && stdY + 34 <= 844 - (28 + 178));

    const fillY = storyComputeLandscapeFsBtnTopY({
      stageW: 390, stageH: 844, renderH: 844, shiftUpVp: 0,
      topInset: 44, bottomInset: 28, aspectMode: 'fill', vrActive: false,
      compactViewport: false, ultraShortViewport: false
    });
    assert.equal(fillY, 844 - (28 + 178) - 34);

    const tinyY = storyComputeLandscapeFsBtnTopY({
      stageW: 320, stageH: 200, renderH: 120, shiftUpVp: 0,
      topInset: 36, bottomInset: 16, aspectMode: 'fit', vrActive: false,
      compactViewport: true, ultraShortViewport: true
    });
    assert.equal(tinyY, -1);
  });

  it('resolves session orientation override, bottom extra pill count, and multi-form-factor fullscreen switch capability', () => {
    assert.equal(playerResolveEffectivePortraitFs({
      fromRotation: false, targetFullscreen: true, sessionOverride: 'landscape',
      cfgFullscreenOrientation: 'portrait', isPortraitVideo: false
    }), false);
    assert.equal(playerResolveEffectivePortraitFs({
      fromRotation: false, targetFullscreen: true, sessionOverride: 'portrait',
      cfgFullscreenOrientation: 'landscape', isPortraitVideo: false
    }), true);
    assert.equal(playerResolveEffectivePortraitFs({
      fromRotation: true, targetFullscreen: true, sessionOverride: 'portrait',
      cfgFullscreenOrientation: 'portrait', isPortraitVideo: false
    }), false);
    assert.equal(playerResolveEffectivePortraitFs({
      fromRotation: false, targetFullscreen: true, sessionOverride: 'none',
      cfgFullscreenOrientation: 'auto', isPortraitVideo: true
    }), true);
    assert.equal(playerResolveEffectivePortraitFs({
      fromRotation: false, targetFullscreen: true, sessionOverride: 'none',
      cfgFullscreenOrientation: 'auto', isPortraitVideo: false
    }), false);

    assert.equal(playerCountBottomExtraPills({
      topDanmakuCount: false, topDanmakuCtrl: false, topQuality: false, topSpeed: false,
      topSubtitle: false, topAspect: false, topCast: false,
      bottomMergedDanmaku: true, bottomSendDmOnly: false, bottomQuality: true, bottomSpeed: true,
      bottomSubtitle: true, bottomAspect: true, bottomCast: false, useTwoRowBottomBar: true
    }), 5);

    assert.equal(playerCanSwitchFsOrientation({
      isFullscreen: true, isLive: false, multiWindow: false, nearSquare: false,
      largeScreen: false, winW: 844, winH: 390, videoW: 1920, videoH: 1080
    }), true);
    assert.equal(playerCanSwitchFsOrientation({
      isFullscreen: true, isLive: false, multiWindow: false, nearSquare: false,
      largeScreen: false, winW: 390, winH: 844, videoW: 1920, videoH: 1080
    }), true);
    assert.equal(playerCanSwitchFsOrientation({
      isFullscreen: true, isLive: false, multiWindow: false, nearSquare: false,
      largeScreen: false, winW: 390, winH: 844, videoW: 1080, videoH: 1920
    }), false);
    assert.equal(playerCanSwitchFsOrientation({
      isFullscreen: true, isLive: false, multiWindow: true, nearSquare: false,
      largeScreen: false, winW: 844, winH: 390, videoW: 1920, videoH: 1080
    }), false);
    assert.equal(playerCanSwitchFsOrientation({
      isFullscreen: true, isLive: false, multiWindow: false, nearSquare: true,
      largeScreen: true, winW: 720, winH: 760, videoW: 1920, videoH: 1080
    }), false);
    assert.equal(playerCanSwitchFsOrientation({
      isFullscreen: true, isLive: false, multiWindow: false, nearSquare: false,
      largeScreen: true, winW: 1200, winH: 800, videoW: 1920, videoH: 1080
    }), false);
    assert.equal(playerCanSwitchFsOrientation({
      isFullscreen: true, isLive: false, multiWindow: false, nearSquare: false,
      largeScreen: true, winW: 800, winH: 1200, videoW: 1920, videoH: 1080
    }), true);

    assert.equal(playerCanShowPortraitToLandscapePill({
      switchEnabled: true, isFullscreen: true, isPortraitFullscreen: true, isLive: false,
      audioOnlyMode: false, controlsVisible: true, screenLocked: false, canSwitchOrientation: true,
      videoW: 1920, videoH: 1080
    }), true);
    assert.equal(playerCanShowPortraitToLandscapePill({
      switchEnabled: false, isFullscreen: true, isPortraitFullscreen: true, isLive: false,
      audioOnlyMode: false, controlsVisible: true, screenLocked: false, canSwitchOrientation: true,
      videoW: 1920, videoH: 1080
    }), false);
    assert.equal(playerCanShowPortraitToLandscapePill({
      switchEnabled: true, isFullscreen: true, isPortraitFullscreen: true, isLive: false,
      audioOnlyMode: true, controlsVisible: true, screenLocked: false, canSwitchOrientation: true,
      videoW: 1920, videoH: 1080
    }), false);
    assert.equal(playerCanShowControlBarOrientSwitch({
      switchEnabled: true, isFullscreen: true, isLandscapeFullscreen: true, isPortraitFullscreen: false,
      isLive: false, canSwitchOrientation: true, videoW: 1920, videoH: 1080
    }), true);
    assert.equal(playerCanShowControlBarOrientSwitch({
      switchEnabled: false, isFullscreen: true, isLandscapeFullscreen: true, isPortraitFullscreen: false,
      isLive: false, canSwitchOrientation: true, videoW: 1920, videoH: 1080
    }), false);
    assert.equal(playerShouldShowOrientBtnLabel(true, 886, true, 4), false);
    assert.equal(playerShouldShowOrientBtnLabel(true, 886, false, 5), false);
    assert.equal(playerShouldShowOrientBtnLabel(true, 720, false, 3), false);
    assert.equal(playerShouldShowOrientBtnLabel(true, 886, false, 4), true);
    assert.equal(playerShouldShowOrientBtnLabel(false, 886, false, 2), false);

    const pFsTopY = playerComputePortraitFsLandscapeBtnTopY({
      stageW: 390, stageH: 844, videoW: 1920, videoH: 1080, aspectMode: 'fit',
      topPadVp: 48, bottomReserveVp: 140
    });
    assert.ok(pFsTopY >= 100 && pFsTopY + 34 <= 844 - 140, `unexpected player portrait pill Y=${pFsTopY}`);
  });

  it('arbitrates center pull-down portrait fullscreen gesture without breaking legacy swipe-to-exit defaults', () => {
    const legacyDown = playerResolveCenterFsSwipeIntent({
      isFullscreen: true, isLandscapeFullscreen: true, isPortraitFullscreen: false,
      isPortraitVideo: false, canSwitchOrientation: true,
      centerSwipeMode: 'up_enter', swipeDownPortraitOn: false, offsetY: 60
    });
    assert.equal(legacyDown.action, 'exit_fullscreen');
    assert.equal(legacyDown.armed, true);
    assert.equal(legacyDown.hudText, '松手退出全屏（拉回取消）');

    const toPort = playerResolveCenterFsSwipeIntent({
      isFullscreen: true, isLandscapeFullscreen: true, isPortraitFullscreen: false,
      isPortraitVideo: false, canSwitchOrientation: true,
      centerSwipeMode: 'up_enter', swipeDownPortraitOn: true, offsetY: 56
    });
    assert.equal(toPort.action, 'to_portrait_fullscreen');
    assert.equal(toPort.armed, true);
    assert.equal(toPort.isDown, true);
    assert.equal(toPort.hudText, '松手切换竖屏全屏（拉回取消）');

    const upExit = playerResolveCenterFsSwipeIntent({
      isFullscreen: true, isLandscapeFullscreen: true, isPortraitFullscreen: false,
      isPortraitVideo: false, canSwitchOrientation: true,
      centerSwipeMode: 'down_enter_up_exit', swipeDownPortraitOn: true, offsetY: -60
    });
    assert.equal(upExit.action, 'exit_fullscreen');
    assert.equal(upExit.isDown, false);

    const portExit = playerResolveCenterFsSwipeIntent({
      isFullscreen: true, isLandscapeFullscreen: false, isPortraitFullscreen: true,
      isPortraitVideo: false, canSwitchOrientation: true,
      centerSwipeMode: 'up_enter', swipeDownPortraitOn: true, offsetY: 55
    });
    assert.equal(portExit.action, 'exit_fullscreen');

    const portToLand = playerResolveCenterFsSwipeIntent({
      isFullscreen: true, isLandscapeFullscreen: false, isPortraitFullscreen: true,
      isPortraitVideo: false, canSwitchOrientation: true,
      centerSwipeMode: 'up_enter', swipeDownPortraitOn: true, offsetY: -55
    });
    assert.equal(portToLand.action, 'to_landscape_fullscreen');
    assert.equal(portToLand.hudText, '松手切换横屏全屏（拉回取消）');

    const panDown = playerClassifyPanIntent({
      startX: 420, startY: 180, offsetX: 4, offsetY: 32, stageW: 844, stageH: 390,
      allowPending: false, isLive: false, durationMs: 60000, slideSeekOn: true,
      centerSwipeFullscreen: 'off', allowCenterSwipeDownToPortrait: true,
      verticalGestureMode: 'left_bright_right_vol', smartGripInvertActive: false,
      smartGripThumbLeft: false, leftSlideBrightness: true, rightSlideVolume: true
    });
    assert.equal(panDown, 'fullscreen');

    const panUpOff = playerClassifyPanIntent({
      startX: 420, startY: 180, offsetX: 4, offsetY: -32, stageW: 844, stageH: 390,
      allowPending: false, isLive: false, durationMs: 60000, slideSeekOn: true,
      centerSwipeFullscreen: 'off', allowCenterSwipeDownToPortrait: true,
      verticalGestureMode: 'left_bright_right_vol', smartGripInvertActive: false,
      smartGripThumbLeft: false, leftSlideBrightness: true, rightSlideVolume: true
    });
    assert.notEqual(panUpOff, 'fullscreen');
  });

  it('handles StoryFsReturnBridge single-use consumption, bvid matching, and TTL expiration', () => {
    StoryFsReturnBridge.clear();
    StoryFsReturnBridge.setPending('BV1abc12345', 888, 42500, true, 1000);
    assert.equal(StoryFsReturnBridge.consumeFor('BV1other000', 2000), null);
    const hit = StoryFsReturnBridge.consumeFor('BV1abc12345', 5000);
    assert.ok(hit !== null);
    assert.equal(hit!.posMs, 42500);
    assert.equal(hit!.wasPlaying, true);
    assert.equal(StoryFsReturnBridge.consumeFor('BV1abc12345', 5100), null, 'must consume only once');

    StoryFsReturnBridge.setPending('BV1expired1', 999, 12000, true, 1000);
    assert.equal(StoryFsReturnBridge.consumeFor('BV1expired1', 1000 + STORY_FS_RETURN_TTL_MS + 1), null);
  });

  it('guards SafeArea, PlayerPage (#440 x #384 audio-only bypass), StoryPage, Toolbox & Settings wiring contracts (#440)', () => {
    const safeSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/SafeArea.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const moreSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerMoreOptionsSheet.ets'), 'utf8');
    const setPlayerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPlayerPages.ets'), 'utf8');
    const setGestureSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsGesturePage.ets'), 'utf8');
    const regSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsRegistry.ets'), 'utf8');

    assert.equal(
      safeSrc.includes('fullscreen && portraitVideo && isCurrentlyLandscape && targetOrient === window.Orientation.PORTRAIT'),
      true,
      'SafeArea.setFullscreenPlayer must treat Landscape->Portrait Fullscreen as expectsRotation'
    );
    assert.equal(storySrc.includes("btnId: 'story_landscape_fs_btn'"), true);
    assert.equal(storySrc.includes('StoryFsReturnBridge.consumeFor('), true);
    assert.equal(storySrc.includes('StoryFsReturnBridge.clear();'), true, 'Story music handoff (#384) must clear stale FS return bridge');
    assert.equal(playerSrc.includes("btnId: 'player_portrait_to_landscape_fs_btn'"), true);
    assert.equal(playerSrc.includes("btnId: 'player_fs_orient_switch_btn'"), true);
    assert.equal(playerSrc.includes("btnId: 'player_fs_orient_switch_btn_classic'"), true);
    assert.equal(playerSrc.includes('StoryFsReturnBridge.setPending('), true);
    assert.equal(playerSrc.includes('playerResolveCenterFsSwipeIntent('), true);
    assert.equal(
      playerSrc.includes('this.param.forceVideoMode === true || this.param.startLandscapeFullscreen === true'),
      true,
      '#440 Story landscape fullscreen entry must bypass #384 remembered audio-only mode'
    );
    assert.equal(moreSrc.includes(".id('player_more_fs_orient_tile')"), true);
    assert.equal(moreSrc.includes(".id('player_more_fs_orient_btn_toggle')"), true);
    assert.equal(setPlayerSrc.includes(".id('settings_player_fs_orient_switch_btn')"), true);
    assert.equal(setPlayerSrc.includes(".id('settings_player_fs_orient_switch_btn_simple')"), true);
    assert.equal(setGestureSrc.includes(".id('settings_gesture_landscape_fs_swipe_down_portrait')"), true);
    assert.equal(regSrc.includes("id: 'sr_player_fs_orient_switch'"), true);
    assert.equal(regSrc.includes("id: 'sr_landscape_fs_swipe_down_portrait'"), true);
  });
});

// ============================================================================
// Suite 76: ASR 50MB Upload Cap, Auto 64kbps Native Compression & Retry (#377)
// ============================================================================
describe('Suite 76: ASR 50MB Upload Cap, Auto 64kbps Compression, Fallback & Retry (#377)', () => {
  it('resolves 50MB default upload limit for SiliconFlow/Bailian/Custom and 24MB for official OpenAI', () => {
    assert.equal(resolveAsrMaxUploadBytes('https://api.siliconflow.cn/v1'), 50 * 1024 * 1024);
    assert.equal(resolveAsrMaxUploadBytes('https://dashscope.aliyuncs.com/compatible-mode/v1'), 50 * 1024 * 1024);
    assert.equal(resolveAsrMaxUploadBytes('https://my-whisper.example.com/v1'), 50 * 1024 * 1024);
    assert.equal(resolveAsrMaxUploadBytes(''), 50 * 1024 * 1024);
    assert.equal(resolveAsrMaxUploadBytes('https://api.openai.com/v1'), 24 * 1024 * 1024);
    assert.equal(resolveAsrMaxUploadBytes('HTTPS://API.OPENAI.COM/v1/audio/transcriptions'), 24 * 1024 * 1024);
    assert.equal(formatAsrLimitMb(ASR_MAX_UPLOAD_BYTES_DEFAULT), 50);
    assert.equal(formatAsrLimitMb(ASR_MAX_UPLOAD_BYTES_OPENAI), 24);
  });

  it('decides automatic 64kbps compression accurately and skips redundant re-encoding on native 64k AAC', () => {
    const limit50 = ASR_MAX_UPLOAD_BYTES_DEFAULT;

    // 1. Native Bilibili 30216 64K AAC (~28MB for 60min = ~65kbps) <= 50MB -> skip lossy re-encode
    const native64k = decideAsrAudioCompression({
      fileBytes: 29 * 1024 * 1024,
      durationSec: 3600,
      declaredBandwidthBps: 66000,
      trackId: 30216,
      codecs: 'mp4a.40.2',
      uploadLimitBytes: limit50
    });
    assert.equal(native64k.shouldTranscode, false);
    assert.equal(native64k.reason, 'already_64k_or_lower');

    // 2. 192kbps track (43MB for 30min) -> compress to 64kbps to speed up upload & shrink size ~3x
    const track192k = decideAsrAudioCompression({
      fileBytes: 43 * 1024 * 1024,
      durationSec: 1800,
      declaredBandwidthBps: 192000,
      trackId: 30280,
      codecs: 'mp4a.40.2',
      uploadLimitBytes: limit50
    });
    assert.equal(track192k.shouldTranscode, true);
    assert.equal(track192k.reason, 'bitrate_above_64k');
    assert.equal(track192k.targetBitrateBps, ASR_TARGET_BITRATE_BPS);

    // 3. Long audio > 50MB (even if 64kbps, e.g. 2h = 58MB) -> transcode + clean M4A mux truncation inside 50MB
    const overLimit = decideAsrAudioCompression({
      fileBytes: 58 * 1024 * 1024,
      durationSec: 7200,
      declaredBandwidthBps: 64000,
      trackId: 30216,
      codecs: 'mp4a.40.2',
      uploadLimitBytes: limit50
    });
    assert.equal(overLimit.shouldTranscode, true);
    assert.equal(overLimit.reason, 'exceeds_upload_limit');

    // 4. Special codecs (Dolby 30250 / Hi-Res FLAC 30251) & durl video container -> must transcode
    const flacTrack = decideAsrAudioCompression({
      fileBytes: 12 * 1024 * 1024,
      durationSec: 120,
      declaredBandwidthBps: 800000,
      trackId: 30251,
      codecs: 'fLaC',
      uploadLimitBytes: limit50
    });
    assert.equal(flacTrack.shouldTranscode, true);
    assert.equal(flacTrack.reason, 'special_codec');

    const durlTrack = decideAsrAudioCompression({
      fileBytes: 10 * 1024 * 1024,
      durationSec: 300,
      declaredBandwidthBps: 0,
      trackId: 0,
      codecs: 'mp4_durl',
      uploadLimitBytes: limit50,
      isContainerWithVideo: true
    });
    assert.equal(durlTrack.shouldTranscode, true);
    assert.equal(durlTrack.reason, 'extract_audio_from_video');

    assert.equal(estimateEffectiveAudioBitrateBps(8 * 1024 * 1024, 1000, 192000), Math.round((8 * 1024 * 1024 * 8) / 1000));
    assert.equal(estimateEffectiveAudioBitrateBps(1000, 0, 132000), 132000);
  });

  it('scales download cap, timeouts, retry policy, transcode acceptance & truncated duration safely', () => {
    assert.equal(
      resolveAsrSourceDownloadCapBytes(ASR_MAX_UPLOAD_BYTES_DEFAULT, 65000, 30216, 'mp4a.40.2'),
      ASR_MAX_UPLOAD_BYTES_DEFAULT + 4 * 1024 * 1024
    );
    assert.equal(
      resolveAsrSourceDownloadCapBytes(ASR_MAX_UPLOAD_BYTES_DEFAULT, 192000, 30280, 'mp4a.40.2'),
      ASR_MAX_SOURCE_DOWNLOAD_BYTES
    );

    assert.equal(shouldAcceptTranscodedOutput(40 * 1024 * 1024, 14 * 1024 * 1024, ASR_MAX_UPLOAD_BYTES_DEFAULT), true);
    assert.equal(shouldAcceptTranscodedOutput(20 * 1024 * 1024, 19.5 * 1024 * 1024, ASR_MAX_UPLOAD_BYTES_DEFAULT), false);
    assert.equal(shouldAcceptTranscodedOutput(65 * 1024 * 1024, 49 * 1024 * 1024, ASR_MAX_UPLOAD_BYTES_DEFAULT), true);
    assert.equal(shouldAcceptTranscodedOutput(65 * 1024 * 1024, 51 * 1024 * 1024, ASR_MAX_UPLOAD_BYTES_DEFAULT), false);
    assert.equal(shouldAcceptTranscodedOutput(10 * 1024 * 1024, 0, ASR_MAX_UPLOAD_BYTES_DEFAULT), false);

    const dlTo = computeAsrDownloadTimeoutMs(ASR_MAX_SOURCE_DOWNLOAD_BYTES);
    assert.equal(dlTo.connectMs, 15000);
    assert.ok(dlTo.transferMs >= 180000 && dlTo.inactivityMs === 30000);

    const up10 = computeAsrUploadTimeoutMs(10 * 1024 * 1024);
    const up25 = computeAsrUploadTimeoutMs(25 * 1024 * 1024);
    const up50 = computeAsrUploadTimeoutMs(50 * 1024 * 1024);
    assert.equal(up10.transferMs, 120000);
    assert.ok(up25.transferMs > up10.transferMs && up50.transferMs > up25.transferMs);
    assert.equal(up50.transferMs, 300000);

    for (const s of [0, 408, 429, 502, 503, 504]) {
      assert.equal(isRetryableAsrHttpStatus(s), true, `status ${s} should retry`);
    }
    for (const s of [200, 400, 401, 403, 404, 413, 422, 500]) {
      assert.equal(isRetryableAsrHttpStatus(s), false, `status ${s} must not blindly retry`);
    }

    assert.equal(computeEffectiveAsrDurationSec(7200, 6000_000, 50_000_000, 80_000_000), 6000);
    assert.equal(computeEffectiveAsrDurationSec(3600, 0, 50_000_000, 100_000_000), 1800);
    assert.equal(computeEffectiveAsrDurationSec(600, 0, 10_000_000, 10_000_000), 600);

    const t50 = formatAsrCompleteToast(42, true, true, 50, true, true);
    assert.equal(t50.includes('50MB'), true);
    assert.equal(t50.includes('64k'), true);
    assert.equal(t50.includes('18MB'), false);
    const t24 = formatAsrCompleteToast(15, true, false, 24, true, false);
    assert.equal(t24.includes('24MB'), true);
  });

  it('prioritizes 30216 64K even when bandwidth=0 and falls back to durlFallbackUrl when DASH is absent', () => {
    const bundle = {
      quality: 80,
      acceptQuality: [80],
      acceptDescription: ['1080P'],
      durationMs: 1200000,
      dashVideos: [],
      dashAudios: [
        { id: 30280, label: '192K', baseUrl: 'https://cdn/192k.m4s', backupUrls: [], codecs: 'mp4a.40.2', bandwidth: 192000, width: 0, height: 0, frameRate: '' },
        { id: 30251, label: 'FLAC', baseUrl: 'https://cdn/flac.m4s', backupUrls: [], codecs: 'fLaC', bandwidth: 900000, width: 0, height: 0, frameRate: '' },
        { id: 30216, label: '64K', baseUrl: 'https://cdn/64k.m4s', backupUrls: ['https://cdn/64k_bk.m4s'], codecs: 'mp4a.40.2', bandwidth: 0, width: 0, height: 0, frameRate: '' }
      ],
      durlFallbackUrl: ''
    };
    const cands = playerPickAsrAudioCandidates(bundle);
    assert.equal(cands[0].trackId, 30216);
    assert.equal(cands[0].url, 'https://cdn/64k.m4s');
    assert.equal(cands[0].bandwidthBps, 64000);
    assert.equal(cands[1].url, 'https://cdn/64k_bk.m4s');
    assert.equal(cands[2].trackId, 30280);
    assert.equal(cands[3].trackId, 30251);
    assert.deepEqual(playerPickAsrAudioUrls(bundle), [
      'https://cdn/64k.m4s',
      'https://cdn/64k_bk.m4s',
      'https://cdn/192k.m4s',
      'https://cdn/flac.m4s'
    ]);

    const durlOnlyBundle = {
      quality: 32,
      acceptQuality: [32],
      acceptDescription: ['480P'],
      durationMs: 300000,
      dashVideos: [],
      dashAudios: [],
      durlFallbackUrl: 'https://cdn/fallback.mp4'
    };
    const durlCands = playerPickAsrAudioCandidates(durlOnlyBundle);
    assert.equal(durlCands.length, 1);
    assert.equal(durlCands[0].url, 'https://cdn/fallback.mp4');
    assert.equal(durlCands[0].codecs, 'mp4_durl');
  });

  it('guards AiClientApi streaming/fallback/413/cleanup, native AAC transcoder, default SiliconFlow settings & UI copy (#377)', () => {
    const def = defaultAppSettings();
    assert.equal(def.asrProvider, 'siliconflow');
    assert.equal(def.asrBaseUrl, 'https://api.siliconflow.cn/v1');
    assert.equal(def.asrModel, 'FunAudioLLM/SenseVoiceSmall');

    const aiApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/AiClientApi.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const subSheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerSubtitleSheet.ets'), 'utf8');
    const settingsAiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsAiSummaryPage.ets'), 'utf8');
    const regSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsRegistry.ets'), 'utf8');
    const cppSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/cpp/audio_transcoder.cpp'), 'utf8');
    const napiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/cpp/napi_init.cpp'), 'utf8');
    const cmakeSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/cpp/CMakeLists.txt'), 'utf8');

    assert.equal(aiApiSrc.includes('18 * 1024 * 1024'), false);
    assert.equal(aiApiSrc.includes('18MB'), false);
    assert.equal(playerSrc.includes('18MB'), false);
    assert.equal(settingsAiSrc.includes('18MB'), false);
    assert.equal(settingsAiSrc.includes('50MB'), true);
    assert.equal(settingsAiSrc.includes('64kbps'), true);
    assert.equal(settingsAiSrc.includes("id('settings_asr_limit_hint')"), true);
    assert.equal(regSrc.includes('50MB'), true);
    assert.equal(regSrc.includes('64kbps'), true);

    assert.equal(aiApiSrc.includes('new rcp.MultipartForm('), true);
    assert.equal(aiApiSrc.includes('AsrBoundedFileWriteStream'), true);
    assert.equal(aiApiSrc.includes('vrRender.transcodeAudioToAac('), true);
    assert.equal(aiApiSrc.includes('ASR_FALLBACK_413_LIMIT_BYTES'), true);
    assert.equal(aiApiSrc.includes('isRetryableAsrHttpStatus('), true);
    assert.equal(aiApiSrc.includes('fileIo.truncateSync('), true);
    assert.equal(aiApiSrc.includes('safeUnlinkFile(srcPath)'), true);
    assert.equal(aiApiSrc.includes('safeUnlinkFile(dstPath)'), true);
    assert.equal(aiApiSrc.includes('safeUnlinkFile(retry413Path)'), true);
    assert.equal(ASR_FALLBACK_413_LIMIT_BYTES, 24 * 1024 * 1024);

    assert.equal(playerSrc.includes('playerPickAsrAudioCandidates'), true);
    assert.equal(playerSrc.includes('resolveAsrAudioCandidates('), true);
    assert.equal(playerSrc.includes('formatAsrCompleteToast('), true);
    assert.equal(subSheetSrc.includes('playerPickAsrAudioCandidates'), true);

    assert.equal(cppSrc.includes('AV_OUTPUT_FORMAT_M4A'), true);
    assert.equal(cppSrc.includes('OH_MD_KEY_ENABLE_SYNC_MODE'), true);
    assert.equal(cppSrc.includes('OH_MD_KEY_ENABLE_MOOV_FRONT'), true);
    assert.equal(cppSrc.includes('payload[0] == 0xFF && (payload[1] & 0xF0) == 0xF0'), true);
    assert.equal(cppSrc.includes('muxByteBudget'), true);
    assert.equal(napiSrc.includes('transcodeAudioToAac'), true);
    assert.equal(napiSrc.includes('napi_create_async_work'), true);
    assert.equal(cmakeSrc.includes('audio_transcoder.cpp'), true);
    assert.equal(cmakeSrc.includes('libnative_media_acodec.so'), true);
  });
});

// ============================================================================
// Suite 77: Settings JSON File Export, Import, Version Compat & Cross-Ticket Merge (#397)
// ============================================================================
describe('Suite 77: Settings JSON File Export, Import, Version Compatibility & Conflict Merge (#397)', () => {
  it('strips credentials and sandbox absolute paths on export and emits versioned schema metadata', () => {
    const src = defaultAppSettings();
    src.themeMode = 'dark';
    src.pureBlackDark = true;
    src.accentId = 'blue';
    src.wifiQuality = 116;
    src.webDavUrl = 'https://dav.jianguoyun.com/dav/';
    src.webDavRemoteDir = 'BalaBala';
    src.webDavUser = 'alice@example.com';
    src.webDavPass = 'super-secret-dav-pass';
    src.aiApiKey = 'sk-secret-ai-key';
    src.asrApiKey = 'sk-secret-asr-key';
    src.danmakuCustomFontPath = '/data/storage/el2/base/haps/entry/files/danmaku_fonts/dm_font_12345.ttf';
    src.upRemarks = { '42': '技术UP' };
    src.blockSoftAdDyn = true;
    src.blockSoftAdComment = true;

    const raw = buildCloudBackupBundleJson(src, false, [1001, 2002], ['广告词']);
    const parsed = JSON.parse(raw) as Record<string, Object>;
    assert.equal(parsed['schema'], BACKUP_SCHEMA_V1);
    assert.equal(parsed['schemaVersion'], BACKUP_SCHEMA_VERSION);
    assert.equal(parsed['app'], 'BalaBala');
    assert.equal(typeof parsed['exportedAt'], 'number');

    const settings = parsed['settings'] as Record<string, Object>;
    assert.equal(settings['webDavPass'], '');
    assert.equal(settings['aiApiKey'], '');
    assert.equal(settings['asrApiKey'], '');
    assert.equal(settings['danmakuCustomFontPath'], 'dm_font_12345.ttf');
    assert.equal(settings['themeMode'], 'dark');
    assert.equal(settings['wifiQuality'], 116);
    assert.equal(raw.includes('super-secret-dav-pass'), false);
    assert.equal(raw.includes('sk-secret-ai-key'), false);
    assert.equal(raw.includes('sk-secret-asr-key'), false);
    assert.equal(raw.includes('SESSDATA'), false);
    assert.equal(raw.includes('/data/storage/'), false);

    assert.equal(sanitizeBackupFontPath('/data/el2/dm_font_9.otf'), 'dm_font_9.otf');
    assert.equal(sanitizeBackupFontPath('C:\\temp\\my.ttf'), 'my.ttf');
    assert.equal(sanitizeBackupFontPath('..'), '');

    const rulesRaw = buildFilterRulesBundleJson(src, [1001]);
    const rulesObj = JSON.parse(rulesRaw) as Record<string, Object>;
    assert.equal(rulesObj['schema'], FILTER_RULES_SCHEMA_V1);
    assert.equal(rulesObj['schemaVersion'], 1);
    assert.equal(rulesObj['app'], 'BalaBala');
    assert.equal(rulesObj['blockSoftAdDyn'], true, '#397 x #385: filter rules export must keep blockSoftAdDyn');
    assert.equal(rulesObj['blockSoftAdComment'], true, '#397 x #385: filter rules export must keep blockSoftAdComment');
    assert.equal(rulesRaw.includes('super-secret-dav-pass'), false);
    assert.equal(rulesRaw.includes('sk-secret-ai-key'), false);
  });

  it('generates deterministic ASCII-safe filenames and extracts display names from encoded URIs', () => {
    const fixedTs = new Date(2026, 11, 15, 9, 5, 7).getTime();
    assert.equal(buildBackupExportFileName('full', false, fixedTs), 'balabala_settings_20261215_090507.json');
    assert.equal(buildBackupExportFileName('full', true, fixedTs), 'balabala_settings_enc_20261215_090507.json');
    assert.equal(buildBackupExportFileName('rules', false, fixedTs), 'balabala_filter_rules_20261215_090507.json');
    assert.equal(formatBackupExportTimeLabel(fixedTs), '2026-12-15 09:05');
    assert.equal(formatBackupExportTimeLabel(0), '');

    assert.equal(sanitizeExportFileName('my:bad/name'), 'my_bad_name.json');
    assert.equal(sanitizeExportFileName('backup.json'), 'backup.json');
    assert.equal(
      extractDisplayFileNameFromUri('file://docs/storage/Download/%E5%A4%87%E4%BB%BD_2026.json?foo=1'),
      '备份_2026.json'
    );
    assert.equal(MAX_BACKUP_FILE_BYTES, 5 * 1024 * 1024);
  });

  it('validates schema compatibility strictly, rejects unrelated/null payloads, and warns on newer schemas', () => {
    const knownKeys = PrefsStore.knownSettingKeys();

    assert.equal(inspectCloudBackupJson('', knownKeys).valid, false);
    assert.equal(inspectCloudBackupJson('not json', knownKeys).valid, false);
    assert.equal(inspectCloudBackupJson('[1,2,3]', knownKeys).valid, false);
    assert.equal(inspectCloudBackupJson('{}', knownKeys).valid, false);
    assert.equal(inspectCloudBackupJson('{"hello":"world","name":"pkg"}', knownKeys).valid, false);
    assert.equal(inspectCloudBackupJson('{"settings":null}', knownKeys).valid, false);
    assert.equal(inspectCloudBackupJson('{"schema":"other_app_v1","settings":{"themeMode":"dark"}}', knownKeys).valid, false);

    const rulesRaw = buildFilterRulesBundleJson(defaultAppSettings(), [999]);
    const rulesInspect = inspectCloudBackupJson(rulesRaw, knownKeys);
    assert.equal(rulesInspect.valid, true);
    assert.equal(rulesInspect.kind, 'filter_rules');
    assert.equal(rulesInspect.blockedMidCount, 1);

    // Filter rules with only #385 soft-ad keys must also validate cleanly
    const softAdOnly = inspectFilterRulesJson(JSON.stringify({
      schema: FILTER_RULES_SCHEMA_V1,
      blockSoftAdDyn: true,
      blockSoftAdComment: true
    }));
    assert.equal(softAdOnly.valid, true);
    assert.equal(softAdOnly.recognizedSettingCount, 2);

    const legacyInspect = inspectCloudBackupJson('{"themeMode":"dark","wifiQuality":116,"futureKey":true}', knownKeys);
    assert.equal(legacyInspect.valid, true);
    assert.equal(legacyInspect.kind, 'legacy_settings');
    assert.equal(legacyInspect.recognizedSettingCount, 2);
    assert.equal(legacyInspect.unknownSettingCount, 1);

    const futureBundle = JSON.stringify({
      schema: 'balabala_backup_v2',
      schemaVersion: 2,
      exportedAt: 1765789200000,
      settings: { themeMode: 'dark', wifiQuality: 120, brandNewV2Toggle: true },
      blockedMids: [101, 202]
    });
    const futureInspect = inspectCloudBackupJson(futureBundle, knownKeys);
    assert.equal(futureInspect.valid, true);
    assert.equal(futureInspect.kind, 'full_bundle');
    assert.equal(futureInspect.isNewerSchema, true);
    assert.equal(futureInspect.schemaVersion, 2);
    assert.equal(futureInspect.recognizedSettingCount, 2);
    assert.equal(futureInspect.unknownSettingCount, 1);
    assert.ok(futureInspect.warningMsg.includes('v2'));

    const fullBundle = buildCloudBackupBundleJson(defaultAppSettings(), false, [333], []);
    const rulesFromFull = inspectFilterRulesJson(fullBundle);
    assert.equal(rulesFromFull.valid, true);
    assert.equal(rulesFromFull.blockedMidCount, 1);
    assert.ok(rulesFromFull.warningMsg.includes('全量配置'));
  });

  it('merges collections non-destructively in merge mode, replaces cleanly in overwrite mode & keeps #385 soft-ad toggles', () => {
    const current = defaultAppSettings();
    current.themeMode = 'light';
    current.wifiQuality = 80;
    current.reduceMotion = true;
    current.motionMode = 'classic';
    current.homeRefreshRows = 6;
    current.upRemarks = { '10': '本机备注', '20': '旧备注' };
    current.danmakuBlockedWords = ['本机词A', '共同词'];
    current.dafeiyuWords = ['本地鱼'];
    current.homeFilter.blockedKeywords = ['本机关键词'];
    current.homeFilter.blockedUps = [{ mid: 100, name: '本地拉黑UP' }];
    current.homeFilter.savedProfiles = [{
      id: 'local_p', name: '本地方案', strictMode: false, presetTier: 'custom',
      minViews: 1000, minLikeRatePct: 0, minDurationSec: 0, maxDurationSec: 0, maxPubAgeDays: 0,
      onlyUps: [], blockedKeywords: ['a'], onlyKeywords: [], blockedZones: [], onlyZones: []
    }];

    const importedObj: Record<string, Object> = {
      themeMode: 'dark',
      motionMode: 'vivid',
      upRemarks: { '20': '备份新备注', '30': '新增UP备注' },
      danmakuBlockedWords: ['共同词', '备份词B'],
      dafeiyuWords: ['本地鱼', '备份鲸'],
      homeFilter: {
        enabled: true,
        blockedKeywords: ['备份关键词'],
        blockedUps: [{ mid: 100, name: '本地拉黑UP' }, { mid: 200, name: '备份拉黑UP' }],
        savedProfiles: [{
          id: 'imp_p', name: '备份方案', strictMode: true, presetTier: 'strict',
          minViews: 5000, minLikeRatePct: 3, minDurationSec: 0, maxDurationSec: 0, maxPubAgeDays: 0,
          onlyUps: [], blockedKeywords: ['b'], onlyKeywords: [], blockedZones: [], onlyZones: []
        }]
      }
    };

    const merged = mergeBackupSettingsJsonPayload(current, importedObj, 'merge');
    assert.equal(merged['themeMode'], 'dark');
    assert.equal(merged['homeRefreshRows'], 6, 'merge mode must preserve local settings absent in older/partial backup');
    assert.equal(merged['motionMode'], 'vivid');
    assert.equal(merged['reduceMotion'], false, 'coupled legacy reduceMotion must follow imported motionMode');
    assert.deepEqual(merged['danmakuBlockedWords'], ['本机词A', '共同词', '备份词B']);
    assert.deepEqual(merged['dafeiyuWords'], ['本地鱼', '备份鲸']);
    assert.deepEqual(merged['upRemarks'], { '10': '本机备注', '20': '备份新备注', '30': '新增UP备注' });

    const mergedHf = merged['homeFilter'] as Record<string, Object>;
    assert.equal(mergedHf['enabled'], true);
    assert.deepEqual(mergedHf['blockedKeywords'], ['本机关键词', '备份关键词']);
    assert.equal((mergedHf['blockedUps'] as Object[]).length, 2);
    assert.equal((mergedHf['savedProfiles'] as Object[]).length, 2);

    const overwritten = mergeBackupSettingsJsonPayload(current, importedObj, 'overwrite');
    assert.equal(overwritten['homeRefreshRows'], undefined);
    assert.deepEqual(overwritten['danmakuBlockedWords'], ['共同词', '备份词B']);

    assert.deepEqual(mergeBackupNumberLists([1, 2], [2, 3, -1, 0], 'merge'), [1, 2, 3]);
    assert.deepEqual(mergeBackupNumberLists([1, 2], [2, 3], 'overwrite'), [2, 3]);
    assert.deepEqual(mergeBackupStringLists(['A', 'B'], ['b', 'C'], 'merge', true), ['A', 'B', 'C']);
    assert.deepEqual(mergeBackupStringLists(['A', 'B'], ['C'], 'overwrite'), ['C']);

    const cfgForMerge = defaultAppSettings();
    cfgForMerge.dynBlockedKeywords = ['本机动态词'];
    cfgForMerge.upRemarks = { '1': '本机' };
    cfgForMerge.blockSoftAdDyn = false;
    cfgForMerge.blockSoftAdComment = false;
    const rulesJson = JSON.stringify({
      schema: FILTER_RULES_SCHEMA_V1,
      dynBlockedKeywords: ['导入动态词'],
      upRemarks: { '2': '导入' },
      blockSoftAdDyn: true,
      blockSoftAdComment: true,
      blockedMids: [77]
    });
    const mergeRes = applyImportedFilterRulesToSettings(rulesJson, cfgForMerge, 'merge');
    assert.equal(mergeRes.ok, true);
    assert.deepEqual(cfgForMerge.dynBlockedKeywords, ['本机动态词', '导入动态词']);
    assert.deepEqual(cfgForMerge.upRemarks, { '1': '本机', '2': '导入' });
    assert.equal(cfgForMerge.blockSoftAdDyn, true);
    assert.equal(cfgForMerge.blockSoftAdComment, true);

    const cfgForOverwrite = defaultAppSettings();
    cfgForOverwrite.dynBlockedKeywords = ['本机动态词'];
    cfgForOverwrite.upRemarks = { '1': '本机' };
    const owRes = applyImportedFilterRulesToSettings(rulesJson, cfgForOverwrite, 'overwrite');
    assert.equal(owRes.ok, true);
    assert.deepEqual(cfgForOverwrite.dynBlockedKeywords, ['导入动态词']);
    assert.deepEqual(cfgForOverwrite.upRemarks, { '2': '导入' });
    assert.equal(cfgForOverwrite.blockSoftAdDyn, true);
    assert.equal(cfgForOverwrite.blockSoftAdComment, true);
    assert.equal(applyImportedFilterRulesToSettings('{"unrelated":1}', cfgForOverwrite, 'merge').ok, false);
  });

  it('executes PrefsStore importCloudBackupJson cleanly without local migration clobber (#397 x #437 x #427) and syncs visual state', async () => {
    const initial = defaultAppSettings();
    initial.themeMode = 'light';
    initial.accentId = 'pink';
    initial.pureBlackDark = false;
    initial.webDavUrl = 'https://dav.jianguoyun.com/dav/';
    initial.webDavRemoteDir = 'BalaBala';
    initial.webDavPass = 'keep-my-dav-pass';
    initial.aiApiKey = 'keep-my-ai-key';
    initial.homeRefreshRows = 8;
    initial.danmakuBlockedWords = ['本机弹幕词'];
    initial.dockActiveBg = true;
    PrefsStore.saveSettings(initial);

    const badRes = await PrefsStore.importCloudBackupJson('{"foo":"bar"}', '', true, 'merge');
    assert.equal(badRes.ok, false);
    assert.equal(PrefsStore.settings().homeRefreshRows, 8);

    const rulesPayload = PrefsStore.exportFilterRulesJson();
    const wrongKindRes = await PrefsStore.importCloudBackupJson(rulesPayload, '', true, 'merge');
    assert.equal(wrongKindRes.ok, false);
    assert.ok(wrongKindRes.errorMsg.includes('独立屏蔽规则'));
    assert.equal(PrefsStore.settings().homeRefreshRows, 8);

    // Partial backup intentionally turns off mine history module, sets dafeiyuShowCount=true,
    // sets playerSubtitleBtnMode='fullscreen', and turns off dockActiveBg (#427)
    const partialBackup = JSON.stringify({
      schema: BACKUP_SCHEMA_V1,
      schemaVersion: 1,
      exportedAt: Date.now(),
      settings: {
        themeMode: 'dark',
        pureBlackDark: true,
        accentId: 'blue',
        wifiQuality: 120,
        dockActiveBg: false,
        mineModules: ['watch_later', 'favorites'],
        dafeiyuShowCount: true,
        playerSubtitleBtnMode: 'fullscreen',
        danmakuBlockedWords: ['备份弹幕词']
      }
    });
    AppStorage.delete('themeReq');
    const okRes = await PrefsStore.importCloudBackupJson(partialBackup, '', true, 'merge');
    assert.equal(okRes.ok, true);
    assert.equal(okRes.strategy, 'merge');

    const after = PrefsStore.settings();
    assert.equal(after.themeMode, 'dark');
    assert.equal(after.pureBlackDark, true);
    assert.equal(after.accentId, 'blue');
    assert.equal(after.wifiQuality, 120);
    assert.equal(after.dockActiveBg, false, '#397 x #427: imported dockActiveBg must persist');
    assert.deepEqual(
      after.mineModules,
      ['watch_later', 'favorites'],
      '#397 x #437: local one-time history migration must never clobber imported mineModules'
    );
    assert.equal(after.dafeiyuShowCount, true, '#397: local one-time dafeiyu migration must never clobber imported backup');
    assert.equal(after.playerSubtitleBtnMode, 'fullscreen', '#397: local one-time subtitle migration must never clobber imported backup');
    assert.equal(after.homeRefreshRows, 8, 'merge import preserved local field absent from backup');
    assert.equal(after.webDavPass, 'keep-my-dav-pass', 'local WebDAV password must always be preserved');
    assert.equal(after.aiApiKey, 'keep-my-ai-key', 'local AI key must be preserved when backup omits keys');
    assert.deepEqual(after.danmakuBlockedWords, ['本机弹幕词', '备份弹幕词']);
    assert.equal(AppStorage.get('accentId'), 'blue', 'live accent must update immediately after import');
    assert.equal(AppStorage.get('pureBlackDark'), true, 'live pureBlackDark must update immediately after import');
    assert.equal(AppStorage.get(StorageKeys.DOCK_ACTIVE_BG), false, '#397 x #427: live dockActiveBg must update immediately after import');
    assert.ok(String(AppStorage.get('themeReq') ?? '').startsWith('dark|'), 'live themeReq must trigger theme switch immediately');

    PrefsStore.saveSettings(defaultAppSettings());
  });

  it('wires SettingsBackupFileHelper, SettingsBackupSheet, SettingsWebDavPage, SettingsPage & SettingsRegistry end-to-end', () => {
    const fileHelperSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/SettingsBackupFileHelper.ets'), 'utf8');
    const sheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsBackupSheet.ets'), 'utf8');
    const webdavSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsWebDavPage.ets'), 'utf8');
    const settingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPage.ets'), 'utf8');
    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');

    assert.equal(fileHelperSrc.includes('DocumentSaveOptions'), true);
    assert.equal(fileHelperSrc.includes('DocumentSelectOptions'), true);
    assert.equal(fileHelperSrc.includes('systemShare.ShareController'), true);
    assert.equal(fileHelperSrc.includes('fileIo.readSync('), true);
    assert.equal(fileHelperSrc.includes('fileIo.readTextSync('), false, 'must use openSync+readSync on picker URIs, never fileIo.readTextSync');
    assert.equal(fileHelperSrc.includes('ignoreBOM: true'), true);

    for (const anchor of [
      'json_sheet_export_file_btn',
      'json_sheet_share_file_btn',
      'json_sheet_export_clip_btn',
      'json_sheet_pick_file_btn',
      'json_sheet_strategy_merge',
      'json_sheet_strategy_overwrite',
      'json_sheet_preview_card',
      'json_sheet_switch_rules_btn',
      'json_sheet_textarea',
      'json_sheet_import_confirm_btn',
      'json_sheet_skip_keys_btn'
    ]) {
      assert.equal(sheetSrc.includes(`'${anchor}'`), true, `SettingsBackupSheet missing QA anchor: ${anchor}`);
    }
    assert.equal(sheetSrc.includes('一键导出并复制到剪贴板'), true, 'must keep existing clipboard export label for QA & UX continuity');
    assert.equal(sheetSrc.includes('this.pageDisposed'), true, 'sheet async ops must guard against unmount');

    for (const anchor of [
      'local_json_backup_card',
      'backup_quick_export_file_btn',
      'backup_quick_share_file_btn',
      'backup_quick_import_file_btn',
      'backup_full_json_row',
      'backup_rules_json_row'
    ]) {
      assert.equal(webdavSrc.includes(`'${anchor}'`), true, `SettingsWebDavPage missing QA anchor: ${anchor}`);
    }
    assert.equal(webdavSrc.includes('SettingsJsonBackupSheet('), true);
    assert.equal(settingsSrc.includes("'settings_webdav_row'"), true);
    assert.equal(prefsSrc.includes('applyImportedVisualState('), true);

    const backupSearchItem = SETTINGS_SEARCH_INDEX.find((x) => x.id === 'sr_local_json_backup');
    assert.ok(backupSearchItem !== undefined, 'sr_local_json_backup must exist in SettingsRegistry');
    assert.equal(backupSearchItem!.route, 'settings_webdav');
    assert.equal(backupSearchItem!.anchorId, 'local_json_backup');
    for (const q of ['导出 json', '导入 设置', 'json 文件', '换机 备份', '配置 备份']) {
      assert.ok(
        matchSettingsSearchRank(backupSearchItem!, q, false, false) > 0,
        `sr_local_json_backup must match search query "${q}"`
      );
    }
  });
});

// ============================================================================
// Suite 78: Bottom Dock Active Mask Toggle, Multi-Surface Consistency & Prefs Sync (#427)
// ============================================================================
describe('Suite 78: Bottom Dock Active Mask Toggle, Multi-Surface Consistency & Prefs Sync (#427)', () => {
  it('defaults DOCK_ACTIVE_BG_DEFAULT to true, evaluates shouldShowDockActiveBg cleanly, and extends isDockStyleTweaksDefault without breaking legacy callers', () => {
    assert.equal(DOCK_ACTIVE_BG_DEFAULT, true);
    assert.equal(shouldShowDockActiveBg(true, true), true);
    assert.equal(shouldShowDockActiveBg(true, false), false);
    assert.equal(shouldShowDockActiveBg(false, true), false);
    assert.equal(shouldShowDockActiveBg(false, false), false);

    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, DOCK_WIDTH_DEFAULT, DOCK_ALIGN_DEFAULT, false, false),
      true
    );
    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, DOCK_WIDTH_DEFAULT, DOCK_ALIGN_DEFAULT, false, false, true),
      true
    );
    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, DOCK_WIDTH_DEFAULT, DOCK_ALIGN_DEFAULT, false, false, false),
      false
    );
  });

  it('persists dockActiveBg with default true in narrow general prefs domain and syncs StorageKeys.DOCK_ACTIVE_BG', () => {
    assert.equal(StorageKeys.DOCK_ACTIVE_BG, 'dockActiveBg');
    const def = defaultAppSettings();
    assert.equal(def.dockActiveBg, true);
    assert.equal(classifyPrefsFieldDomain('dockActiveBg'), 'general');

    const toggled = Object.assign({}, def, { dockActiveBg: false });
    const diff = computeChangedPrefsDomains(def, toggled);
    assert.equal(diff.general, true);
    assert.equal(diff.appearance, false);
    assert.equal(diff.playback, false);
    assert.equal(diff.danmaku, false);
    assert.equal(diff.filter, false);
    assert.equal(diff.upRemarks, false);

    PrefsStore.syncRuntimeAppStorage(def);
    assert.equal(AppStorage.get(StorageKeys.DOCK_ACTIVE_BG), true);
    PrefsStore.syncRuntimeAppStorage(toggled);
    assert.equal(AppStorage.get(StorageKeys.DOCK_ACTIVE_BG), false);
    PrefsStore.syncRuntimeAppStorage(def);
    assert.equal(AppStorage.get(StorageKeys.DOCK_ACTIVE_BG), true);
  });

  it('wires ShellPage capsule & custom orb, SettingsAppearancePages, SettingsDockCustomPage preview & reset, SettingsAdvancedVisualPage preview, and SettingsRegistry search (#427)', () => {
    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    const shellSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/shell/ShellPage.ets'), 'utf8');
    const appearSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsAppearancePages.ets'), 'utf8');
    const dockCustomSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDockCustomPage.ets'), 'utf8');
    const advVisSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsAdvancedVisualPage.ets'), 'utf8');

    assert.equal(prefsSrc.includes('dockActiveBg: boolean;'), true);
    assert.equal(prefsSrc.includes('dockActiveBg: DOCK_ACTIVE_BG_DEFAULT,'), true);
    assert.equal(prefsSrc.includes("out.dockActiveBg = mergeBool('dockActiveBg', def.dockActiveBg);"), true);
    assert.equal(prefsSrc.includes('AppStorage.setOrCreate(StorageKeys.DOCK_ACTIVE_BG, cfg.dockActiveBg);'), true);

    assert.equal(shellSrc.includes('@StorageLink(StorageKeys.DOCK_ACTIVE_BG) dockActiveBg: boolean = DOCK_ACTIVE_BG_DEFAULT;'), true);
    assert.equal(shellSrc.includes('if (shouldShowDockActiveBg(this.active, this.dockActiveBg))'), true);
    assert.equal(shellSrc.includes('shouldShowDockActiveBg(this.tabIdx === i, this.dockActiveBg)'), true);
    assert.equal(shellSrc.includes(".id('dock_tab_' + dockIndexToTabId(i))"), true);

    assert.equal(appearSrc.includes(".id('settings_appearance_dock_active_bg_toggle')"), true);
    assert.equal(appearSrc.includes('c.dockActiveBg = v;'), true);
    assert.equal(dockCustomSrc.includes(".id('dock_custom_active_bg_toggle')"), true);
    assert.equal(dockCustomSrc.includes('c.dockActiveBg = DOCK_ACTIVE_BG_DEFAULT;'), true);
    assert.equal(dockCustomSrc.includes('shouldShowDockActiveBg(id === this.firstPrimaryItemId(), this.cfg.dockActiveBg)'), true);
    assert.equal(dockCustomSrc.includes('shouldShowDockActiveBg(dockOrbItemId(slotToken) === this.firstPrimaryItemId(), this.cfg.dockActiveBg)'), true);
    assert.equal(advVisSrc.includes('shouldShowDockActiveBg(true, this.cfg.dockActiveBg)'), true);

    const item = SETTINGS_SEARCH_INDEX.find((it) => it.id === 'sr_dock_active_bg');
    assert.ok(item !== undefined, 'sr_dock_active_bg must exist in SettingsRegistry');
    assert.equal(item.route, 'settings_appearance');
    assert.equal(item.anchorId, 'dock');
    assert.ok(matchSettingsSearchRank(item, '底部导航栏 遮罩', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item, '粉色底色', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item, '底栏选中底色', false, false) > 0);
  });
});

// Suite 79: Private Message Video Card Forwarding via App IM gRPC (#349)
describe('Suite 79: Private Message Video Card Forwarding via App IM gRPC (#349)', () => {
  it('builds authenticated App gRPC headers with identify_v1 & Metadata.access_key while keeping reply headers guest-only', () => {
    const buvid = 'XY1234567890ABCDEF1234567890ABCDEF123';
    const ak = 'mock_access_key_349_abcdef';
    const authHdrs = buildAppGrpcHeaders(buvid, ak, 123456, 'MOCK_AURORA_EID');
    assert.equal(authHdrs['content-type'], 'application/grpc');
    assert.equal(authHdrs['authorization'], 'identify_v1 ' + ak);
    assert.equal(authHdrs['buvid'], buvid);
    assert.equal(authHdrs['x-bili-mid'], '123456');
    assert.equal(authHdrs['x-bili-aurora-eid'], 'MOCK_AURORA_EID');
    const metaBytes = decodeBase64Pure(authHdrs['x-bili-metadata-bin']);
    // Field 1 (wire type 2 => tag 0x0a) must be access_key, Field 2 must be 'android' (matching 783bbb7264451d82)
    assert.equal(metaBytes[0], (1 << 3) | 2);
    const sl = readLengthDelimited(metaBytes, 1, metaBytes.byteLength);
    assert.equal(sl.ok, true);
    assert.equal(decodeUtf8Pure(metaBytes, sl.start, sl.end), ak);
    assert.equal(metaBytes[sl.nextPos], (2 << 3) | 2);
    const slMobi = readLengthDelimited(metaBytes, sl.nextPos + 1, metaBytes.byteLength);
    assert.equal(slMobi.ok, true);
    assert.equal(decodeUtf8Pure(metaBytes, slMobi.start, slMobi.end), 'android');
    // Device header field 1 (app_id) must be 1 (Android Pink, never 5 / android_hd which triggers -663)
    const devBytes = decodeBase64Pure(authHdrs['x-bili-device-bin']);
    assert.equal(devBytes[0], (1 << 3) | 0);
    const devAppId = readVarint(devBytes, 1, devBytes.byteLength);
    assert.equal(devAppId.ok, true);
    assert.equal(devAppId.val, 1n);

    // Guest reply headers remain strictly unauthenticated (android_hd)
    const guestHdrs = buildReplyGrpcHeaders(buvid);
    assert.equal(guestHdrs['authorization'], undefined);
    const guestMeta = decodeBase64Pure(guestHdrs['x-bili-metadata-bin']);
    assert.equal(guestMeta[0], (2 << 3) | 2);
  });

  it('encodes ReqSendMsg / decodes 64-bit RspSendMsg and round-trips ReqShareList / RspShareList', () => {
    assert.equal(BILI_GRPC_IM_SEND_MSG, '/bilibili.im.interface.v1.ImInterface/SendMsg');
    assert.equal(BILI_GRPC_IM_SHARE_LIST, '/bilibili.im.interface.v1.ImInterface/ShareList');
    assert.equal(BILI_IM_GRPC_PRIMARY_BASE, 'https://app.bilibili.com');
    assert.equal(BILI_IM_GRPC_FALLBACK_BASE, 'https://grpc.biliapi.net');

    const devId = generateImDevId();
    assert.match(devId, /^[0-9A-F]{8}-[0-9A-F]{4}-4[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$/);

    const contentStr = '{"id":170001,"source":5,"title":"Test"}';
    const encoded = encodeImSendMsgReq({
      senderUid: 10086,
      receiverId: 20099,
      receiverType: 1,
      msgType: IM_MSG_TYPE_SHARE_V2,
      content: contentStr,
      timestampSec: 1734000000,
      devId: devId,
      newFaceVersion: 1
    });
    assert.ok(encoded !== null && encoded.byteLength > 20);
    let pos = 0;
    let foundMsgBytes: Uint8Array | null = null;
    let foundDevId = '';
    while (pos < encoded!.byteLength) {
      const tag = readVarint(encoded!, pos, encoded!.byteLength);
      assert.equal(tag.ok, true);
      pos = tag.nextPos;
      const fnum = Number(tag.val >> 3n);
      const wire = Number(tag.val & 7n);
      assert.equal(wire, 2);
      const sl = readLengthDelimited(encoded!, pos, encoded!.byteLength);
      assert.equal(sl.ok, true);
      if (fnum === 1) {
        foundMsgBytes = encoded!.subarray(sl.start, sl.end);
      } else if (fnum === 5) {
        foundDevId = decodeUtf8Pure(encoded!, sl.start, sl.end);
      }
      pos = sl.nextPos;
    }
    assert.equal(foundDevId, devId);
    assert.ok(foundMsgBytes !== null);
    const msgFields: Record<number, string> = {};
    let mp = 0;
    while (mp < foundMsgBytes!.byteLength) {
      const tag = readVarint(foundMsgBytes!, mp, foundMsgBytes!.byteLength);
      mp = tag.nextPos;
      const fnum = Number(tag.val >> 3n);
      const wire = Number(tag.val & 7n);
      if (wire === 0) {
        const v = readVarint(foundMsgBytes!, mp, foundMsgBytes!.byteLength);
        msgFields[fnum] = v.val.toString();
        mp = v.nextPos;
      } else {
        const sl = readLengthDelimited(foundMsgBytes!, mp, foundMsgBytes!.byteLength);
        msgFields[fnum] = decodeUtf8Pure(foundMsgBytes!, sl.start, sl.end);
        mp = sl.nextPos;
      }
    }
    assert.equal(msgFields[1], '10086');
    assert.equal(msgFields[2], '1');
    assert.equal(msgFields[3], '20099');
    assert.equal(msgFields[5], String(IM_MSG_TYPE_SHARE_V2));
    assert.equal(msgFields[6], contentStr);
    assert.equal(msgFields[8], '1734000000');
    assert.equal(msgFields[16], '1');

    // Reject invalid params
    assert.equal(encodeImSendMsgReq({
      senderUid: 0, receiverId: 20099, msgType: 7, content: '{}', timestampSec: 1, devId
    }), null);
    assert.equal(encodeImSendMsgReq({
      senderUid: 10086, receiverId: 20099, msgType: 7, content: '', timestampSec: 1, devId
    }), null);

    // Decode RspSendMsg with 64-bit msg_key (> Number.MAX_SAFE_INTEGER)
    const rspOut: number[] = [];
    appendVarintField(rspOut, 1, 7456789012345678901n);
    appendStringField(rspOut, 3, contentStr);
    appendVarintField(rspOut, 6, 987654321012345678n);
    const decodedRsp = decodeImSendMsgReply(new Uint8Array(rspOut));
    assert.equal(decodedRsp.msgKey, '7456789012345678901');
    assert.equal(decodedRsp.msgContent, contentStr);
    assert.equal(decodedRsp.seqno, '987654321012345678');

    // Encode ReqShareList & decode RspShareList
    const shareReq = encodeImShareListReq(12);
    assert.ok(shareReq.byteLength >= 2);
    const item1: number[] = [];
    appendVarintField(item1, 1, 424242n);
    appendStringField(item1, 2, 'FriendA');
    appendStringField(item1, 3, 'http://i0.hdslb.com/bfs/face/a.jpg');
    appendIntField(item1, 4, 0);
    const rspShareOut: number[] = [];
    appendBytesField(rspShareOut, 1, new Uint8Array(item1));
    const shareItems = decodeImShareListReply(new Uint8Array(rspShareOut));
    assert.equal(shareItems.length, 1);
    assert.equal(shareItems[0].talkerId, 424242);
    assert.equal(shareItems[0].talkerUname, 'FriendA');
    assert.equal(shareItems[0].talkerIcon, 'http://i0.hdslb.com/bfs/face/a.jpg');
  });

  it('builds canonical msg_type=7 video & bangumi card payloads with bvToAv fallback and clean thumb URL', () => {
    assert.equal(
      normalizeShareThumbUrl('http://i0.hdslb.com/bfs/archive/abc.jpg@640w_400h_1c.webp'),
      'https://i0.hdslb.com/bfs/archive/abc.jpg'
    );
    assert.equal(
      normalizeShareThumbUrl('//i1.hdslb.com/bfs/archive/def.png@480w.webp'),
      'https://i1.hdslb.com/bfs/archive/def.png'
    );

    const ugc = buildWhisperVideoCardContent({
      aid: 0,
      bvid: 'BV17x411w7KC',
      title: 'Test UGC Video',
      cover: 'http://i2.hdslb.com/bfs/archive/sample.jpg@640w.webp',
      ownerName: 'UPMaster',
      ownerMid: 88888,
      isBangumi: false,
      epId: 0
    });
    assert.equal(ugc.ok, true);
    assert.equal(ugc.cardId, 170001);
    assert.equal(ugc.source, IM_SHARE_SOURCE_VIDEO);
    const ugcObj = JSON.parse(ugc.contentJson) as Record<string, Object>;
    assert.equal(ugcObj['id'], 170001);
    assert.equal(ugcObj['source'], 5);
    assert.equal(ugcObj['bvid'], 'BV17x411w7KC');
    assert.equal(ugcObj['thumb'], 'https://i2.hdslb.com/bfs/archive/sample.jpg');
    assert.equal(ugcObj['author'], 'UPMaster');
    assert.equal(ugcObj['author_id'], '88888');
    assert.equal(ugcObj['url'], 'https://www.bilibili.com/video/BV17x411w7KC');

    const pgc = buildWhisperVideoCardContent({
      aid: 170001,
      bvid: 'BV17x411w7KC',
      title: 'Bangumi Ep 1',
      cover: 'https://i0.hdslb.com/bfs/bangumi/ep1.jpg@480w.webp',
      ownerName: '',
      ownerMid: 0,
      isBangumi: true,
      epId: 780019
    });
    assert.equal(pgc.ok, true);
    assert.equal(pgc.cardId, 780019);
    assert.equal(pgc.source, IM_SHARE_SOURCE_BANGUMI_EP);
    const pgcObj = JSON.parse(pgc.contentJson) as Record<string, Object>;
    assert.equal(pgcObj['id'], 780019);
    assert.equal(pgcObj['source'], 16);
    assert.equal(pgcObj['source_desc'], '番剧');
    assert.equal(pgcObj['url'], 'https://www.bilibili.com/bangumi/play/ep780019');

    const bad = buildWhisperVideoCardContent({
      aid: 0, bvid: '', title: '', cover: '', ownerName: '', ownerMid: 0, isBangumi: false, epId: 0
    });
    assert.equal(bad.ok, false);
    assert.ok(bad.errorMsg.length > 0);
  });

  it('filters system/official accounts out of share contacts and merges gRPC ShareList with human Web sessions', () => {
    const sysAcc = {
      talkerId: 844424930131966,
      sessionType: 1,
      uname: '社区中心',
      face: 'https://i0.hdslb.com/bfs/face/sys.jpg',
      lastMsg: '通知',
      lastTimeSec: 1000,
      unreadCount: 0,
      isSystemAccount: true
    };
    const helperAcc = {
      talkerId: 37090048,
      sessionType: 1,
      uname: 'UP主小助手',
      face: '',
      lastMsg: '通知',
      lastTimeSec: 999,
      unreadCount: 0,
      systemMsgType: 7
    };
    const selfAcc = {
      talkerId: 10001,
      sessionType: 1,
      uname: 'Me',
      face: '',
      lastMsg: '',
      lastTimeSec: 998,
      unreadCount: 0
    };
    const humanA = {
      talkerId: 20002,
      sessionType: 1,
      uname: 'cnctem',
      face: 'https://i0.hdslb.com/bfs/face/c.jpg@100w.webp',
      lastMsg: 'hi',
      lastTimeSec: 900,
      unreadCount: 0
    };
    const fanGroup = {
      talkerId: 30003,
      sessionType: 2,
      uname: '粉丝群',
      face: 'https://i0.hdslb.com/bfs/face/g.jpg@100w.webp',
      lastMsg: 'hello',
      lastTimeSec: 800,
      unreadCount: 0
    };
    assert.equal(isShareableWhisperSession(sysAcc, 10001), false);
    assert.equal(isShareableWhisperSession(helperAcc, 10001), false);
    assert.equal(isShareableWhisperSession(selfAcc, 10001), false);
    assert.equal(isShareableWhisperSession(humanA, 10001), true);
    assert.equal(isShareableWhisperSession(fanGroup, 10001), true);

    const merged = mergeWhisperShareContacts(
      [{ talkerId: 20002, talkerUname: 'cnctem', talkerIcon: '', officialType: 0 }],
      [sysAcc, helperAcc, selfAcc, humanA, fanGroup],
      10001,
      12
    );
    assert.equal(merged.length, 2);
    assert.equal(merged[0].talkerId, 20002);
    assert.equal(merged[0].face, humanA.face);
    assert.equal(merged[1].talkerId, 30003);
    assert.equal(merged[1].sessionType, 2);
  });

  it('maps Bilibili IM error codes and enforces whole-repo wiring contracts including dynamic inline error banner (#349)', () => {
    assert.equal(isImAuthFailureCode(-101, 2), true);
    assert.equal(isImAuthFailureCode(-663, 2), true);
    assert.equal(isImAuthFailureCode(0, 16), true);
    assert.equal(isImAuthFailureCode(21047, 2), false);
    assert.equal(isImBusinessRejectCode(21047), true);
    assert.equal(isImBusinessRejectCode(25003), true);
    assert.equal(isImBusinessRejectCode(21035), true);
    assert.equal(isImBusinessRejectCode(-502), false);
    assert.equal(formatImSendErrorMessage(21047), '对方主动回复或关注你前，最多发送 1 条消息');
    assert.equal(formatImSendErrorMessage(25003), '因对方隐私设置，暂无法发送私信');
    assert.equal(formatImSendErrorMessage(25005), '你已拉黑对方，请先移出黑名单后再发送');
    assert.equal(formatImSendErrorMessage(21026), '不能给自己发送私信');
    assert.equal(formatImSendErrorMessage(99999, '自定义中文提示'), '自定义中文提示');

    const msgApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliMessageApi.ets'), 'utf8');
    assert.equal(msgApiSrc.includes('sendImGrpcMessage'), true);
    assert.equal(msgApiSrc.includes('IM_MSG_TYPE_SHARE_V2'), true);
    assert.equal(msgApiSrc.includes("origin': 'https://message.bilibili.com'"), true);
    assert.equal(msgApiSrc.includes('signWbiParams(wbiRawQuery)'), true);
    assert.equal(msgApiSrc.includes("'msg[msg_type]': '7'"), false, 'Web send_msg must never be used for msg_type=7');

    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    assert.equal(playerSrc.includes('BiliUserApi.fetchWhisperShareContacts(12)'), true);
    assert.equal(playerSrc.includes('BiliUserApi.sendWhisperVideoCardDetailed('), true);
    assert.equal(playerSrc.includes('this.shareErrorMsg = dynErr;'), true, 'Dynamic repost errors must also surface inline inside bindSheet');

    const shareSheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerEpisodeShareSheets.ets'), 'utf8');
    assert.equal(shareSheetSrc.includes("id('player_share_send_whisper_btn')"), true);
    assert.equal(shareSheetSrc.includes("id('player_share_whisper_error_tip')"), true);
    assert.equal(shareSheetSrc.includes('Scroll()'), true);

    const chatSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/WhisperChatPage.ets'), 'utf8');
    assert.equal(chatSrc.includes('sendWhisperMessageDetailed('), true);
    assert.equal(chatSrc.includes('recallWhisperMessageDetailed('), true);
  });
});

// Suite 80: Collection / Series Video List Watch Progress & Cross-Playback-Surface Sync (#441)
describe('Suite 80: Collection / Series Video List Watch Progress & Cross-Playback-Surface Sync (#441)', () => {
  it('normalizes BV prefixes without altering Base58 case and evaluates completion thresholds safely across short and long videos', () => {
    assert.equal(normalizeWatchBvid('bv1AbCdEf123'), 'BV1AbCdEf123');
    assert.equal(normalizeWatchBvid('  BV1XyZ9988  '), 'BV1XyZ9988');
    assert.equal(normalizeWatchBvid(''), '');

    // Cloud -1 or explicit completed always resolves as completed
    assert.equal(isWatchProgressCompleted(-1, 300, false), true);
    assert.equal(isWatchProgressCompleted(0, 0, true), true);

    // Regular video (>= 30s): remaining <= 5s with >= 92% or ratio >= 98%
    assert.equal(isWatchProgressCompleted(178, 183, false), true);
    assert.equal(isWatchProgressCompleted(170, 183, false), false);
    assert.equal(isWatchProgressCompleted(3550, 3600, false), true);

    // Short video (< 30s): never misclassifies 6s/10s (60%) as completed
    assert.equal(isWatchProgressCompleted(6, 10, false), false);
    assert.equal(isWatchProgressCompleted(9.5, 10, false), true);
    assert.equal(isWatchProgressCompleted(0, 180, false), false);
  });

  it('builds consistent cover bar ratios, labels, and season header summaries', () => {
    const unwatched = resolveWatchProgressDisplay(0, 300, false);
    assert.deepEqual(unwatched, EMPTY_WATCH_PROGRESS_DISPLAY);
    assert.equal(formatWatchProgressPercentWidth(unwatched.barRatio), '0%');

    const tiny = resolveWatchProgressDisplay(2, 3600, false);
    assert.equal(tiny.hasProgress, true);
    assert.equal(tiny.completed, false);
    assert.ok(tiny.barRatio >= 0.06 && tiny.barRatio < 0.1);
    assert.equal(tiny.percent, 1);
    assert.equal(tiny.label, '已看 1%');
    assert.equal(formatWatchProgressPercentWidth(tiny.barRatio), '6%');

    const partial = resolveWatchProgressDisplay(150, 300, false);
    assert.equal(partial.hasProgress, true);
    assert.equal(partial.completed, false);
    assert.equal(partial.percent, 50);
    assert.equal(partial.label, '已看 50%');
    assert.equal(formatWatchProgressPercentWidth(partial.barRatio), '50%');

    const done = resolveWatchProgressDisplay(-1, 300, false);
    assert.equal(done.hasProgress, true);
    assert.equal(done.completed, true);
    assert.equal(done.barRatio, 1);
    assert.equal(done.percent, 100);
    assert.equal(done.label, '已看完');
    assert.equal(formatWatchProgressPercentWidth(done.barRatio), '100%');

    const sum = countWatchedDisplays([unwatched, partial, done]);
    assert.deepEqual(sum, { totalCount: 3, watchedCount: 2, completedCount: 1 });
    assert.equal(formatSeasonWatchedHeader(3, 7, 0, 0), '当前播放第 4 / 7 集');
    assert.equal(formatSeasonWatchedHeader(3, 7, 3, 1), '当前播放第 4 / 7 集 · 已看 3 集');
    assert.equal(formatSeasonWatchedHeader(6, 7, 7, 7), '当前播放第 7 / 7 集 · 全部已看完');
  });

  it('merges live, local, cloud, and embedded progress by freshness without regressing completed or multi-device state', () => {
    const cloudOnly = mergeWatchProgressRecords({
      durationSec: 200,
      cloud: { progressSec: 200, durationSec: 200, completed: true, updatedAtMs: 100000, source: 'cloud' }
    });
    assert.equal(cloudOnly.completed, true);
    assert.equal(cloudOnly.label, '已看完');

    const cloudNewer = mergeWatchProgressRecords({
      durationSec: 200,
      local: { progressSec: 40, durationSec: 200, completed: false, updatedAtMs: 100000, source: 'local' },
      cloud: { progressSec: 160, durationSec: 200, completed: false, updatedAtMs: 200000, source: 'cloud' }
    });
    assert.equal(cloudNewer.percent, 80);

    const sameSessionSkew = mergeWatchProgressRecords({
      durationSec: 843,
      local: { progressSec: 843, durationSec: 843, completed: true, updatedAtMs: 100000, source: 'local' },
      cloud: { progressSec: 4, durationSec: 843, completed: false, updatedAtMs: 130000, source: 'cloud' }
    });
    assert.equal(sameSessionSkew.completed, true);
    assert.equal(sameSessionSkew.label, '已看完');

    const localNewer = mergeWatchProgressRecords({
      durationSec: 200,
      local: { progressSec: 50, durationSec: 200, completed: false, updatedAtMs: 300000, source: 'local' },
      cloud: { progressSec: 200, durationSec: 200, completed: true, updatedAtMs: 200000, source: 'cloud' }
    });
    assert.equal(localNewer.completed, false);
    assert.equal(localNewer.percent, 25);

    const legacyVsCloud = mergeWatchProgressRecords({
      durationSec: 200,
      local: { progressSec: 30, durationSec: 200, completed: false, updatedAtMs: 0, source: 'local' },
      cloud: { progressSec: 120, durationSec: 200, completed: false, updatedAtMs: 150000, source: 'cloud' }
    });
    assert.equal(legacyVsCloud.percent, 60);

    const liveFresh = mergeWatchProgressRecords({
      durationSec: 200,
      live: { progressSec: 90, durationSec: 200, completed: false, updatedAtMs: 400000, source: 'live' },
      local: { progressSec: 40, durationSec: 200, completed: false, updatedAtMs: 350000, source: 'local' }
    });
    assert.equal(liveFresh.percent, 45);

    const liveBufferingZero = mergeWatchProgressRecords({
      durationSec: 200,
      live: { progressSec: 0, durationSec: 200, completed: false, updatedAtMs: 400000, source: 'live' },
      cloud: { progressSec: 200, durationSec: 200, completed: true, updatedAtMs: 200000, source: 'cloud' }
    });
    assert.equal(liveBufferingZero.completed, true);
  });

  it('isolates WatchProgressMemoryIndex by account identity, guards strict multi-P cid, and supports early-stop sync', () => {
    const idx = new WatchProgressMemoryIndex(120);
    assert.equal(idx.shouldSyncCloud('u1', ['BV1aA', 'BV1bB'], 1000, 120000), true);

    const changed1 = idx.ingestCloudItems('u1', [
      { bvid: 'bv1aA', cid: 101, progressSec: 90, durationSec: 180, viewAtSec: 2000 },
      { bvid: 'BV1bB', cid: 201, progressSec: -1, durationSec: 240, completed: true, viewAtSec: 1800 }
    ]);
    assert.equal(changed1, true);
    assert.equal(idx.hasAllTargets('u1', ['BV1aA', 'BV1bB']), true);
    idx.markCloudSyncDone('u1', 5000);
    assert.equal(idx.shouldSyncCloud('u1', ['BV1aA', 'BV1bB'], 60000, 120000), false);
    assert.equal(idx.shouldSyncCloud('u1', ['BV1aA', 'BV1cC'], 130000, 120000), true);

    const olderChanged = idx.ingestCloudItems('u1', [
      { bvid: 'BV1aA', cid: 101, progressSec: 10, durationSec: 180, viewAtSec: 1000 }
    ]);
    assert.equal(olderChanged, false);
    assert.equal(idx.lookupCloud('u1', 'BV1aA', 101)?.progressSec, 90);

    assert.equal(idx.lookupCloud('u1', 'BV1aA', 102, 0, true), null);
    assert.equal(idx.lookupCloud('u1', 'BV1aA', 102, 0, false)?.progressSec, 90);

    idx.updateLive('u1', 'BV1aA', 101, 120, 180, false, 6000);
    assert.equal(idx.lookupLive('u1', 'BV1aA', 101)?.progressSec, 120);
    idx.updateLive('u1', 'BV1bB', 201, 30, 240, false, 7000);
    assert.equal(idx.lookupLive('u1', 'BV1aA', 101), null);
    assert.equal(idx.lookupLive('u1', 'BV1bB', 201)?.progressSec, 30);

    assert.equal(idx.removeEntry('u1', 'BV1bB'), true);
    assert.equal(idx.lookupCloud('u1', 'BV1bB', 201), null);
    assert.equal(idx.lookupLive('u1', 'BV1bB', 201), null);

    assert.equal(idx.lookupCloud('u2', 'BV1aA', 101), null);
    assert.equal(idx.size(), 0);
  });

  it('enforces whole-repo watch-progress wiring across player, Story, InAppPip, AudioPlayer, WatchLater, UP space, and cross-ticket fusion (#441 × #349 × #354)', () => {
    const keysSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/StorageKeys.ets'), 'utf8');
    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    const httpSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/net/BiliHttp.ets'), 'utf8');
    const favApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliFavoriteApi.ets'), 'utf8');
    const barSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/WatchProgressBar.ets'), 'utf8');
    const epSheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerEpisodeShareSheets.ets'), 'utf8');
    const introSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerIntroTab.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const cardSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/home/VideoCardView.ets'), 'utf8');
    const upSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/up/UpSpacePage.ets'), 'utf8');
    const favDetailSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/FavDetailPage.ets'), 'utf8');
    const wlSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/WatchLaterPage.ets'), 'utf8');
    const histSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/HistoryPage.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const pipSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/InAppPip.ets'), 'utf8');
    const audioSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/player/AudioPlayerManager.ets'), 'utf8');

    assert.equal(keysSrc.includes("WATCH_PROGRESS_REV: string = 'watchProgressRev'"), true);
    assert.equal(prefsSrc.includes('static loadProgressRecord('), true);
    assert.equal(prefsSrc.includes('static deleteProgressEntry('), true);
    assert.equal(prefsSrc.includes('static clearProgressMap('), true);
    assert.equal(prefsSrc.includes('PrefsStore.bumpWatchProgressRev()'), true);
    // Cross-ticket BiliHttp fusion (#354 + #441)
    assert.equal(httpSrc.includes('sharedWatchProgressIndex.clearAll()'), true);
    assert.equal(httpSrc.includes('extractRedirectUrlFromHtml(htmlBody, curUrl)'), true);
    assert.equal(favApiSrc.includes('sharedWatchProgressIndex.ingestCloudItems('), true);
    // Zero stray dead wlProgressIngest in fetchBangumiFollowsPage
    const wlDeclMatches = favApiSrc.match(/const wlProgressIngest:/g) ?? [];
    assert.equal(wlDeclMatches.length, 1, 'wlProgressIngest must only exist inside fetchWatchLaterWithCount');

    assert.equal(barSrc.includes('export struct CoverWatchProgressOverlay'), true);
    assert.equal(barSrc.includes('export struct WatchProgressInlineTag'), true);
    assert.equal(barSrc.includes('StorageKeys.WATCH_PROGRESS_REV'), true);

    assert.equal(epSheetSrc.includes('CoverWatchProgressOverlay('), true);
    assert.equal(epSheetSrc.includes('WatchProgressInlineTag('), true);
    assert.equal(epSheetSrc.includes("'player_episode_sheet_progress_summary'"), true);
    assert.equal(epSheetSrc.includes("'player_episode_progress_bar_'"), true);
    assert.equal(epSheetSrc.includes("'player_episode_progress_tag_'"), true);

    assert.equal(introSrc.includes('CoverWatchProgressOverlay('), true);
    assert.equal(introSrc.includes('WatchProgressInlineTag('), true);
    assert.equal(introSrc.includes("'player_intro_season_prog_'"), true);

    assert.equal(playerSrc.includes('this.recordCompletedProgressNow()'), true);
    assert.equal(playerSrc.includes('WatchProgressSync.ensureCloudSyncedForEpisodes('), true);
    assert.equal(playerSrc.includes('WatchProgressSync.updateLiveProgress('), true);
    assert.equal(playerSrc.includes('WatchProgressSync.ingestSingleCloudProgress('), true);
    assert.equal(playerSrc.includes('WatchProgressSync.clearLiveProgress()'), true);

    assert.equal(cardSrc.includes('@Prop showWatchProgress: boolean = false'), true);
    assert.equal(cardSrc.includes("params['showWatchProgress']"), true);
    assert.equal(cardSrc.includes('CoverWatchProgressOverlay('), true);
    assert.equal(upSrc.includes('showWatchProgress: attachPlaylist'), true);
    assert.equal(upSrc.includes('WatchProgressSync.ensureCloudSyncedForCards('), true);
    assert.equal(favDetailSrc.includes('showWatchProgress: this.isSubscribedSeason()'), true);
    assert.equal(favDetailSrc.includes('WatchProgressSync.ensureCloudSyncedForCards('), true);
    assert.equal(wlSrc.includes('showWatchProgress: true'), true);
    assert.equal(histSrc.includes('WatchProgressSync.onHistoryItemDeleted('), true);
    assert.equal(histSrc.includes('WatchProgressSync.onHistoryCleared()'), true);
    assert.equal(storySrc.includes('WatchProgressSync.recordLocalProgress('), true);
    assert.equal(storySrc.includes('this.handedOffToDetailItemId'), true);

    // Cross-playback-surface unification (InAppPip & AudioPlayerManager)
    assert.equal(pipSrc.includes('this.recordCompletedProgress(this.payload)'), true);
    assert.equal(pipSrc.includes('WatchProgressSync.recordLocalProgress('), true);
    assert.equal(audioSrc.includes('WatchProgressSync.recordLocalProgress('), true);
    assert.equal(audioSrc.includes('BiliVideoApi.reportHeartbeat(finishedTrack.bvid, finishedTrack.cid, -1, doneDurSec)'), true);
  });
});

// ============================================================================
// Suite 81: Live Chat Row Alignment & Unified LiveChatMessageContent Fusion (#390 x #391)
// ============================================================================
describe('Suite 81: Live Chat Row Alignment & Unified LiveChatMessageContent Fusion (#390 x #391)', () => {
  it('computes strictly aligned live chat row metrics across font sizes (11-18) and split modes', () => {
    for (const rawFs of [9, 11, 12, 13, 14, 15, 16, 18, 24, Number.NaN]) {
      for (const compact of [false, true]) {
        const m = resolveLiveChatRowMetrics(rawFs, compact);
        assert.ok(m.contentFontSize >= 11 && m.contentFontSize <= 18);
        assert.ok(m.lineHeight >= m.contentFontSize + 5);
        assert.ok(m.medalHeight >= 14 && m.medalHeight <= m.lineHeight - 2,
          `medalHeight(${m.medalHeight}) must stay inside first lineHeight(${m.lineHeight})`);
        assert.ok(m.medalFontSize >= 9 && m.medalFontSize <= 11.5);
        assert.equal(m.rowGap, compact ? 5 : 6);
        assert.equal(m.rowPadH, compact ? 8 : 10);
      }
    }
    assert.equal(resolveLiveChatRowMetrics(13, false).contentFontSize, 13);
    assert.equal(resolveLiveChatRowMetrics(13, false).lineHeight, 19);
    assert.equal(resolveLiveChatRowMetrics(18, false).contentFontSize, 18);
    assert.equal(resolveLiveChatRowMetrics(11, true).contentFontSize, 11);
  });

  it('formats medal badge and sender prefix cleanly with fallback guards', () => {
    assert.equal(formatLiveMedalBadge('舰长牌', 21), '舰长牌 21');
    assert.equal(formatLiveMedalBadge('  测试牌 ', 5.8), '测试牌 5');
    assert.equal(formatLiveMedalBadge('', 10), '');
    assert.equal(formatLiveMedalBadge('   ', 10), '');
    assert.equal(formatLiveMedalBadge('测试牌', 0), '');
    assert.equal(formatLiveMedalBadge('测试牌', -3), '');

    assert.equal(formatLiveSenderPrefix('观众A'), '观众A：');
    assert.equal(formatLiveSenderPrefix('  小明  '), '小明：');
    assert.equal(formatLiveSenderPrefix(''), '观众：');
    assert.equal(formatLiveSenderPrefix('   '), '观众：');
  });

  it('locks down unified #390 x #391 alignment across PlayerLiveView, LiveChatMessageContent, RichEmoteText & brother SubReplyPreviewCard', () => {
    const viewSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerLiveView.ets'), 'utf8');
    const contentSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LiveChatMessageContent.ets'), 'utf8');
    const richSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/RichEmoteText.ets'), 'utf8');
    const subPreviewSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/SubReplyPreviewCard.ets'), 'utf8');

    // No standalone misaligned nickname sibling in PlayerLiveView
    assert.equal(viewSrc.includes("Text(row.dm.uname + '：')"), false,
      'PlayerLiveView must NOT render standalone nickname Text sibling outside LiveChatMessageContent');
    assert.equal(viewSrc.includes('resolveLiveChatRowMetrics('), true);
    assert.equal(viewSrc.includes('formatLiveMedalBadge('), true);
    assert.equal(viewSrc.includes('formatLiveSenderPrefix('), true);
    assert.equal(viewSrc.includes("String(this.liveChatMetrics().lineHeight) + 'fp'"), true,
      'Medal slot must use fp-unit lineHeight to track system font scale identically to first text line');
    assert.equal(viewSrc.includes("String(this.liveChatMetrics().medalHeight) + 'fp'"), true);
    assert.equal(viewSrc.includes('senderPrefix: formatLiveSenderPrefix(row.dm.uname)'), true);
    assert.equal(viewSrc.includes('lineHeightVal: this.liveChatMetrics().lineHeight'), true);

    // Unified LiveChatMessageContent merges senderPrefix + content with halfLeading(true) & capped inline emote height
    assert.equal(contentSrc.includes('@Prop senderPrefix: string'), true);
    assert.equal(contentSrc.includes('@Prop lineHeightVal: number'), true);
    assert.equal(contentSrc.includes('Span(this.senderPrefix)'), true);
    assert.equal(contentSrc.includes('.halfLeading(true)'), true);
    assert.equal(contentSrc.includes('.fontSize(this.fontSizeVal)'), true);
    assert.equal(contentSrc.includes('Math.min(this.effectiveLineHeight()'), true);

    // RichEmoteText supports prefixStrongBold, halfLeadingVal & outer fontSize for accurate first-line strut
    assert.equal(richSrc.includes('@Prop prefixStrongBold: boolean'), true);
    assert.equal(richSrc.includes('@Prop halfLeadingVal: boolean'), true);
    assert.equal(richSrc.includes('.halfLeading(this.halfLeadingVal)'), true);
    assert.equal(richSrc.includes('.fontSize(this.fontSizeVal)\n    .lineHeight(this.lineHeightVal)') ||
      richSrc.includes('.fontSize(this.fontSizeVal)\r\n    .lineHeight(this.lineHeightVal)'), true);

    // Brother surface SubReplyPreviewCard shares fp badge slot + halfLeadingVal: true
    assert.equal(subPreviewSrc.includes("String(this.compact ? 16.5 : 17.5) + 'fp'"), true);
    assert.equal(subPreviewSrc.includes('halfLeadingVal: true'), true);
  });
});

// ============================================================================
// Suite 82: Live Room Emoticon Protocol, Collection/Upower Stickers & Send/Receive Pipeline (#391)
// ============================================================================
describe('Suite 82: Live Room Emoticon Protocol, Collection/Upower Stickers & Send/Receive Pipeline (#391)', () => {
  it('parses GetEmoticons packages across inline (pkg_type=3), official, room, and collection/upower packs with lock metadata', () => {
    const raw = {
      code: 0,
      data: {
        data: [
          {
            pkg_id: 100,
            pkg_name: '通用小表情',
            pkg_type: 3,
            pkg_perm: 1,
            current_cover: '//i0.hdslb.com/bfs/live/cover_inline.png',
            emoticons: [
              {
                emoticon_id: 278,
                emoticon_unique: 'emoji_278',
                emoji: '[热]',
                descript: '[热]',
                url: 'http://i0.hdslb.com/bfs/live/hot.png',
                width: 20,
                height: 20,
                perm: 1,
                is_dynamic: 0,
                in_player_area: 1,
                bulge_display: 0,
                unlock_show_text: ''
              }
            ]
          },
          {
            pkg_id: 1,
            pkg_name: '通用表情',
            pkg_type: 1,
            pkg_perm: 1,
            current_cover: 'http://i0.hdslb.com/bfs/live/official_cover.png',
            emoticons: [
              {
                emoticon_id: 331,
                emoticon_unique: 'official_331',
                emoji: '啊',
                url: 'http://i0.hdslb.com/bfs/live/official_331.png',
                width: 200,
                height: 60,
                perm: 1,
                is_dynamic: 1,
                in_player_area: 1,
                bulge_display: 0
              }
            ]
          },
          {
            pkg_id: 888,
            pkg_name: '星绘收藏集',
            pkg_type: 5,
            pkg_perm: 1,
            current_cover: 'https://i0.hdslb.com/bfs/garb/coll_cover.png',
            emoticons: [
              {
                emoticon_id: 901,
                emoticon_unique: 'upower_[星绘·沐春灼华 应援装扮_腹黑]',
                emoji: '[星绘·沐春灼华 应援装扮_腹黑]',
                url: 'https://i0.hdslb.com/bfs/garb/coll_1.png',
                width: 20,
                height: 20,
                perm: 1,
                is_dynamic: 0,
                in_player_area: 1,
                bulge_display: 1
              }
            ]
          },
          {
            pkg_id: 999,
            pkg_name: '房间专属',
            pkg_type: 2,
            pkg_perm: 0,
            top_show: { top_right: { text: '粉丝牌达到6级解锁' } },
            emoticons: [
              {
                emoticon_id: 501,
                emoticon_unique: 'room_12345_501',
                emoji: '贴贴',
                url: 'http://i0.hdslb.com/bfs/live/room_501.png',
                width: 162,
                height: 162,
                perm: 0,
                unlock_show_text: '需粉丝牌6级解锁'
              }
            ]
          }
        ]
      }
    };

    const pkgs = parseGetEmoticonsPayload(raw as unknown as Record<string, Object>);
    assert.equal(pkgs.length, 4);
    assert.equal(isLiveInlineEmotePkg(pkgs[0].pkgType), true);
    assert.equal(pkgs[0].currentCover, 'https://i0.hdslb.com/bfs/live/cover_inline.png');
    assert.equal(pkgs[0].emoticons[0].url, 'https://i0.hdslb.com/bfs/live/hot.png');

    assert.equal(isLiveInlineEmotePkg(pkgs[1].pkgType), false);
    assert.equal(isLiveEmoteWideBanner(pkgs[1].emoticons[0]), true);

    assert.equal(isLiveInlineEmotePkg(pkgs[2].pkgType), false);
    assert.equal(isLiveEmoteWideBanner(pkgs[2].emoticons[0]), false);
    assert.equal(pkgs[2].emoticons[0].emoticonUnique, 'upower_[星绘·沐春灼华 应援装扮_腹黑]');
    assert.equal(isLiveEmoteLocked(pkgs[2].emoticons[0], pkgs[2]), false);

    assert.equal(isLiveEmoteLocked(pkgs[3].emoticons[0], pkgs[3]), true);
    assert.equal(resolveLiveEmoteLockHint(pkgs[3].emoticons[0], pkgs[3]), '需粉丝牌6级解锁');
    assert.equal(normalizeLiveEmoteUrl('  http://i0.hdslb.com/a.png '), 'https://i0.hdslb.com/a.png');
  });

  it('builds distinct /msg/send form payloads for inline text (dm_type=0) vs sticker/collection emotes (dm_type=1) and parses soft rejections', () => {
    const textForm = buildLiveSendDanmakuForm({
      roomId: 21452505,
      msg: '太强了[热]',
      color: 16777215,
      mode: 1,
      csrf: 'tok123',
      rndSec: 1700000000,
      dmType: 0
    });
    assert.equal(textForm['dm_type'], '0');
    assert.equal(textForm['msg'], '太强了[热]');
    assert.equal(textForm['emoticonOptions'], undefined);
    assert.equal(textForm['reply_mid'], '0');

    const stickerForm = buildLiveSendDanmakuForm({
      roomId: 21452505,
      msg: 'upower_[星绘·沐春灼华 应援装扮_腹黑]',
      color: 16777215,
      mode: 5,
      csrf: 'tok123',
      rndSec: 1700000001,
      dmType: 1
    });
    assert.equal(stickerForm['dm_type'], '1');
    assert.equal(stickerForm['msg'], 'upower_[星绘·沐春灼华 应援装扮_腹黑]');
    assert.equal(stickerForm['emoticonOptions'], '[object Object]');
    assert.equal(stickerForm['mode'], '5');
    assert.equal(stickerForm['reply_mid'], undefined);

    const okRes = parseLiveSendResponse(true, 0, '0', {
      code: 0,
      msg: '',
      message: '0',
      data: {
        mode_info: {
          extra: JSON.stringify({
            id_str: 'abc123456789',
            dm_type: 0,
            emots: {
              '[热]': {
                emoji: '[热]',
                emoticon_unique: 'emoji_278',
                url: 'http://i0.hdslb.com/bfs/live/hot.png',
                width: 20,
                height: 20
              }
            }
          })
        }
      }
    } as unknown as Record<string, Object>);
    assert.equal(okRes.ok, true);
    assert.equal(okRes.idStr, 'abc123456789');
    assert.equal(okRes.inlineEmotes?.['[热]']?.url, 'https://i0.hdslb.com/bfs/live/hot.png');

    const softF = parseLiveSendResponse(true, 0, '', { code: 0, msg: 'f', message: 'f' } as unknown as Record<string, Object>);
    assert.equal(softF.ok, false);
    assert.ok(softF.errorMsg.includes('审核'));

    const softK = parseLiveSendResponse(true, 0, '', { code: 0, msg: 'k', message: 'k' } as unknown as Record<string, Object>);
    assert.equal(softK.ok, false);
    assert.ok(softK.errorMsg.includes('屏蔽词'));

    const softRate = parseLiveSendResponse(true, 0, '', { code: 0, msg: 'msg in 1s' } as unknown as Record<string, Object>);
    assert.equal(softRate.ok, false);
    assert.ok(softRate.errorMsg.includes('频率'));
    assert.ok(mapLiveSendRejectReason('', -101).includes('登录'));
  });

  it('parses WS DANMU_MSG info[0][13] stickers, info[0][15].extra.emots, and gethistory emoticon/emots payloads', () => {
    const wsStickerMeta: unknown[] = new Array(16).fill(0);
    wsStickerMeta[12] = 1;
    wsStickerMeta[13] = {
      url: 'http://i0.hdslb.com/bfs/garb/coll_1.png',
      emoticon_unique: 'upower_[星绘·沐春灼华 应援装扮_腹黑]',
      width: 20,
      height: 20,
      in_player_area: 1,
      bulge_display: 1,
      is_dynamic: 0
    };
    wsStickerMeta[15] = {
      extra: JSON.stringify({
        dm_type: 1,
        id_str: 'dm_upower_001',
        emoticon_unique: 'upower_[星绘·沐春灼华 应援装扮_腹黑]'
      }),
      user: {
        uid: 9527,
        base: { name: '星绘粉丝' },
        medal: { name: '星绘', level: 12 }
      }
    };
    const parsedSticker = parseLiveWsDanmakuPayload([wsStickerMeta, '[星绘·沐春灼华 应援装扮_腹黑]', [0, ''], []] as unknown as Object[]);
    assert.equal(parsedSticker.dmType, 1);
    assert.equal(parsedSticker.idStr, 'dm_upower_001');
    assert.equal(parsedSticker.sticker?.url, 'https://i0.hdslb.com/bfs/garb/coll_1.png');
    assert.equal(parsedSticker.sticker?.emoticonUnique, 'upower_[星绘·沐春灼华 应援装扮_腹黑]');
    assert.equal(parsedSticker.fallbackUid, 9527);
    assert.equal(parsedSticker.fallbackUname, '星绘粉丝');
    assert.equal(parsedSticker.fallbackMedalName, '星绘');

    const wsInlineMeta: unknown[] = new Array(16).fill(0);
    wsInlineMeta[12] = 0;
    wsInlineMeta[13] = '{}';
    wsInlineMeta[15] = {
      extra: JSON.stringify({
        dm_type: 0,
        id_str: 'dm_inline_002',
        emots: {
          '[热]': {
            emoji: '[热]',
            descript: '[热]',
            emoticon_unique: 'emoji_278',
            url: 'http://i0.hdslb.com/bfs/live/hot.png',
            width: 20,
            height: 20
          }
        }
      })
    };
    const parsedInline = parseLiveWsDanmakuPayload([wsInlineMeta, '好家伙[热]', [1001, '观众A'], []] as unknown as Object[]);
    assert.equal(parsedInline.dmType, 0);
    assert.equal(parsedInline.sticker, undefined);
    assert.equal(parsedInline.inlineEmotes?.['[热]']?.url, 'https://i0.hdslb.com/bfs/live/hot.png');

    const histSticker = parseLiveHistoryEmotePayload({
      text: '牛哇',
      dm_type: 1,
      id_str: 'hist_001',
      emoticon: {
        emoticon_unique: 'room_123_45',
        text: '牛哇',
        url: 'http://i0.hdslb.com/bfs/live/room_45.png',
        width: 162,
        height: 162,
        in_player_area: 1
      },
      emots: null
    } as unknown as Record<string, Object>);
    assert.equal(histSticker.dmType, 1);
    assert.equal(histSticker.idStr, 'hist_001');
    assert.equal(histSticker.sticker?.url, 'https://i0.hdslb.com/bfs/live/room_45.png');

    const histInline = parseLiveHistoryEmotePayload({
      text: '冲冲冲[赞]',
      dm_type: 0,
      id_str: 'hist_002',
      emoticon: { url: '', emoticon_unique: '' },
      emots: {
        '[赞]': {
          emoji: '[赞]',
          url: '//i0.hdslb.com/bfs/live/zan.png',
          width: 20,
          height: 20
        }
      }
    } as unknown as Record<string, Object>);
    assert.equal(histInline.dmType, 0);
    assert.equal(histInline.sticker, undefined);
    assert.equal(histInline.inlineEmotes?.['[赞]']?.url, 'https://i0.hdslb.com/bfs/live/zan.png');
  });

  it('computes accurate display sizes for upower 20x20 quirk, official wide banners, and room stickers, plus live tokenization & self-echo dedupe', () => {
    const upowerSize = computeLiveStickerDisplaySize({
      url: 'https://i0.hdslb.com/bfs/garb/coll_1.png',
      emoticonUnique: 'upower_[星绘·沐春灼华 应援装扮_腹黑]',
      emoji: '[星绘·沐春灼华 应援装扮_腹黑]',
      width: 20,
      height: 20,
      isDynamic: false,
      inPlayerArea: 1,
      bulgeDisplay: 1
    }, 13);
    assert.ok(upowerSize.widthVp >= 48 && upowerSize.widthVp <= 60, `upower widthVp=${upowerSize.widthVp}`);
    assert.ok(upowerSize.heightVp >= 48 && upowerSize.heightVp <= 60, `upower heightVp=${upowerSize.heightVp}`);

    const officialSize = computeLiveStickerDisplaySize({
      url: 'https://i0.hdslb.com/bfs/live/official_331.png',
      emoticonUnique: 'official_331',
      emoji: '啊',
      width: 200,
      height: 60,
      isDynamic: true,
      inPlayerArea: 1,
      bulgeDisplay: 0
    }, 13);
    assert.ok(officialSize.widthVp > officialSize.heightVp * 2.5);
    assert.ok(officialSize.heightVp >= 26);

    const ovUpower = computeLiveOverlayStickerSize('upower_[测试收藏集_开心]', 20, 20, 15);
    assert.ok(ovUpower.widthVp >= 30 && ovUpower.heightVp >= 30);

    const longTok = '[超级无敌长名字联动数字收藏集专属典藏限定系列装扮_非常非常开心笑哭了表情]';
    const segs = tokenizeLiveDanmakuText(
      '哈哈[热]' + longTok + '[未知代号]',
      {
        '[热]': { url: 'https://live/hot.png', emoticonUnique: 'emoji_278', emoji: '[热]', width: 20, height: 20, isDynamic: false, inPlayerArea: 1, bulgeDisplay: 0 },
        [longTok]: { url: 'https://garb/long.png', emoticonUnique: 'upower_long', emoji: longTok, width: 20, height: 20, isDynamic: false, inPlayerArea: 1, bulgeDisplay: 0 }
      },
      { '[热]': 'https://room/hot_override.png' },
      () => ''
    );
    assert.equal(segs.length, 4);
    assert.equal(segs[0].isEmote, false);
    assert.equal(segs[0].text, '哈哈');
    assert.equal(segs[1].isEmote, true);
    assert.equal(segs[1].url, 'https://live/hot.png');
    assert.equal(segs[2].isEmote, true);
    assert.equal(segs[2].url, 'https://garb/long.png');
    assert.equal(segs[3].isEmote, false);
    assert.equal(segs[3].text, '[未知代号]');

    const urlMap = extractInlineEmoteUrlMap('来[赞]', undefined, { '[赞]': 'https://live/zan.png' });
    assert.equal(urlMap?.['[赞]'], 'https://live/zan.png');

    const recentMark = {
      text: '[星绘·沐春灼华 应援装扮_腹黑]',
      emoticonUnique: 'upower_[星绘·沐春灼华 应援装扮_腹黑]',
      idStr: 'id_987654321',
      sentAtMs: 10000
    };
    const wsEcho = {
      id: 'ldm_id_987654321',
      uname: '我的昵称',
      uid: 42,
      content: '[星绘·沐春灼华 应援装扮_腹黑]',
      colorHex: '#FFFFFF',
      medalName: '粉丝牌',
      medalLevel: 10,
      timeSec: 10,
      isSelf: true,
      dmType: 1,
      sticker: {
        url: 'https://i0.hdslb.com/bfs/garb/coll_1.png',
        emoticonUnique: 'upower_[星绘·沐春灼华 应援装扮_腹黑]',
        emoji: '[星绘·沐春灼华 应援装扮_腹黑]',
        width: 20,
        height: 20,
        isDynamic: false,
        inPlayerArea: 1,
        bulgeDisplay: 1
      }
    };
    assert.equal(isLiveSelfEchoMatch(wsEcho, recentMark, 11200, 42), true);
    assert.equal(isLiveSelfEchoMatch(wsEcho, recentMark, 11200, 999), false);
    assert.equal(isLiveSelfEchoMatch(wsEcho, recentMark, 17000, 42), false);

    const optimistic = {
      id: 'self_live_id_987654321',
      uname: '我',
      uid: 42,
      content: '[星绘·沐春灼华 应援装扮_腹黑]',
      colorHex: '#FFFFFF',
      medalName: '',
      medalLevel: 0,
      timeSec: 10,
      isSelf: true,
      dmType: 1,
      sticker: wsEcho.sticker
    };
    const merged = mergeLiveDanmakusWithSelfDedup([optimistic], [wsEcho], 180);
    assert.equal(merged.length, 1, 'WS echo must upgrade optimistic self sticker in place without duplicating');
    assert.equal(merged[0].id, 'ldm_id_987654321');
    assert.equal(merged[0].medalName, '粉丝牌');
  });

  it('locks down #391 live emote wiring across LiveEmoteApi, LiveWsClient, BiliUserApi, BiliEmoteApi, DanmakuOverlay, LivePlayerPage, PlayerLiveView & PlayerDanmakuSheets', () => {
    const protocolSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/live/LiveEmoteProtocol.ets'), 'utf8');
    const apiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/live/LiveEmoteApi.ets'), 'utf8');
    const wsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/live/LiveWsClient.ets'), 'utf8');
    const userApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliUserApi.ets'), 'utf8');
    const emoteApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliEmoteApi.ets'), 'utf8');
    const overlaySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/danmaku/DanmakuOverlay.ets'), 'utf8');
    const livePageSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');
    const liveViewSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerLiveView.ets'), 'utf8');
    const dmSheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerDanmakuSheets.ets'), 'utf8');
    const pickerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LiveEmotePickerBar.ets'), 'utf8');
    const contentSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LiveChatMessageContent.ets'), 'utf8');

    assert.equal(apiSrc.includes('/xlive/web-ucenter/v2/emoticon/GetEmoticons'), true);
    assert.equal(apiSrc.includes('/msg/send'), true);
    assert.equal(wsSrc.includes('parseLiveWsDanmakuPayload('), true);
    assert.equal(userApiSrc.includes('parseLiveHistoryEmotePayload('), true);
    assert.equal(userApiSrc.includes('LiveEmoteApi.sendLiveDanmakuDetailed('), true);
    assert.equal(emoteApiSrc.includes('loadedAuthKey'), true, 'BiliEmoteApi must refresh user collection packs after login');
    assert.equal(emoteApiSrc.includes('parsePackagesFromRes(pair[0], parsed, 80)'), true);
    assert.equal(overlaySrc.includes('drawImage('), true);
    assert.equal(overlaySrc.includes('computeLiveOverlayStickerSize('), true);
    assert.equal(overlaySrc.includes('this.clearEmoteCache(true)'), true);
    assert.equal(liveViewSrc.includes('LiveEmotePickerBar('), true);
    assert.equal(/\bEmotePickerBar\(/.test(liveViewSrc), false, 'Live chat must NOT reuse reply-only EmotePickerBar');
    assert.equal(liveViewSrc.includes('LiveChatMessageContent('), true);
    assert.equal(liveViewSrc.includes(".id('live_chat_emote_btn')"), true);
    assert.equal(dmSheetSrc.includes('LiveEmotePickerBar('), true);
    assert.equal(dmSheetSrc.includes(".id('live_fs_compose_emote_btn')"), true);
    assert.equal(livePageSrc.includes('sendLiveStickerNow('), true);
    assert.equal(livePageSrc.includes('@State private liveRealRoomId: number = 0;'), true);
    assert.equal(pickerSrc.includes(".id('live_emote_picker')"), true);
    assert.equal(pickerSrc.includes('aboutToDisappear(): void'), true);
    assert.equal(contentSrc.includes('computeLiveStickerDisplaySize('), true);

    const emojiRe = /[\u2600-\u27BF]|[\uD800-\uDBFF][\uDC00-\uDFFF]/;
    for (const [name, src] of [
      ['LiveEmoteProtocol', protocolSrc],
      ['LiveEmoteApi', apiSrc],
      ['LiveEmotePickerBar', pickerSrc],
      ['LiveChatMessageContent', contentSrc],
      ['LiveWsClient', wsSrc],
      ['LivePlayerPage', livePageSrc],
      ['PlayerLiveView', liveViewSrc],
      ['PlayerDanmakuSheets', dmSheetSrc]
    ] as const) {
      assert.equal(emojiRe.test(src), false, `${name} must not contain literal emoji`);
    }
  });
});

// ============================================================================
// Suite 83: Whisper Video Playback, Multi-Video Push, Clickable Links & #349 Coexistence (#395)
// ============================================================================
describe('Suite 83: Whisper Video Playback, Multi-Video Push, Clickable Links & #349 Coexistence (#395)', () => {
  it('parses msg_type=7 share cards across video, guochuang, bangumi ep/ss, live (source=4 & legacy source=14), article & lowercase bv1', () => {
    const avOnly = parseWhisperMessageContent(7, JSON.stringify({
      author: 'UP-A',
      headline: '',
      id: 246551172,
      source: 5,
      thumb: 'http://i2.hdslb.com/bfs/archive/test.jpg',
      title: 'Test Video Share'
    }));
    assert.ok(avOnly.card);
    assert.equal(avOnly.card.kind, 'share');
    assert.equal(avOnly.card.badge, '视频分享');
    assert.equal(avOnly.card.bvid, avToBv(246551172));
    assert.equal(avOnly.card.aid, 246551172);
    assert.equal(avOnly.card.cover.startsWith('https://i2.hdslb.com/'), true);
    assert.equal(avOnly.card.url, 'https://www.bilibili.com/video/' + avToBv(246551172));
    assert.equal(avOnly.card.invalid, undefined);

    const guochuang = parseWhisperMessageContent(7, JSON.stringify({
      id: 740817783,
      source: 9,
      title: 'Guochuang Episode',
      thumb: 'https://i0.hdslb.com/bfs/archive/gc.jpg'
    }));
    assert.ok(guochuang.card);
    assert.equal(guochuang.card.badge, '国创分享');
    assert.equal(guochuang.card.bvid, avToBv(740817783));
    assert.equal(guochuang.card.aid, 740817783);
    assert.equal(guochuang.card.invalid, undefined);

    const bangumiSeason = parseWhisperMessageContent(7, JSON.stringify({
      id: 42155,
      source: 7,
      title: 'Bangumi Season Card',
      thumb: 'https://i0.hdslb.com/bfs/bangumi/ss.jpg'
    }));
    assert.ok(bangumiSeason.card);
    assert.equal(bangumiSeason.card.seasonId, 42155);
    assert.equal(bangumiSeason.card.epId, undefined);
    assert.equal(bangumiSeason.card.url, 'https://www.bilibili.com/bangumi/play/ss42155');
    assert.equal(bangumiSeason.card.invalid, undefined);

    const bangumiEp = parseWhisperMessageContent(7, JSON.stringify({
      id: 812345,
      source: 16,
      source_desc: '番剧',
      title: 'Bangumi Ep 1',
      thumb: 'https://i0.hdslb.com/bfs/bangumi/ep.jpg'
    }));
    assert.ok(bangumiEp.card);
    assert.equal(bangumiEp.card.epId, 812345);
    assert.equal(bangumiEp.card.seasonId, undefined);
    assert.equal(bangumiEp.card.badge, '番剧');
    assert.equal(bangumiEp.card.url, 'https://www.bilibili.com/bangumi/play/ep812345');

    const liveShare = parseWhisperMessageContent(7, JSON.stringify({
      id: 21738461,
      source: 4,
      title: 'Live Room Card',
      author: 'Host'
    }));
    assert.ok(liveShare.card);
    assert.equal(liveShare.card.kind, 'live');
    assert.equal(liveShare.card.roomId, 21738461);
    assert.equal(liveShare.card.url, 'https://live.bilibili.com/21738461');

    const liveShareLegacy = parseWhisperMessageContent(7, JSON.stringify({
      id: 21738462,
      source: 14,
      title: 'Legacy Live Room Card'
    }));
    assert.ok(liveShareLegacy.card);
    assert.equal(liveShareLegacy.card.kind, 'live');
    assert.equal(liveShareLegacy.card.roomId, 21738462);

    const lowerUrl = parseWhisperMessageContent(7, JSON.stringify({
      source: 5,
      title: 'Lowercase BV URL',
      url: 'https://www.bilibili.com/video/bv1qH1pzxEdg?share_source=bili_message'
    }));
    assert.ok(lowerUrl.card);
    assert.equal(lowerUrl.card.bvid, 'BV1qH1pzxEdg');
    assert.equal(lowerUrl.card.aid, bvToAv('BV1qH1pzxEdg'));
  });

  it('parses msg_type=11 attach_msg object cleanly without [object Object] and distinguishes deleted vs sparse payloads', () => {
    const pushWithObjAttach = parseWhisperMessageContent(11, JSON.stringify({
      title: 'Embedded Dev Video',
      times: 308,
      cover: 'http://i2.hdslb.com/bfs/archive/push.jpg',
      rid: 740817783,
      type_: 8,
      desc: 'Video desc',
      bvid: 'BV1Dk4y1E7MZ',
      view: 13492,
      danmaku: 5,
      attach_msg: { id: 99, content: 'UP主赠言：欢迎来看新视频' }
    }));
    assert.ok(pushWithObjAttach.card);
    assert.equal(pushWithObjAttach.card.kind, 'video_push');
    assert.equal(pushWithObjAttach.card.bvid, 'BV1Dk4y1E7MZ');
    assert.equal(pushWithObjAttach.card.subtitle, 'UP主赠言：欢迎来看新视频');
    assert.equal(pushWithObjAttach.card.subtitle.includes('[object Object]'), false);
    assert.equal(pushWithObjAttach.card.invalid, undefined);

    const deletedPush = parseWhisperMessageContent(11, JSON.stringify({
      title: '',
      times: 0,
      cover: '',
      rid: 740817783,
      type_: 8,
      bvid: 'BV1Dk4y1E7MZ',
      view: 0,
      danmaku: 0,
      attach_msg: null
    }));
    assert.ok(deletedPush.card);
    assert.equal(deletedPush.card.invalid, true);

    const sparsePush = parseWhisperMessageContent(11, JSON.stringify({
      rid: 740817783,
      type: 8,
      attach_msg: { id: 100, content: 'UP主赠言：精简包也能看' }
    }));
    assert.ok(sparsePush.card);
    assert.equal(sparsePush.card.invalid, undefined);
    assert.equal(sparsePush.card.bvid, avToBv(740817783));
    assert.equal(sparsePush.card.subtitle, 'UP主赠言：精简包也能看');
  });

  it('parses msg_type=16 multi-video sub_cards, msg_type=14 sourceID, msg_type=10 config, msg_type=18 tips & clickable lowercase bv1 links', () => {
    const pushList = parseWhisperMessageContent(16, JSON.stringify({
      main_title: '更多宝藏内容',
      reply_content: '感谢关注，欢迎看看往期视频',
      sub_cards: [
        {
          card_id: 379743801,
          card_type: 1,
          jump_url: 'https://b23.tv/BV1hZ4y197Cz',
          cover_url: 'http://i2.hdslb.com/bfs/archive/sub1.jpg',
          field1: '评测视频一',
          field2: '2025-12-10',
          field3: '20万',
          icon3: 1,
          field4: '479',
          icon4: 3
        },
        {
          card_id: 768716232,
          card_type: 1,
          jump_url: 'https://b23.tv/shortCodeOnly',
          cover_url: 'http://i1.hdslb.com/bfs/archive/sub2.jpg',
          field1: '评测视频二',
          field2: '2025-12-12',
          field3: '15万',
          icon3: 1,
          field4: '297',
          icon4: 3
        }
      ]
    }));
    assert.ok(pushList.card);
    assert.equal(pushList.card.kind, 'video_list');
    assert.equal(pushList.card.title, '更多宝藏内容');
    assert.equal(pushList.summary, '感谢关注，欢迎看看往期视频');
    assert.ok(pushList.card.subCards);
    assert.equal(pushList.card.subCards.length, 2);
    assert.equal(pushList.card.subCards[0].bvid, 'BV1hZ4y197Cz');
    assert.equal(pushList.card.subCards[0].statPrimary, '20万播放');
    assert.equal(pushList.card.subCards[0].statSecondary, '479弹幕');
    assert.equal(pushList.card.subCards[1].bvid, avToBv(768716232));

    const liveCommon = parseWhisperMessageContent(14, JSON.stringify({
      author: '主播甲',
      cover: 'https://i1.hdslb.com/bfs/face/live.jpg',
      desc: '正在直播',
      source: '直播',
      sourceID: '21738461',
      title: '晚会直播'
    }));
    assert.ok(liveCommon.card);
    assert.equal(liveCommon.card.kind, 'live');
    assert.equal(liveCommon.card.roomId, 21738461);
    assert.equal(liveCommon.card.url, 'https://live.bilibili.com/21738461');

    const notify = parseWhisperMessageContent(10, JSON.stringify({
      title: '直播开始提醒',
      text: '你预约的直播已开始',
      jump_uri: '',
      jump_uri_config: { all_uri: 'https://live.bilibili.com/22747055', text: '进入直播间' },
      biz_content: { cover: '', backup_cover: 'http://i0.hdslb.com/bfs/live/cover.jpg' }
    }));
    assert.ok(notify.card);
    assert.equal(notify.card.kind, 'live');
    assert.equal(notify.card.roomId, 22747055);
    assert.equal(notify.card.cover.startsWith('https://i0.hdslb.com/'), true);

    const tip = parseWhisperMessageContent(18, JSON.stringify({
      content: JSON.stringify([
        { text: '对方主动回复或关注你前，最多发送1条消息', color_day: '#9499A0', color_nig: '#9499A0' }
      ])
    }));
    assert.ok(tip.card);
    assert.equal(tip.card.isSystemTip, true);
    assert.equal(tip.card.kind, 'tip');
    assert.equal(tip.text, '对方主动回复或关注你前，最多发送1条消息');
    assert.equal(tip.text.includes('color_day'), false);

    const sticker = parseWhisperMessageContent(6, JSON.stringify({
      url: 'https://i0.hdslb.com/bfs/garb/sticker.png',
      width: 240,
      height: 240
    }));
    assert.ok(sticker.card);
    assert.equal(sticker.card.kind, 'image');
    assert.equal(sticker.card.badge, '表情');

    const linkSegs = tokenizeRichText('[充电消息] 点击蓝色链接即可观看：BV1S5CnzvE21 和 bv1qH1pzxEdg', [], true, false, 0);
    const linkTexts = linkSegs.filter((s) => s.segKind === 'link_text');
    assert.equal(linkTexts.length, 2);
    assert.equal(linkTexts[0].text.trim(), 'BV1S5CnzvE21');
    assert.equal(linkTexts[0].linkKey, 'BV1S5CnzvE21');
    assert.equal(linkTexts[0].linkKind, 'video');
    assert.equal(linkTexts[1].text.trim(), 'bv1qH1pzxEdg');
    assert.equal(linkTexts[1].linkKey, 'bv1qH1pzxEdg');
    assert.equal(linkTexts[1].linkKind, 'video');
  });

  it('round-trips buildWhisperVideoCardContent (including bangumi seasonId source=7) into WhisperMessageParser and preserves #349 contracts', () => {
    const builtVideo = buildWhisperVideoCardContent({
      aid: 0,
      bvid: 'BV1qH1pzxEdg',
      title: '鸿蒙互联测试',
      cover: 'http://i0.hdslb.com/bfs/archive/abc.jpg@640w.webp',
      ownerName: '老牛',
      ownerMid: 12345,
      isBangumi: false,
      epId: 0
    });
    assert.equal(builtVideo.ok, true);
    assert.equal(builtVideo.source, IM_SHARE_SOURCE_VIDEO);
    const reparsedVideo = parseWhisperMessageContent(7, builtVideo.contentJson);
    assert.ok(reparsedVideo.card);
    assert.equal(reparsedVideo.card.bvid, 'BV1qH1pzxEdg');
    assert.equal(reparsedVideo.card.aid, bvToAv('BV1qH1pzxEdg'));

    const builtSeason = buildWhisperVideoCardContent({
      aid: 0,
      bvid: '',
      title: '番剧整季',
      cover: 'https://i0.hdslb.com/bfs/bangumi/ss.jpg@480w.webp',
      ownerName: '',
      ownerMid: 0,
      isBangumi: true,
      epId: 0,
      seasonId: 42155
    });
    assert.equal(builtSeason.ok, true);
    assert.equal(builtSeason.source, IM_SHARE_SOURCE_BANGUMI_SEASON);
    assert.equal(builtSeason.cardId, 42155);
    const reparsedSeason = parseWhisperMessageContent(7, builtSeason.contentJson);
    assert.ok(reparsedSeason.card);
    assert.equal(reparsedSeason.card.seasonId, 42155);
    assert.equal(reparsedSeason.card.epId, undefined);
    assert.equal(reparsedSeason.card.url, 'https://www.bilibili.com/bangumi/play/ss42155');

    const msgApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliMessageApi.ets'), 'utf8');
    const chatSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/WhisperChatPage.ets'), 'utf8');
    const richSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/RichEmoteText.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');

    assert.equal(msgApiSrc.includes("from './WhisperMessageParser'"), true);
    assert.equal(msgApiSrc.includes('getVcJsonWithWbiRetry('), true);
    assert.equal(msgApiSrc.includes('sendImGrpcMessage('), true, 'Must keep #349 pink-app gRPC transport');
    assert.equal(msgApiSrc.includes('buildAppGrpcHeaders('), true, 'Must keep #349 android app_id=1 headers');

    assert.equal(chatSrc.includes('enableLinks: true'), true);
    assert.equal(chatSrc.includes('linkColorVal: Tokens.accentInk'), true);
    assert.equal(chatSrc.includes('underlineLinks: true'), true);
    assert.equal(chatSrc.includes('handleTextLinkTap('), true);
    assert.equal(chatSrc.includes('handleSubCardTap('), true);
    assert.equal(chatSrc.includes("card.kind === 'video_list'"), true);
    assert.equal(chatSrc.includes('card.isSystemTip === true'), true);
    assert.equal(chatSrc.includes('card.seasonId !== undefined && card.seasonId > 0'), true);
    assert.equal(chatSrc.includes("card.kind === 'live' && card.roomId !== undefined && card.roomId > 0"), true);
    assert.equal(chatSrc.includes('sendWhisperMessageDetailed('), true, 'Must keep #349 detailed send');
    assert.equal(chatSrc.includes('recallWhisperMessageDetailed('), true, 'Must keep #349 detailed recall');

    assert.equal(richSrc.includes('@Prop linkColorVal: string'), true);
    assert.equal(richSrc.includes('@Prop underlineLinks: boolean'), true);

    assert.equal(playerSrc.includes('bvToAv(this.currentBvid)'), true);
    assert.equal(playerSrc.includes('seasonIdVal'), true);
    assert.equal(playerSrc.includes('BiliUserApi.sendWhisperVideoCardDetailed('), true);
  });
});

// ============================================================================
// Suite 84: Completed Video Auto-Restart & Startup Premature-EOF End-Jump Guards (#424)
// ============================================================================
describe('Suite 84: Completed Video Auto-Restart & Startup Premature-EOF End-Jump Guards (#424)', () => {
  it('classifies completed and near-end resume positions uniformly across unknown, short, normal, and long durations', () => {
    assert.equal(isResumePositionCompleted(120000, 0, true), true);
    assert.equal(isResumePositionCompleted(0, 0, true), true);
    assert.equal(isResumePositionCompleted(-1000, 180000, false), true);
    assert.equal(isResumePositionCompleted(180000, 180000, false), true);
    assert.equal(isResumePositionCompleted(185000, 180000, false), true);
    assert.equal(isResumePositionCompleted(588000, 600000, false), true);
    assert.equal(isResumePositionCompleted(585000, 600000, false), false);
    assert.equal(isResumePositionCompleted(55500, 60000, false), true);
    assert.equal(isResumePositionCompleted(54000, 60000, false), false);
    assert.equal(isResumePositionCompleted(17500, 20000, false), true);
    assert.equal(isResumePositionCompleted(10000, 20000, false), false);
    assert.equal(isResumePositionCompleted(6800, 8000, false), true);
    assert.equal(isResumePositionCompleted(4000, 8000, false), false);
  });

  it('restarts completed videos from 00:00 even with duration=0, multi-part total duration, or stale cloud/card progress', () => {
    const d1 = resolveInitialResumeDecision({
      local: { progressSec: 120, durationSec: 0, completed: true, updatedAtMs: 500000, source: 'local' },
      durationMs: 0
    });
    assert.equal(d1.resumeMs, 0);
    assert.equal(d1.suppressCloudResume, true);
    assert.equal(d1.restartedFromCompleted, true);

    const d2 = resolveInitialResumeDecision({
      local: { progressSec: 120, durationSec: 0, completed: true, updatedAtMs: 500000, source: 'local' },
      durationMs: 360000
    });
    assert.equal(d2.resumeMs, 0);
    assert.equal(d2.suppressCloudResume, true);
    assert.equal(d2.restartedFromCompleted, true);

    const d3 = resolveInitialResumeDecision({
      explicitStartMs: 112000,
      explicitIsAutoResume: true,
      local: { progressSec: 120, durationSec: 120, completed: true, updatedAtMs: 500000, source: 'local' },
      cloud: { progressSec: 112, durationSec: 120, completed: false, updatedAtMs: 495000, source: 'cloud' },
      durationMs: 120000
    });
    assert.equal(d3.resumeMs, 0);
    assert.equal(d3.suppressCloudResume, true);
    assert.equal(d3.restartedFromCompleted, true);

    const d4 = resolveInitialResumeDecision({
      cloud: { progressSec: 180, durationSec: 180, completed: true, updatedAtMs: 400000, source: 'cloud' },
      durationMs: 180000
    });
    assert.equal(d4.resumeMs, 0);
    assert.equal(d4.suppressCloudResume, true);
    assert.equal(d4.restartedFromCompleted, true);

    const d5 = resolveInitialResumeDecision({
      local: { progressSec: 25, durationSec: 180, completed: false, updatedAtMs: 600000, source: 'local' },
      cloud: { progressSec: 180, durationSec: 180, completed: true, updatedAtMs: 400000, source: 'cloud' },
      durationMs: 180000
    });
    assert.equal(d5.resumeMs, 25000);
    assert.equal(d5.isAutoResume, true);
    assert.equal(d5.suppressCloudResume, true);

    const d6 = resolveInitialResumeDecision({
      explicitStartMs: 118000,
      explicitIsAutoResume: false,
      local: { progressSec: 120, durationSec: 120, completed: true, updatedAtMs: 500000, source: 'local' },
      durationMs: 120000
    });
    assert.equal(d6.resumeMs, 118000);
    assert.equal(d6.isAutoResume, false);
    assert.equal(d6.suppressCloudResume, true);
  });

  it('reconciles auto-resume/explicit seeks and resolves effective multi-part duration strictly', () => {
    assert.equal(reconcileResumeWithActualDuration(119000, 120000, true), 0);
    assert.equal(reconcileResumeWithActualDuration(120000, 118000, true), 0);
    assert.equal(reconcileResumeWithActualDuration(588000, 600000, true), 0);
    assert.equal(reconcileResumeWithActualDuration(45000, 120000, true), 45000);
    assert.equal(reconcileResumeWithActualDuration(125000, 120000, false), 119000);
    assert.equal(reconcileResumeWithActualDuration(118000, 120000, false), 118000);
    assert.equal(reconcileResumeWithActualDuration(2000, 1000, false), 0);

    // Multi-part video must NEVER fall back to total detail duration when part duration is unknown
    assert.equal(resolveEffectiveVideoPartDurationMs(0, 0, 0, 0, 900, 3), 0);
    assert.equal(resolveEffectiveVideoPartDurationMs(0, 0, 0, 180, 900, 3), 180000);
    assert.equal(resolveEffectiveVideoPartDurationMs(0, 0, 0, 0, 240, 1), 240000);
    assert.equal(resolveEffectiveVideoPartDurationMs(0, 178500, 180000, 181, 181, 1), 178500);
  });

  it('blocks cloud player/v2 fallback seek when duration is unknown, video is completed, or cid mismatches', () => {
    const validBase = {
      suppressCloudResume: false,
      sessionAppliedResumeMs: 0,
      cloudPosMs: 45000,
      cloudCompleted: false,
      cloudCid: 1001,
      currentCid: 1001,
      isMultiPartVideo: false,
      detailLoaded: true,
      currentPosMs: 1200,
      durationMs: 180000,
      localCompleted: false,
      cloudIndexCompleted: false
    };
    assert.equal(shouldApplyCloudV2Resume(validBase), true);
    assert.equal(shouldApplyCloudV2Resume({ ...validBase, durationMs: 0 }), false);
    assert.equal(shouldApplyCloudV2Resume({ ...validBase, localCompleted: true }), false);
    assert.equal(shouldApplyCloudV2Resume({ ...validBase, cloudCompleted: true }), false);
    assert.equal(shouldApplyCloudV2Resume({ ...validBase, cloudIndexCompleted: true }), false);
    assert.equal(shouldApplyCloudV2Resume({ ...validBase, suppressCloudResume: true }), false);
    assert.equal(shouldApplyCloudV2Resume({ ...validBase, sessionAppliedResumeMs: -1 }), false);
    assert.equal(shouldApplyCloudV2Resume({ ...validBase, cloudPosMs: 590000, durationMs: 600000 }), false);
    assert.equal(shouldApplyCloudV2Resume({ ...validBase, cloudPosMs: 176000, durationMs: 180000 }), false);
    assert.equal(shouldApplyCloudV2Resume({ ...validBase, detailLoaded: false, cloudCid: 0 }), false);
    assert.equal(shouldApplyCloudV2Resume({ ...validBase, isMultiPartVideo: true, cloudCid: 1002 }), false);
  });

  it('resolves card auto-resume startMs consistently for History, WatchLater, and Bangumi cards', () => {
    assert.equal(resolveCardResumeStartMs({
      isLive: false,
      badgeText: '番剧',
      embeddedProgressSec: 1400,
      durationSec: 1440,
      local: { progressSec: 1440, durationSec: 1440, completed: true, updatedAtMs: 500000, source: 'local' }
    }), undefined);
    assert.equal(resolveCardResumeStartMs({
      isLive: false,
      badgeText: '',
      embeddedProgressSec: 590,
      durationSec: 600
    }), undefined);
    assert.equal(resolveCardResumeStartMs({
      isLive: false,
      badgeText: '',
      embeddedProgressSec: 95,
      durationSec: 300
    }), 95000);
  });

  it('catches pre-first-frame premature EOF and sudden end-jump on never-watched videos (#424)', () => {
    assert.equal(
      evaluatePrematureCompletedState({
        liveStreamMode: false,
        totalDurMs: 180000,
        hadUpstreamErr: false,
        nativeCurMs: 180000,
        lastKnownPosMs: 0,
        seekPending: false,
        seekTargetMs: -1,
        firstFrameEmitted: false,
        lastPosWallTs: 100000,
        currentSpeed: 1.0,
        resumeAnchorPosMs: -1,
        resumeStartedTs: 0,
        resumeGuardUntilTs: 0,
        nowTs: 100800
      }),
      0
    );

    assert.equal(
      shouldIgnoreSuddenEofTimeJump({
        liveStreamMode: false,
        seekPending: false,
        timeMs: 180000,
        totalDurMs: 180000,
        lastKnownPosMs: 0,
        lastPosWallTs: 100000,
        currentSpeed: 1.0,
        resumeAnchorPosMs: -1,
        resumeStartedTs: 0,
        resumeGuardUntilTs: 0,
        nowTs: 100500
      }),
      true
    );

    assert.equal(
      shouldIgnoreSuddenEofTimeJump({
        liveStreamMode: false,
        seekPending: true,
        timeMs: 179000,
        totalDurMs: 180000,
        lastKnownPosMs: 0,
        lastPosWallTs: 100000,
        currentSpeed: 1.0,
        resumeAnchorPosMs: -1,
        resumeStartedTs: 0,
        resumeGuardUntilTs: 0,
        nowTs: 100500
      }),
      false
    );
  });

  it('enforces whole-repo #424 resume, deduplicated card helpers, and cross-video isolation wiring', () => {
    const typesSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/Types.ets'), 'utf8');
    const apiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliVideoApi.ets'), 'utf8');
    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    const avSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/player/AvPlayerController.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const navSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/MineNavHelper.ets'), 'utf8');
    const mineSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/MineTabPage.ets'), 'utf8');
    const histSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/HistoryPage.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const audioSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/player/AudioPlayerManager.ets'), 'utf8');
    const pipSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/InAppPip.ets'), 'utf8');

    assert.equal(typesSrc.includes('startMsIsAutoResume?: boolean;'), true);
    assert.equal(apiSrc.includes('lastPlayCompleted?: boolean;'), true);
    assert.equal(prefsSrc.includes("else if (hist[i].badgeText === '已看完')"), true);
    assert.equal(avSrc.includes('reconcileResumeWithActualDuration('), true);
    assert.equal(avSrc.includes('shouldIgnoreSuddenEofTimeJump('), true);
    assert.equal(avSrc.includes('private pendingSeekIsAutoResume: boolean = false;'), true);
    const jumpIdx = avSrc.indexOf('shouldIgnoreSuddenEofTimeJump({');
    const ffIdx = avSrc.indexOf('this.markFirstFrameRendered(this.loadGen);', jumpIdx);
    assert.ok(jumpIdx > 0 && ffIdx > jumpIdx, 'shouldIgnoreSuddenEofTimeJump must run before markFirstFrameRendered');

    assert.equal(playerSrc.includes('resolveInitialResumeDecision({'), true);
    assert.equal(playerSrc.includes('reconcileResumeWithActualDuration('), true);
    assert.equal(playerSrc.includes('shouldApplyCloudV2Resume({'), true);
    assert.equal(playerSrc.includes('resolveEffectiveVideoPartDurationMs('), true);
    assert.equal(playerSrc.includes('isResumePositionCompleted(bestMs, durMs, doneNow)'), true);
    assert.equal(playerSrc.includes('isResumePositionCompleted(rawPipStartMs, this.durationMs, pipEndedNow)'), true);
    assert.equal(navSrc.includes('export function resolveVideoCardAutoResumeMs('), true);
    assert.equal(navSrc.includes('export function mergeLocalWatchProgressCards('), true);
    assert.equal(navSrc.includes('resolveCardResumeStartMs({'), true);
    assert.equal(mineSrc.includes('resolveVideoCardAutoResumeMs('), true);
    assert.equal(mineSrc.includes('mergeLocalWatchProgressCards('), true);
    assert.equal(histSrc.includes('mergeLocalWatchProgressCards('), true);
    assert.equal(storySrc.includes('isResumePositionCompleted(this.currentMs, storyEffDurMs, false)'), true);
    assert.equal(audioSrc.includes('isResumePositionCompleted(this.posMs, audioDurMs, false)'), true);
    assert.equal(audioSrc.includes('isResumePositionCompleted(rawStartMs, this.durMs, false)'), true);
    assert.equal(pipSrc.includes('isResumePositionCompleted(rawResumeMs, liveDurMs, wasCompletedInPip)'), true);

    const abortStart = avSrc.indexOf('abortCurrentLoad(): void {');
    const abortEnd = avSrc.indexOf('this.cancelActiveDashSession();', abortStart);
    const abortBody = avSrc.slice(abortStart, abortEnd);
    assert.equal(abortBody.includes('this.currentDurationMs = 0;'), true);
    assert.equal(abortBody.includes('this.lastKnownPosMs = 0;'), true);
    assert.equal(abortBody.includes('this.firstFrameEmitted = false;'), true);
    assert.equal(abortBody.includes('this.activeSourceBundle = null;'), true);
    assert.equal(avSrc.includes('if (this.player !== null && this.sourceGen > 0 && this.sourceGen === this.loadGen)'), true);
    assert.equal(playerSrc.includes("if (this.param.isLive === true || this.currentBvid === '' || this.switchingVideoSession || PrefsStore.settings().incognitoMode)"), true);
    assert.equal(playerSrc.includes('resolveDeferredTimeSyncMs('), true);
    const swStart = playerSrc.indexOf('private switchToVideo(');
    const swEnd = playerSrc.indexOf('void this.loadVideoSession(', swStart);
    const swBody = playerSrc.slice(swStart, swEnd);
    assert.equal(swBody.includes('this.applySessionPos(0, true);'), true);
  });
});

// ============================================================================
// Suite 85: Bottom Dock Vertical Height Customization, Safe Floor & Reserve Sync (#428)
// ============================================================================
describe('Suite 85: Bottom Dock Vertical Height Customization, Safe Floor & Reserve Sync (#428)', () => {
  it('normalizes dock bottom offset strictly within bounds, formats labels, and preserves backward-compatible isDockStyleTweaksDefault', () => {
    assert.equal(DOCK_BOTTOM_OFFSET_DEFAULT, 0);
    assert.equal(DOCK_BOTTOM_OFFSET_MIN, -28);
    assert.equal(DOCK_BOTTOM_OFFSET_MAX, 24);
    assert.equal(DOCK_BOTTOM_MARGIN_MIN_VP, 4);

    assert.equal(normalizeDockBottomOffset(0), 0);
    assert.equal(normalizeDockBottomOffset(-15.6), -16);
    assert.equal(normalizeDockBottomOffset(11.4), 11);
    assert.equal(normalizeDockBottomOffset(-999), DOCK_BOTTOM_OFFSET_MIN);
    assert.equal(normalizeDockBottomOffset(999), DOCK_BOTTOM_OFFSET_MAX);
    assert.equal(normalizeDockBottomOffset(Number.NaN), 0);
    assert.equal(normalizeDockBottomOffset(Number.POSITIVE_INFINITY), 0);

    assert.ok(DOCK_BOTTOM_OFFSET_PRESETS.some((p) => p.offsetVp === 0));
    assert.ok(DOCK_BOTTOM_OFFSET_PRESETS.some((p) => p.offsetVp < 0));
    assert.ok(DOCK_BOTTOM_OFFSET_PRESETS.some((p) => p.offsetVp > 0));
    for (let i = 1; i < DOCK_BOTTOM_OFFSET_PRESETS.length; i++) {
      assert.ok(DOCK_BOTTOM_OFFSET_PRESETS[i].offsetVp > DOCK_BOTTOM_OFFSET_PRESETS[i - 1].offsetVp);
    }

    assert.equal(dockBottomOffsetSummary(0), '默认高度');
    assert.equal(dockBottomOffsetSummary(-16), '下移 16 vp');
    assert.equal(dockBottomOffsetSummary(12), '上移 12 vp');
    assert.equal(dockBottomOffsetBadge(0), '默认 0 vp');
    assert.equal(dockBottomOffsetBadge(-16), '-16 vp');
    assert.equal(dockBottomOffsetBadge(12), '+12 vp');

    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, DOCK_WIDTH_DEFAULT, DOCK_ALIGN_DEFAULT, false, false, true),
      true
    );
    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, DOCK_WIDTH_DEFAULT, DOCK_ALIGN_DEFAULT, false, false, true, 0),
      true
    );
    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, DOCK_WIDTH_DEFAULT, DOCK_ALIGN_DEFAULT, false, false, true, -16),
      false
    );
    assert.equal(
      isDockStyleTweaksDefault(DOCK_LABEL_MODE_DEFAULT, DOCK_WIDTH_DEFAULT, DOCK_ALIGN_DEFAULT, false, false, true, 12),
      false
    );
  });

  it('computes multi-form-factor bottom margin, safe lower floor, collapse travel, and synchronized content reserve without clipping', () => {
    assert.equal(resolveDockBaseBottomMarginVp(28, false), 38);
    assert.equal(resolveDockBottomMarginVp(28, false, 0), 38);
    assert.equal(resolveDockBottomMarginVp(20, false, 0), 30);
    assert.equal(resolveDockBottomMarginVp(20, true, 0), 24);
    assert.equal(resolveDockBottomMarginVp(0, true, 0), 6);
    assert.equal(resolveDockCollapseTranslateYVp(28, false, 58, 0), 112);
    assert.equal(resolveDockContentReserveVp(28, 94, 18, 0), 140);
    assert.equal(resolveDockContentReserveVp(28, 94, 22, 0), 144);
    assert.equal(resolveDockContentReserveVp(28, 94, 74, 0), 196);

    assert.equal(resolveDockBottomMarginVp(28, false, -16), 22);
    assert.equal(resolveDockBottomMarginVp(28, false, -24), 14);
    assert.equal(resolveDockBottomMarginVp(28, false, -28), 10);
    assert.equal(resolveDockContentReserveVp(28, 94, 18, -16), 124);
    assert.ok(resolveDockContentReserveVp(28, 94, 18, -28) > resolveDockBottomMarginVp(28, false, -28) + 58);

    assert.equal(resolveDockBottomMarginVp(8, false, -28), DOCK_BOTTOM_MARGIN_MIN_VP);
    assert.equal(resolveDockBottomMarginVp(12, true, -28), DOCK_BOTTOM_MARGIN_MIN_VP);
    assert.equal(resolveDockContentReserveVp(8, 94, 18, -28), 8 + 94 + 18 - 14);

    assert.equal(resolveDockBottomMarginVp(28, false, 24), 62);
    assert.equal(resolveDockCollapseTranslateYVp(28, false, 58, 24), 136);
    assert.equal(resolveDockContentReserveVp(28, 94, 18, 24), 164);
    assert.ok(resolveDockContentReserveVp(28, 94, 18, 24) >= resolveDockBottomMarginVp(28, false, 24) + 58 + 30);
  });

  it('persists dockBottomOffsetVp in narrow general prefs domain and syncs StorageKeys.DOCK_BOTTOM_OFFSET_VP', () => {
    assert.equal(StorageKeys.DOCK_BOTTOM_OFFSET_VP, 'dockBottomOffsetVp');
    const def = defaultAppSettings();
    assert.equal(def.dockBottomOffsetVp, 0);
    assert.equal(classifyPrefsFieldDomain('dockBottomOffsetVp'), 'general');

    const lowered = Object.assign({}, def, { dockBottomOffsetVp: -16 });
    const diff = computeChangedPrefsDomains(def, lowered);
    assert.equal(diff.general, true);
    assert.equal(diff.appearance, false);
    assert.equal(diff.playback, false);
    assert.equal(diff.danmaku, false);
    assert.equal(diff.filter, false);
    assert.equal(diff.upRemarks, false);

    PrefsStore.syncRuntimeAppStorage(def);
    assert.equal(AppStorage.get(StorageKeys.DOCK_BOTTOM_OFFSET_VP), 0);
    PrefsStore.syncRuntimeAppStorage(lowered);
    assert.equal(AppStorage.get(StorageKeys.DOCK_BOTTOM_OFFSET_VP), -16);
    PrefsStore.syncRuntimeAppStorage(Object.assign({}, def, { dockBottomOffsetVp: -999 }));
    assert.equal(AppStorage.get(StorageKeys.DOCK_BOTTOM_OFFSET_VP), DOCK_BOTTOM_OFFSET_MIN);
    PrefsStore.syncRuntimeAppStorage(def);
    assert.equal(AppStorage.get(StorageKeys.DOCK_BOTTOM_OFFSET_VP), 0);
  });

  it('wires ShellPage, AudioMiniBar, GlassToastHost, InAppPip, HeroTransition, 4 shell tabs, Settings UI & search (#428)', () => {
    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    const backupSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsBackupHelper.ets'), 'utf8');
    const heroSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/HeroTransition.ets'), 'utf8');
    const shellSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/shell/ShellPage.ets'), 'utf8');
    const audioBarSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/listen/AudioMiniBar.ets'), 'utf8');
    const toastSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/GlassToastHost.ets'), 'utf8');
    const pipSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/InAppPip.ets'), 'utf8');
    const homeSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/home/HomeFeedCanvas.ets'), 'utf8');
    const dynSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicTabPage.ets'), 'utf8');
    const mineSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/MineTabPage.ets'), 'utf8');
    const listenSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/listen/ListenTabPage.ets'), 'utf8');
    const appearSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsAppearancePages.ets'), 'utf8');
    const dockCustomSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDockCustomPage.ets'), 'utf8');

    assert.equal(prefsSrc.includes('dockBottomOffsetVp: number;'), true);
    assert.equal(prefsSrc.includes('dockBottomOffsetVp: DOCK_BOTTOM_OFFSET_DEFAULT,'), true);
    assert.equal(prefsSrc.includes("out.dockBottomOffsetVp = normalizeDockBottomOffset(mergeNum('dockBottomOffsetVp', def.dockBottomOffsetVp));"), true);
    assert.equal(prefsSrc.includes('next.dockBottomOffsetVp = normalizeDockBottomOffset(next.dockBottomOffsetVp);'), true);
    assert.equal(prefsSrc.includes('AppStorage.setOrCreate(StorageKeys.DOCK_BOTTOM_OFFSET_VP, normalizeDockBottomOffset(cfg.dockBottomOffsetVp));'), true);
    assert.equal(backupSrc.includes("'dockBottomOffsetVp'"), true);
    assert.equal(heroSrc.includes('StorageKeys.DOCK_BOTTOM_OFFSET_VP'), true);

    assert.equal(shellSrc.includes('@StorageLink(StorageKeys.DOCK_BOTTOM_OFFSET_VP) dockBottomOffsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT;'), true);
    assert.equal(shellSrc.includes('resolveDockBottomMarginVp(this.bottomInset, this.isCompactViewport(), this.dockBottomOffsetVp)'), true);
    assert.equal(shellSrc.includes('resolveDockCollapseTranslateYVp('), true);
    assert.equal(shellSrc.includes(".id('shell_floating_dock_bar')"), true);
    assert.equal(audioBarSrc.includes('resolveDockBottomMarginVp(this.bottomInset, compact, this.dockBottomOffsetVp)'), true);
    assert.equal(toastSrc.includes('StorageKeys.DOCK_BOTTOM_OFFSET_VP'), true);
    assert.equal(pipSrc.includes('StorageKeys.DOCK_BOTTOM_OFFSET_VP'), true);

    assert.equal(homeSrc.includes('resolveDockContentReserveVp(this.bottomInset, Tokens.dockReserve, 18, this.dockBottomOffsetVp)'), true);
    assert.equal(dynSrc.includes('resolveDockContentReserveVp(this.bottomInset, Tokens.dockReserve, 18, this.dockBottomOffsetVp)'), true);
    assert.equal(mineSrc.includes('resolveDockContentReserveVp(this.bottomInset, Tokens.dockReserve, 22, this.dockBottomOffsetVp)'), true);
    assert.equal(listenSrc.includes('resolveDockContentReserveVp('), true);

    assert.equal(appearSrc.includes(".id('settings_appearance_dock_bottom_offset_row')"), true);
    assert.equal(appearSrc.includes(".id('dock_offset_sheet_slider')"), true);
    assert.equal(appearSrc.includes("this.activeSheet === 'dockHeight'"), true);
    assert.equal(dockCustomSrc.includes(".id('dock_custom_bottom_offset_row')"), true);
    assert.equal(dockCustomSrc.includes(".id('dock_custom_offset_slider')"), true);
    assert.equal(dockCustomSrc.includes('c.dockBottomOffsetVp = DOCK_BOTTOM_OFFSET_DEFAULT;'), true);

    const item = SETTINGS_SEARCH_INDEX.find((it) => it.id === 'sr_dock_bottom_offset');
    assert.ok(item !== undefined, 'sr_dock_bottom_offset must exist in SettingsRegistry');
    assert.equal(item.route, 'settings_appearance');
    assert.equal(item.anchorId, 'dock');
    assert.ok(matchSettingsSearchRank(item, '底部导航栏 位置', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item, '偏高 下移', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item, '底栏 贴底', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item, '底栏高度', false, false) > 0);
  });
});

// ============================================================================
// Suite 86: Real-Time Slide Volume Tracking, Warm AVVolumePanel Lifecycle & Monotonic Fine Gain (#429)
// ============================================================================
describe('Suite 86: Real-Time Slide Volume Tracking, Warm AVVolumePanel Lifecycle & Monotonic Fine Gain (#429)', () => {
  it('keeps upward fineGain monotonic when actualSysVol lags behind ceilStep and attenuates immediately on downward drag', () => {
    const lagUp = playerComputeSteplessVolumeTarget(0.45, 0, 15, 3);
    assert.equal(lagUp.ceilStep, 7);
    assert.equal(lagUp.fineGain, 1.0);

    const caughtUp = playerComputeSteplessVolumeTarget(0.45, 0, 15, 7);
    assert.equal(caughtUp.ceilStep, 7);
    assert.ok(Math.abs(caughtUp.fineGain - (6.75 / 7)) < 1e-6);

    const lagDown = playerComputeSteplessVolumeTarget(0.40, 0, 15, 10);
    assert.equal(lagDown.ceilStep, 6);
    assert.ok(Math.abs(lagDown.fineGain - 0.60) < 1e-6);

    const fromZero = playerComputeSteplessVolumeTarget(0.05, 0, 15, 0);
    assert.equal(fromZero.ceilStep, 1);
    assert.equal(fromZero.fineGain, 1.0);

    const muteTarget = playerComputeSteplessVolumeTarget(0.002, 0, 15, 5);
    assert.equal(muteTarget.ceilStep, 0);
    assert.equal(muteTarget.fineGain, 0.0);
    assert.equal(muteTarget.hapticStep, -1);

    assert.equal(playerShouldApplyFineGain(0, 0.001), true);
    assert.equal(playerShouldApplyFineGain(1, 0.999), true);
    assert.equal(playerShouldApplyFineGain(0.501, 0.500), false);
    assert.equal(playerComputeVolumeDragSpan(400, true), 216);
    assert.equal(playerComputeVolumeDragSpan(220, false), 158.4);
  });

  it('nudges cold-mount AVVolumePanel mid-drag instead of deferring until finger release', () => {
    assert.equal(playerResolveVolPanelSyncDecision({
      mounted: true,
      sysVolReady: true,
      actualSysVol: 3,
      targetSysVolStep: 9,
      isDragging: true,
      panelConfirmedReady: false,
      attempts: 0,
      maxAttempts: 6,
      sinceLastUpdateMs: 12
    }), 'nudge_now');

    assert.equal(playerResolveVolPanelSyncDecision({
      mounted: true,
      sysVolReady: true,
      actualSysVol: 8,
      targetSysVolStep: 9,
      isDragging: true,
      panelConfirmedReady: true,
      attempts: 0,
      maxAttempts: 6,
      sinceLastUpdateMs: 16
    }), 'retry_later');

    assert.equal(playerResolveVolPanelSyncDecision({
      mounted: true,
      sysVolReady: true,
      actualSysVol: 8,
      targetSysVolStep: 9,
      isDragging: true,
      panelConfirmedReady: true,
      attempts: 0,
      maxAttempts: 6,
      sinceLastUpdateMs: 85
    }), 'nudge_now');

    assert.equal(playerResolveVolPanelSyncDecision({
      mounted: true,
      sysVolReady: true,
      actualSysVol: 9,
      targetSysVolStep: 9,
      isDragging: false,
      panelConfirmedReady: true,
      attempts: 0,
      maxAttempts: 6,
      sinceLastUpdateMs: 120
    }), 'already_synced');
  });

  it('arbitrates streamVolumeChange across active drags, hardware volume keys, trailing echoes, and idle device changes', () => {
    assert.equal(playerResolveStreamVolumeAction({
      isDraggingVolume: true,
      updateUi: false,
      eventVolume: 6,
      targetSysVolStep: 7,
      nowMs: 1000,
      lastVolUpdateMs: 990
    }), 'confirm_drag_step');

    assert.equal(playerResolveStreamVolumeAction({
      isDraggingVolume: false,
      updateUi: true,
      eventVolume: 8,
      targetSysVolStep: 7,
      nowMs: 1000,
      lastVolUpdateMs: 950
    }), 'sync_external');

    assert.equal(playerResolveStreamVolumeAction({
      isDraggingVolume: false,
      updateUi: false,
      eventVolume: 10,
      targetSysVolStep: 10,
      nowMs: 1100,
      lastVolUpdateMs: 1050
    }), 'confirm_commit_step');

    assert.equal(playerResolveStreamVolumeAction({
      isDraggingVolume: false,
      updateUi: false,
      eventVolume: 6,
      targetSysVolStep: 10,
      nowMs: 1200,
      lastVolUpdateMs: 1050
    }), 'ignore_stale');

    assert.equal(playerResolveStreamVolumeAction({
      isDraggingVolume: false,
      updateUi: false,
      eventVolume: 4,
      targetSysVolStep: 10,
      nowMs: 1050 + VOL_EXTERNAL_SYNC_IDLE_MS + 50,
      lastVolUpdateMs: 1050
    }), 'sync_external');
  });

  it('runs end-to-end PlayerVolumeState lifecycle: warm drag, fine-gain convergence, hardware key override, and foreground warm policy', () => {
    const st = new PlayerVolumeState();
    assert.equal(st.initSystem(0, 15, 3), 3);
    st.panelConfirmedReady = true;

    assert.equal(st.beginGesture(3, 0), 3);
    const step1 = st.applyRatio(0.50, 1000, true, true);
    assert.equal(step1.targetPanelLevel, 8);
    assert.equal(step1.playerGain, 1.0);
    assert.equal(step1.needsColdSyncRetry, false);

    const confirm = st.handleStreamEvent(8, false, true, 1001);
    assert.equal(confirm.action, 'confirm_drag_step');
    assert.equal(confirm.applyPlayerGain, true);
    assert.ok(Math.abs(confirm.playerGain - (7.5 / 8)) < 1e-6);
    assert.equal(st.confirmedSysVol, 8);

    const hwUp = st.handleStreamEvent(9, true, false, 1500);
    assert.equal(hwUp.action, 'sync_external');
    assert.equal(hwUp.syncPanelLevel, true);
    assert.equal(hwUp.panelLevel, 9);
    assert.equal(hwUp.applyPlayerGain, true);
    assert.equal(hwUp.playerGain, 1.0);
    assert.equal(st.hasSteplessVol, false);
    assert.equal(st.targetSysVolStep, 9);

    const echo = st.handleStreamEvent(9, false, false, 1517);
    assert.equal(echo.action, 'confirm_commit_step');
    assert.equal(echo.applyPlayerGain, false);

    const basePolicy = {
      pageDisposed: false,
      pageActive: true,
      appBackgrounded: false,
      popCommitted: false,
      enteringPip: false,
      openingInAppPip: false,
      exitingToMiniWindow: false,
      sysVolReady: true,
      verticalGestureMode: 'left_bright_right_vol',
      rightSlideVolume: true
    };
    assert.equal(playerShouldKeepVolPanelWarm(basePolicy), true);
    assert.equal(playerShouldKeepVolPanelWarm({ ...basePolicy, appBackgrounded: true }), false);
    assert.equal(playerShouldKeepVolPanelWarm({ ...basePolicy, pageActive: false }), false);
    assert.equal(playerShouldKeepVolPanelWarm({ ...basePolicy, enteringPip: true }), false);
    assert.equal(playerShouldKeepVolPanelWarm({ ...basePolicy, openingInAppPip: true }), false);
    assert.equal(playerShouldKeepVolPanelWarm({ ...basePolicy, rightSlideVolume: false }), false);
    assert.equal(playerShouldKeepVolPanelWarm({ ...basePolicy, verticalGestureMode: 'off' }), false);
    assert.equal(playerCanMountVolPanelNow({ ...basePolicy, rightSlideVolume: false }), true);
    assert.equal(playerCanMountVolPanelNow({ ...basePolicy, appBackgrounded: true }), false);
  });

  it('guards PlayerVolumePanelHost isolation and PlayerPage foreground warm-mount / teardown wiring (#429)', () => {
    const hostSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerVolumePanelHost.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');

    assert.equal(hostSrc.includes('export class PlayerVolumePanelModel'), true);
    assert.equal(hostSrc.includes('export struct PlayerVolumePanelHost'), true);
    assert.equal(hostSrc.includes('AVVolumePanel({'), true);
    assert.equal(hostSrc.includes('position: { x: -1, y: -1 }'), true);

    assert.equal(playerSrc.includes('PlayerVolumePanelHost({ model: this.volPanel })'), true);
    assert.equal(playerSrc.includes('AVVolumePanel({'), false, 'AVVolumePanel must stay isolated in PlayerVolumePanelHost');
    assert.equal(playerSrc.includes('this.ensureVolPanelWarmIfEligible();'), true);
    assert.equal(playerSrc.includes('this.scheduleVolPanelWarmup(220);'), true);
    assert.equal(playerSrc.includes('this.unmountVolPanel();'), true);
    assert.equal(playerSrc.includes('this.prepareKeyboardVolumeSync();'), true);
    assert.equal(playerSrc.includes('this.finishKeyboardVolumeSync();'), true);
  });
});

// ============================================================================
// Suite 87: Home Pull-to-Refresh @Reusable Morph Guard & KeepOld Merge Strategy (#431)
// ============================================================================
describe('Suite 87: Home Pull-to-Refresh @Reusable Morph Guard & KeepOld Merge Strategy (#431)', () => {
  it('disables global morph on keepOld refresh when fresh batch completely fills the visible window', () => {
    const prevVisible: string[] = Array.from({ length: 16 }, (_, i) => `old_${i}`);
    const fresh20: string[] = Array.from({ length: 20 }, (_, i) => `new_${i}`);
    const merged: string[] = [...fresh20, ...prevVisible];

    assert.equal(shouldAnimateKeepOldMerge(true, prevVisible, merged, 0, 16), false);
    assert.equal(shouldAnimateKeepOldMerge(true, prevVisible, merged, 0, 20), false);
    assert.equal(shouldAnimateKeepOldMerge(true, prevVisible, merged, 0, 25), true);
    assert.equal(shouldAnimateKeepOldMerge(false, prevVisible, merged, 0, 25), false);
  });

  it('enables morph for surviving old cards on partial custom-row keepOld refresh and guards edge bounds', () => {
    const prevVisible: string[] = Array.from({ length: 16 }, (_, i) => `old_${i}`);
    const fresh4: string[] = ['new_0', 'new_1', 'new_2', 'new_3'];
    const merged: string[] = [...fresh4, ...prevVisible];

    assert.equal(shouldAnimateKeepOldMerge(true, prevVisible, merged, 0, 16), true);
    assert.equal(shouldAnimateKeepOldMerge(true, [], merged, 0, 16), false);
    assert.equal(shouldAnimateKeepOldMerge(true, prevVisible, [], 0, 16), false);
    assert.equal(shouldAnimateKeepOldMerge(true, prevVisible, merged, 16, 16), false);
    assert.equal(shouldAnimateKeepOldMerge(true, prevVisible, merged, 20, 10), false);
    assert.equal(shouldAnimateKeepOldMerge(true, [''], merged, 0, 16), false);
  });

  it('blocks position morph animation on @Reusable reuse frame while allowing it on surviving cards', () => {
    assert.equal(shouldRunMorphPositionAnim(false, false), false);
    assert.equal(shouldRunMorphPositionAnim(false, true), false);
    assert.equal(shouldRunMorphPositionAnim(true, true), false);
    assert.equal(shouldRunMorphPositionAnim(true, false), true);
  });

  it('enforces MorphVideoCard reuse-morph suppression, append enter replay, and HomeFeedCanvas refresh settle + #428 fusion', () => {
    const morphSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/home/MorphVideoCard.ets'), 'utf8');
    const canvasSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/home/HomeFeedCanvas.ets'), 'utf8');

    assert.equal(morphSrc.includes('shouldRunMorphPositionAnim(this.morphArmed, this.reuseMorphSuppressed)'), true);
    const reuseIdx = morphSrc.indexOf('aboutToReuse(params: Record<string, Object>): void');
    const recycleIdx = morphSrc.indexOf('aboutToRecycle(): void', reuseIdx);
    const disappearIdx = morphSrc.indexOf('aboutToDisappear(): void', recycleIdx);
    assert.ok(reuseIdx > 0 && recycleIdx > reuseIdx && disappearIdx > recycleIdx);

    const reuseBody = morphSrc.slice(reuseIdx, recycleIdx);
    assert.equal(reuseBody.includes('this.reuseMorphSuppressed = true;'), true);
    assert.equal(reuseBody.includes('this.armAppendEnterIfNeeded();'), true);

    const recycleBody = morphSrc.slice(recycleIdx, disappearIdx);
    assert.equal(recycleBody.includes('this.reuseMorphSuppressed = true;'), true);
    assert.equal(morphSrc.includes('clearTimeout(this.reuseMorphClearTimer)'), true);

    assert.equal(canvasSrc.includes('shouldAnimateKeepOldMerge('), true);
    const applyCalls = canvasSrc.match(/this\.applyKeepOldRcmdRefresh\(/g) ?? [];
    assert.equal(applyCalls.length, 2, 'HomeFeedCanvas must unify both pooled and network keepOld refresh paths');
    assert.equal(canvasSrc.includes('const deferRefreshEnd: boolean = isRefresh && triggerBloom && res.items.length > 0 && this.refreshing;'), true);
    assert.equal(canvasSrc.includes('const deferBgmRefreshEnd: boolean = isRefresh && triggerBloom && list.length > 0 && this.refreshing;'), true);
    assert.equal(canvasSrc.includes('resolveDockContentReserveVp(this.bottomInset, Tokens.dockReserve, 18, this.dockBottomOffsetVp)'), true);
  });
});

// ============================================================================
// Suite 88: Player Slider Clamp / Synthetic End Guard, Session Clock Isolation & Near-EOF Startup Protection (#434)
// ============================================================================
describe('Suite 88: Player Slider Clamp / Synthetic End Guard, Session Clock Isolation & Near-EOF Startup Protection (#434)', () => {
  it('clamps Slider bound values to [0, max] and blocks synthetic SliderChangeMode.End without drag or recent touch', () => {
    // Reproduces #434: switching from 94s video to 28s video would bind value=94000 > max=28000 if unclamped
    assert.equal(playerClampSliderValueMs(94000, 28000), 28000);
    assert.equal(playerClampSliderValueMs(5000, 0), 1000);
    assert.equal(playerClampSliderValueMs(5000, 0, 100), 100);
    assert.equal(playerClampSliderValueMs(5000, 0, 1), 1);
    assert.equal(playerClampSliderValueMs(-500, 28000), 0);
    assert.equal(playerClampSliderValueMs(Number.NaN, 28000), 0);
    assert.equal(playerClampSliderValueMs(12500, 28000), 12500);

    // Rejects synthetic End fired by ArkUI internal clamp (no Begin/Moving drag, no active/recent touch)
    assert.equal(shouldAcceptPlayerSliderCommit({
      isEndMode: true,
      switchingVideoSession: false,
      durationMs: 28000,
      wasDraggingSlider: false,
      sliderBarTouchActive: false,
      sliderBarTouchTs: 0,
      nowTs: 10000
    }), false);
    assert.equal(shouldAcceptPlayerSliderCommit({
      isEndMode: true,
      switchingVideoSession: false,
      durationMs: 28000,
      wasDraggingSlider: false,
      sliderBarTouchActive: false,
      sliderBarTouchTs: 9000,
      nowTs: 10000
    }), false);

    // Rejects commits during video switch or zero duration
    assert.equal(shouldAcceptPlayerSliderCommit({
      isEndMode: false,
      switchingVideoSession: true,
      durationMs: 28000,
      wasDraggingSlider: true,
      sliderBarTouchActive: true,
      sliderBarTouchTs: 9990,
      nowTs: 10000
    }), false);
    assert.equal(shouldAcceptPlayerSliderCommit({
      isEndMode: false,
      switchingVideoSession: false,
      durationMs: 0,
      wasDraggingSlider: true,
      sliderBarTouchActive: true,
      sliderBarTouchTs: 9990,
      nowTs: 10000
    }), false);

    // Accepts genuine drag End, active touch End, recent touch End (<600ms), and normal Click
    assert.equal(shouldAcceptPlayerSliderCommit({
      isEndMode: true,
      switchingVideoSession: false,
      durationMs: 28000,
      wasDraggingSlider: true,
      sliderBarTouchActive: false,
      sliderBarTouchTs: 0,
      nowTs: 10000
    }), true);
    assert.equal(shouldAcceptPlayerSliderCommit({
      isEndMode: true,
      switchingVideoSession: false,
      durationMs: 28000,
      wasDraggingSlider: false,
      sliderBarTouchActive: true,
      sliderBarTouchTs: 0,
      nowTs: 10000
    }), true);
    assert.equal(shouldAcceptPlayerSliderCommit({
      isEndMode: true,
      switchingVideoSession: false,
      durationMs: 28000,
      wasDraggingSlider: false,
      sliderBarTouchActive: false,
      sliderBarTouchTs: 9600,
      nowTs: 10000
    }), true);
    assert.equal(shouldAcceptPlayerSliderCommit({
      isEndMode: false,
      switchingVideoSession: false,
      durationMs: 28000,
      wasDraggingSlider: false,
      sliderBarTouchActive: false,
      sliderBarTouchTs: 0,
      nowTs: 10000
    }), true);

    assert.equal(shouldAcceptSimpleSliderEnd(false), false);
    assert.equal(shouldAcceptSimpleSliderEnd(true), true);
  });

  it('isolates deferred latestTimeUpdateMs strictly by videoSessionSeq and drops near-EOF cold startup seeks', () => {
    // Previous video's 94s timestamp (seq 1) must NEVER overwrite newly switched 28s video (seq 2)
    assert.equal(resolveDeferredTimeSyncMs(94000, 1, 2, 0, 28000, false, false), -1);
    assert.equal(resolveDeferredTimeSyncMs(94000, 0, 2, 0, 28000, false, false), -1);
    assert.equal(resolveDeferredTimeSyncMs(12000, 2, 2, 0, 28000, true, false), -1);
    assert.equal(resolveDeferredTimeSyncMs(12000, 2, 2, 0, 28000, false, true), -1);
    assert.equal(resolveDeferredTimeSyncMs(12000, 2, 2, 12000, 28000, false, false), -1);
    assert.equal(resolveDeferredTimeSyncMs(12000, 2, 2, 0, 28000, false, false), 12000);
    assert.equal(resolveDeferredTimeSyncMs(35000, 2, 2, 0, 28000, false, false), 28000);

    // Near-EOF startup seek guard: #434 27s on 27.213s video drops to 0, while #424 explicit 118s on 120s video survives
    assert.equal(shouldDropStartupSeekNearEnd(27000, 27213), true);
    assert.equal(shouldDropStartupSeekNearEnd(28000, 28000), true);
    assert.equal(shouldDropStartupSeekNearEnd(94000, 28000), true);
    assert.equal(shouldDropStartupSeekNearEnd(26000, 27213), true);
    assert.equal(shouldDropStartupSeekNearEnd(118000, 120000), false);
    assert.equal(shouldDropStartupSeekNearEnd(10000, 28000), false);
    assert.equal(shouldDropStartupSeekNearEnd(0, 28000), false);
    assert.equal(shouldDropStartupSeekNearEnd(27000, 0), false);

    assert.equal(sanitizeStartupStartPosMs(27000, 27213), 0);
    assert.equal(sanitizeStartupStartPosMs(118000, 120000), 118000);
    assert.equal(sanitizeStartupStartPosMs(-100, 28000), 0);
    assert.equal(sanitizeStartupStartPosMs(15000, 0), 15000);
  });

  it('enforces #434 slider/clock/cold-startup guards across PlayerPage, AvPlayerController, StoryPage, AudioPlayerPage & PlayerCastSheet', () => {
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const avSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/player/AvPlayerController.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const audioSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/listen/AudioPlayerPage.ets'), 'utf8');
    const castSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerCastSheet.ets'), 'utf8');

    assert.equal(playerSrc.includes('private latestTimeUpdateSessionSeq: number = 0;'), true);
    assert.equal(playerSrc.includes('shouldAcceptPlayerSliderCommit({'), true);
    assert.equal(playerSrc.includes('playerClampSliderValueMs(this.isDraggingSlider ? this.dragPreviewMs : this.currentMs, this.durationMs)'), true);
    assert.equal(playerSrc.includes('resolveDeferredTimeSyncMs('), true);
    assert.equal(playerSrc.includes('private async loadAuxiliaryMeta(bvid: string, cid: number, aid: number = 0, sessionSeq: number = this.videoSessionSeq)'), true);

    assert.equal(avSrc.includes('sanitizeStartupStartPosMs('), true);
    assert.equal(avSrc.includes('shouldDropStartupSeekNearEnd(reconciledMs, nativeDurMs)'), true);
    assert.equal(avSrc.includes('inActiveColdStartup'), true);

    assert.equal(storySrc.includes('playerClampSliderValueMs('), true);
    assert.equal(storySrc.includes('shouldAcceptSimpleSliderEnd(wasSeeking)'), true);

    assert.equal(audioSrc.includes('playerClampSliderValueMs('), true);
    assert.equal(audioSrc.includes('shouldAcceptSimpleSliderEnd(wasDragging)'), true);

    assert.equal(castSrc.includes('playerClampSliderValueMs('), true);
    assert.equal(castSrc.includes('shouldAcceptSimpleSliderEnd(wasDragging)'), true);
  });
});

// ============================================================================
// Suite 89: Dynamic Like Archive Routing, Anti-Risk-Control Fallback, Rollback & Player Sync (#435)
// ============================================================================
describe('Suite 89: Dynamic Like Archive Routing, Anti-Risk-Control Fallback, Rollback & Player Sync (#435)', () => {
  const makeDyn = (overrides: Record<string, unknown> = {}) => ({
    id: '1100001',
    type: 'DYNAMIC_TYPE_AV',
    authorMid: 12345,
    authorName: 'TestUP',
    authorFace: 'https://example.com/face.jpg',
    pubTime: '30分钟前',
    pubAction: '发布了动态视频',
    text: '测试视频动态',
    images: [],
    videoBvid: 'BV1skyAz7EaS',
    videoAid: 11223344,
    videoTitle: '测试视频标题',
    videoCover: 'https://example.com/cover.jpg',
    videoDurationText: '04:45',
    videoPlayText: '1.9万',
    videoDanmakuText: '17',
    likeCount: 954,
    commentCount: 91,
    forwardCount: 6,
    isLiked: false,
    commentOid: '11223344',
    commentType: 1,
    origAuthorName: '',
    origText: '',
    origVideoBvid: '',
    origVideoTitle: '',
    origVideoCover: '',
    ...overrides
  });

  it('routes DYNAMIC_TYPE_AV (including dynamic/charge videos) to archive/like while keeping forwards, draws & seasons on dynamic thumb', () => {
    assert.equal(shouldUseArchiveLikeForDynamic(buildDynamicThumbTarget(makeDyn() as never)), true);
    assert.equal(shouldUseArchiveLikeForDynamic(buildDynamicThumbTarget(makeDyn({ isChargeOnly: true }) as never)), true);
    assert.equal(shouldUseArchiveLikeForDynamic(buildDynamicThumbTarget(makeDyn({ videoBvid: '', videoAid: 98765 }) as never)), true);
    assert.equal(shouldUseArchiveLikeForDynamic({ dynId: '1100002', dynType: 'DYNAMIC_TYPE_AV', videoBvid: 'BV1BiCXz6Esh' }), true);

    assert.equal(shouldUseArchiveLikeForDynamic(buildDynamicThumbTarget(makeDyn({
      type: 'DYNAMIC_TYPE_DRAW',
      videoBvid: '',
      videoAid: 0
    }) as never)), false);
    assert.equal(shouldUseArchiveLikeForDynamic(buildDynamicThumbTarget(makeDyn({
      type: 'DYNAMIC_TYPE_FORWARD',
      videoBvid: '',
      videoAid: 0,
      origVideoBvid: 'BV1skyAz7EaS',
      origItem: makeDyn({ id: '1100000' })
    }) as never)), false);
    assert.equal(shouldUseArchiveLikeForDynamic({
      dynId: '1100003',
      dynType: 'DYNAMIC_TYPE_FORWARD',
      videoBvid: 'BV1skyAz7EaS',
      videoAid: 11223344,
      isForward: true
    }), false);
    assert.equal(shouldUseArchiveLikeForDynamic({
      dynId: '1100004',
      dynType: 'DYNAMIC_TYPE_UGC_SEASON',
      videoBvid: 'BV1skyAz7EaS',
      videoAid: 11223344
    }), false);
    assert.equal(shouldUseArchiveLikeForDynamic({
      dynId: '1100005',
      dynType: 'DYNAMIC_TYPE_OPUS',
      videoBvid: '',
      videoAid: 0
    }), false);
  });

  it('maps dynamic thumb error codes cleanly and resolves counts without double-counting on idempotent responses', () => {
    assert.equal(mapDynamicThumbErrorMessage({ ok: false, statusCode: 200, code: -101, message: '', raw: null }), '登录状态已过期，请重新登录');
    assert.equal(mapDynamicThumbErrorMessage({ ok: false, statusCode: 200, code: -111, message: '', raw: null }), '登录校验失效，请重新登录');
    assert.equal(mapDynamicThumbErrorMessage({ ok: false, statusCode: 412, code: -412, message: '', raw: null }), '点赞触发风控校验，请稍后重试');
    assert.equal(mapDynamicThumbErrorMessage({ ok: false, statusCode: 200, code: -352, message: '', raw: null }), '点赞触发风控校验，请稍后重试');
    assert.equal(mapDynamicThumbErrorMessage({ ok: false, statusCode: 200, code: -509, message: '', raw: null }), '操作太频繁，请稍后再试');
    assert.equal(mapDynamicThumbErrorMessage({ ok: false, statusCode: 200, code: 4100001, message: '', raw: null }), '动态参数异常，请刷新后重试');
    assert.equal(mapDynamicThumbErrorMessage({ ok: false, statusCode: 200, code: 4101131, message: '', raw: null }), '该动态不存在或已删除');
    assert.equal(mapDynamicThumbErrorMessage({ ok: false, statusCode: 0, code: -1, message: '', raw: null }), '网络异常，请检查网络后重试');
    assert.equal(mapDynamicThumbErrorMessage({ ok: false, statusCode: 200, code: 99999, message: '自定义风控提示', raw: null }), '自定义风控提示');

    assert.equal(computeResolvedLikeCount(false, 954, true, false), 955);
    assert.equal(computeResolvedLikeCount(true, 955, false, false), 954);
    assert.equal(computeResolvedLikeCount(true, 0, false, false), 0);
    assert.equal(computeResolvedLikeCount(false, 954, true, true), 954);
    assert.equal(computeResolvedLikeCount(true, 954, false, true), 954);
    assert.equal(computeResolvedLikeCount(true, 954, true, false), 954);
  });

  it('supports optimistic like rollback, PlayerPage/StoryPage/AudioPlayerPage bidirectional video sync, 15s guard & detail pubTime preservation', () => {
    const reg = new DynamicStatRegistry();
    reg.syncAccountMid(77);
    const avDyn = makeDyn({ id: 'dyn_av_1', videoBvid: 'BV1skyAz7EaS', videoAid: 11223344, likeCount: 954, isLiked: false });
    const fwdDyn = makeDyn({
      id: 'dyn_fwd_1',
      type: 'DYNAMIC_TYPE_FORWARD',
      videoBvid: '',
      videoAid: 0,
      origVideoBvid: 'BV1skyAz7EaS',
      origItem: avDyn,
      likeCount: 12,
      isLiked: false
    });
    const drawDyn = makeDyn({ id: 'dyn_draw_1', type: 'DYNAMIC_TYPE_DRAW', videoBvid: '', videoAid: 0, likeCount: 30, isLiked: false });
    reg.recordServerItems([avDyn, fwdDyn, drawDyn] as never, 1000);

    const prevMutAt = reg.getLikeMutatedAt('dyn_draw_1');
    assert.equal(prevMutAt, 0);
    reg.recordLikeMutation('dyn_draw_1', true, 31, 91, 6, drawDyn as never, 2000);
    assert.equal(reg.applyToItem(drawDyn as never).isLiked, true);
    assert.equal(reg.revertLikeMutation('dyn_draw_1', false, 30, prevMutAt, 2500), true);
    assert.equal(reg.applyToItem(drawDyn as never).isLiked, false);
    assert.equal(reg.applyToItem(drawDyn as never).likeCount, 30);
    assert.equal(reg.getLikeMutatedAt('dyn_draw_1'), 0);

    assert.equal(reg.syncVideoLikeState('BV1skyAz7EaS', 11223344, true, 1130, true, 5000), true);
    const syncedAv = reg.applyToItem(avDyn as never);
    assert.equal(syncedAv.isLiked, true);
    assert.equal(syncedAv.likeCount, 1130);
    assert.equal(reg.applyToItem(fwdDyn as never).isLiked, false);
    assert.equal(reg.applyToItem(drawDyn as never).isLiked, false);

    assert.equal(reg.syncVideoLikeState('BV1skyAz7EaS', 11223344, false, undefined, false, 8000), false);
    assert.equal(reg.applyToItem(avDyn as never).isLiked, true);

    assert.equal(reg.syncVideoLikeState('BV1skyAz7EaS', 11223344, false, undefined, false, 5000 + DYN_STAT_MUTATION_GUARD_MS + 100), true);
    const afterPassive = reg.applyToItem(avDyn as never);
    assert.equal(afterPassive.isLiked, false);
    assert.equal(afterPassive.likeCount, 1129);

    const detailDyn = makeDyn({ id: 'dyn_av_1', pubTime: '2026年12月15日 08:10', likeCount: 954, isLiked: false });
    const detailApplied = reg.applyToDetailItem(detailDyn as never);
    assert.equal(detailApplied.pubTime, '2026年12月15日 08:10');
    assert.equal(detailApplied.likeCount, 1129);
    assert.equal(detailApplied.isLiked, false);
  });

  it('locks down #435 wiring across BiliDynamicApi, BiliUserApi, DynamicTabPage, DynamicDetailPage, DynamicCardView, PlayerPage, StoryPage & AudioPlayerPage', () => {
    const dynApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliDynamicApi.ets'), 'utf8');
    const userApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliUserApi.ets'), 'utf8');
    const tabSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicTabPage.ets'), 'utf8');
    const detailSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicDetailPage.ets'), 'utf8');
    const cardSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicCardView.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const audioSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/listen/AudioPlayerPage.ets'), 'utf8');

    assert.equal(dynApiSrc.includes('shouldUseArchiveLikeForDynamic('), true);
    assert.equal(dynApiSrc.includes('BiliVideoActionApi.likeVideoDetailed('), true);
    assert.equal(dynApiSrc.includes('await BiliHttp.ensureBuvid();'), true);
    assert.equal(dynApiSrc.includes("'origin': 'https://t.bilibili.com'"), true);
    assert.equal(dynApiSrc.includes("BILI_VC_BASE + '/dynamic_like/v1/dynamic_like/thumb'"), true);
    assert.equal(userApiSrc.includes('static async thumbDynamicDetailed('), true);

    assert.equal(tabSrc.includes('BiliUserApi.thumbDynamicDetailed('), true);
    assert.equal(tabSrc.includes('DynamicStatStore.revertLikeMutation('), true);
    assert.equal(tabSrc.includes('computeResolvedLikeCount('), true);

    assert.equal(detailSrc.includes('BiliUserApi.thumbDynamicDetailed('), true);
    assert.equal(detailSrc.includes('DynamicStatStore.revertLikeMutation('), true);
    assert.equal(detailSrc.includes('DynamicStatStore.applyToDetailItem('), true);
    assert.equal(detailSrc.includes('StorageKeys.DYN_STAT_REV'), true);
    assert.equal(detailSrc.includes(".id('dynd_like_btn')"), true);

    assert.equal(cardSrc.includes('minHeight: this.actionDense(listCompact) ? 28 : 34'), true);
    assert.equal(cardSrc.includes("accessibilityText(this.curItem().isLiked ? '取消点赞' : '点赞')"), true);

    assert.equal(playerSrc.includes('DynamicStatStore.syncVideoLikeState('), true);
    assert.equal(storySrc.includes('DynamicStatStore.syncVideoLikeState('), true);
    assert.equal(audioSrc.includes('DynamicStatStore.syncVideoLikeState('), true);
  });
});

// ============================================================================
// Suite 90: Player Detail Season Compact Bar & Preview Toggle (#443)
// ============================================================================
describe('Suite 90: Player Detail Season Compact Bar & Preview Toggle (#443)', () => {
  it('resolves card mode, carousel skip guard, badge/title fallbacks and clamped progress text', () => {
    assert.equal(resolvePlayerSeasonCardMode(true), 'preview');
    assert.equal(resolvePlayerSeasonCardMode(false), 'compact');

    assert.equal(shouldBuildSeasonCarouselItems(true, 190), true);
    assert.equal(shouldBuildSeasonCarouselItems(true, 1), true);
    assert.equal(shouldBuildSeasonCarouselItems(true, 0), false);
    assert.equal(shouldBuildSeasonCarouselItems(true, Number.NaN), false);
    assert.equal(shouldBuildSeasonCarouselItems(false, 190), false);
    assert.equal(shouldBuildSeasonCarouselItems(false, 1), false);

    assert.equal(resolvePlayerSeasonBadgeText('', false), '合集');
    assert.equal(resolvePlayerSeasonBadgeText('  ', true), '正片');
    assert.equal(resolvePlayerSeasonBadgeText('直播回放', false), '直播回放');

    assert.equal(resolvePlayerSeasonDisplayTitle('', false), '视频合集');
    assert.equal(resolvePlayerSeasonDisplayTitle('   ', true), '番剧正片');
    assert.equal(resolvePlayerSeasonDisplayTitle('《飞车萌新避坑最新资讯》', false), '《飞车萌新避坑最新资讯》');

    assert.equal(formatPlayerSeasonProgressText(188, 190), '189/190');
    assert.equal(formatPlayerSeasonProgressText(-3, 190), '1/190');
    assert.equal(formatPlayerSeasonProgressText(999, 190), '190/190');
    assert.equal(formatPlayerSeasonProgressText(Number.NaN, 12), '1/12');
    assert.equal(formatPlayerSeasonProgressText(0, 0), '');

    assert.equal(formatPlayerSeasonPreviewToggleLabel(true), '简介预览：开');
    assert.equal(formatPlayerSeasonPreviewToggleLabel(false), '简介预览：关');
  });

  it('builds official compact bar view-model and click routing across UGC, Bangumi, Series and single-episode subscribe', () => {
    const ugcMulti = buildPlayerSeasonCompactViewModel('合集', '《飞车萌新避坑最新资讯》', false, 190, 188, false, true);
    assert.equal(ugcMulti.badge, '合集');
    assert.equal(ugcMulti.title, '《飞车萌新避坑最新资讯》');
    assert.equal(ugcMulti.progressText, '189/190');
    assert.equal(ugcMulti.trailing, 'progress');
    assert.equal(ugcMulti.rowAction, 'open_picker');
    assert.equal(ugcMulti.showInlineSubscribe, false);
    assert.ok(ugcMulti.accessibilityLabel.includes('189/190'));
    assert.ok(ugcMulti.accessibilityLabel.includes('展开选集列表'));

    const ugcSingle = buildPlayerSeasonCompactViewModel('合集', '单集追更合集', false, 1, 0, false, true);
    assert.equal(ugcSingle.trailing, 'subscribe');
    assert.equal(ugcSingle.rowAction, 'none');
    assert.equal(ugcSingle.showInlineSubscribe, true);
    assert.equal(ugcSingle.progressText, '共 1 集');

    const seriesMulti = buildPlayerSeasonCompactViewModel('直播回放', '每日开黑回放', false, 24, 2, true, false);
    assert.equal(seriesMulti.trailing, 'all');
    assert.equal(seriesMulti.rowAction, 'open_picker');
    assert.equal(seriesMulti.showInlineSubscribe, false);

    const seriesSingle = buildPlayerSeasonCompactViewModel('系列', '单条系列', false, 1, 0, true, false);
    assert.equal(seriesSingle.trailing, 'all');
    assert.equal(seriesSingle.rowAction, 'open_full_list');

    const bangumi = buildPlayerSeasonCompactViewModel('', '葬送的芙莉莲', true, 28, 11, false, false);
    assert.equal(bangumi.badge, '正片');
    assert.equal(bangumi.progressText, '12/28');
    assert.equal(bangumi.trailing, 'progress');
    assert.equal(bangumi.rowAction, 'open_picker');

    assert.equal(resolvePlayerSeasonCompactTrailing(1, false, false), 'count');
    assert.equal(resolvePlayerSeasonCompactRowAction(1, false, false), 'none');
  });

  it('defaults playerSeasonShowPreview to true in playback domain, syncs AppStorage & cloud backup, and enforces UI & search contracts (#443)', () => {
    const def = defaultAppSettings();
    assert.equal(def.playerSeasonShowPreview, true, 'must preserve existing preview card by default');
    assert.equal(classifyPrefsFieldDomain('playerSeasonShowPreview'), 'playback');
    const changed = computeChangedPrefsDomains(def, { ...def, playerSeasonShowPreview: false });
    assert.equal(changed.playback, true);
    assert.equal(changed.appearance, false);
    assert.equal(changed.danmaku, false);
    assert.equal(changed.filter, false);
    assert.equal(changed.general, false);
    assert.equal(changed.upRemarks, false);

    const item = SETTINGS_SEARCH_INDEX.find((it) => it.id === 'sr_player_season_preview');
    assert.ok(item !== undefined, 'SettingsRegistry must register sr_player_season_preview');
    assert.equal(item!.route, 'settings_player');
    assert.equal(item!.anchorId, 'season_preview');
    assert.equal(item!.basic, true);
    assert.ok(matchSettingsSearchRank(item!, '合集预览', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '精简横条', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '误滑', false, false) > 0);
    assert.ok(matchSettingsSearchRank(item!, '官方样式', false, false) > 0);

    const keysSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/StorageKeys.ets'), 'utf8');
    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    const backupSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsBackupHelper.ets'), 'utf8');
    const introSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerIntroTab.ets'), 'utf8');
    const epSheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerEpisodeShareSheets.ets'), 'utf8');
    const settingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPlayerPages.ets'), 'utf8');

    assert.equal(keysSrc.includes("PLAYER_SEASON_SHOW_PREVIEW: string = 'playerSeasonShowPreview'"), true);
    assert.equal(prefsSrc.includes("mergeBool('playerSeasonShowPreview', def.playerSeasonShowPreview)"), true);
    assert.equal(prefsSrc.includes('AppStorage.setOrCreate(StorageKeys.PLAYER_SEASON_SHOW_PREVIEW, cfg.playerSeasonShowPreview)'), true);
    assert.equal(prefsSrc.includes('static setPlayerSeasonShowPreview('), true);
    assert.equal(backupSrc.includes("'playerSeasonShowPreview'"), true);

    assert.equal(introSrc.includes('@StorageLink(StorageKeys.PLAYER_SEASON_SHOW_PREVIEW)'), true);
    assert.equal(introSrc.includes('shouldBuildSeasonCarouselItems(this.playerSeasonShowPreview'), true);
    assert.equal(introSrc.includes('if (this.playerSeasonShowPreview)'), true);
    assert.equal(introSrc.includes("'player_season_preview_card'"), true);
    assert.equal(introSrc.includes("'player_season_compact_bar'"), true);
    assert.equal(introSrc.includes("'player_season_compact_all_btn'"), true);
    assert.equal(introSrc.includes("'player_season_compact_subscribe_btn'"), true);

    assert.equal(epSheetSrc.includes('@StorageLink(StorageKeys.PLAYER_SEASON_SHOW_PREVIEW)'), true);
    assert.equal(epSheetSrc.includes("'player_episode_sheet_preview_toggle'"), true);
    assert.equal(epSheetSrc.includes('PrefsStore.setPlayerSeasonShowPreview('), true);

    assert.equal(settingsSrc.includes("'settings_player_season_preview_toggle'"), true);
    assert.equal(settingsSrc.includes("'settings_player_season_preview_toggle_simple'"), true);
    assert.equal(settingsSrc.includes("this.recordAnchor('season_preview', n)"), true);
  });
});

// ============================================================================
// Suite 91: Mine Page History Count Suppression (Shortcut Tile & Module Header, #453)
// ============================================================================
describe('Suite 91: Mine Page History Count Suppression (Shortcut Tile & Module Header, #453)', () => {
  it('suppresses history count display for all counts/hasMore while preserving exact counts on all other 8 shortcuts', () => {
    assert.equal(mineShortcutShowCount(MINE_SHORTCUT_HISTORY), false);
    for (const raw of [0, 1, 12, 100, -5, Number.NaN]) {
      for (const more of [false, true]) {
        assert.deepEqual(
          formatMineShortcutCountDisplay(MINE_SHORTCUT_HISTORY, raw, more),
          { showCount: false, count: 0, plusSign: false, unitText: '' }
        );
      }
    }
    const countedIds = [
      MINE_SHORTCUT_OFFLINE,
      MINE_SHORTCUT_AI,
      MINE_SHORTCUT_NOTES,
      MINE_SHORTCUT_FAVORITES,
      MINE_SHORTCUT_WATCH_LATER,
      MINE_SHORTCUT_BANGUMI,
      MINE_SHORTCUT_MESSAGES,
      MINE_SHORTCUT_FOLLOWING
    ];
    for (const id of countedIds) {
      assert.equal(mineShortcutShowCount(id), true, `shortcut ${id} should still show real total count`);
      const res = formatMineShortcutCountDisplay(id, 7, false);
      assert.equal(res.showCount, true);
      assert.equal(res.count, 7);
      assert.ok(res.unitText.length > 0);
    }
  });

  it('locks down MineShortcutTile showCount gating, wide/stacked equal-height strut, and MineTabPage historyModuleSection plain header', () => {
    const compSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/MineShortcutComponents.ets'), 'utf8');
    const mineSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/MineTabPage.ets'), 'utf8');

    assert.equal(compSrc.includes('@Prop showCount: boolean = true;'), true);
    assert.equal(compSrc.includes('if (this.showCount)'), true);
    assert.equal(compSrc.includes('Stack({ alignContent: Alignment.Start })'), true);
    assert.equal(compSrc.includes('.visibility(Visibility.Hidden)'), true);

    assert.equal(mineSrc.includes('showCount: this.shortcutShowCount(tileId),'), true);
    assert.equal(mineSrc.includes('historyCount'), false, 'MineTabPage must not retain fake preview-slice historyCount state');
    assert.equal(mineSrc.includes('historyHasMore'), false, 'MineTabPage must not retain fake historyHasMore count suffix state');

    const secStart = mineSrc.indexOf('historyModuleSection()');
    assert.ok(secStart >= 0);
    const secEnd = mineSrc.indexOf('bangumiModuleSection()', secStart);
    assert.ok(secEnd > secStart);
    const histSectionSrc = mineSrc.slice(secStart, secEnd);
    assert.equal(histSectionSrc.includes("Text('全部')"), true);
    assert.equal(histSectionSrc.includes("'全部 '"), false, 'historyModuleSection header must not append count/12+ after 全部');
  });
});

// ============================================================================
// Suite 92: Bottom-Bar Style Selection Reactivity, Theme Sync, OptionSheet & Sibling Parity (#442)
// ============================================================================
describe('Suite 92: Bottom-Bar Style Selection Reactivity, Theme Sync, OptionSheet & Sibling Parity (#442)', () => {
  it('tracks dock preset selection across all 4 built-in templates and custom states accurately', () => {
    const base = defaultAppSettings();
    assert.equal(detectDockPresetId(base), 'default');

    assert.equal(
      detectDockPresetId({
        ...base,
        dockCustomOn: true,
        dockBarAlign: 'split',
        dockTopItems: [],
        dockBottomSlots: ['orb:search', 'capsule']
      }),
      'right_hand'
    );
    assert.equal(
      detectDockPresetId({
        ...base,
        dockCustomOn: true,
        dockBarAlign: 'center',
        dockTopItems: ['search'],
        dockBottomSlots: ['capsule']
      }),
      'top_search'
    );
    assert.equal(
      detectDockPresetId({
        ...base,
        dockCustomOn: true,
        dockBarAlign: 'right',
        dockTopItems: ['search'],
        dockBottomSlots: ['capsule']
      }),
      'right_top_search'
    );
    assert.equal(
      detectDockPresetId({
        ...base,
        dockCustomOn: true,
        dockLabelMode: DOCK_LABEL_MODE_ICON_ONLY,
        dockBarAlign: 'right',
        dockTopItems: ['search'],
        dockBottomSlots: ['capsule']
      }),
      'custom'
    );
  });

  it('locks reactive theme/accent sync, shared helpers, spring animation & a11y across dock style & sibling visual settings (#442)', () => {
    const widgetsSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsWidgets.ets'),
      'utf8'
    );
    const appearSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsAppearancePages.ets'),
      'utf8'
    );
    const dockCustomSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDockCustomPage.ets'),
      'utf8'
    );
    const advVisualSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsAdvancedVisualPage.ets'),
      'utf8'
    );

    // 1. Shared reactive token/chip helpers + AnchorPopupOptions & OptionSheetContent parity
    assert.equal(widgetsSrc.includes('export function settingsReactiveChipBg('), true);
    assert.equal(widgetsSrc.includes('export function settingsReactiveChipFg('), true);
    assert.equal(widgetsSrc.includes('export function settingsReactiveOptionLabelColor('), true);
    assert.equal(widgetsSrc.includes('export function settingsReactiveOptionBg('), true);

    const popupStart = widgetsSrc.indexOf('export struct AnchorPopupOptions');
    const sheetStart = widgetsSrc.indexOf('export struct OptionSheetContent');
    const chipStart = widgetsSrc.indexOf('export struct SettingsChipSelectorRow');
    assert.ok(popupStart > 0 && sheetStart > popupStart && chipStart > sheetStart);

    const popupStruct = widgetsSrc.slice(popupStart, sheetStart);
    assert.equal(popupStruct.includes("@StorageLink('pureBlackDark') pureBlackDark: boolean = false;"), true);
    assert.equal(popupStruct.includes('this.labelColor(this.selectedId === opt.id)'), true);
    assert.equal(popupStruct.includes(".accessibilityText(opt.label + (this.selectedId === opt.id ? '，已选中' : ''))"), true);

    const sheetStruct = widgetsSrc.slice(sheetStart, chipStart);
    assert.equal(sheetStruct.includes("@StorageLink('themeDark') themeDark: boolean = false;"), true);
    assert.equal(sheetStruct.includes("@StorageLink('pureBlackDark') pureBlackDark: boolean = false;"), true);
    assert.equal(sheetStruct.includes("@StorageLink('accentRev') accentRev: number = 0;"), true);
    assert.equal(sheetStruct.includes('this.rowLabelColor(this.selectedId === opt.id)'), true);
    assert.equal(sheetStruct.includes('this.rowBgColor(this.selectedId === opt.id)'), true);
    assert.equal(sheetStruct.includes(".accessibilityText(opt.label + (this.selectedId === opt.id ? '，已选中' : ''))"), true);

    // 2. SettingsAppearancePages keeps pureBlackDark + dockOffsetSlider resync + reactive animated offset/font/ui chips
    assert.equal(appearSrc.includes("@StorageLink('pureBlackDark') pureBlackDark: boolean = false;"), true);
    assert.equal(appearSrc.includes('if (!this.dockOffsetSliding) {'), true);
    assert.equal(appearSrc.includes('this.presetChipBg(this.dockOffsetSlider === p.offsetVp)'), true);
    assert.equal(appearSrc.includes('this.presetChipFg(this.dockOffsetSlider === p.offsetVp)'), true);
    assert.equal(appearSrc.includes('this.presetChipBg(this.cfg.fontScale !== FONT_SCALE_SYSTEM'), true);
    assert.equal(appearSrc.includes('this.presetChipBg(this.cfg.uiScale !== UI_SCALE_SYSTEM'), true);
    assert.equal(appearSrc.includes(".accessibilityText(p.label + (this.dockOffsetSlider === p.offsetVp ? '，已选中' : ''))"), true);

    // 3. SettingsDockCustomPage keeps zero pass-by-value chipSelectorRow and upgrades offset/target/preset chips
    assert.equal(dockCustomSrc.includes('chipSelectorRow('), false);
    assert.equal(dockCustomSrc.includes('this.tweakChipBg(this.dockOffsetDraft === p.offsetVp)'), true);
    assert.equal(dockCustomSrc.includes('this.tweakChipFg(this.dockOffsetDraft === p.offsetVp)'), true);
    assert.equal(dockCustomSrc.includes('this.tweakChipBg(this.addTarget === opt.id)'), true);
    assert.equal(dockCustomSrc.includes(".accessibilityText(p.label + (this.dockOffsetDraft === p.offsetVp ? '，已选中' : ''))"), true);
    assert.equal(dockCustomSrc.includes(".accessibilityText(item.title + (this.currentPresetId() === item.id ? '，已选中' : ''))"), true);

    // 4. Sibling SettingsAdvancedVisualPage shares the exact same reactive chip + pureBlackDark + slider resync contract
    assert.equal(advVisualSrc.includes("@StorageLink('pureBlackDark') pureBlackDark: boolean = false;"), true);
    assert.equal(advVisualSrc.includes('if (!this.dockGlowSliding) {'), true);
    assert.equal(advVisualSrc.includes('this.glowPresetChipBg(this.dockGlowSlider === p.strength)'), true);
    assert.equal(advVisualSrc.includes('this.glowPresetChipFg(this.dockGlowSlider === p.strength)'), true);
    assert.equal(advVisualSrc.includes(".accessibilityText(p.label + (this.dockGlowSlider === p.strength ? '，已选中' : ''))"), true);
  });
});

// ============================================================================
// Suite 93: Minimal Center Play Button Glyph-Contour Shadow & Zero Box-Shadow Guard (#451)
// ============================================================================
describe('Suite 93: Minimal Center Play Button Glyph-Contour Shadow & Zero Box-Shadow Guard (#451)', () => {
  it('defines a valid vp-unit glyph shadow spec with only SDK-supported symbolShadow keys', () => {
    const spec = videoMinimalSymbolShadowSpec();
    assert.equal(Number.isFinite(spec.radius) && spec.radius > 0 && spec.radius <= 10, true);
    assert.equal(spec.offsetX, 0);
    assert.equal(Number.isFinite(spec.offsetY) && spec.offsetY >= 0 && spec.offsetY <= 4, true);
    assert.match(spec.color, /^#[0-9A-Fa-f]{8}$/);
    const keys = Object.keys(spec).sort();
    assert.deepEqual(keys, ['color', 'offsetX', 'offsetY', 'radius'],
      'SymbolGlyph.symbolShadow only supports radius/color/offsetX/offsetY (no fill/type/ColoringStrategy)');
  });

  it('wires PlayerPage and StoryPage minimal center play buttons to .symbolShadow(Mat.videoMinimalSymbolShadow()) without box shadow', () => {
    const matSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/Mat.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');

    assert.equal(matSrc.includes('static videoMinimalSymbolShadow(): ShadowOptions'), true);
    assert.equal(matSrc.includes('videoMinimalSymbolShadowSpec()'), true);

    const pStart = playerSrc.indexOf('playerCenterPlayOrb(inScope: boolean)');
    const pEnd = playerSrc.indexOf('playerCenterPlayTabBar()', pStart);
    assert.ok(pStart >= 0 && pEnd > pStart);
    const pBlock = playerSrc.slice(pStart, pEnd);
    const pMinEnd = pBlock.indexOf('} else {');
    assert.ok(pMinEnd > 0);
    const pMinimalBlock = pBlock.slice(0, pMinEnd);
    const pOrbBlock = pBlock.slice(pMinEnd);
    assert.equal(pMinimalBlock.includes('.symbolShadow(Mat.videoMinimalSymbolShadow())'), true);
    assert.equal(pMinimalBlock.includes('.shadow('), false, 'PlayerPage minimal play triangle must never call box .shadow()');
    assert.equal(pMinimalBlock.includes('.clip(false)'), true);
    assert.equal(pMinimalBlock.includes("'player_center_play_minimal'"), true);
    assert.equal(pOrbBlock.includes("'player_center_play_orb'"), true);
    assert.equal(pOrbBlock.includes('.borderRadius(31)'), true, 'PlayerPage default orb must remain circular');

    const sStart = storySrc.indexOf('storyCenterPlayOrb(inScope: boolean)');
    const sEnd = storySrc.indexOf('storyCenterPlayTabBar()', sStart);
    assert.ok(sStart >= 0 && sEnd > sStart);
    const sBlock = storySrc.slice(sStart, sEnd);
    const sMinEnd = sBlock.indexOf('} else {');
    assert.ok(sMinEnd > 0);
    const sMinimalBlock = sBlock.slice(0, sMinEnd);
    const sOrbBlock = sBlock.slice(sMinEnd);
    assert.equal(sMinimalBlock.includes('.symbolShadow(Mat.videoMinimalSymbolShadow())'), true);
    assert.equal(sMinimalBlock.includes('.shadow('), false, 'StoryPage minimal play triangle must never call box .shadow()');
    assert.equal(sMinimalBlock.includes('.clip(false)'), true);
    assert.equal(sMinimalBlock.includes("'story_center_play_minimal'"), true);
    assert.equal(sOrbBlock.includes("'story_center_play_orb'"), true);
    assert.equal(sOrbBlock.includes('.borderRadius(36)'), true, 'StoryPage default orb must remain circular');
  });

  it('forbids calling rectangular box .shadow() directly on any SymbolGlyph across entry/src/main/ets (#451)', () => {
    const violations: string[] = [];
    const walk = (dir: string): void => {
      for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
        const full = path.join(dir, ent.name);
        if (ent.isDirectory()) {
          walk(full);
        } else if (ent.isFile() && ent.name.endsWith('.ets')) {
          const lines = fs.readFileSync(full, 'utf8').split(/\r?\n/);
          for (let i = 0; i < lines.length; i++) {
            if (!lines[i].includes('SymbolGlyph(')) {
              continue;
            }
            for (let j = i + 1; j < lines.length; j++) {
              const trimmed = lines[j].trim();
              if (trimmed === '') {
                continue;
              }
              if (!trimmed.startsWith('.')) {
                break;
              }
              if (trimmed.startsWith('.shadow(')) {
                violations.push(`${path.relative(REPO_ROOT, full)}:${j + 1}`);
              }
            }
          }
        }
      }
    };
    walk(path.join(REPO_ROOT, 'entry/src/main/ets'));
    assert.deepEqual(violations, [], 'SymbolGlyph must use .symbolShadow(...) instead of rectangular .shadow(...)');
  });
});

// ============================================================================
// Suite 94: Cross-Video CC Subtitle On/Off Persistence & External Sync Across Player & Story (#452)
// ============================================================================
describe('Suite 94: Cross-Video CC Subtitle On/Off Persistence & External Sync Across Player & Story (#452)', () => {
  const sampleTracks = [
    { id: 'sub_zh', lan: 'ai-zh', lanDoc: '中文（自动生成）', url: 'https://example.com/zh.json' },
    { id: 'sub_en', lan: 'en-US', lanDoc: 'English', url: 'https://example.com/en.json' }
  ];

  it('persists global subtitleOn=false on explicit close and subtitleOn=true on valid track selection, while guarding OOB and missing ASR cache', () => {
    assert.deepEqual(
      playerResolveSubtitleGlobalPersistence(-1, 2, false, false, true),
      { nextGlobalSubtitleOn: false, shouldPersist: true }
    );
    assert.deepEqual(
      playerResolveSubtitleGlobalPersistence(-1, 2, false, false, false),
      { nextGlobalSubtitleOn: false, shouldPersist: false }
    );
    assert.deepEqual(
      playerResolveSubtitleGlobalPersistence(-1, 0, false, false, true),
      { nextGlobalSubtitleOn: false, shouldPersist: true }
    );

    assert.deepEqual(
      playerResolveSubtitleGlobalPersistence(1, 2, false, false, false),
      { nextGlobalSubtitleOn: true, shouldPersist: true }
    );
    assert.deepEqual(
      playerResolveSubtitleGlobalPersistence(0, 2, false, false, true),
      { nextGlobalSubtitleOn: true, shouldPersist: false }
    );

    assert.deepEqual(
      playerResolveSubtitleGlobalPersistence(2, 3, true, true, false),
      { nextGlobalSubtitleOn: true, shouldPersist: true }
    );
    assert.deepEqual(
      playerResolveSubtitleGlobalPersistence(2, 3, true, false, false),
      { nextGlobalSubtitleOn: false, shouldPersist: false }
    );
    assert.deepEqual(
      playerResolveSubtitleGlobalPersistence(2, 3, true, false, true),
      { nextGlobalSubtitleOn: true, shouldPersist: false }
    );

    assert.deepEqual(
      playerResolveSubtitleGlobalPersistence(5, 2, false, false, true),
      { nextGlobalSubtitleOn: true, shouldPersist: false }
    );
    assert.deepEqual(
      playerResolveSubtitleGlobalPersistence(0, 0, false, false, false),
      { nextGlobalSubtitleOn: false, shouldPersist: false }
    );
  });

  it('suppresses self-triggered playbackRev re-entrancy while syncing external global subtitle changes and resetting userPickedManually', () => {
    const selfClose = playerResolveSubtitleExternalSync(false, 'zh', false, -1, true, true, false, 'zh');
    assert.equal(selfClose.subOnChanged, false);
    assert.equal(selfClose.shouldClearCurrent, false);
    assert.equal(selfClose.shouldAutoApply, false);
    assert.equal(selfClose.nextUserPickedManually, true);

    const selfPickEn = playerResolveSubtitleExternalSync(true, 'zh', true, 1, true, true, true, 'zh');
    assert.equal(selfPickEn.subOnChanged, false);
    assert.equal(selfPickEn.shouldAutoApply, false);
    assert.equal(selfPickEn.nextSubtitleOn, true);

    const extOff = playerResolveSubtitleExternalSync(true, 'zh', true, 0, false, true, false, 'zh');
    assert.deepEqual(extOff, {
      subOnChanged: true,
      subPrefChanged: false,
      nextSubtitleOn: false,
      nextLastGlobalSubtitleOn: false,
      nextLastSubtitlePref: 'zh',
      nextUserPickedManually: false,
      shouldClearCurrent: true,
      shouldAutoApply: false
    });

    const extOnLoaded = playerResolveSubtitleExternalSync(false, 'zh', false, -1, true, true, true, 'zh');
    assert.deepEqual(extOnLoaded, {
      subOnChanged: true,
      subPrefChanged: false,
      nextSubtitleOn: true,
      nextLastGlobalSubtitleOn: true,
      nextLastSubtitlePref: 'zh',
      nextUserPickedManually: false,
      shouldClearCurrent: false,
      shouldAutoApply: true
    });

    const extOnPending = playerResolveSubtitleExternalSync(false, 'zh', false, -1, true, false, true, 'zh');
    assert.equal(extOnPending.nextUserPickedManually, false);
    assert.equal(extOnPending.shouldAutoApply, false);
    assert.equal(shouldApplyAutoSubtitleOnMeta(extOnPending.nextUserPickedManually, extOnPending.nextSubtitleOn, -1), true);

    const prefAuto = playerResolveSubtitleExternalSync(true, 'zh', true, 0, false, true, true, 'first');
    assert.equal(prefAuto.subPrefChanged, true);
    assert.equal(prefAuto.shouldAutoApply, true);
    const prefManual = playerResolveSubtitleExternalSync(true, 'zh', true, 1, true, true, true, 'first');
    assert.equal(prefManual.shouldAutoApply, false);
  });

  it('simulates full cross-video CC close -> next video stays closed -> manual re-open -> respects subtitlePref=manual', () => {
    let persistedSubtitleOn = true;
    let persistedPref = 'zh';

    assert.equal(shouldApplyAutoSubtitleOnMeta(false, persistedSubtitleOn, -1), true);
    assert.equal(BiliVideoApi.pickAutoSubtitleIndex(sampleTracks, persistedPref), 0);

    const closeDec = playerResolveSubtitleGlobalPersistence(-1, sampleTracks.length, false, false, persistedSubtitleOn);
    assert.equal(closeDec.shouldPersist, true);
    persistedSubtitleOn = closeDec.nextGlobalSubtitleOn;
    assert.equal(persistedSubtitleOn, false);

    assert.equal(shouldApplyAutoSubtitleOnMeta(false, persistedSubtitleOn, -1), false);

    const openDec = playerResolveSubtitleGlobalPersistence(1, sampleTracks.length, false, false, persistedSubtitleOn);
    assert.equal(openDec.shouldPersist, true);
    persistedSubtitleOn = openDec.nextGlobalSubtitleOn;
    assert.equal(persistedSubtitleOn, true);

    assert.equal(shouldApplyAutoSubtitleOnMeta(false, persistedSubtitleOn, -1), true);
    assert.equal(BiliVideoApi.pickAutoSubtitleIndex(sampleTracks, persistedPref), 0);

    persistedPref = 'manual';
    assert.equal(BiliVideoApi.pickAutoSubtitleIndex(sampleTracks, persistedPref), -1);
  });

  it('locks down #452 unified persistence wiring, ASR early-return guards, toast copy & QA IDs across PlayerPage and StorySubtitleView', () => {
    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const storySubViewSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StorySubtitleView.ets'), 'utf8');
    const subSheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerSubtitleSheet.ets'), 'utf8');
    const dmSettingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDanmakuPage.ets'), 'utf8');
    const regSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsRegistry.ets'), 'utf8');

    assert.equal(prefsSrc.includes('static setSubtitleOn(enabled: boolean): void'), true);
    assert.equal(prefsSrc.includes('static setStorySubtitleOn(enabled: boolean): void'), true);

    // PlayerPage wiring & self-reentrancy ordering
    assert.equal(playerSrc.includes('playerResolveSubtitleGlobalPersistence'), true);
    assert.equal(playerSrc.includes('playerResolveSubtitleExternalSync'), true);
    assert.equal(playerSrc.includes('PrefsStore.setSubtitleOn('), true);
    assert.equal(playerSrc.includes("'已关闭当前视频字幕'"), false, 'closing CC subtitles now persists globally and must not say current-video-only');

    const helperStart = playerSrc.indexOf('private persistGlobalSubtitleOn(');
    assert.ok(helperStart >= 0, 'PlayerPage must define persistGlobalSubtitleOn helper');
    const helperBlock = playerSrc.slice(helperStart, helperStart + 360);
    const assignIdx = helperBlock.indexOf('this.lastGlobalSubtitleOn = enabled;');
    const saveIdx = helperBlock.indexOf('PrefsStore.setSubtitleOn(enabled);');
    assert.ok(assignIdx >= 0 && saveIdx > assignIdx, 'lastGlobalSubtitleOn must be aligned before PrefsStore.setSubtitleOn');

    const selStart = playerSrc.indexOf('private async selectSubtitleTrack(');
    assert.ok(selStart >= 0);
    const selEnd = playerSrc.indexOf('private async selectSecondarySubtitleTrack(', selStart);
    const selBlock = playerSrc.slice(selStart, selEnd);
    const asrCheckIdx = selBlock.indexOf('if (cues.length === 0)');
    const asrToastIdx = selBlock.indexOf('本地转写缓存不可用');
    assert.ok(asrCheckIdx >= 0 && asrToastIdx > asrCheckIdx);
    const beforeAsrCheck = selBlock.slice(0, asrCheckIdx);
    assert.equal(beforeAsrCheck.includes('this.subtitleOn = true;'), false, 'must not flip subtitleOn=true before verifying ASR cues exist');

    // Cross-ticket #452 + #455 fusion: StorySubtitleController shares the exact same state machine & ASR guard
    assert.equal(storySubViewSrc.includes('playerResolveSubtitleGlobalPersistence'), true);
    assert.equal(storySubViewSrc.includes('playerResolveSubtitleExternalSync'), true);
    assert.equal(storySubViewSrc.includes('PrefsStore.setStorySubtitleOn('), true);
    assert.equal(storySubViewSrc.includes("'已关闭当前视频字幕'"), false, 'Story subtitle sheet close must persist storySubtitleOn too');

    const stHelperStart = storySubViewSrc.indexOf('private persistStorySubtitlePref(');
    assert.ok(stHelperStart >= 0);
    const stHelperBlock = storySubViewSrc.slice(stHelperStart, stHelperStart + 260);
    assert.ok(
      stHelperBlock.indexOf('this.lastPrefsStorySubtitleOn = on;') >= 0 &&
      stHelperBlock.indexOf('PrefsStore.setStorySubtitleOn(on);') > stHelperBlock.indexOf('this.lastPrefsStorySubtitleOn = on;')
    );

    const stSelStart = storySubViewSrc.indexOf('async selectPrimaryTrack(');
    const stSelEnd = storySubViewSrc.indexOf('async selectSecondaryTrack(', stSelStart);
    const stSelBlock = storySubViewSrc.slice(stSelStart, stSelEnd);
    const stAsrCheckIdx = stSelBlock.indexOf('if (cues.length === 0)');
    assert.ok(stAsrCheckIdx >= 0);
    assert.equal(stSelBlock.slice(0, stAsrCheckIdx).includes('this.model.subtitleOn = true;'), false);

    // Stable cross-page unique QA IDs and settings search keywords
    assert.equal(subSheetSrc.includes("story_sub_sheet_close_btn") && subSheetSrc.includes("sub_sheet_close_btn"), true);
    assert.equal(subSheetSrc.includes("story_sub_sheet_auto_toggle") && subSheetSrc.includes("sub_sheet_auto_on_toggle"), true);
    assert.equal(dmSettingsSrc.includes(".id('settings_danmaku_subtitle_on')"), true);
    assert.equal(regSrc.includes('关闭字幕'), true);
  });
});

// ============================================================================
// Suite 95: Story Mode CC Subtitle Placement, Entry Arbitration, LRU Cache & Settings Wiring (#455)
// ============================================================================
describe('Suite 95: Story Mode CC Subtitle Placement, Entry Arbitration, LRU Cache & Settings Wiring (#455)', () => {
  it('computes collision-free subtitle placement across 9:16 portrait, 16:9 letterbox, 1:1 square, pure immersive, Pura X, foldable & tablet', () => {
    const phonePortrait = storyComputeSubtitlePlacement({
      stageW: 390,
      stageH: 844,
      renderW: 390,
      renderH: 693,
      shiftUpVp: 35,
      topInset: 40,
      bottomInset: 20,
      aspectMode: 'fit',
      vrActive: false,
      pureImmersiveMode: false,
      compactViewport: false,
      ultraShortViewport: false,
      hasBottomNotice: false,
      actionRailBottomVp: 102,
      actionRailHeightVp: 264,
      actionRailWidthVp: 58,
      actionRailLeftSide: false,
      subtitleBottomOffset: 6,
      subtitleBottomOffsetFs: 9
    });
    assert.equal(phonePortrait.anchoredToVideoFrame, false);
    assert.ok(phonePortrait.bottomPadVp >= 180, 'Must clear bottom metadata + progress bar on 9:16 portrait');
    assert.equal(phonePortrait.leftPadVp, 12);
    assert.ok(phonePortrait.rightPadVp >= 64, 'Must reserve right side padding to avoid right action rail overlap');
    assert.equal(phonePortrait.fontBoostVp, 0);

    const phonePortraitLeftGrip = storyComputeSubtitlePlacement({
      stageW: 390,
      stageH: 844,
      renderW: 390,
      renderH: 693,
      shiftUpVp: 35,
      topInset: 40,
      bottomInset: 20,
      aspectMode: 'fit',
      vrActive: false,
      pureImmersiveMode: false,
      compactViewport: false,
      ultraShortViewport: false,
      hasBottomNotice: true,
      actionRailBottomVp: 102,
      actionRailHeightVp: 264,
      actionRailWidthVp: 58,
      actionRailLeftSide: true,
      subtitleBottomOffset: 6,
      subtitleBottomOffsetFs: 9
    });
    assert.ok(phonePortraitLeftGrip.bottomPadVp > phonePortrait.bottomPadVp, 'Extra notice badge lifts floor cleanly');
    assert.ok(phonePortraitLeftGrip.leftPadVp >= 64);
    assert.equal(phonePortraitLeftGrip.rightPadVp, 12);

    const fillLow = storyComputeSubtitlePlacement({
      stageW: 390, stageH: 844, renderW: 390, renderH: 844, shiftUpVp: 0,
      topInset: 40, bottomInset: 20, aspectMode: 'fill', vrActive: false,
      pureImmersiveMode: false, compactViewport: false, ultraShortViewport: false,
      hasBottomNotice: false, actionRailBottomVp: 102, actionRailHeightVp: 264,
      actionRailWidthVp: 58, actionRailLeftSide: false, subtitleBottomOffset: 6, subtitleBottomOffsetFs: 9
    });
    const fillHigh = storyComputeSubtitlePlacement({
      stageW: 390, stageH: 844, renderW: 390, renderH: 844, shiftUpVp: 0,
      topInset: 40, bottomInset: 20, aspectMode: 'fill', vrActive: false,
      pureImmersiveMode: false, compactViewport: false, ultraShortViewport: false,
      hasBottomNotice: false, actionRailBottomVp: 102, actionRailHeightVp: 264,
      actionRailWidthVp: 58, actionRailLeftSide: false, subtitleBottomOffset: 24, subtitleBottomOffsetFs: 9
    });
    assert.ok(fillHigh.bottomPadVp > fillLow.bottomPadVp + 80, 'User subtitleBottomOffset slider must visibly lift Story subtitles');
    assert.ok(fillHigh.bottomPadVp <= 844 - 40 - 52 - 56, 'Must never invade top bar');

    const phoneLandscapeVid = storyComputeSubtitlePlacement({
      stageW: 390, stageH: 844, renderW: 390, renderH: 219.4, shiftUpVp: 48,
      topInset: 40, bottomInset: 20, aspectMode: 'fit', vrActive: false,
      pureImmersiveMode: false, compactViewport: false, ultraShortViewport: false,
      hasBottomNotice: false, actionRailBottomVp: 86, actionRailHeightVp: 264,
      actionRailWidthVp: 58, actionRailLeftSide: false, subtitleBottomOffset: 6, subtitleBottomOffsetFs: 9
    });
    assert.equal(phoneLandscapeVid.anchoredToVideoFrame, true);
    assert.ok(phoneLandscapeVid.bottomPadVp >= 365, 'Must float inside 16:9 frame bottom (above action rail at 350 and landscape fs btn)');
    assert.equal(phoneLandscapeVid.leftPadVp, 12, 'No asymmetric squeeze when sitting above action rail');
    assert.equal(phoneLandscapeVid.rightPadVp, 12);

    const pureImm = storyComputeSubtitlePlacement({
      stageW: 390, stageH: 844, renderW: 390, renderH: 844, shiftUpVp: 0,
      topInset: 40, bottomInset: 20, aspectMode: 'fill', vrActive: false,
      pureImmersiveMode: true, compactViewport: false, ultraShortViewport: false,
      hasBottomNotice: false, actionRailBottomVp: 102, actionRailHeightVp: 264,
      actionRailWidthVp: 58, actionRailLeftSide: false, subtitleBottomOffset: 6, subtitleBottomOffsetFs: 9
    });
    assert.ok(pureImm.bottomPadVp < 80 && pureImm.bottomPadVp >= 36);
    assert.equal(pureImm.leftPadVp, 12);
    assert.equal(pureImm.rightPadVp, 12);

    const puraX = storyComputeSubtitlePlacement({
      stageW: 326, stageH: 326, renderW: 326, renderH: 326, shiftUpVp: 0,
      topInset: 28, bottomInset: 12, aspectMode: 'fit', vrActive: false,
      pureImmersiveMode: false, compactViewport: true, ultraShortViewport: true,
      hasBottomNotice: false, actionRailBottomVp: 66, actionRailHeightVp: 162,
      actionRailWidthVp: 50, actionRailLeftSide: false, subtitleBottomOffset: 6, subtitleBottomOffsetFs: 9
    });
    assert.ok(puraX.bottomPadVp >= 120 && puraX.bottomPadVp <= 190);
    assert.ok(puraX.rightPadVp >= 56);

    const foldable = storyComputeSubtitlePlacement({
      stageW: 710, stageH: 760, renderW: 427.5, renderH: 760, shiftUpVp: 0,
      topInset: 36, bottomInset: 20, aspectMode: 'fit', vrActive: false,
      pureImmersiveMode: false, compactViewport: false, ultraShortViewport: false,
      hasBottomNotice: false, actionRailBottomVp: 102, actionRailHeightVp: 264,
      actionRailWidthVp: 58, actionRailLeftSide: false, subtitleBottomOffset: 6, subtitleBottomOffsetFs: 9
    });
    assert.equal(foldable.leftPadVp, foldable.rightPadVp, 'Large screen (>=600vp) must stay symmetrically centered');
    assert.ok(foldable.leftPadVp >= 64);

    const tablet = storyComputeSubtitlePlacement({
      stageW: 1100, stageH: 720, renderW: 1100, renderH: 618.75, shiftUpVp: 40,
      topInset: 32, bottomInset: 18, aspectMode: 'fit', vrActive: false,
      pureImmersiveMode: false, compactViewport: false, ultraShortViewport: false,
      hasBottomNotice: false, actionRailBottomVp: 100, actionRailHeightVp: 264,
      actionRailWidthVp: 58, actionRailLeftSide: false, subtitleBottomOffset: 6, subtitleBottomOffsetFs: 14
    });
    assert.equal(tablet.fontBoostVp, 2);
    assert.equal(tablet.leftPadVp, tablet.rightPadVp);
  });

  it('arbitrates Story top-bar subtitle pill visibility, width overflow, tap/long-press actions & status labels', () => {
    assert.equal(storyTopBarFitsSubtitlePill(390, false, false, true), true);
    assert.equal(storyTopBarFitsSubtitlePill(360, false, false, true), true);
    assert.equal(storyTopBarFitsSubtitlePill(326, false, false, true), true);
    assert.equal(storyTopBarFitsSubtitlePill(326, true, true, true), false, 'Extreme narrow + VR + Audio overflows cleanly to More sheet');

    assert.equal(storyShouldShowTopSubtitlePill('off', true, 390, false, false, true), false);
    assert.equal(storyShouldShowTopSubtitlePill('has_sub', false, 390, false, false, true), false);
    assert.equal(storyShouldShowTopSubtitlePill('has_sub', true, 390, false, false, true), true);
    assert.equal(storyShouldShowTopSubtitlePill('all', false, 390, false, false, true), true);
    assert.equal(storyShouldShowTopSubtitlePill('fullscreen', false, 390, false, false, true), true);

    assert.equal(storyTopSubtitlePillLabel(true, 390), '转写中');
    assert.equal(storyTopSubtitlePillLabel(false, 326), 'CC');
    assert.equal(storyTopSubtitlePillLabel(false, 390), '字幕');

    const tracks = [
      { id: '1', lan: 'en-US', lanDoc: '英语', url: 'https://sub/en.json' },
      { id: '2', lan: 'zh-CN', lanDoc: '中文（简体）', url: 'https://sub/zh.json' }
    ];
    const tapOn = storyResolveSubtitleBtnAction('tap', 'toggle', false, false, -1, tracks, 'zh', -1, false);
    assert.equal(tapOn.kind, 'turn_on');
    assert.equal(tapOn.trackIdx, 1);

    const tapOff = storyResolveSubtitleBtnAction('tap', 'toggle', false, true, 1, tracks, 'zh', 1, false);
    assert.equal(tapOff.kind, 'turn_off');

    const longPressMenu = storyResolveSubtitleBtnAction('long_press', 'toggle', false, true, 1, tracks, 'zh', 1, false);
    assert.equal(longPressMenu.kind, 'open_menu');

    const noTrackTap = storyResolveSubtitleBtnAction('tap', 'toggle', false, false, -1, [], 'zh', -1, true);
    assert.equal(noTrackTap.kind, 'open_menu');

    assert.equal(storySubtitleStatusText(false, '', true, 1, tracks, true), '已开启 · 中文（简体）');
    assert.equal(storySubtitleStatusText(false, '', false, -1, tracks, false), '已关闭 · 发现 2 条字幕轨');
    assert.ok(storySubtitleStatusText(true, '识别中...', false, -1, [], true).includes('识别中'));
  });

  it('bounds StorySubtitleCache LRU eviction and preserves zero-network hit on swipe-back', () => {
    const cache = new StorySubtitleCache(4, 4);
    for (let i = 0; i < 6; i++) {
      cache.setMeta('BV' + i + '_1', { tracks: [{ id: String(i), lan: 'zh-CN', lanDoc: '中文', url: 'u' + i }], is360: false });
      cache.setCues('u' + i, [{ fromSec: 0, toSec: 2, content: 'line ' + i }]);
    }
    assert.equal(cache.metaSize(), 4);
    assert.equal(cache.cueSize(), 4);
    assert.equal(cache.getMeta('BV0_1'), null);
    assert.equal(cache.getMeta('BV1_1'), null);
    assert.ok(cache.getMeta('BV2_1') !== null);
    cache.setMeta('BV6_1', { tracks: [], is360: true });
    assert.ok(cache.getMeta('BV2_1') !== null);
    assert.equal(cache.getMeta('BV3_1'), null);
    cache.clear();
    assert.equal(cache.metaSize(), 0);
    assert.equal(cache.cueSize(), 0);
  });

  it('enforces whole-repo Story CC subtitle wiring across PrefsStore, PrefsDomains, PrefsBackupHelper, StoryPage, StoryMoreSheet, PlayerSubtitleSheet & Settings (#455)', () => {
    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    const domainSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsDomains.ets'), 'utf8');
    const backupSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsBackupHelper.ets'), 'utf8');
    const keysSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/StorageKeys.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const moreSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryMoreSheet.ets'), 'utf8');
    const subViewSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StorySubtitleView.ets'), 'utf8');
    const subSheetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerSubtitleSheet.ets'), 'utf8');
    const dmSettingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDanmakuPage.ets'), 'utf8');
    const regSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsRegistry.ets'), 'utf8');

    assert.equal(prefsSrc.includes('storySubtitleOn: boolean;'), true);
    assert.equal(prefsSrc.includes('storySubtitleOn: true,'), true);
    assert.equal(prefsSrc.includes("mergeBool('storySubtitleOn', out.subtitleOn)"), true);
    assert.equal(prefsSrc.includes('StorageKeys.STORY_SUBTITLE_ON'), true);
    assert.equal(domainSrc.includes("'storySubtitleOn'"), true);
    assert.equal(backupSrc.includes("'storySubtitleOn'"), true);
    assert.equal(keysSrc.includes("STORY_SUBTITLE_ON: string = 'storySubtitleOn'"), true);

    assert.equal(storySrc.includes('StoryTopSubtitlePill({'), true);
    assert.equal(storySrc.includes('StorySubtitleOverlay({'), true);
    assert.equal(storySrc.includes('StorySubtitleSheetHost({'), true);
    assert.equal(storySrc.includes('this.subCtrl.syncAtMs('), true);
    assert.equal(storySrc.includes('this.subCtrl.resetForSlide('), true);
    assert.equal(storySrc.includes('this.subCtrl.dispose();'), true);
    assert.equal(storySrc.includes('this.subtitleSheetOpen'), true);

    // Ensure isAnyStorySheetOpen includes subtitleSheetOpen & #434 slider guard remains intact
    const anySheetStart = storySrc.indexOf('private isAnyStorySheetOpen(): boolean');
    assert.ok(anySheetStart >= 0);
    assert.equal(storySrc.slice(anySheetStart, anySheetStart + 260).includes('this.subtitleSheetOpen'), true);
    assert.equal(storySrc.includes('shouldAcceptSimpleSliderEnd(wasSeeking)'), true);

    assert.equal(moreSrc.includes("id('story_more_subtitle_btn')"), true);
    assert.equal(subViewSrc.includes("btnId: 'story_subtitle_btn'"), true);
    assert.equal(subViewSrc.includes("id('story_subtitle_overlay')"), true);
    assert.equal(subViewSrc.includes('BiliVideoApi.fetchPlayerV2Meta('), true);
    assert.equal(subViewSrc.includes('BiliVideoApi.pickAutoSubtitleIndex('), true);
    assert.equal(subViewSrc.includes('HitTestMode.None'), true);

    assert.equal(subSheetSrc.includes('@Prop isStory: boolean = false;'), true);
    assert.equal(subSheetSrc.includes("story_sub_sheet_auto_toggle"), true);
    assert.equal(subSheetSrc.includes('@Prop pillHeight: number = 0;'), true);
    assert.equal(subSheetSrc.includes('lastLongPressAt'), true, 'PlayerSubtitleCtrlPill must guard onClick after priorityGesture LongPress inside Tabs.tabBar');
    assert.equal(subSheetSrc.includes('.priorityGesture('), true, 'PlayerSubtitleCtrlPill must use priorityGesture so Tabs.tabBar liquid-glass container does not swallow long-press');
    assert.equal(subSheetSrc.includes('HitTestMode.Block'), true, 'PlayerSubtitleCtrlPill must block hit-test pass-through over transparent top-bar hosts');
    assert.equal(subSheetSrc.includes('AiClientApi.saveAsrSubtitleCache('), true, 'playerExecuteAsrSubtitleFlow must persist ASR cache for cross-page reuse');
    assert.equal(storySrc.includes('onTouchActive: (active: boolean) => { this.actionRailTouchActive = active; }'), true, 'StoryTopSubtitlePill must suppress underlying 320ms speed-boost gesture during long-press');

    assert.equal(dmSettingsSrc.includes("id('settings_danmaku_story_subtitle_on')"), true);
    assert.equal(dmSettingsSrc.includes('!this.cfg.subtitleOn && !this.cfg.storySubtitleOn'), true);
    assert.equal(regSrc.includes("id: 'sr_story_subtitle'"), true);
  });
});

// ============================================================================
// Suite 96: PGC Bangumi Episode Title Formatting & Sibling Subtitle Unit (#446)
// ============================================================================
describe('Suite 96: PGC Bangumi Episode Title Formatting & Sibling Subtitle Unit (#446)', () => {
  it('detects pure numeric episode indices and selects type-appropriate Chinese units', () => {
    assert.equal(isPureBangumiEpisodeNumber('1'), true);
    assert.equal(isPureBangumiEpisodeNumber('001'), true);
    assert.equal(isPureBangumiEpisodeNumber('12.5'), true);
    assert.equal(isPureBangumiEpisodeNumber('  42 '), true);

    assert.equal(isPureBangumiEpisodeNumber(''), false);
    assert.equal(isPureBangumiEpisodeNumber('精彩全程上'), false);
    assert.equal(isPureBangumiEpisodeNumber('第2期 加更版'), false);
    assert.equal(isPureBangumiEpisodeNumber('第1集'), false);
    assert.equal(isPureBangumiEpisodeNumber('1上'), false);
    assert.equal(isPureBangumiEpisodeNumber('普通话'), false);
    assert.equal(isPureBangumiEpisodeNumber('SP'), false);

    assert.equal(resolveBangumiEpisodeUnit(1), '话');
    assert.equal(resolveBangumiEpisodeUnit(4), '话');
    assert.equal(resolveBangumiEpisodeUnit(7), '期');
    assert.equal(resolveBangumiEpisodeUnit(2), '集');
    assert.equal(resolveBangumiEpisodeUnit(3), '集');
    assert.equal(resolveBangumiEpisodeUnit(5), '集');
    assert.equal(resolveBangumiEpisodeUnit(0), '集');

    // Sibling helper for PlayerPage ownerSubtitleText (label -> unit)
    assert.equal(resolveBangumiUnitByTypeLabel('番剧'), '话');
    assert.equal(resolveBangumiUnitByTypeLabel('国创'), '话');
    assert.equal(resolveBangumiUnitByTypeLabel('综艺'), '期');
    assert.equal(resolveBangumiUnitByTypeLabel('电影'), '集');
    assert.equal(resolveBangumiUnitByTypeLabel('纪录片'), '集');
    assert.equal(resolveBangumiUnitByTypeLabel('电视剧'), '集');
    assert.equal(resolveBangumiUnitByTypeLabel('影视'), '集');
    assert.equal(resolveBangumiUnitByTypeLabel(''), '集');
  });

  it('prefers authoritative show_title and never prepends spurious 第/话 to non-numeric PGC titles', () => {
    assert.equal(
      formatBangumiEpisodeTitle('精彩全程上', '精彩全程上', '', 7, true, '第1期'),
      '精彩全程上'
    );
    assert.equal(
      formatBangumiEpisodeTitle(
        '第2期 加更版 大张伟符龙飞带来“垫子”音乐',
        '第2期 加更版',
        '大张伟符龙飞带来“垫子”音乐',
        7,
        true,
        '第4期'
      ),
      '第2期 加更版 大张伟符龙飞带来“垫子”音乐'
    );
    assert.equal(
      formatBangumiEpisodeTitle(
        '第3期 前方核能！腾格尔酱香版《乌梅子酱》',
        '第3期',
        '前方核能！腾格尔酱香版《乌梅子酱》',
        7,
        true,
        '第5期'
      ),
      '第3期 前方核能！腾格尔酱香版《乌梅子酱》'
    );
    assert.equal(formatBangumiEpisodeTitle('普通话', '普通话', '', 2, true, '第1集'), '普通话');
    assert.equal(formatBangumiEpisodeTitle('四川话', '四川话', '', 2, true, '第2集'), '四川话');
    assert.equal(formatBangumiEpisodeTitle('正片', '正片', '', 2, true, '第1集'), '正片');
    assert.equal(
      formatBangumiEpisodeTitle('1上 某人的梦（上）', '1上', '某人的梦（上）', 1, true, '第1话'),
      '1上 某人的梦（上）'
    );
    assert.equal(
      formatBangumiEpisodeTitle('番外篇 比武招亲', '番外篇', '比武招亲', 4, true, '第1话'),
      '番外篇 比武招亲'
    );
    assert.equal(
      formatBangumiEpisodeTitle('第12.5话 回忆', '12.5', '回忆', 1, true, '第1话'),
      '第12.5话 回忆'
    );
    assert.equal(
      formatBangumiEpisodeTitle('第1集 守护不止解放西', '1', '守护不止解放西', 3, true, '第1集'),
      '第1集 守护不止解放西'
    );
    assert.equal(
      formatBangumiEpisodeTitle('说唱新世代    出圈歌曲集锦（上）', '说唱新世代   ', '出圈歌曲集锦（上）', 7, true, '第1期'),
      '说唱新世代 出圈歌曲集锦（上）'
    );
  });

  it('wraps pure-numeric show_title/title with season-appropriate unit and handles missing show_title fallbacks cleanly', () => {
    assert.equal(formatBangumiEpisodeTitle('1', '1', '', 5, true, '第1集'), '第1集');
    assert.equal(formatBangumiEpisodeTitle('001', '001', '', 4, true, '第1话'), '第001话');
    assert.equal(formatBangumiEpisodeTitle('3', '3', '副标题', 1, true, '第3话'), '第3话 副标题');
    assert.equal(formatBangumiEpisodeTitle('1', '1', '', 4, false, '预告'), '1');

    assert.equal(formatBangumiEpisodeTitle('', '精彩全程上', '', 7, true, '第1期'), '精彩全程上');
    assert.equal(
      formatBangumiEpisodeTitle('', '第2期 加更版', '大张伟符龙飞', 7, true, '第4期'),
      '第2期 加更版 大张伟符龙飞'
    );
    assert.equal(formatBangumiEpisodeTitle('', '正片', '正片', 2, true, '第1集'), '正片');
    assert.equal(formatBangumiEpisodeTitle('', '1', '为了消灭鬼舞辻无惨', 1, true, '第1话'), '第1话 为了消灭鬼舞辻无惨');
    assert.equal(formatBangumiEpisodeTitle('', '5', '桃园三结义', 5, true, '第5集'), '第5集 桃园三结义');
    assert.equal(formatBangumiEpisodeTitle('', '2', '', 7, true, '第2期'), '第2期');
    assert.equal(formatBangumiEpisodeTitle('', '', '特别回顾', 7, true, '第1期'), '特别回顾');
    assert.equal(formatBangumiEpisodeTitle('', '', '', 7, true, '第1期'), '第1期');
    assert.equal(formatBangumiEpisodeTitle('', '', '', 1, false, '花絮'), '花絮');
  });

  it('formats bangumi detail title without duplicate season prefix and locks down BiliBangumiApi + PlayerPage sibling wiring', () => {
    assert.equal(
      formatBangumiDetailTitle('中央广播电视总台2021网络春晚', '精彩全程上'),
      '中央广播电视总台2021网络春晚 精彩全程上'
    );
    assert.equal(
      formatBangumiDetailTitle('说唱新世代', '说唱新世代 出圈歌曲集锦（下）'),
      '说唱新世代 出圈歌曲集锦（下）'
    );
    assert.equal(formatBangumiDetailTitle('流浪地球2', ''), '流浪地球2');
    assert.equal(formatBangumiDetailTitle('', '正片'), '正片');

    const bgmSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliBangumiApi.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    assert.equal(
      bgmSrc.includes("'第' + titlePart + '话'"),
      false,
      'BiliBangumiApi must not unconditionally wrap episode title with 第...话'
    );
    assert.equal(bgmSrc.includes('formatBangumiEpisodeTitle('), true);
    assert.equal(bgmSrc.includes('formatBangumiDetailTitle('), true);
    assert.equal(
      playerSrc.includes("this.detail.seasonEpisodes.length + '话'"),
      false,
      'PlayerPage.ownerSubtitleText must not hardcode 话 for variety/drama PGC seasons'
    );
    assert.equal(playerSrc.includes('resolveBangumiUnitByTypeLabel(this.detail.tname)'), true);
  });
});

// ============================================================================
// Suite 97: Dock Dynamic Unread Badge Policy, Default-Off Switch & Shared Preview (#456)
// ============================================================================
describe('Suite 97: Dock Dynamic Unread Badge Policy, Default-Off Switch & Shared Preview (#456)', () => {
  it('defaults to off to preserve existing clean dock behavior while normalizing opt-in count/dot modes cleanly', () => {
    assert.equal(DOCK_DYNAMIC_BADGE_DEFAULT, DOCK_DYNAMIC_BADGE_OFF);
    assert.equal(normalizeDockDynamicBadgeMode(''), DOCK_DYNAMIC_BADGE_OFF);
    assert.equal(normalizeDockDynamicBadgeMode('unknown'), DOCK_DYNAMIC_BADGE_OFF);
    assert.equal(normalizeDockDynamicBadgeMode('off'), DOCK_DYNAMIC_BADGE_OFF);
    assert.equal(normalizeDockDynamicBadgeMode(' COUNT '), DOCK_DYNAMIC_BADGE_COUNT);
    assert.equal(normalizeDockDynamicBadgeMode('dot'), DOCK_DYNAMIC_BADGE_DOT);

    assert.equal(dockDynamicBadgeModeLabel('off'), '关闭');
    assert.equal(dockDynamicBadgeModeLabel('count'), '数字角标');
    assert.equal(dockDynamicBadgeModeLabel('dot'), '精简红点');
    assert.ok(dockDynamicBadgeModeDesc('off').includes('默认'));

    const offRender = resolveDynamicBadgeRenderState('off', 12, true, false);
    assert.equal(offRender.visible, false);
    assert.equal(offRender.numericCount, 0);
    assert.equal(
      shouldPollDynamicUnread({
        loggedIn: true,
        mode: 'off',
        isDynamicTabActive: false,
        inFlight: false,
        appInBackground: false,
        playerRouteActive: false,
        nowMs: 100000,
        lastAttemptAt: 0,
        clearGuardUntil: 0,
        force: true
      }),
      false
    );

    assert.equal(
      isDockStyleTweaksDefault(
        DOCK_LABEL_MODE_DEFAULT,
        DOCK_WIDTH_DEFAULT,
        DOCK_ALIGN_DEFAULT,
        false,
        false,
        DOCK_ACTIVE_BG_DEFAULT,
        DOCK_BOTTOM_OFFSET_DEFAULT,
        DOCK_DYNAMIC_BADGE_OFF
      ),
      true
    );
    assert.equal(
      isDockStyleTweaksDefault(
        DOCK_LABEL_MODE_DEFAULT,
        DOCK_WIDTH_DEFAULT,
        DOCK_ALIGN_DEFAULT,
        false,
        false,
        DOCK_ACTIVE_BG_DEFAULT,
        DOCK_BOTTOM_OFFSET_DEFAULT,
        DOCK_DYNAMIC_BADGE_COUNT
      ),
      false
    );
    assert.equal(
      isDockStyleTweaksDefault(
        DOCK_LABEL_MODE_DEFAULT,
        DOCK_WIDTH_DEFAULT,
        DOCK_ALIGN_DEFAULT,
        false,
        false,
        DOCK_ACTIVE_BG_DEFAULT,
        DOCK_BOTTOM_OFFSET_DEFAULT,
        DOCK_DYNAMIC_BADGE_DOT
      ),
      false
    );
  });

  it('formats 1..99 and 99+ cap safely, guards NumericTextTransition to pure 1..99, and hides on active Dynamic tab', () => {
    assert.equal(formatDynamicUnreadBadgeText(0), '');
    assert.equal(formatDynamicUnreadBadgeText(-3), '');
    assert.equal(formatDynamicUnreadBadgeText(Number.NaN), '');
    assert.equal(formatDynamicUnreadBadgeText(1), '1');
    assert.equal(formatDynamicUnreadBadgeText(99), '99');
    assert.equal(formatDynamicUnreadBadgeText(100), '99+');
    assert.equal(formatDynamicUnreadBadgeText(512), '99+');

    const count99 = resolveDynamicBadgeRenderState('count', 99, false, false);
    assert.deepEqual(count99, {
      visible: true,
      dotOnly: false,
      text: '99',
      numericCount: 99,
      allowNumericTransition: true
    });

    const count100 = resolveDynamicBadgeRenderState('count', 100, false, false);
    assert.deepEqual(count100, {
      visible: true,
      dotOnly: false,
      text: '99+',
      numericCount: 100,
      allowNumericTransition: false
    });

    const redDotFallback = resolveDynamicBadgeRenderState('count', 0, true, false);
    assert.deepEqual(redDotFallback, {
      visible: true,
      dotOnly: true,
      text: '',
      numericCount: 0,
      allowNumericTransition: false
    });

    const dotMode = resolveDynamicBadgeRenderState('dot', 18, false, false);
    assert.deepEqual(dotMode, {
      visible: true,
      dotOnly: true,
      text: '',
      numericCount: 0,
      allowNumericTransition: false
    });

    const activeDyn = resolveDynamicBadgeRenderState('count', 15, true, true);
    assert.equal(activeDyn.visible, false);
  });

  it('compares 19-digit Snowflake baseline IDs without precision loss and parses feed/all/update, entrance, and portal fallback', () => {
    assert.equal(normalizeDynamicBaselineId(''), '');
    assert.equal(normalizeDynamicBaselineId('0'), '');
    assert.equal(normalizeDynamicBaselineId('00012345'), '12345');

    const idA = '1158923456789012345';
    const idB = '1158923456789012346';
    assert.equal(compareDynamicBaselineId(idB, idA), 1);
    assert.equal(compareDynamicBaselineId(idA, idB), -1);
    assert.equal(compareDynamicBaselineId(idA, idA), 0);
    assert.equal(isNewerDynamicBaseline(idB, idA), true);
    assert.equal(isNewerDynamicBaseline(idA, idB), false);

    const updOk = parseDynamicUpdateApiResult(
      { data: { update_num: 7, update_baseline: idB } },
      idA,
      'feed_all_update'
    );
    assert.deepEqual(updOk, {
      ok: true,
      count: 7,
      hasRedDot: false,
      latestBaseline: idB,
      source: 'feed_all_update'
    });

    const updMissing = parseDynamicUpdateApiResult(
      { data: { update_baseline: idB } },
      idA,
      'feed_all_update'
    );
    assert.equal(updMissing.ok, false);

    const updStale = parseDynamicUpdateApiResult(
      { data: { update_num: 5, update_baseline: idA } },
      idB,
      'feed_all_update'
    );
    assert.equal(updStale.ok, true);
    assert.equal(updStale.count, 0);

    const entCount = parseDynamicUpdateApiResult(
      {
        data: {
          update_info: { type: 'count', item: { count: 4 } },
          dyn_basic_infos: [{ dyn_id: idB }]
        }
      },
      idA,
      'entrance'
    );
    assert.equal(entCount.ok, true);
    assert.equal(entCount.count, 4);
    assert.equal(entCount.latestBaseline, idB);

    const entStale = parseDynamicUpdateApiResult(
      {
        data: {
          update_info: { type: 'count', item: { count: 4 } },
          dyn_basic_infos: [{ dyn_id: idA }]
        }
      },
      idB,
      'entrance'
    );
    assert.equal(entStale.ok, true);
    assert.equal(entStale.count, 0);
    assert.equal(entStale.hasRedDot, false);

    const entDot = parseDynamicUpdateApiResult(
      { data: { update_info: { type: 'red_dot' } } },
      '',
      'entrance'
    );
    assert.equal(entDot.ok, true);
    assert.equal(entDot.count, 0);
    assert.equal(entDot.hasRedDot, true);

    const portalRes = parseDynamicPortalUpdateFallback({
      data: {
        up_list: [
          { mid: 1, has_update: true },
          { mid: 2, has_update: false },
          { mid: 3, has_update: true }
        ]
      }
    });
    assert.deepEqual(portalRes, {
      ok: true,
      count: 2,
      hasRedDot: false,
      latestBaseline: '',
      source: 'portal_up_updates'
    });
  });

  it('enforces poll throttling, per-account isolation, 20s anti-rebound clear guard, and one-shot auto-refresh in tracker', () => {
    const tracker = new DynamicUnreadStateTracker();
    tracker.syncAccount('acc_1', '1000000000000000010');

    assert.equal(
      shouldPollDynamicUnread({
        loggedIn: true,
        mode: 'count',
        isDynamicTabActive: false,
        inFlight: false,
        appInBackground: true,
        playerRouteActive: false,
        nowMs: 100000,
        lastAttemptAt: 0,
        clearGuardUntil: 0,
        force: true
      }),
      false
    );
    assert.equal(
      shouldPollDynamicUnread({
        loggedIn: true,
        mode: 'count',
        isDynamicTabActive: false,
        inFlight: false,
        appInBackground: false,
        playerRouteActive: false,
        nowMs: 100000 + DYN_UNREAD_POLL_MIN_INTERVAL_MS - 1,
        lastAttemptAt: 100000,
        clearGuardUntil: 0,
        force: false
      }),
      false
    );

    const changed = tracker.applyPollResult(
      'acc_1',
      { ok: true, count: 6, hasRedDot: false, latestBaseline: '1000000000000000025', source: 'feed_all_update' },
      false,
      200000
    );
    assert.equal(changed, true);
    assert.equal(tracker.getSnapshot().unreadCount, 6);

    const persisted = tracker.onEnterDynamicTab(201000);
    assert.equal(persisted, '1000000000000000025');
    assert.equal(tracker.getSnapshot().unreadCount, 0);
    assert.equal(tracker.getClearGuardUntil(), 201000 + DYN_UNREAD_CLEAR_GUARD_MS);

    assert.equal(tracker.onEnterDynamicTab(201100), '');
    assert.equal(tracker.consumePendingAutoRefresh(), true);
    assert.equal(tracker.consumePendingAutoRefresh(), false);

    const rebound = tracker.applyPollResult(
      'acc_1',
      { ok: true, count: 6, hasRedDot: false, latestBaseline: '1000000000000000030', source: 'feed_all_update' },
      false,
      201000 + 5000
    );
    assert.equal(rebound, false);
    assert.equal(tracker.getSnapshot().unreadCount, 0);

    assert.equal(tracker.syncAccount('acc_2', '2000000000000000001'), true);
    assert.equal(
      tracker.applyPollResult(
        'acc_1',
        { ok: true, count: 9, hasRedDot: false, latestBaseline: '1000000000000000099', source: 'feed_all_update' },
        false,
        300000
      ),
      false
    );
    assert.equal(tracker.getSnapshot().unreadCount, 0);
    assert.equal(tracker.recordFeedTopBaseline('acc_2', '2000000000000000050', 301000), '2000000000000000050');
    assert.equal(tracker.getSavedBaseline(), '2000000000000000050');
  });

  it('locks down PrefsStore, Settings shared DockDynamicPreviewBadge, Chrome zero-empty-id, and decoupled coordinator wiring (#456)', () => {
    const keysSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/StorageKeys.ets'), 'utf8');
    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    const backupSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsBackupHelper.ets'), 'utf8');
    const coordSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicUnreadCoordinator.ets'), 'utf8');
    const shellSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/shell/ShellPage.ets'), 'utf8');
    const topSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/shell/ShellTopBar.ets'), 'utf8');
    const chromeSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/Chrome.ets'), 'utf8');
    const widgetsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsWidgets.ets'), 'utf8');
    const advVisSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsAdvancedVisualPage.ets'), 'utf8');
    const appSetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsAppearancePages.ets'), 'utf8');
    const dockSetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsDockCustomPage.ets'), 'utf8');
    const regSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsRegistry.ets'), 'utf8');

    assert.equal(keysSrc.includes("DOCK_DYNAMIC_BADGE_MODE: string = 'dockDynamicBadgeMode'"), true);
    assert.equal(keysSrc.includes("DYN_UNREAD_COUNT: string = 'dynUnreadCount'"), true);
    assert.equal(keysSrc.includes("DYN_UNREAD_DOT: string = 'dynUnreadDot'"), true);
    assert.equal(keysSrc.includes("APP_IN_BACKGROUND: string = 'appInBackground'"), true);

    assert.equal(prefsSrc.includes('dockDynamicBadgeMode: DOCK_DYNAMIC_BADGE_DEFAULT'), true);
    assert.equal(prefsSrc.includes("mergeStr('dockDynamicBadgeMode', def.dockDynamicBadgeMode)"), true);
    assert.equal(prefsSrc.includes('StorageKeys.DOCK_DYNAMIC_BADGE_MODE'), true);
    assert.equal(backupSrc.includes("'dockDynamicBadgeMode'"), true);

    assert.equal(coordSrc.includes('AvPlayerController'), false);
    assert.equal(coordSrc.includes('BiliUserApi'), false);
    assert.equal(coordSrc.includes('StorageKeys.APP_IN_BACKGROUND'), true);

    // Deduplicated shared DockDynamicPreviewBadge across all 3 settings preview pages
    assert.equal(widgetsSrc.includes('export struct DockDynamicPreviewBadge'), true);
    assert.equal(advVisSrc.includes('DockDynamicPreviewBadge({'), true);
    assert.equal(appSetSrc.includes('DockDynamicPreviewBadge({'), true);
    assert.equal(dockSetSrc.includes('DockDynamicPreviewBadge({'), true);

    assert.equal(shellSrc.includes(".id('dock_tab_dynamic_badge')"), true);
    assert.equal(shellSrc.includes(".id('dock_orb_' + this.itemId + '_badge')"), true);
    assert.equal(topSrc.includes("'top_bar_dynamic_badge_' + String(tabTag)"), true);
    assert.equal(chromeSrc.includes("if (this.badgeTestId !== '')"), true);
    assert.equal(appSetSrc.includes(".id('settings_appearance_dock_dyn_badge_row')"), true);
    assert.equal(dockSetSrc.includes(".id('dock_custom_dyn_badge_row')"), true);
    assert.equal(dockSetSrc.includes("idPrefix: 'dock_chip_dynbadge'"), true);
    assert.equal(regSrc.includes("id: 'sr_dock_dyn_badge'"), true);
  });
});

// ============================================================================
// Suite 98: Keep-Screen-On Hardening, Coalescing Race Fix & Cross-Player Lock (#458)
// ============================================================================
describe('Suite 98: Keep-Screen-On Hardening, Coalescing Race Fix & Cross-Player Lock (#458)', () => {
  it('converges single-flight KeepScreenOnCoordinator cleanly under enter->leave and leave->enter async races', async () => {
    const coord = new KeepScreenOnCoordinator();
    const calls: boolean[] = [];
    const resolvers: Array<() => void> = [];
    const applyFn = (wantOn: boolean): Promise<void> => {
      calls.push(wantOn);
      return new Promise<void>((resolve) => {
        resolvers.push(resolve);
      });
    };

    coord.enter('player_1');
    const p1 = coord.sync(applyFn, false);
    assert.deepEqual(calls, [true]);
    coord.leave('player_1');
    const p2 = coord.sync(applyFn, false);
    assert.deepEqual(calls, [true], 'must serialize instead of launching overlapping IPC');
    resolvers.shift()!();
    await Promise.resolve();
    await Promise.resolve();
    assert.deepEqual(calls, [true, false], 'must drain leave after enter finishes so window never sticks ON');
    resolvers.shift()!();
    await Promise.all([p1, p2]);
    assert.equal(coord.isApplied(), false);
    assert.equal(coord.wantOn(), false);

    coord.enter('player_a');
    const pOn = coord.sync(applyFn, false);
    resolvers.shift()!();
    await pOn;
    assert.equal(coord.isApplied(), true);

    coord.leave('player_a');
    const pLeave = coord.sync(applyFn, false);
    coord.enter('pip_1');
    const pReenter = coord.sync(applyFn, false);
    resolvers.shift()!();
    await Promise.resolve();
    await Promise.resolve();
    assert.equal(calls[calls.length - 1], true, 'must re-enable keep-screen-on after handoff leave settles');
    resolvers.shift()!();
    await Promise.all([pLeave, pReenter]);
    assert.equal(coord.isApplied(), true);
    assert.equal(coord.tokenCount(), 1);

    coord.markWindowChanged();
    assert.equal(coord.wantOn(), true);
    assert.equal(coord.isApplied(), false);
    const pAttach = coord.sync(applyFn, true);
    resolvers.shift()!();
    await pAttach;
    assert.equal(coord.isApplied(), true);

    coord.reset();
    assert.equal(coord.wantOn(), false);
    assert.equal(coord.isApplied(), false);
  });

  it('enforces keepScreenOnEnabled across Player, Live, Story, and In-App PiP rules', () => {
    const baseVod = {
      keepScreenOnEnabled: true,
      pageDisposed: false,
      pageActive: true,
      appBackgrounded: false,
      popCommitted: false,
      enteringPip: false,
      openingInAppPip: false,
      audioOnlyMode: false,
      playError: '',
      dataSaverHold: false,
      cellularConfirmHold: false,
      isPlaying: true,
      isBuffering: false,
      isFullscreen: false
    };
    assert.equal(playerShouldKeepScreenOn(baseVod), true);
    assert.equal(playerShouldKeepScreenOn({ ...baseVod, keepScreenOnEnabled: false }), false);
    assert.equal(playerShouldKeepScreenOn({ ...baseVod, keepScreenOnEnabled: false, isFullscreen: true }), false);

    const baseLive = {
      keepScreenOnEnabled: true,
      pageDisposed: false,
      pageActive: true,
      appBackgrounded: false,
      audioOnlyMode: false,
      isPlaying: true,
      isBuffering: false,
      isFullscreen: false
    };
    assert.equal(liveShouldKeepScreenOn(baseLive), true);
    assert.equal(liveShouldKeepScreenOn({ ...baseLive, keepScreenOnEnabled: false }), false);
    assert.equal(liveShouldKeepScreenOn({ ...baseLive, audioOnlyMode: true }), false, 'audio-only live must release screen-on');
    assert.equal(liveShouldKeepScreenOn({ ...baseLive, appBackgrounded: true }), false);
    assert.equal(liveShouldKeepScreenOn({ ...baseLive, isPlaying: false, isFullscreen: true }), true);

    const baseStory = {
      keepScreenOnEnabled: true,
      pageDisposed: false,
      pageActive: true,
      appBackgrounded: false,
      playError: '',
      isPlaying: true,
      isBuffering: false
    };
    assert.equal(storyShouldKeepScreenOn(baseStory), true);
    assert.equal(storyShouldKeepScreenOn({ ...baseStory, keepScreenOnEnabled: false }), false);
    assert.equal(storyShouldKeepScreenOn({ ...baseStory, isPlaying: false }), false);
    assert.equal(storyShouldKeepScreenOn({ ...baseStory, playError: 'err' }), false);

    const basePip = {
      keepScreenOnEnabled: true,
      hasPayload: true,
      appBackgrounded: false,
      systemPipActive: false,
      expanding: false,
      isPlaying: true,
      isBuffering: false
    };
    assert.equal(pipShouldKeepScreenOn(basePip), true);
    assert.equal(pipShouldKeepScreenOn({ ...basePip, isPlaying: false, isBuffering: true }), true);
    assert.equal(pipShouldKeepScreenOn({ ...basePip, isPlaying: false, isBuffering: false }), false);
    assert.equal(pipShouldKeepScreenOn({ ...basePip, keepScreenOnEnabled: false }), false);
    assert.equal(pipShouldKeepScreenOn({ ...basePip, appBackgrounded: true }), false);
    assert.equal(pipShouldKeepScreenOn({ ...basePip, systemPipActive: true }), false);
    assert.equal(pipShouldKeepScreenOn({ ...basePip, expanding: true }), false);
    assert.equal(pipShouldKeepScreenOn({ ...basePip, hasPayload: false }), false);
  });

  it('prevents lock-screen trap in resolveLockButtonVisibility when showFullscreenLockBtn is off', () => {
    assert.deepEqual(resolveLockButtonVisibility(false, false, 'auto', false), { showLeft: false, showRight: false });
    assert.deepEqual(resolveLockButtonVisibility(false, false, 'auto', true), { showLeft: true, showRight: false });
    assert.deepEqual(resolveLockButtonVisibility(false, true, 'auto', true), { showLeft: true, showRight: true });
    assert.deepEqual(resolveLockButtonVisibility(false, false, 'right', true), { showLeft: false, showRight: true });
    assert.deepEqual(resolveLockButtonVisibility(false, false, 'both', true), { showLeft: true, showRight: true });
  });

  it('persists keepScreenOn in playback domain, exposes search keywords, and wires all player surfaces + #455 Story fusion (#458)', () => {
    const def = defaultAppSettings();
    assert.equal(def.keepScreenOn, true, 'keepScreenOn must default to true preserving existing behavior');
    assert.equal(def.showFullscreenLockBtn, true, 'showFullscreenLockBtn must default to true');
    assert.equal(def.fullscreenRightLock, false, 'fullscreenRightLock must default to false preserving left-only default');
    assert.equal(classifyPrefsFieldDomain('keepScreenOn'), 'playback');
    const changed = computeChangedPrefsDomains(def, { ...def, keepScreenOn: false });
    assert.equal(changed.playback, true);
    assert.equal(changed.appearance, false);
    assert.equal(changed.danmaku, false);
    assert.equal(changed.filter, false);
    assert.equal(changed.general, false);
    assert.equal(changed.upRemarks, false);

    const ksoItem = SETTINGS_SEARCH_INDEX.find((it) => it.id === 'sr_player_keep_screen_on');
    assert.ok(ksoItem !== undefined, 'SettingsRegistry must register sr_player_keep_screen_on');
    assert.equal(ksoItem!.route, 'settings_player');
    assert.equal(ksoItem!.basic, true);
    assert.ok(matchSettingsSearchRank(ksoItem!, '不黑屏', false, false) > 0);
    assert.ok(matchSettingsSearchRank(ksoItem!, '常亮', false, false) > 0);
    assert.ok(matchSettingsSearchRank(ksoItem!, '息屏', false, false) > 0);

    const lockItem = SETTINGS_SEARCH_INDEX.find((it) => it.id === 'sr_player_screen_lock');
    assert.ok(lockItem !== undefined, 'SettingsRegistry must register sr_player_screen_lock');
    assert.equal(lockItem!.route, 'settings_player');
    assert.equal(lockItem!.basic, true);
    assert.ok(matchSettingsSearchRank(lockItem!, '锁屏', false, false) > 0);
    assert.ok(matchSettingsSearchRank(lockItem!, '左右锁屏', false, false) > 0);
    assert.ok(matchSettingsSearchRank(lockItem!, 'Story锁屏', false, false) > 0);

    const keysSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/StorageKeys.ets'), 'utf8');
    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');
    const backupSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsBackupHelper.ets'), 'utf8');
    const safeSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/SafeArea.ets'), 'utf8');
    const abilitySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/entryability/EntryAbility.ets'), 'utf8');
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const moreSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerMoreOptionsSheet.ets'), 'utf8');
    const liveSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');
    const pipSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/InAppPip.ets'), 'utf8');
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const storyMoreSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryMoreSheet.ets'), 'utf8');
    const storyLockSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryLockOverlay.ets'), 'utf8');
    const settingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPlayerPages.ets'), 'utf8');

    assert.equal(keysSrc.includes("KEEP_SCREEN_ON: string = 'keepScreenOn'"), true);
    assert.equal(keysSrc.includes("APP_IN_BACKGROUND: string = 'appInBackground'"), true);
    assert.equal(prefsSrc.includes("mergeBool('keepScreenOn', def.keepScreenOn)"), true);
    assert.equal(prefsSrc.includes('AppStorage.setOrCreate(StorageKeys.KEEP_SCREEN_ON, cfg.keepScreenOn)'), true);
    assert.equal(prefsSrc.includes('static setKeepScreenOn('), true);
    assert.equal(backupSrc.includes("'keepScreenOn'"), true);
    assert.equal(safeSrc.includes('KeepScreenOnCoordinator'), true);
    assert.equal(abilitySrc.includes('StorageKeys.APP_IN_BACKGROUND'), true);

    assert.equal(playerSrc.includes('keepScreenOnEnabled: PrefsStore.settings().keepScreenOn'), true);
    assert.equal(playerSrc.includes("'player_lock_btn_left'"), true);
    assert.equal(playerSrc.includes("'player_lock_btn_right'"), true);
    assert.equal(playerSrc.includes('!this.screenLocked && !this.isPlaying'), true, 'PlayerPage center play orb must stay hidden while screen is locked');
    assert.equal(playerSrc.includes('if (this.isFullscreen) {\r\n      void SafeArea.setPlayerScreenLockOrientation(') ||
      playerSrc.includes('if (this.isFullscreen) {\n      void SafeArea.setPlayerScreenLockOrientation('), true);

    assert.equal(moreSrc.includes("'player_more_lock_tile'"), true);
    assert.equal(moreSrc.includes("'live_more_lock_tile'"), true);
    assert.equal(moreSrc.includes("'player_more_keep_screen_on_toggle'"), true);
    assert.equal(moreSrc.includes("'live_more_keep_screen_on_toggle'"), true);

    assert.equal(liveSrc.includes('liveShouldKeepScreenOn({'), true);
    assert.equal(liveSrc.includes('onToggleScreenLock:'), true);
    assert.equal(liveSrc.includes('onToggleKeepScreenOn:'), true);

    assert.equal(pipSrc.includes('pipShouldKeepScreenOn({'), true);
    assert.equal(pipSrc.includes("SafeArea.newDarkToken('pip_kso')"), true);
    assert.equal(pipSrc.includes('StorageKeys.APP_IN_BACKGROUND'), true);

    assert.equal(storySrc.includes('storyShouldKeepScreenOn({'), true);
    assert.equal(storySrc.includes('StoryLockOverlay({'), true);
    assert.equal(storySrc.includes('.disableSwipe(this.screenLocked ||'), true);
    assert.equal(storySrc.includes('pureImmersiveMode: this.pureImmersiveMode || this.screenLocked'), true, 'StorySubtitleOverlay must drop to full-width bottom when Story is screen-locked');
    assert.equal(storySrc.includes('this.subtitleSheetOpen = false;'), true);
    assert.equal(storyMoreSrc.includes("'story_more_lock_btn'"), true);
    assert.equal(storyMoreSrc.includes("'story_more_subtitle_btn'"), true);
    assert.equal(storyLockSrc.includes("'story_unlock_btn'"), true);
    assert.equal(storyLockSrc.includes('ThemeColorMode.DARK'), true);

    assert.equal(settingsSrc.includes("'settings_player_keep_screen_on_toggle'"), true);
    assert.equal(settingsSrc.includes("'settings_player_lock_btn_toggle'"), true);
    assert.equal(settingsSrc.includes("'settings_player_right_lock_toggle'"), true);
    assert.equal(settingsSrc.includes("'settings_player_lock_btn_toggle_simple'"), true);
    assert.equal(settingsSrc.includes("'settings_player_right_lock_toggle_simple'"), true);
  });
});

// ============================================================================
// Suite 99: SearchPage Result-to-Landing Back State Machine & Settings Sibling (#444)
// ============================================================================
describe('Suite 99: SearchPage Result-to-Landing Back State Machine & Settings Sibling (#444)', () => {
  it('arbitrates SearchPage back priority across sheet, edit mode, tab popup, landing return, and page pop', () => {
    assert.equal(resolveInitialSearchLandingVisited(''), true);
    assert.equal(resolveInitialSearchLandingVisited('   '), true);
    assert.equal(resolveInitialSearchLandingVisited('HarmonyOS'), false);
    assert.equal(resolveInitialSearchLandingVisited(' AI '), false);

    assert.equal(resolveSearchBackAction({
      historyActionSheetOpen: true,
      historyEditMode: true,
      tabPopupOpen: true,
      searched: true,
      enteredFromLanding: true
    }), 'close_history_sheet');

    assert.equal(resolveSearchBackAction({
      historyActionSheetOpen: false,
      historyEditMode: true,
      tabPopupOpen: true,
      searched: true,
      enteredFromLanding: true
    }), 'exit_history_edit');

    assert.equal(resolveSearchBackAction({
      historyActionSheetOpen: false,
      historyEditMode: false,
      tabPopupOpen: true,
      searched: true,
      enteredFromLanding: true
    }), 'close_tab_popup');

    const fromResults = resolveSearchBackAction({
      historyActionSheetOpen: false,
      historyEditMode: false,
      tabPopupOpen: false,
      searched: true,
      enteredFromLanding: true
    });
    assert.equal(fromResults, 'return_to_landing');
    assert.equal(shouldConsumeSearchBackAction(fromResults), true);

    const fromLanding = resolveSearchBackAction({
      historyActionSheetOpen: false,
      historyEditMode: false,
      tabPopupOpen: false,
      searched: false,
      enteredFromLanding: true
    });
    assert.equal(fromLanding, 'pop_page');
    assert.equal(shouldConsumeSearchBackAction(fromLanding), false);

    const fromDirectTag = resolveSearchBackAction({
      historyActionSheetOpen: false,
      historyEditMode: false,
      tabPopupOpen: false,
      searched: true,
      enteredFromLanding: false
    });
    assert.equal(fromDirectTag, 'pop_page');
    assert.equal(shouldConsumeSearchBackAction(fromDirectTag), false);

    assert.equal(resolveSearchBackAction({
      historyActionSheetOpen: false,
      historyEditMode: false,
      tabPopupOpen: true,
      searched: true,
      enteredFromLanding: false
    }), 'close_tab_popup');
  });

  it('produces atomic landing reset plans and rejects stale in-flight search responses', () => {
    const backPlan = buildSearchLandingResetPlan(true, true, true);
    assert.equal(backPlan.shouldBumpSearchSeq, true);
    assert.equal(backPlan.nextSearched, false);
    assert.equal(backPlan.nextLoading, false);
    assert.equal(backPlan.nextErrorMsg, '');
    assert.equal(backPlan.nextTabPopupOpen, false);
    assert.equal(backPlan.nextFilterBarOpen, false);
    assert.equal(backPlan.nextIncludeKw, '');
    assert.equal(backPlan.nextExcludeKw, '');
    assert.equal(backPlan.nextActiveTab, 'video');
    assert.equal(backPlan.nextVideoOrder, 'totalrank');
    assert.equal(backPlan.nextVideoDuration, 0);
    assert.equal(backPlan.nextPageNum, 1);
    assert.equal(backPlan.clearResults, true);
    assert.equal(backPlan.nextEnteredFromLanding, true);
    assert.equal(backPlan.shouldClearQuery, true);
    assert.equal(backPlan.shouldBlurInput, true);

    const clearBtnPlan = buildSearchLandingResetPlan(true, true, false);
    assert.equal(clearBtnPlan.shouldBumpSearchSeq, true);
    assert.equal(clearBtnPlan.clearResults, true);
    assert.equal(clearBtnPlan.shouldClearQuery, true);
    assert.equal(clearBtnPlan.shouldBlurInput, false);
    assert.equal(clearBtnPlan.nextEnteredFromLanding, true);

    const idlePlan = buildSearchLandingResetPlan(false, false, false);
    assert.equal(idlePlan.shouldBumpSearchSeq, false);
    assert.equal(idlePlan.clearResults, false);
    assert.equal(idlePlan.shouldClearQuery, false);
    assert.equal(idlePlan.nextEnteredFromLanding, true);

    assert.equal(isStaleSearchResponse(false, 5, 5, true), false);
    assert.equal(isStaleSearchResponse(true, 5, 5, true), true);
    assert.equal(isStaleSearchResponse(false, 4, 5, true), true);
    assert.equal(isStaleSearchResponse(false, 5, 5, false), true);
  });

  it('locks down unified SearchPage back wiring, shortlink race guard, SettingsPage search back sibling, QA anchors & zero emoji', () => {
    const searchSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/search/SearchPage.ets'), 'utf8');
    const rulesSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/search/SearchBackRules.ets'), 'utf8');
    const settingsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPage.ets'), 'utf8');

    assert.equal(searchSrc.includes('resolveInitialSearchLandingVisited(this.initialKeyword)'), true);
    assert.equal(searchSrc.includes('resolveSearchBackAction(this.currentBackState())'), true);
    assert.equal(searchSrc.includes('buildSearchLandingResetPlan('), true);
    assert.equal(searchSrc.includes('isStaleSearchResponse(this.pageDisposed, reqSeq, this.searchReqSeq, this.searched)'), true);
    assert.equal(searchSrc.includes('const parsedLink: ParsedBiliLink | null = parseBiliLink(clean);'), true, 'SearchPage must preserve BiliLinkParser integration');
    assert.equal(searchSrc.includes('if (this.pageDisposed || reqSeq !== this.searchReqSeq)'), true, 'Shortlink resolve must guard against stale reqSeq');

    const handleBackStart = searchSrc.indexOf('private handleBackTap(): void');
    const handleBackEnd = searchSrc.indexOf('private resolvePopTargetRect(', handleBackStart);
    assert.ok(handleBackStart > 0 && handleBackEnd > handleBackStart);
    assert.equal(searchSrc.slice(handleBackStart, handleBackEnd).includes('if (this.tryConsumeInPageBack())'), true);

    const onBackStart = searchSrc.indexOf('.onBackPressed(() => {');
    assert.ok(onBackStart > 0);
    const onBackBlock = searchSrc.slice(onBackStart);
    assert.equal(onBackBlock.includes('if (this.tryConsumeInPageBack())'), true);
    assert.equal(onBackBlock.includes('if (this.pendingBackPop)'), true);

    assert.equal(searchSrc.includes('this.handleBackTap();'), true);
    assert.equal(searchSrc.includes('this.returnToSearchLanding(false, false);'), true);
    assert.equal(searchSrc.includes('this.returnToSearchLanding(true, false);'), true);
    assert.equal(searchSrc.includes('this.returnToSearchLanding(true, true);'), true);

    for (const anchor of [
      'search_back_btn',
      'search_result_tab_btn',
      'search_clear_btn',
      'search_discover_section',
      'search_hot_section',
      'search_hot_item_'
    ]) {
      assert.equal(searchSrc.includes(`'${anchor}'`), true, `SearchPage missing QA anchor: ${anchor}`);
    }

    // Sibling SettingsPage search bar must also close cleanly on system swipe-back
    const settingsOnBack = settingsSrc.indexOf('.onBackPressed(() => {');
    assert.ok(settingsOnBack > 0, 'SettingsPage must register .onBackPressed to close active searchOpen');
    const settingsBackSlice = settingsSrc.slice(settingsOnBack);
    assert.equal(settingsBackSlice.includes('if (this.searchOpen)'), true);
    assert.equal(settingsBackSlice.includes('this.toggleSearchBar();'), true);

    const emojiRe = /[\u2600-\u27BF]|[\uD800-\uDBFF][\uDC00-\uDFFF]/;
    assert.equal(emojiRe.test(rulesSrc), false, 'SearchBackRules must not contain literal emoji');
    assert.equal(emojiRe.test(searchSrc), false, 'SearchPage must not contain literal emoji');
  });
});

// ============================================================================
// Suite 100: Whisper Emote Face Version Protocol, e_infos Sync & Global Anti-Poisoning (#450)
// ============================================================================
describe('Suite 100: Whisper Emote Face Version Protocol, e_infos Sync & Global Anti-Poisoning (#450)', () => {
  const extractMsgField16 = (reqBytes: Uint8Array): string => {
    let pos = 0;
    let msgSlice: Uint8Array | null = null;
    while (pos < reqBytes.byteLength) {
      const tag = readVarint(reqBytes, pos, reqBytes.byteLength);
      pos = tag.nextPos;
      const fnum = Number(tag.val >> 3n);
      const sl = readLengthDelimited(reqBytes, pos, reqBytes.byteLength);
      if (fnum === 1 && sl.ok) {
        msgSlice = reqBytes.subarray(sl.start, sl.end);
      }
      pos = sl.nextPos;
    }
    assert.ok(msgSlice !== null);
    let mp = 0;
    while (mp < msgSlice!.byteLength) {
      const tag = readVarint(msgSlice!, mp, msgSlice!.byteLength);
      mp = tag.nextPos;
      const fnum = Number(tag.val >> 3n);
      const wire = Number(tag.val & 7n);
      if (wire === 0) {
        const v = readVarint(msgSlice!, mp, msgSlice!.byteLength);
        if (fnum === 16) {
          return v.val.toString();
        }
        mp = v.nextPos;
      } else {
        const sl = readLengthDelimited(msgSlice!, mp, msgSlice!.byteLength);
        mp = sl.nextPos;
      }
    }
    return '';
  };

  it('enforces new_face_version=1 for text whisper gRPC sends even if caller omits or passes 0', () => {
    assert.equal(IM_NEW_FACE_VERSION, 1);
    for (const rawVer of [undefined, 0, -1, 1]) {
      const encoded = encodeImSendMsgReq({
        senderUid: 10086,
        receiverId: 20099,
        receiverType: 1,
        msgType: IM_MSG_TYPE_TEXT,
        content: '{"content":"你好[doge][微笑]"}',
        timestampSec: 1734000100,
        devId: generateImDevId(),
        newFaceVersion: rawVer
      });
      assert.ok(encoded !== null);
      assert.equal(
        extractMsgField16(encoded!),
        '1',
        `IM_MSG_TYPE_TEXT with newFaceVersion=${String(rawVer)} must encode field 16 = 1 so server never rewrites yellow-face emotes to [tv_*]`
      );
    }
  });

  it('decodes RspSendMsg field 2 repeated EmotionInfo e_infos alongside msgKey/msgContent/seqno', () => {
    const em1: number[] = [];
    appendStringField(em1, 1, '[doge]');
    appendStringField(em1, 2, 'http://i0.hdslb.com/bfs/emote/3087d273a78ccaff4bb1e9972e2ba2a7583c9f11.png');
    appendIntField(em1, 3, 1);

    const em2: number[] = [];
    appendStringField(em2, 1, '[热词系列_吹爆]');
    appendStringField(em2, 2, '//i0.hdslb.com/bfs/emote/large_sticker.png');
    appendIntField(em2, 3, 2);
    appendStringField(em2, 4, 'http://i0.hdslb.com/bfs/emote/large_sticker.gif');

    const rspOut: number[] = [];
    appendVarintField(rspOut, 1, 7456789012345678999n);
    appendBytesField(rspOut, 2, new Uint8Array(em1));
    appendBytesField(rspOut, 2, new Uint8Array(em2));
    appendStringField(rspOut, 3, '{"content":"[doge][热词系列_吹爆]"}');
    appendVarintField(rspOut, 6, 123456789n);

    const decoded = decodeImSendMsgReply(new Uint8Array(rspOut));
    assert.equal(decoded.msgKey, '7456789012345678999');
    assert.equal(decoded.msgContent, '{"content":"[doge][热词系列_吹爆]"}');
    assert.equal(decoded.seqno, '123456789');
    assert.equal(decoded.eInfos.length, 2);
    assert.equal(decoded.eInfos[0].text, '[doge]');
    assert.equal(decoded.eInfos[0].url, 'https://i0.hdslb.com/bfs/emote/3087d273a78ccaff4bb1e9972e2ba2a7583c9f11.png');
    assert.equal(decoded.eInfos[0].size, 1);
    assert.equal(decoded.eInfos[1].text, '[热词系列_吹爆]');
    assert.equal(decoded.eInfos[1].url, 'https://i0.hdslb.com/bfs/emote/large_sticker.png');
    assert.equal(decoded.eInfos[1].gifUrl, 'https://i0.hdslb.com/bfs/emote/large_sticker.gif');
    assert.equal(decoded.eInfos[1].size, 2);
  });

  it('parses HTTP e_infos (url/uri/gif_url/size) and blocks cross-family tv_ URL poisoning on yellow-face tokens', () => {
    assert.equal(normalizeImEmoteUrl('//i0.hdslb.com/bfs/emote/a.png'), 'https://i0.hdslb.com/bfs/emote/a.png');
    assert.equal(normalizeImEmoteUrl('http://i0.hdslb.com/bfs/emote/b.png'), 'https://i0.hdslb.com/bfs/emote/b.png');

    const tvDogeUrl = 'https://i0.hdslb.com/bfs/emote/6ea59c827c414b4a2955fe79e0f6fd3dcd515e24.png';
    const yellowDogeUrl = 'https://i0.hdslb.com/bfs/emote/3087d273a78ccaff4bb1e9972e2ba2a7583c9f11.png';
    const parsed = parseWhisperEInfosJson([
      { text: '[doge]', url: 'http://i0.hdslb.com/bfs/emote/3087d273a78ccaff4bb1e9972e2ba2a7583c9f11.png', size: 1 },
      { text: '[doge]', url: tvDogeUrl, size: 1 },
      { text: '[tv_doge]', uri: tvDogeUrl, size: 1 },
      { text: '[奥比岛_点赞]', uri: '//i0.hdslb.com/bfs/emote/aobi_like.png', size: 2 },
      { text: '[动图表情]', gif_url: 'http://i0.hdslb.com/bfs/emote/anim.gif', size: 2 },
      { text: 'not_bracketed', url: 'https://i0.hdslb.com/bfs/emote/bad.png', size: 1 },
      { text: '[empty_url]', url: '', size: 1 }
    ]);
    assert.equal(parsed.length, 4);
    assert.equal(parsed[0].text, '[doge]');
    assert.equal(parsed[0].url, yellowDogeUrl);
    assert.equal(parsed[1].text, '[tv_doge]');
    assert.equal(parsed[1].url, tvDogeUrl);
    assert.equal(parsed[2].text, '[奥比岛_点赞]');
    assert.equal(parsed[2].url, 'https://i0.hdslb.com/bfs/emote/aobi_like.png');
    assert.equal(parsed[2].size, 2);
    assert.equal(parsed[3].text, '[动图表情]');
    assert.equal(parsed[3].gifUrl, 'https://i0.hdslb.com/bfs/emote/anim.gif');

    const tvUrls = new Set<string>([tvDogeUrl]);
    const poisoned = buildSafeWhisperEmoteRegistration([
      { text: '[微笑]', url: tvDogeUrl, size: 1, gifUrl: '' },
      { text: '[tv_doge]', url: tvDogeUrl, size: 1, gifUrl: '' },
      { text: '[奥比岛_点赞]', url: 'https://i0.hdslb.com/bfs/emote/aobi_like.png', size: 2, gifUrl: '' },
      { text: '[动图表情]', url: '', size: 2, gifUrl: 'https://i0.hdslb.com/bfs/emote/anim.gif' }
    ], tvUrls);
    assert.equal(poisoned.pairs['[微笑]'], undefined, 'Yellow-face token must never be poisoned by a tv_ URL');
    assert.equal(poisoned.pairs['[tv_doge]'], tvDogeUrl);
    assert.equal(poisoned.pairs['[奥比岛_点赞]'], 'https://i0.hdslb.com/bfs/emote/aobi_like.png');
    assert.equal(poisoned.pairs['[动图表情]'], 'https://i0.hdslb.com/bfs/emote/anim.gif');
    assert.deepEqual(poisoned.largeTokens, ['[奥比岛_点赞]', '[动图表情]']);
  });

  it('locks down #450 wiring across BiliMessageApi, global BiliEmoteApi.registerMap anti-poisoning, RichEmoteText & WhisperChatPage', () => {
    const msgApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliMessageApi.ets'), 'utf8');
    const emoteApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliEmoteApi.ets'), 'utf8');
    const richSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/RichEmoteText.ets'), 'utf8');
    const chatSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/WhisperChatPage.ets'), 'utf8');

    assert.equal(msgApiSrc.includes("'msg[new_face_version]': '0'"), false, 'Must never regress to legacy new_face_version=0');
    assert.equal(msgApiSrc.includes('newFaceVersion: IM_NEW_FACE_VERSION'), true);
    assert.equal(msgApiSrc.includes("'msg[new_face_version]': String(IM_NEW_FACE_VERSION)"), true);
    assert.equal(msgApiSrc.includes("parseWhisperEInfosJson(data['e_infos'])"), true);
    assert.equal(msgApiSrc.includes("parseWhisperEInfosJson(dataObj['e_infos'])"), true);
    assert.equal(msgApiSrc.includes('BiliEmoteApi.registerFromWhisperEInfos(decoded.eInfos)'), true);

    assert.equal(emoteApiSrc.includes('static registerFromWhisperEInfos('), true);
    assert.equal(emoteApiSrc.includes('buildSafeWhisperEmoteRegistration('), true);
    assert.equal(emoteApiSrc.includes('blockedClassicOverwrite'), true);
    assert.equal(emoteApiSrc.includes('blockedTvPoison'), true);

    // Global anti-poisoning choke-point inside BiliEmoteApi.registerMap (protects comments/dynamics/articles/whispers uniformly)
    const regMapStart = emoteApiSrc.indexOf('static registerMap(');
    const regMapEnd = emoteApiSrc.indexOf('static registerFromReplyContent(', regMapStart);
    assert.ok(regMapStart > 0 && regMapEnd > regMapStart);
    const regMapBlock = emoteApiSrc.slice(regMapStart, regMapEnd);
    assert.equal(regMapBlock.includes("k.startsWith('[tv_')"), true);
    assert.equal(regMapBlock.includes('BiliEmoteApi.tvUrls.has(u)'), true, 'registerMap must guard all callers against tv_ URL poisoning');

    assert.equal(richSrc.includes("String(this.activePkgId()) + '_' + em.text"), true);
    assert.equal(richSrc.includes("em.text + '_' + em.url.length"), false, 'Must not use colliding URL-length ForEach key in EmotePickerBar');

    assert.equal(chatSrc.includes(".id('whisper_emote_toggle_btn')"), true);
    assert.equal(chatSrc.includes(".id('whisper_msg_input')") || chatSrc.includes("inputId: 'whisper_msg_input'"), true);
    assert.equal(chatSrc.includes(".id('whisper_send_btn')"), true);
  });
});

// ============================================================================
// Suite 101: Variable-Speed Pitch-Preserving Native WSOLA Audio Engine (#454)
// ============================================================================
describe('Suite 101: Variable-Speed Pitch-Preserving Native WSOLA Audio Engine (#454)', () => {
  it('gates activation strictly to non-1.0x VOD/audio playback and bypasses 1.0x, live, cast, and failed sources', () => {
    assert.equal(isVariablePlaybackSpeed(1.0), false);
    assert.equal(isVariablePlaybackSpeed(1.005), false);
    assert.equal(isVariablePlaybackSpeed(0.5), true);
    assert.equal(isVariablePlaybackSpeed(0.75), true);
    assert.equal(isVariablePlaybackSpeed(1.25), true);
    assert.equal(isVariablePlaybackSpeed(1.5), true);
    assert.equal(isVariablePlaybackSpeed(1.75), true);
    assert.equal(isVariablePlaybackSpeed(2.0), true);
    assert.equal(isVariablePlaybackSpeed(3.0), true);
    assert.equal(isVariablePlaybackSpeed(Number.NaN), false);
    assert.equal(normalizePitchPlaybackSpeed(0.1), 0.5);
    assert.equal(normalizePitchPlaybackSpeed(5.0), 3.0);
    assert.equal(normalizePitchPlaybackSpeed(Number.NaN), 1.0);

    const base = {
      disposed: false,
      liveStreamMode: false,
      remoteCastActive: false,
      speed: 2.0,
      nativeState: 'playing',
      failedForCurrentSource: false,
      hasAudioSource: true
    };
    assert.equal(shouldActivatePitchAudioSidecar(base), true);
    assert.equal(shouldActivatePitchAudioSidecar({ ...base, speed: 0.5 }), true);
    assert.equal(shouldActivatePitchAudioSidecar({ ...base, speed: 3.0 }), true);
    assert.equal(shouldActivatePitchAudioSidecar({ ...base, nativeState: 'prepared' }), true);
    assert.equal(shouldActivatePitchAudioSidecar({ ...base, nativeState: 'paused' }), true);
    assert.equal(shouldActivatePitchAudioSidecar({ ...base, speed: 1.0 }), false);
    assert.equal(shouldActivatePitchAudioSidecar({ ...base, liveStreamMode: true }), false);
    assert.equal(shouldActivatePitchAudioSidecar({ ...base, remoteCastActive: true }), false);
    assert.equal(shouldActivatePitchAudioSidecar({ ...base, disposed: true }), false);
    assert.equal(shouldActivatePitchAudioSidecar({ ...base, failedForCurrentSource: true }), false);
    assert.equal(shouldActivatePitchAudioSidecar({ ...base, hasAudioSource: false }), false);
    assert.equal(shouldActivatePitchAudioSidecar({ ...base, nativeState: 'idle' }), false);
    assert.equal(shouldActivatePitchAudioSidecar({ ...base, nativeState: 'completed' }), false);
    assert.equal(isPitchEligibleNativeState('initialized'), false);
  });

  it('arbitrates AVPlayer muting, play gating, URI routing, clock drift correction, and automatic fallback', () => {
    assert.equal(computeEffectiveAvVolume(0.85, true), 0.0, 'AVPlayer must be muted while sidecar owns audio output');
    assert.equal(computeEffectiveAvVolume(0.85, false), 0.85);
    assert.equal(computeEffectiveAvVolume(1.5, false), 1.0);
    assert.equal(computeEffectiveAvVolume(-0.2, false), 0.0);

    assert.equal(shouldSidecarPlayNow('playing', false, false, false), true);
    assert.equal(shouldSidecarPlayNow('playing', true, false, false), false, 'must pause sidecar while buffering');
    assert.equal(shouldSidecarPlayNow('playing', false, true, false), false);
    assert.equal(shouldSidecarPlayNow('playing', false, false, true), false);
    assert.equal(shouldSidecarPlayNow('paused', false, false, false), false);

    assert.deepEqual(
      classifyLocalOrProxyAudioUri('https://cdn.example/a.m4s', 'http://127.0.0.1:12345/seg/1/a_proxy.m4s'),
      { kind: 'ready_uri', uri: 'http://127.0.0.1:12345/seg/1/a_proxy.m4s' }
    );
    assert.deepEqual(
      classifyLocalOrProxyAudioUri('file:///data/storage/el2/base/cache/a.mp4', ''),
      { kind: 'ready_uri', uri: 'file:///data/storage/el2/base/cache/a.mp4' }
    );
    assert.deepEqual(
      classifyLocalOrProxyAudioUri('https://upos-sz-mirrorcos.bilivideo.com/audio.m4s', ''),
      { kind: 'needs_proxy', uri: 'https://upos-sz-mirrorcos.bilivideo.com/audio.m4s' }
    );
    assert.deepEqual(classifyLocalOrProxyAudioUri('', ''), { kind: 'none', uri: '' });

    const hold = computePitchDriftAction(2.0, 50);
    assert.equal(hold.mode, 'hold');
    assert.equal(hold.effectiveTempo, 2.0);
    const nudgeFast = computePitchDriftAction(2.0, 240);
    assert.equal(nudgeFast.mode, 'nudge');
    assert.ok(nudgeFast.effectiveTempo > 2.0 && nudgeFast.effectiveTempo <= 2.10);
    const nudgeSlow = computePitchDriftAction(2.0, -240);
    assert.equal(nudgeSlow.mode, 'nudge');
    assert.ok(nudgeSlow.effectiveTempo < 2.0 && nudgeSlow.effectiveTempo >= 1.90);
    const nudge3x = computePitchDriftAction(3.0, 600);
    assert.equal(nudge3x.mode, 'nudge');
    const resync = computePitchDriftAction(2.0, 900);
    assert.equal(resync.mode, 'resync');

    assert.equal(shouldFallbackOnSidecarStatus(PITCH_STATE_ERROR, false, false, 100), true);
    assert.equal(shouldFallbackOnSidecarStatus(PITCH_STATE_OPENING, true, false, PITCH_OPEN_TIMEOUT_MS), true);
    assert.equal(shouldFallbackOnSidecarStatus(PITCH_STATE_OPENING, true, false, 500), false);
    assert.equal(shouldFallbackOnSidecarStatus(PITCH_STATE_PLAYING, true, true, 10000), false);
  });

  it('enforces native C++ WSOLA build wiring, libsonic bypass invariant, bg-disabled pause guard, and zero unguarded AVPlayer unmute calls', () => {
    const cmakeSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/cpp/CMakeLists.txt'), 'utf8');
    const engineSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/cpp/pitch_audio_engine.cpp'), 'utf8');
    const napiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/cpp/napi_init.cpp'), 'utf8');
    const dtsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/cpp/types/libvr_render/index.d.ts'), 'utf8');
    const mpdSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/player/DashMpdBuilder.ets'), 'utf8');
    const avSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/player/AvPlayerController.ets'), 'utf8');
    const audioMgrSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/player/AudioPlayerManager.ets'), 'utf8');

    assert.equal(cmakeSrc.includes('wsola_stretcher.cpp'), true);
    assert.equal(cmakeSrc.includes('pitch_audio_engine.cpp'), true);
    assert.equal(cmakeSrc.includes('libohaudio.so'), true);

    assert.equal(engineSrc.includes('AUDIOSTREAM_INTERRUPT_MODE_SHARE'), true, 'sidecar must share audio focus with AVPlayer');
    assert.equal(engineSrc.includes('OH_AudioRenderer_SetSpeed('), false, 'sidecar must never invoke OH_AudioRenderer_SetSpeed (bypasses HarmonyOS libsonic)');
    assert.equal(engineSrc.includes('OH_AudioRenderer_GetLatency('), false, 'sidecar must stay within API 10/12 OHAudio symbols so libvr_render.so loads on all HarmonyOS NEXT devices');
    assert.equal(engineSrc.includes('OH_AudioCodec_Flush(') && engineSrc.includes('OH_AudioCodec_Start('), true);

    assert.equal(napiSrc.includes('"createPitchAudioSession"') && napiSrc.includes('"openPitchAudioUri"'), true);
    assert.equal(dtsSrc.includes('export const openPitchAudioUri:') && dtsSrc.includes('export interface PitchAudioStatus'), true);

    assert.equal(mpdSrc.includes('getSessionAudioProxyUrl(') && mpdSrc.includes('publishStandaloneAudioProxy('), true);
    assert.equal(mpdSrc.includes("kind === 'a_proxy.m4s'"), true);

    assert.equal(avSrc.includes('this.pitchSidecar = new PitchAudioSidecar('), true);
    assert.equal(avSrc.includes('this.pitchSidecar.destroy()'), true);
    assert.equal(avSrc.includes('av.setVolume(this.currentVolume)'), false, 'all AVPlayer volume restores must route through applyAvOutputVolume to prevent double audio');
    assert.equal(avSrc.includes('this.player.setVolume(clamped)'), false, 'setVolume must route through applyAvOutputVolume to keep AVPlayer muted while sidecar owns audio');

    // Background-disabled direct pause path must immediately pause native OHAudio sidecar
    const bgPauseStart = avSrc.indexOf('pauseForBackgroundDisabled(): void');
    const bgPauseEnd = avSrc.indexOf('private flushDeferredAvSession(', bgPauseStart);
    assert.ok(bgPauseStart > 0 && bgPauseEnd > bgPauseStart);
    assert.equal(avSrc.slice(bgPauseStart, bgPauseEnd).includes('this.pitchSidecar.pauseImmediate();'), true, 'pauseForBackgroundDisabled must silence pitchSidecar immediately');

    // Independent Listen mode delegates playback to AvPlayerController so it inherits pitch preservation automatically
    assert.equal(audioMgrSrc.includes('new AvPlayerController('), true);
  });
});

// ============================================================================
// Suite 102: Story Dual-Track History, Recent-Local Merge & Empty-State Guide (#394)
// ============================================================================
describe('Suite 102: Story Dual-Track History, Recent-Local Merge & Empty-State Guide (#394)', () => {
  const makeCard = (overrides: Record<string, unknown> = {}): VideoCardItem => ({
    id: 'card_1',
    bvid: 'BV1TestStory01',
    aid: 1001,
    cid: 2001,
    title: 'Vertical Story Demo',
    cover: 'https://i0.hdslb.com/bfs/archive/demo.jpg',
    ownerName: 'DemoUP',
    ownerMid: 42,
    ownerFace: 'https://i0.hdslb.com/bfs/face/demo.jpg',
    viewCount: 1200,
    danmakuCount: 15,
    likeCount: 88,
    duration: 30,
    pubdate: 1700000000,
    tname: '竖屏',
    badgeText: 'Story',
    isLive: false,
    roomId: 0,
    progressSec: 0,
    ...overrides
  } as VideoCardItem);

  it('resolves Story history decisions across >=1s watch, completion, quick swipe, incognito, guest, handoff & dedup', () => {
    assert.equal(STORY_HISTORY_MIN_WATCH_MS, 1000);
    assert.equal(STORY_PERIODIC_HEARTBEAT_INTERVAL_SEC, 12);
    assert.equal(STORY_HEARTBEAT_DEDUP_WINDOW_MS, 5000);

    const normal = storyResolveHistoryReport({
      incognitoMode: false,
      hasLoginCookie: true,
      storyReportQuickSwipe: false,
      handedOffToDetail: false,
      bvid: 'bv1StoryNormal1',
      cid: 9001,
      posMs: 3400,
      durationMs: 30000,
      completed: false,
      alreadyCompletedReported: false,
      isPeriodicTick: false,
      reportKey: 'slide_1',
      lastCloudReportKey: '',
      lastCloudReportSec: -1,
      lastCloudReportTsMs: 0,
      nowMs: 100000
    });
    assert.equal(normal.cleanBvid, 'BV1StoryNormal1');
    assert.equal(normal.shouldMarkWatched, true);
    assert.equal(normal.persistWatched, true);
    assert.equal(normal.shouldRecordProgress, true);
    assert.equal(normal.progressSec, 3);
    assert.equal(normal.shouldPushLocalHistory, true);
    assert.equal(normal.localProgressSec, 3);
    assert.equal(normal.localCompleted, false);
    assert.equal(normal.shouldReportCloud, true);
    assert.equal(normal.cloudPlayedSec, 3);

    const quickOff = storyResolveHistoryReport({
      incognitoMode: false,
      hasLoginCookie: true,
      storyReportQuickSwipe: false,
      handedOffToDetail: false,
      bvid: 'BV1QuickOff',
      cid: 9002,
      posMs: 450,
      durationMs: 20000,
      completed: false,
      alreadyCompletedReported: false,
      isPeriodicTick: false,
      reportKey: 'slide_2',
      lastCloudReportKey: '',
      lastCloudReportSec: -1,
      lastCloudReportTsMs: 0,
      nowMs: 100000
    });
    assert.equal(quickOff.shouldPushLocalHistory, false);
    assert.equal(quickOff.shouldReportCloud, false);
    assert.equal(quickOff.shouldRecordProgress, false);

    const quickOn = storyResolveHistoryReport({
      incognitoMode: false,
      hasLoginCookie: true,
      storyReportQuickSwipe: true,
      handedOffToDetail: false,
      bvid: 'BV1QuickOn',
      cid: 9003,
      posMs: 400,
      durationMs: 20000,
      completed: false,
      alreadyCompletedReported: false,
      isPeriodicTick: false,
      reportKey: 'slide_3',
      lastCloudReportKey: '',
      lastCloudReportSec: -1,
      lastCloudReportTsMs: 0,
      nowMs: 100000
    });
    assert.equal(quickOn.shouldPushLocalHistory, true);
    assert.equal(quickOn.localProgressSec, 1);
    assert.equal(quickOn.shouldReportCloud, true);
    assert.equal(quickOn.cloudPlayedSec, 1);
    assert.equal(quickOn.shouldRecordProgress, false);

    const incog = storyResolveHistoryReport({
      incognitoMode: true,
      hasLoginCookie: true,
      storyReportQuickSwipe: true,
      handedOffToDetail: false,
      bvid: 'BV1Incog',
      cid: 9004,
      posMs: 18000,
      durationMs: 18000,
      completed: true,
      alreadyCompletedReported: false,
      isPeriodicTick: false,
      reportKey: 'slide_4',
      lastCloudReportKey: '',
      lastCloudReportSec: -1,
      lastCloudReportTsMs: 0,
      nowMs: 100000
    });
    assert.equal(incog.shouldMarkWatched, true);
    assert.equal(incog.persistWatched, false);
    assert.equal(incog.shouldPushLocalHistory, false);
    assert.equal(incog.shouldReportCloud, false);
    assert.equal(incog.shouldRecordProgress, false);
    assert.equal(incog.markCompletedId, false);

    const guestDone = storyResolveHistoryReport({
      incognitoMode: false,
      hasLoginCookie: false,
      storyReportQuickSwipe: false,
      handedOffToDetail: false,
      bvid: 'BV1GuestDone',
      cid: 9005,
      posMs: 15000,
      durationMs: 15000,
      completed: true,
      alreadyCompletedReported: false,
      isPeriodicTick: false,
      reportKey: 'slide_5',
      lastCloudReportKey: '',
      lastCloudReportSec: -1,
      lastCloudReportTsMs: 0,
      nowMs: 100000
    });
    assert.equal(guestDone.shouldPushLocalHistory, true);
    assert.equal(guestDone.localCompleted, true);
    assert.equal(guestDone.localProgressSec, 15);
    assert.equal(guestDone.shouldReportCloud, false);
    assert.equal(guestDone.markCompletedId, true);

    const postDoneDepart = storyResolveHistoryReport({
      incognitoMode: false,
      hasLoginCookie: true,
      storyReportQuickSwipe: false,
      handedOffToDetail: false,
      bvid: 'BV1GuestDone',
      cid: 9005,
      posMs: 14900,
      durationMs: 15000,
      completed: false,
      alreadyCompletedReported: true,
      isPeriodicTick: false,
      reportKey: 'slide_5',
      lastCloudReportKey: 'slide_5',
      lastCloudReportSec: -1,
      lastCloudReportTsMs: 99950,
      nowMs: 100000
    });
    assert.equal(postDoneDepart.shouldPushLocalHistory, false);
    assert.equal(postDoneDepart.shouldRecordProgress, false);
    assert.equal(postDoneDepart.shouldReportCloud, false);

    const deduped = storyResolveHistoryReport({
      incognitoMode: false,
      hasLoginCookie: true,
      storyReportQuickSwipe: false,
      handedOffToDetail: false,
      bvid: 'BV1Dedup',
      cid: 9006,
      posMs: 5200,
      durationMs: 40000,
      completed: false,
      alreadyCompletedReported: false,
      isPeriodicTick: false,
      reportKey: 'slide_6',
      lastCloudReportKey: 'slide_6',
      lastCloudReportSec: 5,
      lastCloudReportTsMs: 99800,
      nowMs: 100000
    });
    assert.equal(deduped.shouldPushLocalHistory, true);
    assert.equal(deduped.shouldReportCloud, false);

    const handedOff = storyResolveHistoryReport({
      incognitoMode: false,
      hasLoginCookie: true,
      storyReportQuickSwipe: true,
      handedOffToDetail: true,
      bvid: 'BV1HandedOff',
      cid: 9007,
      posMs: 8000,
      durationMs: 40000,
      completed: false,
      alreadyCompletedReported: false,
      isPeriodicTick: false,
      reportKey: 'slide_7',
      lastCloudReportKey: '',
      lastCloudReportSec: -1,
      lastCloudReportTsMs: 0,
      nowMs: 100000
    });
    assert.equal(handedOff.shouldPushLocalHistory, false);
    assert.equal(handedOff.shouldReportCloud, false);
  });

  it('triggers 12s periodic Story heartbeat cleanly and builds normalized local history items', () => {
    assert.equal(storyShouldTriggerPeriodicHeartbeat(11999, 0), false);
    assert.equal(storyShouldTriggerPeriodicHeartbeat(12000, 0), true);
    assert.equal(storyShouldTriggerPeriodicHeartbeat(20000, 12), false);
    assert.equal(storyShouldTriggerPeriodicHeartbeat(24000, 12), true);
    assert.equal(storyShouldTriggerPeriodicHeartbeat(12000, 25), true);

    const item = storyBuildLocalHistoryItem({
      item: makeCard({ bvid: 'bv1LowerCase1', aid: 0, badgeText: 'Story' }),
      bvid: 'bv1LowerCase1',
      aid: 778899,
      cid: 5566,
      ownerFace: 'https://i0.hdslb.com/bfs/face/new.jpg',
      viewCount: 9999,
      durationSec: 45,
      progressSec: 12,
      completed: false,
      nowSec: 1730000000,
      width: 1080,
      height: 1920
    });
    assert.equal(item.id, 'lh_story_BV1LowerCase1');
    assert.equal(item.bvid, 'BV1LowerCase1');
    assert.equal(item.aid, 778899);
    assert.equal(item.cid, 5566);
    assert.equal(item.pubdate, 1730000000);
    assert.equal(item.localWatchedAtSec, 1730000000);
    assert.equal(item.badgeText, '');
    assert.equal(item.historyBusiness, 'archive');
    assert.equal(item.progressSec, 12);

    const doneItem = storyBuildLocalHistoryItem({
      item: makeCard({ badgeText: 'Story' }),
      bvid: 'BV1DoneCard',
      aid: 1002,
      cid: 2002,
      ownerFace: '',
      viewCount: 0,
      durationSec: 25,
      progressSec: 24,
      completed: true,
      nowSec: 1730000050
    });
    assert.equal(doneItem.badgeText, '已看完');
    assert.equal(doneItem.progressSec, 25);
  });

  it('merges recent <=5min local Story/VOD history into cloud list without resurrecting stale cloud-deleted items', () => {
    assert.equal(HISTORY_LOCAL_MERGE_WINDOW_SEC, 300);
    assert.equal(HISTORY_DELETE_GUARD_MS, 20000);

    const nowSec = 1730001000;
    const cloudOld = makeCard({ id: 'his_c1', bvid: 'BV1CloudOld', pubdate: nowSec - 600, badgeText: '' });
    const cloudDup = makeCard({ id: 'his_c2', bvid: 'BV1FreshStory', pubdate: nowSec - 20, badgeText: '' });
    const localFreshStory = makeCard({
      id: 'lh_story_BV1Fresh2',
      bvid: 'BV1Fresh2',
      pubdate: nowSec - 15,
      localWatchedAtSec: nowSec - 15,
      badgeText: ''
    });
    const localFreshVodOldPubdate = makeCard({
      id: 'lh_BV1OldUpload',
      bvid: 'BV1OldUpload',
      pubdate: 1600000000,
      localWatchedAtSec: nowSec - 5,
      badgeText: ''
    });
    const localStaleDeletedOnWeb = makeCard({
      id: 'lh_story_BV1Stale',
      bvid: 'BV1Stale',
      pubdate: nowSec - 400,
      localWatchedAtSec: nowSec - 400,
      badgeText: ''
    });
    const localLive = makeCard({
      id: 'local_live_888',
      bvid: '',
      aid: 888,
      roomId: 888,
      isLive: true,
      pubdate: nowSec - 1200,
      badgeText: '直播中'
    });
    const localFreshDup = makeCard({
      id: 'lh_story_BV1FreshStory',
      bvid: 'bv1FreshStory',
      pubdate: nowSec - 10,
      localWatchedAtSec: nowSec - 10,
      badgeText: ''
    });

    assert.equal(historyItemKey(localFreshDup), 'v_BV1FreshStory');
    assert.equal(historyEffectiveWatchTs(localFreshVodOldPubdate), nowSec - 5);

    const merged = mergeCloudHistoryWithRecentLocal(
      [cloudDup, cloudOld],
      [localFreshVodOldPubdate, localFreshStory, localFreshDup, localStaleDeletedOnWeb, localLive],
      nowSec,
      new Set<string>(),
      HISTORY_LOCAL_MERGE_WINDOW_SEC,
      true,
      false
    );
    const bvidsOrRooms = merged.map((v) => (v.isLive ? `live_${v.roomId}` : v.bvid));
    assert.deepEqual(bvidsOrRooms, ['BV1OldUpload', 'BV1Fresh2', 'BV1FreshStory', 'BV1CloudOld', 'live_888']);

    const withDeleteGuard = mergeCloudHistoryWithRecentLocal(
      [cloudDup, cloudOld],
      [localFreshStory],
      nowSec,
      new Set<string>(['v_BV1FreshStory', 'v_BV1Fresh2']),
      HISTORY_LOCAL_MERGE_WINDOW_SEC,
      true,
      false
    );
    assert.deepEqual(withDeleteGuard.map((v) => v.bvid), ['BV1CloudOld']);

    const afterClear = mergeCloudHistoryWithRecentLocal(
      [cloudDup],
      [localFreshStory],
      nowSec,
      undefined,
      HISTORY_LOCAL_MERGE_WINDOW_SEC,
      true,
      true
    );
    assert.equal(afterClear.length, 0);

    const cloudEmptyWithStale = mergeCloudHistoryWithRecentLocal(
      [],
      [localStaleDeletedOnWeb],
      nowSec,
      undefined,
      HISTORY_LOCAL_MERGE_WINDOW_SEC,
      true,
      false
    );
    assert.equal(cloudEmptyWithStale.length, 0);

    const cloudEmptyWithFresh = mergeCloudHistoryWithRecentLocal(
      [],
      [localFreshStory, localStaleDeletedOnWeb],
      nowSec,
      undefined,
      HISTORY_LOCAL_MERGE_WINDOW_SEC,
      true,
      false
    );
    assert.deepEqual(cloudEmptyWithFresh.map((v) => v.bvid), ['BV1Fresh2']);

    const offline = mergeCloudHistoryWithRecentLocal(
      [],
      [localFreshStory, localStaleDeletedOnWeb],
      nowSec,
      undefined,
      HISTORY_LOCAL_MERGE_WINDOW_SEC,
      false,
      false
    );
    assert.deepEqual(offline.map((v) => v.bvid), ['BV1Fresh2', 'BV1Stale']);
  });

  it('builds actionable empty-state guides across search, incognito, guest, and logged-in history views', () => {
    const searchEmpty = resolveHistoryEmptyGuide('all', 5, true, false, true);
    assert.equal(searchEmpty.actionKind, 'clear_search');
    assert.equal(searchEmpty.iconKind, 'search');

    const incogGuide = resolveHistoryEmptyGuide('archive', 0, false, true, true);
    assert.equal(incogGuide.actionKind, 'disable_incognito');
    assert.equal(incogGuide.secondaryKind, 'open_story_settings');
    assert.equal(incogGuide.iconKind, 'incognito');
    assert.ok(incogGuide.desc.includes('无痕观看模式'));

    const guestGuide = resolveHistoryEmptyGuide('all', 0, false, false, false);
    assert.equal(guestGuide.actionKind, 'open_login');
    assert.equal(guestGuide.secondaryKind, 'open_story_settings');
    assert.ok(guestGuide.desc.includes('1 秒'));

    const loggedInGuide = resolveHistoryEmptyGuide('archive', 0, false, false, true);
    assert.equal(loggedInGuide.actionKind, 'open_story_settings');
    assert.equal(loggedInGuide.secondaryKind, 'none');
    assert.ok(loggedInGuide.desc.includes('竖向流'));

    const liveGuide = resolveHistoryEmptyGuide('live', 0, false, false, true);
    assert.equal(liveGuide.title, '暂无直播观看历史');
    assert.equal(liveGuide.actionKind, 'open_story_settings');
  });

  it('locks down #394 wiring across StoryPage, BiliVideoActionApi, HistoryPage, MineTabPage, SettingsPlayerPages & SettingsRegistry', () => {
    const storySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/story/StoryPage.ets'), 'utf8');
    const actionApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliVideoActionApi.ets'), 'utf8');
    const histSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/HistoryPage.ets'), 'utf8');
    const mineSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/MineTabPage.ets'), 'utf8');
    const playerSetSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/settings/SettingsPlayerPages.ets'), 'utf8');
    const prefsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/PrefsStore.ets'), 'utf8');

    assert.equal(storySrc.includes('storyResolveHistoryReport({'), true);
    assert.equal(storySrc.includes('storyShouldTriggerPeriodicHeartbeat('), true);
    assert.equal(storySrc.includes('storyBuildLocalHistoryItem({'), true);
    assert.equal(storySrc.includes('PrefsStore.pushLocalHistory(card);'), true);
    assert.equal(storySrc.includes('PrefsStore.flushLocalHistoryNow();'), true);
    assert.equal(storySrc.includes('StorageKeys.MINE_ASSETS_TICK'), true);
    assert.equal(storySrc.includes('StorageKeys.MINE_HISTORY_TICK'), true);

    const hbStart = actionApiSrc.indexOf('static async reportHeartbeat(');
    const hbEnd = actionApiSrc.indexOf('static async fetchBiliAiSummary(', hbStart);
    assert.ok(hbStart > 0 && hbEnd > hbStart);
    const hbBody = actionApiSrc.slice(hbStart, hbEnd);
    assert.equal(hbBody.includes('await BiliHttp.ensureBuvid();'), true);
    assert.equal(hbBody.includes('BiliVideoActionApi.buildWebVideoHeaders(cleanBv)'), true);

    assert.equal(histSrc.includes('StorageKeys.MINE_HISTORY_TICK'), true);
    assert.equal(histSrc.includes('StorageKeys.GENERAL_REV'), true);
    assert.equal(histSrc.includes('mergeCloudHistoryWithRecentLocal('), true);
    assert.equal(histSrc.includes('resolveHistoryEmptyGuide('), true);
    assert.equal(histSrc.includes(".id('history_empty_view_' + tab)"), true);
    assert.equal(histSrc.includes(".id('history_empty_secondary_' + tab)"), true);
    assert.equal(histSrc.includes("makeSettingsAnchorParam('story_quick_swipe')"), true);

    assert.equal(mineSrc.includes('mergeCloudHistoryWithRecentLocal('), true);
    assert.equal(mineSrc.includes('this.applyHistoryItems(this.mergeCloudPreviewWithRecentLocal(res.items));'), true);
    assert.equal(mineSrc.includes('this.applyHistoryItems(this.mergeCloudPreviewWithRecentLocal(hRes.items));'), true);
    assert.equal(prefsSrc.includes('static flushLocalHistoryNow(): void'), true);
    assert.equal(prefsSrc.includes('item.localWatchedAtSec = Math.floor(Date.now() / 1000);'), true);

    assert.equal(playerSetSrc.includes(".id('settings_story_report_quick_swipe')"), true);
    assert.equal(playerSetSrc.includes('正常观看竖屏流（满 1 秒）默认保存观看历史'), true);
    assert.equal(playerSetSrc.includes("this.anchorId === 'story_quick_swipe'"), true);
    assert.equal(playerSetSrc.includes("this.highlightAnchor === 'season_preview'"), true, 'Must preserve simple-mode season_preview highlight');
    assert.equal(playerSetSrc.includes("this.highlightAnchor === 'screen_panel'"), true, 'Must preserve simple-mode screen_panel highlight');

    const searchQueries = ['竖向流历史', 'Story 历史', '不保存历史', '快划'];
    for (const q of searchQueries) {
      const hits = SETTINGS_SEARCH_INDEX.filter((it) => matchSettingsSearchRank(it, q, false, false) > 0);
      assert.equal(
        hits.some((it) => it.id === 'sr_story_quick_swipe_history' && it.anchorId === 'story_quick_swipe'),
        true,
        `Settings search must surface sr_story_quick_swipe_history for query "${q}"`
      );
    }
  });
});

// ============================================================================
// Suite 103: Player Back-to-Previous-Video Related List Preservation & Zero-Reload Restore (#433)
// ============================================================================
describe('Suite 103: Player Back-to-Previous-Video Related List Preservation & Zero-Reload Restore (#433)', () => {
  function makeRelCard(bvid: string, idx: number): VideoCardItem {
    return {
      id: `rel_${bvid}_${idx}`,
      bvid: bvid,
      aid: 10000 + idx,
      cid: 20000 + idx,
      title: `Related ${bvid}`,
      cover: `https://i0.hdslb.com/${bvid}.jpg`,
      ownerName: `UP_${idx}`,
      ownerMid: 500 + idx,
      ownerFace: '',
      viewCount: 1000 + idx,
      danmakuCount: 10,
      likeCount: 50,
      duration: 120,
      pubdate: 1700000000,
      tname: 'tech',
      badgeText: '',
      isLive: false,
      roomId: 0,
      progressSec: 0
    };
  }

  function makeDetail(bvid: string, title: string, pagesCount: number): VideoDetailModel {
    return {
      bvid: bvid,
      aid: 1001,
      cid: 2001,
      title: title,
      desc: 'desc',
      cover: '',
      ownerName: 'UP',
      ownerMid: 1,
      ownerFace: '',
      viewCount: 10,
      danmakuCount: 1,
      likeCount: 2,
      coinCount: 1,
      favoriteCount: 1,
      shareCount: 1,
      replyCount: 3,
      duration: 180,
      pubdate: 1700000000,
      tname: 'tech',
      pages: pagesCount > 0 ? [{ cid: 2001, page: 1, part: 'P1', duration: 180 }] : []
    };
  }

  it('captures effective related & detail snapshots even while transition deferred buffers are in flight', () => {
    const activeRel = [makeRelCard('BV1A1', 0), makeRelCard('BV1A2', 1)];
    const pendingRel = [makeRelCard('BV1P1', 0), makeRelCard('BV1P2', 1)];

    const snap1 = resolveEffectiveRelatedSnapshot(activeRel, pendingRel, 'BV1CUR', 7, 'BV1CUR', 7);
    assert.deepEqual(snap1.map((v) => v.bvid), ['BV1A1', 'BV1A2']);
    assert.notEqual(snap1, activeRel);

    const snap2 = resolveEffectiveRelatedSnapshot([], pendingRel, 'BV1CUR', 7, 'BV1CUR', 7);
    assert.deepEqual(snap2.map((v) => v.bvid), ['BV1P1', 'BV1P2']);
    assert.notEqual(snap2, pendingRel);

    assert.deepEqual(resolveEffectiveRelatedSnapshot([], pendingRel, 'BV1OTHER', 7, 'BV1CUR', 7), []);
    assert.deepEqual(resolveEffectiveRelatedSnapshot([], pendingRel, 'BV1CUR', 6, 'BV1CUR', 7), []);
    assert.deepEqual(resolveEffectiveRelatedSnapshot([], null, 'BV1CUR', 7, 'BV1CUR', 7), []);

    const stub = makeDetail('BV1CUR', 'stub', 0);
    const full = makeDetail('BV1CUR', 'full', 1);
    assert.equal(resolveEffectiveDetailSnapshot(stub, full, 7, 'BV1CUR', 7, false), full);
    assert.equal(resolveEffectiveDetailSnapshot(stub, full, 6, 'BV1CUR', 7, false), stub);
    assert.equal(resolveEffectiveDetailSnapshot(makeDetail('BV1OLD', 'old', 1), null, 7, 'BV1CUR', 7, false), null);
    assert.equal(resolveEffectiveDetailSnapshot(stub, full, 7, '', 7, true), full);
  });

  it('preserves same-session pending related on clearPendingSecondaryLoads(false) and skips redundant fetchRelated', () => {
    const saved = [makeRelCard('BV1R1', 0), makeRelCard('BV1R2', 1), makeRelCard('BV1R3', 2)];

    assert.equal(shouldPreservePendingRelatedOnSecondaryClear(false, saved, 'BV1PREV', 12, 'BV1PREV', 12), true);
    assert.equal(shouldPreservePendingRelatedOnSecondaryClear(true, saved, 'BV1PREV', 12, 'BV1PREV', 12), false);
    assert.equal(shouldPreservePendingRelatedOnSecondaryClear(false, saved, 'BV1OTHER', 12, 'BV1PREV', 12), false);
    assert.equal(shouldPreservePendingRelatedOnSecondaryClear(false, saved, 'BV1PREV', 11, 'BV1PREV', 12), false);
    assert.equal(shouldPreservePendingRelatedOnSecondaryClear(false, [], 'BV1PREV', 12, 'BV1PREV', 12), false);
    assert.equal(shouldPreservePendingRelatedOnSecondaryClear(false, null, 'BV1PREV', 12, 'BV1PREV', 12), false);

    assert.equal(shouldSkipRelatedFetchOnSecondaryLoad('BV1PREV', 12, 'BV1PREV', saved.length, null, '', 0), true);
    assert.equal(shouldSkipRelatedFetchOnSecondaryLoad('BV1PREV', 12, 'BV1PREV', 0, saved, 'BV1PREV', 12), true);
    assert.equal(shouldSkipRelatedFetchOnSecondaryLoad('BV1PREV', 12, '', 0, saved, 'BV1PREV', 12), true);

    assert.equal(shouldSkipRelatedFetchOnSecondaryLoad('BV1PREV', 12, 'BV1PREV', 0, null, '', 0), false);
    assert.equal(shouldSkipRelatedFetchOnSecondaryLoad('BV1NEXT', 13, 'BV1PREV', saved.length, null, '', 0), false);
    assert.equal(shouldSkipRelatedFetchOnSecondaryLoad('BV1PREV', 12, '', 0, saved, 'BV1PREV', 11), false);
    assert.equal(shouldSkipRelatedFetchOnSecondaryLoad('', 12, '', saved.length, saved, '', 12), false);

    assert.equal(resolveHistoryScrollRestoreY(520, true), 520);
    assert.equal(resolveHistoryScrollRestoreY(520, false), 0);
    assert.equal(resolveHistoryScrollRestoreY(0, true), 0);
    assert.equal(resolveHistoryScrollRestoreY(-10, true), 0);
    assert.equal(resolveHistoryScrollRestoreY(undefined, true), 0);
    assert.equal(resolveHistoryScrollRestoreY(Number.NaN, true), 0);
  });

  it('locks down #433 immediate zero-reload related restore, PiP detail/related protection, scroll preservation & wiring', () => {
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const introSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerIntroTab.ets'), 'utf8');

    const clearStart = playerSrc.indexOf('private clearPendingSecondaryLoads(');
    assert.ok(clearStart >= 0);
    const clearBody = playerSrc.slice(clearStart, clearStart + 900);
    assert.equal(clearBody.includes('shouldPreservePendingRelatedOnSecondaryClear('), true);

    const secStart = playerSrc.indexOf('private triggerSecondaryLoads(');
    assert.ok(secStart >= 0);
    const secBody = playerSrc.slice(secStart, secStart + 1200);
    assert.equal(secBody.includes('shouldSkipRelatedFetchOnSecondaryLoad('), true);

    const popStart = playerSrc.indexOf('private popVideoHistory(');
    assert.ok(popStart >= 0);
    const popEnd = playerSrc.indexOf('private switchToBangumiInPlace(', popStart);
    assert.ok(popEnd > popStart);
    const popBody = playerSrc.slice(popStart, popEnd);
    assert.equal(popBody.includes('this.related = entry.relatedSnapshot.slice();'), true);
    assert.equal(popBody.includes('this.relatedEntered = true;'), true);
    assert.equal(popBody.includes("this.sessionScope.cancelSession('session.relatedEnter');"), true);
    assert.equal(popBody.includes('this.pendingRelatedAfterTransition = entry.relatedSnapshot.slice();'), false);

    const loadCallPos = popBody.indexOf('void this.loadVideoSession(');
    const restoreScrollPos = popBody.indexOf("scheduleSession('session.restoreScroll'");
    assert.ok(loadCallPos > 0 && restoreScrollPos > loadCallPos);

    const capStart = playerSrc.indexOf('private captureCurrentVideoHistoryEntry(');
    const capEnd = playerSrc.indexOf('private pushVideoHistoryEntry(', capStart);
    assert.ok(capStart >= 0 && capEnd > capStart);
    const capBody = playerSrc.slice(capStart, capEnd);
    assert.equal(capBody.includes('resolveEffectiveDetailSnapshot('), true);
    assert.equal(capBody.includes('resolveEffectiveRelatedSnapshot('), true);
    assert.equal(capBody.includes('introScrollY:'), true);
    assert.equal(capBody.includes('relatedScrollY:'), true);
    assert.equal(capBody.includes('dualRightTab:'), true);

    const pipSnapStart = playerSrc.indexOf('private capturePipSessionSnapshot(');
    const pipSnapEnd = playerSrc.indexOf('private applyRestoredPipSnapshot(', pipSnapStart);
    assert.ok(pipSnapStart > 0 && pipSnapEnd > pipSnapStart);
    const pipSnapBody = playerSrc.slice(pipSnapStart, pipSnapEnd);
    assert.equal(pipSnapBody.includes('resolveEffectiveDetailSnapshot('), true, 'PiP snapshot must preserve pendingDetailAfterHero');
    assert.equal(pipSnapBody.includes('resolveEffectiveRelatedSnapshot('), true, 'PiP snapshot must preserve pendingRelatedAfterTransition');

    const extPrevStart = playerSrc.indexOf('private handleExternalPlayPrevious(');
    const extPrevEnd = playerSrc.indexOf('private handleExternalPlayNext(', extPrevStart);
    assert.ok(extPrevStart >= 0 && extPrevEnd > extPrevStart);
    const extPrevBody = playerSrc.slice(extPrevStart, extPrevEnd);
    assert.equal(extPrevBody.includes('this.popVideoHistory(true, true)'), true);

    const relTabStart = introSrc.indexOf('export struct PlayerRelatedTabView');
    assert.ok(relTabStart >= 0);
    const relTabBody = introSrc.slice(relTabStart);
    assert.equal(relTabBody.includes('scroller: Scroller = new Scroller();'), true);
    assert.equal(relTabBody.includes('List({ space: 10, scroller: this.scroller })'), true);
    assert.equal(relTabBody.includes('onRelatedScroll'), true);
  });
});

// ============================================================================
// Suite 104: Clamped Vertical Drag Boundary Re-Anchoring for Volume & Brightness (#436)
// ============================================================================
describe('Suite 104: Clamped Vertical Drag Boundary Re-Anchoring for Volume & Brightness (#436)', () => {
  it('re-anchors volume immediately after overshooting 0% downward or 100% upward without dead travel', () => {
    const dragSpan = 200;
    const volState = new PlayerVolumeState();
    volState.volumeVal = 0.4;
    volState.beginGesture(0, 12);
    assert.equal(volState.volStartRatio, 0.4);
    assert.equal(volState.volPanStartOffsetY, 12);

    const s1 = playerComputeClampedVerticalStep(volState.volStartRatio, 52, volState.volPanStartOffsetY, dragSpan, 0.0, 1.0);
    assert.ok(Math.abs(s1.value - 0.2) < 1e-9);
    assert.equal(s1.clampedLow, false);
    assert.equal(s1.clampedHigh, false);
    assert.equal(s1.nextAnchorVal, 0.4);
    assert.equal(s1.nextAnchorOffsetY, 12);
    volState.reanchorGesture(s1.nextAnchorVal, s1.nextAnchorOffsetY);

    const s2 = playerComputeClampedVerticalStep(volState.volStartRatio, 92, volState.volPanStartOffsetY, dragSpan, 0.0, 1.0);
    assert.equal(s2.value, 0.0);
    assert.equal(s2.clampedLow, true);
    assert.equal(s2.nextAnchorVal, 0.0);
    assert.equal(s2.nextAnchorOffsetY, 92);
    volState.reanchorGesture(s2.nextAnchorVal, s2.nextAnchorOffsetY);

    // Continue overshooting downward far past 0% (offsetY = 260, +168vp past 0%)
    const s3 = playerComputeClampedVerticalStep(volState.volStartRatio, 260, volState.volPanStartOffsetY, dragSpan, 0.0, 1.0);
    assert.equal(s3.value, 0.0);
    assert.equal(s3.clampedLow, true);
    assert.equal(s3.nextAnchorVal, 0.0);
    assert.equal(s3.nextAnchorOffsetY, 260);
    volState.reanchorGesture(s3.nextAnchorVal, s3.nextAnchorOffsetY);

    // Reverse upward by just 4vp without lifting finger: volume rises IMMEDIATELY to 2%
    const s4 = playerComputeClampedVerticalStep(volState.volStartRatio, 256, volState.volPanStartOffsetY, dragSpan, 0.0, 1.0);
    assert.ok(Math.abs(s4.value - 0.02) < 1e-9, `expected immediate rise to 0.02, got ${s4.value}`);
    assert.equal(s4.clampedLow, false);
    assert.equal(s4.nextAnchorVal, 0.0);
    assert.equal(s4.nextAnchorOffsetY, 260);
    volState.reanchorGesture(s4.nextAnchorVal, s4.nextAnchorOffsetY);

    const s5 = playerComputeClampedVerticalStep(volState.volStartRatio, -40, volState.volPanStartOffsetY, dragSpan, 0.0, 1.0);
    assert.equal(s5.value, 1.0);
    assert.equal(s5.clampedHigh, true);
    assert.equal(s5.nextAnchorVal, 1.0);
    assert.equal(s5.nextAnchorOffsetY, -40);
    volState.reanchorGesture(s5.nextAnchorVal, s5.nextAnchorOffsetY);

    const s6 = playerComputeClampedVerticalStep(volState.volStartRatio, -180, volState.volPanStartOffsetY, dragSpan, 0.0, 1.0);
    assert.equal(s6.value, 1.0);
    assert.equal(s6.clampedHigh, true);
    assert.equal(s6.nextAnchorOffsetY, -180);
    volState.reanchorGesture(s6.nextAnchorVal, s6.nextAnchorOffsetY);

    // Reverse downward by 6vp without lifting finger: volume drops IMMEDIATELY to 97%
    const s7 = playerComputeClampedVerticalStep(volState.volStartRatio, -174, volState.volPanStartOffsetY, dragSpan, 0.0, 1.0);
    assert.ok(Math.abs(s7.value - 0.97) < 1e-9, `expected immediate drop to 0.97, got ${s7.value}`);
    assert.equal(s7.clampedHigh, false);
    assert.equal(s7.nextAnchorVal, 1.0);
    assert.equal(s7.nextAnchorOffsetY, -180);
  });

  it('re-anchors brightness at both 2% floor and 100% ceiling, clamps sub-floor start, and keeps haptics spam-free', () => {
    const tracker = new BrightnessHapticTracker();
    let anchorBright = 0.0;
    let anchorY = 0;
    tracker.begin(anchorBright);

    const b1 = playerComputeBrightnessStep(anchorBright, 120, anchorY, 400, true);
    assert.equal(b1.brightness, BRIGHTNESS_HAPTIC_MIN);
    assert.equal(b1.pct, 2);
    assert.equal(b1.nextAnchorVal, BRIGHTNESS_HAPTIC_MIN);
    assert.equal(b1.nextAnchorOffsetY, 120);
    assert.equal(tracker.update(b1.brightness, true, true), false);
    anchorBright = b1.nextAnchorVal;
    anchorY = b1.nextAnchorOffsetY;

    const b2 = playerComputeBrightnessStep(anchorBright, 110, anchorY, 400, true);
    assert.ok(b2.brightness > BRIGHTNESS_HAPTIC_MIN + 0.03, `expected immediate brightness increase, got ${b2.brightness}`);
    assert.equal(b2.nextAnchorVal, BRIGHTNESS_HAPTIC_MIN);
    assert.equal(b2.nextAnchorOffsetY, 120);
    assert.equal(tracker.update(b2.brightness, true, true), true);
    anchorBright = b2.nextAnchorVal;
    anchorY = b2.nextAnchorOffsetY;

    const b3 = playerComputeBrightnessStep(anchorBright, -500, anchorY, 400, true);
    assert.equal(b3.brightness, BRIGHTNESS_HAPTIC_MAX);
    assert.equal(b3.pct, 100);
    assert.equal(b3.nextAnchorVal, BRIGHTNESS_HAPTIC_MAX);
    assert.equal(b3.nextAnchorOffsetY, -500);
    assert.equal(tracker.update(b3.brightness, true, true), true);
    anchorBright = b3.nextAnchorVal;
    anchorY = b3.nextAnchorOffsetY;

    const b4 = playerComputeBrightnessStep(anchorBright, -650, anchorY, 400, true);
    assert.equal(b4.brightness, BRIGHTNESS_HAPTIC_MAX);
    assert.equal(b4.nextAnchorOffsetY, -650);
    assert.equal(tracker.update(b4.brightness, true, true), false);
    anchorBright = b4.nextAnchorVal;
    anchorY = b4.nextAnchorOffsetY;

    const b5 = playerComputeBrightnessStep(anchorBright, -640, anchorY, 400, true);
    assert.ok(b5.brightness < BRIGHTNESS_HAPTIC_MAX - 0.03, `expected immediate brightness decrease, got ${b5.brightness}`);
    assert.equal(b5.nextAnchorVal, BRIGHTNESS_HAPTIC_MAX);
    assert.equal(b5.nextAnchorOffsetY, -650);
  });

  it('handles non-finite inputs and zero dragSpan defensively without NaN poisoning', () => {
    const res = playerComputeClampedVerticalStep(Number.NaN, Number.NaN, Number.NaN, 0, 0.0, 1.0);
    assert.equal(Number.isFinite(res.value), true);
    assert.equal(Number.isFinite(res.nextAnchorVal), true);
    assert.equal(Number.isFinite(res.nextAnchorOffsetY), true);
    assert.equal(res.value, 0.0);
  });

  it('wires boundary re-anchoring consistently across PlayerPage (via PlayerVolumeState) and sibling LivePlayerPage', () => {
    const playerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/player/PlayerPage.ets'), 'utf8');
    const liveSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LivePlayerPage.ets'), 'utf8');

    assert.equal(playerSrc.includes('this.gestureStartBright = bStep.nextAnchorVal;'), true);
    assert.equal(playerSrc.includes('this.brightPanStartOffsetY = bStep.nextAnchorOffsetY;'), true);
    assert.equal(playerSrc.includes('playerComputeClampedVerticalStep('), true);
    assert.equal(playerSrc.includes('this.volState.reanchorGesture(vStep.nextAnchorVal, vStep.nextAnchorOffsetY);'), true);

    assert.equal(liveSrc.includes('playerComputeClampedVerticalStep('), true);
    assert.equal(liveSrc.includes('this.gestureBaseVal = step.nextAnchorVal;'), true);
    assert.equal(liveSrc.includes('this.gestureStartY = step.nextAnchorOffsetY;'), true);
    assert.equal(liveSrc.includes("const minVal: number = this.gestureKind === 'bright' ? BRIGHTNESS_HAPTIC_MIN : 0.0;"), true);
  });
});

// ============================================================================
// Suite 105: Relations Following UP Search & Unified Dynamic/Article Main Comment Pagination (#426)
// ============================================================================
describe('Suite 105: Relations Following UP Search & Dynamic/Article Main Comment Pagination (#426)', () => {
  const sampleUsers = [
    { mid: 946974, uname: '影视飓风', face: '', sign: '无限进步', isFollowed: true, isMutual: false },
    { mid: 123456, uname: 'TechGeekLab', face: '', sign: '数码评测', isFollowed: true, isMutual: true },
    { mid: 778899, uname: '普通作者', face: '', sign: '日常vlog', isFollowed: true, isMutual: false }
  ];

  const makeCmt = (rpid: string, text: string) => ({
    rpid,
    oid: '998877',
    type: 17,
    mid: 1001,
    uname: 'u_' + rpid,
    avatar: '',
    level: 5,
    content: text,
    likeCount: 10,
    replyCount: 0,
    isLiked: false,
    ctime: 1700000000,
    location: '',
    isTop: false,
    isUpOwner: false,
    subReplies: [],
    isGoods: false,
    images: []
  });

  it('normalizes following search queries and matches by nickname, local UP remark, and numeric UID', () => {
    assert.equal(RELATIONS_SEARCH_DEBOUNCE_MS, 280);
    assert.equal(normalizeRelationSearchQuery('  影视   飓风  '), '影视 飓风');
    assert.equal(matchesRelationUser(sampleUsers[0], '飓风', ''), true);
    assert.equal(matchesRelationUser(sampleUsers[1], 'techgeek', ''), true);
    assert.equal(matchesRelationUser(sampleUsers[2], '剪辑大佬', '我的剪辑大佬'), true);
    assert.equal(matchesRelationUser(sampleUsers[0], '946974', ''), true);
    assert.equal(matchesRelationUser(sampleUsers[0], '不匹配', '其他备注'), false);

    const remarks: Record<number, string> = { 778899: '宝藏UP' };
    const localHits = filterRelationUsersLocal(sampleUsers, '宝藏', (mid: number) => remarks[mid] ?? '');
    assert.deepEqual(localHits.map((u) => u.mid), [778899]);
  });

  it('merges server following search results with cached local remark/UID hits without duplicates', () => {
    const remarks: Record<number, string> = { 778899: '飓风剪辑参考' };
    const merged = mergeRelationSearchResults(
      [sampleUsers[0]],
      sampleUsers,
      '飓风',
      (mid: number) => remarks[mid] ?? ''
    );
    assert.deepEqual(merged.map((u) => u.mid), [946974, 778899]);

    const uidMerged = mergeRelationSearchResults([], sampleUsers, '123456');
    assert.deepEqual(uidMerged.map((u) => u.mid), [123456]);
  });

  it('arbitrates search strategy, empty copy, and footer summaries across tabs, self/other, and groups', () => {
    assert.equal(resolveRelationSearchStrategy('following', true, -1, '飓风'), 'server_all');
    assert.equal(resolveRelationSearchStrategy('following', true, 55, '飓风'), 'local_group');
    assert.equal(resolveRelationSearchStrategy('following', true, -1, '   '), 'none');
    assert.equal(resolveRelationSearchStrategy('following', false, -1, '飓风'), 'none');
    assert.equal(resolveRelationSearchStrategy('follower', true, -1, '飓风'), 'none');
    assert.equal(resolveRelationSearchStrategy('blacklist', true, -1, '飓风'), 'none');

    const grpEmpty = resolveRelationsEmptyCopy('following', '', 'local_group', '飓风', '数码');
    assert.equal(grpEmpty.actionKind, 'search_all');
    assert.equal(grpEmpty.title.includes('数码'), true);

    const allEmpty = resolveRelationsEmptyCopy('following', '', 'server_all', '不存在UP', '');
    assert.equal(allEmpty.actionKind, 'clear_search');

    assert.equal(resolveRelationsFooterSummary('server_all', 12, ''), '已显示全部匹配结果 · 共 12 人');
    assert.equal(resolveRelationsFooterSummary('local_group', 3, '特别关注'), '特别关注内匹配 3 人');
    assert.equal(resolveRelationsFooterSummary('none', 45, ''), '已加载全部 · 共 45 人');
  });

  it('resolves main comment first-page state, multi-page merge, filtered auto-continue, and error retention', () => {
    const page1 = [makeCmt('1', 'a'), makeCmt('2', 'b')];
    const first = resolveMainCommentFirstPageState(page1, {
      ok: true, closed: false, errorCode: 0, errorMsg: '', rawCount: 20, filteredOutCount: 0, hasMore: true, serverTotalCount: 105
    });
    assert.equal(first.hasMore, true);
    assert.equal(first.closed, false);
    assert.equal(first.loadError, '');
    assert.equal(first.serverTotalCount, 105);

    const closedState = resolveMainCommentFirstPageState([], {
      ok: true, closed: true, errorCode: 12002, errorMsg: '评论区已关闭', rawCount: 0, filteredOutCount: 0, hasMore: false, serverTotalCount: 0
    });
    assert.equal(closedState.closed, true);
    assert.equal(closedState.hasMore, false);
    assert.equal(closedState.loadError, '');

    const step2 = resolveMainCommentLoadMoreStep(
      page1,
      [makeCmt('2', 'dup'), makeCmt('3', 'c'), makeCmt('4', 'd')],
      { ok: true, closed: false, errorCode: 0, errorMsg: '', rawCount: 20, filteredOutCount: 0, hasMore: true, serverTotalCount: 105 },
      0
    );
    assert.equal(step2.ok, true);
    assert.equal(step2.added, 2);
    assert.deepEqual(step2.merged.map((c) => c.rpid), ['1', '2', '3', '4']);
    assert.equal(step2.hasMore, true);
    assert.equal(step2.shouldAutoContinue, false);

    // Filtered empty page with server hasMore=true must auto-continue rather than prematurely terminating
    const filteredStep = resolveMainCommentLoadMoreStep(
      step2.merged,
      [],
      { ok: true, closed: false, errorCode: 0, errorMsg: '', rawCount: 20, filteredOutCount: 20, hasMore: true, serverTotalCount: 105 },
      0
    );
    assert.equal(filteredStep.ok, true);
    assert.equal(filteredStep.hasMore, true);
    assert.equal(filteredStep.shouldAutoContinue, true);

    // Network error during load-more must keep existing list and retain hasMore=true for retry
    const errStep = resolveMainCommentLoadMoreStep(
      step2.merged,
      [],
      { ok: false, closed: false, errorCode: -1, errorMsg: '网络连接异常', rawCount: 0, filteredOutCount: 0, hasMore: true, serverTotalCount: 105 },
      0
    );
    assert.equal(errStep.ok, false);
    assert.equal(errStep.hasMore, true);
    assert.equal(errStep.merged.length, 4);
    assert.equal(errStep.errorMsg, '网络连接异常');

    // Final page with is_end sets hasMore=false cleanly
    const endStep = resolveMainCommentLoadMoreStep(
      step2.merged,
      [makeCmt('5', 'e')],
      { ok: true, closed: false, errorCode: 0, errorMsg: '', rawCount: 1, filteredOutCount: 0, hasMore: false, serverTotalCount: 105 },
      0
    );
    assert.equal(endStep.hasMore, false);
    assert.equal(endStep.merged.length, 5);
  });

  it('triggers scroll prefetch accurately and resolves all comment footer kinds', () => {
    assert.equal(MAIN_COMMENT_LOAD_MORE_MAX_AUTO_SKIP, 3);
    assert.equal(MAIN_COMMENT_SCROLL_PRELOAD_VP, 360);
    assert.equal(shouldTriggerScrollLoadMore(false, false, 0, 800, 2400, 360), false);
    assert.equal(shouldTriggerScrollLoadMore(false, false, 500, 800, 2400, 360), false);
    assert.equal(shouldTriggerScrollLoadMore(false, false, 1300, 800, 2400, 360), true);
    assert.equal(shouldTriggerScrollLoadMore(true, false, 0, 800, 600, 360), true);

    assert.equal(resolveMainCommentFooterKind(true, '', true, 20, 100, true), 'loading_more');
    assert.equal(resolveMainCommentFooterKind(false, '网络异常', true, 20, 100, true), 'error');
    assert.equal(resolveMainCommentFooterKind(false, '', true, 20, 100, true), 'load_more');
    assert.equal(resolveMainCommentFooterKind(false, '', false, 3, 100, false), 'login_for_more');
    assert.equal(resolveMainCommentFooterKind(false, '', false, 42, 100, true), 'end');
    assert.equal(resolveMainCommentFooterKind(false, '', false, 0, 0, true), 'none');
  });

  it('guards #426 whole-repo wiring across BiliUpSpaceApi, BiliUserApi, RelationsPage, CommentThreadController, MainCommentStateViews, DynamicDetailPage & ArticleDetailPage', () => {
    const upApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliUpSpaceApi.ets'), 'utf8');
    const userApiSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/api/BiliUserApi.ets'), 'utf8');
    const relSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/mine/RelationsPage.ets'), 'utf8');
    const ctrlSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/comment/CommentThreadController.ets'), 'utf8');
    const viewsSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/MainCommentStateViews.ets'), 'utf8');
    const dynSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/dynamic/DynamicDetailPage.ets'), 'utf8');
    const artSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/article/ArticleDetailPage.ets'), 'utf8');

    assert.equal(upApiSrc.includes('/x/relation/followings/search'), true);
    assert.equal(userApiSrc.includes('static async searchFollowings('), true);
    assert.equal(relSrc.includes('StorageKeys.UP_REMARK_REV'), true);
    assert.equal(relSrc.includes(".id('relations_search_input')"), true);
    assert.equal(relSrc.includes(".id('relations_search_clear_btn')"), true);
    assert.equal(relSrc.includes(".id('relations_search_submit_btn')"), true);
    assert.equal(relSrc.includes(".id('relations_search_all_btn')"), true);
    assert.equal(relSrc.includes('BiliUserApi.searchFollowings('), true);
    assert.equal(relSrc.includes('previewText?: PreviewText'), true, 'RelationsPage search input must guard IME composition');

    // Architectural elevation: shared main comment pagination controller & reusable state/footer components
    assert.equal(ctrlSrc.includes('resetMainPagination(): void'), true);
    assert.equal(ctrlSrc.includes('async loadMoreMainComments(opts: MainCommentLoadMoreOpts)'), true);
    assert.equal(ctrlSrc.includes('BiliVideoApi.getLastCommentFetchMeta(cleanOid, opts.type, opts.sort)'), true);
    assert.equal(viewsSrc.includes('export struct MainCommentEmptyStateView'), true);
    assert.equal(viewsSrc.includes('export struct MainCommentPaginationFooter'), true);

    assert.equal(dynSrc.includes('this.threadCtrl.resetMainPagination();'), true);
    assert.equal(dynSrc.includes('this.threadCtrl.loadMoreMainComments({'), true);
    assert.equal(dynSrc.includes('BiliVideoApi.getLastCommentFetchMeta(oid, ctype, reqSort)'), true);
    assert.equal(dynSrc.includes("loadMoreBtnId: 'dyn_comments_load_more_btn'"), true);
    assert.equal(dynSrc.includes("retryBtnId: 'dyn_comments_retry_more_btn'"), true);
    assert.equal(dynSrc.includes('onScrollEdge((side: Edge)'), true);

    assert.equal(artSrc.includes('this.threadCtrl.resetMainPagination();'), true);
    assert.equal(artSrc.includes('this.threadCtrl.loadMoreMainComments({'), true);
    assert.equal(artSrc.includes('BiliVideoApi.getLastCommentFetchMeta(targetOid, targetType, targetSort)'), true);
    assert.equal(artSrc.includes("loadMoreBtnId: 'article_comments_load_more_btn'"), true);
    assert.equal(artSrc.includes("retryBtnId: 'article_comments_retry_more_btn'"), true);
    assert.equal(artSrc.includes('onScrollEdge((side: Edge)'), true);
  });
});

// ============================================================================
// Suite 106: Rich Emote Input Rendering, Lossless Token Codec & Whole-Repo Sibling Wiring (#439)
// ============================================================================
describe('Suite 106: Rich Emote Input Rendering, Lossless Token Codec & Whole-Repo Wiring (#439)', () => {
  it('parses mixed emote drafts and round-trips spans back to exact Bilibili protocol tokens without losing unknown brackets', () => {
    const urlMap: Record<string, string> = {
      '[doge]': 'https://i0.hdslb.com/bfs/emote/doge.png',
      '[笑哭]': '//i0.hdslb.com/bfs/emote/xiaoku.png',
      '[大表情]': 'http://i0.hdslb.com/bfs/emote/big.png'
    };
    const lookup = (tok: string): string => urlMap[tok] ?? '';
    const isLarge = (tok: string): boolean => tok === '[大表情]';

    assert.deepEqual(parseEmoteInputParts('', lookup, isLarge), []);
    assert.deepEqual(parseEmoteInputParts('纯文本无表情', lookup, isLarge), [
      { isEmote: false, text: '纯文本无表情', url: '', large: false }
    ]);

    const raw = '你好[未知码]世界[doge][笑哭]\n下一行[大表情]!';
    const parts = parseEmoteInputParts(raw, lookup, isLarge);
    assert.equal(parts.length, 6);
    assert.deepEqual(parts[0], { isEmote: false, text: '你好[未知码]世界', url: '', large: false });
    assert.deepEqual(parts[1], { isEmote: true, text: '[doge]', url: 'https://i0.hdslb.com/bfs/emote/doge.png', large: false });
    assert.deepEqual(parts[2], { isEmote: true, text: '[笑哭]', url: 'https://i0.hdslb.com/bfs/emote/xiaoku.png', large: false });
    assert.deepEqual(parts[3], { isEmote: false, text: '\n下一行', url: '', large: false });
    assert.deepEqual(parts[4], { isEmote: true, text: '[大表情]', url: 'https://i0.hdslb.com/bfs/emote/big.png', large: true });
    assert.deepEqual(parts[5], { isEmote: false, text: '!', url: '', large: false });

    const reg = new EmoteTokenSourceRegistry();
    reg.register('[doge]', 'file://com.balabala.app/cache/emote_cache/aaa.png', parts[1].url);
    reg.register('[笑哭]', 'file://com.balabala.app/cache/emote_cache/bbb.png', parts[2].url);
    reg.register('[大表情]', 'file://com.balabala.app/cache/emote_cache/ccc.png', parts[4].url);

    const spans: EmoteInputSpanLike[] = parts.map((p) => {
      if (p.isEmote) {
        return { isImage: true, textValue: '', imageSource: reg.primarySourceOf(p.text) };
      }
      return { isImage: false, textValue: p.text, imageSource: '' };
    });
    assert.equal(computeEditorSpansLength(spans), '你好[未知码]世界'.length + 1 + 1 + '\n下一行'.length + 1 + 1);
    assert.equal(serializeEmoteInputSpans(spans, (src) => reg.resolveToken(src)), raw);

    // Strips accidental object replacement char \uFFFC and never leaks raw file:// URI on unknown image
    const dirtySpans: EmoteInputSpanLike[] = [
      { isImage: false, textValue: '前\uFFFC缀', imageSource: '' },
      { isImage: true, textValue: '', imageSource: 'file://com.balabala.app/cache/emote_cache/aaa.png' },
      { isImage: true, textValue: '', imageSource: 'file://com.balabala.app/cache/emote_cache/unknown.png' }
    ];
    assert.equal(serializeEmoteInputSpans(dirtySpans, (src) => reg.resolveToken(src)), '前缀[doge]');
  });

  it('maintains bijective source-to-token mapping with URL-collision detection, BiliEmoteApi reverse lookup & #458 anti-poisoning', () => {
    const reg = new EmoteTokenSourceRegistry();
    const sharedUrl = 'https://i0.hdslb.com/bfs/emote/shared.png';
    const fileA = 'file://com.balabala.app/cache/emote_cache/hash_a.png';
    const fileB = 'file://com.balabala.app/cache/emote_cache/hash_b.png';

    reg.register('[别名A]', fileA, sharedUrl);
    assert.equal(reg.hasDifferentTokenForSource(fileA, '[别名A]'), false);
    assert.equal(reg.hasDifferentTokenForSource(fileA, '[别名B]'), true);

    reg.register('[别名B]', fileB, sharedUrl);
    assert.equal(reg.resolveToken(fileA), '[别名A]');
    assert.equal(reg.resolveToken(fileB), '[别名B]');
    assert.equal(reg.resolveToken('http://i0.hdslb.com/bfs/emote/shared.png'), '[别名A]');
    assert.equal(normalizeEmoteSourceKey(' //i0.hdslb.com/a.png '), 'https://i0.hdslb.com/a.png');

    // BiliEmoteApi built-in reverse lookup + custom map registration
    const dogeUrl = BiliEmoteApi.lookupUrl('[doge]');
    assert.ok(dogeUrl.startsWith('https://'));
    assert.equal(BiliEmoteApi.lookupTokenByUrl(dogeUrl), '[doge]');
    assert.equal(BiliEmoteApi.lookupTokenByUrl(dogeUrl.replace('https://', 'http://')), '[doge]');

    // Cross-family anti-poisoning (#458) must also protect reverse urlToToken lookup
    const tvDogeUrl = BiliEmoteApi.lookupUrl('[tv_doge]');
    assert.ok(tvDogeUrl.startsWith('https://'));
    BiliEmoteApi.registerMap({ '[伪造非电视]': tvDogeUrl });
    assert.equal(BiliEmoteApi.lookupUrl('[伪造非电视]'), '');
    assert.equal(BiliEmoteApi.lookupTokenByUrl(tvDogeUrl), '[tv_doge]');

    BiliEmoteApi.registerMap({ '[测试装扮_开心]': 'https://i0.hdslb.com/bfs/emote/custom_happy_439.png' }, ['[测试装扮_开心]']);
    assert.equal(BiliEmoteApi.lookupTokenByUrl('https://i0.hdslb.com/bfs/emote/custom_happy_439.png'), '[测试装扮_开心]');
    assert.equal(BiliEmoteApi.isLargeEmote('[测试装扮_开心]'), true);
  });

  it('scans inline emote tokens, clamps carets, classifies external draft sync, sizes spans & queues controller inserts safely', () => {
    const matches = findInlineEmoteMatchesInText(
      '哈哈[未知][doge]太强了[tv_doge]',
      5,
      (tok) => BiliEmoteApi.lookupUrl(tok),
      (tok) => BiliEmoteApi.isLargeEmote(tok)
    );
    assert.equal(matches.length, 2);
    assert.equal(matches[0].token, '[doge]');
    assert.equal(matches[0].start, 5 + 6);
    assert.equal(matches[0].end, 5 + 12);
    assert.equal(matches[1].token, '[tv_doge]');
    assert.equal(matches[1].start, 5 + 15);
    assert.equal(matches[1].end, 5 + 24);

    assert.equal(computeClampedCaretOffset(true, 3, 8, 10), 3);
    assert.equal(computeClampedCaretOffset(true, 99, 2, 10), 10);
    assert.equal(computeClampedCaretOffset(false, 0, 4, 10), 4);
    assert.equal(computeClampedCaretOffset(false, 0, -1, 10), 10);
    assert.equal(computeClampedCaretOffset(false, -1, 20, 6), 6);

    assert.equal(classifyExternalDraftChange('abc[doge]', 'abc[doge]'), 'noop');
    assert.equal(classifyExternalDraftChange('', 'abc[doge]'), 'clear');
    assert.equal(classifyExternalDraftChange('abc[doge][笑哭]', 'abc[doge]'), 'append');
    assert.equal(extractAppendedDraftSuffix('abc[doge][笑哭]', 'abc[doge]'), '[笑哭]');
    assert.equal(classifyExternalDraftChange('全新的草稿', 'abc[doge]'), 'replace');

    assert.equal(resolveEmoteSpanSizeVp(14, false, false), 20);
    assert.equal(resolveEmoteSpanSizeVp(14, true, false), 22);
    assert.equal(resolveEmoteSpanSizeVp(14, true, true), 19);

    const ctrl = new EmoteRichInputController();
    ctrl.insertEmote('[doge]');
    ctrl.insertEmote('[笑哭]');
    const received: string[] = [];
    let cleared = 0;
    let stopped = 0;
    const id1 = ctrl.attach((tok) => { received.push(tok); }, () => { cleared += 1; }, () => { stopped += 1; });
    assert.deepEqual(received, ['[doge]', '[笑哭]']);
    const id2 = ctrl.attach((tok) => { received.push('v2:' + tok); }, () => { cleared += 10; }, () => { stopped += 10; });
    ctrl.detach(id1);
    ctrl.insertEmote('[吃瓜]');
    ctrl.clear();
    ctrl.stopEditing();
    assert.deepEqual(received, ['[doge]', '[笑哭]', 'v2:[吃瓜]']);
    assert.equal(cleared, 10);
    assert.equal(stopped, 10);
    ctrl.detach(id2);
  });

  it('wires EmoteRichInput, clearEpoch race guard, stopEditing() & EmoteImageCache prefetch across all 13 sibling inputs (#439)', () => {
    const richInputSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/EmoteRichInput.ets'), 'utf8');
    const cacheSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/core/storage/EmoteImageCache.ets'), 'utf8');
    const pickerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/RichEmoteText.ets'), 'utf8');
    const livePickerSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/feature/live/LiveEmotePickerBar.ets'), 'utf8');
    const entryAbilitySrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/entryability/EntryAbility.ets'), 'utf8');

    assert.equal(richInputSrc.includes('RichEditor(this.richOptions)'), true);
    assert.equal(richInputSrc.includes('this.richCtrl.addImageSpan(imageUri'), true);
    assert.equal(richInputSrc.includes('EmoteImageCache.resolveLocal('), true);
    assert.equal(richInputSrc.includes('EmoteImageCache.ensure('), true);
    assert.equal(richInputSrc.includes('serializeEmoteInputSpans('), true);
    assert.equal(richInputSrc.includes('`${sz}vp`'), true, 'RichEditor imageStyle.size must use explicit vp unit (never bare px)');
    assert.equal(richInputSrc.includes('expectedEpoch !== this.clearEpoch'), true, 'EmoteRichInput must guard stale async downloads across clear/replace');
    assert.equal(richInputSrc.includes("@Watch('onExtraEmotesChange') extraEmoteUrls"), true, 'EmoteRichInput must upgrade room emotes when extraEmoteUrls updates');
    assert.equal(cacheSrc.includes('NetUtil.registerCacheClearHook'), true, 'EmoteImageCache must integrate with cache-clear hook');
    assert.equal(pickerSrc.includes('EmoteImageCache.prefetchEmotes('), true);
    assert.equal(livePickerSrc.includes('EmoteImageCache.prefetchLiveInlineEmotes('), true);
    assert.equal(entryAbilitySrc.includes('EmoteImageCache.init(this.context);'), true);

    const wiredTargets: Array<[string, string, string]> = [
      ['PlayerCommentSheets', 'entry/src/main/ets/feature/player/PlayerCommentSheets.ets', "'player_comment_compose_input'"],
      ['PlayerSubReplySheet', 'entry/src/main/ets/feature/player/PlayerSubReplySheet.ets', "'player_sub_reply_input'"],
      ['StoryCommentSheet', 'entry/src/main/ets/feature/story/StoryCommentSheet.ets', "'story_sub_input'"],
      ['DynamicDetailPage(sub)', 'entry/src/main/ets/feature/dynamic/DynamicDetailPage.ets', "'dyn_detail_sub_input'"],
      ['DynamicDetailPage(repost)', 'entry/src/main/ets/feature/dynamic/DynamicDetailPage.ets', "'dyn_detail_repost_input'"],
      ['DynamicTabPage', 'entry/src/main/ets/feature/dynamic/DynamicTabPage.ets', "'dyn_tab_compose_input'"],
      ['ArticleDetailPage', 'entry/src/main/ets/feature/article/ArticleDetailPage.ets', "'article_sub_input'"],
      ['MessagesPage', 'entry/src/main/ets/feature/mine/MessagesPage.ets', "'msg_thread_reply_input'"],
      ['WhisperChatPage', 'entry/src/main/ets/feature/mine/WhisperChatPage.ets', "'whisper_msg_input'"],
      ['PlayerLiveView', 'entry/src/main/ets/feature/player/PlayerLiveView.ets', "'live_chat_input'"],
      ['PlayerDanmakuSheets', 'entry/src/main/ets/feature/player/PlayerDanmakuSheets.ets', "'live_fs_dm_input'"],
      ['PlayerEpisodeShareSheets', 'entry/src/main/ets/feature/player/PlayerEpisodeShareSheets.ets', "'player_share_repost_input'"]
    ];
    for (const [label, relPath, expectedId] of wiredTargets) {
      const src = fs.readFileSync(path.join(REPO_ROOT, relPath), 'utf8');
      assert.equal(src.includes('EmoteRichInput({'), true, `${label} must use EmoteRichInput`);
      assert.equal(src.includes('.insertEmote('), true, `${label} must insert picked emotes via EmoteRichInputController`);
      assert.equal(src.includes('.stopEditing();'), true, `${label} must dismiss soft keyboard via stopEditing() before opening emote picker`);
      assert.equal(src.includes(expectedId), true, `${label} must preserve stable semantic inputId ${expectedId}`);
    }

    const emojiRe = /[\u2600-\u27BF]|[\uD83C-\uDBFF][\uDC00-\uDFFF]/;
    assert.equal(emojiRe.test(richInputSrc), false, 'EmoteRichInput.ets must contain zero literal Emoji');
    assert.equal(emojiRe.test(cacheSrc), false, 'EmoteImageCache.ets must contain zero literal Emoji');
    const codecSrc = fs.readFileSync(path.join(REPO_ROOT, 'entry/src/main/ets/common/EmoteInputCodec.ets'), 'utf8');
    assert.equal(emojiRe.test(codecSrc), false, 'EmoteInputCodec.ets must contain zero literal Emoji');
  });
});
