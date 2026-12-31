import { resolveListColumns, resolvePagePad } from '../../common/Adaptive';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { BiliLinkNavigator } from '../../common/BiliLinkNavigator';
import { parseBiliLink, ParsedBiliLink } from '../../common/BiliLinkParser';
import {
  EmptyStateView,
  FloatingBarSpec,
  FloatingTextPill,
  GlassSymbolButton,
  TOP_BAR_MASK_DEFAULT,
  TopBarMaskStyle,
  TopGradientBlurBackdrop
} from '../../common/Chrome';
import { FollowedUpLabel } from '../../common/FollowedUpLabel';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroPlayerHandler, HeroRectVp, HeroSearchSnapshot, HeroTransition } from '../../common/HeroTransition';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { GLASS_STRENGTH_DEFAULT, GLASS_TOP_BAR_ON_DEFAULT, Mat, resolveRegionGlassActive } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import {
  isBottomAudioMiniBarOccupying,
  resolveSubPageBottomReserveVp
} from '../../common/SafeAreaReservePolicy';
import { VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { openWhisperChatWithGuard } from '../../common/WhisperEntryHelper';
import { canShowWhisperEntry } from '../../common/WhisperEntryRules';
import {
  ArticleDetailRouteParam,
  BangumiCardItem,
  PlayerRouteParam,
  SearchArticleItem,
  SearchUpItem,
  UpSpaceRouteParam,
  VideoCardItem
} from '../../common/Types';
import { BiliFeedApi, SearchArticlesResult, SearchResultBundle } from '../../core/api/BiliFeedApi';
import { mergeUniqueSearchVideos } from '../../core/api/BiliSearchGrpcCodec';
import { BiliUserApi, RelationActionResult } from '../../core/api/BiliUserApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { avToBv } from '../../core/net/Md5';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { BlockUserCoordinator } from '../../core/filter/BlockUserCoordinator';
import { WidgetSyncBridge } from '../../widget/WidgetSyncBridge';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  applyVideoNotInterested,
  filterListAfterNotInterested,
  VideoCardView,
  VideoNotInterestedReason
} from '../home/VideoCardView';
import {
  VideoListBoxLayout,
  resolveVideoListBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';
import {
  buildSearchLandingResetPlan,
  isStaleSearchResponse,
  resolveInitialSearchLandingVisited,
  resolveSearchBackAction,
  SearchBackAction,
  SearchBackState,
  SearchLandingResetPlan
} from './SearchBackRules';
import {
  computeSearchHistoryTextMaxWidth,
  resolveHistoryEditModeAfterMutation,
  SearchHistoryUpdateResult,
  shouldSuppressHistoryTapAfterLongPress
} from './SearchHistoryHelpers';
import { SearchHistorySheetContent } from './SearchHistorySheet';
import {
  DEFAULT_SEARCH_LANDING_ORDER,
  DEFAULT_SEARCH_LANDING_ORDER_KEY,
  normalizeSearchLandingOrder,
  parseSearchLandingOrderKey,
  resolveVisibleSearchLandingSections,
  SEARCH_SECTION_DISCOVER,
  SEARCH_SECTION_HISTORY,
  SEARCH_SECTION_HOT,
  SearchLandingSectionId
} from './SearchLandingConfig';
import { SearchLandingOrderSheetContent } from './SearchLandingOrderSheet';
import { SearchHotItemRow, SearchHotRankingSheetContent } from './SearchHotRankingSheet';
import {
  hasMoreSearchHotItems,
  resolveSearchHotQuery,
  SEARCH_HOT_FULL_LIMIT,
  SEARCH_HOT_PREVIEW_LIMIT,
  SearchHotItem,
  shouldAutoRefreshFullHotRanking,
  sliceSearchHotPreview
} from './SearchHotRules';
import { SearchFeaturedUpCard } from './SearchFeaturedUpCard';
import {
  EMPTY_FEATURED_UP_DECISION,
  FeaturedUpDecision,
  resolveFeaturedSearchUp,
  shouldPlaceFeaturedUpBeforeBangumi
} from './SearchFeaturedUpRules';
import { SearchArticleCard } from './SearchArticleCard';
import {
  SEARCH_ARTICLE_CATEGORIES,
  SEARCH_ARTICLE_CATEGORY_DEFAULT,
  SEARCH_ARTICLE_ORDER_DEFAULT,
  SEARCH_ARTICLE_ORDERS,
  SearchArticleCategoryOption,
  SearchArticleOrderOption,
  buildSearchArticleDetailParam,
  mergeUniqueSearchArticles,
  normalizeSearchArticleCategoryId,
  normalizeSearchArticleOrder,
  resolveSearchArticleTabDesc,
  shouldAutoLoadSearchArticlesOnTabSelect
} from './SearchArticleRules';

const SEARCH_TABS: SegmentOption[] = [
  { id: 'video', label: '视频' },
  { id: 'bangumi', label: '番剧' },
  { id: 'live', label: '直播' },
  { id: 'up', label: 'UP 主' },
  { id: 'article', label: '专栏' }
];

const VIDEO_ORDERS: SegmentOption[] = [
  { id: 'totalrank', label: '综合' },
  { id: 'click', label: '最多播放' },
  { id: 'pubdate', label: '最新发布' },
  { id: 'dm', label: '最多弹幕' },
  { id: 'stow', label: '最多收藏' }
];

const VIDEO_DURATIONS: SegmentOption[] = [
  { id: '0', label: '全部时长' },
  { id: '1', label: '10分以下' },
  { id: '2', label: '10-30分' },
  { id: '3', label: '30-60分' },
  { id: '4', label: '60分以上' }
];

/**
 * 聚合搜索页（全面对齐 PiliPlus）：
 * - 支持直接输入 BV 号 / AV 号 / ss 番剧号 / ep 剧集号 / bilibili.com 链接直达播放；
 * - 实时搜索联想建议、热搜词、搜索发现、本地历史；
 * - 五大结果页签（视频 / 番剧 / 直播 / UP 主 / 专栏），视频支持 5 档排序 + 5 档时长筛选，专栏支持 5 档排序 + 分区筛选与触底分页。
 */
@Component
export struct SearchPage {
  @Consume('stack') stack: NavPathStack;
  @Prop initialKeyword: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_TOP_BAR_ON) glassTopBarOn: boolean = GLASS_TOP_BAR_ON_DEFAULT;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('hideSearchDiscover') @Watch('onSearchDisplayPrefChange') hideDiscover: boolean = false;
  @StorageLink('hideSearchHot') @Watch('onSearchDisplayPrefChange') hideHot: boolean = false;
  @StorageLink(StorageKeys.SEARCH_LANDING_ORDER_KEY) @Watch('onSearchLandingOrderKeyChange') searchLandingOrderKey: string =
    DEFAULT_SEARCH_LANDING_ORDER_KEY;
  @StorageLink('themeBg') themeBg: string = Tokens.bg;
  @StorageLink('searchResultImmersive') searchResultImmersive: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('audioActive') audioActive: boolean = false;
  @StorageLink('audioPlayerSheetOpen') audioPlayerSheetOpen: boolean = false;
  @StorageLink('audioMiniRightMode') audioMiniRightMode: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  @State private query: string = '';
  @State private searchedKeyword: string = '';
  @State private correctedKeyword: string = '';
  @State private forceOriginalQuery: boolean = false;
  @State private searchHasMore: boolean = true;
  @State private activeTab: string = 'video';
  @State private videoOrder: string = 'totalrank';
  @State private videoDuration: number = 0;
  @State private articleOrder: string = SEARCH_ARTICLE_ORDER_DEFAULT;
  @State private articleCategoryId: number = SEARCH_ARTICLE_CATEGORY_DEFAULT;
  @State private suggestions: string[] = [];
  @State private discoverWords: string[] = [];
  @State private discoverRefreshing: boolean = false;
  @State private discoverSpinAngle: number = 0;
  @State private hotItems: SearchHotItem[] = [];
  @State private hotRefreshing: boolean = false;
  @State private hotSpinAngle: number = 0;
  @State private hotRankingSheetOpen: boolean = false;
  @State private autoFocusInput: boolean = false;
  @State private history: string[] = [];
  @State private historyEditMode: boolean = false;
  @State private historyActionSheetOpen: boolean = false;
  @State private actionHistoryTarget: string = '';
  @State private landingOrder: SearchLandingSectionId[] = DEFAULT_SEARCH_LANDING_ORDER.slice();
  @State private orderSheetOpen: boolean = false;
  @State @Watch('syncVideoDataSource') private videos: VideoCardItem[] = [];
  @State @Watch('syncBangumiDataSource') private bangumis: BangumiCardItem[] = [];
  @State @Watch('syncLiveDataSource') private lives: VideoCardItem[] = [];
  @State @Watch('syncUpDataSource') private ups: SearchUpItem[] = [];
  @State @Watch('syncArticleDataSource') private articles: SearchArticleItem[] = [];
  @State private articlesLoaded: boolean = false;
  @State private articleLoading: boolean = false;
  @State private articleLoadingMore: boolean = false;
  @State private articleHasMore: boolean = false;
  @State private articleTotalCount: number = 0;
  @State private articleErrorMsg: string = '';
  @State private featuredUpDecision: FeaturedUpDecision = EMPTY_FEATURED_UP_DECISION;
  @State private followBusyMid: number = 0;
  @State private searched: boolean = false;
  @State private loading: boolean = false;
  @State private errorMsg: string = '';
  @State private filterBarOpen: boolean = false;
  @State private tabPopupOpen: boolean = false;
  @State @Watch('syncVideoDataSource') private includeKw: string = '';
  @State @Watch('syncVideoDataSource') private excludeKw: string = '';
  @State private immersiveHeaderH: number = 0;
  // 底部搜索圆钮一镜到底弹出扩充转场态（仅在 PUSH/POP 约 300ms 转场期间激活，驻留期零额外开销）
  @State private heroActive: boolean = false;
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
  @State private heroTopBarOpacity: number = 1;
  @State private heroTopBarTy: number = 0;
  @State private heroTopBarScale: number = 1;

  @StorageLink('upRemarkRev') @Watch('onUpRemarkRevChange') upRemarkRev: number = 0;
  @StorageLink(StorageKeys.FOLLOW_UP_REV) followUpRev: number = 0;
  @StorageLink(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP) titleBtnRightReserveVp: number = 0;
  private navDestId: string = '';
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('search');
  private readonly shortcutId: string = KeyboardShortcuts.allocId('search');
  private ownStackIndex: number = -1;
  private heroSource: HeroSearchSnapshot | null = null;
  private heroHandlerObj: HeroPlayerHandler | null = null;
  private heroPushDoneFn: (() => void) | null = null;
  private heroPopDoneFn: (() => void) | null = null;
  private heroPushStarted: boolean = false;
  private heroPushRunning: boolean = false;
  private heroGuardTimer: number = -1;
  private heroFallbackTimer: number = -1;
  private backPopTimer: number = -1;
  private pendingBackPop: boolean = false;
  private pageShown: boolean = false;
  private pageDisposed: boolean = false;
  private enteredFromLanding: boolean = true;
  private searchReqSeq: number = 0;
  private discoverRefreshIdx: number = 0;
  private discoverReqSeq: number = 0;
  private hotReqSeq: number = 0;
  private focusAfterHero: boolean = false;
  private rootBoxW: number = 0;
  private rootBoxH: number = 0;
  private pageNum: number = 1;
  private searchNextCursor: string = '';
  private articlePageNum: number = 1;
  private articleReqSeq: number = 0;
  private articleLoadedKeyword: string = '';
  private articleLoadedOrder: string = SEARCH_ARTICLE_ORDER_DEFAULT;
  private articleLoadedCategoryId: number = SEARCH_ARTICLE_CATEGORY_DEFAULT;
  private filterBarScroller: Scroller = new Scroller();
  private articleFilterBarScroller: Scroller = new Scroller();
  private suggestTimer: number = -1;
  private focusTimer: number = -1;
  private focusFallbackTimer: number = -1;
  private fillFocusTimer: number = -1;
  private lastHistoryLongPressAt: number = 0;
  private closedHistorySheetOpts: SheetOptions | null = null;
  private closedOrderSheetOpts: SheetOptions | null = null;
  private closedHotRankingSheetOpts: SheetOptions | null = null;
  private readonly videoDataSource: ArrayDataSource<VideoCardItem> = new ArrayDataSource<VideoCardItem>();
  private readonly bangumiDataSource: ArrayDataSource<BangumiCardItem> = new ArrayDataSource<BangumiCardItem>();
  private readonly liveDataSource: ArrayDataSource<VideoCardItem> = new ArrayDataSource<VideoCardItem>();
  private readonly upDataSource: ArrayDataSource<SearchUpItem> = new ArrayDataSource<SearchUpItem>();
  private readonly articleDataSource: ArrayDataSource<SearchArticleItem> = new ArrayDataSource<SearchArticleItem>();

  private syncVideoDataSource(): void {
    this.videoDataSource.sync(this.filteredResultVideos(), (v: VideoCardItem) => v.id);
  }

  private syncBangumiDataSource(): void {
    this.bangumiDataSource.sync(this.bangumis, (b: BangumiCardItem) => String(b.seasonId));
  }

  private syncLiveDataSource(): void {
    this.liveDataSource.sync(this.lives, (lv: VideoCardItem) => lv.id);
  }

  private syncUpDataSource(): void {
    this.upDataSource.sync(this.ups, (u: SearchUpItem) => String(u.mid));
  }

  private syncArticleDataSource(): void {
    this.articleDataSource.sync(this.articles, (a: SearchArticleItem) => (a.isOpus === true ? 'op_' : 'cv_') + a.id);
  }

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.enteredFromLanding = resolveInitialSearchLandingVisited(this.initialKeyword);
    const cfg = PrefsStore.settings();
    this.hideDiscover = cfg.hideSearchDiscover;
    this.hideHot = cfg.hideSearchHot;
    this.landingOrder = normalizeSearchLandingOrder(cfg.searchLandingOrder);
    this.armHeroPushIfAvailable();
    // 点击搜索默认自动聚焦输入框并拉起系统输入法（带初始关键词直搜，或一镜到底展开期延后至展开落地，避免键盘抢跑顶起布局）
    this.autoFocusInput = this.initialKeyword === '' && !this.heroActive;
    this.history = PrefsStore.loadSearchHistory();
    if (!this.hideDiscover) {
      void this.loadDiscoverWords();
    }
    if (!this.hideHot) {
      void this.loadHotWords();
    }
    if (this.initialKeyword !== '') {
      this.query = this.initialKeyword;
      void this.doSearch(this.initialKeyword, true);
    }
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.pageTrans.unbind();
    this.tabPopupOpen = false;
    this.historyActionSheetOpen = false;
    this.orderSheetOpen = false;
    this.hotRankingSheetOpen = false;
    this.historyEditMode = false;
    KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
    KeyboardShortcuts.unregisterSearchFocusHandler(this.shortcutId);
    this.clearHeroTimers();
    this.clearBackPopTimer();
    this.pendingBackPop = false;
    if (this.navDestId !== '' || this.heroHandlerObj !== null) {
      HeroTransition.unregisterSearch(this.navDestId, this.heroHandlerObj);
      this.navDestId = '';
      this.heroHandlerObj = null;
    }
    this.heroPushDoneFn = null;
    this.heroPopDoneFn = null;
    this.clearSuggestTimer();
    this.clearFocusTimers();
  }

  private clearSuggestTimer(): void {
    if (this.suggestTimer >= 0) {
      clearTimeout(this.suggestTimer);
      this.suggestTimer = -1;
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
  }

  private clearBackPopTimer(): void {
    if (this.backPopTimer >= 0) {
      clearTimeout(this.backPopTimer);
      this.backPopTimer = -1;
    }
  }

  private currentBackState(): SearchBackState {
    return {
      historyActionSheetOpen: this.historyActionSheetOpen,
      orderSheetOpen: this.orderSheetOpen,
      hotRankingSheetOpen: this.hotRankingSheetOpen,
      historyEditMode: this.historyEditMode,
      tabPopupOpen: this.tabPopupOpen,
      searched: this.searched,
      enteredFromLanding: this.enteredFromLanding
    };
  }

  private returnToSearchLanding(clearQuery: boolean, blurInput: boolean): void {
    this.clearSuggestTimer();
    const hasActiveSearchOrResults: boolean = this.searched ||
      this.loading ||
      this.articleLoading ||
      this.articleLoadingMore ||
      this.videos.length > 0 ||
      this.bangumis.length > 0 ||
      this.lives.length > 0 ||
      this.ups.length > 0 ||
      this.articles.length > 0;
    const plan: SearchLandingResetPlan = buildSearchLandingResetPlan(
      hasActiveSearchOrResults,
      clearQuery,
      blurInput
    );
    this.enteredFromLanding = plan.nextEnteredFromLanding;
    if (plan.shouldBumpSearchSeq) {
      this.searchReqSeq += 1;
      this.articleReqSeq += 1;
    }
    this.searched = plan.nextSearched;
    this.loading = plan.nextLoading;
    this.articleLoading = false;
    this.articleLoadingMore = false;
    this.errorMsg = plan.nextErrorMsg;
    this.articleErrorMsg = '';
    this.tabPopupOpen = plan.nextTabPopupOpen;
    this.filterBarOpen = plan.nextFilterBarOpen;
    if (this.includeKw !== plan.nextIncludeKw) {
      this.includeKw = plan.nextIncludeKw;
    }
    if (this.excludeKw !== plan.nextExcludeKw) {
      this.excludeKw = plan.nextExcludeKw;
    }
    this.activeTab = plan.nextActiveTab;
    this.videoOrder = plan.nextVideoOrder;
    this.videoDuration = plan.nextVideoDuration;
    this.pageNum = plan.nextPageNum;
    this.articleOrder = plan.nextArticleOrder;
    this.articleCategoryId = plan.nextArticleCategoryId;
    this.articlePageNum = plan.nextArticlePageNum;
    if (plan.clearResults) {
      this.searchedKeyword = '';
      this.correctedKeyword = '';
      this.forceOriginalQuery = false;
      this.searchNextCursor = '';
      this.searchHasMore = true;
      this.featuredUpDecision = EMPTY_FEATURED_UP_DECISION;
      this.followBusyMid = 0;
      this.videos = [];
      this.bangumis = [];
      this.lives = [];
      this.ups = [];
      this.articles = [];
      this.articlesLoaded = false;
      this.articleHasMore = false;
      this.articleTotalCount = 0;
      this.articleLoadedKeyword = '';
      this.articleLoadedOrder = SEARCH_ARTICLE_ORDER_DEFAULT;
      this.articleLoadedCategoryId = SEARCH_ARTICLE_CATEGORY_DEFAULT;
    }
    if (this.suggestions.length > 0) {
      this.suggestions = [];
    }
    if (plan.shouldClearQuery && this.query !== '') {
      this.query = '';
    }
    if (plan.shouldBlurInput) {
      this.autoFocusInput = false;
      this.blurSearchInput();
    }
    if (hasActiveSearchOrResults) {
      const latestHistory: string[] = PrefsStore.loadSearchHistory();
      this.history = latestHistory;
      this.historyEditMode = resolveHistoryEditModeAfterMutation(latestHistory, this.historyEditMode);
      if (!this.hideDiscover && this.discoverWords.length === 0 && !this.discoverRefreshing) {
        void this.loadDiscoverWords();
      }
      if (!this.hideHot && this.hotItems.length === 0 && !this.hotRefreshing) {
        void this.loadHotWords();
      }
    }
  }

  private tryConsumeInPageBack(): boolean {
    const action: SearchBackAction = resolveSearchBackAction(this.currentBackState());
    if (action === 'close_history_sheet') {
      this.historyActionSheetOpen = false;
      Haptics.soft();
      return true;
    }
    if (action === 'close_order_sheet') {
      this.orderSheetOpen = false;
      Haptics.soft();
      return true;
    }
    if (action === 'close_hot_ranking_sheet') {
      this.hotRankingSheetOpen = false;
      Haptics.soft();
      return true;
    }
    if (action === 'exit_history_edit') {
      this.exitHistoryEditMode();
      return true;
    }
    if (action === 'close_tab_popup') {
      this.tabPopupOpen = false;
      Haptics.soft();
      return true;
    }
    if (action === 'return_to_landing') {
      Haptics.soft();
      this.returnToSearchLanding(true, true);
      return true;
    }
    return false;
  }

  private handleBackTap(): void {
    if (this.tryConsumeInPageBack()) {
      return;
    }
    if (this.pendingBackPop) {
      return;
    }
    const fullWinH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    const kbOpen: boolean = this.rootBoxH > 100 && (fullWinH - this.rootBoxH) > 80;
    this.blurSearchInput();
    if (!kbOpen || !HeroTransition.isEnabled() || this.heroSource === null || this.ownStackIndex !== 0) {
      this.stack.pop();
      return;
    }
    // 软键盘展开时先收起输入法并等待视口回弹（上限 150ms），避免底栏因 KeyboardAvoidMode.RESIZE 停留在屏幕中部
    this.pendingBackPop = true;
    this.clearBackPopTimer();
    this.backPopTimer = setTimeout(() => {
      this.backPopTimer = -1;
      if (this.pendingBackPop) {
        this.pendingBackPop = false;
        this.stack.pop();
      }
    }, 150);
  }

  /**
   * 解析搜索页归位目标矩形：
   * - KeyboardAvoidMode.RESIZE 会在搜索页弹起输入法时将底层 ShellPage 底栏顶升至屏幕中部，
   *   若直接无条件使用 measureRectById 会把归位终点拉偏到屏幕中央；
   * - 底栏布局与握姿未变时直接精确归位至进入搜索前捕获的原位 snap.rect；
   * - 若期间切换了智感握姿/底栏布局，仅采用有效横坐标并始终以原位纵坐标锚定，杜绝飘向屏幕中间。
   */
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

  private blurSearchInput(): void {
    this.focusAfterHero = false;
    this.clearFocusTimers();
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (_e) {
    }
  }

  private settleHeroImmediate(): void {
    this.clearHeroTimers();
    this.heroPushRunning = false;
    this.heroActive = false;
    const winW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
    const winH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    this.heroWinW = winW;
    this.heroWinH = winH;
    this.heroBoxW = winW;
    this.heroBoxH = winH;
    this.heroTx = 0;
    this.heroTy = 0;
    this.heroRadius = 0;
    this.heroRimOpacity = 0;
    this.heroShellOpacity = 1;
    this.heroScrimAlpha = 0;
    this.heroContentOpacity = 1;
    this.heroContentScale = 1;
    this.heroOrbIconOpacity = 0;
    this.heroTopBarOpacity = 1;
    this.heroTopBarTy = 0;
    this.heroTopBarScale = 1;
    if (this.focusAfterHero || (this.pageShown && this.initialKeyword === '' && !this.searched && this.query === '')) {
      this.focusAfterHero = false;
      this.scheduleInputFocus(true);
    }
  }

  private armHeroPushIfAvailable(): void {
    if (this.initialKeyword !== '' || !HeroTransition.isEnabled()) {
      HeroTransition.clearPendingSearchSource();
      return;
    }
    const snap: HeroSearchSnapshot | null = HeroTransition.consumePendingSearchSource();
    if (snap === null) {
      return;
    }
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
    this.heroContentScale = 0.92;
    this.heroOrbIconOpacity = 1;
    this.heroTopBarOpacity = 0;
    this.heroTopBarTy = 24;
    this.heroTopBarScale = 0.94;
    this.heroPushStarted = false;
    this.heroPushRunning = false;
    this.heroActive = true;
    HeroTransition.registerPendingSearch(this.ensureHeroHandler());

    this.clearHeroTimers();
    this.heroGuardTimer = setTimeout(() => {
      this.heroGuardTimer = -1;
      if (!this.heroPushStarted && this.heroActive) {
        this.settleHeroImmediate();
      }
    }, 320);
  }

  private ensureHeroHandler(): HeroPlayerHandler {
    if (this.heroHandlerObj !== null) {
      return this.heroHandlerObj;
    }
    const handler: HeroPlayerHandler = {
      canPush: (): boolean => {
        return this.heroSource !== null &&
          HeroTransition.isEnabled() &&
          this.initialKeyword === '' &&
          !this.heroPushStarted;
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

        let finished: boolean = false;
        const done = (): void => {
          if (finished || this.heroPushDoneFn !== done) {
            return;
          }
          finished = true;
          this.heroPushDoneFn = null;
          HeroTransition.endNavTransition(done);
          this.settleHeroImmediate();
          try {
            proxy.finishTransition();
          } catch (_e) {
          }
        };
        this.heroPushDoneFn = done;
        HeroTransition.beginNavTransition('push', done);

        this.heroFallbackTimer = setTimeout(() => {
          this.heroFallbackTimer = -1;
          done();
        }, Motion.scaleDuration(1020, undefined, 460));

        try {
          // 合并同相动画闭包并申请 120Hz 高优先级帧率，显著降低转场丢帧率
          this.getUIContext().animateTo({
            curve: HeroTransition.searchOpenSpringFor(),
            expectedFrameRateRange: Motion.highPriorityFrameRate(),
            onFinish: () => {
              done();
            }
          }, () => {
            this.heroTx = 0;
            this.heroTy = 0;
            this.heroBoxW = winW;
            this.heroBoxH = winH;
            this.heroRadius = 0;
          });
          this.getUIContext().animateTo({
            duration: Motion.scaleDuration(175, undefined, 70),
            curve: Motion.smoothDecelFor(),
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.heroScrimAlpha = this.themeDark ? 0.42 : 0.22;
            this.heroOrbIconOpacity = 0;
            this.heroRimOpacity = 0;
          });
          this.getUIContext().animateTo({
            duration: Motion.scaleDuration(210, undefined, 80),
            delay: Motion.scaleDelay(70),
            curve: Motion.smoothDecelFor(),
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.heroContentOpacity = 1;
            this.heroContentScale = 1;
            this.heroTopBarOpacity = 1;
            this.heroTopBarTy = 0;
            this.heroTopBarScale = 1;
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
        this.settleHeroImmediate();
      },
      canPop: (): boolean => {
        if (this.heroSource === null || !HeroTransition.isEnabled() ||
          this.heroPushRunning || this.ownStackIndex !== 0) {
          return false;
        }
        const curW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
        const curH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
        if (Math.abs(curW - this.heroSource.winW) > 6 || Math.abs(curH - this.heroSource.winH) > 6) {
          return false;
        }
        return true;
      },
      runPop: (proxy: NavigationTransitionProxy): void => {
        this.pendingBackPop = false;
        this.clearBackPopTimer();
        this.blurSearchInput();
        this.clearHeroTimers();
        const snap: HeroSearchSnapshot | null = this.heroSource;
        let finished: boolean = false;
        const done = (): void => {
          if (finished || this.heroPopDoneFn !== done) {
            return;
          }
          finished = true;
          this.heroPopDoneFn = null;
          HeroTransition.endNavTransition(done);
          this.clearHeroTimers();
          try {
            proxy.finishTransition();
          } catch (_e) {
          }
        };
        this.heroPopDoneFn = done;
        HeroTransition.beginNavTransition('pop', done);
        if (snap === null) {
          done();
          return;
        }
        const winW: number = this.rootBoxW > 100 ? this.rootBoxW : (this.winWidthVp > 100 ? this.winWidthVp : snap.winW);
        const fullWinH: number = this.winHeightVp > 100 ? this.winHeightVp : snap.winH;
        const winH: number = (this.rootBoxH > 100 && Math.abs(this.rootBoxH - fullWinH) < 40)
          ? this.rootBoxH
          : fullWinH;
        const targetRect: HeroRectVp = this.resolvePopTargetRect(snap, winW);
        const targetMaxR: number = Math.min(targetRect.width, targetRect.height) * 0.5;
        const targetRadius: number = snap.radiusVp > 0 ? Math.min(snap.radiusVp, targetMaxR) : targetMaxR;

        this.heroWinW = winW;
        this.heroWinH = winH;
        this.heroBoxW = winW;
        this.heroBoxH = winH;
        this.heroTx = 0;
        this.heroTy = 0;
        this.heroRadius = 0;
        this.heroRimOpacity = 0;
        this.heroShellOpacity = 1;
        this.heroScrimAlpha = this.themeDark ? 0.42 : 0.22;
        this.heroContentOpacity = 1;
        this.heroContentScale = 1;
        this.heroOrbIconOpacity = 0;
        this.heroTopBarOpacity = 1;
        this.heroTopBarTy = 0;
        this.heroTopBarScale = 1;
        this.heroActive = true;

        const closeDurMs: number = HeroTransition.searchCloseDuration();
        const tailDurMs: number = Math.max(48, Math.round(closeDurMs * 0.24));
        const useSpringClose: boolean = Motion.isFlagship(this.motionMode);
        this.heroFallbackTimer = setTimeout(() => {
          this.heroFallbackTimer = -1;
          done();
        }, closeDurMs + 320);

        try {
          // 合并退场闭包 + 120Hz 高优先级物理轻弹/非线性收敛
          this.getUIContext().animateTo(useSpringClose ? {
            curve: HeroTransition.playerCloseCurveFor(),
            expectedFrameRateRange: Motion.highPriorityFrameRate(),
            onFinish: () => {
              done();
            }
          } : {
            duration: closeDurMs,
            curve: HeroTransition.playerCloseCurveFor(),
            expectedFrameRateRange: Motion.highPriorityFrameRate(),
            onFinish: () => {
              done();
            }
          }, () => {
            this.heroTx = targetRect.left;
            this.heroTy = targetRect.top;
            this.heroBoxW = targetRect.width;
            this.heroBoxH = targetRect.height;
            this.heroRadius = targetRadius;
            this.heroScrimAlpha = 0;
          });
          this.getUIContext().animateTo({
            duration: Math.max(55, Math.round(closeDurMs * 0.40)),
            curve: Motion.smoothDecelFor(),
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.heroContentOpacity = 0;
            this.heroContentScale = 0.92;
            this.heroTopBarOpacity = 0;
            this.heroTopBarTy = 16;
            this.heroTopBarScale = 0.95;
          });
          this.getUIContext().animateTo({
            duration: Math.max(95, Math.round(closeDurMs * 0.46)),
            delay: Math.max(35, Math.round(closeDurMs * 0.22)),
            curve: Motion.std,
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.heroOrbIconOpacity = 1;
            this.heroRimOpacity = 1;
          });
          this.getUIContext().animateTo({
            duration: tailDurMs,
            delay: Math.max(0, Math.round(closeDurMs * 0.76)),
            curve: Motion.std,
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.heroShellOpacity = 0;
          });
        } catch (_e) {
          done();
        }
      },
      onPopEnded: (): void => {
        if (this.heroPopDoneFn !== null) {
          HeroTransition.endNavTransition(this.heroPopDoneFn);
          this.heroPopDoneFn = null;
        }
        this.clearHeroTimers();
        // 保持 heroActive 与 heroShellOpacity=0 直至 NavDestination 销毁，避免退场末帧闪回全屏
        this.heroShellOpacity = 0;
      }
    };
    this.heroHandlerObj = handler;
    return handler;
  }

  private registerHeroHandlers(destId: string): void {
    HeroTransition.registerSearch(destId, this.ensureHeroHandler());
  }

  private clearFocusTimers(): void {
    if (this.focusTimer >= 0) {
      clearTimeout(this.focusTimer);
      this.focusTimer = -1;
    }
    if (this.focusFallbackTimer >= 0) {
      clearTimeout(this.focusFallbackTimer);
      this.focusFallbackTimer = -1;
    }
    if (this.fillFocusTimer >= 0) {
      clearTimeout(this.fillFocusTimer);
      this.fillFocusTimer = -1;
    }
  }

  private scheduleInputFocus(fastAfterHero: boolean = false): void {
    this.clearFocusTimers();
    const requestOnce = (): void => {
      if (this.searched || this.initialKeyword !== '' || this.heroActive ||
        this.historyEditMode || this.historyActionSheetOpen || this.orderSheetOpen || this.hotRankingSheetOpen) {
        return;
      }
      try {
        this.getUIContext().getFocusController().requestFocus('balabala_search_input');
      } catch (_e) {
      }
    };
    this.focusTimer = setTimeout(() => {
      this.focusTimer = -1;
      requestOnce();
    }, fastAfterHero ? 24 : 60);
    this.focusFallbackTimer = setTimeout(() => {
      this.focusFallbackTimer = -1;
      requestOnce();
    }, fastAfterHero ? 180 : 240);
  }

  private onSearchDisplayPrefChange(): void {
    if (!this.hideDiscover && this.discoverWords.length === 0) {
      void this.loadDiscoverWords();
    }
    if (this.hideHot) {
      this.hotRankingSheetOpen = false;
    } else if (this.hotItems.length === 0 && !this.hotRefreshing) {
      void this.loadHotWords();
    }
  }

  private onSearchLandingOrderKeyChange(): void {
    this.landingOrder = parseSearchLandingOrderKey(this.searchLandingOrderKey);
  }

  private visibleLandingSections(): SearchLandingSectionId[] {
    return resolveVisibleSearchLandingSections(
      this.landingOrder,
      this.history.length > 0,
      this.hideDiscover,
      this.discoverWords.length > 0,
      this.hideHot,
      this.hotItems.length > 0
    );
  }

  private isFirstVisibleLandingSection(secId: SearchLandingSectionId): boolean {
    const visible: SearchLandingSectionId[] = this.visibleLandingSections();
    return visible.length > 0 && visible[0] === secId;
  }

  private openOrderSheet(): void {
    Haptics.tick();
    this.blurSearchInput();
    this.historyEditMode = false;
    this.hotRankingSheetOpen = false;
    this.orderSheetOpen = true;
  }

  private openHotRankingSheet(): void {
    Haptics.tick();
    this.blurSearchInput();
    this.tabPopupOpen = false;
    this.historyEditMode = false;
    this.historyActionSheetOpen = false;
    this.orderSheetOpen = false;
    this.hotRankingSheetOpen = true;
    if (shouldAutoRefreshFullHotRanking(this.hotItems.length, this.hotRefreshing, SEARCH_HOT_PREVIEW_LIMIT)) {
      void this.loadHotWords(false);
    }
  }

  private hotRankingSheetOptions(): SheetOptions {
    if (!this.hotRankingSheetOpen && this.closedHotRankingSheetOpts !== null) {
      return this.closedHotRankingSheetOpts;
    }
    const opts: SheetOptions = Mat.sheetOpts(
      this.hdsOn,
      SheetSize.LARGE,
      () => {
        this.hotRankingSheetOpen = false;
      },
      false,
      true,
      false,
      this.glassStrength
    );
    opts.preferType = SheetType.BOTTOM;
    if (!this.hotRankingSheetOpen) {
      this.closedHotRankingSheetOpts = opts;
    }
    return opts;
  }

  private orderSheetOptions(): SheetOptions {
    if (!this.orderSheetOpen && this.closedOrderSheetOpts !== null) {
      return this.closedOrderSheetOpts;
    }
    const opts: SheetOptions = Mat.sheetOpts(
      this.hdsOn,
      SheetSize.FIT_CONTENT,
      () => {
        this.orderSheetOpen = false;
      },
      false,
      true,
      false,
      this.glassStrength
    );
    opts.preferType = SheetType.BOTTOM;
    if (!this.orderSheetOpen) {
      this.closedOrderSheetOpts = opts;
    }
    return opts;
  }

  private setHideDiscover(hidden: boolean): void {
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.hideSearchDiscover === hidden) {
      return;
    }
    cfg.hideSearchDiscover = hidden;
    PrefsStore.saveSettings(cfg);
    this.hideDiscover = hidden;
    if (!hidden && this.discoverWords.length === 0) {
      void this.loadDiscoverWords();
    }
    Toast.ok(hidden ? '已关闭「搜索发现」，可在「设置 → 搜索与过滤」中重新开启' : '已开启「搜索发现」');
  }

  private setHideHot(hidden: boolean): void {
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.hideSearchHot === hidden) {
      return;
    }
    cfg.hideSearchHot = hidden;
    PrefsStore.saveSettings(cfg);
    this.hideHot = hidden;
    if (hidden) {
      this.hotRankingSheetOpen = false;
    } else if (this.hotItems.length === 0 && !this.hotRefreshing) {
      void this.loadHotWords();
    }
    Toast.ok(hidden ? '已关闭「B 站热搜」，可在「设置 → 搜索与过滤」中重新开启' : '已开启「B 站热搜」');
  }

  private async loadDiscoverWords(manualRefresh: boolean = false): Promise<void> {
    if (manualRefresh && this.discoverRefreshing) {
      return;
    }
    const reqSeq: number = ++this.discoverReqSeq;
    const prevWords: string[] = manualRefresh ? this.discoverWords.slice() : [];
    if (manualRefresh) {
      this.discoverRefreshing = true;
      this.discoverRefreshIdx += 1;
      this.discoverSpinAngle += 360;
    }
    try {
      const list: string[] = await BiliFeedApi.fetchSearchDiscover(this.discoverRefreshIdx, prevWords);
      if (!manualRefresh) {
        await Motion.awaitTransitionSettle(460);
      }
      if (this.pageDisposed || reqSeq !== this.discoverReqSeq) {
        return;
      }
      if (list.length > 0) {
        this.discoverWords = list;
      } else if (manualRefresh) {
        Toast.info('暂时无法刷新搜索发现，请稍后再试');
      }
    } catch (_e) {
      if (!this.pageDisposed && reqSeq === this.discoverReqSeq && manualRefresh) {
        Toast.info('暂时无法刷新搜索发现，请稍后再试');
      }
    } finally {
      if (!this.pageDisposed && reqSeq === this.discoverReqSeq) {
        this.discoverRefreshing = false;
      }
    }
  }

  private async loadHotWords(manualRefresh: boolean = false): Promise<void> {
    if (manualRefresh && this.hotRefreshing) {
      return;
    }
    const reqSeq: number = ++this.hotReqSeq;
    this.hotRefreshing = true;
    if (manualRefresh) {
      this.hotSpinAngle += 360;
    }
    try {
      const list: SearchHotItem[] = await BiliFeedApi.fetchHotSearchList(SEARCH_HOT_FULL_LIMIT);
      if (!manualRefresh) {
        await Motion.awaitTransitionSettle(460);
      }
      if (this.pageDisposed || reqSeq !== this.hotReqSeq) {
        return;
      }
      if (list.length > 0) {
        this.hotItems = list;
        WidgetSyncBridge.scheduleSyncHotSearch(list);
        if (manualRefresh) {
          Toast.ok('热搜榜已更新');
        }
      } else if (manualRefresh) {
        Toast.info('暂时无法刷新热搜榜，请稍后再试');
      }
    } catch (_e) {
      if (!this.pageDisposed && reqSeq === this.hotReqSeq && manualRefresh) {
        Toast.info('暂时无法刷新热搜榜，请稍后再试');
      }
    } finally {
      if (!this.pageDisposed && reqSeq === this.hotReqSeq) {
        this.hotRefreshing = false;
      }
    }
  }

  private scheduleSuggest(raw: string): void {
    this.clearSuggestTimer();
    const clean: string = raw.trim();
    if (clean === '' || !PrefsStore.settings().showSearchSuggest) {
      this.suggestions = [];
      return;
    }
    this.suggestTimer = setTimeout(() => {
      this.suggestTimer = -1;
      void BiliFeedApi.fetchSearchSuggest(clean).then((list: string[]) => {
        if (!this.pageDisposed && this.query.trim() === clean && !this.searched) {
          this.suggestions = list;
        }
      });
    }, 240);
  }

  /** 识别并直达 BV / AV / 番剧 ss / ep / 直播间 链接 */
  private tryOpenDirectTarget(clean: string): boolean {
    const bv = clean.match(/BV1[0-9A-Za-z]{9}/);
    if (bv !== null && bv.length > 0) {
      HeroTransition.clearPendingPlayerSource();
      Haptics.success();
      PlayPreloadCache.warmVideo(bv[0], 0);
      const p: PlayerRouteParam = {
        bvid: bv[0], aid: 0, cid: 0, title: bv[0], cover: '',
        ownerName: '', ownerMid: 0, ownerFace: '', duration: 0
      };
      pushFreshPlayerRoute(this.stack, p);
      return true;
    }
    const av = clean.match(/(?:^|\/)av(\d+)/i);
    if (av !== null && av.length > 1) {
      const aidNum: number = Number(av[1]);
      if (aidNum > 0) {
        HeroTransition.clearPendingPlayerSource();
        Haptics.success();
        const convertedBv: string = avToBv(aidNum);
        PlayPreloadCache.warmVideo(convertedBv, 0);
        const p: PlayerRouteParam = {
          bvid: convertedBv, aid: aidNum, cid: 0, title: 'av' + aidNum, cover: '',
          ownerName: '', ownerMid: 0, ownerFace: '', duration: 0
        };
        pushFreshPlayerRoute(this.stack, p);
        return true;
      }
    }
    const liveMatch = clean.match(/live\.bilibili\.com\/(\d+)/i);
    if (liveMatch !== null && liveMatch.length > 1) {
      const rid: number = Number(liveMatch[1]);
      if (rid > 0) {
        HeroTransition.clearPendingPlayerSource();
        Haptics.success();
        const p: PlayerRouteParam = {
          bvid: '', aid: rid, cid: rid, title: '直播间 ' + rid, cover: '',
          ownerName: '', ownerMid: 0, ownerFace: '', duration: 0,
          isLive: true, roomId: rid
        };
        pushFreshPlayerRoute(this.stack, p);
        return true;
      }
    }
    const ss = clean.match(/(?:^|\/)ss(\d+)/i);
    if (ss !== null && ss.length > 1) {
      const sid: number = Number(ss[1]);
      if (sid > 0) {
        HeroTransition.clearPendingPlayerSource();
        Haptics.success();
        PlayPreloadCache.warmBangumi(sid, 0, false);
        const p: PlayerRouteParam = {
          bvid: '', aid: 0, cid: 0, title: '番剧 ss' + sid, cover: '',
          ownerName: '', ownerMid: 0, ownerFace: '', duration: 0,
          isBangumi: true, seasonId: sid
        };
        pushFreshPlayerRoute(this.stack, p);
        return true;
      }
    }
    const ep = clean.match(/(?:^|\/)ep(\d+)/i);
    if (ep !== null && ep.length > 1) {
      const eid: number = Number(ep[1]);
      if (eid > 0) {
        HeroTransition.clearPendingPlayerSource();
        Haptics.success();
        PlayPreloadCache.warmBangumi(0, eid, false);
        const p: PlayerRouteParam = {
          bvid: '', aid: 0, cid: 0, title: '番剧 ep' + eid, cover: '',
          ownerName: '', ownerMid: 0, ownerFace: '', duration: 0,
          isBangumi: true, epId: eid
        };
        pushFreshPlayerRoute(this.stack, p);
        return true;
      }
    }
    const cv = clean.match(/(?:^|\/read\/|\/)cv(\d+)/i);
    if (cv !== null && cv.length > 1) {
      Haptics.success();
      const ap: ArticleDetailRouteParam = { id: cv[1], isOpus: false };
      this.stack.pushPathByName('article_detail', ap);
      return true;
    }
    const opus = clean.match(/\/opus\/(\d+)/i);
    if (opus !== null && opus.length > 1) {
      Haptics.success();
      const ap: ArticleDetailRouteParam = { id: opus[1], isOpus: true };
      this.stack.pushPathByName('article_detail', ap);
      return true;
    }
    return false;
  }

  /** PiliNara 搜索结果页二次本地过滤（+必须包含 / -排除） */
  private filteredResultVideos(): VideoCardItem[] {
    const incRaw: string = this.includeKw.trim().toLowerCase();
    const excRaw: string = this.excludeKw.trim().toLowerCase();
    if (incRaw === '' && excRaw === '') {
      return this.videos;
    }
    const incTokens: string[] = incRaw !== '' ? incRaw.split(/\s+/).filter((s: string) => s !== '') : [];
    const excTokens: string[] = excRaw !== '' ? excRaw.split(/\s+/).filter((s: string) => s !== '') : [];
    const out: VideoCardItem[] = [];
    for (let i = 0; i < this.videos.length; i++) {
      const v: VideoCardItem = this.videos[i];
      const hay: string = (v.title + ' ' + v.ownerName + ' ' + v.tname).toLowerCase();
      let ok: boolean = true;
      for (let j = 0; j < incTokens.length; j++) {
        if (hay.indexOf(incTokens[j]) < 0) {
          ok = false;
          break;
        }
      }
      if (!ok) {
        continue;
      }
      for (let j = 0; j < excTokens.length; j++) {
        if (hay.indexOf(excTokens[j]) >= 0) {
          ok = false;
          break;
        }
      }
      if (ok) {
        out.push(v);
      }
    }
    return out;
  }

  private async doSearch(kw: string, reset: boolean, forceOriginal: boolean = false): Promise<void> {
    const clean: string = kw.trim();
    if (clean === '') {
      return;
    }
    if (!reset && (this.loading || !this.searchHasMore)) {
      // 首屏/换词搜索尚未返回或已无更多分页时忽略触底加载，避免抢先改写序号或空转请求
      return;
    }
    const reqSeq: number = ++this.searchReqSeq;
    if (reset) {
      const parsedLink: ParsedBiliLink | null = parseBiliLink(clean);
      if (parsedLink !== null) {
        if (parsedLink.kind === 'shortlink' && parsedLink.shortUrl !== '') {
          Toast.info('正在解析短链...');
          const resolved: string = await BiliHttp.resolveRedirectUrl(parsedLink.shortUrl);
          if (this.pageDisposed || reqSeq !== this.searchReqSeq) {
            return;
          }
          if (resolved !== '' && parseBiliLink(resolved) !== null) {
            if (PrefsStore.settings().recordSearchHistory) {
              this.history = PrefsStore.addSearchHistory(clean);
            }
            void BiliLinkNavigator.open({
              stack: this.stack,
              rawUrl: resolved
            });
            return;
          }
        } else {
          if (PrefsStore.settings().recordSearchHistory) {
            this.history = PrefsStore.addSearchHistory(clean);
          }
          void BiliLinkNavigator.open({
            stack: this.stack,
            rawUrl: clean
          });
          return;
        }
      }
      if (this.tryOpenDirectTarget(clean)) {
        if (PrefsStore.settings().recordSearchHistory) {
          this.history = PrefsStore.addSearchHistory(clean);
        }
        return;
      }
    }
    this.clearSuggestTimer();
    this.autoFocusInput = false;
    this.query = clean;
    this.suggestions = [];
    this.tabPopupOpen = false;
    this.historyEditMode = false;
    this.historyActionSheetOpen = false;
    this.orderSheetOpen = false;
    this.hotRankingSheetOpen = false;
    this.searched = true;
    this.loading = true;
    this.errorMsg = '';
    const effectiveForceOriginal: boolean = reset ? forceOriginal : this.forceOriginalQuery;
    if (reset) {
      this.blurSearchInput();
      this.pageNum = 1;
      this.searchNextCursor = '';
      this.searchHasMore = true;
      this.correctedKeyword = '';
      this.forceOriginalQuery = forceOriginal;
      this.articleReqSeq += 1;
      this.articleLoading = false;
      this.articleLoadingMore = false;
      this.articleErrorMsg = '';
      if (PrefsStore.settings().recordSearchHistory) {
        this.history = PrefsStore.addSearchHistory(clean);
      }
    }
    const reqArticleOrder: string = normalizeSearchArticleOrder(this.articleOrder);
    const reqArticleCat: number = normalizeSearchArticleCategoryId(this.articleCategoryId);
    const res: SearchResultBundle = await BiliFeedApi.searchAll(
      clean,
      this.pageNum,
      this.videoOrder,
      this.videoDuration,
      reset ? '' : this.searchNextCursor,
      effectiveForceOriginal,
      reqArticleOrder,
      reqArticleCat
    );
    if (isStaleSearchResponse(this.pageDisposed, reqSeq, this.searchReqSeq, this.searched)) {
      // 已被更新的搜索（换词 / 换排序 / 换时长 / 退回搜索主页）取代，丢弃过期响应，防止旧词结果回写
      return;
    }
    this.loading = false;
    this.searchNextCursor = res.nextCursor ?? '';
    if (reset) {
      this.searchedKeyword = clean;
      this.correctedKeyword = effectiveForceOriginal ? '' : (res.correctedKeyword ?? '');
      this.videos = res.videos;
      this.ups = res.ups;
      this.bangumis = res.bangumis;
      this.lives = res.lives;
      const effectiveArtKw: string = this.effectiveArticleQuery();
      this.articles = res.articles;
      this.articlesLoaded = res.articlesOk;
      this.articleHasMore = res.articleHasMore;
      this.articleTotalCount = res.articleTotalCount;
      this.articlePageNum = res.articles.length > 0 ? 2 : 1;
      this.articleLoadedKeyword = res.articlesOk ? effectiveArtKw : '';
      this.articleLoadedOrder = res.articlesOk ? reqArticleOrder : SEARCH_ARTICLE_ORDER_DEFAULT;
      this.articleLoadedCategoryId = res.articlesOk ? reqArticleCat : SEARCH_ARTICLE_CATEGORY_DEFAULT;
      this.articleErrorMsg = '';
      this.recomputeFeaturedUpDecision();
      this.syncFeaturedUpFollowStateIfNeeded();
      this.searchHasMore = res.hasMore !== undefined ? res.hasMore : (res.videos.length > 0);
      if (this.activeTab === 'article' && !res.articlesOk) {
        void this.loadArticles(true);
      }
    } else {
      const merged: VideoCardItem[] = mergeUniqueSearchVideos(this.videos, res.videos);
      const addedCount: number = merged.length - this.videos.length;
      this.videos = merged;
      if (res.hasMore !== undefined) {
        this.searchHasMore = res.hasMore && (addedCount > 0 || this.searchNextCursor !== '');
      } else {
        this.searchHasMore = addedCount > 0;
      }
    }
    if (res.videos.length > 0) {
      this.pageNum += 1;
    }
    this.errorMsg = res.error;
  }

  private effectiveArticleQuery(): string {
    const eff: string = this.effectiveSearchKeyword().trim();
    if (eff !== '') {
      return eff;
    }
    return (this.searchedKeyword !== '' ? this.searchedKeyword : this.query).trim();
  }

  private selectSearchTab(tabId: string): void {
    this.activeTab = tabId;
    if (tabId !== 'video') {
      this.filterBarOpen = false;
    }
    this.tabPopupOpen = false;
    if (
      tabId === 'article' &&
      shouldAutoLoadSearchArticlesOnTabSelect(
        this.searched,
        this.effectiveArticleQuery(),
        this.articlesLoaded,
        this.articleLoading,
        this.articleLoadedKeyword,
        this.articleLoadedOrder,
        this.articleLoadedCategoryId,
        this.articleOrder,
        this.articleCategoryId
      )
    ) {
      void this.loadArticles(true);
    }
  }

  private async loadArticles(reset: boolean): Promise<void> {
    const clean: string = this.effectiveArticleQuery();
    if (clean === '') {
      return;
    }
    if (!reset && (this.articleLoading || this.articleLoadingMore || !this.articleHasMore)) {
      return;
    }
    const searchSeqSnap: number = this.searchReqSeq;
    const artSeq: number = ++this.articleReqSeq;
    const targetPage: number = reset ? 1 : this.articlePageNum;
    const reqOrder: string = normalizeSearchArticleOrder(this.articleOrder);
    const reqCat: number = normalizeSearchArticleCategoryId(this.articleCategoryId);
    if (reset) {
      this.articleLoading = true;
      this.articleLoadingMore = false;
      this.articleErrorMsg = '';
      this.articlePageNum = 1;
      this.articles = [];
      this.articlesLoaded = false;
      this.articleHasMore = false;
      this.articleTotalCount = 0;
    } else {
      this.articleLoadingMore = true;
      this.articleErrorMsg = '';
    }
    const res: SearchArticlesResult = await BiliFeedApi.searchArticles(clean, targetPage, reqOrder, reqCat);
    if (isStaleSearchResponse(this.pageDisposed, searchSeqSnap, this.searchReqSeq, this.searched) ||
      artSeq !== this.articleReqSeq) {
      return;
    }
    this.articleLoading = false;
    this.articleLoadingMore = false;
    if (!res.ok) {
      this.articleErrorMsg = res.error !== '' ? res.error : '加载专栏失败';
      if (!reset) {
        Toast.info(this.articleErrorMsg);
      }
      return;
    }
    this.articleErrorMsg = '';
    this.articlesLoaded = true;
    this.articleLoadedKeyword = clean;
    this.articleLoadedOrder = reqOrder;
    this.articleLoadedCategoryId = reqCat;
    this.articleTotalCount = res.totalCount;
    this.articleHasMore = res.hasMore;
    if (reset) {
      this.articles = res.items;
      this.articlePageNum = res.items.length > 0 ? 2 : 1;
    } else {
      this.articles = mergeUniqueSearchArticles(this.articles, res.items);
      if (res.rawCount > 0) {
        this.articlePageNum = targetPage + 1;
      }
    }
  }

  private enterHistoryEditMode(): void {
    if (this.history.length === 0) {
      return;
    }
    Haptics.tick();
    this.blurSearchInput();
    this.historyEditMode = true;
  }

  private exitHistoryEditMode(): void {
    if (!this.historyEditMode) {
      return;
    }
    Haptics.soft();
    this.historyEditMode = false;
  }

  private openHistoryActionSheet(kw: string): void {
    this.lastHistoryLongPressAt = Date.now();
    Haptics.long();
    this.blurSearchInput();
    this.hotRankingSheetOpen = false;
    this.actionHistoryTarget = kw;
    this.historyActionSheetOpen = true;
  }

  private deleteSingleHistory(kw: string, showToast: boolean): void {
    const next: string[] = PrefsStore.removeSearchHistory(kw);
    this.history = next;
    this.historyEditMode = resolveHistoryEditModeAfterMutation(next, this.historyEditMode);
    if (showToast) {
      Toast.ok('已删除该条搜索历史');
    }
  }

  private deleteSingleHistoryFromSheet(kw: string): void {
    this.historyActionSheetOpen = false;
    Haptics.soft();
    this.deleteSingleHistory(kw, true);
  }

  private renameSingleHistory(oldKw: string, newKw: string): void {
    const res: SearchHistoryUpdateResult = PrefsStore.updateSearchHistory(oldKw, newKw);
    if (res.status === 'empty') {
      Haptics.error();
      Toast.info('关键词不能为空，如需移除请点击删除');
      return;
    }
    this.historyActionSheetOpen = false;
    this.history = res.list;
    this.historyEditMode = resolveHistoryEditModeAfterMutation(res.list, this.historyEditMode);
    if (res.status === 'updated') {
      Haptics.success();
      Toast.ok('已修改搜索历史');
    } else if (res.status === 'merged') {
      Haptics.success();
      Toast.ok('已合并至已有搜索历史');
    } else if (res.status === 'not_found') {
      Toast.info('该条搜索历史已更新');
    }
  }

  private fillHistoryToSearchInput(kw: string): void {
    this.historyActionSheetOpen = false;
    this.historyEditMode = false;
    this.searched = false;
    this.query = kw;
    this.scheduleSuggest(kw);
    this.clearFocusTimers();
    this.fillFocusTimer = setTimeout(() => {
      this.fillFocusTimer = -1;
      if (!this.pageDisposed && !this.searched && !this.historyActionSheetOpen) {
        try {
          this.getUIContext().getFocusController().requestFocus('balabala_search_input');
        } catch (_e) {
        }
      }
    }, 180);
  }

  private copyHistoryKeyword(kw: string): void {
    this.historyActionSheetOpen = false;
    if (Format.copyText(kw)) {
      Haptics.success();
      Toast.ok('已复制关键词');
    }
  }

  private enterHistoryBatchEditFromSheet(): void {
    this.historyActionSheetOpen = false;
    this.blurSearchInput();
    this.historyEditMode = this.history.length > 0;
  }

  private clearAllHistory(): void {
    Haptics.soft();
    PrefsStore.clearSearchHistory();
    this.history = [];
    this.historyEditMode = false;
    this.historyActionSheetOpen = false;
    Toast.ok('已清空搜索历史');
  }

  private historyActionSheetOptions(): SheetOptions {
    if (!this.historyActionSheetOpen && this.closedHistorySheetOpts !== null) {
      return this.closedHistorySheetOpts;
    }
    const opts: SheetOptions = Mat.sheetOpts(
      this.hdsOn,
      SheetSize.FIT_CONTENT,
      () => {
        this.historyActionSheetOpen = false;
      },
      false,
      true,
      false,
      this.glassStrength
    );
    opts.preferType = SheetType.BOTTOM;
    opts.keyboardAvoidMode = SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE;
    if (!this.historyActionSheetOpen) {
      this.closedHistorySheetOpts = opts;
    }
    return opts;
  }

  @Builder
  historyActionSheetBuilder() {
    SearchHistorySheetContent({
      targetKeyword: this.actionHistoryTarget,
      isPageEditMode: this.historyEditMode,
      historyCount: this.history.length,
      bottomInset: this.bottomInset,
      onFillSearch: (kw: string) => {
        this.fillHistoryToSearchInput(kw);
      },
      onSaveRename: (oldKw: string, newKw: string) => {
        this.renameSingleHistory(oldKw, newKw);
      },
      onCopyKeyword: (kw: string) => {
        this.copyHistoryKeyword(kw);
      },
      onEnterBatchEdit: () => {
        this.enterHistoryBatchEditFromSheet();
      },
      onDeleteSingle: (kw: string) => {
        this.deleteSingleHistoryFromSheet(kw);
      },
      onClose: () => {
        this.historyActionSheetOpen = false;
      }
    })
  }

  @Builder
  orderSheetBuilder() {
    SearchLandingOrderSheetContent({
      bottomInset: this.bottomInset,
      historyCount: this.history.length,
      onOpenMoreSettings: () => {
        this.orderSheetOpen = false;
        this.stack.pushPathByName('settings_search', null);
      },
      onClose: () => {
        this.orderSheetOpen = false;
      }
    })
  }

  @Builder
  hotRankingSheetBuilder() {
    SearchHotRankingSheetContent({
      items: this.hotItems,
      refreshing: this.hotRefreshing,
      spinAngle: this.hotSpinAngle,
      bottomInset: this.bottomInset,
      onSelectItem: (picked: SearchHotItem) => {
        this.hotRankingSheetOpen = false;
        const kw: string = resolveSearchHotQuery(picked);
        if (kw !== '') {
          void this.doSearch(kw, true);
        }
      },
      onRefresh: () => {
        void this.loadHotWords(true);
      },
      onClose: () => {
        this.hotRankingSheetOpen = false;
      }
    })
  }

  @Builder
  quickSortActionPill() {
    Row({ space: 2 }) {
      Row({ space: 3 }) {
        SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
          .fontSize(12)
          .fontColor([this.pal.dim])
        if (this.winWidthVp >= 360) {
          Text('排序')
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.dim)
            .maxLines(1)
        }
      }
      .id('search_landing_quick_sort_btn')
      .accessibilityText('自定义搜索页板块排序')
      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
      .borderRadius(Tokens.rPill)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .onClick(() => {
        this.openOrderSheet();
      })

      Row()
        .width(0.5)
        .height(10)
        .backgroundColor(this.pal.line)
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  searchHistorySection() {
    Column({ space: 10 }) {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.clock'))
          .fontSize(15.5)
          .fontColor([this.pal.accent])
        Text('搜索历史')
          .fontSize(Tokens.fsSub)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
        Blank()
        if (this.historyEditMode) {
          Row({ space: 2 }) {
            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.trash'))
                .fontSize(12)
                .fontColor([this.pal.err])
              Text('清空全部')
                .fontSize(Tokens.fsCaption)
                .fontColor(this.pal.err)
            }
            .id('search_history_edit_clear_btn')
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.clearAllHistory();
            })

            Row()
              .width(0.5)
              .height(10)
              .backgroundColor(this.pal.line)

            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(12)
                .fontColor([this.pal.accent])
              Text('完成')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
            }
            .id('search_history_done_btn')
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.exitHistoryEditMode();
            })
          }
          .alignItems(VerticalAlign.Center)
        } else {
          Row({ space: 2 }) {
            if (this.isFirstVisibleLandingSection(SEARCH_SECTION_HISTORY)) {
              this.quickSortActionPill()
            }

            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.square_and_pencil'))
                .fontSize(12)
                .fontColor([this.pal.dim])
              Text('编辑')
                .fontSize(Tokens.fsCaption)
                .fontColor(this.pal.dim)
            }
            .id('search_history_edit_btn')
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.enterHistoryEditMode();
            })

            Row()
              .width(0.5)
              .height(10)
              .backgroundColor(this.pal.line)

            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.trash'))
                .fontSize(12)
                .fontColor([this.pal.dim2])
              Text('清空')
                .fontSize(Tokens.fsCaption)
                .fontColor(this.pal.dim2)
            }
            .id('search_history_clear_btn')
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.clearAllHistory();
            })
          }
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.historyEditMode) {
        Text('点按单条即可删除，长按可修改或填入搜索框')
          .id('search_history_edit_hint')
          .fontSize(11.5)
          .fontColor(this.pal.dim2)
          .width('100%')
          .margin({ top: -4 })
      }

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.history, (kw: string) => {
          Row({ space: 6 }) {
            Text(kw)
              .fontSize(Tokens.fsFoot)
              .fontColor(this.pal.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({
                maxWidth: computeSearchHistoryTextMaxWidth(
                  this.winWidthVp,
                  resolvePagePad(this.winWidthVp),
                  this.historyEditMode
                )
              })
            if (this.historyEditMode) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(9.5)
                  .fontColor([this.pal.dim])
              }
              .width(16)
              .height(16)
              .borderRadius(8)
              .backgroundColor(this.themeDark ? '#29FFFFFF' : '#14000000')
              .flexShrink(0)
            }
          }
          .id('search_history_chip_' + kw)
          .accessibilityText(this.historyEditMode ? ('删除搜索历史 ' + kw) : ('搜索 ' + kw))
          .constraintSize({ maxWidth: '100%' })
          .padding(this.historyEditMode
            ? { left: 12, right: 8, top: 6.5, bottom: 6.5 }
            : { left: 13, right: 13, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
          .border(this.historyEditMode
            ? { width: 1, color: this.pal.accentTintBorder }
            : Mat.cardBorder(this.hdsOn, this.pal))
          .margin({ right: 8, bottom: 8 })
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .gesture(
            LongPressGesture({ repeat: false, duration: 420 })
              .onAction(() => {
                this.openHistoryActionSheet(kw);
              })
          )
          .onClick(() => {
            if (shouldSuppressHistoryTapAfterLongPress(this.lastHistoryLongPressAt, Date.now())) {
              return;
            }
            if (this.historyEditMode) {
              Haptics.soft();
              this.deleteSingleHistory(kw, false);
            } else {
              Haptics.tap();
              void this.doSearch(kw, true);
            }
          })
        }, (kw: string) => kw)
      }
      .width('100%')
    }
    .id('search_history_section')
    .width('100%')
  }

  @Builder
  searchDiscoverSection() {
    Column({ space: 10 }) {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.wand_and_stars'))
          .fontSize(16)
          .fontColor([this.pal.accent])
        Text('搜索发现')
          .fontSize(Tokens.fsSub)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
        Blank()
        Row({ space: 2 }) {
          if (this.isFirstVisibleLandingSection(SEARCH_SECTION_DISCOVER)) {
            this.quickSortActionPill()
          }

          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(12)
              .fontColor([this.discoverRefreshing ? this.pal.accent : this.pal.dim])
              .rotate({ angle: this.discoverSpinAngle })
              .animation({ duration: Motion.scaleDuration(420, this.animationSpeed, 160), curve: Curve.EaseOut })
            Text(this.discoverRefreshing ? '刷新中' : '换一换')
              .fontSize(Tokens.fsCaption)
              .fontColor(this.discoverRefreshing ? this.pal.accent : this.pal.dim)
          }
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .enabled(!this.discoverRefreshing)
          .opacity(this.discoverRefreshing ? 0.8 : 1)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tick();
            void this.loadDiscoverWords(true);
          })

          Row()
            .width(0.5)
            .height(10)
            .backgroundColor(this.pal.line)

          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.eye_slash'))
              .fontSize(12)
              .fontColor([this.pal.dim2])
            Text('隐藏')
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
          }
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.soft();
            this.setHideDiscover(true);
          })
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.discoverWords, (kw: string) => {
          Text(kw)
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: '100%' })
            .padding({ left: 13, right: 13, top: 7, bottom: 7 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
            .border(Mat.cardBorder(this.hdsOn, this.pal))
            .margin({ right: 8, bottom: 8 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tap();
              void this.doSearch(kw, true);
            })
        }, (kw: string, idx: number) => 'disc_' + idx + '_' + kw)
      }
      .width('100%')
    }
    .id('search_discover_section')
    .width('100%')
  }

  @Builder
  searchHotSection() {
    Column({ space: 10 }) {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.flame_fill'))
          .fontSize(17)
          .fontColor([this.pal.accent])
        Text('B 站热搜')
          .fontSize(Tokens.fsSub)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
          .maxLines(1)
        Blank()
        Row({ space: 2 }) {
          if (this.isFirstVisibleLandingSection(SEARCH_SECTION_HOT)) {
            this.quickSortActionPill()
          }

          Row({ space: 2 }) {
            Text('完整榜单')
              .fontSize(Tokens.fsCaption)
              .maxFontScale(1.15)
              .maxLines(1)
              .fontColor(this.pal.dim)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(11)
              .fontColor([this.pal.dim2])
          }
          .id('search_hot_full_btn')
          .accessibilityText('查看 B 站完整热搜榜')
          .padding({ left: 8, right: 6, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.openHotRankingSheet();
          })

          Row()
            .width(0.5)
            .height(10)
            .backgroundColor(this.pal.line)

          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.eye_slash'))
              .fontSize(12)
              .fontColor([this.pal.dim2])
            Text('隐藏')
              .fontSize(Tokens.fsCaption)
              .maxFontScale(1.15)
              .maxLines(1)
              .fontColor(this.pal.dim2)
          }
          .id('search_hot_hide_btn')
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.soft();
            this.setHideHot(true);
          })
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Column({ space: 0 }) {
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
          ForEach(sliceSearchHotPreview(this.hotItems, SEARCH_HOT_PREVIEW_LIMIT), (item: SearchHotItem) => {
            SearchHotItemRow({
              item: item,
              showHeat: false,
              showChevron: false,
              compact: true,
              cardStyle: false,
              onTap: (picked: SearchHotItem) => {
                const kw: string = resolveSearchHotQuery(picked);
                if (kw !== '') {
                  void this.doSearch(kw, true);
                }
              }
            })
              .id('search_hot_item_' + (item.rank - 1))
              .width(this.winWidthVp >= 640 ? '50%' : '100%')
          }, (item: SearchHotItem) => item.id)
        }
        .width('100%')

        if (hasMoreSearchHotItems(this.hotItems.length, SEARCH_HOT_PREVIEW_LIMIT)) {
          Row()
            .width('100%')
            .height(0.5)
            .margin({ top: 4 })
            .backgroundColor(this.pal.line)

          Row({ space: 4 }) {
            Text('查看完整榜单（共 ' + this.hotItems.length + ' 条）')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
              .maxFontScale(1.15)
              .maxLines(1)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(12)
              .fontColor([this.pal.accent])
          }
          .id('search_hot_more_footer_btn')
          .accessibilityText('查看 B 站完整热搜榜，共 ' + this.hotItems.length + ' 条')
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .padding({ top: 11, bottom: 9 })
          .borderRadius(this.searchListLayout().flatContinuous ? 4 : Tokens.rMd)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            this.openHotRankingSheet();
          })
        }
      }
      .width('100%')
      .padding(this.searchListLayout().flatContinuous ? { left: 0, right: 0, top: 4, bottom: 4 } : 6)
      .borderRadius(this.searchListLayout().flatContinuous ? 4 : Tokens.rCard)
      .backgroundColor(this.searchListLayout().flatContinuous ? Color.Transparent : Mat.cardBg(this.hdsOn, this.pal))
      .border(this.searchListLayout().flatContinuous
        ? { width: { top: 0.5, bottom: 0.5 }, color: this.pal.lineSoft }
        : Mat.cardBorder(this.hdsOn, this.pal))
    }
    .id('search_hot_section')
    .width('100%')
  }

  private handleSearchNotInterested(item: VideoCardItem, reason: VideoNotInterestedReason): void {
    const msg: string = applyVideoNotInterested(item, reason);
    if (item.isLive) {
      this.lives = filterListAfterNotInterested(this.lives, item, reason);
    } else {
      this.videos = filterListAfterNotInterested(this.videos, item, reason);
    }
    Haptics.soft();
    Toast.ok(msg);
  }

  private handleSearchBlockUp(item: VideoCardItem): void {
    if (item.ownerMid <= 0) {
      return;
    }
    BlockUserCoordinator.requestBlockUser({
      mid: item.ownerMid,
      uname: item.ownerName,
      reSrc: 14,
      onLocalApplied: () => {
        HomeRcmdCache.removeByOwnerMid(item.ownerMid);
        this.videos = this.videos.filter((v: VideoCardItem) => v.ownerMid !== item.ownerMid);
        this.lives = this.lives.filter((v: VideoCardItem) => v.ownerMid !== item.ownerMid);
        this.articles = this.articles.filter((a: SearchArticleItem) => a.authorMid !== item.ownerMid);
      }
    });
  }

  private openVideo(item: VideoCardItem, geoId: string): void {
    if (!item.isLive && item.bvid !== '') {
      PlayPreloadCache.warmVideo(item.bvid, item.cid);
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
      duration: item.duration,
      geoId: geoId,
      isLive: item.isLive,
      roomId: item.roomId,
      videoWidth: item.width,
      videoHeight: item.height
    };
    pushFreshPlayerRoute(this.stack, param);
  }

  private openBangumi(b: BangumiCardItem, coverNodeId: string = ''): void {
    Haptics.tap();
    if (coverNodeId !== '') {
      HeroTransition.captureForPlayer(
        this.getUIContext(),
        coverNodeId,
        Tokens.rMd,
        HeroTransition.playerMatchKey('', 0, b.seasonId, b.epId)
      );
    }
    PlayPreloadCache.warmBangumi(b.seasonId, b.epId, false);
    const p: PlayerRouteParam = {
      bvid: '',
      aid: 0,
      cid: 0,
      title: b.title,
      cover: b.cover,
      ownerName: b.seasonTypeName,
      ownerMid: 0,
      ownerFace: b.cover,
      duration: 0,
      isBangumi: true,
      seasonId: b.seasonId,
      epId: b.epId
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private openUp(mid: number, name: string, face: string): void {
    const p: UpSpaceRouteParam = { mid: mid, name: name, face: face };
    this.stack.pushPathByName('up_space', p);
  }

  private canWhisperUp(mid: number): boolean {
    return canShowWhisperEntry(mid, BiliHttp.cookieMid());
  }

  private openWhisperToUp(mid: number, name: string, face: string): void {
    openWhisperChatWithGuard(this.stack, {
      mid: mid,
      uname: name,
      face: face
    });
  }

  private openArticle(art: SearchArticleItem): void {
    Haptics.tap();
    const ap: ArticleDetailRouteParam = buildSearchArticleDetailParam(art);
    this.stack.pushPathByName('article_detail', ap);
  }

  private openLiveFromUp(up: SearchUpItem): void {
    const rid: number = Math.floor(up.roomId ?? 0);
    if (rid <= 0) {
      this.openUp(up.mid, up.uname, up.face);
      return;
    }
    HeroTransition.clearPendingPlayerSource();
    Haptics.tap();
    const p: PlayerRouteParam = {
      bvid: '',
      aid: rid,
      cid: rid,
      title: up.uname !== '' ? (up.uname + ' 的直播间') : ('直播间 ' + String(rid)),
      cover: up.face,
      ownerName: up.uname,
      ownerMid: up.mid,
      ownerFace: up.face,
      duration: 0,
      isLive: true,
      roomId: rid
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private onUpRemarkRevChange(): void {
    if (this.searched && this.ups.length > 0 && this.searchedKeyword !== '') {
      this.recomputeFeaturedUpDecision();
    }
  }

  private effectiveSearchKeyword(): string {
    if (!this.forceOriginalQuery && this.correctedKeyword !== '') {
      return this.correctedKeyword;
    }
    return this.searchedKeyword;
  }

  private shouldShowSpellCorrectionBanner(): boolean {
    return this.correctedKeyword !== '' && !this.forceOriginalQuery && !this.isWordFilterActive();
  }

  private recomputeFeaturedUpDecision(): void {
    this.featuredUpDecision = resolveFeaturedSearchUp({
      query: this.effectiveSearchKeyword(),
      ups: this.ups,
      videos: this.videos,
      videoOrder: this.videoOrder,
      videoDuration: this.videoDuration,
      wordFilterActive: false,
      getRemark: (mid: number) => PrefsStore.getUpRemark(mid)
    });
  }

  private shouldShowFeaturedUps(): boolean {
    return this.featuredUpDecision.up !== null &&
      this.videoOrder === 'totalrank' &&
      this.videoDuration === 0 &&
      !this.isWordFilterActive();
  }

  private canFollowFeaturedUp(up: SearchUpItem): boolean {
    if (up.mid <= 0 || !BiliHttp.hasLoginCookie()) {
      return false;
    }
    const selfMid: number = BiliHttp.cookieMid();
    return !(selfMid > 0 && up.mid === selfMid);
  }

  private isFeaturedUpFollowed(mid: number): boolean {
    if (this.followUpRev < -1 || mid <= 0 || !BiliHttp.hasLoginCookie()) {
      return false;
    }
    const authTag: string = BiliHttp.authIdentityTag();
    if (authTag === '' || authTag === 'guest') {
      return false;
    }
    if (!FollowedUpLabel.isHydratedFor(authTag)) {
      FollowedUpLabel.hydrateFromStoredMids(authTag, PrefsStore.loadFollowedMids(authTag));
    }
    return FollowedUpLabel.isKnownFollowed(authTag, mid);
  }

  private syncFeaturedUpFollowStateIfNeeded(): void {
    const up: SearchUpItem | null = this.featuredUpDecision.up;
    if (up === null || !this.canFollowFeaturedUp(up)) {
      return;
    }
    const authTag: string = BiliHttp.authIdentityTag();
    if (authTag === '' || authTag === 'guest') {
      return;
    }
    if (!FollowedUpLabel.isHydratedFor(authTag)) {
      FollowedUpLabel.hydrateFromStoredMids(authTag, PrefsStore.loadFollowedMids(authTag));
    }
    if (FollowedUpLabel.filterUnverifiedMids(authTag, [up.mid]).length === 0) {
      return;
    }
    const targetMid: number = up.mid;
    void BiliUserApi.fetchUserRelationStatus(targetMid);
  }

  private toggleFeaturedUpFollow(up: SearchUpItem): void {
    if (up.mid <= 0 || this.followBusyMid === up.mid) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const selfMid: number = BiliHttp.cookieMid();
    if (selfMid > 0 && up.mid === selfMid) {
      return;
    }
    const nextFollow: boolean = !this.isFeaturedUpFollowed(up.mid);
    const targetMid: number = up.mid;
    this.followBusyMid = targetMid;
    void BiliUserApi.modifyRelationDetailed(targetMid, nextFollow ? 1 : 2, 11).then((res: RelationActionResult) => {
      if (this.pageDisposed) {
        return;
      }
      if (this.followBusyMid === targetMid) {
        this.followBusyMid = 0;
      }
      if (res.ok) {
        if (nextFollow) {
          Haptics.success();
          Toast.ok('已关注');
        } else {
          Haptics.soft();
          Toast.info('已取消关注');
        }
      } else {
        Toast.err(res.message !== '' ? res.message : '操作失败');
      }
    });
  }

  private isResultImmersiveActive(): boolean {
    return this.searched && this.searchResultImmersive;
  }

  private immersiveTopOffset(): number {
    if (this.immersiveHeaderH > 40) {
      return this.immersiveHeaderH + 6;
    }
    const baseTop: number = FloatingBarSpec.contentTopPad(this.topInset, false);
    const segH: number = 46;
    const filterH: number = this.activeTab === 'video' ? (this.filterBarOpen ? 76 : 36) : 0;
    return baseTop + segH + filterH + 8;
  }

  private immersiveChipBg(selected: boolean): ResourceColor {
    if (selected) {
      return Tokens.accentSoft;
    }
    if (this.isResultImmersiveActive()) {
      return this.themeDark ? '#2EFFFFFF' : '#99FFFFFF';
    }
    return Tokens.surface2;
  }

  @Builder
  searchResultHeaderContent() {
    Column({ space: 0 }) {
      Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
      Row() {
        SlidingSegment({
          options: SEARCH_TABS,
          selected: this.activeTab,
          compact: true,
          onSelect: (id: string) => {
            this.selectSearchTab(id);
          }
        })
      }
      .width('100%')
      .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: 8 })

      if (this.activeTab === 'video') {
        // PiliPlus 排序 + 时长双行快捷筛选
        Scroll() {
          Row({ space: 6 }) {
            ForEach(VIDEO_ORDERS, (o: SegmentOption) => {
              Text(o.label)
                .fontSize(11.5)
                .fontWeight(this.videoOrder === o.id ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.videoOrder === o.id ? Tokens.accent : Tokens.dim)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.immersiveChipBg(this.videoOrder === o.id))
                .border(this.isResultImmersiveActive() && this.videoOrder !== o.id
                  ? { width: 0.5, color: this.themeDark ? '#26FFFFFF' : '#1A000000' }
                  : { width: 0, color: Color.Transparent })
                .onClick(() => {
                  if (this.videoOrder !== o.id) {
                    Haptics.tick();
                    this.videoOrder = o.id;
                    void this.doSearch(this.query, true, this.forceOriginalQuery);
                  }
                })
            }, (o: SegmentOption) => o.id + '_' + (this.videoOrder === o.id ? '1' : '0') + '_' + (this.searchResultImmersive ? 'i' : 'n'))

            Row().width(1).height(14).backgroundColor(Tokens.line)

            ForEach(VIDEO_DURATIONS, (d: SegmentOption) => {
              Text(d.label)
                .fontSize(11.5)
                .fontWeight(String(this.videoDuration) === d.id ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(String(this.videoDuration) === d.id ? Tokens.accent : Tokens.dim)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.immersiveChipBg(String(this.videoDuration) === d.id))
                .border(this.isResultImmersiveActive() && String(this.videoDuration) !== d.id
                  ? { width: 0.5, color: this.themeDark ? '#26FFFFFF' : '#1A000000' }
                  : { width: 0, color: Color.Transparent })
                .onClick(() => {
                  const dv: number = Number(d.id);
                  if (this.videoDuration !== dv) {
                    Haptics.tick();
                    this.videoDuration = dv;
                    void this.doSearch(this.query, true, this.forceOriginalQuery);
                  }
                })
            }, (d: SegmentOption) => 'dur_' + d.id + '_' + (String(this.videoDuration) === d.id ? '1' : '0') + '_' + (this.searchResultImmersive ? 'i' : 'n'))

            Row().width(1).height(14).backgroundColor(Tokens.line)

            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.funnel'))
                .fontSize(11)
                .fontColor([this.filterBarOpen || this.includeKw !== '' || this.excludeKw !== '' ? Tokens.accent : Tokens.dim])
              Text(this.includeKw !== '' || this.excludeKw !== '' ? '已筛选' : '词过滤')
                .fontSize(11.5)
                .fontWeight(this.filterBarOpen || this.includeKw !== '' || this.excludeKw !== '' ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.filterBarOpen || this.includeKw !== '' || this.excludeKw !== '' ? Tokens.accent : Tokens.dim)
            }
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.immersiveChipBg(this.filterBarOpen || this.includeKw !== '' || this.excludeKw !== ''))
            .border(this.isResultImmersiveActive() && !(this.filterBarOpen || this.includeKw !== '' || this.excludeKw !== '')
              ? { width: 0.5, color: this.themeDark ? '#26FFFFFF' : '#1A000000' }
              : { width: 0, color: Color.Transparent })
            .onClick(() => {
              Haptics.tick();
              this.filterBarOpen = !this.filterBarOpen;
            })
          }
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad })
        }
        .scrollable(ScrollDirection.Horizontal)
        .align(Alignment.Start)
        .scrollBar(BarState.Off)
        .width('100%')
        .margin({ bottom: 8 })

        if (this.filterBarOpen) {
          Row({ space: 8 }) {
            TextInput({ text: this.includeKw, placeholder: '+ 必须含词' })
              .layoutWeight(1)
              .height(32)
              .fontSize(12)
              .placeholderFont({ size: 12 })
              .maxFontScale(1.15)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .caretColor(Tokens.accent)
              .backgroundColor(this.immersiveChipBg(false))
              .borderRadius(Tokens.rPill)
              .padding({ left: 11, right: 11, top: 0, bottom: 0 })
              .onChange((v: string) => { this.includeKw = v; })
            TextInput({ text: this.excludeKw, placeholder: '- 排除词' })
              .layoutWeight(1)
              .height(32)
              .fontSize(12)
              .placeholderFont({ size: 12 })
              .maxFontScale(1.15)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .caretColor(Tokens.accent)
              .backgroundColor(this.immersiveChipBg(false))
              .borderRadius(Tokens.rPill)
              .padding({ left: 11, right: 11, top: 0, bottom: 0 })
              .onChange((v: string) => { this.excludeKw = v; })
            if (this.includeKw !== '' || this.excludeKw !== '') {
              Text('清空')
                .fontSize(11.5)
                .fontColor(Tokens.accent)
                .onClick(() => {
                  this.includeKw = '';
                  this.excludeKw = '';
                })
            }
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: 8 })
          .alignItems(VerticalAlign.Center)
        }
      }
    }
    .width('100%')
  }

  private searchListBottomPad(baseExtraVp: number = 20): number {
    return resolveSubPageBottomReserveVp(
      this.bottomInset,
      baseExtraVp,
      isBottomAudioMiniBarOccupying(this.audioActive, this.audioPlayerSheetOpen, this.audioMiniRightMode)
    );
  }

  private shouldShowFeaturedBangumis(): boolean {
    return this.bangumis.length > 0 &&
      this.videoOrder === 'totalrank' &&
      this.videoDuration === 0 &&
      !this.isWordFilterActive();
  }

  private featuredBangumiItems(): BangumiCardItem[] {
    if (!this.shouldShowFeaturedBangumis()) {
      return [];
    }
    return this.bangumis.length > 2 ? this.bangumis.slice(0, 2) : this.bangumis;
  }

  @Builder
  bangumiCardItemView(b: BangumiCardItem, featured: boolean) {
    Row({ space: 12 }) {
      Image(b.cover)
        .id((featured ? 'hl_sbgm_top_' : 'hl_sbgm_') + b.seasonId)
        .width(featured ? 74 : 78)
        .height(featured ? 98 : 104)
        .borderRadius(this.searchListLayout().flatContinuous ? 6 : Tokens.rMd)
        .objectFit(ImageFit.Cover)
        .backgroundColor(Tokens.surface2)
        .flexShrink(0)
      Column({ space: 5 }) {
        Row({ space: 6 }) {
          if (b.badge !== '') {
            Text(b.badge)
              .fontSize(10.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(featured ? Tokens.accentInk : Tokens.accent)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(4)
              .backgroundColor(featured ? Tokens.accent : Tokens.accentSoft)
              .flexShrink(0)
          }
          Text(b.title)
            .fontSize(Tokens.fsSub)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
            .maxLines(featured ? 1 : 2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 6 }) {
          if (b.score !== '') {
            Text(b.score + ' 分')
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor('#F59E0B')
          }
          if (b.indexShow !== '') {
            Text(b.indexShow)
              .fontSize(11)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (b.desc !== '') {
          Text(b.desc)
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }

        if (featured) {
          Row({ space: 6 }) {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.play_fill'))
                .fontSize(11)
                .fontColor([Tokens.accentInk])
              Text('立即观看')
                .fontSize(11.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.accentInk)
            }
            .padding({ left: 10, right: 11, top: 4.5, bottom: 4.5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
          }
          .margin({ top: 2 })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(this.searchListLayout().flatContinuous && !featured
      ? { left: this.searchListLayout().flatPadH, right: this.searchListLayout().flatPadH, top: this.searchListLayout().flatPadV, bottom: this.searchListLayout().flatPadV }
      : 12)
    .borderRadius(this.searchListLayout().flatContinuous ? (featured ? 6 : 0) : Tokens.rCard)
    .backgroundColor(featured
      ? Tokens.accentTintCard
      : (this.searchListLayout().flatContinuous ? Color.Transparent : Mat.cardBg(this.hdsOn)))
    .border(featured
      ? { width: this.searchListLayout().flatContinuous ? 0.5 : 1, color: Tokens.accentTintBorder }
      : (this.searchListLayout().flatContinuous
        ? { width: { bottom: 0.5 }, color: { bottom: this.pal.lineSoft } }
        : Mat.cardBorder(this.hdsOn)))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .onClick(() => {
      this.openBangumi(b, (featured ? 'hl_sbgm_top_' : 'hl_sbgm_') + b.seasonId);
    })
  }

  @Builder
  featuredBangumiHeader() {
    if (this.shouldShowFeaturedBangumis()) {
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.film'))
            .fontSize(13)
            .fontColor([Tokens.accent])
          Text('相关番剧与影视')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Blank()
          if (this.bangumis.length > 2) {
            Row({ space: 2 }) {
              Text('全部 ' + String(this.bangumis.length) + ' 部')
                .fontSize(11.5)
                .fontColor(Tokens.accent)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(11.5)
                .fontColor([Tokens.accent])
            }
            .padding({ left: 8, right: 6, top: 3, bottom: 3 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .onClick(() => {
              Haptics.tick();
              this.activeTab = 'bangumi';
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        ForEach(this.featuredBangumiItems(), (b: BangumiCardItem) => {
          this.bangumiCardItemView(b, true)
        }, (b: BangumiCardItem) => 'fbgm_' + String(b.seasonId))
      }
      .width('100%')
      .padding({ bottom: 10 })
    }
  }

  @Builder
  featuredUpHeaderSection() {
    if (this.shouldShowFeaturedUps() && this.featuredUpDecision.up !== null) {
      SearchFeaturedUpCard({
        up: this.featuredUpDecision.up,
        totalUpCount: this.ups.length,
        isFollowed: this.isFeaturedUpFollowed(this.featuredUpDecision.up.mid),
        followBusy: this.followBusyMid === this.featuredUpDecision.up.mid,
        canFollow: this.canFollowFeaturedUp(this.featuredUpDecision.up),
        canWhisper: this.canWhisperUp(this.featuredUpDecision.up.mid),
        onOpenUp: () => {
          const target: SearchUpItem | null = this.featuredUpDecision.up;
          if (target !== null) {
            Haptics.tap();
            this.openUp(target.mid, target.uname, target.face);
          }
        },
        onToggleFollow: () => {
          const target: SearchUpItem | null = this.featuredUpDecision.up;
          if (target !== null) {
            this.toggleFeaturedUpFollow(target);
          }
        },
        onOpenWhisper: () => {
          const target: SearchUpItem | null = this.featuredUpDecision.up;
          if (target !== null) {
            this.openWhisperToUp(target.mid, target.uname, target.face);
          }
        },
        onOpenLive: () => {
          const target: SearchUpItem | null = this.featuredUpDecision.up;
          if (target !== null) {
            this.openLiveFromUp(target);
          }
        },
        onOpenAllUps: () => {
          Haptics.tick();
          this.activeTab = 'up';
        }
      })
    }
  }

  @Builder
  spellCorrectionHeaderBanner() {
    if (this.shouldShowSpellCorrectionBanner()) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.wand_and_stars'))
          .fontSize(13)
          .fontColor([this.pal.accent])
          .flexShrink(0)
        Text('已自动匹配「' + this.correctedKeyword + '」')
          .fontSize(12)
          .fontColor(this.pal.dim)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text('仍搜原词')
          .id('search_correction_orig_btn')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
          .padding({ left: 9, right: 9, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tick();
            const rawKw: string = this.searchedKeyword !== '' ? this.searchedKeyword : this.query;
            void this.doSearch(rawKw, true, true);
          })
      }
      .id('search_correction_banner')
      .width('100%')
      .padding({ left: 12, right: 10, top: 8, bottom: 8 })
      .margin({ bottom: 10 })
      .borderRadius(this.searchListLayout().flatContinuous ? 6 : Tokens.rMd)
      .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
      .border(Mat.cardBorder(this.hdsOn, this.pal))
      .alignItems(VerticalAlign.Center)
    }
  }

  private searchListLayout(): VideoListBoxLayout {
    return resolveVideoListBoxLayout(
      this.playerInfoBoxStyle,
      resolveListColumns(this.winWidthVp),
      resolvePagePad(this.winWidthVp)
    );
  }

  @Builder
  featuredSearchHeader() {
    if (this.shouldShowSpellCorrectionBanner() || this.shouldShowFeaturedUps() || this.shouldShowFeaturedBangumis()) {
      Column({ space: 0 }) {
        this.spellCorrectionHeaderBanner()
        if (shouldPlaceFeaturedUpBeforeBangumi(this.featuredUpDecision, this.bangumis, this.effectiveSearchKeyword())) {
          this.featuredUpHeaderSection()
          this.featuredBangumiHeader()
        } else {
          this.featuredBangumiHeader()
          this.featuredUpHeaderSection()
        }
      }
      .width('100%')
      .padding({
        left: this.searchListLayout().headerPadH,
        right: this.searchListLayout().headerPadH
      })
    }
  }

  @Builder
  searchResultBody(immersive: boolean) {
    if (this.loading && this.videos.length === 0 && this.ups.length === 0 && this.bangumis.length === 0 && this.articles.length === 0) {
      Column() {
        LoadingProgress().width(32).height(32).color(Tokens.accent)
      }
      .layoutWeight(immersive ? 0 : 1)
      .width('100%')
      .height(immersive ? '100%' : undefined)
      .padding({ top: immersive ? this.immersiveTopOffset() : 0 })
      .justifyContent(FlexAlign.Center)
    } else if (this.activeTab === 'video') {
      if (this.filteredResultVideos().length === 0 && !this.shouldShowFeaturedUps() && !this.shouldShowFeaturedBangumis()) {
        Column() {
          if (this.shouldShowSpellCorrectionBanner()) {
            Column() {
              this.spellCorrectionHeaderBanner()
            }
            .width('100%')
            .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
          }
          EmptyStateView({
            symbol: $r('sys.symbol.magnifyingglass'),
            title: '没有找到相关视频',
            desc: this.errorMsg !== '' ? this.errorMsg : '换个关键词或调整结果筛选条件试试'
          })
        }
        .layoutWeight(immersive ? 0 : 1)
        .width('100%')
        .height(immersive ? '100%' : undefined)
        .padding({ top: immersive ? this.immersiveTopOffset() : 0 })
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: this.searchListLayout().listSpace }) {
          ListItemGroup({
            space: this.searchListLayout().listSpace,
            header: () => { this.featuredSearchHeader(); },
            footer: () => { this.videoLoadMoreFooter(); }
          }) {
            LazyForEach(this.videoDataSource, (item: VideoCardItem) => {
              ListItem() {
                VideoCardView({
                  item: item,
                  columns: 1,
                  compactList: this.winWidthVp >= 640 && this.winWidthVp < 760,
                  flatContinuous: this.searchListLayout().flatContinuous,
                  flatPadH: this.searchListLayout().flatPadH,
                  flatPadV: this.searchListLayout().flatPadV,
                  entered: true,
                  onOpen: (v: VideoCardItem, gid: string) => {
                    this.openVideo(v, gid);
                  },
                  onOpenUp: (v: VideoCardItem) => {
                    this.openUp(v.ownerMid, v.ownerName, v.ownerFace);
                  }
                })
                  .reuseId(this.searchListLayout().flatContinuous ? 'search_video_card_flat' : 'search_video_card')
              }
            }, (item: VideoCardItem) => item.id)
          }
        }
        .cachedCount(6)
        .lanes(resolveListColumns(this.winWidthVp), this.searchListLayout().laneGutter)
        .contentStartOffset(immersive ? this.immersiveTopOffset() : 0)
        .layoutWeight(immersive ? 0 : 1)
        .width('100%')
        .height(immersive ? '100%' : undefined)
        .padding({ left: this.searchListLayout().outerPadH, right: this.searchListLayout().outerPadH })
        .scrollBar(BarState.Off)
        .onReachEnd(() => {
          if (!this.loading && this.searchHasMore && this.videos.length > 0 && !this.isWordFilterActive()) {
            const loadKw: string = this.searchedKeyword !== '' ? this.searchedKeyword : this.query;
            void this.doSearch(loadKw, false);
          }
        })
      }
    } else if (this.activeTab === 'bangumi') {
      if (this.bangumis.length === 0) {
        Column() {
          EmptyStateView({ symbol: $r('sys.symbol.film'), title: '未找到相关番剧或影视' })
        }
        .layoutWeight(immersive ? 0 : 1)
        .width('100%')
        .height(immersive ? '100%' : undefined)
        .padding({ top: immersive ? this.immersiveTopOffset() : 0 })
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: this.searchListLayout().listSpace }) {
          LazyForEach(this.bangumiDataSource, (b: BangumiCardItem) => {
            ListItem() {
              this.bangumiCardItemView(b, false)
            }
          }, (b: BangumiCardItem) => String(b.seasonId))
        }
        .cachedCount(6)
        .lanes(resolveListColumns(this.winWidthVp), this.searchListLayout().laneGutter)
        .contentStartOffset(immersive ? this.immersiveTopOffset() : 0)
        .layoutWeight(immersive ? 0 : 1)
        .width('100%')
        .height(immersive ? '100%' : undefined)
        .padding({ left: this.searchListLayout().outerPadH, right: this.searchListLayout().outerPadH, bottom: this.searchListBottomPad() })
        .scrollBar(BarState.Off)
      }
    } else if (this.activeTab === 'live') {
      if (this.lives.length === 0) {
        Column() {
          EmptyStateView({ symbol: $r('sys.symbol.play_video'), title: '暂无相关开播直播间' })
        }
        .layoutWeight(immersive ? 0 : 1)
        .width('100%')
        .height(immersive ? '100%' : undefined)
        .padding({ top: immersive ? this.immersiveTopOffset() : 0 })
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: this.searchListLayout().listSpace }) {
          LazyForEach(this.liveDataSource, (lv: VideoCardItem) => {
            ListItem() {
              VideoCardView({
                item: lv,
                columns: 1,
                compactList: this.winWidthVp >= 640 && this.winWidthVp < 760,
                flatContinuous: this.searchListLayout().flatContinuous,
                flatPadH: this.searchListLayout().flatPadH,
                flatPadV: this.searchListLayout().flatPadV,
                entered: true,
                onOpen: (v: VideoCardItem, gid: string) => {
                  this.openVideo(v, gid);
                }
              })
                .reuseId(this.searchListLayout().flatContinuous ? 'search_live_card_flat' : 'search_live_card')
            }
          }, (lv: VideoCardItem) => lv.id)
        }
        .cachedCount(6)
        .lanes(resolveListColumns(this.winWidthVp), this.searchListLayout().laneGutter)
        .contentStartOffset(immersive ? this.immersiveTopOffset() : 0)
        .layoutWeight(immersive ? 0 : 1)
        .width('100%')
        .height(immersive ? '100%' : undefined)
        .padding({ left: this.searchListLayout().outerPadH, right: this.searchListLayout().outerPadH, bottom: this.searchListBottomPad() })
        .scrollBar(BarState.Off)
      }
    } else if (this.activeTab === 'article') {
      if ((this.loading || this.articleLoading) && this.articles.length === 0) {
        Column() {
          LoadingProgress().width(32).height(32).color(this.pal.accent)
        }
        .layoutWeight(immersive ? 0 : 1)
        .width('100%')
        .height(immersive ? '100%' : undefined)
        .padding({ top: immersive ? this.immersiveTopOffset() : 0 })
        .justifyContent(FlexAlign.Center)
      } else if (this.articles.length === 0) {
        Column() {
          EmptyStateView({
            symbol: $r('sys.symbol.doc_plaintext'),
            title: this.articleErrorMsg !== '' ? '专栏加载失败' : '没有找到相关专栏',
            desc: this.articleErrorMsg !== '' ? this.articleErrorMsg : '换个关键词或切换分区筛选试试',
            actionLabel: this.articleErrorMsg !== '' ? '重新加载' : '',
            onAction: () => {
              void this.loadArticles(true);
            }
          })
        }
        .layoutWeight(immersive ? 0 : 1)
        .width('100%')
        .height(immersive ? '100%' : undefined)
        .padding({ top: immersive ? this.immersiveTopOffset() : 0 })
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: this.searchListLayout().listSpace }) {
          ListItemGroup({
            space: this.searchListLayout().listSpace,
            footer: () => { this.articleLoadMoreFooter(); }
          }) {
            LazyForEach(this.articleDataSource, (art: SearchArticleItem) => {
              ListItem() {
                SearchArticleCard({
                  item: art,
                  flatContinuous: this.searchListLayout().flatContinuous,
                  flatPadH: this.searchListLayout().flatPadH,
                  onOpen: (target: SearchArticleItem) => {
                    this.openArticle(target);
                  }
                })
              }
            }, (art: SearchArticleItem) => (art.isOpus === true ? 'op_' : 'cv_') + art.id)
          }
        }
        .cachedCount(6)
        .lanes(resolveListColumns(this.winWidthVp), this.searchListLayout().laneGutter)
        .contentStartOffset(immersive ? this.immersiveTopOffset() : 0)
        .layoutWeight(immersive ? 0 : 1)
        .width('100%')
        .height(immersive ? '100%' : undefined)
        .padding({ left: this.searchListLayout().outerPadH, right: this.searchListLayout().outerPadH })
        .scrollBar(BarState.Off)
        .onReachEnd(() => {
          if (!this.articleLoading && !this.articleLoadingMore && this.articleHasMore && this.articles.length > 0) {
            void this.loadArticles(false);
          }
        })
      }
    } else {
      if (this.ups.length === 0) {
        Column() {
          EmptyStateView({
            symbol: $r('sys.symbol.person'),
            title: '没有找到相关 UP 主',
            desc: '试试完整昵称'
          })
        }
        .layoutWeight(immersive ? 0 : 1)
        .width('100%')
        .height(immersive ? '100%' : undefined)
        .padding({ top: immersive ? this.immersiveTopOffset() : 0 })
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: this.searchListLayout().listSpace }) {
          LazyForEach(this.upDataSource, (up: SearchUpItem) => {
            ListItem() {
              Row({ space: 12 }) {
                VerifiedAvatarView({
                  srcUrl: up.face,
                  avatarSize: 48,
                  officialVerify: up.officialVerify ?? -1
                })
                Column({ space: 4 }) {
                  Text(this.upRemarkRev >= 0 ? PrefsStore.formatUpName(up.mid, up.uname) : up.uname)
                    .fontSize(Tokens.fsSub)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text('粉丝 ' + Format.count(up.fans) + ' · 投稿 ' + up.videos)
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  if (up.sign !== '') {
                    Text(up.sign)
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                  }
                }
                .layoutWeight(1)
                .constraintSize({ minWidth: 0 })
                .alignItems(HorizontalAlign.Start)

                if (this.canWhisperUp(up.mid)) {
                  Row({ space: 4 }) {
                    SymbolGlyph($r('sys.symbol.message'))
                      .fontSize(12)
                      .fontColor([Tokens.accent])
                      .flexShrink(0)
                    Text('私信')
                      .fontSize(Tokens.fsCaption)
                      .maxFontScale(1.15)
                      .maxLines(1)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accent)
                  }
                  .accessibilityText('发私信')
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .alignItems(VerticalAlign.Center)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.openWhisperToUp(up.mid, up.uname, up.face);
                  })
                } else {
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(16)
                    .fontColor([Tokens.dim2])
                }
              }
              .width('100%')
              .padding(this.searchListLayout().flatContinuous
                ? { left: this.searchListLayout().flatPadH, right: this.searchListLayout().flatPadH, top: 12, bottom: 12 }
                : 14)
              .borderRadius(this.searchListLayout().flatContinuous ? 0 : Tokens.rCard)
              .backgroundColor(this.searchListLayout().flatContinuous
                ? (!this.themeDark ? this.pal.surface : Color.Transparent)
                : Mat.cardBg(this.hdsOn))
              .border(this.searchListLayout().flatContinuous
                ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
                : Mat.cardBorder(this.hdsOn))
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => {
                Haptics.tap();
                this.openUp(up.mid, up.uname, up.face);
              })
            }
          }, (up: SearchUpItem) => String(up.mid))
        }
        .cachedCount(6)
        .lanes(resolveListColumns(this.winWidthVp), this.searchListLayout().laneGutter)
        .contentStartOffset(immersive ? this.immersiveTopOffset() : 0)
        .layoutWeight(immersive ? 0 : 1)
        .width('100%')
        .height(immersive ? '100%' : undefined)
        .padding({ left: this.searchListLayout().outerPadH, right: this.searchListLayout().outerPadH, bottom: this.searchListBottomPad() })
        .scrollBar(BarState.Off)
      }
    }
  }

  @Builder
  videoLoadMoreFooter() {
    Row({ space: 6 }) {
      if (this.loading) {
        LoadingProgress().width(16).height(16).color(this.pal.accent)
        Text('正在加载更多...')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim2)
      } else if (this.videos.length > 0 && this.searchHasMore) {
        Text('上拉自动加载 · 点击立即加载')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim2)
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.surface2)
          .onClick(() => {
            if (!this.loading && this.searchHasMore) {
              const loadKw: string = this.searchedKeyword !== '' ? this.searchedKeyword : this.query;
              void this.doSearch(loadKw, false);
            }
          })
      } else if (this.videos.length > 0 && !this.searchHasMore) {
        Text('已加载全部结果')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim2)
          .padding({ top: 4, bottom: 4 })
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .padding({ top: 10, bottom: this.searchListBottomPad() })
  }

  @Builder
  articleLoadMoreFooter() {
    Row({ space: 6 }) {
      if (this.articleLoadingMore) {
        LoadingProgress().width(16).height(16).color(this.pal.accent)
        Text('正在加载更多专栏...')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim2)
      } else if (this.articleErrorMsg !== '' && this.articles.length > 0) {
        Text('加载失败 · 点击重试')
          .id('search_article_retry_btn')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.accent)
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .onClick(() => {
            if (!this.articleLoading && !this.articleLoadingMore) {
              void this.loadArticles(false);
            }
          })
      } else if (this.articleHasMore && this.articles.length > 0) {
        Text('上拉自动加载 · 点击立即加载')
          .id('search_article_load_more_btn')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim2)
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.surface2)
          .onClick(() => {
            if (!this.articleLoading && !this.articleLoadingMore) {
              void this.loadArticles(false);
            }
          })
      } else if (this.articles.length > 0) {
        Text('已显示全部专栏结果')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim2)
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .padding({ top: 10, bottom: this.searchListBottomPad() })
  }

  private isWordFilterActive(): boolean {
    return this.filterBarOpen || this.includeKw !== '' || this.excludeKw !== '';
  }

  private activeTabLabel(): string {
    for (let i = 0; i < SEARCH_TABS.length; i++) {
      if (SEARCH_TABS[i].id === this.activeTab) {
        return SEARCH_TABS[i].label;
      }
    }
    return '视频';
  }

  private tabSymbol(id: string): Resource {
    if (id === 'bangumi') {
      return $r('sys.symbol.film');
    }
    if (id === 'live') {
      return $r('sys.symbol.TV_tv');
    }
    if (id === 'up') {
      return $r('sys.symbol.person');
    }
    if (id === 'article') {
      return $r('sys.symbol.doc_plaintext');
    }
    return $r('sys.symbol.play_video');
  }

  private tabCountDesc(id: string): string {
    if (this.loading && this.videos.length === 0 && this.bangumis.length === 0 &&
      this.lives.length === 0 && this.ups.length === 0 && this.articles.length === 0) {
      return '';
    }
    if (id === 'bangumi') {
      return this.bangumis.length > 0 ? ('共 ' + String(this.bangumis.length) + ' 部番剧或影视') : '暂无相关番剧或影视';
    }
    if (id === 'live') {
      return this.lives.length > 0 ? ('共 ' + String(this.lives.length) + ' 个开播直播间') : '暂无开播直播间';
    }
    if (id === 'up') {
      return this.ups.length > 0 ? ('共 ' + String(this.ups.length) + ' 位相关 UP 主') : '暂无相关 UP 主';
    }
    if (id === 'article') {
      return resolveSearchArticleTabDesc(
        this.loading || this.articleLoading,
        this.articlesLoaded,
        this.articles.length,
        this.articleTotalCount,
        this.articleErrorMsg
      );
    }
    return this.videos.length > 0 ? ('已加载 ' + String(this.videos.length) + ' 条视频') : '暂无相关视频';
  }

  @Builder
  searchTabPopupBuilder() {
    Column({ space: 4 }) {
      ForEach(SEARCH_TABS, (opt: SegmentOption) => {
        Row({ space: 10 }) {
          SymbolGlyph(this.tabSymbol(opt.id))
            .fontSize(16)
            .fontColor([this.activeTab === opt.id ? this.pal.accent : this.pal.dim])

          Column({ space: 2 }) {
            Text(opt.label)
              .fontSize(Tokens.fsBody)
              .fontWeight(this.activeTab === opt.id ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.activeTab === opt.id ? this.pal.accent : this.pal.fg)
            if (this.tabCountDesc(opt.id) !== '') {
              Text(this.tabCountDesc(opt.id))
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .maxLines(1)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.activeTab === opt.id) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(15)
              .fontColor([this.pal.accent])
              .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
          }
        }
        .id('search_tab_opt_' + opt.id)
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.activeTab === opt.id ? this.pal.accentSoft : Color.Transparent)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => {
          Haptics.tick();
          this.selectSearchTab(opt.id);
        })
      }, (opt: SegmentOption) => opt.id)
    }
    .width(214)
    .padding(6)
  }

  /**
   * 按当前实际展示行数动态匹配 NavDestination.title 高度：
   * - 未搜索态与非筛选结果态仅保留单行搜索栏（结果分类已收拢至搜索框左侧下拉切换），避免多出一行冗余胶囊；
   * - 视频与专栏结果态按实际筛选条行数精确扩展，确保悬浮液态玻璃胶囊完整落在原生材质与交互热区内。
   */
  private searchTitleH(): number {
    if (!this.searched) {
      return FloatingBarSpec.titleH(this.topInset, false);
    }
    if (this.activeTab === 'video') {
      return this.topInset + (this.filterBarOpen ? 148 : 104);
    }
    if (this.activeTab === 'article') {
      return this.topInset + 104;
    }
    return FloatingBarSpec.titleH(this.topInset, false);
  }

  /** 搜索结果列表顶部起始留白（静止时贴合悬浮液态玻璃栏下方，上滑时无缝穿透全部标签与状态栏） */
  private resultTopPad(): number {
    if (this.activeTab === 'video') {
      return this.topInset + (this.filterBarOpen ? 144 : 100);
    }
    if (this.activeTab === 'article') {
      return this.topInset + 100;
    }
    return this.topInset + 58;
  }

  @Builder
  pageTopBar() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.isResultImmersiveActive() || this.topBarMaskStyle !== 'none') {
        TopGradientBlurBackdrop({
          maskHeightVp: this.searchTitleH(),
          topInset: this.topInset,
          doubleRow: this.searched && (this.activeTab === 'video' || this.activeTab === 'article'),
          immersive: this.isResultImmersiveActive()
        })
          .zIndex(0)
          .hitTestBehavior(HitTestMode.None)
      }

      Column({ space: 8 }) {
      Row({ space: 8 }) {
        GlassSymbolButton({
          symbol: $r('sys.symbol.chevron_left'),
          label: '返回',
          btnSize: 40,
          iconSize: 20,
          onTap: () => {
            this.handleBackTap();
          }
        })
          .id('search_back_btn')

        Row({ space: this.searched ? 6 : 8 }) {
          if (this.searched) {
            Row({ space: 3 }) {
              Text(this.activeTabLabel())
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                .maxLines(1)
              SymbolGlyph($r('sys.symbol.chevron_down'))
                .fontSize(10)
                .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
                .rotate({ angle: this.tabPopupOpen ? 180 : 0 })
                .animation(Motion.fadeOpts(180, this.animationSpeed))
            }
            .id('search_result_tab_btn')
            .height(28)
            .padding({ left: 2, right: 4 })
            .borderRadius(Tokens.rPill)
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tick();
              this.blurSearchInput();
              this.tabPopupOpen = !this.tabPopupOpen;
            })
            .bindPopup(
              this.tabPopupOpen,
              Mat.popupOpts(
                this.hdsOn,
                () => { this.searchTabPopupBuilder(); },
                Placement.BottomLeft,
                { x: -10, y: 10 },
                (visible: boolean) => { this.tabPopupOpen = visible; },
                18,
                Motion.popupMenuTransition(this.motionMode, false, this.animationSpeed)
              )
            )

            Row()
              .width(1)
              .height(14)
              .backgroundColor(Mat.floatingSubFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
              .opacity(0.28)
          } else {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(16)
              .maxFontScale(1.15)
              .fontColor([Mat.floatingSubIcon(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength)])
          }

          TextInput({ text: this.query, placeholder: '搜索或粘贴 BV / av / b23.tv / ss 链接...' })
            .id('balabala_search_input')
            .layoutWeight(1)
            .height(38)
            .padding({ left: 2, right: 2, top: 0, bottom: 0 })
            .fontSize(Tokens.fsBody)
            .placeholderFont({ size: Tokens.fsBody })
            .maxFontScale(1.18)
            .fontColor(Mat.floatingFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
            .placeholderColor(Mat.floatingSubFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
            .backgroundColor(Color.Transparent)
            .enterKeyType(EnterKeyType.Search)
            .defaultFocus(this.autoFocusInput)
            .onEditChange((isEditing: boolean) => {
              if (isEditing && this.tabPopupOpen) {
                this.tabPopupOpen = false;
              }
              if (isEditing && this.orderSheetOpen) {
                this.orderSheetOpen = false;
              }
              if (isEditing && this.hotRankingSheetOpen) {
                this.hotRankingSheetOpen = false;
              }
              if (isEditing && this.historyEditMode) {
                this.historyEditMode = false;
              }
            })
            .onChange((v: string) => {
              this.query = v;
              if (v.trim() === '') {
                this.returnToSearchLanding(false, false);
              } else {
                if (this.historyEditMode) {
                  this.historyEditMode = false;
                }
                if (!this.searched) {
                  this.scheduleSuggest(v);
                }
              }
            })
            .onSubmit(() => {
              Haptics.tap();
              void this.doSearch(this.query, true);
            })

          if (this.query !== '') {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
              .id('search_clear_btn')
              .fontSize(16)
              .maxFontScale(1.15)
              .fontColor([Mat.floatingSubIcon(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength)])
              .onClick(() => {
                Haptics.tap();
                this.returnToSearchLanding(true, false);
              })
          }
        }
        .layoutWeight(1)
        .height(40)
        .padding({ left: 12, right: 12 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Mat.floatingBg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
        .backgroundEffect(Mat.floatingEffect(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, false, this.themeDark, this.materialQuality, this.glassStrength))
        .border(Mat.floatingBorder(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
        .shadow(Mat.floatingShadow(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
        .systemMaterial(Mat.capsule(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
        .alignItems(VerticalAlign.Center)

        FloatingTextPill({
          label: '搜索',
          accentText: true,
          onTap: () => {
            void this.doSearch(this.query, true);
          }
        })
      }
      .width('100%')
      .padding({ right: this.titleBtnRightReserveVp })
      .hitTestBehavior(HitTestMode.Transparent)
      .alignItems(VerticalAlign.Center)

      // 视频排序 / 时长 / 词过滤悬浮液态玻璃条（对齐首页子分区横向液态玻璃胶囊）
      if (this.searched && this.activeTab === 'video') {
        Row() {
          Scroll(this.filterBarScroller) {
            Row({ space: 2 }) {
              ForEach(VIDEO_ORDERS, (o: SegmentOption) => {
                Text(o.label)
                  .fontSize(Tokens.fsCaption)
                  .maxFontScale(1.18)
                  .maxLines(1)
                  .fontWeight(this.videoOrder === o.id ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.videoOrder === o.id
                    ? Tokens.accentInk
                    : Mat.floatingFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
                  .padding({ left: 11, right: 11, top: 5.5, bottom: 5.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.videoOrder === o.id
                    ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                    : Color.Transparent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    if (this.videoOrder !== o.id) {
                      Haptics.tick();
                      this.videoOrder = o.id;
                      void this.doSearch(this.query, true, this.forceOriginalQuery);
                    }
                  })
              }, (o: SegmentOption) => 'ord_' + o.id + '_' + (this.videoOrder === o.id ? '1' : '0'))

              Row()
                .width(1)
                .height(14)
                .margin({ left: 4, right: 4 })
                .backgroundColor(Mat.floatingSubFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
                .opacity(0.28)

              ForEach(VIDEO_DURATIONS, (d: SegmentOption) => {
                Text(d.label)
                  .fontSize(Tokens.fsCaption)
                  .maxFontScale(1.18)
                  .maxLines(1)
                  .fontWeight(String(this.videoDuration) === d.id ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(String(this.videoDuration) === d.id
                    ? Tokens.accentInk
                    : Mat.floatingFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
                  .padding({ left: 11, right: 11, top: 5.5, bottom: 5.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(String(this.videoDuration) === d.id
                    ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                    : Color.Transparent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    const dv: number = Number(d.id);
                    if (this.videoDuration !== dv) {
                      Haptics.tick();
                      this.videoDuration = dv;
                      void this.doSearch(this.query, true, this.forceOriginalQuery);
                    }
                  })
              }, (d: SegmentOption) => 'dur_' + d.id + '_' + (String(this.videoDuration) === d.id ? '1' : '0'))

              Row()
                .width(1)
                .height(14)
                .margin({ left: 4, right: 4 })
                .backgroundColor(Mat.floatingSubFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
                .opacity(0.28)

              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.funnel'))
                  .fontSize(11.5)
                  .maxFontScale(1.15)
                  .fontColor([this.isWordFilterActive()
                    ? Tokens.accentInk
                    : Mat.floatingIcon(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength)])
                Text(this.includeKw !== '' || this.excludeKw !== '' ? '已筛选' : '词过滤')
                  .fontSize(Tokens.fsCaption)
                  .maxFontScale(1.18)
                  .maxLines(1)
                  .fontWeight(this.isWordFilterActive() ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.isWordFilterActive()
                    ? Tokens.accentInk
                    : Mat.floatingFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
              }
              .padding({ left: 11, right: 11, top: 5.5, bottom: 5.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.isWordFilterActive()
                ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                : Color.Transparent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tick();
                this.filterBarOpen = !this.filterBarOpen;
              })
            }
            .alignItems(VerticalAlign.Center)
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .constraintSize({ maxWidth: '100%' })
          .padding(3)
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.floatingBg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
          .backgroundEffect(Mat.floatingEffect(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, false, this.themeDark, this.materialQuality, this.glassStrength))
          .border(Mat.floatingBorder(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
          .shadow(Mat.floatingShadow(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
          .systemMaterial(Mat.capsule(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed)))
      } else if (this.searched && this.activeTab === 'article') {
        // 专栏排序 + 分区筛选悬浮液态玻璃条（与视频筛选胶囊条视觉与交互统一）
        Row() {
          Scroll(this.articleFilterBarScroller) {
            Row({ space: 2 }) {
              ForEach(SEARCH_ARTICLE_ORDERS, (o: SearchArticleOrderOption) => {
                Text(o.label)
                  .id('search_article_order_' + o.id)
                  .fontSize(Tokens.fsCaption)
                  .maxFontScale(1.18)
                  .maxLines(1)
                  .fontWeight(this.articleOrder === o.id ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.articleOrder === o.id
                    ? this.pal.accentInk
                    : Mat.floatingFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
                  .padding({ left: 11, right: 11, top: 5.5, bottom: 5.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.articleOrder === o.id ? this.pal.accent : Color.Transparent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    if (this.articleOrder !== o.id) {
                      Haptics.tick();
                      this.articleOrder = o.id;
                      void this.loadArticles(true);
                    }
                  })
              }, (o: SearchArticleOrderOption) => 'aord_' + o.id + '_' + (this.articleOrder === o.id ? '1' : '0'))

              Row()
                .width(1)
                .height(14)
                .margin({ left: 4, right: 4 })
                .backgroundColor(Mat.floatingSubFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
                .opacity(0.28)

              ForEach(SEARCH_ARTICLE_CATEGORIES, (c: SearchArticleCategoryOption) => {
                Text(c.label)
                  .id('search_article_cat_' + String(c.id))
                  .fontSize(Tokens.fsCaption)
                  .maxFontScale(1.18)
                  .maxLines(1)
                  .fontWeight(this.articleCategoryId === c.id ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.articleCategoryId === c.id
                    ? this.pal.accentInk
                    : Mat.floatingFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
                  .padding({ left: 11, right: 11, top: 5.5, bottom: 5.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.articleCategoryId === c.id ? this.pal.accent : Color.Transparent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    if (this.articleCategoryId !== c.id) {
                      Haptics.tick();
                      this.articleCategoryId = c.id;
                      void this.loadArticles(true);
                    }
                  })
              }, (c: SearchArticleCategoryOption) => 'acat_' + String(c.id) + '_' + (this.articleCategoryId === c.id ? '1' : '0'))
            }
            .alignItems(VerticalAlign.Center)
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .constraintSize({ maxWidth: '100%' })
          .padding(3)
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.floatingBg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
          .backgroundEffect(Mat.floatingEffect(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, false, this.themeDark, this.materialQuality, this.glassStrength))
          .border(Mat.floatingBorder(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
          .shadow(Mat.floatingShadow(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
          .systemMaterial(Mat.capsule(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed)))
      }

      // 词过滤展开态悬浮液态玻璃输入胶囊
      if (this.searched && this.activeTab === 'video' && this.filterBarOpen) {
        Row({ space: 8 }) {
          Row() {
            TextInput({ text: this.includeKw, placeholder: '+ 必须含词' })
              .width('100%')
              .height(34)
              .fontSize(Tokens.fsCaption)
              .placeholderFont({ size: Tokens.fsCaption })
              .maxFontScale(1.15)
              .fontColor(Mat.floatingFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
              .placeholderColor(Mat.floatingSubFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
              .backgroundColor(Color.Transparent)
              .padding({ left: 2, right: 2, top: 0, bottom: 0 })
              .onChange((v: string) => { this.includeKw = v; })
          }
          .layoutWeight(1)
          .height(36)
          .padding({ left: 10, right: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.floatingBg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
          .backgroundEffect(Mat.floatingEffect(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, false, this.themeDark, this.materialQuality, this.glassStrength))
          .border(Mat.floatingBorder(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
          .shadow(Mat.floatingShadow(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
          .systemMaterial(Mat.capsule(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
          .alignItems(VerticalAlign.Center)

          Row() {
            TextInput({ text: this.excludeKw, placeholder: '- 排除词' })
              .width('100%')
              .height(34)
              .fontSize(Tokens.fsCaption)
              .placeholderFont({ size: Tokens.fsCaption })
              .maxFontScale(1.15)
              .fontColor(Mat.floatingFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
              .placeholderColor(Mat.floatingSubFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
              .backgroundColor(Color.Transparent)
              .padding({ left: 2, right: 2, top: 0, bottom: 0 })
              .onChange((v: string) => { this.excludeKw = v; })
          }
          .layoutWeight(1)
          .height(36)
          .padding({ left: 10, right: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.floatingBg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
          .backgroundEffect(Mat.floatingEffect(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, false, this.themeDark, this.materialQuality, this.glassStrength))
          .border(Mat.floatingBorder(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
          .shadow(Mat.floatingShadow(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
          .systemMaterial(Mat.capsule(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
          .alignItems(VerticalAlign.Center)

          if (this.includeKw !== '' || this.excludeKw !== '') {
            Row() {
              Text('清空')
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .maxLines(1)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            }
            .height(36)
            .padding({ left: 12, right: 12 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.floatingBg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
            .backgroundEffect(Mat.floatingEffect(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, false, this.themeDark, this.materialQuality, this.glassStrength))
            .border(Mat.floatingBorder(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
            .shadow(Mat.floatingShadow(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
            .systemMaterial(Mat.capsule(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.soft();
              this.includeKw = '';
              this.excludeKw = '';
            })
          }
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .alignItems(VerticalAlign.Center)
        .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed)))
      }
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Start)
      .alignItems(HorizontalAlign.Start)
      .padding({
        left: resolvePagePad(this.winWidthVp),
        right: resolvePagePad(this.winWidthVp),
        top: FloatingBarSpec.titleTopPad(this.topInset),
        bottom: 8
      })
      .backgroundColor(Color.Transparent)
      .zIndex(1)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .opacity(this.heroTopBarOpacity)
    .scale(this.heroActive
      ? { x: this.heroTopBarScale, y: this.heroTopBarScale, centerX: '50%', centerY: FloatingBarSpec.titleTopPad(this.topInset) + 20 }
      : { x: 1, y: 1 })
    .translate({ y: this.heroTopBarTy })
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
        if (!this.searched) {
          if (this.suggestions.length > 0) {
            List({ space: 2 }) {
              ListItem() {
                Row().width('100%').height(FloatingBarSpec.contentTopPad(this.topInset, false))
              }
              ForEach(this.suggestions, (sg: string) => {
                ListItem() {
                  Row({ space: 10 }) {
                    SymbolGlyph($r('sys.symbol.magnifyingglass'))
                      .fontSize(15)
                      .fontColor([this.pal.dim2])
                    Text(sg)
                      .fontSize(Tokens.fsBody)
                      .fontColor(this.pal.fg)
                      .layoutWeight(1)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onClick(() => {
                    Haptics.tap();
                    void this.doSearch(sg, true);
                  })
                }
              }, (sg: string) => sg)
            }
            .layoutWeight(1)
            .width('100%')
            .scrollBar(BarState.Off)
          } else {
            Scroll() {
              Column({ space: 18 }) {
                Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
                ForEach(this.visibleLandingSections(), (secId: SearchLandingSectionId) => {
                  if (secId === SEARCH_SECTION_HISTORY) {
                    this.searchHistorySection()
                  } else if (secId === SEARCH_SECTION_DISCOVER) {
                    this.searchDiscoverSection()
                  } else if (secId === SEARCH_SECTION_HOT) {
                    this.searchHotSection()
                  }
                }, (secId: SearchLandingSectionId) => 'search_landing_' + secId)

                if (this.visibleLandingSections().length === 0 && (this.hideDiscover || this.hideHot)) {
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
                      .fontSize(13)
                      .fontColor([this.pal.dim])
                    Text('自定义板块排序与显示')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(this.pal.dim)
                  }
                  .id('search_landing_empty_manage_btn')
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
                  .border(Mat.cardBorder(this.hdsOn, this.pal))
                  .alignItems(VerticalAlign.Center)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    this.openOrderSheet();
                  })
                }
              }
              .width('100%')
              .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 8, bottom: this.searchListBottomPad(24) })
            }
            .layoutWeight(1)
            .align(Alignment.Top)
            .scrollBar(BarState.Off)
          }
        } else {
          if (this.loading && this.videos.length === 0 && this.ups.length === 0 &&
            this.bangumis.length === 0 && this.articles.length === 0) {
            Column() {
              LoadingProgress().width(32).height(32).color(this.pal.accent)
            }
            .width('100%')
            .layoutWeight(1)
            .padding({ top: this.resultTopPad() })
            .justifyContent(FlexAlign.Center)
          } else if (this.activeTab === 'video') {
            if (this.filteredResultVideos().length === 0 && !this.shouldShowFeaturedUps() && !this.shouldShowFeaturedBangumis()) {
              Column() {
                Blank().height(this.resultTopPad())
                if (this.shouldShowSpellCorrectionBanner()) {
                  Column() {
                    this.spellCorrectionHeaderBanner()
                  }
                  .width('100%')
                  .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
                }
                EmptyStateView({
                  symbol: $r('sys.symbol.magnifyingglass'),
                  title: '没有找到相关视频',
                  desc: this.errorMsg !== '' ? this.errorMsg : '换个关键词或调整结果筛选条件试试'
                })
              }
              .width('100%')
              .layoutWeight(1)
            } else {
              List({ space: this.searchListLayout().listSpace }) {
                ListItemGroup({
                  space: this.searchListLayout().listSpace,
                  header: () => { this.featuredSearchHeader(); },
                  footer: () => { this.videoLoadMoreFooter(); }
                }) {
                  LazyForEach(this.videoDataSource, (item: VideoCardItem) => {
                    ListItem() {
                      VideoCardView({
                        item: item,
                        columns: 1,
                        compactList: this.winWidthVp >= 640 && this.winWidthVp < 760,
                        flatContinuous: this.searchListLayout().flatContinuous,
                        flatPadH: this.searchListLayout().flatPadH,
                        flatPadV: this.searchListLayout().flatPadV,
                        entered: true,
                        onOpen: (v: VideoCardItem, gid: string) => {
                          this.openVideo(v, gid);
                        },
                        onOpenUp: (v: VideoCardItem) => {
                          this.openUp(v.ownerMid, v.ownerName, v.ownerFace);
                        },
                        onBlockUp: (v: VideoCardItem) => {
                          this.handleSearchBlockUp(v);
                        },
                        onNotInterested: (v: VideoCardItem, reason: VideoNotInterestedReason) => {
                          this.handleSearchNotInterested(v, reason);
                        }
                      })
                        .reuseId(this.searchListLayout().flatContinuous ? 'search_video_card_wide_flat' : 'search_video_card_wide')
                    }
                  }, (item: VideoCardItem) => item.id)
                }
                .padding({ top: this.filterBarOpen ? 44 : 0 })
              }
              .cachedCount(6)
              .lanes(resolveListColumns(this.winWidthVp), this.searchListLayout().laneGutter)
              .contentStartOffset(this.topInset + 100)
              .layoutWeight(1)
              .width('100%')
              .padding({ left: this.searchListLayout().outerPadH, right: this.searchListLayout().outerPadH })
              .scrollBar(BarState.Off)
              .onReachEnd(() => {
                if (!this.loading && this.searchHasMore && this.videos.length > 0 && !this.isWordFilterActive()) {
                  const loadKw: string = this.searchedKeyword !== '' ? this.searchedKeyword : this.query;
                  void this.doSearch(loadKw, false);
                }
              })
            }
          } else if (this.activeTab === 'bangumi') {
            if (this.bangumis.length === 0) {
              Column() {
                Blank().height(this.resultTopPad())
                EmptyStateView({ symbol: $r('sys.symbol.film'), title: '未找到相关番剧或影视' })
              }
              .width('100%')
              .layoutWeight(1)
            } else {
              List({ space: this.searchListLayout().listSpace }) {
                LazyForEach(this.bangumiDataSource, (b: BangumiCardItem) => {
                  ListItem() {
                    this.bangumiCardItemView(b, false)
                  }
                }, (b: BangumiCardItem) => String(b.seasonId))
              }
              .cachedCount(6)
              .lanes(resolveListColumns(this.winWidthVp), this.searchListLayout().laneGutter)
              .contentStartOffset(this.resultTopPad())
              .contentEndOffset(this.searchListBottomPad())
              .layoutWeight(1)
              .width('100%')
              .padding({ left: this.searchListLayout().outerPadH, right: this.searchListLayout().outerPadH })
              .scrollBar(BarState.Off)
            }
          } else if (this.activeTab === 'live') {
            if (this.lives.length === 0) {
              Column() {
                Blank().height(this.resultTopPad())
                EmptyStateView({ symbol: $r('sys.symbol.play_video'), title: '暂无相关开播直播间' })
              }
              .width('100%')
              .layoutWeight(1)
            } else {
              List({ space: this.searchListLayout().listSpace }) {
                LazyForEach(this.liveDataSource, (lv: VideoCardItem) => {
                  ListItem() {
                    VideoCardView({
                      item: lv,
                      columns: 1,
                      compactList: this.winWidthVp >= 640 && this.winWidthVp < 760,
                      flatContinuous: this.searchListLayout().flatContinuous,
                      flatPadH: this.searchListLayout().flatPadH,
                      flatPadV: this.searchListLayout().flatPadV,
                      entered: true,
                      onOpen: (v: VideoCardItem, gid: string) => {
                        this.openVideo(v, gid);
                      },
                      onBlockUp: (v: VideoCardItem) => {
                        this.handleSearchBlockUp(v);
                      },
                      onNotInterested: (v: VideoCardItem, reason: VideoNotInterestedReason) => {
                        this.handleSearchNotInterested(v, reason);
                      }
                    })
                      .reuseId(this.searchListLayout().flatContinuous ? 'search_live_card_wide_flat' : 'search_live_card_wide')
                  }
                }, (lv: VideoCardItem) => lv.id)
              }
              .cachedCount(6)
              .lanes(resolveListColumns(this.winWidthVp), this.searchListLayout().laneGutter)
              .contentStartOffset(this.resultTopPad())
              .contentEndOffset(this.searchListBottomPad())
              .layoutWeight(1)
              .width('100%')
              .padding({ left: this.searchListLayout().outerPadH, right: this.searchListLayout().outerPadH })
              .scrollBar(BarState.Off)
            }
          } else if (this.activeTab === 'article') {
            if ((this.loading || this.articleLoading) && this.articles.length === 0) {
              Column() {
                LoadingProgress().width(32).height(32).color(this.pal.accent)
              }
              .width('100%')
              .layoutWeight(1)
              .padding({ top: this.resultTopPad() })
              .justifyContent(FlexAlign.Center)
            } else if (this.articles.length === 0) {
              Column() {
                Blank().height(this.resultTopPad())
                EmptyStateView({
                  symbol: $r('sys.symbol.doc_plaintext'),
                  title: this.articleErrorMsg !== '' ? '专栏加载失败' : '没有找到相关专栏',
                  desc: this.articleErrorMsg !== '' ? this.articleErrorMsg : '换个关键词或切换分区筛选试试',
                  actionLabel: this.articleErrorMsg !== '' ? '重新加载' : '',
                  onAction: () => {
                    void this.loadArticles(true);
                  }
                })
              }
              .width('100%')
              .layoutWeight(1)
            } else {
              List({ space: this.searchListLayout().listSpace }) {
                ListItemGroup({
                  space: this.searchListLayout().listSpace,
                  footer: () => { this.articleLoadMoreFooter(); }
                }) {
                  LazyForEach(this.articleDataSource, (art: SearchArticleItem) => {
                    ListItem() {
                      SearchArticleCard({
                        item: art,
                        flatContinuous: this.searchListLayout().flatContinuous,
                        flatPadH: this.searchListLayout().flatPadH,
                        onOpen: (target: SearchArticleItem) => {
                          this.openArticle(target);
                        }
                      })
                    }
                  }, (art: SearchArticleItem) => (art.isOpus === true ? 'op_' : 'cv_') + art.id)
                }
              }
              .id('search_article_list')
              .cachedCount(6)
              .lanes(resolveListColumns(this.winWidthVp), this.searchListLayout().laneGutter)
              .contentStartOffset(this.resultTopPad())
              .layoutWeight(1)
              .width('100%')
              .padding({ left: this.searchListLayout().outerPadH, right: this.searchListLayout().outerPadH })
              .scrollBar(BarState.Off)
              .onReachEnd(() => {
                if (!this.articleLoading && !this.articleLoadingMore && this.articleHasMore && this.articles.length > 0) {
                  void this.loadArticles(false);
                }
              })
            }
          } else {
            if (this.ups.length === 0) {
              Column() {
                Blank().height(this.resultTopPad())
                EmptyStateView({
                  symbol: $r('sys.symbol.person'),
                  title: '没有找到相关 UP 主',
                  desc: '试试完整昵称'
                })
              }
              .width('100%')
              .layoutWeight(1)
            } else {
              List({ space: this.searchListLayout().listSpace }) {
                LazyForEach(this.upDataSource, (up: SearchUpItem) => {
                  ListItem() {
                    Row({ space: 12 }) {
                      VerifiedAvatarView({
                        srcUrl: up.face,
                        avatarSize: 48,
                        officialVerify: up.officialVerify ?? -1
                      })
                      Column({ space: 4 }) {
                        Text(this.upRemarkRev >= 0 ? PrefsStore.formatUpName(up.mid, up.uname) : up.uname)
                          .fontSize(Tokens.fsSub)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.pal.fg)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width('100%')
                        Text('粉丝 ' + Format.count(up.fans) + ' · 投稿 ' + up.videos)
                          .fontSize(Tokens.fsCaption)
                          .fontColor(this.pal.dim2)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width('100%')
                        if (up.sign !== '') {
                          Text(up.sign)
                            .fontSize(Tokens.fsCaption)
                            .fontColor(this.pal.dim)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .width('100%')
                        }
                      }
                      .layoutWeight(1)
                      .constraintSize({ minWidth: 0 })
                      .alignItems(HorizontalAlign.Start)

                      if (this.canWhisperUp(up.mid)) {
                        Row({ space: 4 }) {
                          SymbolGlyph($r('sys.symbol.message'))
                            .fontSize(12)
                            .fontColor([this.pal.accent])
                            .flexShrink(0)
                          Text('私信')
                            .fontSize(Tokens.fsCaption)
                            .maxFontScale(1.15)
                            .maxLines(1)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.pal.accent)
                        }
                        .id('search_up_whisper_btn_' + String(up.mid))
                        .accessibilityText('发私信')
                        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.pal.accentSoft)
                        .alignItems(VerticalAlign.Center)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                        .onClick(() => {
                          this.openWhisperToUp(up.mid, up.uname, up.face);
                        })
                      } else {
                        SymbolGlyph($r('sys.symbol.chevron_right'))
                          .fontSize(16)
                          .fontColor([this.pal.dim2])
                      }
                    }
                    .width('100%')
                    .padding(this.searchListLayout().flatContinuous
                      ? { left: this.searchListLayout().flatPadH, right: this.searchListLayout().flatPadH, top: 12, bottom: 12 }
                      : 14)
                    .borderRadius(this.searchListLayout().flatContinuous ? 0 : Tokens.rCard)
                    .backgroundColor(this.searchListLayout().flatContinuous
                      ? (!this.themeDark ? this.pal.surface : Color.Transparent)
                      : Mat.cardBg(this.hdsOn, this.pal))
                    .border(this.searchListLayout().flatContinuous
                      ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
                      : Mat.cardBorder(this.hdsOn, this.pal))
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                    .onClick(() => {
                      Haptics.tap();
                      this.openUp(up.mid, up.uname, up.face);
                    })
                  }
                }, (up: SearchUpItem) => String(up.mid))
              }
              .cachedCount(6)
              .lanes(resolveListColumns(this.winWidthVp), this.searchListLayout().laneGutter)
              .contentStartOffset(this.resultTopPad())
              .contentEndOffset(this.searchListBottomPad())
              .layoutWeight(1)
              .width('100%')
              .padding({ left: this.searchListLayout().outerPadH, right: this.searchListLayout().outerPadH })
              .scrollBar(BarState.Off)
            }
          }
        }
          }
          .width(this.heroActive ? this.heroWinW : '100%')
          .height(this.heroActive ? this.heroWinH : '100%')
          .scale(this.heroActive
            ? { x: this.heroContentScale, y: this.heroContentScale, centerX: '50%', centerY: '18%' }
            : { x: 1, y: 1 })
          .opacity(this.heroActive ? this.heroContentOpacity : 1)
          .renderGroup(this.heroActive)
          .backgroundColor(this.themeBg)

          if (this.heroActive) {
            // 搜索圆钮图标无缝接力层（弹出初期随气泡淡出，归位末期浮现后融回原生液态玻璃圆钮）
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(21)
                .fontColor([Mat.floatingIcon(this.hdsOn, false, this.themeDark, this.materialQuality, this.glassStrength)])
            }
            .width('100%')
            .height('100%')
            .opacity(this.heroOrbIconOpacity)
            .hitTestBehavior(HitTestMode.None)

            // 展开/收起期的微光轮廓环，增强从底栏圆钮弹出扩充的层次质感
            Row()
              .width('100%')
              .height('100%')
              .borderRadius(this.heroRadius)
              .border({
                width: 1,
                color: this.themeDark ? '#47FFFFFF' : '#D9FFFFFF'
              })
              .opacity(this.heroRimOpacity)
              .hitTestBehavior(HitTestMode.None)
          }
        }
        .width(this.heroActive ? this.heroBoxW : '100%')
        .height(this.heroActive ? this.heroBoxH : '100%')
        .borderRadius(this.heroActive ? this.heroRadius : 0)
        .backgroundColor(this.themeBg)
        .clip(this.heroActive)
        .opacity(this.heroShellOpacity)
        .translate({ x: this.heroTx, y: this.heroTy })

        // 独立 0x0 半模态锚点（避免挂载在 Hero 变换层上导致转场缩放偏移，且强制 SheetType.BOTTOM）
        Row()
          .width(0)
          .height(0)
          .hitTestBehavior(HitTestMode.None)
          .bindSheet(
            $$this.historyActionSheetOpen,
            this.historyActionSheetBuilder(),
            this.historyActionSheetOptions()
          )

        Row()
          .width(0)
          .height(0)
          .hitTestBehavior(HitTestMode.None)
          .bindSheet(
            $$this.orderSheetOpen,
            this.orderSheetBuilder(),
            this.orderSheetOptions()
          )

        Row()
          .width(0)
          .height(0)
          .hitTestBehavior(HitTestMode.None)
          .bindSheet(
            $$this.hotRankingSheetOpen,
            this.hotRankingSheetBuilder(),
            this.hotRankingSheetOptions()
          )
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
          if (this.pendingBackPop) {
            const fullWinH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
            if ((fullWinH - h) <= 36) {
              this.pendingBackPop = false;
              this.clearBackPopTimer();
              this.stack.pop();
            }
          }
        }
      })
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: this.searchTitleH() },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Color.Transparent)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
      const sz: number = this.stack.size();
      this.ownStackIndex = sz > 0 ? sz - 1 : -1;
      const destId: string = ctx.navDestinationId !== undefined ? ctx.navDestinationId : '';
      if (destId !== '') {
        this.navDestId = destId;
        this.registerHeroHandlers(destId);
      }
    })
    .onWillDisappear(() => {
      KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
      KeyboardShortcuts.unregisterSearchFocusHandler(this.shortcutId);
      this.pendingBackPop = false;
      this.tabPopupOpen = false;
      this.historyActionSheetOpen = false;
      this.orderSheetOpen = false;
      this.hotRankingSheetOpen = false;
      this.historyEditMode = false;
      this.clearBackPopTimer();
    })
    .onHidden(() => {
      KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
      KeyboardShortcuts.unregisterSearchFocusHandler(this.shortcutId);
      this.tabPopupOpen = false;
      this.historyActionSheetOpen = false;
      this.orderSheetOpen = false;
      this.hotRankingSheetOpen = false;
      this.historyEditMode = false;
    })
    .onShown(() => {
      this.pageShown = true;
      this.landingOrder = normalizeSearchLandingOrder(PrefsStore.settings().searchLandingOrder);
      if (!this.historyActionSheetOpen) {
        const latestHistory: string[] = PrefsStore.loadSearchHistory();
        this.history = latestHistory;
        this.historyEditMode = resolveHistoryEditModeAfterMutation(latestHistory, this.historyEditMode);
      }
      KeyboardShortcuts.registerBackHandler(this.shortcutId, (): boolean => {
        this.handleBackTap();
        return true;
      });
      KeyboardShortcuts.registerSearchFocusHandler(this.shortcutId, (): boolean => {
        if (this.orderSheetOpen) {
          this.orderSheetOpen = false;
        }
        if (this.hotRankingSheetOpen) {
          this.hotRankingSheetOpen = false;
        }
        try {
          this.getUIContext().getFocusController().requestFocus('balabala_search_input');
        } catch (_e) {
        }
        return true;
      });
      this.pendingBackPop = false;
      this.clearBackPopTimer();
      if (this.heroActive && !this.heroPushRunning && this.heroPushStarted) {
        this.settleHeroImmediate();
      }
      if (this.initialKeyword === '' && !this.searched && this.query === '' &&
        !this.historyEditMode && !this.historyActionSheetOpen && !this.orderSheetOpen && !this.hotRankingSheetOpen) {
        if (this.heroActive || this.heroPushRunning) {
          this.focusAfterHero = true;
        } else {
          this.scheduleInputFocus(this.heroPushStarted);
        }
      }
    })
    .onBackPressed(() => {
      if (this.tryConsumeInPageBack()) {
        return true;
      }
      if (this.pendingBackPop) {
        return true;
      }
      return false;
    })
  }
}
