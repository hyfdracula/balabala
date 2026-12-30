import {
  resolveFolderColumns,
  resolveListColumns,
  resolvePagePad
} from '../../common/Adaptive';
import { AppCtx } from '../../common/AppCtx';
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
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import {
  isBottomAudioMiniBarOccupying,
  resolveSubPageBottomReserveVp
} from '../../common/SafeAreaReservePolicy';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { StorageKeys } from '../../common/StorageKeys';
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
  FavFolderActionResult,
  SeasonSubscribeResult
} from '../../core/api/BiliUserApi';
import {
  buildDeleteFavFolderConfirmMessage,
  canDeleteFavFolderItem,
  removeFavFolderById
} from '../../core/api/FavFolderHelper';
import {
  COLLECTED_FOLDER_TYPE,
  COLLECTED_UGC_SEASON_TYPE,
  CollectedFavChangeEvent,
  decodeCollectedFavChange,
  encodeSeasonFavChange
} from '../../core/api/SeasonSubscribeHelper';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  CompactGridCardBoxLayout,
  VideoListBoxLayout,
  resolveCompactGridCardBoxLayout,
  resolvePlayerPanelUsesSurfaceBg,
  resolveVideoListBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';
import {
  FAV_SWIPE_DRAG_EPSILON,
  computeFavDragProgress,
  isFavSwipeClickBlocked,
  resolveFavTabId,
  resolveFavTabIndex,
  shouldAcceptFavSwiperTarget,
  shouldRejectFavSwipePan,
  shouldUseFastFavTabAnimation
} from './FavoritesTabSwipeHelper';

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
  @StorageLink(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP) titleBtnRightReserveVp: number = 0;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink(StorageKeys.PURE_BLACK_DARK) pureBlackDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.AUDIO_ACTIVE) audioActive: boolean = false;
  @StorageLink(StorageKeys.AUDIO_PLAYER_SHEET_OPEN) audioPlayerSheetOpen: boolean = false;
  @StorageLink(StorageKeys.AUDIO_MINI_RIGHT_MODE) audioMiniRightMode: boolean = false;

  private resolvedBottomOffset(baseExtraVp: number = 20): number {
    return resolveSubPageBottomReserveVp(
      this.bottomInset,
      baseExtraVp,
      isBottomAudioMiniBarOccupying(this.audioActive, this.audioPlayerSheetOpen, this.audioMiniRightMode)
    );
  }

  private folderGridBox(): CompactGridCardBoxLayout {
    return resolveCompactGridCardBoxLayout(this.playerInfoBoxStyle, this.winWidthVp, resolvePagePad(this.winWidthVp));
  }

  private listBox(): VideoListBoxLayout {
    return resolveVideoListBoxLayout(
      this.playerInfoBoxStyle,
      resolveListColumns(this.winWidthVp),
      resolvePagePad(this.winWidthVp)
    );
  }

  private paneSurfaceBg(isGrid: boolean): string {
    if (!isGrid && resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark)) {
      return Tokens.surface;
    }
    return Tokens.bg;
  }

  @State private activeTab: string = 'folder';
  @State private dragProgress: number = -1;
  @State private folders: FavFolderItem[] = [];
  @State private failedFolderCoverIds: number[] = [];
  @State private failedCollectedCoverKeys: string[] = [];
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
  @State private creatingFolder: boolean = false;
  @State private deletingFolderId: number = 0;
  @State private newFolderTitle: string = '';
  @State private newFolderIntro: string = '';
  @State private newFolderPrivate: boolean = false;
  @State private hdrEntered: boolean = true;
  @StorageLink('bangumiFollowTick') @Watch('onBangumiFollowTick') bangumiFollowTick: number = 0;
  @StorageLink(StorageKeys.SEASON_FAV_TICK) @Watch('onSeasonFavTick') seasonFavTick: number = 0;
  @StorageLink(StorageKeys.MINE_ASSETS_TICK) @Watch('onMineAssetsTick') mineAssetsTick: number = 0;
  private pageDisposed: boolean = false;
  private sweepTimer: number = -1;
  private tabSwiperCtrl: SwiperController = new SwiperController();
  private tabSwiperInitIdx: number = 0;
  private swiperWidthVp: number = 0;
  private programmaticTargetIdx: number = -1;
  private programmaticTimer: number = -1;
  private dragGuardTimer: number = -1;
  private swiperDragging: boolean = false;
  private gestureSwipeActive: boolean = false;
  private lastSwipeEndAt: number = 0;
  private lastDragProg: number = -1;
  private lastFolderLongPressAt: number = 0;
  private selfAssetsRefreshAt: number = 0;
  private loadSeq: number = 0;
  private folderRefreshSeq: number = 0;
  private lastCollectedMoreErrAt: number = 0;
  private lastBangumiMoreErrAt: number = 0;
  private lastCinemaMoreErrAt: number = 0;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('favorites', ['favorites_bangumi']);

  aboutToAppear(): void {
    this.pageDisposed = false;
    const initIdx: number = resolveFavTabIndex(this.initialTab);
    this.tabSwiperInitIdx = initIdx;
    this.activeTab = resolveFavTabId(initIdx);
    this.resetTransientSwipeState();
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
    this.pageTrans.unbind();
    Motion.endTransitionPriority('fav_swiper');
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
    this.resetTransientSwipeState();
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

  private resetDragProgress(): void {
    this.lastDragProg = -1;
    if (this.dragProgress >= 0) {
      this.dragProgress = -1;
    }
  }

  private resetTransientSwipeState(): void {
    this.clearProgrammaticTimer();
    this.clearDragGuardTimer();
    this.programmaticTargetIdx = -1;
    this.swiperDragging = false;
    this.gestureSwipeActive = false;
    this.resetDragProgress();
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
    }, 120);
  }

  private isSwiperMounted(): boolean {
    return !this.loading && BiliHttp.hasLoginCookie();
  }

  private isSwipeClickBlocked(): boolean {
    return isFavSwipeClickBlocked(this.swiperDragging, this.lastSwipeEndAt, Date.now());
  }

  private commitTabIndex(idx: number, playHaptic: boolean): void {
    const targetTab: string = resolveFavTabId(idx);
    const safeIdx: number = resolveFavTabIndex(targetTab);
    this.tabSwiperInitIdx = safeIdx;
    if (this.activeTab !== targetTab) {
      this.activeTab = targetTab;
      if (playHaptic) {
        Haptics.tick();
      }
    }
  }

  private selectTabById(id: string): void {
    const targetIdx: number = resolveFavTabIndex(id);
    const resolvedId: string = resolveFavTabId(targetIdx);
    if (resolvedId === this.activeTab) {
      return;
    }
    const curIdx: number = resolveFavTabIndex(this.activeTab);
    this.clearDragGuardTimer();
    this.resetDragProgress();
    this.swiperDragging = false;
    this.gestureSwipeActive = false;
    this.activeTab = resolvedId;
    this.tabSwiperInitIdx = targetIdx;
    if (!this.isSwiperMounted()) {
      this.clearProgrammaticTimer();
      this.programmaticTargetIdx = -1;
      return;
    }
    this.clearProgrammaticTimer();
    this.programmaticTargetIdx = targetIdx;
    this.programmaticTimer = setTimeout(() => {
      this.programmaticTimer = -1;
      this.programmaticTargetIdx = -1;
    }, 450);
    try {
      const animMode: SwiperAnimationMode = shouldUseFastFavTabAnimation(curIdx, targetIdx)
        ? SwiperAnimationMode.FAST_ANIMATION
        : SwiperAnimationMode.DEFAULT_ANIMATION;
      this.tabSwiperCtrl.changeIndex(targetIdx, animMode);
    } catch (_e) {
      this.clearProgrammaticTimer();
      this.programmaticTargetIdx = -1;
    }
  }

  private async loadAll(): Promise<void> {
    const seq: number = ++this.loadSeq;
    this.resetTransientSwipeState();
    this.loading = true;
    this.failedFolderCoverIds = [];
    this.failedCollectedCoverKeys = [];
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
      await Motion.awaitTransitionSettle(500);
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
    const ev: CollectedFavChangeEvent | null = decodeCollectedFavChange(
      AppStorage.get<string>(StorageKeys.SEASON_FAV_LAST_CHANGE) ?? ''
    );
    if (ev === null) {
      return;
    }
    const isSeasonEv: boolean = ev.itemType === COLLECTED_UGC_SEASON_TYPE;
    if (!ev.subscribed) {
      const next: CollectedFolderItem[] = this.collectedItems.filter(
        (it: CollectedFolderItem) => !(it.isSeason === isSeasonEv && it.id === ev.id)
      );
      if (next.length !== this.collectedItems.length) {
        this.collectedItems = next;
        if (this.collectedTotal > 0) {
          this.collectedTotal = Math.max(next.length, this.collectedTotal - 1);
        }
      }
    } else {
      const exists: boolean = this.collectedItems.some(
        (it: CollectedFolderItem) => it.isSeason === isSeasonEv && it.id === ev.id
      );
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
    if (item.isSeason && item.mid > 0) {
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
        readOnly: true,
        collectionType: item.isSeason ? COLLECTED_UGC_SEASON_TYPE : COLLECTED_FOLDER_TYPE,
        upperMid: item.mid,
        upperName: item.upperName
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
          AppStorage.setOrCreate(StorageKeys.SEASON_FAV_LAST_CHANGE, encodeSeasonFavChange(item.id, false));
          AppStorage.setOrCreate(StorageKeys.SEASON_FAV_TICK, Date.now());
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

  private markCollectedCoverFailed(key: string): void {
    if (this.failedCollectedCoverKeys.indexOf(key) < 0) {
      this.failedCollectedCoverKeys = this.failedCollectedCoverKeys.concat([key]);
    }
  }

  @Builder
  bangumiListFooter() {
    Row() {
      if (this.bangumiLoadingMore) {
        Row({ space: 8 }) {
          LoadingProgress().width(18).height(18).color(Tokens.accent)
          Text('正在加载更多...')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
        }
      } else if (this.bangumiHasMore) {
        Text('上拉或点击加载更多')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .onClick(() => {
            void this.loadMoreFollows(true);
          })
      } else {
        Text('已加载全部 · 共 ' + String(Math.max(this.bangumiTotal, this.bangumis.length)) + ' 部追番')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
      }
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  cinemaListFooter() {
    Row() {
      if (this.cinemaLoadingMore) {
        Row({ space: 8 }) {
          LoadingProgress().width(18).height(18).color(Tokens.accent)
          Text('正在加载更多...')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
        }
      } else if (this.cinemaHasMore) {
        Text('上拉或点击加载更多')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .onClick(() => {
            void this.loadMoreFollows(false);
          })
      } else {
        Text('已加载全部 · 共 ' + String(Math.max(this.cinemaTotal, this.cinemas.length)) + ' 部追剧')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
      }
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
  }

  private onMineAssetsTick(): void {
    if (this.pageDisposed || !BiliHttp.hasLoginCookie()) {
      return;
    }
    if (this.selfAssetsRefreshAt > 0 && (Date.now() - this.selfAssetsRefreshAt) < 800) {
      return;
    }
    void this.refreshFoldersQuietly();
  }

  private async refreshFoldersQuietly(): Promise<void> {
    const mid: number = BiliHttp.cookieMid();
    if (mid <= 0 || this.pageDisposed) {
      return;
    }
    const seq: number = ++this.folderRefreshSeq;
    const prevCovers: Map<number, string> = new Map<number, string>();
    for (let i = 0; i < this.folders.length; i++) {
      if (this.folders[i].cover !== '') {
        prevCovers.set(this.folders[i].id, this.folders[i].cover);
      }
    }
    const detail = await BiliUserApi.fetchFavFoldersDetailed(mid);
    if (this.pageDisposed || seq !== this.folderRefreshSeq || !detail.ok) {
      return;
    }
    const merged: FavFolderItem[] = [];
    for (let i = 0; i < detail.folders.length; i++) {
      const f: FavFolderItem = detail.folders[i];
      const existingCover: string = prevCovers.get(f.id) ?? '';
      merged.push({
        id: f.id,
        fid: f.fid,
        mid: f.mid,
        title: f.title,
        mediaCount: f.mediaCount,
        cover: f.cover !== '' ? f.cover : existingCover,
        intro: f.intro,
        attr: f.attr,
        favState: f.favState
      });
    }
    this.folders = merged;
    let needCovers: boolean = false;
    for (let i = 0; i < merged.length; i++) {
      if (merged[i].mediaCount > 0 && merged[i].cover === '') {
        needCovers = true;
        break;
      }
    }
    if (needCovers) {
      const filled: FavFolderItem[] = await BiliUserApi.fillFavFolderCovers(merged, 0, mid);
      if (!this.pageDisposed && seq === this.folderRefreshSeq) {
        this.folders = filled;
      }
    }
  }

  private liveFolderById(folderId: number, fallback: FavFolderItem): FavFolderItem {
    for (let i = 0; i < this.folders.length; i++) {
      if (this.folders[i].id === folderId) {
        return this.folders[i];
      }
    }
    return fallback;
  }

  private confirmDeleteFolder(folder: FavFolderItem): void {
    if (this.deletingFolderId > 0) {
      return;
    }
    if (!canDeleteFavFolderItem(folder)) {
      Toast.info('默认收藏夹不支持删除');
      return;
    }
    Haptics.warn();
    AppCtx.confirm(
      '删除收藏夹',
      buildDeleteFavFolderConfirmMessage(folder.title, folder.mediaCount),
      '删除',
      () => {
        if (this.pageDisposed || this.deletingFolderId > 0) {
          return;
        }
        this.deletingFolderId = folder.id;
        this.selfAssetsRefreshAt = Date.now();
        void BiliUserApi.deleteFavFolderDetailed(folder.id).then((res: FavFolderActionResult) => {
          if (this.deletingFolderId === folder.id) {
            this.deletingFolderId = 0;
          }
          if (this.pageDisposed) {
            return;
          }
          if (res.ok) {
            this.selfAssetsRefreshAt = Date.now();
            this.folders = removeFavFolderById(this.folders, folder.id);
            Haptics.success();
            Toast.ok('已删除收藏夹');
          } else {
            Toast.err(res.message !== '' ? res.message : '删除收藏夹失败，请稍后重试');
          }
        });
      },
      true
    );
  }

  private submitCreateFolder(): void {
    if (this.creatingFolder) {
      return;
    }
    const title: string = this.newFolderTitle.trim();
    if (title === '') {
      Toast.info('请输入收藏夹名称');
      return;
    }
    this.creatingFolder = true;
    Haptics.confirm();
    void BiliUserApi.createFavFolder(title, this.newFolderIntro, this.newFolderPrivate).then((ok: boolean) => {
      this.creatingFolder = false;
      if (this.pageDisposed) {
        return;
      }
      if (ok) {
        this.createSheetOpen = false;
        this.newFolderTitle = '';
        this.newFolderIntro = '';
        this.newFolderPrivate = false;
        Toast.ok('已新建收藏夹');
        this.selfAssetsRefreshAt = Date.now();
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
        void this.refreshFoldersQuietly();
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
        .id('fav_create_folder_title_input')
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

      Text(this.creatingFolder ? '创建中...' : '确认创建')
        .id('fav_create_folder_submit')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accentInk)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 11, bottom: 11 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accent)
        .opacity(this.creatingFolder ? 0.65 : 1)
        .enabled(!this.creatingFolder)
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
          .hitTestBehavior(HitTestMode.None)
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
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode, this.animationSpeed) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_BACK_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode, this.animationSpeed) : null)

          Row() {
            FloatingTitlePill({
              title: '我的收藏',
              subtitle: '',
              maxWidthVp: this.favTitlePillMaxW()
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode, this.animationSpeed) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode, this.animationSpeed) : null)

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
            .id('fav_create_folder_btn')
            .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
            .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode, this.animationSpeed) : null)
            .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
            .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode, this.animationSpeed) : null)
          }
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .alignItems(VerticalAlign.Center)

        // 第二行：收藏夹 / 订阅 / 追番 / 追剧 悬浮液态玻璃分段胶囊（支持横向滑动跟手联动）
        Row() {
          SlidingSegment({
            options: FAV_TABS,
            selected: this.activeTab,
            dragProgress: this.dragProgress,
            compact: true,
            floatingGlass: true,
            inMaterialScope: true,
            onSelect: (id: string) => {
              this.selectTabById(id);
            }
          })
        }
        .id('fav_tab_segment')
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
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

  @Builder
  folderTabPane() {
    Column() {
      if (this.folders.length === 0) {
        Column() {
          EmptyStateView({ symbol: $r('sys.symbol.folder'), title: '暂无收藏夹' })
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.favContentTopPad() })
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: this.folderGridBox().listSpace }) {
          ForEach(this.folders, (f: FavFolderItem) => {
            ListItem() {
              Column({ space: 6 }) {
                Stack({ alignContent: Alignment.BottomEnd }) {
                  if (this.liveFolderById(f.id, f).cover !== '' && this.failedFolderCoverIds.indexOf(f.id) < 0) {
                    Image(this.liveFolderById(f.id, f).cover)
                      .width('100%')
                      .aspectRatio(1.65)
                      .borderRadius(this.folderGridBox().coverRadius)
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
                    .borderRadius(this.folderGridBox().coverRadius)
                    .backgroundColor(Tokens.surface2)
                  }
                  Text(this.liveFolderById(f.id, f).mediaCount + ' 个视频')
                    .fontSize(10.5)
                    .fontColor('#FFFFFF')
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(6)
                    .backgroundColor('#99000000')
                    .margin({ right: 6, bottom: 6 })
                }
                .width('100%')

                Row({ space: 4 }) {
                  Text(this.liveFolderById(f.id, f).title)
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ minWidth: 0 })
                    .layoutWeight(1)

                  if (canDeleteFavFolderItem(this.liveFolderById(f.id, f))) {
                    Stack({ alignContent: Alignment.Center }) {
                      if (this.deletingFolderId === f.id) {
                        LoadingProgress()
                          .width(13)
                          .height(13)
                          .color(Tokens.err)
                      } else {
                        SymbolGlyph($r('sys.symbol.trash'))
                          .fontSize(13.5)
                          .maxFontScale(1.15)
                          .fontColor([Tokens.dim2])
                      }
                    }
                    .id('fav_folder_del_' + String(f.id))
                    .width(26)
                    .height(26)
                    .borderRadius(13)
                    .backgroundColor(Tokens.surface2)
                    .flexShrink(0)
                    .enabled(this.deletingFolderId <= 0)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
                    .onClick(() => {
                      if (this.isSwipeClickBlocked()) {
                        return;
                      }
                      this.confirmDeleteFolder(this.liveFolderById(f.id, f));
                    })
                  }
                }
                .width('100%')
                .height(28)
                .alignItems(VerticalAlign.Center)
                .padding({ left: 4, right: 2, bottom: 2 })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(this.folderGridBox().continuous ? 5 : 6)
              .borderRadius(this.folderGridBox().cardRadius)
              .backgroundColor(this.folderGridBox().continuous ? Tokens.surface : Mat.cardBg(this.hdsOn))
              .border(this.folderGridBox().continuous
                ? ((this.themeDark && this.pureBlackDark)
                  ? { width: 0.5, color: Tokens.lineSoft }
                  : { width: 0, color: Color.Transparent })
                : Mat.cardBorder(this.hdsOn))
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .gesture(
                LongPressGesture({ repeat: false, duration: 420 })
                  .onAction(() => {
                    this.lastFolderLongPressAt = Date.now();
                    this.confirmDeleteFolder(this.liveFolderById(f.id, f));
                  })
              )
              .onClick(() => {
                if (this.isSwipeClickBlocked() || (Date.now() - this.lastFolderLongPressAt) < 450) {
                  return;
                }
                Haptics.tap();
                const live: FavFolderItem = this.liveFolderById(f.id, f);
                const p: FavDetailRouteParam = {
                  mediaId: live.id,
                  title: live.title,
                  cover: live.cover,
                  mediaCount: live.mediaCount,
                  intro: live.intro,
                  attr: live.attr
                };
                this.stack.pushPathByName('fav_detail', p);
              })
            }
          }, (f: FavFolderItem) => 'fav_folder_' + String(f.id))
        }
        .id('fav_folder_list')
        .lanes(resolveFolderColumns(this.winWidthVp), this.folderGridBox().gutter)
        .cachedCount(6)
        .contentStartOffset(this.favContentTopPad())
        .contentEndOffset(this.resolvedBottomOffset(24))
        .width('100%')
        .height('100%')
        .padding({ left: this.folderGridBox().outerPadH, right: this.folderGridBox().outerPadH })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .id('fav_pane_folder')
    .width('100%')
    .height('100%')
  }

  @Builder
  collectedTabPane() {
    Column() {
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
        List({ space: this.listBox().listSpace }) {
          ListItemGroup({
            space: this.listBox().listSpace,
            footer: () => {
              this.collectedListFooter();
            }
          }) {
            ForEach(this.collectedItems, (item: CollectedFolderItem) => {
              ListItem() {
                Row({ space: 12 }) {
                  Stack({ alignContent: Alignment.BottomEnd }) {
                    if (item.cover !== '' &&
                      this.failedCollectedCoverKeys.indexOf((item.isSeason ? 's_' : 'f_') + String(item.id)) < 0) {
                      Image(item.cover)
                        .width(116)
                        .height(72)
                        .borderRadius(Tokens.rMd)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface2)
                        .onError(() => {
                          this.markCollectedCoverFailed((item.isSeason ? 's_' : 'f_') + String(item.id));
                        })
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
                        if (this.isSwipeClickBlocked()) {
                          return;
                        }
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
                .padding(this.listBox().flatContinuous
                  ? { left: this.listBox().flatPadH, right: this.listBox().flatPadH, top: 10, bottom: 10 }
                  : 10)
                .borderRadius(this.listBox().flatContinuous ? 0 : Tokens.rCard)
                .backgroundColor(this.listBox().flatContinuous
                  ? (!this.themeDark ? Tokens.surface : Color.Transparent)
                  : Mat.cardBg(this.hdsOn))
                .border(this.listBox().flatContinuous
                  ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
                  : Mat.cardBorder(this.hdsOn))
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: this.listBox().flatContinuous ? 0.985 : 0.97 })
                .onClick(() => {
                  if (this.isSwipeClickBlocked()) {
                    return;
                  }
                  this.openCollectedItem(item);
                })
              }
            }, (item: CollectedFolderItem) => (item.isSeason ? 'col_s_' : 'col_f_') + String(item.id))
          }
        }
        .id('fav_collected_list')
        .lanes(resolveListColumns(this.winWidthVp), this.listBox().laneGutter)
        .cachedCount(6)
        .contentStartOffset(this.favContentTopPad())
        .contentEndOffset(this.resolvedBottomOffset(20))
        .width('100%')
        .height('100%')
        .padding({ left: this.listBox().outerPadH, right: this.listBox().outerPadH })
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
    }
    .id('fav_pane_collected')
    .width('100%')
    .height('100%')
    .backgroundColor(this.paneSurfaceBg(false))
  }

  @Builder
  followCardRow(item: VideoCardItem, isCinema: boolean) {
    Row({ space: 12 }) {
      Image(item.cover)
        .id((isCinema ? 'hl_fav_cin_' : 'hl_fav_bgm_') + item.id)
        .width(74)
        .height(100)
        .borderRadius(this.listBox().flatContinuous ? 6 : Tokens.rMd)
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
    .padding(this.listBox().flatContinuous
      ? { left: this.listBox().flatPadH, right: this.listBox().flatPadH, top: 10, bottom: 10 }
      : 10)
    .borderRadius(this.listBox().flatContinuous ? 0 : Tokens.rCard)
    .backgroundColor(this.listBox().flatContinuous
      ? (!this.themeDark ? Tokens.surface : Color.Transparent)
      : Mat.cardBg(this.hdsOn))
    .border(this.listBox().flatContinuous
      ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
      : Mat.cardBorder(this.hdsOn))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: this.listBox().flatContinuous ? 0.985 : 0.97 })
    .onClick(() => {
      if (this.isSwipeClickBlocked()) {
        return;
      }
      if (item.aid > 0) {
        Haptics.tap();
        const heroId: string = (isCinema ? 'hl_fav_cin_' : 'hl_fav_bgm_') + item.id;
        HeroTransition.captureForPlayer(
          this.getUIContext(),
          heroId,
          Tokens.rMd,
          HeroTransition.playerMatchKey('', 0, item.aid, 0)
        );
        const p: PlayerRouteParam = {
          bvid: '',
          aid: 0,
          cid: 0,
          title: item.title,
          cover: item.cover,
          ownerName: item.tname !== '' ? item.tname : (isCinema ? '追剧' : '追番'),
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

  @Builder
  bangumiTabPane() {
    Column() {
      if (this.bangumis.length === 0) {
        Column() {
          EmptyStateView({
            symbol: $r('sys.symbol.play_square'),
            title: '暂无追番'
          })
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.favContentTopPad() })
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: this.listBox().listSpace }) {
          ListItemGroup({
            space: this.listBox().listSpace,
            footer: () => {
              this.bangumiListFooter();
            }
          }) {
            ForEach(this.bangumis, (item: VideoCardItem) => {
              ListItem() {
                this.followCardRow(item, false)
              }
            }, (item: VideoCardItem) => 'bgm_' + item.id)
          }
        }
        .id('fav_bangumi_list')
        .lanes(resolveListColumns(this.winWidthVp), this.listBox().laneGutter)
        .cachedCount(6)
        .contentStartOffset(this.favContentTopPad())
        .contentEndOffset(this.resolvedBottomOffset(20))
        .width('100%')
        .height('100%')
        .padding({ left: this.listBox().outerPadH, right: this.listBox().outerPadH })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onScrollVisibleContentChange((_start: VisibleListContentInfo, end: VisibleListContentInfo) => {
          const curLen: number = this.bangumis.length;
          if (curLen <= 0) {
            return;
          }
          if (end.itemGroupArea === ListItemGroupArea.IN_FOOTER_AREA ||
            (end.itemIndexInGroup !== undefined && curLen >= 6 && end.itemIndexInGroup >= curLen - 4)) {
            void this.loadMoreFollows(true);
          }
        })
        .onReachEnd(() => {
          void this.loadMoreFollows(true);
        })
      }
    }
    .id('fav_pane_bangumi')
    .width('100%')
    .height('100%')
    .backgroundColor(this.paneSurfaceBg(false))
  }

  @Builder
  cinemaTabPane() {
    Column() {
      if (this.cinemas.length === 0) {
        Column() {
          EmptyStateView({
            symbol: $r('sys.symbol.play_square'),
            title: '暂无追剧'
          })
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.favContentTopPad() })
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: this.listBox().listSpace }) {
          ListItemGroup({
            space: this.listBox().listSpace,
            footer: () => {
              this.cinemaListFooter();
            }
          }) {
            ForEach(this.cinemas, (item: VideoCardItem) => {
              ListItem() {
                this.followCardRow(item, true)
              }
            }, (item: VideoCardItem) => 'cin_' + item.id)
          }
        }
        .id('fav_cinema_list')
        .lanes(resolveListColumns(this.winWidthVp), this.listBox().laneGutter)
        .cachedCount(6)
        .contentStartOffset(this.favContentTopPad())
        .contentEndOffset(this.resolvedBottomOffset(20))
        .width('100%')
        .height('100%')
        .padding({ left: this.listBox().outerPadH, right: this.listBox().outerPadH })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onScrollVisibleContentChange((_start: VisibleListContentInfo, end: VisibleListContentInfo) => {
          const curLen: number = this.cinemas.length;
          if (curLen <= 0) {
            return;
          }
          if (end.itemGroupArea === ListItemGroupArea.IN_FOOTER_AREA ||
            (end.itemIndexInGroup !== undefined && curLen >= 6 && end.itemIndexInGroup >= curLen - 4)) {
            void this.loadMoreFollows(false);
          }
        })
        .onReachEnd(() => {
          void this.loadMoreFollows(false);
        })
      }
    }
    .id('fav_pane_cinema')
    .width('100%')
    .height('100%')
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
          } else {
            Swiper(this.tabSwiperCtrl) {
              this.folderTabPane()
              this.collectedTabPane()
              this.bangumiTabPane()
              this.cinemaTabPane()
            }
            .id('fav_tab_swiper')
            .index(this.tabSwiperInitIdx)
            .loop(false)
            .indicator(false)
            .cachedCount(2)
            .effectMode(EdgeEffect.Spring)
            .duration(Motion.swiperDuration(330, this.animationSpeed))
            .curve(Motion.swiperSpringFor(this.animationSpeed, this.motionMode))
            .onAreaChange((_oldVal: Area, newVal: Area) => {
              const w: number = Number(newVal.width);
              if (Number.isFinite(w) && w > 100 && Math.abs(w - this.swiperWidthVp) > 0.5) {
                this.swiperWidthVp = w;
              }
            })
            .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer) => {
              if (current.isBuiltIn() && current.getType() === GestureControl.GestureType.PAN_GESTURE) {
                const startX: number | null = (event.fingerList !== undefined && event.fingerList.length > 0 && event.fingerList[0] !== undefined)
                  ? event.fingerList[0].globalX
                  : null;
                const panEvt: PanGestureEvent = event as PanGestureEvent;
                if (shouldRejectFavSwipePan(startX, this.winWidthVp, panEvt.offsetX, panEvt.offsetY, this.createSheetOpen)) {
                  return GestureJudgeResult.REJECT;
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
              const containerW: number = this.swiperWidthVp > 100
                ? this.swiperWidthVp
                : (this.winWidthVp > 100 ? this.winWidthVp : 390);
              const clampedProg: number = computeFavDragProgress(index, extraInfo.currentOffset, containerW, FAV_TABS.length);
              if (Math.abs(clampedProg - this.lastDragProg) > FAV_SWIPE_DRAG_EPSILON) {
                this.lastDragProg = clampedProg;
                this.dragProgress = clampedProg;
              }
            })
            .onAnimationStart((_fromIdx: number, targetIdx: number) => {
              Motion.beginTransitionPriority('fav_swiper', Motion.swiperPriorityHoldMs(this.animationSpeed));
              this.clearDragGuardTimer();
              this.swiperDragging = false;
              if (this.gestureSwipeActive) {
                this.lastSwipeEndAt = Date.now();
              }
              if (!shouldAcceptFavSwiperTarget(this.programmaticTargetIdx, targetIdx)) {
                this.resetDragProgress();
                return;
              }
              this.commitTabIndex(targetIdx, this.gestureSwipeActive);
              this.resetDragProgress();
            })
            .onAnimationEnd((idx: number) => {
              this.clearDragGuardTimer();
              this.swiperDragging = false;
              if (this.gestureSwipeActive) {
                this.lastSwipeEndAt = Date.now();
                this.gestureSwipeActive = false;
              }
              Motion.endTransitionPriority('fav_swiper');
              this.resetDragProgress();
              if (this.programmaticTargetIdx >= 0) {
                if (idx !== this.programmaticTargetIdx) {
                  return;
                }
                this.programmaticTargetIdx = -1;
                this.clearProgrammaticTimer();
              }
              this.commitTabIndex(idx, false);
            })
            .onChange((idx: number) => {
              if (!shouldAcceptFavSwiperTarget(this.programmaticTargetIdx, idx)) {
                return;
              }
              if (idx === this.programmaticTargetIdx) {
                this.programmaticTargetIdx = -1;
                this.clearProgrammaticTimer();
              }
              this.commitTabIndex(idx, this.gestureSwipeActive);
            })
            .onTouch((ev: TouchEvent) => {
              if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
                this.scheduleDragResetGuard();
              }
            })
            .width('100%')
            .height('100%')
            .backgroundColor(Tokens.bg)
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
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
    .onHidden(() => {
      this.resetTransientSwipeState();
    })
  }
}
