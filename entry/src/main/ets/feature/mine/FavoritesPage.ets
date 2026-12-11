import {
  resolveFolderColumns,
  resolveListColumns,
  resolvePagePad
} from '../../common/Adaptive';
import {
  EmptyStateView,
  FloatingBarSpec,
  FloatingTextPill,
  FloatingTitlePill,
  GlassSymbolButton,
  TOP_BAR_MASK_DEFAULT,
  TopBarMaskStyle,
  TopGradientBlurBackdrop
} from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import { HeroTransition } from '../../common/HeroTransition';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  FavDetailRouteParam,
  FavFolderItem,
  PlayerRouteParam,
  VideoCardItem
} from '../../common/Types';
import { BangumiFollowPageResult, BiliUserApi } from '../../core/api/BiliUserApi';
import { BiliHttp } from '../../core/net/BiliHttp';

const FAV_TABS: SegmentOption[] = [
  { id: 'folder', label: '收藏夹' },
  { id: 'bangumi', label: '追番' },
  { id: 'cinema', label: '追剧' }
];

/** 我的收藏总页（收藏夹[真实封面] + 追番 + 追剧一站整合） */
@Component
export struct FavoritesPage {
  @Consume('stack') stack: NavPathStack;
  @Prop initialTab: string = 'folder';
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  @State private activeTab: string = 'folder';
  @State private folders: FavFolderItem[] = [];
  @State private failedFolderCoverIds: number[] = [];
  @State private bangumis: VideoCardItem[] = [];
  @State private bangumiPage: number = 1;
  @State private bangumiTotal: number = 0;
  @State private bangumiHasMore: boolean = false;
  @State private bangumiLoadingMore: boolean = false;
  @State private cinemas: VideoCardItem[] = [];
  @State private cinemaPage: number = 1;
  @State private cinemaTotal: number = 0;
  @State private cinemaHasMore: boolean = false;
  @State private cinemaLoadingMore: boolean = false;
  @State private loading: boolean = true;
  @State private createSheetOpen: boolean = false;
  @State private newFolderTitle: string = '';
  @State private newFolderIntro: string = '';
  @State private newFolderPrivate: boolean = false;
  @State private hdrEntered: boolean = true;
  @StorageLink('bangumiFollowTick') @Watch('onBangumiFollowTick') bangumiFollowTick: number = 0;
  private sweepTimer: number = -1;
  private loadSeq: number = 0;
  private lastBangumiMoreErrAt: number = 0;
  private lastCinemaMoreErrAt: number = 0;

