import { BREAKPOINT_SM_END, resolveBangumiColumns, resolvePagePad } from '../../common/Adaptive';
import { ChargeContentLabel, ChargeCoverBadge } from '../../common/ChargeContentLabel';
import { EmptyStateView, FloatingBarSpec } from '../../common/Chrome';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { SafeArea } from '../../common/SafeArea';
import { SegmentOption } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { BangumiCardItem, PlayerRouteParam, StoryRouteParam, UpSpaceRouteParam, VideoCardItem } from '../../common/Types';
import { BiliFeedApi, FeedResult } from '../../core/api/BiliFeedApi';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import { BiliHttp } from '../../core/net/BiliHttp';
import { avToBv } from '../../core/net/Md5';
import { NetUtil } from '../../core/net/NetUtil';
import { LocalMpdServer } from '../../core/player/DashMpdBuilder';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { setDockHidden, setShellTabScrolled, setTopBarHidden, TopBarScrollTracker } from '../shell/ShellTopBar';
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

const HOME_TABS: SegmentOption[] = [
  { id: 'rcmd', label: '推荐' },
  { id: 'hot', label: '热门' },
  { id: 'bangumi', label: '番剧' },
  { id: 'rank', label: '排行' },
  { id: 'live', label: '直播' }
];

interface HomeSubSpec {
  key: string;
  strId: string;
  numId: number;
}

const HOT_SUB_SPECS: HomeSubSpec[] = [
  { key: 'popular', strId: 'popular', numId: 0 },
  { key: 'weekly', strId: 'weekly', numId: 0 },
  { key: 'precious', strId: 'precious', numId: 0 }
];

const BANGUMI_SUB_SPECS: HomeSubSpec[] = [
  { key: '1', strId: '', numId: 1 },
  { key: '4', strId: '', numId: 4 },
  { key: '3', strId: '', numId: 3 },
  { key: '2', strId: '', numId: 2 },
  { key: '5', strId: '', numId: 5 }
];

const RANK_SUB_SPECS: HomeSubSpec[] = [
  { key: '0', strId: '', numId: 0 },
  { key: '1', strId: '', numId: 1 },
  { key: '3', strId: '', numId: 3 },
  { key: '4', strId: '', numId: 4 },
  { key: '36', strId: '', numId: 36 },
  { key: '188', strId: '', numId: 188 },
  { key: '234', strId: '', numId: 234 },
  { key: '223', strId: '', numId: 223 },
  { key: '160', strId: '', numId: 160 },
  { key: '211', strId: '', numId: 211 },
  { key: '119', strId: '', numId: 119 },
  { key: '181', strId: '', numId: 181 }
];

const LIVE_SUB_SPECS: HomeSubSpec[] = [
  { key: '0', strId: '', numId: 0 },
  { key: '-1', strId: '', numId: -1 },
  { key: '2', strId: '', numId: 2 },
  { key: '3', strId: '', numId: 3 },
  { key: '6', strId: '', numId: 6 },
  { key: '1', strId: '', numId: 1 },
  { key: '9', strId: '', numId: 9 },
  { key: '5', strId: '', numId: 5 }
];

function subSpecsForTab(tabId: string): HomeSubSpec[] {
  if (tabId === 'hot') {
    return HOT_SUB_SPECS;
  }
  if (tabId === 'bangumi') {
    return BANGUMI_SUB_SPECS;
  }
  if (tabId === 'rank') {
    return RANK_SUB_SPECS;
  }
  if (tabId === 'live') {
    return LIVE_SUB_SPECS;
  }
  return [];
}

class HomePaneBridge {
  ensureLoaded: (triggerBloom: boolean) => void = () => {};
  scrollToTop: (andRefresh: boolean) => void = () => {};
  refresh: (triggerBloom: boolean) => void = () => {};
  onAuthRefresh: () => void = () => {};
  switchSubStr: (next: string) => void = () => {};
  switchSubNum: (next: number) => void = () => {};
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
@Component
struct HomeFeedCanvas {
  tabId: string = 'rcmd';
  initialSubStr: string = 'popular';
  initialSubNum: number = 0;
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
  @Provide('homeMorphAnchor') morphAnchorIdx: number = 0;
  @Provide('homeListEntered') listEntered: boolean = true;
  @Provide('homeBloomSession') bloomSession: number = 0;
  @Provide('homeBloomActive') bloomActive: boolean = false;
  @Provide('homeIndexMapRev') indexMapRev: number = 0;

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('itemEnterAnim') itemEnterAnim: string = 'scale';
  @StorageLink('immersiveCoverOn') @Watch('onImmersiveCoverChange') immersiveCoverOn: boolean = false;
  @StorageLink('immersiveCoverAutoPlay') immersiveCoverAutoPlay: boolean = false;
  @StorageLink('shellTab') shellTab: number = 0;
  @StorageLink('topBarAutoHide') topBarAutoHide: boolean = false;
  @StorageLink('storyAutoVertical') storyAutoVertical: boolean = true;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink('effectiveFontScale') effectiveFontScale: number = 1.0;

  @State private subIdStr: string = 'popular';
  @State private subIdNum: number = 0;
  @State private items: VideoCardItem[] = [];
  @State private bangumis: BangumiCardItem[] = [];
  @State private loading: boolean = false;
  @State private refreshing: boolean = false;
  @State private loadingMore: boolean = false;
  @State private followLiveHasMore: boolean = false;
  @State private errorMsg: string = '';
  @State private failedHeroCoverUrls: string[] = [];
  @State private windowStart: number = 0;
  @State private windowEnd: number = 28;

  private scroller: Scroller = new Scroller();
  private indexMap: Map<string, number> = new Map<string, number>();
  private appendOrderMap: Map<string, number> = new Map<string, number>();
  private heroCoverLatched: Map<string, string> = new Map<string, string>();
  private scrollViewportH: number = 720;
  private lastPrefetchLoadMoreAt: number = 0;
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
  private lastOpenPushAt: number = 0;
  private scrollContentH: number = 0;
  private autoFillKey: string = '';
  private lastScrollY: number = 0;
  private topBarTracker: TopBarScrollTracker = new TopBarScrollTracker();
  private lastHeroSwipeAt: number = 0;
  private lastHeroLongPressAt: number = 0;
  private pendingMorphScrollY: number = -1;
  private pendingMorphShouldScroll: boolean = false;
  private pendingResizeHasAnchor: boolean = false;
  private pendingResizeAnchorIdx: number = 0;
  private pendingResizeDeltaInside: number = 0;
  private pendingViewportSync: boolean = false;

