/**
 * PrefsStore 领域级变更分流纯逻辑引擎（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * 将 AppSettings 的全部字段划分为 5 个正交领域 + 独立 UP 备注通道：
 * - appearance：主题、纯黑、强调色、材质/玻璃、动效、缩放、沉浸样式、图标；
 * - danmaku：弹幕开关、样式、字体、区域、屏蔽、Pakku 合并、直播弹幕、高能曲线；
 * - playback：画质/音质/编码/CDN/BTR、手势、倍速锁、字幕、空降助手、AI 总结/ASR、旋转/画中画/播控、Story 播放与视频页签；
 * - filter：首页筛选、动态过滤、评论过滤、大肥鱼 AI 评论净化、评论交互偏好；
 * - general：底栏/顶栏自定义、首页布局、我的页模块、简洁模式、搜索、WebDAV、无痕、通用杂项；
 * - upRemarks：UP 主本地备注与昵称替换（仅在备注改动时递增 upRemarkRev，消除无关设置的级联刷新）。
 */
export type PrefsDomain = 'appearance' | 'danmaku' | 'playback' | 'filter' | 'general';

export interface PrefsDomainChanges {
  appearance: boolean;
  danmaku: boolean;
  playback: boolean;
  filter: boolean;
  general: boolean;
  upRemarks: boolean;
  any: boolean;
}

const APPEARANCE_FIELDS: Set<string> = new Set<string>([
  'themeMode',
  'pureBlackDark',
  'darkCoverDim',
  'accentId',
  'fontScale',
  'uiScale',
  'pcUiScale',
  'pcImmersiveTitleBar',
  'hdsOn',
  'materialQuality',
  'dockGlassStrength',
  'floatingGlassInvertMode',
  'glassDockOn',
  'glassTopBarOn',
  'glassCommentOn',
  'commentTouchLight',
  'glassSheetOn',
  'glassStoryRailOn',
  'motionMode',
  'animationSpeed',
  'reduceMotion',
  'longTakeTransitionOn',
  'storyCardHeroTransition',
  'itemEnterAnim',
  'topBarMaskStyle',
  'topBarGlassMask',
  'topBarGlassMaskMigratedV2',
  'bottomBarMaskStyle',
  'upSpaceImmersive',
  'playerPanelImmersive',
  'playerControlsImmersive',
  'playerGlassTier',
  'danmakuComposeImmersive',
  'commentSendImmersive',
  'searchResultImmersive',
  'immersiveCoverOn',
  'immersiveCoverAutoPlay',
  'immersiveCoverInterestRandom',
  'showVipBadge',
  'appIcon',
  'launchSplashIconMode',
  'launchSplashCoverChoreo',
  'homeBgMode',
  'homeBgLocalPath',
  'homeBgRandomPath',
  'homeBgColor',
  'homeBgOpacity',
  'homeBgDim',
  'homeBgPosX',
  'homeBgPosY'
]);

const DANMAKU_FIELDS: Set<string> = new Set<string>([
  'danmakuOn',
  'danmakuOpacity',
  'danmakuFontScale',
  'storyDanmakuFontScale',
  'danmakuArea',
  'danmakuSpeed',
  'danmakuLineHeight',
  'danmakuStrokeStyle',
  'danmakuStrokeWidth',
  'danmakuFontWeight',
  'danmakuFontFamily',
  'danmakuCustomFontPath',
  'danmakuCustomFontName',
  'danmakuTopMargin',
  'danmakuAvoidTopControls',
  'danmakuDensity',
  'danmakuMinWeight',
  'danmakuAdaptiveSize',
  'danmakuUniformWhite',
  'danmakuBottomAvoidSub',
  'danmakuLiveShowUser',
  'danmakuLiveArea',
  'danmakuLiveChatFontSize',
  'danmakuLiveShowMedal',
  'danmakuLiveShowScBanner',
  'danmakuClickEnabled',
  'danmakuHighEnergyMode',
  'pipHideDanmaku',
  'danmakuBlockScroll',
  'danmakuBlockTop',
  'danmakuBlockBottom',
  'danmakuBlockColor',
  'danmakuMergeDup',
  'danmakuMergeScaleOn',
  'danmakuMergeThreshold',
  'danmakuMergeRate',
  'danmakuGaussianCurve',
  'danmakuBlockedWords',
  'danmakuBlockedHashes',
  'storyDanmakuOn',
  'storyPureShowDanmaku'
]);

