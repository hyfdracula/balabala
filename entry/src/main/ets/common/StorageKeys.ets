/**
 * 全局 AppStorage 响应式状态键名注册表（单一事实源）。
 * 新增跨组件 @StorageLink / @StorageProp / AppStorage 读写时统一引用本文件常量，避免魔法字符串拼写漂移。
 */
export class StorageKeys {
  // ===================== 主题、材质与外观 =====================
  static readonly THEME_DARK: string = 'themeDark';
  static readonly SYS_DARK: string = 'sysDark';
  static readonly PURE_BLACK_DARK: string = 'pureBlackDark';
  static readonly DARK_COVER_DIM: string = 'darkCoverDim';
  static readonly ACCENT_REV: string = 'accentRev';
  static readonly HDS_ON: string = 'hdsOn';
  static readonly MATERIAL_QUALITY: string = 'materialQuality';
  static readonly MOTION_MODE: string = 'motionMode';
  static readonly ANIMATION_SPEED: string = 'animationSpeed';
  static readonly ITEM_ENTER_ANIM: string = 'itemEnterAnim';
  static readonly DOCK_GLASS_STRENGTH: string = 'dockGlassStrength';
  static readonly PLAYER_GLASS_TIER: string = 'playerGlassTier';
  static readonly TOP_BAR_MASK_STYLE: string = 'topBarMaskStyle';
  static readonly EFFECTIVE_FONT_SCALE: string = 'effectiveFontScale';
  static readonly SYS_FONT_SCALE: string = 'sysFontScale';
  static readonly EFFECTIVE_UI_SCALE: string = 'effectiveUiScale';
  static readonly APPEARANCE_SNAP: string = 'appearanceSnap';
  static readonly APPEARANCE_REV: string = 'appearanceRev';
  static readonly THEME_PALETTE: string = 'themePalette';
  static readonly LAUNCH_SPLASH_ICON_MODE: string = 'launchSplashIconMode';
  static readonly LAUNCH_SPLASH_PREVIEW_TICK: string = 'launchSplashPreviewTick';

  // ===================== 窗口尺寸、安全区与导航壳层 =====================
  static readonly TOP_INSET: string = 'topInset';
  static readonly BOTTOM_INSET: string = 'bottomInset';
  static readonly CUTOUT_BOUNDS_VP: string = 'cutoutBoundsVp';
  static readonly WIN_WIDTH_VP: string = 'winWidthVp';
  static readonly WIN_HEIGHT_VP: string = 'winHeightVp';
  static readonly PLAYER_WIN_WIDTH_VP: string = 'playerWinWidthVp';
  static readonly PLAYER_WIN_HEIGHT_VP: string = 'playerWinHeightVp';
  static readonly WINDOW_ROTATING: string = 'windowRotating';
  static readonly SHELL_TAB: string = 'shellTab';
  static readonly NAV_STACK_DEPTH: string = 'navStackDepth';
  static readonly DOCK_HIDDEN: string = 'dockHidden';
  static readonly DOCK_AUTO_HIDE: string = 'dockAutoHide';
  static readonly DOCK_ACTIVE_BG: string = 'dockActiveBg';
  static readonly DOCK_BOTTOM_OFFSET_VP: string = 'dockBottomOffsetVp';
  static readonly DOCK_FOLLOW_SYSTEM_SCALE: string = 'dockFollowSystemScale';
  static readonly DOCK_DYNAMIC_BADGE_MODE: string = 'dockDynamicBadgeMode';
  static readonly TABLET_NAV_MODE: string = 'tabletNavMode';
  static readonly TABLET_NAV_COLLAPSED: string = 'tabletNavCollapsed';
  static readonly DYN_UNREAD_COUNT: string = 'dynUnreadCount';
  static readonly DYN_UNREAD_DOT: string = 'dynUnreadDot';
  static readonly APP_IN_BACKGROUND: string = 'appInBackground';
  static readonly TOP_BAR_HIDDEN: string = 'topBarHidden';
  static readonly TOP_BAR_AUTO_HIDE: string = 'topBarAutoHide';

