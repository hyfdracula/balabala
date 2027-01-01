/**
 * 匿名设置偏好统计纯逻辑规则引擎（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 严格按白名单提取布尔、数值档位、枚举字符串与脱敏结构摘要（物理隔绝 API Key / WebDAV 凭据 / 自定义域名 / 屏蔽词文本 / UP 备注 / Cookie）；
 * - 同时计算两类用户偏好信号：
 *   1) diffKeys：当前生效值偏离出厂默认（老用户升级首启即可 100% 识别历史调参）；
 *   2) touchedKeys：用户通过设置写入主动触碰过的字段（覆盖「试用后主动调回默认值」场景）；
 * - 提供稳定 FNV-1a 指纹与静默上报门控，确保冷启动零阻塞、无痕模式零上报。
 */

export interface PrefsTelemetryGateInput {
  privacyAccepted: boolean;
  telemetryEnabled?: boolean;
  incognitoMode: boolean;
  installId: string;
  currentFingerprint: string;
  lastUploadedFingerprint: string;
  lastUploadedAtMs: number;
  nowMs: number;
}

export const PREFS_TELEMETRY_HEARTBEAT_MS: number = 24 * 3600 * 1000;
export const PREFS_TELEMETRY_MIN_GAP_MS: number = 15 * 1000;

