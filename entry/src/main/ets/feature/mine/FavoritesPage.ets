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
  UpSpaceRouteParam,
  VideoCardItem
} from '../../common/Types';
import {
  BangumiFollowPageResult,
  BiliUserApi,
  CollectedFolderItem,
  CollectedFoldersPageResult,
  SeasonSubscribeResult
} from '../../core/api/BiliUserApi';
import {
  SeasonFavChangeEvent,
  decodeSeasonFavChange,
  encodeSeasonFavChange
} from '../../core/api/SeasonSubscribeHelper';
import { BiliHttp } from '../../core/net/BiliHttp';

const FAV_TABS: SegmentOption[] = [
  { id: 'folder', label: '收藏夹' },
  { id: 'collected', label: '订阅' },
  { id: 'bangumi', label: '追番' },
  { id: 'cinema', label: '追剧' }
];

/** 我的收藏总页（收藏夹[真实封面] + 订阅合集与收藏夹 + 追番 + 追剧一站整合） */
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
  @State private collectedItems: CollectedFolderItem[] = [];
  @State private collectedPage: number = 1;
  @State private collectedTotal: number = 0;
  @State private collectedHasMore: boolean = false;
  @State private collectedLoadingMore: boolean = false;
  @State private unsubPendingKey: string = '';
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
  @StorageLink('seasonFavTick') @Watch('onSeasonFavTick') seasonFavTick: number = 0;
  private pageDisposed: boolean = false;
  private sweepTimer: number = -1;
  private loadSeq: number = 0;
  private lastCollectedMoreErrAt: number = 0;
  private lastBangumiMoreErrAt: number = 0;
  private lastCinemaMoreErrAt: number = 0;

  aboutToAppear(): void {
    this.pageDisposed = false;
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
    this.pageDisposed = true;
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
  }

  private async loadAll(): Promise<void> {
    const seq: number = ++this.loadSeq;
    this.loading = true;
    this.failedFolderCoverIds = [];
    this.collectedLoadingMore = false;
    this.bangumiLoadingMore = false;
    this.cinemaLoadingMore = false;
    const mid: number = BiliHttp.cookieMid();
    if (mid > 0) {
      const res = await Promise.all([
        BiliUserApi.fetchFavFoldersWithFirstCovers(mid),
        BiliUserApi.fetchBangumiFollowsPage(mid, 1, 1, 30),
        BiliUserApi.fetchBangumiFollowsPage(mid, 2, 1, 30),
        BiliUserApi.fetchCollectedFoldersPage(mid, 1, 20)
      ]);
      if (this.pageDisposed || seq !== this.loadSeq) {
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
      const colRes: CollectedFoldersPageResult = res[3];
      this.collectedItems = colRes.items;
      this.collectedPage = colRes.page;
      this.collectedTotal = colRes.total;
      this.collectedHasMore = colRes.hasMore;
    }
    this.loading = false;
  }

  private onSeasonFavTick(): void {
    const ev: SeasonFavChangeEvent | null = decodeSeasonFavChange(AppStorage.get<string>('seasonFavLastChange') ?? '');
    if (ev === null) {
      return;
    }
    if (!ev.subscribed) {
      const next: CollectedFolderItem[] = this.collectedItems.filter(
        (it: CollectedFolderItem) => !(it.isSeason && it.id === ev.seasonId)
      );
      if (next.length !== this.collectedItems.length) {
        this.collectedItems = next;
        if (this.collectedTotal > 0) {
          this.collectedTotal = Math.max(next.length, this.collectedTotal - 1);
        }
      }
    } else {
      const exists: boolean = this.collectedItems.some((it: CollectedFolderItem) => it.isSeason && it.id === ev.seasonId);
      if (!exists && BiliHttp.cookieMid() > 0) {
        void this.refreshCollectedQuietly();
      }
    }
  }

  private async refreshCollectedQuietly(): Promise<void> {
    const mid: number = BiliHttp.cookieMid();
    if (mid <= 0) {
      return;
    }
    const seq: number = this.loadSeq;
    const colRes: CollectedFoldersPageResult = await BiliUserApi.fetchCollectedFoldersPage(mid, 1, 20);
    if (this.pageDisposed || seq !== this.loadSeq) {
      return;
    }
    if (colRes.ok) {
      this.collectedItems = colRes.items;
      this.collectedPage = colRes.page;
      this.collectedTotal = colRes.total;
      this.collectedHasMore = colRes.hasMore;
    }
  }

  private async loadMoreCollected(): Promise<void> {
    const mid: number = BiliHttp.cookieMid();
    if (mid <= 0 || this.loading || this.collectedLoadingMore || !this.collectedHasMore) {
      return;
    }
    if (this.lastCollectedMoreErrAt > 0 && (Date.now() - this.lastCollectedMoreErrAt) < 1500) {
      return;
    }
    this.collectedLoadingMore = true;
    const seq: number = this.loadSeq;
    const nextPage: number = this.collectedPage + 1;
    try {
      const res: CollectedFoldersPageResult = await BiliUserApi.fetchCollectedFoldersPage(mid, nextPage, 20);
      if (this.pageDisposed || seq !== this.loadSeq) {
        return;
      }
      if (!res.ok) {
        this.lastCollectedMoreErrAt = Date.now();
        this.collectedLoadingMore = false;
        Toast.info('加载更多订阅失败，请稍后重试');
        return;
      }
      const seen: Set<string> = new Set<string>();
      for (let i = 0; i < this.collectedItems.length; i++) {
        seen.add((this.collectedItems[i].isSeason ? 's_' : 'f_') + String(this.collectedItems[i].id));
      }
      const merged: CollectedFolderItem[] = this.collectedItems.slice();
      let added: number = 0;
      for (let i = 0; i < res.items.length; i++) {
        const k: string = (res.items[i].isSeason ? 's_' : 'f_') + String(res.items[i].id);
        if (!seen.has(k)) {
          seen.add(k);
          merged.push(res.items[i]);
          added += 1;
        }
      }
      this.lastCollectedMoreErrAt = 0;
      this.collectedItems = merged;
      this.collectedPage = res.page;
      if (res.total > 0) {
        this.collectedTotal = res.total;
      }
      this.collectedHasMore = res.hasMore && added > 0;
      this.collectedLoadingMore = false;
    } catch (_e) {
      if (!this.pageDisposed && seq === this.loadSeq) {
        this.lastCollectedMoreErrAt = Date.now();
        this.collectedLoadingMore = false;
      }
    }
  }

  private openCollectedItem(item: CollectedFolderItem): void {
    if (item.isInvalid) {
      Toast.info('该订阅内容已失效，可点击右侧取消订阅');
      return;
    }
    Haptics.tap();
    if (item.isSeason) {
      if (item.mid <= 0) {
        Toast.info('暂未获取到该合集所属 UP 主信息');
        return;
      }
      const p: UpSpaceRouteParam = {
        mid: item.mid,
        name: item.upperName,
        face: item.upperFace,
        initialTab: 'collection',
        initialCollectionId: item.id,
        initialCollectionKind: 'season',
        initialCollectionTitle: item.title
      };
      this.stack.pushPathByName('up_space', p);
    } else {
      const p: FavDetailRouteParam = {
        mediaId: item.id,
        title: item.title,
        cover: item.cover,
        mediaCount: item.mediaCount,
        readOnly: true
      };
      this.stack.pushPathByName('fav_detail', p);
    }
  }

  private unsubscribeCollectedItem(item: CollectedFolderItem): void {
    const key: string = (item.isSeason ? 's_' : 'f_') + String(item.id);
    if (this.unsubPendingKey === key) {
      return;
    }
    this.unsubPendingKey = key;
    if (item.isSeason) {
      void BiliUserApi.subscribeSeasonDetailed(item.id, false, '', item.mid).then((res: SeasonSubscribeResult) => {
        if (this.unsubPendingKey === key) {
          this.unsubPendingKey = '';
        }
        if (this.pageDisposed) {
          return;
        }
        if (res.ok) {
          this.collectedItems = this.collectedItems.filter(
            (it: CollectedFolderItem) => !(it.isSeason && it.id === item.id)
          );
          if (this.collectedTotal > 0) {
            this.collectedTotal = Math.max(this.collectedItems.length, this.collectedTotal - 1);
          }
          AppStorage.setOrCreate('seasonFavLastChange', encodeSeasonFavChange(item.id, false));
          AppStorage.setOrCreate('seasonFavTick', Date.now());
          Haptics.soft();
          Toast.info('已取消订阅合集');
        } else {
          Toast.err(res.message !== '' ? res.message : '取消订阅失败，请稍后重试');
        }
      });
    } else {
      void BiliUserApi.unfavCollectedFolder(item.id).then((ok: boolean) => {
        if (this.unsubPendingKey === key) {
          this.unsubPendingKey = '';
        }
        if (this.pageDisposed) {
          return;
        }
        if (ok) {
          this.collectedItems = this.collectedItems.filter(
            (it: CollectedFolderItem) => !(!it.isSeason && it.id === item.id)
          );
          if (this.collectedTotal > 0) {
            this.collectedTotal = Math.max(this.collectedItems.length, this.collectedTotal - 1);
          }
          Haptics.soft();
          Toast.info('已取消订阅收藏夹');
        } else {
          Toast.err('取消订阅失败，请稍后重试');
        }
      });
    }
  }

  @Builder
  collectedListFooter() {
    Row() {
      if (this.collectedLoadingMore) {
        Row({ space: 8 }) {
          LoadingProgress().width(18).height(18).color(Tokens.accent)
          Text('正在加载更多...')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
        }
      } else if (this.collectedHasMore) {
        Text('上拉或点击加载更多')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .onClick(() => {
            void this.loadMoreCollected();
          })
      } else {
        Text('已加载全部 · 共 ' + String(Math.max(this.collectedTotal, this.collectedItems.length)) + ' 项订阅')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
      }
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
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
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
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
          } else if (this.activeTab === 'collected') {
            if (this.collectedItems.length === 0) {
              Column() {
                EmptyStateView({
                  symbol: $r('sys.symbol.rectangle_stack'),
                  title: '暂无订阅的合集或收藏夹'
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
                    this.collectedListFooter();
                  }
                }) {
                  ForEach(this.collectedItems, (item: CollectedFolderItem) => {
                    ListItem() {
                      Row({ space: 12 }) {
                        Stack({ alignContent: Alignment.BottomEnd }) {
                          if (item.cover !== '') {
                            Image(item.cover)
                              .width(116)
                              .height(72)
                              .borderRadius(Tokens.rMd)
                              .objectFit(ImageFit.Cover)
                              .backgroundColor(Tokens.surface2)
                          } else {
                            Stack({ alignContent: Alignment.Center }) {
                              SymbolGlyph($r('sys.symbol.rectangle_stack'))
                                .fontSize(24)
                                .fontColor([Tokens.dim2])
                            }
                            .width(116)
                            .height(72)
                            .borderRadius(Tokens.rMd)
                            .backgroundColor(Tokens.surface2)
                          }

                          Text(item.isInvalid ? '已失效' : (item.isSeason ? '合集' : '收藏夹'))
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                            .borderRadius(5)
                            .backgroundColor(item.isInvalid ? '#CC6B7280' : (item.isSeason ? Tokens.accent : '#B3000000'))
                            .position({ left: 5, top: 5 })

                          Text(String(item.mediaCount) + (item.isSeason ? ' 集' : ' 个视频'))
                            .fontSize(9.5)
                            .fontColor('#FFFFFF')
                            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                            .borderRadius(5)
                            .backgroundColor('#99000000')
                            .margin({ right: 5, bottom: 5 })
                        }
                        .width(116)
                        .height(72)
                        .flexShrink(0)

                        Column({ space: 5 }) {
                          Text(item.title)
                            .fontSize(Tokens.fsSub)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(item.isInvalid ? Tokens.dim2 : Tokens.fg)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .width('100%')

                          Row({ space: 6 }) {
                            if (item.upperName !== '') {
                              Text('UP · ' + item.upperName)
                                .fontSize(Tokens.fsCaption)
                                .fontColor(Tokens.dim2)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .layoutWeight(1)
                            } else {
                              Blank().layoutWeight(1)
                            }

                            Row({ space: 3 }) {
                              if (this.unsubPendingKey === ((item.isSeason ? 's_' : 'f_') + String(item.id))) {
                                LoadingProgress()
                                  .width(11)
                                  .height(11)
                                  .color(Tokens.dim)
                              }
                              Text('取消订阅')
                                .fontSize(11)
                                .maxFontScale(1.15)
                                .fontWeight(FontWeight.Medium)
                                .fontColor(Tokens.dim)
                                .maxLines(1)
                            }
                            .id('fav_collected_unsub_' + (item.isSeason ? 's_' : 'f_') + String(item.id))
                            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor(Tokens.surface2)
                            .border({ width: 0.5, color: Tokens.lineSoft })
                            .flexShrink(0)
                            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                            .onClick(() => {
                              this.unsubscribeCollectedItem(item);
                            })
                          }
                          .width('100%')
                          .alignItems(VerticalAlign.Center)
                        }
                        .layoutWeight(1)
                        .constraintSize({ minWidth: 0 })
                        .alignItems(HorizontalAlign.Start)
                      }
                      .width('100%')
                      .padding(10)
                      .borderRadius(Tokens.rCard)
                      .backgroundColor(Mat.cardBg(this.hdsOn))
                      .border(Mat.cardBorder(this.hdsOn))
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => {
                        this.openCollectedItem(item);
                      })
                    }
                  }, (item: CollectedFolderItem) => (item.isSeason ? 'col_s_' : 'col_f_') + String(item.id))
                }
              }
              .id('fav_collected_list')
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
                const curLen: number = this.collectedItems.length;
                if (curLen <= 0) {
                  return;
                }
                if (end.itemGroupArea === ListItemGroupArea.IN_FOOTER_AREA ||
                  (end.itemIndexInGroup !== undefined && curLen >= 6 && end.itemIndexInGroup >= curLen - 4)) {
                  void this.loadMoreCollected();
                }
              })
              .onReachEnd(() => {
                void this.loadMoreCollected();
              })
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
