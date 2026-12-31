import { ComponentContent } from '@kit.ArkUI';
import {
  BREAKPOINT_SM_END,
  columnsTemplateOf,
  resolveBangumiColumns,
  resolvePagePad
} from '../../common/Adaptive';
import { computeVariableViewportWindow, ViewportWindowSlice } from '../../common/ArrayDataSource';
import { ChargeContentLabel, ChargeCoverBadge } from '../../common/ChargeContentLabel';
import {
  CoverPubTimeBadge,
  CoverPubTimePlan,
  resolveCoverPubTimePlan,
  SHOW_COVER_PUB_TIME_DEFAULT,
  VideoPubdateCache
} from '../../common/CoverPubTimePolicy';
import { EmptyStateView, FloatingBarSpec, ShellBottomSpacer } from '../../common/Chrome';
import {
  FloatingRefreshController,
  FloatingRefreshTopSpacer,
  createHiddenRefreshContent,
  disposeHiddenRefreshContent
} from '../../common/FloatingRefreshIndicator';
import { PULL_REFRESH_TRIGGER_OFFSET_VP } from '../../common/PullRefreshIndicatorPolicy';
import { TouchPrewarmGuard } from '../../common/TouchPrewarmGuard';
import { DiagLog } from '../../common/DiagLog';
import { DOCK_BOTTOM_OFFSET_DEFAULT, resolveDockContentReserveVp } from '../../common/DockConfig';
import {
  TABLET_NAV_MODE_BOTTOM,
  isShellSideRailActive,
  resolveSideRailContentBottomReserveVp
} from '../../common/TabletNavPolicy';
import { FollowedUpLabel, TopLeftBadgePlan } from '../../common/FollowedUpLabel';
import { Format } from '../../common/Format';
import { HomeFeedOverscanSpec, resolveHomeFeedOverscanVp } from '../../common/FreeWindowPolicy';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import {
  computeVisibleFirstScreenEndIndex,
  computeWindowBoundsWithDivider,
  HOME_REFRESH_DEFAULT_BATCH_SIZE,
  HOME_REFRESH_DIVIDER_HEIGHT_VP,
  HOME_REFRESH_DIVIDER_TEXT,
  HOME_REFRESH_ROWS_DEFAULT,
  normalizeHomeRefreshRows,
  recomputeDividerCountAfterFilter,
  resolveEffectiveDividerIndex,
  resolveHomeRefreshBatchCount,
  shouldAnimateKeepOldMerge,
  shouldSuppressDuplicateOnRefreshing
} from '../../common/HomeRefreshPolicy';
import { LaunchCoverChoreoCoordinator } from '../../common/LaunchCoverChoreoCoordinator';
import { Mat } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { pushFreshPlayerRoute, pushFreshStoryRoute } from '../../common/NavRouteHelper';
import {
  COLD_START_BG_WARM_DELAY_MS,
  HOME_COLD_START_EXPAND_DELAY_MS,
  HOME_COLD_START_STEP_ROWS,
  resolveHomeWindowOverscanVp,
  resolveInitialColdStartWindowEnd,
  shouldDeferHomeSnapshotDuringScroll,
  shouldRunHomeWindowSyncOnScroll,
  stepHomeViewportWindow
} from '../../common/ScrollPerfRules';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  BangumiCardItem,
  PlayerRouteParam,
  StoryRouteParam,
  UpSpaceRouteParam,
  VideoCardItem
} from '../../common/Types';
import { BangumiFeedResult, BiliFeedApi, FeedResult } from '../../core/api/BiliFeedApi';
import { BiliUpSpaceApi } from '../../core/api/BiliUpSpaceApi';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import { BiliHttp } from '../../core/net/BiliHttp';
import { avToBv } from '../../core/net/Md5';
import { NetUtil } from '../../core/net/NetUtil';
import { LocalMpdServer } from '../../core/player/DashMpdBuilder';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { BlockUserCoordinator } from '../../core/filter/BlockUserCoordinator';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  playerResolveInitialAudioOnlyMode,
  playerShouldAllowAutoStoryWithAudioOnly
} from '../player/PlayerAudioModeRules';
import {
  HomeFeedCardBoxLayout,
  resolveHomeFeedCardBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';
import {
  setDockHidden,
  setShellTabScrolled,
  setTopBarHidden,
  TopBarScrollTracker
} from '../shell/ShellTopBar';
import {
  evaluatePagedLoadMoreStep,
  FeedFooterState,
  HOME_LOAD_MORE_ERROR_COOLDOWN_MS,
  HOME_LOAD_MORE_MAX_AUTO_ADVANCE_PAGES,
  isLoadMoreAutoCooldownActive,
  isPoolLoadMoreBurstGuarded,
  PagedLoadMoreStepDecision,
  resolveCachedPageNum,
  resolveFeedFooterState,
  shouldTriggerBottomLoadMore,
  shouldTriggerFrameBeginLoadMore
} from './HomeFeedLoadMoreRules';
import {
  filterOutWatchedFromRcmdList,
  shouldSurfaceRcmdDegradedBanner
} from './HomeRcmdQualityRules';
import {
  DEFAULT_LIVE_AREA_ORDER_KEY,
  HomeSubSpec,
  HomeSubSyncPlan,
  InitialHomeSubResolution,
  isHomeSubIndexMounted,
  markHomeSubMountedMask,
  parseLiveAreaOrderKey,
  resolveHomeSubIndex,
  resolveHomeSubChannelSyncPlan,
  resolveInitialHomeSubSelection,
  shouldMountHomeChannelPane,
  subSpecsForTab
} from './HomeSubChannelRules';
import {
  HOME_TAB_BANGUMI,
  HOME_TAB_HOT,
  HOME_TAB_RANK,
  HOME_TAB_ZONE,
  HomeTabId,
  homeTabHasSubBar,
  homeTabLabel,
  isBangumiStyleHomeTab,
  isPgcFeedTab,
  isZoneFeedTab,
  makePgcTabId,
  makeZoneTabId,
  parsePgcSeasonType,
  parseZoneTabTid
} from './HomeTabsConfig';
import {
  isZoneHotTid,
  isZoneRankTid,
  resolveZoneEntryAction,
  ZoneEntryAction
} from './HomeZonePinConfig';
import { HomeZoneDirectoryView } from './HomeZoneDirectoryView';
import { HOME_COVER_ASPECT_DEFAULT } from './HomeCoverAspectPolicy';
import {
  HOME_COVER_MARGIN_CUSTOM_DEFAULT,
  HOME_COVER_MARGIN_DEFAULT_VP,
  resolveHomeCoverMarginOverride
} from './HomeCoverMarginPolicy';
import {
  HeroCarouselCandidate,
  HERO_RANDOM_POOL_LIMIT,
  pickHeroInterestRandomIndices,
  resolveHeroCarouselCount,
  resolveHeroSelectedDividerIndex
} from './HomeHeroCarouselPolicy';
import {
  applyVideoNotInterested,
  CardRect,
  filterListAfterNotInterested,
  HomeLayoutCalc,
  isPortraitVideoCard,
  MorphVideoCard,
  VideoCoverMoreButton,
  VideoNotInterestedReason
} from './VideoCardView';
import { VideoDetailPreview } from './VideoDetailPreviewHost';

export { HomeSubSpec, subSpecsForTab } from './HomeSubChannelRules';

interface MergedRcmdResult {
  items: VideoCardItem[];
  freshCount: number;
}

export class HomePaneBridge {
  pendingSubStr: string | undefined = undefined;
  pendingSubNum: number | undefined = undefined;
  pendingEnsureLoad: boolean = false;
  pendingEnsureBloom: boolean = false;
  private subStrHandler: ((next: string) => void) | null = null;
  private subNumHandler: ((next: number) => void) | null = null;
  private paneWakeupHandler: (() => void) | null = null;
  private ensureLoadedHandler: ((triggerBloom: boolean) => void) | null = null;
  ensureLoaded: (triggerBloom: boolean) => void = (triggerBloom: boolean) => {
    if (this.paneWakeupHandler !== null) {
      this.paneWakeupHandler();
    }
    if (this.ensureLoadedHandler !== null) {
      this.ensureLoadedHandler(triggerBloom);
      return;
    }
    this.pendingEnsureLoad = true;
    this.pendingEnsureBloom = this.pendingEnsureBloom || triggerBloom;
  };
  bindPaneWakeup(onWakeup: () => void): void {
    this.paneWakeupHandler = onWakeup;
  }
  unbindPaneWakeup(): void {
    this.paneWakeupHandler = null;
  }
  bindEnsureLoaded(handler: (triggerBloom: boolean) => void): void {
    this.ensureLoadedHandler = handler;
    if (this.pendingEnsureLoad) {
      const bloom: boolean = this.pendingEnsureBloom;
      this.pendingEnsureLoad = false;
      this.pendingEnsureBloom = false;
      handler(bloom);
    }
  }
  unbindEnsureLoaded(): void {
    this.ensureLoadedHandler = null;
  }
  scrollToTop: (andRefresh: boolean) => void = () => {};
  refresh: (triggerBloom: boolean) => void = () => {};
  onAuthRefresh: () => void = () => {};
  switchSubStr: (next: string) => void = (next: string) => {
    if (this.subStrHandler !== null) {
      this.pendingSubStr = undefined;
      this.subStrHandler(next);
    } else {
      this.pendingSubStr = next;
    }
  };
  switchSubNum: (next: number) => void = (next: number) => {
    if (this.subNumHandler !== null) {
      this.pendingSubNum = undefined;
      this.subNumHandler(next);
    } else {
      this.pendingSubNum = next;
    }
  };
  bindSubSwitchHandlers(
    onSubStr: (next: string) => void,
    onSubNum: (next: number) => void
  ): void {
    this.subStrHandler = onSubStr;
    this.subNumHandler = onSubNum;
  }
  unbindSubSwitchHandlers(): void {
    this.subStrHandler = null;
    this.subNumHandler = null;
  }
  isMorphArmed: () => boolean = () => true;
  armMorphPreFrame: () => void = () => {};
  disarmMorph: () => void = () => {};
  prepareLayoutMorph: (nextLayout: string) => void = () => {};
  syncAfterLayoutMorph: () => void = () => {};
  captureWinWidthAnchor: (prevWinW: number, prevFeedW: number, nextWinW: number) => void = () => {};
  restoreWinWidthAnchor: () => void = () => {};
  replayEnterAnim: () => void = () => {};
}

/**
 * 首页单内容流画布（每个一级/二级子频道各自独立持有一套 Scroll、数据、缓存与动效状态）：
 * - 独立挂载于原生 Swiper 内，二级子分区切换时新旧两页同屏平滑横移，零白屏、零销毁重建；
 * - 各子分区独立保留滚动阅读位置、局部瀑布绽放与一镜到底布局变形状态。
 */
@Component({ freezeWhenInactive: true })
export struct HomeFeedCanvas {
  tabId: string = 'rcmd';
  initialSubStr: string = 'popular';
  initialSubNum: number = 0;
  liveParentAreaId: number = 0;
  liveAreaId: number = 0;
  forceHasSubBar: boolean = false;
  scrollKeyTabId: string = '';
  bridge: HomePaneBridge = new HomePaneBridge();
  sharedItemsCache: Map<string, VideoCardItem[]> = new Map<string, VideoCardItem[]>();
  sharedBangumiCache: Map<number, BangumiCardItem[]> = new Map<number, BangumiCardItem[]>();
  isSwipeClickBlocked: () => boolean = () => false;
  onHeroTouchChange: (active: boolean, at: number) => void = () => {};
  onFeedWidthMeasure: (w: number) => void = () => {};

  @Prop @Watch('onActiveChange') isActive: boolean = false;

  @Consume('stack') stack: NavPathStack;
  @Consume('homeLayoutMode') layoutMode: string;
  @Consume('homeRootFeedWidth') @Watch('onUpstreamViewportChange') upstreamFeedWidthVp: number;
  @Consume('homeRootWinWidth') @Watch('onUpstreamViewportChange') upstreamWinWidthVp: number;

  // 每频道独立提供局部几何参数与形态/绽放/索引版本：非激活频道在横竖屏旋转时零重排，切入时瞬间对齐
  @Provide('homeFeedWidth') feedWidthVp: number = 362;
  @Provide('homeWinWidth') feedWinWidthVp: number = 390;
  @Provide('homeMorphActive') morphActive: boolean = false;
  @Provide('homeMorphArmed') morphArmed: boolean = false;
  @Provide('homeMorphUniform') morphUniform: boolean = false;
  @Provide('homeMorphAnchor') morphAnchorIdx: number = 0;
  @Provide('homeListEntered') listEntered: boolean = true;
  @Provide('homeBloomSession') bloomSession: number = 0;
  @Provide('homeBloomActive') bloomActive: boolean = false;
  @Provide('homeIndexMapRev') indexMapRev: number = 0;
  @Provide('homeDividerAfterIdx') dividerAfterIdx: number = 0;

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) @Watch('onInfoBoxStyleChange') playerInfoBoxStyle: string =
    PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.HOME_COVER_ASPECT_RATIO) @Watch('onCoverAspectRatioChange') homeCoverAspectRatio: string =
    HOME_COVER_ASPECT_DEFAULT;
  @StorageLink(StorageKeys.HOME_COVER_MARGIN_ENABLED) @Watch('onCoverMarginChange')
  homeCoverMarginEnabled: boolean = HOME_COVER_MARGIN_CUSTOM_DEFAULT;
  @StorageLink(StorageKeys.HOME_COVER_MARGIN_VP) @Watch('onCoverMarginChange')
  homeCoverMarginVp: number = HOME_COVER_MARGIN_DEFAULT_VP;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('itemEnterAnim') itemEnterAnim: string = 'scale';
  @StorageLink('immersiveCoverOn') @Watch('onImmersiveCoverChange') immersiveCoverOn: boolean = false;
  @StorageLink('immersiveCoverAutoPlay') immersiveCoverAutoPlay: boolean = false;
  @StorageLink('immersiveCoverInterestRandom') @Watch('onImmersiveCoverInterestRandomChange')
  immersiveCoverInterestRandom: boolean = false;
  @StorageLink('appForegroundResumeTick') @Watch('onAppForegroundResumeForHero') appForegroundResumeTick: number = 0;
  @StorageLink(StorageKeys.HOME_BG_MODE) homeBgMode: string = 'off';
  @StorageLink('shellTab') shellTab: number = 0;
  @StorageLink('topBarAutoHide') topBarAutoHide: boolean = false;
  @StorageLink('storyAutoVertical') storyAutoVertical: boolean = true;
  @StorageLink('storyAutoAllVideos') storyAutoAllVideos: boolean = false;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;
  @StorageLink('dislikedVideosTick') @Watch('onDislikedVideosTick') dislikedVideosTick: number = 0;
  @StorageLink(StorageKeys.FOLLOW_UP_REV) followUpRev: number = 0;
  @StorageLink(StorageKeys.VIDEO_PUBDATE_REV) videoPubdateRev: number = 0;
  @StorageLink(StorageKeys.GUEST_RCMD_MODE) guestRcmdMode: boolean = false;
  @StorageLink('showRcmdReason') showRcmdReason: boolean = true;
  @StorageLink(StorageKeys.SHOW_COVER_PUB_TIME) showCoverPubTime: boolean = SHOW_COVER_PUB_TIME_DEFAULT;
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink(StorageKeys.DOCK_BOTTOM_OFFSET_VP) dockBottomOffsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT;
  @StorageLink(StorageKeys.TABLET_NAV_MODE) tabletNavMode: string = TABLET_NAV_MODE_BOTTOM;
  @StorageLink('effectiveFontScale') effectiveFontScale: number = 1.0;
  @StorageLink(StorageKeys.HOME_REFRESH_ROWS) homeRefreshRows: number = HOME_REFRESH_ROWS_DEFAULT;
  @StorageLink(StorageKeys.FREE_WINDOW_MODE) @Watch('onFreeWindowModeChange') freeWindowMode: boolean = false;
  @StorageLink(StorageKeys.HOME_REFRESH_DIVIDER) @Watch('onRefreshDividerSettingChange') homeRefreshDivider: boolean = false;

  @State private subIdStr: string = 'popular';
  @State private subIdNum: number = 0;
  @State private items: VideoCardItem[] = [];
  @State @Watch('onBangumiListChange') private bangumis: BangumiCardItem[] = [];
  @State private bangumiWindow: ViewportWindowSlice = { startIdx: 0, endIdx: 24, topSpacerVp: 0, bottomSpacerVp: 0 };
  @State private loading: boolean = false;
  @State private refreshing: boolean = false;
  @State private loadingMore: boolean = false;
  @State private followLiveHasMore: boolean = false;
  @State private channelHasMore: boolean = true;
  @State private loadMoreError: string = '';
  @State private rcmdDegradedHint: boolean = false;
  @State private errorMsg: string = '';
  @State private emptyNotice: string = '';
  @State private failedHeroCoverUrls: string[] = [];
  @State private choreoHeroRevealed: boolean = true;
  @State private heroSelectedKeys: string[] = [];
  @State private windowStart: number = 0;
  @State private windowEnd: number = 12;

  private degradedSessionKeys: Set<string> = new Set<string>();

  private scroller: Scroller = new Scroller();
  private pullRefreshCtrl: FloatingRefreshController = new FloatingRefreshController();
  private hiddenRefreshContent: ComponentContent<Object> | undefined = undefined;
  private readonly touchPrewarm: TouchPrewarmGuard = new TouchPrewarmGuard();
  private indexMap: Map<string, number> = new Map<string, number>();
  private appendOrderMap: Map<string, number> = new Map<string, number>();
  private heroCoverLatched: Map<string, string> = new Map<string, string>();
  private scrollViewportH: number = 720;
  private lastPrefetchLoadMoreAt: number = 0;
  private lastPoolLoadMoreAt: number = 0;
  private loadMoreAutoCooldownUntil: number = 0;
  private refreshInFlight: boolean = false;
  private hasLoadedOnce: boolean = false;
  private firstRcmdLoaded: boolean = false;
  private pageNum: number = 1;
  private freshIdx: number = 1;
  private loadSeq: number = 0;
  private bloomTimer: number = -1;
  private bloomEndTimer: number = -1;
  private morphTimer: number = -1;
  private refreshFinishTimer: number = -1;
  private resizeAnchorTimer: number = -1;
  private deferredPushTimer: number = -1;
  private viewportFillTimer: number = -1;
  private coldStartExpandTimer: number = -1;
  private coldStartBgTimer: number = -1;
  private lastOpenPushAt: number = 0;
  private scrollContentH: number = 0;
  private autoFillKey: string = '';
  private lastScrollY: number = 0;
  private lastWindowSyncY: number = -1;
  private topBarTracker: TopBarScrollTracker = new TopBarScrollTracker();
  private lastHeroSwipeAt: number = 0;
  private lastHeroLongPressAt: number = 0;
  private pendingMorphScrollY: number = -1;
  private pendingMorphShouldScroll: boolean = false;
  private pendingResizeHasAnchor: boolean = false;
  private pendingResizeAnchorIdx: number = 0;
  private pendingResizeDeltaInside: number = 0;
  private pendingViewportSync: boolean = false;
  private pendingCoverAspectSync: boolean = false;
  private pendingDislikedPrune: boolean = false;
  private lastReportedScrolled: boolean = false;
  private lastScrollActiveFlag: boolean = false;
  private cachedProbeLayout: string = '';
  private cachedProbeFeedW: number = -1;
  private cachedProbeWinW: number = -1;
  private cachedProbeFs: number = -1;
  private cachedProbeBoxStyle: string = '';
  private cachedProbeCoverAspect: string = '';
  private cachedProbeRowStep: number = 195;
  private cachedProbeCardH: number = 184;
  private cachedProbeGapY: number = 11;
  private cachedProbeCols: number = 2;
  private cachedVisItemsRef: VideoCardItem[] | null = null;
  private cachedVisItemsLen: number = -1;
  private cachedVisHeroCount: number = -1;
  private cachedVisSelRev: number = -1;
  private cachedVisStart: number = -1;
  private cachedVisEnd: number = -1;
  private cachedVisFirstId: string = '';
  private cachedVisLastId: string = '';
  private cachedVisSlice: VideoCardItem[] = [];
  private cachedGridItemsRef: VideoCardItem[] | null = null;
  private cachedGridItemsRev: number = -1;
  private cachedGridItemsHeroN: number = -1;
  private cachedGridItems: VideoCardItem[] = [];
  private cachedGridIndexMap: Map<string, number> = new Map<string, number>();
  private heroPickRev: number = 0;
  private heroPickNonce: number = 0;
  private refreshDividerCount: number = 0;
  private pendingScrollFollowItems: VideoCardItem[] = [];
  private pendingScrollPubdateItems: VideoCardItem[] = [];
  private pendingScrollSnapshotCtx: string = '';

  private readonly cbLookupIndex: (id: string) => number = (id: string): number => this.lookupCardIndex(id);
  private readonly cbLookupAppendOrder: (id: string) => number = (id: string): number => this.lookupAppendOrder(id);
  private readonly cbOnOpen: (v: VideoCardItem, gid: string) => void = (v: VideoCardItem, gid: string): void => {
    this.openVideo(v, gid);
  };
  private readonly cbOnWatchLater: (v: VideoCardItem) => void = (v: VideoCardItem): void => {
    this.handleWatchLater(v);
  };
  private readonly cbOnOpenUp: (v: VideoCardItem) => void = (v: VideoCardItem): void => {
    this.handleOpenUp(v);
  };
  private readonly cbOnBlockUp: (v: VideoCardItem) => void = (v: VideoCardItem): void => {
    this.handleBlockUp(v);
  };
  private readonly cbOnNotInterested: (v: VideoCardItem, reason: VideoNotInterestedReason) => void =
    (v: VideoCardItem, reason: VideoNotInterestedReason): void => {
      this.handleNotInterested(v, reason);
    };

  private syncViewportFromUpstream(): void {
    this.pendingViewportSync = false;
    const winChanged: boolean = this.feedWinWidthVp !== this.upstreamWinWidthVp;
    if (winChanged) {
      this.feedWinWidthVp = this.upstreamWinWidthVp;
    }
    if (this.feedWidthVp !== this.upstreamFeedWidthVp) {
      this.feedWidthVp = this.upstreamFeedWidthVp;
    }
    if (winChanged && this.isBangumiStyle() && this.bangumis.length > 0) {
      this.syncBangumiWindow(this.lastScrollY, true);
    }
  }

  private onUpstreamViewportChange(): void {
    if (!this.isActive) {
      this.pendingViewportSync = true;
      return;
    }
    this.syncViewportFromUpstream();
  }

  aboutToAppear(): void {
    this.hiddenRefreshContent = createHiddenRefreshContent(this.getUIContext());
    this.subIdStr = this.initialSubStr;
    this.subIdNum = this.initialSubNum;
    if (this.tabId === 'rcmd') {
      this.hydrateFollowStateIfNeeded();
    }
    this.syncViewportFromUpstream();
    this.bindBridge();
    const wantPendingLoad: boolean = this.bridge.pendingEnsureLoad;
    const wantPendingBloom: boolean = this.bridge.pendingEnsureBloom;
    this.bridge.pendingEnsureLoad = false;
    this.bridge.pendingEnsureBloom = false;
    if (this.isActive) {
      this.ensureLoaded(this.tabId === 'rcmd' || wantPendingBloom);
    } else if (wantPendingLoad) {
      this.ensureLoaded(wantPendingBloom);
    }
  }

  private onActiveChange(): void {
    if (this.isActive) {
      const hadFeedItems: boolean = this.items.length >= 4;
      this.topBarTracker.reset(this.lastScrollY);
      const isSc: boolean = this.lastScrollY > 12;
      this.lastReportedScrolled = isSc;
      setShellTabScrolled('0:' + this.scrollKeyTab(), isSc);
      if (this.pendingViewportSync || this.feedWinWidthVp !== this.upstreamWinWidthVp || this.feedWidthVp !== this.upstreamFeedWidthVp) {
        this.syncViewportFromUpstream();
      }
      if (this.pendingCoverAspectSync) {
        this.pendingCoverAspectSync = false;
        this.cachedProbeLayout = '';
        this.cachedProbeCoverAspect = '';
        if (!this.morphActive && !this.isBangumiStyle()) {
          this.syncViewportWindow(this.lastScrollY, true);
        }
      }
      if (this.pendingDislikedPrune) {
        this.pendingDislikedPrune = false;
        this.pruneExternallyDislikedItems();
      }
      this.ensureLoaded(false);
      if (hadFeedItems && this.tabId === 'rcmd' && this.immersiveCoverOn &&
        this.immersiveCoverInterestRandom && this.lastScrollY <= 24) {
        const beforeSig: string = this.heroKeysSignature();
        this.ensureHeroSelection(true, true);
        if (beforeSig !== this.heroKeysSignature()) {
          this.syncDividerAfterIdx();
          this.syncViewportWindow(this.lastScrollY, true);
        }
      }
    } else {
      if (this.lastScrollActiveFlag) {
        this.lastScrollActiveFlag = false;
        HomeRcmdCache.setScrollActive(false);
      }
      if (!this.refreshing) {
        this.pullRefreshCtrl.reset();
      }
    }
  }

  aboutToDisappear(): void {
    this.saveCurrentToCache();
    this.touchPrewarm.clear();
    this.pullRefreshCtrl.reset();
    disposeHiddenRefreshContent(this.hiddenRefreshContent);
    this.hiddenRefreshContent = undefined;
    if (this.lastScrollActiveFlag) {
      this.lastScrollActiveFlag = false;
      HomeRcmdCache.setScrollActive(false);
    }
    this.pendingScrollFollowItems = [];
    this.pendingScrollPubdateItems = [];
    this.pendingScrollSnapshotCtx = '';
    this.refreshInFlight = false;
    this.lastPoolLoadMoreAt = 0;
    this.clearRefreshFinishTimer();
    this.clearBloomTimers();
    if (this.morphTimer >= 0) {
      clearTimeout(this.morphTimer);
      this.morphTimer = -1;
    }
    if (this.resizeAnchorTimer >= 0) {
      clearTimeout(this.resizeAnchorTimer);
      this.resizeAnchorTimer = -1;
    }
    if (this.deferredPushTimer >= 0) {
      clearTimeout(this.deferredPushTimer);
      this.deferredPushTimer = -1;
    }
    if (this.viewportFillTimer >= 0) {
      clearTimeout(this.viewportFillTimer);
      this.viewportFillTimer = -1;
    }
    this.clearColdStartExpandTimer();
    this.clearColdStartBgTimer();
    this.unbindChoreoHeroListener();
    this.bridge.unbindEnsureLoaded();
  }

  private boundChoreoHeroId: string = '';
  private readonly onChoreoHeroVisChange: (hidden: boolean) => void = (hidden: boolean): void => {
    const nextRevealed: boolean = !hidden;
    if (this.choreoHeroRevealed !== nextRevealed) {
      this.choreoHeroRevealed = nextRevealed;
    }
  };

  private unbindChoreoHeroListener(): void {
    if (this.boundChoreoHeroId !== '') {
      LaunchCoverChoreoCoordinator.unregisterCoverVisListener(this.boundChoreoHeroId, this.onChoreoHeroVisChange);
      this.boundChoreoHeroId = '';
    }
  }

  private clearColdStartExpandTimer(): void {
    if (this.coldStartExpandTimer >= 0) {
      clearTimeout(this.coldStartExpandTimer);
      this.coldStartExpandTimer = -1;
    }
  }

  private clearColdStartBgTimer(): void {
    if (this.coldStartBgTimer >= 0) {
      clearTimeout(this.coldStartBgTimer);
      this.coldStartBgTimer = -1;
    }
  }

  private scheduleColdStartWindowExpand(targetEnd: number): void {
    this.clearColdStartExpandTimer();
    this.coldStartExpandTimer = setTimeout(() => {
      this.coldStartExpandTimer = -1;
      if (!this.isActive || this.morphActive || this.lastScrollY > 24 || this.windowStart > 0) {
        return;
      }
      const gridLen: number = this.gridCountFast();
      const safeTarget: number = Math.min(gridLen, targetEnd);
      if (safeTarget <= 0 || this.windowEnd >= safeTarget) {
        return;
      }
      const stepItems: number = Math.max(2, this.cachedProbeCols * HOME_COLD_START_STEP_ROWS);
      const nextEnd: number = Math.min(safeTarget, this.windowEnd + stepItems);
      if (nextEnd !== this.windowEnd) {
        this.windowEnd = nextEnd;
      }
      if (this.windowEnd < safeTarget) {
        this.scheduleColdStartWindowExpand(safeTarget);
      }
    }, HOME_COLD_START_EXPAND_DELAY_MS);
  }

  private scheduleColdStartBgTasks(
    items: VideoCardItem[],
    cacheCovers: boolean,
    preconnectCdn: boolean,
    scheduleRefill: boolean
  ): void {
    this.clearColdStartBgTimer();
    const seqAtSchedule: number = this.loadSeq;
    const batch: VideoCardItem[] = items.slice();
    this.coldStartBgTimer = setTimeout(() => {
      this.coldStartBgTimer = -1;
      if (this.tabId !== 'rcmd' || seqAtSchedule !== this.loadSeq) {
        return;
      }
      if (cacheCovers && batch.length > 0) {
        HomeRcmdCache.cacheItemsCoversInBackground(batch);
      }
      if (preconnectCdn) {
        LocalMpdServer.shared().preconnectCdn();
      }
      if (scheduleRefill && batch.length > 0) {
        HomeRcmdCache.scheduleRefill(this.recommendRefillPageSize(), batch);
      }
      if (batch.length > 0) {
        this.syncRcmdFollowStatesAsync(batch);
        this.syncRcmdPubdatesAsync(batch);
      }
    }, COLD_START_BG_WARM_DELAY_MS);
  }

  private bindBridge(): void {
    this.bridge.bindEnsureLoaded((triggerBloom: boolean) => {
      if (this.pendingViewportSync || this.feedWinWidthVp !== this.upstreamWinWidthVp || this.feedWidthVp !== this.upstreamFeedWidthVp) {
        this.syncViewportFromUpstream();
      }
      if (this.pendingCoverAspectSync) {
        this.pendingCoverAspectSync = false;
        this.cachedProbeLayout = '';
        this.cachedProbeCoverAspect = '';
        if (!this.morphActive && !this.isBangumiStyle()) {
          this.syncViewportWindow(this.lastScrollY, true);
        }
      }
      this.ensureLoaded(triggerBloom);
    });
    this.bridge.scrollToTop = (andRefresh: boolean) => {
      this.topBarTracker.reset(0);
      setTopBarHidden(false);
      setDockHidden(false);
      setShellTabScrolled('0:' + this.scrollKeyTab(), false);
      this.scroller.scrollTo({
        xOffset: 0,
        yOffset: 0,
        animation: { curve: Motion.unifiedElasticScroll }
      });
      if (andRefresh && !this.refreshInFlight && !this.loading) {
        void this.loadChannel(true, true);
      }
    };
    this.bridge.refresh = (triggerBloom: boolean) => {
      this.hasLoadedOnce = true;
      if (!this.refreshInFlight) {
        void this.loadChannel(true, triggerBloom);
      }
    };
    this.bridge.onAuthRefresh = () => {
      this.handleAuthRefresh();
    };
    this.bridge.isMorphArmed = () => {
      return this.morphArmed;
    };
    this.bridge.armMorphPreFrame = () => {
      this.morphUniform = false;
      this.morphArmed = true;
    };
    this.bridge.disarmMorph = () => {
      this.morphArmed = false;
      this.morphActive = false;
      this.morphUniform = false;
    };
    this.bridge.prepareLayoutMorph = (nextLayout: string) => {
      this.prepareLayoutMorph(nextLayout);
    };
    this.bridge.syncAfterLayoutMorph = () => {
      this.syncAfterLayoutMorph();
    };
    this.bridge.captureWinWidthAnchor = (prevWinW: number, prevFeedW: number, nextWinW: number) => {
      this.captureWinWidthAnchor(prevWinW, prevFeedW, nextWinW);
    };
    this.bridge.restoreWinWidthAnchor = () => {
      this.restoreWinWidthAnchor();
    };
    this.bridge.replayEnterAnim = () => {
      this.triggerWaveReveal();
    };
  }

  private isBangumiStyle(): boolean {
    return isBangumiStyleHomeTab(this.tabId);
  }

  private effectiveBangumiSeasonType(): number {
    if (isPgcFeedTab(this.tabId)) {
      return parsePgcSeasonType(this.tabId);
    }
    return this.subIdNum;
  }

  private isZoneFeed(): boolean {
    return isZoneFeedTab(this.tabId);
  }

  private effectiveRegionTid(): number {
    return parseZoneTabTid(this.tabId);
  }

  private scrollKeyTab(): string {
    return this.scrollKeyTabId !== '' ? this.scrollKeyTabId : this.tabId;
  }

  private hasSubBar(): boolean {
    return this.forceHasSubBar || homeTabHasSubBar(this.tabId);
  }

  private currentCacheKey(): string {
    if (this.tabId === 'hot') {
      return 'hot_' + this.subIdStr;
    }
    if (this.tabId === 'rank') {
      return 'rank_' + String(this.subIdNum);
    }
    if (this.tabId === 'live') {
      return 'live_' + String(this.subIdNum);
    }
    return this.tabId;
  }

  private saveCurrentToCache(): void {
    if (this.isBangumiStyle()) {
      if (this.bangumis.length > 0) {
        this.sharedBangumiCache.set(this.effectiveBangumiSeasonType(), this.bangumis.slice());
      }
    } else if (this.items.length > 0) {
      this.sharedItemsCache.set(this.currentCacheKey(), this.items.slice());
    }
  }

  private loadValidHomeSnapshot(): VideoCardItem[] {
    const raw: VideoCardItem[] = PrefsStore.loadHomeSnapshot(HomeRcmdCache.snapshotContextKey());
    if (raw.length === 0) {
      return [];
    }
    const filtered: VideoCardItem[] = HomeFilterEngine.filterVideosForScope(raw, 'rcmd');
    const watched: Set<string> = PrefsStore.getWatchedKeys(BiliHttp.authIdentityTag());
    return filterOutWatchedFromRcmdList<VideoCardItem>(
      filtered,
      watched,
      (it: VideoCardItem) => BiliFeedApi.canonicalVideoKey(it),
      Math.min(4, filtered.length)
    );
  }

  private ensureLoaded(triggerBloom: boolean): void {
    if (this.hasLoadedOnce) {
      return;
    }
    this.hasLoadedOnce = true;

    if (this.tabId === 'rcmd') {
      const session: VideoCardItem[] = HomeRcmdCache.getSessionItems();
      if (session.length > 0) {
        this.firstRcmdLoaded = true;
        this.pageNum = 2;
        this.refreshDividerCount = HomeRcmdCache.getSessionDividerCount();
        this.setFeedItems(session, false, false, true);
        if (triggerBloom) {
          this.triggerWaveReveal();
        } else {
          this.listEntered = true;
        }
        this.scheduleColdStartBgTasks(session, false, false, true);
        return;
      }

      const autoRefreshOnEnter: boolean = PrefsStore.settings().enterAutoRefresh;
      const snap: VideoCardItem[] = this.loadValidHomeSnapshot();
      if (!autoRefreshOnEnter && snap.length > 0) {
        this.firstRcmdLoaded = true;
        this.pageNum = 2;
        this.refreshDividerCount = 0;
        this.setFeedItems(snap, false, false, true);
        this.listEntered = true;
        HomeRcmdCache.setSessionItems(snap, 0);
        this.markRcmdDisplayed(snap);
        this.scheduleColdStartBgTasks(snap, true, true, true);
        DiagLog.record('CACHE', 'RCMD_COLD_KEEP_SNAP items=' + String(snap.length));
        return;
      }

      const customRows: boolean = this.isCustomRefreshRowsActive();
      const desiredColdRefresh: number = customRows ? this.recommendRefreshCount() : 0;
      const pooled: VideoCardItem[] | null = HomeRcmdCache.consumeNextSet(
        snap.length > 0 ? this.buildDedupKeySet(snap) : undefined,
        0,
        desiredColdRefresh
      );
      if (pooled !== null && pooled.length > 0) {
        const keepOld: boolean = PrefsStore.settings().keepOldRcmdOnRefresh;
        const prevSnap: VideoCardItem[] = keepOld ? snap : [];
        let display: VideoCardItem[] = pooled;
        if (keepOld && prevSnap.length > 0) {
          const mergedRes: MergedRcmdResult = this.mergeKeepOldRcmdWithSplit(pooled, prevSnap);
          display = mergedRes.items;
          this.refreshDividerCount = mergedRes.freshCount;
        } else {
          this.refreshDividerCount = 0;
        }
        this.firstRcmdLoaded = true;
        this.pageNum = 2;
        this.setFeedItems(display, false, false, true);
        this.triggerWaveReveal();
        PrefsStore.saveHomeSnapshot(display, HomeRcmdCache.snapshotContextKey());
        HomeRcmdCache.setSessionItems(display, this.refreshDividerCount);
        this.markRcmdDisplayed(pooled);
        this.scheduleColdStartBgTasks(display, false, true, true);
        return;
      }

      if (snap.length > 0) {
        this.refreshDividerCount = 0;
        this.setFeedItems(snap, false, false, true);
        this.triggerWaveReveal();
        void this.loadChannel(true, false);
        return;
      }
      void this.loadChannel(true, true);
      return;
    }

    if (this.isBangumiStyle()) {
      const cachedBgm: BangumiCardItem[] | undefined = this.sharedBangumiCache.get(this.effectiveBangumiSeasonType());
      if (cachedBgm !== undefined && cachedBgm.length > 0) {
        this.bangumis = cachedBgm.slice();
        this.pageNum = resolveCachedPageNum(cachedBgm.length, 21);
        this.channelHasMore = true;
        this.loadMoreError = '';
        this.loadMoreAutoCooldownUntil = 0;
        this.loading = false;
        this.refreshing = false;
        if (triggerBloom) {
          this.triggerWaveReveal();
        }
        return;
      }
      void this.loadChannel(true, true);
      return;
    }

    const cached: VideoCardItem[] | undefined = this.sharedItemsCache.get(this.currentCacheKey());
    if (cached !== undefined && cached.length > 0) {
      const cachedPageSize: number = this.tabId === 'live' ? (this.subIdNum === -1 ? 29 : 24) : 20;
      this.pageNum = resolveCachedPageNum(cached.length, cachedPageSize);
      this.channelHasMore = true;
      this.loadMoreError = '';
      this.loadMoreAutoCooldownUntil = 0;
      this.setFeedItems(cached.slice(), false);
      if (triggerBloom) {
        this.triggerWaveReveal();
      } else {
        this.listEntered = true;
      }
      this.loading = false;
      this.refreshing = false;
      return;
    }
    void this.loadChannel(true, true);
  }

  private handleAuthRefresh(): void {
    this.rcmdDegradedHint = false;
    this.degradedSessionKeys.clear();
    this.channelHasMore = true;
    this.loadMoreError = '';
    this.loadMoreAutoCooldownUntil = 0;
    this.refreshInFlight = false;
    this.lastPoolLoadMoreAt = 0;
    if (this.tabId === 'live') {
      this.sharedItemsCache.delete('live_-1');
      if (this.subIdNum === -1 && this.hasLoadedOnce) {
        this.setFeedItems([], false);
        void this.loadChannel(true, true);
      }
    } else if (this.tabId === 'rcmd') {
      if (this.hasLoadedOnce) {
        this.firstRcmdLoaded = false;
        this.pageNum = 1;
        this.lastScrollY = 0;
        this.refreshDividerCount = 0;
        this.dividerAfterIdx = 0;
        if (this.isActive) {
          this.setFeedItems([], false);
          void this.loadChannel(true, false);
        } else {
          this.hasLoadedOnce = false;
          this.setFeedItems([], false);
        }
      }
    }
  }

  private isEmbeddedZoneSubStripVisible(): boolean {
    return this.scrollKeyTabId === HOME_TAB_ZONE && (this.tabId === HOME_TAB_HOT || this.tabId === HOME_TAB_RANK);
  }

  private embeddedZoneSubOptions(): HomeSubSpec[] {
    return subSpecsForTab(this.tabId);
  }

  private isEmbeddedSubSelected(opt: HomeSubSpec): boolean {
    return this.tabId === HOME_TAB_HOT ? (this.subIdStr === opt.strId) : (this.subIdNum === opt.numId);
  }

  private switchEmbeddedZoneSub(opt: HomeSubSpec): void {
    if (this.isEmbeddedSubSelected(opt)) {
      return;
    }
    Haptics.tick();
    this.saveCurrentToCache();
    this.loadSeq += 1;
    if (this.tabId === HOME_TAB_HOT) {
      this.subIdStr = opt.strId;
    } else {
      this.subIdNum = opt.numId;
    }
    this.errorMsg = '';
    this.loadMoreError = '';
    this.loadMoreAutoCooldownUntil = 0;
    this.refreshInFlight = false;
    this.lastPoolLoadMoreAt = 0;
    this.channelHasMore = this.supportsLoadMore();
    this.lastScrollY = 0;
    this.topBarTracker.reset(0);
    setTopBarHidden(false);
    setDockHidden(false);
    try {
      this.scroller.scrollEdge(Edge.Top);
    } catch (_e) {
    }
    const cached: VideoCardItem[] | undefined = this.sharedItemsCache.get(this.currentCacheKey());
    if (cached !== undefined && cached.length > 0) {
      this.pageNum = resolveCachedPageNum(cached.length, 20);
      this.setFeedItems(cached.slice(), false);
      this.loading = false;
      this.refreshing = false;
      this.loadingMore = false;
      return;
    }
    this.setFeedItems([], false);
    void this.loadChannel(true, true);
  }

  private heroOffsetVp(): number {
    const heroH: number = this.heroCount() > 0 ? 220 : 0;
    const inlineSubH: number = this.isEmbeddedZoneSubStripVisible() ? 46 : 0;
    return heroH + inlineSubH;
  }

  private pagePadVp(): number {
    return resolvePagePad(this.feedWinWidthVp);
  }

  private homeFeedBox(layoutOverride?: string): HomeFeedCardBoxLayout {
    const mode: string = layoutOverride !== undefined ? layoutOverride : this.layoutMode;
    const basePad: number = this.pagePadVp();
    const listCols: number = mode === 'list' ? HomeLayoutCalc.colsFor('list', this.feedWinWidthVp) : 1;
    return resolveHomeFeedCardBoxLayout(
      this.playerInfoBoxStyle,
      mode,
      this.feedWinWidthVp,
      basePad,
      listCols,
      resolveHomeCoverMarginOverride(this.homeCoverMarginEnabled, this.homeCoverMarginVp)
    );
  }

  private gridOuterPadVp(): number {
    return this.homeFeedBox().outerPadH;
  }

  private gridWrapperBg(): ResourceColor {
    if (this.homeBgMode !== 'off') {
      return Color.Transparent;
    }
    const box: HomeFeedCardBoxLayout = this.homeFeedBox();
    return (box.usesSurfaceBg && !this.themeDark) ? this.pal.surface : Color.Transparent;
  }

  private onInfoBoxStyleChange(): void {
    this.cachedProbeLayout = '';
    const nextFeedW: number = Math.max(240, this.feedWinWidthVp - this.gridOuterPadVp() * 2);
    if (Math.abs(nextFeedW - this.feedWidthVp) > 1) {
      this.feedWidthVp = nextFeedW;
    }
    if (this.isActive && !this.morphActive) {
      this.syncViewportWindow(this.lastScrollY, true);
    }
  }

  private onCoverAspectRatioChange(): void {
    this.cachedProbeLayout = '';
    this.cachedProbeCoverAspect = '';
    if (!this.isActive) {
      this.pendingCoverAspectSync = true;
      return;
    }
    this.pendingCoverAspectSync = false;
    if (!this.morphActive && !this.isBangumiStyle()) {
      this.syncViewportWindow(this.lastScrollY, true);
    }
  }

  private onCoverMarginChange(): void {
    this.onCoverAspectRatioChange();
  }

  private bangumiColsCount(): number {
    return Math.max(1, resolveBangumiColumns(this.feedWinWidthVp));
  }

  private bangumiRowEstHeight(): number {
    const cols: number = this.bangumiColsCount();
    const usableW: number = Math.max(240, this.feedWinWidthVp - this.pagePadVp() * 2);
    const cellW: number = Math.max(72, (usableW - 8 * (cols - 1)) / cols);
    return Math.round(cellW / 0.74 + 5 + 34 * Math.max(1.0, Math.min(1.4, this.effectiveFontScale)) + 12);
  }

  private onBangumiListChange(): void {
    this.syncBangumiWindow(this.lastScrollY, true);
  }

  private syncBangumiWindow(scrollY: number, force: boolean): void {
    if (!this.isBangumiStyle()) {
      return;
    }
    const cols: number = this.bangumiColsCount();
    const totalRows: number = Math.ceil(this.bangumis.length / cols);
    if (totalRows === 0) {
      if (this.bangumiWindow.endIdx !== 0 || this.bangumiWindow.startIdx !== 0) {
        this.bangumiWindow = { startIdx: 0, endIdx: 0, topSpacerVp: 0, bottomSpacerVp: 0 };
      }
      return;
    }
    const rowH: number = this.bangumiRowEstHeight();
    const heights: number[] = new Array<number>(totalRows);
    for (let r = 0; r < totalRows; r++) {
      heights[r] = rowH;
    }
    const vpH: number = this.scrollViewportH > 160 ? this.scrollViewportH : 780;
    const topOff: number = FloatingBarSpec.contentTopPad(this.topInset, this.hasSubBar());
    const relY: number = Math.max(0, scrollY - topOff);
    const next: ViewportWindowSlice = computeVariableViewportWindow(heights, 0, relY, vpH, Math.max(vpH * 1.1, 680), 8);
    if (force || next.startIdx !== this.bangumiWindow.startIdx || next.endIdx !== this.bangumiWindow.endIdx ||
      Math.abs(next.topSpacerVp - this.bangumiWindow.topSpacerVp) >= 2 ||
      Math.abs(next.bottomSpacerVp - this.bangumiWindow.bottomSpacerVp) >= 2) {
      this.bangumiWindow = next;
    }
  }

  private visibleBangumiIndices(): number[] {
    const total: number = this.bangumis.length;
    if (total === 0) {
      return [];
    }
    const cols: number = this.bangumiColsCount();
    const startItem: number = Math.max(0, this.bangumiWindow.startIdx * cols);
    const endItem: number = Math.min(total, this.bangumiWindow.endIdx * cols);
    const out: number[] = [];
    for (let i = startItem; i < endItem; i++) {
      out.push(i);
    }
    return out;
  }

  private captureWinWidthAnchor(prevWinW: number, prevFeedW: number, nextWinW: number): void {
    this.pendingResizeHasAnchor = false;
    if (this.isBangumiStyle()) {
      return;
    }
    const gridCount: number = this.gridItems().length;
    const scrollY: number = this.scroller.currentOffset().yOffset;
    const heroOff: number = this.heroOffsetVp();
    const widthChanged: boolean = Math.abs(nextWinW - prevWinW) > 20;
    if (widthChanged && scrollY > heroOff + 24 && gridCount > 1) {
      const gridVisibleY: number = Math.max(0, scrollY - heroOff - 10);
      this.pendingResizeAnchorIdx = HomeLayoutCalc.anchorIndexAt(
        gridVisibleY,
        gridCount,
        this.layoutMode,
        prevFeedW,
        prevWinW,
        this.effectiveFontScale,
        this.dividerAfterIdx,
        this.playerInfoBoxStyle,
        this.homeCoverAspectRatio
      );
      const oldRect: CardRect = HomeLayoutCalc.rectOf(
        this.pendingResizeAnchorIdx,
        this.layoutMode,
        prevFeedW,
        prevWinW,
        this.effectiveFontScale,
        this.dividerAfterIdx,
        this.playerInfoBoxStyle,
        this.homeCoverAspectRatio
      );
      this.pendingResizeDeltaInside = gridVisibleY - oldRect.y;
      this.pendingResizeHasAnchor = true;
    }
  }

  private restoreWinWidthAnchor(): void {
    if (!this.pendingResizeHasAnchor || this.isBangumiStyle()) {
      return;
    }
    const anchorIdx: number = this.pendingResizeAnchorIdx;
    const deltaInsideCard: number = this.pendingResizeDeltaInside;
    this.pendingResizeHasAnchor = false;

    const syncAnchor = (): void => {
      const curCount: number = this.gridItems().length;
      if (curCount <= anchorIdx) {
        return;
      }
      const curHeroOff: number = this.heroOffsetVp();
      const newRect: CardRect = HomeLayoutCalc.rectOf(
        anchorIdx,
        this.layoutMode,
        this.feedWidthVp,
        this.feedWinWidthVp,
        this.effectiveFontScale,
        this.dividerAfterIdx,
        this.playerInfoBoxStyle,
        this.homeCoverAspectRatio
      );
      const targetY: number = Math.max(0, newRect.y + deltaInsideCard + curHeroOff + 10);
      this.syncViewportWindow(targetY, true, this.layoutMode);
      this.topBarTracker.suppress(520);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: false });
    };
    syncAnchor();
    if (this.resizeAnchorTimer >= 0) {
      clearTimeout(this.resizeAnchorTimer);
    }
    this.resizeAnchorTimer = setTimeout(() => {
      this.resizeAnchorTimer = -1;
      syncAnchor();
    }, 48);
  }

  private ensureProbeMetrics(layout: string): void {
    const feedWKey: number = Math.round(this.feedWidthVp);
    const winWKey: number = Math.round(this.feedWinWidthVp);
    const fsKey: number = Math.round(this.effectiveFontScale * 100);
    if (
      this.cachedProbeLayout === layout &&
      this.cachedProbeFeedW === feedWKey &&
      this.cachedProbeWinW === winWKey &&
      this.cachedProbeFs === fsKey &&
      this.cachedProbeBoxStyle === this.playerInfoBoxStyle &&
      this.cachedProbeCoverAspect === this.homeCoverAspectRatio
    ) {
      return;
    }
    const probe: CardRect = HomeLayoutCalc.rectOf(
      0,
      layout,
      this.feedWidthVp,
      this.feedWinWidthVp,
      this.effectiveFontScale,
      0,
      this.playerInfoBoxStyle,
      this.homeCoverAspectRatio
    );
    this.cachedProbeLayout = layout;
    this.cachedProbeFeedW = feedWKey;
    this.cachedProbeWinW = winWKey;
    this.cachedProbeFs = fsKey;
    this.cachedProbeBoxStyle = this.playerInfoBoxStyle;
    this.cachedProbeCoverAspect = this.homeCoverAspectRatio;
    this.cachedProbeRowStep = Math.max(60, probe.h + probe.gapY);
    this.cachedProbeCardH = Math.max(40, probe.h);
    this.cachedProbeGapY = Math.max(0, probe.gapY);
    this.cachedProbeCols = Math.max(1, probe.cols);
  }

  private gridCountFast(): number {
    return this.gridItems().length;
  }

  private computeWindowBounds(scrollY: number, layout: string, gridLen: number): number[] {
    return this.computeWindowBoundsFor(scrollY, layout, gridLen, this.dividerAfterIdx);
  }

  private computeWindowBoundsFor(
    scrollY: number,
    layout: string,
    gridLen: number,
    dividerAfter: number
  ): number[] {
    if (gridLen <= 0) {
      return [0, 24];
    }
    this.ensureProbeMetrics(layout);
    const vpH: number = this.scrollViewportH > 160 ? this.scrollViewportH : 780;
    const gridTopOff: number = FloatingBarSpec.contentTopPad(this.topInset, this.hasSubBar()) + this.heroOffsetVp();
    const relY: number = Math.max(0, scrollY - gridTopOff);
    let overscanTop: number = 0;
    let overscanBottom: number = 0;
    if (this.freeWindowMode || this.cachedProbeCols >= 4) {
      const feedOverscan: HomeFeedOverscanSpec = resolveHomeFeedOverscanVp(vpH, this.cachedProbeCols, this.freeWindowMode);
      overscanTop = feedOverscan.topVp;
      overscanBottom = feedOverscan.bottomVp;
    } else {
      const windowOverscan = resolveHomeWindowOverscanVp(vpH);
      overscanTop = windowOverscan.topVp;
      overscanBottom = windowOverscan.bottomVp;
    }
    return computeWindowBoundsWithDivider(
      relY,
      vpH,
      overscanTop,
      overscanBottom,
      gridLen,
      this.cachedProbeCols,
      this.cachedProbeCardH,
      this.cachedProbeGapY,
      dividerAfter
    );
  }

  private onFreeWindowModeChange(): void {
    this.syncViewportWindow(this.lastScrollY, true);
  }

  /** 分块渐进可视窗裁剪：滑动期每次按 1 行（2~3 张卡片）小步长配合 @Reusable 池就地复用，彻底消除整批建树/销毁引发的瞬时掉帧 */
  private syncViewportWindow(scrollY: number, force: boolean, layoutOverride?: string): void {
    this.lastWindowSyncY = scrollY;
    if (scrollY > 24 || force) {
      this.clearColdStartExpandTimer();
    }
    if (this.isBangumiStyle()) {
      this.syncBangumiWindow(scrollY, force);
      return;
    }
    const gridLen: number = this.gridCountFast();
    if (gridLen === 0) {
      if (this.windowStart !== 0 || this.windowEnd !== 24) {
        this.windowStart = 0;
        this.windowEnd = 24;
      }
      return;
    }
    const layout: string = layoutOverride !== undefined ? layoutOverride : this.layoutMode;
    this.ensureProbeMetrics(layout);
    const rowStep: number = this.cachedProbeRowStep;
    const cols: number = this.cachedProbeCols;
    const vpH: number = this.scrollViewportH > 160 ? this.scrollViewportH : 780;
    const gridTopOff: number = FloatingBarSpec.contentTopPad(this.topInset, this.hasSubBar()) + this.heroOffsetVp();
    const relY: number = Math.max(0, scrollY - gridTopOff);

    if (!force) {
      const bounds: number[] = this.computeWindowBounds(scrollY, layout, gridLen);
      const stepRes = stepHomeViewportWindow({
        relY: relY,
        viewportH: vpH,
        rowStep: rowStep,
        cols: cols,
        gridLen: gridLen,
        curStart: this.windowStart,
        curEnd: this.windowEnd,
        targetStart: bounds[0],
        targetEnd: bounds[1],
        dividerAfterIdx: this.dividerAfterIdx,
        dividerHeightVp: HOME_REFRESH_DIVIDER_HEIGHT_VP,
        gapY: this.cachedProbeGapY
      });
      if (stepRes.changed) {
        if (this.windowStart !== stepRes.start) {
          this.windowStart = stepRes.start;
        }
        if (this.windowEnd !== stepRes.end) {
          this.windowEnd = stepRes.end;
        }
      }
      return;
    }

    const bounds: number[] = this.computeWindowBounds(scrollY, layout, gridLen);
    if (this.windowStart !== bounds[0]) {
      this.windowStart = bounds[0];
    }
    if (this.windowEnd !== bounds[1]) {
      this.windowEnd = bounds[1];
    }
  }

  private prepareLayoutMorph(nextLayout: string): void {
    this.pendingMorphShouldScroll = false;
    this.pendingMorphScrollY = -1;
    if (this.isBangumiStyle()) {
      return;
    }
    const oldLayout: string = this.layoutMode;
    const scrollY: number = this.scroller.currentOffset().yOffset;
    const gridCount: number = this.gridItems().length;
    const heroOff: number = this.heroOffsetVp();
    const gridVisibleY: number = Math.max(0, scrollY - heroOff - 10);
    const anchorIdx: number = HomeLayoutCalc.anchorIndexAt(
      gridVisibleY,
      gridCount,
      oldLayout,
      this.feedWidthVp,
      this.feedWinWidthVp,
      this.effectiveFontScale,
      this.dividerAfterIdx,
      this.playerInfoBoxStyle,
      this.homeCoverAspectRatio
    );
    let targetScrollY: number = 0;
    if (scrollY > heroOff + 24 && gridCount > 0) {
      const oldRect: CardRect = HomeLayoutCalc.rectOf(
        anchorIdx,
        oldLayout,
        this.feedWidthVp,
        this.feedWinWidthVp,
        this.effectiveFontScale,
        this.dividerAfterIdx,
        this.playerInfoBoxStyle,
        this.homeCoverAspectRatio
      );
      const nextPad: number = this.homeFeedBox(nextLayout).outerPadH;
      const nextFeedW: number = Math.max(240, this.feedWinWidthVp - nextPad * 2);
      const newRect: CardRect = HomeLayoutCalc.rectOf(
        anchorIdx,
        nextLayout,
        nextFeedW,
        this.feedWinWidthVp,
        this.effectiveFontScale,
        this.dividerAfterIdx,
        this.playerInfoBoxStyle,
        this.homeCoverAspectRatio
      );
      const deltaInsideCard: number = gridVisibleY - oldRect.y;
      targetScrollY = Math.max(0, newRect.y + deltaInsideCard + heroOff + 10);
    }

    // 切列变形前取旧/新两套可视窗并集，保证起止同屏卡片均保持常驻完成一镜到底飞行
    this.clearColdStartExpandTimer();
    const oldWin: number[] = this.computeWindowBounds(scrollY, oldLayout, gridCount);
    const newWin: number[] = this.computeWindowBounds(targetScrollY, nextLayout, gridCount);
    this.windowStart = Math.min(oldWin[0], newWin[0]);
    this.windowEnd = Math.max(oldWin[1], newWin[1]);

    this.morphAnchorIdx = anchorIdx;
    this.morphUniform = false;
    this.morphArmed = true;
    this.armMorphWindow();
    if (scrollY > 24 || targetScrollY > 0) {
      this.pendingMorphScrollY = targetScrollY;
      this.pendingMorphShouldScroll = true;
    }
  }

  private syncAfterLayoutMorph(): void {
    if (!this.pendingMorphShouldScroll || this.pendingMorphScrollY < 0) {
      return;
    }
    const targetY: number = this.pendingMorphScrollY;
    this.pendingMorphShouldScroll = false;
    this.pendingMorphScrollY = -1;
    this.topBarTracker.suppress(520);
    this.scroller.scrollTo({
      xOffset: 0,
      yOffset: targetY,
      animation: { curve: Motion.layoutMorphScroll }
    });
  }

  private videoEntityKey(it: VideoCardItem): string {
    if (it.isLive && it.roomId > 0) {
      return 'live_' + String(it.roomId);
    }
    if (it.bvid !== '') {
      return 'bv_' + it.bvid;
    }
    if (it.aid > 0) {
      return 'aid_' + String(it.aid);
    }
    return '';
  }

  /** 若刷新后的列表中包含当前已在屏的同一视频/直播间，沿用其原 ForEach key 以免卡片销毁重建引发封面闪烁 */
  private stabilizeFeedIds(next: VideoCardItem[]): VideoCardItem[] {
    if (this.items.length === 0 || next.length === 0) {
      return next;
    }
    const existingByEntity: Map<string, string> = new Map<string, string>();
    for (let i = 0; i < this.items.length; i++) {
      const ek: string = this.videoEntityKey(this.items[i]);
      if (ek !== '' && !existingByEntity.has(ek)) {
        existingByEntity.set(ek, this.items[i].id);
      }
    }
    const usedIds: Set<string> = new Set<string>();
    const out: VideoCardItem[] = [];
    for (let i = 0; i < next.length; i++) {
      const it: VideoCardItem = next[i];
      const ek: string = this.videoEntityKey(it);
      const prevId: string | undefined = ek !== '' ? existingByEntity.get(ek) : undefined;
      if (prevId !== undefined && !usedIds.has(prevId)) {
        usedIds.add(prevId);
        if (it.id !== prevId) {
          it.id = prevId;
        }
        out.push(it);
      } else {
        let finalId: string = it.id;
        if (usedIds.has(finalId)) {
          finalId = finalId + '_' + String(i);
          it.id = finalId;
        }
        usedIds.add(finalId);
        out.push(it);
      }
    }
    return out;
  }

  private syncDividerAfterIdx(): void {
    let next: number = 0;
    if (this.tabId === 'rcmd') {
      if (this.immersiveCoverOn && this.immersiveCoverInterestRandom) {
        const heroN: number = this.heroCount();
        let heroTop: number = 0;
        if (heroN > 0 && this.refreshDividerCount > 0) {
          const heroKeys: Set<string> = new Set<string>();
          const heroes: VideoCardItem[] = this.selectedHeroItems();
          for (let i = 0; i < heroes.length; i++) {
            heroKeys.add(this.heroItemKey(heroes[i]));
          }
          const limit: number = Math.min(this.refreshDividerCount, this.items.length);
          for (let i = 0; i < limit; i++) {
            if (heroKeys.has(this.heroItemKey(this.items[i]))) {
              heroTop += 1;
            }
          }
        }
        next = resolveHeroSelectedDividerIndex(
          this.homeRefreshDivider,
          this.refreshDividerCount,
          heroTop,
          heroN,
          this.items.length
        );
      } else {
        next = resolveEffectiveDividerIndex(
          this.homeRefreshDivider,
          this.refreshDividerCount,
          this.heroCount(),
          this.items.length
        );
      }
    }
    if (this.dividerAfterIdx !== next) {
      this.dividerAfterIdx = next;
    }
  }

  private onRefreshDividerSettingChange(): void {
    if (this.tabId === 'rcmd') {
      this.syncDividerAfterIdx();
      this.indexMapRev += 1;
      this.syncViewportWindow(this.lastScrollY, true);
    }
  }

  private hydrateFollowStateIfNeeded(): void {
    const authTag: string = BiliHttp.authIdentityTag();
    if (authTag !== '' && authTag !== 'guest' && !FollowedUpLabel.isHydratedFor(authTag)) {
      FollowedUpLabel.hydrateFromStoredMids(authTag, PrefsStore.loadFollowedMids(authTag));
    }
  }

  private syncRcmdFollowStatesAsync(items: VideoCardItem[]): void {
    if (this.tabId !== 'rcmd' || items.length === 0 || this.guestRcmdMode || !BiliHttp.hasLoginCookie()) {
      return;
    }
    this.hydrateFollowStateIfNeeded();
    const authTag: string = BiliHttp.authIdentityTag();
    const needMids: number[] = FollowedUpLabel.collectUnverifiedMids(authTag, items);
    if (needMids.length > 0) {
      void BiliUpSpaceApi.syncBatchFollowStates(needMids);
    }
  }

  /**
   * 异步自愈历史快照 / 预缓存池 / 慢网超时留存的 pubdate=0 App 推荐卡片：
   * - 命中内存缓存时同步回填，零网络请求；
   * - 存在缺失项时发起一次批量补全，并在返回后将补齐后的发布时间回写至会话与冷启动快照。
   */
  private flushPendingScrollMetaSync(): void {
    if (this.tabId !== 'rcmd') {
      this.pendingScrollFollowItems = [];
      this.pendingScrollPubdateItems = [];
      this.pendingScrollSnapshotCtx = '';
      return;
    }
    if (this.pendingScrollFollowItems.length > 0) {
      const followBatch: VideoCardItem[] = this.pendingScrollFollowItems.slice();
      this.pendingScrollFollowItems = [];
      this.syncRcmdFollowStatesAsync(followBatch);
    }
    if (this.pendingScrollPubdateItems.length > 0) {
      const pubBatch: VideoCardItem[] = this.pendingScrollPubdateItems.slice();
      this.pendingScrollPubdateItems = [];
      this.syncRcmdPubdatesAsync(pubBatch);
    }
    if (this.pendingScrollSnapshotCtx !== '' && this.items.length > 0) {
      const ctx: string = this.pendingScrollSnapshotCtx;
      this.pendingScrollSnapshotCtx = '';
      if (HomeRcmdCache.snapshotContextKey() === ctx) {
        const session: VideoCardItem[] = HomeRcmdCache.getSessionItems();
        if (session.length > 0 && session[0].id === this.items[0].id) {
          PrefsStore.saveHomeSnapshot(this.items, ctx);
          HomeRcmdCache.setSessionItems(this.items, this.refreshDividerCount);
        }
      }
    }
  }

  private syncRcmdPubdatesAsync(items: VideoCardItem[]): void {
    if (this.tabId !== 'rcmd' || items.length === 0) {
      return;
    }
    VideoPubdateCache.applyCachedPubdates(items);
    const missingAids: number[] = VideoPubdateCache.collectMissingAids(items, 60);
    if (missingAids.length === 0) {
      return;
    }
    const seqAtStart: number = this.loadSeq;
    const ctxAtStart: string = HomeRcmdCache.snapshotContextKey();
    void BiliFeedApi.syncBatchVideoPubdates(items).then((updated: boolean) => {
      if (!updated || this.tabId !== 'rcmd' || seqAtStart !== this.loadSeq ||
        this.items.length === 0 || HomeRcmdCache.snapshotContextKey() !== ctxAtStart) {
        return;
      }
      VideoPubdateCache.applyCachedPubdates(this.items);
      // 滑动或转场在途时延后落盘，避免主线程同步 JSON.stringify 引发掉帧
      if (this.lastScrollActiveFlag || HomeRcmdCache.isUserScrolling() || Motion.isTransitionPriorityActive()) {
        this.pendingScrollSnapshotCtx = ctxAtStart;
        return;
      }
      const session: VideoCardItem[] = HomeRcmdCache.getSessionItems();
      if (session.length > 0 && session[0].id === this.items[0].id) {
        PrefsStore.saveHomeSnapshot(this.items, ctxAtStart);
        HomeRcmdCache.setSessionItems(this.items, this.refreshDividerCount);
      }
    }).catch(() => {});
  }

  private heroTopLeftPlan(hero: VideoCardItem): TopLeftBadgePlan {
    const _fRev: number = this.followUpRev;
    const _cRev: number = this.chargeVideoRev;
    if (_fRev < -1 || _cRev < -1) {
      return {
        showCharge: false,
        chargeCompact: false,
        showFollow: false,
        followCompact: false,
        secondaryBadgeText: ''
      };
    }
    return FollowedUpLabel.resolveTopLeftBadges(hero, {
      authTag: BiliHttp.authIdentityTag(),
      guestRcmdMode: this.guestRcmdMode,
      showRcmdReason: this.showRcmdReason,
      enableFollowBadge: this.tabId === 'rcmd',
      isChargeCard: ChargeContentLabel.isCardChargeOnly(hero),
      isChargeBadgeText: ChargeContentLabel.isChargeBadgeText(hero.badgeText),
      compactGrid: false,
      isCompactCover: false,
      coverWidthVp: this.feedWidthVp
    });
  }

  private heroCoverPubTimePlan(hero: VideoCardItem): CoverPubTimePlan {
    const _pRev: number = this.videoPubdateRev;
    const resolvedPubdate: number = _pRev >= -1 ? VideoPubdateCache.resolve(hero.pubdate, hero.aid) : hero.pubdate;
    return resolveCoverPubTimePlan({
      enabled: this.showCoverPubTime,
      pubdate: resolvedPubdate,
      isLive: hero.isLive,
      allowCoverPubTime: true,
      coverWidthVp: this.feedWidthVp,
      compactGrid: false,
      isCompactCover: false
    });
  }

  private setFeedItems(
    next: VideoCardItem[],
    animateReorder: boolean,
    forceTopWindow: boolean = false,
    progressiveInitial: boolean = false
  ): void {
    this.clearColdStartExpandTimer();
    const stabilized: VideoCardItem[] = this.stabilizeFeedIds(next);
    this.indexMap.clear();
    for (let i = 0; i < stabilized.length; i++) {
      this.indexMap.set(stabilized[i].id, i);
    }
    if (animateReorder) {
      if (forceTopWindow) {
        this.morphAnchorIdx = 0;
      }
      this.morphUniform = true;
      this.morphArmed = true;
      this.armMorphWindow();
    } else {
      if (this.morphTimer >= 0) {
        clearTimeout(this.morphTimer);
        this.morphTimer = -1;
      }
      this.morphArmed = false;
      this.morphActive = false;
      this.morphUniform = false;
    }
    this.pendingScrollFollowItems = [];
    this.pendingScrollPubdateItems = [];
    this.pendingScrollSnapshotCtx = '';
    const prevFirstKey: string = this.items.length > 0 ? this.heroItemKey(this.items[0]) : '';
    const nextFirstKey: string = stabilized.length > 0 ? this.heroItemKey(stabilized[0]) : '';
    const feedHeadChanged: boolean = prevFirstKey !== '' && nextFirstKey !== '' && prevFirstKey !== nextFirstKey;
    this.items = stabilized;
    this.ensureHeroSelection(feedHeadChanged, true);
    this.syncDividerAfterIdx();
    if (this.tabId === 'rcmd' && progressiveInitial && LaunchCoverChoreoCoordinator.isAwaitingColdStartFeed()) {
      LaunchCoverChoreoCoordinator.bindColdStartFeed(stabilized, this.immersiveCoverOn, this.dividerAfterIdx);
      this.unbindChoreoHeroListener();
      const heroFirst: VideoCardItem | undefined = this.heroItems().length > 0 ? this.heroItems()[0] : undefined;
      const choreoHeroId: string = heroFirst !== undefined ? heroFirst.id : stabilized[0].id;
      if (this.heroCount() > 0 && stabilized.length > 0 &&
        LaunchCoverChoreoCoordinator.registerCoverVisListener(choreoHeroId, this.onChoreoHeroVisChange)) {
        this.boundChoreoHeroId = choreoHeroId;
        this.choreoHeroRevealed = false;
      } else {
        this.choreoHeroRevealed = true;
      }
    }
    this.indexMapRev += 1;
    const gridLen: number = this.gridCountFast();
    if (progressiveInitial && !animateReorder && !this.isBangumiStyle() && gridLen > 0) {
      this.ensureProbeMetrics(this.layoutMode);
      const vpH: number = this.scrollViewportH > 160 ? this.scrollViewportH : 780;
      const fullBounds: number[] = this.computeWindowBounds(0, this.layoutMode, gridLen);
      const initialEnd: number = resolveInitialColdStartWindowEnd(
        this.layoutMode,
        this.cachedProbeCols,
        vpH,
        this.cachedProbeRowStep,
        gridLen
      );
      const clampedEnd: number = Math.min(fullBounds[1], initialEnd);
      this.windowStart = 0;
      this.windowEnd = clampedEnd;
      if (clampedEnd < fullBounds[1]) {
        this.scheduleColdStartWindowExpand(fullBounds[1]);
      }
    } else {
      this.syncViewportWindow((animateReorder && !forceTopWindow) ? this.lastScrollY : 0, true);
    }
    if (this.tabId === 'rcmd' && !progressiveInitial) {
      this.syncRcmdFollowStatesAsync(stabilized);
      this.syncRcmdPubdatesAsync(stabilized);
    }
  }

  /** 上滑加载更多专用增量追加：仅注册新卡索引，零触发既有卡片重排、零改 morphArmed / indexMapRev */
  private appendFeedItems(added: VideoCardItem[], animateAppend: boolean): void {
    if (added.length === 0) {
      return;
    }
    const prevLen: number = this.items.length;
    const usedIds: Set<string> = new Set<string>();
    this.indexMap.forEach((_idx: number, id: string) => {
      usedIds.add(id);
    });
    const merged: VideoCardItem[] = this.items.slice();
    const normalizedAdded: VideoCardItem[] = [];
    for (let i = 0; i < added.length; i++) {
      const it: VideoCardItem = added[i];
      let finalId: string = it.id;
      if (usedIds.has(finalId)) {
        finalId = finalId + '_a' + String(prevLen + i);
        it.id = finalId;
      }
      usedIds.add(finalId);
      this.indexMap.set(finalId, merged.length);
      merged.push(it);
      normalizedAdded.push(it);
    }
    const scrollingNow: boolean = this.lastScrollActiveFlag || HomeRcmdCache.isUserScrolling();
    if (animateAppend && !scrollingNow) {
      this.markAppendedCards(normalizedAdded);
    } else {
      this.appendOrderMap.clear();
    }
    this.items = merged;
    this.ensureHeroSelection(false, true);
    this.syncDividerAfterIdx();
    this.syncViewportWindow(this.lastScrollY, false);
    if (this.tabId === 'rcmd') {
      VideoPubdateCache.applyCachedPubdates(normalizedAdded);
      if (scrollingNow) {
        for (let i = 0; i < normalizedAdded.length; i++) {
          this.pendingScrollFollowItems.push(normalizedAdded[i]);
          this.pendingScrollPubdateItems.push(normalizedAdded[i]);
        }
      } else {
        this.syncRcmdFollowStatesAsync(normalizedAdded);
        this.syncRcmdPubdatesAsync(normalizedAdded);
      }
    }
  }

  private onImmersiveCoverChange(): void {
    if (this.tabId === 'rcmd') {
      this.ensureHeroSelection(true, false);
      this.syncDividerAfterIdx();
      this.indexMapRev += 1;
      this.syncViewportWindow(this.lastScrollY, true);
    }
  }

  private onImmersiveCoverInterestRandomChange(): void {
    if (this.tabId === 'rcmd') {
      this.ensureHeroSelection(true, false);
      this.syncDividerAfterIdx();
      this.indexMapRev += 1;
      this.syncViewportWindow(this.lastScrollY, true);
    }
  }

  private onAppForegroundResumeForHero(): void {
    if (this.tabId !== 'rcmd' || !this.isActive || !this.immersiveCoverOn ||
      !this.immersiveCoverInterestRandom || this.lastScrollY > 24 || this.items.length < 4) {
      return;
    }
    const before: string = this.heroKeysSignature();
    this.ensureHeroSelection(true, true);
    if (before !== this.heroKeysSignature()) {
      this.syncDividerAfterIdx();
      if (!this.morphActive) {
        this.syncViewportWindow(this.lastScrollY, true);
      }
    }
  }

  private heroItemKey(item: VideoCardItem): string {
    const key: string = BiliFeedApi.canonicalVideoKey(item);
    return key !== '' ? key : item.id;
  }

  private heroKeysSignature(): string {
    return this.heroSelectedKeys.join('|');
  }

  private heroSelectionStillPresent(keys: string[]): boolean {
    if (keys.length === 0) {
      return false;
    }
    const present: Set<string> = new Set<string>();
    for (let i = 0; i < this.items.length; i++) {
      present.add(this.heroItemKey(this.items[i]));
    }
    for (let i = 0; i < keys.length; i++) {
      if (!present.has(keys[i])) {
        return false;
      }
    }
    return true;
  }

  private invalidateHeroDerivedCache(): void {
    this.cachedGridItemsRef = null;
    this.cachedGridItemsRev = -1;
    this.cachedGridItemsHeroN = -1;
    this.cachedVisItemsRef = null;
    this.cachedVisSelRev = -1;
  }

  private ensureHeroSelection(forceReshuffle: boolean, avoidCurrent: boolean = false): void {
    const n: number = this.heroCount();
    if (n <= 0 || !this.immersiveCoverInterestRandom) {
      if (this.heroSelectedKeys.length > 0) {
        this.heroSelectedKeys = [];
        this.heroPickRev += 1;
        this.invalidateHeroDerivedCache();
        this.indexMapRev += 1;
      }
      return;
    }
    if (!forceReshuffle && this.heroSelectedKeys.length === n &&
      this.heroSelectionStillPresent(this.heroSelectedKeys)) {
      return;
    }
    const candidates: HeroCarouselCandidate[] = [];
    const poolSize: number = Math.min(this.items.length, HERO_RANDOM_POOL_LIMIT);
    for (let i = 0; i < poolSize; i++) {
      const it: VideoCardItem = this.items[i];
      candidates.push({
        key: this.heroItemKey(it),
        isFollowed: it.isFollowed === true,
        progressSec: Number.isFinite(it.progressSec) ? it.progressSec : 0
      });
    }
    if (candidates.length === 0) {
      return;
    }
    this.heroPickNonce += 1;
    const seedBase: number = Math.floor(Date.now() % 2147483647);
    const seed: number = (seedBase + this.heroPickNonce * 7919) % 2147483647;
    const indices: number[] = pickHeroInterestRandomIndices(
      candidates,
      n,
      seed,
      avoidCurrent ? this.heroSelectedKeys.slice() : []
    );
    const nextKeys: string[] = [];
    for (let i = 0; i < indices.length; i++) {
      const idx: number = indices[i];
      if (idx >= 0 && idx < candidates.length) {
        nextKeys.push(candidates[idx].key);
      }
    }
    let changed: boolean = nextKeys.length !== this.heroSelectedKeys.length;
    if (!changed) {
      for (let i = 0; i < nextKeys.length; i++) {
        if (nextKeys[i] !== this.heroSelectedKeys[i]) {
          changed = true;
          break;
        }
      }
    }
    if (!changed) {
      return;
    }
    this.heroSelectedKeys = nextKeys;
    this.heroPickRev += 1;
    this.invalidateHeroDerivedCache();
    this.indexMapRev += 1;
  }

  private heroCount(): number {
    return resolveHeroCarouselCount(this.tabId === 'rcmd', this.immersiveCoverOn, this.items.length);
  }

  private selectedHeroItems(): VideoCardItem[] {
    const n: number = this.heroCount();
    if (n <= 0) {
      return [];
    }
    if (!this.immersiveCoverInterestRandom) {
      return this.items.slice(0, n);
    }
    if (this.heroSelectedKeys.length === n) {
      const byKey: Map<string, VideoCardItem> = new Map<string, VideoCardItem>();
      for (let i = 0; i < this.items.length; i++) {
        const k: string = this.heroItemKey(this.items[i]);
        if (!byKey.has(k)) {
          byKey.set(k, this.items[i]);
        }
      }
      const picked: VideoCardItem[] = [];
      for (let i = 0; i < this.heroSelectedKeys.length; i++) {
        const hit: VideoCardItem | undefined = byKey.get(this.heroSelectedKeys[i]);
        if (hit !== undefined) {
          picked.push(hit);
        }
      }
      if (picked.length === n) {
        return picked;
      }
    }
    return this.items.slice(0, n);
  }

  private heroItems(): VideoCardItem[] {
    return this.selectedHeroItems();
  }

  private gridItems(): VideoCardItem[] {
    const heroN: number = this.heroCount();
    if (this.cachedGridItemsRef === this.items &&
      this.cachedGridItemsRev === this.heroPickRev &&
      this.cachedGridItemsHeroN === heroN) {
      return this.cachedGridItems;
    }
    let next: VideoCardItem[] = [];
    if (!this.immersiveCoverInterestRandom) {
      next = heroN > 0 ? this.items.slice(heroN) : this.items.slice();
    } else {
      const heroKeys: Set<string> = new Set<string>();
      const heroes: VideoCardItem[] = this.selectedHeroItems();
      for (let i = 0; i < heroes.length; i++) {
        heroKeys.add(this.heroItemKey(heroes[i]));
      }
      if (heroKeys.size === 0) {
        next = this.items.slice();
      } else {
        for (let i = 0; i < this.items.length; i++) {
          const it: VideoCardItem = this.items[i];
          if (!heroKeys.has(this.heroItemKey(it))) {
            next.push(it);
          }
        }
      }
    }
    const indexMap: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < next.length; i++) {
      indexMap.set(next[i].id, i);
    }
    this.cachedGridItemsRef = this.items;
    this.cachedGridItemsRev = this.heroPickRev;
    this.cachedGridItemsHeroN = heroN;
    this.cachedGridItems = next;
    this.cachedGridIndexMap = indexMap;
    return next;
  }

  private visibleGridItems(): VideoCardItem[] {
    const grid: VideoCardItem[] = this.gridItems();
    const heroN: number = this.heroCount();
    const totalLen: number = grid.length;
    if (totalLen === 0) {
      return [];
    }
    const s: number = this.windowStart < 0 ? 0 : (this.windowStart >= totalLen ? Math.max(0, totalLen - 1) : this.windowStart);
    const e: number = this.windowEnd <= s ? Math.min(totalLen, s + 24) : Math.min(totalLen, this.windowEnd);
    const firstId: string = s < totalLen ? grid[s].id : '';
    const lastId: string = e > s && (e - 1) < totalLen ? grid[e - 1].id : '';
    if (
      this.cachedVisItemsRef === this.items &&
      this.cachedVisItemsLen === totalLen &&
      this.cachedVisHeroCount === heroN &&
      this.cachedVisSelRev === this.heroPickRev &&
      this.cachedVisStart === s &&
      this.cachedVisEnd === e &&
      this.cachedVisFirstId === firstId &&
      this.cachedVisLastId === lastId
    ) {
      return this.cachedVisSlice;
    }
    const nextSlice: VideoCardItem[] = grid.slice(s, e);
    this.cachedVisItemsRef = this.items;
    this.cachedVisItemsLen = totalLen;
    this.cachedVisHeroCount = heroN;
    this.cachedVisSelRev = this.heroPickRev;
    this.cachedVisStart = s;
    this.cachedVisEnd = e;
    this.cachedVisFirstId = firstId;
    this.cachedVisLastId = lastId;
    this.cachedVisSlice = nextSlice;
    return nextSlice;
  }

  private lookupCardIndex(id: string): number {
    this.gridItems();
    const idx: number | undefined = this.cachedGridIndexMap.get(id);
    if (idx === undefined) {
      return 0;
    }
    return idx;
  }

  private markAppendedCards(added: VideoCardItem[]): void {
    this.appendOrderMap.clear();
    for (let i = 0; i < added.length; i++) {
      this.appendOrderMap.set(added[i].id, i);
    }
  }

  private lookupAppendOrder(id: string): number {
    const ord: number | undefined = this.appendOrderMap.get(id);
    if (ord !== undefined) {
      this.appendOrderMap.delete(id);
      return ord;
    }
    return -1;
  }

  private maybePrefetchLoadMore(y: number, dy: number): void {
    if (!this.isActive || dy <= 0 || this.loadingMore || this.loading || this.refreshing ||
      !this.supportsLoadMore() || !this.channelHasMore) {
      return;
    }
    const now: number = Date.now();
    if (isLoadMoreAutoCooldownActive(now, this.loadMoreAutoCooldownUntil, false)) {
      return;
    }
    if (this.scrollContentH <= 120 || this.scrollViewportH <= 120) {
      return;
    }
    const remainVp: number = this.scrollContentH - (y + this.scrollViewportH);
    if (remainVp > 720) {
      return;
    }
    const hasData: boolean = this.isBangumiStyle() ? this.bangumis.length > 0 : this.items.length > 0;
    if (!hasData) {
      return;
    }
    if ((now - this.lastPrefetchLoadMoreAt) < 420) {
      return;
    }
    // 距底部约 2 屏内（<= 720vp）静默预拉取，屏外无感追加不触发全页重绘与入场动画风暴
    this.lastPrefetchLoadMoreAt = now;
    void this.loadChannel(false, false, remainVp > 160);
  }

  private armMorphWindow(): void {
    this.morphActive = true;
    if (this.morphTimer >= 0) {
      clearTimeout(this.morphTimer);
    }
    this.morphTimer = setTimeout(() => {
      this.morphTimer = -1;
      this.morphActive = false;
      this.morphArmed = false;
      this.morphUniform = false;
      this.syncViewportWindow(this.lastScrollY, true);
    }, Motion.scaleDuration(920, this.animationSpeed, 520));
  }

  private effectiveCols(): number {
    return HomeLayoutCalc.colsFor(this.layoutMode, this.feedWinWidthVp);
  }

  private isCustomRefreshRowsActive(): boolean {
    const raw: number = PrefsStore.settings().homeRefreshRows;
    return normalizeHomeRefreshRows(raw) > 0;
  }

  private recommendRefreshCount(): number {
    const rows: number = normalizeHomeRefreshRows(PrefsStore.settings().homeRefreshRows);
    if (rows <= 0) {
      return HOME_REFRESH_DEFAULT_BATCH_SIZE;
    }
    const heroReserve: number = (this.tabId === 'rcmd' && this.immersiveCoverOn) ? 5 : 0;
    return resolveHomeRefreshBatchCount(rows, this.effectiveCols(), heroReserve);
  }

  private recommendRefillPageSize(): number {
    return Math.max(HOME_REFRESH_DEFAULT_BATCH_SIZE, this.recommendRefreshCount());
  }

  private recommendPageSize(): number {
    // 底部加载更多与预缓存池基线保持 20 条，兼顾手机双列与平板五列铺满
    return HOME_REFRESH_DEFAULT_BATCH_SIZE;
  }

  private maybeTriggerBottomLoadMore(y: number, forceShortList: boolean = false): void {
    const hasData: boolean = this.isBangumiStyle() ? this.bangumis.length > 0 : this.items.length > 0;
    if (!this.isActive || this.loadingMore || this.loading || !hasData ||
      !this.supportsLoadMore() || !this.channelHasMore) {
      return;
    }
    if (isLoadMoreAutoCooldownActive(Date.now(), this.loadMoreAutoCooldownUntil, false)) {
      return;
    }
    if (shouldTriggerBottomLoadMore(y, this.scrollViewportH, this.scrollContentH, forceShortList)) {
      void this.loadChannel(false, false);
    }
  }

  private scheduleViewportFillCheck(): void {
    if (this.viewportFillTimer >= 0) {
      clearTimeout(this.viewportFillTimer);
    }
    // 用户明确设置了较少的单次刷新行数时，尊重其配置，不在刷新后立即自动补池破坏行数预期
    if (this.tabId === 'rcmd' && this.isCustomRefreshRowsActive()) {
      return;
    }
    const keyNow: string = this.currentCacheKey();
    this.viewportFillTimer = setTimeout(() => {
      this.viewportFillTimer = -1;
      if (!this.isActive || this.loadingMore || this.loading || !this.supportsLoadMore() || !this.channelHasMore) {
        return;
      }
      if (isLoadMoreAutoCooldownActive(Date.now(), this.loadMoreAutoCooldownUntil, false)) {
        return;
      }
      const hasData: boolean = this.isBangumiStyle() ? this.bangumis.length > 0 : this.items.length > 0;
      if (!hasData || this.autoFillKey === keyNow) {
        return;
      }
      if (this.scrollViewportH > 120 && this.scrollContentH > 120 &&
        this.scrollContentH <= this.scrollViewportH + 40) {
        this.autoFillKey = keyNow;
        void this.loadChannel(false, false);
      }
    }, 180);
  }

  private buildDedupKeySet(list: VideoCardItem[]): Set<string> {
    const set: Set<string> = new Set<string>();
    for (let i = 0; i < list.length; i++) {
      set.add(BiliFeedApi.canonicalVideoKey(list[i]));
    }
    return set;
  }

  private markRcmdDisplayed(items: VideoCardItem[]): void {
    if (this.tabId !== 'rcmd' || items.length === 0) {
      return;
    }
    const keys: string[] = [];
    for (let i = 0; i < items.length; i++) {
      const k: string = BiliFeedApi.canonicalVideoKey(items[i]);
      if (k !== '') {
        keys.push(k);
      }
    }
    PrefsStore.markRecentSeen('rcmd', BiliHttp.authIdentityTag(), keys, !PrefsStore.settings().incognitoMode);
  }

  private mergeKeepOldRcmdWithSplit(fresh: VideoCardItem[], oldItems: VideoCardItem[]): MergedRcmdResult {
    const seen: Set<string> = new Set<string>();
    const merged: VideoCardItem[] = [];
    for (let i = 0; i < fresh.length; i++) {
      const key: string = BiliFeedApi.canonicalVideoKey(fresh[i]);
      if (!seen.has(key)) {
        seen.add(key);
        merged.push(fresh[i]);
      }
    }
    const freshCount: number = merged.length;
    const watchedKeys: Set<string> = PrefsStore.getWatchedKeys(BiliHttp.authIdentityTag());
    const unwatchedOld: VideoCardItem[] = filterOutWatchedFromRcmdList<VideoCardItem>(
      oldItems,
      watchedKeys,
      (it: VideoCardItem) => BiliFeedApi.canonicalVideoKey(it),
      0
    );
    for (let i = 0; i < unwatchedOld.length && merged.length < 60; i++) {
      const key: string = BiliFeedApi.canonicalVideoKey(unwatchedOld[i]);
      if (!seen.has(key)) {
        seen.add(key);
        merged.push(unwatchedOld[i]);
      }
    }
    return { items: merged, freshCount: freshCount };
  }

  /** 统一执行「保留上次推荐」合并刷新：仅在首屏视窗内确实留存旧卡时才启用 morph 推挤动画，避免整屏换新误触发 920ms 全局 morph */
  private applyKeepOldRcmdRefresh(fresh: VideoCardItem[], triggerBloom: boolean, keepOld: boolean): void {
    const existingKeys: Set<string> = this.buildDedupKeySet(this.items);
    const prevVisibleGrid: VideoCardItem[] = this.visibleGridItems();
    const prevVisibleIds: string[] = [];
    for (let i = 0; i < prevVisibleGrid.length; i++) {
      prevVisibleIds.push(prevVisibleGrid[i].id);
    }
    const mergedRes: MergedRcmdResult = this.mergeKeepOldRcmdWithSplit(fresh, this.items);
    const nextDividerRaw: number = keepOld ? mergedRes.freshCount : 0;
    const nextHero: number = (this.tabId === 'rcmd' && this.immersiveCoverOn && mergedRes.items.length >= 4)
      ? (mergedRes.items.length >= 7 ? 5 : 3)
      : 0;
    const nextGridLen: number = mergedRes.items.length > nextHero ? (mergedRes.items.length - nextHero) : 0;
    const nextDividerGrid: number = resolveEffectiveDividerIndex(
      this.homeRefreshDivider,
      nextDividerRaw,
      nextHero,
      mergedRes.items.length
    );
    // 仅检测真实首屏可见区域（零 overscan），杜绝 1080~1235vp 屏外缓冲带将底部屏外旧卡误判为首屏留存而触发跨屏下坠（#834）
    this.ensureProbeMetrics(this.layoutMode);
    const vpH: number = this.scrollViewportH > 160 ? this.scrollViewportH : 780;
    const gridTopOff: number = FloatingBarSpec.contentTopPad(this.topInset, this.hasSubBar()) +
      (nextHero > 0 ? 220 : 0) +
      (this.isEmbeddedZoneSubStripVisible() ? 46 : 0);
    const visibleGridH: number = Math.max(160, vpH - gridTopOff);
    const visibleFirstScreenEnd: number = computeVisibleFirstScreenEndIndex(
      visibleGridH,
      nextGridLen,
      this.cachedProbeCols,
      this.cachedProbeCardH,
      this.cachedProbeGapY,
      nextDividerGrid
    );
    const nextGridIds: string[] = [];
    for (let i = nextHero; i < mergedRes.items.length; i++) {
      nextGridIds.push(mergedRes.items[i].id);
    }
    const shouldAnimateMerge: boolean = shouldAnimateKeepOldMerge(
      this.firstRcmdLoaded,
      prevVisibleIds,
      nextGridIds,
      0,
      visibleFirstScreenEnd
    );
    this.firstRcmdLoaded = true;
    this.refreshDividerCount = nextDividerRaw;
    if (triggerBloom) {
      const freshGridAdded: VideoCardItem[] = [];
      for (let i = nextHero; i < mergedRes.items.length; i++) {
        const it: VideoCardItem = mergedRes.items[i];
        const dk: string = BiliFeedApi.canonicalVideoKey(it);
        if (!existingKeys.has(dk)) {
          freshGridAdded.push(it);
        }
      }
      if (freshGridAdded.length > 0) {
        this.markAppendedCards(freshGridAdded);
      }
    }
    this.setFeedItems(mergedRes.items, shouldAnimateMerge, true);
  }

  private clearRefreshFinishTimer(): void {
    if (this.refreshFinishTimer >= 0) {
      clearTimeout(this.refreshFinishTimer);
      this.refreshFinishTimer = -1;
    }
  }

  private finishRefreshSmoothly(): void {
    this.clearRefreshFinishTimer();
    if (!this.refreshing) {
      return;
    }
    this.refreshFinishTimer = setTimeout(() => {
      this.refreshFinishTimer = -1;
      this.refreshing = false;
    }, 80);
  }

  private clearBloomTimers(): void {
    if (this.bloomTimer >= 0) {
      clearTimeout(this.bloomTimer);
      this.bloomTimer = -1;
    }
    if (this.bloomEndTimer >= 0) {
      clearTimeout(this.bloomEndTimer);
      this.bloomEndTimer = -1;
    }
  }

  private settleBloomImmediately(): void {
    this.clearBloomTimers();
    if (!this.listEntered) {
      this.listEntered = true;
    }
    if (this.bloomActive) {
      this.bloomActive = false;
    }
  }

  private resolveHeroCover(remoteUrl: string): string {
    if (remoteUrl === '' || this.failedHeroCoverUrls.indexOf(remoteUrl) >= 0) {
      return remoteUrl;
    }
    const latched: string | undefined = this.heroCoverLatched.get(remoteUrl);
    if (latched !== undefined) {
      return latched;
    }
    const resolved: string = HomeRcmdCache.resolveCover(remoteUrl);
    if (this.heroCoverLatched.size > 48) {
      this.heroCoverLatched.clear();
    }
    this.heroCoverLatched.set(remoteUrl, resolved);
    return resolved;
  }

  private handleHeroCoverError(remoteUrl: string): void {
    if (remoteUrl !== '' && this.failedHeroCoverUrls.indexOf(remoteUrl) < 0) {
      const latched: string | undefined = this.heroCoverLatched.get(remoteUrl);
      if (latched !== undefined && latched !== remoteUrl) {
        this.heroCoverLatched.set(remoteUrl, remoteUrl);
      }
      if (HomeRcmdCache.isCached(remoteUrl)) {
        HomeRcmdCache.invalidateCover(remoteUrl);
      }
      const next: string[] = this.failedHeroCoverUrls.slice();
      next.push(remoteUrl);
      this.failedHeroCoverUrls = next;
    }
  }

  private triggerWaveReveal(): void {
    this.clearBloomTimers();
    if (!Motion.isItemEnterAnimEnabled(this.itemEnterAnim) || Motion.isEnterSuppressed()) {
      this.listEntered = true;
      this.bloomActive = false;
      return;
    }
    this.bloomActive = true;
    this.listEntered = false;
    this.bloomSession += 1;
    this.bloomTimer = setTimeout(() => {
      this.bloomTimer = -1;
      this.listEntered = true;
    }, 72);
    this.bloomEndTimer = setTimeout(() => {
      this.bloomEndTimer = -1;
      this.bloomActive = false;
    }, Motion.scaleDuration(1150, this.animationSpeed, 620));
  }

  private supportsLoadMore(): boolean {
    if (this.tabId === 'live' && this.subIdNum === -1) {
      return this.followLiveHasMore && this.items.length > 0;
    }
    return this.tabId === 'rcmd'
      || (this.tabId === 'hot' && this.subIdStr === 'popular')
      || this.isBangumiStyle()
      || this.tabId === 'live'
      || this.isZoneFeed();
  }

  private currentFooterState(isBangumi: boolean): FeedFooterState {
    return resolveFeedFooterState({
      supportsLoadMore: this.supportsLoadMore(),
      hasItems: isBangumi ? this.bangumis.length > 0 : this.items.length > 0,
      loadingMore: this.loadingMore,
      hasMore: this.channelHasMore,
      loadMoreError: this.loadMoreError,
      isBangumi: isBangumi
    });
  }

  private currentLoadMorePillId(): string {
    if (this.isBangumiStyle()) {
      return 'home_feed_load_more_' + this.tabId + '_' + String(this.effectiveBangumiSeasonType());
    }
    return 'home_feed_load_more_' + this.currentCacheKey();
  }

  private requestManualLoadMore(): void {
    Haptics.tap();
    this.loadMoreAutoCooldownUntil = 0;
    this.loadMoreError = '';
    void this.loadChannel(false, false, false, true);
  }

  private async fetchPagedVideoChannel(subAtStart: string, numAtStart: number, page: number): Promise<FeedResult> {
    if (this.tabId === 'hot') {
      if (subAtStart === 'weekly' || subAtStart === 'precious') {
        return { items: [], error: '', rawCount: 0, noMore: true };
      }
      return await BiliFeedApi.fetchHot(page, 20);
    }
    if (this.tabId === 'live') {
      if (numAtStart === -1) {
        return await BiliFeedApi.fetchFollowingLive(page, 29);
      }
      return await this.fetchLiveByAreaForPage(numAtStart, page);
    }
    if (this.isZoneFeed()) {
      return await BiliFeedApi.fetchRegionFeed(this.effectiveRegionTid(), page, 20, homeTabLabel(this.tabId));
    }
    return { items: [], error: '', rawCount: 0, noMore: true };
  }

  private fetchLiveByAreaForPage(numAtStart: number, page: number): Promise<FeedResult> {
    const childId: number = this.liveAreaId > 0 ? this.liveAreaId : 0;
    const parentId: number = childId > 0 && this.liveParentAreaId > 0 ? this.liveParentAreaId : numAtStart;
    return BiliFeedApi.fetchLiveByArea(parentId, page, 24, childId);
  }

  private async loadChannel(
    isRefresh: boolean,
    triggerBloom: boolean,
    silentPrefetch: boolean = false,
    manualTrigger: boolean = false
  ): Promise<void> {
    let seq: number = this.loadSeq;
    const wasEmpty: boolean = this.isBangumiStyle() ? this.bangumis.length === 0 : this.items.length === 0;
    if (isRefresh) {
      seq = ++this.loadSeq;
      this.refreshInFlight = true;
      this.lastPoolLoadMoreAt = 0;
      this.clearRefreshFinishTimer();
      this.pageNum = 1;
      this.channelHasMore = true;
      this.loadMoreError = '';
      this.loadMoreAutoCooldownUntil = 0;
      if (wasEmpty) {
        this.loading = true;
      } else {
        this.refreshing = true;
      }
      this.errorMsg = '';
      this.emptyNotice = '';
    } else {
      if (this.loadingMore || this.loading || !this.supportsLoadMore() || !this.channelHasMore) {
        return;
      }
      const nowMs: number = Date.now();
      if (isLoadMoreAutoCooldownActive(nowMs, this.loadMoreAutoCooldownUntil, manualTrigger)) {
        return;
      }
      if (isPoolLoadMoreBurstGuarded(nowMs, this.lastPoolLoadMoreAt, manualTrigger)) {
        return;
      }
      if (manualTrigger) {
        this.loadMoreAutoCooldownUntil = 0;
        this.loadMoreError = '';
      }
      // 推荐流上滑加载优先无感命中本地预缓存池，避免触发无谓的 loadingMore 状态翻转与整页重绘
      if (this.tabId === 'rcmd') {
        const pooledMore: VideoCardItem[] | null = HomeRcmdCache.consumeNextSet(this.buildDedupKeySet(this.items), 0);
        if (pooledMore !== null && pooledMore.length > 0) {
          this.lastPoolLoadMoreAt = Date.now();
          const prevLen: number = this.items.length;
          this.appendFeedItems(pooledMore, !silentPrefetch);
          if (prevLen < 24) {
            const snapCtx: string = HomeRcmdCache.snapshotContextKey();
            if (shouldDeferHomeSnapshotDuringScroll(
              this.lastScrollActiveFlag,
              HomeRcmdCache.isUserScrolling(),
              Motion.isTransitionPriorityActive()
            )) {
              this.pendingScrollSnapshotCtx = snapCtx;
            } else {
              PrefsStore.saveHomeSnapshot(this.items, snapCtx);
            }
          }
          HomeRcmdCache.setSessionItems(this.items, this.refreshDividerCount);
          this.markRcmdDisplayed(pooledMore);
          this.pageNum += 1;
          this.errorMsg = '';
          this.emptyNotice = '';
          this.loadMoreError = '';
          this.loadMoreAutoCooldownUntil = 0;
          HomeRcmdCache.scheduleRefill(this.recommendRefillPageSize(), this.items, false);
          return;
        }
      }
      this.loadingMore = true;
    }

    const subAtStart: string = this.subIdStr;
    const numAtStart: number = this.subIdNum;
    let keepRefreshingForSettle: boolean = false;

    try {
      if (this.isBangumiStyle()) {
        const seasonTypeAtStart: number = this.effectiveBangumiSeasonType();
        if (isRefresh) {
          const bgmRes: BangumiFeedResult = await BiliFeedApi.fetchBangumiIndexPage(seasonTypeAtStart, this.pageNum, 21);
          if (seq !== this.loadSeq || this.effectiveBangumiSeasonType() !== seasonTypeAtStart) {
            return;
          }
          const list: BangumiCardItem[] = bgmRes.items;
          const deferBgmRefreshEnd: boolean = isRefresh && triggerBloom && list.length > 0 && this.refreshing;
          keepRefreshingForSettle = deferBgmRefreshEnd;
          this.channelHasMore = bgmRes.error !== '' ? true : bgmRes.hasNext;
          if (list.length > 0) {
            this.bangumis = list;
            if (triggerBloom) {
              this.triggerWaveReveal();
            }
            if (deferBgmRefreshEnd) {
              this.finishRefreshSmoothly();
            }
            this.sharedBangumiCache.set(seasonTypeAtStart, this.bangumis.slice());
            this.pageNum = 2;
            this.errorMsg = '';
          } else if (this.bangumis.length === 0) {
            this.errorMsg = bgmRes.error !== '' ? bgmRes.error : '暂时没有获取到番剧内容';
          }
          return;
        }

        // 番剧分页加载更多：支持去重、has_next 终点态与空页有界连翻
        const existingSeasonIds: Set<number> = new Set<number>();
        for (let i = 0; i < this.bangumis.length; i++) {
          existingSeasonIds.add(this.bangumis[i].seasonId);
        }
        let consecutiveEmptyBgm: number = 0;
        let stepPage: number = this.pageNum;
        while (consecutiveEmptyBgm < HOME_LOAD_MORE_MAX_AUTO_ADVANCE_PAGES) {
          const bgmRes: BangumiFeedResult = await BiliFeedApi.fetchBangumiIndexPage(seasonTypeAtStart, stepPage, 21);
          if (seq !== this.loadSeq || this.effectiveBangumiSeasonType() !== seasonTypeAtStart) {
            return;
          }
          const addedBgm: BangumiCardItem[] = [];
          for (let i = 0; i < bgmRes.items.length; i++) {
            const bm: BangumiCardItem = bgmRes.items[i];
            if (!existingSeasonIds.has(bm.seasonId)) {
              existingSeasonIds.add(bm.seasonId);
              addedBgm.push(bm);
            }
          }
          const decision: PagedLoadMoreStepDecision = evaluatePagedLoadMoreStep({
            currentPageNum: stepPage,
            rawCount: bgmRes.rawCount,
            addedCount: addedBgm.length,
            noMore: !bgmRes.hasNext,
            error: bgmRes.error,
            consecutiveEmptyPages: consecutiveEmptyBgm,
            maxAutoAdvancePages: HOME_LOAD_MORE_MAX_AUTO_ADVANCE_PAGES
          });
          this.pageNum = decision.nextPageNum;
          this.channelHasMore = decision.hasMore;
          if (decision.action === 'appended') {
            const mergedBgm: BangumiCardItem[] = this.bangumis.slice();
            for (let i = 0; i < addedBgm.length; i++) {
              mergedBgm.push(addedBgm[i]);
            }
            this.bangumis = mergedBgm;
            this.sharedBangumiCache.set(seasonTypeAtStart, this.bangumis.slice());
            this.errorMsg = '';
            this.loadMoreError = '';
            this.loadMoreAutoCooldownUntil = 0;
            break;
          }
          if (decision.action === 'advance_next_page') {
            stepPage = decision.nextPageNum;
            consecutiveEmptyBgm = decision.nextConsecutiveEmptyPages;
            continue;
          }
          if (decision.action === 'exhausted') {
            this.loadMoreError = '';
            break;
          }
          this.loadMoreAutoCooldownUntil = Date.now() + HOME_LOAD_MORE_ERROR_COOLDOWN_MS;
          this.loadMoreError = bgmRes.error !== '' ? '加载失败，点击重试' : '暂未获取到新番剧，点击继续加载';
          if (!silentPrefetch && bgmRes.error !== '') {
            Toast.info('加载更多失败：' + bgmRes.error);
          }
          break;
        }
        return;
      }

      if (!isRefresh && (this.tabId === 'hot' || this.tabId === 'live' || this.isZoneFeed())) {
        // 分页视频频道（综合热门 / 直播）：支持 no_more 终点态、去重与整页过滤/榜单漂移有界自动翻页
        const existingKeys: Set<string> = this.buildDedupKeySet(this.items);
        let consecutiveEmpty: number = 0;
        let stepPage: number = this.pageNum;
        while (consecutiveEmpty < HOME_LOAD_MORE_MAX_AUTO_ADVANCE_PAGES) {
          const pageRes: FeedResult = await this.fetchPagedVideoChannel(subAtStart, numAtStart, stepPage);
          if (seq !== this.loadSeq || this.subIdStr !== subAtStart || this.subIdNum !== numAtStart) {
            return;
          }
          const added: VideoCardItem[] = [];
          for (let i = 0; i < pageRes.items.length; i++) {
            const it: VideoCardItem = pageRes.items[i];
            const dk: string = BiliFeedApi.canonicalVideoKey(it);
            if (!existingKeys.has(dk)) {
              existingKeys.add(dk);
              added.push(it);
            }
          }
          const rawCnt: number = pageRes.rawCount !== undefined ? pageRes.rawCount : pageRes.items.length;
          const decision: PagedLoadMoreStepDecision = evaluatePagedLoadMoreStep({
            currentPageNum: stepPage,
            rawCount: rawCnt,
            addedCount: added.length,
            noMore: pageRes.noMore === true,
            error: pageRes.error,
            consecutiveEmptyPages: consecutiveEmpty,
            maxAutoAdvancePages: HOME_LOAD_MORE_MAX_AUTO_ADVANCE_PAGES
          });
          this.pageNum = decision.nextPageNum;
          this.channelHasMore = decision.hasMore;
          if (this.tabId === 'live' && numAtStart === -1) {
            this.followLiveHasMore = decision.hasMore;
          }
          if (decision.action === 'appended') {
            this.appendFeedItems(added, !silentPrefetch);
            this.sharedItemsCache.set(this.currentCacheKey(), this.items.slice());
            this.errorMsg = '';
            this.loadMoreError = '';
            this.loadMoreAutoCooldownUntil = 0;
            LocalMpdServer.shared().preconnectCdn();
            break;
          }
          if (decision.action === 'advance_next_page') {
            stepPage = decision.nextPageNum;
            consecutiveEmpty = decision.nextConsecutiveEmptyPages;
            continue;
          }
          if (decision.action === 'exhausted') {
            this.loadMoreError = '';
            break;
          }
          this.loadMoreAutoCooldownUntil = Date.now() + HOME_LOAD_MORE_ERROR_COOLDOWN_MS;
          this.loadMoreError = pageRes.error !== '' ? '加载失败，点击重试' : '当前页暂无新内容，点击继续加载';
          if (!silentPrefetch && pageRes.error !== '') {
            Toast.info('加载更多失败：' + pageRes.error);
          }
          break;
        }
        return;
      }

      let res: FeedResult = { items: [], error: '' };

      if (this.tabId === 'rcmd') {
        const customRows: boolean = isRefresh && this.isCustomRefreshRowsActive();
        const refreshBatchTarget: number = isRefresh ? this.recommendRefreshCount() : this.recommendPageSize();
        if (isRefresh) {
          const pooled: VideoCardItem[] | null = HomeRcmdCache.consumeNextSet(
            this.buildDedupKeySet(this.items),
            0,
            customRows ? refreshBatchTarget : 0
          );
          if (pooled !== null && pooled.length > 0) {
            if (!wasEmpty) {
              await HomeRcmdCache.prefetchCoversForRefresh(pooled, 12, 600);
              if (seq !== this.loadSeq || this.subIdStr !== subAtStart || this.subIdNum !== numAtStart) {
                return;
              }
            }
            this.loading = false;
            this.loadingMore = false;
            const keepOld: boolean = PrefsStore.settings().keepOldRcmdOnRefresh;
            if (this.items.length > 0 && (keepOld || (!triggerBloom && !this.firstRcmdLoaded))) {
              this.applyKeepOldRcmdRefresh(pooled, triggerBloom, keepOld);
            } else {
              this.firstRcmdLoaded = true;
              this.refreshDividerCount = 0;
              this.setFeedItems(pooled, false, true);
              if (triggerBloom) {
                this.triggerWaveReveal();
              }
            }
            PrefsStore.saveHomeSnapshot(this.items, HomeRcmdCache.snapshotContextKey());
            HomeRcmdCache.setSessionItems(this.items, this.refreshDividerCount);
            this.markRcmdDisplayed(pooled);
            this.pageNum = 2;
            this.errorMsg = '';
            this.loadMoreError = '';
            this.loadMoreAutoCooldownUntil = 0;
            keepRefreshingForSettle = this.refreshing;
            this.finishRefreshSmoothly();
            LocalMpdServer.shared().preconnectCdn();
            HomeRcmdCache.scheduleRefill(this.recommendRefillPageSize(), this.items);
            this.scheduleViewportFillCheck();
            return;
          }
        }
        const idx: number = HomeRcmdCache.nextFreshIndex();
        this.freshIdx = idx;
        const rcmdExclude: Set<string> | undefined = (this.items.length > 0 || this.degradedSessionKeys.size > 0)
          ? this.buildDedupKeySet(this.items)
          : undefined;
        if (rcmdExclude !== undefined && this.degradedSessionKeys.size > 0) {
          this.degradedSessionKeys.forEach((dk: string) => {
            rcmdExclude.add(dk);
          });
        }
        res = await BiliFeedApi.fetchRecommend(idx, refreshBatchTarget, isRefresh, rcmdExclude, customRows);
      } else if (this.tabId === 'hot') {
        if (subAtStart === 'weekly') {
          res = isRefresh ? await BiliFeedApi.fetchWeeklyLatest() : { items: [], error: '' };
        } else if (subAtStart === 'precious') {
          res = isRefresh ? await BiliFeedApi.fetchPrecious() : { items: [], error: '' };
        } else {
          res = await BiliFeedApi.fetchHot(this.pageNum, 20);
        }
      } else if (this.tabId === 'rank') {
        res = isRefresh ? await BiliFeedApi.fetchRanking(numAtStart) : { items: [], error: '' };
      } else if (this.isZoneFeed()) {
        res = await BiliFeedApi.fetchRegionFeed(this.effectiveRegionTid(), this.pageNum, 20, homeTabLabel(this.tabId));
      } else if (numAtStart === -1) {
        res = await BiliFeedApi.fetchFollowingLive(this.pageNum, 29);
      } else {
        res = await this.fetchLiveByAreaForPage(numAtStart, this.pageNum);
      }

      if (seq !== this.loadSeq || this.subIdStr !== subAtStart || this.subIdNum !== numAtStart) {
        return;
      }

      // 下拉刷新替换已有内容前，在 Refresh 指示器尚未收起时并发预热首屏前 12 张封面落盘，切卡瞬间零灰块零闪烁
      if (isRefresh && !wasEmpty && res.items.length > 0) {
        await HomeRcmdCache.prefetchCoversForRefresh(res.items, 12, 950);
        if (seq !== this.loadSeq || this.subIdStr !== subAtStart || this.subIdNum !== numAtStart) {
          return;
        }
      }

      const deferRefreshEnd: boolean = isRefresh && triggerBloom && res.items.length > 0 && this.refreshing;
      keepRefreshingForSettle = deferRefreshEnd;
      if (this.tabId === 'live' && numAtStart === -1) {
        const rawLiveCnt: number = res.rawCount !== undefined ? res.rawCount : res.items.length;
        this.followLiveHasMore = res.noMore !== true && rawLiveCnt >= 20;
        this.channelHasMore = this.followLiveHasMore;
      } else if (isRefresh && (this.tabId === 'hot' || this.tabId === 'live' || this.isZoneFeed())) {
        this.channelHasMore = res.noMore !== true;
      }

      if (res.items.length > 0) {
        if (isRefresh) {
          const keepOld: boolean = PrefsStore.settings().keepOldRcmdOnRefresh;
          if (this.tabId === 'rcmd' && this.items.length > 0 && (keepOld || (!triggerBloom && !this.firstRcmdLoaded))) {
            this.applyKeepOldRcmdRefresh(res.items, triggerBloom, keepOld);
          } else {
            if (this.tabId === 'rcmd') {
              this.firstRcmdLoaded = true;
              this.refreshDividerCount = 0;
            }
            this.setFeedItems(res.items, false, true);
            if (triggerBloom) {
              this.triggerWaveReveal();
            }
          }
          if (deferRefreshEnd) {
            this.finishRefreshSmoothly();
          }
          if (this.tabId === 'rcmd') {
            const isDegradedNow: boolean = res.degradedToGuest === true;
            this.rcmdDegradedHint = shouldSurfaceRcmdDegradedBanner(
              this.tabId,
              BiliHttp.hasLoginCookie(),
              PrefsStore.settings().guestRcmdMode,
              isDegradedNow
            );
            if (!isDegradedNow) {
              this.degradedSessionKeys.clear();
              PrefsStore.saveHomeSnapshot(this.items, HomeRcmdCache.snapshotContextKey());
              HomeRcmdCache.setSessionItems(this.items, this.refreshDividerCount);
              this.markRcmdDisplayed(res.items);
            } else {
              for (let di = 0; di < res.items.length; di++) {
                const dk: string = BiliFeedApi.canonicalVideoKey(res.items[di]);
                if (dk !== '') {
                  this.degradedSessionKeys.add(dk);
                }
              }
              if (this.degradedSessionKeys.size > 120) {
                this.degradedSessionKeys.clear();
              }
            }
            HomeRcmdCache.cacheItemsCoversInBackground(res.items);
            if (!isDegradedNow) {
              HomeRcmdCache.scheduleRefill(this.recommendRefillPageSize(), this.items);
            }
          } else {
            this.sharedItemsCache.set(this.currentCacheKey(), this.items.slice());
          }
          this.pageNum += 1;
          this.errorMsg = '';
          this.emptyNotice = '';
          this.loadMoreError = '';
          this.loadMoreAutoCooldownUntil = 0;
          LocalMpdServer.shared().preconnectCdn();
          this.scheduleViewportFillCheck();
        } else {
          const prevLen: number = this.items.length;
          const existingKeys: Set<string> = this.buildDedupKeySet(this.items);
          const added: VideoCardItem[] = [];
          for (let i = 0; i < res.items.length; i++) {
            const it: VideoCardItem = res.items[i];
            const dk: string = BiliFeedApi.canonicalVideoKey(it);
            if (!existingKeys.has(dk)) {
              existingKeys.add(dk);
              added.push(it);
            }
          }
          if (added.length > 0) {
            this.appendFeedItems(added, !silentPrefetch);
            if (this.tabId === 'rcmd') {
              const isDegradedMore: boolean = res.degradedToGuest === true;
              this.rcmdDegradedHint = shouldSurfaceRcmdDegradedBanner(
                this.tabId,
                BiliHttp.hasLoginCookie(),
                PrefsStore.settings().guestRcmdMode,
                isDegradedMore
              );
              if (!isDegradedMore) {
                this.degradedSessionKeys.clear();
                if (prevLen < 24) {
                  PrefsStore.saveHomeSnapshot(this.items, HomeRcmdCache.snapshotContextKey());
                }
                HomeRcmdCache.setSessionItems(this.items, this.refreshDividerCount);
                this.markRcmdDisplayed(added);
              } else {
                for (let di = 0; di < added.length; di++) {
                  const dk: string = BiliFeedApi.canonicalVideoKey(added[di]);
                  if (dk !== '') {
                    this.degradedSessionKeys.add(dk);
                  }
                }
                if (this.degradedSessionKeys.size > 120) {
                  this.degradedSessionKeys.clear();
                }
              }
              HomeRcmdCache.cacheItemsCoversInBackground(added);
              if (!isDegradedMore) {
                HomeRcmdCache.scheduleRefill(this.recommendRefillPageSize(), this.items, false);
              }
            } else {
              this.sharedItemsCache.set(this.currentCacheKey(), this.items.slice());
            }
            this.pageNum += 1;
            this.errorMsg = '';
            this.emptyNotice = '';
            this.loadMoreError = '';
            this.loadMoreAutoCooldownUntil = 0;
            LocalMpdServer.shared().preconnectCdn();
          } else {
            this.loadMoreAutoCooldownUntil = Date.now() + HOME_LOAD_MORE_ERROR_COOLDOWN_MS;
            this.loadMoreError = '暂未获取到新视频，点击重试';
            if (!silentPrefetch) {
              Toast.info('暂未获取到新视频，请稍后重试');
            }
          }
        }
      } else if (isRefresh) {
        if (this.tabId === 'live' && numAtStart === -1) {
          this.setFeedItems([], false);
          this.errorMsg = res.error;
        } else if (this.items.length === 0) {
          this.errorMsg = res.error;
          if (res.error === '') {
            const rawCnt: number = res.rawCount !== undefined ? res.rawCount : 0;
            if (rawCnt > 0) {
              this.emptyNotice = '当前筛选规则隐藏了全部内容';
            } else if (this.isZoneFeed()) {
              this.emptyNotice = '该分区暂时没有新内容';
            } else {
              this.emptyNotice = '暂时没有获取到内容';
            }
          }
        }
      } else {
        this.loadMoreAutoCooldownUntil = Date.now() + HOME_LOAD_MORE_ERROR_COOLDOWN_MS;
        this.loadMoreError = res.error !== '' ? '加载失败，点击重试' : '暂未获取到新视频，点击重试';
        if (!silentPrefetch) {
          Toast.info(res.error !== '' ? ('加载更多失败：' + res.error) : '暂未获取到新视频，请稍后重试');
        }
      }
    } finally {
      if (seq === this.loadSeq && this.subIdStr === subAtStart && this.subIdNum === numAtStart) {
        this.loading = false;
        if (isRefresh) {
          this.refreshInFlight = false;
        }
        if (!keepRefreshingForSettle) {
          this.refreshing = false;
        }
        this.loadingMore = false;
      }
    }
  }

  private pushRouteAfterCleanNav(route: string, param: Object): void {
    if (this.deferredPushTimer >= 0) {
      clearTimeout(this.deferredPushTimer);
      this.deferredPushTimer = -1;
    }
    const doPush = (): void => {
      if (route === 'player') {
        pushFreshPlayerRoute(this.stack, param as PlayerRouteParam);
      } else if (route === 'story') {
        pushFreshStoryRoute(this.stack, param as StoryRouteParam);
      } else {
        this.stack.pushPathByName(route, param);
      }
    };
    const flushed: boolean = HeroTransition.flushActiveNavTransition();
    if (flushed) {
      this.deferredPushTimer = setTimeout(() => {
        this.deferredPushTimer = -1;
        doPush();
      }, 24);
    } else {
      doPush();
    }
  }

  private openBangumi(b: BangumiCardItem, coverNodeId: string = ''): void {
    if (this.isSwipeClickBlocked()) {
      return;
    }
    const now: number = Date.now();
    if ((now - this.lastOpenPushAt) < 160) {
      return;
    }
    this.lastOpenPushAt = now;
    if (coverNodeId !== '') {
      HeroTransition.captureForPlayer(
        this.getUIContext(),
        coverNodeId,
        Tokens.rMd,
        HeroTransition.playerMatchKey('', 0, b.seasonId, b.epId)
      );
    }
    PlayPreloadCache.warmBangumi(b.seasonId, b.epId, false);
    const param: PlayerRouteParam = {
      bvid: '',
      aid: 0,
      cid: 0,
      title: b.title,
      cover: b.cover,
      ownerName: b.seasonTypeName !== '' ? b.seasonTypeName : '番剧',
      ownerMid: 0,
      ownerFace: '',
      duration: 0,
      geoId: 'bgm_' + b.seasonId,
      isLive: false,
      roomId: 0,
      isBangumi: true,
      seasonId: b.seasonId,
      epId: b.epId
    };
    this.pushRouteAfterCleanNav('player', param);
  }

  private openVideo(item: VideoCardItem, geoId: string): void {
    if (this.isSwipeClickBlocked()) {
      return;
    }
    const now: number = Date.now();
    if ((now - this.lastOpenPushAt) < 160) {
      return;
    }
    this.lastOpenPushAt = now;
    if (!item.isLive && item.bvid !== '') {
      PlayPreloadCache.warmVideo(item.bvid, item.cid);
    }
    // 统一受「所有视频默认进 Story 连刷」与「竖屏视频自动进 Story 连刷」开关控制：
    // - 直播与蜂窝省流/流量提醒拦截仍走播放页；
    // - 开启「所有视频默认进 Story 连刷」后，无论横屏/竖屏比例均直达 Story；
    // - 未开启全视频直达时，仅手机窄屏竖屏视频走 Story，平板/折叠展开态保留分栏播放页。
    const openCfg: AppSettings = PrefsStore.settings();
    const holdOnCellular: boolean = NetUtil.isCellular() && (openCfg.dataSaverReadMode || openCfg.cellularWarn);
    const willStartAudioOnly: boolean = playerResolveInitialAudioOnlyMode(
      item.isLive || item.roomId > 0,
      false,
      openCfg.rememberAudioOnlyMode,
      PrefsStore.loadRememberedAudioOnlyMode()
    );
    const enterStoryDirectly: boolean = !item.isLive &&
      item.roomId <= 0 &&
      !holdOnCellular &&
      playerShouldAllowAutoStoryWithAudioOnly(willStartAudioOnly) &&
      (openCfg.storyAutoAllVideos ||
        (openCfg.storyAutoVertical &&
          this.feedWinWidthVp < BREAKPOINT_SM_END &&
          isPortraitVideoCard(item)));
    if (enterStoryDirectly) {
      HeroTransition.clearPendingStorySource();
      const sp: StoryRouteParam = { initialItems: [item], startIndex: 0 };
      this.pushRouteAfterCleanNav('story', sp);
      return;
    }
    const param: PlayerRouteParam = {
      bvid: item.bvid,
      aid: item.aid,
      cid: item.cid,
      title: item.title,
      cover: item.cover,
      ownerName: item.ownerName,
      ownerMid: item.ownerMid,
      ownerFace: item.ownerFace,
      viewCount: item.viewCount,
      duration: item.duration,
      geoId: geoId,
      isLive: item.isLive,
      roomId: item.roomId,
      videoWidth: item.width,
      videoHeight: item.height,
      isChargeOnly: item.isChargeOnly,
      tname: item.tname !== '' ? item.tname : undefined,
      tid: item.tid !== undefined && item.tid > 0 ? item.tid : undefined,
      trackId: item.trackId !== undefined && item.trackId !== '' ? item.trackId : undefined
    };
    this.pushRouteAfterCleanNav('player', param);
  }

  private handleWatchLater(item: VideoCardItem): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再加入稍后再看');
      return;
    }
    void BiliVideoApi.addWatchLater(item.bvid).then((ok: boolean) => {
      if (ok) {
        Haptics.success();
        Toast.ok('已加入稍后再看');
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
      } else {
        Toast.err('加入失败，请稍后重试');
      }
    });
  }

  private handleOpenUp(item: VideoCardItem): void {
    const p: UpSpaceRouteParam = {
      mid: item.ownerMid,
      name: item.ownerName,
      face: item.ownerFace
    };
    this.stack.pushPathByName('up_space', p);
  }

  private handleBlockUp(item: VideoCardItem): void {
    BlockUserCoordinator.requestBlockUser({
      mid: item.ownerMid,
      uname: item.ownerName,
      reSrc: 14,
      onLocalApplied: () => {
        const prevIds: string[] = this.items.map((v: VideoCardItem) => v.id);
        const remaining: VideoCardItem[] = this.items.filter((v: VideoCardItem) => v.ownerMid !== item.ownerMid);
        if (this.tabId === 'rcmd') {
          const nextIds: string[] = remaining.map((v: VideoCardItem) => v.id);
          this.refreshDividerCount = recomputeDividerCountAfterFilter(prevIds, this.refreshDividerCount, nextIds);
        }
        this.setFeedItems(remaining, true);
        if (this.tabId === 'rcmd') {
          HomeRcmdCache.removeByOwnerMid(item.ownerMid);
          HomeRcmdCache.setSessionItems(remaining, this.refreshDividerCount);
          PrefsStore.saveHomeSnapshot(remaining, HomeRcmdCache.snapshotContextKey());
        } else {
          this.sharedItemsCache.set(this.currentCacheKey(), remaining.slice());
        }
      }
    });
  }

  private onDislikedVideosTick(): void {
    if (this.isBangumiStyle() || this.items.length === 0) {
      return;
    }
    if (!this.isActive) {
      this.pendingDislikedPrune = true;
      return;
    }
    this.pruneExternallyDislikedItems();
  }

  private pruneExternallyDislikedItems(): void {
    if (this.isBangumiStyle() || this.items.length === 0) {
      return;
    }
    const blockedZones: string[] = PrefsStore.settings().homeFilter.blockedZones;
    const blockedZonesLow: string[] = [];
    for (let i = 0; i < blockedZones.length; i++) {
      const z: string = blockedZones[i].trim().toLowerCase();
      if (z !== '') {
        blockedZonesLow.push(z);
      }
    }
    const prevIds: string[] = this.items.map((v: VideoCardItem) => v.id);
    const remaining: VideoCardItem[] = this.items.filter((v: VideoCardItem) => {
      if (PrefsStore.isDislikedVideo(v)) {
        return false;
      }
      if (v.ownerMid > 0 && PrefsStore.isBlockedUp(v.ownerMid)) {
        return false;
      }
      if (this.tabId === 'rcmd' && !v.isLive && blockedZonesLow.length > 0) {
        const zLow: string = v.tname.trim().toLowerCase();
        if (zLow !== '' && zLow !== '竖屏') {
          for (let j = 0; j < blockedZonesLow.length; j++) {
            if (zLow.indexOf(blockedZonesLow[j]) >= 0) {
              return false;
            }
          }
        }
      }
      return true;
    });
    if (remaining.length === this.items.length) {
      return;
    }
    if (this.tabId === 'rcmd') {
      const nextIds: string[] = remaining.map((v: VideoCardItem) => v.id);
      this.refreshDividerCount = recomputeDividerCountAfterFilter(prevIds, this.refreshDividerCount, nextIds);
    }
    this.setFeedItems(remaining, false);
    if (this.tabId === 'rcmd') {
      HomeRcmdCache.setSessionItems(remaining, this.refreshDividerCount);
      PrefsStore.saveHomeSnapshot(remaining, HomeRcmdCache.snapshotContextKey());
    } else {
      this.sharedItemsCache.set(this.currentCacheKey(), remaining.slice());
    }
  }

  private handleNotInterested(item: VideoCardItem, reason: VideoNotInterestedReason): void {
    const msg: string = applyVideoNotInterested(item, reason);
    const prevIds: string[] = this.items.map((v: VideoCardItem) => v.id);
    // 官方分区频道不套用首页「减少该分区推荐」过滤，当前列表也不应整页清空，避免资讯频道被本地闪空
    const keepZoneList: boolean = this.isZoneFeed() && reason === 'zone';
    const remaining: VideoCardItem[] = keepZoneList
      ? this.items.slice()
      : filterListAfterNotInterested(this.items, item, reason);
    if (this.tabId === 'rcmd') {
      const nextIds: string[] = remaining.map((v: VideoCardItem) => v.id);
      this.refreshDividerCount = recomputeDividerCountAfterFilter(prevIds, this.refreshDividerCount, nextIds);
    }
    this.setFeedItems(remaining, true);
    if (this.tabId === 'rcmd') {
      HomeRcmdCache.setSessionItems(remaining, this.refreshDividerCount);
      PrefsStore.saveHomeSnapshot(remaining, HomeRcmdCache.snapshotContextKey());
    } else {
      this.sharedItemsCache.set(this.currentCacheKey(), remaining.slice());
    }
    Haptics.soft();
    Toast.ok(msg);
    if (remaining.length < 6 && !this.loadingMore && this.supportsLoadMore()) {
      void this.loadChannel(false, false);
    }
  }

  private handleDividerRefreshClick(): void {
    if (this.refreshInFlight || this.refreshing || this.loading) {
      return;
    }
    Haptics.soft();
    this.topBarTracker.reset(0);
    setTopBarHidden(false);
    setDockHidden(false);
    setShellTabScrolled('0:' + this.scrollKeyTab(), false);
    this.scroller.scrollTo({
      xOffset: 0,
      yOffset: 0,
      animation: { curve: Motion.unifiedElasticScroll }
    });
    void this.loadChannel(true, true);
  }

  @Builder
  refreshDividerBar() {
    Row({ space: 10 }) {
      Row()
        .layoutWeight(1)
        .height(0.5)
        .backgroundColor(this.themeDark ? Tokens.line : Tokens.line)
      Row({ space: 5 }) {
        Text(HOME_REFRESH_DIVIDER_TEXT)
          .fontSize(Tokens.fsCaption)
          .maxFontScale(1.25)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          .maxLines(1)
        SymbolGlyph($r('sys.symbol.arrow_clockwise'))
          .fontSize(13)
          .maxFontScale(1.2)
          .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
      }
      .padding({ left: 14, right: 14, top: 6, bottom: 6 })
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
      Row()
        .layoutWeight(1)
        .height(0.5)
        .backgroundColor(this.themeDark ? Tokens.line : Tokens.line)
    }
    .id('home_rcmd_refresh_divider')
    .position({
      x: 0,
      y: HomeLayoutCalc.dividerY(
        this.dividerAfterIdx,
        this.layoutMode,
        this.feedWidthVp,
        this.feedWinWidthVp,
        this.effectiveFontScale,
        this.playerInfoBoxStyle,
        this.homeCoverAspectRatio
      )
    })
    .width('100%')
    .height(HOME_REFRESH_DIVIDER_HEIGHT_VP)
    .padding(this.gridOuterPadVp() === 0 ? { left: this.pagePadVp(), right: this.pagePadVp() } : 0)
    .alignItems(VerticalAlign.Center)
    .zIndex(this.morphActive ? Math.max(1, 80 - this.dividerAfterIdx) : 0)
    .animation(this.morphActive ? Motion.baseElastic(0, this.animationSpeed) : null)
    .onClick(() => {
      this.handleDividerRefreshClick();
    })
  }

  build() {
    Refresh({ refreshing: $$this.refreshing, refreshingContent: this.hiddenRefreshContent }) {
      Scroll(this.scroller) {
        Column({ space: 10 }) {
          // 顶部导航留白 + 紧跟首行卡片的下拉刷新圆圈（避让悬浮液态玻璃顶栏且不阻断上滑玻璃穿透）
          FloatingRefreshTopSpacer({
            topPadVp: FloatingBarSpec.contentTopPad(this.topInset, this.hasSubBar()),
            refreshing: this.refreshing,
            triggerOffsetVp: PULL_REFRESH_TRIGGER_OFFSET_VP,
            indicatorId: 'home_pull_refresh_' + this.currentCacheKey(),
            controller: this.pullRefreshCtrl
          })

          // 分区页内嵌「热门 / 排行」轻量内联子分类切换条（仅在顶栏未独立切出热门/排行、于分区内直开时呈现，复用 HomeSubChannelRules 单一事实源）
          if (this.isEmbeddedZoneSubStripVisible()) {
            Scroll() {
              Row({ space: 6 }) {
                ForEach(this.embeddedZoneSubOptions(), (opt: HomeSubSpec) => {
                  Text(opt.label)
                    .id('home_zone_inline_sub_' + this.tabId + '_' + opt.key)
                    .fontSize(12)
                    .maxFontScale(1.15)
                    .maxLines(1)
                    .fontWeight(this.isEmbeddedSubSelected(opt) ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(this.isEmbeddedSubSelected(opt) ? this.pal.accentInk : this.pal.fg)
                    .padding({ left: 11, right: 11, top: 6.5, bottom: 6.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.isEmbeddedSubSelected(opt) ? this.pal.accent : Mat.cardBg(this.hdsOn, this.pal))
                    .border(this.isEmbeddedSubSelected(opt) ? { width: 0, color: Color.Transparent } : Mat.cardBorder(this.hdsOn, this.pal))
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      this.switchEmbeddedZoneSub(opt);
                    })
                }, (opt: HomeSubSpec) => 'z_in_sub_' + this.tabId + '_' + opt.key)
              }
              .padding({ left: this.pagePadVp(), right: this.pagePadVp() })
              .alignItems(VerticalAlign.Center)
            }
            .id('home_zone_inline_sub_strip_' + this.tabId)
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
            .align(Alignment.Start)
            .nestedScroll({
              scrollForward: NestedScrollMode.SELF_ONLY,
              scrollBackward: NestedScrollMode.SELF_ONLY
            })
            .onTouch((ev: TouchEvent) => {
              const now: number = Date.now();
              if (ev.type === TouchType.Down || ev.type === TouchType.Move) {
                this.onHeroTouchChange(true, now);
              } else {
                this.onHeroTouchChange(false, now);
              }
            })
            .width('100%')
            .height(36)
          }

          if (this.loading && (this.isBangumiStyle() ? this.bangumis.length === 0 : this.items.length === 0)) {
            Column({ space: 12 }) {
              LoadingProgress()
                .width(34)
                .height(34)
                .color(Tokens.accent)
              Text(this.isBangumiStyle() ? '正在拉取番剧索引...' : '正在拉取精彩视频...')
                .fontSize(Tokens.fsFoot)
                .fontColor(Tokens.dim2)
            }
            .width('100%')
            .padding({ top: 110, bottom: 110 })
            .alignItems(HorizontalAlign.Center)
          } else if (this.tabId === 'live' && this.subIdNum === -1 && this.errorMsg === 'NEED_LOGIN' && this.items.length === 0) {
            EmptyStateView({
              symbol: $r('sys.symbol.person_fill'),
              title: '登录后查看关注 UP 的直播',
              desc: '登录 B 站账号即可查看关注的开播直播间',
              actionLabel: '去登录',
              onAction: () => {
                this.stack.pushPathByName('login', null);
              }
            })
          } else if (this.errorMsg !== '' && (this.isBangumiStyle() ? this.bangumis.length === 0 : this.items.length === 0)) {
            EmptyStateView({
              symbol: $r('sys.symbol.wifi_slash'),
              title: '加载失败',
              desc: this.errorMsg,
              actionLabel: '重试',
              onAction: () => {
                void this.loadChannel(true, true);
              }
            })
          } else if (this.tabId === 'live' && this.subIdNum === -1 && this.hasLoadedOnce && this.items.length === 0) {
            EmptyStateView({
              symbol: $r('sys.symbol.play_video'),
              title: '当前关注的 UP 主暂未开播',
              desc: '关注的 UP 开播后会第一时间显示在这里',
              actionLabel: '刷新看看',
              onAction: () => {
                void this.loadChannel(true, true);
              }
            })
          } else if (this.emptyNotice !== '' && (this.isBangumiStyle() ? this.bangumis.length === 0 : this.items.length === 0)) {
            EmptyStateView({
              symbol: this.emptyNotice === '当前筛选规则隐藏了全部内容'
                ? $r('sys.symbol.funnel')
                : $r('sys.symbol.play_video'),
              title: this.emptyNotice === '当前筛选规则隐藏了全部内容' ? '已隐藏全部内容' : '暂无内容',
              desc: this.emptyNotice,
              actionLabel: '刷新',
              onAction: () => {
                void this.loadChannel(true, true);
              }
            })
          } else if (this.isBangumiStyle()) {
            // 番剧 / 国创 / 纪录片 / 电影 / 电视剧 视窗虚拟化海报网格（长列表仅挂载可见及预加载行；空数据不挂空 Grid 避免预热期触发 AceGrid 0-item 布局告警）
            if (this.bangumis.length > 0 && this.bangumiWindow.endIdx > this.bangumiWindow.startIdx) {
              Column() {
                if (this.bangumiWindow.topSpacerVp > 0) {
                  Blank().height(this.bangumiWindow.topSpacerVp)
                }
                Grid() {
                  ForEach(this.visibleBangumiIndices(), (bIdx: number) => {
                    GridItem() {
                      // 外层独立容器专门承载番剧卡入场绽放 scale/opacity/translate，与内层 clickEffect 彻底隔离（#678 同款全仓收口）
                      Stack() {
                        Column({ space: 5 }) {
                          Stack({ alignContent: Alignment.BottomStart }) {
                            Image(this.bangumis[bIdx].cover)
                              .id('hl_home_bgm_' + this.bangumis[bIdx].seasonId + '_' + this.tabId + '_' + this.effectiveBangumiSeasonType())
                              .width('100%')
                              .aspectRatio(0.74)
                              .objectFit(ImageFit.Cover)
                              .autoResize(true)
                              .draggable(false)
                              .borderRadius(this.homeFeedBox().bangumiCoverRadius)
                              .backgroundColor(Tokens.surface2)
                            if (this.bangumis[bIdx].badge !== '') {
                              Text(this.bangumis[bIdx].badge)
                                .fontSize(10)
                                .maxFontScale(1.15)
                                .maxLines(1)
                                .fontWeight(FontWeight.Medium)
                                .fontColor('#FFFFFF')
                                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                                .borderRadius(6)
                                .backgroundColor(Tokens.accent)
                                .position({ right: 5, top: 5 })
                            }
                            Row({ space: 4 }) {
                              Text(this.bangumis[bIdx].indexShow !== '' ? this.bangumis[bIdx].indexShow : this.bangumis[bIdx].desc)
                                .fontSize(10)
                                .maxFontScale(1.15)
                                .fontColor('#F2FFFFFF')
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .constraintSize({ minWidth: 0 })
                                .layoutWeight(1)
                              if (this.bangumis[bIdx].score !== '') {
                                Text(this.bangumis[bIdx].score)
                                  .fontSize(11)
                                  .maxFontScale(1.15)
                                  .maxLines(1)
                                  .fontWeight(FontWeight.Bold)
                                  .fontColor('#FFB830')
                                  .flexShrink(0)
                              }
                            }
                            .width('100%')
                            .padding({ left: 6, right: 6, top: 14, bottom: 5 })
                            .borderRadius({
                              bottomLeft: this.homeFeedBox().bangumiCoverRadius,
                              bottomRight: this.homeFeedBox().bangumiCoverRadius
                            })
                            .linearGradient({
                              angle: 180,
                              colors: [['#00000000', 0.0], ['#C4000000', 1.0]]
                            })
                          }
                          .width('100%')
                          .clip(true)

                          Text(this.bangumis[bIdx].title)
                            .fontSize(Tokens.fsCaption)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.fg)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .width('100%')
                        }
                        .width('100%')
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                        .onTouch((ev: TouchEvent) => {
                          if (bIdx < this.bangumis.length) {
                            const bm: BangumiCardItem = this.bangumis[bIdx];
                            this.touchPrewarm.handleBangumiTouch(ev, bm.seasonId, bm.epId);
                          }
                        })
                        .onClick(() => {
                          if (bIdx < this.bangumis.length) {
                            const bm: BangumiCardItem = this.bangumis[bIdx];
                            Haptics.tap();
                            this.openBangumi(bm, 'hl_home_bgm_' + bm.seasonId + '_' + this.tabId + '_' + this.effectiveBangumiSeasonType());
                          }
                        })
                      }
                      .width('100%')
                      .animation(null)
                      .opacity((bIdx < Motion.BLOOM_MAX_ITEMS && this.bloomSession > 0 && Motion.isItemEnterAnimEnabled(this.itemEnterAnim) && !this.listEntered) ? 0 : 1)
                      .animation((bIdx < Motion.BLOOM_MAX_ITEMS && this.bloomSession > 0 && Motion.isItemEnterAnimEnabled(this.itemEnterAnim) && this.listEntered)
                        ? Motion.itemEnterOpacityAnim(bIdx * 52, this.motionMode, this.itemEnterAnim, 12, this.animationSpeed)
                        : null)
                      .scale({
                        x: (bIdx < Motion.BLOOM_MAX_ITEMS && this.bloomSession > 0 && Motion.isItemEnterAnimEnabled(this.itemEnterAnim) && !this.listEntered)
                          ? Motion.itemEnterStartScale(this.itemEnterAnim) : 1,
                        y: (bIdx < Motion.BLOOM_MAX_ITEMS && this.bloomSession > 0 && Motion.isItemEnterAnimEnabled(this.itemEnterAnim) && !this.listEntered)
                          ? Motion.itemEnterStartScale(this.itemEnterAnim) : 1
                      })
                      .translate({
                        y: (bIdx < Motion.BLOOM_MAX_ITEMS && this.bloomSession > 0 && Motion.isItemEnterAnimEnabled(this.itemEnterAnim) && !this.listEntered)
                          ? Motion.itemEnterStartLift(this.itemEnterAnim) : 0
                      })
                      .animation((bIdx < Motion.BLOOM_MAX_ITEMS && this.bloomSession > 0 && Motion.isItemEnterAnimEnabled(this.itemEnterAnim) && this.listEntered)
                        ? Motion.itemEnterTransformAnim(bIdx * 52, this.motionMode, this.itemEnterAnim, 12, this.animationSpeed)
                        : null)
                    }
                    .align(Alignment.TopStart)
                  }, (bIdx: number) => bIdx < this.bangumis.length ? ('bgm_' + this.bangumis[bIdx].seasonId + '_' + this.subIdNum) : ('bgm_empty_' + bIdx))
                }
                .id('home_bangumi_grid_' + this.scrollKeyTab() + '_' + String(this.effectiveBangumiSeasonType()))
                .columnsTemplate(columnsTemplateOf(this.bangumiColsCount()))
                .columnsGap(8)
                .rowsGap(12)
                .scrollBar(BarState.Off)
                .enableScrollInteraction(false)
                .clip(false)
                .width('100%')
                if (this.bangumiWindow.bottomSpacerVp > 0) {
                  Blank().height(this.bangumiWindow.bottomSpacerVp)
                }
              }
              .width('100%')
              .padding({ left: this.pagePadVp(), right: this.pagePadVp(), bottom: 12 })
            }
          } else {
            if (this.tabId === 'rcmd' && this.rcmdDegradedHint) {
              Row() {
                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
                    .fontSize(16)
                    .fontColor([Tokens.accent])
                    .flexShrink(0)
                  Text('登录态可能已失效，当前展示访客推荐，点击重新登录恢复个性推荐')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.fg)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.xmark'))
                      .fontSize(13)
                      .fontColor([Tokens.dim2])
                  }
                  .id('home_rcmd_degraded_close_btn')
                  .width(24)
                  .height(24)
                  .borderRadius(12)
                  .flexShrink(0)
                  .onClick(() => {
                    this.rcmdDegradedHint = false;
                  })
                }
                .id('home_rcmd_degraded_banner')
                .width('100%')
                .padding({ left: 12, right: 10, top: 9, bottom: 9 })
                .borderRadius(Tokens.rCard)
                .backgroundColor(Tokens.surface)
                .border({ width: 0.5, color: Tokens.lineSoft })
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                .onClick(() => {
                  this.stack.pushPathByName('login', null);
                })
              }
              .width('100%')
              .padding({ left: this.pagePadVp(), right: this.pagePadVp() })
            }

            // 可选：首页沉浸封面推荐大横幅轮播（独立嵌套滑动 SELF_ONLY + 触控防外层横滑冲突）
            if (this.heroCount() > 0) {
              Column() {
                Swiper() {
                  ForEach(this.heroItems(), (hero: VideoCardItem) => {
                    Stack({ alignContent: Alignment.BottomStart }) {
                      Image(this.resolveHeroCover(hero.cover))
                        .id('hl_home_hero_' + hero.id)
                        .width('100%')
                        .height('100%')
                        .objectFit(ImageFit.Cover)
                        .autoResize(true)
                        .draggable(false)
                        .backgroundColor(Tokens.surface2)
                        .syncLoad(this.resolveHeroCover(hero.cover).startsWith('file://'))
                        .opacity(this.choreoHeroRevealed ? 1 : (LaunchCoverChoreoCoordinator.isItemCoverHidden(hero.id) ? 0 : 1))
                        .onError(() => {
                          this.handleHeroCoverError(hero.cover);
                        })
                      Column({ space: 4 }) {
                        Text(hero.title)
                          .fontSize(Tokens.fsSection)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Row({ space: 6 }) {
                          if (isPortraitVideoCard(hero)) {
                            Text((this.storyAutoVertical || this.storyAutoAllVideos) ? '竖屏·Story' : '竖屏')
                              .fontSize(10)
                              .maxFontScale(1.15)
                              .maxLines(1)
                              .fontWeight(FontWeight.Medium)
                              .fontColor('#FFFFFF')
                              .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                              .borderRadius(4)
                              .backgroundColor('#CCFB7299')
                              .flexShrink(0)
                          }
                          Text(
                            hero.ownerName
                              + (hero.viewCount > 0 ? (' · ' + Format.count(hero.viewCount) + '播放') : '')
                              + (!hero.isLive && hero.danmakuCount > 0 ? (' · ' + Format.count(hero.danmakuCount) + '弹幕') : '')
                          )
                            .fontSize(11.5)
                            .maxFontScale(1.22)
                            .fontColor('#D9FFFFFF')
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .constraintSize({ minWidth: 0 })
                            .layoutWeight(1)
                          VideoCoverMoreButton({
                            item: hero,
                            compact: true,
                            onWatchLater: (v: VideoCardItem) => {
                              this.handleWatchLater(v);
                            },
                            onOpenUp: (v: VideoCardItem) => {
                              this.handleOpenUp(v);
                            },
                            onBlockUp: (v: VideoCardItem) => {
                              this.handleBlockUp(v);
                            },
                            onNotInterested: (v: VideoCardItem, reason: VideoNotInterestedReason) => {
                              this.handleNotInterested(v, reason);
                            }
                          })
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Center)
                      }
                      .width('100%')
                      .padding({ left: 14, right: 14, top: 30, bottom: 26 })
                      .alignItems(HorizontalAlign.Start)
                      .linearGradient({
                        angle: 180,
                        colors: [['#00000000', 0.0], ['#BF000000', 1.0]]
                      })
                      if (this.heroTopLeftPlan(hero).showCharge || this.heroTopLeftPlan(hero).showFollow ||
                        this.heroTopLeftPlan(hero).secondaryBadgeText !== '' ||
                        this.heroCoverPubTimePlan(hero).showOnCover) {
                        Row({ space: 6 }) {
                          Row({ space: 5 }) {
                            if (this.heroTopLeftPlan(hero).showCharge) {
                              ChargeCoverBadge({ compact: false })
                            }
                            if (this.heroTopLeftPlan(hero).showFollow) {
                              Text('已关注')
                                .fontSize(10)
                                .maxFontScale(1.15)
                                .fontWeight(FontWeight.Medium)
                                .fontColor('#FFFFFF')
                                .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
                                .borderRadius(6)
                                .backgroundColor('#CCFB7299')
                                .maxLines(1)
                                .flexShrink(0)
                            }
                            if (this.heroTopLeftPlan(hero).secondaryBadgeText !== '') {
                              Text(this.heroTopLeftPlan(hero).secondaryBadgeText)
                                .fontSize(10)
                                .maxFontScale(1.15)
                                .fontWeight(FontWeight.Medium)
                                .fontColor('#FFFFFF')
                                .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
                                .borderRadius(6)
                                .backgroundColor(this.heroTopLeftPlan(hero).showFollow ? '#B3181A20' : '#CCFB7299')
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .constraintSize({ minWidth: 0 })
                                .flexShrink(1)
                            }
                          }
                          .layoutWeight(1)
                          .constraintSize({ minWidth: 0 })
                          .alignItems(VerticalAlign.Center)
                          .clip(true)

                          if (this.heroCoverPubTimePlan(hero).showOnCover) {
                            CoverPubTimeBadge({
                              text: this.heroCoverPubTimePlan(hero).text,
                              compact: false,
                              largeHero: true
                            })
                          }
                        }
                        .width('100%')
                        .padding({ left: 10, right: 10, top: 10 })
                        .alignItems(VerticalAlign.Center)
                        .position({ x: 0, y: 0 })
                        .hitTestBehavior(HitTestMode.None)
                      }
                    }
                    .width('100%')
                    .height('100%')
                    .borderRadius(this.homeFeedBox().heroBannerRadius)
                    .clip(true)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                    .onTouch((ev: TouchEvent) => {
                      if (!hero.isLive && hero.bvid !== '') {
                        this.touchPrewarm.handleVideoTouch(ev, hero.bvid, hero.cid);
                      }
                    })
                    .gesture(
                      LongPressGesture({ repeat: false, duration: 420 })
                        .onAction(() => {
                          this.lastHeroLongPressAt = Date.now();
                          Haptics.tap();
                          const heroBv: string = hero.bvid !== '' ? hero.bvid : (hero.aid > 0 ? avToBv(hero.aid) : '');
                          VideoDetailPreview.open({
                            item: hero,
                            showFollowBadge: this.tabId === 'rcmd',
                            onPlay: (v: VideoCardItem) => {
                              this.openVideo(v, 'hero_' + heroBv);
                            },
                            onWatchLater: (v: VideoCardItem) => {
                              this.handleWatchLater(v);
                            },
                            onOpenUp: (v: VideoCardItem) => {
                              this.handleOpenUp(v);
                            },
                            onBlockUp: (v: VideoCardItem) => {
                              this.handleBlockUp(v);
                            },
                            onNotInterested: (v: VideoCardItem, reason: VideoNotInterestedReason) => {
                              this.handleNotInterested(v, reason);
                            }
                          });
                        })
                    )
                    .onClick(() => {
                      if ((Date.now() - this.lastHeroSwipeAt) < 380 || (Date.now() - this.lastHeroLongPressAt) < 600) {
                        return;
                      }
                      Haptics.tap();
                      const heroBv: string = hero.bvid !== '' ? hero.bvid : (hero.aid > 0 ? avToBv(hero.aid) : '');
                      HeroTransition.captureForPlayer(
                        this.getUIContext(),
                        'hl_home_hero_' + hero.id,
                        Tokens.rLg,
                        HeroTransition.playerMatchKey(heroBv, hero.roomId)
                      );
                      this.openVideo(hero, 'hero_' + heroBv);
                    })
                  }, (hero: VideoCardItem) => 'hero_' + hero.id)
                }
                .width('100%')
                .height(210)
                .displayCount(this.feedWinWidthVp >= BREAKPOINT_SM_END && this.heroItems().length >= 2 ? 2 : 1)
                .itemSpace(this.feedWinWidthVp >= BREAKPOINT_SM_END && this.heroItems().length >= 2 ? 10 : 0)
                .borderRadius(this.homeFeedBox().heroBannerRadius)
                .clip(true)
                .autoPlay(this.immersiveCoverAutoPlay && this.isActive)
                .interval(4200)
                .loop(true)
                .indicator(true)
                .nestedScroll(SwiperNestedScrollMode.SELF_ONLY)
                .onGestureSwipe(() => {
                  const now: number = Date.now();
                  this.lastHeroSwipeAt = now;
                  this.onHeroTouchChange(true, now);
                })
                .onAnimationStart(() => {
                  this.lastHeroSwipeAt = Date.now();
                })
                .onAnimationEnd(() => {
                  this.onHeroTouchChange(false, Date.now());
                })
              }
              .width('100%')
              .height(210)
              .padding({ left: this.pagePadVp(), right: this.pagePadVp() })
              .onTouch((ev: TouchEvent) => {
                const now: number = Date.now();
                if (ev.type === TouchType.Down || ev.type === TouchType.Move) {
                  this.onHeroTouchChange(true, now);
                } else {
                  this.onHeroTouchChange(false, now);
                }
              })
            }

            // 一镜到底确定性布局画布（渐进分块可视窗 + @Reusable 节点池复用 + 恒定 item.id，兼顾长列表 120Hz 流畅与切列一镜到底飞行）
            if (this.gridCountFast() > 0) {
              Column() {
                Stack({ alignContent: Alignment.TopStart }) {
                  ForEach(this.visibleGridItems(), (item: VideoCardItem) => {
                    MorphVideoCard({
                      item: item,
                      enableFollowBadge: this.tabId === 'rcmd',
                      lookupIndex: this.cbLookupIndex,
                      lookupAppendOrder: this.cbLookupAppendOrder,
                      onOpen: this.cbOnOpen,
                      onWatchLater: this.cbOnWatchLater,
                      onOpenUp: this.cbOnOpenUp,
                      onBlockUp: this.cbOnBlockUp,
                      onNotInterested: this.cbOnNotInterested
                    })
                      .reuseId('morph_video_card')
                      .zIndex(this.morphActive ? Math.max(1, 80 - this.lookupCardIndex(item.id)) : 0)
                  }, (item: VideoCardItem) => item.id)

                  if (this.dividerAfterIdx > 0) {
                    this.refreshDividerBar()
                  }
                }
                .width('100%')
                .height(HomeLayoutCalc.totalHeight(
                  this.gridCountFast(),
                  this.layoutMode,
                  this.feedWidthVp,
                  this.feedWinWidthVp,
                  this.effectiveFontScale,
                  this.dividerAfterIdx,
                  this.playerInfoBoxStyle,
                  this.homeCoverAspectRatio
                ))
                .animation(this.morphActive ? Motion.baseElastic(0, this.animationSpeed) : null)
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
                  if (this.isActive) {
                    const w: number = Number(n.width ?? 0);
                    if (Number.isFinite(w) && w > 0) {
                      this.onFeedWidthMeasure(w);
                    }
                  }
                })
              }
              .width('100%')
              .backgroundColor(this.gridWrapperBg())
              .padding({ left: this.gridOuterPadVp(), right: this.gridOuterPadVp() })
            }

            if (this.currentFooterState(false).kind !== 'hidden') {
              Row() {
                if (this.currentFooterState(false).kind === 'loading') {
                  Row({ space: 8 }) {
                    LoadingProgress().width(16).height(16).color(Tokens.accent)
                    Text(this.currentFooterState(false).text)
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.dim)
                  }
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .transition(Motion.pillFloatTransition(this.animationSpeed))
                } else if (this.currentFooterState(false).kind === 'retry') {
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                      .fontSize(13)
                      .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
                    Text(this.currentFooterState(false).text)
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                  }
                  .id(this.currentLoadMorePillId())
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    this.requestManualLoadMore();
                  })
                } else if (this.currentFooterState(false).kind === 'exhausted') {
                  Text(this.currentFooterState(false).text)
                    .id(this.currentLoadMorePillId())
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                } else {
                  Text(this.currentFooterState(false).text)
                    .id(this.currentLoadMorePillId())
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.surface2)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                    .onClick(() => {
                      this.requestManualLoadMore();
                    })
                }
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 12, bottom: 8 })
            }
          }

          if (this.isBangumiStyle() && this.currentFooterState(true).kind !== 'hidden') {
            Row({ space: 8 }) {
              if (this.currentFooterState(true).kind === 'loading') {
                LoadingProgress().width(18).height(18).color(Tokens.accent)
                Text(this.currentFooterState(true).text).fontSize(Tokens.fsCaption).fontColor(Tokens.dim2)
              } else if (this.currentFooterState(true).kind === 'retry') {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                    .fontSize(13)
                    .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
                  Text(this.currentFooterState(true).text)
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                }
                .id(this.currentLoadMorePillId())
                .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  this.requestManualLoadMore();
                })
              } else if (this.currentFooterState(true).kind === 'exhausted') {
                Text(this.currentFooterState(true).text)
                  .id(this.currentLoadMorePillId())
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
              } else {
                Text(this.currentFooterState(true).text)
                  .id(this.currentLoadMorePillId())
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    this.requestManualLoadMore();
                  })
              }
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 4, bottom: 8 })
          }

          ShellBottomSpacer({
            baseReserveVp: isShellSideRailActive(this.tabletNavMode, this.feedWinWidthVp)
              ? resolveSideRailContentBottomReserveVp(this.bottomInset, 18)
              : resolveDockContentReserveVp(this.bottomInset, Tokens.dockReserve, 18, this.dockBottomOffsetVp),
            baseExtraVp: 18,
            winWidthVp: this.feedWinWidthVp
          })
        }
        .width('100%')
        .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
          const h: number = Number(n.height ?? 0);
          if (Number.isFinite(h) && h > 0) {
            this.scrollContentH = h;
          }
        })
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
        const h: number = Number(n.height ?? 0);
        if (Number.isFinite(h) && h > 160) {
          this.scrollViewportH = h;
          if (this.coldStartExpandTimer < 0 || this.lastScrollY > 2) {
            this.syncViewportWindow(this.lastScrollY, false);
          }
        }
      })
      .onScrollFrameBegin((offset: number, _state: ScrollState): OnScrollFrameBeginHandlerResult => {
        if (shouldTriggerFrameBeginLoadMore(offset, this.lastScrollY, this.scrollViewportH, this.scrollContentH)) {
          this.maybeTriggerBottomLoadMore(this.lastScrollY, true);
        }
        return { offsetRemain: offset };
      })
      .onDidScroll((_xOffset: number, _yOffset: number, scrollState: ScrollState) => {
        const y: number = this.scroller.currentOffset().yOffset;
        if (this.isActive && y > 6 && LaunchCoverChoreoCoordinator.isSessionActive()) {
          LaunchCoverChoreoCoordinator.notifyUserInteracted();
        }
        const isSc: boolean = y > 12;
        if (isSc !== this.lastReportedScrolled) {
          this.lastReportedScrolled = isSc;
          setShellTabScrolled('0:' + this.scrollKeyTab(), isSc);
        }
        const dy: number = y - this.lastScrollY;
        if (this.isActive) {
          const scrollBusy: boolean = scrollState !== ScrollState.Idle;
          if (scrollBusy !== this.lastScrollActiveFlag) {
            this.lastScrollActiveFlag = scrollBusy;
            HomeRcmdCache.setScrollActive(scrollBusy);
          }
          if (dy > 4 && this.refreshing && this.refreshFinishTimer >= 0) {
            this.clearRefreshFinishTimer();
            this.refreshing = false;
          }
          if (y > 16 && this.bloomActive) {
            this.settleBloomImmediately();
          }
        }
        const autoHideActive: boolean = this.isActive && this.shellTab === 0 && (this.topBarAutoHide || this.dockAutoHide);
        if (autoHideActive) {
          const hasData: boolean = this.isBangumiStyle() ? this.bangumis.length > 0 : this.items.length > 0;
          if (!hasData) {
            this.topBarTracker.reset(0);
            if (this.topBarAutoHide) {
              setTopBarHidden(false);
            }
            if (this.dockAutoHide) {
              setDockHidden(false);
            }
          } else {
            const act: number = this.topBarTracker.onScroll(y, this.scrollViewportH, this.scrollContentH, scrollState);
            if (act > 0) {
              if (this.topBarAutoHide) {
                setTopBarHidden(true);
              }
              if (this.dockAutoHide) {
                setDockHidden(true);
              }
            } else if (act < 0) {
              if (this.topBarAutoHide) {
                setTopBarHidden(false);
              }
              if (this.dockAutoHide) {
                setDockHidden(false);
              }
            }
          }
        } else {
          this.topBarTracker.reset(y);
        }
        if (dy > 0) {
          this.maybeTriggerBottomLoadMore(y, false);
        }
        this.lastScrollY = y;
        if (this.isActive && !this.morphActive && shouldRunHomeWindowSyncOnScroll(this.lastWindowSyncY, y)) {
          this.syncViewportWindow(y, false);
        }
        this.maybePrefetchLoadMore(y, dy);
      })
      .onScrollStop(() => {
        const y: number = this.scroller.currentOffset().yOffset;
        this.lastScrollY = y;
        const isSc: boolean = y > 12;
        if (isSc !== this.lastReportedScrolled) {
          this.lastReportedScrolled = isSc;
          setShellTabScrolled('0:' + this.scrollKeyTab(), isSc);
        }
        if (this.lastScrollActiveFlag) {
          this.lastScrollActiveFlag = false;
          HomeRcmdCache.setScrollActive(false);
        }
        this.topBarTracker.resetAccum();
        if (this.isActive && this.shellTab === 0 && y <= 20) {
          setTopBarHidden(false);
          setDockHidden(false);
        }
        if (this.isActive && !this.morphActive) {
          this.syncViewportWindow(y, false);
        }
        this.flushPendingScrollMetaSync();
        this.maybeTriggerBottomLoadMore(y, false);
      })
      .onScrollEdge((edge: Edge) => {
        if (edge === Edge.Top && this.isActive && this.shellTab === 0) {
          this.topBarTracker.reset(0);
          setTopBarHidden(false);
          setDockHidden(false);
          setShellTabScrolled('0:' + this.scrollKeyTab(), false);
          return;
        }
        const hasData: boolean = this.isBangumiStyle() ? this.bangumis.length > 0 : this.items.length > 0;
        if (edge === Edge.Bottom && !this.loadingMore && !this.loading && hasData &&
          this.supportsLoadMore() && this.channelHasMore &&
          !isLoadMoreAutoCooldownActive(Date.now(), this.loadMoreAutoCooldownUntil, false)) {
          void this.loadChannel(false, false);
        }
      })
    }
    .refreshOffset(PULL_REFRESH_TRIGGER_OFFSET_VP)
    .pullToRefresh(true)
    .onOffsetChange((offset: number) => {
      this.pullRefreshCtrl.notifyOffset(offset, PULL_REFRESH_TRIGGER_OFFSET_VP);
    })
    .onStateChange((state: RefreshStatus) => {
      this.pullRefreshCtrl.notifyState(state);
    })
    .onRefreshing(() => {
      if (shouldSuppressDuplicateOnRefreshing(this.refreshInFlight, this.refreshFinishTimer >= 0)) {
        return;
      }
      Haptics.soft();
      this.topBarTracker.reset(0);
      setTopBarHidden(false);
      setDockHidden(false);
      setShellTabScrolled('0:' + this.scrollKeyTab(), false);
      void this.loadChannel(true, true);
    })
    .width('100%')
    .height('100%')
  }
}

