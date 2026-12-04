import { BREAKPOINT_SM_END, resolveBangumiColumns, resolvePagePad } from '../../common/Adaptive';
import { EmptyStateView, FloatingBarSpec } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { SegmentOption } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { BangumiCardItem, PlayerRouteParam, StoryRouteParam, UpSpaceRouteParam, VideoCardItem } from '../../common/Types';
import { BiliFeedApi, FeedResult } from '../../core/api/BiliFeedApi';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { LocalMpdServer } from '../../core/player/DashMpdBuilder';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { CardRect, HomeLayoutCalc, MorphVideoCard } from './VideoCardView';

interface IntOption {
  id: number;
  label: string;
}

const HOME_TABS: SegmentOption[] = [
  { id: 'rcmd', label: '推荐' },
  { id: 'hot', label: '热门' },
  { id: 'bangumi', label: '番剧' },
  { id: 'rank', label: '排行' },
  { id: 'live', label: '直播' }
];

const HOT_SUB_TABS: SegmentOption[] = [
  { id: 'popular', label: '综合热门' },
  { id: 'weekly', label: '每周必看' },
  { id: 'precious', label: '入站必刷' }
];

const BANGUMI_SUB_TABS: IntOption[] = [
  { id: 1, label: '番剧' },
  { id: 4, label: '国创' },
  { id: 3, label: '纪录片' },
  { id: 2, label: '电影' },
  { id: 5, label: '电视剧' }
];

const RANK_PARTITIONS: IntOption[] = [
  { id: 0, label: '全站' },
  { id: 1, label: '动画' },
  { id: 3, label: '音乐' },
  { id: 4, label: '游戏' },
  { id: 36, label: '知识' },
  { id: 188, label: '科技' },
  { id: 234, label: '运动' },
  { id: 223, label: '汽车' },
  { id: 160, label: '生活' },
  { id: 211, label: '美食' },
  { id: 119, label: '鬼畜' },
  { id: 181, label: '影视' }
];

const LIVE_AREAS: IntOption[] = [
  { id: 0, label: '推荐' },
  { id: -1, label: '关注' },
  { id: 2, label: '网游' },
  { id: 3, label: '手游' },
  { id: 6, label: '单机' },
  { id: 1, label: '娱乐' },
  { id: 9, label: '虚拟' },
  { id: 5, label: '电台' }
];

/**
 * 首页主视图：
 * - 四大内容流（推荐 / 热门[整合每周必看与入站必刷] / 排行榜 / 直播），顶栏右 -> 左错峰横扫入场；
 * - 右上角四态布局切换（长条 / 双列卡 / 三列卡 / 大封面）采用确定性坐标 + 单树 MorphVideoCard
 *   一镜到底物理弹簧编排，每张视频卡片优雅滑行并形变至目标位置，同时以等价滚动弹簧锚定当前阅读位置；
 * - 首屏冷启动快照秒开 + 真实空间距离波纹轻绽放，上滑无限加载零掉帧。
 */
