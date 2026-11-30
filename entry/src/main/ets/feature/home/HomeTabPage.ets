import { EmptyStateView, GlassSymbolButton } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { PlayerRouteParam, UpSpaceRouteParam, VideoCardItem } from '../../common/Types';
import { BiliFeedApi, FeedResult } from '../../core/api/BiliFeedApi';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { CardRect, HomeLayoutCalc, MorphVideoCard } from './VideoCardView';

const HOME_TABS: SegmentOption[] = [
  { id: 'rcmd', label: '推荐' },
  { id: 'hot', label: '热门' },
  { id: 'rank', label: '排行' },
  { id: 'live', label: '直播' }
];

const HOT_SUB_TABS: SegmentOption[] = [
  { id: 'popular', label: '综合热门' },
  { id: 'weekly', label: '每周必看' },
  { id: 'precious', label: '入站必刷' }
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
  @StorageLink('immersiveCoverOn') immersiveCoverOn: boolean = false;
  @StorageLink('immersiveCoverAutoPlay') immersiveCoverAutoPlay: boolean = false;
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink('shellTab') @Watch('onShellTabChange') shellTab: number = 0;
  @StorageLink('appForegroundTick') @Watch('onAppForeground') appForegroundTick: number = 0;
  @StorageLink('tabReselectTick') @Watch('onTabReselect') tabReselectTick: string = '';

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
  @State private items: VideoCardItem[] = [];
  @State private loading: boolean = false;
  @State private refreshing: boolean = false;
  @State private loadingMore: boolean = false;
  @State private errorMsg: string = '';
  @State private scrolled: boolean = false;
  @State private hdrEntered: boolean = true;
  @State private layoutSpinAngle: number = 0;
  @State private layoutIconTick: number = -1;

  private wave: BloomWaveTracker = new BloomWaveTracker();
  private scroller: Scroller = new Scroller();
  private indexMap: Map<string, number> = new Map<string, number>();
  private firstRcmdLoaded: boolean = false;
  private pageNum: number = 1;
  private freshIdx: number = 1;
  private bloomTimer: number = -1;
  private morphTimer: number = -1;
  private armTimer: number = -1;
  private hdrTimer: number = -1;
  private lastScrollY: number = 0;

  private onWinWidthChange(): void {
    this.feedWinWidthVp = this.winWidthVp;
    const est: number = Math.max(240, this.winWidthVp - Tokens.pagePad * 2);
    if (Math.abs(est - this.feedWidthVp) > 1) {
      this.feedWidthVp = est;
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

  private onTabReselect(): void {
    if (this.tabReselectTick.startsWith('0|')) {
      this.scroller.scrollTo({
        xOffset: 0,
        yOffset: 0,
        animation: { curve: Motion.unifiedElasticScroll }
      });
      AppStorage.setOrCreate('dockHidden', false);
    }
  }

  aboutToAppear(): void {
    this.layoutMode = this.homeLayout;
    this.feedWinWidthVp = this.winWidthVp;
    this.feedWidthVp = Math.max(240, this.winWidthVp - Tokens.pagePad * 2);

    const snap: VideoCardItem[] = PrefsStore.loadHomeSnapshot();
    if (snap.length > 0) {
      this.setFeedItems(snap, false);
      this.listEntered = true;
    }
    this.triggerHeaderSweep();
    void this.loadChannel(true, false);
  }

  aboutToDisappear(): void {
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

  private lookupCardIndex(id: string): number {
    const idx: number | undefined = this.indexMap.get(id);
    return idx !== undefined ? idx : 0;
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

  private async loadChannel(isRefresh: boolean, triggerBloom: boolean): Promise<void> {
    if (isRefresh) {
      this.pageNum = 1;
      if (this.items.length === 0) {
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
    let res: FeedResult = { items: [], error: '' };

    if (tabAtStart === 'rcmd') {
      const idx: number = ++this.freshIdx;
      res = await BiliFeedApi.fetchRecommend(idx, this.effectiveCols() >= 3 ? 18 : 14);
    } else if (tabAtStart === 'hot') {
      if (subAtStart === 'weekly') {
        res = isRefresh ? await BiliFeedApi.fetchWeeklyLatest() : { items: [], error: '' };
      } else if (subAtStart === 'precious') {
        res = isRefresh ? await BiliFeedApi.fetchPrecious() : { items: [], error: '' };
      } else {
        res = await BiliFeedApi.fetchHot(this.pageNum, 20);
      }
    } else if (tabAtStart === 'rank') {
      res = isRefresh ? await BiliFeedApi.fetchRanking(0) : { items: [], error: '' };
    } else {
      res = await BiliFeedApi.fetchLiveList(this.pageNum, 24);
    }

    if (this.activeTab !== tabAtStart || this.hotSub !== subAtStart) {
      return;
    }

    this.loading = false;
    this.refreshing = false;
    this.loadingMore = false;

    if (res.items.length > 0) {
      if (isRefresh) {
        if (tabAtStart === 'rcmd' && this.items.length > 0 && !triggerBloom) {
          // 新内容置顶刷新，旧内容顺延平滑让位不跳变
          const seen: Set<string> = new Set<string>();
          const merged: VideoCardItem[] = [];
          for (let i = 0; i < res.items.length; i++) {
            const key: string = res.items[i].bvid !== '' ? res.items[i].bvid : res.items[i].id;
            if (!seen.has(key)) {
              seen.add(key);
              merged.push(res.items[i]);
            }
          }
          for (let i = 0; i < this.items.length && merged.length < 60; i++) {
            const key: string = this.items[i].bvid !== '' ? this.items[i].bvid : this.items[i].id;
            if (!seen.has(key)) {
              seen.add(key);
              merged.push(this.items[i]);
            }
          }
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
        }
      } else {
        const merged: VideoCardItem[] = this.items.slice();
        for (let i = 0; i < res.items.length; i++) {
          merged.push(res.items[i]);
        }
        this.setFeedItems(merged, false);
      }
      this.pageNum += 1;
      this.errorMsg = '';
    } else if (isRefresh && this.items.length === 0) {
      this.errorMsg = res.error !== '' ? res.error : '暂时没有获取到内容';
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
    this.activeTab = next;
    this.setFeedItems([], false);
    this.scrolled = false;
    this.scroller.scrollEdge(Edge.Top);
    void this.loadChannel(true, true);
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
    const anchorIdx: number = HomeLayoutCalc.anchorIndexAt(
      scrollY,
      this.items.length,
      oldLayout,
      this.feedWidthVp,
      this.feedWinWidthVp
    );
    let targetScrollY: number = 0;
    if (scrollY > 24 && this.items.length > 0) {
      const oldRect: CardRect = HomeLayoutCalc.rectOf(anchorIdx, oldLayout, this.feedWidthVp, this.feedWinWidthVp);
      const newRect: CardRect = HomeLayoutCalc.rectOf(anchorIdx, nextLayout, this.feedWidthVp, this.feedWinWidthVp);
      const relOffset: number = oldRect.y - scrollY;
      targetScrollY = Math.max(0, newRect.y - relOffset);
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
      Toast.info('已切换为「' + label + '」');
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
    PrefsStore.addBlockedMid(item.ownerMid);
    const remaining: VideoCardItem[] = this.items.filter((v: VideoCardItem) => v.ownerMid !== item.ownerMid);
    this.setFeedItems(remaining, true);
    Toast.ok('已屏蔽「' + item.ownerName + '」');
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
            // 顶部导航留白（避让浮动顶栏）
            Blank().height(this.topInset + (this.activeTab === 'hot' ? 92 : 52))

            if (this.loading && this.items.length === 0) {
              Column({ space: 12 }) {
                LoadingProgress()
                  .width(34)
                  .height(34)
                  .color(Tokens.accent)
                Text('正在拉取精彩视频...')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .padding({ top: 110, bottom: 110 })
              .alignItems(HorizontalAlign.Center)
            } else if (this.errorMsg !== '' && this.items.length === 0) {
              EmptyStateView({
                symbol: $r('sys.symbol.wifi_slash'),
                title: '加载失败',
                desc: this.errorMsg,
                actionLabel: '重试',
                onAction: () => {
                  void this.loadChannel(true, true);
                }
              })
            } else {
              // 可选：首页沉浸封面推荐大横幅轮播
              if (this.activeTab === 'rcmd' && this.immersiveCoverOn && this.items.length >= 3) {
                Swiper() {
                  ForEach(this.items.slice(0, 5), (hero: VideoCardItem) => {
                    Stack({ alignContent: Alignment.BottomStart }) {
                      Image(hero.cover)
                        .width('100%')
                        .height(210)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface2)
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
                      .padding({ left: 14, right: 14, top: 30, bottom: 14 })
                      .alignItems(HorizontalAlign.Start)
                      .linearGradient({
                        angle: 180,
                        colors: [['#00000000', 0.0], ['#BF000000', 1.0]]
                      })
                    }
                    .width('100%')
                    .height(210)
                    .borderRadius(Tokens.rLg)
                    .clip(true)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => {
                      Haptics.tap();
                      this.openVideo(hero, 'hero_' + hero.bvid);
                    })
                  }, (hero: VideoCardItem) => 'hero_' + hero.id)
                }
                .autoPlay(this.immersiveCoverAutoPlay)
                .interval(4200)
                .loop(true)
                .indicator(true)
                .width('100%')
                .padding({ left: Tokens.pagePad, right: Tokens.pagePad })
              }

              // 一镜到底确定性布局画布（ForEach 恒定使用 item.id，绝不销毁重建视频卡）
              Column() {
                Stack({ alignContent: Alignment.TopStart }) {
                  ForEach(this.items, (item: VideoCardItem) => {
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
                .height(HomeLayoutCalc.totalHeight(this.items.length, this.layoutMode, this.feedWidthVp, this.feedWinWidthVp))
                .animation(this.morphActive ? Motion.baseElastic() : null)
                .onAreaChange((_o: Area, n: Area) => {
                  const w: number = Number(n.width);
                  if (Number.isFinite(w) && w > 180 && Math.abs(w - this.feedWidthVp) > 1) {
                    this.feedWidthVp = w;
                  }
                })
              }
              .width('100%')
              .padding({ left: Tokens.pagePad, right: Tokens.pagePad })

              if (this.activeTab === 'rcmd' || (this.activeTab === 'hot' && this.hotSub === 'popular') || this.activeTab === 'live') {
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
          if (edge === Edge.Bottom && !this.loadingMore && this.items.length > 0) {
            if (this.activeTab === 'rcmd' || (this.activeTab === 'hot' && this.hotSub === 'popular') || this.activeTab === 'live') {
              void this.loadChannel(false, false);
            }
          }
        })
      }
      .onRefreshing(() => {
        Haptics.soft();
        void this.loadChannel(true, false);
      })
      .width('100%')
      .height('100%')

      // 顶部栏：顶部通透无发雾渐变，上滑自动吸顶磨砂；灵动档执行右 -> 左错峰横扫入场
      Column({ space: 8 }) {
        Row({ space: 10 }) {
          // 左侧分段胶囊（-210vp, 118ms）
          Row() {
            SlidingSegment({
              options: HOME_TABS,
              selected: this.activeTab,
              compact: true,
              onSelect: (id: string) => {
                this.switchTab(id);
              }
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_LEFT_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode) : null)

          Blank()

          // 右上角切列按钮（首拍率先横扫：-280vp, 10ms；点击触发原生图标形变 + 180° 旋正 + 全卡片一镜到底移位）
          Row() {
            GlassSymbolButton({
              symbol: this.colIconRes(),
              label: '切换列数',
              btnSize: 36,
              iconSize: 17,
              spinAngle: this.layoutSpinAngle,
              replaceTrigger: this.layoutIconTick,
              onTap: () => {
                this.cycleColumnsQuick();
              }
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_OUTER_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode) : null)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.activeTab === 'hot') {
          Row({ space: 8 }) {
            ForEach(HOT_SUB_TABS, (opt: SegmentOption) => {
              Text(opt.label)
                .fontSize(Tokens.fsCaption)
                .fontWeight(this.hotSub === opt.id ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.hotSub === opt.id ? Tokens.accent : Tokens.dim)
                .padding({ left: 12, right: 12, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.hotSub === opt.id ? Tokens.accentSoft : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  if (this.hotSub !== opt.id) {
                    Haptics.tick();
                    this.hotSub = opt.id;
                    this.setFeedItems([], false);
                    void this.loadChannel(true, true);
                  }
                })
            }, (opt: SegmentOption) => opt.id)
          }
          .width('100%')
          .transition(Motion.panelTransition(this.motionMode))
        }
      }
      .width('100%')
      .padding({
        left: Tokens.pagePad,
        right: Tokens.pagePad,
        top: this.topInset + 8,
        bottom: 10
      })
      .backgroundColor(this.scrolled ? (this.hdsOn ? Color.Transparent : Tokens.bg) : Color.Transparent)
      .backgroundEffect(this.scrolled ? Mat.headerScrollGlass(this.hdsOn) : { radius: 0, color: Color.Transparent })
      .border({
        width: { bottom: this.scrolled ? 0.5 : 0 },
        color: this.scrolled ? Tokens.lineSoft : Color.Transparent
      })
      .animation(Motion.fadeOpts())
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Tokens.bg)
  }
}