const FILTER_FIELDS: Set<string> = new Set<string>([
  'homeFilter',
  'showAiContentLabel',
  'showRcmdReason',
  'blockGoodsDyn',
  'blockSoftAdDyn',
  'blockChargeDyn',
  'blockDynVideo',
  'blockDynLive',
  'dynLotteryFilterMode',
  'dynBlockedKeywords',
  'blockGoodsComment',
  'blockSoftAdComment',
  'replyMinLevel',
  'replyBlockedKeywords',
  'exemptUpOwnerComment',
  'exemptUpLikedComment',
  'exemptUpRepliedComment',
  'exemptTopComment',
  'blockAtOnlyComment',
  'commentFoldLines',
  'commentSubPreviewCount',
  'commentCardSpacing',
  'commentCopyMode',
  'mainCommentInputMode',
  'commentWordSearch',
  'subReplyInputMode',
  'subReplyShowRoot',
  'defaultCommentSort',
  'swapCommentLikeDislike',
  'commentEnterToSend',
  'subReplySortMode',
  'subReplyTimeAsc',
  'guestFullComments',
  'aiCommentFilterMode',
  'aiCommentEngine',
  'aiCommentThreshold',
  'aiCommentAvatarScan',
  'dafeiyuTier',
  'dafeiyuSubMode',
  'dafeiyuWords',
  'dafeiyuNames',
  'dafeiyuShowCount',
  'accountBlockSyncMode',
  'localBlacklistSort'
]);