export const PREFS_TELEMETRY_PRIMITIVE_KEYS: string[] = [
  'themeMode',
  'pureBlackDark',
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
  'longTakeTransitionOn',
  'storyCardHeroTransition',
  'itemEnterAnim',
  'homeLayout',
  'homeColumns',
  'topBarWidth',
  'topBarAutoHide',
  'dockWidth',
  'dockLayout',
  'dockAutoHide',
  'dockAlwaysShow',
  'dockActiveBg',
  'dockBottomOffsetVp',
  'dockFollowSystemScale',
  'dockFollowSystemHeight',
  'dockDynamicBadgeMode',
  'tabletNavMode',
  'dockCustomOn',
  'dockSearchPos',
  'dockStoryPos',
  'dockBarAlign',
  'dockCustomSmartGrip',
  'dockLabelMode',
  'defaultStartTab',
  'defaultHomeTab',
  'upSpaceDefaultTab',
  'backExitDirect',
  'homeSwipeMode',
  'keepOldRcmdOnRefresh',
  'homeRefreshRows',
  'homeRefreshDivider',
  'homeCoverAspectRatio',
  'homeCoverMarginEnabled',
  'homeCoverMarginVp',
  'tapCurrentTabRefresh',
  'darkCoverDim',
  'topBarMaskStyle',
  'bottomBarMaskStyle',
  'upSpaceImmersive',
  'playerPanelImmersive',
  'playerControlsImmersive',
  'playerGlassTier',
  'danmakuComposeImmersive',
  'commentSendImmersive',
  'haptics',
  'likeHaptics',
  'tripleHoldHaptics',
  'brightnessHaptics',
  'seekHaptics',
  'appIcon',
  'launchSplashIconMode',
  'launchSplashCoverChoreo',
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
  'autoRotatePlayer',
  'autoRotateIgnoreSysLock',
  'fullscreenAutoRotate',
  'autoRotateLargeScreenFullscreen',
  'lockNonPlayerPortrait',
  'playerPanelLayoutMode',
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
  'landscapeAspectRatio',
  'portraitAspectRatio',
  'playerNonFsFillAdaptive',
  'playerLandscapeFsFillKeepFit',
  'autoPlayNext',
  'portraitFsNoAutoNextRelated',
  'pauseAutoNextOnComments',
  'notInterestedAutoNext',
  'autoPip',
  'reduceMotion',
  'appContinueOn',
  'carAutoLargeScreen',
  'wifiQuality',
  'fullscreenQuality',
  'hdrPlayEnabled',
  'dolbyVisionMode',
  'sdrFullColorMode',
  'sdrFullColorStory',
  'sdrFullColorPip',
  'cellularQuality',
  'storyQuality',
  'wifiAudioQuality',
  'cellularAudioQuality',
  'liveQuality',
  'liveAudioBoostMode',
  'preferVideoCodec',
  'bufferDurationSec',
  'smartFastStart',
  'guest1080p',
  'autoDowngradeStutter',
  'smoothPriority',
  'playerEngine',
  'cdnNode',
  'audioIgnoreCdn',
  'biliDirectTraffic',
  'btrEnabled',
  'btrThreads',
  'btrChunkSizeKb',
  'btrMultiCdn',
  'speedResetPerVideo',
  'fullscreenRightLock',
  'longPressSlideUpLock',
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
  'useAppRcmd',
  'rcmdSourceMode',
  'showRcmdReason',
  'showCoverViewCount',
  'showCoverPubTime',
  'showAiContentLabel',
  'rcmdUseSearchHistory',
  'enterAutoRefresh',
  'immersiveCoverOn',
  'immersiveCoverAutoPlay',
  'immersiveCoverInterestRandom',
  'storyEntryOn',
  'swapSearchStoryBtn',
  'listenEntryOn',
  'audioMiniRightMode',
  'audioMiniRightYRatio',
  'audioMiniExpandAnimOn',
  'audioQualityPref',
  'storyDanmakuOn',
  'storyPureShowDanmaku',
  'storySubtitleOn',
  'storyTwoFingerImmersive',
  'storyHideImmersiveBtn',
  'storySideVerticalGesture',
  'storyTapMode',
  'storyCommentExpandMode',
  'storyReportQuickSwipe',
  'storyCompleteMode',
  'dynLayout',
  'dynShowUpBar',
  'dynSwipeMode',
  'dynDetailTopBarAutoHide',
  'blockGoodsDyn',
  'blockSoftAdDyn',
  'blockChargeDyn',
  'blockDynVideo',
  'blockDynLive',
  'dynLotteryFilterMode',
  'blockGoodsComment',
  'blockSoftAdComment',
  'replyMinLevel',
  'exemptUpOwnerComment',
  'exemptUpLikedComment',
  'exemptUpRepliedComment',
  'exemptTopComment',
  'blockAtOnlyComment',
  'commentFoldLines',
  'commentSubPreviewCount',
  'commentCardSpacing',
  'commentWordSearch',
  'commentCopyMode',
  'mainCommentInputMode',
  'subReplyInputMode',
  'subReplyShowRoot',
  'defaultCommentSort',
  'hideVideoComments',
  'hideBangumiComments',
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
  'dafeiyuShowCount',
  'accountBlockSyncMode',
  'localBlacklistSort',
  'remarkReplaceName',
  'webDavBackupApiKeys',
  'webDavAutoSync',
  'webDavPullOnStartup',
  'mineShowWatchLaterPreview',
  'hideSearchDiscover',
  'hideSearchHot',
  'searchBtnDirect',
  'recordSearchHistory',
  'showSearchSuggest',
  'searchResultImmersive',
  'quickFavDefault',
  'hideMessageEntry',
  'aiSummaryOn',
  'aiAutoGenerate',
  'aiPreferOfficial',
  'aiProvider',
  'asrEnabled',
  'asrAlwaysForAi',
  'asrProvider',
  'openBiliLinks',
  'clipboardLinkPrompt',
  'clipboardLinkPromptScope',
  'wechatShareStyle',
  'wechatShareScene',
  'widgetDataSource',
  'exitConfirmMode',
  'wifiOnlyDownload',
  'bgOfflineDownload',
  'defaultCacheQuality',
  'autoSaveCacheToGallery',
  'imageSaveLocation',
  'offlinePlayExpandList',
  'autoCheckUpdate',
  'showVipBadge',
  'simpleSettingsMode',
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
  'subtitleOn',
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
  'incognitoMode',
  'guestRcmdMode',
  'skipBangumiOpEd',
  'aiThinkingEffort'
];

const SAFE_TOKEN_ID_RE: RegExp = /^[A-Za-z0-9_:-]{1,32}$/;
const FORBIDDEN_STR_VALUE_RE: RegExp = /(?:https?:\/\/|wss?:\/\/|\bsk-[A-Za-z0-9_-]{8,}|\boc_[A-Za-z0-9_-]{8,}|@[\w.-]+\.[a-z]{2,}|[A-Za-z]:\\)/i;

function sanitizePrimitivePrefValue(raw: Object | undefined | null): Object | null {
  if (raw === undefined || raw === null) {
    return null;
  }
  if (typeof raw === 'boolean') {
    return raw;
  }
  if (typeof raw === 'number') {
    const num: number = raw as number;
    if (!Number.isFinite(num)) {
      return null;
    }
    return Math.round(num * 1000) / 1000;
  }
  if (typeof raw === 'string') {
    const trimmed: string = (raw as string).trim();
    if (trimmed.length > 80) {
      return null;
    }
    if (FORBIDDEN_STR_VALUE_RE.test(trimmed)) {
      return null;
    }
    return trimmed;
  }
  return null;
}