/**
 * 首页单频道容器（推荐直挂单画布；热门 / 番剧 / 排行 / 直播以原生 Swiper 承接全部二级子分区）：
 * - 点击任意二级分类控件时，新旧二级页面同屏平滑横滑过渡（与一级分区一致的 120Hz 原生翻页手感），彻底告别白屏与硬切；
 * - 二级 Swiper 禁用手势横滑以保持外层一级分区左右滑动互不抢占，各子分区按需懒加载并独立保活滚动位置。
 */
@Component
export struct HomeChannelPane {
  tabId: string = 'rcmd';
  bridge: HomePaneBridge = new HomePaneBridge();
  sharedItemsCache: Map<string, VideoCardItem[]> = new Map<string, VideoCardItem[]>();
  sharedBangumiCache: Map<number, BangumiCardItem[]> = new Map<number, BangumiCardItem[]>();
  isSwipeClickBlocked: () => boolean = () => false;
  onHeroTouchChange: (active: boolean, at: number) => void = () => {};
  onFeedWidthMeasure: (w: number) => void = () => {};

  @Prop @Watch('onPaneActiveChange') isActive: boolean = false;
  @Prop @Watch('onNearActiveChange') isNearActive: boolean = false;
  @Prop @Watch('onSelectedSubStrChange') selectedSubStr: string = 'popular';
  @Prop @Watch('onSelectedSubNumChange') selectedSubNum: number = 0;
  @StorageLink('shellTab') @Watch('onShellTabChange') shellTab: number = 0;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  @State private activeSubIdx: number = 0;
  @State private activeZoneTid: number = 0;
  @State private paneMounted: boolean = false;
  @State private mountedSubIdxMask: number = 0;
  @State private subSpecs: HomeSubSpec[] = [];

