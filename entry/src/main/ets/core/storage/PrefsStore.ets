import preferences from '@ohos.data.preferences';
import { bundleManager, common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { SecretVault } from './SecretVault';
import {
  VAULT_AAD_AI_API_KEY,
  VAULT_AAD_APP_AK,
  VAULT_AAD_ASR_API_KEY,
  VAULT_AAD_AUTH_BACKUP,
  VAULT_AAD_COOKIES,
  VAULT_AAD_REFRESH_TOKEN,
  VAULT_AAD_SAVED_ACCOUNTS,
  VAULT_AAD_WEBDAV_PASS,
  isVaultCiphertext,
  shouldMigrateLegacyPlaintext
} from './SecretVaultRules';
import {
  AccountProfile,
  AiChatMessage,
  AiSummaryItem,
  AudioQueueSnapshot,
  AudioTrackItem,
  ListenUpSourceItem,
  ListenUpSourceSortOrder,
  LocalAudioPlaylist,
  OfflineCacheFolder,
  OfflineCacheItem,
  SavedAccountEntry,
  VideoCardItem,
  VideoNoteItem
} from '../../common/Types';
import {
  DisplayScale,
  FONT_SCALE_DEFAULT,
  PC_UI_SCALE_DEFAULT,
  UI_SCALE_DEFAULT,
  normalizeFontScale,
  normalizePcUiScale,
  normalizeUiScale
} from '../../common/DisplayScale';
import { PC_IMMERSIVE_TITLE_BAR_DEFAULT } from '../../common/FreeWindowPolicy';
import { normalizeDualSplitRatio, normalizeWideSplitRatio } from '../../common/Adaptive';
import {
  CAR_AUTO_LARGE_SCREEN_DEFAULT,
  normalizeCarAutoLargeScreen
} from '../../common/CarDisplayPolicy';
import {
  LOCK_NON_PLAYER_PORTRAIT_DEFAULT,
  normalizeLockNonPlayerPortrait
} from '../../common/AppOrientationPolicy';
import {
  CLIPBOARD_LINK_PROMPT_DEFAULT,
  CLIPBOARD_LINK_PROMPT_SCOPE_DEFAULT,
  ClipboardLinkPromptScope,
  normalizeClipboardLinkPromptScope
} from '../../common/ClipboardLinkRules';
import { AUTO_CHECK_UPDATE_DEFAULT } from '../update/QuietStartUpdateRules';
import {
  LAUNCH_SPLASH_COVER_CHOREO_DEFAULT,
  LAUNCH_SPLASH_ICON_FOLLOW,
  normalizeLaunchSplashCoverChoreo,
  normalizeLaunchSplashIconMode
} from '../../common/LaunchSplashPolicy';
import {
  PREFS_FLUSH_BUSY_DEFER_MS,
  shouldDeferPrefsFlushForBusyUi
} from '../../common/ScrollPerfRules';
import { normalizeAiSummaryItem } from '../api/AiSummaryParser';
import { AppCredentialSnapshot, mergeSavedAccountAppCredentials } from '../api/BiliAppAuthRules';
import {
  PlayerControlLayoutConfig,
  defaultPlayerControlLayout,
  normalizePlayerControlLayout
} from '../../feature/player/PlayerControlLayout';
import {
  PlayerActionBarConfig,
  defaultPlayerActionBarConfig,
  normalizePlayerActionBarConfig,
  playerActionBarConfigSignature
} from '../../feature/player/PlayerActionBarConfig';
import {
  PLAYER_AUDIO_QUICK_TARGET_IN_PLAYER,
  normalizePlayerAudioQuickTarget
} from '../../feature/player/PlayerAudioModeRules';
import {
  PLAYER_SUB_ROUTE_PLAY_DEFAULT,
  PlayerSubRoutePlayMode,
  normalizePlayerSubRoutePlayMode
} from '../../feature/player/PlayerSubRoutePlayPolicy';
import {
  LIVE_AUDIO_BOOST_DEFAULT,
  normalizeLiveAudioBoostMode
} from '../player/LiveAudioLoudnessRules';
import { AUDIO_LOOP_MODE_LIST, AudioLoopMode, normalizeAudioLoopMode } from '../player/AudioLoopModeRules';
import {
  collectNewlyTouchedPrefKeys,
  parseStoredTouchedKeysJson
} from './PrefsTelemetryRules';
import {
  collectActiveBadgeIdsForRoute,
  mergeSeenSettingNewBadgeIds,
  parseSeenSettingNewBadgeIdsJson
} from '../../feature/settings/SettingsNewBadgeCatalog';
import { normalizePlayLoopMode } from '../../feature/player/PlayerAutoNextRules';
import {
  PLAYER_LANDSCAPE_STORY_BTN_DEFAULT,
  PLAYER_SWIPE_DOWN_STORY_DEFAULT
} from '../../feature/player/PlayerFsOrientSwitchRules';
import {
  PLAYER_COMMENT_SWIPE_COLLAPSE_DEFAULT,
  PLAYER_COMMENT_SWIPE_FREE_DOCK_DEFAULT,
  normalizeCommentSwipeFreeDock
} from '../../feature/player/PlayerVideoCollapseRules';
import { PLAYER_HIDE_STATUS_BAR_DEFAULT } from '../../feature/player/PlayerStatusBarPolicy';
import { AUDIO_MINI_EXPAND_ANIM_DEFAULT } from '../../feature/listen/AudioMiniBarRules';
import {
  LONG_PRESS_HUD_AUTO_HIDE_MS_DEFAULT,
  LONG_PRESS_HUD_AUTO_HIDE_OFF,
  LONG_PRESS_HUD_SCALE_DEFAULT,
  normalizeLongPressHudAutoHideMode,
  normalizeLongPressHudAutoHideMs,
  normalizeLongPressHudScalePct
} from '../../feature/player/PlayerLongPressHudPolicy';
import {
  COMMENT_FOLD_LINES_DEFAULT,
  COMMENT_SUB_PREVIEW_DEFAULT,
  normalizeCommentFoldLines,
  normalizeCommentSubPreviewCount,
  normalizeSubReplySortMode
} from '../comment/CommentThreadHelpers';
import {
  COMMENT_SPACING_DEFAULT,
  CommentCardSpacingMode,
  normalizeCommentCardSpacing
} from '../comment/CommentSpacingPolicy';
import {
  PLAYER_INFO_BOX_STYLE_DEFAULT,
  PLAYER_PANEL_TOP_ROUNDED_DEFAULT,
  PlayerInfoBoxStyle,
  normalizePlayerInfoBoxStyle,
  normalizePlayerPanelTopRounded
} from '../../feature/player/PlayerInfoBoxStylePolicy';
import {
  COMMENT_COPY_DEFAULT,
  CommentCopyMode,
  normalizeCommentCopyMode
} from '../comment/CommentCopyPolicy';
import {
  MAIN_COMMENT_INPUT_DEFAULT,
  MainCommentInputMode,
  normalizeMainCommentInputMode
} from '../comment/MainCommentInputPolicy';
import {
  normalizeSubReplyInputMode,
  SUB_REPLY_INPUT_DEFAULT,
  SubReplyInputMode
} from '../comment/SubReplyInputPolicy';
import {
  resolveSubReplyRootMigration,
  SUB_REPLY_SHOW_ROOT_DEFAULT,
  SUB_REPLY_SHOW_ROOT_MIGRATION_KEY,
  SubReplyRootMigrationResult
} from '../comment/SubReplyRootPolicy';
import { normalizeAccountBlockSyncMode } from '../api/AccountBlacklistHelper';
import {
  DEFAULT_LOCAL_BLACKLIST_SORT,
  LocalBlacklistRecordLike,
  LocalBlacklistSortMode,
  normalizeBlockedAtMs,
  normalizeLocalBlacklistSort,
  sanitizeBlockedUpNote
} from '../filter/LocalBlacklistHelper';
import {
  HomeFilterActiveSnapshotLike,
  HomeFilterProfile,
  SyncedHomeFilterProfilesResult,
  normalizeHomeFilterProfiles,
  resolveValidActiveProfileId,
  syncActiveHomeFilterProfileInList
} from '../filter/HomeFilterProfileRules';
import {
  ALL_MINE_SHORTCUTS,
  DEFAULT_MINE_SHORTCUTS,
  normalizeMineShortcuts
} from '../../feature/mine/MineShortcutsConfig';
import {
  ALL_MINE_MODULES,
  DEFAULT_MINE_MODULES,
  migrateMineModulesForHistoryDefault,
  migrateSimpleMineIdsForHistoryModule,
  normalizeMineModules
} from '../../feature/mine/MineModulesConfig';
import {
  addSearchHistoryItem,
  normalizeSearchHistoryList,
  parseSearchHistoryJson,
  removeSearchHistoryItem,
  SearchHistoryUpdateResult,
  updateSearchHistoryItem
} from '../../feature/search/SearchHistoryHelpers';
import {
  DEFAULT_SEARCH_LANDING_ORDER,
  normalizeSearchLandingOrder,
  serializeSearchLandingOrder
} from '../../feature/search/SearchLandingConfig';
import {
  DEFAULT_LISTEN_PLAYLIST_ORDER,
  normalizeListenPlaylistOrder,
  serializeListenPlaylistOrder
} from '../../feature/listen/ListenPlaylistOrderConfig';
import {
  isUpInListenSources,
  mergeBackupListenUpSources,
  moveListenUpSource,
  parseListenUpSourcesJson,
  removeListenUpSource,
  serializeListenUpSources,
  updateListenUpSourceMetaInList,
  upsertListenUpSource
} from '../../feature/listen/ListenUpSourceRules';
import {
  DEFAULT_HOME_TABS,
  HomeTabId,
  normalizeHomeTabs,
  resolveEffectiveHomeTab,
  serializeHomeTabs
} from '../../feature/home/HomeTabsConfig';
import {
  DEFAULT_HOME_ZONE_PINNED,
  normalizeHomeZonePinned,
  serializeHomeZonePinned
} from '../../feature/home/HomeZonePinConfig';
import {
  DEFAULT_LIVE_AREA_ORDER,
  normalizeLiveAreaOrder,
  serializeLiveAreaOrder
} from '../../feature/home/HomeSubChannelRules';
import {
  HOME_BG_COLOR_DEFAULT,
  HOME_BG_DIM_DEFAULT,
  HOME_BG_MODE_DEFAULT,
  HOME_BG_OPACITY_DEFAULT,
  HOME_BG_POS_X_DEFAULT,
  HOME_BG_POS_Y_DEFAULT,
  normalizeHomeBgColor,
  normalizeHomeBgDim,
  normalizeHomeBgMode,
  normalizeHomeBgOpacity,
  normalizeHomeBgPosX,
  normalizeHomeBgPosY,
  normalizeHomeBgRelativePath
} from '../../feature/home/HomeBackgroundRules';
import { mergeRestoredWebDavConfig, WebDavRestoredConfig } from '../net/WebDavPathHelper';
import { publishThemeAppearancePatch } from '../../common/ThemeAppearance';
import { computeChangedPrefsDomains, PrefsDomainChanges } from './PrefsDomains';
import { normalizeWatchBvid, sharedWatchProgressIndex, WatchProgressRecord } from './WatchProgressHelper';
import {
  DOCK_DYNAMIC_BADGE_DEFAULT,
  DockDynamicBadgeMode,
  normalizeDockDynamicBadgeMode,
  normalizeDynamicBaselineId
} from '../../common/DynamicUnreadPolicy';
import {
  TABLET_NAV_MODE_DEFAULT,
  TabletNavMode,
  normalizeTabletNavMode
} from '../../common/TabletNavPolicy';
import {
  DEFAULT_DOCK_BOTTOM_SLOTS,
  DEFAULT_DOCK_CAPSULE_ITEMS,
  DEFAULT_DOCK_SLOT_ORDER,
  DEFAULT_DOCK_TOP_ITEMS,
  DOCK_ACTIVE_BG_DEFAULT,
  DOCK_ALIGN_DEFAULT,
  DOCK_ALWAYS_SHOW_DEFAULT,
  DOCK_AUTO_HIDE_DEFAULT,
  DOCK_BOTTOM_OFFSET_DEFAULT,
  DOCK_CUSTOM_VERSION_CURRENT,
  DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT,
  DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT,
  DOCK_LABEL_MODE_DEFAULT,
  DOCK_SEARCH_POS_DEFAULT,
  DOCK_STORY_POS_DEFAULT,
  DOCK_WIDTH_DEFAULT,
  DockCustomSnapshot,
  NormalizedDockLayout,
  isDockItemPlacedAnywhere,
  migrateLegacyDockToV2,
  normalizeDockBarAlign,
  normalizeDockBottomOffset,
  normalizeDockCapsuleItems,
  normalizeDockLabelMode,
  normalizeDockLayoutV2,
  normalizeDockSearchPos,
  normalizeDockSlotOrder,
  normalizeDockStoryPos,
  normalizeDockWidth,
  resolveDockAlwaysShowFromPrefs,
  resolveDockAutoHideFromAlwaysShow
} from '../../common/DockConfig';
import {
  DYN_SWIPE_DIRECT,
  DynamicSwipeMode,
  normalizeDynamicSwipeMode
} from '../../feature/dynamic/DynamicSwipePolicy';
import { DYN_DETAIL_TOP_BAR_AUTO_HIDE_DEFAULT } from '../../common/SubPageTopBarPolicy';
import {
  DYN_LOTTERY_FILTER_DEFAULT,
  DynLotteryFilterMode,
  normalizeDynLotteryFilterMode
} from '../filter/DynamicLotteryRules';
import {
  EXIT_CONFIRM_DIALOG,
  ExitConfirmMode,
  normalizeExitConfirmMode
} from '../../common/ExitConfirmPolicy';
import {
  PLAYER_PANEL_LAYOUT_AUTO,
  PLAYER_PANEL_LAYOUT_BOTTOM_DUAL,
  PLAYER_PANEL_LAYOUT_DEFAULT,
  PlayerPanelLayoutMode,
  normalizePlayerPanelLayoutMode,
  playerPanelLayoutModeToLegacyBool
} from '../../feature/player/PlayerPanelLayoutPolicy';
import { SHOW_COVER_PUB_TIME_DEFAULT } from '../../common/CoverPubTimePolicy';
import { SHOW_COVER_VIEW_COUNT_DEFAULT } from '../../common/CoverViewCountPolicy';
import {
  PLAYER_INTRO_COLLAPSE_CHAPTERS_DEFAULT
} from '../../feature/player/PlayerIntroChapterHelpers';
import {
  PLAYER_INTRO_COLLAPSE_CHIPS_DEFAULT,
  PLAYER_INTRO_SHOW_VIDEO_TAGS_DEFAULT,
  PLAYER_INTRO_WRAP_CHIPS_DEFAULT,
  PLAYER_INTRO_WRAP_CHIPS_MIGRATION_KEY,
  PlayerIntroWrapChipsMigrationResult,
  resolvePlayerIntroWrapChipsMigration
} from '../../feature/player/PlayerIntroChipLayoutHelpers';
import {
  HOME_REFRESH_ROWS_DEFAULT,
  normalizeHomeRefreshRows
} from '../../common/HomeRefreshPolicy';
import {
  HOME_COVER_ASPECT_DEFAULT,
  HomeCoverAspectRatio,
  normalizeHomeCoverAspectRatio
} from '../../feature/home/HomeCoverAspectPolicy';
import {
  HOME_COVER_MARGIN_CUSTOM_DEFAULT,
  HOME_COVER_MARGIN_DEFAULT_VP,
  normalizeHomeCoverMarginVp
} from '../../feature/home/HomeCoverMarginPolicy';
import {
  PLAYER_LONG_PRESS_HIDE_CONTROLS_DEFAULT,
  PLAYER_SHOW_CONTROLS_ON_AUTO_PLAY_DEFAULT,
  normalizeLongPressHideControls,
  normalizeShowControlsOnAutoPlay
} from '../../feature/player/PlayerControlsVisibilityPolicy';
import {
  SEEK_PREVIEW_STYLE_DEFAULT,
  SLIDE_SEEK_STEP_SEC_DEFAULT,
  normalizeSeekPreviewStyle,
  normalizeSlideSeekStepSec
} from '../../feature/player/PlayerSeekPreviewRules';
import {
  PLAYER_SHOW_COVER_DEFAULT,
  normalizePlayerShowCover
} from '../../feature/player/PlayerCoverDisplayPolicy';
import {
  STORY_TAP_MODE_DEFAULT,
  StoryTapMode,
  normalizeStoryTapMode,
  storyHasGestureImmersiveEntry
} from '../../feature/story/StoryTapModePolicy';
import { Haptics } from '../../common/Haptics';
import { filterValidHomeSnapshotRecords } from '../../common/StartupResiliencePolicy';
import {
  COMMENT_SEND_IMMERSIVE_DEFAULT,
  normalizeCommentSendImmersive
} from '../../common/CommentSendGlassPolicy';
import {
  COMMENT_WORD_SEARCH_DEFAULT,
  normalizeCommentWordSearch
} from '../comment/CommentWordSearchPolicy';
import {
  DOCK_GLASS_STRENGTH_DEFAULT,
  FLOATING_GLASS_INVERT_DEFAULT,
  FloatingGlassInvertMode,
  GLASS_COMMENT_ON_DEFAULT,
  GLASS_DOCK_ON_DEFAULT,
  GLASS_SHEET_ON_DEFAULT,
  GLASS_STORY_RAIL_ON_DEFAULT,
  GLASS_TOP_BAR_ON_DEFAULT,
  Mat,
  PLAYER_GLASS_TIER_DEFAULT,
  PlayerGlassTier,
  TOP_BAR_MASK_DEFAULT,
  TopBarMaskStyle,
  glassRegionsSignature,
  isValidTopBarMaskStyle,
  normalizeDockGlassStrength,
  normalizeFloatingGlassInvertMode,
  normalizeGlassRegionFlag,
  normalizePlayerGlassTier,
  normalizeTopBarMaskStyle
} from '../../common/Mat';
import {
  BOTTOM_BAR_MASK_DEFAULT,
  BottomBarMaskStyle,
  isValidBottomBarMaskStyle,
  normalizeBottomBarMaskStyle
} from '../../common/SafeAreaReservePolicy';
import { ANIM_SPEED_BALANCED, MOTION_CLASSIC, MOTION_VIVID, Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import {
  PLAYER_TOAST_HINTS_DEFAULT,
  normalizePlayerToastHintsOn
} from '../../common/PlaybackToastPolicy';
import {
  WECHAT_SHARE_SCENE_DEFAULT,
  WECHAT_SHARE_STYLE_DEFAULT,
  normalizeWechatShareScene,
  normalizeWechatShareStyle
} from '../../common/WechatShareProtocol';
import {
  AUTO_SAVE_CACHE_TO_GALLERY_DEFAULT,
  normalizeAutoSaveCacheToGallery
} from '../../common/VideoGalleryRules';
import {
  BG_OFFLINE_DOWNLOAD_DEFAULT,
  normalizeBgOfflineDownload
} from './OfflineDownloadBgRules';
import {
  IMAGE_SAVE_LOCATION_GALLERY,
  ImageSaveLocationMode,
  normalizeImageSaveLocationMode
} from '../../common/ImageSaveRules';
import {
  OFFLINE_PLAY_EXPAND_LIST_DEFAULT,
  normalizeOfflinePlayExpandList
} from '../../feature/player/PlayerOfflineListPolicy';
import {
  WIDGET_DATA_SOURCE_DEFAULT,
  WidgetDataSource,
  normalizeWidgetDataSource
} from '../../widget/WidgetProtocol';
import {
  STORY_COMPLETE_MODE_DEFAULT,
  normalizeStoryCompleteMode,
  storyNormalizeVideoKey,
  storyResolveModeForPortraitFsNoAutoNextToggle
} from '../../feature/story/StoryFeedRules';
import { STORY_RAIL_DEFAULT, normalizeStoryRailLayout } from '../../feature/story/StoryActionRailRules';
import { STORY_SIDE_VERT_GESTURE_DEFAULT } from '../../feature/story/StoryGestureRules';
import {
  VOLUME_SLIDE_SENSITIVITY_DEFAULT,
  normalizeVolumeSlideSensitivity
} from '../../feature/player/PlayerVolumeRules';
import {
  STORY_CARD_HERO_MIGRATION_KEY,
  STORY_CARD_HERO_TRANSITION_DEFAULT,
  StoryCardHeroMigrationResult,
  resolveStoryCardHeroMigration
} from '../../feature/story/StoryCardHeroPolicy';
import {
  PINCH_FULLSCREEN_MODE_DEFAULT,
  PinchFullscreenMode,
  normalizePinchFullscreenMode
} from '../../feature/player/PlayerPinchFullscreenRules';
import { StoryContinuationStore } from '../../feature/story/StoryProtocolHelpers';
import {
  DOLBY_VISION_MODE_COMPAT,
  normalizeDolbyVisionMode
} from '../player/DolbyVisionPolicy';
import { normalizeSdrFullColorMode } from '../player/VideoColorRules';
import {
  THEME_AUTO,
  applyAccentColor,
  applyPureBlackDark,
  normalizeThemeMode,
  requestThemeSwitch
} from '../../common/Theme';
import {
  DEFAULT_SPONSOR_SERVER,
  SponsorBlockApi,
  defaultSponsorActions,
  generateSponsorUserId,
  isValidSponsorUserId,
  migrateLegacySponsorServer,
  normalizeSponsorServer
} from '../api/SponsorBlockApi';
import { SPONSOR_SKIP_FADE_DEFAULT } from '../../feature/player/SponsorSkipFadeRules';
import {
  DANMAKU_FONT_DEFAULT,
  DanmakuFontManager,
  normalizeDanmakuFontFamily
} from '../danmaku/DanmakuFontManager';
import { DANMAKU_AVOID_TOP_CONTROLS_DEFAULT } from '../danmaku/DanmakuTopAvoidRules';
import {
  STORY_DANMAKU_FONT_SCALE_FOLLOW,
  normalizeStoryDanmakuFontScale
} from '../danmaku/DanmakuFontScaleRules';
import {
  LiveEmoteUsageEntry,
  parseLiveEmoteUsageJson,
  serializeLiveEmoteUsage
} from '../live/LiveEmoteUsageHelpers';
import {
  BackupDecryptResult,
  BackupImportStrategy,
  BackupInspectResult,
  EncryptedBackupSecrets,
  ParsedFilterRulesResult,
  applyImportedFilterRulesToSettings,
  buildCloudBackupBundleJson,
  buildFilterRulesBundleJson,
  decryptBackupSecrets,
  encryptBackupSecrets,
  extractEncryptedSecretsFromObject,
  hasAnyConfiguredApiKey,
  inspectCloudBackupJson,
  inspectFilterRulesJson,
  isNewerWebDavBackup,
  keepLocalWebDavSettings,
  mergeBackupNumberLists,
  mergeBackupSettingsJsonPayload,
  mergeBackupStringLists,
  parseAudioQueueSnapshotJson,
  parseLocalAudioPlaylistsJson,
  sanitizeBackupFontPath,
  serializeAudioQueueSnapshot
} from './PrefsBackupHelper';
import {
  PrefsResetOptions,
  PrefsResetSummary,
  buildResetAppSettings,
  defaultPrefsResetOptions,
  formatResetCategoryBreakdown,
  formatResetModifiedBadge,
  formatResetResultToast,
  normalizePrefsResetOptions,
  summarizeResetImpact
} from './PrefsResetHelper';

export { TopBarMaskStyle, TOP_BAR_MASK_DEFAULT, normalizeTopBarMaskStyle } from '../../common/Mat';
export { BottomBarMaskStyle, BOTTOM_BAR_MASK_DEFAULT, normalizeBottomBarMaskStyle } from '../../common/SafeAreaReservePolicy';
export { StorageKeys } from '../../common/StorageKeys';
export {
  PrefsResetOptions,
  PrefsResetSummary,
  defaultPrefsResetOptions,
  formatResetCategoryBreakdown,
  formatResetModifiedBadge
} from './PrefsResetHelper';
export {
  applyDanmakuPresetTo,
  detectDanmakuPreset,
  resetDanmakuDefaultsTo,
  gesturePresetDisplayName,
  applyGesturePresetTo
} from './PrefsPresets';

const STORE_NAME: string = 'balabala_cfg';
const AUTH_STORE_NAME: string = 'balabala_auth';
const AUTH_BACKUP_FILE: string = 'bili_auth_v1.json';
const SETTINGS_JSON_KEY: string = 'app_settings_v2';
const PRIVACY_ACCEPTED_KEY: string = 'privacy_policy_accepted_v1';
const PREFS_TELEMETRY_ENABLED_KEY: string = 'prefs_telemetry_enabled_v1';
const PREFS_TOUCHED_KEYS_KEY: string = 'prefs_touched_keys_v1';
const PREFS_TEL_LAST_FP_KEY: string = 'prefs_tel_last_fp_v1';
const PREFS_TEL_LAST_AT_KEY: string = 'prefs_tel_last_at_v1';
const SETTINGS_NEW_BADGE_SEEN_KEY: string = 'settings_new_badge_seen_v1';
const IGNORED_UPDATE_VER_CODE_KEY: string = 'ignored_update_ver_code_v1';

export const DEFAULT_SIMPLE_SETTINGS_ITEMS: string[] = [
  'appearance',
  'advanced_visual',
  'app_icon',
  'play_settings',
  'danmaku',
  'gesture',
  'home_feed',
  'dyn_comment',
  'webdav',
  'mine_modules',
  'exit_confirm',
  'clear_cache',
  'reset_defaults',
  'about',
  'feedback',
  'qq_group'
];

export const ALL_SIMPLE_SETTINGS_ITEMS: string[] = [
  'appearance', 'advanced_visual', 'app_icon', 'desktop_widget',
  'play_settings', 'danmaku', 'gesture', 'sponsor',
  'home_feed', 'dyn_comment', 'search_prefs',
  'ai_summary', 'ai_content_label',
  'home_filter', 'dafeiyu', 'blacklist',
  'webdav', 'mine_modules', 'incognito', 'open_bili_links', 'wechat_share_card', 'wifi_download',
  'bg_offline_download', 'cache_quality', 'cache_save_gallery', 'offline_play_list', 'image_save_location', 'quick_fav', 'exit_confirm', 'clear_cache', 'reset_defaults',
  'about', 'privacy', 'feedback', 'qq_group'
];

const LEGACY_SIMPLE_HOME_IDS: string[] = [
  'rcmd_source', 'rcmd_reason', 'guest_rcmd', 'rcmd_search_hist',
  'enter_auto_refresh', 'keep_old_rcmd', 'tap_tab_refresh',
  'immersive_cover', 'immersive_autoplay', 'story_entry', 'swap_search_story', 'listen_entry'
];

const LEGACY_SIMPLE_SEARCH_IDS: string[] = [
  'hide_search_discover', 'hide_search_hot', 'search_direct', 'record_search_hist', 'show_search_suggest'
];

const LEGACY_SIMPLE_MINE_PREF_IDS: string[] = [
  'mine_wl_preview', 'hide_message_entry', 'show_vip_badge'
];

function normalizeSimpleSettingId(rawId: string): string {
  if (rawId === 'search_result_immersive') {
    return 'advanced_visual';
  }
  if (rawId === 'asr_model') {
    return 'ai_summary';
  }
  if (LEGACY_SIMPLE_HOME_IDS.indexOf(rawId) >= 0) {
    return 'home_feed';
  }
  if (LEGACY_SIMPLE_SEARCH_IDS.indexOf(rawId) >= 0) {
    return 'search_prefs';
  }
  if (LEGACY_SIMPLE_MINE_PREF_IDS.indexOf(rawId) >= 0) {
    return 'mine_modules';
  }
  return rawId;
}

export const DEFAULT_SIMPLE_MINE_ITEMS: string[] = [
  'mine_profile',
  'mine_message',
  'mine_history',
  'mine_offline',
  'mine_ai',
  'mine_notes',
  'mine_history_module',
  'mine_watch_later',
  'mine_favorites'
];

export const ALL_SIMPLE_MINE_ITEMS: string[] = [
  'mine_profile',
  'mine_message',
  'mine_history',
  'mine_offline',
  'mine_ai',
  'mine_notes',
  'mine_history_module',
  'mine_watch_later',
  'mine_favorites'
];

export { ALL_MINE_MODULES, DEFAULT_MINE_MODULES } from '../../feature/mine/MineModulesConfig';
export { ALL_MINE_SHORTCUTS, DEFAULT_MINE_SHORTCUTS } from '../../feature/mine/MineShortcutsConfig';

interface AuthBackupPayload {
  cookies: Record<string, string>;
  explicitLogout: boolean;
  savedAccounts?: SavedAccountEntry[];
  cachedProfile?: AccountProfile;
  refreshToken?: string;
  appAccessKeyMid?: number;
  appAccessKey?: string;
  appAccessKeyIssuer?: string;
  appRefreshToken?: string;
}

export interface CloudBackupImportResult {
  ok: boolean;
  needPassphrase: boolean;
  restoredApiKeys: boolean;
  errorMsg: string;
  warningMsg?: string;
  strategy?: BackupImportStrategy;
}

export interface PrefsResetExecutionResult {
  ok: boolean;
  resetFieldCount: number;
  clearedExternalRules: boolean;
  iconResetAttempted: boolean;
  iconResetOk: boolean;
  iconResetErrorCode: number;
  widgetDataSourceChanged: boolean;
  nextWidgetDataSource: WidgetDataSource;
  toastText: string;
}

export interface BlockedUpEntry extends LocalBlacklistRecordLike {
  mid: number;
  name: string;
  /** 拉黑时间戳（毫秒，缺省或 0 表示历史早期条目未记录时间） */
  blockedAt?: number;
  /** 本地拉黑备注（仅黑名单管理展示，不影响全站 UP 昵称） */
  note?: string;
}

export type RecentFeedScope = 'story' | 'rcmd';

interface RecentSeenEntry {
  k: string;
  t: number;
}

interface RecentSeenPayload {
  id: string;
  story: RecentSeenEntry[];
  rcmd: RecentSeenEntry[];
  watched?: RecentSeenEntry[];
}

const RECENT_FEED_SEEN_KEY: string = 'recent_feed_seen_v1';
const RECENT_FEED_SEEN_PREFIX: string = 'recent_feed_seen_v2_';
const RECENT_FEED_SEEN_IDS_KEY: string = 'recent_feed_seen_v2_ids';
const LIVE_EMOTE_USAGE_PREFIX: string = 'live_emote_usage_v1_';
const LIVE_EMOTE_USAGE_IDS_KEY: string = 'live_emote_usage_v1_ids';
const MAX_RECENT_SEEN_STORY: number = 2000;
const MAX_RECENT_SEEN_RCMD: number = 800;
const MAX_RECENT_WATCHED: number = 3000;
const RECENT_SEEN_STORY_TTL_SEC: number = 7 * 24 * 60 * 60;
const RECENT_SEEN_RCMD_TTL_SEC: number = 24 * 60 * 60;
const RECENT_WATCHED_TTL_SEC: number = 30 * 24 * 60 * 60;

export { HomeFilterProfile } from '../filter/HomeFilterProfileRules';

export interface HomeFilterConfig extends HomeFilterActiveSnapshotLike {
  enabled: boolean;
  strictMode: boolean;
  presetTier: string; // 'off' | 'light' | 'sift' | 'strict' | 'custom'
  minViews: number;
  minLikeRatePct: number;
  minDurationSec: number;
  maxDurationSec: number;
  maxPubAgeDays: number;
  blockedUps: BlockedUpEntry[];
  whitelistUps: BlockedUpEntry[]; // PiliNara 共享 UP 白名单（免受关键词与质量阈值过滤）
  onlyUps: string[];
  blockedKeywords: string[];
  onlyKeywords: string[];
  blockedTags: string[];
  onlyTags: string[];
  blockedZones: string[];
  onlyZones: string[];
  applyToHot: boolean;
  applyToRank: boolean;
  applyToRelated: boolean;
  applyToSearch: boolean;
  blockChargeOnly: boolean;
  exemptFollowedUps: boolean;
  activeProfileId: string;
  savedProfiles: HomeFilterProfile[];
}

export function defaultHomeFilterConfig(): HomeFilterConfig {
  return {
    enabled: false,
    strictMode: false,
    presetTier: 'off',
    minViews: 0,
    minLikeRatePct: 0,
    minDurationSec: 0,
    maxDurationSec: 0,
    maxPubAgeDays: 0,
    blockedUps: [],
    whitelistUps: [],
    onlyUps: [],
    blockedKeywords: [],
    onlyKeywords: [],
    blockedTags: [],
    onlyTags: [],
    blockedZones: [],
    onlyZones: [],
    applyToHot: true,
    applyToRank: true,
    applyToRelated: true,
    applyToSearch: false,
    blockChargeOnly: false,
    exemptFollowedUps: false,
    activeProfileId: '',
    savedProfiles: []
  };
}

export interface AppSettings extends DockCustomSnapshot {
  // 外观
  themeMode: string; // 'auto' | 'light' | 'dark'
  pureBlackDark: boolean; // AMOLED 纯黑深色模式（对齐 PiliNara）
  accentId: string;
  fontScale: number; // 0 跟随系统 | 0.80~1.50 独立字体缩放倍率
  uiScale: number; // 0 跟随系统 | 0.75~1.60 界面显示缩放倍率
  pcUiScale: number; // 0 跟随全局界面缩放 | 0.75~1.60 电脑模式/自由窗口独立缩放倍率
  pcImmersiveTitleBar: boolean; // 电脑模式/自由窗口隐藏白色系统标题栏并融合窗口三键（默认开启）
  hdsOn: boolean;
  materialQuality: string; // 'exquisite' | 'soft' | 'smooth'
  dockGlassStrength: number; // 0~100 全局沉浸光感强度（兼容沿用 dockGlassStrength 键名；默认 80，≥60 开启随底色自动变深反色，<60 切换固定高对比磨砂）
  glassDockOn: boolean; // 分区域沉浸光感开关：底部导航栏、平板侧边栏与迷你音频条（默认开启）
  glassTopBarOn: boolean; // 分区域沉浸光感开关：顶部悬浮导航栏、返回/操作圆钮与标题/分段胶囊（默认开启）
  commentTouchLight: boolean;
  glassCommentOn: boolean; // 分区域沉浸光感开关：五端评论区与楼中楼抽屉、悬浮回复钮与弹出回复栏（默认开启）
  glassSheetOn: boolean; // 分区域沉浸光感开关：半模态弹窗、锚点下拉/卡片菜单、轻提示与悬浮浮卡（默认开启）
  glassStoryRailOn: boolean; // 分区域沉浸光感开关：竖屏连刷互动圆钮与全屏查看大图浮层（默认开启）
  motionMode: string; // 'vivid' | 'classic'
  animationSpeed: string; // 'elegant' | 'balanced' | 'fast'（优雅 / 均衡 / 快速）
  longTakeTransitionOn: boolean; // 一镜到底共享元素转场（视频卡片进播放页 / 搜索键弹出搜索页 / 图片全屏查看，关闭则保留原默认转场）
  storyCardHeroTransition: boolean; // 从视频卡片进竖屏 Story 页时播放封面展开一镜到底过渡（默认关闭，跳过封面拉伸放大直接起播；可按需开启）
  itemEnterAnim: string; // 'scale' | 'glow' | 'float' | 'off'
  homeLayout: string; // 'list' | 'grid2' | 'grid3' | 'large'
  homeColumns: number; // 1 | 2 | 3
  topBarWidth: string; // 'fill' | 'standard' | 'compact' | 'mini'
  topBarAutoHide: boolean; // 首页与动态顶部悬浮栏上滑自动隐藏
  dockWidth: string; // 'auto' | 'standard' | 'compact' | 'mini'
  dockLayout: string; // 'center' | 'split'
  dockAutoHide: boolean;
  dockAlwaysShow: boolean; // 底部导航栏常驻显示（默认关闭保持滚动自动隐藏；开启后始终常驻，与 dockAutoHide 互斥同步）
  dockActiveBg: boolean; // 底部导航栏选中项主题色柔和底色遮罩（默认开启，关闭后仅保留实心图标与主题色高亮）
  dockBottomOffsetVp: number; // 底部导航栏纵向位置偏移（vp：-28..+24，0 为原版默认高度，负值下移贴底，正值上移抬高）
  dockFollowSystemScale: boolean; // 底部导航栏完全跟随系统界面缩放（默认关闭保持原有紧凑阈值；开启后底栏大小、高度与间距随系统界面缩放等比变化）
  dockFollowSystemHeight: boolean; // 底部导航栏高度跟随系统标准（默认关闭保持原版 58vp/紧凑 50vp；开启后统一对齐系统悬浮式底部页签 56vp 高度）
  dockDynamicBadgeMode: DockDynamicBadgeMode; // 导航栏动态标签新动态角标模式：'off' 关闭（默认） | 'count' 数字角标 | 'dot' 精简红点
  tabletNavMode: TabletNavMode; // 平板/大屏导航栏形态：'bottom' 底部悬浮（默认，不强制左侧栏） | 'side_left' 可收起左栏 | 'side_right' 可收起右栏
  dockCustomOn: boolean; // 导航栏自定义总开关（默认关闭，保持原有布局与交互）
  dockSearchPos: string; // 'dock_orb' | 'top_bar' | 'both' | 'dock_tab' | 'hidden'
  dockStoryPos: string; // 'hidden' | 'dock_orb' | 'dock_tab'
  dockBarAlign: string; // 'center' | 'right' | 'left' | 'split'
  dockCapsuleItems: string[]; // 主导航胶囊内按键显隐与从左到右顺序
  dockSlotOrder: string[]; // 旧版底栏浮岛（capsule / story / search）顺序（向后兼容派生）
  dockCustomSmartGrip: boolean; // 自定义导航栏启用时是否随智感握姿左右镜像
  dockCustomVersion: number; // 0=旧版，2=高自由度自由槽位编排模型
  dockBottomSlots: string[]; // 底栏自由槽位序列（capsule / orb:<id> / spacer:<n>）
  dockTopItems: string[]; // 顶栏自定义扩展槽位序列（最多 3 项）
  dockLabelMode: string; // 主胶囊按键显示模式：'icon_text' | 'icon_only'
  defaultStartTab: number; // 0 首页 | 1 动态 | 2 我的（对齐 PiliNara）
  defaultHomeTab: string; // 'rcmd' | 'hot' | 'bangumi' | 'rank' | 'live' | 'zone' | 'zone_<tid>' | 'pgc_<st>'
  homeTabs: string[]; // 首页顶部频道标签显隐与左右顺序（'rcmd' 常驻必留，支持官方分区共 1~12 项）
  homeZonePinned: string[]; // 首页「分区」页顶部「常用」置顶栏目（支持热门 / 排行 / 番剧与影视 / 官方分区共 0~12 项）
  liveAreaOrder: string[]; // 首页「直播」频道分区顺序与自定义游戏分区（默认 8 个一级分区 + 最多 12 个自定义子分区）
  upSpaceDefaultTab: string; // 'videos' | 'dynamics'
  backExitDirect: boolean; // 主页任意 tab 按返回直接退出（关闭则先回首页）
  homeSwipeMode: string; // 'off' | 'normal' | 'anti' | 'strong'（首页横滑防误触阈值）
  keepOldRcmdOnRefresh: boolean; // 下拉刷新保留上次首页推荐
  homeRefreshRows: number; // 首页单次下拉刷新加载行数：0 保持默认每次 20 条 | 2..10 按当前列数换算
  homeRefreshDivider: boolean; // 保留旧推荐时在新旧内容之间显示「刚刚看到这里，点击刷新」隔断（默认关闭）
  homeCoverAspectRatio: HomeCoverAspectRatio; // 首页视频封面比例：'default'（默认自适应列数）| '16:9' | '16:10' | '4:3'
  homeCoverMarginEnabled: boolean; // 首页封面左右边距自定义开关（默认关闭，保持现有留白）
  homeCoverMarginVp: number; // 自定义首页封面左右外边距（0~32vp，默认 14）
  tapCurrentTabRefresh: boolean; // 重复点击当前底栏回顶并刷新
  darkCoverDim: boolean; // 深色模式封面压暗护眼
  topBarMaskStyle: TopBarMaskStyle; // 顶部栏遮罩样式（none / gradient / solid_safe / dense_fog / compact_glass / feathered / sticky_frosted）
  topBarGlassMask: boolean; // 兼容派生字段：topBarMaskStyle !== 'none'
  topBarGlassMaskMigratedV2: boolean; // 一次性确保旧版本遗留值回落为默认关闭
  bottomBarMaskStyle: BottomBarMaskStyle; // 底部栏与安全区遮罩样式（none / gradient / solid_safe）
  upSpaceImmersive: boolean; // 用户主页与账号主页光感效果，强度与全局统一（默认关闭，开启增加渲染功耗）
  playerPanelImmersive: boolean; // 播放页信息区按钮与右下发布键沉浸光感实时反射（可选，默认关闭，开启增加额外功耗）
  playerControlsImmersive: boolean; // 播放界面控制按钮（播放页 & Story 竖屏连刷）沉浸光感（默认关闭即原始黑色模糊，开启增加额外功耗）
  floatingGlassInvertMode: FloatingGlassInvertMode; // 顶栏与底栏沉浸光感反色模式：'smooth'（默认柔顺防跳变，禁黑白闪跳）| 'auto_invert'（原生自动反色）
  playerGlassTier: PlayerGlassTier; // 播放页光感通透与反色档次：'stable'（默认稳态高对比）| 'balanced'（均衡通透反色）| 'crystal'（极致纯透反色）
  danmakuComposeImmersive: boolean; // 发弹幕界面（视频与直播 / 竖屏连刷）玻璃材质效果，强度与全局光感统一（默认关闭，开启增加额外功耗）
  commentSendImmersive: boolean; // 评论区底部发送按钮、输入栏与播放页右下发评论圆钮沉浸光感适配（默认关闭，保持既有实色样式）
  haptics: boolean;
  likeHaptics: boolean;
  tripleHoldHaptics: boolean;
  brightnessHaptics: boolean;
  seekHaptics: boolean;
  appIcon: string; // '' (默认) | 'dark_bala' | 'tv_pink' | 'ico_<style>_<bg>'
  launchSplashIconMode: string; // 'follow' (默认跟随桌面图标) | 'default' (经典默认) | 'none' (不显示图标)
  launchSplashCoverChoreo: boolean; // 冷启动灵动封面汇聚转场（默认开启：开屏浮现本地预缓存封面并一镜到底飞入首页单列/多列槽位）
  homeBgMode: string; // 首页自定义背景来源：'off' 关闭（默认）| 'local' 本地图片 | 'color' 纯色 | 'random' 随机网络图片
  homeBgLocalPath: string; // 本地背景图在 filesDir 下的相对路径（home_bg/local_xxx.ext）
  homeBgRandomPath: string; // 随机网络背景图缓存相对路径（home_bg/random_xxx.ext）
  homeBgColor: string; // 纯色背景十六进制色值 #RRGGBB
  homeBgOpacity: number; // 背景层透明度 0~100（0 完全隐藏，100 不透明）
  homeBgDim: number; // 遮罩暗化强度 0~100（深色模式自动追加额外暗化）
  homeBgPosX: number; // 背景图片水平显示位置 0~100（0 最左，50 居中默认，100 最右）
  homeBgPosY: number; // 背景图片垂直显示位置 0~100（0 最顶，50 居中默认，100 最底）

  // 播放行为与窗口接续
  bgPlay: boolean;
  liveBgPlay: boolean; // 直播后台播放独立开关（默认开启，旧版升级继承 bgPlay）
  autoResumeOnForeground: boolean; // 未开后台播放时，切后台自动暂停，切回前台自动续播
  autoPlayOnEnter: boolean;
  liveAutoPlayOnEnter: boolean; // 进入直播间自动播放独立开关（默认开启，旧版升级继承 autoPlayOnEnter）
  autoPlayWifiOnly: boolean; // 仅 Wi-Fi 自动播放（对齐 PiliNara）
  storyAutoVertical: boolean;
  storyAutoAllVideos: boolean; // 点击普通视频无论横竖屏比例均默认进入 Story 竖屏连刷（默认关闭）
  cellularWarn: boolean;
  dataSaverReadMode: boolean;
  defaultVideoTab: string; // 'intro' | 'comments' | 'related' | 'ai'
  infoPanelTabs: string[]; // subset & order of ['comments', 'related', 'ai']
  autoRotatePlayer: boolean;
  autoRotatePlayerMigratedV2: boolean; // 一次性将历史未生效的默认 false 迁移为默认开启横屏自动全屏
  autoRotateIgnoreSysLock: boolean; // 忽略系统旋转锁定，通过重力感应随横竖屏自动进退全屏
  fullscreenAutoRotate: boolean; // 手机全屏内跟随重力转向，保持全屏，不改变详情页自动进入策略
  autoRotateLargeScreenFullscreen: boolean; // 平板/折叠屏展开态也支持横置旋转自动全屏（关闭保留现有左右分栏效果）
  lockNonPlayerPortrait: boolean; // 非播放页（首页/动态/我的/搜索/设置等）与 Story/竖屏视频播放页锁定竖屏禁用自动旋转（默认关闭）
  playerPanelLayoutMode: PlayerPanelLayoutMode; // 大屏/折叠屏播放页信息区布局模式：'auto' 按窗口宽度三态自适应（默认）| 'bottom_dual' 宽屏优先下方双栏 | 'single' 仅宽屏分栏（关闭下方双栏）
  playerBottomDualColumn: boolean; // 兼容旧版派生字段（与 playerPanelLayoutMode === 'bottom_dual' 同步）
  playerWideSplitRatio: number; // 三折叠/平板横屏左右分栏时左侧视频区宽度占比（0=自动对齐官方 67.5%，否则 [0.48, 0.78]）
  playerSplitDragResizeOn: boolean; // 左右分栏与下方双栏交界处显示可拖拽分割手柄，按住左右滑动实时调节评论区大小（默认关闭，保持原有静态分栏）
  playerDualSplitRatio: number; // 折叠屏/大屏下方双栏左侧简介区宽度占比（0=默认 48%:52%，否则 [0.34, 0.64]）
  portraitVideoPullExpand: boolean; // 竖屏视频页面支持下拉放大视频区域、上滑恢复默认 16:9 高度（默认开启，对齐官方体验）
  portraitVideoDefaultExpand: boolean; // 竖屏视频进入普通播放页时默认展开半屏舞台（默认开启，对齐官方体验；关闭后保持原 16:9 初始态）
  playerCommentSwipeCollapse: boolean; // 视频详情页暂停时评论区上下滑动跟手收起/展开视频区域（默认开启；关闭后仅保留手动「收起/展开视频」按钮）
  playerCommentSwipeFreeDock: boolean; // 视频详情页暂停时评论区上下滑动松手后允许停靠半展开位置（默认开启，对齐官方手感；关闭恢复仅全展开/全收起两态吸附）
  playerHideStatusBar: boolean; // 播放页（含直播）非全屏时隐藏顶部状态栏并将画面顶格上移，在短屏/折叠屏显示更多评论（默认关闭，保留底部手势条）
  autoRotateReturnComments: boolean; // 旋转竖置退出全屏时自动切换至评论区（关闭保留原详情页签）
  autoSystemPipOnBackground: boolean; // 视频播放时退至后台自动触发系统画中画浮窗
  autoFullscreenOnEnter: boolean; // 进入视频页自动全屏
  largeScreenDirectFullscreen: boolean; // 大屏模式点击视频/直播直接全屏（仅平板/折叠展开/2in1/车机，默认关闭保留分栏）
  fullscreenOrientation: string; // 'auto' | 'landscape' | 'portrait'
  verticalLandscapeFsBtn: boolean; // 在 Story 竖屏连刷与播放页竖屏全屏观看横屏视频时，于视频下方显示「全屏播放 / 横屏全屏」按钮（默认开启）
  playerFsOrientSwitchBtn: boolean; // 在播放页全屏底栏显示横/竖屏全屏切换按钮（默认关闭，保持原有底栏布局）
  landscapeFsSwipeDownPortrait: boolean; // 横屏全屏中区下滑切换为竖屏全屏，再次下滑退出全屏（默认关闭，保持原下滑直接退出全屏）
  playerSwipeDownStory: boolean; // 普通半屏播放时在画面中区下拉进入 Story 竖屏观看（上滑仍进全屏；默认开启）
  playerLandscapeStoryBtn: boolean; // 普通播放横屏视频时在画面顶栏显示「竖屏刷」快捷入口（默认开启）
  exitFullscreenOnComplete: boolean;
  defaultExpandDesc: boolean; // 默认展开视频简介
  playerSeasonShowPreview: boolean; // 视频详情页合集列表直接显示横向视频预览（默认开启；关闭后改为官方精简单行横条）
  playerInfoBoxStyle: PlayerInfoBoxStyle; // 播放页信息区（评论/相关推荐/直播弹幕流及兄弟评论区）展示样式（card 圆角卡片式默认 | continuous 官方接续式）
  playerPanelTopRounded: boolean; // 视频详情页下方信息面板顶部左右两角 14vp 圆角开关（默认关闭保持 #751 平直交界，开启恢复历史圆角）
  showVideoBgmEntry: boolean; // 视频详情页显示「发现视频音乐」入口（默认关闭，保持原有简洁简介页）
  playerIntroWrapChips: boolean; // 视频详情页「合集·系列」与「视频标签」多行换行完整显示（默认开启；关闭后可切回单行横向滑动）
  playerIntroCollapseChips: boolean; // 视频详情页默认收起「合集·系列」与「视频标签」为单行入口（默认开启；关闭后恢复直接展开显示）
  playerIntroCollapseChapters: boolean; // 视频详情页默认收起「视频章节」为单行入口（默认开启；关闭后恢复直接展开显示）
  showVideoTags: boolean; // 视频详情页显示视频标签（默认开启；关闭后隐藏简介页 # 标签区并跳过标签接口请求）
  showRelatedVideos: boolean; // 视频页显示相关推荐
  keepScreenOn: boolean; // 视频/竖屏/直播/小窗播放期间保持屏幕常亮不息屏（默认开启）
  playerToastHintsOn: boolean; // 播放期间显示续播、连播、空降跳过、倍速、画质、字幕与手势等轻提示（默认开启）
  showControlsOnAutoPlay: boolean; // 进入视频/切集/直播/小窗自动播放时自动弹出播放控件数秒（默认开启，关闭后直接纯净起播）
  playerShowCover: boolean; // 播放页（含竖屏连刷与直播间）首帧前与等待播放时显示封面（默认开启，关闭后跳过封面直接显示视频第一帧）
  showFullscreenLockBtn: boolean; // 全屏显示锁屏按钮
  fullscreenClockMode: string; // 'off' | 'controls_only' | 'always'（全屏状态信息显示时机，默认关闭保持现有界面）
  fullscreenClockShowTime: boolean; // 全屏状态信息：显示系统时间（默认 true）
  fullscreenClockShowBattery: boolean; // 全屏状态信息：显示电池电量（默认 false）
  fullscreenClockShowNetwork: boolean; // 全屏状态信息：显示网络状态（默认 false）
  showOnlineWatching: boolean; // 显示同时在看人数
  extendControlsDuration: boolean; // 延长播放控件显示时间（12s）
  defaultPlaybackSpeed: number; // 0.5 | 0.75 | 1.0 | 1.25 | 1.5 | 2.0
  doubleTapSeekSec: number; // 5 | 10 | 15 | 30
  inAppPipEnabled: boolean; // 启用应用内悬浮小窗入口
  inAppPipShowSeekBtns: boolean; // 应用内悬浮小窗显示快进/快退按钮
  inAppPipShowEpisodeBtns: boolean; // 应用内悬浮小窗显示上/下一集切换按钮
  inAppPipShowTimeInfo: boolean; // 应用内悬浮小窗显示底部时间与集数信息
  playerSubRoutePlayMode: PlayerSubRoutePlayMode; // 播放页跳入 UP 主空间/搜索/网页等应用内子页面时的播放策略：'pause'（默认暂停且返回自动续播）| 'keep_playing'（保持继续播放）| 'in_app_pip'（自动转为应用内悬浮小窗）
  lockAspectRatio: boolean;
  savedAspectRatio: string; // 兼容旧字段（同步横屏视频默认画面比例）
  landscapeAspectRatio: string; // 横屏视频默认画面比例：'fit' | 'fill' | 'stretch' | '16:9' | '4:3' | '1:1'
  portraitAspectRatio: string; // 竖屏视频默认画面比例：'fit' | 'fill' | 'stretch' | '16:9' | '4:3' | '1:1'
  playerNonFsFillAdaptive: boolean; // 非全屏填充模式自适应视窗且仅对横屏内容生效（竖屏/方形非全屏防裁切不拉伸，默认开启）
  playerLandscapeFsFillKeepFit: boolean; // 横屏/方形视频设为填充时，进入全屏默认保持原比例不裁切（仍可在全屏工具箱手动切填充，默认开启）
  autoPlayNext: boolean;
  portraitFsNoAutoNextRelated: boolean; // 竖屏全屏（含 Story 竖屏连刷与播放页竖屏全屏）播完后不自动播放其他推荐视频（默认关闭保持原有连播习惯）
  pauseAutoNextOnComments: boolean; // 在播放页 / Story 阅读或操作评论区时暂缓播完自动连播（默认开启）
  notInterestedAutoNext: boolean; // 在播放页 / Story / 直播间标记「不感兴趣」后立即切换下一条（直播间立即退出），默认开启
  autoPip: boolean;
  reduceMotion: boolean;
  appContinueOn: boolean;
  carAutoLargeScreen: boolean; // 手机通过超级桌面 / HiCar 流转到车机时自动切换大屏模式（默认开启）

  // 画质、音质、引擎与线路
  defaultQuality: number; // 兼容旧字段（同步 wifiQuality）
  wifiQuality: number; // 127 | 126 | 125 | 120 | 116 | 112 | 80 | 64 | 32
  fullscreenQuality: number; // 0 跟随默认 | 127 | 126 | 125 | 120 | 116 | 112 | 80 | 64（竖屏/全屏独立默认画质）
  hdrPlayEnabled: boolean; // HDR 高动态范围播放（广色域 + 峰值提亮 + Wi-Fi 优先 HDR 真彩）
  dolbyVisionMode: string; // 'compat' 智能解锁兼容层(默认) | 'unlock_all' 强制解锁全部(含Profile 5) | 'downgrade' 始终降级
  sdrFullColorMode: string; // 'off' | 'ai_hdr' | 'vpe_bt2020'（SDR 全彩视频增强，默认关闭）
  sdrFullColorStory: boolean; // Story 竖屏连刷是否同步启用 SDR 全彩视频增强
  sdrFullColorPip: boolean; // 应用内悬浮小窗是否同步启用 SDR 全彩视频增强
  cellularQuality: number; // 127 | 126 | 125 | 120 | 116 | 112 | 80 | 64 | 32 | 16
  storyQuality: number; // 0 跟随默认 | 120 | 116 | 112 | 80 | 64 | 32 | 16
  storyQualityMigratedV2: boolean; // 一次性将历史默认 480P(32) 迁移至跟随全局清晰度(0)
  wifiAudioQuality: number; // 30280 (最高/192K) | 30232 (132K) | 30216 (64K)
  cellularAudioQuality: number; // 30280 | 30232 | 30216
  liveQuality: number; // 10000 原画 | 400 蓝光 | 250 超清 | 150 高清 | 80 流畅
  liveAudioBoostMode: string; // 'auto' 智能均衡 | 'off' 原声 | 'mild' +4dB | 'strong' +8dB | 'max' +12dB
  preferVideoCodec: string; // 'auto' | 'avc' | 'hevc' | 'av1'
  videoCodecAutoMigratedV2: boolean; // 一次性将历史默认 'avc' 迁移至智能 'auto'（4K/HDR 优先 HEVC，1080P 及以下优先 AVC）
  bufferDurationSec: number; // 3 | 5 | 8 | 15
  smartFastStart: boolean; // 低清秒开→无缝自动升清（DASH 多码率自适应起播）
  guest1080p: boolean;
  autoDowngradeStutter: boolean;
  smoothPriority: string; // 'auto' | 'on' | 'off'
  playerEngine: string; // 'auto' | 'dash_mpd' | 'direct_mp4'
  cdnNode: string; // 'auto' | 'mcdn' | 'ali' | 'tx' | 'hw' | 'bd' | 'custom'
  customCdnHost: string; // 自定义 CDN 域名（PiliNara cdn_node_store）
  audioIgnoreCdn: boolean;
  biliDirectTraffic: boolean;
  btrEnabled: boolean; // BTR 多线程多节点并发分片加速（参考 Bilibili-Thread-Ripper）
  btrThreads: number; // 0 自动 | 2 | 4 | 6 | 8
  btrChunkSizeKb: number; // 512 | 1024 | 2048
  btrMultiCdn: boolean; // 并发分片跨多健康 CDN 节点轮转调度
  speedResetPerVideo: boolean; // 切视频重置为 1.0x
  fullscreenRightLock: boolean; // 全屏右侧也显示锁屏钮
  longPressSlideUpLock: boolean; // 长按倍速上滑锁定（PiliNara speed_lock_arrows）
  speedLockPillAutoHide: boolean; // 兼容旧版布尔键：等同 speedLockHintMode === 'pill_auto_hide'
  speedLockHintMode: string; // 'pill_keep' | 'pill_auto_hide' | 'toast_only'（上滑锁速单一提示样式，默认顶部常驻恢复按钮）
  speedLockUnlockMode: string; // 'long_press' | 'slide_up' | 'slide_down'（锁定倍速后的取消手势，默认保持原长按取消）
  sponsorSeekAutoSkip: boolean; // 手动拖动落入空降片段时自动跳过

  // 手势操控
  gesturePreset: string; // 'bili' | 'piliplus' | 'pilinara' | 'bilipai' | 'biliyou' | 'youtube' | 'onehand' | 'speed3x' | 'minimal' | 'custom'
  doubleTapAction: string; // 'play_pause' | 'seek_10' | 'none'
  doubleTapSilentPause: boolean; // 双击暂停/续播时不呼出控制栏、侧边按钮与中央暂停键
  doubleTapStackSeek: boolean; // 连续双击累加快进/快退（-10s -> -20s -> -30s）
  slideSeekOn: boolean;
  slideSeekRange: string; // 'full' | '60' | '90' | '180'
  slideSeekStepSec: number; // 1 | 5 | 10（横向滑动快进步进秒数，默认 1 秒精细连续；直接拖进度条保持精细）
  seekPreviewStyle: string; // 'follow_bar' | 'center'（进度拖动缩略图预览位置：进度条上方跟手 / 画面居中经典）
  slideSeekCancelUp: boolean; // 横滑/拖动进度条调节进度时上滑取消跳转
  verticalGestureMode: string; // 'left_bright_right_vol' | 'left_vol_right_bright' | 'off'
  leftSlideBrightness: boolean;
  rightSlideVolume: boolean;
  volumeSlideSensitivity: string; // 'fine' | 'standard' | 'high' | 'fast'
  centerSwipeFullscreen: string; // 'up_enter' | 'down_enter_up_exit' | 'down_enter' | 'off'
  swipeFullscreenOnRelease: boolean; // PiliNara 松手触发全屏切换（拉回取消）
  centerPlayBtn: boolean;
  centerPlayBtnMinimal: boolean; // 暂停中央播放图标去外圈仅保留三角（默认关闭，保留圆形/玻璃底圈）
  hiddenBottomProgress: boolean;
  hidePlayerProgressBar: boolean; // 隐藏播放进度条（含底部常驻细进度线与控制栏进度条，仍支持横滑调进度）
  portraitFsProgressPos: string; // 'bottom' | 'safe'（竖屏全屏隐藏控条时细进度线位置：贴紧最底边 / 避让底部安全区）
  playerControlBarStyle: string; // 'clean' | 'classic'（播放页控制栏样式：简洁顶栏 / 经典顶栏原样式）
  playerLayout: PlayerControlLayoutConfig; // 播放界面各控件空间位置与栏位自定义配置
  playerActionBar: PlayerActionBarConfig; // 视频详情页三连/互动操作栏自定义（显示项、顺序、间距/双行、三连长按防误触）
  playerSubtitleBtnMode: string; // 'all' | 'fullscreen' | 'has_sub' | 'off'（播放控件自定义显示 AI 字幕按钮，默认全屏+竖屏半屏均显示）
  playerSubtitleBtnTapMode: string; // 'toggle' | 'menu'（轻点播放控件字幕按钮：一键开关字幕 / 打开字幕面板）
  playerQuickAudioBtn: boolean; // 播放页与竖屏顶栏展示听音乐快捷圆钮（默认关闭，保留简洁顶栏）
  playerAudioQuickTarget: string; // 'in_player' | 'music_page'（顶栏听音乐快键单击默认行为：页内听视频 / 直达全屏听音乐页）
  rememberAudioOnlyMode: boolean; // 记住「听视频」纯音频状态并在新点播视频自动延续（默认关闭，保留每次恢复画面）
  autoBgListenOnLeave: boolean; // 后台听视频模式：离开详情页或切系统后台自动切音频，返回应用拉起播控，切回前台/点播控恢复视频（默认关闭）
  liveAutoBgListenOnLeave: boolean; // 后台听直播模式：离开直播间或切系统后台自动切纯音频听直播，返回应用拉起播控，切回前台/点播控恢复画面（默认关闭）
  longPressBoostOn: boolean;
  longPressSpeed: number; // 1.5 | 2.0 | 3.0
  longPressDelayMs: number; // 300 | 350 | 450 | 500 | 800
  longPressSlideSpeed: boolean; // 长按倍速时左右滑动切换 0.5x~3.0x
  longPressHideControls: boolean; // 长按倍速播放时自动隐藏播放控制条，避免手势期间常驻遮挡画面（默认开启）
  longPressHudScalePct: number; // 60..130，长按倍速浮层缩放百分比（默认 100）
  longPressHudShowSpeeds: boolean; // 长按倍速浮层显示倍速档位栏（默认 true，关闭不影响左右滑调速手势）
  longPressHudShowHint: boolean; // 长按倍速浮层显示操作引导文案（默认 true，关闭不影响上滑锁定手势）
  longPressHudAutoHideMode: string; // 'off' | 'non_fullscreen' | 'always'（长按倍速期间浮层自动隐藏范围，默认常驻）
  longPressHudAutoHideMs: number; // 800..5000，长按倍速浮层自动隐藏延迟毫秒（默认 1500）
  pinchZoomOn: boolean;
  pinchZoomMode: string; // 'free' | 'piliplus'
  pinchFullscreenMode: PinchFullscreenMode; // 'large_screen'（平板/大屏默认启用） | 'all' | 'off'
  smartGripOn: boolean;
  smartGripInvertVert: boolean; // 智感握姿自动将大拇指侧映射为音量滑动

  // 空降助手
  sponsorBlockOn: boolean;
  sponsorAutoSkip: boolean;
  sponsorShowBarSegments: boolean; // 自动跳过与手动跳过片段也默认在进度条上按分类颜色标注
  sponsorSkipFadeOn: boolean; // 跳过空降片段时执行淡出淡入画面过渡，缓解硬切闪眼
  sponsorBlockServer: string;
  sponsorUserId: string;
  sponsorActions: Record<string, string>;

  // 首页与筛选
  useAppRcmd: boolean;
  rcmdSourceMode: string; // 'web' | 'app' | 'merge' (PiliNara App+Web 混合推荐)
  showRcmdReason: boolean; // 显示视频推荐理由角标
  showCoverViewCount: boolean; // 在视频封面左下角显示播放量（默认开启，含三列/紧凑封面）
  showCoverPubTime: boolean; // 在视频封面右上角显示视频发布时间（默认关闭保持现有样式）
  showAiContentLabel: boolean; // 显示 AI 内容辨识标签（官方含AI生成标识 + 卡片/动态/竖屏标签）
  rcmdUseSearchHistory: boolean;
  enterAutoRefresh: boolean;
  immersiveCoverOn: boolean;
  immersiveCoverAutoPlay: boolean;
  immersiveCoverInterestRandom: boolean; // 首页沉浸封面按兴趣权重随机轮播（默认关闭保持推荐顺序前几条）
  storyEntryOn: boolean;
  swapSearchStoryBtn: boolean;
  listenEntryOn: boolean; // 底栏独立「听」音频入口（融合 BiliMusic 纯音频体验）
  listenPlaylistOrder: string[]; // 「听」歌单页板块上下排序（['fav', 'local', 'offline'] 的完整排列）
  audioMiniRightMode: boolean; // 独立听/听视频悬浮播控改用右侧迷你悬浮球（默认关闭保留底部条）
  audioMiniRightYRatio: number; // 右侧迷你悬浮球纵向位置比例（0..1，从底部安全区起算）
  audioMiniExpandAnimOn: boolean; // 听视频/独立听播控栏滑动与点选展开动效（参考华为音乐样式，默认开启可自由关闭）
  audioQualityPref: number; // 0 跟随默认音质 | 30251 Hi-Res | 30250 杜比 | 30280 192K | 30232 132K | 30216 64K
  autoStoryForPortraitVideo: boolean; // 兼容旧字段（已与 storyAutoVertical 合并同步）
  storyDanmakuOn: boolean; // Story 竖屏连刷弹幕开关
  storyPureShowDanmaku: boolean; // Story 竖屏纯净沉浸模式是否保留弹幕显示（默认关闭保持既有纯净体验）
  storySubtitleOn: boolean; // Story 竖屏连刷默认开启 CC / AI 字幕（默认跟随 subtitleOn）
  storyTwoFingerImmersive: boolean; // Story 模式双指长按切换纯净沉浸（默认关闭保持现有行为，开启后与顶部沉浸按钮并存）
  storyRailLayout: string;
  storyHideImmersiveBtn: boolean; // Story 模式隐藏右上角沉浸按钮（需开启单击纯净或双指长按任一手势后可用，默认保留原按钮）
  storySideVerticalGesture: boolean; // Story 模式左/右侧边缘上下滑动调节亮度与音量（中间区保持上下滑切视频，默认开启）
  storyTapMode: StoryTapMode; // 'classic'（默认：单击暂停/双击点赞）| 'pure_toggle'（类官方：单击进退纯净/双击暂停播放）
  storyCommentExpandMode: string; // 'auto' | 'full' | 'half'（Story 评论区是否铺满记忆）
  storyReportQuickSwipe: boolean; // Story 模式 1 秒内快划时向 B 站上报轻量观看进度（默认关闭，不污染观看历史）
  storyCompleteMode: string; // 'follow' | 'next' | 'single' | 'pause'（Story 播完行为，默认 follow 跟随播放设置）
  homeFilter: HomeFilterConfig;

  // 动态与评论（全面对齐 PiliNara dynamics_setting / reply_setting）
  dynLayout: string; // '' (自动: 平板多列/手机大卡) | 'list' | 'grid2' | 'grid3' | 'large'
  dynShowUpBar: boolean;
  dynSwipeDirectSwitch: boolean; // 兼容旧版字段（与 dynSwipeMode === 'direct' 同步）
  dynSwipeMode: DynamicSwipeMode; // 'direct' 去阻尼直接切换（默认）| 'damped' 阻尼预览浮标与松手切换 | 'follow' 卡片跟手接续滑动 | 'swiper' 原生无阻滑屏（同首页手感）
  dynDetailTopBarAutoHide: boolean; // 动态详情页上滑浏览时自动隐藏左上角返回与标题按钮（默认关闭，保持原有常驻交互）
  blockGoodsDyn: boolean;
  blockSoftAdDyn: boolean; // 屏蔽纯文本淘口令、外卖/闪购密令与电商推广短链动态（默认关闭）
  blockChargeDyn: boolean;
  blockDynVideo: boolean;
  blockDynLive: boolean; // 不在动态流中显示 UP 开播通知与直播卡片（默认关闭，保留顶部「正在直播」栏与头像直播标识）
  dynLotteryFilterMode: DynLotteryFilterMode; // 'off' 关闭（默认）| 'result_only' 仅屏蔽开奖/中奖结果通知 | 'all' 屏蔽全部抽奖与开奖通知动态
  dynBlockedKeywords: string[];
  blockGoodsComment: boolean;
  blockSoftAdComment: boolean; // 屏蔽纯文本淘口令、外卖/闪购密令与电商推广短链评论（默认关闭，含 UP 主置顶与楼中楼）
  replyMinLevel: number; // 0-6，过滤低于该等级用户的评论
  replyBlockedKeywords: string[];
  exemptUpOwnerComment: boolean;
  exemptUpLikedComment: boolean;
  exemptUpRepliedComment: boolean;
  exemptTopComment: boolean; // 保留 UP 主置顶评论
  blockAtOnlyComment: boolean; // 屏蔽仅包含 @ 人的水评
  commentFoldLines: number; // 评论默认折叠行数（0 不折叠 | 4 | 6 | 8 | 10）
  commentSubPreviewCount: number; // 外层评论列表楼中楼预览条数（0 关闭仅显示入口 | 2 条默认 | 3 条）
  commentCardSpacing: CommentCardSpacingMode; // 评论信息框上下左右留白与卡片间距（tight 极紧凑 | compact 紧凑 | standard 标准默认 | relaxed 宽松）
  commentCopyMode: CommentCopyMode; // 评论长按复制方式（whole 整条快速复制默认 | select 自由选字复制漫游风格 | off 关闭）
  mainCommentInputMode: MainCommentInputMode; // 主评论发评入口样式（bar 底部常驻发评栏默认防遮挡 | fab 经典角落悬浮圆形按钮）
  commentWordSearch: boolean; // 评论区关键词高亮点击直接搜索（官方蓝字放大镜体验，默认开启）
  subReplyInputMode: SubReplyInputMode; // 楼中楼回复栏样式（bar 底部常驻默认 | fab 悬浮按钮点击弹出）
  subReplyShowRoot: boolean; // 评论详情/楼中楼顶部是否直接展示已展开的楼主原评论（默认开启）
  defaultCommentSort: number; // 3 按热度 | 2 按时间
  hideVideoComments: boolean; // 隐藏视频评论区
  hideBangumiComments: boolean; // 隐藏番剧评论区
  swapCommentLikeDislike: boolean; // 评论点赞/点踩互换位置
  commentEnterToSend: boolean; // 评论输入框回车键行为：false 换行（默认），true 直接发送
  subReplySortMode: number; // 0 跟随默认 | 1 按时间升序（最早置顶） | 2 按时间降序（最新在前） | 3 按热度优先
  subReplyTimeAsc: boolean; // 楼中楼按时间排序是否默认升序（最早回复置顶，默认关闭保持原降序）
  guestFullComments: boolean; // 未登录时走客户端 gRPC 评论通道查看全部评论与楼中楼（默认开启，登录后走账号接口）
  aiCommentFilterMode: string; // 'off' | 'fold' | 'tag' | 'hide'（大肥鱼 / AI 评论净化模式，默认 'fold'）
  aiCommentEngine: string; // 'smart' (智能综合评分) | 'dafeiyu' (大肥鱼规则 Pro) | 'both' (双引擎联合)
  aiCommentThreshold: number; // 离线评分阈值：宽松 68 | 均衡 55 | 严格 42
  aiCommentAvatarScan: boolean; // 灰区评论后台异步头像鲸鱼蓝检测（默认开启）
  dafeiyuTier: string; // 'cup' (小杯) | 'standard' (标准) | 'kill' (杀戮) | 'atonly' (只屏蔽 @)
  dafeiyuSubMode: string; // 'only' (只处理楼中楼) | 'whole' (整楼处理) | 'none' (不管楼中楼)
  dafeiyuWords: string[]; // 自定义大肥鱼屏蔽词（含鱼/鲸简繁通吃，全档位生效）
  dafeiyuNames: string[]; // 自定义大肥鱼屏蔽用户名（仅看昵称，全档位生效）
  dafeiyuShowCount: boolean; // 评论区顶部显示大肥鱼净化统计与快捷切换条
  accountBlockSyncMode: string; // 'local_only' | 'ask'（快捷拉黑时是否询问同步到 B 站账号黑名单，默认 'local_only'）
  localBlacklistSort: LocalBlacklistSortMode; // 'added_desc' | 'added_asc' | 'name_asc'（本地黑名单展示排序方式）

  // UP 本地备注（对齐 PiliNara UpRemarks）
  upRemarks: Record<string, string>;
  remarkReplaceName: boolean; // 开启后全局用备注替代原 UP 昵称

  // WebDAV 云同步（对齐 PiliNara WebDAV）
  webDavUrl: string;
  webDavRemoteDir: string;
  webDavUser: string;
  webDavPass: string;
  webDavFileName: string;
  webDavLastSyncAt: number;
  webDavBackupApiKeys: boolean; // 全量备份与 WebDAV 上传时加密包含 AI / 语音转写 API Key（默认关闭）
  webDavAutoSync: boolean; // 设置改动后自动上传 WebDAV 云端备份（默认关闭）
  webDavPullOnStartup: boolean; // 本机冷启动时静默应用较新的云端设置

  // 我的页自定义
  mineShowWatchLaterPreview: boolean;
  mineCardOrder: string[]; // ['bento', 'history', 'watch_later', 'favorites']
  mineShortcuts: string[]; // subset & order of ALL_MINE_SHORTCUTS（默认 ['history', 'offline', 'ai_summary', 'notes']）
  mineModules: string[]; // subset & order of ALL_MINE_MODULES（默认 ['history', 'watch_later', 'favorites']）

  // 搜索与过滤
  searchLandingOrder: string[]; // 搜索主页板块上下排序（['history', 'discover', 'hot'] 的完整排列）
  hideSearchDiscover: boolean;
  hideSearchHot: boolean;
  searchBtnDirect: boolean;
  recordSearchHistory: boolean; // 记录搜索历史
  showSearchSuggest: boolean; // 显示搜索建议
  searchResultImmersive: boolean; // 搜索结果二级界面沉浸玻璃视觉效果（默认关闭，开启可能增加一定功耗）
  quickFavDefault: boolean; // 点按收藏直接快速收藏至默认收藏夹
  hideMessageEntry: boolean; // 隐藏我的页消息中心入口（降低社交干扰）

  // AI 总结与转写模型
  aiSummaryOn: boolean;
  aiAutoGenerate: boolean; // 进入「AI 总结」页签时是否自动发起总结请求（默认关闭，手动点击生成以避免消耗 Token）
  aiPreferOfficial: boolean; // 有 B 站官方 AI 总结时优先免费使用官方，无官方总结时再调用自定义 API
  aiProvider: string; // 'deepseek' | 'bailian' | 'siliconflow' | 'zhipu' | 'custom'
  aiBaseUrl: string;
  aiModel: string;
  aiApiKey: string;
  asrEnabled: boolean;
  asrAlwaysForAi: boolean; // 未开启画面 CC/AI 字幕时，AI 总结与字幕问答仍自动读取官方字幕或调用语音转写
  asrProvider: string; // 'siliconflow' | 'openai' | 'bailian' | 'custom'
  asrBaseUrl: string;
  asrModel: string;
  asrApiKey: string;

  // 通用（不含云空间）
  openBiliLinks: boolean;
  clipboardLinkPrompt: boolean; // 切回首页时零权限探测剪贴板链接并展示安全「粘贴直达」悬浮条
  clipboardLinkPromptScope: ClipboardLinkPromptScope; // 'strict' 精准防误弹（默认，零权限仅放行官方哔哩哔哩来源） | 'all_web' 兼容微信/QQ/浏览器任意网页链接
  wechatShareAppId: string; // 微信开放平台移动应用 AppID（wx 开头 18 位十六进制，留空则走内置或引导使用封面图卡）
  wechatShareStyle: string; // 'webpage_card' (WXWebpageObject 原生带封面链接卡片，默认) | 'poster_image' (WXImageObject 封面海报直发)
  wechatShareScene: string; // 'session' (微信好友会话，默认) | 'timeline' (朋友圈)
  widgetDataSource: WidgetDataSource; // 'auto' 智能跟随首页推荐（默认） | 'popular' 始终展示全站热门
  exitConfirmDialog: boolean; // 兼容旧版字段（与 exitConfirmMode === 'dialog' 同步）
  exitConfirmMode: ExitConfirmMode; // 'dialog' 确认弹框（默认）| 'double_back' 连续两次侧滑退出 | 'direct' 直接退出
  wifiOnlyDownload: boolean;
  bgOfflineDownload: boolean; // 离线缓存切后台或息屏时通过系统 DATA_TRANSFER 长时任务继续下载（默认开启）
  defaultCacheQuality: number; // 0 跟随播放清晰度 | 127 | 126 | 125 | 120 | 116 | 112 | 80 | 74 | 64 | 32 | 16
  autoSaveCacheToGallery: boolean; // 离线缓存完成后自动同步保存至系统图库（默认关闭，保持原有沙箱缓存习惯）
  imageSaveLocation: ImageSaveLocationMode; // 图片与无弹幕截图默认保存位置：'gallery' 系统相册（默认）| 'ask_folder' 每次自选文件夹 | 'download_dir' 下载目录直存
  offlinePlayExpandList: boolean; // 离线缓存播放时下方直接展开全部离线视频列表，视频详情页从三点菜单进入（默认关闭，保持原有详情页）
  autoCheckUpdate: boolean; // 启动时自动通过轻启商店静默检查应用新版本（默认开启）
  showVipBadge: boolean;
  simpleSettingsMode: boolean; // 简洁模式：隐藏未勾选的界面入口，不影响已配置好的功能参数
  simpleSettingsVisibleIds: string[]; // 简洁模式下设置页显示的条目 ID 列表
  simpleMineVisibleIds: string[]; // 简洁模式下「我的」页显示的模块 ID 列表

  // 弹幕（全面对齐并超越 PiliNara：高清样式、自适应字号、Pakku 合并缩放、智能分级与直播专属定制）
  danmakuOn: boolean;
  danmakuOpacity: number;
  danmakuFontScale: number; // 0.5–1.6，默认 1.05
  storyDanmakuFontScale: number; // Story 竖屏连刷独立弹幕字号（0 跟随全局 | 0.5–1.6）
  danmakuArea: number; // 0.17–1.0（1/6、1/4、1/3、半屏、3/4、满屏）
  danmakuSpeed: number; // 0.5–2.0
  danmakuLineHeight: number; // 弹幕行高倍率（1.05–2.0，默认 1.28）
  danmakuStrokeStyle: string; // 'outline' | 'shadow' | 'both' | 'none'
  danmakuStrokeWidth: number; // 描边/阴影强度（0.5–3.0，默认 1.4）
  danmakuFontWeight: string; // 'normal' | 'medium' | 'bold'
  danmakuFontFamily: string; // 'default' | 'harmony_sans' | 'serif' | 'monospace' | 'custom'（独立于全局字体）
  danmakuCustomFontPath: string; // 沙箱 danmaku_fonts/ 下导入的自定义字体文件名
  danmakuCustomFontName: string; // 自定义弹幕字体展示名
  danmakuTopMargin: number; // 顶部起始边距（0–48 vp，默认 2）
  danmakuAvoidTopControls: boolean; // 唤出顶部控制栏时弹幕自动下移避让（默认关闭，保持弹幕固定在顶部不随控条显隐跳动）
  danmakuDensity: string; // 'sparse' | 'balanced' | 'dense' | 'unlimited'
  danmakuMinWeight: number; // 智能权重屏蔽等级（0 关闭 ~ 10 严格）
  danmakuAdaptiveSize: boolean; // 小窗/全屏/平板自适应基准字号
  danmakuUniformWhite: boolean; // 强制统一纯白弹幕（保留内容、减少色彩干扰）
  danmakuBottomAvoidSub: boolean; // 底部弹幕自动避让字幕与底栏
  danmakuLiveShowUser: boolean; // 直播飘屏显示发送者昵称
  danmakuLiveArea: number; // 直播飘屏独立显示区域（0 跟随全局 | 0.17..1.0）
  danmakuLiveChatFontSize: number; // 直播聊天流字号（11–18 vp，默认 13）
  danmakuLiveShowMedal: boolean; // 直播聊天流显示粉丝牌
  danmakuLiveShowScBanner: boolean; // 直播全屏浮显醒目留言 SC 横幅
  danmakuClickEnabled: boolean; // 点击画面弹幕弹出复制/屏蔽操作条
  danmakuHighEnergyMode: string; // 'off' | 'official' | 'auto' | 'gaussian'
  pipHideDanmaku: boolean; // 小窗播放不加载弹幕
  danmakuBlockScroll: boolean;
  danmakuBlockTop: boolean;
  danmakuBlockBottom: boolean;
  danmakuBlockColor: boolean;
  danmakuMergeDup: boolean;
  danmakuMergeScaleOn: boolean; // Pakku 合并后按重复次数动态放大字号
  danmakuMergeThreshold: number; // 触发字号放大的最少合并条数（默认 2）
  danmakuMergeRate: number; // 合并放大步进系数（默认 0.15）
  danmakuGaussianCurve: boolean; // 无官方高能曲线时按弹幕密度本地生成高斯高能进度条
  danmakuBlockedWords: string[];
  danmakuBlockedHashes: string[]; // 点选弹幕屏蔽发送者 midHash / live_uid 列表

  // 字幕、双语样式、播放循环与 AI 问答（对齐 PiliNara）
  subtitleOn: boolean;
  subtitlePref: string; // 'zh' | 'zh_fallback' | 'first' | 'manual'
  subtitleFontSize: number;
  secondarySubFontSize: number;
  secondarySubOpacity: number;
  subtitleSpacing: number;
  subtitleBottomOffsetFs: number; // 横屏 / 全屏字幕距底位置百分比（2–45，默认 9）
  subtitleBottomOffset: number; // 半屏 / 小窗字幕距底位置百分比（2–35，默认 6）
  subtitleHorizontalAlign: string; // 'left' | 'center' | 'right'
  subtitleMaxWidthPct: number; // 字幕最大行宽百分比（50–96，默认 86）
  subtitleFontWeight: string; // 'normal' | 'medium' | 'bold'
  subtitleTextColor: string; // 主字幕文字颜色（默认 '#FFFFFF'）
  subtitleStrokeStyle: string; // 'none' | 'shadow' | 'outline'
  subtitleBgOpacity: number; // 底框背景透明度（0–0.95，默认 0.60）
  subtitleBgColor: string; // 底框背景颜色（默认 '#000000'）
  subtitleBgRadius: number; // 底框圆角 vp（0–18，默认 6）
  subtitleOpacity: number; // 字幕整体不透明度（0.4–1.0，默认 1.0）
  playLoopMode: string; // 'pause' | 'single' | 'list' | 'list_loop' | 'reverse' | 'random'
  incognitoMode: boolean; // 无痕模式：播放视频不上报历史记录与心跳
  guestRcmdMode: boolean; // 游客推荐模式：首页推荐视为未登录拉取
  skipBangumiOpEd: boolean; // 自动跳过番剧片头片尾
  aiThinkingEffort: string; // 'auto' | 'low' | 'medium' | 'high'
  aiPromptPresets: string[];
}

export function defaultAppSettings(): AppSettings {
  const s: AppSettings = {
    themeMode: THEME_AUTO,
    pureBlackDark: true,
    accentId: 'pink',
    fontScale: FONT_SCALE_DEFAULT,
    uiScale: UI_SCALE_DEFAULT,
    pcUiScale: PC_UI_SCALE_DEFAULT,
    pcImmersiveTitleBar: PC_IMMERSIVE_TITLE_BAR_DEFAULT,
    hdsOn: true,
    materialQuality: 'exquisite',
    dockGlassStrength: DOCK_GLASS_STRENGTH_DEFAULT,
    glassDockOn: GLASS_DOCK_ON_DEFAULT,
    glassTopBarOn: GLASS_TOP_BAR_ON_DEFAULT,
    commentTouchLight: false,
    glassCommentOn: GLASS_COMMENT_ON_DEFAULT,
    glassSheetOn: GLASS_SHEET_ON_DEFAULT,
    glassStoryRailOn: GLASS_STORY_RAIL_ON_DEFAULT,
    motionMode: MOTION_VIVID,
    animationSpeed: ANIM_SPEED_BALANCED,
    longTakeTransitionOn: true,
    storyCardHeroTransition: STORY_CARD_HERO_TRANSITION_DEFAULT,
    itemEnterAnim: 'scale',
    homeLayout: 'grid2',
    homeColumns: 2,
    topBarWidth: 'standard',
    topBarAutoHide: false,
    dockWidth: DOCK_WIDTH_DEFAULT,
    dockLayout: 'center',
    dockAutoHide: DOCK_AUTO_HIDE_DEFAULT,
    dockAlwaysShow: DOCK_ALWAYS_SHOW_DEFAULT,
    dockActiveBg: DOCK_ACTIVE_BG_DEFAULT,
    dockBottomOffsetVp: DOCK_BOTTOM_OFFSET_DEFAULT,
    dockFollowSystemScale: DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT,
    dockFollowSystemHeight: DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT,
    dockDynamicBadgeMode: DOCK_DYNAMIC_BADGE_DEFAULT,
    tabletNavMode: TABLET_NAV_MODE_DEFAULT,
    dockCustomOn: false,
    dockSearchPos: DOCK_SEARCH_POS_DEFAULT,
    dockStoryPos: DOCK_STORY_POS_DEFAULT,
    dockBarAlign: DOCK_ALIGN_DEFAULT,
    dockCapsuleItems: ['home', 'dynamic', 'mine'],
    dockSlotOrder: DEFAULT_DOCK_SLOT_ORDER.slice(),
    dockCustomSmartGrip: false,
    dockCustomVersion: DOCK_CUSTOM_VERSION_CURRENT,
    dockBottomSlots: DEFAULT_DOCK_BOTTOM_SLOTS.slice(),
    dockTopItems: DEFAULT_DOCK_TOP_ITEMS.slice(),
    dockLabelMode: DOCK_LABEL_MODE_DEFAULT,
    defaultStartTab: 0,
    defaultHomeTab: 'rcmd',
    homeTabs: DEFAULT_HOME_TABS.slice(),
    homeZonePinned: DEFAULT_HOME_ZONE_PINNED.slice(),
    liveAreaOrder: DEFAULT_LIVE_AREA_ORDER.slice(),
    upSpaceDefaultTab: 'videos',
    backExitDirect: false,
    homeSwipeMode: 'anti',
    keepOldRcmdOnRefresh: true,
    homeRefreshRows: HOME_REFRESH_ROWS_DEFAULT,
    homeRefreshDivider: true,
    homeCoverAspectRatio: HOME_COVER_ASPECT_DEFAULT,
    homeCoverMarginEnabled: HOME_COVER_MARGIN_CUSTOM_DEFAULT,
    homeCoverMarginVp: HOME_COVER_MARGIN_DEFAULT_VP,
    tapCurrentTabRefresh: true,
    darkCoverDim: true,
    topBarMaskStyle: TOP_BAR_MASK_DEFAULT,
    topBarGlassMask: false,
    topBarGlassMaskMigratedV2: true,
    bottomBarMaskStyle: BOTTOM_BAR_MASK_DEFAULT,
    upSpaceImmersive: false,
    playerPanelImmersive: false,
    playerControlsImmersive: false,
    floatingGlassInvertMode: FLOATING_GLASS_INVERT_DEFAULT,
    playerGlassTier: PLAYER_GLASS_TIER_DEFAULT,
    danmakuComposeImmersive: false,
    commentSendImmersive: COMMENT_SEND_IMMERSIVE_DEFAULT,
    haptics: true,
    likeHaptics: true,
    tripleHoldHaptics: true,
    brightnessHaptics: true,
    seekHaptics: true,
    appIcon: '',
    launchSplashIconMode: LAUNCH_SPLASH_ICON_FOLLOW,
    launchSplashCoverChoreo: LAUNCH_SPLASH_COVER_CHOREO_DEFAULT,
    homeBgMode: HOME_BG_MODE_DEFAULT,
    homeBgLocalPath: '',
    homeBgRandomPath: '',
    homeBgColor: HOME_BG_COLOR_DEFAULT,
    homeBgOpacity: HOME_BG_OPACITY_DEFAULT,
    homeBgDim: HOME_BG_DIM_DEFAULT,
    homeBgPosX: HOME_BG_POS_X_DEFAULT,
    homeBgPosY: HOME_BG_POS_Y_DEFAULT,

    bgPlay: true,
    liveBgPlay: true,
    autoResumeOnForeground: true,
    autoPlayOnEnter: true,
    liveAutoPlayOnEnter: true,
    autoPlayWifiOnly: false,
    storyAutoVertical: true,
    storyAutoAllVideos: false,
    cellularWarn: false,
    dataSaverReadMode: false,
    defaultVideoTab: 'intro',
    infoPanelTabs: ['comments', 'ai'],
    autoRotatePlayer: true,
    autoRotatePlayerMigratedV2: true,
    autoRotateIgnoreSysLock: false,
    fullscreenAutoRotate: false,
    autoRotateLargeScreenFullscreen: false,
    lockNonPlayerPortrait: LOCK_NON_PLAYER_PORTRAIT_DEFAULT,
    playerPanelLayoutMode: PLAYER_PANEL_LAYOUT_DEFAULT,
    playerBottomDualColumn: false,
    playerWideSplitRatio: 0,
    playerSplitDragResizeOn: false,
    playerDualSplitRatio: 0,
    portraitVideoPullExpand: true,
    portraitVideoDefaultExpand: true,
    playerCommentSwipeCollapse: PLAYER_COMMENT_SWIPE_COLLAPSE_DEFAULT,
    playerCommentSwipeFreeDock: PLAYER_COMMENT_SWIPE_FREE_DOCK_DEFAULT,
    playerHideStatusBar: PLAYER_HIDE_STATUS_BAR_DEFAULT,
    autoRotateReturnComments: false,
    autoSystemPipOnBackground: false,
    autoFullscreenOnEnter: false,
    largeScreenDirectFullscreen: false,
    fullscreenOrientation: 'auto',
    verticalLandscapeFsBtn: true,
    playerFsOrientSwitchBtn: false,
    landscapeFsSwipeDownPortrait: false,
    playerSwipeDownStory: PLAYER_SWIPE_DOWN_STORY_DEFAULT,
    playerLandscapeStoryBtn: PLAYER_LANDSCAPE_STORY_BTN_DEFAULT,
    exitFullscreenOnComplete: false,
    defaultExpandDesc: false,
    playerSeasonShowPreview: true,
    playerInfoBoxStyle: PLAYER_INFO_BOX_STYLE_DEFAULT,
    playerPanelTopRounded: PLAYER_PANEL_TOP_ROUNDED_DEFAULT,
    showVideoBgmEntry: false,
    playerIntroWrapChips: PLAYER_INTRO_WRAP_CHIPS_DEFAULT,
    playerIntroCollapseChips: PLAYER_INTRO_COLLAPSE_CHIPS_DEFAULT,
    playerIntroCollapseChapters: PLAYER_INTRO_COLLAPSE_CHAPTERS_DEFAULT,
    showVideoTags: PLAYER_INTRO_SHOW_VIDEO_TAGS_DEFAULT,
    showRelatedVideos: true,
    keepScreenOn: true,
    playerToastHintsOn: PLAYER_TOAST_HINTS_DEFAULT,
    showControlsOnAutoPlay: PLAYER_SHOW_CONTROLS_ON_AUTO_PLAY_DEFAULT,
    playerShowCover: PLAYER_SHOW_COVER_DEFAULT,
    showFullscreenLockBtn: true,
    fullscreenClockMode: 'off',
    fullscreenClockShowTime: true,
    fullscreenClockShowBattery: false,
    fullscreenClockShowNetwork: false,
    showOnlineWatching: true,
    extendControlsDuration: false,
    defaultPlaybackSpeed: 1.0,
    doubleTapSeekSec: 10,
    inAppPipEnabled: true,
    inAppPipShowSeekBtns: true,
    inAppPipShowEpisodeBtns: true,
    inAppPipShowTimeInfo: true,
    playerSubRoutePlayMode: PLAYER_SUB_ROUTE_PLAY_DEFAULT,
    lockAspectRatio: false,
    savedAspectRatio: 'fit',
    landscapeAspectRatio: 'fit',
    portraitAspectRatio: 'fit',
    playerNonFsFillAdaptive: true,
    playerLandscapeFsFillKeepFit: true,
    autoPlayNext: false,
    portraitFsNoAutoNextRelated: false,
    pauseAutoNextOnComments: true,
    notInterestedAutoNext: true,
    autoPip: false,
    reduceMotion: false,
    appContinueOn: true,
    carAutoLargeScreen: CAR_AUTO_LARGE_SCREEN_DEFAULT,

    defaultQuality: 80,
    wifiQuality: 120,
    fullscreenQuality: 0,
    hdrPlayEnabled: true,
    dolbyVisionMode: DOLBY_VISION_MODE_COMPAT,
    sdrFullColorMode: 'off',
    sdrFullColorStory: true,
    sdrFullColorPip: true,
    cellularQuality: 80,
    storyQuality: 0,
    storyQualityMigratedV2: true,
    wifiAudioQuality: 30280,
    cellularAudioQuality: 30232,
    liveQuality: 150,
    liveAudioBoostMode: LIVE_AUDIO_BOOST_DEFAULT,
    preferVideoCodec: 'auto',
    videoCodecAutoMigratedV2: true,
    bufferDurationSec: 5,
    smartFastStart: true,
    guest1080p: true,
    autoDowngradeStutter: true,
    smoothPriority: 'auto',
    playerEngine: 'auto',
    cdnNode: 'auto',
    customCdnHost: '',
    audioIgnoreCdn: false,
    biliDirectTraffic: false,
    btrEnabled: false,
    btrThreads: 0,
    btrChunkSizeKb: 1024,
    btrMultiCdn: true,
    speedResetPerVideo: true,
    fullscreenRightLock: false,
    longPressSlideUpLock: true,
    speedLockPillAutoHide: false,
    speedLockHintMode: 'pill_keep',
    speedLockUnlockMode: 'long_press',
    sponsorSeekAutoSkip: true,

    gesturePreset: 'bili',
    doubleTapAction: 'play_pause',
    doubleTapSilentPause: false,
    doubleTapStackSeek: true,
    slideSeekOn: true,
    slideSeekRange: 'full',
    slideSeekStepSec: SLIDE_SEEK_STEP_SEC_DEFAULT,
    seekPreviewStyle: SEEK_PREVIEW_STYLE_DEFAULT,
    slideSeekCancelUp: true,
    verticalGestureMode: 'left_bright_right_vol',
    leftSlideBrightness: true,
    rightSlideVolume: true,
    volumeSlideSensitivity: VOLUME_SLIDE_SENSITIVITY_DEFAULT,
    centerSwipeFullscreen: 'up_enter',
    swipeFullscreenOnRelease: true,
    centerPlayBtn: true,
    centerPlayBtnMinimal: false,
    hiddenBottomProgress: true,
    hidePlayerProgressBar: false,
    portraitFsProgressPos: 'bottom',
    playerControlBarStyle: 'clean',
    playerLayout: defaultPlayerControlLayout(),
    playerActionBar: defaultPlayerActionBarConfig(),
    playerSubtitleBtnMode: 'all',
    playerSubtitleBtnTapMode: 'toggle',
    playerQuickAudioBtn: false,
    playerAudioQuickTarget: PLAYER_AUDIO_QUICK_TARGET_IN_PLAYER,
    rememberAudioOnlyMode: false,
    autoBgListenOnLeave: false,
    liveAutoBgListenOnLeave: false,
    longPressBoostOn: true,
    longPressSpeed: 2.0,
    longPressDelayMs: 500,
    longPressSlideSpeed: true,
    longPressHideControls: PLAYER_LONG_PRESS_HIDE_CONTROLS_DEFAULT,
    longPressHudScalePct: LONG_PRESS_HUD_SCALE_DEFAULT,
    longPressHudShowSpeeds: true,
    longPressHudShowHint: true,
    longPressHudAutoHideMode: LONG_PRESS_HUD_AUTO_HIDE_OFF,
    longPressHudAutoHideMs: LONG_PRESS_HUD_AUTO_HIDE_MS_DEFAULT,
    pinchZoomOn: true,
    pinchZoomMode: 'free',
    pinchFullscreenMode: PINCH_FULLSCREEN_MODE_DEFAULT,
    smartGripOn: false,
    smartGripInvertVert: false,

    sponsorBlockOn: true,
    sponsorAutoSkip: true,
    sponsorShowBarSegments: true,
    sponsorSkipFadeOn: SPONSOR_SKIP_FADE_DEFAULT,
    sponsorBlockServer: DEFAULT_SPONSOR_SERVER,
    sponsorUserId: '',
    sponsorActions: defaultSponsorActions(),

    useAppRcmd: false,
    rcmdSourceMode: 'web',
    showRcmdReason: true,
    showCoverViewCount: SHOW_COVER_VIEW_COUNT_DEFAULT,
    showCoverPubTime: SHOW_COVER_PUB_TIME_DEFAULT,
    showAiContentLabel: true,
    rcmdUseSearchHistory: true,
    enterAutoRefresh: false,
    immersiveCoverOn: false,
    immersiveCoverAutoPlay: false,
    immersiveCoverInterestRandom: false,
    storyEntryOn: false,
    swapSearchStoryBtn: false,
    listenEntryOn: false,
    listenPlaylistOrder: DEFAULT_LISTEN_PLAYLIST_ORDER.slice(),
    audioMiniRightMode: false,
    audioMiniRightYRatio: 0.12,
    audioMiniExpandAnimOn: AUDIO_MINI_EXPAND_ANIM_DEFAULT,
    audioQualityPref: 0,
    autoStoryForPortraitVideo: true,
    storyDanmakuOn: true,
    storyPureShowDanmaku: false,
    storySubtitleOn: false,
    storyTwoFingerImmersive: false,
    storyRailLayout: STORY_RAIL_DEFAULT,
    storyHideImmersiveBtn: false,
    storySideVerticalGesture: STORY_SIDE_VERT_GESTURE_DEFAULT,
    storyTapMode: STORY_TAP_MODE_DEFAULT,
    storyCommentExpandMode: 'auto',
    storyReportQuickSwipe: false,
    storyCompleteMode: STORY_COMPLETE_MODE_DEFAULT,
    homeFilter: defaultHomeFilterConfig(),

    dynLayout: '',
    dynShowUpBar: true,
    dynSwipeDirectSwitch: true,
    dynSwipeMode: DYN_SWIPE_DIRECT,
    dynDetailTopBarAutoHide: DYN_DETAIL_TOP_BAR_AUTO_HIDE_DEFAULT,
    blockGoodsDyn: false,
    blockSoftAdDyn: false,
    blockChargeDyn: false,
    blockDynVideo: false,
    blockDynLive: false,
    dynLotteryFilterMode: DYN_LOTTERY_FILTER_DEFAULT,
    dynBlockedKeywords: [],
    blockGoodsComment: false,
    blockSoftAdComment: false,
    replyMinLevel: 0,
    replyBlockedKeywords: [],
    exemptUpOwnerComment: true,
    exemptUpLikedComment: true,
    exemptUpRepliedComment: false,
    exemptTopComment: true,
    blockAtOnlyComment: false,
    commentFoldLines: COMMENT_FOLD_LINES_DEFAULT,
    commentSubPreviewCount: COMMENT_SUB_PREVIEW_DEFAULT,
    commentCardSpacing: COMMENT_SPACING_DEFAULT,
    commentCopyMode: COMMENT_COPY_DEFAULT,
    mainCommentInputMode: MAIN_COMMENT_INPUT_DEFAULT,
    commentWordSearch: COMMENT_WORD_SEARCH_DEFAULT,
    subReplyInputMode: SUB_REPLY_INPUT_DEFAULT,
    subReplyShowRoot: SUB_REPLY_SHOW_ROOT_DEFAULT,
    defaultCommentSort: 3,
    hideVideoComments: false,
    hideBangumiComments: false,
    swapCommentLikeDislike: false,
    commentEnterToSend: false,
    subReplySortMode: 0,
    subReplyTimeAsc: false,
    guestFullComments: true,
    aiCommentFilterMode: 'fold',
    aiCommentEngine: 'smart',
    aiCommentThreshold: 55,
    aiCommentAvatarScan: true,
    dafeiyuTier: 'standard',
    dafeiyuSubMode: 'only',
    dafeiyuWords: [],
    dafeiyuNames: [],
    dafeiyuShowCount: false,
    accountBlockSyncMode: 'local_only',
    localBlacklistSort: DEFAULT_LOCAL_BLACKLIST_SORT,

    upRemarks: {},
    remarkReplaceName: false,

    webDavUrl: '',
    webDavRemoteDir: '',
    webDavUser: '',
    webDavPass: '',
    webDavFileName: 'balabala_backup.json',
    webDavLastSyncAt: 0,
    webDavBackupApiKeys: false,
    webDavAutoSync: false,
    webDavPullOnStartup: false,

    mineShowWatchLaterPreview: true,
    mineCardOrder: ['bento', 'history', 'watch_later', 'favorites'],
    mineShortcuts: DEFAULT_MINE_SHORTCUTS.slice(),
    mineModules: DEFAULT_MINE_MODULES.slice(),

    searchLandingOrder: DEFAULT_SEARCH_LANDING_ORDER.slice(),
    hideSearchDiscover: false,
    hideSearchHot: false,
    searchBtnDirect: false,
    recordSearchHistory: true,
    showSearchSuggest: true,
    searchResultImmersive: true,
    quickFavDefault: false,
    hideMessageEntry: false,

    aiSummaryOn: true,
    aiAutoGenerate: false,
    aiPreferOfficial: true,
    aiProvider: 'deepseek',
    aiBaseUrl: 'https://api.deepseek.com',
    aiModel: 'deepseek-chat',
    aiApiKey: '',
    asrEnabled: false,
    asrAlwaysForAi: true,
    asrProvider: 'siliconflow',
    asrBaseUrl: 'https://api.siliconflow.cn/v1',
    asrModel: 'FunAudioLLM/SenseVoiceSmall',
    asrApiKey: '',

    openBiliLinks: true,
    clipboardLinkPrompt: CLIPBOARD_LINK_PROMPT_DEFAULT,
    clipboardLinkPromptScope: CLIPBOARD_LINK_PROMPT_SCOPE_DEFAULT,
    wechatShareAppId: '',
    wechatShareStyle: WECHAT_SHARE_STYLE_DEFAULT,
    wechatShareScene: WECHAT_SHARE_SCENE_DEFAULT,
    widgetDataSource: WIDGET_DATA_SOURCE_DEFAULT,
    exitConfirmDialog: true,
    exitConfirmMode: EXIT_CONFIRM_DIALOG,
    wifiOnlyDownload: true,
    bgOfflineDownload: BG_OFFLINE_DOWNLOAD_DEFAULT,
    defaultCacheQuality: 0,
    autoSaveCacheToGallery: AUTO_SAVE_CACHE_TO_GALLERY_DEFAULT,
    imageSaveLocation: IMAGE_SAVE_LOCATION_GALLERY,
    offlinePlayExpandList: OFFLINE_PLAY_EXPAND_LIST_DEFAULT,
    autoCheckUpdate: AUTO_CHECK_UPDATE_DEFAULT,
    showVipBadge: true,
    simpleSettingsMode: true,
    simpleSettingsVisibleIds: DEFAULT_SIMPLE_SETTINGS_ITEMS.slice(),
    simpleMineVisibleIds: DEFAULT_SIMPLE_MINE_ITEMS.slice(),

    danmakuOn: true,
    danmakuOpacity: 0.85,
    danmakuFontScale: 1.05,
    storyDanmakuFontScale: STORY_DANMAKU_FONT_SCALE_FOLLOW,
    danmakuArea: 0.25,
    danmakuSpeed: 1.0,
    danmakuLineHeight: 1.28,
    danmakuStrokeStyle: 'outline',
    danmakuStrokeWidth: 1.4,
    danmakuFontWeight: 'medium',
    danmakuFontFamily: DANMAKU_FONT_DEFAULT,
    danmakuCustomFontPath: '',
    danmakuCustomFontName: '',
    danmakuTopMargin: 2,
    danmakuAvoidTopControls: DANMAKU_AVOID_TOP_CONTROLS_DEFAULT,
    danmakuDensity: 'balanced',
    danmakuMinWeight: 0,
    danmakuAdaptiveSize: true,
    danmakuUniformWhite: false,
    danmakuBottomAvoidSub: true,
    danmakuLiveShowUser: false,
    danmakuLiveArea: 0,
    danmakuLiveChatFontSize: 13,
    danmakuLiveShowMedal: true,
    danmakuLiveShowScBanner: true,
    danmakuClickEnabled: true,
    danmakuHighEnergyMode: 'off',
    pipHideDanmaku: true,
    danmakuBlockScroll: false,
    danmakuBlockTop: false,
    danmakuBlockBottom: false,
    danmakuBlockColor: false,
    danmakuMergeDup: true,
    danmakuMergeScaleOn: true,
    danmakuMergeThreshold: 2,
    danmakuMergeRate: 0.15,
    danmakuGaussianCurve: false,
    danmakuBlockedWords: [],
    danmakuBlockedHashes: [],

    subtitleOn: false,
    subtitlePref: 'zh',
    subtitleFontSize: 14,
    secondarySubFontSize: 12,
    secondarySubOpacity: 0.85,
    subtitleSpacing: 4,
    subtitleBottomOffsetFs: 9,
    subtitleBottomOffset: 6,
    subtitleHorizontalAlign: 'center',
    subtitleMaxWidthPct: 86,
    subtitleFontWeight: 'medium',
    subtitleTextColor: '#FFFFFF',
    subtitleStrokeStyle: 'shadow',
    subtitleBgOpacity: 0.6,
    subtitleBgColor: '#000000',
    subtitleBgRadius: 6,
    subtitleOpacity: 1.0,
    playLoopMode: 'pause',
    incognitoMode: false,
    guestRcmdMode: false,
    skipBangumiOpEd: true,
    aiThinkingEffort: 'auto',
    aiPromptPresets: [
      '用 3 句话总结这个视频的核心结论',
      '按时间轴列出视频里的关键要点 [mm:ss]',
      '通俗易懂地解释视频中提到的专业术语',
      '这个视频有哪些值得注意的细节或争议点？'
    ]
  };
  return s;
}

/**
 * 持久化存储中心（@ohos.data.preferences）：
 * 统一管理设置项、登录凭据 Cookie、首页冷启动快照、搜索历史、断点续播、屏蔽词、AI 总结、视频笔记与离线缓存索引。
 */
export class PrefsStore {
  private static pref: preferences.Preferences | null = null;
  private static authPref: preferences.Preferences | null = null;
  private static authBackupPath: string = '';
  private static ready: boolean = false;
  private static cachedPrivacyAccepted: boolean | null = null;
  private static cachedPrefsTelemetryEnabled: boolean | null = null;
  private static cachedSettings: AppSettings = defaultAppSettings();
  private static lastSyncedSettingsSnap: AppSettings | null = null;
  private static settingsMutatedHook: (() => void) | null = null;
  private static auxPrefsMutatedHook: (() => void) | null = null;
  private static lastSettingsRev: number = 0;
  private static cachedDislikedKeys: string[] | null = null;
  private static cachedDislikedSet: Set<string> | null = null;
  private static cachedBlockedMids: number[] | null = null;
  private static cachedBlockedKeywords: string[] | null = null;
  private static cachedSeenNewBadgeIds: string[] | null = null;
  private static seenNewBadgeRevSeq: number = 0;
  private static cachedAudioLoopMode: AudioLoopMode | null = null;
  private static cachedHomeSnap: VideoCardItem[] | null = null;
  private static cachedHomeSnapCtx: string = '';
  private static homeSnapshotSyncHook: ((items: VideoCardItem[]) => void) | null = null;
  private static cachedProgressMap: Record<string, number> | null = null;
  private static progressFlushTimer: number = -1;
  private static progressDirty: boolean = false;
  private static watchProgressRevSeq: number = 0;
  private static cachedLocalHistory: VideoCardItem[] | null = null;
  private static localHistoryFlushTimer: number = -1;
  private static localHistoryDirty: boolean = false;
  private static bgPrefFlushTimer: number = -1;
  private static recentSeenLoaded: boolean = false;
  private static recentSeenIdentity: string = '';
  private static recentSeenStory: Map<string, number> = new Map<string, number>();
  private static recentSeenRcmd: Map<string, number> = new Map<string, number>();
  private static recentWatched: Map<string, number> = new Map<string, number>();
  private static recentSeenFlushTimer: number = -1;
  private static recentSeenDirty: boolean = false;
  private static flushBusyChecker: (() => boolean) | null = null;
  private static bgFlushDeferCount: number = 0;
  private static audioQueueSnapDirty: boolean = false;
  private static pendingAudioQueueSnapPayload: string = '';
  private static homeSnapDirty: boolean = false;
  private static homeSnapWriteCtx: boolean = false;

  static setFlushBusyChecker(checker: (() => boolean) | null): void {
    PrefsStore.flushBusyChecker = checker;
  }

  private static isUiBusyForBgFlush(): boolean {
    if (PrefsStore.flushBusyChecker === null) {
      return false;
    }
    try {
      return PrefsStore.flushBusyChecker();
    } catch (_e) {
      return false;
    }
  }

  static isInitialized(): boolean {
    return PrefsStore.ready;
  }

  static isPrivacyAccepted(): boolean {
    if (PrefsStore.cachedPrivacyAccepted !== null) {
      return PrefsStore.cachedPrivacyAccepted;
    }
    const accepted: boolean = PrefsStore.getBool(PRIVACY_ACCEPTED_KEY, false);
    if (PrefsStore.pref !== null) {
      PrefsStore.cachedPrivacyAccepted = accepted;
    }
    return accepted;
  }

  static setPrivacyAccepted(accepted: boolean): void {
    PrefsStore.cachedPrivacyAccepted = accepted;
    PrefsStore.putBool(PRIVACY_ACCEPTED_KEY, accepted);
  }

  /** 匿名设置偏好统计独立开关：默认关闭，须在用户同意隐私政策后显式开启才会发送偏好统计 */
  static isPrefsTelemetryEnabled(): boolean {
    if (PrefsStore.cachedPrefsTelemetryEnabled !== null) {
      return PrefsStore.cachedPrefsTelemetryEnabled;
    }
    const enabled: boolean = PrefsStore.getBool(PREFS_TELEMETRY_ENABLED_KEY, false);
    if (PrefsStore.pref !== null) {
      PrefsStore.cachedPrefsTelemetryEnabled = enabled;
    }
    return enabled;
  }

  static setPrefsTelemetryEnabled(enabled: boolean): void {
    PrefsStore.cachedPrefsTelemetryEnabled = enabled;
    PrefsStore.putBool(PREFS_TELEMETRY_ENABLED_KEY, enabled);
  }

  static setSettingsMutatedHook(hook: (() => void) | null): void {
    PrefsStore.settingsMutatedHook = hook;
  }

  static setAuxPrefsMutatedHook(hook: (() => void) | null): void {
    PrefsStore.auxPrefsMutatedHook = hook;
  }

  private static notifyAuxPrefsMutated(): void {
    if (PrefsStore.auxPrefsMutatedHook !== null) {
      try {
        PrefsStore.auxPrefsMutatedHook();
      } catch (_e) {
      }
    }
  }

  static getTouchedSettingKeys(): string[] {
    return parseStoredTouchedKeysJson(PrefsStore.getStr(PREFS_TOUCHED_KEYS_KEY, ''));
  }

  /** 读取本机已浏览过的新功能设置微标 ID 列表（内存缓存，零热路径同步 I/O） */
  static getSeenSettingNewBadgeIds(): string[] {
    if (PrefsStore.cachedSeenNewBadgeIds === null) {
      PrefsStore.cachedSeenNewBadgeIds = parseSeenSettingNewBadgeIdsJson(
        PrefsStore.getStr(SETTINGS_NEW_BADGE_SEEN_KEY, '')
      );
    }
    return PrefsStore.cachedSeenNewBadgeIds;
  }

  /** 将指定二级设置路由下当前窗口期内的新功能标记为已访问（用于一级设置页父入口自动消标） */
  static markSettingNewBadgesSeenForRoute(route: string, appVersion: string): boolean {
    const routeIds: string[] = collectActiveBadgeIdsForRoute(route, appVersion);
    if (routeIds.length === 0) {
      return false;
    }
    return PrefsStore.markSettingNewBadgeIdsSeen(routeIds, appVersion);
  }

  /** 将单个新功能设置项标记为已访问 */
  static markSettingNewBadgeSeen(entryId: string, appVersion: string): boolean {
    const cleanId: string = entryId.trim();
    if (cleanId === '') {
      return false;
    }
    return PrefsStore.markSettingNewBadgeIdsSeen([cleanId], appVersion);
  }

  private static markSettingNewBadgeIdsSeen(newlySeenIds: string[], appVersion: string): boolean {
    const prev: string[] = PrefsStore.getSeenSettingNewBadgeIds();
    const next: string[] = mergeSeenSettingNewBadgeIds(prev, newlySeenIds, appVersion);
    if (next.length === prev.length && next.join(',') === prev.join(',')) {
      return false;
    }
    PrefsStore.cachedSeenNewBadgeIds = next;
    PrefsStore.putStr(SETTINGS_NEW_BADGE_SEEN_KEY, JSON.stringify(next));
    PrefsStore.seenNewBadgeRevSeq += 1;
    try {
      AppStorage.setOrCreate(StorageKeys.SETTINGS_NEW_BADGE_REV, PrefsStore.seenNewBadgeRevSeq);
    } catch (_asErr) {
    }
    return true;
  }

  static getTelemetryLastFingerprint(): string {
    return PrefsStore.getStr(PREFS_TEL_LAST_FP_KEY, '');
  }

  static getTelemetryLastUploadAt(): number {
    const raw: string = PrefsStore.getStr(PREFS_TEL_LAST_AT_KEY, '0');
    const n: number = Number(raw);
    return Number.isFinite(n) && n > 0 ? Math.floor(n) : 0;
  }

  static markTelemetryUploaded(fp: string, atMs: number): void {
    PrefsStore.putStr(PREFS_TEL_LAST_FP_KEY, fp);
    PrefsStore.putStr(PREFS_TEL_LAST_AT_KEY, String(Math.floor(atMs)));
    PrefsStore.flushPrefSync();
  }

  static init(ctx: common.UIAbilityContext): void {
    try {
      if (ctx.filesDir !== undefined && ctx.filesDir !== '') {
        PrefsStore.authBackupPath = ctx.filesDir + '/' + AUTH_BACKUP_FILE;
      }
    } catch (_fe) {
    }
    try {
      PrefsStore.authPref = preferences.getPreferencesSync(ctx, { name: AUTH_STORE_NAME });
    } catch (_ae) {
      PrefsStore.authPref = null;
    }
    try {
      PrefsStore.pref = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
      PrefsStore.cachedSettings = PrefsStore.loadSettingsFromDisk();
      PrefsStore.lastSyncedSettingsSnap = null;
      SponsorBlockApi.setServerUrl(PrefsStore.cachedSettings.sponsorBlockServer);
    } catch (_e) {
      PrefsStore.pref = null;
    }
    PrefsStore.cachedProgressMap = null;
    PrefsStore.cachedLocalHistory = null;
    PrefsStore.cachedBlockedMids = null;
    PrefsStore.cachedBlockedKeywords = null;
    PrefsStore.cachedSeenNewBadgeIds = null;
    PrefsStore.cachedAudioLoopMode = null;
    PrefsStore.cachedPrivacyAccepted = null;
    PrefsStore.cachedPrefsTelemetryEnabled = null;
    PrefsStore.ready = PrefsStore.authPref !== null || PrefsStore.pref !== null || PrefsStore.authBackupPath !== '';
    PrefsStore.migrateLegacyAuthSecretsOnInit();
  }

  /** 启动时主动将历史明文认证键（含多账号、refreshToken、app_ak 与备份文件）一次性迁入 ENC:v1: 密文并清理非认证库副本 */
  private static migrateLegacyAuthSecretsOnInit(): void {
    if (!PrefsStore.ready) {
      return;
    }
    try {
      const legacyCookiesCfg: string = PrefsStore.getStr('bili_cookies', '');
      const curCookiesAuth: string = PrefsStore.getAuthSecret('bili_cookies', VAULT_AAD_COOKIES, '');
      if (curCookiesAuth === '' && legacyCookiesCfg !== '') {
        PrefsStore.putAuthSecret('bili_cookies', VAULT_AAD_COOKIES, legacyCookiesCfg);
      }
      if (legacyCookiesCfg !== '' && (PrefsStore.getAuthStr('bili_cookies', '') !== '' || curCookiesAuth !== '')) {
        PrefsStore.putStr('bili_cookies', '');
        PrefsStore.flushPrefSync();
      }
      void PrefsStore.getAuthSecret('bili_refresh_token', VAULT_AAD_REFRESH_TOKEN, '');
      void PrefsStore.getAuthSecret('bili_app_ak', VAULT_AAD_APP_AK, '');
      const legacySavedCfg: string = PrefsStore.getStr('saved_accounts_v1', '');
      const curSavedAuth: string = PrefsStore.getAuthSecret('saved_accounts_v1', VAULT_AAD_SAVED_ACCOUNTS, '');
      if (curSavedAuth === '' && legacySavedCfg !== '') {
        PrefsStore.putAuthSecret('saved_accounts_v1', VAULT_AAD_SAVED_ACCOUNTS, legacySavedCfg);
      }
      if (legacySavedCfg !== '' && (PrefsStore.getAuthStr('saved_accounts_v1', '') !== '' || curSavedAuth !== '')) {
        PrefsStore.putStr('saved_accounts_v1', '');
        PrefsStore.flushPrefSync();
      }
      void PrefsStore.readAuthBackupFile();
    } catch (_e) {
    }
  }

  private static getAuthStr(key: string, fallback: string): string {
    if (PrefsStore.authPref !== null) {
      try {
        const v = PrefsStore.authPref.getSync(key, fallback);
        if (typeof v === 'string') {
          return v;
        }
      } catch (_e) {
      }
    }
    return fallback;
  }

  private static putAuthStr(key: string, val: string): void {
    if (PrefsStore.authPref === null) {
      return;
    }
    try {
      PrefsStore.authPref.putSync(key, val);
      try {
        PrefsStore.authPref.flushSync();
      } catch (_fs) {
        void PrefsStore.authPref.flush();
      }
    } catch (_e) {
    }
  }

  private static getAuthSecret(key: string, aadLabel: string, fallback: string): string {
    const raw: string = PrefsStore.getAuthStr(key, '');
    if (raw === '') {
      return fallback;
    }
    const dec: string | null = SecretVault.decryptString(raw, aadLabel);
    if (dec === null) {
      // 密文已存在但当前密钥库不可用/损坏：失败闭锁且绝不覆盖已有密文
      return fallback;
    }
    if (shouldMigrateLegacyPlaintext(raw)) {
      const enc: string | null = SecretVault.encryptString(dec, aadLabel);
      if (enc !== null) {
        PrefsStore.putAuthStr(key, enc);
      }
    }
    return dec;
  }

  private static putAuthSecret(key: string, aadLabel: string, val: string): void {
    if (val === '') {
      PrefsStore.putAuthStr(key, '');
      return;
    }
    const existingRaw: string = PrefsStore.getAuthStr(key, '');
    const enc: string | null = SecretVault.encryptString(val, aadLabel);
    if (enc !== null) {
      PrefsStore.putAuthStr(key, enc);
      return;
    }
    if (isVaultCiphertext(existingRaw)) {
      // 密钥库暂不可用时严禁用明文降级覆盖既有密文
      return;
    }
    PrefsStore.putAuthStr(key, val);
  }

  private static readAuthBackupRaw(): string {
    if (PrefsStore.authBackupPath === '') {
      return '';
    }
    try {
      if (!fileIo.accessSync(PrefsStore.authBackupPath)) {
        return '';
      }
      return fileIo.readTextSync(PrefsStore.authBackupPath);
    } catch (_e) {
      return '';
    }
  }

  private static readAuthBackupFile(): AuthBackupPayload | null {
    const raw: string = PrefsStore.readAuthBackupRaw();
    if (raw.trim() === '') {
      return null;
    }
    const dec: string | null = SecretVault.decryptString(raw.trim(), VAULT_AAD_AUTH_BACKUP);
    if (dec === null || dec.trim() === '') {
      return null;
    }
    try {
      const parsed = JSON.parse(dec) as AuthBackupPayload;
      if (parsed === null || typeof parsed !== 'object') {
        return null;
      }
      if (shouldMigrateLegacyPlaintext(raw.trim())) {
        const enc: string | null = SecretVault.encryptString(JSON.stringify(parsed), VAULT_AAD_AUTH_BACKUP);
        if (enc !== null) {
          PrefsStore.writeTextAtomic(PrefsStore.authBackupPath, enc);
        }
      }
      return parsed;
    } catch (_e) {
      return null;
    }
  }

  private static writeTextAtomic(targetPath: string, content: string): void {
    if (targetPath === '') {
      return;
    }
    const tmpPath: string = targetPath + '.tmp';
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(tmpPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, content);
      try {
        fileIo.fsyncSync(file.fd);
      } catch (_sy) {
      }
      fileIo.closeSync(file.fd);
      file = null;
      fileIo.renameSync(tmpPath, targetPath);
    } catch (_e) {
      if (file !== null) {
        try {
          fileIo.closeSync(file.fd);
        } catch (_ce) {
        }
      }
      try {
        fileIo.unlinkSync(tmpPath);
      } catch (_ue) {
      }
    }
  }

  private static writeAuthBackupFile(
    cookiesObj: Record<string, string>,
    explicitLogout: boolean,
    savedAccounts?: SavedAccountEntry[],
    cachedProfile?: AccountProfile | null,
    refreshToken?: string,
    appCredOverride?: AppCredentialSnapshot | null,
    appCredMid?: number
  ): void {
    if (PrefsStore.authBackupPath === '') {
      return;
    }
    const existingRaw: string = PrefsStore.readAuthBackupRaw().trim();
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    if (existing === null && isVaultCiphertext(existingRaw)) {
      // 加密备份暂时无法解密（如锁屏/密钥服务异常），严禁覆盖丢失已有账号备份
      return;
    }
    const resolvedProfile: AccountProfile | undefined = cachedProfile === null
      ? undefined
      : (cachedProfile !== undefined ? cachedProfile : (existing !== null ? existing.cachedProfile : undefined));
    const resolvedAppMid: number | undefined = appCredOverride === null
      ? undefined
      : (appCredOverride !== undefined
        ? (appCredMid !== undefined && appCredMid > 0 ? Math.floor(appCredMid) : undefined)
        : (existing !== null ? existing.appAccessKeyMid : undefined));
    const resolvedAppKey: string | undefined = appCredOverride === null
      ? undefined
      : (appCredOverride !== undefined
        ? (appCredOverride.appAccessKey !== '' ? appCredOverride.appAccessKey : undefined)
        : (existing !== null ? existing.appAccessKey : undefined));
    const resolvedAppIssuer: string | undefined = appCredOverride === null
      ? undefined
      : (appCredOverride !== undefined
        ? (appCredOverride.appAccessKeyIssuer !== '' ? appCredOverride.appAccessKeyIssuer : undefined)
        : (existing !== null ? existing.appAccessKeyIssuer : undefined));
    const resolvedAppRefresh: string | undefined = appCredOverride === null
      ? undefined
      : (appCredOverride !== undefined
        ? (appCredOverride.appRefreshToken !== '' ? appCredOverride.appRefreshToken : undefined)
        : (existing !== null ? existing.appRefreshToken : undefined));
    const payload: AuthBackupPayload = {
      cookies: cookiesObj,
      explicitLogout: explicitLogout,
      savedAccounts: savedAccounts !== undefined ? savedAccounts : (existing !== null ? existing.savedAccounts : undefined),
      cachedProfile: resolvedProfile,
      refreshToken: refreshToken !== undefined ? refreshToken : (existing !== null ? existing.refreshToken : undefined),
      appAccessKeyMid: resolvedAppMid,
      appAccessKey: resolvedAppKey,
      appAccessKeyIssuer: resolvedAppIssuer,
      appRefreshToken: resolvedAppRefresh
    };
    const json: string = JSON.stringify(payload);
    const enc: string | null = SecretVault.encryptString(json, VAULT_AAD_AUTH_BACKUP);
    if (enc !== null) {
      PrefsStore.writeTextAtomic(PrefsStore.authBackupPath, enc);
      return;
    }
    if (!isVaultCiphertext(existingRaw)) {
      PrefsStore.writeTextAtomic(PrefsStore.authBackupPath, json);
    }
  }

  private static parseCookiesJsonInto(raw: string, map: Map<string, string>): void {
    if (raw.trim() === '') {
      return;
    }
    try {
      const obj = JSON.parse(raw) as Record<string, string>;
      if (obj === null || typeof obj !== 'object') {
        return;
      }
      const keys: string[] = Object.keys(obj);
      for (let i = 0; i < keys.length; i++) {
        const k: string = keys[i];
        const v: string = obj[k];
        if (typeof v === 'string' && v !== '') {
          map.set(k, k === 'SESSDATA' ? v.replace(/,/g, '%2C') : v);
        }
      }
    } catch (_e) {
    }
  }

  private static parseCookieHeaderInto(raw: string, map: Map<string, string>): void {
    const parts: string[] = raw.split(';');
    for (let i = 0; i < parts.length; i++) {
      const p: string = parts[i].trim();
      const eq: number = p.indexOf('=');
      if (eq > 0) {
        const k: string = p.substring(0, eq).trim();
        const v: string = p.substring(eq + 1).trim();
        if (k !== '' && v !== '') {
          map.set(k, k === 'SESSDATA' ? v.replace(/,/g, '%2C') : v);
        }
      }
    }
  }

  private static getStr(key: string, fallback: string): string {
    if (PrefsStore.pref === null) {
      return fallback;
    }
    try {
      const v = PrefsStore.pref.getSync(key, fallback);
      return typeof v === 'string' ? v : fallback;
    } catch (_e) {
      return fallback;
    }
  }

  private static clearBgPrefFlushTimer(): void {
    if (PrefsStore.bgPrefFlushTimer >= 0) {
      clearTimeout(PrefsStore.bgPrefFlushTimer);
      PrefsStore.bgPrefFlushTimer = -1;
    }
  }

  private static writeDirtyBackgroundBuffersToPref(): boolean {
    if (PrefsStore.pref === null) {
      return false;
    }
    let wrote: boolean = false;
    if (PrefsStore.progressDirty && PrefsStore.cachedProgressMap !== null) {
      PrefsStore.progressDirty = false;
      try {
        PrefsStore.pref.putSync('watch_progress', JSON.stringify(PrefsStore.cachedProgressMap));
        wrote = true;
      } catch (_pe) {
      }
    }
    if (PrefsStore.localHistoryDirty && PrefsStore.cachedLocalHistory !== null) {
      PrefsStore.localHistoryDirty = false;
      try {
        PrefsStore.pref.putSync('local_history', JSON.stringify(PrefsStore.cachedLocalHistory));
        wrote = true;
      } catch (_he) {
      }
    }
    if (PrefsStore.recentSeenDirty && PrefsStore.recentSeenLoaded) {
      if (PrefsStore.writeRecentSeenToPrefOnly()) {
        wrote = true;
      }
    }
    if (PrefsStore.audioQueueSnapDirty) {
      PrefsStore.audioQueueSnapDirty = false;
      try {
        PrefsStore.pref.putSync('listen_queue_snap_v1', PrefsStore.pendingAudioQueueSnapPayload);
        wrote = true;
      } catch (_ae) {
      }
    }
    if (PrefsStore.homeSnapDirty && PrefsStore.cachedHomeSnap !== null) {
      PrefsStore.homeSnapDirty = false;
      const writeCtx: boolean = PrefsStore.homeSnapWriteCtx;
      PrefsStore.homeSnapWriteCtx = false;
      try {
        PrefsStore.pref.putSync('home_rcmd_snap', JSON.stringify(PrefsStore.cachedHomeSnap));
        if (PrefsStore.cachedHomeSnap.length === 0 || writeCtx) {
          PrefsStore.pref.putSync('home_rcmd_snap_ctx', PrefsStore.cachedHomeSnapCtx);
        }
        wrote = true;
      } catch (_hs) {
      }
    }
    return wrote;
  }

  /**
   * 合并非关键高频后台持久化（观看进度、本地观看历史、近期曝光/已看去重表、听视频队列快照）为单次批写 + 单次异步 `pref.flush()`，
   * 避免连续切换视频、连按返回或滚屏期触发整文件 `balabala_cfg` XML 重写阻塞磁盘 I/O 与 UI 掉帧。
   */
  private static scheduleCoalescedBgFlush(delayMs: number = 1400): void {
    if (PrefsStore.pref === null) {
      return;
    }
    PrefsStore.clearBgPrefFlushTimer();
    PrefsStore.bgPrefFlushTimer = setTimeout(() => {
      PrefsStore.bgPrefFlushTimer = -1;
      if (shouldDeferPrefsFlushForBusyUi(PrefsStore.isUiBusyForBgFlush(), PrefsStore.bgFlushDeferCount)) {
        PrefsStore.bgFlushDeferCount += 1;
        PrefsStore.scheduleCoalescedBgFlush(PREFS_FLUSH_BUSY_DEFER_MS);
        return;
      }
      PrefsStore.bgFlushDeferCount = 0;
      if (PrefsStore.writeDirtyBackgroundBuffersToPref() && PrefsStore.pref !== null) {
        try {
          void PrefsStore.pref.flush();
        } catch (_fe) {
        }
      }
    }, delayMs);
  }

  /** 退后台、窗口隐藏或进程销毁前将全部挂起的进度/本地历史/去重脏数据一次同步落盘，确保零丢失。 */
  static flushPendingBackgroundDataImmediate(): void {
    if (PrefsStore.progressFlushTimer >= 0) {
      clearTimeout(PrefsStore.progressFlushTimer);
      PrefsStore.progressFlushTimer = -1;
    }
    if (PrefsStore.localHistoryFlushTimer >= 0) {
      clearTimeout(PrefsStore.localHistoryFlushTimer);
      PrefsStore.localHistoryFlushTimer = -1;
    }
    if (PrefsStore.recentSeenFlushTimer >= 0) {
      clearTimeout(PrefsStore.recentSeenFlushTimer);
      PrefsStore.recentSeenFlushTimer = -1;
    }
    PrefsStore.clearBgPrefFlushTimer();
    PrefsStore.bgFlushDeferCount = 0;
    if (PrefsStore.writeDirtyBackgroundBuffersToPref()) {
      PrefsStore.flushPrefSync();
    }
  }

  private static flushPrefSync(): void {
    if (PrefsStore.pref === null) {
      return;
    }
    try {
      PrefsStore.pref.flushSync();
    } catch (_fs) {
      try {
        void PrefsStore.pref.flush();
      } catch (_fa) {
      }
    }
  }

  private static putStr(key: string, val: string): void {
    if (PrefsStore.pref === null) {
      return;
    }
    try {
      PrefsStore.pref.putSync(key, val);
      void PrefsStore.pref.flush();
    } catch (_e) {
    }
  }

  private static getBool(key: string, fallback: boolean): boolean {
    if (PrefsStore.pref === null) {
      return fallback;
    }
    try {
      const v = PrefsStore.pref.getSync(key, fallback);
      return typeof v === 'boolean' ? v : fallback;
    } catch (_e) {
      return fallback;
    }
  }

  private static putBool(key: string, val: boolean): void {
    if (PrefsStore.pref === null) {
      return;
    }
    try {
      PrefsStore.pref.putSync(key, val);
      void PrefsStore.pref.flush();
    } catch (_e) {
    }
  }

  private static getNum(key: string, fallback: number): number {
    if (PrefsStore.pref === null) {
      return fallback;
    }
    try {
      const v = PrefsStore.pref.getSync(key, fallback);
      if (typeof v === 'number' && Number.isFinite(v)) {
        return v;
      }
      return fallback;
    } catch (_e) {
      return fallback;
    }
  }

  private static putNum(key: string, val: number): void {
    if (PrefsStore.pref === null) {
      return;
    }
    try {
      PrefsStore.pref.putSync(key, val);
      void PrefsStore.pref.flush();
    } catch (_e) {
    }
  }

  private static loadSettingsFromDisk(rawJsonOverride?: string): AppSettings {
    const def: AppSettings = defaultAppSettings();
    const isOverride: boolean = rawJsonOverride !== undefined;
    const rawJson: string = isOverride ? (rawJsonOverride as string) : PrefsStore.getStr(SETTINGS_JSON_KEY, '');
    if (rawJson !== '') {
      try {
        const parsed = JSON.parse(rawJson) as Record<string, Object>;
        const out: AppSettings = defaultAppSettings();
        const mergeStr = (k: string, fb: string): string => {
          const v = parsed[k];
          return typeof v === 'string' ? v : fb;
        };
        const mergeBool = (k: string, fb: boolean): boolean => {
          const v = parsed[k];
          return typeof v === 'boolean' ? v : fb;
        };
        const mergeNum = (k: string, fb: number): number => {
          const v = parsed[k];
          return typeof v === 'number' && Number.isFinite(v) ? v : fb;
        };

        out.themeMode = mergeStr('themeMode', def.themeMode);
        out.pureBlackDark = mergeBool('pureBlackDark', def.pureBlackDark);
        out.accentId = mergeStr('accentId', def.accentId);
        out.fontScale = normalizeFontScale(mergeNum('fontScale', def.fontScale));
        out.uiScale = normalizeUiScale(mergeNum('uiScale', def.uiScale));
        out.pcUiScale = normalizePcUiScale(mergeNum('pcUiScale', def.pcUiScale));
        out.pcImmersiveTitleBar = mergeBool('pcImmersiveTitleBar', def.pcImmersiveTitleBar);
        out.materialQuality = mergeStr('materialQuality', def.materialQuality);
        out.hdsOn = out.materialQuality !== 'smooth' && mergeBool('hdsOn', def.hdsOn);
        out.dockGlassStrength = normalizeDockGlassStrength(mergeNum('dockGlassStrength', def.dockGlassStrength));
        out.glassDockOn = mergeBool('glassDockOn', def.glassDockOn);
        out.glassTopBarOn = mergeBool('glassTopBarOn', def.glassTopBarOn);
        out.commentTouchLight = mergeBool('commentTouchLight', def.commentTouchLight);
        out.glassCommentOn = mergeBool('glassCommentOn', def.glassCommentOn);
        out.glassSheetOn = mergeBool('glassSheetOn', def.glassSheetOn);
        out.glassStoryRailOn = mergeBool('glassStoryRailOn', def.glassStoryRailOn);
        out.reduceMotion = mergeBool('reduceMotion', def.reduceMotion);
        out.motionMode = out.reduceMotion ? MOTION_CLASSIC : mergeStr('motionMode', def.motionMode);
        out.reduceMotion = out.motionMode === MOTION_CLASSIC;
        out.animationSpeed = Motion.normalizeAnimSpeed(mergeStr('animationSpeed', def.animationSpeed));
        out.longTakeTransitionOn = mergeBool('longTakeTransitionOn', def.longTakeTransitionOn);
        out.storyCardHeroTransition = mergeBool('storyCardHeroTransition', def.storyCardHeroTransition);
        const storyCardHeroMig: StoryCardHeroMigrationResult = resolveStoryCardHeroMigration(
          out.storyCardHeroTransition,
          isOverride,
          PrefsStore.getBool(STORY_CARD_HERO_MIGRATION_KEY, false)
        );
        out.storyCardHeroTransition = storyCardHeroMig.nextValue;
        const needPersistStoryCardHeroOff: boolean = storyCardHeroMig.needPersist;
        out.itemEnterAnim = Motion.normalizeItemEnterAnim(mergeStr('itemEnterAnim', def.itemEnterAnim));
        out.homeLayout = mergeStr('homeLayout', def.homeLayout);
        out.homeColumns = out.homeLayout === 'grid3' ? 3 : (out.homeLayout === 'grid2' ? 2 : 1);
        const rawTopBarW: string = mergeStr('topBarWidth', def.topBarWidth);
        out.topBarWidth = (rawTopBarW === 'fill' || rawTopBarW === 'standard' || rawTopBarW === 'compact' || rawTopBarW === 'mini')
          ? rawTopBarW
          : def.topBarWidth;
        out.topBarAutoHide = mergeBool('topBarAutoHide', def.topBarAutoHide);
        out.dockWidth = normalizeDockWidth(mergeStr('dockWidth', def.dockWidth));
        out.dockLayout = mergeStr('dockLayout', def.dockLayout);
        const rawDockAlwaysShow: Object | undefined = parsed['dockAlwaysShow'];
        const rawDockAutoHide: Object | undefined = parsed['dockAutoHide'];
        const savedDockAlwaysShow: boolean | undefined = typeof rawDockAlwaysShow === 'boolean'
          ? (rawDockAlwaysShow === true)
          : undefined;
        const savedDockAutoHide: boolean | undefined = typeof rawDockAutoHide === 'boolean'
          ? (rawDockAutoHide === true)
          : undefined;
        out.dockAlwaysShow = resolveDockAlwaysShowFromPrefs(savedDockAlwaysShow, savedDockAutoHide);
        out.dockAutoHide = resolveDockAutoHideFromAlwaysShow(out.dockAlwaysShow);
        out.dockActiveBg = mergeBool('dockActiveBg', def.dockActiveBg);
        out.dockBottomOffsetVp = normalizeDockBottomOffset(mergeNum('dockBottomOffsetVp', def.dockBottomOffsetVp));
        out.dockFollowSystemScale = mergeBool('dockFollowSystemScale', def.dockFollowSystemScale);
        out.dockFollowSystemHeight = mergeBool('dockFollowSystemHeight', def.dockFollowSystemHeight);
        out.dockDynamicBadgeMode = normalizeDockDynamicBadgeMode(
          mergeStr('dockDynamicBadgeMode', def.dockDynamicBadgeMode)
        );
        out.tabletNavMode = normalizeTabletNavMode(
          mergeStr('tabletNavMode', def.tabletNavMode)
        );
        out.defaultStartTab = Math.max(0, Math.min(3, Math.floor(mergeNum('defaultStartTab', def.defaultStartTab))));
        out.homeTabs = normalizeHomeTabs(parsed['homeTabs']);
        out.homeZonePinned = normalizeHomeZonePinned(parsed['homeZonePinned']);
        out.liveAreaOrder = normalizeLiveAreaOrder(parsed['liveAreaOrder']);
        out.defaultHomeTab = resolveEffectiveHomeTab(mergeStr('defaultHomeTab', def.defaultHomeTab), out.homeTabs);
        out.upSpaceDefaultTab = mergeStr('upSpaceDefaultTab', def.upSpaceDefaultTab);
        out.backExitDirect = mergeBool('backExitDirect', def.backExitDirect);
        out.homeSwipeMode = mergeStr('homeSwipeMode', def.homeSwipeMode);
        out.keepOldRcmdOnRefresh = mergeBool('keepOldRcmdOnRefresh', def.keepOldRcmdOnRefresh);
        out.homeRefreshRows = normalizeHomeRefreshRows(mergeNum('homeRefreshRows', def.homeRefreshRows));
        out.homeRefreshDivider = mergeBool('homeRefreshDivider', def.homeRefreshDivider);
        out.homeCoverAspectRatio = normalizeHomeCoverAspectRatio(mergeStr('homeCoverAspectRatio', def.homeCoverAspectRatio));
        out.homeCoverMarginEnabled = mergeBool('homeCoverMarginEnabled', def.homeCoverMarginEnabled);
        out.homeCoverMarginVp = normalizeHomeCoverMarginVp(mergeNum('homeCoverMarginVp', def.homeCoverMarginVp));
        out.tapCurrentTabRefresh = mergeBool('tapCurrentTabRefresh', def.tapCurrentTabRefresh);
        out.darkCoverDim = mergeBool('darkCoverDim', def.darkCoverDim);
        out.topBarGlassMask = mergeBool('topBarGlassMask', def.topBarGlassMask);
        out.topBarGlassMaskMigratedV2 = mergeBool('topBarGlassMaskMigratedV2', false);
        if (!out.topBarGlassMaskMigratedV2) {
          out.topBarGlassMask = false;
          out.topBarGlassMaskMigratedV2 = true;
        }
        const rawMaskStyle: Object | undefined = parsed['topBarMaskStyle'];
        if (typeof rawMaskStyle === 'string' && isValidTopBarMaskStyle(rawMaskStyle)) {
          out.topBarMaskStyle = normalizeTopBarMaskStyle(rawMaskStyle);
          out.topBarGlassMask = out.topBarMaskStyle !== 'none';
          out.topBarGlassMaskMigratedV2 = true;
        } else {
          out.topBarMaskStyle = out.topBarGlassMask ? 'feathered' : TOP_BAR_MASK_DEFAULT;
          out.topBarGlassMask = out.topBarMaskStyle !== 'none';
        }
        const rawBottomMask: Object | undefined = parsed['bottomBarMaskStyle'];
        if (typeof rawBottomMask === 'string' && isValidBottomBarMaskStyle(rawBottomMask)) {
          out.bottomBarMaskStyle = normalizeBottomBarMaskStyle(rawBottomMask);
        } else {
          out.bottomBarMaskStyle = def.bottomBarMaskStyle;
        }
        out.upSpaceImmersive = mergeBool('upSpaceImmersive', def.upSpaceImmersive);
        out.playerPanelImmersive = mergeBool('playerPanelImmersive', def.playerPanelImmersive);
        out.playerControlsImmersive = mergeBool('playerControlsImmersive', def.playerControlsImmersive);
        out.floatingGlassInvertMode = normalizeFloatingGlassInvertMode(
          mergeStr('floatingGlassInvertMode', def.floatingGlassInvertMode)
        );
        out.playerGlassTier = normalizePlayerGlassTier(mergeStr('playerGlassTier', def.playerGlassTier));
        out.danmakuComposeImmersive = mergeBool('danmakuComposeImmersive', def.danmakuComposeImmersive);
        out.commentSendImmersive = normalizeCommentSendImmersive(mergeBool('commentSendImmersive', def.commentSendImmersive));
        out.haptics = mergeBool('haptics', def.haptics);
        out.likeHaptics = mergeBool('likeHaptics', def.likeHaptics);
        out.tripleHoldHaptics = mergeBool('tripleHoldHaptics', def.tripleHoldHaptics);
        out.brightnessHaptics = mergeBool('brightnessHaptics', def.brightnessHaptics);
        out.seekHaptics = mergeBool('seekHaptics', def.seekHaptics);
        out.appIcon = mergeStr('appIcon', def.appIcon);
        out.launchSplashIconMode = normalizeLaunchSplashIconMode(
          mergeStr('launchSplashIconMode', def.launchSplashIconMode)
        );
        out.launchSplashCoverChoreo = normalizeLaunchSplashCoverChoreo(
          mergeBool('launchSplashCoverChoreo', def.launchSplashCoverChoreo)
        );
        out.homeBgMode = normalizeHomeBgMode(mergeStr('homeBgMode', def.homeBgMode));
        out.homeBgLocalPath = normalizeHomeBgRelativePath(mergeStr('homeBgLocalPath', def.homeBgLocalPath));
        out.homeBgRandomPath = normalizeHomeBgRelativePath(mergeStr('homeBgRandomPath', def.homeBgRandomPath));
        out.homeBgColor = normalizeHomeBgColor(mergeStr('homeBgColor', def.homeBgColor));
        out.homeBgOpacity = normalizeHomeBgOpacity(mergeNum('homeBgOpacity', def.homeBgOpacity));
        out.homeBgDim = normalizeHomeBgDim(mergeNum('homeBgDim', def.homeBgDim));
        out.homeBgPosX = normalizeHomeBgPosX(mergeNum('homeBgPosX', def.homeBgPosX));
        out.homeBgPosY = normalizeHomeBgPosY(mergeNum('homeBgPosY', def.homeBgPosY));

        out.bgPlay = mergeBool('bgPlay', def.bgPlay);
        out.liveBgPlay = mergeBool('liveBgPlay', out.bgPlay);
        out.autoResumeOnForeground = mergeBool('autoResumeOnForeground', def.autoResumeOnForeground);
        out.autoPlayOnEnter = mergeBool('autoPlayOnEnter', def.autoPlayOnEnter);
        out.liveAutoPlayOnEnter = mergeBool('liveAutoPlayOnEnter', out.autoPlayOnEnter);
        out.autoPlayWifiOnly = mergeBool('autoPlayWifiOnly', def.autoPlayWifiOnly);
        out.storyAutoVertical = mergeBool('storyAutoVertical', def.storyAutoVertical);
        out.storyAutoAllVideos = mergeBool('storyAutoAllVideos', def.storyAutoAllVideos);
        out.cellularWarn = mergeBool('cellularWarn', def.cellularWarn);
        out.dataSaverReadMode = mergeBool('dataSaverReadMode', def.dataSaverReadMode);
        out.defaultVideoTab = mergeStr('defaultVideoTab', def.defaultVideoTab);
        const rawTabs = parsed['infoPanelTabs'];
        if (Array.isArray(rawTabs)) {
          const cleanTabs: string[] = [];
          for (let i = 0; i < rawTabs.length; i++) {
            const t: string = String(rawTabs[i] ?? '');
            if ((t === 'comments' || t === 'related' || t === 'ai') && cleanTabs.indexOf(t) < 0) {
              cleanTabs.push(t);
            }
          }
          out.infoPanelTabs = cleanTabs;
        }
        out.autoRotatePlayer = mergeBool('autoRotatePlayer', def.autoRotatePlayer);
        out.autoRotatePlayerMigratedV2 = mergeBool('autoRotatePlayerMigratedV2', false);
        if (!out.autoRotatePlayerMigratedV2) {
          if (!out.autoRotatePlayer) {
            out.autoRotatePlayer = true;
          }
          out.autoRotatePlayerMigratedV2 = true;
        }
        out.autoRotateIgnoreSysLock = mergeBool('autoRotateIgnoreSysLock', def.autoRotateIgnoreSysLock);
        out.fullscreenAutoRotate = mergeBool('fullscreenAutoRotate', def.fullscreenAutoRotate);
        out.autoRotateLargeScreenFullscreen = mergeBool(
          'autoRotateLargeScreenFullscreen',
          def.autoRotateLargeScreenFullscreen
        );
        out.lockNonPlayerPortrait = normalizeLockNonPlayerPortrait(
          mergeBool('lockNonPlayerPortrait', def.lockNonPlayerPortrait)
        );
        out.playerBottomDualColumn = mergeBool('playerBottomDualColumn', def.playerBottomDualColumn);
        const rawPanelLayoutMode: Object | undefined = parsed['playerPanelLayoutMode'];
        out.playerPanelLayoutMode = normalizePlayerPanelLayoutMode(
          typeof rawPanelLayoutMode === 'string' ? rawPanelLayoutMode : undefined,
          out.playerBottomDualColumn
        );
        out.playerBottomDualColumn = playerPanelLayoutModeToLegacyBool(out.playerPanelLayoutMode);
        out.playerWideSplitRatio = normalizeWideSplitRatio(mergeNum('playerWideSplitRatio', def.playerWideSplitRatio));
        out.playerSplitDragResizeOn = mergeBool('playerSplitDragResizeOn', def.playerSplitDragResizeOn);
        out.playerDualSplitRatio = normalizeDualSplitRatio(mergeNum('playerDualSplitRatio', def.playerDualSplitRatio));
        out.portraitVideoPullExpand = mergeBool('portraitVideoPullExpand', def.portraitVideoPullExpand);
        out.portraitVideoDefaultExpand = mergeBool('portraitVideoDefaultExpand', def.portraitVideoDefaultExpand);
        out.playerCommentSwipeCollapse = mergeBool('playerCommentSwipeCollapse', def.playerCommentSwipeCollapse);
        out.playerCommentSwipeFreeDock = normalizeCommentSwipeFreeDock(
          mergeBool('playerCommentSwipeFreeDock', def.playerCommentSwipeFreeDock)
        );
        out.playerHideStatusBar = mergeBool('playerHideStatusBar', def.playerHideStatusBar);
        out.autoRotateReturnComments = mergeBool('autoRotateReturnComments', def.autoRotateReturnComments);
        out.autoSystemPipOnBackground = mergeBool('autoSystemPipOnBackground', def.autoSystemPipOnBackground);
        out.autoFullscreenOnEnter = mergeBool('autoFullscreenOnEnter', def.autoFullscreenOnEnter);
        out.largeScreenDirectFullscreen = mergeBool('largeScreenDirectFullscreen', def.largeScreenDirectFullscreen);
        out.fullscreenOrientation = mergeStr('fullscreenOrientation', def.fullscreenOrientation);
        out.verticalLandscapeFsBtn = mergeBool('verticalLandscapeFsBtn', def.verticalLandscapeFsBtn);
        out.playerFsOrientSwitchBtn = mergeBool('playerFsOrientSwitchBtn', def.playerFsOrientSwitchBtn);
        out.landscapeFsSwipeDownPortrait = mergeBool('landscapeFsSwipeDownPortrait', def.landscapeFsSwipeDownPortrait);
        out.playerSwipeDownStory = mergeBool('playerSwipeDownStory', def.playerSwipeDownStory);
        out.playerLandscapeStoryBtn = mergeBool('playerLandscapeStoryBtn', def.playerLandscapeStoryBtn);
        out.exitFullscreenOnComplete = mergeBool('exitFullscreenOnComplete', def.exitFullscreenOnComplete);
        out.defaultExpandDesc = mergeBool('defaultExpandDesc', def.defaultExpandDesc);
        out.playerSeasonShowPreview = mergeBool('playerSeasonShowPreview', def.playerSeasonShowPreview);
        out.playerInfoBoxStyle = normalizePlayerInfoBoxStyle(mergeStr('playerInfoBoxStyle', def.playerInfoBoxStyle));
        out.playerPanelTopRounded = normalizePlayerPanelTopRounded(
          mergeBool('playerPanelTopRounded', def.playerPanelTopRounded)
        );
        out.showVideoBgmEntry = mergeBool('showVideoBgmEntry', def.showVideoBgmEntry);
        out.playerIntroWrapChips = mergeBool('playerIntroWrapChips', def.playerIntroWrapChips);
        const introWrapMig: PlayerIntroWrapChipsMigrationResult = resolvePlayerIntroWrapChipsMigration(
          out.playerIntroWrapChips,
          isOverride,
          PrefsStore.getBool(PLAYER_INTRO_WRAP_CHIPS_MIGRATION_KEY, false)
        );
        out.playerIntroWrapChips = introWrapMig.nextValue;
        const needPersistIntroWrapChips: boolean = introWrapMig.needPersist;
        out.playerIntroCollapseChips = mergeBool('playerIntroCollapseChips', def.playerIntroCollapseChips);
        out.playerIntroCollapseChapters = mergeBool('playerIntroCollapseChapters', def.playerIntroCollapseChapters);
        out.showVideoTags = mergeBool('showVideoTags', def.showVideoTags);
        out.showRelatedVideos = mergeBool('showRelatedVideos', def.showRelatedVideos);
        out.keepScreenOn = mergeBool('keepScreenOn', def.keepScreenOn);
        out.playerToastHintsOn = normalizePlayerToastHintsOn(mergeBool('playerToastHintsOn', def.playerToastHintsOn));
        out.showControlsOnAutoPlay = normalizeShowControlsOnAutoPlay(
          mergeBool('showControlsOnAutoPlay', def.showControlsOnAutoPlay)
        );
        out.playerShowCover = normalizePlayerShowCover(
          mergeBool('playerShowCover', def.playerShowCover)
        );
        out.showFullscreenLockBtn = mergeBool('showFullscreenLockBtn', def.showFullscreenLockBtn);
        const rawFsClockMode: string = mergeStr('fullscreenClockMode', def.fullscreenClockMode);
        out.fullscreenClockMode = (rawFsClockMode === 'controls_only' || rawFsClockMode === 'always')
          ? rawFsClockMode
          : 'off';
        out.fullscreenClockShowTime = mergeBool('fullscreenClockShowTime', def.fullscreenClockShowTime);
        out.fullscreenClockShowBattery = mergeBool('fullscreenClockShowBattery', def.fullscreenClockShowBattery);
        out.fullscreenClockShowNetwork = mergeBool('fullscreenClockShowNetwork', def.fullscreenClockShowNetwork);
        if (!out.fullscreenClockShowTime && !out.fullscreenClockShowBattery && !out.fullscreenClockShowNetwork) {
          out.fullscreenClockShowTime = true;
        }
        out.showOnlineWatching = mergeBool('showOnlineWatching', def.showOnlineWatching);
        out.extendControlsDuration = mergeBool('extendControlsDuration', def.extendControlsDuration);
        out.defaultPlaybackSpeed = mergeNum('defaultPlaybackSpeed', def.defaultPlaybackSpeed);
        out.doubleTapSeekSec = Math.max(5, Math.min(60, Math.floor(mergeNum('doubleTapSeekSec', def.doubleTapSeekSec))));
        out.inAppPipEnabled = mergeBool('inAppPipEnabled', def.inAppPipEnabled);
        out.inAppPipShowSeekBtns = mergeBool('inAppPipShowSeekBtns', def.inAppPipShowSeekBtns);
        out.inAppPipShowEpisodeBtns = mergeBool('inAppPipShowEpisodeBtns', def.inAppPipShowEpisodeBtns);
        out.inAppPipShowTimeInfo = mergeBool('inAppPipShowTimeInfo', def.inAppPipShowTimeInfo);
        out.playerSubRoutePlayMode = normalizePlayerSubRoutePlayMode(
          mergeStr('playerSubRoutePlayMode', def.playerSubRoutePlayMode)
        );
        out.lockAspectRatio = mergeBool('lockAspectRatio', def.lockAspectRatio);
        const validAspect = (v: string, fb: string): string => {
          return (v === 'fit' || v === 'fill' || v === 'stretch' || v === '16:9' || v === '4:3' || v === '1:1') ? v : fb;
        };
        const legacyAspect: string = validAspect(mergeStr('savedAspectRatio', def.savedAspectRatio), def.savedAspectRatio);
        out.savedAspectRatio = legacyAspect;
        out.landscapeAspectRatio = validAspect(mergeStr('landscapeAspectRatio', legacyAspect), legacyAspect);
        out.portraitAspectRatio = validAspect(mergeStr('portraitAspectRatio', legacyAspect), legacyAspect);
        out.playerNonFsFillAdaptive = mergeBool('playerNonFsFillAdaptive', def.playerNonFsFillAdaptive);
        out.playerLandscapeFsFillKeepFit = mergeBool('playerLandscapeFsFillKeepFit', def.playerLandscapeFsFillKeepFit);
        out.autoPlayNext = mergeBool('autoPlayNext', def.autoPlayNext);
        out.portraitFsNoAutoNextRelated = mergeBool('portraitFsNoAutoNextRelated', def.portraitFsNoAutoNextRelated);
        out.pauseAutoNextOnComments = mergeBool('pauseAutoNextOnComments', def.pauseAutoNextOnComments);
        out.notInterestedAutoNext = mergeBool('notInterestedAutoNext', def.notInterestedAutoNext);
        out.autoPip = mergeBool('autoPip', def.autoPip);
        out.appContinueOn = mergeBool('appContinueOn', def.appContinueOn);
        out.carAutoLargeScreen = normalizeCarAutoLargeScreen(
          mergeBool('carAutoLargeScreen', def.carAutoLargeScreen)
        );

        out.wifiQuality = mergeNum('wifiQuality', def.wifiQuality);
        out.fullscreenQuality = mergeNum('fullscreenQuality', def.fullscreenQuality);
        out.hdrPlayEnabled = mergeBool('hdrPlayEnabled', def.hdrPlayEnabled);
        out.dolbyVisionMode = normalizeDolbyVisionMode(mergeStr('dolbyVisionMode', def.dolbyVisionMode));
        const rawSdrColor: string = mergeStr('sdrFullColorMode', def.sdrFullColorMode);
        out.sdrFullColorMode = normalizeSdrFullColorMode(rawSdrColor);
        out.sdrFullColorStory = mergeBool('sdrFullColorStory', def.sdrFullColorStory);
        out.sdrFullColorPip = mergeBool('sdrFullColorPip', def.sdrFullColorPip);
        out.defaultQuality = mergeNum('defaultQuality', out.wifiQuality);
        out.cellularQuality = mergeNum('cellularQuality', def.cellularQuality);
        out.storyQuality = mergeNum('storyQuality', def.storyQuality);
        out.storyQualityMigratedV2 = mergeBool('storyQualityMigratedV2', false);
        if (!out.storyQualityMigratedV2) {
          if (out.storyQuality === 32) {
            out.storyQuality = 0;
          }
          out.storyQualityMigratedV2 = true;
        }
        out.wifiAudioQuality = mergeNum('wifiAudioQuality', def.wifiAudioQuality);
        out.cellularAudioQuality = mergeNum('cellularAudioQuality', def.cellularAudioQuality);
        out.liveQuality = mergeNum('liveQuality', def.liveQuality);
        out.liveAudioBoostMode = normalizeLiveAudioBoostMode(mergeStr('liveAudioBoostMode', def.liveAudioBoostMode));
        const rawCodec: string = mergeStr('preferVideoCodec', def.preferVideoCodec);
        out.preferVideoCodec = (rawCodec === 'auto' || rawCodec === 'avc' || rawCodec === 'hevc' || rawCodec === 'av1')
          ? rawCodec
          : def.preferVideoCodec;
        out.videoCodecAutoMigratedV2 = mergeBool('videoCodecAutoMigratedV2', false);
        if (!out.videoCodecAutoMigratedV2) {
          if (out.preferVideoCodec === 'avc') {
            out.preferVideoCodec = 'auto';
          }
          out.videoCodecAutoMigratedV2 = true;
        }
        out.bufferDurationSec = Math.max(2, Math.min(20, Math.floor(mergeNum('bufferDurationSec', def.bufferDurationSec))));
        out.smartFastStart = mergeBool('smartFastStart', def.smartFastStart);
        out.guest1080p = mergeBool('guest1080p', def.guest1080p);
        out.autoDowngradeStutter = mergeBool('autoDowngradeStutter', def.autoDowngradeStutter);
        out.smoothPriority = mergeStr('smoothPriority', def.smoothPriority);
        out.playerEngine = mergeStr('playerEngine', def.playerEngine);
        out.cdnNode = mergeStr('cdnNode', def.cdnNode);
        out.customCdnHost = mergeStr('customCdnHost', def.customCdnHost);
        out.audioIgnoreCdn = mergeBool('audioIgnoreCdn', def.audioIgnoreCdn);
        out.biliDirectTraffic = mergeBool('biliDirectTraffic', def.biliDirectTraffic);
        out.btrEnabled = mergeBool('btrEnabled', def.btrEnabled);
        const rawBtrThreads: number = Math.floor(mergeNum('btrThreads', def.btrThreads));
        out.btrThreads = rawBtrThreads === 0 ? 0 : Math.max(2, Math.min(8, rawBtrThreads));
        const rawBtrChunk: number = Math.floor(mergeNum('btrChunkSizeKb', def.btrChunkSizeKb));
        out.btrChunkSizeKb = rawBtrChunk <= 512 ? 512 : (rawBtrChunk >= 2048 ? 2048 : 1024);
        out.btrMultiCdn = mergeBool('btrMultiCdn', def.btrMultiCdn);
        out.speedResetPerVideo = mergeBool('speedResetPerVideo', def.speedResetPerVideo);
        out.fullscreenRightLock = mergeBool('fullscreenRightLock', def.fullscreenRightLock);
        out.longPressSlideUpLock = mergeBool('longPressSlideUpLock', def.longPressSlideUpLock);
        out.speedLockPillAutoHide = mergeBool('speedLockPillAutoHide', def.speedLockPillAutoHide);
        const rawSpeedHint: string = mergeStr('speedLockHintMode', '');
        if (rawSpeedHint === 'pill_keep' || rawSpeedHint === 'pill_auto_hide' || rawSpeedHint === 'toast_only') {
          out.speedLockHintMode = rawSpeedHint;
        } else {
          out.speedLockHintMode = out.speedLockPillAutoHide ? 'pill_auto_hide' : 'pill_keep';
        }
        out.speedLockPillAutoHide = out.speedLockHintMode === 'pill_auto_hide';
        const rawSpeedUnlock: string = mergeStr('speedLockUnlockMode', def.speedLockUnlockMode);
        out.speedLockUnlockMode = (rawSpeedUnlock === 'slide_up' || rawSpeedUnlock === 'slide_down')
          ? rawSpeedUnlock
          : 'long_press';
        out.sponsorSeekAutoSkip = mergeBool('sponsorSeekAutoSkip', def.sponsorSeekAutoSkip);

        out.gesturePreset = mergeStr('gesturePreset', def.gesturePreset);
        out.doubleTapAction = mergeStr('doubleTapAction', def.doubleTapAction);
        out.doubleTapSilentPause = mergeBool('doubleTapSilentPause', def.doubleTapSilentPause);
        out.doubleTapStackSeek = mergeBool('doubleTapStackSeek', def.doubleTapStackSeek);
        out.slideSeekOn = mergeBool('slideSeekOn', def.slideSeekOn);
        out.slideSeekRange = mergeStr('slideSeekRange', def.slideSeekRange);
        out.slideSeekStepSec = normalizeSlideSeekStepSec(mergeNum('slideSeekStepSec', def.slideSeekStepSec));
        out.seekPreviewStyle = normalizeSeekPreviewStyle(mergeStr('seekPreviewStyle', def.seekPreviewStyle));
        out.slideSeekCancelUp = mergeBool('slideSeekCancelUp', def.slideSeekCancelUp);
        out.verticalGestureMode = mergeStr('verticalGestureMode', def.verticalGestureMode);
        out.leftSlideBrightness = mergeBool('leftSlideBrightness', def.leftSlideBrightness);
        out.rightSlideVolume = mergeBool('rightSlideVolume', def.rightSlideVolume);
        out.volumeSlideSensitivity = normalizeVolumeSlideSensitivity(
          mergeStr('volumeSlideSensitivity', def.volumeSlideSensitivity)
        );
        out.centerSwipeFullscreen = mergeStr('centerSwipeFullscreen', def.centerSwipeFullscreen);
        out.swipeFullscreenOnRelease = mergeBool('swipeFullscreenOnRelease', def.swipeFullscreenOnRelease);
        out.centerPlayBtn = mergeBool('centerPlayBtn', def.centerPlayBtn);
        out.centerPlayBtnMinimal = mergeBool('centerPlayBtnMinimal', def.centerPlayBtnMinimal);
        out.hiddenBottomProgress = mergeBool('hiddenBottomProgress', def.hiddenBottomProgress);
        out.hidePlayerProgressBar = mergeBool('hidePlayerProgressBar', def.hidePlayerProgressBar);
        const rawPortraitFsProgPos: string = mergeStr('portraitFsProgressPos', def.portraitFsProgressPos);
        out.portraitFsProgressPos = rawPortraitFsProgPos === 'safe' ? 'safe' : 'bottom';
        const rawCtrlBarStyle: string = mergeStr('playerControlBarStyle', def.playerControlBarStyle);
        out.playerControlBarStyle = rawCtrlBarStyle === 'classic' ? 'classic' : 'clean';
        out.playerLayout = normalizePlayerControlLayout(parsed['playerLayout']);
        out.playerActionBar = normalizePlayerActionBarConfig(parsed['playerActionBar']);
        const rawSubBtnMode: string = mergeStr('playerSubtitleBtnMode', def.playerSubtitleBtnMode);
        out.playerSubtitleBtnMode = (rawSubBtnMode === 'fullscreen' || rawSubBtnMode === 'has_sub' || rawSubBtnMode === 'off')
          ? rawSubBtnMode
          : 'all';
        let needPersistSubtitleBtnAll: boolean = false;
        if (!isOverride && !PrefsStore.getBool('migrated_subtitle_btn_all_v1', false)) {
          if (out.playerSubtitleBtnMode === 'fullscreen') {
            out.playerSubtitleBtnMode = 'all';
          }
          needPersistSubtitleBtnAll = true;
        }
        const rawSubBtnTapMode: string = mergeStr('playerSubtitleBtnTapMode', def.playerSubtitleBtnTapMode);
        out.playerSubtitleBtnTapMode = rawSubBtnTapMode === 'menu' ? 'menu' : 'toggle';
        out.playerQuickAudioBtn = mergeBool('playerQuickAudioBtn', def.playerQuickAudioBtn);
        out.playerAudioQuickTarget = normalizePlayerAudioQuickTarget(
          mergeStr('playerAudioQuickTarget', def.playerAudioQuickTarget)
        );
        out.rememberAudioOnlyMode = mergeBool('rememberAudioOnlyMode', def.rememberAudioOnlyMode);
        out.autoBgListenOnLeave = mergeBool('autoBgListenOnLeave', def.autoBgListenOnLeave);
        out.liveAutoBgListenOnLeave = mergeBool('liveAutoBgListenOnLeave', def.liveAutoBgListenOnLeave);
        out.longPressBoostOn = mergeBool('longPressBoostOn', def.longPressBoostOn);
        out.longPressSpeed = mergeNum('longPressSpeed', def.longPressSpeed);
        out.longPressDelayMs = mergeNum('longPressDelayMs', def.longPressDelayMs);
        out.longPressSlideSpeed = mergeBool('longPressSlideSpeed', def.longPressSlideSpeed);
        out.longPressHideControls = normalizeLongPressHideControls(
          mergeBool('longPressHideControls', def.longPressHideControls)
        );
        out.longPressHudScalePct = normalizeLongPressHudScalePct(mergeNum('longPressHudScalePct', def.longPressHudScalePct));
        out.longPressHudShowSpeeds = mergeBool('longPressHudShowSpeeds', def.longPressHudShowSpeeds);
        out.longPressHudShowHint = mergeBool('longPressHudShowHint', def.longPressHudShowHint);
        out.longPressHudAutoHideMode = normalizeLongPressHudAutoHideMode(mergeStr('longPressHudAutoHideMode', def.longPressHudAutoHideMode));
        out.longPressHudAutoHideMs = normalizeLongPressHudAutoHideMs(mergeNum('longPressHudAutoHideMs', def.longPressHudAutoHideMs));
        out.pinchZoomOn = mergeBool('pinchZoomOn', def.pinchZoomOn);
        out.pinchZoomMode = mergeStr('pinchZoomMode', def.pinchZoomMode);
        out.pinchFullscreenMode = normalizePinchFullscreenMode(
          mergeStr('pinchFullscreenMode', def.pinchFullscreenMode)
        );
        out.smartGripOn = mergeBool('smartGripOn', def.smartGripOn);
        out.smartGripInvertVert = mergeBool('smartGripInvertVert', def.smartGripInvertVert);

        out.sponsorBlockOn = mergeBool('sponsorBlockOn', def.sponsorBlockOn);
        out.sponsorAutoSkip = mergeBool('sponsorAutoSkip', def.sponsorAutoSkip);
        out.sponsorShowBarSegments = mergeBool('sponsorShowBarSegments', def.sponsorShowBarSegments);
        out.sponsorSkipFadeOn = mergeBool('sponsorSkipFadeOn', def.sponsorSkipFadeOn);
        out.sponsorBlockServer = migrateLegacySponsorServer(mergeStr('sponsorBlockServer', def.sponsorBlockServer));
        out.sponsorUserId = mergeStr('sponsorUserId', def.sponsorUserId).trim();
        const rawSb = parsed['sponsorActions'];
        if (rawSb !== undefined && rawSb !== null && typeof rawSb === 'object') {
          const sbObj = rawSb as Record<string, string>;
          const mergedSb: Record<string, string> = defaultSponsorActions();
          const ks: string[] = Object.keys(sbObj);
          for (let i = 0; i < ks.length; i++) {
            if (typeof sbObj[ks[i]] === 'string') {
              mergedSb[ks[i]] = sbObj[ks[i]];
            }
          }
          out.sponsorActions = mergedSb;
        }

        out.useAppRcmd = mergeBool('useAppRcmd', def.useAppRcmd);
        const rawRcmdMode: string = mergeStr('rcmdSourceMode', '');
        if (rawRcmdMode === 'web' || rawRcmdMode === 'app' || rawRcmdMode === 'merge') {
          out.rcmdSourceMode = rawRcmdMode;
        } else {
          out.rcmdSourceMode = out.useAppRcmd ? 'app' : 'web';
        }
        out.useAppRcmd = out.rcmdSourceMode === 'app';
        out.showRcmdReason = mergeBool('showRcmdReason', def.showRcmdReason);
        out.showCoverViewCount = mergeBool('showCoverViewCount', def.showCoverViewCount);
        out.showCoverPubTime = mergeBool('showCoverPubTime', def.showCoverPubTime);
        out.showAiContentLabel = mergeBool('showAiContentLabel', def.showAiContentLabel);
        out.rcmdUseSearchHistory = mergeBool('rcmdUseSearchHistory', def.rcmdUseSearchHistory);
        out.enterAutoRefresh = mergeBool('enterAutoRefresh', def.enterAutoRefresh);
        out.immersiveCoverOn = mergeBool('immersiveCoverOn', def.immersiveCoverOn);
        out.immersiveCoverAutoPlay = mergeBool('immersiveCoverAutoPlay', def.immersiveCoverAutoPlay);
        out.immersiveCoverInterestRandom = mergeBool('immersiveCoverInterestRandom', def.immersiveCoverInterestRandom);
        out.storyEntryOn = mergeBool('storyEntryOn', def.storyEntryOn);
        out.swapSearchStoryBtn = mergeBool('swapSearchStoryBtn', def.swapSearchStoryBtn);
        out.listenEntryOn = mergeBool('listenEntryOn', def.listenEntryOn);
        out.listenPlaylistOrder = normalizeListenPlaylistOrder(parsed['listenPlaylistOrder']);
        out.audioMiniRightMode = mergeBool('audioMiniRightMode', def.audioMiniRightMode);
        const rawAudioMiniY: number = mergeNum('audioMiniRightYRatio', def.audioMiniRightYRatio);
        out.audioMiniRightYRatio = Number.isFinite(rawAudioMiniY)
          ? Math.max(0, Math.min(1, rawAudioMiniY))
          : def.audioMiniRightYRatio;
        out.audioMiniExpandAnimOn = mergeBool('audioMiniExpandAnimOn', def.audioMiniExpandAnimOn);
        out.dockCustomOn = mergeBool('dockCustomOn', def.dockCustomOn);
        out.dockSearchPos = normalizeDockSearchPos(mergeStr('dockSearchPos', def.dockSearchPos));
        const hasDockStoryPos: boolean = typeof parsed['dockStoryPos'] === 'string';
        out.dockStoryPos = hasDockStoryPos
          ? normalizeDockStoryPos(mergeStr('dockStoryPos', def.dockStoryPos))
          : (out.storyEntryOn ? 'dock_orb' : 'hidden');
        const hasDockBarAlign: boolean = typeof parsed['dockBarAlign'] === 'string';
        out.dockBarAlign = hasDockBarAlign
          ? normalizeDockBarAlign(mergeStr('dockBarAlign', def.dockBarAlign))
          : (out.dockLayout === 'split' ? 'split' : 'center');
        const rawDockCapsule = parsed['dockCapsuleItems'];
        const rawCapIds: string[] = [];
        const hasRawCapArr: boolean = Array.isArray(rawDockCapsule);
        if (hasRawCapArr) {
          for (let i = 0; i < (rawDockCapsule as Object[]).length; i++) {
            rawCapIds.push(String((rawDockCapsule as Object[])[i] ?? ''));
          }
        }
        const rawDockSlots = parsed['dockSlotOrder'];
        if (Array.isArray(rawDockSlots)) {
          const slotIds: string[] = [];
          for (let i = 0; i < rawDockSlots.length; i++) {
            slotIds.push(String(rawDockSlots[i] ?? ''));
          }
          out.dockSlotOrder = normalizeDockSlotOrder(slotIds);
        } else {
          out.dockSlotOrder = out.swapSearchStoryBtn
            ? ['capsule', 'search', 'story']
            : DEFAULT_DOCK_SLOT_ORDER.slice();
        }
        out.dockCustomSmartGrip = mergeBool('dockCustomSmartGrip', def.dockCustomSmartGrip);

        const savedDockVer: number = Math.floor(mergeNum('dockCustomVersion', 0));
        const rawBottomSlots = parsed['dockBottomSlots'];
        const rawTopItems = parsed['dockTopItems'];
        let dockNorm: NormalizedDockLayout;
        if (savedDockVer >= DOCK_CUSTOM_VERSION_CURRENT && Array.isArray(rawBottomSlots)) {
          const bSlots: string[] = [];
          for (let i = 0; i < rawBottomSlots.length; i++) {
            bSlots.push(String(rawBottomSlots[i] ?? ''));
          }
          const tItems: string[] = [];
          if (Array.isArray(rawTopItems)) {
            for (let i = 0; i < rawTopItems.length; i++) {
              tItems.push(String(rawTopItems[i] ?? ''));
            }
          }
          const capSource: string[] = hasRawCapArr
            ? rawCapIds
            : (out.listenEntryOn ? ['home', 'dynamic', 'listen', 'mine'] : ['home', 'dynamic', 'mine']);
          dockNorm = normalizeDockLayoutV2(
            capSource,
            bSlots,
            tItems,
            normalizeDockLabelMode(mergeStr('dockLabelMode', def.dockLabelMode)),
            out.dockBarAlign
          );
        } else {
          const legacyCaps: string[] = hasRawCapArr
            ? rawCapIds
            : (out.listenEntryOn ? ['home', 'dynamic', 'listen', 'mine'] : ['home', 'dynamic', 'mine']);
          dockNorm = migrateLegacyDockToV2(
            legacyCaps,
            out.dockSlotOrder,
            out.dockSearchPos,
            out.dockStoryPos,
            out.dockBarAlign
          );
        }
        out.dockCustomVersion = DOCK_CUSTOM_VERSION_CURRENT;
        out.dockCapsuleItems = dockNorm.capsuleItems;
        out.dockBottomSlots = dockNorm.bottomSlots;
        out.dockTopItems = dockNorm.topItems;
        out.dockLabelMode = dockNorm.labelMode;
        out.dockBarAlign = dockNorm.barAlign;
        out.dockSearchPos = dockNorm.searchPos;
        out.dockStoryPos = dockNorm.storyPos;
        out.dockSlotOrder = dockNorm.slotOrder;
        if (out.dockCustomOn) {
          out.listenEntryOn = isDockItemPlacedAnywhere('listen', out.dockCapsuleItems, out.dockBottomSlots, out.dockTopItems);
          out.storyEntryOn = isDockItemPlacedAnywhere('story', out.dockCapsuleItems, out.dockBottomSlots, out.dockTopItems);
        }
        out.audioQualityPref = Math.max(0, Math.floor(mergeNum('audioQualityPref', def.audioQualityPref)));
        // 统一「竖屏视频直进 Story 沉浸刷」与「Story 视频自动竖屏连刷」为单一配置源 storyAutoVertical，
        // 兼容旧版两处独立配置：若旧版仅存 autoStoryForPortraitVideo 或曾单独开启过该项，则平滑继承并双向同步。
        const hasStoryAutoKey: boolean = typeof parsed['storyAutoVertical'] === 'boolean';
        const hasLegacyPortraitKey: boolean = typeof parsed['autoStoryForPortraitVideo'] === 'boolean';
        const legacyPortraitVal: boolean = mergeBool('autoStoryForPortraitVideo', false);
        if (!hasStoryAutoKey && hasLegacyPortraitKey) {
          out.storyAutoVertical = legacyPortraitVal;
        } else if (hasStoryAutoKey && hasLegacyPortraitKey && !out.storyAutoVertical && legacyPortraitVal) {
          out.storyAutoVertical = true;
        }
        out.autoStoryForPortraitVideo = out.storyAutoVertical;
        out.storyDanmakuOn = mergeBool('storyDanmakuOn', def.storyDanmakuOn);
        out.storyPureShowDanmaku = mergeBool('storyPureShowDanmaku', def.storyPureShowDanmaku);
        out.storyTwoFingerImmersive = mergeBool('storyTwoFingerImmersive', def.storyTwoFingerImmersive);
        out.storyRailLayout = normalizeStoryRailLayout(mergeStr('storyRailLayout', def.storyRailLayout));
        out.storyTapMode = normalizeStoryTapMode(mergeStr('storyTapMode', def.storyTapMode));
        out.storyHideImmersiveBtn = storyHasGestureImmersiveEntry(out.storyTwoFingerImmersive, out.storyTapMode)
          ? mergeBool('storyHideImmersiveBtn', def.storyHideImmersiveBtn)
          : false;
        out.storySideVerticalGesture = mergeBool('storySideVerticalGesture', def.storySideVerticalGesture);
        const rawStoryCmtExp: string = mergeStr('storyCommentExpandMode', def.storyCommentExpandMode);
        out.storyCommentExpandMode = (rawStoryCmtExp === 'full' || rawStoryCmtExp === 'half')
          ? rawStoryCmtExp
          : 'auto';
        out.storyReportQuickSwipe = mergeBool('storyReportQuickSwipe', def.storyReportQuickSwipe);
        out.storyCompleteMode = normalizeStoryCompleteMode(mergeStr('storyCompleteMode', def.storyCompleteMode));

        const rawFilter = parsed['homeFilter'];
        if (rawFilter !== undefined && rawFilter !== null && typeof rawFilter === 'object') {
          const fObj = rawFilter as HomeFilterConfig;
          const fd: HomeFilterConfig = defaultHomeFilterConfig();
          const cleanBlockedUps: BlockedUpEntry[] = [];
          if (Array.isArray(fObj.blockedUps)) {
            for (let bi = 0; bi < fObj.blockedUps.length; bi++) {
              const rawEntry: BlockedUpEntry = fObj.blockedUps[bi];
              if (rawEntry === undefined || rawEntry === null) {
                continue;
              }
              const parsedMid: number = Number(rawEntry.mid);
              const cleanMid: number = Number.isFinite(parsedMid) && parsedMid > 0 ? Math.floor(parsedMid) : 0;
              const cleanName: string = typeof rawEntry.name === 'string' ? rawEntry.name.trim() : '';
              if (cleanMid > 0 || cleanName !== '') {
                const cleanBlockedAt: number = normalizeBlockedAtMs(rawEntry.blockedAt);
                const cleanNote: string = sanitizeBlockedUpNote(rawEntry.note);
                const normalizedEntry: BlockedUpEntry = { mid: cleanMid, name: cleanName };
                if (cleanBlockedAt > 0) {
                  normalizedEntry.blockedAt = cleanBlockedAt;
                }
                if (cleanNote !== '') {
                  normalizedEntry.note = cleanNote;
                }
                cleanBlockedUps.push(normalizedEntry);
              }
            }
          }
          const cleanSavedProfiles: HomeFilterProfile[] = normalizeHomeFilterProfiles(fObj.savedProfiles as Object);
          out.homeFilter = {
            enabled: typeof fObj.enabled === 'boolean' ? fObj.enabled : fd.enabled,
            strictMode: typeof fObj.strictMode === 'boolean' ? fObj.strictMode : fd.strictMode,
            presetTier: typeof fObj.presetTier === 'string' ? fObj.presetTier : fd.presetTier,
            minViews: typeof fObj.minViews === 'number' ? fObj.minViews : fd.minViews,
            minLikeRatePct: typeof fObj.minLikeRatePct === 'number' ? fObj.minLikeRatePct : fd.minLikeRatePct,
            minDurationSec: typeof fObj.minDurationSec === 'number' ? fObj.minDurationSec : fd.minDurationSec,
            maxDurationSec: typeof fObj.maxDurationSec === 'number' ? fObj.maxDurationSec : fd.maxDurationSec,
            maxPubAgeDays: typeof fObj.maxPubAgeDays === 'number' ? fObj.maxPubAgeDays : fd.maxPubAgeDays,
            blockedUps: cleanBlockedUps,
            whitelistUps: Array.isArray(fObj.whitelistUps) ? fObj.whitelistUps : [],
            onlyUps: Array.isArray(fObj.onlyUps) ? fObj.onlyUps : [],
            blockedKeywords: Array.isArray(fObj.blockedKeywords) ? fObj.blockedKeywords : [],
            onlyKeywords: Array.isArray(fObj.onlyKeywords) ? fObj.onlyKeywords : [],
            blockedTags: Array.isArray(fObj.blockedTags) ? fObj.blockedTags : [],
            onlyTags: Array.isArray(fObj.onlyTags) ? fObj.onlyTags : [],
            blockedZones: Array.isArray(fObj.blockedZones) ? fObj.blockedZones : [],
            onlyZones: Array.isArray(fObj.onlyZones) ? fObj.onlyZones : [],
            applyToHot: typeof fObj.applyToHot === 'boolean' ? fObj.applyToHot : fd.applyToHot,
            applyToRank: typeof fObj.applyToRank === 'boolean' ? fObj.applyToRank : fd.applyToRank,
            applyToRelated: typeof fObj.applyToRelated === 'boolean' ? fObj.applyToRelated : fd.applyToRelated,
            applyToSearch: typeof fObj.applyToSearch === 'boolean' ? fObj.applyToSearch : fd.applyToSearch,
            blockChargeOnly: typeof fObj.blockChargeOnly === 'boolean' ? fObj.blockChargeOnly : fd.blockChargeOnly,
            exemptFollowedUps: typeof fObj.exemptFollowedUps === 'boolean' ? fObj.exemptFollowedUps : fd.exemptFollowedUps,
            activeProfileId: resolveValidActiveProfileId(fObj.activeProfileId as Object, cleanSavedProfiles),
            savedProfiles: cleanSavedProfiles
          };
        }

        const rawDynLayout: string = mergeStr('dynLayout', def.dynLayout);
        out.dynLayout = (rawDynLayout === 'list' || rawDynLayout === 'grid2' || rawDynLayout === 'grid3' || rawDynLayout === 'large')
          ? rawDynLayout
          : '';
        out.dynShowUpBar = mergeBool('dynShowUpBar', def.dynShowUpBar);
        out.dynSwipeDirectSwitch = mergeBool('dynSwipeDirectSwitch', def.dynSwipeDirectSwitch);
        const rawDynSwipeMode: Object | undefined = parsed['dynSwipeMode'];
        const rawDynSwipeModeStr: string = typeof rawDynSwipeMode === 'string' ? rawDynSwipeMode : '';
        out.dynSwipeMode = normalizeDynamicSwipeMode(rawDynSwipeModeStr, out.dynSwipeDirectSwitch);
        out.dynSwipeDirectSwitch = out.dynSwipeMode === DYN_SWIPE_DIRECT;
        out.dynDetailTopBarAutoHide = mergeBool('dynDetailTopBarAutoHide', def.dynDetailTopBarAutoHide);
        out.blockGoodsDyn = mergeBool('blockGoodsDyn', def.blockGoodsDyn);
        out.blockSoftAdDyn = mergeBool('blockSoftAdDyn', def.blockSoftAdDyn);
        out.blockChargeDyn = mergeBool('blockChargeDyn', def.blockChargeDyn);
        out.blockDynVideo = mergeBool('blockDynVideo', def.blockDynVideo);
        out.blockDynLive = mergeBool('blockDynLive', def.blockDynLive);
        const rawLotteryMode: Object | undefined = parsed['dynLotteryFilterMode'];
        out.dynLotteryFilterMode = normalizeDynLotteryFilterMode(
          typeof rawLotteryMode === 'string'
            ? rawLotteryMode
            : (typeof parsed['blockLotteryDyn'] === 'boolean' ? (parsed['blockLotteryDyn'] as boolean) : def.dynLotteryFilterMode)
        );
        const rawDynKws = parsed['dynBlockedKeywords'];
        if (Array.isArray(rawDynKws)) {
          const cleanDyn: string[] = [];
          for (let i = 0; i < rawDynKws.length; i++) {
            const s: string = String(rawDynKws[i] ?? '').trim();
            if (s !== '' && cleanDyn.indexOf(s) < 0) {
              cleanDyn.push(s);
            }
          }
          out.dynBlockedKeywords = cleanDyn;
        }
        out.blockGoodsComment = mergeBool('blockGoodsComment', def.blockGoodsComment);
        out.blockSoftAdComment = mergeBool('blockSoftAdComment', def.blockSoftAdComment);
        out.replyMinLevel = Math.max(0, Math.min(6, Math.floor(mergeNum('replyMinLevel', def.replyMinLevel))));
        const rawReplyKws = parsed['replyBlockedKeywords'];
        if (Array.isArray(rawReplyKws)) {
          const cleanRep: string[] = [];
          for (let i = 0; i < rawReplyKws.length; i++) {
            const s: string = String(rawReplyKws[i] ?? '').trim();
            if (s !== '' && cleanRep.indexOf(s) < 0) {
              cleanRep.push(s);
            }
          }
          out.replyBlockedKeywords = cleanRep;
        }
        out.exemptUpOwnerComment = mergeBool('exemptUpOwnerComment', def.exemptUpOwnerComment);
        out.exemptUpLikedComment = mergeBool('exemptUpLikedComment', def.exemptUpLikedComment);
        out.exemptUpRepliedComment = mergeBool('exemptUpRepliedComment', def.exemptUpRepliedComment);
        out.exemptTopComment = mergeBool('exemptTopComment', def.exemptTopComment);
        out.blockAtOnlyComment = mergeBool('blockAtOnlyComment', def.blockAtOnlyComment);
        out.commentFoldLines = normalizeCommentFoldLines(mergeNum('commentFoldLines', def.commentFoldLines));
        out.commentSubPreviewCount = normalizeCommentSubPreviewCount(mergeNum('commentSubPreviewCount', def.commentSubPreviewCount));
        out.commentCardSpacing = normalizeCommentCardSpacing(mergeStr('commentCardSpacing', def.commentCardSpacing));
        out.commentCopyMode = normalizeCommentCopyMode(mergeStr('commentCopyMode', def.commentCopyMode));
        out.mainCommentInputMode = normalizeMainCommentInputMode(mergeStr('mainCommentInputMode', def.mainCommentInputMode));
        out.commentWordSearch = normalizeCommentWordSearch(mergeBool('commentWordSearch', def.commentWordSearch));
        out.subReplyInputMode = normalizeSubReplyInputMode(mergeStr('subReplyInputMode', def.subReplyInputMode));
        out.subReplyShowRoot = mergeBool('subReplyShowRoot', def.subReplyShowRoot);
        const subRootMig: SubReplyRootMigrationResult = resolveSubReplyRootMigration(
          out.subReplyShowRoot,
          isOverride,
          PrefsStore.getBool(SUB_REPLY_SHOW_ROOT_MIGRATION_KEY, false)
        );
        out.subReplyShowRoot = subRootMig.nextValue;
        const needPersistSubReplyShowRoot: boolean = subRootMig.needPersist;
        out.defaultCommentSort = mergeNum('defaultCommentSort', def.defaultCommentSort);
        out.hideVideoComments = mergeBool('hideVideoComments', def.hideVideoComments);
        out.hideBangumiComments = mergeBool('hideBangumiComments', def.hideBangumiComments);
        out.swapCommentLikeDislike = mergeBool('swapCommentLikeDislike', def.swapCommentLikeDislike);
        out.commentEnterToSend = mergeBool('commentEnterToSend', def.commentEnterToSend);
        out.subReplySortMode = normalizeSubReplySortMode(mergeNum('subReplySortMode', def.subReplySortMode));
        out.subReplyTimeAsc = mergeBool('subReplyTimeAsc', def.subReplyTimeAsc);
        out.guestFullComments = mergeBool('guestFullComments', def.guestFullComments);
        const rawAiCmtMode: string = mergeStr('aiCommentFilterMode', def.aiCommentFilterMode);
        out.aiCommentFilterMode = (rawAiCmtMode === 'off' || rawAiCmtMode === 'fold' || rawAiCmtMode === 'tag' || rawAiCmtMode === 'hide')
          ? rawAiCmtMode
          : def.aiCommentFilterMode;
        const rawAiEngine: string = mergeStr('aiCommentEngine', def.aiCommentEngine);
        out.aiCommentEngine = (rawAiEngine === 'smart' || rawAiEngine === 'dafeiyu' || rawAiEngine === 'both')
          ? rawAiEngine
          : def.aiCommentEngine;
        out.aiCommentThreshold = Math.max(20, Math.min(95, Math.round(mergeNum('aiCommentThreshold', def.aiCommentThreshold))));
        out.aiCommentAvatarScan = mergeBool('aiCommentAvatarScan', def.aiCommentAvatarScan);
        const rawDfyTier: string = mergeStr('dafeiyuTier', def.dafeiyuTier);
        out.dafeiyuTier = (rawDfyTier === 'cup' || rawDfyTier === 'standard' || rawDfyTier === 'kill' || rawDfyTier === 'atonly')
          ? rawDfyTier
          : def.dafeiyuTier;
        const rawDfySub: string = mergeStr('dafeiyuSubMode', def.dafeiyuSubMode);
        out.dafeiyuSubMode = (rawDfySub === 'only' || rawDfySub === 'whole' || rawDfySub === 'none')
          ? rawDfySub
          : def.dafeiyuSubMode;
        const rawDfyWords = parsed['dafeiyuWords'];
        if (Array.isArray(rawDfyWords)) {
          const cleanDfyWords: string[] = [];
          const seenW: Set<string> = new Set<string>();
          for (let i = 0; i < rawDfyWords.length && cleanDfyWords.length < 1000; i++) {
            const w: string = String(rawDfyWords[i] ?? '').trim().replace(/\s+/g, ' ').slice(0, 24);
            const lw: string = w.toLowerCase();
            if (w !== '' && !seenW.has(lw)) {
              seenW.add(lw);
              cleanDfyWords.push(w);
            }
          }
          out.dafeiyuWords = cleanDfyWords;
        }
        const rawDfyNames = parsed['dafeiyuNames'];
        if (Array.isArray(rawDfyNames)) {
          const cleanDfyNames: string[] = [];
          const seenN: Set<string> = new Set<string>();
          for (let i = 0; i < rawDfyNames.length && cleanDfyNames.length < 1000; i++) {
            const n: string = String(rawDfyNames[i] ?? '').trim().replace(/\s+/g, ' ').slice(0, 24);
            const ln: string = n.toLowerCase();
            if (n !== '' && !seenN.has(ln)) {
              seenN.add(ln);
              cleanDfyNames.push(n);
            }
          }
          out.dafeiyuNames = cleanDfyNames;
        }
        out.dafeiyuShowCount = mergeBool('dafeiyuShowCount', def.dafeiyuShowCount);
        out.accountBlockSyncMode = normalizeAccountBlockSyncMode(
          mergeStr('accountBlockSyncMode', def.accountBlockSyncMode)
        );
        out.localBlacklistSort = normalizeLocalBlacklistSort(
          mergeStr('localBlacklistSort', def.localBlacklistSort)
        );
        let needPersistDafeiyuBannerOff: boolean = false;
        if (!isOverride && !PrefsStore.getBool('migrated_dafeiyu_banner_off_v1', false)) {
          out.dafeiyuShowCount = false;
          needPersistDafeiyuBannerOff = true;
        }

        const rawRemarks = parsed['upRemarks'];
        if (rawRemarks !== undefined && rawRemarks !== null && typeof rawRemarks === 'object' && !Array.isArray(rawRemarks)) {
          const rmObj = rawRemarks as Record<string, string>;
          const cleanRm: Record<string, string> = {};
          const rks: string[] = Object.keys(rmObj);
          for (let i = 0; i < rks.length; i++) {
            const rv: string = typeof rmObj[rks[i]] === 'string' ? rmObj[rks[i]].trim() : '';
            if (rv !== '') {
              cleanRm[rks[i]] = rv;
            }
          }
          out.upRemarks = cleanRm;
        }
        out.remarkReplaceName = mergeBool('remarkReplaceName', def.remarkReplaceName);

        out.webDavUrl = mergeStr('webDavUrl', def.webDavUrl);
        out.webDavRemoteDir = mergeStr('webDavRemoteDir', def.webDavRemoteDir);
        out.webDavUser = mergeStr('webDavUser', def.webDavUser);
        const rawWebDavPass: string = mergeStr('webDavPass', def.webDavPass);
        const decWebDavPass: string | null = isOverride ? rawWebDavPass : SecretVault.decryptString(rawWebDavPass, VAULT_AAD_WEBDAV_PASS);
        out.webDavPass = decWebDavPass !== null ? decWebDavPass : '';
        out.webDavFileName = mergeStr('webDavFileName', def.webDavFileName);
        out.webDavLastSyncAt = mergeNum('webDavLastSyncAt', def.webDavLastSyncAt);
        out.webDavBackupApiKeys = mergeBool('webDavBackupApiKeys', def.webDavBackupApiKeys);
        out.webDavAutoSync = mergeBool('webDavAutoSync', def.webDavAutoSync);
        out.webDavPullOnStartup = mergeBool('webDavPullOnStartup', def.webDavPullOnStartup);

        out.mineShowWatchLaterPreview = mergeBool('mineShowWatchLaterPreview', def.mineShowWatchLaterPreview);
        const rawMineOrder = parsed['mineCardOrder'];
        if (Array.isArray(rawMineOrder)) {
          const validOrder: string[] = [];
          const allowed: string[] = ['bento', 'history', 'watch_later', 'favorites'];
          for (let i = 0; i < rawMineOrder.length; i++) {
            const k: string = String(rawMineOrder[i] ?? '');
            if (allowed.indexOf(k) >= 0 && validOrder.indexOf(k) < 0) {
              validOrder.push(k);
            }
          }
          for (let i = 0; i < allowed.length; i++) {
            if (validOrder.indexOf(allowed[i]) < 0) {
              validOrder.push(allowed[i]);
            }
          }
          out.mineCardOrder = validOrder;
        }
        const rawMineShortcuts = parsed['mineShortcuts'];
        if (Array.isArray(rawMineShortcuts)) {
          out.mineShortcuts = normalizeMineShortcuts(rawMineShortcuts);
        }
        const rawMineModules = parsed['mineModules'];
        if (Array.isArray(rawMineModules)) {
          out.mineModules = normalizeMineModules(rawMineModules);
        }

        out.searchLandingOrder = normalizeSearchLandingOrder(parsed['searchLandingOrder']);
        out.hideSearchDiscover = mergeBool('hideSearchDiscover', def.hideSearchDiscover);
        out.hideSearchHot = mergeBool('hideSearchHot', def.hideSearchHot);
        out.searchBtnDirect = mergeBool('searchBtnDirect', def.searchBtnDirect);
        out.recordSearchHistory = mergeBool('recordSearchHistory', def.recordSearchHistory);
        out.showSearchSuggest = mergeBool('showSearchSuggest', def.showSearchSuggest);
        out.searchResultImmersive = mergeBool('searchResultImmersive', def.searchResultImmersive);
        out.quickFavDefault = mergeBool('quickFavDefault', def.quickFavDefault);
        out.hideMessageEntry = mergeBool('hideMessageEntry', def.hideMessageEntry);

        out.aiSummaryOn = mergeBool('aiSummaryOn', def.aiSummaryOn);
        out.aiAutoGenerate = mergeBool('aiAutoGenerate', def.aiAutoGenerate);
        out.aiPreferOfficial = mergeBool('aiPreferOfficial', def.aiPreferOfficial);
        out.aiProvider = mergeStr('aiProvider', def.aiProvider);
        out.aiBaseUrl = mergeStr('aiBaseUrl', def.aiBaseUrl);
        out.aiModel = mergeStr('aiModel', def.aiModel);
        const rawAiKey: string = mergeStr('aiApiKey', def.aiApiKey);
        const decAiKey: string | null = isOverride ? rawAiKey : SecretVault.decryptString(rawAiKey, VAULT_AAD_AI_API_KEY);
        out.aiApiKey = decAiKey !== null ? decAiKey : '';
        out.asrEnabled = mergeBool('asrEnabled', def.asrEnabled);
        out.asrAlwaysForAi = mergeBool('asrAlwaysForAi', def.asrAlwaysForAi);
        out.asrProvider = mergeStr('asrProvider', def.asrProvider);
        out.asrBaseUrl = mergeStr('asrBaseUrl', def.asrBaseUrl);
        out.asrModel = mergeStr('asrModel', def.asrModel);
        const rawAsrKey: string = mergeStr('asrApiKey', def.asrApiKey);
        const decAsrKey: string | null = isOverride ? rawAsrKey : SecretVault.decryptString(rawAsrKey, VAULT_AAD_ASR_API_KEY);
        out.asrApiKey = decAsrKey !== null ? decAsrKey : '';

        out.openBiliLinks = mergeBool('openBiliLinks', def.openBiliLinks);
        out.clipboardLinkPrompt = mergeBool('clipboardLinkPrompt', def.clipboardLinkPrompt);
        out.clipboardLinkPromptScope = normalizeClipboardLinkPromptScope(
          mergeStr('clipboardLinkPromptScope', def.clipboardLinkPromptScope)
        );
        out.wechatShareAppId = mergeStr('wechatShareAppId', def.wechatShareAppId).trim();
        out.wechatShareStyle = normalizeWechatShareStyle(mergeStr('wechatShareStyle', def.wechatShareStyle));
        out.wechatShareScene = normalizeWechatShareScene(mergeStr('wechatShareScene', def.wechatShareScene));
        out.widgetDataSource = normalizeWidgetDataSource(mergeStr('widgetDataSource', def.widgetDataSource));
        out.exitConfirmDialog = mergeBool('exitConfirmDialog', def.exitConfirmDialog);
        const rawExitMode: Object | undefined = parsed['exitConfirmMode'];
        const rawExitModeStr: string = typeof rawExitMode === 'string' ? rawExitMode : '';
        out.exitConfirmMode = normalizeExitConfirmMode(rawExitModeStr, out.exitConfirmDialog);
        out.exitConfirmDialog = out.exitConfirmMode === EXIT_CONFIRM_DIALOG;
        out.wifiOnlyDownload = mergeBool('wifiOnlyDownload', def.wifiOnlyDownload);
        out.bgOfflineDownload = normalizeBgOfflineDownload(
          mergeBool('bgOfflineDownload', def.bgOfflineDownload)
        );
        const rawCacheQn: number = Math.floor(mergeNum('defaultCacheQuality', def.defaultCacheQuality));
        out.defaultCacheQuality = (rawCacheQn === 127 || rawCacheQn === 126 || rawCacheQn === 125 ||
          rawCacheQn === 120 || rawCacheQn === 116 || rawCacheQn === 112 || rawCacheQn === 80 ||
          rawCacheQn === 74 || rawCacheQn === 64 || rawCacheQn === 32 || rawCacheQn === 16)
          ? rawCacheQn
          : 0;
        out.autoSaveCacheToGallery = normalizeAutoSaveCacheToGallery(
          mergeBool('autoSaveCacheToGallery', def.autoSaveCacheToGallery)
        );
        out.imageSaveLocation = normalizeImageSaveLocationMode(
          mergeStr('imageSaveLocation', def.imageSaveLocation)
        );
        out.offlinePlayExpandList = normalizeOfflinePlayExpandList(
          mergeBool('offlinePlayExpandList', def.offlinePlayExpandList)
        );
        out.autoCheckUpdate = mergeBool('autoCheckUpdate', def.autoCheckUpdate);
        out.showVipBadge = mergeBool('showVipBadge', def.showVipBadge);
        out.simpleSettingsMode = mergeBool('simpleSettingsMode', def.simpleSettingsMode);
        const rawSimpleSettings = parsed['simpleSettingsVisibleIds'];
        if (Array.isArray(rawSimpleSettings)) {
          const cleanIds: string[] = [];
          for (let i = 0; i < rawSimpleSettings.length; i++) {
            const rawIdStr: string = String(rawSimpleSettings[i] ?? '').trim();
            const idStr: string = normalizeSimpleSettingId(rawIdStr);
            if (idStr !== '' && ALL_SIMPLE_SETTINGS_ITEMS.indexOf(idStr) >= 0 && cleanIds.indexOf(idStr) < 0) {
              cleanIds.push(idStr);
            }
          }
          out.simpleSettingsVisibleIds = cleanIds;
        }
        const rawSimpleMine = parsed['simpleMineVisibleIds'];
        if (Array.isArray(rawSimpleMine)) {
          const cleanMine: string[] = [];
          for (let i = 0; i < rawSimpleMine.length; i++) {
            const idStr: string = String(rawSimpleMine[i] ?? '').trim();
            if (idStr !== '' && ALL_SIMPLE_MINE_ITEMS.indexOf(idStr) >= 0 && cleanMine.indexOf(idStr) < 0) {
              cleanMine.push(idStr);
            }
          }
          out.simpleMineVisibleIds = cleanMine;
        }
        let needPersistMineHistoryModule: boolean = false;
        if (!isOverride && !PrefsStore.getBool('migrated_mine_history_module_v1', false)) {
          const modMig = migrateMineModulesForHistoryDefault(out.mineModules, false);
          out.mineModules = modMig.modules;
          const simpleMig = migrateSimpleMineIdsForHistoryModule(out.simpleMineVisibleIds, false);
          out.simpleMineVisibleIds = simpleMig.ids;
          needPersistMineHistoryModule = true;
        }

        out.danmakuOn = mergeBool('danmakuOn', def.danmakuOn);
        out.danmakuOpacity = Math.max(0.15, Math.min(1.0, mergeNum('danmakuOpacity', def.danmakuOpacity)));
        out.danmakuFontScale = Math.max(0.5, Math.min(1.6, mergeNum('danmakuFontScale', def.danmakuFontScale)));
        out.storyDanmakuFontScale = normalizeStoryDanmakuFontScale(mergeNum('storyDanmakuFontScale', def.storyDanmakuFontScale));
        out.danmakuArea = Math.max(0.15, Math.min(1.0, mergeNum('danmakuArea', def.danmakuArea)));
        out.danmakuSpeed = Math.max(0.5, Math.min(2.0, mergeNum('danmakuSpeed', def.danmakuSpeed)));
        out.danmakuLineHeight = Math.max(1.05, Math.min(2.2, mergeNum('danmakuLineHeight', def.danmakuLineHeight)));
        const rawStrokeStyle: string = mergeStr('danmakuStrokeStyle', def.danmakuStrokeStyle);
        out.danmakuStrokeStyle = (rawStrokeStyle === 'outline' || rawStrokeStyle === 'shadow' ||
          rawStrokeStyle === 'both' || rawStrokeStyle === 'none') ? rawStrokeStyle : def.danmakuStrokeStyle;
        out.danmakuStrokeWidth = Math.max(0.5, Math.min(3.0, mergeNum('danmakuStrokeWidth', def.danmakuStrokeWidth)));
        const rawWeight: string = mergeStr('danmakuFontWeight', def.danmakuFontWeight);
        out.danmakuFontWeight = (rawWeight === 'normal' || rawWeight === 'medium' || rawWeight === 'bold')
          ? rawWeight : def.danmakuFontWeight;
        out.danmakuFontFamily = normalizeDanmakuFontFamily(mergeStr('danmakuFontFamily', def.danmakuFontFamily));
        out.danmakuCustomFontPath = mergeStr('danmakuCustomFontPath', def.danmakuCustomFontPath).trim();
        out.danmakuCustomFontName = mergeStr('danmakuCustomFontName', def.danmakuCustomFontName).trim();
        if (out.danmakuFontFamily === 'custom' && out.danmakuCustomFontPath === '') {
          out.danmakuFontFamily = DANMAKU_FONT_DEFAULT;
        }
        out.danmakuTopMargin = Math.max(0, Math.min(48, Math.round(mergeNum('danmakuTopMargin', def.danmakuTopMargin))));
        out.danmakuAvoidTopControls = mergeBool('danmakuAvoidTopControls', def.danmakuAvoidTopControls);
        const rawDensity: string = mergeStr('danmakuDensity', def.danmakuDensity);
        out.danmakuDensity = (rawDensity === 'sparse' || rawDensity === 'balanced' ||
          rawDensity === 'dense' || rawDensity === 'unlimited') ? rawDensity : def.danmakuDensity;
        out.danmakuMinWeight = Math.max(0, Math.min(10, Math.floor(mergeNum('danmakuMinWeight', def.danmakuMinWeight))));
        out.danmakuAdaptiveSize = mergeBool('danmakuAdaptiveSize', def.danmakuAdaptiveSize);
        out.danmakuUniformWhite = mergeBool('danmakuUniformWhite', def.danmakuUniformWhite);
        out.danmakuBottomAvoidSub = mergeBool('danmakuBottomAvoidSub', def.danmakuBottomAvoidSub);
        out.danmakuLiveShowUser = mergeBool('danmakuLiveShowUser', def.danmakuLiveShowUser);
        const rawLiveArea: number = mergeNum('danmakuLiveArea', def.danmakuLiveArea);
        out.danmakuLiveArea = rawLiveArea <= 0 ? 0 : Math.max(0.15, Math.min(1.0, rawLiveArea));
        out.danmakuLiveChatFontSize = Math.max(11, Math.min(18, Math.round(mergeNum('danmakuLiveChatFontSize', def.danmakuLiveChatFontSize))));
        out.danmakuLiveShowMedal = mergeBool('danmakuLiveShowMedal', def.danmakuLiveShowMedal);
        out.danmakuLiveShowScBanner = mergeBool('danmakuLiveShowScBanner', def.danmakuLiveShowScBanner);
        out.danmakuClickEnabled = mergeBool('danmakuClickEnabled', def.danmakuClickEnabled);
        out.danmakuHighEnergyMode = mergeStr('danmakuHighEnergyMode', def.danmakuHighEnergyMode);
        out.pipHideDanmaku = mergeBool('pipHideDanmaku', def.pipHideDanmaku);
        out.danmakuBlockScroll = mergeBool('danmakuBlockScroll', def.danmakuBlockScroll);
        out.danmakuBlockTop = mergeBool('danmakuBlockTop', def.danmakuBlockTop);
        out.danmakuBlockBottom = mergeBool('danmakuBlockBottom', def.danmakuBlockBottom);
        out.danmakuBlockColor = mergeBool('danmakuBlockColor', def.danmakuBlockColor);
        out.danmakuMergeDup = mergeBool('danmakuMergeDup', def.danmakuMergeDup);
        out.danmakuMergeScaleOn = mergeBool('danmakuMergeScaleOn', def.danmakuMergeScaleOn);
        out.danmakuMergeThreshold = Math.max(2, Math.min(20, Math.floor(mergeNum('danmakuMergeThreshold', def.danmakuMergeThreshold))));
        out.danmakuMergeRate = Math.max(0.05, Math.min(0.6, mergeNum('danmakuMergeRate', def.danmakuMergeRate)));
        out.danmakuGaussianCurve = mergeBool('danmakuGaussianCurve', def.danmakuGaussianCurve);
        const rawDmWords = parsed['danmakuBlockedWords'];
        if (Array.isArray(rawDmWords)) {
          const cleanWords: string[] = [];
          for (let i = 0; i < rawDmWords.length; i++) {
            const w: string = String(rawDmWords[i] ?? '').trim();
            if (w !== '' && cleanWords.indexOf(w) < 0) {
              cleanWords.push(w);
            }
          }
          out.danmakuBlockedWords = cleanWords;
        }
        const rawDmHashes = parsed['danmakuBlockedHashes'];
        if (Array.isArray(rawDmHashes)) {
          const cleanHashes: string[] = [];
          for (let i = 0; i < rawDmHashes.length; i++) {
            const h: string = String(rawDmHashes[i] ?? '').trim();
            if (h !== '' && cleanHashes.indexOf(h) < 0) {
              cleanHashes.push(h);
            }
          }
          out.danmakuBlockedHashes = cleanHashes;
        }

        out.subtitleOn = mergeBool('subtitleOn', def.subtitleOn);
        out.storySubtitleOn = mergeBool('storySubtitleOn', out.subtitleOn);
        out.subtitlePref = mergeStr('subtitlePref', def.subtitlePref);
        out.subtitleFontSize = Math.max(11, Math.min(30, Math.round(mergeNum('subtitleFontSize', def.subtitleFontSize))));
        out.secondarySubFontSize = Math.max(10, Math.min(24, Math.round(mergeNum('secondarySubFontSize', def.secondarySubFontSize))));
        out.secondarySubOpacity = Math.max(0.3, Math.min(1.0, mergeNum('secondarySubOpacity', def.secondarySubOpacity)));
        out.subtitleSpacing = Math.max(0, Math.min(16, Math.round(mergeNum('subtitleSpacing', def.subtitleSpacing))));
        out.subtitleBottomOffsetFs = Math.max(2, Math.min(45, Math.round(mergeNum('subtitleBottomOffsetFs', def.subtitleBottomOffsetFs))));
        out.subtitleBottomOffset = Math.max(2, Math.min(35, Math.round(mergeNum('subtitleBottomOffset', def.subtitleBottomOffset))));
        const rawSubAlign: string = mergeStr('subtitleHorizontalAlign', def.subtitleHorizontalAlign);
        out.subtitleHorizontalAlign = (rawSubAlign === 'left' || rawSubAlign === 'right') ? rawSubAlign : 'center';
        out.subtitleMaxWidthPct = Math.max(50, Math.min(96, Math.round(mergeNum('subtitleMaxWidthPct', def.subtitleMaxWidthPct))));
        const rawSubWeight: string = mergeStr('subtitleFontWeight', def.subtitleFontWeight);
        out.subtitleFontWeight = (rawSubWeight === 'normal' || rawSubWeight === 'bold') ? rawSubWeight : 'medium';
        const rawSubTextColor: string = mergeStr('subtitleTextColor', def.subtitleTextColor).trim();
        out.subtitleTextColor = /^#[0-9a-fA-F]{6}$/.test(rawSubTextColor) ? rawSubTextColor.toUpperCase() : def.subtitleTextColor;
        const rawSubStroke: string = mergeStr('subtitleStrokeStyle', def.subtitleStrokeStyle);
        out.subtitleStrokeStyle = (rawSubStroke === 'none' || rawSubStroke === 'outline') ? rawSubStroke : 'shadow';
        out.subtitleBgOpacity = Math.max(0, Math.min(0.95, mergeNum('subtitleBgOpacity', def.subtitleBgOpacity)));
        const rawSubBgColor: string = mergeStr('subtitleBgColor', def.subtitleBgColor).trim();
        out.subtitleBgColor = /^#[0-9a-fA-F]{6}$/.test(rawSubBgColor) ? rawSubBgColor.toUpperCase() : def.subtitleBgColor;
        out.subtitleBgRadius = Math.max(0, Math.min(18, Math.round(mergeNum('subtitleBgRadius', def.subtitleBgRadius))));
        out.subtitleOpacity = Math.max(0.4, Math.min(1.0, mergeNum('subtitleOpacity', def.subtitleOpacity)));
        out.playLoopMode = normalizePlayLoopMode(mergeStr('playLoopMode', def.playLoopMode));
        out.incognitoMode = mergeBool('incognitoMode', def.incognitoMode);
        out.guestRcmdMode = mergeBool('guestRcmdMode', def.guestRcmdMode);
        out.skipBangumiOpEd = mergeBool('skipBangumiOpEd', def.skipBangumiOpEd);
        out.aiThinkingEffort = mergeStr('aiThinkingEffort', def.aiThinkingEffort);
        const rawPresets = parsed['aiPromptPresets'];
        if (Array.isArray(rawPresets) && rawPresets.length > 0) {
          const cleanP: string[] = [];
          for (let i = 0; i < rawPresets.length; i++) {
            const ps: string = String(rawPresets[i] ?? '').trim();
            if (ps !== '') {
              cleanP.push(ps);
            }
          }
          if (cleanP.length > 0) {
            out.aiPromptPresets = cleanP;
          }
        }
        const needsSecretMigration: boolean = !isOverride && (
          shouldMigrateLegacyPlaintext(rawWebDavPass) ||
          shouldMigrateLegacyPlaintext(rawAiKey) ||
          shouldMigrateLegacyPlaintext(rawAsrKey)
        );
        if (!isOverride && (needPersistDafeiyuBannerOff || needPersistSubtitleBtnAll || needPersistMineHistoryModule || needPersistSubReplyShowRoot || needPersistIntroWrapChips || needPersistStoryCardHeroOff || needsSecretMigration)) {
          if (needPersistDafeiyuBannerOff) {
            PrefsStore.putBool('migrated_dafeiyu_banner_off_v1', true);
          }
          if (needPersistSubtitleBtnAll) {
            PrefsStore.putBool('migrated_subtitle_btn_all_v1', true);
          }
          if (needPersistMineHistoryModule) {
            PrefsStore.putBool('migrated_mine_history_module_v1', true);
          }
          if (needPersistSubReplyShowRoot) {
            PrefsStore.putBool(SUB_REPLY_SHOW_ROOT_MIGRATION_KEY, true);
          }
          if (needPersistIntroWrapChips) {
            PrefsStore.putBool(PLAYER_INTRO_WRAP_CHIPS_MIGRATION_KEY, true);
          }
          if (needPersistStoryCardHeroOff) {
            PrefsStore.putBool(STORY_CARD_HERO_MIGRATION_KEY, true);
          }
          PrefsStore.putStr(SETTINGS_JSON_KEY, PrefsStore.serializeSettingsForDisk(out, rawJson));
          PrefsStore.flushPrefSync();
        }
        return out;
      } catch (_e) {
        if (isOverride) {
          // 导入失败交由调用方中止，不能将出厂默认值当作解析成功的备份。
          throw new Error('配置解析失败');
        }
      }
    }

    if (isOverride) {
      return def;
    }

    // 新装首次启动标记迁移完成，避免用户后续手动切换开关在下次重启被误重置
    if (!PrefsStore.getBool('migrated_dafeiyu_banner_off_v1', false)) {
      PrefsStore.putBool('migrated_dafeiyu_banner_off_v1', true);
    }
    if (!PrefsStore.getBool('migrated_subtitle_btn_all_v1', false)) {
      PrefsStore.putBool('migrated_subtitle_btn_all_v1', true);
    }
    if (!PrefsStore.getBool('migrated_mine_history_module_v1', false)) {
      PrefsStore.putBool('migrated_mine_history_module_v1', true);
    }
    if (!PrefsStore.getBool(SUB_REPLY_SHOW_ROOT_MIGRATION_KEY, false)) {
      PrefsStore.putBool(SUB_REPLY_SHOW_ROOT_MIGRATION_KEY, true);
    }
    if (!PrefsStore.getBool(PLAYER_INTRO_WRAP_CHIPS_MIGRATION_KEY, false)) {
      PrefsStore.putBool(PLAYER_INTRO_WRAP_CHIPS_MIGRATION_KEY, true);
    }
    if (!PrefsStore.getBool(STORY_CARD_HERO_MIGRATION_KEY, false)) {
      PrefsStore.putBool(STORY_CARD_HERO_MIGRATION_KEY, true);
    }

    // 兼容旧版单键迁移
    const legacyCols: number = PrefsStore.getNum('homeColumns', def.homeColumns);
    def.homeColumns = legacyCols === 1 ? 1 : (legacyCols === 3 ? 3 : 2);
    def.homeLayout = def.homeColumns === 1 ? 'list' : (def.homeColumns === 3 ? 'grid3' : 'grid2');
    def.themeMode = PrefsStore.getStr('themeMode', def.themeMode);
    def.accentId = PrefsStore.getStr('accentId', def.accentId);
    def.hdsOn = PrefsStore.getBool('hdsOn', def.hdsOn);
    def.materialQuality = def.hdsOn ? 'exquisite' : 'smooth';
    def.motionMode = PrefsStore.getStr('motionMode', def.motionMode);
    def.haptics = PrefsStore.getBool('haptics', def.haptics);
    return def;
  }

  static settings(): AppSettings {
    return PrefsStore.cachedSettings;
  }

  /** 确保已生成并持久化 ≥30 字符的空降助手私人用户 ID（首次提交/投票/查看时按需初始化） */
  static ensureSponsorUserId(): string {
    const cur: string = PrefsStore.cachedSettings.sponsorUserId.trim();
    if (isValidSponsorUserId(cur)) {
      return cur;
    }
    const gen: string = generateSponsorUserId();
    const s: AppSettings = PrefsStore.settings();
    s.sponsorUserId = gen;
    PrefsStore.saveSettings(s);
    return gen;
  }

  private static serializeSettingsForDisk(settings: AppSettings, existingRawJson: string): string {
    const plainJson: string = JSON.stringify(settings);
    try {
      const diskObj = JSON.parse(plainJson) as Record<string, Object>;
      let existingObj: Record<string, Object> | null = null;
      if (existingRawJson.trim() !== '') {
        try {
          existingObj = JSON.parse(existingRawJson) as Record<string, Object>;
        } catch (_pe) {
          existingObj = null;
        }
      }
      const encField = (field: string, aad: string): void => {
        const val: string = typeof diskObj[field] === 'string' ? (diskObj[field] as string) : '';
        if (val === '') {
          return;
        }
        const enc: string | null = SecretVault.encryptString(val, aad);
        if (enc !== null) {
          diskObj[field] = enc;
          return;
        }
        const prevVal: string = existingObj !== null && typeof existingObj[field] === 'string'
          ? (existingObj[field] as string) : '';
        if (isVaultCiphertext(prevVal)) {
          diskObj[field] = prevVal;
        }
      };
      encField('webDavPass', VAULT_AAD_WEBDAV_PASS);
      encField('aiApiKey', VAULT_AAD_AI_API_KEY);
      encField('asrApiKey', VAULT_AAD_ASR_API_KEY);
      return JSON.stringify(diskObj);
    } catch (_e) {
      return plainJson;
    }
  }

  static saveSettings(next: AppSettings): void {
    next.hdsOn = next.materialQuality !== 'smooth';
    next.webDavAutoSync = next.webDavAutoSync === true;
    next.webDavPullOnStartup = next.webDavPullOnStartup === true;
    next.dockGlassStrength = normalizeDockGlassStrength(next.dockGlassStrength);
    next.glassDockOn = normalizeGlassRegionFlag(next.glassDockOn, GLASS_DOCK_ON_DEFAULT);
    next.glassTopBarOn = normalizeGlassRegionFlag(next.glassTopBarOn, GLASS_TOP_BAR_ON_DEFAULT);
    next.commentTouchLight = next.commentTouchLight === true;
    next.glassCommentOn = normalizeGlassRegionFlag(next.glassCommentOn, GLASS_COMMENT_ON_DEFAULT);
    next.glassSheetOn = normalizeGlassRegionFlag(next.glassSheetOn, GLASS_SHEET_ON_DEFAULT);
    next.glassStoryRailOn = normalizeGlassRegionFlag(next.glassStoryRailOn, GLASS_STORY_RAIL_ON_DEFAULT);
    next.commentSendImmersive = normalizeCommentSendImmersive(next.commentSendImmersive);
    next.floatingGlassInvertMode = normalizeFloatingGlassInvertMode(next.floatingGlassInvertMode);
    next.playerGlassTier = normalizePlayerGlassTier(next.playerGlassTier);
    next.dockWidth = normalizeDockWidth(next.dockWidth);
    next.dockAlwaysShow = next.dockAlwaysShow === true;
    next.dockAutoHide = resolveDockAutoHideFromAlwaysShow(next.dockAlwaysShow);
    next.dockBottomOffsetVp = normalizeDockBottomOffset(next.dockBottomOffsetVp);
    next.dockFollowSystemHeight = next.dockFollowSystemHeight === true;
    next.dockDynamicBadgeMode = normalizeDockDynamicBadgeMode(next.dockDynamicBadgeMode);
    next.tabletNavMode = normalizeTabletNavMode(next.tabletNavMode);
    const dockNorm: NormalizedDockLayout = next.dockCustomVersion >= DOCK_CUSTOM_VERSION_CURRENT
      ? normalizeDockLayoutV2(
        next.dockCapsuleItems,
        next.dockBottomSlots,
        next.dockTopItems,
        next.dockLabelMode,
        next.dockBarAlign
      )
      : migrateLegacyDockToV2(
        next.dockCapsuleItems,
        next.dockSlotOrder,
        next.dockSearchPos,
        next.dockStoryPos,
        next.dockBarAlign
      );
    next.dockCustomVersion = DOCK_CUSTOM_VERSION_CURRENT;
    next.dockCapsuleItems = dockNorm.capsuleItems;
    next.dockBottomSlots = dockNorm.bottomSlots;
    next.dockTopItems = dockNorm.topItems;
    next.dockLabelMode = dockNorm.labelMode;
    next.dockBarAlign = dockNorm.barAlign;
    next.dockSearchPos = dockNorm.searchPos;
    next.dockStoryPos = dockNorm.storyPos;
    next.dockSlotOrder = dockNorm.slotOrder;
    if (next.dockCustomOn) {
      next.listenEntryOn = isDockItemPlacedAnywhere('listen', next.dockCapsuleItems, next.dockBottomSlots, next.dockTopItems);
      next.storyEntryOn = isDockItemPlacedAnywhere('story', next.dockCapsuleItems, next.dockBottomSlots, next.dockTopItems);
      if (next.dockBarAlign === 'center' || next.dockBarAlign === 'split') {
        next.dockLayout = next.dockBarAlign;
      }
    }
    next.fontScale = normalizeFontScale(next.fontScale);
    next.uiScale = normalizeUiScale(next.uiScale);
    next.pcUiScale = normalizePcUiScale(next.pcUiScale);
    next.pcImmersiveTitleBar = next.pcImmersiveTitleBar !== false;
    next.homeColumns = next.homeLayout === 'grid3' ? 3 : (next.homeLayout === 'grid2' ? 2 : 1);
    next.defaultQuality = next.wifiQuality;
    next.dolbyVisionMode = normalizeDolbyVisionMode(next.dolbyVisionMode);
    next.sdrFullColorMode = normalizeSdrFullColorMode(next.sdrFullColorMode);
    next.reduceMotion = next.motionMode === MOTION_CLASSIC;
    next.animationSpeed = Motion.normalizeAnimSpeed(next.animationSpeed);
    next.autoStoryForPortraitVideo = next.storyAutoVertical;
    next.danmakuFontFamily = normalizeDanmakuFontFamily(next.danmakuFontFamily);
    next.danmakuCustomFontPath = next.danmakuCustomFontPath.trim();
    next.danmakuCustomFontName = next.danmakuCustomFontName.trim();
    if (next.danmakuFontFamily === 'custom' && next.danmakuCustomFontPath === '') {
      next.danmakuFontFamily = DANMAKU_FONT_DEFAULT;
    }
    next.storyRailLayout = normalizeStoryRailLayout(next.storyRailLayout);
    next.storyTapMode = normalizeStoryTapMode(next.storyTapMode);
    if (!storyHasGestureImmersiveEntry(next.storyTwoFingerImmersive, next.storyTapMode)) {
      next.storyHideImmersiveBtn = false;
    }
    next.storyCompleteMode = normalizeStoryCompleteMode(next.storyCompleteMode);
    next.playLoopMode = normalizePlayLoopMode(next.playLoopMode);
    next.playerSubRoutePlayMode = normalizePlayerSubRoutePlayMode(next.playerSubRoutePlayMode);
    if (next.speedLockHintMode !== 'pill_keep' && next.speedLockHintMode !== 'pill_auto_hide' && next.speedLockHintMode !== 'toast_only') {
      next.speedLockHintMode = next.speedLockPillAutoHide ? 'pill_auto_hide' : 'pill_keep';
    }
    next.speedLockPillAutoHide = next.speedLockHintMode === 'pill_auto_hide';
    if (next.speedLockUnlockMode !== 'slide_up' && next.speedLockUnlockMode !== 'slide_down') {
      next.speedLockUnlockMode = 'long_press';
    }
    next.volumeSlideSensitivity = normalizeVolumeSlideSensitivity(next.volumeSlideSensitivity);
    next.slideSeekStepSec = normalizeSlideSeekStepSec(next.slideSeekStepSec);
    next.seekPreviewStyle = normalizeSeekPreviewStyle(next.seekPreviewStyle);
    next.longPressHideControls = normalizeLongPressHideControls(next.longPressHideControls);
    next.longPressHudScalePct = normalizeLongPressHudScalePct(next.longPressHudScalePct);
    next.longPressHudAutoHideMode = normalizeLongPressHudAutoHideMode(next.longPressHudAutoHideMode);
    next.longPressHudAutoHideMs = normalizeLongPressHudAutoHideMs(next.longPressHudAutoHideMs);
    if (next.fullscreenClockMode !== 'controls_only' && next.fullscreenClockMode !== 'always') {
      next.fullscreenClockMode = 'off';
    }
    if (!next.fullscreenClockShowTime && !next.fullscreenClockShowBattery && !next.fullscreenClockShowNetwork) {
      next.fullscreenClockShowTime = true;
    }
    if (next.playerSubtitleBtnMode !== 'fullscreen' && next.playerSubtitleBtnMode !== 'has_sub' && next.playerSubtitleBtnMode !== 'off') {
      next.playerSubtitleBtnMode = 'all';
    }
    next.playerSubtitleBtnTapMode = next.playerSubtitleBtnTapMode === 'menu' ? 'menu' : 'toggle';
    next.playerAudioQuickTarget = normalizePlayerAudioQuickTarget(next.playerAudioQuickTarget);
    if (!next.rememberAudioOnlyMode) {
      PrefsStore.putBool('player_audio_only_remembered_v1', false);
    }
    next.playerLayout = normalizePlayerControlLayout(next.playerLayout);
    next.playerActionBar = normalizePlayerActionBarConfig(next.playerActionBar);
    next.pinchFullscreenMode = normalizePinchFullscreenMode(next.pinchFullscreenMode);
    next.accountBlockSyncMode = normalizeAccountBlockSyncMode(next.accountBlockSyncMode);
    next.localBlacklistSort = normalizeLocalBlacklistSort(next.localBlacklistSort);
    const prevLayoutMode: PlayerPanelLayoutMode = PrefsStore.cachedSettings.playerPanelLayoutMode;
    const prevDualBool: boolean = PrefsStore.cachedSettings.playerBottomDualColumn;
    if (next.playerPanelLayoutMode === prevLayoutMode && next.playerBottomDualColumn !== prevDualBool) {
      next.playerPanelLayoutMode = next.playerBottomDualColumn
        ? PLAYER_PANEL_LAYOUT_BOTTOM_DUAL
        : PLAYER_PANEL_LAYOUT_AUTO;
    } else {
      next.playerPanelLayoutMode = normalizePlayerPanelLayoutMode(
        next.playerPanelLayoutMode,
        next.playerBottomDualColumn
      );
    }
    next.playerBottomDualColumn = playerPanelLayoutModeToLegacyBool(next.playerPanelLayoutMode);
    next.playerWideSplitRatio = normalizeWideSplitRatio(next.playerWideSplitRatio);
    next.playerDualSplitRatio = normalizeDualSplitRatio(next.playerDualSplitRatio);
    next.subtitleFontSize = Math.max(11, Math.min(30, Math.round(next.subtitleFontSize)));
    next.secondarySubFontSize = Math.max(10, Math.min(24, Math.round(next.secondarySubFontSize)));
    next.secondarySubOpacity = Math.max(0.3, Math.min(1.0, next.secondarySubOpacity));
    next.subtitleSpacing = Math.max(0, Math.min(16, Math.round(next.subtitleSpacing)));
    next.subtitleBottomOffsetFs = Math.max(2, Math.min(45, Math.round(next.subtitleBottomOffsetFs)));
    next.subtitleBottomOffset = Math.max(2, Math.min(35, Math.round(next.subtitleBottomOffset)));
    if (next.subtitleHorizontalAlign !== 'left' && next.subtitleHorizontalAlign !== 'right') {
      next.subtitleHorizontalAlign = 'center';
    }
    next.subtitleMaxWidthPct = Math.max(50, Math.min(96, Math.round(next.subtitleMaxWidthPct)));
    if (next.subtitleFontWeight !== 'normal' && next.subtitleFontWeight !== 'bold') {
      next.subtitleFontWeight = 'medium';
    }
    if (!/^#[0-9a-fA-F]{6}$/.test(next.subtitleTextColor.trim())) {
      next.subtitleTextColor = '#FFFFFF';
    } else {
      next.subtitleTextColor = next.subtitleTextColor.trim().toUpperCase();
    }
    if (next.subtitleStrokeStyle !== 'none' && next.subtitleStrokeStyle !== 'outline') {
      next.subtitleStrokeStyle = 'shadow';
    }
    next.subtitleBgOpacity = Math.max(0, Math.min(0.95, next.subtitleBgOpacity));
    if (!/^#[0-9a-fA-F]{6}$/.test(next.subtitleBgColor.trim())) {
      next.subtitleBgColor = '#000000';
    } else {
      next.subtitleBgColor = next.subtitleBgColor.trim().toUpperCase();
    }
    next.subtitleBgRadius = Math.max(0, Math.min(18, Math.round(next.subtitleBgRadius)));
    next.subtitleOpacity = Math.max(0.4, Math.min(1.0, next.subtitleOpacity));
    next.itemEnterAnim = Motion.normalizeItemEnterAnim(next.itemEnterAnim);
    next.topBarMaskStyle = normalizeTopBarMaskStyle(next.topBarMaskStyle);
    next.topBarGlassMask = next.topBarMaskStyle !== 'none';
    next.topBarGlassMaskMigratedV2 = true;
    next.bottomBarMaskStyle = normalizeBottomBarMaskStyle(next.bottomBarMaskStyle);
    next.sponsorBlockServer = normalizeSponsorServer(next.sponsorBlockServer);
    next.sponsorUserId = next.sponsorUserId.trim();
    next.exitConfirmMode = normalizeExitConfirmMode(next.exitConfirmMode, next.exitConfirmDialog);
    next.exitConfirmDialog = next.exitConfirmMode === EXIT_CONFIRM_DIALOG;
    next.dynSwipeMode = normalizeDynamicSwipeMode(next.dynSwipeMode, next.dynSwipeDirectSwitch);
    next.dynSwipeDirectSwitch = next.dynSwipeMode === DYN_SWIPE_DIRECT;
    next.launchSplashIconMode = normalizeLaunchSplashIconMode(next.launchSplashIconMode);
    next.launchSplashCoverChoreo = normalizeLaunchSplashCoverChoreo(next.launchSplashCoverChoreo);
    next.homeBgMode = normalizeHomeBgMode(next.homeBgMode);
    next.homeBgLocalPath = normalizeHomeBgRelativePath(next.homeBgLocalPath);
    next.homeBgRandomPath = normalizeHomeBgRelativePath(next.homeBgRandomPath);
    next.homeBgColor = normalizeHomeBgColor(next.homeBgColor);
    next.homeBgOpacity = normalizeHomeBgOpacity(next.homeBgOpacity);
    next.homeBgDim = normalizeHomeBgDim(next.homeBgDim);
    next.homeBgPosX = normalizeHomeBgPosX(next.homeBgPosX);
    next.homeBgPosY = normalizeHomeBgPosY(next.homeBgPosY);
    next.homeRefreshRows = normalizeHomeRefreshRows(next.homeRefreshRows);
    if (!next.keepOldRcmdOnRefresh && next.homeRefreshDivider) {
      next.homeRefreshDivider = false;
    }
    next.homeCoverAspectRatio = normalizeHomeCoverAspectRatio(next.homeCoverAspectRatio);
    next.homeCoverMarginEnabled = next.homeCoverMarginEnabled === true;
    next.homeCoverMarginVp = normalizeHomeCoverMarginVp(next.homeCoverMarginVp);
    const saveCacheQn: number = Number.isFinite(next.defaultCacheQuality) ? Math.floor(next.defaultCacheQuality) : 0;
    next.defaultCacheQuality = (saveCacheQn === 127 || saveCacheQn === 126 || saveCacheQn === 125 ||
      saveCacheQn === 120 || saveCacheQn === 116 || saveCacheQn === 112 || saveCacheQn === 80 ||
      saveCacheQn === 74 || saveCacheQn === 64 || saveCacheQn === 32 || saveCacheQn === 16)
      ? saveCacheQn
      : 0;
    next.carAutoLargeScreen = normalizeCarAutoLargeScreen(next.carAutoLargeScreen);
    next.lockNonPlayerPortrait = normalizeLockNonPlayerPortrait(next.lockNonPlayerPortrait);
    next.bgOfflineDownload = normalizeBgOfflineDownload(next.bgOfflineDownload);
    next.offlinePlayExpandList = normalizeOfflinePlayExpandList(next.offlinePlayExpandList);
    next.clipboardLinkPromptScope = normalizeClipboardLinkPromptScope(next.clipboardLinkPromptScope);
    if (next.homeFilter !== undefined && next.homeFilter !== null) {
      const cleanProfiles: HomeFilterProfile[] = normalizeHomeFilterProfiles(next.homeFilter.savedProfiles as Object);
      next.homeFilter.savedProfiles = cleanProfiles;
      next.homeFilter.activeProfileId = resolveValidActiveProfileId(
        next.homeFilter.activeProfileId as Object,
        cleanProfiles
      );
    }
    next.commentFoldLines = normalizeCommentFoldLines(next.commentFoldLines);
    next.commentSubPreviewCount = normalizeCommentSubPreviewCount(next.commentSubPreviewCount);
    next.commentCardSpacing = normalizeCommentCardSpacing(next.commentCardSpacing);
    next.playerInfoBoxStyle = normalizePlayerInfoBoxStyle(next.playerInfoBoxStyle);
    next.playerPanelTopRounded = normalizePlayerPanelTopRounded(next.playerPanelTopRounded);
    next.commentCopyMode = normalizeCommentCopyMode(next.commentCopyMode);
    next.mainCommentInputMode = normalizeMainCommentInputMode(next.mainCommentInputMode);
    next.subReplyInputMode = normalizeSubReplyInputMode(next.subReplyInputMode);
    next.subReplySortMode = normalizeSubReplySortMode(next.subReplySortMode);
    next.mineShortcuts = normalizeMineShortcuts(next.mineShortcuts);
    next.mineModules = normalizeMineModules(next.mineModules);
    next.searchLandingOrder = normalizeSearchLandingOrder(next.searchLandingOrder);
    next.listenPlaylistOrder = normalizeListenPlaylistOrder(next.listenPlaylistOrder);
    next.homeTabs = normalizeHomeTabs(next.homeTabs);
    next.homeZonePinned = normalizeHomeZonePinned(next.homeZonePinned);
    next.liveAreaOrder = normalizeLiveAreaOrder(next.liveAreaOrder);
    next.defaultHomeTab = resolveEffectiveHomeTab(next.defaultHomeTab, next.homeTabs);
    next.audioMiniRightYRatio = Number.isFinite(next.audioMiniRightYRatio)
      ? Math.max(0, Math.min(1, Math.round(next.audioMiniRightYRatio * 1000) / 1000))
      : 0.12;
    SponsorBlockApi.setServerUrl(next.sponsorBlockServer);
    const serialized: string = JSON.stringify(next);
    // 生成全新对象引用，确保所有页面 `@State cfg = PrefsStore.settings()` 严格触发 ArkUI 状态刷新
    try {
      PrefsStore.cachedSettings = JSON.parse(serialized) as AppSettings;
    } catch (_e) {
      PrefsStore.cachedSettings = next;
    }
    PrefsStore.putBool('migrated_dafeiyu_banner_off_v1', true);
    PrefsStore.putBool('migrated_subtitle_btn_all_v1', true);
    PrefsStore.putBool('migrated_mine_history_module_v1', true);
    PrefsStore.putBool(SUB_REPLY_SHOW_ROOT_MIGRATION_KEY, true);
    PrefsStore.putBool(PLAYER_INTRO_WRAP_CHIPS_MIGRATION_KEY, true);
    PrefsStore.putBool(STORY_CARD_HERO_MIGRATION_KEY, true);
    PrefsStore.putStr(SETTINGS_JSON_KEY, PrefsStore.serializeSettingsForDisk(next, PrefsStore.getStr(SETTINGS_JSON_KEY, '')));
    PrefsStore.flushPrefSync();
    PrefsStore.syncRuntimeAppStorage(PrefsStore.cachedSettings);
  }

  static setCommentEnterToSend(sendOnEnter: boolean): void {
    const s: AppSettings = PrefsStore.settings();
    if (s.commentEnterToSend === sendOnEnter) {
      AppStorage.setOrCreate('commentEnterToSend', sendOnEnter);
      return;
    }
    s.commentEnterToSend = sendOnEnter;
    PrefsStore.saveSettings(s);
  }

  static setPlayerSeasonShowPreview(showPreview: boolean): void {
    const s: AppSettings = PrefsStore.settings();
    if (s.playerSeasonShowPreview === showPreview) {
      AppStorage.setOrCreate(StorageKeys.PLAYER_SEASON_SHOW_PREVIEW, showPreview);
      return;
    }
    s.playerSeasonShowPreview = showPreview;
    PrefsStore.saveSettings(s);
  }

  static setPlayerIntroWrapChips(wrapChips: boolean): void {
    const s: AppSettings = PrefsStore.settings();
    if (s.playerIntroWrapChips === wrapChips) {
      AppStorage.setOrCreate(StorageKeys.PLAYER_INTRO_WRAP_CHIPS, wrapChips);
      return;
    }
    s.playerIntroWrapChips = wrapChips;
    PrefsStore.saveSettings(s);
  }

  static setPlayerIntroCollapseChips(collapseChips: boolean): void {
    const s: AppSettings = PrefsStore.settings();
    if (s.playerIntroCollapseChips === collapseChips) {
      AppStorage.setOrCreate(StorageKeys.PLAYER_INTRO_COLLAPSE_CHIPS, collapseChips);
      return;
    }
    s.playerIntroCollapseChips = collapseChips;
    PrefsStore.saveSettings(s);
  }

  static setPlayerIntroCollapseChapters(collapseChapters: boolean): void {
    const s: AppSettings = PrefsStore.settings();
    if (s.playerIntroCollapseChapters === collapseChapters) {
      AppStorage.setOrCreate(StorageKeys.PLAYER_INTRO_COLLAPSE_CHAPTERS, collapseChapters);
      return;
    }
    s.playerIntroCollapseChapters = collapseChapters;
    PrefsStore.saveSettings(s);
  }

  static setShowVideoTags(showTags: boolean): void {
    const s: AppSettings = PrefsStore.settings();
    if (s.showVideoTags === showTags) {
      AppStorage.setOrCreate(StorageKeys.SHOW_VIDEO_TAGS, showTags);
      return;
    }
    s.showVideoTags = showTags;
    PrefsStore.saveSettings(s);
  }

  static setShowVideoBgmEntry(showBgm: boolean): void {
    const s: AppSettings = PrefsStore.settings();
    if (s.showVideoBgmEntry === showBgm) {
      AppStorage.setOrCreate(StorageKeys.SHOW_VIDEO_BGM_ENTRY, showBgm);
      return;
    }
    s.showVideoBgmEntry = showBgm;
    PrefsStore.saveSettings(s);
  }

  static setAutoSaveCacheToGallery(enabled: boolean): void {
    const next: boolean = normalizeAutoSaveCacheToGallery(enabled);
    const s: AppSettings = PrefsStore.settings();
    if (s.autoSaveCacheToGallery === next) {
      AppStorage.setOrCreate(StorageKeys.AUTO_SAVE_CACHE_TO_GALLERY, next);
      return;
    }
    s.autoSaveCacheToGallery = next;
    PrefsStore.saveSettings(s);
  }

  static setBgOfflineDownload(enabled: boolean): void {
    const next: boolean = normalizeBgOfflineDownload(enabled);
    const s: AppSettings = PrefsStore.settings();
    if (s.bgOfflineDownload === next) {
      AppStorage.setOrCreate(StorageKeys.BG_OFFLINE_DOWNLOAD, next);
      return;
    }
    s.bgOfflineDownload = next;
    PrefsStore.saveSettings(s);
  }

  static setOfflinePlayExpandList(enabled: boolean): void {
    const next: boolean = normalizeOfflinePlayExpandList(enabled);
    const s: AppSettings = PrefsStore.settings();
    if (s.offlinePlayExpandList === next) {
      AppStorage.setOrCreate(StorageKeys.OFFLINE_PLAY_EXPAND_LIST, next);
      return;
    }
    s.offlinePlayExpandList = next;
    PrefsStore.saveSettings(s);
  }

  static setSubtitleOn(enabled: boolean): void {
    const s: AppSettings = PrefsStore.settings();
    if (s.subtitleOn === enabled) {
      return;
    }
    s.subtitleOn = enabled;
    PrefsStore.saveSettings(s);
  }

  static setStoryPureShowDanmaku(enabled: boolean): void {
    const s: AppSettings = PrefsStore.settings();
    if (s.storyPureShowDanmaku === enabled) {
      AppStorage.setOrCreate(StorageKeys.STORY_PURE_SHOW_DANMAKU, enabled);
      return;
    }
    s.storyPureShowDanmaku = enabled;
    PrefsStore.saveSettings(s);
  }

  static setStorySubtitleOn(enabled: boolean): void {
    const s: AppSettings = PrefsStore.settings();
    if (s.storySubtitleOn === enabled) {
      AppStorage.setOrCreate(StorageKeys.STORY_SUBTITLE_ON, enabled);
      return;
    }
    s.storySubtitleOn = enabled;
    PrefsStore.saveSettings(s);
  }

  static setKeepScreenOn(enabled: boolean): void {
    const s: AppSettings = PrefsStore.settings();
    if (s.keepScreenOn === enabled) {
      AppStorage.setOrCreate(StorageKeys.KEEP_SCREEN_ON, enabled);
      return;
    }
    s.keepScreenOn = enabled;
    PrefsStore.saveSettings(s);
  }

  static setPlayerToastHintsOn(enabled: boolean): void {
    const safe: boolean = normalizePlayerToastHintsOn(enabled);
    const s: AppSettings = PrefsStore.settings();
    if (s.playerToastHintsOn === safe) {
      AppStorage.setOrCreate(StorageKeys.PLAYER_TOAST_HINTS_ON, safe);
      return;
    }
    s.playerToastHintsOn = safe;
    PrefsStore.saveSettings(s);
  }

  static setStoryCompleteMode(mode: string): void {
    const safe: string = normalizeStoryCompleteMode(mode);
    const s: AppSettings = PrefsStore.settings();
    if (s.storyCompleteMode === safe) {
      AppStorage.setOrCreate(StorageKeys.STORY_COMPLETE_MODE, safe);
      return;
    }
    s.storyCompleteMode = safe;
    PrefsStore.saveSettings(s);
  }

  static setStoryTapMode(mode: string): void {
    const safe: StoryTapMode = normalizeStoryTapMode(mode);
    const s: AppSettings = PrefsStore.settings();
    if (s.storyTapMode === safe) {
      AppStorage.setOrCreate(StorageKeys.STORY_TAP_MODE, safe);
      return;
    }
    s.storyTapMode = safe;
    PrefsStore.saveSettings(s);
  }

  static setAutoPlayNext(enabled: boolean): void {
    const safe: boolean = enabled === true;
    const s: AppSettings = PrefsStore.settings();
    if (s.autoPlayNext === safe) {
      AppStorage.setOrCreate(StorageKeys.AUTO_PLAY_NEXT, safe);
      return;
    }
    s.autoPlayNext = safe;
    PrefsStore.saveSettings(s);
  }

  static setPortraitFsNoAutoNextRelated(enabled: boolean): void {
    const safe: boolean = enabled === true;
    const s: AppSettings = PrefsStore.settings();
    const nextStoryMode: string = storyResolveModeForPortraitFsNoAutoNextToggle(s.storyCompleteMode, safe);
    if (s.portraitFsNoAutoNextRelated === safe && s.storyCompleteMode === nextStoryMode) {
      AppStorage.setOrCreate(StorageKeys.PORTRAIT_FS_NO_AUTO_NEXT_RELATED, safe);
      AppStorage.setOrCreate(StorageKeys.STORY_COMPLETE_MODE, nextStoryMode);
      return;
    }
    s.portraitFsNoAutoNextRelated = safe;
    s.storyCompleteMode = nextStoryMode;
    PrefsStore.saveSettings(s);
  }

  static setPauseAutoNextOnComments(enabled: boolean): void {
    const safe: boolean = enabled === true;
    const s: AppSettings = PrefsStore.settings();
    if (s.pauseAutoNextOnComments === safe) {
      AppStorage.setOrCreate(StorageKeys.PAUSE_AUTO_NEXT_ON_COMMENTS, safe);
      return;
    }
    s.pauseAutoNextOnComments = safe;
    PrefsStore.saveSettings(s);
  }

  static setShowControlsOnAutoPlay(enabled: boolean): void {
    const safe: boolean = normalizeShowControlsOnAutoPlay(enabled);
    const s: AppSettings = PrefsStore.settings();
    if (s.showControlsOnAutoPlay === safe) {
      AppStorage.setOrCreate(StorageKeys.SHOW_CONTROLS_ON_AUTO_PLAY, safe);
      return;
    }
    s.showControlsOnAutoPlay = safe;
    PrefsStore.saveSettings(s);
  }

  static setPlayerShowCover(enabled: boolean): void {
    const safe: boolean = normalizePlayerShowCover(enabled);
    const s: AppSettings = PrefsStore.settings();
    if (s.playerShowCover === safe) {
      AppStorage.setOrCreate(StorageKeys.PLAYER_SHOW_COVER, safe);
      return;
    }
    s.playerShowCover = safe;
    PrefsStore.saveSettings(s);
  }

  static saveAudioMiniRightYRatio(ratio: number): void {
    const safe: number = Number.isFinite(ratio) ? Math.max(0, Math.min(1, ratio)) : 0.12;
    const rounded: number = Math.round(safe * 1000) / 1000;
    const s: AppSettings = PrefsStore.cachedSettings;
    s.audioMiniRightYRatio = rounded;
    AppStorage.setOrCreate(StorageKeys.AUDIO_MINI_RIGHT_Y_RATIO, rounded);
    PrefsStore.putStr(SETTINGS_JSON_KEY, JSON.stringify(s));
    PrefsStore.flushPrefSync();
  }

  private static pcImmersiveTitleBarHook: ((enabled: boolean) => void) | null = null;

  static setPcImmersiveTitleBarHook(fn: ((enabled: boolean) => void) | null): void {
    PrefsStore.pcImmersiveTitleBarHook = fn;
  }

  /** 将全部影响全局 UI 的设置实时广播至 AppStorage，免重启秒生效 */
  static syncRuntimeAppStorage(cfg: AppSettings): void {
    Haptics.enabled = cfg.haptics;
    AppStorage.setOrCreate('webDavPullOnStartup', cfg.webDavPullOnStartup);
    AppStorage.setOrCreate(StorageKeys.BRIGHTNESS_HAPTICS, cfg.brightnessHaptics);
    AppStorage.setOrCreate(StorageKeys.SEEK_HAPTICS, cfg.seekHaptics);
    AppStorage.setOrCreate(StorageKeys.VOLUME_SLIDE_SENSITIVITY, normalizeVolumeSlideSensitivity(cfg.volumeSlideSensitivity));
    DisplayScale.syncFromSettings(cfg.fontScale, cfg.uiScale, cfg.pcUiScale);
    AppStorage.setOrCreate('fontScale', cfg.fontScale);
    AppStorage.setOrCreate('uiScale', cfg.uiScale);
    AppStorage.setOrCreate(StorageKeys.PC_UI_SCALE, cfg.pcUiScale);
    AppStorage.setOrCreate(StorageKeys.PC_IMMERSIVE_TITLE_BAR, cfg.pcImmersiveTitleBar);
    if (PrefsStore.pcImmersiveTitleBarHook !== null) {
      PrefsStore.pcImmersiveTitleBarHook(cfg.pcImmersiveTitleBar);
    }
    AppStorage.setOrCreate('hdsOn', cfg.hdsOn);
    AppStorage.setOrCreate('materialQuality', cfg.materialQuality);
    AppStorage.setOrCreate('dockGlassStrength', normalizeDockGlassStrength(cfg.dockGlassStrength));
    const resolvedGlassDockOn: boolean = normalizeGlassRegionFlag(cfg.glassDockOn, GLASS_DOCK_ON_DEFAULT);
    const resolvedGlassTopBarOn: boolean = normalizeGlassRegionFlag(cfg.glassTopBarOn, GLASS_TOP_BAR_ON_DEFAULT);
    const resolvedGlassCommentOn: boolean = normalizeGlassRegionFlag(cfg.glassCommentOn, GLASS_COMMENT_ON_DEFAULT);
    const resolvedGlassSheetOn: boolean = normalizeGlassRegionFlag(cfg.glassSheetOn, GLASS_SHEET_ON_DEFAULT);
    const resolvedGlassStoryRailOn: boolean = normalizeGlassRegionFlag(cfg.glassStoryRailOn, GLASS_STORY_RAIL_ON_DEFAULT);
    AppStorage.setOrCreate(StorageKeys.GLASS_DOCK_ON, resolvedGlassDockOn);
    AppStorage.setOrCreate(StorageKeys.GLASS_TOP_BAR_ON, resolvedGlassTopBarOn);
    AppStorage.setOrCreate(StorageKeys.COMMENT_TOUCH_LIGHT, cfg.commentTouchLight === true);
    AppStorage.setOrCreate(StorageKeys.GLASS_COMMENT_ON, resolvedGlassCommentOn);
    AppStorage.setOrCreate(StorageKeys.GLASS_SHEET_ON, resolvedGlassSheetOn);
    AppStorage.setOrCreate(StorageKeys.GLASS_STORY_RAIL_ON, resolvedGlassStoryRailOn);
    AppStorage.setOrCreate('motionMode', cfg.motionMode);
    AppStorage.setOrCreate('animationSpeed', Motion.normalizeAnimSpeed(cfg.animationSpeed));
    AppStorage.setOrCreate('longTakeTransitionOn', cfg.longTakeTransitionOn);
    AppStorage.setOrCreate(StorageKeys.STORY_CARD_HERO_TRANSITION, cfg.storyCardHeroTransition);
    AppStorage.setOrCreate('itemEnterAnim', Motion.normalizeItemEnterAnim(cfg.itemEnterAnim));
    AppStorage.setOrCreate('homeLayout', cfg.homeLayout);
    AppStorage.setOrCreate('homeColumns', cfg.homeColumns);
    AppStorage.setOrCreate('homeSwipeMode', cfg.homeSwipeMode);
    const normalizedHomeTabs: HomeTabId[] = normalizeHomeTabs(cfg.homeTabs);
    AppStorage.setOrCreate(StorageKeys.HOME_TABS_KEY, serializeHomeTabs(normalizedHomeTabs));
    AppStorage.setOrCreate(StorageKeys.HOME_ZONE_PINNED_KEY, serializeHomeZonePinned(cfg.homeZonePinned));
    AppStorage.setOrCreate(StorageKeys.HOME_LIVE_AREA_ORDER_KEY, serializeLiveAreaOrder(cfg.liveAreaOrder));
    const curHomeActive: string | undefined = AppStorage.get<string>('homeActiveTab');
    if (curHomeActive !== undefined && curHomeActive !== '') {
      const resolvedActive: HomeTabId = resolveEffectiveHomeTab(curHomeActive, normalizedHomeTabs);
      if (resolvedActive !== curHomeActive) {
        AppStorage.setOrCreate('homeActiveTab', resolvedActive);
      }
    }
    AppStorage.setOrCreate('topBarWidth', cfg.topBarWidth);
    AppStorage.setOrCreate('topBarAutoHide', cfg.topBarAutoHide);
    if (!cfg.topBarAutoHide) {
      AppStorage.setOrCreate('topBarHidden', false);
    }
    AppStorage.setOrCreate('dockWidth', cfg.dockWidth);
    AppStorage.setOrCreate('dockLayout', cfg.dockLayout);
    const resolvedDockAlwaysShow: boolean = cfg.dockAlwaysShow === true;
    const resolvedDockAutoHide: boolean = resolveDockAutoHideFromAlwaysShow(resolvedDockAlwaysShow);
    AppStorage.setOrCreate('dockAutoHide', resolvedDockAutoHide);
    AppStorage.setOrCreate(StorageKeys.DOCK_ALWAYS_SHOW, resolvedDockAlwaysShow);
    AppStorage.setOrCreate(StorageKeys.DOCK_ACTIVE_BG, cfg.dockActiveBg);
    AppStorage.setOrCreate(StorageKeys.DOCK_BOTTOM_OFFSET_VP, normalizeDockBottomOffset(cfg.dockBottomOffsetVp));
    AppStorage.setOrCreate(StorageKeys.DOCK_FOLLOW_SYSTEM_SCALE, cfg.dockFollowSystemScale);
    AppStorage.setOrCreate(StorageKeys.DOCK_FOLLOW_SYSTEM_HEIGHT, cfg.dockFollowSystemHeight === true);
    AppStorage.setOrCreate(
      StorageKeys.DOCK_DYNAMIC_BADGE_MODE,
      normalizeDockDynamicBadgeMode(cfg.dockDynamicBadgeMode)
    );
    const normTabletNav: TabletNavMode = normalizeTabletNavMode(cfg.tabletNavMode);
    AppStorage.setOrCreate(StorageKeys.TABLET_NAV_MODE, normTabletNav);
    if (normTabletNav === TABLET_NAV_MODE_DEFAULT) {
      AppStorage.setOrCreate(StorageKeys.TABLET_NAV_COLLAPSED, false);
    }
    const dockNorm: NormalizedDockLayout = normalizeDockLayoutV2(
      cfg.dockCapsuleItems,
      cfg.dockBottomSlots,
      cfg.dockTopItems,
      cfg.dockLabelMode,
      cfg.dockBarAlign
    );
    AppStorage.setOrCreate('dockCustomOn', cfg.dockCustomOn);
    AppStorage.setOrCreate('dockSearchPos', dockNorm.searchPos);
    AppStorage.setOrCreate('dockStoryPos', dockNorm.storyPos);
    AppStorage.setOrCreate('dockBarAlign', dockNorm.barAlign);
    AppStorage.setOrCreate('dockCapsuleItemsKey', dockNorm.capsuleItems.join(','));
    AppStorage.setOrCreate('dockSlotOrderKey', dockNorm.slotOrder.join(','));
    AppStorage.setOrCreate('dockBottomSlotsKey', dockNorm.bottomSlots.join(','));
    AppStorage.setOrCreate('dockTopItemsKey', dockNorm.topItems.join(','));
    AppStorage.setOrCreate('dockLabelMode', dockNorm.labelMode);
    AppStorage.setOrCreate('dockCustomSmartGrip', cfg.dockCustomSmartGrip);
    if (!resolvedDockAutoHide) {
      AppStorage.setOrCreate('dockHidden', false);
    }
    AppStorage.setOrCreate('storyEntryOn', cfg.storyEntryOn);
    AppStorage.setOrCreate('swapSearchStoryBtn', cfg.swapSearchStoryBtn);
    AppStorage.setOrCreate('listenEntryOn', cfg.listenEntryOn);
    AppStorage.setOrCreate(StorageKeys.AUDIO_MINI_RIGHT_MODE, cfg.audioMiniRightMode);
    AppStorage.setOrCreate(StorageKeys.AUDIO_MINI_RIGHT_Y_RATIO, cfg.audioMiniRightYRatio);
    AppStorage.setOrCreate(StorageKeys.AUDIO_MINI_EXPAND_ANIM_ON, cfg.audioMiniExpandAnimOn);
    AppStorage.setOrCreate('audioQualityPref', cfg.audioQualityPref);
    AppStorage.setOrCreate('immersiveCoverOn', cfg.immersiveCoverOn);
    AppStorage.setOrCreate('immersiveCoverAutoPlay', cfg.immersiveCoverAutoPlay);
    AppStorage.setOrCreate('immersiveCoverInterestRandom', cfg.immersiveCoverInterestRandom);
    AppStorage.setOrCreate(StorageKeys.HOME_BG_MODE, normalizeHomeBgMode(cfg.homeBgMode));
    AppStorage.setOrCreate(StorageKeys.HOME_BG_LOCAL_PATH, normalizeHomeBgRelativePath(cfg.homeBgLocalPath));
    AppStorage.setOrCreate(StorageKeys.HOME_BG_RANDOM_PATH, normalizeHomeBgRelativePath(cfg.homeBgRandomPath));
    AppStorage.setOrCreate(StorageKeys.HOME_BG_COLOR, normalizeHomeBgColor(cfg.homeBgColor));
    AppStorage.setOrCreate(StorageKeys.HOME_BG_OPACITY, normalizeHomeBgOpacity(cfg.homeBgOpacity));
    AppStorage.setOrCreate(StorageKeys.HOME_BG_DIM, normalizeHomeBgDim(cfg.homeBgDim));
    AppStorage.setOrCreate(StorageKeys.HOME_BG_POS_X, normalizeHomeBgPosX(cfg.homeBgPosX));
    AppStorage.setOrCreate(StorageKeys.HOME_BG_POS_Y, normalizeHomeBgPosY(cfg.homeBgPosY));
    AppStorage.setOrCreate('dynLayout', cfg.dynLayout);
    AppStorage.setOrCreate('dynShowUpBar', cfg.dynShowUpBar);
    const resolvedDynSwipeMode: DynamicSwipeMode = normalizeDynamicSwipeMode(cfg.dynSwipeMode, cfg.dynSwipeDirectSwitch);
    AppStorage.setOrCreate(StorageKeys.DYN_SWIPE_MODE, resolvedDynSwipeMode);
    AppStorage.setOrCreate('dynSwipeDirectSwitch', resolvedDynSwipeMode === DYN_SWIPE_DIRECT);
    AppStorage.setOrCreate(StorageKeys.DYN_DETAIL_TOP_BAR_AUTO_HIDE, cfg.dynDetailTopBarAutoHide);
    AppStorage.setOrCreate(StorageKeys.BLOCK_DYN_LIVE, cfg.blockDynLive);
    AppStorage.setOrCreate(StorageKeys.DYN_LOTTERY_FILTER_MODE, normalizeDynLotteryFilterMode(cfg.dynLotteryFilterMode));
    AppStorage.setOrCreate(StorageKeys.BLOCK_SOFT_AD_DYN, cfg.blockSoftAdDyn);
    AppStorage.setOrCreate(StorageKeys.BLOCK_SOFT_AD_COMMENT, cfg.blockSoftAdComment);
    AppStorage.setOrCreate('showVipBadge', cfg.showVipBadge);
    AppStorage.setOrCreate(StorageKeys.AUTO_CHECK_UPDATE, cfg.autoCheckUpdate);
    AppStorage.setOrCreate(
      StorageKeys.LAUNCH_SPLASH_ICON_MODE,
      normalizeLaunchSplashIconMode(cfg.launchSplashIconMode)
    );
    AppStorage.setOrCreate(
      StorageKeys.LAUNCH_SPLASH_COVER_CHOREO,
      normalizeLaunchSplashCoverChoreo(cfg.launchSplashCoverChoreo)
    );
    AppStorage.setOrCreate('simpleSettingsMode', cfg.simpleSettingsMode);
    AppStorage.setOrCreate('simpleMineShowMessage', cfg.simpleMineVisibleIds.indexOf('mine_message') >= 0);
    AppStorage.setOrCreate(StorageKeys.MINE_SHORTCUTS_KEY, normalizeMineShortcuts(cfg.mineShortcuts).join(','));
    AppStorage.setOrCreate('showRcmdReason', cfg.showRcmdReason);
    AppStorage.setOrCreate(StorageKeys.SHOW_COVER_VIEW_COUNT, cfg.showCoverViewCount);
    AppStorage.setOrCreate(StorageKeys.SHOW_COVER_PUB_TIME, cfg.showCoverPubTime);
    AppStorage.setOrCreate(StorageKeys.GUEST_RCMD_MODE, cfg.guestRcmdMode);
    AppStorage.setOrCreate('showAiContentLabel', cfg.showAiContentLabel);
    AppStorage.setOrCreate('pureBlackDark', cfg.pureBlackDark);
    AppStorage.setOrCreate('darkCoverDim', cfg.darkCoverDim);
    const resolvedMaskStyle: TopBarMaskStyle = normalizeTopBarMaskStyle(cfg.topBarMaskStyle);
    const resolvedBottomMaskStyle: BottomBarMaskStyle = normalizeBottomBarMaskStyle(cfg.bottomBarMaskStyle);
    AppStorage.setOrCreate('topBarMaskStyle', resolvedMaskStyle);
    AppStorage.setOrCreate('topBarGlassMask', resolvedMaskStyle !== 'none');
    AppStorage.setOrCreate(StorageKeys.BOTTOM_BAR_MASK_STYLE, resolvedBottomMaskStyle);
    AppStorage.setOrCreate('upSpaceImmersive', cfg.upSpaceImmersive);
    AppStorage.setOrCreate('playerPanelImmersive', cfg.playerPanelImmersive);
    AppStorage.setOrCreate('playerControlsImmersive', cfg.playerControlsImmersive);
    const resolvedFloatingGlassInvertMode: FloatingGlassInvertMode =
      normalizeFloatingGlassInvertMode(cfg.floatingGlassInvertMode);
    AppStorage.setOrCreate(StorageKeys.FLOATING_GLASS_INVERT_MODE, resolvedFloatingGlassInvertMode);
    const resolvedPlayerGlassTier: PlayerGlassTier = normalizePlayerGlassTier(cfg.playerGlassTier);
    AppStorage.setOrCreate(StorageKeys.PLAYER_GLASS_TIER, resolvedPlayerGlassTier);
    AppStorage.setOrCreate('danmakuComposeImmersive', cfg.danmakuComposeImmersive);
    AppStorage.setOrCreate(StorageKeys.COMMENT_SEND_IMMERSIVE, normalizeCommentSendImmersive(cfg.commentSendImmersive));
    AppStorage.setOrCreate(StorageKeys.PIP_HIDE_DANMAKU, cfg.pipHideDanmaku);
    const resolvedPanelLayoutMode: PlayerPanelLayoutMode = normalizePlayerPanelLayoutMode(
      cfg.playerPanelLayoutMode,
      cfg.playerBottomDualColumn
    );
    AppStorage.setOrCreate(StorageKeys.PLAYER_PANEL_LAYOUT_MODE, resolvedPanelLayoutMode);
    AppStorage.setOrCreate('playerBottomDualColumn', playerPanelLayoutModeToLegacyBool(resolvedPanelLayoutMode));
    AppStorage.setOrCreate(StorageKeys.CAR_AUTO_LARGE_SCREEN, normalizeCarAutoLargeScreen(cfg.carAutoLargeScreen));
    AppStorage.setOrCreate(
      StorageKeys.LOCK_NON_PLAYER_PORTRAIT,
      normalizeLockNonPlayerPortrait(cfg.lockNonPlayerPortrait)
    );
    AppStorage.setOrCreate('playerWideSplitRatio', normalizeWideSplitRatio(cfg.playerWideSplitRatio));
    AppStorage.setOrCreate(StorageKeys.PLAYER_SPLIT_DRAG_RESIZE_ON, cfg.playerSplitDragResizeOn);
    AppStorage.setOrCreate(StorageKeys.PLAYER_DUAL_SPLIT_RATIO, normalizeDualSplitRatio(cfg.playerDualSplitRatio));
    AppStorage.setOrCreate(StorageKeys.PORTRAIT_VIDEO_PULL_EXPAND, cfg.portraitVideoPullExpand);
    AppStorage.setOrCreate(StorageKeys.PORTRAIT_VIDEO_DEFAULT_EXPAND, cfg.portraitVideoDefaultExpand);
    AppStorage.setOrCreate(StorageKeys.PLAYER_COMMENT_SWIPE_COLLAPSE, cfg.playerCommentSwipeCollapse);
    AppStorage.setOrCreate(
      StorageKeys.PLAYER_COMMENT_SWIPE_FREE_DOCK,
      normalizeCommentSwipeFreeDock(cfg.playerCommentSwipeFreeDock)
    );
    AppStorage.setOrCreate(StorageKeys.PLAYER_HIDE_STATUS_BAR, cfg.playerHideStatusBar);
    AppStorage.setOrCreate(StorageKeys.PLAYER_NON_FS_FILL_ADAPTIVE, cfg.playerNonFsFillAdaptive);
    AppStorage.setOrCreate(StorageKeys.PLAYER_LANDSCAPE_FS_FILL_KEEP_FIT, cfg.playerLandscapeFsFillKeepFit);
    AppStorage.setOrCreate(StorageKeys.PLAYER_SEASON_SHOW_PREVIEW, cfg.playerSeasonShowPreview);
    AppStorage.setOrCreate(StorageKeys.PLAYER_INFO_BOX_STYLE, normalizePlayerInfoBoxStyle(cfg.playerInfoBoxStyle));
    AppStorage.setOrCreate(
      StorageKeys.PLAYER_PANEL_TOP_ROUNDED,
      normalizePlayerPanelTopRounded(cfg.playerPanelTopRounded)
    );
    AppStorage.setOrCreate(StorageKeys.SHOW_VIDEO_BGM_ENTRY, cfg.showVideoBgmEntry);
    AppStorage.setOrCreate(StorageKeys.PLAYER_INTRO_WRAP_CHIPS, cfg.playerIntroWrapChips);
    AppStorage.setOrCreate(StorageKeys.PLAYER_INTRO_COLLAPSE_CHIPS, cfg.playerIntroCollapseChips);
    AppStorage.setOrCreate(StorageKeys.PLAYER_INTRO_COLLAPSE_CHAPTERS, cfg.playerIntroCollapseChapters);
    AppStorage.setOrCreate(StorageKeys.SHOW_VIDEO_TAGS, cfg.showVideoTags);
    AppStorage.setOrCreate(StorageKeys.KEEP_SCREEN_ON, cfg.keepScreenOn);
    AppStorage.setOrCreate(StorageKeys.PLAYER_TOAST_HINTS_ON, normalizePlayerToastHintsOn(cfg.playerToastHintsOn));
    AppStorage.setOrCreate(
      StorageKeys.SHOW_CONTROLS_ON_AUTO_PLAY,
      normalizeShowControlsOnAutoPlay(cfg.showControlsOnAutoPlay)
    );
    AppStorage.setOrCreate(
      StorageKeys.PLAYER_SHOW_COVER,
      normalizePlayerShowCover(cfg.playerShowCover)
    );
    AppStorage.setOrCreate(StorageKeys.SPONSOR_SHOW_BAR_SEGMENTS, cfg.sponsorShowBarSegments);
    AppStorage.setOrCreate(StorageKeys.SPONSOR_SKIP_FADE_ON, cfg.sponsorSkipFadeOn);
    AppStorage.setOrCreate(
      StorageKeys.AUTO_SAVE_CACHE_TO_GALLERY,
      normalizeAutoSaveCacheToGallery(cfg.autoSaveCacheToGallery)
    );
    AppStorage.setOrCreate(
      StorageKeys.BG_OFFLINE_DOWNLOAD,
      normalizeBgOfflineDownload(cfg.bgOfflineDownload)
    );
    AppStorage.setOrCreate(
      StorageKeys.OFFLINE_PLAY_EXPAND_LIST,
      normalizeOfflinePlayExpandList(cfg.offlinePlayExpandList)
    );
    AppStorage.setOrCreate(StorageKeys.CLIPBOARD_LINK_PROMPT, cfg.clipboardLinkPrompt);
    AppStorage.setOrCreate(
      StorageKeys.CLIPBOARD_LINK_PROMPT_SCOPE,
      normalizeClipboardLinkPromptScope(cfg.clipboardLinkPromptScope)
    );
    AppStorage.setOrCreate(StorageKeys.WIDGET_DATA_SOURCE, normalizeWidgetDataSource(cfg.widgetDataSource));
    AppStorage.setOrCreate('centerPlayBtn', cfg.centerPlayBtn);
    AppStorage.setOrCreate('centerPlayBtnMinimal', cfg.centerPlayBtnMinimal);
    AppStorage.setOrCreate('doubleTapSilentPause', cfg.doubleTapSilentPause);
    AppStorage.setOrCreate('hiddenBottomProgress', cfg.hiddenBottomProgress);
    AppStorage.setOrCreate('hidePlayerProgressBar', cfg.hidePlayerProgressBar);
    AppStorage.setOrCreate('portraitFsProgressPos', cfg.portraitFsProgressPos === 'safe' ? 'safe' : 'bottom');
    AppStorage.setOrCreate('playerControlBarStyle', cfg.playerControlBarStyle === 'classic' ? 'classic' : 'clean');
    AppStorage.setOrCreate(
      'playerSubtitleBtnMode',
      (cfg.playerSubtitleBtnMode === 'fullscreen' || cfg.playerSubtitleBtnMode === 'has_sub' || cfg.playerSubtitleBtnMode === 'off')
        ? cfg.playerSubtitleBtnMode
        : 'all'
    );
    AppStorage.setOrCreate(
      StorageKeys.PLAYER_SUBTITLE_BTN_TAP_MODE,
      cfg.playerSubtitleBtnTapMode === 'menu' ? 'menu' : 'toggle'
    );
    AppStorage.setOrCreate(StorageKeys.PLAYER_QUICK_AUDIO_BTN, cfg.playerQuickAudioBtn);
    AppStorage.setOrCreate(
      StorageKeys.PLAYER_AUDIO_QUICK_TARGET,
      normalizePlayerAudioQuickTarget(cfg.playerAudioQuickTarget)
    );
    AppStorage.setOrCreate(StorageKeys.REMEMBER_AUDIO_ONLY_MODE, cfg.rememberAudioOnlyMode);
    AppStorage.setOrCreate(StorageKeys.AUTO_BG_LISTEN_ON_LEAVE, cfg.autoBgListenOnLeave);
    AppStorage.setOrCreate(StorageKeys.LIVE_BG_PLAY, cfg.liveBgPlay);
    AppStorage.setOrCreate(StorageKeys.LIVE_AUTO_PLAY_ON_ENTER, cfg.liveAutoPlayOnEnter);
    AppStorage.setOrCreate(StorageKeys.LIVE_AUTO_BG_LISTEN_ON_LEAVE, cfg.liveAutoBgListenOnLeave);
    AppStorage.setOrCreate(
      StorageKeys.PLAYER_SUB_ROUTE_PLAY_MODE,
      normalizePlayerSubRoutePlayMode(cfg.playerSubRoutePlayMode)
    );
    AppStorage.setOrCreate(
      StorageKeys.PLAYER_ACTION_BAR_KEY,
      playerActionBarConfigSignature(normalizePlayerActionBarConfig(cfg.playerActionBar))
    );
    AppStorage.setOrCreate(
      'fullscreenClockMode',
      (cfg.fullscreenClockMode === 'controls_only' || cfg.fullscreenClockMode === 'always') ? cfg.fullscreenClockMode : 'off'
    );
    const fsShowTime: boolean = (!cfg.fullscreenClockShowTime && !cfg.fullscreenClockShowBattery && !cfg.fullscreenClockShowNetwork)
      ? true
      : cfg.fullscreenClockShowTime;
    AppStorage.setOrCreate('fullscreenClockShowTime', fsShowTime);
    AppStorage.setOrCreate('fullscreenClockShowBattery', cfg.fullscreenClockShowBattery);
    AppStorage.setOrCreate('fullscreenClockShowNetwork', cfg.fullscreenClockShowNetwork);
    AppStorage.setOrCreate(
      StorageKeys.SEARCH_LANDING_ORDER_KEY,
      serializeSearchLandingOrder(cfg.searchLandingOrder)
    );
    AppStorage.setOrCreate(
      StorageKeys.LISTEN_PLAYLIST_ORDER_KEY,
      serializeListenPlaylistOrder(cfg.listenPlaylistOrder)
    );
    AppStorage.setOrCreate('hideSearchDiscover', cfg.hideSearchDiscover);
    AppStorage.setOrCreate('hideSearchHot', cfg.hideSearchHot);
    AppStorage.setOrCreate('autoStoryForPortraitVideo', cfg.storyAutoVertical);
    AppStorage.setOrCreate('storyAutoVertical', cfg.storyAutoVertical);
    AppStorage.setOrCreate(StorageKeys.STORY_AUTO_ALL_VIDEOS, cfg.storyAutoAllVideos);
    AppStorage.setOrCreate(StorageKeys.VERTICAL_LANDSCAPE_FS_BTN, cfg.verticalLandscapeFsBtn);
    AppStorage.setOrCreate(StorageKeys.PLAYER_FS_ORIENT_SWITCH_BTN, cfg.playerFsOrientSwitchBtn);
    AppStorage.setOrCreate(StorageKeys.FULLSCREEN_AUTO_ROTATE, cfg.fullscreenAutoRotate);
    AppStorage.setOrCreate(StorageKeys.LANDSCAPE_FS_SWIPE_DOWN_PORTRAIT, cfg.landscapeFsSwipeDownPortrait);
    AppStorage.setOrCreate(StorageKeys.PLAYER_SWIPE_DOWN_STORY, cfg.playerSwipeDownStory);
    AppStorage.setOrCreate(StorageKeys.PLAYER_LANDSCAPE_STORY_BTN, cfg.playerLandscapeStoryBtn);
    AppStorage.setOrCreate(StorageKeys.PINCH_FULLSCREEN_MODE, normalizePinchFullscreenMode(cfg.pinchFullscreenMode));
    DanmakuFontManager.ensureActiveFontLoaded(cfg.danmakuFontFamily, cfg.danmakuCustomFontPath);
    AppStorage.setOrCreate(StorageKeys.STORY_RAIL_LAYOUT, cfg.storyRailLayout);
    const normStoryTapMode: StoryTapMode = normalizeStoryTapMode(cfg.storyTapMode);
    AppStorage.setOrCreate('storyTwoFingerImmersive', cfg.storyTwoFingerImmersive);
    AppStorage.setOrCreate(StorageKeys.STORY_TAP_MODE, normStoryTapMode);
    AppStorage.setOrCreate(
      'storyHideImmersiveBtn',
      storyHasGestureImmersiveEntry(cfg.storyTwoFingerImmersive, normStoryTapMode) && cfg.storyHideImmersiveBtn
    );
    AppStorage.setOrCreate(StorageKeys.STORY_SIDE_VERT_GESTURE, cfg.storySideVerticalGesture);
    AppStorage.setOrCreate('storyReportQuickSwipe', cfg.storyReportQuickSwipe);
    AppStorage.setOrCreate(StorageKeys.STORY_PURE_SHOW_DANMAKU, cfg.storyPureShowDanmaku);
    AppStorage.setOrCreate(StorageKeys.STORY_SUBTITLE_ON, cfg.storySubtitleOn);
    AppStorage.setOrCreate(StorageKeys.STORY_COMPLETE_MODE, normalizeStoryCompleteMode(cfg.storyCompleteMode));
    AppStorage.setOrCreate(StorageKeys.AUTO_PLAY_NEXT, cfg.autoPlayNext);
    AppStorage.setOrCreate(StorageKeys.PORTRAIT_FS_NO_AUTO_NEXT_RELATED, cfg.portraitFsNoAutoNextRelated);
    AppStorage.setOrCreate(StorageKeys.PAUSE_AUTO_NEXT_ON_COMMENTS, cfg.pauseAutoNextOnComments);
    AppStorage.setOrCreate('hideMessageEntry', cfg.hideMessageEntry);
    AppStorage.setOrCreate('searchResultImmersive', cfg.searchResultImmersive);
    AppStorage.setOrCreate('aiCommentFilterMode', cfg.aiCommentFilterMode);
    AppStorage.setOrCreate('aiCommentEngine', cfg.aiCommentEngine);
    AppStorage.setOrCreate('aiCommentThreshold', cfg.aiCommentThreshold);
    AppStorage.setOrCreate('aiCommentAvatarScan', cfg.aiCommentAvatarScan);
    AppStorage.setOrCreate('dafeiyuTier', cfg.dafeiyuTier);
    AppStorage.setOrCreate('dafeiyuSubMode', cfg.dafeiyuSubMode);
    AppStorage.setOrCreate('dafeiyuShowCount', cfg.dafeiyuShowCount);
    AppStorage.setOrCreate('accountBlockSyncMode', normalizeAccountBlockSyncMode(cfg.accountBlockSyncMode));
    AppStorage.setOrCreate(StorageKeys.LOCAL_BLACKLIST_SORT, normalizeLocalBlacklistSort(cfg.localBlacklistSort));
    AppStorage.setOrCreate('commentEnterToSend', cfg.commentEnterToSend);
    AppStorage.setOrCreate(StorageKeys.COMMENT_FOLD_LINES, normalizeCommentFoldLines(cfg.commentFoldLines));
    AppStorage.setOrCreate(StorageKeys.COMMENT_SUB_PREVIEW_COUNT, normalizeCommentSubPreviewCount(cfg.commentSubPreviewCount));
    AppStorage.setOrCreate(StorageKeys.COMMENT_CARD_SPACING, normalizeCommentCardSpacing(cfg.commentCardSpacing));
    AppStorage.setOrCreate(StorageKeys.COMMENT_COPY_MODE, normalizeCommentCopyMode(cfg.commentCopyMode));
    AppStorage.setOrCreate(StorageKeys.MAIN_COMMENT_INPUT_MODE, normalizeMainCommentInputMode(cfg.mainCommentInputMode));
    AppStorage.setOrCreate(StorageKeys.COMMENT_WORD_SEARCH, normalizeCommentWordSearch(cfg.commentWordSearch));
    AppStorage.setOrCreate(StorageKeys.SUB_REPLY_INPUT_MODE, normalizeSubReplyInputMode(cfg.subReplyInputMode));
    AppStorage.setOrCreate(StorageKeys.SUB_REPLY_SHOW_ROOT, cfg.subReplyShowRoot);
    AppStorage.setOrCreate(StorageKeys.SUB_REPLY_SORT_MODE, normalizeSubReplySortMode(cfg.subReplySortMode));
    AppStorage.setOrCreate(StorageKeys.SUB_REPLY_TIME_ASC, cfg.subReplyTimeAsc);
    AppStorage.setOrCreate('guestFullComments', cfg.guestFullComments);
    const resolvedExitConfirmMode: ExitConfirmMode = normalizeExitConfirmMode(cfg.exitConfirmMode, cfg.exitConfirmDialog);
    AppStorage.setOrCreate(StorageKeys.EXIT_CONFIRM_MODE, resolvedExitConfirmMode);
    AppStorage.setOrCreate('exitConfirmDialog', resolvedExitConfirmMode === EXIT_CONFIRM_DIALOG);
    AppStorage.setOrCreate(StorageKeys.IMAGE_SAVE_LOCATION, normalizeImageSaveLocationMode(cfg.imageSaveLocation));
    AppStorage.setOrCreate(StorageKeys.IN_APP_PIP_SHOW_SEEK_BTNS, cfg.inAppPipShowSeekBtns);
    AppStorage.setOrCreate(StorageKeys.IN_APP_PIP_SHOW_EPISODE_BTNS, cfg.inAppPipShowEpisodeBtns);
    AppStorage.setOrCreate(StorageKeys.IN_APP_PIP_SHOW_TIME_INFO, cfg.inAppPipShowTimeInfo);
    AppStorage.setOrCreate(StorageKeys.HOME_REFRESH_ROWS, normalizeHomeRefreshRows(cfg.homeRefreshRows));
    AppStorage.setOrCreate(StorageKeys.HOME_REFRESH_DIVIDER, cfg.keepOldRcmdOnRefresh && cfg.homeRefreshDivider);
    AppStorage.setOrCreate(StorageKeys.HOME_COVER_ASPECT_RATIO, normalizeHomeCoverAspectRatio(cfg.homeCoverAspectRatio));
    AppStorage.setOrCreate(StorageKeys.HOME_COVER_MARGIN_ENABLED, cfg.homeCoverMarginEnabled === true);
    AppStorage.setOrCreate(StorageKeys.HOME_COVER_MARGIN_VP, normalizeHomeCoverMarginVp(cfg.homeCoverMarginVp));
    const resolvedSpeedHint: string =
      (cfg.speedLockHintMode === 'pill_keep' || cfg.speedLockHintMode === 'pill_auto_hide' || cfg.speedLockHintMode === 'toast_only')
        ? cfg.speedLockHintMode
        : (cfg.speedLockPillAutoHide ? 'pill_auto_hide' : 'pill_keep');
    AppStorage.setOrCreate(StorageKeys.SPEED_LOCK_HINT_MODE, resolvedSpeedHint);
    AppStorage.setOrCreate(StorageKeys.LONG_PRESS_HUD_SCALE_PCT, normalizeLongPressHudScalePct(cfg.longPressHudScalePct));
    AppStorage.setOrCreate(StorageKeys.LONG_PRESS_HUD_SHOW_SPEEDS, cfg.longPressHudShowSpeeds);
    AppStorage.setOrCreate(StorageKeys.LONG_PRESS_HUD_SHOW_HINT, cfg.longPressHudShowHint);
    AppStorage.setOrCreate(StorageKeys.LONG_PRESS_HUD_AUTO_HIDE_MODE, normalizeLongPressHudAutoHideMode(cfg.longPressHudAutoHideMode));
    AppStorage.setOrCreate(StorageKeys.LONG_PRESS_HUD_AUTO_HIDE_MS, normalizeLongPressHudAutoHideMs(cfg.longPressHudAutoHideMs));
    AppStorage.setOrCreate(
      StorageKeys.LONG_PRESS_HIDE_CONTROLS,
      normalizeLongPressHideControls(cfg.longPressHideControls)
    );
    AppStorage.setOrCreate(
      StorageKeys.SEEK_PREVIEW_STYLE,
      normalizeSeekPreviewStyle(cfg.seekPreviewStyle)
    );
    AppStorage.setOrCreate(
      StorageKeys.SLIDE_SEEK_STEP_SEC,
      normalizeSlideSeekStepSec(cfg.slideSeekStepSec)
    );
    const domainChanges: PrefsDomainChanges = computeChangedPrefsDomains(PrefsStore.lastSyncedSettingsSnap, cfg);
    if (PrefsStore.lastSyncedSettingsSnap !== null && domainChanges.any) {
      try {
        const prevTouched: string[] = PrefsStore.getTouchedSettingKeys();
        const nextTouched: string[] = collectNewlyTouchedPrefKeys(
          PrefsStore.lastSyncedSettingsSnap,
          cfg,
          prevTouched,
          defaultAppSettings()
        );
        if (nextTouched.length !== prevTouched.length || nextTouched.join(',') !== prevTouched.join(',')) {
          PrefsStore.putStr(PREFS_TOUCHED_KEYS_KEY, JSON.stringify(nextTouched));
          PrefsStore.flushPrefSync();
        }
        if (PrefsStore.settingsMutatedHook !== null) {
          PrefsStore.settingsMutatedHook();
        }
      } catch (_telErr) {
      }
    }
    try {
      PrefsStore.lastSyncedSettingsSnap = JSON.parse(JSON.stringify(cfg)) as AppSettings;
    } catch (_snapErr) {
      PrefsStore.lastSyncedSettingsSnap = null;
    }
    publishThemeAppearancePatch({
      themeMode: cfg.themeMode,
      pureBlackDark: cfg.pureBlackDark,
      darkCoverDim: cfg.darkCoverDim,
      materialQuality: cfg.materialQuality,
      dockGlassStrength: normalizeDockGlassStrength(cfg.dockGlassStrength),
      floatingGlassInvertMode: resolvedFloatingGlassInvertMode,
      playerGlassTier: resolvedPlayerGlassTier,
      glassRegionsSig: glassRegionsSignature({
        glassDockOn: resolvedGlassDockOn,
        glassTopBarOn: resolvedGlassTopBarOn,
        glassCommentOn: resolvedGlassCommentOn,
        glassSheetOn: resolvedGlassSheetOn,
        glassStoryRailOn: resolvedGlassStoryRailOn
      }),
      accentId: cfg.accentId,
      topBarMaskStyle: resolvedMaskStyle,
      bottomBarMaskStyle: resolvedBottomMaskStyle
    });
    const nextRev: number = Math.max(Date.now(), PrefsStore.lastSettingsRev + 1);
    PrefsStore.lastSettingsRev = nextRev;
    if (domainChanges.upRemarks || AppStorage.get<number>(StorageKeys.UP_REMARK_REV) === undefined) {
      AppStorage.setOrCreate(StorageKeys.UP_REMARK_REV, nextRev);
    }
    if (domainChanges.danmaku || AppStorage.get<number>(StorageKeys.DANMAKU_REV) === undefined) {
      AppStorage.setOrCreate(StorageKeys.DANMAKU_REV, nextRev);
    }
    if (domainChanges.playback || AppStorage.get<number>(StorageKeys.PLAYBACK_REV) === undefined) {
      AppStorage.setOrCreate(StorageKeys.PLAYBACK_REV, nextRev);
    }
    if (domainChanges.filter || AppStorage.get<number>(StorageKeys.FILTER_REV) === undefined) {
      AppStorage.setOrCreate(StorageKeys.FILTER_REV, nextRev);
    }
    if (domainChanges.general || AppStorage.get<number>(StorageKeys.GENERAL_REV) === undefined) {
      AppStorage.setOrCreate(StorageKeys.GENERAL_REV, nextRev);
    }
    AppStorage.setOrCreate(StorageKeys.SETTINGS_REV, nextRev);
  }

  // ===================== Cookie & WBI =====================

  static isExplicitLogout(): boolean {
    const flag: string = PrefsStore.getAuthStr('auth_logged_out', '');
    if (flag === '1') {
      return true;
    }
    if (flag === '0') {
      return false;
    }
    const bak: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    return bak !== null && bak.explicitLogout === true;
  }

  static markExplicitLogout(flag: boolean): void {
    PrefsStore.putAuthStr('auth_logged_out', flag ? '1' : '0');
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    const rawCookies: Record<string, string> = existing !== null && existing.cookies !== undefined ? existing.cookies : {};
    const cookiesObj: Record<string, string> = {};
    const keys: string[] = Object.keys(rawCookies);
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      if (flag && (k === 'SESSDATA' || k === 'bili_jct' || k === 'DedeUserID' || k === 'DedeUserID__ckMd5' || k === 'sid')) {
        continue;
      }
      cookiesObj[k] = rawCookies[k];
    }
    if (flag) {
      PrefsStore.putAuthStr('cached_profile_v1', '');
      PrefsStore.putAuthSecret('bili_refresh_token', VAULT_AAD_REFRESH_TOKEN, '');
      PrefsStore.putAuthStr('bili_app_ak_mid', '');
      PrefsStore.putAuthSecret('bili_app_ak', VAULT_AAD_APP_AK, '');
      PrefsStore.putAuthStr('bili_app_ak_appkey', '');
      PrefsStore.putAuthSecret('bili_app_ak_refresh', VAULT_AAD_REFRESH_TOKEN, '');
      PrefsStore.writeAuthBackupFile(cookiesObj, true, undefined, null, '', null);
    } else {
      PrefsStore.writeAuthBackupFile(cookiesObj, false);
    }
  }

  static loadCookiesMap(): Map<string, string> {
    const map: Map<string, string> = new Map<string, string>();
    let recoveredFromFallback: boolean = false;
    let clearLegacyCfgCookies: boolean = false;
    const explicitOut: boolean = PrefsStore.isExplicitLogout();

    // 1. 优先读取独立隔离且加密的认证库（避免受业务缓存高频异步 flush 干扰）
    const authRaw: string = PrefsStore.getAuthSecret('bili_cookies', VAULT_AAD_COOKIES, '');
    PrefsStore.parseCookiesJsonInto(authRaw, map);

    // 2. 兜底读取原子落盘加密备份文件 bili_auth_v1.json
    const hasSess = (): boolean => {
      const s: string | undefined = map.get('SESSDATA');
      return s !== undefined && s.trim() !== '' && s.trim().toLowerCase() !== 'deleted';
    };
    if (!hasSess()) {
      const bak: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
      if (bak !== null && bak.cookies !== undefined && typeof bak.cookies === 'object') {
        const ks: string[] = Object.keys(bak.cookies);
        for (let i = 0; i < ks.length; i++) {
          const k: string = ks[i];
          const v: string = bak.cookies[k];
          if (typeof v === 'string' && v !== '') {
            if (!explicitOut || (k !== 'SESSDATA' && k !== 'bili_jct' && k !== 'DedeUserID' && k !== 'DedeUserID__ckMd5')) {
              map.set(k, k === 'SESSDATA' ? v.replace(/,/g, '%2C') : v);
            }
          }
        }
        if (hasSess()) {
          recoveredFromFallback = true;
        }
      }
    }

    // 3. 兼容老版本 balabala_cfg 中的明文 bili_cookies（无缝迁移加密至认证库并清理明文残余）
    const legacyRaw: string = PrefsStore.getStr('bili_cookies', '');
    if (legacyRaw !== '') {
      clearLegacyCfgCookies = true;
    }
    if (!hasSess() && legacyRaw !== '') {
      const legacyMap: Map<string, string> = new Map<string, string>();
      PrefsStore.parseCookiesJsonInto(legacyRaw, legacyMap);
      legacyMap.forEach((v: string, k: string) => {
        if (!map.has(k) || map.get(k) === '') {
          if (!explicitOut || (k !== 'SESSDATA' && k !== 'bili_jct' && k !== 'DedeUserID' && k !== 'DedeUserID__ckMd5')) {
            map.set(k, v);
          }
        }
      });
      if (hasSess()) {
        recoveredFromFallback = true;
      }
    }

    // 4. 非主动退出场景下，若主凭据异常丢失但已保存账号列表完整，自动静默恢复最近账号
    if (!hasSess() && !explicitOut) {
      const saved: SavedAccountEntry[] = PrefsStore.loadSavedAccounts();
      if (saved.length > 0 && saved[0].cookieStr !== '') {
        PrefsStore.parseCookieHeaderInto(saved[0].cookieStr, map);
        if (hasSess()) {
          recoveredFromFallback = true;
        }
      }
    }

    // 检查是否需要把历史含原始逗号的 SESSDATA 规范化或回写至独立认证库
    const curSess: string | undefined = map.get('SESSDATA');
    if (curSess !== undefined && authRaw.indexOf(',') >= 0 && curSess.indexOf('%2C') >= 0) {
      recoveredFromFallback = true;
    }
    if (recoveredFromFallback || (authRaw === '' && map.size > 0)) {
      PrefsStore.saveCookiesMap(map);
    }
    if (clearLegacyCfgCookies && (PrefsStore.getAuthStr('bili_cookies', '') !== '' || !hasSess())) {
      PrefsStore.putStr('bili_cookies', '');
    }
    return map;
  }

  static saveCookiesMap(map: Map<string, string>): void {
    const obj: Record<string, string> = {};
    let hasSess: boolean = false;
    map.forEach((v: string, k: string) => {
      if (v !== '') {
        const cleanVal: string = k === 'SESSDATA' ? v.replace(/,/g, '%2C') : v;
        obj[k] = cleanVal;
        if (k === 'SESSDATA' && cleanVal.trim() !== '' && cleanVal.trim().toLowerCase() !== 'deleted') {
          hasSess = true;
        }
      }
    });
    const json: string = JSON.stringify(obj);
    if (hasSess) {
      PrefsStore.putAuthStr('auth_logged_out', '0');
    }
    PrefsStore.putAuthSecret('bili_cookies', VAULT_AAD_COOKIES, json);
    PrefsStore.writeAuthBackupFile(obj, hasSess ? false : PrefsStore.isExplicitLogout());
    // 清理旧版非认证库 balabala_cfg 中的明文副本
    if (PrefsStore.getStr('bili_cookies', '') !== '') {
      PrefsStore.putStr('bili_cookies', '');
    }
  }

  static loadCachedProfile(): AccountProfile | null {
    let raw: string = PrefsStore.getAuthStr('cached_profile_v1', '');
    if (raw !== '') {
      try {
        const p = JSON.parse(raw) as AccountProfile;
        if (p !== null && typeof p === 'object' && p.isLogin === true && p.mid > 0) {
          return p;
        }
      } catch (_e) {
      }
    }
    const bak: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    if (bak !== null && bak.cachedProfile !== undefined && bak.cachedProfile.isLogin === true && bak.cachedProfile.mid > 0) {
      return bak.cachedProfile;
    }
    return null;
  }

  static saveCachedProfile(profile: AccountProfile): void {
    if (!profile.isLogin || profile.mid <= 0) {
      return;
    }
    PrefsStore.putAuthStr('cached_profile_v1', JSON.stringify(profile));
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    const cookiesObj: Record<string, string> = existing !== null && existing.cookies !== undefined ? existing.cookies : {};
    PrefsStore.writeAuthBackupFile(cookiesObj, false, undefined, profile);
  }

  static clearCachedProfile(): void {
    PrefsStore.putAuthStr('cached_profile_v1', '');
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    if (existing !== null) {
      const cookiesObj: Record<string, string> = existing.cookies !== undefined ? existing.cookies : {};
      PrefsStore.writeAuthBackupFile(cookiesObj, existing.explicitLogout === true, undefined, null);
    }
  }

  static saveRefreshToken(token: string): void {
    const clean: string = token.trim();
    if (clean === '') {
      return;
    }
    PrefsStore.putAuthSecret('bili_refresh_token', VAULT_AAD_REFRESH_TOKEN, clean);
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    const cookiesObj: Record<string, string> = existing !== null && existing.cookies !== undefined ? existing.cookies : {};
    PrefsStore.writeAuthBackupFile(cookiesObj, false, undefined, undefined, clean);
  }

  static loadRefreshToken(): string {
    const v: string = PrefsStore.getAuthSecret('bili_refresh_token', VAULT_AAD_REFRESH_TOKEN, '');
    if (v !== '') {
      return v;
    }
    const bak: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    return bak !== null && typeof bak.refreshToken === 'string' ? bak.refreshToken : '';
  }

  private static recoverAppCredForMid(mid: number): AppCredentialSnapshot | null {
    if (mid <= 0) {
      return null;
    }
    const bak: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    if (bak !== null && bak.appAccessKeyMid === Math.floor(mid) &&
      typeof bak.appAccessKey === 'string' && bak.appAccessKey.trim() !== '') {
      return {
        appAccessKey: bak.appAccessKey.trim(),
        appAccessKeyIssuer: typeof bak.appAccessKeyIssuer === 'string' ? bak.appAccessKeyIssuer.trim() : '',
        appRefreshToken: typeof bak.appRefreshToken === 'string' ? bak.appRefreshToken.trim() : ''
      };
    }
    if (!PrefsStore.isExplicitLogout()) {
      const saved: SavedAccountEntry[] = PrefsStore.loadSavedAccounts();
      for (let i = 0; i < saved.length; i++) {
        const entry: SavedAccountEntry = saved[i];
        if (Math.floor(entry.mid) === Math.floor(mid) &&
          entry.appAccessKey !== undefined && entry.appAccessKey.trim() !== '') {
          return {
            appAccessKey: entry.appAccessKey.trim(),
            appAccessKeyIssuer: entry.appAccessKeyIssuer !== undefined ? entry.appAccessKeyIssuer.trim() : '',
            appRefreshToken: entry.appRefreshToken !== undefined ? entry.appRefreshToken.trim() : ''
          };
        }
      }
    }
    return null;
  }

  static loadAppAccessKey(mid: number): string {
    if (mid <= 0) {
      return '';
    }
    const midStr: string = String(Math.floor(mid));
    const savedMid: string = PrefsStore.getAuthStr('bili_app_ak_mid', '');
    if (savedMid === midStr) {
      const ak: string = PrefsStore.getAuthSecret('bili_app_ak', VAULT_AAD_APP_AK, '').trim();
      if (ak !== '') {
        return ak;
      }
    }
    const recovered: AppCredentialSnapshot | null = PrefsStore.recoverAppCredForMid(mid);
    if (recovered !== null && recovered.appAccessKey !== '') {
      PrefsStore.putAuthStr('bili_app_ak_mid', midStr);
      PrefsStore.putAuthSecret('bili_app_ak', VAULT_AAD_APP_AK, recovered.appAccessKey);
      PrefsStore.putAuthStr('bili_app_ak_appkey', recovered.appAccessKeyIssuer);
      if (recovered.appRefreshToken !== '') {
        PrefsStore.putAuthSecret('bili_app_ak_refresh', VAULT_AAD_REFRESH_TOKEN, recovered.appRefreshToken);
      }
      return recovered.appAccessKey;
    }
    return '';
  }

  static loadAppAccessKeyIssuer(mid: number): string {
    if (mid <= 0) {
      return '';
    }
    const midStr: string = String(Math.floor(mid));
    const savedMid: string = PrefsStore.getAuthStr('bili_app_ak_mid', '');
    if (savedMid === midStr) {
      const issuer: string = PrefsStore.getAuthStr('bili_app_ak_appkey', '').trim();
      if (issuer !== '') {
        return issuer;
      }
    }
    const recovered: AppCredentialSnapshot | null = PrefsStore.recoverAppCredForMid(mid);
    return recovered !== null ? recovered.appAccessKeyIssuer : '';
  }

  static loadAppRefreshToken(mid: number): string {
    if (mid <= 0) {
      return '';
    }
    const midStr: string = String(Math.floor(mid));
    const savedMid: string = PrefsStore.getAuthStr('bili_app_ak_mid', '');
    if (savedMid === midStr) {
      const rt: string = PrefsStore.getAuthSecret('bili_app_ak_refresh', VAULT_AAD_REFRESH_TOKEN, '').trim();
      if (rt !== '') {
        return rt;
      }
    }
    const recovered: AppCredentialSnapshot | null = PrefsStore.recoverAppCredForMid(mid);
    if (recovered !== null && recovered.appRefreshToken !== '') {
      return recovered.appRefreshToken;
    }
    if (PrefsStore.loadAppAccessKey(mid) !== '') {
      return PrefsStore.loadRefreshToken().trim();
    }
    return '';
  }

  static saveAppAccessKey(
    mid: number,
    accessKey: string,
    issuerAppKey: string = '',
    appRefreshToken: string = ''
  ): void {
    const clean: string = accessKey.trim();
    if (mid <= 0 || clean === '') {
      return;
    }
    const cleanMid: number = Math.floor(mid);
    const cleanIssuer: string = issuerAppKey.trim();
    const cleanRefresh: string = appRefreshToken.trim() !== ''
      ? appRefreshToken.trim()
      : (PrefsStore.getAuthStr('bili_app_ak_mid', '') === String(cleanMid)
        ? PrefsStore.getAuthSecret('bili_app_ak_refresh', VAULT_AAD_REFRESH_TOKEN, '').trim()
        : '');
    PrefsStore.putAuthStr('bili_app_ak_mid', String(cleanMid));
    PrefsStore.putAuthSecret('bili_app_ak', VAULT_AAD_APP_AK, clean);
    PrefsStore.putAuthStr('bili_app_ak_appkey', cleanIssuer);
    if (cleanRefresh !== '') {
      PrefsStore.putAuthSecret('bili_app_ak_refresh', VAULT_AAD_REFRESH_TOKEN, cleanRefresh);
    }
    const snap: AppCredentialSnapshot = {
      appAccessKey: clean,
      appAccessKeyIssuer: cleanIssuer,
      appRefreshToken: cleanRefresh
    };
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    const cookiesObj: Record<string, string> = existing !== null && existing.cookies !== undefined ? existing.cookies : {};
    const saved: SavedAccountEntry[] = PrefsStore.loadSavedAccounts();
    let savedUpdated: boolean = false;
    const nextSaved: SavedAccountEntry[] = [];
    for (let i = 0; i < saved.length; i++) {
      const a: SavedAccountEntry = saved[i];
      if (Math.floor(a.mid) === cleanMid) {
        nextSaved.push({
          mid: a.mid,
          uname: a.uname,
          face: a.face,
          cookieStr: a.cookieStr,
          updatedAt: a.updatedAt,
          appAccessKey: clean,
          appAccessKeyIssuer: cleanIssuer,
          appRefreshToken: cleanRefresh !== '' ? cleanRefresh : a.appRefreshToken
        });
        savedUpdated = true;
      } else {
        nextSaved.push(a);
      }
    }
    if (savedUpdated) {
      const savedJson: string = JSON.stringify(nextSaved);
      PrefsStore.putAuthSecret('saved_accounts_v1', VAULT_AAD_SAVED_ACCOUNTS, savedJson);
      if (PrefsStore.getStr('saved_accounts_v1', '') !== '') {
        PrefsStore.putStr('saved_accounts_v1', '');
      }
    }
    PrefsStore.writeAuthBackupFile(
      cookiesObj,
      false,
      savedUpdated ? nextSaved : undefined,
      undefined,
      undefined,
      snap,
      cleanMid
    );
  }

  static clearAppAccessKey(purgeFromSavedMid: number = 0): void {
    PrefsStore.putAuthStr('bili_app_ak_mid', '');
    PrefsStore.putAuthSecret('bili_app_ak', VAULT_AAD_APP_AK, '');
    PrefsStore.putAuthStr('bili_app_ak_appkey', '');
    PrefsStore.putAuthSecret('bili_app_ak_refresh', VAULT_AAD_REFRESH_TOKEN, '');
    let nextSavedOverride: SavedAccountEntry[] | undefined = undefined;
    if (purgeFromSavedMid > 0) {
      const cleanMid: number = Math.floor(purgeFromSavedMid);
      const saved: SavedAccountEntry[] = PrefsStore.loadSavedAccounts();
      let changed: boolean = false;
      const nextSaved: SavedAccountEntry[] = [];
      for (let i = 0; i < saved.length; i++) {
        const a: SavedAccountEntry = saved[i];
        if (Math.floor(a.mid) === cleanMid && (a.appAccessKey !== undefined || a.appRefreshToken !== undefined)) {
          nextSaved.push({
            mid: a.mid,
            uname: a.uname,
            face: a.face,
            cookieStr: a.cookieStr,
            updatedAt: a.updatedAt
          });
          changed = true;
        } else {
          nextSaved.push(a);
        }
      }
      if (changed) {
        const savedJson: string = JSON.stringify(nextSaved);
        PrefsStore.putAuthSecret('saved_accounts_v1', VAULT_AAD_SAVED_ACCOUNTS, savedJson);
        if (PrefsStore.getStr('saved_accounts_v1', '') !== '') {
          PrefsStore.putStr('saved_accounts_v1', '');
        }
        nextSavedOverride = nextSaved;
      }
    }
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    if (existing !== null) {
      const cookiesObj: Record<string, string> = existing.cookies !== undefined ? existing.cookies : {};
      PrefsStore.writeAuthBackupFile(
        cookiesObj,
        existing.explicitLogout === true,
        nextSavedOverride,
        undefined,
        undefined,
        null
      );
    }
  }
  static loadAppBuvid(): string {
    return PrefsStore.getStr('bili_app_buvid_v1', '').trim();
  }

  static saveAppBuvid(buvid: string): void {
    const clean: string = buvid.trim();
    if (clean !== '') {
      PrefsStore.putStr('bili_app_buvid_v1', clean);
    }
  }

  static loadWbiKey(): string {
    const dayStr: string = PrefsStore.getStr('wbi_day', '');
    const today: string = new Date().toDateString();
    if (dayStr !== today) {
      return '';
    }
    return PrefsStore.getStr('wbi_mixin', '');
  }

  static saveWbiKey(mixin: string): void {
    PrefsStore.putStr('wbi_day', new Date().toDateString());
    PrefsStore.putStr('wbi_mixin', mixin);
  }

  // ===================== 首页冷启动快照 =====================

  static loadHomeSnapshot(expectedContextKey?: string): VideoCardItem[] {
    const savedCtx: string = PrefsStore.cachedHomeSnap !== null
      ? PrefsStore.cachedHomeSnapCtx
      : PrefsStore.getStr('home_rcmd_snap_ctx', '');
    if (expectedContextKey !== undefined && expectedContextKey !== '') {
      if (savedCtx !== expectedContextKey) {
        return [];
      }
    }
    if (PrefsStore.cachedHomeSnap !== null) {
      return PrefsStore.cachedHomeSnap.slice();
    }
    const raw: string = PrefsStore.getStr('home_rcmd_snap', '');
    if (raw === '') {
      PrefsStore.cachedHomeSnap = [];
      PrefsStore.cachedHomeSnapCtx = savedCtx;
      return [];
    }
    try {
      const arr = JSON.parse(raw) as Object;
      const out: VideoCardItem[] = filterValidHomeSnapshotRecords<VideoCardItem>(arr);
      PrefsStore.cachedHomeSnap = out;
      PrefsStore.cachedHomeSnapCtx = savedCtx;
      return out.slice();
    } catch (_e) {
      return [];
    }
  }

  static setHomeSnapshotSyncHook(hook: ((items: VideoCardItem[]) => void) | null): void {
    PrefsStore.homeSnapshotSyncHook = hook;
  }

  static saveHomeSnapshot(items: VideoCardItem[], contextKey?: string): void {
    const trimmed: VideoCardItem[] = items.slice(0, 24);
    const nextCtx: string = trimmed.length === 0
      ? ''
      : (contextKey !== undefined ? contextKey : PrefsStore.cachedHomeSnapCtx);
    PrefsStore.cachedHomeSnap = trimmed;
    PrefsStore.cachedHomeSnapCtx = nextCtx;
    if (trimmed.length > 0 && PrefsStore.homeSnapshotSyncHook !== null) {
      try {
        PrefsStore.homeSnapshotSyncHook(trimmed);
      } catch (_he) {
      }
    }
    if (PrefsStore.pref === null) {
      return;
    }
    // 统一走后台合并落盘管线（自动避让活跃滚动/转场窗口），消除异步回包瞬间在主线程同步序列化与落盘 XML
    PrefsStore.homeSnapDirty = true;
    if (trimmed.length === 0 || contextKey !== undefined) {
      PrefsStore.homeSnapWriteCtx = true;
    }
    PrefsStore.bgFlushDeferCount = 0;
    PrefsStore.scheduleCoalescedBgFlush(PrefsStore.isUiBusyForBgFlush() ? PREFS_FLUSH_BUSY_DEFER_MS : 900);
  }

  // ===================== 搜索历史与屏蔽 =====================

  static loadSearchHistory(): string[] {
    return parseSearchHistoryJson(PrefsStore.getStr('search_history', ''));
  }

  static saveSearchHistory(list: string[]): string[] {
    const next: string[] = normalizeSearchHistoryList(list);
    PrefsStore.putStr('search_history', JSON.stringify(next));
    PrefsStore.flushPrefSync();
    return next;
  }

  static addSearchHistory(keyword: string): string[] {
    const list: string[] = PrefsStore.loadSearchHistory();
    const next: string[] = addSearchHistoryItem(list, keyword);
    if (keyword.trim() === '') {
      return next;
    }
    return PrefsStore.saveSearchHistory(next);
  }

  static removeSearchHistory(keyword: string): string[] {
    const list: string[] = PrefsStore.loadSearchHistory();
    const next: string[] = removeSearchHistoryItem(list, keyword);
    return PrefsStore.saveSearchHistory(next);
  }

  static updateSearchHistory(oldKeyword: string, newKeyword: string): SearchHistoryUpdateResult {
    const list: string[] = PrefsStore.loadSearchHistory();
    const res: SearchHistoryUpdateResult = updateSearchHistoryItem(list, oldKeyword, newKeyword);
    if (res.changed) {
      res.list = PrefsStore.saveSearchHistory(res.list);
    }
    return res;
  }

  static clearSearchHistory(): void {
    PrefsStore.saveSearchHistory([]);
  }

  static loadBlockedMids(): number[] {
    if (PrefsStore.cachedBlockedMids !== null) {
      return PrefsStore.cachedBlockedMids.slice();
    }
    const raw: string = PrefsStore.getStr('blocked_mids', '');
    if (raw === '') {
      PrefsStore.cachedBlockedMids = [];
      return [];
    }
    try {
      const arr = JSON.parse(raw) as Object[];
      if (!Array.isArray(arr)) {
        PrefsStore.cachedBlockedMids = [];
        return [];
      }
      const out: number[] = [];
      for (let i = 0; i < arr.length; i++) {
        const m: number = Number(arr[i]);
        if (Number.isFinite(m) && m > 0) {
          const clean: number = Math.floor(m);
          if (out.indexOf(clean) < 0) {
            out.push(clean);
          }
        }
      }
      PrefsStore.cachedBlockedMids = out;
      return out.slice();
    } catch (_e) {
      PrefsStore.cachedBlockedMids = [];
      return [];
    }
  }

  static addBlockedMid(mid: number): void {
    const cleanMid: number = Number.isFinite(mid) ? Math.floor(mid) : 0;
    if (cleanMid <= 0) {
      return;
    }
    const list: number[] = PrefsStore.loadBlockedMids();
    if (list.indexOf(cleanMid) < 0) {
      list.push(cleanMid);
      PrefsStore.cachedBlockedMids = list.slice();
      PrefsStore.putStr('blocked_mids', JSON.stringify(list));
      PrefsStore.flushPrefSync();
      PrefsStore.notifyAuxPrefsMutated();
    }
  }

  static saveBlockedMids(list: number[]): void {
    const cleanList: number[] = [];
    for (let i = 0; i < list.length; i++) {
      const m: number = Number(list[i]);
      if (Number.isFinite(m) && m > 0) {
        const clean: number = Math.floor(m);
        if (cleanList.indexOf(clean) < 0) {
          cleanList.push(clean);
        }
      }
    }
    PrefsStore.cachedBlockedMids = cleanList.slice();
    PrefsStore.putStr('blocked_mids', JSON.stringify(cleanList));
    PrefsStore.flushPrefSync();
    PrefsStore.notifyAuxPrefsMutated();
  }

  static removeBlockedMid(mid: number): void {
    const cleanMid: number = Number.isFinite(mid) ? Math.floor(mid) : 0;
    if (cleanMid <= 0) {
      return;
    }
    const next: number[] = PrefsStore.loadBlockedMids().filter((m: number) => m !== cleanMid);
    PrefsStore.saveBlockedMids(next);
  }

  static loadBlockedKeywords(): string[] {
    if (PrefsStore.cachedBlockedKeywords !== null) {
      return PrefsStore.cachedBlockedKeywords.slice();
    }
    const raw: string = PrefsStore.getStr('blocked_keywords', '');
    if (raw === '') {
      PrefsStore.cachedBlockedKeywords = [];
      return [];
    }
    try {
      const arr = JSON.parse(raw) as string[];
      const out: string[] = Array.isArray(arr) ? arr.slice() : [];
      PrefsStore.cachedBlockedKeywords = out;
      return out.slice();
    } catch (_e) {
      PrefsStore.cachedBlockedKeywords = [];
      return [];
    }
  }

  static saveBlockedKeywords(list: string[]): void {
    const clean: string[] = Array.isArray(list) ? list.slice() : [];
    PrefsStore.cachedBlockedKeywords = clean.slice();
    PrefsStore.putStr('blocked_keywords', JSON.stringify(clean));
    PrefsStore.flushPrefSync();
    PrefsStore.notifyAuxPrefsMutated();
  }

  static videoFeedbackKey(item: VideoCardItem): string {
    if (item.isLive) {
      return item.roomId > 0 ? ('live_' + String(item.roomId)) : '';
    }
    if (item.bvid !== '') {
      return item.bvid;
    }
    if (item.aid > 0) {
      return 'aid_' + String(item.aid);
    }
    return '';
  }

  private static ensureDislikedCache(): void {
    if (PrefsStore.cachedDislikedKeys !== null && PrefsStore.cachedDislikedSet !== null) {
      return;
    }
    const keys: string[] = [];
    const set: Set<string> = new Set<string>();
    const raw: string = PrefsStore.getStr('disliked_video_keys_v1', '');
    if (raw !== '') {
      try {
        const arr = JSON.parse(raw) as string[];
        if (Array.isArray(arr)) {
          for (let i = 0; i < arr.length && keys.length < 500; i++) {
            const k: string = typeof arr[i] === 'string' ? arr[i].trim() : '';
            if (k !== '' && !set.has(k)) {
              set.add(k);
              keys.push(k);
            }
          }
        }
      } catch (_e) {
      }
    }
    PrefsStore.cachedDislikedKeys = keys;
    PrefsStore.cachedDislikedSet = set;
  }

  static loadDislikedVideoKeys(): string[] {
    PrefsStore.ensureDislikedCache();
    return PrefsStore.cachedDislikedKeys !== null ? PrefsStore.cachedDislikedKeys.slice() : [];
  }

  static dislikedVideoCount(): number {
    PrefsStore.ensureDislikedCache();
    return PrefsStore.cachedDislikedSet !== null ? PrefsStore.cachedDislikedSet.size : 0;
  }

  static isDislikedVideo(item: VideoCardItem): boolean {
    const key: string = PrefsStore.videoFeedbackKey(item);
    if (key === '') {
      return false;
    }
    PrefsStore.ensureDislikedCache();
    return PrefsStore.cachedDislikedSet !== null && PrefsStore.cachedDislikedSet.has(key);
  }

  static addDislikedVideo(item: VideoCardItem): void {
    const key: string = PrefsStore.videoFeedbackKey(item);
    if (key === '') {
      return;
    }
    PrefsStore.ensureDislikedCache();
    const list: string[] = PrefsStore.cachedDislikedKeys !== null ? PrefsStore.cachedDislikedKeys : [];
    const next: string[] = [key];
    for (let i = 0; i < list.length && next.length < 500; i++) {
      if (list[i] !== key) {
        next.push(list[i]);
      }
    }
    PrefsStore.cachedDislikedKeys = next;
    PrefsStore.cachedDislikedSet = new Set<string>(next);
    PrefsStore.putStr('disliked_video_keys_v1', JSON.stringify(next));
    AppStorage.setOrCreate('dislikedVideosTick', Date.now());
  }

  static clearDislikedVideos(): void {
    PrefsStore.cachedDislikedKeys = [];
    PrefsStore.cachedDislikedSet = new Set<string>();
    PrefsStore.putStr('disliked_video_keys_v1', '[]');
    AppStorage.setOrCreate('dislikedVideosTick', Date.now());
  }

  private static pruneRecentSeenMap(
    map: Map<string, number>,
    ttlSec: number,
    maxSize: number,
    nowSec: number
  ): boolean {
    let mutated: boolean = false;
    const minTs: number = nowSec - ttlSec;
    const expired: string[] = [];
    map.forEach((ts: number, k: string) => {
      if (!Number.isFinite(ts) || ts < minTs) {
        expired.push(k);
      }
    });
    for (let i = 0; i < expired.length; i++) {
      map.delete(expired[i]);
      mutated = true;
    }
    if (map.size > maxSize) {
      const overflow: number = map.size - maxSize;
      const toDrop: string[] = [];
      map.forEach((_ts: number, k: string) => {
        if (toDrop.length < overflow) {
          toDrop.push(k);
        }
      });
      for (let i = 0; i < toDrop.length; i++) {
        map.delete(toDrop[i]);
        mutated = true;
      }
    }
    return mutated;
  }

  private static recentSeenStorageKey(identity: string): string {
    const clean: string = identity.trim().replace(/[^A-Za-z0-9_]/g, '_');
    return RECENT_FEED_SEEN_PREFIX + (clean !== '' ? clean : 'guest');
  }

  private static isSameAccountMidUpgrade(idA: string, idB: string): boolean {
    return (idA.startsWith('s_') && idB.startsWith('u_')) ||
      (idA.startsWith('u_') && idB.startsWith('s_'));
  }

  private static parseRecentSeenIntoMaps(raw: string, expectedId: string, mergeExisting: boolean = false): boolean {
    if (raw === '') {
      return false;
    }
    try {
      const parsed = JSON.parse(raw) as RecentSeenPayload;
      if (parsed === null || typeof parsed !== 'object') {
        return false;
      }
      const savedId: string = typeof parsed.id === 'string' ? parsed.id.trim() : '';
      if (expectedId !== '' && savedId !== '' && savedId !== expectedId &&
        !PrefsStore.isSameAccountMidUpgrade(savedId, expectedId)) {
        return false;
      }
      const nowSec: number = Math.floor(Date.now() / 1000);
      if (Array.isArray(parsed.story)) {
        for (let i = 0; i < parsed.story.length; i++) {
          const e: RecentSeenEntry = parsed.story[i];
          if (e !== null && typeof e === 'object' && typeof e.k === 'string' &&
            typeof e.t === 'number' && Number.isFinite(e.t)) {
            const nk: string = storyNormalizeVideoKey(e.k);
            if (nk !== '') {
              const prevTs: number = PrefsStore.recentSeenStory.get(nk) ?? 0;
              PrefsStore.recentSeenStory.set(nk, Math.max(prevTs, Math.floor(e.t)));
            }
          }
        }
      }
      if (Array.isArray(parsed.rcmd)) {
        for (let i = 0; i < parsed.rcmd.length; i++) {
          const e: RecentSeenEntry = parsed.rcmd[i];
          if (e !== null && typeof e === 'object' && typeof e.k === 'string' &&
            typeof e.t === 'number' && Number.isFinite(e.t)) {
            const nk: string = storyNormalizeVideoKey(e.k);
            if (nk !== '') {
              const prevTs: number = PrefsStore.recentSeenRcmd.get(nk) ?? 0;
              PrefsStore.recentSeenRcmd.set(nk, Math.max(prevTs, Math.floor(e.t)));
            }
          }
        }
      }
      if (Array.isArray(parsed.watched)) {
        for (let i = 0; i < parsed.watched.length; i++) {
          const e: RecentSeenEntry = parsed.watched[i];
          if (e !== null && typeof e === 'object' && typeof e.k === 'string' &&
            typeof e.t === 'number' && Number.isFinite(e.t)) {
            const nk: string = storyNormalizeVideoKey(e.k);
            if (nk !== '') {
              const prevTs: number = PrefsStore.recentWatched.get(nk) ?? 0;
              PrefsStore.recentWatched.set(nk, Math.max(prevTs, Math.floor(e.t)));
            }
          }
        }
      }
      PrefsStore.pruneRecentSeenMap(PrefsStore.recentSeenStory, RECENT_SEEN_STORY_TTL_SEC, MAX_RECENT_SEEN_STORY, nowSec);
      PrefsStore.pruneRecentSeenMap(PrefsStore.recentSeenRcmd, RECENT_SEEN_RCMD_TTL_SEC, MAX_RECENT_SEEN_RCMD, nowSec);
      PrefsStore.pruneRecentSeenMap(PrefsStore.recentWatched, RECENT_WATCHED_TTL_SEC, MAX_RECENT_WATCHED, nowSec);
      return true;
    } catch (_e) {
      if (!mergeExisting) {
        PrefsStore.recentSeenStory.clear();
        PrefsStore.recentSeenRcmd.clear();
        PrefsStore.recentWatched.clear();
      }
      return false;
    }
  }

  private static loadRecentSeenBucketFromDisk(normId: string): void {
    PrefsStore.recentSeenLoaded = true;
    PrefsStore.recentSeenIdentity = normId;
    PrefsStore.recentSeenDirty = false;
    PrefsStore.recentSeenStory.clear();
    PrefsStore.recentSeenRcmd.clear();
    PrefsStore.recentWatched.clear();
    const scopedRaw: string = PrefsStore.getStr(PrefsStore.recentSeenStorageKey(normId), '');
    if (scopedRaw !== '' && PrefsStore.parseRecentSeenIntoMaps(scopedRaw, normId)) {
      return;
    }
    const legacyRaw: string = PrefsStore.getStr(RECENT_FEED_SEEN_KEY, '');
    if (legacyRaw !== '' && PrefsStore.parseRecentSeenIntoMaps(legacyRaw, normId)) {
      // 平滑迁移旧版单桶去重表至按身份隔离的独立键，避免切游客/切号互相抹除
      PrefsStore.recentSeenDirty = true;
      PrefsStore.schedulePersistRecentSeen();
    }
  }

  private static ensureRecentSeenLoaded(identity: string): void {
    const rawId: string = identity.trim();
    const normId: string = PrefsStore.settings().guestRcmdMode ? 'guest' : (rawId !== '' ? rawId : 'guest');
    if (!PrefsStore.recentSeenLoaded) {
      PrefsStore.loadRecentSeenBucketFromDisk(normId);
      return;
    }
    if (PrefsStore.recentSeenIdentity === normId) {
      return;
    }
    if (PrefsStore.recentSeenIdentity !== '' &&
      PrefsStore.isSameAccountMidUpgrade(PrefsStore.recentSeenIdentity, normId)) {
      // 登录态补齐 DedeUserID（s_xxx -> u_mid）属同一账号身份升级，合并磁盘中既有 u_mid 桶避免覆盖既有 7 天去重记录
      if (normId.startsWith('u_')) {
        const existingScoped: string = PrefsStore.getStr(PrefsStore.recentSeenStorageKey(normId), '');
        if (existingScoped !== '') {
          PrefsStore.parseRecentSeenIntoMaps(existingScoped, normId, true);
        }
        PrefsStore.recentSeenIdentity = normId;
        PrefsStore.recentSeenDirty = true;
        PrefsStore.schedulePersistRecentSeen();
      }
      return;
    }
    // 切换账号或开关游客推荐模式前，先落盘保存上一个身份的已看去重表，再切换加载新身份独立桶，绝不跨身份互清
    if (PrefsStore.recentSeenDirty && PrefsStore.recentSeenIdentity !== '') {
      PrefsStore.writeRecentSeenToDisk(false);
    }
    PrefsStore.loadRecentSeenBucketFromDisk(normId);
  }

  private static rememberRecentSeenIdentityOnDisk(identity: string): void {
    if (PrefsStore.pref === null || identity === '') {
      return;
    }
    const raw: string = PrefsStore.getStr(RECENT_FEED_SEEN_IDS_KEY, '');
    const ids: string[] = [];
    if (raw !== '') {
      try {
        const parsed = JSON.parse(raw) as string[];
        if (Array.isArray(parsed)) {
          for (let i = 0; i < parsed.length; i++) {
            if (typeof parsed[i] === 'string' && parsed[i] !== '' && ids.indexOf(parsed[i]) < 0) {
              ids.push(parsed[i]);
            }
          }
        }
      } catch (_e) {
      }
    }
    if (ids.indexOf(identity) < 0) {
      ids.push(identity);
      if (ids.length > 16) {
        ids.splice(0, ids.length - 16);
      }
      try {
        PrefsStore.pref.putSync(RECENT_FEED_SEEN_IDS_KEY, JSON.stringify(ids));
      } catch (_e) {
      }
    }
  }

  private static writeRecentSeenToPrefOnly(): boolean {
    if (PrefsStore.pref === null || !PrefsStore.recentSeenLoaded) {
      return false;
    }
    const bucketId: string = PrefsStore.recentSeenIdentity !== '' ? PrefsStore.recentSeenIdentity : 'guest';
    PrefsStore.recentSeenDirty = false;
    const storyArr: RecentSeenEntry[] = [];
    PrefsStore.recentSeenStory.forEach((ts: number, k: string) => {
      storyArr.push({ k: k, t: ts });
    });
    const rcmdArr: RecentSeenEntry[] = [];
    PrefsStore.recentSeenRcmd.forEach((ts: number, k: string) => {
      rcmdArr.push({ k: k, t: ts });
    });
    const watchedArr: RecentSeenEntry[] = [];
    PrefsStore.recentWatched.forEach((ts: number, k: string) => {
      watchedArr.push({ k: k, t: ts });
    });
    const payload: RecentSeenPayload = {
      id: bucketId,
      story: storyArr,
      rcmd: rcmdArr,
      watched: watchedArr
    };
    try {
      PrefsStore.pref.putSync(PrefsStore.recentSeenStorageKey(bucketId), JSON.stringify(payload));
      PrefsStore.rememberRecentSeenIdentityOnDisk(bucketId);
      return true;
    } catch (_e) {
      return false;
    }
  }

  private static writeRecentSeenToDisk(syncFlush: boolean = false): void {
    if (!PrefsStore.writeRecentSeenToPrefOnly() || PrefsStore.pref === null) {
      return;
    }
    try {
      if (syncFlush) {
        PrefsStore.flushPrefSync();
      } else {
        void PrefsStore.pref.flush();
      }
    } catch (_e) {
    }
  }

  private static schedulePersistRecentSeen(): void {
    if (PrefsStore.pref === null) {
      return;
    }
    PrefsStore.recentSeenDirty = true;
    if (PrefsStore.recentSeenFlushTimer >= 0) {
      clearTimeout(PrefsStore.recentSeenFlushTimer);
      PrefsStore.recentSeenFlushTimer = -1;
    }
    PrefsStore.scheduleCoalescedBgFlush(1400);
  }

  /** 离开 Story 页、退后台或进程销毁前立即将挂起的去重表/断点进度/本地历史一次同步落盘，杜绝异步 flush 未完成导致重进重复播放 */
  static flushRecentSeenImmediate(): void {
    PrefsStore.flushPendingBackgroundDataImmediate();
  }

  /** 读取指定推荐流（story / rcmd）在当前账号下的近期已展示/已看去重键集合 */
  static getRecentSeenKeys(scope: RecentFeedScope, identity: string): Set<string> {
    PrefsStore.ensureRecentSeenLoaded(identity);
    const nowSec: number = Math.floor(Date.now() / 1000);
    const map: Map<string, number> = scope === 'story' ? PrefsStore.recentSeenStory : PrefsStore.recentSeenRcmd;
    const ttl: number = scope === 'story' ? RECENT_SEEN_STORY_TTL_SEC : RECENT_SEEN_RCMD_TTL_SEC;
    const maxSize: number = scope === 'story' ? MAX_RECENT_SEEN_STORY : MAX_RECENT_SEEN_RCMD;
    PrefsStore.pruneRecentSeenMap(map, ttl, maxSize, nowSec);
    const out: Set<string> = new Set<string>();
    map.forEach((_ts: number, k: string) => {
      out.add(k);
    });
    return out;
  }

  /** 读取单条视频在指定推荐流中的最近曝光时间戳（秒，未命中返回 0） */
  static getRecentSeenTimestamp(scope: RecentFeedScope, identity: string, key: string): number {
    const clean: string = storyNormalizeVideoKey(key);
    if (clean === '') {
      return 0;
    }
    PrefsStore.ensureRecentSeenLoaded(identity);
    const map: Map<string, number> = scope === 'story' ? PrefsStore.recentSeenStory : PrefsStore.recentSeenRcmd;
    return map.get(clean) ?? 0;
  }

  /** 读取单条视频在 Story、首页推荐与独立已看表中的最近时间戳（取较新值，供跨流冷却判断） */
  static getCombinedSeenTimestamp(identity: string, key: string): number {
    const clean: string = storyNormalizeVideoKey(key);
    if (clean === '') {
      return 0;
    }
    PrefsStore.ensureRecentSeenLoaded(identity);
    const storyTs: number = PrefsStore.recentSeenStory.get(clean) ?? 0;
    const rcmdTs: number = PrefsStore.recentSeenRcmd.get(clean) ?? 0;
    const watchedTs: number = PrefsStore.recentWatched.get(clean) ?? 0;
    return Math.max(storyTs, rcmdTs, watchedTs);
  }

  /** 记录已曝光或已消费的推荐视频键（按账号隔离、规范化 BV 键、自动 TTL 淘汰与异步节流/退页同步落盘） */
  static markRecentSeen(
    scope: RecentFeedScope,
    identity: string,
    keys: string[],
    persist: boolean = true
  ): void {
    if (keys.length === 0) {
      return;
    }
    PrefsStore.ensureRecentSeenLoaded(identity);
    const nowSec: number = Math.floor(Date.now() / 1000);
    const map: Map<string, number> = scope === 'story' ? PrefsStore.recentSeenStory : PrefsStore.recentSeenRcmd;
    const ttl: number = scope === 'story' ? RECENT_SEEN_STORY_TTL_SEC : RECENT_SEEN_RCMD_TTL_SEC;
    const maxSize: number = scope === 'story' ? MAX_RECENT_SEEN_STORY : MAX_RECENT_SEEN_RCMD;
    let changed: boolean = false;
    for (let i = 0; i < keys.length; i++) {
      const clean: string = storyNormalizeVideoKey(keys[i]);
      if (clean === '') {
        continue;
      }
      if (map.has(clean)) {
        map.delete(clean);
      }
      map.set(clean, nowSec);
      changed = true;
    }
    if (changed) {
      PrefsStore.pruneRecentSeenMap(map, ttl, maxSize, nowSec);
      if (persist) {
        PrefsStore.schedulePersistRecentSeen();
      }
    }
  }

  /** 记录已播放视频：写入 30 天独立已看表（防被首页曝光挤出）并同步写入 Story 与首页推荐去重表 */
  static markVideoWatched(identity: string, key: string, persist: boolean = true): void {
    const clean: string = storyNormalizeVideoKey(key);
    if (clean === '') {
      return;
    }
    PrefsStore.ensureRecentSeenLoaded(identity);
    const nowSec: number = Math.floor(Date.now() / 1000);
    if (PrefsStore.recentWatched.has(clean)) {
      PrefsStore.recentWatched.delete(clean);
    }
    PrefsStore.recentWatched.set(clean, nowSec);
    PrefsStore.pruneRecentSeenMap(PrefsStore.recentWatched, RECENT_WATCHED_TTL_SEC, MAX_RECENT_WATCHED, nowSec);
    if (persist) {
      PrefsStore.schedulePersistRecentSeen();
    }
    PrefsStore.markRecentSeen('story', identity, [clean], persist);
    PrefsStore.markRecentSeen('rcmd', identity, [clean], persist);
  }

  /** 将云端观看历史 BV 合并入当前登录账号的 30 天独立已看表（不覆盖较新本地观看时间，游客/无痕不落盘） */
  static ingestCloudWatchedKeys(identity: string, keys: string[], persist: boolean = true): void {
    const rawId: string = identity.trim();
    if (keys.length === 0 || rawId === '' || rawId === 'guest' || PrefsStore.settings().guestRcmdMode) {
      return;
    }
    PrefsStore.ensureRecentSeenLoaded(rawId);
    if (PrefsStore.recentSeenIdentity === 'guest') {
      return;
    }
    const nowSec: number = Math.floor(Date.now() / 1000);
    let changed: boolean = false;
    for (let i = 0; i < keys.length; i++) {
      const clean: string = storyNormalizeVideoKey(keys[i]);
      if (clean === '' || PrefsStore.recentWatched.has(clean)) {
        continue;
      }
      PrefsStore.recentWatched.set(clean, nowSec);
      changed = true;
    }
    if (changed) {
      PrefsStore.pruneRecentSeenMap(PrefsStore.recentWatched, RECENT_WATCHED_TTL_SEC, MAX_RECENT_WATCHED, nowSec);
      if (persist && !PrefsStore.settings().incognitoMode) {
        PrefsStore.schedulePersistRecentSeen();
      }
    }
  }

  private static getLocalProgressBvids(): string[] {
    const map: Record<string, number> = PrefsStore.getProgressMapCache();
    const out: string[] = [];
    const seen: Set<string> = new Set<string>();
    const rawKeys: string[] = Object.keys(map);
    for (let i = 0; i < rawKeys.length; i++) {
      const k: string = rawKeys[i];
      const val: number = map[k];
      let candidate: string = '';
      if (k.startsWith('__done_')) {
        if (val === 1) {
          const suffix: string = k.substring(7);
          if (suffix.indexOf(':') < 0) {
            candidate = suffix;
          }
        }
      } else if (!k.startsWith('__') && k.indexOf(':') < 0) {
        if (typeof val === 'number' && Number.isFinite(val) && val >= 1) {
          candidate = k;
        }
      }
      if (candidate !== '') {
        const clean: string = storyNormalizeVideoKey(candidate);
        if (clean !== '' && !seen.has(clean)) {
          seen.add(clean);
          out.push(clean);
        }
      }
    }
    return out;
  }

  /**
   * 汇总当前身份下全部「已真实看过」视频键集合：
   * - 始终包含按身份隔离的 30 天独立已看表 `recentWatched`；
   * - 登录且非游客模式下额外融合本地历史、本地断点续播与云端观看历史索引（游客态严格隔离不继承登录历史）。
   */
  static getWatchedKeys(identity: string): Set<string> {
    PrefsStore.ensureRecentSeenLoaded(identity);
    const nowSec: number = Math.floor(Date.now() / 1000);
    PrefsStore.pruneRecentSeenMap(PrefsStore.recentWatched, RECENT_WATCHED_TTL_SEC, MAX_RECENT_WATCHED, nowSec);
    const out: Set<string> = new Set<string>();
    PrefsStore.recentWatched.forEach((_ts: number, k: string) => {
      out.add(k);
    });
    const normId: string = PrefsStore.recentSeenIdentity;
    if (normId !== '' && normId !== 'guest' && !PrefsStore.settings().guestRcmdMode) {
      const localHist: VideoCardItem[] = PrefsStore.getLocalHistoryCache();
      for (let i = 0; i < localHist.length; i++) {
        const it: VideoCardItem = localHist[i];
        const cleanBv: string = storyNormalizeVideoKey(it.bvid);
        if (cleanBv !== '') {
          out.add(cleanBv);
        } else if (it.aid > 0) {
          out.add('aid_' + String(it.aid));
        }
      }
      const progBvids: string[] = PrefsStore.getLocalProgressBvids();
      for (let i = 0; i < progBvids.length; i++) {
        out.add(progBvids[i]);
      }
      const cloudBvids: string[] = sharedWatchProgressIndex.getKnownBvids(normId);
      for (let i = 0; i < cloudBvids.length; i++) {
        const cleanCloud: string = storyNormalizeVideoKey(cloudBvids[i]);
        if (cleanCloud !== '') {
          out.add(cleanCloud);
        }
      }
    }
    return out;
  }

  /** 读取单条视频在独立已看表及曝光表中的最近时间戳（秒，未命中返回 0） */
  static getWatchedTimestamp(identity: string, key: string): number {
    const clean: string = storyNormalizeVideoKey(key);
    if (clean === '') {
      return 0;
    }
    PrefsStore.ensureRecentSeenLoaded(identity);
    const wTs: number = PrefsStore.recentWatched.get(clean) ?? 0;
    if (wTs > 0) {
      return wTs;
    }
    return PrefsStore.getCombinedSeenTimestamp(identity, clean);
  }

  /** 清空近期推荐曝光去重表（供「清除缓存」或手动重置调用） */
  static clearRecentSeen(): void {
    if (PrefsStore.recentSeenFlushTimer >= 0) {
      clearTimeout(PrefsStore.recentSeenFlushTimer);
      PrefsStore.recentSeenFlushTimer = -1;
    }
    const prevId: string = PrefsStore.recentSeenIdentity;
    PrefsStore.recentSeenLoaded = true;
    PrefsStore.recentSeenDirty = false;
    PrefsStore.recentSeenStory.clear();
    PrefsStore.recentSeenRcmd.clear();
    PrefsStore.recentWatched.clear();
    StoryContinuationStore.shared.clear();
    if (PrefsStore.pref !== null) {
      try {
        PrefsStore.pref.putSync(RECENT_FEED_SEEN_KEY, '');
        if (prevId !== '') {
          PrefsStore.pref.putSync(PrefsStore.recentSeenStorageKey(prevId), '');
        }
        PrefsStore.pref.putSync(PrefsStore.recentSeenStorageKey('guest'), '');
        const rawIds: string = PrefsStore.getStr(RECENT_FEED_SEEN_IDS_KEY, '');
        if (rawIds !== '') {
          try {
            const ids = JSON.parse(rawIds) as string[];
            if (Array.isArray(ids)) {
              for (let i = 0; i < ids.length; i++) {
                if (typeof ids[i] === 'string' && ids[i] !== '') {
                  PrefsStore.pref.putSync(PrefsStore.recentSeenStorageKey(ids[i]), '');
                }
              }
            }
          } catch (_pe) {
          }
        }
        PrefsStore.pref.putSync(RECENT_FEED_SEEN_IDS_KEY, '[]');
        PrefsStore.flushPrefSync();
      } catch (_e) {
      }
    }
  }

  static addBlockedZone(zone: string): boolean {
    const clean: string = zone.trim();
    if (clean === '') {
      return false;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const low: string = clean.toLowerCase();
    for (let i = 0; i < cfg.homeFilter.blockedZones.length; i++) {
      if (cfg.homeFilter.blockedZones[i].trim().toLowerCase() === low) {
        return false;
      }
    }
    cfg.homeFilter.blockedZones.push(clean);
    const synced: SyncedHomeFilterProfilesResult = syncActiveHomeFilterProfileInList(cfg.homeFilter);
    cfg.homeFilter.activeProfileId = synced.activeProfileId;
    cfg.homeFilter.savedProfiles = synced.savedProfiles;
    PrefsStore.saveSettings(cfg);
    return true;
  }

  // ===================== 本地断点续播 =====================

  private static getProgressMapCache(): Record<string, number> {
    if (PrefsStore.cachedProgressMap !== null) {
      return PrefsStore.cachedProgressMap;
    }
    const raw: string = PrefsStore.getStr('watch_progress', '');
    if (raw !== '') {
      try {
        const parsed = JSON.parse(raw) as Record<string, number>;
        if (parsed !== null && typeof parsed === 'object') {
          PrefsStore.cachedProgressMap = parsed;
          return parsed;
        }
      } catch (_e) {
      }
    }
    PrefsStore.cachedProgressMap = {};
    return PrefsStore.cachedProgressMap;
  }

  private static scheduleFlushProgressMap(): void {
    if (PrefsStore.progressFlushTimer >= 0) {
      clearTimeout(PrefsStore.progressFlushTimer);
      PrefsStore.progressFlushTimer = -1;
    }
    PrefsStore.progressDirty = true;
    PrefsStore.scheduleCoalescedBgFlush(1400);
  }

  private static getLocalHistoryCache(): VideoCardItem[] {
    if (PrefsStore.cachedLocalHistory !== null) {
      return PrefsStore.cachedLocalHistory;
    }
    const raw: string = PrefsStore.getStr('local_history', '');
    if (raw !== '') {
      try {
        const arr = JSON.parse(raw) as VideoCardItem[];
        if (Array.isArray(arr)) {
          PrefsStore.cachedLocalHistory = arr;
          return arr;
        }
      } catch (_e) {
      }
    }
    PrefsStore.cachedLocalHistory = [];
    return PrefsStore.cachedLocalHistory;
  }

  private static flushLocalHistoryImmediate(): void {
    if (PrefsStore.localHistoryFlushTimer >= 0) {
      clearTimeout(PrefsStore.localHistoryFlushTimer);
      PrefsStore.localHistoryFlushTimer = -1;
    }
    PrefsStore.localHistoryDirty = false;
    if (PrefsStore.cachedLocalHistory !== null) {
      try {
        PrefsStore.putStr('local_history', JSON.stringify(PrefsStore.cachedLocalHistory));
      } catch (_e) {
      }
    }
  }

  private static scheduleFlushLocalHistory(): void {
    if (PrefsStore.localHistoryFlushTimer >= 0) {
      clearTimeout(PrefsStore.localHistoryFlushTimer);
      PrefsStore.localHistoryFlushTimer = -1;
    }
    PrefsStore.localHistoryDirty = true;
    PrefsStore.scheduleCoalescedBgFlush(1400);
  }

  static bumpWatchProgressRev(): void {
    PrefsStore.watchProgressRevSeq += 1;
    const rev: number = PrefsStore.watchProgressRevSeq;
    if (Motion.remainingTransitionMs('player_hero_pop') > 0) {
      // 进度已写入缓存。只推迟封面进度条的全局刷新，连续更新只发布最后一次。
      void Motion.awaitTransitionSettle(900).then(() => {
        if (rev === PrefsStore.watchProgressRevSeq) {
          AppStorage.setOrCreate(StorageKeys.WATCH_PROGRESS_REV, rev);
        }
      });
      return;
    }
    AppStorage.setOrCreate(StorageKeys.WATCH_PROGRESS_REV, rev);
  }

  static loadProgressSec(bvid: string, cid: number = 0): number {
    const cleanBv: string = normalizeWatchBvid(bvid);
    if (cleanBv === '') {
      return 0;
    }
    const map: Record<string, number> = PrefsStore.getProgressMapCache();
    if (cid > 0) {
      const cidSuffix: string = ':' + String(Math.floor(cid));
      const partVal: number | undefined = map[cleanBv + cidSuffix] ?? (cleanBv !== bvid ? map[bvid + cidSuffix] : undefined);
      if (partVal !== undefined && Number.isFinite(partVal)) {
        return partVal;
      }
      // 多分 P 视频：若上次记录的是其他分 P，严禁将其进度串用到当前分 P
      const lastCidVal: number | undefined = map['__cid_' + cleanBv] ?? (cleanBv !== bvid ? map['__cid_' + bvid] : undefined);
      if (lastCidVal !== undefined && Number.isFinite(lastCidVal) && lastCidVal > 0 && lastCidVal !== Math.floor(cid)) {
        return 0;
      }
    }
    const v: number | undefined = map[cleanBv] ?? (cleanBv !== bvid ? map[bvid] : undefined);
    return v !== undefined && Number.isFinite(v) ? v : 0;
  }

  static loadProgressRecord(bvid: string, cid: number = 0, strictCid: boolean = false): WatchProgressRecord | null {
    const cleanBv: string = normalizeWatchBvid(bvid);
    if (cleanBv === '') {
      return null;
    }
    const map: Record<string, number> = PrefsStore.getProgressMapCache();
    const cleanCid: number = Number.isFinite(cid) && cid > 0 ? Math.floor(cid) : 0;
    let sec: number = 0;
    let done: boolean = false;
    let tsSec: number = 0;
    let matchedPart: boolean = false;

    if (cleanCid > 0) {
      const partKey: string = cleanBv + ':' + String(cleanCid);
      const rawPartKey: string = bvid + ':' + String(cleanCid);
      const partVal: number | undefined = map[partKey] ?? (cleanBv !== bvid ? map[rawPartKey] : undefined);
      const partDoneVal: number | undefined = map['__done_' + partKey];
      const partTsVal: number | undefined = map['__ts_' + partKey];
      if ((partVal !== undefined && Number.isFinite(partVal)) || partDoneVal === 1) {
        sec = partVal !== undefined && Number.isFinite(partVal) ? partVal : 0;
        done = partDoneVal === 1;
        tsSec = partTsVal !== undefined && Number.isFinite(partTsVal) ? partTsVal : 0;
        matchedPart = true;
      } else {
        if (strictCid) {
          return null;
        }
        const lastCidVal: number | undefined = map['__cid_' + cleanBv] ?? (cleanBv !== bvid ? map['__cid_' + bvid] : undefined);
        if (lastCidVal !== undefined && Number.isFinite(lastCidVal) && lastCidVal > 0 && lastCidVal !== cleanCid) {
          return null;
        }
      }
    }

    if (!matchedPart) {
      const v: number | undefined = map[cleanBv] ?? (cleanBv !== bvid ? map[bvid] : undefined);
      const doneVal: number | undefined = map['__done_' + cleanBv];
      const tsVal: number | undefined = map['__ts_' + cleanBv];
      sec = v !== undefined && Number.isFinite(v) ? v : 0;
      done = doneVal === 1;
      tsSec = tsVal !== undefined && Number.isFinite(tsVal) ? tsVal : 0;
    } else if (tsSec <= 0) {
      const bvTs: number | undefined = map['__ts_' + cleanBv];
      if (bvTs !== undefined && Number.isFinite(bvTs)) {
        tsSec = bvTs;
      }
    }

    if (!done && sec < 1) {
      return null;
    }
    return {
      progressSec: sec,
      durationSec: 0,
      completed: done,
      updatedAtMs: tsSec > 0 ? Math.floor(tsSec * 1000) : 0,
      source: 'local'
    };
  }

  static saveProgressSec(bvid: string, sec: number, cid: number = 0, completed: boolean = false): void {
    const cleanBv: string = normalizeWatchBvid(bvid);
    if (cleanBv === '' || !Number.isFinite(sec)) {
      return;
    }
    let map: Record<string, number> = PrefsStore.getProgressMapCache();
    const cleanSec: number = Math.max(0, Math.floor(sec));
    const cleanCid: number = Number.isFinite(cid) && cid > 0 ? Math.floor(cid) : 0;
    const nowSec: number = Math.floor(Date.now() / 1000);
    map[cleanBv] = cleanSec;
    map['__ts_' + cleanBv] = nowSec;
    map['__done_' + cleanBv] = completed ? 1 : 0;
    if (cleanCid > 0) {
      const partKey: string = cleanBv + ':' + String(cleanCid);
      map[partKey] = cleanSec;
      map['__ts_' + partKey] = nowSec;
      map['__done_' + partKey] = completed ? 1 : 0;
      map['__cid_' + cleanBv] = cleanCid;
    }
    const keys: string[] = Object.keys(map);
    if (keys.length > 1800) {
      const trimmed: Record<string, number> = {};
      for (let i = keys.length - 1400; i < keys.length; i++) {
        trimmed[keys[i]] = map[keys[i]];
      }
      map = trimmed;
      PrefsStore.cachedProgressMap = trimmed;
    }
    // 内存态立即生效，磁盘序列化错峰落盘，避免退场/切视频首帧主线程同步 JSON 序列化掉帧
    PrefsStore.scheduleFlushProgressMap();

    // 同步更新本地「继续观看」列表中对应视频的进度条
    const hist: VideoCardItem[] = PrefsStore.getLocalHistoryCache();
    let histChanged: boolean = false;
    for (let i = 0; i < hist.length; i++) {
      if (normalizeWatchBvid(hist[i].bvid) === cleanBv) {
        hist[i].progressSec = cleanSec;
        if (completed) {
          hist[i].badgeText = '已看完';
        } else if (hist[i].badgeText === '已看完') {
          hist[i].badgeText = '';
        }
        if (cleanCid > 0) {
          hist[i].cid = cleanCid;
        }
        hist[i].localWatchedAtSec = nowSec;
        histChanged = true;
        break;
      }
    }
    if (histChanged) {
      PrefsStore.scheduleFlushLocalHistory();
    }
    PrefsStore.bumpWatchProgressRev();
  }

  static deleteProgressEntry(bvid: string): void {
    const cleanBv: string = normalizeWatchBvid(bvid);
    if (cleanBv === '') {
      return;
    }
    const map: Record<string, number> = PrefsStore.getProgressMapCache();
    const keys: string[] = Object.keys(map);
    const next: Record<string, number> = {};
    let removed: boolean = false;
    const partPrefix: string = cleanBv + ':';
    const tsPartPrefix: string = '__ts_' + cleanBv + ':';
    const donePartPrefix: string = '__done_' + cleanBv + ':';
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      const match: boolean = k === cleanBv ||
        k === bvid ||
        k === '__cid_' + cleanBv ||
        k === '__cid_' + bvid ||
        k === '__ts_' + cleanBv ||
        k === '__done_' + cleanBv ||
        k.startsWith(partPrefix) ||
        k.startsWith(tsPartPrefix) ||
        k.startsWith(donePartPrefix);
      if (match) {
        removed = true;
      } else {
        next[k] = map[k];
      }
    }
    if (removed) {
      PrefsStore.cachedProgressMap = next;
      PrefsStore.scheduleFlushProgressMap();
      PrefsStore.bumpWatchProgressRev();
    }
  }

  static clearProgressMap(): void {
    PrefsStore.cachedProgressMap = {};
    PrefsStore.scheduleFlushProgressMap();
    PrefsStore.bumpWatchProgressRev();
  }

  // ===================== 番剧 / 合集选集排序偏好 =====================

  static loadBangumiEpisodeSortDesc(): boolean {
    return PrefsStore.getBool('episode_sort_desc', false);
  }

  static saveBangumiEpisodeSortDesc(desc: boolean): void {
    PrefsStore.putBool('episode_sort_desc', desc);
  }

  private static clipboardHandledChangeCountFallback: number = -1;

  static getClipboardHandledChangeCount(): number {
    if (PrefsStore.pref === null) {
      return PrefsStore.clipboardHandledChangeCountFallback;
    }
    const saved: number = Math.floor(PrefsStore.getNum('clipboard_handled_change_count_v1', -1));
    return Number.isFinite(saved) && saved > 0 ? saved : -1;
  }

  static setClipboardHandledChangeCount(count: number): void {
    if (!Number.isFinite(count) || count <= 0) {
      return;
    }
    const clean: number = Math.floor(count);
    PrefsStore.clipboardHandledChangeCountFallback = clean;
    PrefsStore.putNum('clipboard_handled_change_count_v1', clean);
    PrefsStore.flushPrefSync();
  }

  private static rememberedAudioOnlyFallback: boolean = false;

  static loadRememberedAudioOnlyMode(): boolean {
    if (PrefsStore.pref === null) {
      return PrefsStore.rememberedAudioOnlyFallback;
    }
    return PrefsStore.getBool('player_audio_only_remembered_v1', false);
  }

  static saveRememberedAudioOnlyMode(enabled: boolean): void {
    PrefsStore.rememberedAudioOnlyFallback = enabled;
    PrefsStore.putBool('player_audio_only_remembered_v1', enabled);
    PrefsStore.flushPrefSync();
  }

  private static historyLocalOnlyFallback: boolean = false;

  static loadHistoryLocalOnly(): boolean {
    if (PrefsStore.pref === null) {
      return PrefsStore.historyLocalOnlyFallback;
    }
    return PrefsStore.getBool('history_local_only_v1', false);
  }

  static saveHistoryLocalOnly(enabled: boolean): void {
    PrefsStore.historyLocalOnlyFallback = enabled;
    PrefsStore.putBool('history_local_only_v1', enabled);
    PrefsStore.flushPrefSync();
  }

  // ===================== 本地观看历史（游客兜底与「仅查看本机记录」） =====================

  private static readonly LOCAL_HISTORY_MAX_ITEMS: number = 200;

  static loadLocalHistory(): VideoCardItem[] {
    return PrefsStore.getLocalHistoryCache().slice();
  }

  private static sameHistoryIdentity(a: VideoCardItem, b: VideoCardItem): boolean {
    if (a.isLive || b.isLive) {
      const aRid: number = a.roomId > 0 ? a.roomId : a.aid;
      const bRid: number = b.roomId > 0 ? b.roomId : b.aid;
      return a.isLive === b.isLive && aRid > 0 && aRid === bRid;
    }
    if (a.isBangumi === true && b.isBangumi === true) {
      const aSid: number = a.seasonId ?? 0;
      const bSid: number = b.seasonId ?? 0;
      if (aSid > 0 && bSid > 0) {
        return aSid === bSid;
      }
      const aEp: number = a.epId ?? 0;
      const bEp: number = b.epId ?? 0;
      if (aEp > 0 && bEp > 0) {
        return aEp === bEp;
      }
    }
    const aBv: string = normalizeWatchBvid(a.bvid);
    const bBv: string = normalizeWatchBvid(b.bvid);
    return aBv !== '' && aBv === bBv;
  }

  static pushLocalHistory(item: VideoCardItem): void {
    if (PrefsStore.settings().incognitoMode) {
      return;
    }
    if (item.isLive && item.roomId <= 0) {
      return;
    }
    const hasBangumiId: boolean = item.isBangumi === true && ((item.seasonId ?? 0) > 0 || (item.epId ?? 0) > 0);
    if (!item.isLive && item.bvid === '' && !hasBangumiId) {
      return;
    }
    if (item.localWatchedAtSec === undefined || !Number.isFinite(item.localWatchedAtSec) || item.localWatchedAtSec <= 0) {
      item.localWatchedAtSec = Math.floor(Date.now() / 1000);
    }
    const list: VideoCardItem[] = PrefsStore.getLocalHistoryCache();
    const next: VideoCardItem[] = [item];
    for (let i = 0; i < list.length && next.length < PrefsStore.LOCAL_HISTORY_MAX_ITEMS; i++) {
      if (!PrefsStore.sameHistoryIdentity(list[i], item)) {
        next.push(list[i]);
      }
    }
    PrefsStore.cachedLocalHistory = next;
    PrefsStore.scheduleFlushLocalHistory();
  }

  static flushLocalHistoryNow(): void {
    PrefsStore.flushLocalHistoryImmediate();
  }

  static deleteLocalHistoryEntry(item: VideoCardItem): void {
    const next: VideoCardItem[] = PrefsStore.getLocalHistoryCache()
      .filter((v: VideoCardItem) => !PrefsStore.sameHistoryIdentity(v, item));
    PrefsStore.cachedLocalHistory = next;
    PrefsStore.flushLocalHistoryImmediate();
  }

  static deleteLocalHistoryItem(bvid: string): void {
    if (bvid === '') {
      return;
    }
    const next: VideoCardItem[] = PrefsStore.getLocalHistoryCache()
      .filter((v: VideoCardItem) => v.isLive || v.bvid !== bvid);
    PrefsStore.cachedLocalHistory = next;
    PrefsStore.flushLocalHistoryImmediate();
  }

  static clearLocalHistory(): void {
    PrefsStore.cachedLocalHistory = [];
    PrefsStore.flushLocalHistoryImmediate();
  }

  // ===================== AI 总结 / 视频笔记 / 离线缓存索引 =====================

  static loadAiSummaries(): AiSummaryItem[] {
    const raw: string = PrefsStore.getStr('ai_summaries', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as AiSummaryItem[];
      if (!Array.isArray(arr)) {
        return [];
      }
      const normalized: AiSummaryItem[] = [];
      let healed: boolean = false;
      for (let i = 0; i < arr.length; i++) {
        const cur: AiSummaryItem = arr[i];
        const fixed: AiSummaryItem = normalizeAiSummaryItem(cur);
        if (fixed !== cur) {
          healed = true;
        }
        normalized.push(fixed);
      }
      if (healed) {
        PrefsStore.putStr('ai_summaries', JSON.stringify(normalized));
      }
      return normalized;
    } catch (_e) {
      return [];
    }
  }

  static saveAiSummary(item: AiSummaryItem): AiSummaryItem[] {
    const safeItem: AiSummaryItem = normalizeAiSummaryItem(item);
    const list: AiSummaryItem[] = PrefsStore.loadAiSummaries();
    const next: AiSummaryItem[] = [safeItem];
    for (let i = 0; i < list.length && next.length < 60; i++) {
      if (list[i].bvid !== safeItem.bvid) {
        next.push(list[i]);
      }
    }
    PrefsStore.putStr('ai_summaries', JSON.stringify(next));
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    return next;
  }

  static deleteAiSummary(bvid: string): AiSummaryItem[] {
    const cleanBvid: string = bvid.trim();
    const list: AiSummaryItem[] = PrefsStore.loadAiSummaries().filter((it: AiSummaryItem) => it.bvid !== cleanBvid);
    PrefsStore.putStr('ai_summaries', JSON.stringify(list));
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    return list;
  }

  static loadNotes(): VideoNoteItem[] {
    const raw: string = PrefsStore.getStr('video_notes', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as VideoNoteItem[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static saveNote(note: VideoNoteItem): VideoNoteItem[] {
    const list: VideoNoteItem[] = PrefsStore.loadNotes();
    const next: VideoNoteItem[] = [note];
    for (let i = 0; i < list.length && next.length < 120; i++) {
      if (list[i].id !== note.id) {
        next.push(list[i]);
      }
    }
    PrefsStore.putStr('video_notes', JSON.stringify(next));
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    return next;
  }

  static deleteNote(id: string): VideoNoteItem[] {
    const list: VideoNoteItem[] = PrefsStore.loadNotes().filter((n: VideoNoteItem) => n.id !== id);
    PrefsStore.putStr('video_notes', JSON.stringify(list));
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    return list;
  }

  static loadOfflineCaches(): OfflineCacheItem[] {
    const raw: string = PrefsStore.getStr('offline_caches', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as OfflineCacheItem[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static saveOfflineCache(item: OfflineCacheItem): OfflineCacheItem[] {
    const list: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
    const next: OfflineCacheItem[] = [item];
    for (let i = 0; i < list.length; i++) {
      if (!(list[i].bvid === item.bvid && list[i].cid === item.cid)) {
        next.push(list[i]);
      }
    }
    PrefsStore.putStr('offline_caches', JSON.stringify(next));
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    return next;
  }

  private static unlinkOfflineCacheFileSafe(path: string): void {
    if (path === '') {
      return;
    }
    try {
      fileIo.unlinkSync(path);
    } catch (_e) {
    }
    try {
      fileIo.unlinkSync(path + '.part');
    } catch (_pe) {
    }
  }

  static deleteOfflineCache(bvid: string, cid: number): OfflineCacheItem[] {
    const key: string = bvid + '_' + String(cid);
    return PrefsStore.deleteOfflineCaches([key]);
  }

  static deleteOfflineCaches(keys: string[]): OfflineCacheItem[] {
    const keySet: Set<string> = new Set<string>(keys);
    const prev: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
    const list: OfflineCacheItem[] = [];
    const removedPaths: string[] = [];
    const keptPaths: Set<string> = new Set<string>();
    for (let i = 0; i < prev.length; i++) {
      const item: OfflineCacheItem = prev[i];
      const k: string = item.bvid + '_' + String(item.cid);
      if (keySet.has(k)) {
        if (item.filePath !== '') {
          removedPaths.push(item.filePath);
        }
      } else {
        list.push(item);
        if (item.filePath !== '') {
          keptPaths.add(item.filePath);
        }
      }
    }
    for (let i = 0; i < removedPaths.length; i++) {
      if (!keptPaths.has(removedPaths[i])) {
        PrefsStore.unlinkOfflineCacheFileSafe(removedPaths[i]);
      }
    }
    PrefsStore.putStr('offline_caches', JSON.stringify(list));
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    return list;
  }

  static markOfflineCachesSavedToGallery(keys: string[], savedAt: number = Date.now()): OfflineCacheItem[] {
    if (keys.length === 0) {
      return PrefsStore.loadOfflineCaches();
    }
    const keySet: Set<string> = new Set<string>(keys);
    const list: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
    let changed: boolean = false;
    for (let i = 0; i < list.length; i++) {
      const item: OfflineCacheItem = list[i];
      const k: string = item.bvid + '_' + String(item.cid);
      if (keySet.has(k)) {
        item.savedToGallery = true;
        item.gallerySavedAt = savedAt;
        changed = true;
      }
    }
    if (changed) {
      PrefsStore.putStr('offline_caches', JSON.stringify(list));
      AppStorage.setOrCreate('mineAssetsTick', Date.now());
    }
    return list;
  }

  // ===================== 多账号保存与配置 JSON 导入导出 =====================

  static loadSavedAccounts(): SavedAccountEntry[] {
    let raw: string = PrefsStore.getAuthSecret('saved_accounts_v1', VAULT_AAD_SAVED_ACCOUNTS, '');
    const legacyCfgRaw: string = PrefsStore.getStr('saved_accounts_v1', '');
    if (raw === '' && legacyCfgRaw !== '') {
      raw = legacyCfgRaw;
      PrefsStore.putAuthSecret('saved_accounts_v1', VAULT_AAD_SAVED_ACCOUNTS, raw);
    }
    if (legacyCfgRaw !== '' && (PrefsStore.getAuthStr('saved_accounts_v1', '') !== '' || raw === '')) {
      PrefsStore.putStr('saved_accounts_v1', '');
    }
    if (raw !== '') {
      try {
        const arr = JSON.parse(raw) as SavedAccountEntry[];
        if (Array.isArray(arr) && arr.length > 0) {
          return arr;
        }
      } catch (_e) {
      }
    }
    const bak: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    if (bak !== null && Array.isArray(bak.savedAccounts) && bak.savedAccounts.length > 0) {
      return bak.savedAccounts;
    }
    return [];
  }

  static saveAccountEntry(entry: SavedAccountEntry): SavedAccountEntry[] {
    if (entry.mid <= 0 || entry.cookieStr === '') {
      return PrefsStore.loadSavedAccounts();
    }
    const list: SavedAccountEntry[] = PrefsStore.loadSavedAccounts();
    let prevMatch: SavedAccountEntry | null = null;
    for (let i = 0; i < list.length; i++) {
      if (Math.floor(list[i].mid) === Math.floor(entry.mid)) {
        prevMatch = list[i];
        break;
      }
    }
    const savedMid: string = PrefsStore.getAuthStr('bili_app_ak_mid', '');
    const sameMidInStore: boolean = savedMid === String(Math.floor(entry.mid));
    const mergedCred: AppCredentialSnapshot = mergeSavedAccountAppCredentials(
      entry.appAccessKey,
      entry.appAccessKeyIssuer,
      entry.appRefreshToken,
      sameMidInStore ? PrefsStore.getAuthSecret('bili_app_ak', VAULT_AAD_APP_AK, '') : '',
      sameMidInStore ? PrefsStore.getAuthStr('bili_app_ak_appkey', '') : '',
      sameMidInStore ? PrefsStore.getAuthSecret('bili_app_ak_refresh', VAULT_AAD_REFRESH_TOKEN, '') : '',
      prevMatch !== null ? prevMatch.appAccessKey : undefined,
      prevMatch !== null ? prevMatch.appAccessKeyIssuer : undefined,
      prevMatch !== null ? prevMatch.appRefreshToken : undefined
    );
    const enriched: SavedAccountEntry = {
      mid: entry.mid,
      uname: entry.uname,
      face: entry.face,
      cookieStr: entry.cookieStr,
      updatedAt: entry.updatedAt,
      appAccessKey: mergedCred.appAccessKey !== '' ? mergedCred.appAccessKey : undefined,
      appAccessKeyIssuer: mergedCred.appAccessKeyIssuer !== '' ? mergedCred.appAccessKeyIssuer : undefined,
      appRefreshToken: mergedCred.appRefreshToken !== '' ? mergedCred.appRefreshToken : undefined
    };
    const next: SavedAccountEntry[] = [enriched];
    for (let i = 0; i < list.length && next.length < 8; i++) {
      if (list[i].mid !== entry.mid) {
        next.push(list[i]);
      }
    }
    const json: string = JSON.stringify(next);
    PrefsStore.putAuthSecret('saved_accounts_v1', VAULT_AAD_SAVED_ACCOUNTS, json);
    if (PrefsStore.getStr('saved_accounts_v1', '') !== '') {
      PrefsStore.putStr('saved_accounts_v1', '');
    }
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    const cookiesObj: Record<string, string> = existing !== null && existing.cookies !== undefined ? existing.cookies : {};
    PrefsStore.writeAuthBackupFile(cookiesObj, PrefsStore.isExplicitLogout(), next);
    return next;
  }

  static removeAccountEntry(mid: number): SavedAccountEntry[] {
    const next: SavedAccountEntry[] = PrefsStore.loadSavedAccounts().filter((a: SavedAccountEntry) => a.mid !== mid);
    const json: string = JSON.stringify(next);
    PrefsStore.putAuthSecret('saved_accounts_v1', VAULT_AAD_SAVED_ACCOUNTS, json);
    if (PrefsStore.getStr('saved_accounts_v1', '') !== '') {
      PrefsStore.putStr('saved_accounts_v1', '');
    }
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    const cookiesObj: Record<string, string> = existing !== null && existing.cookies !== undefined ? existing.cookies : {};
    PrefsStore.writeAuthBackupFile(cookiesObj, PrefsStore.isExplicitLogout(), next);
    return next;
  }

  private static cachedIgnoredUpdateVerCode: number | null = null;

  static knownSettingKeys(): string[] {
    return Object.keys(defaultAppSettings());
  }

  static getIgnoredUpdateVersionCode(): number {
    if (PrefsStore.cachedIgnoredUpdateVerCode !== null) {
      return PrefsStore.cachedIgnoredUpdateVerCode;
    }
    const raw: string = PrefsStore.getStr(IGNORED_UPDATE_VER_CODE_KEY, '0');
    const n: number = Number(raw);
    const clean: number = Number.isSafeInteger(n) && n > 0 ? n : 0;
    PrefsStore.cachedIgnoredUpdateVerCode = clean;
    return clean;
  }

  static setIgnoredUpdateVersionCode(versionCode: number): void {
    const clean: number = Number.isSafeInteger(versionCode) && versionCode > 0 ? versionCode : 0;
    PrefsStore.cachedIgnoredUpdateVerCode = clean;
    PrefsStore.putStr(IGNORED_UPDATE_VER_CODE_KEY, String(clean));
  }

  private static applyImportedVisualState(prev: AppSettings, next: AppSettings): void {
    const materialChanged: boolean = next.materialQuality !== prev.materialQuality ||
      next.hdsOn !== prev.hdsOn ||
      next.dockGlassStrength !== prev.dockGlassStrength ||
      next.floatingGlassInvertMode !== prev.floatingGlassInvertMode ||
      next.playerGlassTier !== prev.playerGlassTier ||
      next.topBarMaskStyle !== prev.topBarMaskStyle ||
      next.glassTopBarOn !== prev.glassTopBarOn ||
      next.glassDockOn !== prev.glassDockOn ||
      next.glassStoryRailOn !== prev.glassStoryRailOn ||
      next.commentTouchLight !== prev.commentTouchLight ||
      next.glassCommentOn !== prev.glassCommentOn ||
      next.glassSheetOn !== prev.glassSheetOn ||
      next.commentSendImmersive !== prev.commentSendImmersive;
    if (materialChanged) {
      Mat.invalidate();
    }
    if (next.accentId !== prev.accentId) {
      applyAccentColor(next.accentId);
    }
    if (next.pureBlackDark !== prev.pureBlackDark) {
      applyPureBlackDark(next.pureBlackDark);
    }
    const prevMode: string = normalizeThemeMode(prev.themeMode);
    const nextMode: string = normalizeThemeMode(next.themeMode);
    if (nextMode !== prevMode) {
      requestThemeSwitch(nextMode);
    }
  }

  /** 统计当前偏好配置偏离出厂默认值的项数与分域明细，供设置页角标与恢复确认抽屉实时展示 */
  static inspectResetDefaults(options?: PrefsResetOptions): PrefsResetSummary {
    const opts: PrefsResetOptions = normalizePrefsResetOptions(options);
    return summarizeResetImpact(
      PrefsStore.settings(),
      defaultAppSettings(),
      opts,
      PrefsStore.loadBlockedMids().length,
      PrefsStore.loadBlockedKeywords().length
    );
  }

  /**
   * 同步恢复默认设置（绝不退出登录、绝不删除观看历史/离线缓存/笔记/AI 总结记录/歌单/隐私同意状态）：
   * - 默认保留个人黑白名单、屏蔽词、UP 备注与 WebDAV/API 密钥，可通过 options 按需一并清空；
   * - 同步复位辅助 UI 偏好键并即时刷新主题、强调色、纯黑模式、材质缓存与全局缩放，免重启秒生效。
   */
  static resetToDefaults(options?: PrefsResetOptions): PrefsResetExecutionResult {
    const opts: PrefsResetOptions = normalizePrefsResetOptions(options);
    const prev: AppSettings = JSON.parse(JSON.stringify(PrefsStore.settings())) as AppSettings;
    const prevWidgetSource: WidgetDataSource = normalizeWidgetDataSource(prev.widgetDataSource);
    const summary: PrefsResetSummary = PrefsStore.inspectResetDefaults(opts);
    const next: AppSettings = buildResetAppSettings(prev, defaultAppSettings(), opts);

    let clearedExternalRules: boolean = false;
    if (!opts.keepPersonalRules) {
      const hadExt: boolean = PrefsStore.loadBlockedMids().length > 0 || PrefsStore.loadBlockedKeywords().length > 0;
      PrefsStore.saveBlockedMids([]);
      PrefsStore.saveBlockedKeywords([]);
      clearedExternalRules = hadExt;
    }

    // 同步复位散落于 app_settings_v2 之外的轻量界面偏好键（不触碰登录态、历史、缓存、笔记与歌单）
    PrefsStore.saveBangumiEpisodeSortDesc(false);
    PrefsStore.saveHistoryLocalOnly(false);
    PrefsStore.saveBigImgQuality('orig');
    PrefsStore.saveLastImageSaveDirUri('');
    PrefsStore.saveImageDownloadDirUri('');
    PrefsStore.setIgnoredUpdateVersionCode(0);
    PrefsStore.saveAudioLoopMode(AUDIO_LOOP_MODE_LIST);
    AppStorage.setOrCreate(StorageKeys.AUDIO_LOOP_MODE, AUDIO_LOOP_MODE_LIST);

    PrefsStore.saveSettings(next);
    const saved: AppSettings = PrefsStore.settings();
    PrefsStore.applyImportedVisualState(prev, saved);
    const nextWidgetSource: WidgetDataSource = normalizeWidgetDataSource(saved.widgetDataSource);

    return {
      ok: true,
      resetFieldCount: summary.totalModified,
      clearedExternalRules: clearedExternalRules,
      iconResetAttempted: false,
      iconResetOk: true,
      iconResetErrorCode: 0,
      widgetDataSourceChanged: nextWidgetSource !== prevWidgetSource,
      nextWidgetDataSource: nextWidgetSource,
      toastText: formatResetResultToast(summary, opts, false)
    };
  }

  /**
   * 异步恢复默认设置：在同步重置全部应用内设置的基础上，若当前使用了自定义桌面图标，
   * 同步尝试通过系统 API 切回经典默认图标；若受系统自定义主题或分身限制失败则如实保持 appIcon 字段并给出提示。
   */
  static async resetToDefaultsAsync(options?: PrefsResetOptions): Promise<PrefsResetExecutionResult> {
    const opts: PrefsResetOptions = normalizePrefsResetOptions(options);
    const prevIcon: string = PrefsStore.settings().appIcon.trim();
    const summaryBefore: PrefsResetSummary = PrefsStore.inspectResetDefaults(opts);
    const res: PrefsResetExecutionResult = PrefsStore.resetToDefaults(opts);
    if (prevIcon === '') {
      return res;
    }
    res.iconResetAttempted = true;
    try {
      await bundleManager.setAlternateIcon('');
      res.iconResetOk = true;
      return res;
    } catch (e) {
      const err = e as BusinessError;
      if (err.code === 17700309) {
        res.iconResetOk = true;
        return res;
      }
      res.iconResetOk = false;
      res.iconResetErrorCode = err.code !== undefined ? err.code : -1;
      const cur: AppSettings = PrefsStore.settings();
      if (cur.appIcon !== prevIcon) {
        cur.appIcon = prevIcon;
        PrefsStore.saveSettings(cur);
      }
      res.toastText = formatResetResultToast(summaryBefore, opts, true);
      return res;
    }
  }

  static exportSettingsJson(): string {
    const cloned = JSON.parse(JSON.stringify(PrefsStore.settings())) as AppSettings;
    // 防御性脱敏：即使直接调用纯设置导出，也绝不泄露 WebDAV 密码与 API Key
    cloned.webDavPass = '';
    cloned.aiApiKey = '';
    cloned.asrApiKey = '';
    cloned.danmakuCustomFontPath = sanitizeBackupFontPath(cloned.danmakuCustomFontPath);
    return JSON.stringify(cloned, null, 2);
  }

  static importSettingsJson(raw: string, strategy: BackupImportStrategy = 'overwrite'): boolean {
    return PrefsStore.applySettingsJson(raw, strategy, false);
  }

  /** 只合并常规设置，不解密、不询问口令。整个写入流程同步完成，避免中途覆盖用户编辑。 */
  static importWebDavStartupBackup(raw: string): boolean {
    return PrefsStore.applySettingsJson(raw, 'merge', true);
  }

  private static applySettingsJson(raw: string, strategy: BackupImportStrategy, startup: boolean): boolean {
    const clean: string = raw.trim();
    if (clean === '') {
      return false;
    }
    const inspect: BackupInspectResult = inspectCloudBackupJson(clean, PrefsStore.knownSettingKeys());
    if (!inspect.valid || inspect.kind === 'filter_rules') {
      return false;
    }
    const prev: AppSettings = PrefsStore.settings();
    if (startup && (!prev.webDavPullOnStartup || !isNewerWebDavBackup(inspect, prev.webDavLastSyncAt))) {
      return false;
    }
    try {
      const parsed = JSON.parse(clean) as Record<string, Object>;
      if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
        return false;
      }
      const hasSettingsWrapper: boolean = parsed['settings'] !== undefined &&
        parsed['settings'] !== null &&
        typeof parsed['settings'] === 'object' &&
        !Array.isArray(parsed['settings']);
      // 手动导入允许兼容旧格式，静默导入只接受明确的当前版本或由 schema 推导的版本。
      if (startup && (!hasSettingsWrapper ||
        (parsed['schemaVersion'] !== undefined && parsed['schemaVersion'] !== inspect.schemaVersion))) {
        return false;
      }
      const incomingSettingsObj: Record<string, Object> = hasSettingsWrapper
        ? (parsed['settings'] as Record<string, Object>)
        : parsed;
      const mergedObj: Record<string, Object> = mergeBackupSettingsJsonPayload(
        prev,
        incomingSettingsObj,
        strategy
      );
      const mergedJson: string = JSON.stringify(mergedObj);
      const normalized: AppSettings = PrefsStore.loadSettingsFromDisk(mergedJson);
      keepLocalWebDavSettings(prev, normalized, startup);
      if (startup) {
        normalized.webDavLastSyncAt = inspect.exportedAt;
        PrefsStore.normalizeImportedFont(normalized);
      }
      if (hasSettingsWrapper) {
        if (Array.isArray(parsed['blockedMids'])) {
          const nextMids: number[] = mergeBackupNumberLists(
            PrefsStore.loadBlockedMids(),
            parsed['blockedMids'] as Object[],
            strategy
          );
          PrefsStore.saveBlockedMids(nextMids);
        }
        if (Array.isArray(parsed['blockedKeywords'])) {
          const nextKws: string[] = mergeBackupStringLists(
            PrefsStore.loadBlockedKeywords(),
            parsed['blockedKeywords'] as Object[],
            strategy
          );
          PrefsStore.saveBlockedKeywords(nextKws);
        }
        if (Array.isArray(parsed['listenUpSources'])) {
          const nextUpSources: ListenUpSourceItem[] = mergeBackupListenUpSources(
            PrefsStore.loadListenUpSources(),
            parsed['listenUpSources'] as Object,
            strategy
          );
          PrefsStore.saveListenUpSources(nextUpSources);
        }
      }
      PrefsStore.saveSettings(normalized);
      if (startup) {
        PrefsStore.applyImportedVisualState(prev, PrefsStore.settings());
      }
      return true;
    } catch (_e) {
      return false;
    }
  }

  /** 导出完整云同步备份包（含设置、全局屏蔽规则、本地黑名单、白名单、UP 备注、弹幕屏蔽词及听视频 UP 主来源列表；默认剔除敏感 API Key 与 WebDAV 密码） */
  static exportCloudBackupJson(includeSecrets: boolean = false): string {
    return buildCloudBackupBundleJson(
      PrefsStore.settings(),
      includeSecrets,
      PrefsStore.loadBlockedMids(),
      PrefsStore.loadBlockedKeywords(),
      null,
      PrefsStore.loadListenUpSources()
    );
  }

  /** 导出含 AES-256-GCM 加密 API Key 的完整备份包（AI / 语音转写 API Key 仅以口令密文存储，严禁明文落盘或上传；始终不含 Cookie 与 WebDAV 密码） */
  static async exportCloudBackupJsonWithEncryptedSecrets(passphrase: string): Promise<string> {
    const cfg: AppSettings = PrefsStore.settings();
    let enc: EncryptedBackupSecrets | null = null;
    if (hasAnyConfiguredApiKey(cfg)) {
      enc = await encryptBackupSecrets(
        {
          aiApiKey: cfg.aiApiKey.trim(),
          asrApiKey: cfg.asrApiKey.trim()
        },
        passphrase
      );
    }
    return buildCloudBackupBundleJson(
      cfg,
      false,
      PrefsStore.loadBlockedMids(),
      PrefsStore.loadBlockedKeywords(),
      enc,
      PrefsStore.loadListenUpSources()
    );
  }

  static inspectCloudBackup(raw: string): BackupInspectResult {
    return inspectCloudBackupJson(raw, PrefsStore.knownSettingKeys());
  }

  static inspectFilterRules(raw: string): BackupInspectResult {
    return inspectFilterRulesJson(raw);
  }

  /**
   * 导入全量配置备份（兼容常规 JSON、含 AES-256-GCM 加密 API Key 的备份包以及旧版纯 AppSettings JSON）：
   * - 支持 merge（智能合并：保留本机既有列表与备份未涵盖的新增字段）与 overwrite（完全覆盖）两种冲突策略；
   * - 若备份包包含加密密钥且未提供口令且未选择跳过，提前返回 needPassphrase=true，绝不破坏当前本机设置；
   * - 若口令校验失败或非 BalaBala 配置文件，提前中止并返回明确错误，不覆盖任何已有配置；
   * - 恢复后自动保留本机已配置的 WebDAV 凭据、空降助手私人 ID（若备份为空）及未在备份包中覆盖的本地 API Key，
   *   并实时触发主题、强调色与纯黑深色模式生效。
   */
  static async importCloudBackupJson(
    raw: string,
    passphrase: string = '',
    skipEncryptedSecrets: boolean = false,
    strategy: BackupImportStrategy = 'overwrite'
  ): Promise<CloudBackupImportResult> {
    const clean: string = raw.trim();
    if (clean === '') {
      return { ok: false, needPassphrase: false, restoredApiKeys: false, errorMsg: '备份内容为空' };
    }
    const inspect: BackupInspectResult = PrefsStore.inspectCloudBackup(clean);
    if (!inspect.valid) {
      return {
        ok: false,
        needPassphrase: false,
        restoredApiKeys: false,
        errorMsg: inspect.errorMsg !== '' ? inspect.errorMsg : 'JSON 格式无效，请检查内容'
      };
    }
    if (inspect.kind === 'filter_rules') {
      return {
        ok: false,
        needPassphrase: false,
        restoredApiKeys: false,
        errorMsg: '检测到这是「独立屏蔽规则」文件，请在「独立屏蔽规则」入口导入以免影响其他设置'
      };
    }

    let parsed: Record<string, Object> | null = null;
    try {
      const obj = JSON.parse(clean) as Record<string, Object>;
      if (obj !== null && typeof obj === 'object' && !Array.isArray(obj)) {
        parsed = obj;
      }
    } catch (_e) {
      parsed = null;
    }
    if (parsed === null) {
      return { ok: false, needPassphrase: false, restoredApiKeys: false, errorMsg: 'JSON 格式无效，请检查内容' };
    }

    const encSecrets: EncryptedBackupSecrets | null = extractEncryptedSecretsFromObject(parsed);
    let decryptedAiKey: string = '';
    let decryptedAsrKey: string = '';
    let restoredApiKeys: boolean = false;

    if (encSecrets !== null && !skipEncryptedSecrets) {
      if (passphrase === '') {
        return {
          ok: false,
          needPassphrase: true,
          restoredApiKeys: false,
          errorMsg: '检测到加密保护的 API Key，请输入备份口令解密'
        };
      }
      const dec: BackupDecryptResult = await decryptBackupSecrets(encSecrets, passphrase);
      if (!dec.ok || dec.secrets === null) {
        return {
          ok: false,
          needPassphrase: true,
          restoredApiKeys: false,
          errorMsg: dec.errorMsg !== '' ? dec.errorMsg : '备份口令错误，请重试'
        };
      }
      decryptedAiKey = dec.secrets.aiApiKey;
      decryptedAsrKey = dec.secrets.asrApiKey;
      restoredApiKeys = decryptedAiKey !== '' || decryptedAsrKey !== '';
    }

    const prev: AppSettings = JSON.parse(JSON.stringify(PrefsStore.settings())) as AppSettings;
    const savedUrl: string = prev.webDavUrl;
    const savedRemoteDir: string = prev.webDavRemoteDir;
    const savedUser: string = prev.webDavUser;
    const savedPass: string = prev.webDavPass;
    const savedFile: string = prev.webDavFileName;
    const savedAiKey: string = prev.aiApiKey;
    const savedAsrKey: string = prev.asrApiKey;
    const savedSponsorUserId: string = prev.sponsorUserId;

    const ok: boolean = PrefsStore.importSettingsJson(clean, strategy);
    if (!ok) {
      return { ok: false, needPassphrase: false, restoredApiKeys: false, errorMsg: '配置解析失败，请检查 JSON 内容' };
    }

    const restored: AppSettings = PrefsStore.settings();
    const hadPlainKeys: boolean = restored.aiApiKey.trim() !== '' ||
      restored.asrApiKey.trim() !== '';
    const mergedDav: WebDavRestoredConfig = mergeRestoredWebDavConfig(
      restored.webDavUrl,
      restored.webDavRemoteDir,
      savedUrl,
      savedRemoteDir,
      savedFile
    );
    restored.webDavUrl = mergedDav.webDavUrl;
    restored.webDavRemoteDir = mergedDav.webDavRemoteDir;
    if (restored.webDavUser === '' && savedUser !== '') {
      restored.webDavUser = savedUser;
    }
    if (restored.webDavPass === '' && savedPass !== '') {
      restored.webDavPass = savedPass;
    }
    if (restored.webDavFileName === '' && savedFile !== '') {
      restored.webDavFileName = savedFile;
    }
    // 自动上传属于设备侧网络行为开关，跨端恢复备份时保留本机显式选择，避免远端备份静默开启本机自动上传
    restored.webDavAutoSync = prev.webDavAutoSync;
    if (decryptedAiKey !== '') {
      restored.aiApiKey = decryptedAiKey;
    } else if (restored.aiApiKey === '' && savedAiKey !== '') {
      restored.aiApiKey = savedAiKey;
    }
    if (decryptedAsrKey !== '') {
      restored.asrApiKey = decryptedAsrKey;
    } else if (restored.asrApiKey === '' && savedAsrKey !== '') {
      restored.asrApiKey = savedAsrKey;
    }
    if (restored.sponsorUserId.trim() === '' && savedSponsorUserId.trim() !== '') {
      restored.sponsorUserId = savedSponsorUserId;
    }

    const fontWarn: string = PrefsStore.normalizeImportedFont(restored);
    let warningMsg: string = inspect.warningMsg;
    if (fontWarn !== '') {
      warningMsg = warningMsg !== '' ? (warningMsg + '；' + fontWarn) : fontWarn;
    }

    PrefsStore.saveSettings(restored);
    PrefsStore.applyImportedVisualState(prev, restored);
    return {
      ok: true,
      needPassphrase: false,
      restoredApiKeys: restoredApiKeys || hadPlainKeys,
      errorMsg: '',
      warningMsg: warningMsg,
      strategy: strategy
    };
  }

  // 跨设备或重装换包名后若自定义弹幕字体文件在本机沙箱不存在，自动安全回退默认字体。
  private static normalizeImportedFont(restored: AppSettings): string {
    if (PrefsStore.ready && restored.danmakuFontFamily === 'custom') {
      const fontOk: boolean = restored.danmakuCustomFontPath !== '' &&
        DanmakuFontManager.ensureCustomFontLoaded(restored.danmakuCustomFontPath);
      if (!fontOk) {
        restored.danmakuFontFamily = DANMAKU_FONT_DEFAULT;
        restored.danmakuCustomFontPath = '';
        restored.danmakuCustomFontName = '';
        return '自定义弹幕字体文件未随 JSON 迁移，已回退默认字体';
      }
    }
    return '';
  }

  /** 导出独立屏蔽过滤规则包（对齐 PiliNara 规则分享与迁移） */
  static exportFilterRulesJson(): string {
    return buildFilterRulesBundleJson(PrefsStore.settings(), PrefsStore.loadBlockedMids());
  }

  static importFilterRulesJson(raw: string, strategy: BackupImportStrategy = 'merge'): boolean {
    const cfg: AppSettings = JSON.parse(JSON.stringify(PrefsStore.settings())) as AppSettings;
    const res: ParsedFilterRulesResult = applyImportedFilterRulesToSettings(raw, cfg, strategy);
    if (!res.ok) {
      return false;
    }
    if (res.blockedMids !== null) {
      const nextMids: number[] = mergeBackupNumberLists(
        PrefsStore.loadBlockedMids(),
        res.blockedMids as Object[],
        strategy
      );
      PrefsStore.saveBlockedMids(nextMids);
    }
    PrefsStore.saveSettings(cfg);
    return true;
  }

  // ===================== UP 本地备注 / 共享白名单 / 本地无限黑名单 / 已关注缓存 =====================

  static getUpRemark(mid: number): string {
    if (mid <= 0) {
      return '';
    }
    const v: string | undefined = PrefsStore.settings().upRemarks[String(mid)];
    return v !== undefined ? v.trim() : '';
  }

  static setUpRemark(mid: number, remark: string): void {
    if (mid <= 0) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const clean: string = remark.trim();
    const nextMap: Record<string, string> = {};
    const ks: string[] = Object.keys(cfg.upRemarks);
    const key: string = String(mid);
    for (let i = 0; i < ks.length; i++) {
      if (ks[i] !== key) {
        nextMap[ks[i]] = cfg.upRemarks[ks[i]];
      }
    }
    if (clean !== '') {
      nextMap[key] = clean;
    }
    cfg.upRemarks = nextMap;
    PrefsStore.saveSettings(cfg);
  }

  static formatUpName(mid: number, origName: string): string {
    if (mid <= 0) {
      return origName;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const rm: string | undefined = cfg.upRemarks[String(mid)];
    if (rm === undefined || rm.trim() === '') {
      return origName;
    }
    const clean: string = rm.trim();
    if (cfg.remarkReplaceName) {
      return clean;
    }
    if (origName === '') {
      return clean;
    }
    return origName + ' (' + clean + ')';
  }

  static isWhitelistedUp(mid: number): boolean {
    if (mid <= 0) {
      return false;
    }
    const list: BlockedUpEntry[] = PrefsStore.settings().homeFilter.whitelistUps;
    for (let i = 0; i < list.length; i++) {
      if (list[i].mid === mid) {
        return true;
      }
    }
    return false;
  }

  static toggleWhitelistUp(mid: number, name: string): boolean {
    if (mid <= 0) {
      return false;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const list: BlockedUpEntry[] = cfg.homeFilter.whitelistUps;
    const next: BlockedUpEntry[] = [];
    let existed: boolean = false;
    for (let i = 0; i < list.length; i++) {
      if (list[i].mid === mid) {
        existed = true;
      } else {
        next.push(list[i]);
      }
    }
    if (!existed) {
      next.push({ mid: mid, name: name });
    }
    cfg.homeFilter.whitelistUps = next;
    PrefsStore.saveSettings(cfg);
    return !existed;
  }

  static isBlockedUp(mid: number): boolean {
    const cleanMid: number = Number.isFinite(mid) ? Math.floor(mid) : 0;
    if (cleanMid <= 0) {
      return false;
    }
    if (PrefsStore.loadBlockedMids().indexOf(cleanMid) >= 0) {
      return true;
    }
    const ups: BlockedUpEntry[] = PrefsStore.settings().homeFilter.blockedUps;
    for (let i = 0; i < ups.length; i++) {
      const m: number = Number(ups[i].mid);
      if (Number.isFinite(m) && Math.floor(m) === cleanMid) {
        return true;
      }
    }
    return false;
  }

  static addLocalBlockedUp(mid: number, name: string, note?: string, blockedAt?: number): void {
    const cleanMid: number = Number.isFinite(mid) && mid > 0 ? Math.floor(mid) : 0;
    const cleanName: string = name.trim();
    if (cleanMid <= 0 && cleanName === '') {
      return;
    }
    const cleanNote: string = sanitizeBlockedUpNote(note);
    const explicitTime: number = normalizeBlockedAtMs(blockedAt);
    if (cleanMid > 0) {
      PrefsStore.addBlockedMid(cleanMid);
    }
    const cfg: AppSettings = PrefsStore.settings();
    let existingIdx: number = -1;
    const lowerName: string = cleanName.toLowerCase();
    for (let i = 0; i < cfg.homeFilter.blockedUps.length; i++) {
      const entry: BlockedUpEntry = cfg.homeFilter.blockedUps[i];
      const em: number = Number(entry.mid);
      const entryMid: number = Number.isFinite(em) && em > 0 ? Math.floor(em) : 0;
      if ((cleanMid > 0 && entryMid === cleanMid) ||
        (cleanMid <= 0 && entryMid <= 0 && (entry.name ?? '').trim().toLowerCase() === lowerName)) {
        existingIdx = i;
        break;
      }
    }
    if (existingIdx < 0) {
      const nextEntry: BlockedUpEntry = {
        mid: cleanMid,
        name: cleanName,
        blockedAt: explicitTime > 0 ? explicitTime : Date.now()
      };
      if (cleanNote !== '') {
        nextEntry.note = cleanNote;
      }
      cfg.homeFilter.blockedUps.push(nextEntry);
      PrefsStore.saveSettings(cfg);
    } else {
      const prev: BlockedUpEntry = cfg.homeFilter.blockedUps[existingIdx];
      const prevName: string = (prev.name ?? '').trim();
      const prevTime: number = normalizeBlockedAtMs(prev.blockedAt);
      const prevNote: string = sanitizeBlockedUpNote(prev.note);
      const nextName: string = (cleanMid > 0 && prevName === '' && cleanName !== '') ? cleanName : prevName;
      const nextTime: number = prevTime > 0 ? prevTime : explicitTime;
      const nextNote: string = cleanNote !== '' ? cleanNote : prevNote;
      const changed: boolean = nextName !== prevName || nextTime !== prevTime || nextNote !== prevNote;
      if (changed) {
        const updated: BlockedUpEntry = { mid: cleanMid, name: nextName };
        if (nextTime > 0) {
          updated.blockedAt = nextTime;
        }
        if (nextNote !== '') {
          updated.note = nextNote;
        }
        cfg.homeFilter.blockedUps[existingIdx] = updated;
        PrefsStore.saveSettings(cfg);
      }
    }
  }

  /** 更新本地黑名单条目的拉黑备注（支持 UID 条目、仅昵称条目与遗留 blocked_mids 孤儿条目） */
  static updateLocalBlockedUpNote(mid: number, name: string, note: string): boolean {
    const cleanMid: number = Number.isFinite(mid) && mid > 0 ? Math.floor(mid) : 0;
    const cleanName: string = name.trim();
    if (cleanMid <= 0 && cleanName === '') {
      return false;
    }
    const cleanNote: string = sanitizeBlockedUpNote(note);
    const cfg: AppSettings = PrefsStore.settings();
    const lowerName: string = cleanName.toLowerCase();
    let targetIdx: number = -1;
    for (let i = 0; i < cfg.homeFilter.blockedUps.length; i++) {
      const entry: BlockedUpEntry = cfg.homeFilter.blockedUps[i];
      const em: number = Number(entry.mid);
      const entryMid: number = Number.isFinite(em) && em > 0 ? Math.floor(em) : 0;
      if ((cleanMid > 0 && entryMid === cleanMid) ||
        (cleanMid <= 0 && entryMid <= 0 && (entry.name ?? '').trim().toLowerCase() === lowerName)) {
        targetIdx = i;
        break;
      }
    }
    if (targetIdx >= 0) {
      const prev: BlockedUpEntry = cfg.homeFilter.blockedUps[targetIdx];
      const prevTime: number = normalizeBlockedAtMs(prev.blockedAt);
      const updated: BlockedUpEntry = {
        mid: cleanMid > 0 ? cleanMid : 0,
        name: (prev.name ?? '').trim() !== '' ? (prev.name ?? '').trim() : cleanName
      };
      if (prevTime > 0) {
        updated.blockedAt = prevTime;
      }
      if (cleanNote !== '') {
        updated.note = cleanNote;
      }
      cfg.homeFilter.blockedUps[targetIdx] = updated;
      PrefsStore.saveSettings(cfg);
      return true;
    }
    // 兼容仅存在于遗留 blocked_mids 的孤儿 UID：补录进 blockedUps 以便持久化备注（不伪造时间戳）
    if (cleanMid > 0 && PrefsStore.loadBlockedMids().indexOf(cleanMid) >= 0) {
      const promoted: BlockedUpEntry = { mid: cleanMid, name: cleanName };
      if (cleanNote !== '') {
        promoted.note = cleanNote;
      }
      cfg.homeFilter.blockedUps.push(promoted);
      PrefsStore.saveSettings(cfg);
      return true;
    }
    return false;
  }

  /** 统一按条目解除本地屏蔽（同时兼容 UID 条目与仅昵称条目） */
  static removeLocalBlockedUpEntry(mid: number, name: string): void {
    const cleanMid: number = Number.isFinite(mid) && mid > 0 ? Math.floor(mid) : 0;
    if (cleanMid > 0) {
      PrefsStore.removeLocalBlockedUp(cleanMid);
      return;
    }
    const lowerName: string = name.trim().toLowerCase();
    if (lowerName === '') {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const next: BlockedUpEntry[] = [];
    for (let i = 0; i < cfg.homeFilter.blockedUps.length; i++) {
      const entry: BlockedUpEntry = cfg.homeFilter.blockedUps[i];
      const em: number = Number(entry.mid);
      const entryMid: number = Number.isFinite(em) && em > 0 ? Math.floor(em) : 0;
      if (!(entryMid <= 0 && (entry.name ?? '').trim().toLowerCase() === lowerName)) {
        next.push(entry);
      }
    }
    cfg.homeFilter.blockedUps = next;
    PrefsStore.saveSettings(cfg);
  }

  static removeLocalBlockedUp(mid: number): void {
    const cleanMid: number = Number.isFinite(mid) ? Math.floor(mid) : 0;
    if (cleanMid <= 0) {
      return;
    }
    PrefsStore.removeBlockedMid(cleanMid);
    const cfg: AppSettings = PrefsStore.settings();
    const next: BlockedUpEntry[] = [];
    for (let i = 0; i < cfg.homeFilter.blockedUps.length; i++) {
      const em: number = Number(cfg.homeFilter.blockedUps[i].mid);
      if (!(Number.isFinite(em) && Math.floor(em) === cleanMid)) {
        next.push(cfg.homeFilter.blockedUps[i]);
      }
    }
    cfg.homeFilter.blockedUps = next;
    PrefsStore.saveSettings(cfg);
  }

  static loadFollowedMids(expectedAuthTag?: string): number[] {
    if (expectedAuthTag !== undefined) {
      const cleanAuth: string = expectedAuthTag.trim();
      if (cleanAuth === '' || cleanAuth === 'guest') {
        return [];
      }
      const savedAuth: string = PrefsStore.getStr('followed_mids_auth', '');
      if (savedAuth !== '' && savedAuth !== cleanAuth) {
        return [];
      }
    }
    const raw: string = PrefsStore.getStr('followed_mids_cache', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as number[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static saveFollowedMids(mids: number[], authTag?: string): void {
    if (mids.length === 0) {
      return;
    }
    PrefsStore.applyFollowedMidDelta(mids, [], authTag);
  }

  static setFollowedMid(mid: number, followed: boolean, authTag?: string): void {
    const cleanMid: number = Math.floor(mid);
    if (!Number.isFinite(cleanMid) || cleanMid <= 0) {
      return;
    }
    if (followed) {
      PrefsStore.applyFollowedMidDelta([cleanMid], [], authTag);
    } else {
      PrefsStore.applyFollowedMidDelta([], [cleanMid], authTag);
    }
  }

  static applyFollowedMidDelta(added: number[], removed: number[], authTag?: string): void {
    if (added.length === 0 && removed.length === 0) {
      return;
    }
    const cleanAuth: string = authTag !== undefined ? authTag.trim() : '';
    if (authTag !== undefined && (cleanAuth === '' || cleanAuth === 'guest')) {
      return;
    }
    const savedAuth: string = PrefsStore.getStr('followed_mids_auth', '');
    const existing: number[] = PrefsStore.loadFollowedMids(cleanAuth !== '' ? cleanAuth : undefined);
    const existingSet: Set<number> = new Set<number>(existing);
    const removeSet: Set<number> = new Set<number>();
    let anyRemovedHit: boolean = false;
    for (let i = 0; i < removed.length; i++) {
      const rm: number = Math.floor(removed[i]);
      if (Number.isFinite(rm) && rm > 0) {
        removeSet.add(rm);
        if (existingSet.has(rm)) {
          anyRemovedHit = true;
        }
      }
    }
    const merged: number[] = [];
    const seen: Set<number> = new Set<number>();
    let anyAddedNew: boolean = false;
    for (let i = 0; i < added.length && merged.length < 2500; i++) {
      const am: number = Math.floor(added[i]);
      if (Number.isFinite(am) && am > 0 && !removeSet.has(am) && !seen.has(am)) {
        seen.add(am);
        merged.push(am);
        if (!existingSet.has(am)) {
          anyAddedNew = true;
        }
      }
    }
    for (let i = 0; i < existing.length && merged.length < 2500; i++) {
      const em: number = Math.floor(existing[i]);
      if (Number.isFinite(em) && em > 0 && !removeSet.has(em) && !seen.has(em)) {
        seen.add(em);
        merged.push(em);
      }
    }
    const needStampAuth: boolean = cleanAuth !== '' && savedAuth !== cleanAuth;
    if (!anyAddedNew && !anyRemovedHit && !needStampAuth) {
      return;
    }
    if (cleanAuth !== '') {
      PrefsStore.putStr('followed_mids_auth', cleanAuth);
    }
    PrefsStore.putStr('followed_mids_cache', JSON.stringify(merged));
  }

  static clearFollowedMids(): void {
    PrefsStore.putStr('followed_mids_auth', '');
    PrefsStore.putStr('followed_mids_cache', '[]');
  }

  private static dynamicBaselineStorageKey(identity: string): string {
    const clean: string = identity.trim().replace(/[^A-Za-z0-9_]/g, '_');
    return 'dyn_unread_baseline_v1_' + (clean !== '' ? clean : 'guest');
  }

  static loadDynamicUnreadBaseline(identity: string): string {
    const cleanId: string = identity.trim();
    if (cleanId === '' || cleanId === 'guest') {
      return '';
    }
    return normalizeDynamicBaselineId(PrefsStore.getStr(PrefsStore.dynamicBaselineStorageKey(cleanId), ''));
  }

  static saveDynamicUnreadBaseline(identity: string, baseline: string): void {
    const cleanId: string = identity.trim();
    const norm: string = normalizeDynamicBaselineId(baseline);
    if (cleanId === '' || cleanId === 'guest' || norm === '') {
      return;
    }
    const key: string = PrefsStore.dynamicBaselineStorageKey(cleanId);
    if (PrefsStore.getStr(key, '') === norm) {
      return;
    }
    PrefsStore.putStr(key, norm);
  }

  // ===================== 离线缓存文件夹 & AI 字幕多轮对话持久化（对齐 PiliNara） =====================

  static loadCacheFolders(): OfflineCacheFolder[] {
    const raw: string = PrefsStore.getStr('offline_cache_folders', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as OfflineCacheFolder[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static saveCacheFolders(folders: OfflineCacheFolder[]): void {
    PrefsStore.putStr('offline_cache_folders', JSON.stringify(folders));
  }

  static createCacheFolder(name: string): OfflineCacheFolder[] {
    const clean: string = name.trim();
    const list: OfflineCacheFolder[] = PrefsStore.loadCacheFolders();
    if (clean === '') {
      return list;
    }
    list.push({ id: 'cf_' + Date.now(), name: clean, createdAt: Date.now() });
    PrefsStore.saveCacheFolders(list);
    return list;
  }

  static deleteCacheFolder(folderId: string): OfflineCacheFolder[] {
    const list: OfflineCacheFolder[] = PrefsStore.loadCacheFolders().filter((f: OfflineCacheFolder) => f.id !== folderId);
    PrefsStore.saveCacheFolders(list);
    // 将原属该文件夹的缓存项归位至根目录
    const caches: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
    let changed: boolean = false;
    for (let i = 0; i < caches.length; i++) {
      if (caches[i].folderId === folderId) {
        caches[i].folderId = '';
        changed = true;
      }
    }
    if (changed) {
      PrefsStore.putStr('offline_caches', JSON.stringify(caches));
    }
    return list;
  }

  static moveOfflineCacheToFolder(bvid: string, cid: number, folderId: string): OfflineCacheItem[] {
    const caches: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
    for (let i = 0; i < caches.length; i++) {
      if (caches[i].bvid === bvid && caches[i].cid === cid) {
        caches[i].folderId = folderId;
        break;
      }
    }
    PrefsStore.putStr('offline_caches', JSON.stringify(caches));
    return caches;
  }

  static loadAiChatHistory(bvid: string): AiChatMessage[] {
    if (bvid === '') {
      return [];
    }
    const raw: string = PrefsStore.getStr('ai_chat_' + bvid, '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as AiChatMessage[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static saveAiChatHistory(bvid: string, msgs: AiChatMessage[]): void {
    if (bvid === '') {
      return;
    }
    const trimmed: AiChatMessage[] = msgs.length > 40 ? msgs.slice(msgs.length - 40) : msgs;
    PrefsStore.putStr('ai_chat_' + bvid, JSON.stringify(trimmed));
  }

  static clearAiChatHistory(bvid: string): void {
    if (bvid === '') {
      return;
    }
    PrefsStore.putStr('ai_chat_' + bvid, '[]');
  }

  static loadAiGuardOffensesRaw(): string {
    return PrefsStore.getStr('ai_guard_offense_lru_v1', '');
  }

  static saveAiGuardOffensesRaw(raw: string): void {
    PrefsStore.putStr('ai_guard_offense_lru_v1', raw);
  }

  static loadBigImgQuality(): string {
    const raw: string = PrefsStore.getStr('big_img_quality_v1', 'orig');
    if (raw === 'orig' || raw === 'hd' || raw === 'std') {
      return raw;
    }
    return 'orig';
  }

  static saveBigImgQuality(quality: string): void {
    const safe: string = (quality === 'orig' || quality === 'hd' || quality === 'std') ? quality : 'orig';
    PrefsStore.putStr('big_img_quality_v1', safe);
  }

  /** 本机最近一次通过 DocumentViewPicker 保存图片的父目录 URI（设备本地，不随跨设备配置同步） */
  static loadLastImageSaveDirUri(): string {
    return PrefsStore.getStr('last_image_save_dir_uri_v1', '').trim();
  }

  static saveLastImageSaveDirUri(uri: string): void {
    PrefsStore.putStr('last_image_save_dir_uri_v1', uri.trim());
  }

  /** 本机已通过 DocumentPickerMode.DOWNLOAD 授权的 Download/<包名> 目录 URI（设备本地持久化） */
  static loadImageDownloadDirUri(): string {
    return PrefsStore.getStr('image_download_dir_uri_v1', '').trim();
  }

  static saveImageDownloadDirUri(uri: string): void {
    PrefsStore.putStr('image_download_dir_uri_v1', uri.trim());
  }

  // ===================== 独立「听」模块：本地自建歌单、最近收听与播放队列快照 =====================

  static loadLocalAudioPlaylists(): LocalAudioPlaylist[] {
    return parseLocalAudioPlaylistsJson(PrefsStore.getStr('listen_local_playlists_v1', ''));
  }

  static saveLocalAudioPlaylists(list: LocalAudioPlaylist[]): void {
    const trimmed: LocalAudioPlaylist[] = list.length > 40 ? list.slice(0, 40) : list;
    PrefsStore.putStr('listen_local_playlists_v1', JSON.stringify(trimmed));
  }

  static createLocalAudioPlaylist(name: string): LocalAudioPlaylist[] {
    const clean: string = name.trim();
    const list: LocalAudioPlaylist[] = PrefsStore.loadLocalAudioPlaylists();
    if (clean === '') {
      return list;
    }
    const now: number = Date.now();
    list.unshift({
      id: 'apl_' + String(now),
      name: clean.slice(0, 32),
      cover: '',
      createdAt: now,
      updatedAt: now,
      tracks: []
    });
    PrefsStore.saveLocalAudioPlaylists(list);
    return list;
  }

  static deleteLocalAudioPlaylist(playlistId: string): LocalAudioPlaylist[] {
    const list: LocalAudioPlaylist[] = PrefsStore.loadLocalAudioPlaylists()
      .filter((p: LocalAudioPlaylist) => p.id !== playlistId);
    PrefsStore.saveLocalAudioPlaylists(list);
    return list;
  }

  static addTrackToLocalAudioPlaylist(playlistId: string, track: AudioTrackItem): LocalAudioPlaylist[] {
    const list: LocalAudioPlaylist[] = PrefsStore.loadLocalAudioPlaylists();
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === playlistId) {
        const tracks: AudioTrackItem[] = list[i].tracks;
        let exists: boolean = false;
        for (let j = 0; j < tracks.length; j++) {
          if (tracks[j].key === track.key) {
            exists = true;
            break;
          }
        }
        if (!exists) {
          tracks.unshift(track);
          if (tracks.length > 300) {
            tracks.splice(300);
          }
          if (list[i].cover === '' && track.cover !== '') {
            list[i].cover = track.cover;
          }
          list[i].updatedAt = Date.now();
        }
        break;
      }
    }
    PrefsStore.saveLocalAudioPlaylists(list);
    return list;
  }

  static removeTrackFromLocalAudioPlaylist(playlistId: string, trackKey: string): LocalAudioPlaylist[] {
    const list: LocalAudioPlaylist[] = PrefsStore.loadLocalAudioPlaylists();
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === playlistId) {
        list[i].tracks = list[i].tracks.filter((t: AudioTrackItem) => t.key !== trackKey);
        list[i].cover = list[i].tracks.length > 0 ? list[i].tracks[0].cover : '';
        list[i].updatedAt = Date.now();
        break;
      }
    }
    PrefsStore.saveLocalAudioPlaylists(list);
    return list;
  }

  static loadRecentAudioTracks(): AudioTrackItem[] {
    const raw: string = PrefsStore.getStr('listen_recent_tracks_v1', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as AudioTrackItem[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static recordRecentAudioTrack(track: AudioTrackItem): void {
    if (PrefsStore.settings().incognitoMode || track.key === '') {
      return;
    }
    const list: AudioTrackItem[] = PrefsStore.loadRecentAudioTracks()
      .filter((t: AudioTrackItem) => t.key !== track.key);
    list.unshift(track);
    if (list.length > 60) {
      list.splice(60);
    }
    PrefsStore.putStr('listen_recent_tracks_v1', JSON.stringify(list));
  }

  static clearRecentAudioTracks(): void {
    PrefsStore.putStr('listen_recent_tracks_v1', '[]');
  }

  // ===================== 独立「听」模块：听视频 UP 主来源列表 =====================

  private static bumpListenUpSourcesRev(): void {
    const prev: number = AppStorage.get<number>(StorageKeys.LISTEN_UP_SOURCES_REV) ?? 0;
    AppStorage.setOrCreate(StorageKeys.LISTEN_UP_SOURCES_REV, prev + 1);
  }

  static loadListenUpSources(): ListenUpSourceItem[] {
    return parseListenUpSourcesJson(PrefsStore.getStr('listen_up_sources_v1', ''));
  }

  static saveListenUpSources(list: ListenUpSourceItem[]): void {
    PrefsStore.putStr('listen_up_sources_v1', serializeListenUpSources(list));
    PrefsStore.bumpListenUpSourcesRev();
    PrefsStore.notifyAuxPrefsMutated();
  }

  static isListenUpSource(mid: number): boolean {
    if (!Number.isFinite(mid) || mid <= 0) {
      return false;
    }
    return isUpInListenSources(PrefsStore.loadListenUpSources(), mid);
  }

  static addListenUpSource(item: ListenUpSourceItem, moveExistingToTop: boolean = false): ListenUpSourceItem[] {
    const next: ListenUpSourceItem[] = upsertListenUpSource(
      PrefsStore.loadListenUpSources(),
      item,
      Date.now(),
      moveExistingToTop
    );
    PrefsStore.saveListenUpSources(next);
    return next;
  }

  static removeListenUpSource(mid: number): ListenUpSourceItem[] {
    const next: ListenUpSourceItem[] = removeListenUpSource(PrefsStore.loadListenUpSources(), mid);
    PrefsStore.saveListenUpSources(next);
    return next;
  }

  static toggleListenUpSource(item: ListenUpSourceItem): boolean {
    if (PrefsStore.isListenUpSource(item.mid)) {
      PrefsStore.removeListenUpSource(item.mid);
      return false;
    }
    PrefsStore.addListenUpSource(item, true);
    return true;
  }

  static moveListenUpSource(mid: number, delta: number): ListenUpSourceItem[] {
    const next: ListenUpSourceItem[] = moveListenUpSource(PrefsStore.loadListenUpSources(), mid, delta);
    PrefsStore.saveListenUpSources(next);
    return next;
  }

  static updateListenUpSourceMeta(
    mid: number,
    totalVideos: number,
    name: string = '',
    face: string = '',
    sortOrder?: ListenUpSourceSortOrder,
    lastPlayedAt: number = 0
  ): ListenUpSourceItem[] {
    const next: ListenUpSourceItem[] = updateListenUpSourceMetaInList(
      PrefsStore.loadListenUpSources(),
      mid,
      totalVideos,
      name,
      face,
      sortOrder,
      lastPlayedAt
    );
    PrefsStore.saveListenUpSources(next);
    return next;
  }

  static loadAudioLoopMode(): AudioLoopMode {
    if (PrefsStore.cachedAudioLoopMode !== null) {
      return PrefsStore.cachedAudioLoopMode;
    }
    const mode: AudioLoopMode = normalizeAudioLoopMode(PrefsStore.getStr('listen_loop_mode_v1', ''));
    if (PrefsStore.pref !== null) {
      PrefsStore.cachedAudioLoopMode = mode;
    }
    return mode;
  }

  static saveAudioLoopMode(mode: string, syncFlush: boolean = false): void {
    const safe: AudioLoopMode = normalizeAudioLoopMode(mode);
    PrefsStore.cachedAudioLoopMode = safe;
    if (syncFlush) {
      if (PrefsStore.pref === null) {
        return;
      }
      try {
        PrefsStore.pref.putSync('listen_loop_mode_v1', safe);
        PrefsStore.flushPrefSync();
      } catch (_e) {
      }
      return;
    }
    PrefsStore.putStr('listen_loop_mode_v1', safe);
  }

  static loadAudioQueueSnapshot(): AudioQueueSnapshot | null {
    if (PrefsStore.audioQueueSnapDirty) {
      return parseAudioQueueSnapshotJson(PrefsStore.pendingAudioQueueSnapPayload);
    }
    return parseAudioQueueSnapshotJson(PrefsStore.getStr('listen_queue_snap_v1', ''));
  }

  static saveAudioQueueSnapshot(snap: AudioQueueSnapshot | null, syncFlush: boolean = false): void {
    const payload: string = (snap === null || snap.queue.length === 0) ? '' : serializeAudioQueueSnapshot(snap);
    if (syncFlush) {
      PrefsStore.audioQueueSnapDirty = false;
      PrefsStore.pendingAudioQueueSnapPayload = payload;
      if (PrefsStore.pref === null) {
        return;
      }
      try {
        PrefsStore.pref.putSync('listen_queue_snap_v1', payload);
        PrefsStore.flushPrefSync();
      } catch (_e) {
      }
      return;
    }
    // 非退后台同步路径统一合并至后台空闲落盘管线，避免播放页推入/退出瞬间同步触发 SaveXmlFile 掉帧
    PrefsStore.pendingAudioQueueSnapPayload = payload;
    PrefsStore.audioQueueSnapDirty = true;
    PrefsStore.bgFlushDeferCount = 0;
    PrefsStore.scheduleCoalescedBgFlush(PrefsStore.isUiBusyForBgFlush() ? PREFS_FLUSH_BUSY_DEFER_MS : 900);
  }

  private static liveEmoteUsageStorageKey(identity: string): string {
    const clean: string = identity.trim().replace(/[^A-Za-z0-9_]/g, '_');
    return LIVE_EMOTE_USAGE_PREFIX + (clean !== '' ? clean : 'guest');
  }

  private static rememberLiveEmoteUsageIdentity(identity: string): void {
    const clean: string = identity.trim().replace(/[^A-Za-z0-9_]/g, '_');
    const norm: string = clean !== '' ? clean : 'guest';
    const raw: string = PrefsStore.getStr(LIVE_EMOTE_USAGE_IDS_KEY, '');
    const list: string[] = [];
    if (raw !== '') {
      try {
        const parsed = JSON.parse(raw) as string[];
        if (Array.isArray(parsed)) {
          for (let i = 0; i < parsed.length; i++) {
            if (typeof parsed[i] === 'string' && parsed[i] !== '' && list.indexOf(parsed[i]) < 0) {
              list.push(parsed[i]);
            }
          }
        }
      } catch (_e) {
      }
    }
    if (list.indexOf(norm) < 0) {
      list.push(norm);
      if (list.length > 16) {
        list.splice(0, list.length - 16);
      }
      PrefsStore.putStr(LIVE_EMOTE_USAGE_IDS_KEY, JSON.stringify(list));
    }
  }

  static loadLiveEmoteUsage(identity: string): LiveEmoteUsageEntry[] {
    const raw: string = PrefsStore.getStr(PrefsStore.liveEmoteUsageStorageKey(identity), '');
    return parseLiveEmoteUsageJson(raw, Date.now());
  }

  static saveLiveEmoteUsage(identity: string, entries: LiveEmoteUsageEntry[]): void {
    if (PrefsStore.pref === null) {
      return;
    }
    const key: string = PrefsStore.liveEmoteUsageStorageKey(identity);
    try {
      PrefsStore.pref.putSync(key, serializeLiveEmoteUsage(entries));
      PrefsStore.rememberLiveEmoteUsageIdentity(identity);
      PrefsStore.flushPrefSync();
    } catch (_e) {
    }
  }

  static clearLiveEmoteUsage(identity?: string): void {
    if (PrefsStore.pref === null) {
      return;
    }
    try {
      if (identity !== undefined && identity.trim() !== '') {
        PrefsStore.pref.putSync(PrefsStore.liveEmoteUsageStorageKey(identity), '[]');
      } else {
        const raw: string = PrefsStore.getStr(LIVE_EMOTE_USAGE_IDS_KEY, '');
        if (raw !== '') {
          try {
            const parsed = JSON.parse(raw) as string[];
            if (Array.isArray(parsed)) {
              for (let i = 0; i < parsed.length; i++) {
                if (typeof parsed[i] === 'string' && parsed[i] !== '') {
                  PrefsStore.pref.putSync(PrefsStore.liveEmoteUsageStorageKey(parsed[i]), '[]');
                }
              }
            }
          } catch (_pe) {
          }
        }
        PrefsStore.pref.putSync(PrefsStore.liveEmoteUsageStorageKey('guest'), '[]');
        PrefsStore.pref.putSync(LIVE_EMOTE_USAGE_IDS_KEY, '[]');
      }
      PrefsStore.flushPrefSync();
    } catch (_e) {
    }
  }
}