const PLAYBACK_FIELDS: Set<string> = new Set<string>([
  'bgPlay',
  'liveBgPlay',
  'autoResumeOnForeground',
  'autoPlayOnEnter',
  'liveAutoPlayOnEnter',
  'autoPlayWifiOnly',
  'storyAutoVertical',
  'storyAutoAllVideos',
  'cellularWarn',
  'dataSaverReadMode',
  'defaultVideoTab',
  'infoPanelTabs',
  'hideVideoComments',
  'hideBangumiComments',
  'autoRotatePlayer',
  'autoRotatePlayerMigratedV2',
  'autoRotateIgnoreSysLock',
  'fullscreenAutoRotate',
  'autoRotateLargeScreenFullscreen',
  'lockNonPlayerPortrait',
  'playerPanelLayoutMode',
  'playerBottomDualColumn',
  'playerWideSplitRatio',
  'playerSplitDragResizeOn',
  'playerDualSplitRatio',
  'portraitVideoPullExpand',
  'portraitVideoDefaultExpand',
  'playerCommentSwipeCollapse',
  'playerCommentSwipeFreeDock',
  'playerHideStatusBar',
  'autoRotateReturnComments',
  'autoSystemPipOnBackground',
  'autoFullscreenOnEnter',
  'largeScreenDirectFullscreen',
  'fullscreenOrientation',
  'verticalLandscapeFsBtn',
  'playerFsOrientSwitchBtn',
  'landscapeFsSwipeDownPortrait',
  'playerSwipeDownStory',
  'playerLandscapeStoryBtn',
  'exitFullscreenOnComplete',
  'defaultExpandDesc',
  'playerSeasonShowPreview',
  'playerInfoBoxStyle',
  'playerPanelTopRounded',
  'showVideoBgmEntry',
  'playerIntroWrapChips',
  'playerIntroCollapseChips',
  'playerIntroCollapseChapters',
  'showVideoTags',
  'showRelatedVideos',
  'keepScreenOn',
  'playerToastHintsOn',
  'showControlsOnAutoPlay',
  'playerShowCover',
  'showFullscreenLockBtn',
  'fullscreenClockMode',
  'fullscreenClockShowTime',
  'fullscreenClockShowBattery',
  'fullscreenClockShowNetwork',
  'showOnlineWatching',
  'extendControlsDuration',
  'defaultPlaybackSpeed',
  'doubleTapSeekSec',
  'inAppPipEnabled',
  'inAppPipShowSeekBtns',
  'inAppPipShowEpisodeBtns',
  'inAppPipShowTimeInfo',
  'playerSubRoutePlayMode',
  'lockAspectRatio',
  'savedAspectRatio',
  'landscapeAspectRatio',
  'portraitAspectRatio',
  'playerNonFsFillAdaptive',
  'playerLandscapeFsFillKeepFit',
  'autoPlayNext',
  'portraitFsNoAutoNextRelated',
  'pauseAutoNextOnComments',
  'notInterestedAutoNext',
  'autoPip',
  'appContinueOn',
  'carAutoLargeScreen',
  'defaultQuality',
  'wifiQuality',
  'fullscreenQuality',
  'hdrPlayEnabled',
  'dolbyVisionMode',
  'sdrFullColorMode',
  'sdrFullColorStory',
  'sdrFullColorPip',
  'cellularQuality',
  'storyQuality',
  'storyQualityMigratedV2',
  'wifiAudioQuality',
  'cellularAudioQuality',
  'liveQuality',
  'liveAudioBoostMode',
  'preferVideoCodec',
  'videoCodecAutoMigratedV2',
  'bufferDurationSec',
  'smartFastStart',
  'guest1080p',
  'autoDowngradeStutter',
  'smoothPriority',
  'playerEngine',
  'cdnNode',
  'customCdnHost',
  'audioIgnoreCdn',
  'biliDirectTraffic',
  'btrEnabled',
  'btrThreads',
  'btrChunkSizeKb',
  'btrMultiCdn',
  'speedResetPerVideo',
  'fullscreenRightLock',
  'longPressSlideUpLock',
  'speedLockPillAutoHide',
  'speedLockHintMode',
  'speedLockUnlockMode',
  'sponsorSeekAutoSkip',
  'gesturePreset',
  'doubleTapAction',
  'doubleTapSilentPause',
  'doubleTapStackSeek',
  'slideSeekOn',
  'slideSeekRange',
  'slideSeekStepSec',
  'seekPreviewStyle',
  'slideSeekCancelUp',
  'verticalGestureMode',
  'leftSlideBrightness',
  'brightnessHaptics',
  'seekHaptics',
  'rightSlideVolume',
  'volumeSlideSensitivity',
  'centerSwipeFullscreen',
  'swipeFullscreenOnRelease',
  'centerPlayBtn',
  'centerPlayBtnMinimal',
  'hiddenBottomProgress',
  'hidePlayerProgressBar',
  'portraitFsProgressPos',
  'playerControlBarStyle',
  'playerLayout',
  'playerActionBar',
  'playerSubtitleBtnMode',
  'playerSubtitleBtnTapMode',
  'playerQuickAudioBtn',
  'playerAudioQuickTarget',
  'rememberAudioOnlyMode',
  'autoBgListenOnLeave',
  'liveAutoBgListenOnLeave',
  'longPressBoostOn',
  'longPressSpeed',
  'longPressDelayMs',
  'longPressSlideSpeed',
  'longPressHideControls',
  'longPressHudScalePct',
  'longPressHudShowSpeeds',
  'longPressHudShowHint',
  'longPressHudAutoHideMode',
  'longPressHudAutoHideMs',
  'pinchZoomOn',
  'pinchZoomMode',
  'pinchFullscreenMode',
  'smartGripOn',
  'smartGripInvertVert',
  'sponsorBlockOn',
  'sponsorAutoSkip',
  'sponsorShowBarSegments',
  'sponsorSkipFadeOn',
  'sponsorBlockServer',
  'sponsorUserId',
  'sponsorActions',
  'audioMiniRightMode',
  'audioMiniRightYRatio',
  'audioMiniExpandAnimOn',
  'audioQualityPref',
  'autoStoryForPortraitVideo',
  'storyTwoFingerImmersive',
  'storyHideImmersiveBtn',
  'storySideVerticalGesture',
  'storyRailLayout',
  'storyTapMode',
  'storyCommentExpandMode',
  'storyReportQuickSwipe',
  'storyCompleteMode',
  'aiSummaryOn',
  'aiAutoGenerate',
  'aiPreferOfficial',
  'aiProvider',
  'aiBaseUrl',
  'aiModel',
  'aiApiKey',
  'asrEnabled',
  'asrAlwaysForAi',
  'asrProvider',
  'asrBaseUrl',
  'asrModel',
  'asrApiKey',
  'subtitleOn',
  'storySubtitleOn',
  'subtitlePref',
  'subtitleFontSize',
  'secondarySubFontSize',
  'secondarySubOpacity',
  'subtitleSpacing',
  'subtitleBottomOffsetFs',
  'subtitleBottomOffset',
  'subtitleHorizontalAlign',
  'subtitleMaxWidthPct',
  'subtitleFontWeight',
  'subtitleTextColor',
  'subtitleStrokeStyle',
  'subtitleBgOpacity',
  'subtitleBgColor',
  'subtitleBgRadius',
  'subtitleOpacity',
  'playLoopMode',
  'skipBangumiOpEd',
  'aiThinkingEffort',
  'aiPromptPresets',
  'wifiOnlyDownload',
  'bgOfflineDownload',
  'defaultCacheQuality',
  'autoSaveCacheToGallery',
  'offlinePlayExpandList'
]);