  // ===================== 设置修订号、账号与资产刷新触发器 =====================
  static readonly SETTINGS_REV: string = 'settingsRev';
  static readonly PLAYBACK_REV: string = 'playbackRev';
  static readonly DANMAKU_REV: string = 'danmakuRev';
  static readonly FILTER_REV: string = 'filterRev';
  static readonly GENERAL_REV: string = 'generalRev';
  static readonly SIMPLE_SETTINGS_MODE: string = 'simpleSettingsMode';
  static readonly AUTH_REFRESH_TICK: string = 'authRefreshTick';
  static readonly MINE_ASSETS_TICK: string = 'mineAssetsTick';
  static readonly MINE_HISTORY_TICK: string = 'mineHistoryTick';
  static readonly UP_REMARK_REV: string = 'upRemarkRev';
  static readonly CHARGE_VIDEO_REV: string = 'chargeVideoRev';
  static readonly FOLLOW_UP_REV: string = 'followUpRev';
  static readonly VIDEO_PUBDATE_REV: string = 'videoPubdateRev';
  static readonly GUEST_RCMD_MODE: string = 'guestRcmdMode';
  static readonly DISLIKED_VIDEOS_TICK: string = 'dislikedVideosTick';
  static readonly DYN_RESET_UP_TICK: string = 'dynResetUpTick';
  static readonly DYN_STAT_REV: string = 'dynStatRev';
  static readonly BLOCK_DYN_LIVE: string = 'blockDynLive';
  static readonly DYN_LOTTERY_FILTER_MODE: string = 'dynLotteryFilterMode';
  static readonly BLOCK_SOFT_AD_DYN: string = 'blockSoftAdDyn';
  static readonly BLOCK_SOFT_AD_COMMENT: string = 'blockSoftAdComment';
  static readonly LOCAL_BLACKLIST_SORT: string = 'localBlacklistSort';

  // ===================== 播放路由、大图预览与智感握持 =====================
  static readonly PLAYER_ROUTE_ACTIVE: string = 'playerRouteActive';
  static readonly PLAYER_FULLSCREEN_ACTIVE: string = 'playerFullscreenActive';
  static readonly BIG_IMG: string = 'bigImg';
  static readonly BIG_IMG_CLOSE_REQ: string = 'bigImgCloseReq';
  static readonly SMART_GRIP_ON: string = 'smartGripOn';
  static readonly SMART_GRIP_SIDE: string = 'smartGripSide';
  static readonly SMART_GRIP_STATUS: string = 'smartGripStatus';

  // ===================== 独立「听」音频播放队列 =====================
  static readonly AUDIO_ACTIVE: string = 'audioActive';
  static readonly AUDIO_PLAYING: string = 'audioPlaying';
  static readonly AUDIO_BUFFERING: string = 'audioBuffering';
  static readonly AUDIO_PLAYER_SHEET_OPEN: string = 'audioPlayerSheetOpen';
  static readonly AUDIO_POS_MS: string = 'audioPosMs';
  static readonly AUDIO_DUR_MS: string = 'audioDurMs';
  static readonly AUDIO_ERROR: string = 'audioError';
  static readonly AUDIO_QUALITY_LABEL: string = 'audioQualityLabel';
  static readonly AUDIO_SLEEP_MODE: string = 'audioSleepMode';
  static readonly AUDIO_SLEEP_REMAIN_SEC: string = 'audioSleepRemainSec';
  static readonly AUDIO_MINI_RIGHT_MODE: string = 'audioMiniRightMode';
  static readonly AUDIO_MINI_RIGHT_Y_RATIO: string = 'audioMiniRightYRatio';
  static readonly AUDIO_VIDEO_RETURN_MODE: string = 'audioVideoReturnMode';
  static readonly AUDIO_MINI_EXPAND_REQ: string = 'audioMiniExpandReq';

