import { resolveListColumns, resolvePagePad } from '../../common/Adaptive';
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
import { HeroTransition } from '../../common/HeroTransition';
import { GLASS_STRENGTH_DEFAULT, GLASS_TOP_BAR_ON_DEFAULT, Mat, resolveRegionGlassActive } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { FavDetailRouteParam, FavFolderItem, UpSpaceRouteParam, VideoCardItem } from '../../common/Types';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import {
  BiliUserApi,
  FavFolderActionResult,
  FavFolderPageResult,
  FavSeasonDetailPageResult,
  SeasonSubscribeResult
} from '../../core/api/BiliUserApi';
import {
  applyFavFolderPrivacyBit,
  buildDeleteFavFolderConfirmMessage,
  canDeleteFavFolder,
  isDefaultFavFolder,
  isPrivateFavFolderAttr
} from '../../core/api/FavFolderHelper';
import {
  COLLECTED_FOLDER_TYPE,
  COLLECTED_UGC_SEASON_TYPE,
  CollectedFavChangeEvent,
  computeSeasonVideosHasMore,
  decodeCollectedFavChange,
  filterAndOrderSeasonVideos
} from '../../core/api/SeasonSubscribeHelper';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { WatchProgressSync } from '../../core/storage/WatchProgressSync';
import { VideoCardView } from '../home/VideoCardView';
import {
  VideoListBoxLayout,
  resolvePlayerPanelUsesSurfaceBg,
  resolveVideoListBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';
import {
  FAV_ITEM_SWIPE_ACTION_WIDTH_CARD_VP,
  FAV_ITEM_SWIPE_ACTION_WIDTH_FLAT_VP,
  FAV_ITEM_SWIPE_AREA_DISTANCE_VP,
  buildBatchRemoveFavItemsConfirmMessage,
  buildRemoveFavItemConfirmMessage,
  canSwipeDeleteFavItem,
  computeTotalCountAfterFavRemoval,
  pruneSelectedAids,
  removeFavVideoByAid,
  removeFavVideosByAids
} from './FavDetailDeleteHelper';
import { pushVideoFromCard } from './MineNavHelper';

const FAV_ORDER_TABS: SegmentOption[] = [
  { id: 'mtime', label: '最近收藏' },
  { id: 'view', label: '最多播放' },
  { id: 'pubtime', label: '最新发布' }
];

const SEASON_ORDER_TABS: SegmentOption[] = [
  { id: 'default', label: '默认排序' },
  { id: 'reverse', label: '倒序' }
];

/** 单个收藏夹详情页（夹内搜索 / 排序 / 编辑名称隐私 / 批量移动复制与移除 / 连播，对齐 PiliNara） */
@Component
export struct FavDetailPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('fav_detail');
  @Prop param: FavDetailRouteParam = { mediaId: 0, title: '', cover: '', mediaCount: 0 };
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP) titleBtnRightReserveVp: number = 0;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_TOP_BAR_ON) glassTopBarOn: boolean = GLASS_TOP_BAR_ON_DEFAULT;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('audioActive') audioActive: boolean = false;
  @StorageLink('audioPlayerSheetOpen') audioPlayerSheetOpen: boolean = false;
  @StorageLink('audioMiniRightMode') audioMiniRightMode: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private listBox(): VideoListBoxLayout {
    return resolveVideoListBoxLayout(
      this.playerInfoBoxStyle,
      resolveListColumns(this.winWidthVp, 720),
      resolvePagePad(this.winWidthVp)
    );
  }

  private pageRootBg(): string {
    return resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark) ? Tokens.surface : Tokens.bg;
  }

  @State private folderTitle: string = '';
  @State private folderIntro: string = '';
  @State private folderAttr: number = -1;
  @State private items: VideoCardItem[] = [];
  @State private keyword: string = '';
  @State private sortOrder: string = 'mtime';
  @State private loading: boolean = true;
  @State private loadingMore: boolean = false;
  @State private loadingAll: boolean = false;
  @State private hasMore: boolean = false;
  @State private totalCount: number = 0;
  @State private batchMode: boolean = false;
  @State private selectedAids: number[] = [];
  @State private removingAids: number[] = [];
  @State private batchRemoving: boolean = false;
  @State private editSheetOpen: boolean = false;
  @State private editTitleDraft: string = '';
  @State private editIntroDraft: string = '';
  @State private editPrivate: boolean = false;
  @State private deletingFolder: boolean = false;
  @State private moveSheetOpen: boolean = false;
  @State private targetFolders: FavFolderItem[] = [];
  @State private subActive: boolean = true;
  @State private subPending: boolean = false;
  @State private seasonOrder: string = 'default';
  @State private upperName: string = '';
  @State private upperMid: number = 0;
  @State private hdrEntered: boolean = true;
  @StorageLink(StorageKeys.SEASON_FAV_TICK) @Watch('onSeasonFavTick') seasonFavTick: number = 0;
  private allSeasonItems: VideoCardItem[] = [];
  private pageNum: number = 1;
  private pageAlive: boolean = true;
  private loadSeq: number = 0;
  private sweepTimer: number = -1;
  private popTimer: number = -1;
  private readonly listScroller: ListScroller = new ListScroller();

  private isReadOnlyCollection(): boolean {
    return this.param.readOnly === true;
  }

  private isSubscribedSeason(): boolean {
    return this.param.readOnly === true && this.param.collectionType === COLLECTED_UGC_SEASON_TYPE;
  }

  private effectiveCollectionType(): number {
    return this.param.collectionType === COLLECTED_UGC_SEASON_TYPE ? COLLECTED_UGC_SEASON_TYPE : COLLECTED_FOLDER_TYPE;
  }

  private isDefaultCurrentFolder(): boolean {
    return isDefaultFavFolder(
      this.folderAttr >= 0 ? this.folderAttr : undefined,
      this.folderTitle
    );
  }

  private canDeleteCurrentFolder(): boolean {
    return canDeleteFavFolder(
      this.param.mediaId,
      this.folderAttr >= 0 ? this.folderAttr : undefined,
      this.folderTitle,
      this.isReadOnlyCollection()
    );
  }

  private confirmDeleteCurrentFolder(): void {
    if (this.deletingFolder) {
      return;
    }
    if (!this.canDeleteCurrentFolder()) {
      Toast.info('默认收藏夹不支持删除');
      return;
    }
    Haptics.warn();
    AppCtx.confirm(
      '删除收藏夹',
      buildDeleteFavFolderConfirmMessage(this.folderTitle, Math.max(this.totalCount, this.items.length)),
      '删除',
      () => {
        if (!this.pageAlive || this.deletingFolder) {
          return;
        }
        this.deletingFolder = true;
        void BiliUserApi.deleteFavFolderDetailed(this.param.mediaId).then((res: FavFolderActionResult) => {
          this.deletingFolder = false;
          if (!this.pageAlive) {
            return;
          }
          if (res.ok) {
            this.editSheetOpen = false;
            Haptics.success();
            Toast.ok('已删除收藏夹');
            if (this.popTimer >= 0) {
              clearTimeout(this.popTimer);
            }
            this.popTimer = setTimeout(() => {
              this.popTimer = -1;
              if (this.pageAlive) {
                this.stack.pop();
              }
            }, 120);
          } else {
            Toast.err(res.message !== '' ? res.message : '删除收藏夹失败，请稍后重试');
          }
        });
      },
      true
    );
  }

  private onSeasonFavTick(): void {
    if (!this.isReadOnlyCollection()) {
      return;
    }
    const raw: string = AppStorage.get<string>(StorageKeys.SEASON_FAV_LAST_CHANGE) ?? '';
    const ev: CollectedFavChangeEvent | null = decodeCollectedFavChange(raw);
    if (ev === null || ev.id !== this.param.mediaId || ev.itemType !== this.effectiveCollectionType()) {
      return;
    }
    this.subActive = ev.subscribed;
  }

  private rebuildSeasonItemsView(): void {
    this.items = filterAndOrderSeasonVideos(this.allSeasonItems, this.keyword, this.seasonOrder === 'reverse');
  }

  private toggleSubscribedCollection(): void {
    if (!this.isReadOnlyCollection() || this.subPending) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const nextSub: boolean = !this.subActive;
    this.subPending = true;
    const req: Promise<SeasonSubscribeResult> = this.isSubscribedSeason()
      ? BiliUserApi.subscribeSeasonDetailed(
        this.param.mediaId,
        nextSub,
        this.allSeasonItems.length > 0 ? this.allSeasonItems[0].bvid : '',
        this.upperMid
      )
      : BiliUserApi.setCollectedFolderSubscribedDetailed(this.param.mediaId, nextSub, this.upperMid);
    void req.then((res: SeasonSubscribeResult) => {
      this.subPending = false;
      if (!this.pageAlive) {
        return;
      }
      if (res.ok) {
        this.subActive = res.subscribed;
        const noun: string = this.isSubscribedSeason() ? '合集' : '收藏夹';
        if (res.subscribed) {
          Haptics.success();
          Toast.ok('已订阅该' + noun);
        } else {
          Haptics.soft();
          Toast.info('已取消订阅' + noun);
        }
      } else {
        Toast.err(res.message !== '' ? res.message : '操作失败，请稍后重试');
      }
    });
  }

  aboutToAppear(): void {
    this.pageAlive = true;
    this.folderTitle = this.param.title !== '' ? this.param.title : (this.isSubscribedSeason() ? '视频合集' : '收藏夹');
    this.folderIntro = this.param.intro ?? '';
    this.folderAttr = (this.param.attr !== undefined && Number.isFinite(this.param.attr) && this.param.attr >= 0)
      ? Math.floor(this.param.attr)
      : -1;
    this.editTitleDraft = this.folderTitle;
    this.editIntroDraft = this.folderIntro;
    this.editPrivate = this.folderAttr >= 0 ? isPrivateFavFolderAttr(this.folderAttr) : false;
    this.totalCount = this.param.mediaCount;
    this.upperMid = this.param.upperMid ?? 0;
    this.upperName = this.param.upperName ?? '';
    this.subActive = true;
    this.allSeasonItems = [];
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.sweepTimer = setTimeout(() => {
        this.sweepTimer = -1;
        this.hdrEntered = true;
      }, 24);
    } else {
      this.hdrEntered = true;
    }
    void this.load(true);
  }

  aboutToDisappear(): void {
    this.pageAlive = false;
    this.pageTrans.unbind();
    this.loadingAll = false;
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
    if (this.popTimer >= 0) {
      clearTimeout(this.popTimer);
      this.popTimer = -1;
    }
  }

  private async load(reset: boolean): Promise<void> {
    if (!reset && (this.loading || this.loadingMore || !this.hasMore)) {
      return;
    }
    if (reset) {
      this.pageNum = 1;
      this.loading = true;
      this.loadingMore = false;
      this.loadingAll = false;
      this.hasMore = true;
    } else {
      this.loadingMore = true;
    }
    const seq: number = ++this.loadSeq;
    if (this.isSubscribedSeason()) {
      const sRes: FavSeasonDetailPageResult = await BiliUserApi.fetchFavSeasonVideosPage(
        this.param.mediaId,
        this.pageNum,
        20
      );
      if (reset) {
        await Motion.awaitTransitionSettle(500);
      }
      if (!this.pageAlive || seq !== this.loadSeq) {
        return;
      }
      if (sRes.title !== '' && (this.folderTitle === '' || this.folderTitle === '视频合集')) {
        this.folderTitle = sRes.title;
      }
      if (sRes.upperMid > 0 && this.upperMid <= 0) {
        this.upperMid = sRes.upperMid;
      }
      if (sRes.upperName !== '' && this.upperName === '') {
        this.upperName = sRes.upperName;
      }
      if (sRes.totalCount > 0) {
        this.totalCount = sRes.totalCount;
      }
      let added: number = 0;
      if (reset) {
        this.allSeasonItems = sRes.items;
        added = sRes.items.length;
      } else {
        const seen: Set<string> = new Set<string>();
        const next: VideoCardItem[] = [];
        for (let i = 0; i < this.allSeasonItems.length; i++) {
          const key: string = this.allSeasonItems[i].bvid !== '' ? this.allSeasonItems[i].bvid : String(this.allSeasonItems[i].aid);
          seen.add(key);
          next.push(this.allSeasonItems[i]);
        }
        for (let i = 0; i < sRes.items.length; i++) {
          const key: string = sRes.items[i].bvid !== '' ? sRes.items[i].bvid : String(sRes.items[i].aid);
          if (!seen.has(key)) {
            seen.add(key);
            next.push(sRes.items[i]);
            added += 1;
          }
        }
        this.allSeasonItems = next;
      }
      this.rebuildSeasonItemsView();
      this.hasMore = computeSeasonVideosHasMore(
        this.allSeasonItems.length,
        sRes.rawCount,
        added,
        20,
        this.totalCount,
        sRes.hasMore
      );
      if (added > 0) {
        this.pageNum += 1;
      }
      this.loading = false;
      this.loadingMore = false;
      if (sRes.items.length > 0) {
        void WatchProgressSync.ensureCloudSyncedForCards(sRes.items);
      }
      return;
    }
    const res: FavFolderPageResult = await BiliUserApi.fetchFavFolderVideosPage(
      this.param.mediaId,
      this.pageNum,
      this.keyword,
      this.sortOrder,
      40
    );
    if (reset) {
      await Motion.awaitTransitionSettle(500);
    }
    if (!this.pageAlive || seq !== this.loadSeq) {
      // 换排序 / 搜索关键词触发的重置已取代本次请求，丢弃过期分页
      return;
    }
    if (res.totalCount > 0) {
      this.totalCount = res.totalCount;
    }
    if (res.folderTitle !== undefined && res.folderTitle !== '') {
      this.folderTitle = res.folderTitle;
    }
    if (res.folderIntro !== undefined) {
      this.folderIntro = res.folderIntro;
    }
    if (res.folderAttr !== undefined && res.folderAttr >= 0) {
      this.folderAttr = res.folderAttr;
    }
    if (reset) {
      this.items = res.items;
    } else {
      const seen: Set<string> = new Set<string>();
      const next: VideoCardItem[] = [];
      for (let i = 0; i < this.items.length; i++) {
        const key: string = this.items[i].bvid !== '' ? this.items[i].bvid : String(this.items[i].aid);
        seen.add(key);
        next.push(this.items[i]);
      }
      for (let i = 0; i < res.items.length; i++) {
        const key: string = res.items[i].bvid !== '' ? res.items[i].bvid : String(res.items[i].aid);
        if (!seen.has(key)) {
          seen.add(key);
          next.push(res.items[i]);
        }
      }
      this.items = next;
    }
    this.hasMore = res.hasMore && res.items.length > 0;
    if (res.items.length > 0) {
      this.pageNum += 1;
    }
    this.loading = false;
    this.loadingMore = false;
  }

  private async loadAllRemaining(): Promise<void> {
    if (this.loadingAll || !this.hasMore) {
      return;
    }
    Haptics.tap();
    this.loadingAll = true;
    let guard: number = 0;
    while (this.pageAlive && this.loadingAll && this.hasMore && guard < 60) {
      guard += 1;
      await this.load(false);
    }
    this.loadingAll = false;
    if (this.pageAlive && !this.hasMore) {
      Haptics.success();
      Toast.ok('已加载全部 ' + this.items.length + ' 个收藏视频');
    }
  }

  private closeAllSwipeActionsSafely(): void {
    try {
      this.listScroller.closeAllSwipeActions();
    } catch (_e) {
    }
  }

  private isRemovingAid(aid: number): boolean {
    return this.removingAids.indexOf(aid) >= 0;
  }

  private addRemovingAid(aid: number): void {
    if (this.removingAids.indexOf(aid) < 0) {
      this.removingAids = this.removingAids.concat([aid]);
    }
  }

  private clearRemovingAid(aid: number): void {
    if (this.removingAids.indexOf(aid) >= 0) {
      this.removingAids = this.removingAids.filter((id: number) => id !== aid);
    }
  }

  private confirmRemoveOne(item: VideoCardItem): void {
    if (this.isReadOnlyCollection() || item.aid <= 0 || this.isRemovingAid(item.aid)) {
      return;
    }
    this.closeAllSwipeActionsSafely();
    Haptics.warn();
    AppCtx.confirm(
      '移出收藏夹',
      buildRemoveFavItemConfirmMessage(item.title, this.folderTitle),
      '移出',
      () => {
        this.removeOne(item);
      },
      true
    );
  }

  private removeOne(item: VideoCardItem): void {
    if (!this.pageAlive || this.isReadOnlyCollection() || item.aid <= 0 || this.isRemovingAid(item.aid)) {
      return;
    }
    this.addRemovingAid(item.aid);
    void BiliUserApi.removeFavResource(this.param.mediaId, item.aid).then((ok: boolean) => {
      this.clearRemovingAid(item.aid);
      if (!this.pageAlive) {
        return;
      }
      if (ok) {
        Haptics.soft();
        const nextItems: VideoCardItem[] = removeFavVideoByAid(this.items, item.aid);
        const removedCount: number = Math.max(0, this.items.length - nextItems.length);
        const applyRemoval: () => void = () => {
          this.items = nextItems;
          this.selectedAids = pruneSelectedAids(this.selectedAids, [item.aid]);
          this.totalCount = computeTotalCountAfterFavRemoval(
            this.totalCount,
            nextItems.length,
            removedCount > 0 ? removedCount : 1
          );
        };
        try {
          this.getUIContext().animateTo(Motion.fadeOpts(200, this.animationSpeed), applyRemoval);
        } catch (_e) {
          applyRemoval();
        }
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
        Toast.ok('已移出该收藏夹');
      } else {
        Toast.err('移除失败，请稍后重试');
      }
    }).catch(() => {
      this.clearRemovingAid(item.aid);
      if (this.pageAlive) {
        Toast.err('移除失败，请稍后重试');
      }
    });
  }

  private toggleSelectAid(aid: number): void {
    Haptics.tick();
    const next: number[] = this.selectedAids.slice();
    const idx: number = next.indexOf(aid);
    if (idx >= 0) {
      next.splice(idx, 1);
    } else {
      next.push(aid);
    }
    this.selectedAids = next;
  }

  private confirmBatchRemoveSelected(): void {
    if (this.batchRemoving) {
      return;
    }
    if (this.selectedAids.length === 0) {
      Toast.info('请先勾选要移除的视频');
      return;
    }
    const ids: number[] = this.selectedAids.slice();
    Haptics.warn();
    AppCtx.confirm(
      '批量移出收藏夹',
      buildBatchRemoveFavItemsConfirmMessage(ids.length, this.folderTitle),
      '移出',
      () => {
        this.batchRemoveSelected(ids);
      },
      true
    );
  }

  private batchRemoveSelected(ids: number[]): void {
    if (!this.pageAlive || this.batchRemoving || ids.length === 0) {
      return;
    }
    this.batchRemoving = true;
    void BiliUserApi.batchDeleteFavResources(this.param.mediaId, ids).then((ok: boolean) => {
      this.batchRemoving = false;
      if (!this.pageAlive) {
        return;
      }
      if (ok) {
        const nextItems: VideoCardItem[] = removeFavVideosByAids(this.items, ids);
        const removedCount: number = Math.max(0, this.items.length - nextItems.length);
        const applyRemoval: () => void = () => {
          this.items = nextItems;
          this.totalCount = computeTotalCountAfterFavRemoval(
            this.totalCount,
            nextItems.length,
            removedCount > 0 ? removedCount : ids.length
          );
          this.selectedAids = [];
          this.batchMode = false;
        };
        try {
          this.getUIContext().animateTo(Motion.fadeOpts(200, this.animationSpeed), applyRemoval);
        } catch (_e) {
          applyRemoval();
        }
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
        Toast.ok('已批量移出 ' + ids.length + ' 个视频');
      } else {
        Toast.err('批量移出失败，请稍后重试');
      }
    }).catch(() => {
      this.batchRemoving = false;
      if (this.pageAlive) {
        Toast.err('批量移出失败，请稍后重试');
      }
    });
  }

  @Builder
  favItemSwipeEnd(item: VideoCardItem) {
    Row() {
      Column({ space: 4 }) {
        if (this.isRemovingAid(item.aid)) {
          LoadingProgress()
            .width(18)
            .height(18)
            .color('#FFFFFF')
        } else {
          SymbolGlyph($r('sys.symbol.trash'))
            .fontSize(18)
            .maxFontScale(1.15)
            .fontColor(['#FFFFFF'])
        }
        Text(this.isRemovingAid(item.aid) ? '移出中' : '删除')
          .fontSize(Tokens.fsCaption)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
      }
      .id('fav_detail_swipe_del_' + String(item.aid))
      .width(this.listBox().flatContinuous ? FAV_ITEM_SWIPE_ACTION_WIDTH_FLAT_VP : FAV_ITEM_SWIPE_ACTION_WIDTH_CARD_VP)
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .borderRadius(this.listBox().flatContinuous ? 0 : Tokens.rCard)
      .backgroundColor(Tokens.err)
      .opacity(this.isRemovingAid(item.aid) ? 0.72 : 1)
      .enabled(!this.isRemovingAid(item.aid))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .accessibilityText('从收藏夹移出此视频')
      .onClick(() => {
        this.confirmRemoveOne(item);
      })
    }
    .height('100%')
    .padding({ left: this.listBox().flatContinuous ? 0 : 8 })
    .alignItems(VerticalAlign.Center)
  }

  private openMoveSheet(): void {
    if (this.selectedAids.length === 0) {
      Toast.info('请先勾选要移动的视频');
      return;
    }
    Haptics.tap();
    this.moveSheetOpen = true;
    const mid: number = BiliHttp.cookieMid();
    if (mid > 0) {
      void BiliUserApi.fetchFavFoldersWithFirstCovers(mid).then((list: FavFolderItem[]) => {
        this.targetFolders = list.filter((f: FavFolderItem) => f.id !== this.param.mediaId);
      });
    }
  }

  @Builder
  editFavSheet() {
    Column({ space: 12 }) {
      Text('编辑收藏夹信息')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')
      TextInput({ text: this.editTitleDraft, placeholder: '收藏夹名称' })
        .width('100%')
        .height(40)
        .fontSize(Tokens.fsBody)
        .fontColor(Tokens.fg)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .onChange((v: string) => { this.editTitleDraft = v; })
      TextInput({ text: this.editIntroDraft, placeholder: '简介（可选）' })
        .width('100%')
        .height(40)
        .fontSize(Tokens.fsFoot)
        .fontColor(Tokens.fg)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .onChange((v: string) => { this.editIntroDraft = v; })
      Row() {
        Text('设为私密收藏夹').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.editPrivate })
          .selectedColor(Tokens.accent)
          .onChange((v: boolean) => { this.editPrivate = v; })
      }.width('100%')
      Text('保存修改')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accentInk)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 11, bottom: 11 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accent)
        .opacity(this.deletingFolder ? 0.55 : 1)
        .enabled(!this.deletingFolder)
        .onClick(() => {
          const t: string = this.editTitleDraft.trim();
          if (t === '') {
            Toast.info('名称不能为空');
            return;
          }
          const nextIntro: string = this.editIntroDraft.trim();
          const nextPrivate: boolean = this.editPrivate;
          void BiliUserApi.editFavFolder(this.param.mediaId, t, nextIntro, nextPrivate).then((ok: boolean) => {
            if (!this.pageAlive) {
              return;
            }
            if (ok) {
              this.folderTitle = t;
              this.folderIntro = nextIntro;
              this.folderAttr = applyFavFolderPrivacyBit(
                this.folderAttr >= 0 ? this.folderAttr : undefined,
                nextPrivate
              );
              this.editSheetOpen = false;
              AppStorage.setOrCreate(StorageKeys.MINE_ASSETS_TICK, Date.now());
              Haptics.success();
              Toast.ok('收藏夹信息已更新');
            } else {
              Toast.err('保存失败（默认收藏夹不可重命名）');
            }
          });
        })

      if (!this.isReadOnlyCollection()) {
        if (this.canDeleteCurrentFolder()) {
          Row({ space: 6 }) {
            if (this.deletingFolder) {
              LoadingProgress()
                .width(15)
                .height(15)
                .color(Tokens.err)
            } else {
              SymbolGlyph($r('sys.symbol.trash'))
                .fontSize(15)
                .maxFontScale(1.15)
                .fontColor([Tokens.err])
            }
            Text(this.deletingFolder ? '删除中...' : '删除收藏夹')
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.err)
          }
          .id('fav_detail_delete_folder_btn')
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .padding({ top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.themeDark ? '#26FF5C6C' : '#14E53945')
          .border({ width: 0.8, color: this.themeDark ? '#59FF5C6C' : '#3DE53945' })
          .opacity(this.deletingFolder ? 0.65 : 1)
          .enabled(!this.deletingFolder)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            this.confirmDeleteCurrentFolder();
          })
        } else if (this.isDefaultCurrentFolder()) {
          Text('默认收藏夹不支持重命名与删除')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .textAlign(TextAlign.Center)
            .width('100%')
            .padding({ top: 2 })
        }
      }
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 })
  }

  @Builder
  batchMoveSheet() {
    Column({ space: 10 }) {
      Text('批量移动 ' + this.selectedAids.length + ' 个视频至')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')
      if (this.targetFolders.length === 0) {
        Text('暂无其他目标收藏夹').fontSize(Tokens.fsFoot).fontColor(Tokens.dim2).padding({ top: 14, bottom: 14 })
      } else {
        ForEach(this.targetFolders, (f: FavFolderItem) => {
          Row({ space: 8 }) {
            Text(f.title).fontSize(Tokens.fsBody).fontColor(Tokens.fg).layoutWeight(1)
            Text('移动')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.accentInk)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .onClick(() => {
                const ids: number[] = this.selectedAids.slice();
                void BiliUserApi.batchMoveFavResources(this.param.mediaId, f.id, ids, false).then((ok: boolean) => {
                  this.moveSheetOpen = false;
                  if (ok) {
                    this.items = this.items.filter((v: VideoCardItem) => ids.indexOf(v.aid) < 0);
                    this.selectedAids = [];
                    this.batchMode = false;
                    AppStorage.setOrCreate('mineAssetsTick', Date.now());
                    Haptics.success();
                    Toast.ok('已移动至「' + f.title + '」');
                  } else {
                    Toast.err('移动失败');
                  }
                });
              })
            Text('复制')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.accent)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .onClick(() => {
                const ids: number[] = this.selectedAids.slice();
                void BiliUserApi.batchMoveFavResources(this.param.mediaId, f.id, ids, true).then((ok: boolean) => {
                  this.moveSheetOpen = false;
                  if (ok) {
                    this.selectedAids = [];
                    this.batchMode = false;
                    AppStorage.setOrCreate('mineAssetsTick', Date.now());
                    Haptics.success();
                    Toast.ok('已复制到「' + f.title + '」');
                  } else {
                    Toast.err('复制失败');
                  }
                });
              })
          }
          .width('100%')
          .padding(10)
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
        }, (f: FavFolderItem) => String(f.id))
      }
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 })
  }

  @Builder
  favDetailFooter() {
    Row({ space: 10 }) {
      if (this.loadingMore || this.loadingAll) {
        LoadingProgress().width(18).height(18).color(Tokens.accent)
        Text('正在加载更多收藏视频（已载 ' + this.items.length + ' 个）...')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
      } else if (this.hasMore) {
        Text('加载更多')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim)
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            void this.load(false);
          })
        Text('一键加载全部')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accent)
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .onClick(() => {
            void this.loadAllRemaining();
          })
      } else {
        Text('已展示全部 ' + this.items.length + ' 个视频')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .padding({ top: 10, bottom: (this.audioActive && !this.audioPlayerSheetOpen && !this.audioMiniRightMode) ? (this.bottomInset + 96) : (this.bottomInset + 20) })
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private favDetailTitleH(): number {
    return this.topInset + 156;
  }

  private favDetailContentTopPad(): number {
    return this.topInset + 150;
  }

  private favDetailTitlePillMaxW(): number {
    const rightReserve: number = this.isReadOnlyCollection()
      ? (this.items.length > 0 ? 138 : 92)
      : ((this.items.length > 0 && !this.batchMode) ? 124 : 76);
    const pad: number = resolvePagePad(this.winWidthVp);
    return Math.max(108, this.winWidthVp - pad * 2 - 40 - 10 - rightReserve);
  }

  private isTopBarGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn);
  }

  @Builder
  pageTopBar() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.topBarMaskStyle !== 'none') {
        TopGradientBlurBackdrop({
          maskHeightVp: this.favDetailTitleH(),
          topInset: this.topInset,
          doubleRow: true,
          immersive: false
        })
          .zIndex(0)
          .hitTestBehavior(HitTestMode.None)
      }

      Column({ space: 8 }) {
        // 第一行：悬浮返回圆钮 + 收藏夹标题胶囊 + 管理/完成 + 连播悬浮圆钮
        Row({ space: 8 }) {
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
              title: this.folderTitle,
              subtitle: this.keyword.trim() === ''
                ? (this.isSubscribedSeason()
                  ? ((this.upperName !== '' ? (this.upperName + ' · ') : '') + '共 ' + Math.max(this.totalCount, this.allSeasonItems.length) + ' 集')
                  : ('已载 ' + this.items.length + ' / ' + Math.max(this.totalCount, this.items.length) + ' 个视频'))
                : ('筛选结果 ' + this.items.length + ' 个'),
              maxWidthVp: this.favDetailTitlePillMaxW()
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode, this.animationSpeed) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode, this.animationSpeed) : null)

          Blank()
            .hitTestBehavior(HitTestMode.None)

          Row({ space: 6 }) {
            if (this.isReadOnlyCollection()) {
              Row({ space: 4 }) {
                SymbolGlyph(this.subActive ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus'))
                  .fontSize(12)
                  .maxFontScale(1.15)
                  .fontColor([this.subActive
                    ? Mat.floatingIcon(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)
                    : Tokens.accentInk])
                Text(this.subActive ? '已订阅' : (this.isSubscribedSeason() ? '订阅合集' : '订阅'))
                  .fontSize(Tokens.fsCaption)
                  .maxFontScale(1.15)
                  .maxLines(1)
                  .fontWeight(this.subActive ? FontWeight.Medium : FontWeight.Bold)
                  .fontColor(this.subActive
                    ? Mat.floatingFg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)
                    : Tokens.accentInk)
              }
              .id('fav_detail_season_sub_btn')
              .height(36)
              .padding({ left: 11, right: 12 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.subActive
                ? Mat.floatingBg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality)
                : (this.accentRev >= 0 ? Tokens.accent : Tokens.accent))
              .backgroundEffect(this.subActive
                ? Mat.floatingEffect(this.isTopBarGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength)
                : undefined)
              .border(this.subActive
                ? Mat.floatingBorder(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)
                : { width: 0, color: Color.Transparent })
              .shadow(this.subActive ? Mat.floatingShadow(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality) : undefined)
              .systemMaterial(this.subActive ? Mat.capsule(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength) : Mat.empty())
              .opacity(this.subPending ? 0.6 : 1)
              .enabled(!this.subPending)
              .alignItems(VerticalAlign.Center)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.toggleSubscribedCollection();
              })
            } else {
              Row() {
                FloatingTextPill({
                  label: this.batchMode ? '完成' : '管理',
                  accentText: true,
                  onTap: () => {
                    this.closeAllSwipeActionsSafely();
                    this.batchMode = !this.batchMode;
                    if (!this.batchMode) {
                      this.selectedAids = [];
                    }
                  }
                })
              }
              .id('fav_detail_manage_btn')
            }

            if (this.items.length > 0 && !this.batchMode) {
              GlassSymbolButton({
                symbol: $r('sys.symbol.play_fill'),
                label: this.isSubscribedSeason() ? '连播合集' : '连播收藏夹',
                btnSize: 40,
                iconSize: 17,
                accentTint: true,
                onTap: () => {
                  HeroTransition.clearPendingPlayerSource();
                  Haptics.confirm();
                  const plTitle: string = this.folderTitle !== ''
                    ? this.folderTitle
                    : (this.isSubscribedSeason() ? '订阅合集' : '我的收藏');
                  pushVideoFromCard(
                    this.stack,
                    this.items[0],
                    this.items,
                    0,
                    plTitle,
                    this.isSubscribedSeason() ? 'collection' : 'favorite'
                  );
                }
              })
            }
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode, this.animationSpeed) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode, this.animationSpeed) : null)
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .alignItems(VerticalAlign.Center)

        // 第二行：排序分段胶囊 + 自建夹编辑胶囊 / 订阅来源 UP 主页入口
        Row({ space: 8 }) {
          if (this.isSubscribedSeason()) {
            SlidingSegment({
              options: SEASON_ORDER_TABS,
              selected: this.seasonOrder,
              compact: true,
              floatingGlass: true,
              inMaterialScope: true,
              onSelect: (id: string) => {
                if (this.seasonOrder !== id) {
                  this.seasonOrder = id;
                  this.rebuildSeasonItemsView();
                }
              }
            })
          } else {
            SlidingSegment({
              options: FAV_ORDER_TABS,
              selected: this.sortOrder,
              compact: true,
              floatingGlass: true,
              inMaterialScope: true,
              onSelect: (id: string) => {
                if (this.sortOrder !== id) {
                  this.closeAllSwipeActionsSafely();
                  this.sortOrder = id;
                  void this.load(true);
                }
              }
            })
          }
          Blank()
            .hitTestBehavior(HitTestMode.None)
          if (this.isReadOnlyCollection()) {
            if (this.upperMid > 0) {
              Row({ space: 4 }) {
                Text(this.upperName !== '' ? this.upperName : 'UP 主页')
                  .fontSize(Tokens.fsCaption)
                  .maxFontScale(1.15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Mat.floatingFg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 112 })
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(11.5)
                  .maxFontScale(1.15)
                  .fontColor([Mat.floatingIcon(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
              }
              .height(32)
              .padding({ left: 11, right: 10 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Mat.floatingBg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
              .backgroundEffect(Mat.floatingEffect(this.isTopBarGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
              .border(Mat.floatingBorder(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
              .shadow(Mat.floatingShadow(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
              .systemMaterial(Mat.capsule(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
              .alignItems(VerticalAlign.Center)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tap();
                const upParam: UpSpaceRouteParam = {
                  mid: this.upperMid,
                  name: this.upperName,
                  face: ''
                };
                this.stack.pushPathByName('up_space', upParam);
              })
            }
          } else {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.square_and_pencil'))
                .fontSize(12.5)
                .maxFontScale(1.15)
                .fontColor([Mat.floatingIcon(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
              Text('编辑')
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor(Mat.floatingFg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
                .maxLines(1)
            }
            .height(32)
            .padding({ left: 11, right: 12 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.floatingBg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
            .backgroundEffect(Mat.floatingEffect(this.isTopBarGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
            .border(Mat.floatingBorder(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
            .shadow(Mat.floatingShadow(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
            .systemMaterial(Mat.capsule(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
            .id('fav_detail_edit_btn')
            .alignItems(VerticalAlign.Center)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tap();
              this.closeAllSwipeActionsSafely();
              this.editTitleDraft = this.folderTitle;
              this.editIntroDraft = this.folderIntro;
              if (this.folderAttr >= 0) {
                this.editPrivate = isPrivateFavFolderAttr(this.folderAttr);
              }
              this.editSheetOpen = true;
            })
          }
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .alignItems(VerticalAlign.Center)

        // 第三行：悬浮液态玻璃夹内搜索胶囊
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(15)
            .maxFontScale(1.15)
            .fontColor([Mat.floatingSubIcon(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
          TextInput({ text: this.keyword, placeholder: this.isSubscribedSeason() ? '合集内搜索...' : '夹内搜索...' })
            .layoutWeight(1)
            .height(36)
            .fontSize(Tokens.fsFoot)
            .placeholderFont({ size: Tokens.fsFoot })
            .maxFontScale(1.18)
            .padding({ left: 2, right: 2, top: 0, bottom: 0 })
            .fontColor(Mat.floatingFg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
            .placeholderColor(Mat.floatingSubFg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
            .backgroundColor(Color.Transparent)
            .onChange((v: string) => {
              this.keyword = v;
              if (this.isSubscribedSeason()) {
                this.rebuildSeasonItemsView();
              }
            })
            .onSubmit(() => {
              this.closeAllSwipeActionsSafely();
              if (this.isSubscribedSeason()) {
                this.rebuildSeasonItemsView();
              } else {
                void this.load(true);
              }
            })
          if (this.keyword !== '') {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
              .fontSize(15)
              .maxFontScale(1.15)
              .fontColor([Mat.floatingSubIcon(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
              .onClick(() => {
                Haptics.tap();
                this.closeAllSwipeActionsSafely();
                this.keyword = '';
                if (this.isSubscribedSeason()) {
                  this.rebuildSeasonItemsView();
                } else {
                  void this.load(true);
                }
              })
          }
        }
        .width('100%')
        .height(38)
        .padding({ left: 12, right: 12 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Mat.floatingBg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
        .backgroundEffect(Mat.floatingEffect(this.isTopBarGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
        .border(Mat.floatingBorder(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
        .shadow(Mat.floatingShadow(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
        .systemMaterial(Mat.capsule(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
        .alignItems(VerticalAlign.Center)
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

  build() {
    NavDestination() {
      Column() {
        if (this.loading && this.items.length === 0) {
          Column() {
            LoadingProgress().width(32).height(32).color(Tokens.accent)
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ top: this.favDetailContentTopPad() })
          .justifyContent(FlexAlign.Center)
        } else if (this.items.length === 0) {
          Column() {
            EmptyStateView({
              symbol: this.isSubscribedSeason() ? $r('sys.symbol.rectangle_stack') : $r('sys.symbol.folder'),
              title: this.isSubscribedSeason() ? '该合集暂无匹配视频' : '该收藏夹暂无匹配视频'
            })
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ top: this.favDetailContentTopPad() })
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: this.listBox().listSpace, scroller: this.listScroller }) {
            ListItemGroup({ space: this.listBox().listSpace, footer: () => { this.favDetailFooter(); } }) {
              ForEach(this.items, (item: VideoCardItem, idx: number) => {
                ListItem() {
                  Row({ space: 8 }) {
                    if (this.batchMode) {
                      Stack({ alignContent: Alignment.Center }) {
                        if (this.selectedAids.indexOf(item.aid) >= 0) {
                          SymbolGlyph($r('sys.symbol.checkmark'))
                            .fontSize(13)
                            .fontColor([Tokens.accentInk])
                        }
                      }
                      .width(24)
                      .height(24)
                      .borderRadius(12)
                      .backgroundColor(this.selectedAids.indexOf(item.aid) >= 0 ? Tokens.accent : Tokens.surface2)
                      .border({ width: 1, color: this.selectedAids.indexOf(item.aid) >= 0 ? Tokens.accent : Tokens.line })
                      .flexShrink(0)
                      .onClick(() => { this.toggleSelectAid(item.aid); })
                    }

                    Column() {
                      VideoCardView({
                        item: item,
                        columns: 1,
                        compactList: this.winWidthVp >= 720 && this.winWidthVp < 860,
                        narrowList: this.winWidthVp < 500 || (this.winWidthVp >= 860 && this.winWidthVp < 980),
                        flatContinuous: this.listBox().flatContinuous,
                        flatPadH: 0,
                        flatPadV: this.listBox().flatPadV,
                        flatHideDivider: true,
                        entered: true,
                        showWatchProgress: this.isSubscribedSeason(),
                        allowCoverPubTime: this.isSubscribedSeason(),
                        onOpen: (v: VideoCardItem) => {
                          if (this.batchMode) {
                            this.toggleSelectAid(v.aid);
                          } else {
                            this.closeAllSwipeActionsSafely();
                            const plTitle: string = this.folderTitle !== ''
                              ? this.folderTitle
                              : (this.isSubscribedSeason() ? '订阅合集' : '我的收藏');
                            pushVideoFromCard(
                              this.stack,
                              v,
                              this.items,
                              idx,
                              plTitle,
                              this.isSubscribedSeason() ? 'collection' : 'favorite'
                            );
                          }
                        }
                      })
                    }
                    .layoutWeight(1)
                  }
                  .width('100%')
                  .padding(this.listBox().flatContinuous
                    ? { left: this.listBox().flatPadH, right: this.listBox().flatPadH }
                    : 0)
                  .backgroundColor(this.listBox().flatContinuous
                    ? (!this.themeDark ? Tokens.surface : Color.Transparent)
                    : Color.Transparent)
                  .border(this.listBox().flatContinuous
                    ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
                    : { width: 0, color: Color.Transparent })
                  .alignItems(VerticalAlign.Center)
                }
                .id('fav_detail_item_' + String(item.aid))
                .swipeAction(
                  canSwipeDeleteFavItem(this.batchMode, this.isReadOnlyCollection(), item.aid)
                    ? {
                        end: {
                          builder: () => {
                            this.favItemSwipeEnd(item);
                          },
                          actionAreaDistance: FAV_ITEM_SWIPE_AREA_DISTANCE_VP
                        },
                        edgeEffect: SwipeEdgeEffect.Spring
                      }
                    : {
                        end: undefined,
                        edgeEffect: SwipeEdgeEffect.None
                      }
                )
              }, (item: VideoCardItem) => item.id + '_' + this.batchMode + '_' + (this.selectedAids.indexOf(item.aid) >= 0 ? '1' : '0'))
            }
          }
          .id('fav_detail_list')
          .lanes(resolveListColumns(this.winWidthVp, 720), this.listBox().laneGutter)
          .contentStartOffset(this.favDetailContentTopPad())
          .layoutWeight(1)
          .width('100%')
          .padding({ left: this.listBox().outerPadH, right: this.listBox().outerPadH })
          .scrollBar(BarState.Off)
          .onReachEnd(() => {
            if (this.hasMore && !this.loading && !this.loadingMore) {
              void this.load(false);
            }
          })
        }

        if (this.batchMode) {
          Row({ space: 10 }) {
            Text('已选 ' + this.selectedAids.length + ' 项')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
            Blank()
            Text('移动 / 复制')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .onClick(() => { this.openMoveSheet(); })
            Text(this.batchRemoving ? '移出中...' : '批量移出')
              .id('fav_detail_batch_remove_btn')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.err)
              .opacity(this.batchRemoving ? 0.65 : 1)
              .enabled(!this.batchRemoving)
              .onClick(() => { this.confirmBatchRemoveSelected(); })
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 10, bottom: this.bottomInset + 10 })
          .backgroundColor(Tokens.bg)
          .border({ width: { top: 0.5 }, color: Tokens.lineSoft })
        }

        Row().width(0).height(0)
          .bindSheet($$this.editSheetOpen, this.editFavSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.editSheetOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.moveSheetOpen, this.batchMoveSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.moveSheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.pageRootBg())
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: this.favDetailTitleH() },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(this.pageRootBg())
    .onHidden(() => {
      this.closeAllSwipeActionsSafely();
    })
  }
}