  @StorageLink(StorageKeys.HOME_LIVE_AREA_ORDER_KEY) @Watch('onLiveAreaOrderKeyChange')
  homeLiveAreaOrderKey: string = DEFAULT_LIVE_AREA_ORDER_KEY;
  private subBridges: Map<string, HomePaneBridge> = new Map<string, HomePaneBridge>();
  private zoneSubBridges: Map<number, HomePaneBridge> = new Map<number, HomePaneBridge>();
  private zoneDirScrollToTop: () => void = () => {};
  private subSwiperCtrl: SwiperController = new SwiperController();
  private subSwiperInitIdx: number = 0;
  private subSwiperBuiltIdx: number = 0;
  private subSwiperActualIdx: number = -1;
  private subSwiperDispatchedIdx: number = -1;
  private subSwiperReady: boolean = false;
  private desiredSubStr: string = 'popular';
  private desiredSubNum: number = 0;

  private isZoneHub(): boolean {
    return this.tabId === HOME_TAB_ZONE;
  }

  private liveOrderArg(): Object | null {
    return this.tabId === 'live' ? parseLiveAreaOrderKey(this.homeLiveAreaOrderKey) : null;
  }

  private ensureZoneSubBridge(tid: number): HomePaneBridge {
    const existing: HomePaneBridge | undefined = this.zoneSubBridges.get(tid);
    if (existing !== undefined) {
      return existing;
    }
    const created: HomePaneBridge = new HomePaneBridge();
    this.zoneSubBridges.set(tid, created);
    return created;
  }