function summarizeSafeIdArray(raw: Object | undefined | null, maxItems: number = 16): string | null {
  if (raw === undefined || raw === null || !Array.isArray(raw)) {
    return null;
  }
  const arr: Object[] = raw as Object[];
  const tokens: string[] = [];
  for (let i = 0; i < arr.length && tokens.length < maxItems; i++) {
    const item: Object = arr[i];
    if (typeof item !== 'string') {
      continue;
    }
    const clean: string = (item as string).trim();
    if (SAFE_TOKEN_ID_RE.test(clean)) {
      tokens.push(clean);
    }
  }
  return tokens.join(',');
}

function safeJsonEquals(a: Object | undefined | null, b: Object | undefined | null): boolean {
  if (a === b) {
    return true;
  }
  if (a === undefined || a === null || b === undefined || b === null) {
    return false;
  }
  try {
    return JSON.stringify(a) === JSON.stringify(b);
  } catch (_e) {
    return false;
  }
}

/**
 * 从 AppSettings 实例提取 100% 脱敏的键值快照（仅含布尔 / 数值 / 枚举短串与结构摘要）。
 */
export function extractSafePrefsMap(cfgObj: Object, defaultCfgObj?: Object): Record<string, Object> {
  const rec: Record<string, Object> = cfgObj as Record<string, Object>;
  const defRec: Record<string, Object> | null = defaultCfgObj !== undefined
    ? (defaultCfgObj as Record<string, Object>)
    : null;
  const out: Record<string, Object> = {};

  for (let i = 0; i < PREFS_TELEMETRY_PRIMITIVE_KEYS.length; i++) {
    const key: string = PREFS_TELEMETRY_PRIMITIVE_KEYS[i];
    const cleanVal: Object | null = sanitizePrimitivePrefValue(rec[key]);
    if (cleanVal !== null) {
      out[key] = cleanVal;
    }
  }

  const listSummaryKeys: string[] = [
    'homeTabs',
    'homeZonePinned',
    'liveAreaOrder',
    'infoPanelTabs',
    'mineShortcuts',
    'mineModules',
    'mineCardOrder',
    'searchLandingOrder',
    'listenPlaylistOrder',
    'dockCapsuleItems'
  ];
  for (let i = 0; i < listSummaryKeys.length; i++) {
    const lk: string = listSummaryKeys[i];
    const joined: string | null = summarizeSafeIdArray(rec[lk]);
    if (joined !== null) {
      out[lk] = joined;
    }
  }

  const hfRaw: Object | undefined = rec['homeFilter'];
  if (hfRaw !== undefined && hfRaw !== null && typeof hfRaw === 'object') {
    const hf: Record<string, Object> = hfRaw as Record<string, Object>;
    if (typeof hf['enabled'] === 'boolean') {
      out['homeFilterEnabled'] = hf['enabled'];
    }
    const tierClean: Object | null = sanitizePrimitivePrefValue(hf['qualityTier']);
    if (typeof tierClean === 'string') {
      out['homeFilterQualityTier'] = tierClean;
    }
  }

  if (defRec !== null) {
    if (rec['playerLayout'] !== undefined && defRec['playerLayout'] !== undefined) {
      out['playerLayoutCustomized'] = !safeJsonEquals(rec['playerLayout'], defRec['playerLayout']);
    }
    if (rec['playerActionBar'] !== undefined && defRec['playerActionBar'] !== undefined) {
      out['playerActionBarCustomized'] = !safeJsonEquals(rec['playerActionBar'], defRec['playerActionBar']);
    }
  }

  return out;
}

/**
 * 计算当前脱敏设置快照相对于出厂默认的偏离字段列表（升序）。
 */
export function computeDiffSafePrefKeys(
  currentSafe: Record<string, Object>,
  defaultSafe: Record<string, Object>
): string[] {
  const diff: string[] = [];
  const keys: string[] = Object.keys(currentSafe);
  for (let i = 0; i < keys.length; i++) {
    const k: string = keys[i];
    if (defaultSafe[k] !== undefined && currentSafe[k] !== defaultSafe[k]) {
      diff.push(k);
    }
  }
  diff.sort();
  return diff;
}