  aboutToAppear(): void {
    this.activeTab = this.initialTab !== '' ? this.initialTab : 'folder';
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.sweepTimer = setTimeout(() => {
        this.sweepTimer = -1;
        this.hdrEntered = true;
      }, 24);
    } else {
      this.hdrEntered = true;
    }
    void this.loadAll();
  }

  aboutToDisappear(): void {
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
  }

  private async loadAll(): Promise<void> {
    const seq: number = ++this.loadSeq;
    this.loading = true;
    this.failedFolderCoverIds = [];
    this.bangumiLoadingMore = false;
    this.cinemaLoadingMore = false;
    const mid: number = BiliHttp.cookieMid();
    if (mid > 0) {
      const res = await Promise.all([
        BiliUserApi.fetchFavFoldersWithFirstCovers(mid),
        BiliUserApi.fetchBangumiFollowsPage(mid, 1, 1, 30),
        BiliUserApi.fetchBangumiFollowsPage(mid, 2, 1, 30)
      ]);
      if (seq !== this.loadSeq) {
        return;
      }
      this.folders = res[0];
      const bgmRes: BangumiFollowPageResult = res[1];
      this.bangumis = bgmRes.items;
      this.bangumiPage = bgmRes.page;
      this.bangumiTotal = bgmRes.total;
      this.bangumiHasMore = bgmRes.hasMore;
      const cinRes: BangumiFollowPageResult = res[2];
      this.cinemas = cinRes.items;
      this.cinemaPage = cinRes.page;
      this.cinemaTotal = cinRes.total;
      this.cinemaHasMore = cinRes.hasMore;
    }
    this.loading = false;
  }

  private onBangumiFollowTick(): void {
    const change: string = AppStorage.get<string>('bangumiFollowLastChange') ?? '';
    const sep: number = change.indexOf(':');
    if (sep <= 0) {
      return;
    }
    const sid: number = Number(change.substring(0, sep));
    const stateStr: string = change.substring(sep + 1);
    if (!Number.isFinite(sid) || sid <= 0) {
      return;
    }
    if (stateStr === '0') {
      const nextBgm: VideoCardItem[] = this.bangumis.filter((it: VideoCardItem) => it.aid !== sid);
      if (nextBgm.length !== this.bangumis.length) {
        this.bangumis = nextBgm;
        if (this.bangumiTotal > 0) {
          this.bangumiTotal = Math.max(nextBgm.length, this.bangumiTotal - 1);
        }
      }
      const nextCin: VideoCardItem[] = this.cinemas.filter((it: VideoCardItem) => it.aid !== sid);
      if (nextCin.length !== this.cinemas.length) {
        this.cinemas = nextCin;
        if (this.cinemaTotal > 0) {
          this.cinemaTotal = Math.max(nextCin.length, this.cinemaTotal - 1);
        }
      }
    } else if (stateStr === '1') {
      const existsInBgm: boolean = this.bangumis.some((it: VideoCardItem) => it.aid === sid);
      const existsInCin: boolean = this.cinemas.some((it: VideoCardItem) => it.aid === sid);
      if (!existsInBgm && !existsInCin && BiliHttp.cookieMid() > 0) {
        void this.refreshFollowListsQuietly();
      }
    }
  }

  private async refreshFollowListsQuietly(): Promise<void> {
    const mid: number = BiliHttp.cookieMid();
    if (mid <= 0) {
      return;
    }
    const seq: number = this.loadSeq;
    const res = await Promise.all([
      BiliUserApi.fetchBangumiFollowsPage(mid, 1, 1, 30),
      BiliUserApi.fetchBangumiFollowsPage(mid, 2, 1, 30)
    ]);
    if (seq !== this.loadSeq) {
      return;
    }
    if (res[0].ok) {
      this.bangumis = res[0].items;
      this.bangumiPage = res[0].page;
      this.bangumiTotal = res[0].total;
      this.bangumiHasMore = res[0].hasMore;
    }
    if (res[1].ok) {
      this.cinemas = res[1].items;
      this.cinemaPage = res[1].page;
      this.cinemaTotal = res[1].total;
      this.cinemaHasMore = res[1].hasMore;
    }
  }

  private async loadMoreFollows(isBangumi: boolean): Promise<void> {
    const mid: number = BiliHttp.cookieMid();
    if (mid <= 0 || this.loading) {
      return;
    }
    if (isBangumi) {
      if (this.bangumiLoadingMore || !this.bangumiHasMore) {
        return;
      }
      if (this.lastBangumiMoreErrAt > 0 && (Date.now() - this.lastBangumiMoreErrAt) < 1500) {
        return;
      }
      this.bangumiLoadingMore = true;
    } else {
      if (this.cinemaLoadingMore || !this.cinemaHasMore) {
        return;
      }
      if (this.lastCinemaMoreErrAt > 0 && (Date.now() - this.lastCinemaMoreErrAt) < 1500) {
        return;
      }
      this.cinemaLoadingMore = true;
    }
    const seq: number = this.loadSeq;
    const nextPage: number = (isBangumi ? this.bangumiPage : this.cinemaPage) + 1;
    const followType: number = isBangumi ? 1 : 2;
    try {
      const res: BangumiFollowPageResult = await BiliUserApi.fetchBangumiFollowsPage(mid, followType, nextPage, 30);
      if (seq !== this.loadSeq) {
        return;
      }
      if (!res.ok) {
        if (isBangumi) {
          this.lastBangumiMoreErrAt = Date.now();
          this.bangumiLoadingMore = false;
        } else {
          this.lastCinemaMoreErrAt = Date.now();
          this.cinemaLoadingMore = false;
        }
        Toast.info('加载更多失败，请稍后重试');
        return;
      }
      const existing: VideoCardItem[] = isBangumi ? this.bangumis : this.cinemas;
      const seen: Set<number> = new Set<number>();
      for (let i = 0; i < existing.length; i++) {
        seen.add(existing[i].aid);
      }
      const merged: VideoCardItem[] = existing.slice();
      let added: number = 0;
      for (let i = 0; i < res.items.length; i++) {
        if (!seen.has(res.items[i].aid)) {
          seen.add(res.items[i].aid);
          merged.push(res.items[i]);
          added += 1;
        }
      }
      const hasMoreNext: boolean = res.hasMore && added > 0;
      if (isBangumi) {
        this.lastBangumiMoreErrAt = 0;
        this.bangumis = merged;
        this.bangumiPage = res.page;
        if (res.total > 0) {
          this.bangumiTotal = res.total;
        }
        this.bangumiHasMore = hasMoreNext;
        this.bangumiLoadingMore = false;
      } else {
        this.lastCinemaMoreErrAt = 0;
        this.cinemas = merged;
        this.cinemaPage = res.page;
        if (res.total > 0) {
          this.cinemaTotal = res.total;
        }
        this.cinemaHasMore = hasMoreNext;
        this.cinemaLoadingMore = false;
      }
    } catch (_e) {
      if (isBangumi) {
        this.lastBangumiMoreErrAt = Date.now();
        this.bangumiLoadingMore = false;
      } else {
        this.lastCinemaMoreErrAt = Date.now();
        this.cinemaLoadingMore = false;
      }
    }
  }

  private markFolderCoverFailed(folderId: number): void {
    if (this.failedFolderCoverIds.indexOf(folderId) < 0) {
      this.failedFolderCoverIds = this.failedFolderCoverIds.concat([folderId]);
    }
  }

  @Builder
  followListFooter() {
    Row() {
      if (this.activeTab === 'bangumi' ? this.bangumiLoadingMore : this.cinemaLoadingMore) {
        Row({ space: 8 }) {
          LoadingProgress().width(18).height(18).color(Tokens.accent)
          Text('正在加载更多...')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
        }
      } else if (this.activeTab === 'bangumi' ? this.bangumiHasMore : this.cinemaHasMore) {
        Text('上拉或点击加载更多')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .onClick(() => {
            void this.loadMoreFollows(this.activeTab === 'bangumi');
          })
      } else {
        Text(
          '已加载全部 · 共 ' +
          String(Math.max(
            this.activeTab === 'bangumi' ? this.bangumiTotal : this.cinemaTotal,
            (this.activeTab === 'bangumi' ? this.bangumis : this.cinemas).length
          )) +
          (this.activeTab === 'bangumi' ? ' 部追番' : ' 部追剧')
        )
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
      }
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
  }

  private submitCreateFolder(): void {
    const title: string = this.newFolderTitle.trim();
    if (title === '') {
      Toast.info('请输入收藏夹名称');
      return;
    }
    Haptics.confirm();
    void BiliUserApi.createFavFolder(title, this.newFolderIntro, this.newFolderPrivate).then((ok: boolean) => {
      if (ok) {
        this.createSheetOpen = false;
        this.newFolderTitle = '';
        this.newFolderIntro = '';
        this.newFolderPrivate = false;
        Toast.ok('已新建收藏夹');
        void this.loadAll();
      } else {
        Toast.err('创建失败，请检查登录状态');
      }
    });
  }

  @Builder
  createFolderSheet() {
    Column({ space: 12 }) {
      Text('新建收藏夹')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      TextInput({ text: this.newFolderTitle, placeholder: '收藏夹标题（必填）' })
        .width('100%')
        .height(40)
        .fontSize(Tokens.fsBody)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .onChange((v: string) => { this.newFolderTitle = v; })

      TextInput({ text: this.newFolderIntro, placeholder: '简介（可选）' })
        .width('100%')
        .height(40)
        .fontSize(Tokens.fsFoot)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .onChange((v: string) => { this.newFolderIntro = v; })

      Row() {
        Text('设为私密收藏夹')
          .fontSize(Tokens.fsFoot)
          .fontColor(Tokens.fg)
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.newFolderPrivate })
          .selectedColor(Tokens.accent)
          .onChange((v: boolean) => { this.newFolderPrivate = v; })
      }
      .width('100%')

      Text('确认创建')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accentInk)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 11, bottom: 11 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accent)
        .onClick(() => { this.submitCreateFolder(); })
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 26 })
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private favTitleH(): number {
    return this.topInset + 108;
  }

  private favContentTopPad(): number {
    return this.topInset + 102;
  }

  private favTitlePillMaxW(): number {
    const rightReserve: number = (this.activeTab === 'folder' && BiliHttp.hasLoginCookie()) ? 96 : 12;
    const pad: number = resolvePagePad(this.winWidthVp);
    return Math.max(132, this.winWidthVp - pad * 2 - 40 - 10 - rightReserve);
  }

  @Builder
  pageTopBar() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.topBarMaskStyle !== 'none') {
        TopGradientBlurBackdrop({
          maskHeightVp: this.favTitleH(),
          topInset: this.topInset,
          doubleRow: true,
          immersive: false
        })
          .zIndex(0)
      }

      Column({ space: 8 }) {
        // 第一行：悬浮返回圆钮 + 我的收藏标题胶囊 + 右侧悬浮新建玻璃胶囊
        Row({ space: 10 }) {
          Row() {
            GlassSymbolButton({
              symbol: $r('sys.symbol.chevron_left'),
              label: '返回',
              btnSize: 40,
              iconSize: 20,
              onTap: () => {
                this.stack.pop();
              }
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_BACK_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)

          Row() {
            FloatingTitlePill({
              title: '我的收藏',
              subtitle: '',
              maxWidthVp: this.favTitlePillMaxW()
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)

          Blank()
            .hitTestBehavior(HitTestMode.None)

          if (this.activeTab === 'folder' && BiliHttp.hasLoginCookie()) {
            Row() {
              FloatingTextPill({
                label: '新建',
                leadingSymbol: $r('sys.symbol.plus'),
                accentText: true,
                onTap: () => {
                  this.createSheetOpen = true;
                }
              })
            }
            .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
            .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
            .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
            .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
          }
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .alignItems(VerticalAlign.Center)

        // 第二行：收藏夹 / 追番 / 追剧 悬浮液态玻璃分段胶囊（对齐观看历史与离线缓存沉浸光感）
        Row() {
          SlidingSegment({
            options: FAV_TABS,
            selected: this.activeTab,
            compact: true,
            floatingGlass: true,
            inMaterialScope: true,
            onSelect: (id: string) => {
              this.activeTab = id;
            }
          })
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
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
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Column() {
          if (this.loading) {
            Column() {
              LoadingProgress().width(32).height(32).color(Tokens.accent)
            }
            .width('100%')
            .height('100%')
            .padding({ top: this.favContentTopPad() })
            .justifyContent(FlexAlign.Center)
          } else if (!BiliHttp.hasLoginCookie()) {
            Column() {
              EmptyStateView({
                symbol: $r('sys.symbol.star'),
                title: '请先登录 B 站账号',
                actionLabel: '去登录',
                onAction: () => {
                  this.stack.pushPathByName('login', null);
                }
              })
            }
            .width('100%')
            .height('100%')
            .padding({ top: this.favContentTopPad() })
            .justifyContent(FlexAlign.Center)
          } else if (this.activeTab === 'folder') {
            if (this.folders.length === 0) {
              Column() {
                EmptyStateView({ symbol: $r('sys.symbol.folder'), title: '暂无收藏夹' })
              }
              .width('100%')
              .height('100%')
              .padding({ top: this.favContentTopPad() })
              .justifyContent(FlexAlign.Center)
            } else {
              List({ space: 10 }) {
                ForEach(this.folders, (f: FavFolderItem) => {
                  ListItem() {
                    Column({ space: 6 }) {
                      Stack({ alignContent: Alignment.BottomEnd }) {
                        if (f.cover !== '' && this.failedFolderCoverIds.indexOf(f.id) < 0) {
                          Image(f.cover)
                            .width('100%')
                            .aspectRatio(1.65)
                            .borderRadius(Tokens.rMd)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(Tokens.surface2)
                            .onError(() => {
                              this.markFolderCoverFailed(f.id);
                            })
                        } else {
                          Stack({ alignContent: Alignment.Center }) {
                            SymbolGlyph($r('sys.symbol.play_square'))
                              .fontSize(26)
                              .fontColor([Tokens.dim2])
                          }
                          .width('100%')
                          .aspectRatio(1.65)
                          .borderRadius(Tokens.rMd)
                          .backgroundColor(Tokens.surface2)
                        }
                        Text(f.mediaCount + ' 个视频')
                          .fontSize(10.5)
                          .fontColor('#FFFFFF')
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(6)
                          .backgroundColor('#99000000')
                          .margin({ right: 6, bottom: 6 })
                      }
                      .width('100%')

                      Text(f.title)
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                        .padding({ left: 4, right: 4, bottom: 4 })
                    }
                    .width('100%')
                    .alignItems(HorizontalAlign.Start)
                    .padding(6)
                    .borderRadius(Tokens.rCard)
                    .backgroundColor(Mat.cardBg(this.hdsOn))
                    .border(Mat.cardBorder(this.hdsOn))
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      Haptics.tap();
                      const p: FavDetailRouteParam = {
                        mediaId: f.id,
                        title: f.title,
                        cover: f.cover,
                        mediaCount: f.mediaCount
                      };
                      this.stack.pushPathByName('fav_detail', p);
                    })
                  }
                }, (f: FavFolderItem) => String(f.id) + '_' + f.cover + '_' + f.mediaCount + '_' + f.title + '_' + (this.failedFolderCoverIds.indexOf(f.id) >= 0 ? 'e' : 'ok'))
              }
              .lanes(resolveFolderColumns(this.winWidthVp), 10)
              .cachedCount(6)
              .contentStartOffset(this.favContentTopPad())
              .contentEndOffset(this.bottomInset + 24)
              .width('100%')
              .height('100%')
              .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
              .scrollBar(BarState.Off)
              .edgeEffect(EdgeEffect.Spring)
            }
          } else {
            Column() {
              if ((this.activeTab === 'bangumi' ? this.bangumis : this.cinemas).length === 0) {
                Column() {
                  EmptyStateView({
                    symbol: $r('sys.symbol.play_square'),
                    title: this.activeTab === 'bangumi' ? '暂无追番' : '暂无追剧'
                  })
                }
                .width('100%')
                .height('100%')
                .padding({ top: this.favContentTopPad() })
                .justifyContent(FlexAlign.Center)
              } else {
                List({ space: 10 }) {
                  ListItemGroup({
                    space: 10,
                    footer: () => {
                      this.followListFooter();
                    }
                  }) {
                    ForEach(this.activeTab === 'bangumi' ? this.bangumis : this.cinemas, (item: VideoCardItem) => {
                      ListItem() {
                        Row({ space: 12 }) {
                          Image(item.cover)
                            .id('hl_fav_bgm_' + item.id)
                            .width(74)
                            .height(100)
                            .borderRadius(Tokens.rMd)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(Tokens.surface2)
                          Column({ space: 6 }) {
                            Text(item.title)
                              .fontSize(Tokens.fsSub)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(Tokens.fg)
                              .maxLines(2)
                            if (item.ownerName !== '') {
                              Text(item.ownerName)
                                .fontSize(Tokens.fsCaption)
                                .fontColor(Tokens.dim2)
                            }
                            if (item.badgeText !== '') {
                              Text(item.badgeText)
                                .fontSize(10.5)
                                .fontColor(Tokens.accent)
                                .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                                .borderRadius(Tokens.rPill)
                                .backgroundColor(Tokens.accentSoft)
                            }
                          }
                          .alignItems(HorizontalAlign.Start)
                          .layoutWeight(1)
                        }
                        .width('100%')
                        .padding(10)
                        .borderRadius(Tokens.rCard)
                        .backgroundColor(Mat.cardBg(this.hdsOn))
                        .border(Mat.cardBorder(this.hdsOn))
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                        .onClick(() => {
                          if (item.aid > 0) {
                            Haptics.tap();
                            HeroTransition.captureForPlayer(
                              this.getUIContext(),
                              'hl_fav_bgm_' + item.id,
                              Tokens.rMd,
                              HeroTransition.playerMatchKey('', 0, item.aid, 0)
                            );
                            const p: PlayerRouteParam = {
                              bvid: '',
                              aid: 0,
                              cid: 0,
                              title: item.title,
                              cover: item.cover,
                              ownerName: item.tname !== '' ? item.tname : (this.activeTab === 'cinema' ? '追剧' : '追番'),
                              ownerMid: 0,
                              ownerFace: item.cover,
                              duration: 0,
                              isBangumi: true,
                              seasonId: item.aid,
                              epId: 0,
                              bangumiFollowed: true
                            };
                            pushFreshPlayerRoute(this.stack, p);
                          }
                        })
                      }
                    }, (item: VideoCardItem) => item.id + '_' + item.progressSec)
                  }
                }
                .lanes(resolveListColumns(this.winWidthVp), 10)
                .cachedCount(6)
                .contentStartOffset(this.favContentTopPad())
                .contentEndOffset(this.bottomInset + 20)
                .width('100%')
                .height('100%')
                .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
                .scrollBar(BarState.Off)
                .edgeEffect(EdgeEffect.Spring)
                .onScrollVisibleContentChange((_start: VisibleListContentInfo, end: VisibleListContentInfo) => {
                  const isBgm: boolean = this.activeTab === 'bangumi';
                  const curLen: number = isBgm ? this.bangumis.length : this.cinemas.length;
                  if (curLen <= 0) {
                    return;
                  }
                  if (end.itemGroupArea === ListItemGroupArea.IN_FOOTER_AREA ||
                    (end.itemIndexInGroup !== undefined && curLen >= 6 && end.itemIndexInGroup >= curLen - 4)) {
                    void this.loadMoreFollows(isBgm);
                  }
                })
                .onReachEnd(() => {
                  void this.loadMoreFollows(this.activeTab === 'bangumi');
                })
              }
            }
            .width('100%')
            .height('100%')
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(Tokens.bg)

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.createSheetOpen, this.createFolderSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.createSheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: this.favTitleH() },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