  private activeZoneSubBridge(): HomePaneBridge | undefined {
    if (this.activeZoneTid === 0) {
      return undefined;
    }
    return this.zoneSubBridges.get(this.activeZoneTid);
  }

  private handleSelectZoneEntry(tabId: HomeTabId): void {
    const action: ZoneEntryAction = resolveZoneEntryAction(tabId, PrefsStore.settings().homeTabs);
    if (action.kind === 'switch_home_tab') {
      if (action.bangumiType > 0) {
        AppStorage.setOrCreate('homeBangumiType', action.bangumiType);
      }
      AppStorage.setOrCreate('homeActiveTab', action.homeTabId);
      return;
    }
    AppStorage.setOrCreate('homeZoneTid', action.zoneTid);
  }

  private handleSelectZonePgcSeason(seasonType: number): void {
    const targetId: HomeTabId = seasonType === 1 ? HOME_TAB_BANGUMI : makePgcTabId(seasonType);
    this.handleSelectZoneEntry(targetId);
  }

  private bindZoneHubBridge(): void {
    this.bridge.bindEnsureLoaded((triggerBloom: boolean) => {
      const wasPaneMounted: boolean = this.paneMounted;
      this.mountPaneNow();
      if (this.activeZoneTid !== 0) {
        const b: HomePaneBridge = this.ensureZoneSubBridge(this.activeZoneTid);
        if (wasPaneMounted) {
          b.ensureLoaded(triggerBloom);
        } else {
          b.pendingEnsureLoad = true;
          b.pendingEnsureBloom = triggerBloom;
        }
      }
    });
    this.bridge.scrollToTop = (andRefresh: boolean) => {
      if (this.activeZoneTid === 0) {
        this.zoneDirScrollToTop();
        return;
      }
      const b: HomePaneBridge | undefined = this.activeZoneSubBridge();
      if (b !== undefined) {
        b.scrollToTop(andRefresh);
      }
    };
    this.bridge.refresh = (triggerBloom: boolean) => {
      const b: HomePaneBridge | undefined = this.activeZoneSubBridge();
      if (b !== undefined) {
        b.refresh(triggerBloom);
      }
    };
    this.bridge.onAuthRefresh = () => {
      this.zoneSubBridges.forEach((b: HomePaneBridge) => {
        b.onAuthRefresh();
      });
    };
    this.bridge.bindSubSwitchHandlers(
      (_next: string) => {},
      (next: number) => {
        if (Number.isFinite(next)) {
          const clean: number = Math.floor(next);
          if (this.activeZoneTid !== clean) {
            this.activeZoneTid = clean;
            setTopBarHidden(false);
            setDockHidden(false);
          }
        }
      }
    );
    this.bridge.isMorphArmed = () => {
      const b: HomePaneBridge | undefined = this.activeZoneSubBridge();
      return b !== undefined ? b.isMorphArmed() : true;
    };
    this.bridge.armMorphPreFrame = () => {
      const b: HomePaneBridge | undefined = this.activeZoneSubBridge();
      if (b !== undefined) {
        b.armMorphPreFrame();
      }
    };
    this.bridge.disarmMorph = () => {
      this.zoneSubBridges.forEach((b: HomePaneBridge) => {
        b.disarmMorph();
      });
    };
    this.bridge.prepareLayoutMorph = (nextLayout: string) => {
      const b: HomePaneBridge | undefined = this.activeZoneSubBridge();
      if (b !== undefined) {
        b.prepareLayoutMorph(nextLayout);
      }
    };
    this.bridge.syncAfterLayoutMorph = () => {
      const b: HomePaneBridge | undefined = this.activeZoneSubBridge();
      if (b !== undefined) {
        b.syncAfterLayoutMorph();
      }
    };
    this.bridge.captureWinWidthAnchor = (prevWinW: number, prevFeedW: number, nextWinW: number) => {
      const b: HomePaneBridge | undefined = this.activeZoneSubBridge();
      if (b !== undefined) {
        b.captureWinWidthAnchor(prevWinW, prevFeedW, nextWinW);
      }
    };
    this.bridge.restoreWinWidthAnchor = () => {
      const b: HomePaneBridge | undefined = this.activeZoneSubBridge();
      if (b !== undefined) {
        b.restoreWinWidthAnchor();
      }
    };
  }

