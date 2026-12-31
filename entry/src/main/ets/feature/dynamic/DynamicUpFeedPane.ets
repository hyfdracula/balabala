import { ComponentContent } from '@kit.ArkUI';
import { resolvePagePad } from '../../common/Adaptive';
import { computeVariableViewportWindow, ViewportWindowSlice } from '../../common/ArrayDataSource';
import { EmptyStateView, FloatingBarSpec, ShellBottomSpacer } from '../../common/Chrome';
import { DOCK_BOTTOM_OFFSET_DEFAULT, resolveDockContentReserveVp } from '../../common/DockConfig';
import {
  FloatingRefreshController,
  FloatingRefreshOverlay,
  FloatingRefreshTopSpacer,
  createHiddenRefreshContent,
  disposeHiddenRefreshContent
} from '../../common/FloatingRefreshIndicator';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { shouldBlockSelectableTextMouseScroll } from '../../common/RichEmoteText';
import {
  PULL_REFRESH_HOME_COLUMN_SPACE_VP,
  PULL_REFRESH_TRIGGER_OFFSET_VP,
  canRenderPullRefreshInScrollSpacer,
  shouldSuppressDuplicateOnRefreshing
} from '../../common/PullRefreshIndicatorPolicy';
import { resolveDynamicMediaSourceSize, stepDynamicWindowGradually } from '../../common/ScrollPerfRules';
import { StorageKeys } from '../../common/StorageKeys';
import {
  TABLET_NAV_MODE_BOTTOM,
  isShellSideRailActive,
  resolveSideRailContentBottomReserveVp
} from '../../common/TabletNavPolicy';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  CommentJumpLink,
  DynamicFeedItem,
  DynamicLiveUpItem
} from '../../common/Types';
import { BiliUserApi, DynamicFeedPage } from '../../core/api/BiliUserApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  HOME_LOAD_MORE_ERROR_COOLDOWN_MS,
  isLoadMoreAutoCooldownActive,
  shouldTriggerBottomLoadMore,
  shouldTriggerFrameBeginLoadMore
} from '../home/HomeFeedLoadMoreRules';
import {
  DynamicFeedBoxLayout,
  resolveDynamicFeedBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';
import { setDockHidden, setShellTabScrolled, setTopBarHidden, TopBarScrollTracker } from '../shell/ShellTopBar';
import { DynBucketEntry, DynamicFeedCard, DynamicLayoutCalc, DynMasonryLayout } from './DynamicCardView';
import { cloneDynamicItemWithStat, DynamicStatStore } from './DynamicStatStore';
import {
  DYN_FOLLOW_LOADING_WATCHDOG_MS,
  DynamicViewportWindowPolicy,
  isDynamicEmptyCacheFresh,
  resolveDynamicEffectiveViewportHeight,
  resolveDynamicPerColumnMinVirtualize,
  resolveDynamicViewportWindowPolicy
} from './DynamicSwipePolicy';
import { DynamicUnreadCoordinator } from './DynamicUnreadCoordinator';

export interface DynFeedCacheEntry {
  items: DynamicFeedItem[];
  offset: string;
  hasMore: boolean;
  pageNum: number;
  savedAt: number;
  confirmedEmpty?: boolean;
  emptyHint?: string;
}

export interface DynSwiperPageEntry {
  key: string;
  mid: number;
  uname: string;
  face: string;
  isLive: boolean;
  roomId: number;
  liveTitle: string;
}

export class DynamicUpPaneBridge {
  ensureLoaded: () => void = () => {};
  scrollToTop: (andRefresh: boolean) => void = () => {};
  refresh: () => void = () => {};
  onFilterTypeChanged: (nextType: string) => void = () => {};
  onInvalidateCache: (reloadIfActive: boolean) => void = () => {};
  patchItemStat: (
    dynId: string,
    likeCount: number,
    isLiked: boolean,
    commentCount: number,
    forwardCount: number
  ) => void = () => {};
  removeItemById: (dynId: string) => void = () => {};
  getScrollY: () => number = () => 0;
}

export interface DynamicUpFeedHostCallbacks {
  getLiveUps: () => DynamicLiveUpItem[];
  getFilterType: () => string;
  isSwipeClickBlocked: () => boolean;
  onHorizBarTouch: (ev: TouchEvent) => void;
  onScrolledChange: (mid: number, scrolled: boolean) => void;
  onRefreshPortal: () => Promise<void>;
  onSeedUpsFromFeed: (items: DynamicFeedItem[]) => void;
  onOpenDetail: (d: DynamicFeedItem, focusComment: boolean) => void;
  onOpenAuthor: (d: DynamicFeedItem) => void;
  onOpenVideo: (bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => void;
  onOpenBangumi: (seasonId: number, epId: number, title: string, cover: string, badge: string, showName: string, showFace: string) => void;
  onOpenLive: (roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => void;
  onOpenImage: (url: string, geoId: string) => void;
  onOpenLink: (link: CommentJumpLink) => void;
  onToggleLike: (d: DynamicFeedItem, idx: number) => void;
  onOpenRepost: (d: DynamicFeedItem) => void;
  onDelete: (d: DynamicFeedItem) => void;
  onOpenAllFollowLive: () => void;
}

/**
 * 动态页原生 Swiper 独立 UP 内容分页画布（#680）：
 * - 每个关注 UP（及索引 0「全部动态」）独立持有一套 Refresh + Scroll + 多列按列视窗虚拟化瀑布流状态，
 *   配合外层原生 Swiper(.cachedCount(1)) 实现与首页推荐/热门一致的完全无阻感 120Hz 滑屏体验；
 * - 共享外层 feedCache / prefetchInFlight / measuredCardH，并与经典三态保持一致的多列虚拟化与过滤契约。
 */
@Component
export struct DynamicUpFeedPane {
  upMid: number = 0;
  @Prop upName: string = '';
  @Prop upFace: string = '';
  @Prop isLive: boolean = false;
  @Prop liveRoomId: number = 0;
  @Prop liveTitle: string = '';
  sharedFeedCache: Map<string, DynFeedCacheEntry> = new Map<string, DynFeedCacheEntry>();
  sharedPrefetchInFlight: Map<string, Promise<DynamicFeedPage | null>> = new Map<string, Promise<DynamicFeedPage | null>>();
  sharedMeasuredCardH: Map<string, number> = new Map<string, number>();
  sharedPaneBridges: Map<number, DynamicUpPaneBridge> = new Map<number, DynamicUpPaneBridge>();
  callbacks: DynamicUpFeedHostCallbacks = {
    getLiveUps: () => [],
    getFilterType: () => 'all',
    isSwipeClickBlocked: () => false,
    onHorizBarTouch: () => {},
    onScrolledChange: () => {},
    onRefreshPortal: async () => {},
    onSeedUpsFromFeed: () => {},
    onOpenDetail: () => {},
    onOpenAuthor: () => {},
    onOpenVideo: () => {},
    onOpenBangumi: () => {},
    onOpenLive: () => {},
    onOpenImage: () => {},
    onOpenLink: () => {},
    onToggleLike: () => {},
    onOpenRepost: () => {},
    onDelete: () => {},
    onOpenAllFollowLive: () => {}
  };

  @Consume('dynLayoutMode') layoutMode: string;
  @Consume('dynCardWidthVp') cardWidthVp: number;
  @Consume('dynResolvedCols') @Watch('onUpstreamLayoutChange') resolvedCols: number;
  @Consume('dynLayoutRev') @Watch('onUpstreamLayoutChange') layoutRev: number;
  @Consume('dynActiveMid') @Watch('onActiveMidChange') activeSwiperMid: number;
  @Consume('dynSwiperHasPinnedUpBar') hasPinnedUpBar: boolean;
  @Consume('dynLiveUpsRev') liveUpsRev: number;

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink('shellTab') shellTab: number = 0;
  @StorageLink('dynShowUpBar') dynShowUpBar: boolean = true;
  @StorageLink('topBarAutoHide') topBarAutoHide: boolean = false;
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink(StorageKeys.DOCK_BOTTOM_OFFSET_VP) dockBottomOffsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT;
  @StorageLink(StorageKeys.TABLET_NAV_MODE) tabletNavMode: string = TABLET_NAV_MODE_BOTTOM;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  @State private filterType: string = 'all';
  @State private items: DynamicFeedItem[] = [];
  @State private columnBuckets: DynBucketEntry[][] = [[]];
  @State private colWindows: ViewportWindowSlice[] = [];
  @State private loading: boolean = false;
  @State private refreshing: boolean = false;
  @State private loadingMore: boolean = false;
  @State private hasMore: boolean = false;
  @State private errorMsg: string = '';

  private readonly scroller: Scroller = new Scroller();
  private readonly pullRefreshCtrl: FloatingRefreshController = new FloatingRefreshController();
  private readonly topBarTracker: TopBarScrollTracker = new TopBarScrollTracker();
  private readonly bridge: DynamicUpPaneBridge = new DynamicUpPaneBridge();
  private hiddenRefreshContent: ComponentContent<Object> | undefined = undefined;
  private refreshInFlight: boolean = false;
  private itemById: Map<string, DynamicFeedItem> = new Map<string, DynamicFeedItem>();
  private indexById: Map<string, number> = new Map<string, number>();
  private scrollViewportH: number = 720;
  private scrollContentH: number = 0;
  private lastScrollY: number = 0;
  private lastWindowScrollY: number = 0;
  private lastReportedScrolled: boolean = false;
  private estMaxColH: number = 0;
  private nextOffset: string = '';
  private pageNum: number = 1;
  private loadMoreAutoCooldownUntil: number = 0;
  private feedReqSeq: number = 0;
  private fetching: boolean = false;
  private hasLoadedOnce: boolean = false;
  private pageDisposed: boolean = false;
  private lastExternalScrollActive: boolean = false;
  private lastLayoutRev: number = -1;
  private watchdogTimer: number = -1;
  private postCommitExpandTimer: number = -1;
  private layoutScrollTimer: number = -1;
  private cachedBoxStyle: string = '';
  private cachedBoxLayoutMode: string = '';
  private cachedBoxWinW: number = -1;
  private cachedBoxCols: number = -1;
  private cachedBoxCardW: number = -1;
  private cachedBoxVal: DynamicFeedBoxLayout | undefined = undefined;

  private readonly cbLookupItem: (id: string) => DynamicFeedItem | null =
    (id: string): DynamicFeedItem | null => this.lookupItemById(id);
  private readonly cbLookupIndex: (id: string) => number =
    (id: string): number => this.lookupIndexById(id);
  private readonly cbOnOpenDetail: (d: DynamicFeedItem, focusComment: boolean) => void =
    (d: DynamicFeedItem, focusComment: boolean): void => {
      if (!this.isPaneActive()) {
        return;
      }
      this.callbacks.onOpenDetail(d, focusComment);
    };
  private readonly cbOnOpenAuthor: (d: DynamicFeedItem) => void =
    (d: DynamicFeedItem): void => {
      if (!this.isPaneActive()) {
        return;
      }
      this.callbacks.onOpenAuthor(d);
    };
  private readonly cbOnOpenVideo: (
    bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string
  ) => void = (
    bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string
  ): void => {
    if (!this.isPaneActive()) {
      return;
    }
    this.callbacks.onOpenVideo(bvid, aid, title, cover, upName, upMid, upFace);
  };
  private readonly cbOnOpenBangumi: (
    seasonId: number, epId: number, title: string, cover: string, badge: string, showName: string, showFace: string
  ) => void = (
    seasonId: number, epId: number, title: string, cover: string, badge: string, showName: string, showFace: string
  ): void => {
    if (!this.isPaneActive()) {
      return;
    }
    this.callbacks.onOpenBangumi(seasonId, epId, title, cover, badge, showName, showFace);
  };
  private readonly cbOnOpenLive: (
    roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string
  ) => void = (
    roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string
  ): void => {
    if (!this.isPaneActive()) {
      return;
    }
    this.callbacks.onOpenLive(roomId, title, cover, upName, upMid, upFace);
  };
  private readonly cbOnOpenImage: (url: string, geoId: string) => void =
    (url: string, geoId: string): void => {
      if (!this.isPaneActive()) {
        return;
      }
      this.callbacks.onOpenImage(url, geoId);
    };
  private readonly cbOnOpenLink: (link: CommentJumpLink) => void =
    (link: CommentJumpLink): void => {
      if (!this.isPaneActive() || this.callbacks.isSwipeClickBlocked()) {
        return;
      }
      this.callbacks.onOpenLink(link);
    };
  private readonly cbOnToggleLike: (d: DynamicFeedItem, idx: number) => void =
    (d: DynamicFeedItem, idx: number): void => {
      if (!this.isPaneActive()) {
        return;
      }
      this.callbacks.onToggleLike(d, idx);
    };
  private readonly cbOnOpenRepost: (d: DynamicFeedItem) => void =
    (d: DynamicFeedItem): void => {
      if (!this.isPaneActive()) {
        return;
      }
      this.callbacks.onOpenRepost(d);
    };
  private readonly cbOnDelete: (d: DynamicFeedItem) => void =
    (d: DynamicFeedItem): void => {
      if (!this.isPaneActive()) {
        return;
      }
      this.callbacks.onDelete(d);
    };
  private readonly cbIsSwipeClickBlocked: () => boolean =
    (): boolean => !this.isPaneActive() || this.callbacks.isSwipeClickBlocked();

  private isPaneActive(): boolean {
    return this.activeSwiperMid === this.upMid;
  }

  private effectiveFilterType(): string {
    return this.upMid > 0 ? 'all' : this.filterType;
  }

  private cacheKey(): string {
    return this.upMid > 0 ? (String(this.upMid) + '_all') : ('0_' + this.filterType);
  }

  private externalScrollKey(): string {
    return 'dynamic_up_pane_' + String(this.upMid);
  }

  private contentTopPadVp(): number {
    return this.hasPinnedUpBar ? 6 : FloatingBarSpec.contentTopPad(this.topInset, false);
  }

  private dynBoxLayout(): DynamicFeedBoxLayout {
    const style: string = this.playerInfoBoxStyle;
    const mode: string = this.layoutMode;
    const winW: number = this.winWidthVp;
    const cols: number = this.resolvedCols;
    const cardW: number = this.cardWidthVp;
    if (
      this.cachedBoxVal !== undefined &&
      this.cachedBoxStyle === style &&
      this.cachedBoxLayoutMode === mode &&
      this.cachedBoxWinW === winW &&
      this.cachedBoxCols === cols &&
      this.cachedBoxCardW === cardW
    ) {
      return this.cachedBoxVal;
    }
    const next: DynamicFeedBoxLayout = resolveDynamicFeedBoxLayout(
      style,
      mode,
      winW,
      resolvePagePad(winW),
      cols,
      cardW
    );
    this.cachedBoxStyle = style;
    this.cachedBoxLayoutMode = mode;
    this.cachedBoxWinW = winW;
    this.cachedBoxCols = cols;
    this.cachedBoxCardW = cardW;
    this.cachedBoxVal = next;
    return next;
  }

  private cardMeasureKey(itemId: string): string {
    return this.layoutMode + ':' + String(Math.round(this.cardWidthVp)) + ':' + itemId;
  }

  private currentLiveUps(): DynamicLiveUpItem[] {
    const _rev: number = this.liveUpsRev;
    if (_rev < 0 || this.upMid !== 0) {
      return [];
    }
    return this.callbacks.getLiveUps();
  }

  private estimateHeaderOffsetVp(): number {
    let h: number = this.contentTopPadVp();
    if (this.dynShowUpBar && this.upMid === 0 && this.currentLiveUps().length > 0) {
      h += 96;
    }
    return h;
  }

  private clearWatchdog(): void {
    if (this.watchdogTimer >= 0) {
      clearTimeout(this.watchdogTimer);
      this.watchdogTimer = -1;
    }
  }

  private clearPostCommitExpandTimer(): void {
    if (this.postCommitExpandTimer >= 0) {
      clearTimeout(this.postCommitExpandTimer);
      this.postCommitExpandTimer = -1;
    }
  }

  private clearLayoutScrollTimer(): void {
    if (this.layoutScrollTimer >= 0) {
      clearTimeout(this.layoutScrollTimer);
      this.layoutScrollTimer = -1;
    }
  }

  private armWatchdog(reqSeq: number, targetType: string): void {
    this.clearWatchdog();
    this.watchdogTimer = setTimeout(() => {
      this.watchdogTimer = -1;
      if (this.pageDisposed || reqSeq !== this.feedReqSeq || (this.upMid === 0 && this.filterType !== targetType)) {
        return;
      }
      if ((this.loading || this.fetching) && this.items.length === 0) {
        this.fetching = false;
        this.loading = false;
        this.refreshing = false;
        this.loadingMore = false;
        if (this.errorMsg === '') {
          this.errorMsg = '加载超时，请点击重新加载';
        }
      }
    }, DYN_FOLLOW_LOADING_WATCHDOG_MS);
  }

  private schedulePostCommitWindowExpand(reqSeq: number): void {
    this.clearPostCommitExpandTimer();
    this.postCommitExpandTimer = setTimeout(() => {
      this.postCommitExpandTimer = -1;
      if (this.pageDisposed || reqSeq !== this.feedReqSeq || !this.isPaneActive()) {
        return;
      }
      if (this.items.length > 0) {
        this.syncMasonryWindows(this.lastWindowScrollY, true, false);
      }
    }, 64);
  }

  private buildMasonryWindows(
    buckets: DynBucketEntry[][],
    scrollY: number,
    tightPreview: boolean,
    zeroBottomSpacer: boolean = tightPreview,
    gradual: boolean = false
  ): ViewportWindowSlice[] {
    const cols: number = buckets.length;
    const vh: number = this.scrollViewportH > 120 ? this.scrollViewportH : 844;
    const headerOff: number = tightPreview ? 0 : this.estimateHeaderOffsetVp();
    const effectiveScrollY: number = tightPreview ? 0 : scrollY;
    const effectiveVh: number = resolveDynamicEffectiveViewportHeight(vh, effectiveScrollY, headerOff);
    const policy: DynamicViewportWindowPolicy = resolveDynamicViewportWindowPolicy(cols, tightPreview, vh);
    const localY: number = tightPreview ? 0 : Math.max(0, scrollY - headerOff);
    const rowGap: number = DynamicLayoutCalc.rowGap(
      this.layoutMode,
      this.cardWidthVp,
      this.playerInfoBoxStyle,
      this.winWidthVp,
      cols
    );
    const minVirtualize: number = resolveDynamicPerColumnMinVirtualize(policy.minVirtualizeCount, cols);
    const nextWins: ViewportWindowSlice[] = [];
    for (let c = 0; c < cols; c++) {
      const bucket: DynBucketEntry[] = buckets[c];
      const hs: number[] = new Array<number>(bucket.length);
      for (let i = 0; i < bucket.length; i++) {
        const it: DynamicFeedItem = bucket[i].item;
        const measured: number | undefined = this.sharedMeasuredCardH.get(this.cardMeasureKey(it.id));
        hs[i] = measured !== undefined ? measured : DynamicLayoutCalc.estimateCardHeight(it, this.layoutMode, this.cardWidthVp);
      }
      const rawSlice: ViewportWindowSlice = computeVariableViewportWindow(
        hs,
        rowGap,
        localY,
        effectiveVh,
        policy.overscanVp,
        minVirtualize
      );
      const prevSlice: ViewportWindowSlice | undefined = (!zeroBottomSpacer && !tightPreview && c < this.colWindows.length)
        ? this.colWindows[c]
        : undefined;
      const slice: ViewportWindowSlice = (gradual && prevSlice !== undefined)
        ? stepDynamicWindowGradually(prevSlice, rawSlice, hs, rowGap, localY, effectiveVh, 1)
        : rawSlice;
      if (zeroBottomSpacer && slice.bottomSpacerVp > 0) {
        nextWins.push({
          startIdx: slice.startIdx,
          endIdx: slice.endIdx,
          topSpacerVp: slice.topSpacerVp,
          bottomSpacerVp: 0
        });
      } else {
        nextWins.push(slice);
      }
    }
    return nextWins;
  }

  private syncMasonryWindows(scrollY: number, force: boolean, tightPreview: boolean): void {
    const stepThreshold: number = this.resolvedCols >= 2 ? 96 : 140;
    if (!force && Math.abs(scrollY - this.lastWindowScrollY) < stepThreshold) {
      return;
    }
    this.lastWindowScrollY = scrollY;
    const nextWins: ViewportWindowSlice[] = this.buildMasonryWindows(
      this.columnBuckets,
      scrollY,
      tightPreview,
      false,
      !force && !tightPreview
    );
    let changed: boolean = nextWins.length !== this.colWindows.length;
    for (let c = 0; !changed && c < nextWins.length; c++) {
      const prev: ViewportWindowSlice = this.colWindows[c];
      const slice: ViewportWindowSlice = nextWins[c];
      if (prev.startIdx !== slice.startIdx || prev.endIdx !== slice.endIdx ||
        Math.abs(prev.topSpacerVp - slice.topSpacerVp) >= 2 ||
        Math.abs(prev.bottomSpacerVp - slice.bottomSpacerVp) >= 2) {
        changed = true;
      }
    }
    if (force || changed) {
      this.colWindows = nextWins;
    }
  }

  private setDynamicItems(
    next: DynamicFeedItem[],
    forceScrollZero: boolean = false,
    compactInitialWindow: boolean = false
  ): void {
    this.clearPostCommitExpandTimer();
    this.itemById.clear();
    this.indexById.clear();
    for (let i = 0; i < next.length; i++) {
      this.itemById.set(next[i].id, next[i]);
      this.indexById.set(next[i].id, i);
    }
    this.items = next;
    const masonry: DynMasonryLayout = DynamicLayoutCalc.distribute(
      next,
      this.resolvedCols,
      this.layoutMode,
      this.cardWidthVp,
      this.playerInfoBoxStyle,
      this.winWidthVp
    );
    this.columnBuckets = masonry.buckets;
    this.estMaxColH = masonry.maxColHeight;
    let curY: number = 0;
    if (!forceScrollZero) {
      try {
        const off = this.scroller.currentOffset();
        curY = off !== undefined && Number.isFinite(off.yOffset) ? off.yOffset : 0;
      } catch (_e) {
      }
    }
    if (compactInitialWindow && next.length > 0) {
      this.lastWindowScrollY = 0;
      this.colWindows = this.buildMasonryWindows(this.columnBuckets, 0, true, false);
    } else {
      this.syncMasonryWindows(curY, true, !this.isPaneActive());
    }
  }

  private saveFeedToCache(
    list: DynamicFeedItem[],
    offset: string,
    hasMore: boolean,
    pageNum: number,
    confirmedEmpty: boolean = false,
    emptyHint: string = ''
  ): void {
    const key: string = this.cacheKey();
    if (list.length === 0 && !confirmedEmpty) {
      this.sharedFeedCache.delete(key);
      return;
    }
    if (!this.sharedFeedCache.has(key) && this.sharedFeedCache.size >= 24) {
      let oldestKey: string = '';
      let oldestAt: number = Number.MAX_SAFE_INTEGER;
      this.sharedFeedCache.forEach((v: DynFeedCacheEntry, k: string) => {
        if (v.savedAt < oldestAt) {
          oldestAt = v.savedAt;
          oldestKey = k;
        }
      });
      if (oldestKey !== '') {
        this.sharedFeedCache.delete(oldestKey);
      }
    }
    this.sharedFeedCache.set(key, {
      items: list.slice(),
      offset: offset,
      hasMore: hasMore,
      pageNum: pageNum,
      savedAt: Date.now(),
      confirmedEmpty: list.length === 0 ? true : undefined,
      emptyHint: list.length === 0 && emptyHint !== '' ? emptyHint : undefined
    });
  }

  private saveCurrentToCacheIfValid(): void {
    if (this.fetching || this.items.length === 0) {
      return;
    }
    this.saveFeedToCache(this.items, this.nextOffset, this.hasMore, this.pageNum);
  }

  private hydrateFromCache(): boolean {
    const cached: DynFeedCacheEntry | undefined = this.sharedFeedCache.get(this.cacheKey());
    if (cached === undefined) {
      return false;
    }
    const nowMs: number = Date.now();
    const hasItems: boolean = cached.items.length > 0;
    const fresh: boolean = hasItems && (nowMs - cached.savedAt) < 120000;
    const emptyFresh: boolean = isDynamicEmptyCacheFresh(cached.confirmedEmpty, cached.savedAt, nowMs);
    if (hasItems) {
      this.loading = false;
      this.errorMsg = '';
      this.nextOffset = cached.offset;
      this.hasMore = cached.hasMore;
      this.pageNum = cached.pageNum;
      this.hasLoadedOnce = fresh;
      this.setDynamicItems(cached.items.slice(), true, true);
      if (this.isPaneActive()) {
        this.schedulePostCommitWindowExpand(this.feedReqSeq);
      }
      return fresh;
    }
    if (emptyFresh) {
      this.loading = false;
      this.errorMsg = cached.emptyHint ?? '';
      this.nextOffset = cached.offset;
      this.hasMore = cached.hasMore;
      this.pageNum = cached.pageNum;
      this.hasLoadedOnce = true;
      this.setDynamicItems([], true);
      return true;
    }
    return false;
  }

  private ensureLoaded(): void {
    if (this.pageDisposed || !BiliHttp.hasLoginCookie()) {
      return;
    }
    if (this.fetching) {
      return;
    }
    if (this.hasLoadedOnce && (this.items.length > 0 || this.errorMsg === '')) {
      const cached: DynFeedCacheEntry | undefined = this.sharedFeedCache.get(this.cacheKey());
      if (cached !== undefined) {
        const nowMs: number = Date.now();
        if ((cached.items.length > 0 && (nowMs - cached.savedAt) < 120000) ||
          isDynamicEmptyCacheFresh(cached.confirmedEmpty, cached.savedAt, nowMs)) {
          return;
        }
      }
    }
    if (this.hydrateFromCache()) {
      return;
    }
    void this.loadFeed(true, false);
  }

  private async loadFeed(reset: boolean, userPullRefresh: boolean): Promise<void> {
    if (!BiliHttp.hasLoginCookie()) {
      this.fetching = false;
      this.loading = false;
      this.refreshing = false;
      this.loadingMore = false;
      return;
    }
    let reqSeq: number = this.feedReqSeq;
    let reqPage: number = this.pageNum;
    const targetType: string = this.effectiveFilterType();
    const cacheKey: string = this.cacheKey();

    if (reset) {
      reqSeq = ++this.feedReqSeq;
      this.nextOffset = '';
      this.pageNum = 1;
      reqPage = 1;
      this.errorMsg = '';
      this.loadMoreAutoCooldownUntil = 0;
      this.loadingMore = false;
      this.fetching = true;
      if (this.items.length === 0) {
        this.loading = true;
      } else if (userPullRefresh) {
        this.refreshing = true;
      }
    } else {
      if (this.loadingMore || this.loading || this.fetching || !this.hasMore) {
        return;
      }
      reqPage = this.pageNum + 1;
      this.loadingMore = true;
    }

    if (reset && this.loading) {
      this.armWatchdog(reqSeq, targetType);
    }

    try {
      let page: DynamicFeedPage | null = null;
      if (reset && !userPullRefresh) {
        const existingInFlight: Promise<DynamicFeedPage | null> | undefined = this.sharedPrefetchInFlight.get(cacheKey);
        if (existingInFlight !== undefined) {
          page = await existingInFlight;
        } else {
          const task: Promise<DynamicFeedPage | null> = BiliUserApi.fetchDynamicFeed(
            this.upMid,
            targetType,
            '',
            1,
            this.upMid > 0 ? this.upName : '',
            this.upMid > 0 ? this.upFace : ''
          ).then((res: DynamicFeedPage) => res).catch(() => null);
          this.sharedPrefetchInFlight.set(cacheKey, task);
          try {
            page = await task;
          } finally {
            if (this.sharedPrefetchInFlight.get(cacheKey) === task) {
              this.sharedPrefetchInFlight.delete(cacheKey);
            }
          }
        }
      } else {
        page = await BiliUserApi.fetchDynamicFeed(
          this.upMid,
          targetType,
          reset ? '' : this.nextOffset,
          reqPage,
          this.upMid > 0 ? this.upName : '',
          this.upMid > 0 ? this.upFace : ''
        );
      }

      if (this.pageDisposed || reqSeq !== this.feedReqSeq || (this.upMid === 0 && this.filterType !== targetType)) {
        return;
      }
      if (page === null) {
        if (reset && this.items.length === 0) {
          this.errorMsg = '动态加载失败，请点击重试';
        }
        return;
      }

      const resolvedPageNum: number = (page.pageNum !== undefined && page.pageNum >= reqPage) ? page.pageNum : reqPage;
      if (reset || page.error === '' || page.filteredAll === true) {
        this.nextOffset = page.offset;
        this.hasMore = page.hasMore;
        this.pageNum = resolvedPageNum;
      }
      this.errorMsg = reset
        ? (page.filteredAll === true ? '' : page.error)
        : (page.filteredAll === true ? '' : page.error);
      if (!reset && page.error !== '') {
        this.loadMoreAutoCooldownUntil = Date.now() + HOME_LOAD_MORE_ERROR_COOLDOWN_MS;
      } else {
        this.loadMoreAutoCooldownUntil = 0;
      }
      if (page.items.length > 0) {
        DynamicStatStore.recordServerItems(page.items);
      }
      if (reset) {
        this.hasLoadedOnce = true;
        this.setDynamicItems(page.items, userPullRefresh, true);
        if (this.isPaneActive()) {
          this.schedulePostCommitWindowExpand(reqSeq);
        }
        if (page.error === '' || page.filteredAll === true) {
          this.saveFeedToCache(
            page.items,
            this.nextOffset,
            this.hasMore,
            this.pageNum,
            page.items.length === 0,
            page.filteredAll === true ? '' : page.error
          );
        }
        if (this.upMid === 0 && targetType === 'all' && (page.error === '' || page.filteredAll === true)) {
          const topBaseline: string = (page.updateBaseline !== undefined && page.updateBaseline !== '')
            ? page.updateBaseline
            : (page.items.length > 0 ? page.items[0].id : '');
          DynamicUnreadCoordinator.recordFeedTopBaseline(topBaseline);
        }
        if (this.upMid === 0 && page.items.length > 0) {
          this.callbacks.onSeedUpsFromFeed(page.items);
        }
      } else {
        const merged: DynamicFeedItem[] = this.items.slice();
        for (let i = 0; i < page.items.length; i++) {
          if (!this.itemById.has(page.items[i].id)) {
            merged.push(page.items[i]);
          }
        }
        if (merged.length !== this.items.length) {
          this.setDynamicItems(merged, false, false);
        }
        if (page.error === '' || page.filteredAll === true) {
          this.saveFeedToCache(merged, this.nextOffset, this.hasMore, this.pageNum);
        }
      }
    } finally {
      if (!this.pageDisposed && reqSeq === this.feedReqSeq && (this.upMid !== 0 || this.filterType === targetType)) {
        this.clearWatchdog();
        this.fetching = false;
        this.loading = false;
        this.refreshing = false;
        this.loadingMore = false;
      }
    }
  }

  private recomputeMasonry(preserveScroll: boolean): void {
    this.lastLayoutRev = this.layoutRev;
    if (this.items.length === 0) {
      this.columnBuckets = [[]];
      this.colWindows = [];
      this.estMaxColH = 0;
      return;
    }
    const masonry: DynMasonryLayout = DynamicLayoutCalc.distribute(
      this.items,
      this.resolvedCols,
      this.layoutMode,
      this.cardWidthVp,
      this.playerInfoBoxStyle,
      this.winWidthVp
    );
    let targetScrollY: number = -1;
    if (preserveScroll && this.isPaneActive() && this.estMaxColH > 120 && masonry.maxColHeight > 0) {
      try {
        const off = this.scroller.currentOffset();
        const curY: number = off !== undefined && Number.isFinite(off.yOffset) ? off.yOffset : 0;
        const hdrOff: number = this.estimateHeaderOffsetVp();
        if (curY > hdrOff + 24) {
          const ratio: number = (curY - hdrOff) / Math.max(1, this.estMaxColH);
          targetScrollY = Math.max(0, hdrOff + ratio * masonry.maxColHeight);
        }
      } catch (_e) {
      }
    }
    this.columnBuckets = masonry.buckets;
    this.estMaxColH = masonry.maxColHeight;
    this.syncMasonryWindows(targetScrollY >= 0 ? targetScrollY : this.lastWindowScrollY, true, !this.isPaneActive());
    if (targetScrollY >= 0) {
      this.clearLayoutScrollTimer();
      const scrollTarget: number = targetScrollY;
      this.topBarTracker.suppress(520);
      this.layoutScrollTimer = setTimeout(() => {
        this.layoutScrollTimer = -1;
        if (this.pageDisposed) {
          return;
        }
        try {
          this.topBarTracker.suppress(520);
          this.scroller.scrollTo({ xOffset: 0, yOffset: scrollTarget, animation: false });
        } catch (_e) {
        }
      }, 24);
    }
  }

  private onUpstreamLayoutChange(): void {
    if (this.lastLayoutRev === this.layoutRev) {
      return;
    }
    this.recomputeMasonry(true);
  }

  private onActiveMidChange(): void {
    if (this.isPaneActive()) {
      if (this.lastLayoutRev !== this.layoutRev) {
        this.recomputeMasonry(false);
      }
      this.topBarTracker.reset(this.lastScrollY);
      const isSc: boolean = this.lastScrollY > 10;
      this.lastReportedScrolled = isSc;
      if (this.shellTab === 1) {
        setShellTabScrolled('1', isSc);
        this.callbacks.onScrolledChange(this.upMid, isSc);
      }
      this.ensureLoaded();
      if (this.items.length > 0) {
        this.schedulePostCommitWindowExpand(this.feedReqSeq);
      }
    } else {
      HomeRcmdCache.setExternalScrollActive(this.externalScrollKey(), false);
      this.saveCurrentToCacheIfValid();
      if (!this.refreshing) {
        this.pullRefreshCtrl.reset();
      }
    }
  }

  private bindBridge(): void {
    this.bridge.ensureLoaded = () => {
      this.ensureLoaded();
    };
    this.bridge.scrollToTop = (andRefresh: boolean) => {
      this.topBarTracker.reset(0);
      setTopBarHidden(false);
      setDockHidden(false);
      try {
        this.scroller.scrollTo({
          xOffset: 0,
          yOffset: 0,
          animation: { curve: Motion.unifiedElasticScroll }
        });
      } catch (_e) {
      }
      if (andRefresh && BiliHttp.hasLoginCookie() && !this.refreshing) {
        this.refreshing = true;
        void this.performPullRefresh();
      }
    };
    this.bridge.refresh = () => {
      if (!this.refreshing) {
        this.refreshing = true;
      }
      void this.performPullRefresh();
    };
    this.bridge.onFilterTypeChanged = (nextType: string) => {
      if (this.upMid !== 0 || nextType === '' || nextType === this.filterType) {
        return;
      }
      this.saveCurrentToCacheIfValid();
      this.filterType = nextType;
      this.hasLoadedOnce = false;
      this.fetching = false;
      this.feedReqSeq += 1;
      this.clearWatchdog();
      this.lastScrollY = 0;
      this.lastWindowScrollY = 0;
      this.topBarTracker.reset(0);
      setTopBarHidden(false);
      setDockHidden(false);
      try {
        this.scroller.scrollEdge(Edge.Top);
      } catch (_e) {
      }
      if (!this.hydrateFromCache()) {
        this.setDynamicItems([], true);
        void this.loadFeed(true, false);
      }
    };
    this.bridge.onInvalidateCache = (reloadIfActive: boolean) => {
      this.hasLoadedOnce = false;
      this.fetching = false;
      this.feedReqSeq += 1;
      this.clearWatchdog();
      if (reloadIfActive && this.isPaneActive()) {
        void this.loadFeed(true, false);
      } else if (!this.isPaneActive()) {
        this.items = [];
        this.columnBuckets = [[]];
        this.colWindows = [];
        this.itemById.clear();
        this.indexById.clear();
        this.loading = true;
      }
    };
    this.bridge.patchItemStat = (
      dynId: string,
      likeCount: number,
      isLiked: boolean,
      commentCount: number,
      forwardCount: number
    ) => {
      const idx: number | undefined = this.indexById.get(dynId);
      if (idx === undefined || idx < 0 || idx >= this.items.length) {
        return;
      }
      const cur: DynamicFeedItem = this.items[idx];
      if (cur.id !== dynId) {
        return;
      }
      const updated: DynamicFeedItem = cloneDynamicItemWithStat(cur, {
        likeCount: likeCount,
        commentCount: commentCount,
        forwardCount: forwardCount,
        isLiked: isLiked
      });
      const cloned: DynamicFeedItem[] = this.items.slice();
      cloned[idx] = updated;
      this.items = cloned;
      this.itemById.set(updated.id, updated);
      this.saveCurrentToCacheIfValid();
    };
    this.bridge.removeItemById = (dynId: string) => {
      if (!this.itemById.has(dynId)) {
        return;
      }
      const filtered: DynamicFeedItem[] = this.items.filter((d: DynamicFeedItem) => d.id !== dynId);
      this.setDynamicItems(filtered, false, false);
      this.saveFeedToCache(filtered, this.nextOffset, this.hasMore, this.pageNum, filtered.length === 0, '');
    };
    this.bridge.getScrollY = () => this.lastScrollY;
    this.sharedPaneBridges.set(this.upMid, this.bridge);
  }

  private async performPullRefresh(): Promise<void> {
    if (!BiliHttp.hasLoginCookie()) {
      this.refreshing = false;
      this.refreshInFlight = false;
      return;
    }
    this.refreshInFlight = true;
    try {
      if (this.upMid === 0) {
        await Promise.all([
          this.callbacks.onRefreshPortal(),
          this.loadFeed(true, true)
        ]);
      } else {
        await this.loadFeed(true, true);
      }
      if (this.pageDisposed) {
        return;
      }
    } finally {
      this.refreshInFlight = false;
      if (!this.pageDisposed) {
        this.refreshing = false;
      }
    }
  }

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.hiddenRefreshContent = createHiddenRefreshContent(this.getUIContext());
    this.filterType = this.upMid === 0 ? this.callbacks.getFilterType() : 'all';
    this.lastLayoutRev = this.layoutRev;
    this.bindBridge();
    const fresh: boolean = this.hydrateFromCache();
    if (!fresh && this.items.length === 0) {
      // 未命中缓存的预挂载相邻页先就地绘制轻量骨架屏，拖入瞬间零白屏、零构建卡顿
      this.loading = true;
    }
    if (this.isPaneActive()) {
      this.ensureLoaded();
    }
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    HomeRcmdCache.setExternalScrollActive(this.externalScrollKey(), false);
    this.saveCurrentToCacheIfValid();
    if (this.sharedPaneBridges.get(this.upMid) === this.bridge) {
      this.sharedPaneBridges.delete(this.upMid);
    }
    this.clearWatchdog();
    this.clearPostCommitExpandTimer();
    this.clearLayoutScrollTimer();
    this.pullRefreshCtrl.reset();
    disposeHiddenRefreshContent(this.hiddenRefreshContent);
    this.hiddenRefreshContent = undefined;
  }

  private lookupItemById(id: string): DynamicFeedItem | null {
    const found: DynamicFeedItem | undefined = this.itemById.get(id);
    return found !== undefined ? found : null;
  }

  private lookupIndexById(id: string): number {
    const idx: number | undefined = this.indexById.get(id);
    return idx !== undefined ? idx : 0;
  }

  private colLen(colIdx: number): number {
    return this.columnBuckets.length > colIdx ? this.columnBuckets[colIdx].length : 0;
  }

  private resolveColumnWindow(colIdx: number, total: number): ViewportWindowSlice {
    if (colIdx < this.colWindows.length) {
      const w: ViewportWindowSlice = this.colWindows[colIdx];
      if (w.endIdx <= total && w.startIdx <= w.endIdx) {
        return w;
      }
    }
    return { startIdx: 0, endIdx: total, topSpacerVp: 0, bottomSpacerVp: 0 };
  }

  private visibleColumnEntries(colIdx: number): DynBucketEntry[] {
    const bucket: DynBucketEntry[] = this.columnBuckets.length > colIdx ? this.columnBuckets[colIdx] : [];
    const w: ViewportWindowSlice = this.resolveColumnWindow(colIdx, bucket.length);
    if (w.startIdx === 0 && w.endIdx === bucket.length) {
      return bucket;
    }
    return bucket.slice(w.startIdx, w.endIdx);
  }

  private displayUpName(): string {
    if (this.upMid === 0) {
      return '全部动态';
    }
    if (this.upRemarkRev >= 0) {
      return PrefsStore.formatUpName(this.upMid, this.upName);
    }
    return this.upName !== '' ? this.upName : '动态';
  }

  private liveBannerTitle(): string {
    if (this.liveTitle !== '') {
      return this.liveTitle;
    }
    return this.displayUpName() + ' 的直播间';
  }

  @Builder
  masonryColumn(colIdx: number) {
    Column({ space: this.dynBoxLayout().rowGap }) {
      if (this.resolveColumnWindow(colIdx, this.colLen(colIdx)).topSpacerVp > 0) {
        Blank()
          .height(this.resolveColumnWindow(colIdx, this.colLen(colIdx)).topSpacerVp)
      }
      ForEach(
        this.visibleColumnEntries(colIdx),
        (entry: DynBucketEntry) => {
          Column() {
            DynamicFeedCard({
              itemId: entry.item.id,
              seedItem: entry.item,
              lookupItem: this.cbLookupItem,
              lookupIndex: this.cbLookupIndex,
              onOpenDetail: this.cbOnOpenDetail,
              onOpenAuthor: this.cbOnOpenAuthor,
              onOpenVideo: this.cbOnOpenVideo,
              onOpenBangumi: this.cbOnOpenBangumi,
              onOpenLive: this.cbOnOpenLive,
              onOpenImage: this.cbOnOpenImage,
              onOpenLink: this.cbOnOpenLink,
              onToggleLike: this.cbOnToggleLike,
              onOpenRepost: this.cbOnOpenRepost,
              onDelete: this.cbOnDelete,
              isSwipeClickBlocked: this.cbIsSwipeClickBlocked
            })
          }
          .width('100%')
          .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
            const h: number = Number(n.height);
            if (Number.isFinite(h) && h > 20) {
              this.sharedMeasuredCardH.set(this.cardMeasureKey(entry.item.id), h);
            }
          })
        },
        (entry: DynBucketEntry) => entry.item.id
      )
      if (this.resolveColumnWindow(colIdx, this.colLen(colIdx)).bottomSpacerVp > 0) {
        Blank()
          .height(this.resolveColumnWindow(colIdx, this.colLen(colIdx)).bottomSpacerVp)
      }
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  skeletonCardView() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Row()
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(this.pal.surface2)
        Column({ space: 6 }) {
          Row()
            .width('42%')
            .height(12)
            .borderRadius(6)
            .backgroundColor(this.pal.surface2)
          Row()
            .width('26%')
            .height(9)
            .borderRadius(4.5)
            .backgroundColor(this.pal.surface2)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row()
        .width('92%')
        .height(12)
        .borderRadius(6)
        .backgroundColor(this.pal.surface2)
      Row()
        .width('68%')
        .height(12)
        .borderRadius(6)
        .backgroundColor(this.pal.surface2)
      Row()
        .width('100%')
        .aspectRatio(1.77)
        .borderRadius(this.dynBoxLayout().continuous ? this.dynBoxLayout().mediaRadius : Tokens.rMd)
        .backgroundColor(this.pal.surface2)
    }
    .width('100%')
    .padding(this.dynBoxLayout().continuous && !this.dynBoxLayout().showCardChrome ? resolvePagePad(this.winWidthVp) : 12)
    .borderRadius(this.dynBoxLayout().continuous ? this.dynBoxLayout().cardRadius : Tokens.rLg)
    .backgroundColor(this.dynBoxLayout().continuous
      ? (this.dynBoxLayout().showCardChrome ? this.pal.surface : (!this.themeDark ? this.pal.surface : Color.Transparent))
      : Mat.cardBg(this.hdsOn, this.pal))
    .border(this.dynBoxLayout().continuous
      ? (this.dynBoxLayout().showCardChrome
        ? { width: 0.5, color: this.pal.lineSoft }
        : { width: { bottom: 0.5 }, color: this.pal.lineSoft })
      : Mat.cardBorder(this.hdsOn, this.pal))
  }

  @Builder
  loadingSkeletonView() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        if (this.upMid === 0) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.wand_and_stars'))
              .fontSize(16)
              .fontColor([this.pal.accent])
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(this.pal.accentSoft)
        } else if (this.upFace !== '') {
          Image(this.upFace)
            .width(34)
            .height(34)
            .borderRadius(17)
            .objectFit(ImageFit.Cover)
            .autoResize(true)
            .sourceSize(resolveDynamicMediaSourceSize('avatar_strip'))
            .backgroundColor(this.pal.surface2)
        }

        Column({ space: 2 }) {
          Text(this.displayUpName())
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text('正在加载动态...')
            .fontSize(11)
            .fontColor(this.pal.dim2)
            .maxLines(1)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        LoadingProgress()
          .width(18)
          .height(18)
          .color(this.pal.accent)
      }
      .width('100%')
      .padding({
        left: this.dynBoxLayout().continuous && !this.dynBoxLayout().showCardChrome ? resolvePagePad(this.winWidthVp) : 12,
        right: this.dynBoxLayout().continuous && !this.dynBoxLayout().showCardChrome ? resolvePagePad(this.winWidthVp) : 12,
        top: 10,
        bottom: 10
      })
      .borderRadius(this.dynBoxLayout().continuous ? this.dynBoxLayout().cardRadius : Tokens.rLg)
      .backgroundColor(this.dynBoxLayout().continuous
        ? (this.dynBoxLayout().showCardChrome ? this.pal.surface : (!this.themeDark ? this.pal.surface : Color.Transparent))
        : Mat.cardBg(this.hdsOn, this.pal))
      .border(this.dynBoxLayout().continuous
        ? (this.dynBoxLayout().showCardChrome
          ? { width: 0.5, color: this.pal.lineSoft }
          : { width: { bottom: 0.5 }, color: this.pal.lineSoft })
        : Mat.cardBorder(this.hdsOn, this.pal))
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        if (!this.isPaneActive() || this.callbacks.isSwipeClickBlocked()) {
          return;
        }
        void this.loadFeed(true, false);
      })

      if (this.resolvedCols >= 2) {
        Row({ space: this.dynBoxLayout().colGap }) {
          Column({ space: 10 }) {
            this.skeletonCardView()
          }
          .layoutWeight(1)
          Column({ space: 10 }) {
            this.skeletonCardView()
          }
          .layoutWeight(1)
          if (this.resolvedCols >= 3) {
            Column({ space: 10 }) {
              this.skeletonCardView()
            }
            .layoutWeight(1)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      } else {
        this.skeletonCardView()
        this.skeletonCardView()
      }
    }
    .width('100%')
    .constraintSize(
      this.layoutMode === 'large' && DynamicLayoutCalc.largeReadingMaxWidth(this.winWidthVp) > 0
        ? { maxWidth: DynamicLayoutCalc.largeReadingMaxWidth(this.winWidthVp) }
        : {}
    )
  }

  @Builder
  upLiveBannerView() {
    if (this.upMid > 0 && this.isLive && this.liveRoomId > 0) {
      Row({ space: 8 }) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(3.5)
          .backgroundColor(this.pal.accent)
        Text('正在直播')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.accent)
        Text(this.liveBannerTitle())
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text('进入 >')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
      }
      .width('100%')
      .padding(this.dynBoxLayout().liveBannerFlat
        ? { left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 9, bottom: 9 }
        : { left: 12, right: 12, top: 9, bottom: 9 })
      .borderRadius(this.dynBoxLayout().liveBannerFlat ? 0 : (this.dynBoxLayout().continuous ? 6 : Tokens.rMd))
      .backgroundColor(this.dynBoxLayout().liveBannerFlat
        ? (!this.themeDark ? this.pal.surface : Color.Transparent)
        : (this.dynBoxLayout().continuous ? this.pal.surface : Mat.cardBg(this.hdsOn, this.pal)))
      .border(this.dynBoxLayout().liveBannerFlat
        ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
        : (this.dynBoxLayout().continuous ? { width: 0.5, color: this.pal.lineSoft } : Mat.cardBorder(this.hdsOn, this.pal)))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .onClick(() => {
        if (!this.isPaneActive() || this.callbacks.isSwipeClickBlocked()) {
          return;
        }
        HeroTransition.clearPendingPlayerSource();
        this.callbacks.onOpenLive(
          this.liveRoomId,
          this.liveTitle,
          this.upFace,
          this.upName,
          this.upMid,
          this.upFace
        );
      })
    }
  }

  @Builder
  liveUpsStrip() {
    if (this.dynShowUpBar && this.upMid === 0 && this.currentLiveUps().length > 0) {
      Column({ space: 6 }) {
        Row({ space: 6 }) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(3.5)
            .backgroundColor(this.pal.accent)
          Text('正在直播 (' + this.currentLiveUps().length + ')')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
          Blank()
          Text('全部关注直播 >')
            .fontSize(11.5)
            .fontColor(this.pal.accent)
            .onClick(() => {
              if (!this.isPaneActive() || this.callbacks.isSwipeClickBlocked()) {
                return;
              }
              this.callbacks.onOpenAllFollowLive();
            })
        }
        .width('100%')
        .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })

        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.currentLiveUps(), (lu: DynamicLiveUpItem) => {
              Row({ space: 9 }) {
                Stack({ alignContent: Alignment.Bottom }) {
                  Image(lu.face)
                    .width(42)
                    .height(42)
                    .borderRadius(21)
                    .objectFit(ImageFit.Cover)
                    .autoResize(true)
                    .sourceSize(resolveDynamicMediaSourceSize('avatar_strip'))
                    .backgroundColor(this.pal.surface2)
                    .border({ width: 2, color: this.pal.accent })
                  Text('直播')
                    .fontSize(8.5)
                    .maxFontScale(1.15)
                    .maxLines(1)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.pal.accent)
                    .offset({ y: 3 })
                }
                .width(42)
                .height(46)

                Column({ space: 2 }) {
                  Text(this.upRemarkRev >= 0 ? PrefsStore.formatUpName(lu.mid, lu.uname) : lu.uname)
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.pal.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (lu.title !== '') {
                    Text(lu.title)
                      .fontSize(11)
                      .fontColor(this.pal.dim)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .constraintSize({ maxWidth: 132 })
              }
              .padding({ left: 10, right: 12, top: 7, bottom: 7 })
              .borderRadius(this.dynBoxLayout().liveStripCardRadius)
              .backgroundColor(this.dynBoxLayout().continuous ? this.pal.surface2 : Mat.cardBg(this.hdsOn, this.pal))
              .border(this.dynBoxLayout().continuous ? { width: 0.5, color: this.pal.lineSoft } : Mat.cardBorder(this.hdsOn, this.pal))
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                if (!this.isPaneActive() || this.callbacks.isSwipeClickBlocked()) {
                  return;
                }
                HeroTransition.clearPendingPlayerSource();
                this.callbacks.onOpenLive(lu.roomId, lu.title, lu.cover, lu.uname, lu.mid, lu.face);
              })
            }, (lu: DynamicLiveUpItem) => 'dlive_sw_' + lu.roomId)
          }
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 2, bottom: 2 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .align(Alignment.Start)
        .scrollBar(BarState.Off)
        .width('100%')
        .onTouch((ev: TouchEvent) => {
          this.callbacks.onHorizBarTouch(ev);
        })
      }
      .width('100%')
    }
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Refresh({ refreshing: $$this.refreshing, refreshingContent: this.hiddenRefreshContent }) {
        Scroll(this.scroller) {
          Column({ space: PULL_REFRESH_HOME_COLUMN_SPACE_VP }) {
            if (canRenderPullRefreshInScrollSpacer(this.contentTopPadVp())) {
              FloatingRefreshTopSpacer({
                topPadVp: this.contentTopPadVp(),
                refreshing: this.refreshing,
                triggerOffsetVp: PULL_REFRESH_TRIGGER_OFFSET_VP,
                indicatorId: this.upMid === 0 ? 'dynamic_pull_refresh_indicator' : ('dynamic_swiper_refresh_' + this.upMid),
                controller: this.pullRefreshCtrl
              })
            } else {
              Blank()
                .height(this.contentTopPadVp())
            }

            this.liveUpsStrip()

          Column({ space: this.dynBoxLayout().continuous && !this.dynBoxLayout().showCardChrome ? 0 : 10 }) {
            this.upLiveBannerView()

            if (this.loading && this.items.length === 0) {
              this.loadingSkeletonView()
            } else if (this.items.length === 0) {
              EmptyStateView({
                symbol: $r('sys.symbol.bolt'),
                title: this.upMid > 0 ? '该 UP 主暂时没有动态' : '暂时没有动态',
                desc: this.errorMsg,
                actionLabel: '重新加载',
                onAction: () => {
                  if (!this.isPaneActive() || this.callbacks.isSwipeClickBlocked()) {
                    return;
                  }
                  void this.loadFeed(true, false);
                }
              })
            } else {
              Column() {
                Row({ space: this.dynBoxLayout().colGap }) {
                  this.masonryColumn(0)
                  if (this.resolvedCols >= 2) {
                    this.masonryColumn(1)
                  }
                  if (this.resolvedCols >= 3) {
                    this.masonryColumn(2)
                  }
                  if (this.resolvedCols >= 4) {
                    this.masonryColumn(3)
                  }
                  if (this.resolvedCols >= 5) {
                    this.masonryColumn(4)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
              }
              .width('100%')
              .constraintSize(
                this.layoutMode === 'large' && DynamicLayoutCalc.largeReadingMaxWidth(this.winWidthVp) > 0
                  ? { maxWidth: DynamicLayoutCalc.largeReadingMaxWidth(this.winWidthVp) }
                  : {}
              )

              if (this.hasMore) {
                Row({ space: 8 }) {
                  if (this.loadingMore) {
                    LoadingProgress().width(18).height(18).color(this.pal.accent)
                    Text('正在加载更多...').fontSize(Tokens.fsCaption).fontColor(this.pal.dim2)
                  } else {
                    Text('加载更多动态')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(this.pal.dim2)
                      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.pal.surface2)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                      .onClick(() => {
                        if (!this.isPaneActive() || this.callbacks.isSwipeClickBlocked()) {
                          return;
                        }
                        Haptics.tap();
                        void this.loadFeed(false, false);
                      })
                  }
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding({ top: this.dynBoxLayout().continuous ? 12 : 6, bottom: this.dynBoxLayout().continuous ? 6 : 0 })
              }
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          .padding({ left: this.dynBoxLayout().outerPadH, right: this.dynBoxLayout().outerPadH })

          ShellBottomSpacer({
            baseReserveVp: isShellSideRailActive(this.tabletNavMode, this.winWidthVp)
              ? resolveSideRailContentBottomReserveVp(this.bottomInset, 18)
              : resolveDockContentReserveVp(this.bottomInset, Tokens.dockReserve, 18, this.dockBottomOffsetVp),
            baseExtraVp: 18,
            winWidthVp: this.winWidthVp
          })
        }
        .width('100%')
        .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
          const h: number = Number(n.height);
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
      .onWillScroll((_xOffset: number, _yOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): OffsetResult | void => {
        if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
          return { xOffset: 0, yOffset: 0 };
        }
        return undefined;
      })
      .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
        const h: number = Number(n.height);
        if (Number.isFinite(h) && h > 160) {
          this.scrollViewportH = h;
          this.syncMasonryWindows(this.lastWindowScrollY, false, !this.isPaneActive());
        }
      })
      .onDidScroll((_xOffset: number, _yOffset: number, scrollState: ScrollState) => {
        const y: number = this.scroller.currentOffset().yOffset;
        this.lastScrollY = y;
        this.syncMasonryWindows(y, false, !this.isPaneActive());
        if (!this.isPaneActive()) {
          return;
        }
        if ((scrollState !== ScrollState.Idle) !== this.lastExternalScrollActive) {
          this.lastExternalScrollActive = scrollState !== ScrollState.Idle;
          HomeRcmdCache.setExternalScrollActive(this.externalScrollKey(), scrollState !== ScrollState.Idle);
        }
        const isSc: boolean = y > 10;
        if (isSc !== this.lastReportedScrolled) {
          this.lastReportedScrolled = isSc;
          this.callbacks.onScrolledChange(this.upMid, isSc);
          setShellTabScrolled('1', isSc);
        }
        const autoHideActive: boolean = this.shellTab === 1 && (this.topBarAutoHide || this.dockAutoHide);
        if (autoHideActive) {
          if (this.items.length === 0) {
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
      })
      .onScrollFrameBegin((offset: number, _state: ScrollState): OnScrollFrameBeginHandlerResult => {
        if (this.isPaneActive() && this.hasMore && !this.loading && !this.loadingMore && this.items.length > 0 &&
          !isLoadMoreAutoCooldownActive(Date.now(), this.loadMoreAutoCooldownUntil, false) &&
          shouldTriggerFrameBeginLoadMore(offset, this.lastWindowScrollY, this.scrollViewportH, this.scrollContentH)) {
          void this.loadFeed(false, false);
        }
        return { offsetRemain: offset };
      })
      .onScrollStop(() => {
        if (this.lastExternalScrollActive) {
          this.lastExternalScrollActive = false;
        }
        HomeRcmdCache.setExternalScrollActive(this.externalScrollKey(), false);
        if (!this.isPaneActive()) {
          return;
        }
        const y: number = this.scroller.currentOffset().yOffset;
        this.lastScrollY = y;
        this.syncMasonryWindows(y, true, false);
        const isSc: boolean = y > 10;
        this.lastReportedScrolled = isSc;
        setShellTabScrolled('1', isSc);
        this.topBarTracker.resetAccum();
        if (this.shellTab === 1 && y <= 20) {
          setTopBarHidden(false);
          setDockHidden(false);
        }
        if (this.hasMore && !this.loading && !this.loadingMore && this.items.length > 0 &&
          !isLoadMoreAutoCooldownActive(Date.now(), this.loadMoreAutoCooldownUntil, false) &&
          shouldTriggerBottomLoadMore(y, this.scrollViewportH, this.scrollContentH, false)) {
          void this.loadFeed(false, false);
        }
      })
      .onScrollEdge((edge: Edge) => {
        if (!this.isPaneActive()) {
          return;
        }
        if (edge === Edge.Top && this.shellTab === 1) {
          this.topBarTracker.reset(0);
          setTopBarHidden(false);
          setDockHidden(false);
          setShellTabScrolled('1', false);
          return;
        }
        if (edge === Edge.Bottom && this.hasMore && !this.loading && !this.loadingMore && this.items.length > 0 &&
          !isLoadMoreAutoCooldownActive(Date.now(), this.loadMoreAutoCooldownUntil, false)) {
          void this.loadFeed(false, false);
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
      if (shouldSuppressDuplicateOnRefreshing(this.refreshInFlight, false)) {
        return;
      }
      Haptics.soft();
      this.topBarTracker.reset(0);
      setTopBarHidden(false);
      setDockHidden(false);
      setShellTabScrolled('1', false);
      void this.performPullRefresh();
    })
    .width('100%')
    .height('100%')

      if (!canRenderPullRefreshInScrollSpacer(this.contentTopPadVp())) {
        FloatingRefreshOverlay({
          firstCardRestTopVp: this.contentTopPadVp() + PULL_REFRESH_HOME_COLUMN_SPACE_VP,
          refreshing: this.refreshing,
          triggerOffsetVp: PULL_REFRESH_TRIGGER_OFFSET_VP,
          indicatorId: this.upMid === 0 ? 'dynamic_pull_refresh_indicator' : ('dynamic_swiper_refresh_' + this.upMid),
          controller: this.pullRefreshCtrl
        })
      }
    }
    .width('100%')
    .height('100%')
    .clip(true)
  }
}
