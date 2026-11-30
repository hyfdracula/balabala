import { resolveFeedColumns } from '../../common/Adaptive';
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
import { VideoCardView } from './VideoCardView';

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
 * - 四大内容流（推荐 / 热门[整合每周必看与入站必刷] / 排行榜 / 直播），顶栏实测宽度弹性滑块切换；
 * - 实时响应设置中的首页列数（单列长条 / 双列卡 / 三列卡），大屏/折叠屏自动扩展；
 * - 首屏冷启动快照秒开 + 空间距离波纹轻绽放，上滑无限加载零花哨零掉帧。
 */
@Component
export struct HomeTabPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('homeColumns') homeColumns: number = 2;
  @StorageLink('homeLayout') homeLayout: string = 'grid2';
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('immersiveCoverOn') immersiveCoverOn: boolean = false;
  @StorageLink('immersiveCoverAutoPlay') immersiveCoverAutoPlay: boolean = false;
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink('appForegroundTick') @Watch('onAppForeground') appForegroundTick: number = 0;
  @StorageLink('tabReselectTick') @Watch('onTabReselect') tabReselectTick: string = '';

  @State private activeTab: string = 'rcmd';
  @State private hotSub: string = 'popular';
  @State private items: VideoCardItem[] = [];
  @State private loading: boolean = false;
  @State private refreshing: boolean = false;
  @State private loadingMore: boolean = false;
  @State private errorMsg: string = '';
  @State private scrolled: boolean = false;
  @State private listEntered: boolean = true;
  @State private bloomSession: number = 0;

  private wave: BloomWaveTracker = new BloomWaveTracker();
  private scroller: Scroller = new Scroller();
  private pageNum: number = 1;
  private freshIdx: number = 1;
  private bloomTimer: number = -1;
  private lastScrollY: number = 0;

  private onAppForeground(): void {
    if (this.activeTab === 'rcmd' && PrefsStore.settings().enterAutoRefresh) {
      void this.loadChannel(true, false);
    }
  }

  private onTabReselect(): void {
    if (this.tabReselectTick.startsWith('0|')) {
      this.scroller.scrollEdge(Edge.Top);
      AppStorage.setOrCreate('dockHidden', false);
    }
  }

  aboutToAppear(): void {
    const snap: VideoCardItem[] = PrefsStore.loadHomeSnapshot();
    if (snap.length > 0) {
      this.items = snap;
      this.listEntered = true;
    }
    void this.loadChannel(true, false);
  }

  aboutToDisappear(): void {
    if (this.bloomTimer >= 0) {
      clearTimeout(this.bloomTimer);
      this.bloomTimer = -1;
    }
  }

  private effectiveCols(): number {
    if (this.homeLayout === 'large') {
      return 1;
    }
    return resolveFeedColumns(this.winWidthVp, this.homeColumns);
  }

  private columnsTemplateStr(): string {
    const n: number = this.effectiveCols();
    const parts: string[] = [];
    for (let i = 0; i < n; i++) {
      parts.push('1fr');
    }
    return parts.join(' ');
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
      const idx: number = isRefresh ? (++this.freshIdx) : (++this.freshIdx);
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
          // 新内容置顶刷新，旧内容顺延不跳变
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
          this.items = merged;
        } else {
          this.items = res.items;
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
        this.items = merged;
      }
      this.pageNum += 1;
      this.errorMsg = '';
    } else if (isRefresh && this.items.length === 0) {
      this.errorMsg = res.error !== '' ? res.error : '暂时没有获取到内容';
    }
  }

  private switchTab(next: string): void {
    if (this.activeTab === next) {
      this.scroller.scrollEdge(Edge.Top);
      return;
    }
    this.activeTab = next;
    this.items = [];
    this.scrolled = false;
    this.scroller.scrollEdge(Edge.Top);
    void this.loadChannel(true, true);
  }

  private cycleColumnsQuick(): void {
    const nextLayout: string = this.homeLayout === 'list'
      ? 'grid2'
      : (this.homeLayout === 'grid2' ? 'grid3' : (this.homeLayout === 'grid3' ? 'large' : 'list'));
    const nextCols: number = nextLayout === 'grid3' ? 3 : (nextLayout === 'grid2' ? 2 : 1);
    this.homeLayout = nextLayout;
    this.homeColumns = nextCols;
    const cfg: AppSettings = PrefsStore.settings();
    cfg.homeLayout = nextLayout;
    cfg.homeColumns = nextCols;
    PrefsStore.saveSettings(cfg);
    Haptics.tick();
    const label: string = nextLayout === 'list' ? '长条' : (nextLayout === 'grid2' ? '双列卡' : (nextLayout === 'grid3' ? '三列卡' : '大封面'));
    Toast.info('已切换为「' + label + '」');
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
    this.items = this.items.filter((v: VideoCardItem) => v.ownerMid !== item.ownerMid);
    Toast.ok('已屏蔽「' + item.ownerName + '」');
  }

  private colIconRes(): Resource {
    if (this.homeColumns === 1) {
      return $r('sys.symbol.list_bullet');
    }
    if (this.homeColumns === 3) {
      return $r('sys.symbol.square_grid_2x2');
    }
    return $r('sys.symbol.rectangle_split_2x1');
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
              // 可选：首页沉浸封面推荐大横幅轮播（受「首页沉浸封面推荐」与「沉浸封面自动轮播」控制）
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

              Grid() {
                ForEach(this.items, (item: VideoCardItem, index: number) => {
                  GridItem() {
                    VideoCardView({
                      item: item,
                      columns: this.effectiveCols(),
                      largeCover: this.homeLayout === 'large',
                      entered: this.listEntered,
                      enableBloom: index < 12 && this.bloomSession > 0,
                      distanceVp: this.wave.distanceOf(item.id, index * 56),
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
                      .onAreaChange((_o: Area, n: Area) => {
                        if (index < 12) {
                          this.wave.record(item.id, n);
                        }
                      })
                  }
                }, (item: VideoCardItem) => item.id + '_' + this.homeLayout)
              }
              .columnsTemplate(this.columnsTemplateStr())
              .columnsGap(this.effectiveCols() >= 3 ? 7 : 10)
              .rowsGap(this.effectiveCols() >= 3 ? 8 : 11)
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

      // 顶部防穿帮浮动磨砂栏
      Column({ space: 8 }) {
        Row({ space: 10 }) {
          SlidingSegment({
            options: HOME_TABS,
            selected: this.activeTab,
            compact: true,
            onSelect: (id: string) => {
              this.switchTab(id);
            }
          })

          Blank()

          GlassSymbolButton({
            symbol: this.colIconRes(),
            label: '切换列数',
            btnSize: 36,
            iconSize: 17,
            onTap: () => {
              this.cycleColumnsQuick();
            }
          })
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
                    this.items = [];
                    void this.loadChannel(true, true);
                  }
                })
            }, (opt: SegmentOption) => opt.id)
          }
          .width('100%')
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