  private mountPaneNow(): void {
    if (this.subSpecs.length > 0) {
      const nextMask: number = markHomeSubMountedMask(this.mountedSubIdxMask, this.activeSubIdx);
      if (nextMask !== this.mountedSubIdxMask) {
        this.mountedSubIdxMask = nextMask;
      }
      if (!this.paneMounted) {
        this.subSwiperBuiltIdx = this.activeSubIdx;
        this.subSwiperInitIdx = this.activeSubIdx;
      }
    }
    if (!this.paneMounted) {
      this.paneMounted = true;
    }
  }

  private onNearActiveChange(): void {
    if (this.isNearActive) {
      this.mountPaneNow();
    }
  }

  aboutToAppear(): void {
    this.subSpecs = subSpecsForTab(this.tabId, this.liveOrderArg());
    this.desiredSubStr = this.selectedSubStr;
    this.desiredSubNum = this.selectedSubNum;
    this.paneMounted = false;
    this.bridge.bindPaneWakeup(() => {
      this.mountPaneNow();
    });
    if (this.isZoneHub()) {
      const pendingNum: number | undefined = this.bridge.pendingSubNum;
      this.bridge.pendingSubNum = undefined;
      this.activeZoneTid = (pendingNum !== undefined && Number.isFinite(pendingNum))
        ? Math.floor(pendingNum)
        : Math.floor(this.selectedSubNum);
      this.bindZoneHubBridge();
      if (shouldMountHomeChannelPane(this.isActive, this.isNearActive)) {
        this.mountPaneNow();
      }
      return;
    }
    if (this.subSpecs.length > 0) {
      const resolved: InitialHomeSubResolution = resolveInitialHomeSubSelection(
        this.tabId,
        this.selectedSubStr,
        this.selectedSubNum,
        this.bridge.pendingSubStr,
        this.bridge.pendingSubNum,
        this.liveOrderArg()
      );
      this.bridge.pendingSubStr = undefined;
      this.bridge.pendingSubNum = undefined;
      this.desiredSubStr = resolved.subStr;
      this.desiredSubNum = resolved.subNum;
      this.activeSubIdx = resolved.index;
      this.subSwiperInitIdx = resolved.index;
      this.subSwiperBuiltIdx = resolved.index;
      this.subSwiperActualIdx = -1;
      this.subSwiperDispatchedIdx = -1;
      this.subSwiperReady = false;
      this.mountedSubIdxMask = markHomeSubMountedMask(0, resolved.index);
      for (let i = 0; i < this.subSpecs.length; i++) {
        this.ensureSubBridge(this.subSpecs[i].key);
      }
      this.bindCompositeBridge();
      if (shouldMountHomeChannelPane(this.isActive, this.isNearActive)) {
        this.mountPaneNow();
      }
      return;
    }
    if (shouldMountHomeChannelPane(this.isActive, this.isNearActive)) {
      this.mountPaneNow();
    }
  }

