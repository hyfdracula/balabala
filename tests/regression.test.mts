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
import fs from 'node:fs';
import path from 'node:path';
import { describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';

import { extractIncomingUriFromWant, isShortLinkHostUrl, parseBiliLink } from '../entry/src/main/ets/common/BiliLinkParser.ets';
import {
  DOCK_MAX_CAPSULE_ITEMS,
  DOCK_MAX_SPACERS,
  DOCK_MAX_TOP_ITEMS,
  migrateLegacyDockToV2,
  normalizeDockLayoutV2
} from '../entry/src/main/ets/common/DockConfig.ets';
import { ANIM_SPEED_BALANCED, ANIM_SPEED_ELEGANT, ANIM_SPEED_FAST, BloomWaveTracker, Motion } from '../entry/src/main/ets/common/Motion.ets';
import { darkFloatingGlassTintAlpha, floatingGlassInvertAllowed } from '../entry/src/main/ets/common/GlassPolicy.ets';
import { ArrayDataSource, computeVariableViewportWindow } from '../entry/src/main/ets/common/ArrayDataSource.ets';
import {
  applyOptimisticCommentDislike,
  applyOptimisticCommentLike,
  computeReverseSubReplyPagePlan,
  decrementSubReplyCount,
  formatSubReplyContent,
  hasOwnerReplied,
  isCommentByOwner,
  isLongCommentText,
  MAX_CONSECUTIVE_EMPTY_SUB_PAGES,
  mergeUniqueComments,
  normalizeSubReplySortMode,
  prependCommentIfMissing,
  removeCommentByRpid,
  resolveCommentDeleteTarget,
  resolveCommentJumpMatch,
  resolveEffectiveSubReplySort,
  resolvePreferredSubReplyTimeSort,
  resolveSubReplyLoadMoreOutcome,
  resolveSubReplyPostedRefreshList,
  revertOptimisticCommentDislike,
  revertOptimisticCommentLike,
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
import { CommentThreadController } from '../entry/src/main/ets/core/comment/CommentThreadController.ets';
import {
  computeLiveAnchorSubtitle,
  DEFAULT_LIVE_QUALITIES,
  isLiveDanmakuBlocked,
  mergeLiveSuperChat,
  pruneExpiredLiveSuperChats,
  resolveLiveQualityBadge,
  resolveLiveQualityOptions
} from '../entry/src/main/ets/feature/live/LivePlayerHelpers.ets';
import { PlayerSessionScope, TimerBag, TimerScheduler } from '../entry/src/main/ets/feature/player/PlayerSessionScope.ets';
import { SafeArea } from '../entry/src/main/ets/common/SafeArea.ets';
import { StorageKeys } from '../entry/src/main/ets/common/StorageKeys.ets';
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
  evaluatePrematureCompletedState,
  PlaybackTransport
} from '../entry/src/main/ets/core/player/PlaybackTransport.ets';
import {
  computeAvSessionCommandMask,
  decideAvSessionInitType,
  decideBgTask9800005Recovery,
  decideForegroundReturn,
  resolveAvSessionSkipIntervalMs,
  shouldDowngradeSessionToAudio,
  shouldRebuildSessionForCast
} from '../entry/src/main/ets/core/player/SystemMediaBridge.ets';
import { isDolbyVisionCodec, isDolbyVisionQuality, isDolbyVisionTrack, isHdrCodec, isHdrQuality, isHdrTrack, BiliVideoApi, BiliCommentApi, canViewSubDialog, resolveCommentDialogId } from '../entry/src/main/ets/core/api/BiliVideoApi.ets';
import { asNum, asObj, asStr, parseDashTrack, signBiliAppParams } from '../entry/src/main/ets/core/api/BiliApiJson.ets';
import { BiliUserApi, BiliDynamicApi, BiliMessageApi, BiliFavoriteApi, BiliUpSpaceApi } from '../entry/src/main/ets/core/api/BiliUserApi.ets';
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
import { HomeFilterEngine, matchAnyPattern, matchFilterPattern } from '../entry/src/main/ets/core/filter/HomeFilterEngine.ets';
import { avToBv, bvToAv } from '../entry/src/main/ets/core/net/Md5.ets';
import { NetUtil } from '../entry/src/main/ets/core/net/NetUtil.ets';
import { AvPlayerController, computeVideoRenderBox } from '../entry/src/main/ets/core/player/AvPlayerController.ets';
import { defaultHomeFilterConfig, PrefsStore } from '../entry/src/main/ets/core/storage/PrefsStore.ets';
import { buildPlayerPanelTabs, formatVideoScale } from '../entry/src/main/ets/feature/player/PlayerModels.ets';
import {
  PlayerGestureHudModel,
  playerClassifyPanIntent,
  playerComputeBrightnessStep,
  playerComputeLongPressSpeedStep,
  playerComputeLongPressVerticalArm,
  playerComputeZoomHudMetrics,
  playerEdgeMarginVp,
  playerIsInEdgeDeadzone,
  playerResolveLongPressEndOutcome
} from '../entry/src/main/ets/feature/player/PlayerGestureEngine.ets';
import { playerComputeFlyerTransform, playerComputeSlideSeekDeltaMs } from '../entry/src/main/ets/feature/player/PlayerPureHelpers.ets';
import {
  geoActivePortraitStageHeight,
  geoBottomDualRightWidth,
  geoEffectiveStageH,
  geoEffectiveStageW,
  geoIsBottomDualColumnEligible,
  geoIsCompactPanelHeight,
  geoIsCompactSplitPanelRaw,
  geoIsLandscapeFullscreen,
  geoIsPortraitSplitLayout,
  geoIsShortCommentViewport,
  geoIsVideoCollapsedActive,
  geoIsWideSplitLayout,
  geoPortraitStageHeight,
  geoShouldUseCompactPanelTabs,
  geoShouldUseScrollableCommentSortBar,
  geoSinglePanelAvailWidth,
  geoSplitStageWidth,
  geoTopControlsBarPadTop,
  geoTopOverlaySafePad
} from '../entry/src/main/ets/feature/player/PlayerLayoutGeometry.ets';
import {
  fsStatusItemCount,
  fsStatusNextMinuteDelayMs,
  fsStatusResolveFlags,
  fsStatusShouldRunTimer,
  fsStatusShowInlineInTopBar,
  PlayerFsStatusModel
} from '../entry/src/main/ets/feature/player/PlayerFsStatus.ets';
import { panelHeaderSecondRow, panelHeaderSortModeOf } from '../entry/src/main/ets/feature/player/PlayerPanelHeader.ets';
import {
  playerBottomFabKind,
  playerBuildPanelTabDisplay,
  playerCommentTabCount,
  playerCommentTabLabel,
  playerEffectiveDualRightTab,
  playerPanelTabDisplayChanged,
  playerShouldKeepScreenOn,
  playerTabIndexOf
} from '../entry/src/main/ets/feature/player/PlayerWatchRules.ets';
import {
  STORY_SPEED_HYSTERESIS_VP,
  STORY_SPEED_STEP_VP,
  storyFindSpeedIdx,
  storyLongPressStartSpeed,
  storyPanSeekCancelArmed,
  storyPanSeekDeltaMs,
  storyPanSeekTargetMs,
  storyTwoFingerHoldBroken
} from '../entry/src/main/ets/feature/story/StoryGestureRules.ets';
import {
  storyNeedsPreloadAfterAppend,
  storyPickFreshItems,
  storyShouldReleaseEntryAnchor,
  storyShouldRetryOnAllDuplicates,
  storyShouldRetryOnEmptyResponse,
  storyShouldTopUpFeed
} from '../entry/src/main/ets/feature/story/StoryFeedRules.ets';
import { STORY_SPEEDS } from '../entry/src/main/ets/feature/story/StorySlideAndHelpers.ets';
import {
  StoryCommentSheetController,
  storyFormatCommentHeaderTitle,
  storyMergeUniqueComments,
  storyShouldReloadCommentsOnFilterChange
} from '../entry/src/main/ets/feature/story/StoryCommentSheet.ets';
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
import { LivePanelDataStore, PlayerPanelDataStore } from '../entry/src/main/ets/feature/player/PlayerPanelDataStore.ets';
import {
  computePlayerPanelMetrics,
  playerPanelMetricsEqual
} from '../entry/src/main/ets/feature/player/PlayerLayoutGeometry.ets';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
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

  it('guards module.json5 bundle/UIMaterial/skills invariants (no leading slash in pathStartWith)', () => {
    const appJson = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, 'AppScope', 'app.json5'), 'utf-8'));
    assert.equal(appJson.app.bundleName, 'com.balabala.app');

    const modRaw = fs.readFileSync(path.join(REPO_ROOT, 'entry', 'src', 'main', 'module.json5'), 'utf-8');
    const modJson = JSON.parse(modRaw);
    const metas = modJson.module.metadata ?? [];
    const uiMat = metas.find((m: any) => m.name === 'ohos.arkui.UIMaterial.state');
    assert.ok(uiMat && uiMat.value === 'enable', 'module.json5 must keep ohos.arkui.UIMaterial.state=enable');

    for (const ab of modJson.module.abilities ?? []) {
      for (const sk of ab.skills ?? []) {
        for (const u of sk.uris ?? []) {
          for (const field of ['path', 'pathStartWith', 'pathRegex']) {
            if (typeof u[field] === 'string' && u[field].length > 0) {
              assert.equal(
                u[field].startsWith('/'),
                false,
                `module.json5 skills uri ${field}="${u[field]}" must NOT start with leading '/'`
              );
            }
          }
        }
      }
    }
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

  it('tablet landscape: left/right split with readable right column', () => {
    const vp = makeVp({ winW: 1280, winH: 800, panelWinW: 1280, panelWinH: 800, largeScreen: true });
    assert.equal(geoIsWideSplitLayout(vp), true);
    assert.equal(geoSplitStageWidth(vp), 742);
    assert.equal(geoEffectiveStageW(vp), 742);
    assert.equal(geoEffectiveStageH(vp), 800);
    assert.equal(geoTopOverlaySafePad(vp), 38);
    assert.equal(geoSinglePanelAvailWidth(vp), 538);
    assert.equal(geoIsCompactSplitPanelRaw(vp), false);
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
  'settings/SettingsWebDavPage.ets::runJsonExport',
  'settings/SettingsWebDavPage.ets::runJsonImport',
  'settings/SettingsWebDavPage.ets::runTest',
  // Single non-overlapping loaders (fire once per page appear / fixed target; no reset-vs-more race).
  'listen/ListenTabPage.ets::loadFavFolders',
  'listen/ListenTabPage.ets::loadRadioLives',
  'listen/ListenTabPage.ets::loadWatchLater',
  'mine/FavDetailPage.ets::loadAllRemaining',
  'mine/MineTabPage.ets::loadBangumiPreview',
  'mine/MineTabPage.ets::refreshWatchLaterCount',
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

    // Tablet landscape enables wide split for both VOD and Live rooms
    const tabletLand = computePlayerPanelMetrics({
      winW: 1280, winH: 800, topInset: 38, bottomInset: 20,
      isLive: false, videoW: 1440, videoH: 1080, largeScreen: true,
      dualSettingOn: false, hasCommentsTab: true
    });
    assert.equal(tabletLand.wideSplit, true);
    assert.equal(tabletLand.singleAvailW, 538);

    const liveTablet = computePlayerPanelMetrics({
      winW: 1280, winH: 800, topInset: 38, bottomInset: 20,
      isLive: true, videoW: 1920, videoH: 1080, largeScreen: true,
      dualSettingOn: false, hasCommentsTab: false
    });
    assert.equal(liveTablet.wideSplit, true);
    assert.equal(liveTablet.bottomDual, false);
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