const UP_REMARK_FIELDS: Set<string> = new Set<string>([
  'upRemarks',
  'remarkReplaceName'
]);

export function classifyPrefsFieldDomain(fieldName: string): PrefsDomain {
  if (APPEARANCE_FIELDS.has(fieldName)) {
    return 'appearance';
  }
  if (DANMAKU_FIELDS.has(fieldName)) {
    return 'danmaku';
  }
  if (FILTER_FIELDS.has(fieldName)) {
    return 'filter';
  }
  if (PLAYBACK_FIELDS.has(fieldName)) {
    return 'playback';
  }
  if (fieldName.startsWith('danmaku')) {
    return 'danmaku';
  }
  if (fieldName.startsWith('subtitle') || fieldName.startsWith('secondarySub') ||
    fieldName.startsWith('sponsor') || fieldName.startsWith('player') ||
    fieldName.startsWith('story') || fieldName.startsWith('btr')) {
    return 'playback';
  }
  if (fieldName.startsWith('aiComment') || fieldName.startsWith('dafeiyu')) {
    return 'filter';
  }
  return 'general';
}

function valuesEqual(a: Object | undefined | null, b: Object | undefined | null): boolean {
  if (a === b) {
    return true;
  }
  if (a === undefined || a === null || b === undefined || b === null) {
    return false;
  }
  if (typeof a !== 'object' || typeof b !== 'object') {
    return false;
  }
  try {
    return JSON.stringify(a) === JSON.stringify(b);
  } catch (_e) {
    return false;
  }
}

export function computeChangedPrefsDomains(
  prevObj: Object | null,
  nextObj: Object
): PrefsDomainChanges {
  if (prevObj === null) {
    return {
      appearance: true,
      danmaku: true,
      playback: true,
      filter: true,
      general: true,
      upRemarks: true,
      any: true
    };
  }
  const prevRec: Record<string, Object> = prevObj as Record<string, Object>;
  const nextRec: Record<string, Object> = nextObj as Record<string, Object>;
  const out: PrefsDomainChanges = {
    appearance: false,
    danmaku: false,
    playback: false,
    filter: false,
    general: false,
    upRemarks: false,
    any: false
  };
  const keys: string[] = Object.keys(nextRec);
  for (let i = 0; i < keys.length; i++) {
    const k: string = keys[i];
    if (valuesEqual(prevRec[k], nextRec[k])) {
      continue;
    }
    out.any = true;
    if (UP_REMARK_FIELDS.has(k)) {
      out.upRemarks = true;
      continue;
    }
    const domain: PrefsDomain = classifyPrefsFieldDomain(k);
    if (domain === 'appearance') {
      out.appearance = true;
    } else if (domain === 'danmaku') {
      out.danmaku = true;
    } else if (domain === 'playback') {
      out.playback = true;
    } else if (domain === 'filter') {
      out.filter = true;
    } else {
      out.general = true;
    }
  }
  return out;
}