  aboutToDisappear(): void {
    this.subSwiperReady = false;
    this.subSwiperActualIdx = -1;
    this.subSwiperDispatchedIdx = -1;
    this.bridge.unbindPaneWakeup();
    if (this.isZoneHub() || this.subSpecs.length > 0) {
      this.bridge.unbindEnsureLoaded();
      this.bridge.unbindSubSwitchHandlers();
    }
  }

  private ensureSubBridge(key: string): HomePaneBridge {
    const existing: HomePaneBridge | undefined = this.subBridges.get(key);
    if (existing !== undefined) {
      return existing;
    }
    const created: HomePaneBridge = new HomePaneBridge();
    this.subBridges.set(key, created);
    return created;
  }

  private activeSubBridge(): HomePaneBridge | undefined {
    if (this.activeSubIdx < 0 || this.activeSubIdx >= this.subSpecs.length) {
      return undefined;
    }
    return this.subBridges.get(this.subSpecs[this.activeSubIdx].key);
  }

  private onSelectedSubStrChange(): void {
    this.desiredSubStr = this.selectedSubStr;
    if (this.subSpecs.length > 0 && this.tabId === 'hot') {
      this.applySubChannelSync(this.desiredSubStr, this.desiredSubNum, true);
    }
  }

  private onSelectedSubNumChange(): void {
    this.desiredSubNum = this.selectedSubNum;
    if (this.isZoneHub()) {
      const clean: number = Math.floor(this.selectedSubNum);
      if (this.activeZoneTid !== clean) {
        this.activeZoneTid = clean;
        setTopBarHidden(false);
        setDockHidden(false);
      }
      return;
    }
    if (this.subSpecs.length > 0 && this.tabId !== 'hot') {
      this.applySubChannelSync(this.desiredSubStr, this.desiredSubNum, true);
    }
  }