@Component
export struct HomeTabPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') @Watch('onWinWidthChange') winWidthVp: number = 390;
  @StorageLink('homeColumns') homeColumns: number = 2;
  @StorageLink('homeLayout') @Watch('onExternalLayoutChange') homeLayout: string = 'grid2';
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('immersiveCoverOn') @Watch('onImmersiveCoverChange') immersiveCoverOn: boolean = false;
  @StorageLink('immersiveCoverAutoPlay') immersiveCoverAutoPlay: boolean = false;
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink('shellTab') @Watch('onShellTabChange') shellTab: number = 0;
  @StorageLink('appForegroundTick') @Watch('onAppForeground') appForegroundTick: number = 0;
  @StorageLink('authRefreshTick') @Watch('onAuthRefresh') authRefreshTick: number = 0;
  @StorageLink('tabReselectTick') @Watch('onTabReselect') tabReselectTick: string = '';
  @StorageLink('homeActiveTab') @Watch('onExternalHomeTab') syncedHomeTab: string = 'rcmd';
  @StorageLink('homeHotSub') @Watch('onExternalHotSub') syncedHotSub: string = 'popular';
  @StorageLink('homeBangumiType') @Watch('onExternalBangumiType') syncedBangumiType: number = 1;
  @StorageLink('homeRankRid') @Watch('onExternalRankRid') syncedRankRid: number = 0;
  @StorageLink('homeLiveAreaId') @Watch('onExternalLiveArea') syncedLiveAreaId: number = 0;
  @StorageLink('homeCycleLayoutTick') @Watch('onCycleLayoutTick') homeCycleLayoutTick: number = 0;

  // 通过 @Provide 向常驻 MorphVideoCard 广播实时几何参数，彻底规避 ForEach 闭包陈旧与节点重建
  @Provide('homeLayoutMode') layoutMode: string = 'grid2';
  @Provide('homeFeedWidth') feedWidthVp: number = 362;
  @Provide('homeWinWidth') feedWinWidthVp: number = 390;
  @Provide('homeMorphActive') morphActive: boolean = false;
  @Provide('homeMorphArmed') morphArmed: boolean = false;
  @Provide('homeMorphAnchor') morphAnchorIdx: number = 0;
  @Provide('homeListEntered') listEntered: boolean = true;
  @Provide('homeBloomSession') bloomSession: number = 0;
  @Provide('homeIndexMapRev') indexMapRev: number = 0;

  @State private activeTab: string = 'rcmd';
  @State private hotSub: string = 'popular';
  @State private bangumiType: number = 1;
  @State private rankRid: number = 0;
  @State private liveAreaId: number = 0;
  @State private items: VideoCardItem[] = [];
  @State private bangumis: BangumiCardItem[] = [];
  @State private loading: boolean = false;
  @State private refreshing: boolean = false;
  @State private loadingMore: boolean = false;
  @State private followLiveHasMore: boolean = false;
  @State private errorMsg: string = '';
  @State private scrolled: boolean = false;
  @State private hdrEntered: boolean = true;
  @State private layoutSpinAngle: number = 0;
  @State private layoutIconTick: number = -1;
  @State private failedHeroCoverUrls: string[] = [];

  private wave: BloomWaveTracker = new BloomWaveTracker();
  private scroller: Scroller = new Scroller();
  private indexMap: Map<string, number> = new Map<string, number>();
  private tabItemsCache: Map<string, VideoCardItem[]> = new Map<string, VideoCardItem[]>();
  private bangumiCache: Map<number, BangumiCardItem[]> = new Map<number, BangumiCardItem[]>();
  private firstRcmdLoaded: boolean = false;
  private pageNum: number = 1;
  private freshIdx: number = 1;
  private bloomTimer: number = -1;
  private morphTimer: number = -1;
  private armTimer: number = -1;
  private hdrTimer: number = -1;
  private refreshFinishTimer: number = -1;
  private lastScrollY: number = 0;
  private horizontalSwiping: boolean = false;
  private lastHorizontalSwipeAt: number = 0;
  private panStartFromEdge: boolean = false;
  private swipeCommitted: boolean = false;
  private verticalScrollLocked: boolean = false;
  private heroTouchActive: boolean = false;
  private lastHeroTouchAt: number = 0;
  private lastHeroSwipeAt: number = 0;
  private resizeAnchorTimer: number = -1;

  private heroOffsetVp(): number {
    return this.heroCount() > 0 ? 220 : 0;
  }

  private pagePadVp(): number {
    return resolvePagePad(this.winWidthVp);
  }

  private bangumiItemWidthPercent(): string {
    const cols: number = resolveBangumiColumns(this.winWidthVp);
    return (100 / cols).toFixed(4) + '%';
  }

  private onWinWidthChange(): void {
    const prevWinW: number = this.feedWinWidthVp;
    const prevFeedW: number = this.feedWidthVp;
    const nextWinW: number = this.winWidthVp;
    const nextFeedW: number = Math.max(240, nextWinW - resolvePagePad(nextWinW) * 2);

    const gridCount: number = this.gridItems().length;
    const scrollY: number = this.scroller.currentOffset().yOffset;
    const heroOff: number = this.heroOffsetVp();
    const widthChanged: boolean = Math.abs(nextWinW - prevWinW) > 20;

    let hasAnchor: boolean = false;
    let anchorIdx: number = 0;
    let deltaInsideCard: number = 0;

    if (widthChanged && scrollY > heroOff + 24 && gridCount > 1 && this.activeTab !== 'bangumi') {
      const gridVisibleY: number = Math.max(0, scrollY - heroOff - 10);
      anchorIdx = HomeLayoutCalc.anchorIndexAt(gridVisibleY, gridCount, this.layoutMode, prevFeedW, prevWinW);
      const oldRect: CardRect = HomeLayoutCalc.rectOf(anchorIdx, this.layoutMode, prevFeedW, prevWinW);
      deltaInsideCard = gridVisibleY - oldRect.y;
      hasAnchor = true;
    }

    this.feedWinWidthVp = nextWinW;
    if (Math.abs(nextFeedW - this.feedWidthVp) > 1) {
      this.feedWidthVp = nextFeedW;
    }

    if (hasAnchor) {
      const syncAnchor = (): void => {
        const curCount: number = this.gridItems().length;
        if (curCount <= anchorIdx) {
          return;
        }
        const curHeroOff: number = this.heroOffsetVp();
        const newRect: CardRect = HomeLayoutCalc.rectOf(anchorIdx, this.layoutMode, this.feedWidthVp, this.feedWinWidthVp);
        const targetY: number = Math.max(0, newRect.y + deltaInsideCard + curHeroOff + 10);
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
  }

  private onExternalLayoutChange(): void {
    if (this.layoutMode !== this.homeLayout) {
      this.applyLayoutTransition(this.homeLayout, false);
    }
  }

  private onShellTabChange(): void {
    if (this.shellTab === 0) {
      this.triggerHeaderSweep();
    }
  }

  private onAppForeground(): void {
    if (this.activeTab === 'rcmd' && PrefsStore.settings().enterAutoRefresh) {
      void this.loadChannel(true, false);
    }
  }

  private onAuthRefresh(): void {
    HomeRcmdCache.onContextChanged();
    this.tabItemsCache.delete('live_-1');
    if (this.activeTab === 'live' && this.liveAreaId === -1) {
      this.setFeedItems([], false);
      void this.loadChannel(true, true);
    } else if (this.activeTab === 'rcmd') {
      HomeRcmdCache.scheduleRefill(this.recommendPageSize(), this.items);
    }
  }

  private onTabReselect(): void {
    if (this.tabReselectTick.startsWith('0|')) {
      this.scroller.scrollTo({
        xOffset: 0,
        yOffset: 0,
        animation: { curve: Motion.unifiedElasticScroll }
      });
      AppStorage.setOrCreate('dockHidden', false);
      if (PrefsStore.settings().tapCurrentTabRefresh) {
        void this.loadChannel(true, false);
      }
    }
  }

  aboutToAppear(): void {
    this.layoutMode = this.homeLayout;
    this.feedWinWidthVp = this.winWidthVp;
    this.feedWidthVp = Math.max(240, this.winWidthVp - resolvePagePad(this.winWidthVp) * 2);

    const defTab: string = PrefsStore.settings().defaultHomeTab;
    if (defTab === 'hot' || defTab === 'bangumi' || defTab === 'rank' || defTab === 'live') {
      this.activeTab = defTab;
    }
    this.syncedHomeTab = this.activeTab;
    this.syncedHotSub = this.hotSub;
    this.syncedBangumiType = this.bangumiType;
    this.syncedRankRid = this.rankRid;
    this.syncedLiveAreaId = this.liveAreaId;
    if (this.activeTab === 'rcmd') {
      const session: VideoCardItem[] = HomeRcmdCache.getSessionItems();
      if (session.length > 0) {
        this.firstRcmdLoaded = true;
        this.pageNum = 2;
        this.setFeedItems(session, false);
        this.listEntered = true;
        this.triggerHeaderSweep();
        HomeRcmdCache.scheduleRefill(this.recommendPageSize(), session);
        return;
      }

      const pooled: VideoCardItem[] | null = HomeRcmdCache.consumeNextSet();
      if (pooled !== null && pooled.length > 0) {
        const keepOld: boolean = PrefsStore.settings().keepOldRcmdOnRefresh;
        const prevSnap: VideoCardItem[] = keepOld ? PrefsStore.loadHomeSnapshot() : [];
        const display: VideoCardItem[] = (keepOld && prevSnap.length > 0)
          ? this.mergeKeepOldRcmd(pooled, prevSnap)
          : pooled;
        this.firstRcmdLoaded = true;
        this.pageNum = 2;
        this.setFeedItems(display, false);
        this.listEntered = true;
        PrefsStore.saveHomeSnapshot(display);
        HomeRcmdCache.setSessionItems(display);
        LocalMpdServer.shared().preconnectCdn();
        this.triggerHeaderSweep();
        HomeRcmdCache.scheduleRefill(this.recommendPageSize(), display);
        return;
      }

      const snap: VideoCardItem[] = PrefsStore.loadHomeSnapshot();
      if (snap.length > 0) {
        this.setFeedItems(snap, false);
        this.listEntered = true;
      }
    }
    this.triggerHeaderSweep();
    void this.loadChannel(true, false);
  }

  aboutToDisappear(): void {
    this.clearRefreshFinishTimer();
    if (this.bloomTimer >= 0) {
      clearTimeout(this.bloomTimer);
      this.bloomTimer = -1;
    }
    if (this.morphTimer >= 0) {
      clearTimeout(this.morphTimer);
      this.morphTimer = -1;
    }
    if (this.armTimer >= 0) {
      clearTimeout(this.armTimer);
      this.armTimer = -1;
    }
    if (this.hdrTimer >= 0) {
      clearTimeout(this.hdrTimer);
      this.hdrTimer = -1;
    }
    if (this.resizeAnchorTimer >= 0) {
      clearTimeout(this.resizeAnchorTimer);
      this.resizeAnchorTimer = -1;
    }
  }

  private scheduleArmMorph(delayMs: number): void {
    if (this.armTimer >= 0) {
      clearTimeout(this.armTimer);
    }
    this.armTimer = setTimeout(() => {
      this.armTimer = -1;
      this.morphArmed = true;
    }, delayMs);
  }

  private triggerHeaderSweep(): void {
    if (!Motion.isFlagship(this.motionMode) || Motion.isEnterSuppressed()) {
      this.hdrEntered = true;
      return;
    }
    this.hdrEntered = false;
    if (this.hdrTimer >= 0) {
      clearTimeout(this.hdrTimer);
    }
    this.hdrTimer = setTimeout(() => {
      this.hdrTimer = -1;
      this.hdrEntered = true;
    }, 24);
  }

  private setFeedItems(next: VideoCardItem[], animateReorder: boolean): void {
    this.indexMap.clear();
    for (let i = 0; i < next.length; i++) {
      this.indexMap.set(next[i].id, i);
    }
    if (animateReorder) {
      this.morphArmed = true;
      this.armMorphWindow();
    } else {
      this.morphArmed = false;
      this.morphActive = false;
      if (this.firstRcmdLoaded) {
        this.scheduleArmMorph(160);
      }
    }
    this.items = next;
    this.indexMapRev += 1;
  }

  private onImmersiveCoverChange(): void {
    this.indexMapRev += 1;
  }

  private heroCount(): number {
    if (this.activeTab !== 'rcmd' || !this.immersiveCoverOn || this.items.length < 4) {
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

  private lookupCardIndex(id: string): number {
    const idx: number | undefined = this.indexMap.get(id);
    if (idx === undefined) {
      return 0;
    }
    const off: number = this.heroCount();
    return idx >= off ? (idx - off) : 0;
  }

  private armMorphWindow(): void {
    this.morphActive = true;
    if (this.morphTimer >= 0) {
      clearTimeout(this.morphTimer);
    }
    this.morphTimer = setTimeout(() => {
      this.morphTimer = -1;
      this.morphActive = false;
    }, 920);
  }

  private effectiveCols(): number {
    return HomeLayoutCalc.colsFor(this.layoutMode, this.winWidthVp);
  }

  private recommendPageSize(): number {
    const cols: number = this.effectiveCols();
    return cols >= 4 ? 20 : (cols >= 3 ? 18 : 16);
  }

  private buildDedupKeySet(list: VideoCardItem[]): Set<string> {
    const set: Set<string> = new Set<string>();
    for (let i = 0; i < list.length; i++) {
      const it: VideoCardItem = list[i];
      set.add(it.bvid !== '' ? it.bvid : (it.aid > 0 ? ('aid_' + String(it.aid)) : it.id));
    }
    return set;
  }

  private mergeKeepOldRcmd(fresh: VideoCardItem[], oldItems: VideoCardItem[]): VideoCardItem[] {
    const seen: Set<string> = new Set<string>();
    const merged: VideoCardItem[] = [];
    for (let i = 0; i < fresh.length; i++) {
      const key: string = fresh[i].bvid !== '' ? fresh[i].bvid : fresh[i].id;
      if (!seen.has(key)) {
        seen.add(key);
        merged.push(fresh[i]);
      }
    }
    for (let i = 0; i < oldItems.length && merged.length < 60; i++) {
      const key: string = oldItems[i].bvid !== '' ? oldItems[i].bvid : oldItems[i].id;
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
    }, 150);
  }

  private resolveHeroCover(remoteUrl: string): string {
    if (remoteUrl === '' || this.failedHeroCoverUrls.indexOf(remoteUrl) >= 0) {
      return remoteUrl;
    }
    return HomeRcmdCache.resolveCover(remoteUrl);
  }

  private handleHeroCoverError(remoteUrl: string): void {
    if (remoteUrl !== '' && this.failedHeroCoverUrls.indexOf(remoteUrl) < 0 && HomeRcmdCache.isCached(remoteUrl)) {
      HomeRcmdCache.invalidateCover(remoteUrl);
      const next: string[] = this.failedHeroCoverUrls.slice();
      next.push(remoteUrl);
      this.failedHeroCoverUrls = next;
    }
  }

  private triggerWaveReveal(): void {
    if (!Motion.isFlagship(this.motionMode) || Motion.isEnterSuppressed()) {
      this.listEntered = true;
      return;
    }
    this.wave.reset();
    this.listEntered = false;
    this.bloomSession += 1;
    if (this.bloomTimer >= 0) {
      clearTimeout(this.bloomTimer);
    }
    this.bloomTimer = setTimeout(() => {
      this.bloomTimer = -1;
      this.listEntered = true;
    }, 36);
  }

  private hasSubBar(): boolean {
    return this.activeTab === 'hot'
      || this.activeTab === 'bangumi'
      || this.activeTab === 'rank'
      || this.activeTab === 'live';
  }

  private supportsLoadMore(): boolean {
    if (this.activeTab === 'live' && this.liveAreaId === -1) {
      return this.followLiveHasMore && this.items.length > 0;
    }
    return this.activeTab === 'rcmd'
      || (this.activeTab === 'hot' && this.hotSub === 'popular')
      || this.activeTab === 'bangumi'
      || this.activeTab === 'live';
  }

  private async loadChannel(isRefresh: boolean, triggerBloom: boolean): Promise<void> {
    if (isRefresh) {
      this.clearRefreshFinishTimer();
      this.pageNum = 1;
      const isEmpty: boolean = this.activeTab === 'bangumi' ? this.bangumis.length === 0 : this.items.length === 0;
      if (isEmpty) {
        this.loading = true;
      } else {
        this.refreshing = true;
      }
      this.errorMsg = '';
    } else {
      if (this.loadingMore || this.loading) {
        return;
      }
      this.loadingMore = true;
    }

    const tabAtStart: string = this.activeTab;
    const subAtStart: string = this.hotSub;
    const bgmAtStart: number = this.bangumiType;
    const ridAtStart: number = this.rankRid;
    const areaAtStart: number = this.liveAreaId;

    if (tabAtStart === 'bangumi') {
      const list: BangumiCardItem[] = await BiliFeedApi.fetchBangumiIndex(bgmAtStart, this.pageNum, 21);
      if (this.activeTab !== tabAtStart || this.bangumiType !== bgmAtStart) {
        return;
      }
      this.loading = false;
      this.refreshing = false;
      this.loadingMore = false;
      if (list.length > 0) {
        if (isRefresh) {
          this.bangumis = list;
        } else {
          const mergedBgm: BangumiCardItem[] = this.bangumis.slice();
          for (let i = 0; i < list.length; i++) {
            mergedBgm.push(list[i]);
          }
          this.bangumis = mergedBgm;
        }
        this.pageNum += 1;
        this.errorMsg = '';
      } else if (isRefresh && this.bangumis.length === 0) {
        this.errorMsg = '暂时没有获取到番剧内容';
      }
      return;
    }

    let res: FeedResult = { items: [], error: '' };

    if (tabAtStart === 'rcmd') {
      if (isRefresh) {
        const pooled: VideoCardItem[] | null = HomeRcmdCache.consumeNextSet(this.buildDedupKeySet(this.items), 0);
        if (pooled !== null && pooled.length > 0) {
          this.loading = false;
          this.loadingMore = false;
          const keepOld: boolean = PrefsStore.settings().keepOldRcmdOnRefresh;
          if (this.items.length > 0 && !triggerBloom && (keepOld || !this.firstRcmdLoaded)) {
            const merged: VideoCardItem[] = this.mergeKeepOldRcmd(pooled, this.items);
            const shouldAnimateMerge: boolean = this.firstRcmdLoaded;
            this.firstRcmdLoaded = true;
            this.setFeedItems(merged, shouldAnimateMerge);
          } else {
            this.firstRcmdLoaded = true;
            this.setFeedItems(pooled, false);
            if (triggerBloom) {
              this.triggerWaveReveal();
            }
          }
          PrefsStore.saveHomeSnapshot(this.items);
          HomeRcmdCache.setSessionItems(this.items);
          this.pageNum = 2;
          this.errorMsg = '';
          this.finishRefreshSmoothly();
          LocalMpdServer.shared().preconnectCdn();
          HomeRcmdCache.scheduleRefill(this.recommendPageSize(), this.items);
          return;
        }
      } else {
        const pooledMore: VideoCardItem[] | null = HomeRcmdCache.consumeNextSet(this.buildDedupKeySet(this.items), 1);
        if (pooledMore !== null && pooledMore.length > 0) {
          const merged: VideoCardItem[] = this.items.slice();
          for (let i = 0; i < pooledMore.length; i++) {
            merged.push(pooledMore[i]);
          }
          this.setFeedItems(merged, false);
          HomeRcmdCache.setSessionItems(merged);
          this.pageNum += 1;
          this.loadingMore = false;
          this.errorMsg = '';
          HomeRcmdCache.scheduleRefill(this.recommendPageSize(), merged);
          return;
        }
      }
      const idx: number = HomeRcmdCache.nextFreshIndex();
      this.freshIdx = idx;
      res = await BiliFeedApi.fetchRecommend(idx, this.recommendPageSize());
    } else if (tabAtStart === 'hot') {
      if (subAtStart === 'weekly') {
        res = isRefresh ? await BiliFeedApi.fetchWeeklyLatest() : { items: [], error: '' };
      } else if (subAtStart === 'precious') {
        res = isRefresh ? await BiliFeedApi.fetchPrecious() : { items: [], error: '' };
      } else {
        res = await BiliFeedApi.fetchHot(this.pageNum, 20);
      }
    } else if (tabAtStart === 'rank') {
      res = isRefresh ? await BiliFeedApi.fetchRanking(ridAtStart) : { items: [], error: '' };
    } else if (areaAtStart === -1) {
      res = await BiliFeedApi.fetchFollowingLive(this.pageNum, 29);
    } else {
      res = await BiliFeedApi.fetchLiveByArea(areaAtStart, this.pageNum, 24);
    }

    if (this.activeTab !== tabAtStart || this.hotSub !== subAtStart || this.rankRid !== ridAtStart || this.liveAreaId !== areaAtStart) {
      return;
    }

    this.loading = false;
    this.refreshing = false;
    this.loadingMore = false;
    if (tabAtStart === 'live' && areaAtStart === -1) {
      this.followLiveHasMore = res.items.length >= 20;
    }

    if (res.items.length > 0) {
      if (isRefresh) {
        const keepOld: boolean = PrefsStore.settings().keepOldRcmdOnRefresh;
        if (tabAtStart === 'rcmd' && this.items.length > 0 && !triggerBloom && (keepOld || !this.firstRcmdLoaded)) {
          // 新内容置顶刷新，保留上次推荐内容并平滑顺延让位
          const merged: VideoCardItem[] = this.mergeKeepOldRcmd(res.items, this.items);
          const shouldAnimateMerge: boolean = this.firstRcmdLoaded;
          this.firstRcmdLoaded = true;
          this.setFeedItems(merged, shouldAnimateMerge);
        } else {
          if (tabAtStart === 'rcmd') {
            this.firstRcmdLoaded = true;
          }
          this.setFeedItems(res.items, false);
          if (triggerBloom) {
            this.triggerWaveReveal();
          }
        }
        if (tabAtStart === 'rcmd') {
          PrefsStore.saveHomeSnapshot(this.items);
          HomeRcmdCache.setSessionItems(this.items);
          HomeRcmdCache.cacheItemsCoversInBackground(res.items);
          HomeRcmdCache.scheduleRefill(this.recommendPageSize(), this.items);
        }
      } else {
        const merged: VideoCardItem[] = this.items.slice();
        for (let i = 0; i < res.items.length; i++) {
          merged.push(res.items[i]);
        }
        this.setFeedItems(merged, false);
        if (tabAtStart === 'rcmd') {
          HomeRcmdCache.setSessionItems(this.items);
          HomeRcmdCache.scheduleRefill(this.recommendPageSize(), this.items);
        }
      }
      this.pageNum += 1;
      this.errorMsg = '';
      // 首屏推荐就绪后静默预热国内 CDN HTTP/2 TLS 热连接，首条点击视频免冷握手
      LocalMpdServer.shared().preconnectCdn();
    } else if (isRefresh) {
      if (tabAtStart === 'live' && areaAtStart === -1) {
        this.setFeedItems([], false);
        this.errorMsg = res.error;
      } else if (this.items.length === 0) {
        this.errorMsg = res.error !== '' ? res.error : '暂时没有获取到内容';
      }
    }
  }

  private currentCacheKey(): string {
    if (this.activeTab === 'hot') {
      return 'hot_' + this.hotSub;
    }
    if (this.activeTab === 'rank') {
      return 'rank_' + String(this.rankRid);
    }
    if (this.activeTab === 'live') {
      return 'live_' + String(this.liveAreaId);
    }
    return this.activeTab;
  }

  private hasAdjacentTab(delta: number): boolean {
    let curIdx: number = 0;
    for (let i = 0; i < HOME_TABS.length; i++) {
      if (HOME_TABS[i].id === this.activeTab) {
        curIdx = i;
        break;
      }
    }
    const nextIdx: number = curIdx + delta;
    return nextIdx >= 0 && nextIdx < HOME_TABS.length;
  }

  private resolveSwipeMinDist(swipeMode: string): number {
    const ratio: number = swipeMode === 'normal' ? 0.20 : (swipeMode === 'strong' ? 0.35 : 0.26);
    const floorVp: number = swipeMode === 'normal' ? 72 : (swipeMode === 'strong' ? 132 : 96);
    return Math.max(floorVp, Math.round(this.winWidthVp * ratio));
  }

  private switchTabByDelta(delta: number): boolean {
    let curIdx: number = 0;
    for (let i = 0; i < HOME_TABS.length; i++) {
      if (HOME_TABS[i].id === this.activeTab) {
        curIdx = i;
        break;
      }
    }
    const nextIdx: number = curIdx + delta;
    if (nextIdx >= 0 && nextIdx < HOME_TABS.length) {
      Haptics.tap();
      this.switchTab(HOME_TABS[nextIdx].id);
      return true;
    }
    return false;
  }

  private onExternalHomeTab(): void {
    if (this.syncedHomeTab !== '' && this.syncedHomeTab !== this.activeTab) {
      this.switchTab(this.syncedHomeTab);
    }
  }

  private onExternalHotSub(): void {
    if (this.syncedHotSub !== '' && this.syncedHotSub !== this.hotSub) {
      this.hotSub = this.syncedHotSub;
      this.setFeedItems([], false);
      void this.loadChannel(true, true);
    }
  }

  private onExternalBangumiType(): void {
    if (this.syncedBangumiType !== this.bangumiType) {
      this.bangumiType = this.syncedBangumiType;
      this.bangumis = [];
      void this.loadChannel(true, false);
    }
  }

  private onExternalRankRid(): void {
    if (this.syncedRankRid !== this.rankRid) {
      this.rankRid = this.syncedRankRid;
      this.setFeedItems([], false);
      void this.loadChannel(true, true);
    }
  }

  private onExternalLiveArea(): void {
    if (this.syncedLiveAreaId !== this.liveAreaId) {
      this.liveAreaId = this.syncedLiveAreaId;
      if (this.activeTab === 'live') {
        this.errorMsg = '';
        this.setFeedItems([], false);
        void this.loadChannel(true, true);
      }
    }
  }

  private onCycleLayoutTick(): void {
    if (this.homeCycleLayoutTick > 0) {
      this.cycleColumnsQuick();
    }
  }

  private switchTab(next: string): void {
    if (this.activeTab === next) {
      this.scroller.scrollTo({
        xOffset: 0,
        yOffset: 0,
        animation: { curve: Motion.unifiedElasticScroll }
      });
      return;
    }
    // 保存当前频道已加载数据到内存缓存，来回切换秒出零转圈
    if (this.activeTab === 'bangumi') {
      if (this.bangumis.length > 0) {
        this.bangumiCache.set(this.bangumiType, this.bangumis.slice());
      }
    } else if (this.items.length > 0) {
      this.tabItemsCache.set(this.currentCacheKey(), this.items.slice());
    }

    this.clearRefreshFinishTimer();
    this.activeTab = next;
    this.syncedHomeTab = next;
    this.errorMsg = '';
    this.scrolled = false;
    this.scroller.scrollEdge(Edge.Top);

    if (next === 'bangumi') {
      const cachedBgm: BangumiCardItem[] | undefined = this.bangumiCache.get(this.bangumiType);
      if (cachedBgm !== undefined && cachedBgm.length > 0) {
        this.bangumis = cachedBgm.slice();
        this.loading = false;
        this.refreshing = false;
        return;
      }
      this.bangumis = [];
      void this.loadChannel(true, false);
      return;
    }

    const nextKey: string = this.currentCacheKey();
    const cached: VideoCardItem[] | undefined = this.tabItemsCache.get(nextKey);
    if (cached !== undefined && cached.length > 0) {
      this.setFeedItems(cached.slice(), false);
      this.listEntered = true;
      this.loading = false;
      this.refreshing = false;
      return;
    }
    this.setFeedItems([], false);
    void this.loadChannel(true, true);
  }

  private isSwipeClickBlocked(): boolean {
    return this.horizontalSwiping || (Date.now() - this.lastHorizontalSwipeAt) < 460;
  }

  private openBangumi(b: BangumiCardItem, coverNodeId: string = ''): void {
    if (this.isSwipeClickBlocked()) {
      return;
    }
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
    this.stack.pushPathByName('player', param);
  }

  /**
   * 丝滑一镜到底布局变换核心：
   * 1. 反推当前视口锚点卡片下标，让其在新布局中保持同等视觉高度；
   * 2. 开启 morphActive 并同帧提交新布局，所有常驻卡片按空间次序沿弹簧轨迹优雅飞入目标卡位；
   * 3. 同步以与 unifiedElastic 数学等价的 unifiedElasticScroll 驱动 Scroller 跟随对齐。
   */
  private applyLayoutTransition(nextLayout: string, showToast: boolean): void {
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
      this.feedWinWidthVp
    );
    let targetScrollY: number = 0;
    if (scrollY > heroOff + 24 && gridCount > 0) {
      const oldRect: CardRect = HomeLayoutCalc.rectOf(anchorIdx, oldLayout, this.feedWidthVp, this.feedWinWidthVp);
      const newRect: CardRect = HomeLayoutCalc.rectOf(anchorIdx, nextLayout, this.feedWidthVp, this.feedWinWidthVp);
      const deltaInsideCard: number = gridVisibleY - oldRect.y;
      targetScrollY = Math.max(0, newRect.y + deltaInsideCard + heroOff + 10);
    }

    this.morphAnchorIdx = anchorIdx;
    this.morphArmed = true;
    this.armMorphWindow();
    this.layoutMode = nextLayout;

    if (scrollY > 24 || targetScrollY > 0) {
      this.scroller.scrollTo({
        xOffset: 0,
        yOffset: targetScrollY,
        animation: { curve: Motion.layoutMorphScroll }
      });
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

    // 按钮图标执行原生形变 + 180° 欠阻尼交互旋正
    this.layoutIconTick = this.layoutIconTick < 0 ? 1 : (this.layoutIconTick + 1);
    if (Motion.isFlagship(this.motionMode)) {
      this.layoutSpinAngle += 180;
    }

    if (!this.morphArmed) {
      this.morphArmed = true;
      setTimeout(() => {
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

  private openVideo(item: VideoCardItem, geoId: string): void {
    if (this.isSwipeClickBlocked()) {
      return;
    }
    if (!item.isLive && item.bvid !== '') {
      PlayPreloadCache.warmVideo(item.bvid, item.cid);
    }
    if (PrefsStore.settings().autoStoryForPortraitVideo &&
      !item.isLive &&
      item.width !== undefined &&
      item.height !== undefined &&
      item.height > item.width * 1.05) {
      HeroTransition.clearPendingPlayerSource();
      const sp: StoryRouteParam = { initialItems: [item], startIndex: 0 };
      this.stack.pushPathByName('story', sp);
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
      duration: item.duration,
      geoId: geoId,
      isLive: item.isLive,
      roomId: item.roomId
    };
    this.stack.pushPathByName('player', param);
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
    if (this.activeTab === 'rcmd') {
      HomeRcmdCache.removeByOwnerMid(item.ownerMid);
      HomeRcmdCache.setSessionItems(remaining);
      PrefsStore.saveHomeSnapshot(remaining);
    }
    Toast.ok('已加入本地无限黑名单：「' + item.ownerName + '」');
  }

  private colIconRes(): Resource {
    if (this.layoutMode === 'list') {
      return $r('sys.symbol.list_bullet');
    }
    if (this.layoutMode === 'grid3') {
      return $r('sys.symbol.square_grid_2x2');
    }
    if (this.layoutMode === 'large') {
      return $r('sys.symbol.rectangle_stack');
    }
    return $r('sys.symbol.rectangle_split_2x1');
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Refresh({ refreshing: $$this.refreshing }) {
        Scroll(this.scroller) {
          Column({ space: 10 }) {
            // 顶部导航留白（避让完全悬浮的液态玻璃顶栏与分区子栏）
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, this.hasSubBar()))

            if (this.loading && (this.activeTab === 'bangumi' ? this.bangumis.length === 0 : this.items.length === 0)) {
              Column({ space: 12 }) {
                LoadingProgress()
                  .width(34)
                  .height(34)
                  .color(Tokens.accent)
                Text(this.activeTab === 'bangumi' ? '正在拉取番剧索引...' : '正在拉取精彩视频...')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .padding({ top: 110, bottom: 110 })
              .alignItems(HorizontalAlign.Center)
            } else if (this.activeTab === 'live' && this.liveAreaId === -1 && this.errorMsg === 'NEED_LOGIN' && this.items.length === 0) {
              EmptyStateView({
                symbol: $r('sys.symbol.person_fill'),
                title: '登录后查看关注 UP 的直播',
                desc: '登录 B 站账号即可查看关注的开播直播间',
                actionLabel: '去登录',
                onAction: () => {
                  this.stack.pushPathByName('login', null);
                }
              })
            } else if (this.errorMsg !== '' && (this.activeTab === 'bangumi' ? this.bangumis.length === 0 : this.items.length === 0)) {
              EmptyStateView({
                symbol: $r('sys.symbol.wifi_slash'),
                title: '加载失败',
                desc: this.errorMsg,
                actionLabel: '重试',
                onAction: () => {
                  void this.loadChannel(true, true);
                }
              })
            } else if (this.activeTab === 'live' && this.liveAreaId === -1 && this.items.length === 0) {
              EmptyStateView({
                symbol: $r('sys.symbol.play_video'),
                title: '当前关注的 UP 主暂未开播',
                desc: '关注的 UP 开播后会第一时间显示在这里',
                actionLabel: '刷新看看',
                onAction: () => {
                  void this.loadChannel(true, true);
                }
              })
            } else if (this.activeTab === 'bangumi') {
              // 番剧 / 国创 / 纪录片 / 电影 / 电视剧 三列海报网格（对齐 PiliPlus 番剧频道）
              Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                ForEach(this.bangumis, (b: BangumiCardItem) => {
                  Column({ space: 5 }) {
                    Stack({ alignContent: Alignment.BottomStart }) {
                      Image(b.cover)
                        .id('hl_home_bgm_' + b.seasonId + '_' + this.bangumiType)
                        .width('100%')
                        .aspectRatio(0.74)
                        .objectFit(ImageFit.Cover)
                        .borderRadius(Tokens.rMd)
                        .backgroundColor(Tokens.surface2)
                      if (b.badge !== '') {
                        Text(b.badge)
                          .fontSize(10)
                          .fontWeight(FontWeight.Medium)
                          .fontColor('#FFFFFF')
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(6)
                          .backgroundColor(Tokens.accent)
                          .position({ right: 5, top: 5 })
                      }
                      Row() {
                        Text(b.indexShow !== '' ? b.indexShow : b.desc)
                          .fontSize(10)
                          .fontColor('#F2FFFFFF')
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1)
                        if (b.score !== '') {
                          Text(b.score)
                            .fontSize(11)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFB830')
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
                    this.openBangumi(b, 'hl_home_bgm_' + b.seasonId + '_' + this.bangumiType);
                  })
                }, (b: BangumiCardItem) => 'bgm_' + b.seasonId + '_' + this.bangumiType)
              }
              .width('100%')
              .padding({ left: this.pagePadVp() - 4, right: this.pagePadVp() - 4 })
            } else {
              // 可选：首页沉浸封面推荐大横幅轮播（显式固定 210vp 高度 + 防外层横滑切频道误触 + 下方列表自动去重）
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
                          Text(hero.ownerName + ' · ' + Format.count(hero.viewCount) + '播放')
                            .fontSize(11.5)
                            .fontColor('#D9FFFFFF')
                        }
                        .width('100%')
                        .padding({ left: 14, right: 14, top: 30, bottom: 26 })
                        .alignItems(HorizontalAlign.Start)
                        .linearGradient({
                          angle: 180,
                          colors: [['#00000000', 0.0], ['#BF000000', 1.0]]
                        })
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
                      .onClick(() => {
                        if ((Date.now() - this.lastHeroSwipeAt) < 380) {
                          return;
                        }
                        Haptics.tap();
                        HeroTransition.captureForPlayer(
                          this.getUIContext(),
                          'hl_home_hero_' + hero.id,
                          Tokens.rLg,
                          HeroTransition.playerMatchKey(hero.bvid, hero.roomId)
                        );
                        this.openVideo(hero, 'hero_' + hero.bvid);
                      })
                    }, (hero: VideoCardItem) => 'hero_' + hero.id)
                  }
                  .width('100%')
                  .height(210)
                  .displayCount(this.winWidthVp >= BREAKPOINT_SM_END && this.heroItems().length >= 2 ? 2 : 1)
                  .itemSpace(this.winWidthVp >= BREAKPOINT_SM_END && this.heroItems().length >= 2 ? 10 : 0)
                  .borderRadius(Tokens.rLg)
                  .clip(true)
                  .autoPlay(this.immersiveCoverAutoPlay)
                  .interval(4200)
                  .loop(true)
                  .indicator(true)
                  .onGestureSwipe(() => {
                    this.heroTouchActive = true;
                    const now: number = Date.now();
                    this.lastHeroTouchAt = now;
                    this.lastHeroSwipeAt = now;
                  })
                  .onAnimationStart(() => {
                    this.lastHeroSwipeAt = Date.now();
                  })
                }
                .width('100%')
                .height(210)
                .padding({ left: this.pagePadVp(), right: this.pagePadVp() })
                .onTouch((ev: TouchEvent) => {
                  const now: number = Date.now();
                  if (ev.type === TouchType.Down || ev.type === TouchType.Move) {
                    this.heroTouchActive = true;
                    this.lastHeroTouchAt = now;
                  } else {
                    this.heroTouchActive = false;
                    this.lastHeroTouchAt = now;
                  }
                })
              }

              // 一镜到底确定性布局画布（ForEach 恒定使用 item.id，绝不销毁重建视频卡；开启沉浸封面时自动剔除已进横幅的视频）
              Column() {
                Stack({ alignContent: Alignment.TopStart }) {
                  ForEach(this.gridItems(), (item: VideoCardItem) => {
                    MorphVideoCard({
                      item: item,
                      lookupIndex: (id: string) => this.lookupCardIndex(id),
                      lookupDistanceVp: (id: string, fb: number) => this.wave.distanceOf(id, fb),
                      onReportArea: (id: string, idx: number, area: Area) => {
                        if (idx < Motion.BLOOM_MAX_ITEMS) {
                          this.wave.record(id, area);
                        }
                      },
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
                      }
                    })
                  }, (item: VideoCardItem) => item.id)
                }
                .width('100%')
                .height(HomeLayoutCalc.totalHeight(this.gridItems().length, this.layoutMode, this.feedWidthVp, this.feedWinWidthVp))
                .animation(this.morphActive ? Motion.baseElastic() : null)
                .onAreaChange((_o: Area, n: Area) => {
                  const w: number = Number(n.width);
                  if (Number.isFinite(w) && w > 180 && Math.abs(w - this.feedWidthVp) > 1) {
                    this.feedWidthVp = w;
                  }
                })
              }
              .width('100%')
              .padding({ left: this.pagePadVp(), right: this.pagePadVp() })

              if (this.supportsLoadMore()) {
                Row({ space: 8 }) {
                  if (this.loadingMore) {
                    LoadingProgress().width(18).height(18).color(Tokens.accent)
                    Text('加载更多...').fontSize(Tokens.fsCaption).fontColor(Tokens.dim2)
                  } else {
                    Text('点击加载更多')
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

            if (this.activeTab === 'bangumi' && this.bangumis.length > 0) {
              Row({ space: 8 }) {
                if (this.loadingMore) {
                  LoadingProgress().width(18).height(18).color(Tokens.accent)
                  Text('加载更多...').fontSize(Tokens.fsCaption).fontColor(Tokens.dim2)
                } else {
                  Text('点击加载更多番剧')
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
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onDidScroll(() => {
          const y: number = this.scroller.currentOffset().yOffset;
          const isSc: boolean = y > 12;
          if (isSc !== this.scrolled) {
            this.scrolled = isSc;
          }
          if (this.dockAutoHide) {
            const dy: number = y - this.lastScrollY;
            if (dy > 14 && y > 60) {
              AppStorage.setOrCreate('dockHidden', true);
            } else if (dy < -10 || y <= 16) {
              AppStorage.setOrCreate('dockHidden', false);
            }
          }
          this.lastScrollY = y;
        })
        .onScrollEdge((edge: Edge) => {
          const hasData: boolean = this.activeTab === 'bangumi' ? this.bangumis.length > 0 : this.items.length > 0;
          if (edge === Edge.Bottom && !this.loadingMore && hasData && this.supportsLoadMore()) {
            void this.loadChannel(false, false);
          }
        })
        .parallelGesture(
          PanGesture({ direction: PanDirection.Horizontal, distance: 24 })
            .onActionStart((event: GestureEvent) => {
              this.panStartFromEdge = false;
              this.swipeCommitted = false;
              this.verticalScrollLocked = false;
              if (event.fingerList !== undefined && event.fingerList.length > 0) {
                const startX: number = event.fingerList[0].globalX;
                if (startX < 28 || startX > (this.winWidthVp - 28)) {
                  this.panStartFromEdge = true;
                  this.horizontalSwiping = false;
                  return;
                }
              }
              if (this.heroTouchActive || (Date.now() - this.lastHeroTouchAt) < 480) {
                this.horizontalSwiping = false;
                return;
              }
            })
            .onActionUpdate((event: GestureEvent) => {
              if (this.swipeCommitted || this.verticalScrollLocked || this.panStartFromEdge ||
                this.heroTouchActive || (Date.now() - this.lastHeroTouchAt) < 480) {
                if (!this.swipeCommitted) {
                  this.horizontalSwiping = false;
                }
                return;
              }
              const absX: number = Math.abs(event.offsetX);
              const absY: number = Math.abs(event.offsetY);
              if (!this.horizontalSwiping && absY >= 22 && absY > absX * 1.15) {
                this.verticalScrollLocked = true;
                return;
              }
              if (absX >= 32 && absX > absY * 1.55) {
                this.horizontalSwiping = true;
                this.lastHorizontalSwipeAt = Date.now();
              }
              const swipeMode: string = PrefsStore.settings().homeSwipeMode;
              if (swipeMode === 'off') {
                return;
              }
              // 取消提前提示振动：划过实际切页阈值时同步触发一次振动并立即切换频道
              const minDist: number = this.resolveSwipeMinDist(swipeMode);
              const dir: number = event.offsetX < 0 ? 1 : (event.offsetX > 0 ? -1 : 0);
              if (dir !== 0 && absX >= minDist && absX > absY * 1.85 && this.hasAdjacentTab(dir)) {
                if (this.switchTabByDelta(dir)) {
                  this.swipeCommitted = true;
                  this.horizontalSwiping = true;
                  this.lastHorizontalSwipeAt = Date.now();
                }
              }
            })
            .onActionEnd((event: GestureEvent) => {
              const wasEdge: boolean = this.panStartFromEdge;
              const wasHero: boolean = this.heroTouchActive || (Date.now() - this.lastHeroTouchAt) < 480;
              const wasCommitted: boolean = this.swipeCommitted;
              const wasVerticalLocked: boolean = this.verticalScrollLocked;
              this.panStartFromEdge = false;
              this.horizontalSwiping = false;
              this.swipeCommitted = false;
              this.verticalScrollLocked = false;
              if (wasCommitted) {
                this.lastHorizontalSwipeAt = Date.now();
                return;
              }
              if (wasEdge || wasHero || wasVerticalLocked) {
                return;
              }
              const absX: number = Math.abs(event.offsetX);
              const absY: number = Math.abs(event.offsetY);
              const absVx: number = Math.abs(event.velocityX);
              if (absX >= 32 && absX > absY * 1.55) {
                this.lastHorizontalSwipeAt = Date.now();
              }
              // 快速轻甩兜底：若滑动速度极快在抬手前未命中 onActionUpdate 距离阈值，抬手时同步振动并切换
              const swipeMode: string = PrefsStore.settings().homeSwipeMode;
              if (swipeMode === 'off') {
                return;
              }
              const flingFloorVp: number = swipeMode === 'normal' ? 58 : (swipeMode === 'strong' ? 104 : 76);
              const minDist: number = this.resolveSwipeMinDist(swipeMode);
              const passedDist: boolean = absX >= minDist && absX > absY * 1.85;
              const passedFastFling: boolean = absX >= flingFloorVp && absX > absY * 2.2 && absVx >= 1000;
              if (passedDist || passedFastFling) {
                if (event.offsetX < 0) {
                  this.switchTabByDelta(1);
                } else if (event.offsetX > 0) {
                  this.switchTabByDelta(-1);
                }
              }
            })
            .onActionCancel(() => {
              this.panStartFromEdge = false;
              this.horizontalSwiping = false;
              this.swipeCommitted = false;
              this.verticalScrollLocked = false;
            })
        )
      }
      .onRefreshing(() => {
        Haptics.soft();
        void this.loadChannel(true, false);
      })
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Tokens.bg)
  }
}