export function parseStoredTouchedKeysJson(rawJson: string): string[] {
  const trimmed: string = rawJson.trim();
  if (trimmed === '' || !trimmed.startsWith('[')) {
    return [];
  }
  try {
    const parsed: Object = JSON.parse(trimmed) as Object;
    if (!Array.isArray(parsed)) {
      return [];
    }
    const arr: Object[] = parsed as Object[];
    const seen: Set<string> = new Set<string>();
    const out: string[] = [];
    for (let i = 0; i < arr.length; i++) {
      const it: Object = arr[i];
      if (typeof it === 'string') {
        const k: string = (it as string).trim();
        if (k !== '' && !seen.has(k)) {
          seen.add(k);
          out.push(k);
        }
      }
    }
    out.sort();
    return out;
  } catch (_e) {
    return [];
  }
}

/**
 * 在用户保存设置时增量记录主动修改过的白名单字段。
 * prevCfgObj 为 null（冷启动首次水合）时不记入 touched，确保只记录真实用户写入。
 */
export function collectNewlyTouchedPrefKeys(
  prevCfgObj: Object | null,
  nextCfgObj: Object,
  existingTouched: string[],
  defaultCfgObj?: Object
): string[] {
  const nextSafe: Record<string, Object> = extractSafePrefsMap(nextCfgObj, defaultCfgObj);
  const validSet: Set<string> = new Set<string>(Object.keys(nextSafe));
  const merged: Set<string> = new Set<string>();
  for (let i = 0; i < existingTouched.length; i++) {
    const ek: string = existingTouched[i];
    if (validSet.has(ek)) {
      merged.add(ek);
    }
  }
  if (prevCfgObj !== null) {
    const prevSafe: Record<string, Object> = extractSafePrefsMap(prevCfgObj, defaultCfgObj);
    const keys: string[] = Object.keys(nextSafe);
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      if (prevSafe[k] !== nextSafe[k]) {
        merged.add(k);
      }
    }
  }
  const out: string[] = Array.from(merged);
  out.sort();
  return out;
}

/**
 * 计算轻量确定性 FNV-1a 32 位指纹，判断是否需要静默同步最新快照。
 */
export function computePrefsTelemetryFingerprint(
  safePrefs: Record<string, Object>,
  touchedKeys: string[],
  appVersion: string
): string {
  const keys: string[] = Object.keys(safePrefs).sort();
  const parts: string[] = [appVersion.trim()];
  for (let i = 0; i < keys.length; i++) {
    const k: string = keys[i];
    parts.push(k + '=' + String(safePrefs[k]));
  }
  parts.push('touched:' + touchedKeys.slice().sort().join(','));
  const text: string = parts.join('|');
  let hash: number = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) {
    hash ^= text.charCodeAt(i);
    hash = Math.imul(hash, 0x01000193) >>> 0;
  }
  return (hash >>> 0).toString(16).padStart(8, '0');
}

export function shouldUploadPrefsTelemetry(input: PrefsTelemetryGateInput): boolean {
  if (!input.privacyAccepted || input.telemetryEnabled !== true || input.incognitoMode) {
    return false;
  }
  if (input.installId.trim().length < 8 || input.currentFingerprint.trim() === '') {
    return false;
  }
  const elapsedMs: number = Math.max(0, input.nowMs - input.lastUploadedAtMs);
  if (input.lastUploadedAtMs > 0 && elapsedMs < PREFS_TELEMETRY_MIN_GAP_MS) {
    return false;
  }
  if (input.currentFingerprint !== input.lastUploadedFingerprint) {
    return true;
  }
  return input.lastUploadedAtMs <= 0 || elapsedMs >= PREFS_TELEMETRY_HEARTBEAT_MS;
}

export function resolveTelemetryFormFactor(deviceTypeRaw: string, winWidthVp: number): string {
  const dt: string = deviceTypeRaw.trim().toLowerCase();
  if (dt === '2in1' || dt === 'pc') {
    return '2in1';
  }
  if (dt === 'tablet') {
    return 'tablet';
  }
  if (winWidthVp >= 580) {
    return 'foldable';
  }
  return 'phone';
}

export function formatSettingsModeCardSubtitle(
  simpleMode: boolean,
  visibleSettingsCount: number,
  totalSettingsCount: number
): string {
  if (simpleMode) {
    return '当前展示 ' + String(visibleSettingsCount) + ' / ' + String(totalSettingsCount) + ' 类高频设置，已配好的进阶参数继续生效';
  }
  return '当前展示全部设置项与深度定制参数，可随时切回简洁模式精简列表';
}