  private onLiveAreaOrderKeyChange(): void {
    if (this.tabId !== 'live') {
      return;
    }
    const orderArg: Object | null = this.liveOrderArg();
    const nextSpecs: HomeSubSpec[] = subSpecsForTab('live', orderArg);
    this.subSpecs = nextSpecs;
    const nextIdx: number = resolveHomeSubIndex('live', '', this.desiredSubNum, orderArg);
    this.activeSubIdx = nextIdx;
    this.subSwiperInitIdx = nextIdx;
    this.subSwiperBuiltIdx = nextIdx;
    this.subSwiperDispatchedIdx = -1;
    this.subSwiperActualIdx = -1;
    this.mountedSubIdxMask = markHomeSubMountedMask(0, nextIdx);
    const validKeys: Set<string> = new Set<string>();
    for (let i = 0; i < nextSpecs.length; i++) {
      validKeys.add(nextSpecs[i].key);
      this.ensureSubBridge(nextSpecs[i].key);
    }
    const staleKeys: string[] = [];
    this.subBridges.forEach((_bridge: HomePaneBridge, key: string) => {
      if (!validKeys.has(key)) {
        staleKeys.push(key);
      }
    });
    for (let i = 0; i < staleKeys.length; i++) {
      this.subBridges.delete(staleKeys[i]);
    }
    if (this.paneMounted) {
      this.reconcileActiveSub(false);
    }
  }