  private syncViewportFromUpstream(): void {
    this.pendingViewportSync = false;
    if (this.feedWinWidthVp !== this.upstreamWinWidthVp) {
      this.feedWinWidthVp = this.upstreamWinWidthVp;
    }
    if (this.feedWidthVp !== this.upstreamFeedWidthVp) {
      this.feedWidthVp = this.upstreamFeedWidthVp;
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
    this.subIdStr = this.initialSubStr;
    this.subIdNum = this.initialSubNum;
    this.syncViewportFromUpstream();
    this.bindBridge();
    if (this.isActive) {
      this.ensureLoaded(true);
    }
  }

  private onActiveChange(): void {
    if (this.isActive) {
      this.topBarTracker.reset(this.lastScrollY);
      setShellTabScrolled('0:' + this.tabId, this.lastScrollY > 12);
      if (this.pendingViewportSync || this.feedWinWidthVp !== this.upstreamWinWidthVp || this.feedWidthVp !== this.upstreamFeedWidthVp) {
        this.syncViewportFromUpstream();
      }
      this.ensureLoaded(false);
    } else {
      HomeRcmdCache.setScrollActive(false);
    }
  }

  aboutToDisappear(): void {
    this.saveCurrentToCache();
    HomeRcmdCache.setScrollActive(false);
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
  }

  private bindBridge(): void {
    this.bridge.ensureLoaded = (triggerBloom: boolean) => {
      if (this.pendingViewportSync || this.feedWinWidthVp !== this.upstreamWinWidthVp || this.feedWidthVp !== this.upstreamFeedWidthVp) {
        this.syncViewportFromUpstream();
      }
      this.ensureLoaded(triggerBloom);
    };
    this.bridge.scrollToTop = (andRefresh: boolean) => {
      this.topBarTracker.reset(0);
      setTopBarHidden(false);
      setDockHidden(false);
      setShellTabScrolled('0:' + this.tabId, false);
      this.scroller.scrollTo({
        xOffset: 0,
        yOffset: 0,
        animation: { curve: Motion.unifiedElasticScroll }
      });
      if (andRefresh) {
        void this.loadChannel(true, true);
      }
    };
    this.bridge.refresh = (triggerBloom: boolean) => {
      this.hasLoadedOnce = true;
      void this.loadChannel(true, triggerBloom);
    };
    this.bridge.onAuthRefresh = () => {
      this.handleAuthRefresh();
    };
    this.bridge.isMorphArmed = () => {
      return this.morphArmed;
    };
    this.bridge.armMorphPreFrame = () => {
      this.morphArmed = true;
    };
    this.bridge.disarmMorph = () => {
      this.morphArmed = false;
      this.morphActive = false;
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

  private hasSubBar(): boolean {
    return this.tabId !== 'rcmd';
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
    if (this.tabId === 'bangumi') {
      if (this.bangumis.length > 0) {
        this.sharedBangumiCache.set(this.subIdNum, this.bangumis.slice());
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
    return HomeFilterEngine.filterVideosForScope(raw, 'rcmd');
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
        this.setFeedItems(session, false);
        if (triggerBloom) {
          this.triggerWaveReveal();
        } else {
          this.listEntered = true;
        }
        HomeRcmdCache.scheduleRefill(this.recommendPageSize(), session);
        return;
      }

      const autoRefreshOnEnter: boolean = PrefsStore.settings().enterAutoRefresh;
      const snap: VideoCardItem[] = this.loadValidHomeSnapshot();
      if (!autoRefreshOnEnter && snap.length > 0) {
        this.firstRcmdLoaded = true;
        this.pageNum = 2;
        this.setFeedItems(snap, false);
        this.listEntered = true;
        HomeRcmdCache.setSessionItems(snap);
        this.markRcmdDisplayed(snap);
        HomeRcmdCache.cacheItemsCoversInBackground(snap);
        LocalMpdServer.shared().preconnectCdn();
        HomeRcmdCache.scheduleRefill(this.recommendPageSize(), snap);
        DiagLog.record('CACHE', 'RCMD_COLD_KEEP_SNAP items=' + String(snap.length));
        return;
      }

      const pooled: VideoCardItem[] | null = HomeRcmdCache.consumeNextSet(
        snap.length > 0 ? this.buildDedupKeySet(snap) : undefined
      );
      if (pooled !== null && pooled.length > 0) {
        const keepOld: boolean = PrefsStore.settings().keepOldRcmdOnRefresh;
        const prevSnap: VideoCardItem[] = keepOld ? snap : [];
        const display: VideoCardItem[] = (keepOld && prevSnap.length > 0)
          ? this.mergeKeepOldRcmd(pooled, prevSnap)
          : pooled;
        this.firstRcmdLoaded = true;
        this.pageNum = 2;
        this.setFeedItems(display, false);
        this.triggerWaveReveal();
        PrefsStore.saveHomeSnapshot(display, HomeRcmdCache.snapshotContextKey());
        HomeRcmdCache.setSessionItems(display);
        this.markRcmdDisplayed(pooled);
        LocalMpdServer.shared().preconnectCdn();
        HomeRcmdCache.scheduleRefill(this.recommendPageSize(), display);
        return;
      }

      if (snap.length > 0) {
        this.setFeedItems(snap, false);
        this.triggerWaveReveal();
        void this.loadChannel(true, false);
        return;
      }
      void this.loadChannel(true, true);
      return;
    }

    if (this.tabId === 'bangumi') {
      const cachedBgm: BangumiCardItem[] | undefined = this.sharedBangumiCache.get(this.subIdNum);
      if (cachedBgm !== undefined && cachedBgm.length > 0) {
        this.bangumis = cachedBgm.slice();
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

  private heroOffsetVp(): number {
    return this.heroCount() > 0 ? 220 : 0;
  }

  private pagePadVp(): number {
    return resolvePagePad(this.feedWinWidthVp);
  }

  private bangumiItemWidthPercent(): string {
    const cols: number = resolveBangumiColumns(this.feedWinWidthVp);
    return (100 / cols).toFixed(4) + '%';
  }

  private captureWinWidthAnchor(prevWinW: number, prevFeedW: number, nextWinW: number): void {
    this.pendingResizeHasAnchor = false;
    if (this.tabId === 'bangumi') {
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
        this.effectiveFontScale
      );
      const oldRect: CardRect = HomeLayoutCalc.rectOf(
        this.pendingResizeAnchorIdx,
        this.layoutMode,
        prevFeedW,
        prevWinW,
        this.effectiveFontScale
      );
      this.pendingResizeDeltaInside = gridVisibleY - oldRect.y;
      this.pendingResizeHasAnchor = true;
    }
  }

  private restoreWinWidthAnchor(): void {
    if (!this.pendingResizeHasAnchor || this.tabId === 'bangumi') {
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
        this.effectiveFontScale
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

  private computeWindowBounds(scrollY: number, layout: string, gridLen: number): number[] {
    if (gridLen <= 0) {
      return [0, 28];
    }
    const probe: CardRect = HomeLayoutCalc.rectOf(0, layout, this.feedWidthVp, this.feedWinWidthVp, this.effectiveFontScale);
    const rowStep: number = Math.max(60, probe.h + probe.gapY);
    const cols: number = Math.max(1, probe.cols);
    const vpH: number = this.scrollViewportH > 160 ? this.scrollViewportH : 780;
    const gridTopOff: number = FloatingBarSpec.contentTopPad(this.topInset, this.hasSubBar()) + this.heroOffsetVp();
    const relY: number = Math.max(0, scrollY - gridTopOff);
    const overscanTop: number = Math.max(760, vpH * 1.15);
    const overscanBottom: number = Math.max(960, vpH * 1.45);
    const startRow: number = Math.max(0, Math.floor((relY - overscanTop) / rowStep));
    const endRow: number = Math.max(startRow + 4, Math.ceil((relY + vpH + overscanBottom) / rowStep));
    const startIdx: number = Math.max(0, Math.min(startRow * cols, Math.max(0, gridLen - 1)));
    const endIdx: number = Math.max(startIdx + cols * 4, endRow * cols);
    return [startIdx, endIdx];
  }

  /** 分块可视窗裁剪：在保持 Stack + 确定性坐标一镜到底能力的同时，将常驻卡片数恒定控制在可视区前后缓冲区内 */
  private syncViewportWindow(scrollY: number, force: boolean, layoutOverride?: string): void {
    if (this.tabId === 'bangumi') {
      return;
    }
    const gridLen: number = this.gridItems().length;
    if (gridLen === 0) {
      if (this.windowStart !== 0 || this.windowEnd !== 28) {
        this.windowStart = 0;
        this.windowEnd = 28;
      }
      return;
    }
    const layout: string = layoutOverride !== undefined ? layoutOverride : this.layoutMode;
    const probe: CardRect = HomeLayoutCalc.rectOf(0, layout, this.feedWidthVp, this.feedWinWidthVp, this.effectiveFontScale);
    const rowStep: number = Math.max(60, probe.h + probe.gapY);
    const cols: number = Math.max(1, probe.cols);
    const vpH: number = this.scrollViewportH > 160 ? this.scrollViewportH : 780;
    const gridTopOff: number = FloatingBarSpec.contentTopPad(this.topInset, this.hasSubBar()) + this.heroOffsetVp();
    const relY: number = Math.max(0, scrollY - gridTopOff);

    if (!force) {
      const visibleStartRow: number = Math.max(0, Math.floor(relY / rowStep));
      const visibleEndRow: number = Math.ceil((relY + vpH) / rowStep);
      const marginRows: number = Math.max(2, Math.floor(Math.max(360, vpH * 0.45) / rowStep));
      const curStartRow: number = Math.floor(this.windowStart / cols);
      const curEndRow: number = Math.ceil(this.windowEnd / cols);
      const needShiftUp: boolean = this.windowStart > 0 && visibleStartRow < (curStartRow + marginRows);
      const needShiftDown: boolean = this.windowEnd < gridLen && visibleEndRow > (curEndRow - marginRows);
      if (!needShiftUp && !needShiftDown) {
        return;
      }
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
    if (this.tabId === 'bangumi') {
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
      this.effectiveFontScale
    );
    let targetScrollY: number = 0;
    if (scrollY > heroOff + 24 && gridCount > 0) {
      const oldRect: CardRect = HomeLayoutCalc.rectOf(anchorIdx, oldLayout, this.feedWidthVp, this.feedWinWidthVp, this.effectiveFontScale);
      const newRect: CardRect = HomeLayoutCalc.rectOf(anchorIdx, nextLayout, this.feedWidthVp, this.feedWinWidthVp, this.effectiveFontScale);
      const deltaInsideCard: number = gridVisibleY - oldRect.y;
      targetScrollY = Math.max(0, newRect.y + deltaInsideCard + heroOff + 10);
    }

    // 切列变形前取旧/新两套可视窗并集，保证起止同屏卡片均保持常驻完成一镜到底飞行
    const oldWin: number[] = this.computeWindowBounds(scrollY, oldLayout, gridCount);
    const newWin: number[] = this.computeWindowBounds(targetScrollY, nextLayout, gridCount);
    this.windowStart = Math.min(oldWin[0], newWin[0]);
    this.windowEnd = Math.max(oldWin[1], newWin[1]);

    this.morphAnchorIdx = anchorIdx;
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

  private setFeedItems(next: VideoCardItem[], animateReorder: boolean): void {
    const stabilized: VideoCardItem[] = this.stabilizeFeedIds(next);
    this.indexMap.clear();
    for (let i = 0; i < stabilized.length; i++) {
      this.indexMap.set(stabilized[i].id, i);
    }
    if (animateReorder) {
      this.morphArmed = true;
      this.armMorphWindow();
    } else {
      this.morphArmed = false;
      this.morphActive = false;
    }
    this.items = stabilized;
    this.indexMapRev += 1;
    this.syncViewportWindow(animateReorder ? this.lastScrollY : 0, true);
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
    if (animateAppend) {
      this.markAppendedCards(normalizedAdded);
    } else {
      this.appendOrderMap.clear();
    }
    this.items = merged;
    this.syncViewportWindow(this.lastScrollY, false);
  }

  private onImmersiveCoverChange(): void {
    if (this.tabId === 'rcmd') {
      this.indexMapRev += 1;
      this.syncViewportWindow(this.lastScrollY, true);
    }
  }

  private heroCount(): number {
    if (this.tabId !== 'rcmd' || !this.immersiveCoverOn || this.items.length < 4) {
      return 0;
    }
    return this.items.length >= 7 ? 5 : 3;
  }

  private heroItems(): VideoCardItem[] {
    const n: number = this.heroCount();
    return n > 0 ? this.items.slice(0, n) : [];
  }

  private gridItems(): VideoCardItem[] {
    const n: number = this.heroCount();
    return n > 0 ? this.items.slice(n) : this.items;
  }

  private visibleGridItems(): VideoCardItem[] {
    const grid: VideoCardItem[] = this.gridItems();
    const len: number = grid.length;
    if (len === 0) {
      return [];
    }
    const s: number = this.windowStart < 0 ? 0 : (this.windowStart >= len ? Math.max(0, len - 1) : this.windowStart);
    const e: number = this.windowEnd <= s ? Math.min(len, s + 24) : Math.min(len, this.windowEnd);
    if (s === 0 && e >= len) {
      return grid;
    }
    return grid.slice(s, e);
  }

  private lookupCardIndex(id: string): number {
    const idx: number | undefined = this.indexMap.get(id);
    if (idx === undefined) {
      return 0;
    }
    const off: number = this.heroCount();
    return idx >= off ? (idx - off) : 0;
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
    if (!this.isActive || dy <= 0 || this.loadingMore || this.loading || this.refreshing || !this.supportsLoadMore()) {
      return;
    }
    const now: number = Date.now();
    if ((now - this.lastPrefetchLoadMoreAt) < 420) {
      return;
    }
    const hasData: boolean = this.tabId === 'bangumi' ? this.bangumis.length > 0 : this.items.length > 0;
    if (!hasData || this.scrollContentH <= 120 || this.scrollViewportH <= 120) {
      return;
    }
    const remainVp: number = this.scrollContentH - (y + this.scrollViewportH);
    // 距底部约 2 屏内（<= 720vp）静默预拉取，屏外无感追加不触发全页重绘与入场动画风暴
    if (remainVp <= 720) {
      this.lastPrefetchLoadMoreAt = now;
      void this.loadChannel(false, false, remainVp > 160);
    }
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
      this.syncViewportWindow(this.lastScrollY, true);
    }, 920);
  }

  private effectiveCols(): number {
    return HomeLayoutCalc.colsFor(this.layoutMode, this.feedWinWidthVp);
  }

  private recommendPageSize(): number {
    // 首页首次加载与缓存池统一为 20 条，兼顾手机双列与平板五列首屏铺满
    return 20;
  }

  private maybeTriggerBottomLoadMore(y: number, forceShortList: boolean = false): void {
    const hasData: boolean = this.tabId === 'bangumi' ? this.bangumis.length > 0 : this.items.length > 0;
    if (!this.isActive || this.loadingMore || this.loading || !hasData || !this.supportsLoadMore()) {
      return;
    }
    if (this.scrollViewportH <= 100 || this.scrollContentH <= 100) {
      return;
    }
    const remaining: number = this.scrollContentH - (y + this.scrollViewportH);
    if (remaining <= 320 && (y > 4 || forceShortList)) {
      void this.loadChannel(false, false);
    }
  }

  private scheduleViewportFillCheck(): void {
    if (this.viewportFillTimer >= 0) {
      clearTimeout(this.viewportFillTimer);
    }
    const keyNow: string = this.currentCacheKey();
    this.viewportFillTimer = setTimeout(() => {
      this.viewportFillTimer = -1;
      if (!this.isActive || this.loadingMore || this.loading || !this.supportsLoadMore()) {
        return;
      }
      const hasData: boolean = this.tabId === 'bangumi' ? this.bangumis.length > 0 : this.items.length > 0;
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

  private mergeKeepOldRcmd(fresh: VideoCardItem[], oldItems: VideoCardItem[]): VideoCardItem[] {
    const seen: Set<string> = new Set<string>();
    const merged: VideoCardItem[] = [];
    for (let i = 0; i < fresh.length; i++) {
      const key: string = BiliFeedApi.canonicalVideoKey(fresh[i]);
      if (!seen.has(key)) {
        seen.add(key);
        merged.push(fresh[i]);
      }
    }
    for (let i = 0; i < oldItems.length && merged.length < 60; i++) {
      const key: string = BiliFeedApi.canonicalVideoKey(oldItems[i]);
      if (!seen.has(key)) {
        seen.add(key);
        merged.push(oldItems[i]);
      }
    }
    return merged;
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
    }, 1150);
  }

  private supportsLoadMore(): boolean {
    if (this.tabId === 'live' && this.subIdNum === -1) {
      return this.followLiveHasMore && this.items.length > 0;
    }
    return this.tabId === 'rcmd'
      || (this.tabId === 'hot' && this.subIdStr === 'popular')
      || this.tabId === 'bangumi'
      || this.tabId === 'live';
  }

  private async loadChannel(isRefresh: boolean, triggerBloom: boolean, silentPrefetch: boolean = false): Promise<void> {
    let seq: number = this.loadSeq;
    const wasEmpty: boolean = this.tabId === 'bangumi' ? this.bangumis.length === 0 : this.items.length === 0;
    if (isRefresh) {
      seq = ++this.loadSeq;
      this.clearRefreshFinishTimer();
      this.pageNum = 1;
      if (wasEmpty) {
        this.loading = true;
      } else {
        this.refreshing = true;
      }
      this.errorMsg = '';
    } else {
      if (this.loadingMore || this.loading) {
        return;
      }
      // 推荐流上滑加载优先无感命中本地预缓存池，避免触发无谓的 loadingMore 状态翻转与整页重绘
      if (this.tabId === 'rcmd') {
        const pooledMore: VideoCardItem[] | null = HomeRcmdCache.consumeNextSet(this.buildDedupKeySet(this.items), 0);
        if (pooledMore !== null && pooledMore.length > 0) {
          const prevLen: number = this.items.length;
          this.appendFeedItems(pooledMore, !silentPrefetch);
          if (prevLen < 24) {
            PrefsStore.saveHomeSnapshot(this.items, HomeRcmdCache.snapshotContextKey());
          }
          HomeRcmdCache.setSessionItems(this.items);
          this.markRcmdDisplayed(pooledMore);
          this.pageNum += 1;
          this.errorMsg = '';
          HomeRcmdCache.scheduleRefill(this.recommendPageSize(), this.items, false);
          return;
        }
      }
      this.loadingMore = true;
    }

    const subAtStart: string = this.subIdStr;
    const numAtStart: number = this.subIdNum;

    if (this.tabId === 'bangumi') {
      const list: BangumiCardItem[] = await BiliFeedApi.fetchBangumiIndex(numAtStart, this.pageNum, 21);
      if (seq !== this.loadSeq || this.subIdNum !== numAtStart) {
        return;
      }
      this.loading = false;
      this.refreshing = false;
      this.loadingMore = false;
      if (list.length > 0) {
        if (isRefresh) {
          this.bangumis = list;
          if (triggerBloom) {
            this.triggerWaveReveal();
          }
        } else {
          const mergedBgm: BangumiCardItem[] = this.bangumis.slice();
          for (let i = 0; i < list.length; i++) {
            mergedBgm.push(list[i]);
          }
          this.bangumis = mergedBgm;
        }
        this.sharedBangumiCache.set(numAtStart, this.bangumis.slice());
        this.pageNum += 1;
        this.errorMsg = '';
      } else if (isRefresh && this.bangumis.length === 0) {
        this.errorMsg = '暂时没有获取到番剧内容';
      }
      return;
    }

    let res: FeedResult = { items: [], error: '' };

    if (this.tabId === 'rcmd') {
      if (isRefresh) {
        const pooled: VideoCardItem[] | null = HomeRcmdCache.consumeNextSet(this.buildDedupKeySet(this.items), 0);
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
            const existingKeys: Set<string> = this.buildDedupKeySet(this.items);
            const freshAdded: VideoCardItem[] = [];
            for (let i = 0; i < pooled.length; i++) {
              const dk: string = BiliFeedApi.canonicalVideoKey(pooled[i]);
              if (!existingKeys.has(dk)) {
                freshAdded.push(pooled[i]);
              }
            }
            const merged: VideoCardItem[] = this.mergeKeepOldRcmd(pooled, this.items);
            const shouldAnimateMerge: boolean = this.firstRcmdLoaded;
            this.firstRcmdLoaded = true;
            if (triggerBloom && freshAdded.length > 0) {
              this.markAppendedCards(freshAdded);
            }
            this.setFeedItems(merged, shouldAnimateMerge);
          } else {
            this.firstRcmdLoaded = true;
            this.setFeedItems(pooled, false);
            if (triggerBloom) {
              this.triggerWaveReveal();
            }
          }
          PrefsStore.saveHomeSnapshot(this.items, HomeRcmdCache.snapshotContextKey());
          HomeRcmdCache.setSessionItems(this.items);
          this.markRcmdDisplayed(pooled);
          this.pageNum = 2;
          this.errorMsg = '';
          this.finishRefreshSmoothly();
          LocalMpdServer.shared().preconnectCdn();
          HomeRcmdCache.scheduleRefill(this.recommendPageSize(), this.items);
          this.scheduleViewportFillCheck();
          return;
        }
      }
      const idx: number = HomeRcmdCache.nextFreshIndex();
      this.freshIdx = idx;
      const rcmdExclude: Set<string> | undefined = this.items.length > 0 ? this.buildDedupKeySet(this.items) : undefined;
      res = await BiliFeedApi.fetchRecommend(idx, this.recommendPageSize(), isRefresh, rcmdExclude);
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
    } else if (numAtStart === -1) {
      res = await BiliFeedApi.fetchFollowingLive(this.pageNum, 29);
    } else {
      res = await BiliFeedApi.fetchLiveByArea(numAtStart, this.pageNum, 24);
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

    this.loading = false;
    this.refreshing = false;
    this.loadingMore = false;
    if (this.tabId === 'live' && numAtStart === -1) {
      this.followLiveHasMore = res.items.length >= 20;
    }

    if (res.items.length > 0) {
      if (isRefresh) {
        const keepOld: boolean = PrefsStore.settings().keepOldRcmdOnRefresh;
        if (this.tabId === 'rcmd' && this.items.length > 0 && (keepOld || (!triggerBloom && !this.firstRcmdLoaded))) {
          const existingKeys: Set<string> = this.buildDedupKeySet(this.items);
          const freshAdded: VideoCardItem[] = [];
          for (let i = 0; i < res.items.length; i++) {
            const dk: string = BiliFeedApi.canonicalVideoKey(res.items[i]);
            if (!existingKeys.has(dk)) {
              freshAdded.push(res.items[i]);
            }
          }
          const merged: VideoCardItem[] = this.mergeKeepOldRcmd(res.items, this.items);
          const shouldAnimateMerge: boolean = this.firstRcmdLoaded;
          this.firstRcmdLoaded = true;
          if (triggerBloom && freshAdded.length > 0) {
            this.markAppendedCards(freshAdded);
          }
          this.setFeedItems(merged, shouldAnimateMerge);
        } else {
          if (this.tabId === 'rcmd') {
            this.firstRcmdLoaded = true;
          }
          this.setFeedItems(res.items, false);
          if (triggerBloom) {
            this.triggerWaveReveal();
          }
        }
        if (this.tabId === 'rcmd') {
          if (res.degradedToGuest !== true) {
            PrefsStore.saveHomeSnapshot(this.items, HomeRcmdCache.snapshotContextKey());
            HomeRcmdCache.setSessionItems(this.items);
            this.markRcmdDisplayed(res.items);
          }
          HomeRcmdCache.cacheItemsCoversInBackground(res.items);
          if (res.degradedToGuest !== true) {
            HomeRcmdCache.scheduleRefill(this.recommendPageSize(), this.items);
          }
        } else {
          this.sharedItemsCache.set(this.currentCacheKey(), this.items.slice());
        }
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
        }
        if (this.tabId === 'rcmd') {
          if (res.degradedToGuest !== true) {
            if (prevLen < 24 && added.length > 0) {
              PrefsStore.saveHomeSnapshot(this.items, HomeRcmdCache.snapshotContextKey());
            }
            HomeRcmdCache.setSessionItems(this.items);
            if (added.length > 0) {
              this.markRcmdDisplayed(added);
            }
          }
          if (added.length > 0) {
            HomeRcmdCache.cacheItemsCoversInBackground(added);
          }
          if (res.degradedToGuest !== true) {
            HomeRcmdCache.scheduleRefill(this.recommendPageSize(), this.items, false);
          }
        } else {
          this.sharedItemsCache.set(this.currentCacheKey(), this.items.slice());
        }
      }
      this.pageNum += 1;
      this.errorMsg = '';
      LocalMpdServer.shared().preconnectCdn();
    } else if (isRefresh) {
      if (this.tabId === 'live' && numAtStart === -1) {
        this.setFeedItems([], false);
        this.errorMsg = res.error;
      } else if (this.items.length === 0) {
        this.errorMsg = res.error !== '' ? res.error : '暂时没有获取到内容';
      }
    }
  }

  private pushRouteAfterCleanNav(route: string, param: Object): void {
    if (this.deferredPushTimer >= 0) {
      clearTimeout(this.deferredPushTimer);
      this.deferredPushTimer = -1;
    }
    const flushed: boolean = HeroTransition.flushActiveNavTransition();
    if (flushed) {
      this.deferredPushTimer = setTimeout(() => {
        this.deferredPushTimer = -1;
        this.stack.pushPathByName(route, param);
      }, 24);
    } else {
      this.stack.pushPathByName(route, param);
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
    // 统一受「竖屏视频自动进 Story 连刷」总开关控制：
    // - 蜂窝网络开启省流阅读/流量提醒时仍走播放页确认拦截；
    // - 折叠屏展开态 / 平板宽屏保留在播放页采用左视频+右简介评论分栏排版，不强制跳转全屏 Story。
    const openCfg: AppSettings = PrefsStore.settings();
    const holdOnCellular: boolean = NetUtil.isCellular() && (openCfg.dataSaverReadMode || openCfg.cellularWarn);
    if (openCfg.storyAutoVertical &&
      !holdOnCellular &&
      this.feedWinWidthVp < BREAKPOINT_SM_END &&
      isPortraitVideoCard(item)) {
      HeroTransition.clearPendingPlayerSource();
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
      isChargeOnly: item.isChargeOnly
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
    PrefsStore.addLocalBlockedUp(item.ownerMid, item.ownerName);
    const remaining: VideoCardItem[] = this.items.filter((v: VideoCardItem) => v.ownerMid !== item.ownerMid);
    this.setFeedItems(remaining, true);
    if (this.tabId === 'rcmd') {
      HomeRcmdCache.removeByOwnerMid(item.ownerMid);
      HomeRcmdCache.setSessionItems(remaining);
      PrefsStore.saveHomeSnapshot(remaining, HomeRcmdCache.snapshotContextKey());
    } else {
      this.sharedItemsCache.set(this.currentCacheKey(), remaining.slice());
    }
    Toast.ok('已加入本地无限黑名单：「' + item.ownerName + '」');
  }

  private handleNotInterested(item: VideoCardItem, reason: VideoNotInterestedReason): void {
    const msg: string = applyVideoNotInterested(item, reason);
    const remaining: VideoCardItem[] = filterListAfterNotInterested(this.items, item, reason);
    this.setFeedItems(remaining, true);
    if (this.tabId === 'rcmd') {
      HomeRcmdCache.setSessionItems(remaining);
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

  build() {
    Refresh({ refreshing: $$this.refreshing }) {
      Scroll(this.scroller) {
        Column({ space: 10 }) {
          // 顶部导航留白（避让完全悬浮的液态玻璃顶栏与分区子栏）
          Blank().height(FloatingBarSpec.contentTopPad(this.topInset, this.hasSubBar()))

          if (this.loading && (this.tabId === 'bangumi' ? this.bangumis.length === 0 : this.items.length === 0)) {
            Column({ space: 12 }) {
              LoadingProgress()
                .width(34)
                .height(34)
                .color(Tokens.accent)
              Text(this.tabId === 'bangumi' ? '正在拉取番剧索引...' : '正在拉取精彩视频...')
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
          } else if (this.errorMsg !== '' && (this.tabId === 'bangumi' ? this.bangumis.length === 0 : this.items.length === 0)) {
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
          } else if (this.tabId === 'bangumi') {
            // 番剧 / 国创 / 纪录片 / 电影 / 电视剧 自适应海报网格（同步支持条目入场动效）
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              ForEach(this.bangumis, (b: BangumiCardItem, bIdx: number) => {
                Column({ space: 5 }) {
                  Stack({ alignContent: Alignment.BottomStart }) {
                    Image(b.cover)
                      .id('hl_home_bgm_' + b.seasonId + '_' + this.subIdNum)
                      .width('100%')
                      .aspectRatio(0.74)
                      .objectFit(ImageFit.Cover)
                      .borderRadius(Tokens.rMd)
                      .backgroundColor(Tokens.surface2)
                    if (b.badge !== '') {
                      Text(b.badge)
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
                      Text(b.indexShow !== '' ? b.indexShow : b.desc)
                        .fontSize(10)
                        .maxFontScale(1.15)
                        .fontColor('#F2FFFFFF')
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .constraintSize({ minWidth: 0 })
                        .layoutWeight(1)
                      if (b.score !== '') {
                        Text(b.score)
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
                    .borderRadius({ bottomLeft: Tokens.rMd, bottomRight: Tokens.rMd })
                    .linearGradient({
                      angle: 180,
                      colors: [['#00000000', 0.0], ['#C4000000', 1.0]]
                    })
                  }
                  .width('100%')
                  .clip(true)

                  Text(b.title)
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
                .width(this.bangumiItemWidthPercent())
                .padding({ left: 4, right: 4, bottom: 12 })
                .opacity((bIdx < Motion.BLOOM_MAX_ITEMS && this.bloomSession > 0 && Motion.isItemEnterAnimEnabled(this.itemEnterAnim) && !this.listEntered) ? 0 : 1)
                .animation((bIdx < Motion.BLOOM_MAX_ITEMS && this.bloomSession > 0 && Motion.isItemEnterAnimEnabled(this.itemEnterAnim) && this.listEntered)
                  ? Motion.itemEnterOpacityAnim(bIdx * 52, this.motionMode, this.itemEnterAnim)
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
                  ? Motion.itemEnterTransformAnim(bIdx * 52, this.motionMode, this.itemEnterAnim)
                  : null)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onTouch((ev: TouchEvent) => {
                  if (ev.type === TouchType.Down) {
                    PlayPreloadCache.warmBangumi(b.seasonId, b.epId, true);
                  } else if (ev.type === TouchType.Cancel) {
                    PlayPreloadCache.cancelTouchBangumi(b.seasonId, b.epId);
                  }
                })
                .onClick(() => {
                  Haptics.tap();
                  this.openBangumi(b, 'hl_home_bgm_' + b.seasonId + '_' + this.subIdNum);
                })
              }, (b: BangumiCardItem) => 'bgm_' + b.seasonId + '_' + this.subIdNum)
            }
            .width('100%')
            .padding({ left: this.pagePadVp() - 4, right: this.pagePadVp() - 4 })
          } else {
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
                        .backgroundColor(Tokens.surface2)
                        .syncLoad(this.resolveHeroCover(hero.cover).startsWith('file://'))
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
                            Text(this.storyAutoVertical ? '竖屏·Story' : '竖屏')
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
                      if (this.chargeVideoRev >= 0 && ChargeContentLabel.isCardChargeOnly(hero)) {
                        ChargeCoverBadge({ compact: false })
                          .position({ x: 10, y: 10 })
                      }
                    }
                    .width('100%')
                    .height('100%')
                    .borderRadius(Tokens.rLg)
                    .clip(true)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                    .onTouch((ev: TouchEvent) => {
                      if (!hero.isLive && hero.bvid !== '') {
                        if (ev.type === TouchType.Down) {
                          PlayPreloadCache.warmOnTouch(hero.bvid, hero.cid);
                        } else if (ev.type === TouchType.Cancel) {
                          PlayPreloadCache.cancelTouchPrewarm(hero.bvid, hero.cid);
                        }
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
                .borderRadius(Tokens.rLg)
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

            // 一镜到底确定性布局画布（分块可视窗 + 恒定 item.id，兼顾长列表 120Hz 流畅与切列一镜到底飞行）
            if (this.gridItems().length > 0) {
              Column() {
                Stack({ alignContent: Alignment.TopStart }) {
                  ForEach(this.visibleGridItems(), (item: VideoCardItem) => {
                    MorphVideoCard({
                      item: item,
                      lookupIndex: (id: string) => this.lookupCardIndex(id),
                      lookupAppendOrder: (id: string) => this.lookupAppendOrder(id),
                      onOpen: (v: VideoCardItem, gid: string) => {
                        this.openVideo(v, gid);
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
                    })
                  }, (item: VideoCardItem) => item.id)
                }
                .width('100%')
                .height(HomeLayoutCalc.totalHeight(this.gridItems().length, this.layoutMode, this.feedWidthVp, this.feedWinWidthVp, this.effectiveFontScale))
                .animation(this.morphActive ? Motion.baseElastic() : null)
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
              .padding({ left: this.pagePadVp(), right: this.pagePadVp() })
            }

            if (this.supportsLoadMore() && this.items.length > 0) {
              Row() {
                if (this.loadingMore) {
                  Row({ space: 8 }) {
                    LoadingProgress().width(16).height(16).color(Tokens.accent)
                    Text('正在加载更多内容...')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.dim)
                  }
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .transition(Motion.pillFloatTransition())
                } else {
                  Text('上滑触底自动加载更多')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.surface2)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                    .onClick(() => {
                      Haptics.tap();
                      void this.loadChannel(false, false);
                    })
                }
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 12, bottom: 8 })
            }
          }

          if (this.tabId === 'bangumi' && this.bangumis.length > 0) {
            Row({ space: 8 }) {
              if (this.loadingMore) {
                LoadingProgress().width(18).height(18).color(Tokens.accent)
                Text('正在加载更多...').fontSize(Tokens.fsCaption).fontColor(Tokens.dim2)
              } else {
                Text('上滑触底自动加载更多番剧')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    Haptics.tap();
                    void this.loadChannel(false, false);
                  })
              }
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 4, bottom: 8 })
          }

          Blank().height(this.bottomInset + Tokens.dockReserve + 18)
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
          this.syncViewportWindow(this.lastScrollY, false);
        }
      })
      .onScrollFrameBegin((offset: number, _state: ScrollState): OnScrollFrameBeginHandlerResult => {
        if (offset > 6) {
          const curY: number = this.lastScrollY;
          const shortOrBottom: boolean = this.scrollViewportH > 100 && this.scrollContentH > 100 &&
            (this.scrollContentH <= this.scrollViewportH + 60 || (curY + this.scrollViewportH) >= (this.scrollContentH - 180));
          if (shortOrBottom) {
            this.maybeTriggerBottomLoadMore(curY, true);
          }
        }
        return { offsetRemain: offset };
      })
      .onDidScroll((_xOffset: number, _yOffset: number, scrollState: ScrollState) => {
        const y: number = this.scroller.currentOffset().yOffset;
        setShellTabScrolled('0:' + this.tabId, y > 12);
        const dy: number = y - this.lastScrollY;
        if (this.isActive) {
          HomeRcmdCache.setScrollActive(scrollState !== ScrollState.Idle);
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
          const hasData: boolean = this.tabId === 'bangumi' ? this.bangumis.length > 0 : this.items.length > 0;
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
        if (y > this.lastScrollY) {
          this.maybeTriggerBottomLoadMore(y, false);
        }
        this.lastScrollY = y;
        if (this.isActive && !this.morphActive) {
          this.syncViewportWindow(y, false);
        }
        this.maybePrefetchLoadMore(y, dy);
      })
      .onScrollStop(() => {
        const y: number = this.scroller.currentOffset().yOffset;
        this.lastScrollY = y;
        setShellTabScrolled('0:' + this.tabId, y > 12);
        HomeRcmdCache.setScrollActive(false);
        this.topBarTracker.resetAccum();
        if (this.isActive && this.shellTab === 0 && y <= 20) {
          setTopBarHidden(false);
          setDockHidden(false);
        }
        if (this.isActive && !this.morphActive) {
          this.syncViewportWindow(y, false);
        }
        this.maybeTriggerBottomLoadMore(y, false);
      })
      .onScrollEdge((edge: Edge) => {
        if (edge === Edge.Top && this.isActive && this.shellTab === 0) {
          this.topBarTracker.reset(0);
          setTopBarHidden(false);
          setDockHidden(false);
          setShellTabScrolled('0:' + this.tabId, false);
          return;
        }
        const hasData: boolean = this.tabId === 'bangumi' ? this.bangumis.length > 0 : this.items.length > 0;
        if (edge === Edge.Bottom && !this.loadingMore && !this.loading && hasData && this.supportsLoadMore()) {
          void this.loadChannel(false, false);
        }
      })
    }
    .onRefreshing(() => {
      Haptics.soft();
      this.topBarTracker.reset(0);
      setTopBarHidden(false);
      setDockHidden(false);
      setShellTabScrolled('0:' + this.tabId, false);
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
struct HomeChannelPane {
  tabId: string = 'rcmd';
  initialSubStr: string = 'popular';
  initialSubNum: number = 0;
  bridge: HomePaneBridge = new HomePaneBridge();
  sharedItemsCache: Map<string, VideoCardItem[]> = new Map<string, VideoCardItem[]>();
  sharedBangumiCache: Map<number, BangumiCardItem[]> = new Map<number, BangumiCardItem[]>();
  isSwipeClickBlocked: () => boolean = () => false;
  onHeroTouchChange: (active: boolean, at: number) => void = () => {};
  onFeedWidthMeasure: (w: number) => void = () => {};

  @Prop isActive: boolean = false;

  @State private activeSubIdx: number = 0;

  private subSpecs: HomeSubSpec[] = [];
  private subBridges: Map<string, HomePaneBridge> = new Map<string, HomePaneBridge>();
  private subSwiperCtrl: SwiperController = new SwiperController();
  private subSwiperInitIdx: number = 0;

  aboutToAppear(): void {
    this.subSpecs = subSpecsForTab(this.tabId);
    if (this.subSpecs.length > 0) {
      const initIdx: number = this.tabId === 'hot'
        ? this.findSubIdxByStr(this.initialSubStr)
        : this.findSubIdxByNum(this.initialSubNum);
      this.activeSubIdx = initIdx;
      this.subSwiperInitIdx = initIdx;
      for (let i = 0; i < this.subSpecs.length; i++) {
        this.ensureSubBridge(this.subSpecs[i].key);
      }
      this.bindCompositeBridge();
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

  private findSubIdxByStr(sub: string): number {
    for (let i = 0; i < this.subSpecs.length; i++) {
      if (this.subSpecs[i].strId === sub) {
        return i;
      }
    }
    return 0;
  }

  private findSubIdxByNum(sub: number): number {
    for (let i = 0; i < this.subSpecs.length; i++) {
      if (this.subSpecs[i].numId === sub) {
        return i;
      }
    }
    return 0;
  }

  private activeSubBridge(): HomePaneBridge | undefined {
    if (this.activeSubIdx < 0 || this.activeSubIdx >= this.subSpecs.length) {
      return undefined;
    }
    return this.subBridges.get(this.subSpecs[this.activeSubIdx].key);
  }

  private switchToSubIndex(targetIdx: number): void {
    if (targetIdx < 0 || targetIdx >= this.subSpecs.length || targetIdx === this.activeSubIdx) {
      return;
    }
    const prevIdx: number = this.activeSubIdx;
    this.activeSubIdx = targetIdx;
    setTopBarHidden(false);
    setDockHidden(false);
    const targetBridge: HomePaneBridge | undefined = this.subBridges.get(this.subSpecs[targetIdx].key);
    if (targetBridge !== undefined && this.isActive) {
      targetBridge.ensureLoaded(false);
    }
    const animate: boolean = this.isActive;
    const animMode: SwiperAnimationMode = !animate
      ? SwiperAnimationMode.NO_ANIMATION
      : (Math.abs(targetIdx - prevIdx) > 1
        ? SwiperAnimationMode.FAST_ANIMATION
        : SwiperAnimationMode.DEFAULT_ANIMATION);
    try {
      this.subSwiperCtrl.changeIndex(targetIdx, animMode);
    } catch (_e) {
    }
  }

  private bindCompositeBridge(): void {
    this.bridge.ensureLoaded = (triggerBloom: boolean) => {
      const b: HomePaneBridge | undefined = this.activeSubBridge();
      if (b !== undefined) {
        b.ensureLoaded(triggerBloom);
      }
    };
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
    this.bridge.switchSubStr = (next: string) => {
      if (next !== '') {
        this.switchToSubIndex(this.findSubIdxByStr(next));
      }
    };
    this.bridge.switchSubNum = (next: number) => {
      this.switchToSubIndex(this.findSubIdxByNum(next));
    };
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
    if (this.subSpecs.length === 0) {
      HomeFeedCanvas({
        tabId: this.tabId,
        initialSubStr: this.initialSubStr,
        initialSubNum: this.initialSubNum,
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
          HomeFeedCanvas({
            tabId: this.tabId,
            initialSubStr: spec.strId,
            initialSubNum: spec.numId,
            isActive: this.isActive && this.activeSubIdx === idx,
            bridge: this.ensureSubBridge(spec.key),
            sharedItemsCache: this.sharedItemsCache,
            sharedBangumiCache: this.sharedBangumiCache,
            isSwipeClickBlocked: this.isSwipeClickBlocked,
            onHeroTouchChange: this.onHeroTouchChange,
            onFeedWidthMeasure: this.onFeedWidthMeasure
          })
        }, (spec: HomeSubSpec) => 'home_sub_' + this.tabId + '_' + spec.key)
      }
      .index(this.subSwiperInitIdx)
      .loop(false)
      .indicator(false)
      .cachedCount(this.subSpecs.length <= 5 ? Math.max(1, this.subSpecs.length - 1) : 2)
      .effectMode(EdgeEffect.Spring)
      .duration(280)
      .curve(Curve.FastOutSlowIn)
      .disableSwipe(true)
      .onChange((idx: number) => {
        this.subSwiperInitIdx = idx;
      })
      .width('100%')
      .height('100%')
    }
  }
}

/**
 * 首页主视图：
 * - 五大内容流（推荐 / 热门 / 番剧 / 排行 / 直播）以原生 Swiper 同屏承接，支持实时跟手左右滑动切换与顶部点击平滑滑移，
 *   并与顶栏液态玻璃分段胶囊 1:1 进度联动；
 * - 右上角四态布局切换（长条 / 双列卡 / 三列卡 / 大封面）在当前激活频道执行确定性坐标 + 单树 MorphVideoCard
 *   一镜到底物理弹簧编排，同时非激活频道静默同步至新布局；
 * - 首屏冷启动快照秒开 + 真实空间距离波纹轻绽放，各频道独立保留滚动阅读位置。
 */
@Component
export struct HomeTabPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('winWidthVp') @Watch('onWinWidthChange') winWidthVp: number = 390;
  @StorageLink('playerRouteActive') @Watch('onHomeVisibilityDepChange') playerRouteActive: boolean = false;
  @StorageLink('navStackDepth') @Watch('onHomeVisibilityDepChange') navStackDepth: number = 0;
  @StorageLink('homeColumns') homeColumns: number = 2;
  @StorageLink('homeLayout') @Watch('onExternalLayoutChange') homeLayout: string = 'grid2';
  @StorageLink('homeSwipeMode') homeSwipeMode: string = 'anti';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('itemEnterAnim') itemEnterAnim: string = 'scale';
  @StorageLink('shellTab') @Watch('onShellTabChange') shellTab: number = 0;
  @StorageLink('homeEnterAnimPreviewTick') @Watch('onEnterAnimPreviewTick') homeEnterAnimPreviewTick: number = 0;
  @StorageLink('authRefreshTick') @Watch('onAuthRefresh') authRefreshTick: number = 0;
  @StorageLink('tabReselectTick') @Watch('onTabReselect') tabReselectTick: string = '';
  @StorageLink('homeActiveTab') @Watch('onExternalHomeTab') syncedHomeTab: string = 'rcmd';
  @StorageLink('homeHotSub') @Watch('onExternalHotSub') syncedHotSub: string = 'popular';
  @StorageLink('homeBangumiType') @Watch('onExternalBangumiType') syncedBangumiType: number = 1;
  @StorageLink('homeRankRid') @Watch('onExternalRankRid') syncedRankRid: number = 0;
  @StorageLink('homeLiveAreaId') @Watch('onExternalLiveArea') syncedLiveAreaId: number = 0;
  @StorageLink('homeCycleLayoutTick') @Watch('onCycleLayoutTick') homeCycleLayoutTick: number = 0;

  // 通过 @Provide 向各频道根画布广播全局布局与容器几何参数（非激活子画布按需懒同步；属性名与子画布 @Provide 错开避免 ArkUI 140114 冲突）
  @Provide('homeLayoutMode') layoutMode: string = 'grid2';
  @Provide('homeRootFeedWidth') rootFeedWidthVp: number = 362;
  @Provide('homeRootWinWidth') rootWinWidthVp: number = 390;

  @State private activeTab: string = 'rcmd';

  private tabSwiperCtrl: SwiperController = new SwiperController();
  private tabSwiperInitIdx: number = 0;
  private paneBridges: Map<string, HomePaneBridge> = new Map<string, HomePaneBridge>();
  private tabItemsCache: Map<string, VideoCardItem[]> = new Map<string, VideoCardItem[]>();
  private bangumiCache: Map<number, BangumiCardItem[]> = new Map<number, BangumiCardItem[]>();
  private heroTouchActive: boolean = false;
  private lastHeroTouchAt: number = 0;
  private swiperDragging: boolean = false;
  private gestureSwipeActive: boolean = false;
  private lastSwipeEndAt: number = 0;
  private lastDragProg: number = -1;
  private programmaticTargetIdx: number = -1;
  private programmaticTimer: number = -1;
  private dragGuardTimer: number = -1;
  private layoutArmTimer: number = -1;
  private enterPreviewTimer: number = -1;
  private pendingEnterPreview: boolean = false;
  private pendingWinWidthSync: boolean = false;

  aboutToAppear(): void {
    this.layoutMode = this.homeLayout;
    this.rootWinWidthVp = this.winWidthVp;
    this.rootFeedWidthVp = Math.max(240, this.winWidthVp - resolvePagePad(this.winWidthVp) * 2);
    this.homeSwipeMode = PrefsStore.settings().homeSwipeMode;

    for (let i = 0; i < HOME_TABS.length; i++) {
      this.ensurePaneBridge(HOME_TABS[i].id);
    }

    const defTab: string = PrefsStore.settings().defaultHomeTab;
    if (defTab === 'hot' || defTab === 'bangumi' || defTab === 'rank' || defTab === 'live') {
      this.activeTab = defTab;
    } else {
      this.activeTab = 'rcmd';
    }
    this.tabSwiperInitIdx = this.tabIndexOf(this.activeTab);
    this.syncedHomeTab = this.activeTab;
    this.resetDragProgress();
  }

  aboutToDisappear(): void {
    this.resetDragProgress();
    this.clearProgrammaticTimer();
    this.clearDragGuardTimer();
    if (this.layoutArmTimer >= 0) {
      clearTimeout(this.layoutArmTimer);
      this.layoutArmTimer = -1;
    }
    if (this.enterPreviewTimer >= 0) {
      clearTimeout(this.enterPreviewTimer);
      this.enterPreviewTimer = -1;
    }
  }

  private ensurePaneBridge(tabId: string): HomePaneBridge {
    const existing: HomePaneBridge | undefined = this.paneBridges.get(tabId);
    if (existing !== undefined) {
      return existing;
    }
    const created: HomePaneBridge = new HomePaneBridge();
    this.paneBridges.set(tabId, created);
    return created;
  }

  private tabIndexOf(id: string): number {
    for (let i = 0; i < HOME_TABS.length; i++) {
      if (HOME_TABS[i].id === id) {
        return i;
      }
    }
    return 0;
  }

  private ensureTabLoadedByIndex(idx: number, triggerBloom: boolean): void {
    if (idx < 0 || idx >= HOME_TABS.length) {
      return;
    }
    const bridge: HomePaneBridge | undefined = this.paneBridges.get(HOME_TABS[idx].id);
    if (bridge !== undefined) {
      bridge.ensureLoaded(triggerBloom);
    }
  }

  private resetDragProgress(): void {
    if (this.lastDragProg >= 0) {
      this.lastDragProg = -1;
      AppStorage.setOrCreate('homeTabDragProgress', -1);
    } else {
      const stored: number | undefined = AppStorage.get<number>('homeTabDragProgress');
      if (stored === undefined || stored >= 0) {
        AppStorage.setOrCreate('homeTabDragProgress', -1);
      }
    }
  }

  private clearProgrammaticTimer(): void {
    if (this.programmaticTimer >= 0) {
      clearTimeout(this.programmaticTimer);
      this.programmaticTimer = -1;
    }
  }

  private clearDragGuardTimer(): void {
    if (this.dragGuardTimer >= 0) {
      clearTimeout(this.dragGuardTimer);
      this.dragGuardTimer = -1;
    }
  }

  private scheduleDragResetGuard(): void {
    this.clearDragGuardTimer();
    if (!this.swiperDragging && this.lastDragProg < 0) {
      return;
    }
    this.dragGuardTimer = setTimeout(() => {
      this.dragGuardTimer = -1;
      if (this.swiperDragging || this.lastDragProg >= 0) {
        this.swiperDragging = false;
        this.gestureSwipeActive = false;
        this.resetDragProgress();
      }
    }, 90);
  }

  private isSwipeClickBlocked(): boolean {
    return this.swiperDragging || (Date.now() - this.lastSwipeEndAt) < 200;
  }

  private commitSwiperTarget(targetIdx: number, playHaptic: boolean): void {
    if (targetIdx < 0 || targetIdx >= HOME_TABS.length) {
      return;
    }
    this.tabSwiperInitIdx = targetIdx;
    const nextId: string = HOME_TABS[targetIdx].id;
    const changed: boolean = this.activeTab !== nextId;
    if (changed) {
      if (playHaptic) {
        Haptics.tick();
      }
      this.activeTab = nextId;
      if (this.syncedHomeTab !== nextId) {
        this.syncedHomeTab = nextId;
      }
      setDockHidden(false);
      setTopBarHidden(false);
    }
    this.ensureTabLoadedByIndex(targetIdx, false);
  }

  private selectTabProgrammatically(nextId: string, animate: boolean): void {
    const targetIdx: number = this.tabIndexOf(nextId);
    const resolvedId: string = HOME_TABS[targetIdx].id;
    const curIdx: number = this.tabIndexOf(this.activeTab);

    if (this.activeTab === resolvedId) {
      const activeBridge: HomePaneBridge | undefined = this.paneBridges.get(resolvedId);
      if (activeBridge !== undefined) {
        activeBridge.scrollToTop(false);
      }
      return;
    }

    this.resetDragProgress();
    this.swiperDragging = false;
    this.gestureSwipeActive = false;
    this.activeTab = resolvedId;
    this.tabSwiperInitIdx = targetIdx;
    if (this.syncedHomeTab !== resolvedId) {
      this.syncedHomeTab = resolvedId;
    }
    setDockHidden(false);
    setTopBarHidden(false);
    this.ensureTabLoadedByIndex(targetIdx, false);

    this.clearProgrammaticTimer();
    if (animate) {
      this.programmaticTargetIdx = targetIdx;
      this.programmaticTimer = setTimeout(() => {
        this.programmaticTimer = -1;
        this.programmaticTargetIdx = -1;
      }, 450);
    } else {
      this.programmaticTargetIdx = -1;
    }

    try {
      const animMode: SwiperAnimationMode = !animate
        ? SwiperAnimationMode.NO_ANIMATION
        : (Math.abs(targetIdx - curIdx) > 1
          ? SwiperAnimationMode.FAST_ANIMATION
          : SwiperAnimationMode.DEFAULT_ANIMATION);
      this.tabSwiperCtrl.changeIndex(targetIdx, animMode);
    } catch (_e) {
    }
  }

  private isHomeForegroundVisible(): boolean {
    return !this.playerRouteActive && this.navStackDepth === 0 && this.shellTab === 0;
  }

  private onHomeVisibilityDepChange(): void {
    if (this.isHomeForegroundVisible() && this.pendingWinWidthSync) {
      this.pendingWinWidthSync = false;
      if (Math.abs(this.winWidthVp - this.rootWinWidthVp) > 1) {
        this.onWinWidthChange();
      }
    }
  }

  private onWinWidthChange(): void {
    // 首页非当前可见（位于后台页签或被播放页/Story/设置等二级页覆盖）时暂缓重排，回显后再对齐，彻底消除横竖屏旋转掉帧
    if (!this.isHomeForegroundVisible()) {
      this.pendingWinWidthSync = true;
      return;
    }
    this.pendingWinWidthSync = false;
    const prevWinW: number = this.rootWinWidthVp;
    const prevFeedW: number = this.rootFeedWidthVp;
    const nextWinW: number = this.winWidthVp;
    const nextFeedW: number = Math.max(240, nextWinW - resolvePagePad(nextWinW) * 2);

    const activeBridge: HomePaneBridge | undefined = this.paneBridges.get(this.activeTab);
    if (activeBridge !== undefined) {
      activeBridge.captureWinWidthAnchor(prevWinW, prevFeedW, nextWinW);
    }
    this.paneBridges.forEach((b: HomePaneBridge) => {
      b.disarmMorph();
    });

    this.rootWinWidthVp = nextWinW;
    if (Math.abs(nextFeedW - this.rootFeedWidthVp) > 1) {
      this.rootFeedWidthVp = nextFeedW;
    }

    if (activeBridge !== undefined) {
      activeBridge.restoreWinWidthAnchor();
    }
  }

  private onExternalLayoutChange(): void {
    if (this.layoutMode !== this.homeLayout) {
      this.applyLayoutTransition(this.homeLayout, false);
    }
  }

  private onEnterAnimPreviewTick(): void {
    if (this.homeEnterAnimPreviewTick > 0) {
      this.pendingEnterPreview = true;
    }
  }

  private consumePendingEnterPreview(): void {
    if (!this.pendingEnterPreview || this.shellTab !== 0) {
      return;
    }
    this.pendingEnterPreview = false;
    if (this.enterPreviewTimer >= 0) {
      clearTimeout(this.enterPreviewTimer);
      this.enterPreviewTimer = -1;
    }
    this.enterPreviewTimer = setTimeout(() => {
      this.enterPreviewTimer = -1;
      const activeBridge: HomePaneBridge | undefined = this.paneBridges.get(this.activeTab);
      if (activeBridge !== undefined) {
        activeBridge.replayEnterAnim();
      }
    }, 240);
  }

  private onShellTabChange(): void {
    if (this.shellTab === 0) {
      this.onHomeVisibilityDepChange();
      this.consumePendingEnterPreview();
    }
  }

  private onAuthRefresh(): void {
    HomeRcmdCache.onContextChanged();
    this.tabItemsCache.delete('live_-1');
    this.paneBridges.forEach((b: HomePaneBridge) => {
      b.onAuthRefresh();
    });
  }

  private onTabReselect(): void {
    if (this.tabReselectTick.startsWith('0|')) {
      const activeBridge: HomePaneBridge | undefined = this.paneBridges.get(this.activeTab);
      if (activeBridge !== undefined) {
        activeBridge.scrollToTop(PrefsStore.settings().tapCurrentTabRefresh);
      }
      setDockHidden(false);
      setTopBarHidden(false);
    }
  }

  private onExternalHomeTab(): void {
    if (this.syncedHomeTab !== '' && this.syncedHomeTab !== this.activeTab) {
      this.selectTabProgrammatically(this.syncedHomeTab, this.shellTab === 0);
    }
  }

  private onExternalHotSub(): void {
    const hotBridge: HomePaneBridge | undefined = this.paneBridges.get('hot');
    if (hotBridge !== undefined) {
      hotBridge.switchSubStr(this.syncedHotSub);
    }
  }

  private onExternalBangumiType(): void {
    const bgmBridge: HomePaneBridge | undefined = this.paneBridges.get('bangumi');
    if (bgmBridge !== undefined) {
      bgmBridge.switchSubNum(this.syncedBangumiType);
    }
  }

  private onExternalRankRid(): void {
    const rankBridge: HomePaneBridge | undefined = this.paneBridges.get('rank');
    if (rankBridge !== undefined) {
      rankBridge.switchSubNum(this.syncedRankRid);
    }
  }

  private onExternalLiveArea(): void {
    const liveBridge: HomePaneBridge | undefined = this.paneBridges.get('live');
    if (liveBridge !== undefined) {
      liveBridge.switchSubNum(this.syncedLiveAreaId);
    }
  }

  private onCycleLayoutTick(): void {
    if (this.homeCycleLayoutTick > 0) {
      this.cycleColumnsQuick();
    }
  }

  private applyLayoutTransition(nextLayout: string, showToast: boolean): void {
    const activeId: string = this.activeTab;
    this.paneBridges.forEach((b: HomePaneBridge, id: string) => {
      if (id !== activeId) {
        b.disarmMorph();
      }
    });
    const activeBridge: HomePaneBridge | undefined = this.paneBridges.get(activeId);
    if (activeBridge !== undefined) {
      activeBridge.prepareLayoutMorph(nextLayout);
    }
    this.layoutMode = nextLayout;
    if (activeBridge !== undefined) {
      activeBridge.syncAfterLayoutMorph();
    }

    if (showToast) {
      const label: string = nextLayout === 'list'
        ? '长条'
        : (nextLayout === 'grid2' ? '双列卡' : (nextLayout === 'grid3' ? '三列卡' : '大封面'));
      const actualCols: number = HomeLayoutCalc.colsFor(nextLayout, this.winWidthVp);
      const showColsSuffix: boolean = (nextLayout === 'list' && actualCols > 1)
        || (nextLayout === 'grid2' && actualCols > 2)
        || (nextLayout === 'grid3' && actualCols > 3);
      Toast.info('已切换为「' + (showColsSuffix ? (label + ' · ' + actualCols + '列') : label) + '」');
    }
  }

  private cycleColumnsQuick(): void {
    const nextLayout: string = this.layoutMode === 'list'
      ? 'grid2'
      : (this.layoutMode === 'grid2' ? 'grid3' : (this.layoutMode === 'grid3' ? 'large' : 'list'));
    const nextCols: number = nextLayout === 'grid3' ? 3 : (nextLayout === 'grid2' ? 2 : 1);

    const activeBridge: HomePaneBridge | undefined = this.paneBridges.get(this.activeTab);
    if (activeBridge !== undefined && !activeBridge.isMorphArmed()) {
      activeBridge.armMorphPreFrame();
      if (this.layoutArmTimer >= 0) {
        clearTimeout(this.layoutArmTimer);
      }
      this.layoutArmTimer = setTimeout(() => {
        this.layoutArmTimer = -1;
        this.applyLayoutTransition(nextLayout, true);
        this.homeLayout = nextLayout;
        this.homeColumns = nextCols;
      }, 16);
    } else {
      this.applyLayoutTransition(nextLayout, true);
      this.homeLayout = nextLayout;
      this.homeColumns = nextCols;
    }

    const cfg: AppSettings = PrefsStore.settings();
    cfg.homeLayout = nextLayout;
    cfg.homeColumns = nextCols;
    PrefsStore.saveSettings(cfg);
    Haptics.tick();
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Swiper(this.tabSwiperCtrl) {
        ForEach(HOME_TABS, (tab: SegmentOption) => {
          HomeChannelPane({
            tabId: tab.id,
            isActive: this.activeTab === tab.id,
            initialSubStr: tab.id === 'hot' ? this.syncedHotSub : 'popular',
            initialSubNum: tab.id === 'bangumi'
              ? this.syncedBangumiType
              : (tab.id === 'rank' ? this.syncedRankRid : (tab.id === 'live' ? this.syncedLiveAreaId : 0)),
            bridge: this.ensurePaneBridge(tab.id),
            sharedItemsCache: this.tabItemsCache,
            sharedBangumiCache: this.bangumiCache,
            isSwipeClickBlocked: () => this.isSwipeClickBlocked(),
            onHeroTouchChange: (active: boolean, at: number) => {
              this.heroTouchActive = active;
              this.lastHeroTouchAt = at;
            },
            onFeedWidthMeasure: (w: number) => {
              if (!this.isHomeForegroundVisible() || SafeArea.isRotationInProgress()) {
                this.pendingWinWidthSync = true;
                return;
              }
              if (Number.isFinite(w) && w > 180 && Math.abs(w - this.rootFeedWidthVp) > 2) {
                this.rootFeedWidthVp = w;
              }
            }
          })
        }, (tab: SegmentOption) => 'home_pane_' + tab.id)
      }
      .index(this.tabSwiperInitIdx)
      .loop(false)
      .indicator(false)
      .cachedCount(4)
      .effectMode(EdgeEffect.Spring)
      .duration(260)
      .curve(Curve.FastOutSlowIn)
      .disableSwipe(this.homeSwipeMode === 'off')
      .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer) => {
        if (current.isBuiltIn() && current.getType() === GestureControl.GestureType.PAN_GESTURE) {
          if (this.homeSwipeMode === 'off') {
            return GestureJudgeResult.REJECT;
          }
          const nowTs: number = Date.now();
          if (this.heroTouchActive && (nowTs - this.lastHeroTouchAt) > 900) {
            this.heroTouchActive = false;
          }
          if (this.heroTouchActive || (nowTs - this.lastHeroTouchAt) < 350) {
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
          if (absX > 0 || absY > 0) {
            if (this.homeSwipeMode === 'strong' && absX < absY * 2.1) {
              return GestureJudgeResult.REJECT;
            }
            if (this.homeSwipeMode === 'anti' && absX < absY * 1.4) {
              return GestureJudgeResult.REJECT;
            }
          }
        }
        return GestureJudgeResult.CONTINUE;
      })
      .onGestureSwipe((index: number, extraInfo: SwiperAnimationEvent) => {
        this.programmaticTargetIdx = -1;
        this.clearProgrammaticTimer();
        this.clearDragGuardTimer();
        this.swiperDragging = true;
        this.gestureSwipeActive = true;
        const off: number = extraInfo.currentOffset;
        const width: number = this.winWidthVp > 100 ? this.winWidthVp : 390;
        const rawProg: number = index - (off / width);
        const clampedProg: number = Math.max(0, Math.min(HOME_TABS.length - 1, rawProg));
        if (Math.abs(clampedProg - this.lastDragProg) > 0.004) {
          this.lastDragProg = clampedProg;
          AppStorage.setOrCreate('homeTabDragProgress', clampedProg);
        }
        if (off < -6 && (index + 1) < HOME_TABS.length) {
          this.ensureTabLoadedByIndex(index + 1, false);
        } else if (off > 6 && (index - 1) >= 0) {
          this.ensureTabLoadedByIndex(index - 1, false);
        }
      })
      .onAnimationStart((_fromIdx: number, targetIdx: number) => {
        this.clearDragGuardTimer();
        this.swiperDragging = false;
        if (this.gestureSwipeActive) {
          this.lastSwipeEndAt = Date.now();
        }
        if (this.programmaticTargetIdx >= 0 && targetIdx !== this.programmaticTargetIdx) {
          this.resetDragProgress();
          return;
        }
        this.commitSwiperTarget(targetIdx, true);
        this.resetDragProgress();
      })
      .onAnimationEnd((idx: number) => {
        this.clearDragGuardTimer();
        this.swiperDragging = false;
        if (this.gestureSwipeActive) {
          this.lastSwipeEndAt = Date.now();
          this.gestureSwipeActive = false;
        }
        this.resetDragProgress();
        if (this.programmaticTargetIdx >= 0) {
          if (idx !== this.programmaticTargetIdx) {
            return;
          }
          this.programmaticTargetIdx = -1;
          this.clearProgrammaticTimer();
        }
        this.commitSwiperTarget(idx, false);
      })
      .onChange((idx: number) => {
        if (this.programmaticTargetIdx >= 0 && idx !== this.programmaticTargetIdx) {
          return;
        }
        if (idx === this.programmaticTargetIdx) {
          this.programmaticTargetIdx = -1;
          this.clearProgrammaticTimer();
        }
        this.commitSwiperTarget(idx, true);
      })
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          this.heroTouchActive = false;
          this.scheduleDragResetGuard();
        }
      })
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Tokens.bg)
    .onVisibleAreaChange([0.0, 0.5], (isExpanding: boolean, currentRatio: number) => {
      if (isExpanding && currentRatio >= 0.5) {
        this.consumePendingEnterPreview();
      }
    })
  }
}
