import { resolveListColumns, resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { BiliLinkNavigator } from '../../common/BiliLinkNavigator';
import { ChargeContentLabel, ChargeCoverBadge, ChargeInlineBadge } from '../../common/ChargeContentLabel';
import { ClipboardLinkDetector } from '../../common/ClipboardLinkDetector';
import {
  EmptyStateView,
  FloatingBarSpec,
  FloatingTitlePill,
  GlassSymbolButton,
  TOP_BAR_MASK_DEFAULT,
  TopBarMaskStyle,
  TopGradientBlurBackdrop
} from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import { GLASS_STRENGTH_DEFAULT, GLASS_TOP_BAR_ON_DEFAULT, Mat, resolveRegionGlassActive } from '../../common/Mat';
import {
  createUpSpaceAvatarLongPressGuard,
  isUpSpaceLiveActive,
  markUpSpaceAvatarLongPressCancel,
  markUpSpaceAvatarLongPressStart,
  markUpSpaceAvatarTouchFinish,
  resolveUpSpaceAvatarAccessibilityText,
  resolveUpSpaceAvatarLongPressAction,
  resolveUpSpaceAvatarTapAction,
  resolveUpSpaceAvatarUrl,
  UP_SPACE_AVATAR_LONG_PRESS_MS,
  UP_SPACE_AVATAR_RADIUS_VP,
  UP_SPACE_AVATAR_SIZE_VP,
  UpSpaceAvatarAction,
  UpSpaceAvatarLongPressGuard
} from './UpSpaceAvatarRules';
import {
  evaluateUpSpaceDockTransition,
  listInactiveUpSpaceTabIds,
  resolveUpSpaceEffectiveProfileH,
  resolveUpSpaceMainTabBarH,
  resolveUpSpaceTabContentStartOffset,
  shouldResetUpSpaceTabOnSwitch,
  UpSpaceDockTransition
} from './UpSpaceScrollRules';
import {
  findUpSpacePlayingVideoIndex,
  isMatchingUpSpacePlayingVideo,
  resolveUpSpaceVideoLeadingCount,
  UpSpacePlayingTarget
} from './UpSpacePlayingLocateRules';
import {
  UpSpaceColPrefetchOutcome,
  UpSpaceCursorLocateOutcome,
  UpSpaceCursorNextOutcome,
  UpSpaceCursorPrevOutcome,
  UpSpacePlayingLocateController
} from './UpSpacePlayingLocateController';
import { UpSpaceCursorLoadPrevBar, UpSpaceLocatePlayingPill } from './UpSpacePlayingLocateViews';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { OfficialVerifyBadge, OfficialVerifyInlineRow, VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { LISTEN_UP_SOURCE_SORT_PUBDATE } from '../listen/ListenUpSourceRules';
import { RichEmoteText, shouldBlockSelectableTextMouseScroll } from '../../common/RichEmoteText';
import {
  allocateAppMouseTextSelectionOwnerId,
  markAppMouseTextSelectionPress
} from '../../core/comment/CommentCopyPolicy';
import { SafeArea } from '../../common/SafeArea';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { openWhisperChatWithGuard } from '../../common/WhisperEntryHelper';
import { canShowWhisperEntry } from '../../common/WhisperEntryRules';
import { formatUpSpaceIpLabel, shouldRefreshUpSpaceInfoOnShown } from '../../common/UpSpaceIpRules';
import {
  ArticleDetailRouteParam,
  CommentJumpLink,
  DynamicDetailRouteParam,
  DynamicFeedItem,
  DynamicQaJumpInfo,
  PlayerRouteParam,
  RelationsRouteParam,
  UpSpaceRouteParam,
  VideoCardItem
} from '../../common/Types';
import {
  AccountBlacklistActionResult,
  BiliUserApi,
  DynamicFeedPage,
  RelationActionResult,
  SeasonSubscribeResult,
  UpArticleItem,
  UpArticlesPage,
  UpCollectionItem,
  UpCollectionsPage,
  UpCollectionVideosPage,
  UpSpaceInfo,
  UpVideosPage,
  UserRelationStatusResult
} from '../../core/api/BiliUserApi';
import {
  AccountBlacklistChangeEvent,
  decodeBlacklistChange,
  sharedAccountBlacklistCache
} from '../../core/api/AccountBlacklistHelper';
import { BlockUserCoordinator } from '../../core/filter/BlockUserCoordinator';
import { computeDynamicFilterSignature } from '../../core/filter/HomeFilterEngine';
import { makeSettingsAnchorParam } from '../settings/SettingsRegistry';
import { BiliVideoApi, VideoRelationState } from '../../core/api/BiliVideoApi';
import {
  SeasonFavChangeEvent,
  canSubscribeUpCollection,
  decodeSeasonFavChange,
  encodeSeasonFavChange,
  formatSeasonSubscribeLabel,
  sharedSeasonSubscribeCache
} from '../../core/api/SeasonSubscribeHelper';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { WatchProgressSync } from '../../core/storage/WatchProgressSync';
import { VideoCardView } from '../home/VideoCardView';
import {
  PLAYER_INFO_BOX_CARD,
  VideoListBoxLayout,
  resolvePlayerPanelUsesSurfaceBg,
  resolveVideoListBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';
import { DynamicUpowerQaCard } from '../dynamic/DynamicQaCard';
import { DynamicReserveCard } from '../dynamic/DynamicReserveCard';
import { DynamicStatStore } from '../dynamic/DynamicStatStore';

const UP_MAIN_TABS: SegmentOption[] = [
  { id: 'video', label: '视频' },
  { id: 'dynamic', label: '动态' },
  { id: 'article', label: '专栏' },
  { id: 'collection', label: '合集·系列' }
];

const UP_SORT_TABS: SegmentOption[] = [
  { id: 'pubdate', label: '最新' },
  { id: 'click', label: '最多播放' },
  { id: 'stow', label: '最多收藏' }
];

const UP_ARTICLE_SORT_TABS: SegmentOption[] = [
  { id: 'publish_time', label: '最新' },
  { id: 'view', label: '最多阅读' },
  { id: 'fav', label: '最多收藏' }
];

const UP_COLLECTION_ORDER_TABS: SegmentOption[] = [
  { id: 'default', label: '默认' },
  { id: 'reverse', label: '倒序' }
];

const UP_SERIES_ORDER_TABS: SegmentOption[] = [
  { id: 'default', label: '最新' },
  { id: 'reverse', label: '最早' }
];

/**
 * UP 主空间页：资料头、右上角悬浮搜索、支持左右滑动切换的「视频 / 动态 / 专栏 / 合集」分类与合集快捷筛选。
 */
interface UpVideoRowEntry {
  key: string;
  startIndex: number;
  cols: number;
  items: VideoCardItem[];
}

interface UpCollectionRowEntry {
  key: string;
  cols: number;
  items: UpCollectionItem[];
}

@Component
export struct UpSpacePage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: UpSpaceRouteParam = { mid: 0, name: '', face: '' };
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP) titleBtnRightReserveVp: number = 0;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') @Watch('syncAllUpDataSources') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_TOP_BAR_ON) glassTopBarOn: boolean = GLASS_TOP_BAR_ON_DEFAULT;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('upSpaceImmersive') @Watch('onSpaceImmersiveToggle') upSpaceImmersive: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;
  @StorageLink(StorageKeys.DYN_STAT_REV) dynStatRev: number = 0;
  @StorageLink('seasonFavTick') @Watch('onSeasonFavTick') seasonFavTick: number = 0;
  @StorageLink('accountBlacklistTick') @Watch('onAccountBlacklistTick') accountBlacklistTick: number = 0;
  @StorageLink('filterRev') @Watch('onFilterRev') filterRev: number = 0;
  @StorageLink('audioActive') audioActive: boolean = false;
  @StorageLink('audioPlayerSheetOpen') audioPlayerSheetOpen: boolean = false;
  @StorageLink('audioMiniRightMode') audioMiniRightMode: boolean = false;
  @StorageLink(StorageKeys.LISTEN_UP_SOURCES_REV) @Watch('syncListenSourceState') listenUpSourcesRev: number = 0;
  @StorageLink('inAppPipRev') @Watch('onLivePlayingSourceChange') inAppPipRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private effectiveUpBoxStyle(): string {
    return this.isSpaceImmersiveActive() ? PLAYER_INFO_BOX_CARD : this.playerInfoBoxStyle;
  }

  private upVideoListBox(): VideoListBoxLayout {
    return resolveVideoListBoxLayout(
      this.effectiveUpBoxStyle(),
      resolveListColumns(this.winWidthVp),
      resolvePagePad(this.winWidthVp)
    );
  }

  private upSingleListBox(): VideoListBoxLayout {
    return resolveVideoListBoxLayout(
      this.effectiveUpBoxStyle(),
      1,
      resolvePagePad(this.winWidthVp)
    );
  }

  private upPageRootBg(): string {
    if (!this.isSpaceImmersiveActive() && resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark)) {
      return Tokens.surface;
    }
    return Tokens.bg;
  }

  @State private info: UpSpaceInfo | null = null;
  @State private mainTab: string = 'video';
  @State private tabDragProgress: number = -1;
  @State private outerViewportH: number = 0;
  @State private profileCardH: number = 0;
  @State private mainTabBarH: number = 47;
  @State private mainTabsDocked: boolean = false;
  @State private topBarScrolled: boolean = false;
  @State private profileScrollOpacity: number = 1;

  // 顶部搜索状态（移至右上角悬浮区）
  @State private searchActive: boolean = false;
  @State private searchDraft: string = '';
  @State @Watch('syncAllUpDataSources') private searchKeyword: string = '';

  // 视频页状态 + 快捷合集筛选状态
  @State @Watch('syncUpVideoRows') private videos: VideoCardItem[] = [];
  @State private videosHasMore: boolean = false;
  @State private videosLoadingMore: boolean = false;
  @State private videosHasPrev: boolean = false;
  @State private videosLoadingPrev: boolean = false;
  @State private videosTotalCount: number = 0;
  @State private playingTargetBvid: string = '';
  @State private playingLocating: boolean = false;
  @State private locatePillVisible: boolean = false;
  @State private sortBy: string = 'pubdate';
  @State private loading: boolean = true;
  @State @Watch('syncUpFilterVideoRows') private videoCollectionFilter: UpCollectionItem | null = null;
  @State private videoFilterOrder: string = 'default';
  @State @Watch('syncUpFilterVideoRows') private videoFilterItems: VideoCardItem[] = [];
  @State private videoFilterLoading: boolean = false;
  @State private videoFilterLoadingMore: boolean = false;
  @State private videoFilterHasMore: boolean = false;
  @State private videoFilterTotal: number = 0;
  @State private videoFilterSubscribed: boolean = false;
  @State private videoFilterSubPending: boolean = false;

  // 动态页状态
  @State @Watch('syncUpDynDs') private dynamics: DynamicFeedItem[] = [];
  @State private dynLoading: boolean = false;
  @State private dynLoadingMore: boolean = false;
  @State private dynHasMore: boolean = false;
  @State private dynFilteredAll: boolean = false;

  // 专栏页状态
  @State @Watch('syncUpArticleDs') private articles: UpArticleItem[] = [];
  @State private articlesLoading: boolean = false;
  @State private articlesLoadingMore: boolean = false;
  @State private articlesHasMore: boolean = false;
  @State private articlesTotalCount: number = 0;
  @State private articleSortBy: string = 'publish_time';
  @State private articleSource: string = 'web';

  // 合集与系列页状态
  @State @Watch('syncUpColRows') private collections: UpCollectionItem[] = [];
  @State private collectionsLoading: boolean = false;
  @State private collectionsLoadingMore: boolean = false;
  @State private collectionsHasMore: boolean = false;
  @State private collectionsTotalCount: number = 0;
  @State @Watch('syncUpColRows') private collectionKindFilter: string = 'all'; // 'all' | 'season' | 'series'
  @State @Watch('syncUpColDetailRows') private activeCollection: UpCollectionItem | null = null;
  @State private colDetailOrder: string = 'default';
  @State @Watch('syncUpColDetailRows') private colDetailVideos: VideoCardItem[] = [];
  @State private colDetailLoading: boolean = false;
  @State private colDetailLoadingMore: boolean = false;
  @State private colDetailHasMore: boolean = false;
  @State private colDetailTotal: number = 0;
  @State private colDetailSubscribed: boolean = false;
  @State private colDetailSubPending: boolean = false;
  private pendingPreferLiveReplay: boolean = false;
  private pageDisposed: boolean = false;
  private infoLoadedOnce: boolean = false;
  private infoLoadedAuthTag: string = '';
  private ipRetryCount: number = 0;
  private infoRefreshing: boolean = false;
  private videoFilterSubSyncSeq: number = 0;
  private colDetailSubSyncSeq: number = 0;

  // 关系与本地管理状态
  @State private followed: boolean = false;
  @State private blocked: boolean = false;
  @State private accountBlocked: boolean = false;
  @State private blockSheetOpen: boolean = false;
  @State private whitelisted: boolean = false;
  @State private inListenSources: boolean = false;
  @State private localRemark: string = '';
  @State private remarkSheetOpen: boolean = false;
  @State private remarkDraft: string = '';
  @State private replaceNameOn: boolean = false;

  private pageNum: number = 1;
  private lastRawVideoAid: number = 0;
  private videoReqSeq: number = 0;
  private readonly playingCtrl: UpSpacePlayingLocateController = new UpSpacePlayingLocateController();
  private videosSearchStale: boolean = false;
  private videoFilterPageNum: number = 1;
  private videoFilterReqSeq: number = 0;

  private dynOffset: string = '';
  private dynLoadedOnce: boolean = false;
  private lastDynFilterSig: string = computeDynamicFilterSignature(PrefsStore.settings());
  private lastDynLinkTapAt: number = 0;

  private articlePageNum: number = 1;
  private articleOpusOffset: string = '';
  private articleReqSeq: number = 0;
  private dynReqSeq: number = 0;
  private articlesLoadedOnce: boolean = false;

  private collectionsPageNum: number = 1;
  private collectionsReqSeq: number = 0;
  private collectionsLoadedOnce: boolean = false;
  private readonly upVideoRowsDs: ArrayDataSource<UpVideoRowEntry> = new ArrayDataSource<UpVideoRowEntry>();
  private readonly upFilterVideoRowsDs: ArrayDataSource<UpVideoRowEntry> = new ArrayDataSource<UpVideoRowEntry>();
  private readonly upColDetailRowsDs: ArrayDataSource<UpVideoRowEntry> = new ArrayDataSource<UpVideoRowEntry>();
  private readonly upDynDs: ArrayDataSource<DynamicFeedItem> = new ArrayDataSource<DynamicFeedItem>();
  private readonly upArticleDs: ArrayDataSource<UpArticleItem> = new ArrayDataSource<UpArticleItem>();
  private readonly upColRowsDs: ArrayDataSource<UpCollectionRowEntry> = new ArrayDataSource<UpCollectionRowEntry>();

  private buildVideoRowEntries(list: VideoCardItem[], prefix: string): UpVideoRowEntry[] {
    const cols: number = Math.max(1, this.videoCols());
    const rows: UpVideoRowEntry[] = [];
    for (let i = 0; i < list.length; i += cols) {
      const slice: VideoCardItem[] = list.slice(i, i + cols);
      let idPart: string = '';
      for (let j = 0; j < slice.length; j++) {
        if (j > 0) {
          idPart += '|';
        }
        idPart += slice[j].bvid + '_' + slice[j].id;
      }
      rows.push({
        key: prefix + '_' + cols + '_' + i + '_' + idPart,
        startIndex: i,
        cols: cols,
        items: slice
      });
    }
    return rows;
  }

  private syncUpVideoRows(): void {
    const rows: UpVideoRowEntry[] = this.buildVideoRowEntries(this.resolveVideoList('all'), this.resolveVideoKeyPrefix('all'));
    this.upVideoRowsDs.sync(rows, (r: UpVideoRowEntry) => r.key);
  }

  private syncUpFilterVideoRows(): void {
    const rows: UpVideoRowEntry[] = this.buildVideoRowEntries(this.resolveVideoList('filter'), this.resolveVideoKeyPrefix('filter'));
    this.upFilterVideoRowsDs.sync(rows, (r: UpVideoRowEntry) => r.key);
  }

  private syncUpColDetailRows(): void {
    const rows: UpVideoRowEntry[] = this.buildVideoRowEntries(this.resolveVideoList('colDetail'), this.resolveVideoKeyPrefix('colDetail'));
    this.upColDetailRowsDs.sync(rows, (r: UpVideoRowEntry) => r.key);
  }

  private syncUpDynDs(): void {
    this.upDynDs.sync(this.filteredDynamics(), (d: DynamicFeedItem) => d.id);
  }

  private syncUpArticleDs(): void {
    this.upArticleDs.sync(this.filteredArticles(), (a: UpArticleItem) => (a.isOpus ? 'op_' : 'cv_') + a.id);
  }

  private syncUpColRows(): void {
    const cols: number = Math.max(1, this.collectionCols());
    const list: UpCollectionItem[] = this.filteredCollections();
    const rows: UpCollectionRowEntry[] = [];
    for (let i = 0; i < list.length; i += cols) {
      const slice: UpCollectionItem[] = list.slice(i, i + cols);
      let idPart: string = '';
      for (let j = 0; j < slice.length; j++) {
        if (j > 0) {
          idPart += '|';
        }
        idPart += slice[j].kind + '_' + slice[j].id;
      }
      rows.push({
        key: 'colr_' + cols + '_' + i + '_' + idPart,
        cols: cols,
        items: slice
      });
    }
    this.upColRowsDs.sync(rows, (r: UpCollectionRowEntry) => r.key);
  }

  private syncAllUpDataSources(): void {
    this.syncUpVideoRows();
    this.syncUpFilterVideoRows();
    this.syncUpColDetailRows();
    this.syncUpDynDs();
    this.syncUpArticleDs();
    this.syncUpColRows();
  }
  private colDetailPageNum: number = 1;
  private colDetailReqSeq: number = 0;

  private tabSwiperInitIdx: number = 0;
  private tabSwiperCtrl: SwiperController = new SwiperController();
  private lastTabDragProg: number = -1;
  private gestureSwipeActive: boolean = false;
  private programmaticTargetIdx: number = -1;

  private outerScroller: Scroller = new Scroller();
  private videoScroller: Scroller = new Scroller();
  private dynScroller: Scroller = new Scroller();
  private articleScroller: Scroller = new Scroller();
  private collectionScroller: Scroller = new Scroller();
  private videoViewH: number = 0;
  private videoContentH: number = 0;
  private dynViewH: number = 0;
  private dynContentH: number = 0;
  private articleViewH: number = 0;
  private articleContentH: number = 0;
  private collectionViewH: number = 0;
  private collectionContentH: number = 0;
  private lastAutoLoadMs: Record<string, number> = {};
  private autoLoadCooldownUntil: Record<string, number> = {};
  private searchInputCtrl: TextInputController = new TextInputController();
  private focusTimer: number = -1;
  private lastOuterY: number = 0;
  private collectionDescSelecting: boolean = false;
  private readonly mouseSelectionOwnerId: number = allocateAppMouseTextSelectionOwnerId();
  private mouseSelectionPressed: boolean = false;
  private readonly signTextCtrl: TextController = new TextController();
  private readonly collectionDescTextCtrl: TextController = new TextController();
  private readonly avatarHeroNodeId: string = HeroTransition.allocId('up_avatar');
  private readonly avatarLongPressGuard: UpSpaceAvatarLongPressGuard = createUpSpaceAvatarLongPressGuard();
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('up_space');

  private pressMouseSelection(): void {
    this.mouseSelectionPressed = true;
    markAppMouseTextSelectionPress(this.mouseSelectionOwnerId, true);
  }

  private releaseMouseSelectionPress(): void {
    if (!this.mouseSelectionPressed) {
      return;
    }
    this.mouseSelectionPressed = false;
    markAppMouseTextSelectionPress(this.mouseSelectionOwnerId, false);
  }

  private handleSelectableMouseTouch(ev: TouchEvent): void {
    if (ev.source !== SourceType.Mouse) {
      return;
    }
    if (ev.type === TouchType.Down) {
      this.pressMouseSelection();
    } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
      this.releaseMouseSelectionPress();
    }
  }

  private handleSelectableMouseEvent(ev: MouseEvent): void {
    if (ev.action === MouseAction.Press) {
      if (ev.button === MouseButton.Left) {
        this.pressMouseSelection();
      }
    } else if (ev.action === MouseAction.Release || ev.action === MouseAction.CANCEL) {
      this.releaseMouseSelectionPress();
    }
  }

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.initPlayingTarget();
    SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg);
    this.blocked = PrefsStore.isBlockedUp(this.param.mid);
    this.syncCachedAccountBlockState();
    this.whitelisted = PrefsStore.isWhitelistedUp(this.param.mid);
    this.inListenSources = PrefsStore.isListenUpSource(this.param.mid);
    this.localRemark = PrefsStore.getUpRemark(this.param.mid);
    this.replaceNameOn = PrefsStore.settings().remarkReplaceName;
    const initColId: number = this.param.initialCollectionId !== undefined ? Math.floor(this.param.initialCollectionId) : 0;
    if (initColId > 0) {
      const kind: string = this.param.initialCollectionKind === 'series' ? 'series' : 'season';
      const title: string = (this.param.initialCollectionTitle !== undefined && this.param.initialCollectionTitle.trim() !== '')
        ? this.param.initialCollectionTitle.trim()
        : (kind === 'series' ? '视频系列' : '投稿合集');
      this.mainTab = 'collection';
      this.tabSwiperInitIdx = 3;
      this.openCollectionDetail({
        id: initColId,
        kind: kind,
        mid: this.param.mid,
        title: title,
        rawName: title,
        cover: '',
        description: '',
        total: 0,
        updateTime: 0,
        isLiveReplay: kind === 'series' && title.indexOf('直播回放') >= 0
      });
    } else if (this.param.preferLiveReplay === true || this.param.initialTab === 'collection') {
      this.mainTab = 'collection';
      this.tabSwiperInitIdx = 3;
      this.pendingPreferLiveReplay = this.param.preferLiveReplay === true;
    } else if (this.param.initialTab === 'dynamic') {
      this.mainTab = 'dynamic';
      this.tabSwiperInitIdx = 1;
      void this.loadDynamics(true);
    } else if (this.param.initialTab === 'article') {
      this.mainTab = 'article';
      this.tabSwiperInitIdx = 2;
      void this.loadArticles(true);
    } else if (this.param.initialTab !== 'video' && PrefsStore.settings().upSpaceDefaultTab === 'dynamics') {
      this.mainTab = 'dynamic';
      this.tabSwiperInitIdx = 1;
      void this.loadDynamics(true);
    }
    void this.loadAll();
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.releaseMouseSelectionPress();
    this.collectionDescSelecting = false;
    this.avatarLongPressGuard.active = false;
    this.avatarLongPressGuard.lastGuardAt = 0;
    this.playingCtrl.dispose();
    this.pageTrans.unbind();
    Motion.endTransitionPriority('up_swiper');
    if (this.focusTimer >= 0) {
      clearTimeout(this.focusTimer);
      this.focusTimer = -1;
    }
  }

  private initPlayingTarget(): void {
    this.playingTargetBvid = this.playingCtrl.initFromRouteAndLive(
      this.param.playingBvid, this.param.playingAid, this.param.mid, this.audioActive
    ).bvid;
  }

  private onLivePlayingSourceChange(): void {
    if (this.pageDisposed) {
      return;
    }
    if (this.playingCtrl.syncFromLive(this.param.mid, this.audioActive)) {
      this.playingTargetBvid = this.playingCtrl.target.bvid;
    }
    this.syncLocatePillVisibility();
  }

  private isCardPlayingHighlight(item: VideoCardItem): boolean {
    if (this.playingTargetBvid === '' && this.playingCtrl.target.aid <= 0) {
      return false;
    }
    return isMatchingUpSpacePlayingVideo(item, this.playingTargetBvid, this.playingCtrl.target.aid);
  }

  private syncLocatePillVisibility(): void {
    const mode: string = this.mainTab === 'collection' ? 'colDetail' : (this.videoCollectionFilter !== null ? 'filter' : 'all');
    const nextVis: boolean = this.playingCtrl.computePillVisible({
      activeTab: this.mainTab,
      hasCollectionFilter: this.videoCollectionFilter !== null,
      hasActiveCollection: this.activeCollection !== null,
      searchKeyword: this.searchKeyword,
      loadedItems: this.resolveVideoList(mode),
      cols: Math.max(1, this.videoCols()),
      leadingCount: this.mainTab === 'collection' ? 1 : resolveUpSpaceVideoLeadingCount(this.collections.length > 0, mode === 'all' && this.videosHasPrev),
      outerDocked: this.mainTabsDocked || this.lastOuterY >= Math.max(1, this.effectiveProfileH() - 6),
      loading: this.mainTab === 'collection' ? this.colDetailLoading : (this.videoCollectionFilter !== null ? this.videoFilterLoading : this.loading)
    });
    if (nextVis !== this.locatePillVisible) {
      this.locatePillVisible = nextVis;
    }
  }

  private scheduleAutoLocatePlaying(tab: string, smooth: boolean, forceManual: boolean): void {
    this.playingCtrl.scheduleLocate(() => { this.executeLocatePlayingInTab(tab, smooth, forceManual); });
  }

  private executeLocatePlayingInTab(tab: string, smooth: boolean, forceManual: boolean): void {
    if (this.pageDisposed || (!forceManual && ((tab === 'video' && this.mainTab !== 'video') ||
      (tab === 'collection' && (this.mainTab !== 'collection' || this.activeCollection === null))))) {
      return;
    }
    const mode: string = tab === 'collection' ? 'colDetail' : (this.videoCollectionFilter !== null ? 'filter' : 'all');
    const hasPrevBanner: boolean = tab === 'video' && mode === 'all' && this.videosHasPrev;
    this.playingCtrl.executeLocate({
      tab: tab,
      smooth: smooth,
      forceManual: forceManual,
      items: this.resolveVideoList(mode),
      cols: Math.max(1, this.videoCols()),
      leadingCount: tab === 'collection' ? 1 : resolveUpSpaceVideoLeadingCount(this.collections.length > 0, hasPrevBanner),
      hasPrevBanner: hasPrevBanner,
      dockY: this.effectiveProfileH(),
      outerScroller: this.outerScroller,
      listScroller: tab === 'collection' ? this.collectionScroller : this.videoScroller,
      onSyncDocked: (y: number) => { this.syncDockedState(y); },
      onAfterLocate: () => { this.syncLocatePillVisibility(); }
    });
  }

  private applyCursorLocateOutcome(outcome: UpSpaceCursorLocateOutcome): void {
    this.videos = outcome.items;
    this.videosTotalCount = outcome.totalCount;
    this.videosHasPrev = outcome.hasPrev;
    this.videosHasMore = outcome.hasMore;
    this.lastRawVideoAid = outcome.lastAid;
    this.videosLoadingMore = false;
    this.videosLoadingPrev = false;
    this.loading = false;
  }

  private async locatePlayingViaCursorManual(fromTap: boolean): Promise<void> {
    if (!this.playingCtrl.hasTarget() || this.playingCtrl.target.aid <= 0 || this.playingLocating) {
      return;
    }
    if (this.sortBy === 'stow') {
      this.sortBy = 'pubdate';
    }
    const reqSeq: number = ++this.videoReqSeq;
    this.playingLocating = true;
    const outcome: UpSpaceCursorLocateOutcome = await this.playingCtrl.fetchCursorLocatedWindow(
      this.param.mid, this.sortBy, this.sortBy === 'pubdate' ? this.playingCtrl.initialPage1Videos : [],
      this.videosTotalCount, () => reqSeq === this.videoReqSeq
    );
    this.playingLocating = false;
    if (this.pageDisposed || reqSeq !== this.videoReqSeq) {
      return;
    }
    if (outcome.ok) {
      this.applyCursorLocateOutcome(outcome);
      this.playingCtrl.userTouchedVideoList = false;
      this.scheduleAutoLocatePlaying('video', false, fromTap);
    } else {
      if (fromTap) {
        Toast.info('当前视频未在该 UP 主公开投稿列表中');
      }
      this.syncLocatePillVisibility();
    }
  }

  private async loadPrevCursorVideos(): Promise<void> {
    if (!this.videosHasPrev || this.videosLoadingPrev || this.loading) {
      return;
    }
    const reqSeq: number = this.videoReqSeq;
    this.videosLoadingPrev = true;
    const res: UpSpaceCursorPrevOutcome = await this.playingCtrl.fetchCursorPrevPage(
      this.param.mid, this.sortBy, this.videos, () => reqSeq === this.videoReqSeq
    );
    this.videosLoadingPrev = false;
    if (this.pageDisposed || reqSeq !== this.videoReqSeq) {
      return;
    }
    if (!res.ok) {
      Toast.err('加载更新投稿失败，请重试');
      return;
    }
    this.videos = res.items;
    this.videosHasPrev = res.hasPrev;
    if (res.addedCount > 0) {
      const leading: number = resolveUpSpaceVideoLeadingCount(this.collections.length > 0, this.videosHasPrev);
      this.playingCtrl.schedulePostPrependScroll(res.addedCount, this.videoCols(), leading, this.videoScroller, () => {
        this.syncLocatePillVisibility();
      });
    } else {
      this.syncLocatePillVisibility();
    }
  }

  private resetBackToLatestVideos(): void {
    if (this.sortBy === 'pubdate' && this.searchKeyword.trim() === '' && this.playingCtrl.initialPage1Videos.length > 0) {
      this.videoReqSeq += 1;
      this.playingCtrl.resetCursorMode();
      this.videosHasPrev = false;
      this.videosLoadingPrev = false;
      this.videos = this.playingCtrl.initialPage1Videos.slice();
      this.lastRawVideoAid = this.videos.length > 0 ? this.videos[this.videos.length - 1].aid : 0;
      this.pageNum = 2;
      this.videosHasMore = this.videosTotalCount <= 0 || this.videos.length < this.videosTotalCount;
      this.resetTabScroller('video');
      this.syncLocatePillVisibility();
      return;
    }
    void this.loadVideos(true);
  }

  private onLocatePlayingPillTap(): void {
    if (this.playingLocating) {
      return;
    }
    if (this.mainTab === 'collection' && this.activeCollection !== null) {
      this.playingCtrl.userTouchedColList = false;
      this.executeLocatePlayingInTab('collection', true, true);
    } else if (this.mainTab === 'video') {
      this.playingCtrl.userTouchedVideoList = false;
      if (this.videoCollectionFilter !== null ||
        findUpSpacePlayingVideoIndex(this.videos, this.playingTargetBvid, this.playingCtrl.target.aid) >= 0) {
        this.executeLocatePlayingInTab('video', true, true);
      } else {
        void this.locatePlayingViaCursorManual(true);
      }
    }
  }

  private tabIndexOf(id: string): number {
    for (let i = 0; i < UP_MAIN_TABS.length; i++) {
      if (UP_MAIN_TABS[i].id === id) {
        return i;
      }
    }
    return 0;
  }

  private tabIdAt(idx: number): string {
    if (idx >= 0 && idx < UP_MAIN_TABS.length) {
      return UP_MAIN_TABS[idx].id;
    }
    return 'video';
  }

  private ensureTabLoaded(id: string): void {
    if (id === 'dynamic') {
      if (!this.dynLoadedOnce && !this.dynLoading) {
        void this.loadDynamics(true);
      }
    } else if (id === 'article') {
      if (!this.articlesLoadedOnce && !this.articlesLoading) {
        void this.loadArticles(true);
      }
    } else if (id === 'collection') {
      if (!this.collectionsLoadedOnce && !this.collectionsLoading) {
        void this.loadCollections(true);
      }
    } else if (id === 'video') {
      if (this.videosSearchStale && this.videoCollectionFilter === null) {
        this.videosSearchStale = false;
        void this.loadVideos(true);
      } else if (!this.playingCtrl.initialVideoLocateDone && !this.loading && this.videoCollectionFilter === null &&
        this.playingCtrl.hasTarget()) {
        if (findUpSpacePlayingVideoIndex(this.videos, this.playingTargetBvid, this.playingCtrl.target.aid) >= 0) {
          this.scheduleAutoLocatePlaying('video', false, false);
        } else if (this.playingCtrl.shouldAttemptCursorLocate(
          this.videos,
          this.videosHasMore,
          this.sortBy,
          this.searchKeyword,
          false
        )) {
          void this.locatePlayingViaCursorManual(false);
        }
      }
    }
    this.syncLocatePillVisibility();
  }

  private selectMainTab(id: string): void {
    const idx: number = this.tabIndexOf(id);
    this.ensureTabLoaded(id);
    this.tabDragProgress = -1;
    this.lastTabDragProg = -1;
    this.gestureSwipeActive = false;
    if (this.mainTab === id) {
      if (id === 'collection' && this.activeCollection !== null) {
        this.activeCollection = null;
        this.playingCtrl.colDetailVisibleStart = -1;
        this.playingCtrl.colDetailVisibleEnd = -1;
        this.syncLocatePillVisibility();
      }
      return;
    }
    this.mainTab = id;
    this.syncLocatePillVisibility();
    if (shouldResetUpSpaceTabOnSwitch(this.isSpaceImmersiveActive(), this.mainTabsDocked)) {
      this.resetTabScroller(id);
    }
    this.programmaticTargetIdx = idx;
    try {
      this.tabSwiperCtrl.changeIndex(idx, true);
    } catch (_e) {
      this.programmaticTargetIdx = -1;
    }
  }

  private commitTabIndex(idx: number, withHaptic: boolean): void {
    const id: string = this.tabIdAt(idx);
    const changed: boolean = this.mainTab !== id;
    if (changed) {
      this.mainTab = id;
      if (shouldResetUpSpaceTabOnSwitch(this.isSpaceImmersiveActive(), this.mainTabsDocked)) {
        this.resetTabScroller(id);
      }
      if (withHaptic) {
        Haptics.tick();
      }
    }
    this.ensureTabLoaded(id);
  }

  private async loadAll(): Promise<void> {
    this.loading = true;
    this.collectionsLoading = true;
    const reqSeq: number = ++this.videoReqSeq;
    const colSeq: number = ++this.collectionsReqSeq;
    const res = await Promise.all([
      BiliUserApi.fetchUpSpaceInfo(this.param.mid),
      BiliUserApi.fetchUpVideosPage(this.param.mid, 1, this.sortBy, this.searchKeyword, 0),
      BiliUserApi.fetchUpCollectionsPage(this.param.mid, 1, 20),
      this.canManageAccountBlock()
        ? BiliUserApi.fetchUserRelationStatus(this.param.mid)
        : Promise.resolve({
          ok: false, mid: this.param.mid, attribute: 0, isFollowed: false, isMutual: false, isBlacklisted: false
        } as UserRelationStatusResult)
    ]);
    await Motion.awaitTransitionSettle(500);
    if (this.pageDisposed) {
      return;
    }
    this.info = res[0];
    this.infoLoadedOnce = true;
    this.infoLoadedAuthTag = BiliHttp.authIdentityTag();
    this.ipRetryCount = 0;
    if (res[0] !== null) {
      this.followed = res[0].isFollowed;
    }
    const relStatus: UserRelationStatusResult = res[3];
    if (relStatus.ok) {
      this.accountBlocked = relStatus.isBlacklisted;
      if (relStatus.isBlacklisted) {
        this.followed = false;
      } else if (relStatus.isFollowed) {
        this.followed = true;
      }
    } else {
      this.syncCachedAccountBlockState();
    }
    if (colSeq === this.collectionsReqSeq) {
      const cPage: UpCollectionsPage = res[2];
      this.collections = cPage.items;
      this.collectionsTotalCount = cPage.totalCount;
      this.collectionsHasMore = cPage.ok && cPage.hasMore;
      this.collectionsPageNum = 2;
      this.collectionsLoadedOnce = cPage.ok;
      this.collectionsLoading = false;
      this.collectionsLoadingMore = false;
      this.reconcileInitialCollectionAfterLoad(cPage.items);
    }
    if (reqSeq !== this.videoReqSeq) {
      return;
    }
    const vPage: UpVideosPage = res[1];
    if (this.sortBy === 'pubdate' && this.searchKeyword.trim() === '' && vPage.ok) {
      this.playingCtrl.cachePage1(vPage.items);
    }
    if (this.mainTab === 'video' && this.videoCollectionFilter === null &&
      this.playingCtrl.shouldAttemptCursorLocate(
        vPage.items,
        vPage.ok && vPage.hasMore,
        this.sortBy,
        this.searchKeyword,
        false
      )) {
      const outcome: UpSpaceCursorLocateOutcome = await this.playingCtrl.fetchCursorLocatedWindow(
        this.param.mid,
        this.sortBy,
        vPage.items,
        vPage.totalCount,
        () => reqSeq === this.videoReqSeq
      );
      if (this.pageDisposed || reqSeq !== this.videoReqSeq) {
        return;
      }
      if (outcome.ok) {
        this.applyCursorLocateOutcome(outcome);
        this.scheduleAutoLocatePlaying('video', false, false);
        return;
      }
    }
    this.videos = vPage.items;
    this.videosTotalCount = vPage.totalCount;
    this.lastRawVideoAid = vPage.lastAid;
    this.playingCtrl.resetCursorMode();
    this.videosHasPrev = false;
    this.videosLoadingPrev = false;
    this.videosHasMore = vPage.ok && vPage.hasMore && (vPage.totalCount <= 0 || vPage.items.length < vPage.totalCount);
    this.videosLoadingMore = false;
    this.pageNum = 2;
    this.loading = false;
    if (this.mainTab === 'video' && this.videoCollectionFilter === null &&
      findUpSpacePlayingVideoIndex(vPage.items, this.playingTargetBvid, this.playingCtrl.target.aid) >= 0) {
      this.scheduleAutoLocatePlaying('video', false, false);
    } else {
      this.syncLocatePillVisibility();
    }
  }

  private refreshInfoIfNeededOnShown(): void {
    if (this.pageDisposed || this.loading || this.infoRefreshing || this.param.mid <= 0) {
      return;
    }
    const curAuthTag: string = BiliHttp.authIdentityTag();
    const curIp: string | undefined = this.info !== null ? this.info.ipLocation : undefined;
    const authChanged: boolean = this.infoLoadedAuthTag !== '' && curAuthTag !== this.infoLoadedAuthTag;
    if (!shouldRefreshUpSpaceInfoOnShown(
      this.infoLoadedOnce,
      curIp,
      BiliHttp.hasLoginCookie(),
      this.infoLoadedAuthTag,
      curAuthTag,
      this.ipRetryCount
    )) {
      return;
    }
    if (authChanged) {
      this.ipRetryCount = 0;
    } else {
      this.ipRetryCount += 1;
    }
    this.infoRefreshing = true;
    const reqMid: number = this.param.mid;
    void BiliUserApi.fetchUpSpaceInfo(reqMid).then((fresh: UpSpaceInfo | null) => {
      if (this.pageDisposed || this.param.mid !== reqMid) {
        return;
      }
      this.infoLoadedAuthTag = BiliHttp.authIdentityTag();
      if (fresh !== null) {
        this.info = fresh;
        if (authChanged) {
          this.followed = fresh.isFollowed;
        }
      }
    }).catch(() => {
    }).finally(() => {
      this.infoRefreshing = false;
    });
  }

  private tabBottomSafeHeight(): number {
    return (this.audioActive && !this.audioPlayerSheetOpen && !this.audioMiniRightMode) ? (this.bottomInset + 96) : (this.bottomInset + 28);
  }

  private maybeAutoLoadTab(tab: string): void {
    const now: number = Date.now();
    if (now < (this.autoLoadCooldownUntil[tab] ?? 0)) {
      return;
    }
    if ((now - (this.lastAutoLoadMs[tab] ?? 0)) < 900) {
      return;
    }
    if (tab === 'video') {
      if (this.videoCollectionFilter === null) {
        if (!this.loading && !this.videosLoadingMore && this.videosHasMore && this.videos.length > 0) {
          this.lastAutoLoadMs[tab] = now;
          void this.loadVideos(false);
        }
      } else {
        if (!this.videoFilterLoading && !this.videoFilterLoadingMore && this.videoFilterHasMore && this.videoFilterItems.length > 0) {
          this.lastAutoLoadMs[tab] = now;
          void this.loadVideoFilterCollection(false);
        }
      }
      return;
    }
    if (tab === 'dynamic') {
      if (!this.dynLoading && !this.dynLoadingMore && this.dynHasMore && this.dynamics.length > 0) {
        this.lastAutoLoadMs[tab] = now;
        void this.loadDynamics(false);
      }
      return;
    }
    if (tab === 'article') {
      if (!this.articlesLoading && !this.articlesLoadingMore && this.articlesHasMore && this.articles.length > 0) {
        this.lastAutoLoadMs[tab] = now;
        void this.loadArticles(false);
      }
      return;
    }
    if (tab === 'collection') {
      if (this.activeCollection !== null) {
        if (!this.colDetailLoading && !this.colDetailLoadingMore && this.colDetailHasMore && this.colDetailVideos.length > 0) {
          this.lastAutoLoadMs[tab] = now;
          void this.loadCollectionDetailVideos(false);
        }
      } else if (!this.collectionsLoading && !this.collectionsLoadingMore && this.collectionsHasMore && this.collections.length > 0) {
        this.lastAutoLoadMs[tab] = now;
        void this.loadCollections(false);
      }
    }
  }

  private checkScrollAutoLoad(
    tab: string,
    scroller: Scroller,
    viewH: number,
    contentH: number,
    pullingUp: boolean = false
  ): void {
    let atEnd: boolean = false;
    try {
      atEnd = scroller.isAtEnd();
    } catch (_e) {
    }
    if (atEnd) {
      this.maybeAutoLoadTab(tab);
      return;
    }
    if (viewH <= 0 || contentH <= 0) {
      return;
    }
    if (contentH <= viewH + 80) {
      if (pullingUp) {
        this.maybeAutoLoadTab(tab);
      }
      return;
    }
    const off = scroller.currentOffset();
    const y: number = (off !== undefined && off !== null && Number.isFinite(off.yOffset)) ? off.yOffset : 0;
    if ((y > 4 || pullingUp) && (contentH - viewH - y) <= 300) {
      this.maybeAutoLoadTab(tab);
    }
  }

  private onFilterRev(): void {
    const nextSig: string = computeDynamicFilterSignature(PrefsStore.settings());
    if (nextSig === this.lastDynFilterSig) {
      return;
    }
    this.lastDynFilterSig = nextSig;
    if (!this.dynLoadedOnce) {
      return;
    }
    if (this.mainTab === 'dynamic') {
      void this.loadDynamics(true);
    } else {
      this.dynLoadedOnce = false;
    }
  }

  private async loadDynamics(reset: boolean): Promise<void> {
    if (!reset && (this.dynLoading || this.dynLoadingMore || !this.dynHasMore)) {
      return;
    }
    if (reset) {
      this.dynOffset = '';
      this.dynLoading = true;
      this.dynLoadingMore = false;
      this.dynFilteredAll = false;
    } else {
      this.dynLoadingMore = true;
    }
    const upName: string = this.rawUpName();
    const upFace: string = this.upFaceUrl();
    const reqSeq: number = ++this.dynReqSeq;
    DynamicStatStore.syncAccountMid(BiliHttp.cookieMid());
    const page: DynamicFeedPage = await BiliUserApi.fetchUpDynamics(
      this.param.mid,
      reset ? '' : this.dynOffset,
      upName,
      upFace
    );
    if (reqSeq !== this.dynReqSeq) {
      // 下拉刷新已取代进行中的加载更多，丢弃过期分页，防止旧 offset 分页拼接到新列表
      return;
    }
    if (page.items.length > 0) {
      DynamicStatStore.recordServerItems(page.items);
    }
    this.dynOffset = page.offset;
    this.dynHasMore = page.hasMore;
    this.dynLoadedOnce = true;
    if (reset) {
      this.dynamics = page.items;
      this.dynFilteredAll = page.items.length === 0 && page.filteredAll === true;
    } else {
      const merged: DynamicFeedItem[] = this.dynamics.slice();
      for (let i = 0; i < page.items.length; i++) {
        merged.push(page.items[i]);
      }
      if (page.items.length === 0 && page.hasMore) {
        this.autoLoadCooldownUntil['dynamic'] = Date.now() + 3000;
      }
      this.dynamics = merged;
      this.dynFilteredAll = merged.length === 0 && page.filteredAll === true;
    }
    this.dynLoading = false;
    this.dynLoadingMore = false;
    if (!reset) {
      this.lastAutoLoadMs['dynamic'] = Date.now();
    }
  }

  private async loadArticles(reset: boolean): Promise<void> {
    if (!reset && (this.articlesLoadingMore || !this.articlesHasMore)) {
      return;
    }
    const reqSeq: number = ++this.articleReqSeq;
    if (reset) {
      this.articlePageNum = 1;
      this.articleOpusOffset = '';
      this.articlesHasMore = false;
      this.articlesLoadingMore = false;
      this.articlesLoading = true;
    } else {
      this.articlesLoadingMore = true;
    }
    const pageRes: UpArticlesPage = await BiliUserApi.fetchUpArticlesPage(
      this.param.mid,
      this.articlePageNum,
      this.articleSortBy,
      reset ? '' : this.articleOpusOffset,
      this.rawUpName(),
      this.upFaceUrl()
    );
    if (reqSeq !== this.articleReqSeq) {
      return;
    }
    if (!pageRes.ok) {
      if (reset) {
        this.articles = [];
        this.articlesHasMore = false;
      } else {
        this.autoLoadCooldownUntil['article'] = Date.now() + 3000;
        Toast.err('加载更多专栏失败，请重试');
      }
      this.articlesLoading = false;
      this.articlesLoadingMore = false;
      return;
    }
    this.articlesLoadedOnce = true;
    this.articleSource = pageRes.source;
    this.articleOpusOffset = pageRes.nextOffset;
    if (pageRes.totalCount > 0 || reset) {
      this.articlesTotalCount = pageRes.totalCount;
    }
    if (reset) {
      this.articles = pageRes.items;
      this.articlesHasMore = pageRes.hasMore;
      if (pageRes.items.length > 0 || pageRes.hasMore) {
        this.articlePageNum = 2;
      }
    } else {
      const seen: Set<string> = new Set<string>();
      const merged: UpArticleItem[] = [];
      for (let i = 0; i < this.articles.length; i++) {
        seen.add((this.articles[i].isOpus ? 'op_' : 'cv_') + this.articles[i].id);
        merged.push(this.articles[i]);
      }
      let added: number = 0;
      for (let i = 0; i < pageRes.items.length; i++) {
        const it: UpArticleItem = pageRes.items[i];
        const k: string = (it.isOpus ? 'op_' : 'cv_') + it.id;
        if (!seen.has(k)) {
          seen.add(k);
          merged.push(it);
          added += 1;
        }
      }
      this.articles = merged;
      if (added > 0) {
        this.articlePageNum += 1;
      }
      this.articlesHasMore = pageRes.hasMore && added > 0;
    }
    this.articlesLoading = false;
    this.articlesLoadingMore = false;
    if (!reset) {
      this.lastAutoLoadMs['article'] = Date.now();
    }
  }

  private async loadCollections(reset: boolean): Promise<void> {
    if (!reset && (this.collectionsLoadingMore || !this.collectionsHasMore)) {
      return;
    }
    const reqSeq: number = ++this.collectionsReqSeq;
    if (reset) {
      this.collectionsPageNum = 1;
      this.collectionsHasMore = false;
      this.collectionsLoadingMore = false;
      this.collectionsLoading = true;
    } else {
      this.collectionsLoadingMore = true;
    }
    const cPage: UpCollectionsPage = await BiliUserApi.fetchUpCollectionsPage(
      this.param.mid,
      this.collectionsPageNum,
      20
    );
    if (reqSeq !== this.collectionsReqSeq) {
      return;
    }
    if (!cPage.ok) {
      if (reset) {
        this.collections = [];
        this.collectionsHasMore = false;
      } else {
        this.autoLoadCooldownUntil['collection'] = Date.now() + 3000;
        Toast.err('加载更多合集失败，请重试');
      }
      this.collectionsLoading = false;
      this.collectionsLoadingMore = false;
      return;
    }
    this.collectionsLoadedOnce = true;
    if (cPage.totalCount > 0 || reset) {
      this.collectionsTotalCount = cPage.totalCount;
    }
    if (reset) {
      this.collections = cPage.items;
      this.collectionsHasMore = cPage.hasMore;
      if (cPage.items.length > 0 || cPage.hasMore) {
        this.collectionsPageNum = 2;
      }
    } else {
      const seen: Set<string> = new Set<string>();
      const merged: UpCollectionItem[] = [];
      for (let i = 0; i < this.collections.length; i++) {
        seen.add(this.collections[i].kind + '_' + this.collections[i].id);
        merged.push(this.collections[i]);
      }
      let added: number = 0;
      for (let i = 0; i < cPage.items.length; i++) {
        const it: UpCollectionItem = cPage.items[i];
        const k: string = it.kind + '_' + it.id;
        if (!seen.has(k)) {
          seen.add(k);
          merged.push(it);
          added += 1;
        }
      }
      this.collections = merged;
      if (added > 0) {
        this.collectionsPageNum += 1;
      }
      this.collectionsHasMore = cPage.hasMore && added > 0;
    }
    this.collectionsLoading = false;
    this.collectionsLoadingMore = false;
    if (!reset) {
      this.lastAutoLoadMs['collection'] = Date.now();
    }
  }

  private selectVideoCollectionFilter(col: UpCollectionItem | null): void {
    Haptics.tick();
    if (col === null) {
      if (this.videoCollectionFilter === null) {
        return;
      }
      this.videoCollectionFilter = null;
      this.videoFilterSubscribed = false;
      this.videoFilterSubPending = false;
      this.videoFilterSubSyncSeq += 1;
      this.playingCtrl.videoVisibleStart = -1;
      this.playingCtrl.videoVisibleEnd = -1;
      if (this.videosSearchStale) {
        this.videosSearchStale = false;
        void this.loadVideos(true);
      }
      this.syncLocatePillVisibility();
      return;
    }
    if (
      this.videoCollectionFilter !== null &&
      this.videoCollectionFilter.id === col.id &&
      this.videoCollectionFilter.kind === col.kind
    ) {
      return;
    }
    this.videoCollectionFilter = col;
    this.videoFilterOrder = 'default';
    this.playingCtrl.videoVisibleStart = -1;
    this.playingCtrl.videoVisibleEnd = -1;
    this.primeSeasonSubscribeState('filter', col);
    this.syncLocatePillVisibility();
    void this.loadVideoFilterCollection(true);
  }

  private async loadVideoFilterCollection(reset: boolean): Promise<void> {
    const target: UpCollectionItem | null = this.videoCollectionFilter;
    if (target === null) {
      return;
    }
    if (!reset && (this.videoFilterLoadingMore || !this.videoFilterHasMore)) {
      return;
    }
    const reqSeq: number = ++this.videoFilterReqSeq;
    if (reset) {
      this.videoFilterPageNum = 1;
      this.videoFilterHasMore = false;
      this.videoFilterLoadingMore = false;
      this.videoFilterLoading = true;
    } else {
      this.videoFilterLoadingMore = true;
    }
    const pageRes: UpCollectionVideosPage = await BiliUserApi.fetchUpCollectionVideosPage(
      this.param.mid,
      target.id,
      target.kind,
      this.videoFilterPageNum,
      this.videoFilterOrder === 'reverse',
      this.rawUpName(),
      this.upFaceUrl()
    );
    if (reqSeq !== this.videoFilterReqSeq) {
      return;
    }
    if (!pageRes.ok) {
      if (reset) {
        this.videoFilterItems = [];
        this.videoFilterHasMore = false;
      } else {
        this.autoLoadCooldownUntil['video'] = Date.now() + 3000;
        Toast.err('加载更多合集视频失败，请重试');
      }
      this.videoFilterLoading = false;
      this.videoFilterLoadingMore = false;
      return;
    }
    if (pageRes.totalCount > 0 || reset) {
      this.videoFilterTotal = pageRes.totalCount;
    }
    if (reset) {
      this.videoFilterItems = pageRes.items;
      this.videoFilterHasMore = pageRes.hasMore;
      if (pageRes.items.length > 0 || pageRes.hasMore) {
        this.videoFilterPageNum = 2;
      }
      this.syncSeasonSubscribeState('filter', target, pageRes.items.length > 0 ? pageRes.items[0] : null);
    } else {
      const seen: Set<string> = new Set<string>();
      const merged: VideoCardItem[] = [];
      for (let i = 0; i < this.videoFilterItems.length; i++) {
        seen.add(this.videoFilterItems[i].bvid);
        merged.push(this.videoFilterItems[i]);
      }
      let added: number = 0;
      for (let i = 0; i < pageRes.items.length; i++) {
        if (!seen.has(pageRes.items[i].bvid)) {
          seen.add(pageRes.items[i].bvid);
          merged.push(pageRes.items[i]);
          added += 1;
        }
      }
      this.videoFilterItems = merged;
      if (added > 0) {
        this.videoFilterPageNum += 1;
      }
      this.videoFilterHasMore = pageRes.hasMore && added > 0;
    }
    this.videoFilterLoading = false;
    this.videoFilterLoadingMore = false;
    if (pageRes.items.length > 0) {
      void WatchProgressSync.ensureCloudSyncedForCards(pageRes.items);
    }
    if (!reset) {
      this.lastAutoLoadMs['video'] = Date.now();
    }
    this.syncLocatePillVisibility();
  }

  private openCollectionDetail(col: UpCollectionItem): void {
    Haptics.tap();
    this.activeCollection = col;
    this.colDetailOrder = 'default';
    this.colDetailVideos = [];
    this.colDetailTotal = col.total;
    this.primeSeasonSubscribeState('detail', col);
    this.resetTabScroller('collection');
    void this.loadCollectionDetailVideos(true);
  }

  private primeSeasonSubscribeState(targetKind: string, col: UpCollectionItem): void {
    const canSub: boolean = canSubscribeUpCollection(col.kind, col.id);
    const cached: boolean | undefined = canSub
      ? sharedSeasonSubscribeCache.getCachedState(BiliHttp.cookieMid(), col.id)
      : undefined;
    if (targetKind === 'filter') {
      this.videoFilterSubscribed = cached === true;
      this.videoFilterSubPending = false;
      this.videoFilterSubSyncSeq += 1;
    } else {
      this.colDetailSubscribed = cached === true;
      this.colDetailSubPending = false;
      this.colDetailSubSyncSeq += 1;
    }
  }

  private syncSeasonSubscribeState(
    targetKind: string,
    col: UpCollectionItem,
    firstVideo: VideoCardItem | null
  ): void {
    if (!canSubscribeUpCollection(col.kind, col.id) || !BiliHttp.hasLoginCookie()) {
      return;
    }
    const myMid: number = BiliHttp.cookieMid();
    if (myMid <= 0) {
      return;
    }
    if (sharedSeasonSubscribeCache.hasRecentUserOverride(myMid, col.id)) {
      const overrideVal: boolean | undefined = sharedSeasonSubscribeCache.getCachedState(myMid, col.id);
      if (overrideVal !== undefined) {
        if (targetKind === 'filter') {
          this.videoFilterSubscribed = overrideVal;
        } else {
          this.colDetailSubscribed = overrideVal;
        }
      }
      return;
    }
    const reqSeq: number = targetKind === 'filter' ? ++this.videoFilterSubSyncSeq : ++this.colDetailSubSyncSeq;
    const applyResolved = (srvFav: boolean): void => {
      if (this.pageDisposed) {
        return;
      }
      const curSeq: number = targetKind === 'filter' ? this.videoFilterSubSyncSeq : this.colDetailSubSyncSeq;
      if (reqSeq !== curSeq) {
        return;
      }
      const curCol: UpCollectionItem | null = targetKind === 'filter' ? this.videoCollectionFilter : this.activeCollection;
      if (curCol === null || curCol.kind !== 'season' || curCol.id !== col.id) {
        return;
      }
      const eff: boolean | undefined = sharedSeasonSubscribeCache.resolveEffectiveState(myMid, col.id, srvFav);
      if (targetKind === 'filter') {
        this.videoFilterSubscribed = eff === true;
      } else {
        this.colDetailSubscribed = eff === true;
      }
    };
    if (firstVideo !== null && (firstVideo.bvid !== '' || firstVideo.aid > 0)) {
      void BiliVideoApi.fetchVideoRelation(firstVideo.bvid, firstVideo.aid).then((rel: VideoRelationState | null) => {
        if (rel !== null && rel.hasSeasonFav === true) {
          applyResolved(rel.seasonFav === true);
        } else {
          void BiliUserApi.checkSeasonSubscribedInCollectedList(myMid, col.id, 5).then((found: boolean | null) => {
            if (found !== null) {
              applyResolved(found);
            }
          });
        }
      });
    } else {
      void BiliUserApi.checkSeasonSubscribedInCollectedList(myMid, col.id, 5).then((found: boolean | null) => {
        if (found !== null) {
          applyResolved(found);
        }
      });
    }
  }

  private onSeasonFavTick(): void {
    const ev: SeasonFavChangeEvent | null = decodeSeasonFavChange(AppStorage.get<string>('seasonFavLastChange') ?? '');
    if (ev === null) {
      return;
    }
    if (this.activeCollection !== null &&
      canSubscribeUpCollection(this.activeCollection.kind, this.activeCollection.id) &&
      this.activeCollection.id === ev.seasonId) {
      this.colDetailSubscribed = ev.subscribed;
    }
    if (this.videoCollectionFilter !== null &&
      canSubscribeUpCollection(this.videoCollectionFilter.kind, this.videoCollectionFilter.id) &&
      this.videoCollectionFilter.id === ev.seasonId) {
      this.videoFilterSubscribed = ev.subscribed;
    }
  }

  private toggleUpSeasonSubscribe(targetKind: string): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再订阅合集');
      return;
    }
    const col: UpCollectionItem | null = targetKind === 'filter' ? this.videoCollectionFilter : this.activeCollection;
    if (col === null || !canSubscribeUpCollection(col.kind, col.id)) {
      return;
    }
    const isPending: boolean = targetKind === 'filter' ? this.videoFilterSubPending : this.colDetailSubPending;
    if (isPending) {
      return;
    }
    const curSub: boolean = targetKind === 'filter' ? this.videoFilterSubscribed : this.colDetailSubscribed;
    const nextSub: boolean = !curSub;
    const sampleList: VideoCardItem[] = targetKind === 'filter' ? this.videoFilterItems : this.colDetailVideos;
    const sampleBvid: string = sampleList.length > 0 ? sampleList[0].bvid : '';
    const ownerMid: number = col.mid > 0 ? col.mid : this.param.mid;
    if (targetKind === 'filter') {
      this.videoFilterSubPending = true;
    } else {
      this.colDetailSubPending = true;
    }
    void BiliUserApi.subscribeSeasonDetailed(col.id, nextSub, sampleBvid, ownerMid).then((res: SeasonSubscribeResult) => {
      if (targetKind === 'filter') {
        this.videoFilterSubPending = false;
      } else {
        this.colDetailSubPending = false;
      }
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        if (this.videoCollectionFilter !== null && this.videoCollectionFilter.kind === 'season' && this.videoCollectionFilter.id === col.id) {
          this.videoFilterSubscribed = nextSub;
        }
        if (this.activeCollection !== null && this.activeCollection.kind === 'season' && this.activeCollection.id === col.id) {
          this.colDetailSubscribed = nextSub;
        }
        AppStorage.setOrCreate('seasonFavLastChange', encodeSeasonFavChange(col.id, nextSub));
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

  private async loadCollectionDetailVideos(reset: boolean): Promise<void> {
    const target: UpCollectionItem | null = this.activeCollection;
    if (target === null) {
      return;
    }
    if (!reset && (this.colDetailLoadingMore || !this.colDetailHasMore)) {
      return;
    }
    const reqSeq: number = ++this.colDetailReqSeq;
    if (reset) {
      this.colDetailPageNum = 1;
      this.colDetailHasMore = false;
      this.colDetailLoadingMore = false;
      this.colDetailLoading = true;
    } else {
      this.colDetailLoadingMore = true;
    }
    const pageRes: UpCollectionVideosPage = await BiliUserApi.fetchUpCollectionVideosPage(
      this.param.mid,
      target.id,
      target.kind,
      this.colDetailPageNum,
      this.colDetailOrder === 'reverse',
      this.rawUpName(),
      this.upFaceUrl()
    );
    if (reqSeq !== this.colDetailReqSeq) {
      return;
    }
    if (!pageRes.ok) {
      if (reset) {
        this.colDetailVideos = [];
        this.colDetailHasMore = false;
      } else {
        this.autoLoadCooldownUntil['collection'] = Date.now() + 3000;
        Toast.err('加载更多视频失败，请重试');
      }
      this.colDetailLoading = false;
      this.colDetailLoadingMore = false;
      return;
    }
    if (pageRes.totalCount > 0 || reset) {
      this.colDetailTotal = pageRes.totalCount;
    }
    if (reset) {
      let nextItems: VideoCardItem[] = pageRes.items;
      let nextHasMore: boolean = pageRes.hasMore;
      let nextPageNum: number = (pageRes.items.length > 0 || pageRes.hasMore) ? 2 : 1;
      let colFoundPlaying: boolean = false;
      const shouldLocateInCol: boolean = !this.playingCtrl.initialColLocateDone &&
        this.playingCtrl.hasTarget() &&
        this.mainTab === 'collection';
      if (shouldLocateInCol) {
        const initColId: number = this.param.initialCollectionId !== undefined ? Math.floor(this.param.initialCollectionId) : 0;
        if (initColId > 0 && initColId === target.id && nextHasMore) {
          const prefetched: UpSpaceColPrefetchOutcome = await this.playingCtrl.prefetchCollectionPagesForLocate(
            this.param.mid,
            target.id,
            target.kind,
            this.colDetailOrder === 'reverse',
            this.rawUpName(),
            this.upFaceUrl(),
            nextItems,
            nextHasMore,
            this.colDetailTotal,
            () => reqSeq === this.colDetailReqSeq
          );
          if (this.pageDisposed || reqSeq !== this.colDetailReqSeq) {
            return;
          }
          nextItems = prefetched.items;
          nextHasMore = prefetched.hasMore;
          nextPageNum = prefetched.nextPageNum;
          if (prefetched.totalCount > 0) {
            this.colDetailTotal = prefetched.totalCount;
          }
          colFoundPlaying = prefetched.found;
        } else {
          colFoundPlaying = findUpSpacePlayingVideoIndex(nextItems, this.playingTargetBvid, this.playingCtrl.target.aid) >= 0;
        }
      }
      this.colDetailVideos = nextItems;
      this.colDetailHasMore = nextHasMore;
      this.colDetailPageNum = nextPageNum;
      this.syncSeasonSubscribeState('detail', target, nextItems.length > 0 ? nextItems[0] : null);
      this.colDetailLoading = false;
      this.colDetailLoadingMore = false;
      if (nextItems.length > 0) {
        void WatchProgressSync.ensureCloudSyncedForCards(nextItems);
      }
      if (colFoundPlaying) {
        this.scheduleAutoLocatePlaying('collection', false, false);
      } else {
        this.syncLocatePillVisibility();
      }
      return;
    } else {
      const seen: Set<string> = new Set<string>();
      const merged: VideoCardItem[] = [];
      for (let i = 0; i < this.colDetailVideos.length; i++) {
        seen.add(this.colDetailVideos[i].bvid);
        merged.push(this.colDetailVideos[i]);
      }
      let added: number = 0;
      for (let i = 0; i < pageRes.items.length; i++) {
        if (!seen.has(pageRes.items[i].bvid)) {
          seen.add(pageRes.items[i].bvid);
          merged.push(pageRes.items[i]);
          added += 1;
        }
      }
      this.colDetailVideos = merged;
      if (added > 0) {
        this.colDetailPageNum += 1;
      }
      this.colDetailHasMore = pageRes.hasMore && added > 0;
    }
    this.colDetailLoading = false;
    this.colDetailLoadingMore = false;
    if (pageRes.items.length > 0) {
      void WatchProgressSync.ensureCloudSyncedForCards(pageRes.items);
    }
    if (!reset) {
      this.lastAutoLoadMs['collection'] = Date.now();
    }
    this.syncLocatePillVisibility();
  }

  private videoCols(): number {
    return resolveListColumns(this.winWidthVp);
  }

  private chunkVideoRows(list: VideoCardItem[]): VideoCardItem[][] {
    const cols: number = this.videoCols();
    const rows: VideoCardItem[][] = [];
    for (let i = 0; i < list.length; i += cols) {
      rows.push(list.slice(i, i + cols));
    }
    return rows;
  }

  private collectionCols(): number {
    return this.winWidthVp >= 680 ? 2 : 1;
  }

  private chunkCollectionRows(list: UpCollectionItem[]): UpCollectionItem[][] {
    const cols: number = this.collectionCols();
    const rows: UpCollectionItem[][] = [];
    for (let i = 0; i < list.length; i += cols) {
      rows.push(list.slice(i, i + cols));
    }
    return rows;
  }

  private filteredVideosByKeyword(list: VideoCardItem[]): VideoCardItem[] {
    const kw: string = this.searchKeyword.trim().toLowerCase();
    if (kw === '') {
      return list;
    }
    const out: VideoCardItem[] = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].title.toLowerCase().indexOf(kw) >= 0) {
        out.push(list[i]);
      }
    }
    return out;
  }

  private filteredDynamics(): DynamicFeedItem[] {
    const kw: string = this.searchKeyword.trim().toLowerCase();
    if (kw === '') {
      return this.dynamics;
    }
    const out: DynamicFeedItem[] = [];
    for (let i = 0; i < this.dynamics.length; i++) {
      const d: DynamicFeedItem = this.dynamics[i];
      if (
        d.text.toLowerCase().indexOf(kw) >= 0 ||
        d.videoTitle.toLowerCase().indexOf(kw) >= 0 ||
        d.origText.toLowerCase().indexOf(kw) >= 0 ||
        d.origVideoTitle.toLowerCase().indexOf(kw) >= 0
      ) {
        out.push(d);
      }
    }
    return out;
  }

  private filteredArticles(): UpArticleItem[] {
    const kw: string = this.searchKeyword.trim().toLowerCase();
    if (kw === '') {
      return this.articles;
    }
    const out: UpArticleItem[] = [];
    for (let i = 0; i < this.articles.length; i++) {
      const a: UpArticleItem = this.articles[i];
      if (
        a.title.toLowerCase().indexOf(kw) >= 0 ||
        a.summary.toLowerCase().indexOf(kw) >= 0 ||
        a.categoryName.toLowerCase().indexOf(kw) >= 0
      ) {
        out.push(a);
      }
    }
    return out;
  }

  private isLiveReplayCol(c: UpCollectionItem): boolean {
    return c.isLiveReplay === true || (c.kind === 'series' && c.title.indexOf('直播回放') >= 0);
  }

  private collectionKindLabel(c: UpCollectionItem): string {
    if (this.isLiveReplayCol(c)) {
      return '直播回放';
    }
    return c.kind === 'series' ? '视频系列' : '投稿合集';
  }

  private collectionBadgeText(c: UpCollectionItem): string {
    const prefix: string = this.isLiveReplayCol(c) ? '直播回放' : (c.kind === 'series' ? '系列' : '合集');
    return c.total > 0 ? (prefix + ' · ' + c.total + '集') : prefix;
  }

  private reconcileInitialCollectionAfterLoad(items: UpCollectionItem[]): void {
    if (this.activeCollection !== null) {
      for (let i = 0; i < items.length; i++) {
        const it: UpCollectionItem = items[i];
        if (it.id === this.activeCollection.id && it.kind === this.activeCollection.kind) {
          this.activeCollection = it;
          if (this.colDetailTotal <= 0 && it.total > 0) {
            this.colDetailTotal = it.total;
          }
          break;
        }
      }
    }
    if (this.pendingPreferLiveReplay) {
      this.pendingPreferLiveReplay = false;
      let replayItem: UpCollectionItem | null = null;
      for (let i = 0; i < items.length; i++) {
        if (this.isLiveReplayCol(items[i])) {
          replayItem = items[i];
          break;
        }
      }
      if (replayItem !== null) {
        this.openCollectionDetail(replayItem);
      } else if (items.length > 0) {
        Toast.info('暂未找到直播回放，已为你展示全部合集与系列');
      } else {
        Toast.info('该 UP 主暂未公开直播回放');
      }
    }
  }

  /** 将「直播回放」系列置顶的合集与系列有序视图（便于用户一眼直达直播回放，不再被几十个合集埋在末尾） */
  private prioritizedCollections(source: UpCollectionItem[]): UpCollectionItem[] {
    const replays: UpCollectionItem[] = [];
    const others: UpCollectionItem[] = [];
    for (let i = 0; i < source.length; i++) {
      if (this.isLiveReplayCol(source[i])) {
        replays.push(source[i]);
      } else {
        others.push(source[i]);
      }
    }
    return replays.concat(others);
  }

  private countCollectionsByKind(kind: string): number {
    let n: number = 0;
    for (let i = 0; i < this.collections.length; i++) {
      if (this.collections[i].kind === kind) {
        n += 1;
      }
    }
    return n;
  }

  private filteredCollections(): UpCollectionItem[] {
    const kw: string = this.searchKeyword.trim().toLowerCase();
    const out: UpCollectionItem[] = [];
    for (let i = 0; i < this.collections.length; i++) {
      const c: UpCollectionItem = this.collections[i];
      if (this.collectionKindFilter === 'season' && c.kind !== 'season') {
        continue;
      }
      if (this.collectionKindFilter === 'series' && c.kind !== 'series') {
        continue;
      }
      if (kw !== '' && c.title.toLowerCase().indexOf(kw) < 0 && c.description.toLowerCase().indexOf(kw) < 0) {
        continue;
      }
      out.push(c);
    }
    return this.prioritizedCollections(out);
  }

  private openSearchBar(): void {
    Haptics.tap();
    this.searchDraft = this.searchKeyword;
    this.searchActive = true;
    if (this.focusTimer >= 0) {
      clearTimeout(this.focusTimer);
    }
    this.focusTimer = setTimeout(() => {
      this.focusTimer = -1;
      try {
        this.getUIContext().getFocusController().requestFocus('up_space_search_input');
      } catch (_e) {
      }
    }, 80);
  }

  private closeSearchBar(): void {
    this.searchActive = false;
    this.searchDraft = this.searchKeyword;
    try {
      this.searchInputCtrl.stopEditing();
    } catch (_e) {
    }
  }

  private applySearchKeyword(raw: string, collapseAfter: boolean = false): void {
    const kw: string = raw.trim();
    const changed: boolean = kw !== this.searchKeyword;
    this.searchKeyword = kw;
    this.searchDraft = kw;
    if (collapseAfter) {
      this.searchActive = false;
      try {
        this.searchInputCtrl.stopEditing();
      } catch (_e) {
      }
    }
    if (changed) {
      if (this.mainTab === 'video' && this.videoCollectionFilter === null) {
        this.videosSearchStale = false;
        void this.loadVideos(true);
      } else {
        this.videosSearchStale = true;
      }
    }
  }

  private clearSearchKeyword(): void {
    Haptics.tap();
    this.applySearchKeyword('', false);
  }

  private searchPlaceholder(): string {
    if (this.mainTab === 'article') {
      return '搜索该 UP 主的专栏...';
    }
    if (this.mainTab === 'collection') {
      return this.activeCollection !== null ? '搜索当前合集内的视频...' : '搜索该 UP 主的合集...';
    }
    if (this.mainTab === 'dynamic') {
      return '搜索该 UP 主的动态...';
    }
    return this.videoCollectionFilter !== null ? '搜索当前合集内的视频...' : '搜索该 UP 主的投稿视频...';
  }

  private openVideoItem(
    v: VideoCardItem,
    playlist?: VideoCardItem[],
    playlistIndex?: number,
    playlistTitle?: string
  ): void {
    if (!v.isLive && v.bvid !== '') {
      PlayPreloadCache.warmVideo(v.bvid, v.cid);
    }
    const p: PlayerRouteParam = {
      bvid: v.bvid,
      aid: v.aid,
      cid: v.cid,
      title: v.title,
      cover: v.cover,
      ownerName: v.ownerName !== '' ? v.ownerName : this.rawUpName(),
      ownerMid: v.ownerMid > 0 ? v.ownerMid : this.param.mid,
      ownerFace: this.upFaceUrl(),
      duration: v.duration,
      isChargeOnly: v.isChargeOnly,
      playlist: playlist,
      playlistIndex: playlistIndex,
      playlistTitle: playlist !== undefined && playlist.length > 0 ? playlistTitle : undefined,
      playlistKind: playlist !== undefined && playlist.length > 0 ? 'collection' : undefined
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private openArticleDetail(a: UpArticleItem): void {
    Haptics.tap();
    const ap: ArticleDetailRouteParam = {
      id: a.id,
      isOpus: a.isOpus,
      title: a.title,
      cover: a.cover,
      authorName: a.authorName !== '' ? a.authorName : this.rawUpName(),
      authorMid: a.authorMid > 0 ? a.authorMid : this.param.mid
    };
    this.stack.pushPathByName('article_detail', ap);
  }

  private openDynLink(link: CommentJumpLink): void {
    this.lastDynLinkTapAt = Date.now();
    void BiliLinkNavigator.open({
      stack: this.stack,
      rawUrl: link.url !== '' ? link.url : link.key,
      titleHint: link.title,
      linkKind: link.kind,
      picUrls: link.picUrls,
      picRid: link.picRid
    });
  }

  private openDynQa(qa: DynamicQaJumpInfo): void {
    if (qa.url === '') {
      return;
    }
    this.lastDynLinkTapAt = Date.now();
    void BiliLinkNavigator.open({
      stack: this.stack,
      rawUrl: qa.url,
      titleHint: qa.title !== '' ? qa.title : '充电专属问答'
    });
  }

  private resolvedDynItem(d: DynamicFeedItem): DynamicFeedItem {
    if (this.dynStatRev < 0) {
      return d;
    }
    return DynamicStatStore.applyToItem(d);
  }

  private resolvedDynPubLine(d: DynamicFeedItem): string {
    const cur: DynamicFeedItem = this.resolvedDynItem(d);
    if (cur.pubTime !== '' && cur.pubAction !== '') {
      return cur.pubTime + ' · ' + cur.pubAction;
    }
    return cur.pubTime !== '' ? cur.pubTime : cur.pubAction;
  }

  private openDynamicDetail(d: DynamicFeedItem): void {
    if ((Date.now() - this.lastDynLinkTapAt) < 280) {
      return;
    }
    const freshDyn: DynamicFeedItem = DynamicStatStore.applyToItem(d);
    Haptics.tap();
    if (freshDyn.type === 'DYNAMIC_TYPE_ARTICLE' && freshDyn.id !== '') {
      const ap: ArticleDetailRouteParam = {
        id: freshDyn.id,
        isOpus: true,
        title: freshDyn.videoTitle !== '' ? freshDyn.videoTitle : freshDyn.text.substring(0, 36),
        cover: freshDyn.images.length > 0 ? freshDyn.images[0] : '',
        authorName: freshDyn.authorName,
        authorMid: freshDyn.authorMid
      };
      this.stack.pushPathByName('article_detail', ap);
      return;
    }
    const p: DynamicDetailRouteParam = { item: freshDyn, focusComment: false };
    this.stack.pushPathByName('dynamic_detail', p);
  }

  private canOpenOrigDetail(d: DynamicFeedItem): boolean {
    return d.origItem !== undefined && d.origItem.id !== '' && d.origItem.id !== '0' && d.origItem.type !== 'DYNAMIC_TYPE_NONE';
  }

  private hasDynPgc(d: DynamicFeedItem): boolean {
    return (d.pgcEpId ?? 0) > 0 || (d.pgcSeasonId ?? 0) > 0;
  }

  private openDynBangumi(d: DynamicFeedItem): void {
    const safeSid: number = (d.pgcSeasonId ?? 0) > 0 ? Math.floor(d.pgcSeasonId ?? 0) : 0;
    const safeEp: number = (d.pgcEpId ?? 0) > 0 ? Math.floor(d.pgcEpId ?? 0) : 0;
    if (safeSid <= 0 && safeEp <= 0) {
      return;
    }
    HeroTransition.clearPendingPlayerSource();
    Haptics.tap();
    PlayPreloadCache.warmBangumi(safeSid, safeEp, false);
    const p: PlayerRouteParam = {
      bvid: '',
      aid: 0,
      cid: 0,
      title: (d.pgcTitle !== undefined && d.pgcTitle !== '') ? d.pgcTitle : (d.text !== '' ? d.text : d.authorName),
      cover: (d.pgcCover !== undefined && d.pgcCover !== '') ? d.pgcCover : d.authorFace,
      ownerName: d.authorName !== '' ? d.authorName : (d.pgcBadge ?? '追剧'),
      ownerMid: 0,
      ownerFace: d.authorFace,
      duration: 0,
      isLive: false,
      roomId: 0,
      isBangumi: true,
      seasonId: safeSid > 0 ? safeSid : undefined,
      epId: safeEp > 0 ? safeEp : undefined
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private openOrigAuthor(d: DynamicFeedItem): void {
    if (d.origItem !== undefined && d.origItem.isPgcAuthor === true && this.hasDynPgc(d.origItem)) {
      this.openDynBangumi(d.origItem);
      return;
    }
    if (d.origItem !== undefined && d.origItem.authorMid > 0) {
      if (d.origItem.authorMid === this.param.mid) {
        return;
      }
      Haptics.tap();
      const p: UpSpaceRouteParam = {
        mid: d.origItem.authorMid,
        name: d.origItem.authorName !== '' ? d.origItem.authorName : d.origAuthorName,
        face: d.origItem.authorFace
      };
      this.stack.pushPathByName('up_space', p);
      return;
    }
    if (this.canOpenOrigDetail(d) && d.origItem !== undefined) {
      this.openDynamicDetail(d.origItem);
    } else {
      this.openDynamicDetail(d);
    }
  }

  private openDynVideo(bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string): void {
    if (bvid === '') {
      return;
    }
    PlayPreloadCache.warmVideo(bvid, 0);
    const p: PlayerRouteParam = {
      bvid: bvid,
      aid: aid,
      cid: 0,
      title: title,
      cover: cover,
      ownerName: upName,
      ownerMid: upMid,
      ownerFace: upFace,
      duration: 0
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private openDynLive(roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string): void {
    if (roomId <= 0) {
      return;
    }
    HeroTransition.clearPendingPlayerSource();
    const p: PlayerRouteParam = {
      bvid: '',
      aid: roomId,
      cid: roomId,
      title: title !== '' ? title : (upName + ' 的直播间'),
      cover: cover !== '' ? cover : upFace,
      ownerName: upName,
      ownerMid: upMid,
      ownerFace: upFace,
      duration: 0,
      isLive: true,
      roomId: roomId
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private async loadVideos(reset: boolean): Promise<void> {
    if (!reset && (this.videosLoadingMore || !this.videosHasMore)) {
      return;
    }
    const reqSeq: number = ++this.videoReqSeq;
    if (reset) {
      this.pageNum = 1;
      this.lastRawVideoAid = 0;
      this.playingCtrl.resetCursorMode();
      this.videosHasPrev = false;
      this.videosLoadingPrev = false;
      this.videosHasMore = false;
      this.videosLoadingMore = false;
      this.loading = true;
    } else {
      this.videosLoadingMore = true;
      if (this.playingCtrl.videosCursorMode) {
        const nextOut: UpSpaceCursorNextOutcome = await this.playingCtrl.fetchCursorNextPage(
          this.param.mid,
          this.sortBy,
          this.videos,
          this.lastRawVideoAid,
          () => reqSeq === this.videoReqSeq
        );
        if (this.pageDisposed || reqSeq !== this.videoReqSeq) {
          return;
        }
        if (!nextOut.ok) {
          this.autoLoadCooldownUntil['video'] = Date.now() + 3000;
          Toast.err('加载更多投稿失败，请重试');
        } else {
          this.videos = nextOut.items;
          this.lastRawVideoAid = nextOut.lastAid;
          this.videosHasMore = nextOut.hasMore;
        }
        this.videosLoadingMore = false;
        this.lastAutoLoadMs['video'] = Date.now();
        this.syncLocatePillVisibility();
        return;
      }
    }
    const prevLastAid: number = reset ? 0 : (this.lastRawVideoAid > 0
      ? this.lastRawVideoAid
      : (this.videos.length > 0 ? this.videos[this.videos.length - 1].aid : 0));
    const vPage: UpVideosPage = await BiliUserApi.fetchUpVideosPage(
      this.param.mid,
      this.pageNum,
      this.sortBy,
      this.searchKeyword,
      prevLastAid
    );
    if (reqSeq !== this.videoReqSeq) {
      return;
    }
    if (!vPage.ok) {
      if (reset) {
        this.videos = [];
        this.videosHasMore = false;
      } else {
        this.autoLoadCooldownUntil['video'] = Date.now() + 3000;
        Toast.err('加载更多投稿失败，请重试');
      }
      this.loading = false;
      this.videosLoadingMore = false;
      return;
    }
    if (vPage.totalCount > 0 || reset) {
      this.videosTotalCount = vPage.totalCount;
    }
    this.lastRawVideoAid = vPage.lastAid;
    if (reset) {
      this.videos = vPage.items;
      if (this.sortBy === 'pubdate' && this.searchKeyword.trim() === '') {
        this.playingCtrl.cachePage1(vPage.items);
      }
      this.videosHasMore = vPage.hasMore && (this.videosTotalCount <= 0 || this.videos.length < this.videosTotalCount);
      if (vPage.items.length > 0 || vPage.hasMore) {
        this.pageNum = 2;
      }
    } else {
      const seen: Set<string> = new Set<string>();
      const merged: VideoCardItem[] = [];
      for (let i = 0; i < this.videos.length; i++) {
        seen.add(this.videos[i].bvid);
        merged.push(this.videos[i]);
      }
      let addedCount: number = 0;
      for (let i = 0; i < vPage.items.length; i++) {
        const it: VideoCardItem = vPage.items[i];
        if (!seen.has(it.bvid)) {
          seen.add(it.bvid);
          merged.push(it);
          addedCount += 1;
        }
      }
      this.videos = merged;
      if (addedCount > 0 || (this.searchKeyword.trim() !== '' && vPage.lastAid !== prevLastAid)) {
        this.pageNum += 1;
      }
      const reachedTotal: boolean = this.videosTotalCount > 0 && this.searchKeyword.trim() === '' && merged.length >= this.videosTotalCount;
      const stalled: boolean = addedCount === 0 && (this.searchKeyword.trim() === '' || vPage.lastAid === prevLastAid);
      this.videosHasMore = vPage.hasMore && !reachedTotal && !stalled;
    }
    this.loading = false;
    this.videosLoadingMore = false;
    if (!reset) {
      this.lastAutoLoadMs['video'] = Date.now();
    }
    this.syncLocatePillVisibility();
  }

  private isSelfSpace(): boolean {
    const myMid: number = BiliHttp.cookieMid();
    return myMid > 0 && this.param.mid > 0 && myMid === this.param.mid;
  }

  private canManageAccountBlock(): boolean {
    return BiliHttp.hasLoginCookie() && this.param.mid > 0 && !this.isSelfSpace();
  }

  private syncCachedAccountBlockState(): void {
    const myMid: number = BiliHttp.cookieMid();
    if (myMid > 0 && this.param.mid > 0 && myMid !== this.param.mid) {
      const cached: boolean | undefined = sharedAccountBlacklistCache.getCachedState(myMid, this.param.mid);
      if (cached !== undefined) {
        this.accountBlocked = cached;
        if (cached) {
          this.followed = false;
        }
      }
    }
  }

  private onAccountBlacklistTick(): void {
    this.blocked = PrefsStore.isBlockedUp(this.param.mid);
    const rawEvt: string = AppStorage.get<string>('accountBlacklistEvent') ?? '';
    const evt: AccountBlacklistChangeEvent | null = decodeBlacklistChange(rawEvt);
    if (evt !== null && evt.mid === this.param.mid) {
      this.accountBlocked = evt.blocked;
      if (evt.blocked) {
        this.followed = false;
      }
    } else {
      this.syncCachedAccountBlockState();
    }
  }

  private toggleFollow(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const next: boolean = !this.followed;
    void BiliUserApi.modifyRelationDetailed(this.param.mid, next ? 1 : 2, 11).then((res: RelationActionResult) => {
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        this.followed = next;
        if (next) {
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

  private rawUpName(): string {
    return this.info !== null && this.info.name !== '' ? this.info.name : this.param.name;
  }

  private upFaceUrl(): string {
    return resolveUpSpaceAvatarUrl(this.info !== null ? this.info.face : '', this.param.face);
  }

  private isUpLiveNow(): boolean {
    return isUpSpaceLiveActive(
      this.info !== null ? this.info.liveStatus : 0,
      this.info !== null ? this.info.liveRoomId : 0
    );
  }

  private openUpAvatarBigImage(fromLongPress: boolean = false): void {
    const faceUrl: string = this.upFaceUrl();
    if (faceUrl === '') {
      return;
    }
    if (fromLongPress) {
      Haptics.long();
    } else {
      Haptics.tap();
    }
    HeroTransition.openBigImage(
      this.getUIContext(),
      faceUrl,
      this.avatarHeroNodeId,
      UP_SPACE_AVATAR_RADIUS_VP
    );
  }

  private handleUpAvatarTap(): void {
    const action: UpSpaceAvatarAction = resolveUpSpaceAvatarTapAction({
      liveStatus: this.info !== null ? this.info.liveStatus : 0,
      liveRoomId: this.info !== null ? this.info.liveRoomId : 0,
      infoFace: this.info !== null ? this.info.face : '',
      paramFace: this.param.face,
      longPressActive: this.avatarLongPressGuard.active,
      lastLongPressGuardAt: this.avatarLongPressGuard.lastGuardAt,
      nowMs: Date.now()
    });
    if (action === 'open_live') {
      this.openUpLiveRoom();
    } else if (action === 'open_big_image') {
      this.openUpAvatarBigImage(false);
    }
  }

  private handleUpAvatarLongPress(): void {
    const action: UpSpaceAvatarAction = resolveUpSpaceAvatarLongPressAction(
      this.info !== null ? this.info.face : '',
      this.param.face
    );
    if (action !== 'open_big_image') {
      return;
    }
    markUpSpaceAvatarLongPressStart(this.avatarLongPressGuard, Date.now());
    this.openUpAvatarBigImage(true);
  }

  private displayUpName(): string {
    const _rev: number = this.upRemarkRev;
    if (_rev < 0) {
      return this.rawUpName();
    }
    return PrefsStore.formatUpName(this.param.mid, this.rawUpName());
  }

  private toggleLocalBlockOnly(): void {
    if (this.param.mid <= 0) {
      return;
    }
    if (this.blocked) {
      PrefsStore.removeLocalBlockedUp(this.param.mid);
      this.blocked = false;
      Haptics.soft();
      Toast.ok(this.accountBlocked ? '已取消本地屏蔽（B 站账号黑名单仍生效）' : '已取消屏蔽该 UP 主');
    } else {
      PrefsStore.addLocalBlockedUp(this.param.mid, this.rawUpName());
      this.blocked = true;
      Haptics.warn();
      Toast.ok('已加入本地无限黑名单，全站自动屏蔽');
    }
  }

  private openBlockManageSheet(): void {
    if (this.param.mid <= 0 || this.isSelfSpace()) {
      return;
    }
    this.blocked = PrefsStore.isBlockedUp(this.param.mid);
    this.syncCachedAccountBlockState();
    Haptics.tap();
    this.blockSheetOpen = true;
  }

  private openWhisperToUp(): void {
    openWhisperChatWithGuard(this.stack, {
      mid: this.param.mid,
      uname: this.rawUpName(),
      face: this.upFaceUrl()
    });
  }

  private triggerAccountBlockSync(): void {
    this.blockSheetOpen = false;
    BlockUserCoordinator.confirmSyncToAccountBlacklist(
      this.param.mid,
      this.rawUpName(),
      11,
      (accountBlocked: boolean, res: AccountBlacklistActionResult) => {
        if (this.pageDisposed) {
          return;
        }
        this.accountBlocked = accountBlocked;
        this.blocked = PrefsStore.isBlockedUp(this.param.mid);
        if (accountBlocked && res.ok) {
          this.followed = false;
          AppStorage.setOrCreate('authRefreshTick', Date.now());
        }
      }
    );
  }

  private triggerAccountUnblock(): void {
    this.blockSheetOpen = false;
    BlockUserCoordinator.confirmRemoveFromAccountBlacklist(
      this.param.mid,
      this.rawUpName(),
      (stillAccountBlocked: boolean, stillLocalBlocked: boolean, _res: AccountBlacklistActionResult) => {
        if (this.pageDisposed) {
          return;
        }
        this.accountBlocked = stillAccountBlocked;
        this.blocked = stillLocalBlocked;
      }
    );
  }

  @Builder
  blockManageSheetBuilder() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.nosign'))
          .fontSize(17)
          .fontColor([this.accountBlocked || this.blocked ? Tokens.err : Tokens.accent])
        Text('拉黑与屏蔽管理')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .layoutWeight(1)
        Text(this.rawUpName())
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 140 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 1. 本地无限屏蔽（仅本设备生效）
      Row({ space: 10 }) {
        Column({ space: 3 }) {
          Text('本地无限屏蔽（仅本设备）')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
          Text('不占 B 站黑名单限额，不取消关注；立即在首页、动态、评论与搜索隐藏该用户')
            .fontSize(11)
            .fontColor(Tokens.dim2)
            .lineHeight(16)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Text(this.blocked ? '已屏蔽' : '加入本地')
          .id('up_space_local_block_btn')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.blocked ? Tokens.err : Tokens.fg)
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.blocked ? Tokens.surface3 : Tokens.surface)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.toggleLocalBlockOnly();
          })
      }
      .width('100%')
      .padding(12)
      .borderRadius(Tokens.rMd)
      .backgroundColor(Tokens.surface2)
      .alignItems(VerticalAlign.Center)

      // 2. B 站账号黑名单（全端同步）
      Column({ space: 8 }) {
        Row({ space: 10 }) {
          Column({ space: 3 }) {
            Text('B 站账号黑名单（全端同步）')
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
            Text(this.accountBlocked
              ? '当前已在你的 B 站账号黑名单中，官方客户端等全端均生效'
              : '同步后将在官方全端生效，自动取关并移除对方粉丝关系（受 B 站上限限制）')
              .fontSize(11)
              .fontColor(this.accountBlocked ? Tokens.err : Tokens.dim2)
              .lineHeight(16)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')

        if (!BiliHttp.hasLoginCookie()) {
          Text('登录后可同步拉黑到 B 站账号黑名单')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .width('100%')
        } else if (this.accountBlocked) {
          Text('移出 B 站账号黑名单')
            .id('up_space_account_unblock_btn')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .textAlign(TextAlign.Center)
            .width('100%')
            .padding({ top: 10, bottom: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              this.triggerAccountUnblock();
            })
        } else {
          Text('同步拉黑到 B 站账号')
            .id('up_space_account_block_btn')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .textAlign(TextAlign.Center)
            .width('100%')
            .padding({ top: 10, bottom: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.err)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              this.triggerAccountBlockSync();
            })
        }
      }
      .width('100%')
      .padding(12)
      .borderRadius(Tokens.rMd)
      .backgroundColor(Tokens.surface2)

      Row({ space: 6 }) {
        Text('管理黑白名单与同步设置')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accent)
          .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(12)
          .fontColor([Tokens.accent])
      }
      .id('up_space_blacklist_settings_btn')
      .width('100%')
      .padding({ left: 12, right: 10, top: 10, bottom: 10 })
      .borderRadius(Tokens.rMd)
      .backgroundColor(Tokens.accentSoft)
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
      .onClick(() => {
        Haptics.tap();
        this.blockSheetOpen = false;
        this.stack.pushPathByName('settings_blacklist', makeSettingsAnchorParam('bl_account'));
      })
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: this.bottomInset + 22 })
  }

  private toggleWhitelist(): void {
    if (this.param.mid <= 0) {
      return;
    }
    const added: boolean = PrefsStore.toggleWhitelistUp(this.param.mid, this.rawUpName());
    this.whitelisted = added;
    Haptics.tick();
    Toast.ok(added ? '已加入共享白名单（豁免关键词与阈值过滤）' : '已移出共享白名单');
  }

  private syncListenSourceState(): void {
    if (this.listenUpSourcesRev >= 0 && this.param.mid > 0) {
      this.inListenSources = PrefsStore.isListenUpSource(this.param.mid);
    }
  }

  private toggleListenUpSource(): void {
    if (this.param.mid <= 0) {
      return;
    }
    const name: string = this.rawUpName();
    const face: string = this.info !== null && this.info.face !== '' ? this.info.face : this.param.face;
    const sign: string = this.info !== null ? this.info.sign : '';
    const fans: number = this.info !== null ? this.info.follower : 0;
    const added: boolean = PrefsStore.toggleListenUpSource({
      mid: this.param.mid,
      name: name,
      face: face,
      sign: sign,
      fans: fans,
      addedAt: Date.now(),
      lastPlayedAt: 0,
      totalVideos: this.videosTotalCount > 0 ? this.videosTotalCount : 0,
      sortOrder: LISTEN_UP_SOURCE_SORT_PUBDATE
    });
    this.inListenSources = added;
    if (added) {
      Haptics.success();
      Toast.ok('已将「' + name + '」加入听视频来源，可在「听 → 来源」连播投稿');
    } else {
      Haptics.soft();
      Toast.info('已移出听视频来源「' + name + '」');
    }
  }

  private openRemarkSheet(): void {
    this.remarkDraft = this.localRemark;
    this.replaceNameOn = PrefsStore.settings().remarkReplaceName;
    this.remarkSheetOpen = true;
  }

  private saveRemark(): void {
    PrefsStore.setUpRemark(this.param.mid, this.remarkDraft);
    const cfg = PrefsStore.settings();
    if (cfg.remarkReplaceName !== this.replaceNameOn) {
      cfg.remarkReplaceName = this.replaceNameOn;
      PrefsStore.saveSettings(cfg);
    }
    this.localRemark = PrefsStore.getUpRemark(this.param.mid);
    this.remarkSheetOpen = false;
    Haptics.success();
    Toast.ok(this.localRemark !== '' ? ('已设置备注：' + this.localRemark) : '已清除该 UP 主备注');
  }

  private openRelations(mode: string): void {
    if (this.param.mid <= 0) {
      return;
    }
    Haptics.tap();
    const p: RelationsRouteParam = {
      mid: this.param.mid,
      mode: mode,
      title: this.rawUpName() + (mode === 'follower' ? ' 的粉丝' : ' 的关注')
    };
    this.stack.pushPathByName('relations', p);
  }

  private openUpLiveRoom(): void {
    if (this.info === null || (this.info.liveRoomId ?? 0) <= 0) {
      return;
    }
    HeroTransition.clearPendingPlayerSource();
    Haptics.tap();
    const rid: number = this.info.liveRoomId ?? 0;
    const upName: string = this.rawUpName();
    const upFace: string = this.upFaceUrl();
    const p: PlayerRouteParam = {
      bvid: '',
      aid: rid,
      cid: rid,
      title: (this.info.liveTitle !== undefined && this.info.liveTitle !== '') ? this.info.liveTitle : (upName + ' 的直播间'),
      cover: (this.info.liveCover !== undefined && this.info.liveCover !== '') ? this.info.liveCover : upFace,
      ownerName: upName,
      ownerMid: this.param.mid,
      ownerFace: upFace,
      duration: 0,
      isLive: true,
      roomId: rid
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private titlePillMaxW(): number {
    const pad: number = resolvePagePad(this.winWidthVp);
    const hasKw: boolean = this.searchKeyword.trim() !== '';
    const rightReserve: number = hasKw
      ? (this.winWidthVp >= 560 ? 220 : 146)
      : (this.winWidthVp >= 560 ? 186 : 88);
    return Math.max(100, this.winWidthVp - pad * 2 - 40 - 10 - rightReserve);
  }

  private isSpaceImmersiveActive(): boolean {
    return this.upSpaceImmersive && this.hdsOn && this.materialQuality !== 'smooth';
  }

  private onSpaceImmersiveToggle(): void {
    if (!this.isSpaceImmersiveActive()) {
      this.mainTabsDocked = false;
    } else {
      this.syncDockedState(this.lastOuterY);
    }
  }

  private effectiveProfileH(): number {
    return resolveUpSpaceEffectiveProfileH(this.profileCardH);
  }

  private resolvedMainTabBarH(): number {
    return resolveUpSpaceMainTabBarH(this.mainTabBarH);
  }

  private upSpaceTitleH(): number {
    if (this.isSpaceImmersiveActive() && this.mainTabsDocked) {
      return this.topInset + 108;
    }
    return FloatingBarSpec.titleH(this.topInset, false);
  }

  private fullViewportHeight(): number {
    const baseH: number = this.outerViewportH > 200 ? this.outerViewportH : this.winHeightVp;
    return Math.max(360, baseH);
  }

  private tabPaneContentTopPad(): number {
    return resolveUpSpaceTabContentStartOffset(
      this.isSpaceImmersiveActive(),
      FloatingBarSpec.contentTopPad(this.topInset, false),
      this.mainTabBarH
    );
  }

  private scrollerForTab(tabId: string): Scroller | null {
    if (tabId === 'video') {
      return this.videoScroller;
    }
    if (tabId === 'dynamic') {
      return this.dynScroller;
    }
    if (tabId === 'article') {
      return this.articleScroller;
    }
    if (tabId === 'collection') {
      return this.collectionScroller;
    }
    return null;
  }

  private resetTabScroller(tabId: string): void {
    const scroller: Scroller | null = this.scrollerForTab(tabId);
    if (scroller === null) {
      return;
    }
    // 四个页签 List 均设置了 contentStartOffset，严禁调用 scrollTo({ yOffset: 0 }) 跳过起始偏移导致内容钻入资料卡/分栏条背后
    try {
      scroller.scrollEdge(Edge.Top);
    } catch (_e) {
    }
  }

  private resetInactiveTabScrollers(): void {
    const allIds: string[] = [];
    for (let i = 0; i < UP_MAIN_TABS.length; i++) {
      allIds.push(UP_MAIN_TABS[i].id);
    }
    const inactive: string[] = listInactiveUpSpaceTabIds(allIds, this.mainTab);
    for (let i = 0; i < inactive.length; i++) {
      this.resetTabScroller(inactive[i]);
    }
  }

  private syncDockedState(y: number): void {
    const trans: UpSpaceDockTransition = evaluateUpSpaceDockTransition(
      this.isSpaceImmersiveActive(),
      y,
      this.lastOuterY,
      this.profileCardH
    );
    if (trans.docked !== this.mainTabsDocked) {
      this.mainTabsDocked = trans.docked;
    }
    if (trans.shouldResetInactiveTabs) {
      this.resetInactiveTabScrollers();
    }
    this.lastOuterY = y;
    this.syncLocatePillVisibility();
  }

  private spacePillBg(selected: boolean, legacyBg: ResourceColor): ResourceColor {
    if (selected) {
      return this.accentRev >= 0 ? Tokens.accent : Tokens.accent;
    }
    if (this.isSpaceImmersiveActive()) {
      return Mat.floatingBg(this.hdsOn, false, this.themeDark, this.materialQuality);
    }
    return legacyBg;
  }

  private spacePillEffect(selected: boolean): BackgroundEffectOptions | undefined {
    if (!selected && this.isSpaceImmersiveActive()) {
      return Mat.floatingEffect(this.hdsOn, false, false, this.themeDark, this.materialQuality, this.glassStrength);
    }
    return undefined;
  }

  private spacePillBorder(selected: boolean, legacyBorder: BorderOptions): BorderOptions {
    if (selected) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    if (this.isSpaceImmersiveActive()) {
      return Mat.floatingBorder(this.hdsOn, false, this.themeDark, this.materialQuality, this.glassStrength);
    }
    return legacyBorder;
  }

  private spaceChipShadow(selected: boolean): ShadowOptions | undefined {
    if (!this.isSpaceImmersiveActive()) {
      return undefined;
    }
    if (selected) {
      const glow: ShadowOptions = { radius: 10, color: Tokens.accentGlow, offsetX: 0, offsetY: 2 };
      return glow;
    }
    const soft: ShadowOptions = {
      radius: 14,
      color: this.themeDark ? '#42000000' : '#161C2C4D',
      offsetX: 0,
      offsetY: 4
    };
    return soft;
  }

  private spacePillFg(selected: boolean, legacyFg: ResourceColor): ResourceColor {
    if (selected) {
      return Tokens.accentInk;
    }
    if (this.isSpaceImmersiveActive()) {
      return Mat.floatingFg(this.hdsOn, false, this.themeDark, this.materialQuality, this.glassStrength);
    }
    return legacyFg;
  }

  private spacePillSubFg(selected: boolean, legacyFg: ResourceColor): ResourceColor {
    if (selected) {
      return Tokens.accentInk;
    }
    if (this.isSpaceImmersiveActive()) {
      return Mat.floatingSubFg(this.hdsOn, false, this.themeDark, this.materialQuality, this.glassStrength);
    }
    return legacyFg;
  }

  private stickyPaneHeight(): number {
    const baseH: number = this.outerViewportH > 200 ? this.outerViewportH : this.winHeightVp;
    const topPad: number = FloatingBarSpec.contentTopPad(this.topInset, false);
    return Math.max(320, baseH - topPad);
  }

  @Builder
  remarkSheetBuilder() {
    Column({ space: 12 }) {
      Text('设置 UP 主本地备注')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      Text('原昵称：' + this.rawUpName() + '（UID ' + this.param.mid + '）')
        .fontSize(Tokens.fsCaption)
        .fontColor(Tokens.dim2)
        .width('100%')

      TextInput({ text: this.remarkDraft, placeholder: '输入备注名（留空则清除）...' })
        .width('100%')
        .height(42)
        .fontSize(Tokens.fsBody)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .padding({ left: 12, right: 12 })
        .onChange((v: string) => { this.remarkDraft = v; })

      Row() {
        Column({ space: 2 }) {
          Text('全局用备注替换原昵称')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.fg)
          Text('关闭时显示为「原昵称 (备注)」')
            .fontSize(11)
            .fontColor(Tokens.dim2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.replaceNameOn })
          .selectedColor(Tokens.accent)
          .onChange((v: boolean) => { this.replaceNameOn = v; })
      }
      .width('100%')
      .padding({ top: 4, bottom: 4 })

      Row({ space: 10 }) {
        if (this.localRemark !== '') {
          Text('清除备注')
            .fontSize(Tokens.fsBody)
            .fontColor(Tokens.err)
            .textAlign(TextAlign.Center)
            .layoutWeight(0.6)
            .padding({ top: 11, bottom: 11 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
            .onClick(() => {
              this.remarkDraft = '';
              this.saveRemark();
            })
        }
        Text('保存备注')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.accentInk)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .padding({ top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .onClick(() => { this.saveRemark(); })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 26 })
  }

  /** 顶部完全悬浮顶栏：右侧空白区承载空间搜索入口，点击无缝展开悬浮搜索输入胶囊；开启主页光感且下滑吸顶时承载四项分类实时反射光感与羽化模糊 */
  @Builder
  pageTopBar() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.isSpaceImmersiveActive() || this.topBarMaskStyle !== 'none') {
        TopGradientBlurBackdrop({
          maskHeightVp: this.upSpaceTitleH(),
          topInset: this.topInset,
          doubleRow: this.isSpaceImmersiveActive() && this.mainTabsDocked,
          immersive: false,
          forceFeathered: this.isSpaceImmersiveActive(),
          stickyScrolled: this.topBarScrolled || this.mainTabsDocked
        })
          .zIndex(0)
          .hitTestBehavior(HitTestMode.None)
      }

      Column({ space: 8 }) {
        if (this.searchActive) {
          Row({ space: 8 }) {
            GlassSymbolButton({
              symbol: $r('sys.symbol.chevron_left'),
              label: '关闭搜索',
              btnSize: 40,
              iconSize: 20,
              onTap: () => {
                this.closeSearchBar();
              }
            })

            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(15)
                .maxFontScale(1.15)
                .fontColor([Mat.floatingSubIcon(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength)])
                .flexShrink(0)
              TextInput({
                text: this.searchDraft,
                placeholder: this.searchPlaceholder(),
                controller: this.searchInputCtrl
              })
                .id('up_space_search_input')
                .layoutWeight(1)
                .height(38)
                .fontSize(Tokens.fsFoot)
                .placeholderFont({ size: Tokens.fsFoot })
                .maxFontScale(1.18)
                .padding({ left: 2, right: 2, top: 0, bottom: 0 })
                .fontColor(Mat.floatingFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
                .placeholderColor(Mat.floatingSubFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
                .backgroundColor(Color.Transparent)
                .enterKeyType(EnterKeyType.Search)
                .onChange((v: string) => {
                  this.searchDraft = v;
                  if (v === '' && this.searchKeyword !== '') {
                    this.applySearchKeyword('', false);
                  }
                })
                .onSubmit(() => {
                  Haptics.tap();
                  this.applySearchKeyword(this.searchDraft, true);
                })
              if (this.searchDraft !== '') {
                SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                  .fontSize(15)
                  .maxFontScale(1.15)
                  .fontColor([Mat.floatingSubIcon(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength)])
                  .accessibilityText('清空搜索')
                  .onClick(() => {
                    this.clearSearchKeyword();
                  })
              }
            }
            .layoutWeight(1)
            .height(40)
            .padding({ left: 12, right: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.floatingBg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
            .backgroundEffect(Mat.floatingEffect(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, false, this.themeDark, this.materialQuality, this.glassStrength))
            .border(Mat.floatingBorder(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
            .shadow(Mat.floatingShadow(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
            .systemMaterial(Mat.capsule(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
            .alignItems(VerticalAlign.Center)

            Row() {
              Text(this.searchDraft.trim() !== '' && this.searchDraft.trim() !== this.searchKeyword.trim() ? '搜索' : '取消')
                .fontSize(Tokens.fsFoot)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.searchDraft.trim() !== '' && this.searchDraft.trim() !== this.searchKeyword.trim()
                  ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                  : Mat.floatingFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
                .maxLines(1)
            }
            .height(40)
            .padding({ left: 13, right: 13 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.floatingBg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
            .backgroundEffect(Mat.floatingEffect(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, false, this.themeDark, this.materialQuality, this.glassStrength))
            .border(Mat.floatingBorder(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
            .shadow(Mat.floatingShadow(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
            .systemMaterial(Mat.capsule(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
            .alignItems(VerticalAlign.Center)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              if (this.searchDraft.trim() !== '' && this.searchDraft.trim() !== this.searchKeyword.trim()) {
                Haptics.tap();
                this.applySearchKeyword(this.searchDraft, true);
              } else {
                Haptics.soft();
                this.closeSearchBar();
              }
            })
          }
          .width('100%')
          .height(42)
          .hitTestBehavior(HitTestMode.Transparent)
          .alignItems(VerticalAlign.Center)
        } else {
          Row({ space: 10 }) {
            GlassSymbolButton({
              symbol: $r('sys.symbol.chevron_left'),
              label: '返回',
              btnSize: 40,
              iconSize: 20,
              onTap: () => {
                this.stack.pop();
              }
            })

            FloatingTitlePill({
              title: this.displayUpName(),
              subtitle: this.info !== null ? ('粉丝 ' + Format.count(this.info.follower)) : '',
              maxWidthVp: this.titlePillMaxW()
            })

            Blank()
              .hitTestBehavior(HitTestMode.None)

            // 右上角空白处放置空间搜索胶囊
            Row({ space: 5 }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(14.5)
                .maxFontScale(1.15)
                .fontColor([this.searchKeyword.trim() !== ''
                  ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                  : Mat.floatingSubIcon(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength)])
                .flexShrink(0)

              Text(this.searchKeyword.trim() !== ''
                ? this.searchKeyword.trim()
                : (this.winWidthVp >= 560 ? '搜索投稿/专栏/合集' : '搜索'))
                .fontSize(Tokens.fsFoot)
                .maxFontScale(1.15)
                .fontWeight(this.searchKeyword.trim() !== '' ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.searchKeyword.trim() !== ''
                  ? Mat.floatingFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength)
                  : Mat.floatingSubFg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({
                  maxWidth: this.searchKeyword.trim() !== ''
                    ? (this.winWidthVp >= 560 ? 150 : 80)
                    : (this.winWidthVp >= 560 ? 140 : 40)
                })

              if (this.searchKeyword.trim() !== '') {
                SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                  .fontSize(14)
                  .fontColor([Mat.floatingSubIcon(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength)])
                  .flexShrink(0)
                  .accessibilityText('清除搜索')
                  .onClick(() => {
                    this.clearSearchKeyword();
                  })
              }
            }
            .height(40)
            .padding({ left: 12, right: this.searchKeyword.trim() !== '' ? 10 : 13 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.floatingBg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
            .backgroundEffect(Mat.floatingEffect(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, false, this.themeDark, this.materialQuality, this.glassStrength))
            .border(Mat.floatingBorder(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
            .shadow(Mat.floatingShadow(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
            .systemMaterial(Mat.capsule(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
            .alignItems(VerticalAlign.Center)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .accessibilityText('搜索该 UP 主内容')
            .onClick(() => {
              this.openSearchBar();
            })
          }
          .width('100%')
          .height(42)
          .hitTestBehavior(HitTestMode.Transparent)
          .alignItems(VerticalAlign.Center)
        }

        // 下滑吸顶态：四项分类按钮移交至原生 NavDestination.title 作用域，激活 API 26 硬件实时反射光感
        if (this.isSpaceImmersiveActive() && this.mainTabsDocked) {
          Row() {
            SlidingSegment({
              options: UP_MAIN_TABS,
              selected: this.mainTab,
              dragProgress: this.tabDragProgress,
              compact: true,
              floatingGlass: true,
              ignoreTopBarRegion: true,
              inMaterialScope: true,
              equalWidth: this.winWidthVp < 540,
              onSelect: (id: string) => {
                this.selectMainTab(id);
              }
            })
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Start)
      .alignItems(HorizontalAlign.Start)
      .padding({
        left: resolvePagePad(this.winWidthVp),
        right: resolvePagePad(this.winWidthVp) + this.titleBtnRightReserveVp,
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
  }

  private resolveVideoList(mode: string): VideoCardItem[] {
    if (mode === 'filter') {
      return this.filteredVideosByKeyword(this.videoFilterItems);
    }
    if (mode === 'colDetail') {
      return this.filteredVideosByKeyword(this.colDetailVideos);
    }
    return this.videos;
  }

  private resolveVideoKeyPrefix(mode: string): string {
    if (mode === 'filter') {
      return 'vf_' + (this.videoCollectionFilter !== null ? String(this.videoCollectionFilter.id) : '0');
    }
    if (mode === 'colDetail') {
      return 'cd_' + (this.activeCollection !== null ? String(this.activeCollection.id) : '0');
    }
    return 'upv';
  }

  private resolveVideoDataSource(mode: string): ArrayDataSource<UpVideoRowEntry> {
    if (mode === 'filter') {
      return this.upFilterVideoRowsDs;
    }
    if (mode === 'colDetail') {
      return this.upColDetailRowsDs;
    }
    return this.upVideoRowsDs;
  }

  /** 虚拟化视频网格/单列行渲染（LazyForEach + @Reusable VideoCardView，仅构建视口附近卡片） */
  @Builder
  videoListContent(mode: string, attachPlaylist: boolean) {
    LazyForEach(this.resolveVideoDataSource(mode), (row: UpVideoRowEntry) => {
      ListItem() {
        if (row.cols <= 1 && row.items.length > 0) {
          VideoCardView({
            item: row.items[0],
            columns: 1,
            flatContinuous: this.upVideoListBox().flatContinuous,
            flatPadH: this.upVideoListBox().flatPadH,
            flatPadV: this.upVideoListBox().flatPadV,
            entered: true,
            showWatchProgress: attachPlaylist,
            isPlayingHighlight: this.isCardPlayingHighlight(row.items[0]),
            onOpen: (v: VideoCardItem) => {
              if (attachPlaylist) {
                const list: VideoCardItem[] = this.resolveVideoList(mode);
                const flatIdx: number = list.findIndex((x: VideoCardItem) => x.id === v.id);
                const plTitle: string = mode === 'colDetail'
                  ? (this.activeCollection !== null ? this.activeCollection.title : '合集列表')
                  : (this.videoCollectionFilter !== null ? this.videoCollectionFilter.title : '合集列表');
                this.openVideoItem(v, list, flatIdx >= 0 ? flatIdx : row.startIndex, plTitle);
              } else {
                this.openVideoItem(v);
              }
            }
          })
            .reuseId(this.upVideoListBox().flatContinuous ? 'up_video_card_1col_flat' : 'up_video_card_1col')
        } else {
          Row({ space: this.upVideoListBox().laneGutter }) {
            ForEach(row.items, (item: VideoCardItem, cIdx: number) => {
              Column() {
                VideoCardView({
                  item: item,
                  columns: 1,
                  compactList: this.winWidthVp < 760,
                  flatContinuous: this.upVideoListBox().flatContinuous,
                  flatPadH: this.upVideoListBox().flatPadH,
                  flatPadV: this.upVideoListBox().flatPadV,
                  entered: true,
                  showWatchProgress: attachPlaylist,
                  isPlayingHighlight: this.isCardPlayingHighlight(item),
                  onOpen: (v: VideoCardItem) => {
                    if (attachPlaylist) {
                      const list: VideoCardItem[] = this.resolveVideoList(mode);
                      const flatIdx: number = list.findIndex((x: VideoCardItem) => x.id === v.id);
                      const plTitle: string = mode === 'colDetail'
                        ? (this.activeCollection !== null ? this.activeCollection.title : '合集列表')
                        : (this.videoCollectionFilter !== null ? this.videoCollectionFilter.title : '合集列表');
                      this.openVideoItem(v, list, flatIdx >= 0 ? flatIdx : (row.startIndex + cIdx), plTitle);
                    } else {
                      this.openVideoItem(v);
                    }
                  }
                })
                  .reuseId(this.upVideoListBox().flatContinuous ? 'up_video_card_grid_flat' : 'up_video_card_grid')
              }
              .layoutWeight(1)
            }, (item: VideoCardItem) => this.resolveVideoKeyPrefix(mode) + '_' + item.bvid + '_' + item.id)
            if (row.items.length < row.cols) {
              Blank().layoutWeight(row.cols - row.items.length)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        }
      }
    }, (row: UpVideoRowEntry) => row.key)
  }

  /** 页签 0：视频（含原搜索框位置的合集快捷筛选胶囊 + 排序条） */
  @Builder
  videoTabPane() {
    List({ space: this.upVideoListBox().listSpace, scroller: this.videoScroller }) {
      // 原搜索框位置：横向合集快捷筛选胶囊（全部视频 + 各个合集/列表）
      if (this.collections.length > 0) {
        ListItem() {
          Scroll() {
            Row({ space: 7 }) {
              Text('全部视频')
                .fontSize(12)
                .fontWeight(this.videoCollectionFilter === null ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.spacePillFg(this.videoCollectionFilter === null, Tokens.dim))
                .padding({ left: 11, right: 11, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.spacePillBg(this.videoCollectionFilter === null, Tokens.surface2))
                .backgroundEffect(this.spacePillEffect(this.videoCollectionFilter === null))
                .border(this.spacePillBorder(this.videoCollectionFilter === null, { width: 0, color: Color.Transparent }))
                .shadow(this.spaceChipShadow(this.videoCollectionFilter === null))
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.selectVideoCollectionFilter(null);
                })

              ForEach(this.prioritizedCollections(this.collections), (col: UpCollectionItem) => {
                Row({ space: 4 }) {
                  if (this.isLiveReplayCol(col)) {
                    SymbolGlyph($r('sys.symbol.play_video'))
                      .fontSize(11)
                      .fontColor([this.spacePillFg(
                        this.videoCollectionFilter !== null &&
                          this.videoCollectionFilter.id === col.id &&
                          this.videoCollectionFilter.kind === col.kind,
                        this.accentRev >= 0 ? Tokens.accent : Tokens.accent
                      )])
                      .flexShrink(0)
                  }
                  Text(col.title)
                    .fontSize(12)
                    .fontWeight(this.videoCollectionFilter !== null &&
                      this.videoCollectionFilter.id === col.id &&
                      this.videoCollectionFilter.kind === col.kind
                      ? FontWeight.Bold : (this.isLiveReplayCol(col) ? FontWeight.Medium : FontWeight.Normal))
                    .fontColor(this.spacePillFg(
                      this.videoCollectionFilter !== null &&
                        this.videoCollectionFilter.id === col.id &&
                        this.videoCollectionFilter.kind === col.kind,
                      this.isLiveReplayCol(col) ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent) : Tokens.fg
                    ))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: 148 })
                  if (col.total > 0) {
                    Text(String(col.total))
                      .fontSize(10.5)
                      .fontColor(this.spacePillSubFg(
                        this.videoCollectionFilter !== null &&
                          this.videoCollectionFilter.id === col.id &&
                          this.videoCollectionFilter.kind === col.kind,
                        Tokens.dim2
                      ))
                      .opacity(0.85)
                  }
                }
                .padding({ left: 11, right: 11, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.spacePillBg(
                  this.videoCollectionFilter !== null &&
                    this.videoCollectionFilter.id === col.id &&
                    this.videoCollectionFilter.kind === col.kind,
                  this.isLiveReplayCol(col) ? Tokens.accentSoft : Mat.cardBg(this.hdsOn)
                ))
                .backgroundEffect(this.spacePillEffect(
                  this.videoCollectionFilter !== null &&
                    this.videoCollectionFilter.id === col.id &&
                    this.videoCollectionFilter.kind === col.kind
                ))
                .border(this.spacePillBorder(
                  this.videoCollectionFilter !== null &&
                    this.videoCollectionFilter.id === col.id &&
                    this.videoCollectionFilter.kind === col.kind,
                  this.isLiveReplayCol(col) ? { width: 0.5, color: Tokens.accentTintBorder } : Mat.cardBorder(this.hdsOn)
                ))
                .shadow(this.spaceChipShadow(
                  this.videoCollectionFilter !== null &&
                    this.videoCollectionFilter.id === col.id &&
                    this.videoCollectionFilter.kind === col.kind
                ))
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.selectVideoCollectionFilter(col);
                })
              }, (col: UpCollectionItem) => 'vchip_' + col.kind + '_' + col.id)

              if (this.collections.length > 3 || this.collectionsHasMore) {
                Row({ space: 2 }) {
                  Text('全部合集·系列')
                    .fontSize(11.5)
                    .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(10.5)
                    .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
                }
                .padding({ left: 10, right: 9, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.spacePillBg(false, Tokens.accentSoft))
                .backgroundEffect(this.spacePillEffect(false))
                .border(this.spacePillBorder(false, { width: 0, color: Color.Transparent }))
                .shadow(this.spaceChipShadow(false))
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tap();
                  this.selectMainTab('collection');
                })
              }
            }
            .padding(this.isSpaceImmersiveActive()
              ? { top: 2, bottom: 6, left: 2, right: 2 }
              : {
                  left: this.upVideoListBox().headerPadH,
                  right: this.upVideoListBox().headerPadH,
                  top: this.upVideoListBox().continuous ? 4 : 0,
                  bottom: this.upVideoListBox().continuous ? 8 : 0
                })
          }
          .width('100%')
          .margin(this.isSpaceImmersiveActive() ? { top: -2, bottom: -4 } : 0)
          .scrollable(ScrollDirection.Horizontal)
          .align(Alignment.Start)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .nestedScroll({
            scrollForward: NestedScrollMode.SELF_ONLY,
            scrollBackward: NestedScrollMode.SELF_ONLY
          })
        }
      }

      // 排序与数量栏
      if (this.videoCollectionFilter === null) {
        ListItem() {
          Row({ space: 8 }) {
            Row() {
              SlidingSegment({
                options: UP_SORT_TABS,
                selected: this.sortBy,
                compact: true,
                scrollable: true,
                sizePreset: this.winWidthVp < 360 ? 'compact' : '',
                floatingGlass: this.isSpaceImmersiveActive(),
                ignoreTopBarRegion: true,
                inMaterialScope: false,
                onSelect: (id: string) => {
                  this.sortBy = id;
                  void this.loadVideos(true);
                }
              })
            }
            .layoutWeight(1)
            .constraintSize({ minWidth: 0 })
            if (this.videosTotalCount > 0) {
              Text('共 ' + this.videosTotalCount + ' 稿')
                .fontSize(11.5)
                .maxFontScale(1.15)
                .maxLines(1)
                .fontColor(Tokens.dim2)
                .flexShrink(0)
            }
          }
          .width('100%')
          .padding(this.upVideoListBox().continuous
            ? { left: this.upVideoListBox().headerPadH, right: this.upVideoListBox().headerPadH, top: 4, bottom: 8 }
            : 0)
          .alignItems(VerticalAlign.Center)
        }

        if (this.loading && this.videos.length === 0) {
          ListItem() {
            Column() {
              LoadingProgress().width(30).height(30).color(Tokens.accent)
            }
            .width('100%')
            .padding({ top: 56, bottom: 56 })
            .alignItems(HorizontalAlign.Center)
          }
        } else if (this.videos.length === 0) {
          ListItem() {
            EmptyStateView({
              symbol: $r('sys.symbol.play_video'),
              title: this.searchKeyword.trim() !== '' ? ('未找到「' + this.searchKeyword.trim() + '」相关视频') : '暂无投稿视频',
              actionLabel: this.searchKeyword.trim() !== '' ? '清除搜索' : '',
              onAction: () => {
                this.clearSearchKeyword();
              }
            })
          }
        } else {
          if (this.videosHasPrev) {
            ListItem() {
              UpSpaceCursorLoadPrevBar({
                loading: this.videosLoadingPrev,
                immersiveActive: this.isSpaceImmersiveActive(),
                continuous: this.upVideoListBox().continuous,
                headerPadH: this.upVideoListBox().headerPadH,
                onLoadPrev: () => {
                  void this.loadPrevCursorVideos();
                },
                onBackLatest: () => {
                  this.resetBackToLatestVideos();
                }
              })
            }
          }

          this.videoListContent('all', false)

          ListItem() {
            if (this.videosLoadingMore) {
              Row({ space: 6 }) {
                LoadingProgress().width(16).height(16).color(Tokens.accent)
                Text('正在加载更多...')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .padding({ top: 8, bottom: 4 })
            } else if (this.videosHasMore) {
              Row() {
                Text('上拉自动加载更多投稿')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    void this.loadVideos(false);
                  })
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 6 })
              .onVisibleAreaChange([0.05, 0.5], (isExpanding: boolean, currentRatio: number) => {
                if (isExpanding && currentRatio >= 0.05) {
                  this.maybeAutoLoadTab('video');
                }
              })
            } else if (this.videos.length > 0) {
              Row() {
                Text('已加载全部投稿')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 10, bottom: 4 })
            }
          }
        }
      } else {
        // 已选中具体合集快捷筛选
        ListItem() {
          Row({ space: 6 }) {
            Row() {
              SlidingSegment({
                options: this.videoCollectionFilter.kind === 'series' ? UP_SERIES_ORDER_TABS : UP_COLLECTION_ORDER_TABS,
                selected: this.videoFilterOrder,
                compact: true,
                scrollable: true,
                sizePreset: this.winWidthVp < 360 ? 'compact' : '',
                floatingGlass: this.isSpaceImmersiveActive(),
                ignoreTopBarRegion: true,
                inMaterialScope: false,
                onSelect: (id: string) => {
                  if (this.videoFilterOrder !== id) {
                    this.videoFilterOrder = id;
                    void this.loadVideoFilterCollection(true);
                  }
                }
              })
            }
            .layoutWeight(1)
            .constraintSize({ minWidth: 0 })
            if (canSubscribeUpCollection(this.videoCollectionFilter.kind, this.videoCollectionFilter.id)) {
              Row({ space: 4 }) {
                if (this.videoFilterSubPending) {
                  LoadingProgress()
                    .width(11)
                    .height(11)
                    .color(this.videoFilterSubscribed ? Tokens.dim : Tokens.accentInk)
                } else {
                  SymbolGlyph(this.videoFilterSubscribed ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus'))
                    .fontSize(11)
                    .maxFontScale(1.12)
                    .fontColor([this.videoFilterSubscribed ? Tokens.dim : Tokens.accentInk])
                }
                Text(formatSeasonSubscribeLabel(this.videoFilterSubscribed, true))
                  .fontSize(11.5)
                  .maxFontScale(1.15)
                  .maxLines(1)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.videoFilterSubscribed ? Tokens.dim : Tokens.accentInk)
              }
              .id('upspace_filter_season_sub_btn')
              .accessibilityText(this.videoFilterSubscribed ? '取消订阅合集' : '订阅关注合集')
              .padding({ left: 9, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.videoFilterSubscribed
                ? this.spacePillBg(false, Tokens.surface2)
                : (this.accentRev >= 0 ? Tokens.accent : Tokens.accent))
              .border(this.videoFilterSubscribed
                ? { width: 0.5, color: Tokens.line }
                : { width: 0, color: Color.Transparent })
              .flexShrink(0)
              .opacity(this.videoFilterSubPending ? 0.72 : 1)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.toggleUpSeasonSubscribe('filter');
              })
            }
            if (this.filteredVideosByKeyword(this.videoFilterItems).length > 0) {
              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.play_fill'))
                  .fontSize(11)
                  .maxFontScale(1.12)
                  .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
                Text('连播')
                  .fontSize(11.5)
                  .maxFontScale(1.15)
                  .maxLines(1)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
              }
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.spacePillBg(false, Tokens.accentSoft))
              .backgroundEffect(this.spacePillEffect(false))
              .border(this.spacePillBorder(false, { width: 0, color: Color.Transparent }))
              .shadow(this.spaceChipShadow(false))
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                const list: VideoCardItem[] = this.filteredVideosByKeyword(this.videoFilterItems);
                if (list.length > 0) {
                  Haptics.tap();
                  this.openVideoItem(list[0], list, 0);
                }
              })
            }
            Text('共 ' + (this.videoFilterTotal > 0 ? this.videoFilterTotal : this.videoCollectionFilter.total) + ' 集')
              .fontSize(11.5)
              .maxFontScale(1.15)
              .maxLines(1)
              .fontColor(Tokens.dim2)
              .flexShrink(0)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }

        if (this.videoFilterLoading && this.videoFilterItems.length === 0) {
          ListItem() {
            Column() {
              LoadingProgress().width(30).height(30).color(Tokens.accent)
            }
            .width('100%')
            .padding({ top: 56, bottom: 56 })
            .alignItems(HorizontalAlign.Center)
          }
        } else if (this.filteredVideosByKeyword(this.videoFilterItems).length === 0) {
          ListItem() {
            EmptyStateView({
              symbol: $r('sys.symbol.rectangle_stack'),
              title: this.searchKeyword.trim() !== ''
                ? ('该合集内未找到「' + this.searchKeyword.trim() + '」')
                : '该合集暂无可展示视频',
              actionLabel: this.searchKeyword.trim() !== '' ? '清除搜索' : '返回全部视频',
              onAction: () => {
                if (this.searchKeyword.trim() !== '') {
                  this.clearSearchKeyword();
                } else {
                  this.selectVideoCollectionFilter(null);
                }
              }
            })
          }
        } else {
          this.videoListContent('filter', true)

          ListItem() {
            if (this.videoFilterLoadingMore) {
              Row({ space: 6 }) {
                LoadingProgress().width(16).height(16).color(Tokens.accent)
                Text('正在加载更多...')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 8, bottom: 4 })
            } else if (this.videoFilterHasMore) {
              Row() {
                Text('上拉自动加载更多视频')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    void this.loadVideoFilterCollection(false);
                  })
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 6 })
              .onVisibleAreaChange([0.05, 0.5], (isExpanding: boolean, currentRatio: number) => {
                if (isExpanding && currentRatio >= 0.05) {
                  this.maybeAutoLoadTab('video');
                }
              })
            } else {
              Row() {
                Text('已加载该合集全部视频')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 10, bottom: 4 })
            }
          }
        }
      }

    }
    .width('100%')
    .height('100%')
    .padding({ left: this.upVideoListBox().outerPadH, right: this.upVideoListBox().outerPadH })
    .contentStartOffset(this.tabPaneContentTopPad())
    .contentEndOffset(this.tabBottomSafeHeight())
    .cachedCount(6)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
    .nestedScroll({
      scrollForward: NestedScrollMode.PARENT_FIRST,
      scrollBackward: NestedScrollMode.SELF_FIRST
    })
    .onWillScroll((_scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
      if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
        return { offsetRemain: 0 };
      }
      return undefined;
    })
    .onSizeChange((_oldVal: SizeOptions, newVal: SizeOptions) => {
      const h: number = Number(newVal.height ?? 0);
      if (Number.isFinite(h) && h > 0) {
        this.videoViewH = h;
      }
    })
    .onScrollIndex((start: number, end: number) => {
      this.playingCtrl.videoVisibleStart = start;
      this.playingCtrl.videoVisibleEnd = end;
      this.syncLocatePillVisibility();
    })
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        this.playingCtrl.userTouchedVideoList = true;
        this.playingCtrl.clearTimers();
      }
    })
    .onReachEnd(() => {
      this.maybeAutoLoadTab('video');
    })
  }

  /** 页签 1：动态 */
  @Builder
  dynamicTabPane() {
    List({ space: this.upSingleListBox().listSpace, scroller: this.dynScroller }) {
      if (this.dynLoading && this.dynamics.length === 0) {
        ListItem() {
          Column() {
            LoadingProgress().width(30).height(30).color(Tokens.accent)
          }
          .width('100%')
          .padding({ top: 56, bottom: 56 })
          .alignItems(HorizontalAlign.Center)
        }
      } else if (this.filteredDynamics().length === 0) {
        ListItem() {
          EmptyStateView({
            symbol: $r('sys.symbol.bolt'),
            title: this.searchKeyword.trim() !== ''
              ? ('未找到「' + this.searchKeyword.trim() + '」相关动态')
              : (this.dynFilteredAll ? '当前动态已被过滤规则隐藏' : '暂无动态内容'),
            desc: (this.searchKeyword.trim() === '' && this.dynFilteredAll)
              ? '可在「设置 → 动态与评论」中调整带货或软广过滤规则'
              : '',
            actionLabel: this.searchKeyword.trim() !== ''
              ? '清除搜索'
              : (this.dynFilteredAll && this.dynHasMore ? '继续加载更多' : ''),
            onAction: () => {
              if (this.searchKeyword.trim() !== '') {
                this.clearSearchKeyword();
              } else if (this.dynFilteredAll && this.dynHasMore) {
                void this.loadDynamics(false);
              }
            }
          })
        }
      } else {
        LazyForEach(this.upDynDs, (d: DynamicFeedItem) => {
          ListItem() {
            Column() {
              Column({ space: 8 }) {
                Row({ space: 8 }) {
                  VerifiedAvatarView({
                    srcUrl: d.authorFace !== '' ? d.authorFace : this.upFaceUrl(),
                    avatarSize: 34,
                    officialVerify: d.authorOfficialVerify !== undefined
                      ? d.authorOfficialVerify
                      : (this.info !== null ? (this.info.officialVerify ?? -1) : -1)
                  })
                  Column({ space: 2 }) {
                    Text(d.authorName !== '' ? d.authorName : this.param.name)
                      .fontSize(Tokens.fsFoot)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                    Text(this.resolvedDynPubLine(d))
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  if (this.chargeVideoRev >= 0 && ChargeContentLabel.isDynamicChargeOnly(d) &&
                    !(d.videoCover !== '' && d.videoTitle !== '')) {
                    ChargeInlineBadge({ compact: true })
                  }
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(13)
                    .fontColor([Tokens.dim2])
                }
                .width('100%')

                if (d.text !== '') {
                  RichEmoteText({
                    content: d.text,
                    fontSizeVal: Tokens.fsBody,
                    fontColorVal: Tokens.fg,
                    lineHeightVal: 20,
                    maxLinesVal: 4,
                    enableLinks: true,
                    jumpLinks: d.jumpLinks ?? [],
                    onLinkClick: (link: CommentJumpLink) => {
                      this.openDynLink(link);
                    }
                  })
                }

                if (d.videoCover !== '' && d.videoTitle !== '') {
                  Row({ space: 10 }) {
                    Stack({ alignContent: Alignment.TopStart }) {
                      Image(d.videoCover)
                        .width(108)
                        .height(64)
                        .borderRadius(Tokens.rSm)
                        .objectFit(ImageFit.Cover)
                      if (this.chargeVideoRev >= 0 && ChargeContentLabel.isDynamicChargeOnly(d)) {
                        ChargeCoverBadge({ compact: true })
                          .position({ x: 4, y: 4 })
                      }
                    }
                    .flexShrink(0)
                    Text(d.videoTitle)
                      .fontSize(Tokens.fsFoot)
                      .fontColor(Tokens.fg)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .padding(8)
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(Tokens.surface2)
                } else if (this.hasDynPgc(d)) {
                  Row({ space: 10 }) {
                    Stack({ alignContent: Alignment.TopStart }) {
                      Image((d.pgcCover !== undefined && d.pgcCover !== '') ? d.pgcCover : d.authorFace)
                        .width(108)
                        .height(64)
                        .borderRadius(Tokens.rSm)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface3)
                      Text((d.pgcBadge !== undefined && d.pgcBadge !== '') ? d.pgcBadge : '追剧')
                        .fontSize(9)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(Tokens.accentInk)
                        .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accent)
                        .margin(4)
                    }
                    .flexShrink(0)
                    Text((d.pgcTitle !== undefined && d.pgcTitle !== '') ? d.pgcTitle : (d.text !== '' ? d.text : d.authorName))
                      .fontSize(Tokens.fsFoot)
                      .fontColor(Tokens.fg)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .padding(8)
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => {
                    this.openDynBangumi(d);
                  })
                } else if (d.images.length > 0) {
                  Row({ space: 6 }) {
                    ForEach(d.images.slice(0, 3), (img: string, idx: number) => {
                      Stack({ alignContent: Alignment.Center }) {
                        Image(img)
                          .id('hl_up_img_' + d.id + '_' + idx)
                          .width(86)
                          .height(86)
                          .borderRadius(Tokens.rSm)
                          .objectFit(ImageFit.Cover)
                          .backgroundColor(Tokens.surface2)
                        if (d.images.length > 3 && idx === 2) {
                          Stack({ alignContent: Alignment.Center }) {
                            Text('+' + (d.images.length - 3))
                              .fontSize(13)
                              .fontWeight(FontWeight.Bold)
                              .fontColor('#FFFFFF')
                          }
                          .width(86)
                          .height(86)
                          .borderRadius(Tokens.rSm)
                          .backgroundColor('#80000000')
                        }
                      }
                      .width(86)
                      .height(86)
                      .onClick(() => {
                        Haptics.tap();
                        if (d.images.length === 1) {
                          HeroTransition.openBigImage(
                            this.getUIContext(),
                            d.images[0],
                            'hl_up_img_' + d.id + '_0',
                            Tokens.rSm
                          );
                        } else {
                          const nodeIds: string[] = [];
                          const maxShown: number = Math.min(3, d.images.length);
                          for (let k = 0; k < maxShown; k++) {
                            nodeIds.push('hl_up_img_' + d.id + '_' + k);
                          }
                          HeroTransition.openBigImageGallery(
                            this.getUIContext(),
                            d.images,
                            idx,
                            nodeIds,
                            Tokens.rSm
                          );
                        }
                      })
                    }, (img: string, idx: number) => d.id + '_uimg_' + idx)
                  }
                  .width('100%')
                }

                if (d.origAuthorName !== '' || d.origText !== '' || d.origVideoTitle !== '' || d.origItem !== undefined) {
                  Column({ space: 6 }) {
                    if (d.origAuthorName !== '' || this.canOpenOrigDetail(d)) {
                      Row({ space: 4 }) {
                        if (d.origAuthorName !== '') {
                          Text('@' + (d.origItem !== undefined && d.origItem.authorMid > 0
                            ? PrefsStore.formatUpName(d.origItem.authorMid, d.origItem.authorName !== '' ? d.origItem.authorName : d.origAuthorName)
                            : d.origAuthorName))
                            .fontSize(Tokens.fsCaption)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.accent)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .constraintSize({ maxWidth: '72%' })
                            .padding({ top: 1, bottom: 1, right: 6 })
                            .onClick(() => {
                              this.openOrigAuthor(d);
                            })
                        }
                        Blank()
                        if (this.canOpenOrigDetail(d)) {
                          Row({ space: 1 }) {
                            Text('原动态')
                              .fontSize(10.5)
                              .fontColor(Tokens.dim2)
                            SymbolGlyph($r('sys.symbol.chevron_right'))
                              .fontSize(10)
                              .fontColor([Tokens.dim2])
                          }
                        }
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)
                    }
                    if (d.origText !== '') {
                      RichEmoteText({
                        content: d.origText,
                        fontSizeVal: Tokens.fsFoot,
                        fontColorVal: Tokens.dim,
                        lineHeightVal: 19,
                        maxLinesVal: 3,
                        enableLinks: true,
                        jumpLinks: d.origItem !== undefined ? (d.origItem.jumpLinks ?? []) : [],
                        onLinkClick: (link: CommentJumpLink) => {
                          this.openDynLink(link);
                        }
                      })
                    }
                    if (d.origVideoCover !== '' && d.origVideoTitle !== '') {
                      Row({ space: 8 }) {
                        Image(d.origVideoCover)
                          .width(92)
                          .height(54)
                          .borderRadius(Tokens.rSm)
                          .objectFit(ImageFit.Cover)
                        Text(d.origVideoTitle)
                          .fontSize(Tokens.fsFoot)
                          .fontColor(Tokens.fg)
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1)
                      }
                      .width('100%')
                      .onClick(() => {
                        this.openDynVideo(
                          d.origVideoBvid,
                          d.origItem !== undefined ? d.origItem.videoAid : 0,
                          d.origVideoTitle,
                          d.origVideoCover,
                          d.origAuthorName,
                          d.origItem !== undefined ? d.origItem.authorMid : 0,
                          d.origItem !== undefined ? d.origItem.authorFace : ''
                        );
                      })
                    } else if (d.origItem !== undefined && this.hasDynPgc(d.origItem)) {
                      Row({ space: 8 }) {
                        Stack({ alignContent: Alignment.TopStart }) {
                          Image((d.origItem.pgcCover !== undefined && d.origItem.pgcCover !== '')
                            ? d.origItem.pgcCover
                            : d.origItem.authorFace)
                            .width(92)
                            .height(54)
                            .borderRadius(Tokens.rSm)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(Tokens.surface3)
                          Text((d.origItem.pgcBadge !== undefined && d.origItem.pgcBadge !== '') ? d.origItem.pgcBadge : '追剧')
                            .fontSize(8.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(Tokens.accentInk)
                            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor(Tokens.accent)
                            .margin(3)
                        }
                        .flexShrink(0)
                        Text((d.origItem.pgcTitle !== undefined && d.origItem.pgcTitle !== '')
                          ? d.origItem.pgcTitle
                          : (d.origItem.text !== '' ? d.origItem.text : d.origAuthorName))
                          .fontSize(Tokens.fsFoot)
                          .fontColor(Tokens.fg)
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1)
                      }
                      .width('100%')
                      .onClick(() => {
                        if (d.origItem !== undefined) {
                          this.openDynBangumi(d.origItem);
                        }
                      })
                    } else if (d.origItem !== undefined && (d.origItem.liveRoomId ?? 0) > 0) {
                      Row({ space: 8 }) {
                        Image((d.origItem.liveCover !== undefined && d.origItem.liveCover !== '')
                          ? d.origItem.liveCover
                          : d.origItem.authorFace)
                          .width(92)
                          .height(54)
                          .borderRadius(Tokens.rSm)
                          .objectFit(ImageFit.Cover)
                          .backgroundColor(Tokens.surface3)
                        Column({ space: 3 }) {
                          Text((d.origItem.liveStatus ?? 1) === 1 ? '直播中' : '未开播')
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor((d.origItem.liveStatus ?? 1) === 1 ? Tokens.accent : '#99000000')
                          Text((d.origItem.liveTitle !== undefined && d.origItem.liveTitle !== '')
                            ? d.origItem.liveTitle
                            : (d.origAuthorName + ' 的直播间'))
                            .fontSize(Tokens.fsFoot)
                            .fontColor(Tokens.fg)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                        .layoutWeight(1)
                        .alignItems(HorizontalAlign.Start)
                      }
                      .width('100%')
                      .onClick(() => {
                        if (d.origItem !== undefined) {
                          this.openDynLive(
                            d.origItem.liveRoomId ?? 0,
                            d.origItem.liveTitle ?? '',
                            d.origItem.liveCover ?? '',
                            d.origItem.authorName !== '' ? d.origItem.authorName : d.origAuthorName,
                            d.origItem.authorMid,
                            d.origItem.authorFace
                          );
                        }
                      })
                    } else if (d.origItem !== undefined && d.origItem.images.length === 1) {
                      Image(d.origItem.images[0])
                        .id('hl_up_oimg_' + d.id + '_0')
                        .width('100%')
                        .constraintSize({ maxHeight: 190 })
                        .borderRadius(Tokens.rSm)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface3)
                        .onClick(() => {
                          if (d.origItem !== undefined && d.origItem.images.length > 0) {
                            Haptics.tap();
                            HeroTransition.openBigImage(
                              this.getUIContext(),
                              d.origItem.images[0],
                              'hl_up_oimg_' + d.id + '_0',
                              Tokens.rSm
                            );
                          }
                        })
                    } else if (d.origItem !== undefined && d.origItem.images.length > 1) {
                      Row({ space: 6 }) {
                        ForEach(d.origItem.images.slice(0, 3), (img: string, idx: number) => {
                          Stack({ alignContent: Alignment.Center }) {
                            Image(img)
                              .id('hl_up_oimg_' + d.id + '_' + idx)
                              .width('100%')
                              .aspectRatio(1)
                              .borderRadius(Tokens.rSm)
                              .objectFit(ImageFit.Cover)
                              .backgroundColor(Tokens.surface3)
                            if (d.origItem !== undefined && d.origItem.images.length > 3 && idx === 2) {
                              Stack({ alignContent: Alignment.Center }) {
                                Text('+' + (d.origItem.images.length - 3))
                                  .fontSize(13)
                                  .fontWeight(FontWeight.Bold)
                                  .fontColor('#FFFFFF')
                              }
                              .width('100%')
                              .aspectRatio(1)
                              .borderRadius(Tokens.rSm)
                              .backgroundColor('#80000000')
                            }
                          }
                          .layoutWeight(1)
                          .onClick(() => {
                            if (d.origItem !== undefined && d.origItem.images.length > 0) {
                              Haptics.tap();
                              const nodeIds: string[] = [];
                              const maxShown: number = Math.min(3, d.origItem.images.length);
                              for (let k = 0; k < maxShown; k++) {
                                nodeIds.push('hl_up_oimg_' + d.id + '_' + k);
                              }
                              HeroTransition.openBigImageGallery(
                                this.getUIContext(),
                                d.origItem.images,
                                idx,
                                nodeIds,
                                Tokens.rSm
                              );
                            }
                          })
                        }, (img: string, idx: number) => d.id + '_uoimg_' + idx + '_' + img)
                        if (d.origItem.images.length === 2) {
                          Blank().layoutWeight(1)
                        }
                      }
                      .width('100%')
                    }
                  }
                  .width('100%')
                  .padding(10)
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(Tokens.surface2)
                  .alignItems(HorizontalAlign.Start)
                  .clickEffect(this.canOpenOrigDetail(d) ? { level: ClickEffectLevel.LIGHT, scale: 0.985 } : null)
                  .onClick(() => {
                    if (this.canOpenOrigDetail(d) && d.origItem !== undefined) {
                      this.openDynamicDetail(d.origItem);
                    } else {
                      this.openDynamicDetail(d);
                    }
                  })
                }

                if (d.reserve !== undefined) {
                  DynamicReserveCard({
                    reserve: d.reserve,
                    compact: true,
                    authorName: d.authorName !== '' ? d.authorName : this.param.name,
                    authorMid: d.authorMid > 0 ? d.authorMid : this.param.mid,
                    authorFace: d.authorFace !== '' ? d.authorFace : this.upFaceUrl(),
                    onOpenVideo: (bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                      this.openDynVideo(bvid, aid, title, cover, upName, upMid, upFace);
                    },
                    onOpenLive: (roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                      this.openDynLive(roomId, title, cover, upName, upMid, upFace);
                    },
                    onOpenLink: (link: CommentJumpLink) => {
                      this.openDynLink(link);
                    }
                  })
                } else if (d.origReserve !== undefined) {
                  DynamicReserveCard({
                    reserve: d.origReserve,
                    compact: true,
                    authorName: d.origAuthorName !== '' ? d.origAuthorName : this.param.name,
                    authorMid: d.origReserve.upMid,
                    authorFace: '',
                    onOpenVideo: (bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                      this.openDynVideo(bvid, aid, title, cover, upName, upMid, upFace);
                    },
                    onOpenLive: (roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                      this.openDynLive(roomId, title, cover, upName, upMid, upFace);
                    },
                    onOpenLink: (link: CommentJumpLink) => {
                      this.openDynLink(link);
                    }
                  })
                }

                if (d.upowerQa !== undefined) {
                  DynamicUpowerQaCard({
                    qa: d.upowerQa,
                    compact: false,
                    authorName: d.authorName !== '' ? d.authorName : this.param.name,
                    onOpen: (qa: DynamicQaJumpInfo) => {
                      this.openDynQa(qa);
                    }
                  })
                } else if (d.origItem !== undefined && d.origItem.upowerQa !== undefined) {
                  DynamicUpowerQaCard({
                    qa: d.origItem.upowerQa,
                    compact: true,
                    authorName: d.origAuthorName !== '' ? d.origAuthorName : this.param.name,
                    onOpen: (qa: DynamicQaJumpInfo) => {
                      this.openDynQa(qa);
                    }
                  })
                }

                Row({ space: 16 }) {
                  Text('赞 ' + Format.count(this.resolvedDynItem(d).likeCount)).fontSize(11).fontColor(Tokens.dim2)
                  Text('评 ' + Format.count(this.resolvedDynItem(d).commentCount)).fontSize(11).fontColor(Tokens.dim2)
                  Text('转 ' + Format.count(this.resolvedDynItem(d).forwardCount)).fontSize(11).fontColor(Tokens.dim2)
                  Blank()
                  Text('查看详情').fontSize(11).fontColor(Tokens.accent)
                }
                .width('100%')
              }
              .width('100%')
              .padding(this.upSingleListBox().flatContinuous
                ? { left: this.upSingleListBox().flatPadH, right: this.upSingleListBox().flatPadH, top: 14, bottom: 14 }
                : 14)
              .borderRadius(this.upSingleListBox().flatContinuous ? 0 : Tokens.rCard)
              .backgroundColor(this.upSingleListBox().flatContinuous
                ? (!this.themeDark ? Tokens.surface : Color.Transparent)
                : Mat.cardBg(this.hdsOn))
              .border(this.upSingleListBox().flatContinuous
                ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
                : Mat.cardBorder(this.hdsOn))
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: this.upSingleListBox().flatContinuous ? 0.99 : 0.98 })
              .onClick(() => {
                this.openDynamicDetail(d);
              })
              .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
          }
        }, (d: DynamicFeedItem) => d.id)

        if (this.dynLoadingMore || this.dynHasMore) {
          ListItem() {
            if (this.dynLoadingMore) {
              Row({ space: 6 }) {
                LoadingProgress().width(16).height(16).color(Tokens.accent)
                Text('正在加载更多...')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 8, bottom: 4 })
            } else {
              Row() {
                Text('上拉自动加载更多动态')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    void this.loadDynamics(false);
                  })
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 6 })
              .onVisibleAreaChange([0.05, 0.5], (isExpanding: boolean, currentRatio: number) => {
                if (isExpanding && currentRatio >= 0.05) {
                  this.maybeAutoLoadTab('dynamic');
                }
              })
            }
          }
        }
      }

    }
    .width('100%')
    .height('100%')
    .padding({ left: this.upSingleListBox().outerPadH, right: this.upSingleListBox().outerPadH })
    .contentStartOffset(this.tabPaneContentTopPad())
    .contentEndOffset(this.tabBottomSafeHeight())
    .cachedCount(5)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
    .nestedScroll({
      scrollForward: NestedScrollMode.PARENT_FIRST,
      scrollBackward: NestedScrollMode.SELF_FIRST
    })
    .onWillScroll((_scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
      if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
        return { offsetRemain: 0 };
      }
      return undefined;
    })
    .onSizeChange((_oldVal: SizeOptions, newVal: SizeOptions) => {
      const h: number = Number(newVal.height ?? 0);
      if (Number.isFinite(h) && h > 0) {
        this.dynViewH = h;
      }
    })
    .onReachEnd(() => {
      this.maybeAutoLoadTab('dynamic');
    })
  }

  /** 页签 2：专栏 */
  @Builder
  articleTabPane() {
    List({ space: this.upSingleListBox().listSpace, scroller: this.articleScroller }) {
      // 专栏排序与篇数栏
      if (this.articleSource !== 'opus') {
        ListItem() {
          Column() {
            Row({ space: 8 }) {
              Row() {
                SlidingSegment({
                  options: UP_ARTICLE_SORT_TABS,
                  selected: this.articleSortBy,
                  compact: true,
                  scrollable: true,
                  sizePreset: this.winWidthVp < 360 ? 'compact' : '',
                  floatingGlass: this.isSpaceImmersiveActive(),
                  inMaterialScope: false,
                  onSelect: (id: string) => {
                    if (this.articleSortBy !== id) {
                      this.articleSortBy = id;
                      void this.loadArticles(true);
                    }
                  }
                })
              }
              .layoutWeight(1)
              .constraintSize({ minWidth: 0 })
              if (this.searchKeyword.trim() !== '') {
                Text('匹配 ' + this.filteredArticles().length + ' 篇')
                  .fontSize(11.5)
                  .maxFontScale(1.15)
                  .maxLines(1)
                  .fontColor(Tokens.dim2)
                  .flexShrink(0)
              } else if (this.articlesTotalCount > 0) {
                Text('共 ' + this.articlesTotalCount + ' 篇')
                  .fontSize(11.5)
                  .maxFontScale(1.15)
                  .maxLines(1)
                  .fontColor(Tokens.dim2)
                  .flexShrink(0)
              }
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            .padding(this.upSingleListBox().continuous
              ? { left: this.upSingleListBox().headerPadH, right: this.upSingleListBox().headerPadH, top: 4, bottom: 8 }
              : 0)
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
      }

      if (this.articlesLoading && this.articles.length === 0) {
        ListItem() {
          Column() {
            LoadingProgress().width(30).height(30).color(Tokens.accent)
          }
          .width('100%')
          .padding({ top: 56, bottom: 56 })
          .alignItems(HorizontalAlign.Center)
        }
      } else if (this.filteredArticles().length === 0) {
        ListItem() {
          EmptyStateView({
            symbol: $r('sys.symbol.doc_plaintext'),
            title: this.searchKeyword.trim() !== '' ? ('未找到「' + this.searchKeyword.trim() + '」相关专栏') : '暂无专栏文章',
            actionLabel: this.searchKeyword.trim() !== '' ? '清除搜索' : '',
            onAction: () => {
              this.clearSearchKeyword();
            }
          })
        }
      } else {
        LazyForEach(this.upArticleDs, (a: UpArticleItem) => {
          ListItem() {
            Column() {
              Column({ space: 8 }) {
                Row({ space: 12 }) {
                  Column({ space: 6 }) {
                    Text(a.title)
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .lineHeight(21)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')

                    if (a.summary !== '') {
                      Text(a.summary)
                        .fontSize(Tokens.fsFoot)
                        .fontColor(Tokens.dim)
                        .lineHeight(18)
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                    }
                  }
                  .layoutWeight(1)
                  .constraintSize({ minWidth: 0 })
                  .alignItems(HorizontalAlign.Start)

                  if (a.cover !== '') {
                    Image(a.cover)
                      .width(106)
                      .height(68)
                      .borderRadius(Tokens.rMd)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface2)
                      .flexShrink(0)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)

                Row({ space: 10 }) {
                  if (a.categoryName !== '') {
                    Text(a.categoryName)
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.accentSoft)
                  }
                  if (a.viewCount > 0) {
                    Text('阅读 ' + Format.count(a.viewCount))
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                  }
                  if (a.likeCount > 0) {
                    Text('赞 ' + Format.count(a.likeCount))
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                  }
                  if (a.replyCount > 0) {
                    Text('评 ' + Format.count(a.replyCount))
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                  }
                  Blank()
                  if (a.publishTimeText !== '') {
                    Text(a.publishTimeText)
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
              .width('100%')
              .padding(this.upSingleListBox().flatContinuous
                ? { left: this.upSingleListBox().flatPadH, right: this.upSingleListBox().flatPadH, top: 13, bottom: 13 }
                : 13)
              .borderRadius(this.upSingleListBox().flatContinuous ? 0 : Tokens.rCard)
              .backgroundColor(this.upSingleListBox().flatContinuous
                ? (!this.themeDark ? Tokens.surface : Color.Transparent)
                : Mat.cardBg(this.hdsOn))
              .border(this.upSingleListBox().flatContinuous
                ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
                : Mat.cardBorder(this.hdsOn))
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
              .onClick(() => {
                this.openArticleDetail(a);
              })
              .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
          }
        }, (a: UpArticleItem) => (a.isOpus ? 'op_' : 'cv_') + a.id)

        ListItem() {
          if (this.articlesLoadingMore) {
            Row({ space: 6 }) {
              LoadingProgress().width(16).height(16).color(Tokens.accent)
              Text('正在加载更多...')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim2)
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 8, bottom: 4 })
          } else if (this.articlesHasMore) {
            Row() {
              Text('上拉自动加载更多专栏')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim2)
                .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  void this.loadArticles(false);
                })
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 6 })
            .onVisibleAreaChange([0.05, 0.5], (isExpanding: boolean, currentRatio: number) => {
              if (isExpanding && currentRatio >= 0.05) {
                this.maybeAutoLoadTab('article');
              }
            })
          } else if (this.articles.length > 0) {
            Row() {
              Text('已加载全部专栏')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 10, bottom: 4 })
          }
        }
      }

    }
    .width('100%')
    .height('100%')
    .padding({ left: this.upSingleListBox().outerPadH, right: this.upSingleListBox().outerPadH })
    .contentStartOffset(this.tabPaneContentTopPad())
    .contentEndOffset(this.tabBottomSafeHeight())
    .cachedCount(6)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
    .nestedScroll({
      scrollForward: NestedScrollMode.PARENT_FIRST,
      scrollBackward: NestedScrollMode.SELF_FIRST
    })
    .onWillScroll((_scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
      if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
        return { offsetRemain: 0 };
      }
      return undefined;
    })
    .onSizeChange((_oldVal: SizeOptions, newVal: SizeOptions) => {
      const h: number = Number(newVal.height ?? 0);
      if (Number.isFinite(h) && h > 0) {
        this.articleViewH = h;
      }
    })
    .onReachEnd(() => {
      this.maybeAutoLoadTab('article');
    })
  }

  /** 合集单卡组件 */
  @Builder
  collectionCardItem(c: UpCollectionItem) {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        if (c.cover !== '') {
          Image(c.cover)
            .width(120)
            .height(74)
            .borderRadius(Tokens.rMd)
            .objectFit(ImageFit.Cover)
            .backgroundColor(Tokens.surface2)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.rectangle_stack'))
              .fontSize(24)
              .fontColor([Tokens.dim2])
          }
          .width(120)
          .height(74)
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
        }
        Text(this.collectionBadgeText(c))
          .fontSize(9.5)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(Tokens.rSm)
          .backgroundColor(this.isLiveReplayCol(c) ? Tokens.accent : '#B8000000')
          .margin({ right: 5, bottom: 5 })
      }
      .width(120)
      .height(74)
      .flexShrink(0)

      Column({ space: 5 }) {
        Text(c.title)
          .fontSize(Tokens.fsSub)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .lineHeight(20)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        if (c.description !== '') {
          Text(c.description)
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .lineHeight(17)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }

        Row({ space: 8 }) {
          Text(this.collectionKindLabel(c))
            .fontSize(10.5)
            .fontWeight(this.isLiveReplayCol(c) ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.isLiveReplayCol(c) ? Tokens.accentInk : (this.accentRev >= 0 ? Tokens.accent : Tokens.accent))
            .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.isLiveReplayCol(c) ? Tokens.accent : Tokens.accentSoft)

          if (c.updateTime > 0) {
            Text(Format.relativeTime(c.updateTime) + '更新')
              .fontSize(11)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(13)
        .fontColor([Tokens.dim2])
        .flexShrink(0)
    }
    .width('100%')
    .padding(this.upVideoListBox().flatContinuous
      ? { left: this.upVideoListBox().flatPadH, right: this.upVideoListBox().flatPadH, top: 11, bottom: 11 }
      : 11)
    .borderRadius(this.upVideoListBox().flatContinuous ? 0 : Tokens.rCard)
    .backgroundColor(this.upVideoListBox().flatContinuous
      ? (!this.themeDark ? Tokens.surface : Color.Transparent)
      : Mat.cardBg(this.hdsOn))
    .border(this.upVideoListBox().flatContinuous
      ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
      : Mat.cardBorder(this.hdsOn))
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .onClick(() => {
      this.openCollectionDetail(c);
    })
  }

  /** 页签 3：合集与视频列表（总览卡片 + 点击直达合集内视频列表与连播） */
  @Builder
  collectionTabPane() {
    List({ space: this.upVideoListBox().listSpace, scroller: this.collectionScroller }) {
      if (this.activeCollection !== null) {
        // 合集详情头部控制栏
        ListItem() {
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Row({ space: 3 }) {
                SymbolGlyph($r('sys.symbol.chevron_left'))
                  .fontSize(12)
                  .fontColor([this.spacePillFg(false, Tokens.fg)])
                Text('合集·系列')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.spacePillFg(false, Tokens.fg))
              }
              .padding({ left: 9, right: 11, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.spacePillBg(false, Tokens.surface2))
              .backgroundEffect(this.spacePillEffect(false))
              .border(this.spacePillBorder(false, { width: 0, color: Color.Transparent }))
              .shadow(this.spaceChipShadow(false))
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.soft();
                this.collectionDescSelecting = false;
                this.activeCollection = null;
                this.playingCtrl.colDetailVisibleStart = -1;
                this.playingCtrl.colDetailVisibleEnd = -1;
                this.syncLocatePillVisibility();
              })

              Text(this.activeCollection.title)
                .fontSize(Tokens.fsSub)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
                .constraintSize({ minWidth: 0 })

              if (this.filteredVideosByKeyword(this.colDetailVideos).length > 0) {
                Row({ space: 4 }) {
                  SymbolGlyph($r('sys.symbol.play_fill'))
                    .fontSize(11)
                    .fontColor([Tokens.accentInk])
                  Text('连播')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.accentInk)
                }
                .padding({ left: 10, right: 11, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  const list: VideoCardItem[] = this.filteredVideosByKeyword(this.colDetailVideos);
                  if (list.length > 0) {
                    Haptics.tap();
                    this.openVideoItem(list[0], list, 0);
                  }
                })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.activeCollection.description !== '') {
              Text(this.activeCollection.description, { controller: this.collectionDescTextCtrl })
                .id('up_space_collection_desc_text')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim)
                .lineHeight(18)
                .maxLines(4)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
                .copyOption(CopyOptions.LocalDevice)
                .textSelectable(TextSelectableMode.SELECTABLE_UNFOCUSABLE)
                .caretColor(Tokens.accent)
                .selectedBackgroundColor(Tokens.accentGlow)
                .draggable(false)
                .onTextSelectionChange((selectionStart: number, selectionEnd: number) => {
                  this.collectionDescSelecting = selectionStart >= 0 && selectionEnd > selectionStart;
                })
                .onCopy((_copied: string) => {
                  this.collectionDescSelecting = false;
                  ClipboardLinkDetector.markSelfCopied();
                  Haptics.soft();
                  try {
                    this.collectionDescTextCtrl.setTextSelection(-1, -1);
                    this.collectionDescTextCtrl.closeSelectionMenu();
                  } catch (_e) {
                  }
                  Toast.ok('已复制合集简介');
                })
                .onTouch((ev: TouchEvent) => {
                  this.handleSelectableMouseTouch(ev);
                })
                .onMouse((ev: MouseEvent) => {
                  this.handleSelectableMouseEvent(ev);
                })
            }

            Row({ space: 8 }) {
              Row() {
                SlidingSegment({
                  options: this.activeCollection.kind === 'series' ? UP_SERIES_ORDER_TABS : UP_COLLECTION_ORDER_TABS,
                  selected: this.colDetailOrder,
                  compact: true,
                  scrollable: true,
                  sizePreset: this.winWidthVp < 360 ? 'compact' : '',
                  floatingGlass: this.isSpaceImmersiveActive(),
                  inMaterialScope: false,
                  onSelect: (id: string) => {
                    if (this.colDetailOrder !== id) {
                      this.colDetailOrder = id;
                      void this.loadCollectionDetailVideos(true);
                    }
                  }
                })
              }
              .layoutWeight(1)
              .constraintSize({ minWidth: 0 })

              if (canSubscribeUpCollection(this.activeCollection.kind, this.activeCollection.id)) {
                Row({ space: 4 }) {
                  if (this.colDetailSubPending) {
                    LoadingProgress()
                      .width(12)
                      .height(12)
                      .color(this.colDetailSubscribed ? Tokens.dim : Tokens.accentInk)
                  } else {
                    SymbolGlyph(this.colDetailSubscribed ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus'))
                      .fontSize(11.5)
                      .maxFontScale(1.15)
                      .fontColor([this.colDetailSubscribed ? Tokens.dim : Tokens.accentInk])
                  }
                  Text(formatSeasonSubscribeLabel(this.colDetailSubscribed, this.winWidthVp < 380))
                    .fontSize(11.5)
                    .maxFontScale(1.15)
                    .maxLines(1)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.colDetailSubscribed ? Tokens.dim : Tokens.accentInk)
                }
                .id('upspace_col_season_sub_btn')
                .accessibilityText(this.colDetailSubscribed ? '取消订阅合集' : '订阅关注合集')
                .padding({ left: 10, right: 11, top: 5.5, bottom: 5.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.colDetailSubscribed
                  ? Tokens.surface2
                  : (this.accentRev >= 0 ? Tokens.accent : Tokens.accent))
                .border({
                  width: this.colDetailSubscribed ? 0.5 : 0,
                  color: Tokens.line
                })
                .alignItems(VerticalAlign.Center)
                .flexShrink(0)
                .opacity(this.colDetailSubPending ? 0.72 : 1)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.toggleUpSeasonSubscribe('detail');
                })
              } else {
                Text(this.collectionKindLabel(this.activeCollection)
                  + ' · 共 ' + (this.colDetailTotal > 0 ? this.colDetailTotal : this.activeCollection.total) + ' 集')
                  .fontSize(11.5)
                  .maxFontScale(1.15)
                  .maxLines(1)
                  .fontColor(Tokens.dim2)
                  .flexShrink(0)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (canSubscribeUpCollection(this.activeCollection.kind, this.activeCollection.id)) {
              Text(this.collectionKindLabel(this.activeCollection)
                + ' · 共 ' + (this.colDetailTotal > 0 ? this.colDetailTotal : this.activeCollection.total) + ' 集')
                .fontSize(11.5)
                .maxFontScale(1.15)
                .maxLines(1)
                .fontColor(Tokens.dim2)
                .width('100%')
            }
          }
          .width('100%')
          .padding(this.upVideoListBox().flatContinuous
            ? { left: this.upVideoListBox().flatPadH, right: this.upVideoListBox().flatPadH, top: 10, bottom: 10 }
            : 12)
          .borderRadius(this.upVideoListBox().flatContinuous ? 0 : Tokens.rCard)
          .backgroundColor(this.upVideoListBox().flatContinuous
            ? (!this.themeDark ? Tokens.surface : Color.Transparent)
            : Mat.cardBg(this.hdsOn))
          .border(this.upVideoListBox().flatContinuous
            ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
            : Mat.cardBorder(this.hdsOn))
        }

        if (this.colDetailLoading && this.colDetailVideos.length === 0) {
          ListItem() {
            Column() {
              LoadingProgress().width(30).height(30).color(Tokens.accent)
            }
            .width('100%')
            .padding({ top: 56, bottom: 56 })
            .alignItems(HorizontalAlign.Center)
          }
        } else if (this.filteredVideosByKeyword(this.colDetailVideos).length === 0) {
          ListItem() {
            EmptyStateView({
              symbol: $r('sys.symbol.play_video'),
              title: this.searchKeyword.trim() !== ''
                ? ('该合集内未找到「' + this.searchKeyword.trim() + '」')
                : '该合集暂无视频',
              actionLabel: this.searchKeyword.trim() !== '' ? '清除搜索' : '返回合集列表',
              onAction: () => {
                if (this.searchKeyword.trim() !== '') {
                  this.clearSearchKeyword();
                } else {
                  this.activeCollection = null;
                }
              }
            })
          }
        } else {
          this.videoListContent('colDetail', true)

          ListItem() {
            if (this.colDetailLoadingMore) {
              Row({ space: 6 }) {
                LoadingProgress().width(16).height(16).color(Tokens.accent)
                Text('正在加载更多...')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 8, bottom: 4 })
            } else if (this.colDetailHasMore) {
              Row() {
                Text('上拉自动加载更多视频')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    void this.loadCollectionDetailVideos(false);
                  })
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 6 })
              .onVisibleAreaChange([0.05, 0.5], (isExpanding: boolean, currentRatio: number) => {
                if (isExpanding && currentRatio >= 0.05) {
                  this.maybeAutoLoadTab('collection');
                }
              })
            } else {
              Row() {
                Text('已加载该合集全部视频')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 10, bottom: 4 })
            }
          }
        }
      } else {
        // 合集与系列总览（支持按 全部 / 合集 / 系列 细分筛选，直播回放自动置顶）
        if (this.collections.length > 0 || this.collectionsTotalCount > 0 || this.searchKeyword.trim() !== '') {
          ListItem() {
            Row({ space: 6 }) {
              if (this.countCollectionsByKind('season') > 0 && this.countCollectionsByKind('series') > 0) {
                Row({ space: 6 }) {
                  Text('全部')
                    .fontSize(11.5)
                    .fontWeight(this.collectionKindFilter === 'all' ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.spacePillFg(this.collectionKindFilter === 'all', Tokens.dim))
                    .padding({ left: 10, right: 10, top: 4.5, bottom: 4.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.spacePillBg(this.collectionKindFilter === 'all', Tokens.surface2))
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      Haptics.tick();
                      this.collectionKindFilter = 'all';
                    })
                  Text('合集 ' + this.countCollectionsByKind('season'))
                    .fontSize(11.5)
                    .fontWeight(this.collectionKindFilter === 'season' ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.spacePillFg(this.collectionKindFilter === 'season', Tokens.dim))
                    .padding({ left: 10, right: 10, top: 4.5, bottom: 4.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.spacePillBg(this.collectionKindFilter === 'season', Tokens.surface2))
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      Haptics.tick();
                      this.collectionKindFilter = 'season';
                    })
                  Text('系列 ' + this.countCollectionsByKind('series'))
                    .fontSize(11.5)
                    .fontWeight(this.collectionKindFilter === 'series' ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.spacePillFg(this.collectionKindFilter === 'series', Tokens.dim))
                    .padding({ left: 10, right: 10, top: 4.5, bottom: 4.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.spacePillBg(this.collectionKindFilter === 'series', Tokens.surface2))
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      Haptics.tick();
                      this.collectionKindFilter = 'series';
                    })
                }
                .alignItems(VerticalAlign.Center)
              } else {
                Text('合集与系列')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.dim)
              }
              Blank()
              Text(this.searchKeyword.trim() !== '' || this.collectionKindFilter !== 'all'
                ? ('匹配 ' + this.filteredCollections().length + ' 个')
                : ('共 ' + this.collectionsTotalCount + ' 个'))
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
            }
            .width('100%')
            .padding({ left: 2, right: 2 })
            .alignItems(VerticalAlign.Center)
          }
        }

        if (this.collectionsLoading && this.collections.length === 0) {
          ListItem() {
            Column() {
              LoadingProgress().width(30).height(30).color(Tokens.accent)
            }
            .width('100%')
            .padding({ top: 56, bottom: 56 })
            .alignItems(HorizontalAlign.Center)
          }
        } else if (this.filteredCollections().length === 0) {
          ListItem() {
            EmptyStateView({
              symbol: $r('sys.symbol.rectangle_stack'),
              title: this.searchKeyword.trim() !== '' ? ('未找到「' + this.searchKeyword.trim() + '」相关合集或系列') : '暂无合集与系列',
              actionLabel: this.searchKeyword.trim() !== '' ? '清除搜索' : (this.collectionKindFilter !== 'all' ? '查看全部' : ''),
              onAction: () => {
                if (this.searchKeyword.trim() !== '') {
                  this.clearSearchKeyword();
                } else {
                  this.collectionKindFilter = 'all';
                }
              }
            })
          }
        } else {
          LazyForEach(this.upColRowsDs, (row: UpCollectionRowEntry) => {
            ListItem() {
              if (row.cols <= 1 && row.items.length > 0) {
                this.collectionCardItem(row.items[0])
              } else {
                Row({ space: 10 }) {
                  ForEach(row.items, (c: UpCollectionItem) => {
                    Column() {
                      this.collectionCardItem(c)
                    }
                    .layoutWeight(1)
                  }, (c: UpCollectionItem) => 'col_' + c.kind + '_' + c.id)
                  if (row.items.length < row.cols) {
                    Blank().layoutWeight(row.cols - row.items.length)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
              }
            }
          }, (row: UpCollectionRowEntry) => row.key)

          ListItem() {
            if (this.collectionsLoadingMore) {
              Row({ space: 6 }) {
                LoadingProgress().width(16).height(16).color(Tokens.accent)
                Text('正在加载更多...')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 8, bottom: 4 })
            } else if (this.collectionsHasMore) {
              Row() {
                Text('上拉自动加载更多合集')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    void this.loadCollections(false);
                  })
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 6 })
              .onVisibleAreaChange([0.05, 0.5], (isExpanding: boolean, currentRatio: number) => {
                if (isExpanding && currentRatio >= 0.05) {
                  this.maybeAutoLoadTab('collection');
                }
              })
            } else if (this.collections.length > 0) {
              Row() {
                Text('已加载全部合集')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 10, bottom: 4 })
            }
          }
        }
      }

    }
    .width('100%')
    .height('100%')
    .padding({ left: this.upVideoListBox().outerPadH, right: this.upVideoListBox().outerPadH })
    .contentStartOffset(this.tabPaneContentTopPad())
    .contentEndOffset(this.tabBottomSafeHeight())
    .cachedCount(6)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
    .nestedScroll({
      scrollForward: NestedScrollMode.PARENT_FIRST,
      scrollBackward: NestedScrollMode.SELF_FIRST
    })
    .onWillScroll((_scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
      if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
        return { offsetRemain: 0 };
      }
      return undefined;
    })
    .onSizeChange((_oldVal: SizeOptions, newVal: SizeOptions) => {
      const h: number = Number(newVal.height ?? 0);
      if (Number.isFinite(h) && h > 0) {
        this.collectionViewH = h;
      }
    })
    .onScrollIndex((start: number, end: number) => {
      if (this.activeCollection !== null) {
        this.playingCtrl.colDetailVisibleStart = start;
        this.playingCtrl.colDetailVisibleEnd = end;
        this.syncLocatePillVisibility();
      }
    })
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down && this.activeCollection !== null) {
        this.playingCtrl.userTouchedColList = true;
        this.playingCtrl.clearTimers();
      }
    })
    .onReachEnd(() => {
      this.maybeAutoLoadTab('collection');
    })
  }

  @Builder
  profileCardBlock() {
    // 资料卡片（随列表上滑平滑收起至悬浮顶栏下方，下方主分类条吸顶）
    Column() {
      Column({ space: 10 }) {
        Row({ space: 12 }) {
          Stack({ alignContent: Alignment.Bottom }) {
            Stack({
              alignContent: this.isUpLiveNow()
                ? Alignment.TopEnd
                : Alignment.BottomEnd
            }) {
              Image(this.upFaceUrl())
                .id(this.avatarHeroNodeId)
                .width(UP_SPACE_AVATAR_SIZE_VP)
                .height(UP_SPACE_AVATAR_SIZE_VP)
                .borderRadius(UP_SPACE_AVATAR_RADIUS_VP)
                .objectFit(ImageFit.Cover)
                .draggable(false)
                .backgroundColor(Tokens.surface2)
                .border({
                  width: this.isUpLiveNow() ? 2.2 : 0,
                  color: Tokens.accent
                })
                .onComplete((ev) => {
                  const faceUrl: string = this.upFaceUrl();
                  if (faceUrl !== '' && ev !== undefined && ev.width > 0 && ev.height > 0) {
                    HeroTransition.recordImageNaturalSize(faceUrl, ev.width, ev.height);
                  }
                })
              if (this.info !== null && (this.info.officialVerify === 0 || this.info.officialVerify === 1)) {
                OfficialVerifyBadge({
                  verifyType: this.info.officialVerify,
                  avatarSize: UP_SPACE_AVATAR_SIZE_VP,
                  badgeId: 'up_space_official_badge'
                })
              }
            }
            .width(UP_SPACE_AVATAR_SIZE_VP)
            .height(UP_SPACE_AVATAR_SIZE_VP)
            .clip(false)
            if (this.isUpLiveNow()) {
              Text('直播中')
                .fontSize(9)
                .maxFontScale(1.12)
                .maxLines(1)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
                .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accent)
                .offset({ y: 4 })
            }
          }
          .id('up_space_avatar')
          .accessibilityText(resolveUpSpaceAvatarAccessibilityText(
            this.info !== null ? this.info.liveStatus : 0,
            this.info !== null ? this.info.liveRoomId : 0,
            this.upFaceUrl() !== ''
          ))
          .width(UP_SPACE_AVATAR_SIZE_VP)
          .height(60)
          .clip(false)
          .flexShrink(0)
          .onTouch((ev: TouchEvent) => {
            if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
              markUpSpaceAvatarTouchFinish(this.avatarLongPressGuard, Date.now());
            }
          })
          .gesture(
            LongPressGesture({ repeat: false, duration: UP_SPACE_AVATAR_LONG_PRESS_MS })
              .onAction(() => {
                this.handleUpAvatarLongPress();
              })
              .onActionCancel(() => {
                markUpSpaceAvatarLongPressCancel(this.avatarLongPressGuard, Date.now());
              })
          )
          .onClick(() => {
            this.handleUpAvatarTap();
          })

          Column({ space: 4 }) {
            Row({ space: 6 }) {
              Text(this.displayUpName())
                .fontSize(Tokens.fsTitle)
                .maxFontScale(1.28)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ minWidth: 0 })
                .flexShrink(1)
              if (this.info !== null && this.info.level > 0) {
                Text('LV' + this.info.level)
                  .fontSize(10)
                  .maxFontScale(1.12)
                  .maxLines(1)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.levelBg)
                  .flexShrink(0)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.info !== null) {
              Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
                Text('关注 ' + Format.count(this.info.following))
                  .fontSize(Tokens.fsCaption)
                  .maxFontScale(1.22)
                  .maxLines(1)
                  .fontColor(Tokens.dim2)
                  .margin({ right: 10, top: 1 })
                  .onClick(() => { this.openRelations('following'); })
                Text('粉丝 ' + Format.count(this.info.follower))
                  .fontSize(Tokens.fsCaption)
                  .maxFontScale(1.22)
                  .maxLines(1)
                  .fontColor(Tokens.dim2)
                  .margin({
                    right: (this.info.ipLocation !== undefined && formatUpSpaceIpLabel(this.info.ipLocation) !== '') ? 10 : 0,
                    top: 1
                  })
                  .onClick(() => { this.openRelations('follower'); })
                if (this.info.ipLocation !== undefined && formatUpSpaceIpLabel(this.info.ipLocation) !== '') {
                  Row({ space: 3 }) {
                    SymbolGlyph($r('sys.symbol.local'))
                      .fontSize(11)
                      .maxFontScale(1.18)
                      .fontColor([Tokens.dim2])
                      .flexShrink(0)
                    Text(formatUpSpaceIpLabel(this.info.ipLocation))
                      .fontSize(Tokens.fsCaption)
                      .maxFontScale(1.22)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .fontColor(Tokens.dim2)
                      .constraintSize({ minWidth: 0 })
                      .flexShrink(1)
                  }
                  .id('up_space_ip_location')
                  .accessibilityText(formatUpSpaceIpLabel(this.info.ipLocation))
                  .alignItems(VerticalAlign.Center)
                  .constraintSize({ maxWidth: '100%' })
                  .flexShrink(0)
                  .margin({ top: 1 })
                }
              }
              .width('100%')
            }
          }
          .layoutWeight(1)
          .constraintSize({ minWidth: 0 })
          .alignItems(HorizontalAlign.Start)

          Text(this.followed ? '已关注' : '+ 关注')
            .fontSize(Tokens.fsFoot)
            .maxFontScale(1.18)
            .maxLines(1)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.followed ? Tokens.dim : Tokens.accentInk)
            .padding({
              left: this.winWidthVp < 350 ? 11 : 14,
              right: this.winWidthVp < 350 ? 11 : 14,
              top: 8,
              bottom: 8
            })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.followed ? Tokens.surface2 : Tokens.accent)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.toggleFollow();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 快捷互动与管理行：主动发私信 / 本地备注 / 共享白名单 / 拉黑屏蔽
        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
          if (canShowWhisperEntry(this.param.mid, BiliHttp.cookieMid())) {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.message'))
                .fontSize(12)
                .maxFontScale(1.15)
                .fontColor([Tokens.accent])
                .flexShrink(0)
              Text('发私信')
                .fontSize(11.5)
                .maxFontScale(1.18)
                .maxLines(1)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
            }
            .id('up_space_whisper_btn')
            .accessibilityText('发私信')
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .margin({ right: 8, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.openWhisperToUp();
            })
          }

          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.square_and_pencil'))
              .fontSize(12)
              .maxFontScale(1.15)
              .fontColor([this.localRemark !== '' ? Tokens.accent : Tokens.dim])
              .flexShrink(0)
            Text(this.localRemark !== '' ? ('备注：' + this.localRemark) : '设备注')
              .fontSize(11.5)
              .maxFontScale(1.18)
              .fontColor(this.localRemark !== '' ? Tokens.accent : Tokens.dim)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ minWidth: 0 })
              .flexShrink(1)
          }
          .constraintSize({ maxWidth: '100%' })
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .margin({ right: 8, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.localRemark !== '' ? Tokens.accentSoft : Tokens.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            this.openRemarkSheet();
          })

          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.star_fill'))
              .fontSize(12)
              .maxFontScale(1.15)
              .fontColor([this.whitelisted ? Tokens.accent : Tokens.dim])
            Text(this.whitelisted ? '已加白名单' : '白名单')
              .fontSize(11.5)
              .maxFontScale(1.18)
              .maxLines(1)
              .fontColor(this.whitelisted ? Tokens.accent : Tokens.dim)
          }
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .margin({ right: 8, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.whitelisted ? Tokens.accentSoft : Tokens.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.toggleWhitelist();
          })

          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.headphones'))
              .fontSize(12)
              .maxFontScale(1.15)
              .fontColor([this.inListenSources ? Tokens.accent : Tokens.dim])
            Text(this.inListenSources ? '已加听来源' : '加入听来源')
              .fontSize(11.5)
              .maxFontScale(1.18)
              .maxLines(1)
              .fontColor(this.inListenSources ? Tokens.accent : Tokens.dim)
          }
          .id('up_space_listen_source_btn')
          .accessibilityText(this.inListenSources ? '移出听视频来源' : '加入听视频来源')
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .margin({ right: 8, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.inListenSources ? Tokens.accentSoft : Tokens.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.toggleListenUpSource();
          })

          if (!this.isSelfSpace()) {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.nosign'))
                .fontSize(12)
                .maxFontScale(1.15)
                .fontColor([(this.accountBlocked || this.blocked) ? Tokens.err : Tokens.dim])
              Text(this.accountBlocked ? '已拉黑(B站)' : (this.blocked ? '已屏蔽(本地)' : '拉黑'))
                .fontSize(11.5)
                .maxFontScale(1.18)
                .maxLines(1)
                .fontColor((this.accountBlocked || this.blocked) ? Tokens.err : Tokens.dim)
            }
            .id('up_space_block_btn')
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .margin({ bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.openBlockManageSheet();
            })
          }
        }
        .width('100%')

        if (this.info !== null && this.info.liveStatus === 1 && (this.info.liveRoomId ?? 0) > 0) {
          Row({ space: 8 }) {
            Row()
              .width(7)
              .height(7)
              .borderRadius(3.5)
              .backgroundColor(Tokens.accent)
              .flexShrink(0)
            Text('正在直播')
              .fontSize(Tokens.fsCaption)
              .maxFontScale(1.18)
              .maxLines(1)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accent)
              .flexShrink(0)
            Text((this.info.liveTitle !== undefined && this.info.liveTitle !== '') ? this.info.liveTitle : '点击进入直播间')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ minWidth: 0 })
              .layoutWeight(1)
            Text('进入 >')
              .fontSize(Tokens.fsCaption)
              .maxFontScale(1.18)
              .maxLines(1)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .flexShrink(0)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.accentSoft)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            this.openUpLiveRoom();
          })
        }

        if (this.info !== null && (this.info.officialVerify === 0 || this.info.officialVerify === 1)) {
          OfficialVerifyInlineRow({
            verifyType: this.info.officialVerify,
            title: this.info.officialTitle ?? '',
            desc: this.info.officialDesc ?? '',
            rowId: 'up_space_official_info'
          })
        }

        if (this.info !== null && this.info.sign !== '') {
          Text(this.info.sign, { controller: this.signTextCtrl })
            .id('up_space_sign_text')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim)
            .lineHeight(19)
            .width('100%')
            .copyOption(CopyOptions.LocalDevice)
            .textSelectable(TextSelectableMode.SELECTABLE_UNFOCUSABLE)
            .caretColor(Tokens.accent)
            .selectedBackgroundColor(Tokens.accentGlow)
            .draggable(false)
            .onCopy((_copied: string) => {
              ClipboardLinkDetector.markSelfCopied();
              Haptics.soft();
              try {
                this.signTextCtrl.setTextSelection(-1, -1);
                this.signTextCtrl.closeSelectionMenu();
              } catch (_e) {
              }
              Toast.ok('已复制 UP 简介');
            })
            .onTouch((ev: TouchEvent) => {
              this.handleSelectableMouseTouch(ev);
            })
            .onMouse((ev: MouseEvent) => {
              this.handleSelectableMouseEvent(ev);
            })
        }
      }
      .width('100%')
      .padding(this.upSingleListBox().flatContinuous
        ? { left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 10, bottom: 12 }
        : 14)
      .borderRadius(this.upSingleListBox().flatContinuous ? 0 : Tokens.rCard)
      .backgroundColor(this.upSingleListBox().flatContinuous ? Color.Transparent : Mat.cardBg(this.hdsOn))
      .border(this.upSingleListBox().flatContinuous
        ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
        : Mat.cardBorder(this.hdsOn))
    }
    .width('100%')
    .padding(this.upSingleListBox().flatContinuous
      ? { left: 0, right: 0, top: 0, bottom: 4 }
      : { left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 4, bottom: 10 })
    .opacity(this.profileScrollOpacity)
    .hitTestBehavior(this.profileScrollOpacity < 0.15 ? HitTestMode.None : HitTestMode.Default)
    .onAreaChange((_oldVal: Area, newVal: Area) => {
      const h: number = Number(newVal.height);
      if (Number.isFinite(h) && h > 40 && Math.abs(Math.round(h) - this.profileCardH) > 0.5) {
        this.profileCardH = Math.round(h);
        this.syncDockedState(this.lastOuterY);
      }
    })
  }

  @Builder
  mainTabsSwiper() {
    Swiper(this.tabSwiperCtrl) {
      this.videoTabPane()
      this.dynamicTabPane()
      this.articleTabPane()
      this.collectionTabPane()
    }
    .width('100%')
    .layoutWeight(1)
    .index(this.tabSwiperInitIdx)
    .loop(false)
    .indicator(false)
    .cachedCount(2)
    .effectMode(EdgeEffect.Spring)
    .duration(Motion.swiperDuration(330, this.animationSpeed))
    .curve(Motion.swiperSpringFor(this.animationSpeed))
    .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer) => {
      if (current.isBuiltIn() && current.getType() === GestureControl.GestureType.PAN_GESTURE) {
        if (this.collectionDescSelecting) {
          return GestureJudgeResult.REJECT;
        }
        if (event.fingerList !== undefined && event.fingerList.length > 0 && event.fingerList[0] !== undefined) {
          const startX: number = event.fingerList[0].globalX;
          if (startX < 24 || startX > (this.winWidthVp - 24)) {
            return GestureJudgeResult.REJECT;
          }
        }
        const panEvt: PanGestureEvent = event as PanGestureEvent;
        const absX: number = Math.abs(panEvt.offsetX);
        const absY: number = Math.abs(panEvt.offsetY);
        if ((absX > 0 || absY > 0) && absX < absY * 1.3) {
          return GestureJudgeResult.REJECT;
        }
      }
      return GestureJudgeResult.CONTINUE;
    })
    .onGestureSwipe((index: number, extraInfo: SwiperAnimationEvent) => {
      this.programmaticTargetIdx = -1;
      this.gestureSwipeActive = true;
      const off: number = extraInfo.currentOffset;
      const width: number = this.winWidthVp > 100 ? this.winWidthVp : 390;
      const rawProg: number = index - (off / width);
      const clampedProg: number = Math.max(0, Math.min(UP_MAIN_TABS.length - 1, rawProg));
      if (Math.abs(clampedProg - this.lastTabDragProg) > 0.004) {
        this.lastTabDragProg = clampedProg;
        this.tabDragProgress = clampedProg;
      }
      if (off < -6 && (index + 1) < UP_MAIN_TABS.length) {
        this.ensureTabLoaded(this.tabIdAt(index + 1));
      } else if (off > 6 && (index - 1) >= 0) {
        this.ensureTabLoaded(this.tabIdAt(index - 1));
      }
    })
    .onAnimationStart((_fromIdx: number, targetIdx: number) => {
      Motion.beginTransitionPriority('up_swiper', Motion.swiperPriorityHoldMs(this.animationSpeed));
      this.tabDragProgress = -1;
      this.lastTabDragProg = -1;
      if (this.programmaticTargetIdx >= 0 && targetIdx !== this.programmaticTargetIdx) {
        return;
      }
      this.commitTabIndex(targetIdx, this.gestureSwipeActive);
    })
    .onAnimationEnd((idx: number) => {
      Motion.endTransitionPriority('up_swiper');
      this.gestureSwipeActive = false;
      this.tabDragProgress = -1;
      this.lastTabDragProg = -1;
      if (this.programmaticTargetIdx >= 0) {
        if (idx !== this.programmaticTargetIdx) {
          return;
        }
        this.programmaticTargetIdx = -1;
      }
      this.commitTabIndex(idx, false);
    })
    .onChange((idx: number) => {
      if (this.programmaticTargetIdx >= 0 && idx !== this.programmaticTargetIdx) {
        return;
      }
      if (idx === this.programmaticTargetIdx) {
        this.programmaticTargetIdx = -1;
      }
      this.commitTabIndex(idx, false);
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.outerScroller) {
          if (this.isSpaceImmersiveActive()) {
            Stack({ alignContent: Alignment.Top }) {
              // 底层：完整屏高四页签区（下滑吸顶后占满 y=0..H，列表内容无缝穿透四项分类栏与顶部羽化模糊）
              Column() {
                this.mainTabsSwiper()
              }
              .width('100%')
              .height(this.fullViewportHeight())
              .margin({ top: this.effectiveProfileH() })
              .zIndex(0)

              // 中层：UP 主资料卡（静止位于顶栏正下方，上滑时在顶部羽化模糊下淡出收起）
              Column() {
                this.profileCardBlock()
              }
              .width('100%')
              .margin({ top: FloatingBarSpec.contentTopPad(this.topInset, false) })
              .hitTestBehavior(this.profileScrollOpacity < 0.15 ? HitTestMode.None : HitTestMode.Default)
              .zIndex(1)

              // 顶层：未吸顶态四项分类按钮（仅切换光感材质；下滑至顶栏下方瞬间移交至 NavDestination.title 原生实时反射光感）
              Row() {
                SlidingSegment({
                  options: UP_MAIN_TABS,
                  selected: this.mainTab,
                  dragProgress: this.tabDragProgress,
                  compact: true,
                  floatingGlass: true,
                  inMaterialScope: false,
                  equalWidth: this.winWidthVp < 540,
                  onSelect: (id: string) => {
                    this.selectMainTab(id);
                  }
                })
              }
              .width('100%')
              .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 0, bottom: 10 })
              .margin({ top: FloatingBarSpec.contentTopPad(this.topInset, false) + this.effectiveProfileH() })
              .alignItems(VerticalAlign.Center)
              .visibility(this.mainTabsDocked ? Visibility.Hidden : Visibility.Visible)
              .hitTestBehavior(this.mainTabsDocked ? HitTestMode.None : HitTestMode.Transparent)
              .zIndex(2)
              .onAreaChange((_oldVal: Area, newVal: Area) => {
                const h: number = Number(newVal.height);
                if (Number.isFinite(h) && h > 28 && Math.abs(Math.round(h) - this.mainTabBarH) > 0.5) {
                  this.mainTabBarH = Math.round(h);
                }
              })
            }
            .width('100%')
            .height(this.effectiveProfileH() + this.fullViewportHeight())
          } else {
            Column() {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

              this.profileCardBlock()

              // 吸顶分类栏 + 可左右滑动切换的四页签内容区
              Column() {
                Row() {
                  SlidingSegment({
                    options: UP_MAIN_TABS,
                    selected: this.mainTab,
                    dragProgress: this.tabDragProgress,
                    compact: true,
                    equalWidth: this.winWidthVp < 540,
                    onSelect: (id: string) => {
                      this.selectMainTab(id);
                    }
                  })
                }
                .width('100%')
                .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 2, bottom: 10 })
                .alignItems(VerticalAlign.Center)

                this.mainTabsSwiper()
              }
              .width('100%')
              .height(this.stickyPaneHeight())
            }
            .width('100%')
          }
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onWillScroll((_xOffset: number, _yOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): OffsetResult | void => {
          if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
            return { xOffset: 0, yOffset: 0 };
          }
          return undefined;
        })
        .onDidScroll(() => {
          const off = this.outerScroller.currentOffset();
          const y: number = (off !== undefined && off !== null && Number.isFinite(off.yOffset)) ? off.yOffset : 0;
          const h: number = this.profileCardH > 40 ? this.profileCardH : 180;
          const fadeStart: number = Math.max(0, h - 76);
          const fadeSpan: number = 56;
          const nextOp: number = y <= fadeStart ? 1 : Math.max(0, 1 - (y - fadeStart) / fadeSpan);
          if (Math.abs(nextOp - this.profileScrollOpacity) > 0.02) {
            this.profileScrollOpacity = nextOp;
          }
          const nextScrolled: boolean = y > 12;
          if (nextScrolled !== this.topBarScrolled) {
            this.topBarScrolled = nextScrolled;
          }
          this.syncDockedState(y);
        })
        .onAreaChange((_oldVal: Area, newVal: Area) => {
          const h: number = Number(newVal.height);
          if (Number.isFinite(h) && h > 200 && Math.abs(h - this.outerViewportH) > 1) {
            this.outerViewportH = h;
            this.syncDockedState(this.lastOuterY);
          }
        })

        if (this.locatePillVisible) {
          UpSpaceLocatePlayingPill({
            locating: this.playingLocating,
            onLocate: () => {
              this.onLocatePlayingPillTap();
            }
          })
            .position({
              right: resolvePagePad(this.winWidthVp),
              bottom: this.tabBottomSafeHeight() + 6
            })
            .zIndex(12)
        }

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.remarkSheetOpen, this.remarkSheetBuilder(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.remarkSheetOpen = false;
          }))
        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.blockSheetOpen, this.blockManageSheetBuilder(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.blockSheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.upPageRootBg())
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: this.upSpaceTitleH() },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(this.upPageRootBg())
    .onShown(() => {
      SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg);
      this.blocked = PrefsStore.isBlockedUp(this.param.mid);
      this.syncCachedAccountBlockState();
      this.refreshInfoIfNeededOnShown();
      this.onLivePlayingSourceChange();
    })
    .onBackPressed(() => {
      const openImg: string | undefined = AppStorage.get<string>('bigImg');
      if (openImg !== undefined && openImg !== '') {
        AppStorage.setOrCreate('bigImgCloseReq', Date.now());
        return true;
      }
      if (this.searchActive) {
        this.closeSearchBar();
        return true;
      }
      if (this.mainTab === 'collection' && this.activeCollection !== null) {
        this.activeCollection = null;
        this.playingCtrl.colDetailVisibleStart = -1;
        this.playingCtrl.colDetailVisibleEnd = -1;
        this.syncLocatePillVisibility();
        return true;
      }
      return false;
    })
  }
}