  private onPaneActiveChange(): void {
    if (shouldMountHomeChannelPane(this.isActive, this.paneMounted) && !this.paneMounted) {
      this.mountPaneNow();
    }
    if (this.subSpecs.length > 0 && this.isActive) {
      this.reconcileActiveSub(false);
    }
  }

  private onShellTabChange(): void {
    if (this.subSpecs.length > 0 && this.shellTab === 0 && this.isActive) {
      this.reconcileActiveSub(false);
    }
  }

  private reconcileActiveSub(allowAnimate: boolean): void {
    this.applySubChannelSync(this.desiredSubStr, this.desiredSubNum, allowAnimate);
  }

  private applySubChannelSync(targetSubStr: string, targetSubNum: number, allowAnimate: boolean): void {
    const plan: HomeSubSyncPlan = resolveHomeSubChannelSyncPlan({
      tabId: this.tabId,
      selectedSubStr: targetSubStr,
      selectedSubNum: targetSubNum,
      currentActiveSubIdx: this.activeSubIdx,
      dispatchedSwiperIdx: this.subSwiperDispatchedIdx,
      actualSwiperIdx: this.subSwiperActualIdx,
      swiperReady: this.subSwiperReady,
      paneActive: this.isActive,
      shellVisible: this.shellTab === 0,
      allowAnimate: allowAnimate,
      liveAreaOrder: this.liveOrderArg()
    });
    if (plan.targetIdx < 0) {
      return;
    }
    const wasSubMounted: boolean = this.paneMounted && isHomeSubIndexMounted(this.mountedSubIdxMask, plan.targetIdx, this.activeSubIdx);
    const nextMask: number = markHomeSubMountedMask(this.mountedSubIdxMask, plan.targetIdx);
    if (nextMask !== this.mountedSubIdxMask) {
      this.mountedSubIdxMask = nextMask;
    }
    if (plan.subChanged) {
      this.activeSubIdx = plan.targetIdx;
    }
    if (this.subSwiperInitIdx !== plan.targetIdx) {
      this.subSwiperInitIdx = plan.targetIdx;
    }
    if (plan.shouldResetBars) {
      setTopBarHidden(false);
      setDockHidden(false);
    }
    if (plan.shouldEnsureLoaded) {
      this.mountPaneNow();
      const targetBridge: HomePaneBridge | undefined = this.subBridges.get(plan.targetKey);
      if (targetBridge !== undefined) {
        if (wasSubMounted) {
          targetBridge.ensureLoaded(false);
        } else {
          targetBridge.pendingEnsureLoad = true;
          targetBridge.pendingEnsureBloom = false;
        }
      }
    }
    if (plan.needsSwiperSync) {
      const animMode: SwiperAnimationMode = plan.animMode === 'none'
        ? SwiperAnimationMode.NO_ANIMATION
        : (plan.animMode === 'fast'
          ? SwiperAnimationMode.FAST_ANIMATION
          : SwiperAnimationMode.DEFAULT_ANIMATION);
      try {
        this.subSwiperCtrl.changeIndex(plan.targetIdx, animMode);
        this.subSwiperDispatchedIdx = plan.markDispatched ? plan.targetIdx : -1;
      } catch (_e) {
        this.subSwiperDispatchedIdx = -1;
      }
    } else if (!this.subSwiperReady) {
      this.subSwiperDispatchedIdx = -1;
    }
  }

  private bindCompositeBridge(): void {
    this.bridge.bindEnsureLoaded((triggerBloom: boolean) => {
      const wasPaneMounted: boolean = this.paneMounted;
      const wasSubMounted: boolean = wasPaneMounted &&
        isHomeSubIndexMounted(this.mountedSubIdxMask, this.activeSubIdx, this.activeSubIdx);
      this.mountPaneNow();
      const b: HomePaneBridge | undefined = this.activeSubBridge();
      if (b !== undefined) {
        if (wasPaneMounted && wasSubMounted) {
          b.ensureLoaded(triggerBloom);
        } else {
          b.pendingEnsureLoad = true;
          b.pendingEnsureBloom = triggerBloom;
        }
      }
    });
    this.bridge.scrollToTop = (andRefresh: boolean) => {
      const b: HomePaneBridge | undefined = this.activeSubBridge();
      if (b !== undefined) {
        b.scrollToTop(andRefresh);
      }
    };
    this.bridge.refresh = (triggerBloom: boolean) => {
      const b: HomePaneBridge | undefined = this.activeSubBridge();
      if (b !== undefined) {
        b.refresh(triggerBloom);
      }
    };
    this.bridge.onAuthRefresh = () => {
      this.subBridges.forEach((b: HomePaneBridge) => {
        b.onAuthRefresh();
      });
    };
    this.bridge.bindSubSwitchHandlers(
      (next: string) => {
        if (next !== '') {
          this.desiredSubStr = next;
          this.applySubChannelSync(next, this.desiredSubNum, true);
        }
      },
      (next: number) => {
        if (Number.isFinite(next)) {
          this.desiredSubNum = next;
          this.applySubChannelSync(this.desiredSubStr, next, true);
        }
      }
    );
    this.bridge.isMorphArmed = () => {
      const b: HomePaneBridge | undefined = this.activeSubBridge();
      return b !== undefined ? b.isMorphArmed() : true;
    };
    this.bridge.armMorphPreFrame = () => {
      const b: HomePaneBridge | undefined = this.activeSubBridge();
      if (b !== undefined) {
        b.armMorphPreFrame();
      }
    };
    this.bridge.disarmMorph = () => {
      this.subBridges.forEach((b: HomePaneBridge) => {
        b.disarmMorph();
      });
    };
    this.bridge.prepareLayoutMorph = (nextLayout: string) => {
      const activeKey: string = (this.activeSubIdx >= 0 && this.activeSubIdx < this.subSpecs.length)
        ? this.subSpecs[this.activeSubIdx].key
        : '';
      this.subBridges.forEach((b: HomePaneBridge, k: string) => {
        if (k !== activeKey) {
          b.disarmMorph();
        }
      });
      const active: HomePaneBridge | undefined = this.activeSubBridge();
      if (active !== undefined) {
        active.prepareLayoutMorph(nextLayout);
      }
    };
    this.bridge.syncAfterLayoutMorph = () => {
      const b: HomePaneBridge | undefined = this.activeSubBridge();
      if (b !== undefined) {
        b.syncAfterLayoutMorph();
      }
    };
    this.bridge.captureWinWidthAnchor = (prevWinW: number, prevFeedW: number, nextWinW: number) => {
      const b: HomePaneBridge | undefined = this.activeSubBridge();
      if (b !== undefined) {
        b.captureWinWidthAnchor(prevWinW, prevFeedW, nextWinW);
      }
    };
    this.bridge.restoreWinWidthAnchor = () => {
      const b: HomePaneBridge | undefined = this.activeSubBridge();
      if (b !== undefined) {
        b.restoreWinWidthAnchor();
      }
    };
  }

  build() {
    Stack() {
      if (this.paneMounted) {
        if (this.isZoneHub()) {
          if (this.activeZoneTid === 0) {
            HomeZoneDirectoryView({
              isActive: this.isActive,
              onSelectVideoZone: (tid: number) => {
                AppStorage.setOrCreate('homeZoneTid', tid);
              },
              onSelectPgcSeason: (seasonType: number) => {
                this.handleSelectZonePgcSeason(seasonType);
              },
              onSelectZoneEntry: (tabId: HomeTabId) => {
                this.handleSelectZoneEntry(tabId);
              },
              onBindScrollToTop: (fn: () => void) => {
                this.zoneDirScrollToTop = fn;
              }
            })
          } else {
            ForEach([this.activeZoneTid], (tid: number) => {
              HomeFeedCanvas({
                tabId: isZoneHotTid(tid)
                  ? HOME_TAB_HOT
                  : (isZoneRankTid(tid)
                    ? HOME_TAB_RANK
                    : (tid > 0 ? makeZoneTabId(tid) : (tid === -1 ? HOME_TAB_BANGUMI : makePgcTabId(-tid)))),
                initialSubStr: 'popular',
                initialSubNum: (isZoneHotTid(tid) || isZoneRankTid(tid)) ? 0 : Math.abs(tid),
                forceHasSubBar: true,
                scrollKeyTabId: HOME_TAB_ZONE,
                isActive: this.isActive,
                bridge: this.ensureZoneSubBridge(tid),
                sharedItemsCache: this.sharedItemsCache,
                sharedBangumiCache: this.sharedBangumiCache,
                isSwipeClickBlocked: this.isSwipeClickBlocked,
                onHeroTouchChange: this.onHeroTouchChange,
                onFeedWidthMeasure: this.onFeedWidthMeasure
              })
            }, (tid: number) => 'home_zone_sub_' + String(tid))
          }
        } else if (this.subSpecs.length === 0) {
          HomeFeedCanvas({
            tabId: this.tabId,
            initialSubStr: this.selectedSubStr,
            initialSubNum: this.selectedSubNum,
            isActive: this.isActive,
            bridge: this.bridge,
            sharedItemsCache: this.sharedItemsCache,
            sharedBangumiCache: this.sharedBangumiCache,
            isSwipeClickBlocked: this.isSwipeClickBlocked,
            onHeroTouchChange: this.onHeroTouchChange,
            onFeedWidthMeasure: this.onFeedWidthMeasure
          })
        } else {
          Swiper(this.subSwiperCtrl) {
            ForEach(this.subSpecs, (spec: HomeSubSpec, idx: number) => {
              Stack() {
                if (isHomeSubIndexMounted(this.mountedSubIdxMask, idx, this.activeSubIdx)) {
                  HomeFeedCanvas({
                    tabId: this.tabId,
                    initialSubStr: spec.strId,
                    initialSubNum: spec.numId,
                    liveParentAreaId: spec.liveParentId !== undefined ? spec.liveParentId : 0,
                    liveAreaId: spec.liveAreaId !== undefined ? spec.liveAreaId : 0,
                    isActive: this.isActive && this.activeSubIdx === idx,
                    bridge: this.ensureSubBridge(spec.key),
                    sharedItemsCache: this.sharedItemsCache,
                    sharedBangumiCache: this.sharedBangumiCache,
                    isSwipeClickBlocked: this.isSwipeClickBlocked,
                    onHeroTouchChange: this.onHeroTouchChange,
                    onFeedWidthMeasure: this.onFeedWidthMeasure
                  })
                }
              }
              .width('100%')
              .height('100%')
            }, (spec: HomeSubSpec) => 'home_sub_' + this.tabId + '_' + spec.key)
          }
          .index(this.subSwiperInitIdx)
          .loop(false)
          .indicator(false)
          .cachedCount(1)
          .effectMode(EdgeEffect.Spring)
          .duration(Motion.swiperDuration(330, this.animationSpeed))
          .curve(Motion.swiperSpringFor(this.animationSpeed))
          .disableSwipe(true)
          .onAnimationStart(() => {
            Motion.beginTransitionPriority('home_sub_swiper', Motion.swiperPriorityHoldMs(this.animationSpeed));
          })
          .onAnimationEnd(() => {
            Motion.endTransitionPriority('home_sub_swiper');
          })
          .onAppear(() => {
            this.subSwiperReady = true;
            if (this.subSwiperActualIdx < 0) {
              this.subSwiperActualIdx = this.subSwiperBuiltIdx;
              this.subSwiperDispatchedIdx = this.subSwiperBuiltIdx;
            }
            this.reconcileActiveSub(false);
          })
          .onChange((idx: number) => {
            this.subSwiperActualIdx = idx;
            this.subSwiperDispatchedIdx = idx;
            this.subSwiperInitIdx = idx;
          })
          .width('100%')
          .height('100%')
        }
      }
    }
    .width('100%')
    .height('100%')
  }
}