  // ===================== 消息未读与评论/AI 过滤偏好 =====================
  static readonly MINE_UNREAD_MSG: string = 'mineUnreadMsg';
  static readonly MSG_UNREAD_WHISPER: string = 'msgUnreadWhisper';
  static readonly MSG_UNREAD_REPLY: string = 'msgUnreadReply';
  static readonly MSG_UNREAD_AT: string = 'msgUnreadAt';
  static readonly MSG_UNREAD_LIKE: string = 'msgUnreadLike';
  static readonly COMMENT_ENTER_TO_SEND: string = 'commentEnterToSend';
  static readonly COMMENT_SUB_PREVIEW_COUNT: string = 'commentSubPreviewCount';
  static readonly COMMENT_CARD_SPACING: string = 'commentCardSpacing';
  static readonly COMMENT_COPY_MODE: string = 'commentCopyMode';
  static readonly SUB_REPLY_INPUT_MODE: string = 'subReplyInputMode';
  static readonly SUB_REPLY_SHOW_ROOT: string = 'subReplyShowRoot';
  static readonly SUB_REPLY_SORT_MODE: string = 'subReplySortMode';
  static readonly SUB_REPLY_TIME_ASC: string = 'subReplyTimeAsc';
  static readonly SHOW_AI_CONTENT_LABEL: string = 'showAiContentLabel';
  static readonly AI_COMMENT_FILTER_MODE: string = 'aiCommentFilterMode';
  static readonly AI_COMMENT_THRESHOLD: string = 'aiCommentThreshold';
  static readonly AI_COMMENT_AVATAR_SCAN: string = 'aiCommentAvatarScan';
  static readonly DANMAKU_FONT_REV: string = 'danmakuFontRev';
  static readonly STORY_AUTO_ALL_VIDEOS: string = 'storyAutoAllVideos';
  static readonly EXIT_CONFIRM_MODE: string = 'exitConfirmMode';
  static readonly IN_APP_PIP_SHOW_SEEK_BTNS: string = 'inAppPipShowSeekBtns';
  static readonly IN_APP_PIP_SHOW_EPISODE_BTNS: string = 'inAppPipShowEpisodeBtns';
  static readonly IN_APP_PIP_SHOW_TIME_INFO: string = 'inAppPipShowTimeInfo';
  static readonly HOME_REFRESH_ROWS: string = 'homeRefreshRows';
  static readonly HOME_REFRESH_DIVIDER: string = 'homeRefreshDivider';
  static readonly SHOW_COVER_VIEW_COUNT: string = 'showCoverViewCount';
  static readonly SHOW_COVER_PUB_TIME: string = 'showCoverPubTime';
  static readonly MINE_SHORTCUTS_KEY: string = 'mineShortcutsKey';
  static readonly SEARCH_LANDING_ORDER_KEY: string = 'searchLandingOrderKey';
  static readonly BRIGHTNESS_HAPTICS: string = 'brightnessHaptics';
  static readonly SEEK_HAPTICS: string = 'seekHaptics';
  static readonly SPEED_LOCK_HINT_MODE: string = 'speedLockHintMode';
  static readonly DYN_SWIPE_MODE: string = 'dynSwipeMode';
  static readonly DYN_DETAIL_TOP_BAR_AUTO_HIDE: string = 'dynDetailTopBarAutoHide';
  static readonly PLAYER_ACTION_BAR_KEY: string = 'playerActionBarKey';
  static readonly PLAYER_SUBTITLE_BTN_TAP_MODE: string = 'playerSubtitleBtnTapMode';
  static readonly PLAYER_QUICK_AUDIO_BTN: string = 'playerQuickAudioBtn';
  static readonly PLAYER_AUDIO_QUICK_TARGET: string = 'playerAudioQuickTarget';
  static readonly REMEMBER_AUDIO_ONLY_MODE: string = 'rememberAudioOnlyMode';
  static readonly AUTO_BG_LISTEN_ON_LEAVE: string = 'autoBgListenOnLeave';
  static readonly PLAYER_SPLIT_DRAG_RESIZE_ON: string = 'playerSplitDragResizeOn';
  static readonly PLAYER_DUAL_SPLIT_RATIO: string = 'playerDualSplitRatio';
  static readonly PORTRAIT_VIDEO_PULL_EXPAND: string = 'portraitVideoPullExpand';
  static readonly PORTRAIT_VIDEO_DEFAULT_EXPAND: string = 'portraitVideoDefaultExpand';
  static readonly PLAYER_SEASON_SHOW_PREVIEW: string = 'playerSeasonShowPreview';
  static readonly PLAYER_INFO_BOX_STYLE: string = 'playerInfoBoxStyle';
  static readonly SHOW_VIDEO_BGM_ENTRY: string = 'showVideoBgmEntry';
  static readonly PLAYER_INTRO_WRAP_CHIPS: string = 'playerIntroWrapChips';
  static readonly SHOW_VIDEO_TAGS: string = 'showVideoTags';
  static readonly SEASON_FAV_TICK: string = 'seasonFavTick';
  static readonly SEASON_FAV_LAST_CHANGE: string = 'seasonFavLastChange';
  static readonly WATCH_LATER_REV: string = 'watchLaterRev';
  static readonly VERTICAL_LANDSCAPE_FS_BTN: string = 'verticalLandscapeFsBtn';
  static readonly PLAYER_FS_ORIENT_SWITCH_BTN: string = 'playerFsOrientSwitchBtn';
  static readonly LANDSCAPE_FS_SWIPE_DOWN_PORTRAIT: string = 'landscapeFsSwipeDownPortrait';
  static readonly PLAYER_SWIPE_DOWN_STORY: string = 'playerSwipeDownStory';
  static readonly PLAYER_LANDSCAPE_STORY_BTN: string = 'playerLandscapeStoryBtn';
  static readonly WATCH_PROGRESS_REV: string = 'watchProgressRev';
  static readonly STORY_SUBTITLE_ON: string = 'storySubtitleOn';
  static readonly STORY_PURE_SHOW_DANMAKU: string = 'storyPureShowDanmaku';
  static readonly STORY_COMPLETE_MODE: string = 'storyCompleteMode';
  static readonly STORY_SIDE_VERT_GESTURE: string = 'storySideVerticalGesture';
  static readonly KEEP_SCREEN_ON: string = 'keepScreenOn';
  static readonly PLAYER_TOAST_HINTS_ON: string = 'playerToastHintsOn';
  static readonly SPONSOR_SHOW_BAR_SEGMENTS: string = 'sponsorShowBarSegments';
  static readonly AUTO_SAVE_CACHE_TO_GALLERY: string = 'autoSaveCacheToGallery';
  static readonly OFFLINE_PENDING_GALLERY_COUNT: string = 'offlinePendingGalleryCount';
  static readonly CLIPBOARD_LINK_PROMPT: string = 'clipboardLinkPrompt';
}
