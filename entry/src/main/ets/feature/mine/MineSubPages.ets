import { fileIo, picker } from '@kit.CoreFileKit';
import {
  resolveFolderColumns,
  resolveListColumns,
  resolvePagePad
} from '../../common/Adaptive';
import { AppCtx } from '../../common/AppCtx';
import { BiliLinkNavigator } from '../../common/BiliLinkNavigator';
import {
  EmptyStateView,
  FloatingBarSpec,
  FloatingTextPill,
  FloatingTitlePill,
  GlassSymbolButton,
  SubPageHeader,
  TOP_BAR_MASK_DEFAULT,
  TopBarMaskStyle,
  TopGradientBlurBackdrop
} from '../../common/Chrome';
import { CommentImageStrip, CommentPicStrip, pickAndUploadCommentPics } from '../../common/CommentPicHelper';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { GLASS_STRENGTH_DEFAULT, Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { EmotePickerBar, RichEmoteText } from '../../common/RichEmoteText';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { SubReplyRootBlock } from '../../common/SubReplyRootBlock';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  AiSummaryItem,
  ArticleDetailRouteParam,
  CommentItem,
  CommentJumpLink,
  CommentJumpTarget,
  DynamicDetailRouteParam,
  DynamicFeedItem,
  FavDetailRouteParam,
  FavFolderItem,
  FollowGroupItem,
  MessageFeedItem,
  OfflineCacheFolder,
  OfflineCacheItem,
  OfflineHubRouteParam,
  PlayerRouteParam,
  RelationUserItem,
  RelationsRouteParam,
  UpSpaceRouteParam,
  UploadedDynPic,
  VideoCardItem,
  VideoNoteItem,
  WhisperChatRouteParam,
  WhisperSessionItem
} from '../../common/Types';
import {
  BiliUserApi,
  FavFolderPageResult,
  HistoryPageResult,
  LiveRoomBrief,
  LiveRoomsStatusBatchResult,
  MessageFeedFetchResult,
  MessageUnreadBreakdown,
  RelationActionResult,
  RelationsPageResult,
  UnreadWhisperTarget,
  WhisperSessionsResult
} from '../../core/api/BiliUserApi';
import { BiliVideoApi, CommentThreadResult } from '../../core/api/BiliVideoApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { avToBv, bvToAv } from '../../core/net/Md5';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { OfflineCacheManager, OfflineQueueTaskSnapshot } from '../../core/storage/OfflineCacheManager';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { VideoCardView } from '../home/VideoCardView';

function pushVideoFromCard(stack: NavPathStack, item: VideoCardItem, playlist?: VideoCardItem[], index?: number): void {
  const isBangumiCard: boolean = item.isBangumi === true && ((item.seasonId ?? 0) > 0 || (item.epId ?? 0) > 0);
  if (isBangumiCard) {
    PlayPreloadCache.warmBangumi(item.seasonId ?? 0, item.epId ?? 0, false);
  } else if (!item.isLive && item.bvid !== '') {
    PlayPreloadCache.warmVideo(item.bvid, item.cid);
  }
  let resumeStartMs: number | undefined = undefined;
  if (!item.isLive && item.badgeText !== '已看完') {
    const localSec: number = item.bvid !== '' ? PrefsStore.loadProgressSec(item.bvid, item.cid) : 0;
    const bestSec: number = item.progressSec > 0 ? item.progressSec : localSec;
    if (bestSec > 0) {
      const nearEnd: boolean = item.duration > 0 && bestSec >= (item.duration - 5);
      if (!nearEnd) {
        resumeStartMs = Math.round(bestSec * 1000);
      }
    }
  }
  const p: PlayerRouteParam = {
    bvid: item.bvid,
    aid: item.aid,
    cid: item.cid,
    title: item.title,
    cover: item.cover,
    ownerName: item.ownerName,
    ownerMid: item.ownerMid,
    ownerFace: item.ownerFace,
    duration: item.duration,
    startMs: resumeStartMs,
    isLive: item.isLive,
    roomId: item.roomId,
    isBangumi: isBangumiCard ? true : undefined,
    seasonId: isBangumiCard && (item.seasonId ?? 0) > 0 ? item.seasonId : undefined,
    epId: isBangumiCard && (item.epId ?? 0) > 0 ? item.epId : undefined,
    playlist: isBangumiCard ? undefined : playlist,
    playlistIndex: isBangumiCard ? undefined : index,
    videoWidth: item.width,
    videoHeight: item.height,
    argueMsg: item.argueMsg,
    argueLink: item.argueLink
  };
  stack.pushPathByName('player', p);
}

const WL_FILTER_TABS: SegmentOption[] = [
  { id: 'all', label: '全部' },
  { id: 'unwatched', label: '未看完' },
  { id: 'watched', label: '已看完' }
];

/** 稍后再看列表页（支持筛选与全部连播，对齐 PiliPlus） */
@Component
export struct WatchLaterPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  @State private items: VideoCardItem[] = [];
  @State private filterMode: string = 'all';
  @State private keyword: string = '';
  @State private loading: boolean = true;
  @State private hdrEntered: boolean = true;
  private sweepTimer: number = -1;

  aboutToAppear(): void {
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.sweepTimer = setTimeout(() => {
        this.sweepTimer = -1;
        this.hdrEntered = true;
      }, 24);
    } else {
      this.hdrEntered = true;
    }
    void this.load();
  }

  aboutToDisappear(): void {
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
  }

  private async load(): Promise<void> {
    this.loading = true;
    if (BiliHttp.hasLoginCookie()) {
      this.items = await BiliUserApi.fetchWatchLater(1, 50);
    } else {
      this.items = [];
    }
    this.loading = false;
  }

  private visibleItems(): VideoCardItem[] {
    const q: string = this.keyword.trim().toLowerCase();
    const out: VideoCardItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it: VideoCardItem = this.items[i];
      if (this.filterMode !== 'all') {
        const watched: boolean = it.duration > 0 && it.progressSec >= it.duration * 0.9;
        if (this.filterMode === 'watched' && !watched) {
          continue;
        }
        if (this.filterMode === 'unwatched' && watched) {
          continue;
        }
      }
      if (q !== '' && it.title.toLowerCase().indexOf(q) < 0 && it.ownerName.toLowerCase().indexOf(q) < 0) {
        continue;
      }
      out.push(it);
    }
    return out;
  }

  private playAll(): void {
    const list: VideoCardItem[] = this.visibleItems();
    if (list.length === 0) {
      return;
    }
    HeroTransition.clearPendingPlayerSource();
    Haptics.confirm();
    pushVideoFromCard(this.stack, list[0], list, 0);
  }

  private removeOne(item: VideoCardItem): void {
    void BiliUserApi.removeWatchLater(item.aid).then((ok: boolean) => {
      if (ok) {
        Haptics.soft();
        this.items = this.items.filter((v: VideoCardItem) => v.aid !== item.aid);
        Toast.ok('已移出稍后再看');
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
      } else {
        Toast.err('移除失败');
      }
    });
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private hasWatchLaterControls(): boolean {
    return this.items.length > 0 || this.keyword !== '';
  }

  private watchLaterTitleH(): number {
    return this.hasWatchLaterControls()
      ? (this.topInset + 156)
      : FloatingBarSpec.titleH(this.topInset, false);
  }

  private watchLaterContentTopPad(): number {
    return this.hasWatchLaterControls()
      ? (this.topInset + 150)
      : FloatingBarSpec.contentTopPad(this.topInset, false);
  }

  private watchLaterTitlePillMaxW(): number {
    const rightReserve: number = this.visibleItems().length > 0 ? 112 : 12;
    const pad: number = resolvePagePad(this.winWidthVp);
    return Math.max(120, this.winWidthVp - pad * 2 - 40 - 10 - rightReserve);
  }

  @Builder
  pageTopBar() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.topBarMaskStyle !== 'none') {
        TopGradientBlurBackdrop({
          maskHeightVp: this.watchLaterTitleH(),
          topInset: this.topInset,
          doubleRow: this.hasWatchLaterControls(),
          immersive: false
        })
          .zIndex(0)
      }

      Column({ space: 8 }) {
        // 第一行：悬浮返回圆钮 + 稍后再看标题胶囊 + 右侧悬浮全部连播玻璃胶囊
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
              title: '稍后再看',
              subtitle: this.items.length > 0 ? (this.items.length + ' 个待看视频') : '',
              maxWidthVp: this.watchLaterTitlePillMaxW()
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)

          Blank()
            .hitTestBehavior(HitTestMode.None)

          if (this.visibleItems().length > 0) {
            Row() {
              FloatingTextPill({
                label: '全部连播',
                leadingSymbol: $r('sys.symbol.play_fill'),
                accentText: true,
                onTap: () => {
                  this.playAll();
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

        // 第二行：全部 / 未看 / 已看 悬浮液态玻璃分段胶囊（原生标题栏作用域激活沉浸光感）
        if (this.hasWatchLaterControls()) {
          Row() {
            SlidingSegment({
              options: WL_FILTER_TABS,
              selected: this.filterMode,
              compact: true,
              floatingGlass: true,
              inMaterialScope: true,
              onSelect: (id: string) => {
                this.filterMode = id;
              }
            })
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)

          // 第三行：悬浮液态玻璃搜索胶囊
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(15)
              .maxFontScale(1.15)
              .fontColor([Mat.floatingSubIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength)])
            TextInput({ text: this.keyword, placeholder: '搜索稍后再看标题或 UP 主...' })
              .layoutWeight(1)
              .height(36)
              .fontSize(Tokens.fsFoot)
              .placeholderFont({ size: Tokens.fsFoot })
              .maxFontScale(1.18)
              .padding({ left: 2, right: 2, top: 0, bottom: 0 })
              .fontColor(Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
              .placeholderColor(Mat.floatingSubFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
              .backgroundColor(Color.Transparent)
              .onChange((v: string) => { this.keyword = v; })
            if (this.keyword !== '') {
              SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                .fontSize(15)
                .maxFontScale(1.15)
                .fontColor([Mat.floatingSubIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength)])
                .onClick(() => {
                  Haptics.tap();
                  this.keyword = '';
                })
            }
          }
          .width('100%')
          .height(38)
          .padding({ left: 12, right: 12 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
          .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality, this.glassStrength))
          .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
          .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
          .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
          .alignItems(VerticalAlign.Center)
          .transition(TransitionEffect.OPACITY.animation({ duration: 160, curve: Motion.std }))
        }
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
      Column() {
        if (this.loading) {
          Column() {
            LoadingProgress().width(32).height(32).color(Tokens.accent)
          }
          .width('100%')
          .height('100%')
          .padding({ top: this.watchLaterContentTopPad() })
          .justifyContent(FlexAlign.Center)
        } else if (!BiliHttp.hasLoginCookie()) {
          Column() {
            EmptyStateView({
              symbol: $r('sys.symbol.clock'),
              title: '请先登录 B 站账号',
              desc: '',
              actionLabel: '去登录',
              onAction: () => {
                this.stack.pushPathByName('login', null);
              }
            })
          }
          .width('100%')
          .height('100%')
          .padding({ top: this.watchLaterContentTopPad() })
          .justifyContent(FlexAlign.Center)
        } else if (this.visibleItems().length === 0) {
          Column() {
            EmptyStateView({
              symbol: $r('sys.symbol.clock'),
              title: this.items.length === 0 ? '稍后再看为空' : '暂无匹配视频',
              desc: ''
            })
          }
          .width('100%')
          .height('100%')
          .padding({ top: this.watchLaterContentTopPad() })
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 10 }) {
            ForEach(this.visibleItems(), (item: VideoCardItem, idx: number) => {
              ListItem() {
                Row({ space: 8 }) {
                  Column() {
                    VideoCardView({
                      item: item,
                      columns: 1,
                      compactList: this.winWidthVp >= 720 && this.winWidthVp < 860,
                      narrowList: this.winWidthVp < 500 || (this.winWidthVp >= 860 && this.winWidthVp < 980),
                      entered: true,
                      hideWatchLater: true,
                      onOpen: (v: VideoCardItem) => {
                        const list: VideoCardItem[] = this.visibleItems();
                        pushVideoFromCard(this.stack, v, list, idx);
                      }
                    })
                  }
                  .layoutWeight(1)

                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.trash'))
                      .fontSize(16)
                      .fontColor([Tokens.dim2])
                  }
                  .width(34)
                  .height(34)
                  .borderRadius(17)
                  .backgroundColor(Tokens.surface2)
                  .flexShrink(0)
                  .onClick(() => {
                    this.removeOne(item);
                  })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
            }, (item: VideoCardItem) => item.id + '_' + this.filterMode)
          }
          .lanes(resolveListColumns(this.winWidthVp, 720), 10)
          .contentStartOffset(this.watchLaterContentTopPad())
          .contentEndOffset(this.bottomInset + 20)
          .width('100%')
          .height('100%')
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: this.watchLaterTitleH() },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}


const HISTORY_FILTER_TABS: SegmentOption[] = [
  { id: 'all', label: '全部' },
  { id: 'archive', label: '视频' },
  { id: 'live', label: '直播' }
];

interface IndexedHistoryItem {
  item: VideoCardItem;
  index: number;
}

interface LiveHistoryEnrichResult {
  items: VideoCardItem[];
  batch: LiveRoomsStatusBatchResult | null;
}

const HISTORY_PAGE_SIZE: number = 30;
const HISTORY_SEARCH_DEBOUNCE_MS: number = 480;

/** 观看历史页（支持横向滑动切换全部/视频/直播、历史搜索、单条删除、一键清空与触底自动续载） */
@Component
export struct HistoryPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('audioActive') audioActive: boolean = false;
  @StorageLink('audioPlayerSheetOpen') audioPlayerSheetOpen: boolean = false;

  @State private allItems: VideoCardItem[] = [];
  @State private archiveItems: VideoCardItem[] = [];
  @State private liveItems: VideoCardItem[] = [];
  @State private allLoading: boolean = true;
  @State private archiveLoading: boolean = false;
  @State private liveLoading: boolean = false;
  @State private allLoadingMore: boolean = false;
  @State private archiveLoadingMore: boolean = false;
  @State private liveLoadingMore: boolean = false;
  @State private allHasMore: boolean = false;
  @State private archiveHasMore: boolean = false;
  @State private liveHasMore: boolean = false;
  @State private draftKeyword: string = '';
  @State private appliedKeyword: string = '';
  @State private searchRowVisible: boolean = false;
  @State private historyTab: string = 'all';
  @State private dragProgress: number = -1;
  @State private liveStatusRefreshing: boolean = false;
  @State private hdrEntered: boolean = true;

  private searchInputCtrl: TextInputController = new TextInputController();
  private searchDebounceTimer: number = -1;
  private latestInputText: string = '';
  private imeComposing: boolean = false;
  private searchFocused: boolean = false;
  private tabSwiperCtrl: SwiperController = new SwiperController();
  private tabSwiperInitIdx: number = 0;
  private programmaticTargetIdx: number = -1;
  private gestureSwipeActive: boolean = false;
  private lastDragProg: number = -1;
  private tabLoaded: Record<string, boolean> = { 'all': false, 'archive': false, 'live': false };
  private tabNextMax: Record<string, number> = { 'all': 0, 'archive': 0, 'live': 0 };
  private tabNextViewAt: Record<string, number> = { 'all': 0, 'archive': 0, 'live': 0 };
  private tabNextBusiness: Record<string, string> = { 'all': '', 'archive': '', 'live': '' };
  private tabLoadSeq: Record<string, number> = { 'all': 0, 'archive': 0, 'live': 0 };
  private tabLastAutoLoadMs: Record<string, number> = { 'all': 0, 'archive': 0, 'live': 0 };
  private liveStatusRefreshSeq: number = 0;
  private lastLiveStatusRefreshMs: number = 0;
  private sweepTimer: number = -1;
  private pageDisposed: boolean = false;

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.searchRowVisible = PrefsStore.loadLocalHistory().length > 0;
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.sweepTimer = setTimeout(() => {
        this.sweepTimer = -1;
        this.hdrEntered = true;
      }, 24);
    } else {
      this.hdrEntered = true;
    }
    void this.loadTab('all', true);
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.cancelSearchDebounce();
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
  }

  private tabIndexOf(tabId: string): number {
    for (let i = 0; i < HISTORY_FILTER_TABS.length; i++) {
      if (HISTORY_FILTER_TABS[i].id === tabId) {
        return i;
      }
    }
    return 0;
  }

  private tabIdAt(idx: number): string {
    if (idx < 0 || idx >= HISTORY_FILTER_TABS.length) {
      return 'all';
    }
    return HISTORY_FILTER_TABS[idx].id;
  }

  private itemsOf(tab: string): VideoCardItem[] {
    if (tab === 'archive') {
      return this.archiveItems;
    }
    if (tab === 'live') {
      return this.liveItems;
    }
    return this.allItems;
  }

  private setItemsOf(tab: string, list: VideoCardItem[]): void {
    if (tab === 'archive') {
      this.archiveItems = list;
    } else if (tab === 'live') {
      this.liveItems = list;
    } else {
      this.allItems = list;
    }
  }

  private loadingOf(tab: string): boolean {
    if (tab === 'archive') {
      return this.archiveLoading;
    }
    if (tab === 'live') {
      return this.liveLoading;
    }
    return this.allLoading;
  }

  private setLoadingOf(tab: string, v: boolean): void {
    if (tab === 'archive') {
      this.archiveLoading = v;
    } else if (tab === 'live') {
      this.liveLoading = v;
    } else {
      this.allLoading = v;
    }
  }

  private loadingMoreOf(tab: string): boolean {
    if (tab === 'archive') {
      return this.archiveLoadingMore;
    }
    if (tab === 'live') {
      return this.liveLoadingMore;
    }
    return this.allLoadingMore;
  }

  private setLoadingMoreOf(tab: string, v: boolean): void {
    if (tab === 'archive') {
      this.archiveLoadingMore = v;
    } else if (tab === 'live') {
      this.liveLoadingMore = v;
    } else {
      this.allLoadingMore = v;
    }
  }

  private hasMoreOf(tab: string): boolean {
    if (tab === 'archive') {
      return this.archiveHasMore;
    }
    if (tab === 'live') {
      return this.liveHasMore;
    }
    return this.allHasMore;
  }

  private setHasMoreOf(tab: string, v: boolean): void {
    if (tab === 'archive') {
      this.archiveHasMore = v;
    } else if (tab === 'live') {
      this.liveHasMore = v;
    } else {
      this.allHasMore = v;
    }
  }

  private hasAnyItems(): boolean {
    return this.allItems.length > 0 || this.archiveItems.length > 0 || this.liveItems.length > 0;
  }

  private ensureTabLoaded(tab: string): void {
    if (!this.tabLoaded[tab] && !this.loadingOf(tab)) {
      void this.loadTab(tab, true);
    } else if (tab === 'live' && this.liveItems.length > 0 && !this.liveStatusRefreshing &&
      (Date.now() - this.lastLiveStatusRefreshMs) > 15000) {
      void this.refreshLiveStatusesInPlace(false);
    }
  }

  private commitTabIndex(idx: number, playHaptic: boolean): void {
    const safeIdx: number = Math.max(0, Math.min(HISTORY_FILTER_TABS.length - 1, idx));
    const targetTab: string = this.tabIdAt(safeIdx);
    this.tabSwiperInitIdx = safeIdx;
    if (this.historyTab !== targetTab) {
      this.historyTab = targetTab;
      if (playHaptic) {
        Haptics.tick();
      }
    }
    this.ensureTabLoaded(targetTab);
  }

  private selectTabById(id: string): void {
    const targetIdx: number = this.tabIndexOf(id);
    if (id === this.historyTab) {
      return;
    }
    this.programmaticTargetIdx = targetIdx;
    this.dragProgress = -1;
    this.lastDragProg = -1;
    this.historyTab = id;
    this.tabSwiperInitIdx = targetIdx;
    this.ensureTabLoaded(id);
    try {
      this.tabSwiperCtrl.changeIndex(targetIdx, SwiperAnimationMode.DEFAULT_ANIMATION);
    } catch (_e) {
      this.programmaticTargetIdx = -1;
    }
  }

  private historyKeyOf(it: VideoCardItem): string {
    if (it.isLive) {
      return 'live_' + String(it.roomId > 0 ? it.roomId : it.aid);
    }
    if (it.isBangumi === true && (it.seasonId ?? 0) > 0) {
      return 'pgc_' + String(it.seasonId);
    }
    if (it.bvid !== '') {
      return 'v_' + it.bvid;
    }
    if (it.isBangumi === true && (it.epId ?? 0) > 0) {
      return 'ep_' + String(it.epId);
    }
    return 'v_' + String(it.aid);
  }

  private localHistoryForTab(tab: string): VideoCardItem[] {
    const allLocal: VideoCardItem[] = PrefsStore.loadLocalHistory();
    if (tab === 'live') {
      return allLocal.filter((v: VideoCardItem) => v.isLive);
    }
    if (tab === 'archive') {
      return allLocal.filter((v: VideoCardItem) => !v.isLive);
    }
    return allLocal;
  }

  private mergeFirstPageWithLocal(cloudItems: VideoCardItem[], tab: string): VideoCardItem[] {
    const localList: VideoCardItem[] = this.localHistoryForTab(tab);
    if (cloudItems.length === 0) {
      return localList;
    }
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < cloudItems.length; i++) {
      seen.add(this.historyKeyOf(cloudItems[i]));
    }
    const recentLocalLive: VideoCardItem[] = [];
    for (let i = 0; i < localList.length; i++) {
      const loc: VideoCardItem = localList[i];
      if (!loc.isLive) {
        continue;
      }
      const key: string = this.historyKeyOf(loc);
      if (!seen.has(key)) {
        seen.add(key);
        recentLocalLive.push(loc);
      }
    }
    if (recentLocalLive.length === 0) {
      return cloudItems;
    }
    const combined: VideoCardItem[] = recentLocalLive.concat(cloudItems);
    combined.sort((a: VideoCardItem, b: VideoCardItem) => (b.pubdate ?? 0) - (a.pubdate ?? 0));
    return combined;
  }

  private liveBadgeTextOf(status: number): string {
    if (status === 1) {
      return '直播中';
    }
    if (status === 2) {
      return '轮播中';
    }
    return '未开播';
  }

  private countLiveNowItems(list: VideoCardItem[]): number {
    let cnt: number = 0;
    for (let i = 0; i < list.length; i++) {
      if (list[i].isLive && list[i].liveStatus === 1) {
        cnt += 1;
      }
    }
    return cnt;
  }

  /** 将当前正在直播（liveStatus === 1）的房间优先置顶，同组内按观看时间倒序稳定排列 */
  private sortLiveHistoryItems(list: VideoCardItem[]): VideoCardItem[] {
    if (list.length <= 1) {
      return list;
    }
    const wrapped: IndexedHistoryItem[] = [];
    for (let i = 0; i < list.length; i++) {
      wrapped.push({ item: list[i], index: i });
    }
    wrapped.sort((a: IndexedHistoryItem, b: IndexedHistoryItem) => {
      const aLive: number = a.item.liveStatus === 1 ? 1 : 0;
      const bLive: number = b.item.liveStatus === 1 ? 1 : 0;
      if (aLive !== bLive) {
        return bLive - aLive;
      }
      const timeDiff: number = (b.item.pubdate ?? 0) - (a.item.pubdate ?? 0);
      if (timeDiff !== 0) {
        return timeDiff;
      }
      return a.index - b.index;
    });
    const out: VideoCardItem[] = [];
    for (let i = 0; i < wrapped.length; i++) {
      out.push(wrapped[i].item);
    }
    return out;
  }

  private applyLiveStatusBatchToList(
    list: VideoCardItem[],
    batch: LiveRoomsStatusBatchResult,
    dedupLiveRooms: boolean
  ): VideoCardItem[] {
    if (list.length === 0) {
      return list;
    }
    const out: VideoCardItem[] = [];
    const seenRealRooms: Set<number> = new Set<number>();
    for (let i = 0; i < list.length; i++) {
      const cur: VideoCardItem = list[i];
      if (!cur.isLive) {
        out.push(cur);
        continue;
      }
      const rid: number = cur.roomId > 0 ? cur.roomId : cur.aid;
      let hit: LiveRoomBrief | undefined = rid > 0 ? batch.byRoomId.get(rid) : undefined;
      if (hit === undefined && cur.ownerMid > 0) {
        hit = batch.byUid.get(cur.ownerMid);
      }
      const resolvedRoomId: number = hit !== undefined && hit.roomId > 0 ? hit.roomId : rid;
      if (dedupLiveRooms && resolvedRoomId > 0) {
        if (seenRealRooms.has(resolvedRoomId)) {
          continue;
        }
        seenRealRooms.add(resolvedRoomId);
      }
      if (hit === undefined) {
        const fallbackStatus: number = cur.liveStatus !== undefined ? cur.liveStatus : 0;
        const fallbackBadge: string = this.liveBadgeTextOf(fallbackStatus);
        if (cur.liveStatus === fallbackStatus && cur.badgeText === fallbackBadge) {
          out.push(cur);
        } else {
          out.push({
            id: cur.id, bvid: cur.bvid, aid: cur.aid, cid: cur.cid,
            title: cur.title, cover: cur.cover, ownerName: cur.ownerName,
            ownerMid: cur.ownerMid, ownerFace: cur.ownerFace,
            viewCount: cur.viewCount, danmakuCount: cur.danmakuCount,
            likeCount: cur.likeCount, duration: cur.duration,
            pubdate: cur.pubdate, tname: cur.tname,
            badgeText: fallbackBadge,
            isLive: cur.isLive, roomId: cur.roomId,
            progressSec: cur.progressSec,
            width: cur.width, height: cur.height,
            isChargeOnly: cur.isChargeOnly,
            historyBusiness: cur.historyBusiness,
            liveStatus: fallbackStatus
          });
        }
        continue;
      }
      const st: number = hit.liveStatus;
      const nextBadge: string = this.liveBadgeTextOf(st);
      const nextTitle: string = (st === 1 && hit.title !== '')
        ? hit.title
        : ((cur.title === '' || cur.title === ('直播间 ' + rid)) && hit.title !== '' ? hit.title : cur.title);
      const nextCover: string = (st === 1 && hit.cover !== '')
        ? hit.cover
        : (cur.cover === '' && hit.cover !== '' ? hit.cover : cur.cover);
      const nextOwnerName: string = cur.ownerName !== '' ? cur.ownerName : hit.ownerName;
      const nextOwnerMid: number = cur.ownerMid > 0 ? cur.ownerMid : hit.ownerMid;
      const nextOwnerFace: string = cur.ownerFace !== '' ? cur.ownerFace : hit.ownerFace;
      const nextArea: string = hit.areaName !== '' ? hit.areaName : cur.tname;
      const nextOnline: number = st === 1 && hit.online !== undefined && hit.online > 0 ? hit.online : 0;
      out.push({
        id: cur.id,
        bvid: cur.bvid,
        aid: resolvedRoomId > 0 ? resolvedRoomId : cur.aid,
        cid: cur.cid,
        title: nextTitle,
        cover: nextCover,
        ownerName: nextOwnerName,
        ownerMid: nextOwnerMid,
        ownerFace: nextOwnerFace,
        viewCount: nextOnline,
        danmakuCount: cur.danmakuCount,
        likeCount: cur.likeCount,
        duration: cur.duration,
        pubdate: cur.pubdate,
        tname: nextArea,
        badgeText: nextBadge,
        isLive: true,
        roomId: resolvedRoomId > 0 ? resolvedRoomId : cur.roomId,
        progressSec: cur.progressSec,
        width: cur.width,
        height: cur.height,
        isChargeOnly: cur.isChargeOnly,
        historyBusiness: cur.historyBusiness !== undefined && cur.historyBusiness !== '' ? cur.historyBusiness : 'live',
        liveStatus: st
      });
    }
    return out;
  }

  private async enrichLiveHistoryItems(items: VideoCardItem[], dedupLiveRooms: boolean): Promise<LiveHistoryEnrichResult> {
    const roomIds: number[] = [];
    const uids: number[] = [];
    for (let i = 0; i < items.length; i++) {
      const it: VideoCardItem = items[i];
      if (!it.isLive) {
        continue;
      }
      const rid: number = it.roomId > 0 ? it.roomId : it.aid;
      if (rid > 0) {
        roomIds.push(rid);
      }
      if (it.ownerMid > 0) {
        uids.push(it.ownerMid);
      }
    }
    if (roomIds.length === 0 && uids.length === 0) {
      return { items: items, batch: null };
    }
    const batch: LiveRoomsStatusBatchResult = await BiliUserApi.fetchLiveRoomsStatusBatch(roomIds, uids);
    if (batch.byRoomId.size === 0 && batch.byUid.size === 0) {
      return { items: items, batch: null };
    }
    return {
      items: this.applyLiveStatusBatchToList(items, batch, dedupLiveRooms),
      batch: batch
    };
  }

  private syncLiveBatchToAllItems(batch: LiveRoomsStatusBatchResult | null): void {
    if (batch === null || this.allItems.length === 0) {
      return;
    }
    let hasLiveInAll: boolean = false;
    for (let i = 0; i < this.allItems.length; i++) {
      if (this.allItems[i].isLive) {
        hasLiveInAll = true;
        break;
      }
    }
    if (hasLiveInAll) {
      this.allItems = this.applyLiveStatusBatchToList(this.allItems, batch, false);
    }
  }

  private async refreshLiveStatusesInPlace(showToast: boolean = false): Promise<void> {
    if (this.pageDisposed || this.liveItems.length === 0) {
      return;
    }
    const seq: number = ++this.liveStatusRefreshSeq;
    this.liveStatusRefreshing = true;
    const snapshot: VideoCardItem[] = this.liveItems.slice();
    const enriched: LiveHistoryEnrichResult = await this.enrichLiveHistoryItems(snapshot, true);
    if (this.pageDisposed || seq !== this.liveStatusRefreshSeq) {
      return;
    }
    this.liveStatusRefreshing = false;
    this.lastLiveStatusRefreshMs = Date.now();
    if (enriched.batch !== null) {
      // 将最新状态应用到当前实时 liveItems，防止刷新期间用户删除的条目被还原
      const updatedCurrent: VideoCardItem[] = this.applyLiveStatusBatchToList(this.liveItems, enriched.batch, true);
      this.liveItems = this.sortLiveHistoryItems(updatedCurrent);
      this.syncLiveBatchToAllItems(enriched.batch);
      if (showToast) {
        const liveCnt: number = this.countLiveNowItems(this.liveItems);
        Toast.ok(liveCnt > 0 ? ('已刷新，当前 ' + liveCnt + ' 个直播间正在开播') : '已刷新，当前暂无开播主播');
      }
    } else if (showToast) {
      Toast.info('暂时无法获取最新开播状态');
    }
  }

  private maybeAutoLoadMore(tab: string): void {
    if (this.pageDisposed || this.historyTab !== tab || this.appliedKeyword !== '') {
      return;
    }
    if (!this.hasMoreOf(tab) || this.loadingOf(tab) || this.loadingMoreOf(tab)) {
      return;
    }
    const now: number = Date.now();
    const lastMs: number = this.tabLastAutoLoadMs[tab] ?? 0;
    if ((now - lastMs) < 400) {
      return;
    }
    this.tabLastAutoLoadMs[tab] = now;
    void this.loadTab(tab, false);
  }

  private async loadTab(tab: string, reset: boolean): Promise<void> {
    if (!reset && (this.loadingOf(tab) || this.loadingMoreOf(tab) || !this.hasMoreOf(tab))) {
      return;
    }
    const seq: number = (this.tabLoadSeq[tab] ?? 0) + 1;
    this.tabLoadSeq[tab] = seq;
    if (reset) {
      this.setLoadingOf(tab, true);
      this.setLoadingMoreOf(tab, false);
      this.tabNextMax[tab] = 0;
      this.tabNextViewAt[tab] = 0;
      this.tabNextBusiness[tab] = '';
      this.tabLastAutoLoadMs[tab] = 0;
    } else {
      this.setLoadingMoreOf(tab, true);
    }
    let nextItems: VideoCardItem[] = [];
    if (BiliHttp.hasLoginCookie()) {
      const merged: VideoCardItem[] = reset ? [] : this.itemsOf(tab).slice();
      const seen: Set<string> = new Set<string>();
      for (let i = 0; i < merged.length; i++) {
        seen.add(this.historyKeyOf(merged[i]));
      }
      const initialCount: number = merged.length;
      let rounds: number = 0;
      let hasMoreNow: boolean = false;
      while (rounds < 2) {
        rounds += 1;
        const res: HistoryPageResult = await BiliUserApi.fetchHistory(
          this.tabNextMax[tab] ?? 0,
          this.tabNextViewAt[tab] ?? 0,
          HISTORY_PAGE_SIZE,
          tab,
          this.tabNextBusiness[tab] ?? ''
        );
        if (this.pageDisposed || seq !== this.tabLoadSeq[tab]) {
          return;
        }
        this.tabNextMax[tab] = res.nextMax;
        this.tabNextViewAt[tab] = res.nextViewAt;
        this.tabNextBusiness[tab] = res.nextBusiness;
        hasMoreNow = res.hasMore;
        for (let i = 0; i < res.items.length; i++) {
          const k: string = this.historyKeyOf(res.items[i]);
          if (!seen.has(k)) {
            seen.add(k);
            merged.push(res.items[i]);
          }
        }
        const added: number = merged.length - initialCount;
        // 若首屏因非视频项被过滤导致不足 20 条，或翻页当批无新增条目且仍有游标，自动再续拉一页（最多 2 轮）
        const needOneMore: boolean = hasMoreNow && (reset ? merged.length < 20 : added === 0);
        if (!needOneMore) {
          break;
        }
      }
      this.setHasMoreOf(tab, hasMoreNow);
      nextItems = reset ? this.mergeFirstPageWithLocal(merged, tab) : merged;
    } else {
      nextItems = this.localHistoryForTab(tab);
      this.setHasMoreOf(tab, false);
    }

    if (tab === 'live') {
      const enriched: LiveHistoryEnrichResult = await this.enrichLiveHistoryItems(nextItems, true);
      if (this.pageDisposed || seq !== this.tabLoadSeq[tab]) {
        return;
      }
      const sortedLive: VideoCardItem[] = this.sortLiveHistoryItems(enriched.items);
      this.setItemsOf('live', sortedLive);
      this.lastLiveStatusRefreshMs = Date.now();
      this.syncLiveBatchToAllItems(enriched.batch);
    } else {
      this.setItemsOf(tab, nextItems);
      if (tab === 'all') {
        void this.enrichLiveHistoryItems(nextItems, false).then((enriched: LiveHistoryEnrichResult) => {
          if (!this.pageDisposed && seq === this.tabLoadSeq['all'] && enriched.batch !== null) {
            this.allItems = this.applyLiveStatusBatchToList(this.allItems, enriched.batch, false);
          }
        });
      }
    }
    this.tabLoaded[tab] = true;
    this.setLoadingOf(tab, false);
    this.setLoadingMoreOf(tab, false);
    this.syncSearchRowVisible();
  }

  private refreshProgressInList(list: VideoCardItem[]): VideoCardItem[] | null {
    if (list.length === 0) {
      return null;
    }
    let changed: boolean = false;
    const next: VideoCardItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const cur: VideoCardItem = list[i];
      if (!cur.isLive && cur.bvid !== '') {
        const savedSec: number = PrefsStore.loadProgressSec(cur.bvid);
        if (savedSec > 0 && Math.abs(savedSec - cur.progressSec) >= 1) {
          const clone: VideoCardItem = {
            id: cur.id, bvid: cur.bvid, aid: cur.aid, cid: cur.cid,
            title: cur.title, cover: cur.cover, ownerName: cur.ownerName,
            ownerMid: cur.ownerMid, ownerFace: cur.ownerFace,
            viewCount: cur.viewCount, danmakuCount: cur.danmakuCount,
            likeCount: cur.likeCount, duration: cur.duration,
            pubdate: cur.pubdate, tname: cur.tname,
            badgeText: cur.duration > 0 && savedSec >= (cur.duration - 3) ? '已看完' : '',
            isLive: cur.isLive, roomId: cur.roomId,
            progressSec: savedSec,
            width: cur.width, height: cur.height,
            isChargeOnly: cur.isChargeOnly,
            historyBusiness: cur.historyBusiness,
            liveStatus: cur.liveStatus,
            isBangumi: cur.isBangumi,
            seasonId: cur.seasonId,
            epId: cur.epId,
            argueMsg: cur.argueMsg,
            argueLink: cur.argueLink,
            isAigc: cur.isAigc
          };
          next.push(clone);
          changed = true;
          continue;
        }
      }
      next.push(cur);
    }
    return changed ? next : null;
  }

  private refreshVisibleProgress(): void {
    const nextAll: VideoCardItem[] | null = this.refreshProgressInList(this.allItems);
    if (nextAll !== null) {
      this.allItems = nextAll;
    }
    const nextArc: VideoCardItem[] | null = this.refreshProgressInList(this.archiveItems);
    if (nextArc !== null) {
      this.archiveItems = nextArc;
    }
  }

  private filteredItemsOf(tab: string): VideoCardItem[] {
    const src: VideoCardItem[] = this.itemsOf(tab);
    const q: string = this.appliedKeyword.trim().toLowerCase();
    if (q === '') {
      return src;
    }
    const out: VideoCardItem[] = [];
    for (let i = 0; i < src.length; i++) {
      const it: VideoCardItem = src[i];
      if (it.title.toLowerCase().indexOf(q) >= 0 || it.ownerName.toLowerCase().indexOf(q) >= 0) {
        out.push(it);
      }
    }
    return out;
  }

  private deleteOne(item: VideoCardItem): void {
    Haptics.soft();
    const targetKey: string = this.historyKeyOf(item);
    PrefsStore.deleteLocalHistoryEntry(item);
    this.allItems = this.allItems.filter((v: VideoCardItem) => this.historyKeyOf(v) !== targetKey);
    this.archiveItems = this.archiveItems.filter((v: VideoCardItem) => this.historyKeyOf(v) !== targetKey);
    this.liveItems = this.liveItems.filter((v: VideoCardItem) => this.historyKeyOf(v) !== targetKey);
    this.syncSearchRowVisible();
    const biz: string = item.historyBusiness !== undefined && item.historyBusiness !== ''
      ? item.historyBusiness
      : (item.isLive ? 'live' : (item.isBangumi === true ? 'pgc' : 'archive'));
    const oid: number = item.isLive
      ? (item.roomId > 0 ? item.roomId : item.aid)
      : (biz === 'pgc' && (item.seasonId ?? 0) > 0 ? (item.seasonId ?? item.aid) : item.aid);
    if (BiliHttp.hasLoginCookie() && oid > 0) {
      void BiliUserApi.deleteHistoryItem(oid, biz);
    }
    Toast.ok('已删除该条历史');
  }

  private clearAll(): void {
    Haptics.warn();
    this.cancelSearchDebounce();
    this.imeComposing = false;
    this.latestInputText = '';
    this.draftKeyword = '';
    this.appliedKeyword = '';
    this.searchFocused = false;
    try {
      this.searchInputCtrl.stopEditing();
    } catch (_e) {
    }
    this.tabLoadSeq['all'] = (this.tabLoadSeq['all'] ?? 0) + 1;
    this.tabLoadSeq['archive'] = (this.tabLoadSeq['archive'] ?? 0) + 1;
    this.tabLoadSeq['live'] = (this.tabLoadSeq['live'] ?? 0) + 1;
    PrefsStore.clearLocalHistory();
    this.allItems = [];
    this.archiveItems = [];
    this.liveItems = [];
    this.allHasMore = false;
    this.archiveHasMore = false;
    this.liveHasMore = false;
    this.allLoadingMore = false;
    this.archiveLoadingMore = false;
    this.liveLoadingMore = false;
    this.syncSearchRowVisible();
    if (BiliHttp.hasLoginCookie()) {
      void BiliUserApi.clearHistory();
    }
    Toast.ok('已清空观看历史');
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private syncSearchRowVisible(): void {
    const nextVisible: boolean = this.hasAnyItems() || this.searchFocused ||
      this.draftKeyword !== '' || this.appliedKeyword !== '' || this.latestInputText !== '';
    if (this.searchRowVisible !== nextVisible) {
      this.searchRowVisible = nextVisible;
    }
  }

  private cancelSearchDebounce(): void {
    if (this.searchDebounceTimer >= 0) {
      clearTimeout(this.searchDebounceTimer);
      this.searchDebounceTimer = -1;
    }
  }

  private scheduleSearchApply(): void {
    this.cancelSearchDebounce();
    this.searchDebounceTimer = setTimeout(() => {
      this.searchDebounceTimer = -1;
      if (this.pageDisposed || this.imeComposing) {
        return;
      }
      const nextApplied: string = this.latestInputText.trim();
      if (this.appliedKeyword !== nextApplied) {
        this.appliedKeyword = nextApplied;
      }
      this.syncSearchRowVisible();
    }, HISTORY_SEARCH_DEBOUNCE_MS);
  }

  private handleSearchInputChange(v: string, previewText?: PreviewText): void {
    this.latestInputText = v;
    const composing: boolean = previewText !== undefined && previewText.value.length > 0;
    this.imeComposing = composing;
    if (composing) {
      // 输入法拼音组词/选字预上屏阶段不回写受控状态、不触发结果刷新，防止打断选字
      this.cancelSearchDebounce();
      return;
    }
    if (this.draftKeyword !== v) {
      this.draftKeyword = v;
    }
    this.scheduleSearchApply();
  }

  private commitSearch(rawText: string, dismissKeyboard: boolean): void {
    this.cancelSearchDebounce();
    this.imeComposing = false;
    this.latestInputText = rawText;
    if (this.draftKeyword !== rawText) {
      this.draftKeyword = rawText;
    }
    const nextApplied: string = rawText.trim();
    if (this.appliedKeyword !== nextApplied) {
      this.appliedKeyword = nextApplied;
    }
    if (dismissKeyboard) {
      this.searchFocused = false;
      try {
        this.searchInputCtrl.stopEditing();
      } catch (_e) {
      }
    }
    this.syncSearchRowVisible();
  }

  private clearSearch(): void {
    this.cancelSearchDebounce();
    this.imeComposing = false;
    this.latestInputText = '';
    this.draftKeyword = '';
    this.appliedKeyword = '';
    this.syncSearchRowVisible();
  }

  private historyTitleH(): number {
    return this.topInset + (this.searchRowVisible ? 154 : 108);
  }

  private historyContentTopPad(): number {
    return this.topInset + (this.searchRowVisible ? 148 : 102);
  }

  private historyTitlePillMaxW(): number {
    const rightReserve: number = this.hasAnyItems() ? 92 : 12;
    const pad: number = resolvePagePad(this.winWidthVp);
    return Math.max(132, this.winWidthVp - pad * 2 - 40 - 10 - rightReserve);
  }

  @Builder
  historyLoadMoreFooter(tab: string) {
    Row({ space: 8 }) {
      if (this.loadingMoreOf(tab)) {
        LoadingProgress().width(18).height(18).color(Tokens.accent)
        Text('正在加载更早记录...')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
      } else if (this.hasMoreOf(tab)) {
        Text(this.appliedKeyword !== '' ? '加载更早记录继续筛选' : '加载更早记录')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim)
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            void this.loadTab(tab, false);
          })
      } else if (this.filteredItemsOf(tab).length > 0) {
        Text('已展示全部 ' + this.filteredItemsOf(tab).length + ' 条记录')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .padding({ top: 10, bottom: (this.audioActive && !this.audioPlayerSheetOpen) ? (this.bottomInset + 96) : (this.bottomInset + 20) })
  }

  @Builder
  liveHistoryStatusBar() {
    Row({ space: 6 }) {
      Row()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor(this.countLiveNowItems(this.filteredItemsOf('live')) > 0 ? Tokens.accent : Tokens.dim2)
      Text(
        this.countLiveNowItems(this.filteredItemsOf('live')) > 0
          ? ('正在直播 ' + this.countLiveNowItems(this.filteredItemsOf('live')) + ' · 已置顶排列')
          : '当前暂无正在开播的直播间'
      )
        .fontSize(11.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.countLiveNowItems(this.filteredItemsOf('live')) > 0 ? Tokens.fg : Tokens.dim2)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.arrow_clockwise'))
          .fontSize(11.5)
          .fontColor([this.liveStatusRefreshing ? Tokens.dim2 : Tokens.accent])
        Text(this.liveStatusRefreshing ? '刷新中' : '刷新状态')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.liveStatusRefreshing ? Tokens.dim2 : Tokens.accent)
      }
      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
      .borderRadius(Tokens.rPill)
      .backgroundColor(Tokens.accentSoft)
      .flexShrink(0)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .onClick(() => {
        if (!this.liveStatusRefreshing) {
          Haptics.tap();
          void this.refreshLiveStatusesInPlace(true);
        }
      })
    }
    .width('100%')
    .padding({ bottom: 10 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  historyCardRow(item: VideoCardItem) {
    Row({ space: 8 }) {
      Column() {
        VideoCardView({
          item: item,
          columns: 1,
          compactList: this.winWidthVp >= 720 && this.winWidthVp < 860,
          narrowList: this.winWidthVp < 500 || (this.winWidthVp >= 860 && this.winWidthVp < 980),
          entered: true,
          onOpen: (v: VideoCardItem) => {
            pushVideoFromCard(this.stack, v);
          }
        })
      }
      .layoutWeight(1)

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.trash'))
          .fontSize(15)
          .fontColor([Tokens.dim2])
      }
      .width(32)
      .height(32)
      .borderRadius(16)
      .backgroundColor(Tokens.surface2)
      .flexShrink(0)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .onClick(() => {
        this.deleteOne(item);
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  historyTabPane(tab: string) {
    Column() {
      if (this.loadingOf(tab)) {
        Column() {
          LoadingProgress().width(32).height(32).color(Tokens.accent)
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.historyContentTopPad() })
        .justifyContent(FlexAlign.Center)
      } else if (this.filteredItemsOf(tab).length === 0) {
        Column() {
          EmptyStateView({
            symbol: $r('sys.symbol.play_circle'),
            title: this.itemsOf(tab).length === 0
              ? (tab === 'live' ? '暂无直播观看历史' : (tab === 'archive' ? '暂无视频观看历史' : '暂无观看历史'))
              : '没有匹配的历史记录',
            desc: ''
          })
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.historyContentTopPad() })
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 10 }) {
          if (tab === 'live') {
            ListItemGroup({
              space: 10,
              header: () => { this.liveHistoryStatusBar(); },
              footer: () => { this.historyLoadMoreFooter(tab); }
            }) {
              ForEach(this.filteredItemsOf(tab), (item: VideoCardItem) => {
                ListItem() {
                  this.historyCardRow(item)
                }
              }, (item: VideoCardItem) => tab + '_' + item.id + '_' + item.progressSec + '_' + String(item.liveStatus ?? -1) + '_' + item.badgeText + '_' + item.title)
            }
          } else {
            ListItemGroup({
              space: 10,
              footer: () => { this.historyLoadMoreFooter(tab); }
            }) {
              ForEach(this.filteredItemsOf(tab), (item: VideoCardItem) => {
                ListItem() {
                  this.historyCardRow(item)
                }
              }, (item: VideoCardItem) => tab + '_' + item.id + '_' + item.progressSec + '_' + String(item.liveStatus ?? -1) + '_' + item.badgeText + '_' + item.title)
            }
          }
        }
        .lanes(resolveListColumns(this.winWidthVp, 720), 10)
        .contentStartOffset(this.historyContentTopPad())
        .width('100%')
        .height('100%')
        .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
        .scrollBar(BarState.Off)
        .onScrollVisibleContentChange((_start: VisibleListContentInfo, end: VisibleListContentInfo) => {
          const total: number = this.filteredItemsOf(tab).length;
          if (total <= 0) {
            return;
          }
          if (end.itemGroupArea === ListItemGroupArea.IN_FOOTER_AREA ||
            (end.itemIndexInGroup !== undefined && total >= 6 && end.itemIndexInGroup >= total - 4)) {
            this.maybeAutoLoadMore(tab);
          }
        })
        .onReachEnd(() => {
          if (this.filteredItemsOf(tab).length > 0) {
            this.maybeAutoLoadMore(tab);
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  pageTopBar() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.topBarMaskStyle !== 'none') {
        TopGradientBlurBackdrop({
          maskHeightVp: this.historyTitleH(),
          topInset: this.topInset,
          doubleRow: this.historyTitleH() > this.topInset + FloatingBarSpec.SINGLE_H + 16,
          immersive: false
        })
          .zIndex(0)
      }

      Column({ space: 8 }) {
        // 第一行：悬浮返回圆钮 + 标题胶囊 + 右侧悬浮清空玻璃胶囊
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
              title: '观看历史',
              subtitle: '',
              maxWidthVp: this.historyTitlePillMaxW()
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)

          Blank()
            .hitTestBehavior(HitTestMode.None)

          if (this.hasAnyItems()) {
            Row() {
              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.trash'))
                  .fontSize(13)
                  .maxFontScale(1.15)
                  .fontColor([Tokens.err])
                Text('清空')
                  .fontSize(Tokens.fsFoot)
                  .maxFontScale(1.15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.err)
                  .maxLines(1)
              }
              .height(40)
              .padding({ left: 13, right: 14 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
              .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality, this.glassStrength))
              .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
              .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
              .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .accessibilityText('清空观看历史')
              .onClick(() => {
                this.clearAll();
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

        // 第二行：全部 / 视频 / 直播 悬浮液态玻璃分段胶囊（对齐首页与搜索页原生沉浸光感）
        Row() {
          SlidingSegment({
            options: HISTORY_FILTER_TABS,
            selected: this.historyTab,
            dragProgress: this.dragProgress,
            compact: true,
            floatingGlass: true,
            inMaterialScope: true,
            onSelect: (id: string) => {
              this.selectTabById(id);
            }
          })
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)

        // 第三行：悬浮液态玻璃历史搜索胶囊
        if (this.searchRowVisible) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(15)
              .maxFontScale(1.15)
              .fontColor([Mat.floatingSubIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength)])
            TextInput({
              text: this.draftKeyword,
              placeholder: '搜索历史标题或 UP 主...',
              controller: this.searchInputCtrl
            })
              .id('balabala_history_search_input')
              .layoutWeight(1)
              .height(36)
              .fontSize(Tokens.fsFoot)
              .placeholderFont({ size: Tokens.fsFoot })
              .maxFontScale(1.18)
              .padding({ left: 2, right: 2, top: 0, bottom: 0 })
              .fontColor(Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
              .placeholderColor(Mat.floatingSubFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
              .backgroundColor(Color.Transparent)
              .enterKeyType(EnterKeyType.Search)
              .onFocus(() => {
                this.searchFocused = true;
              })
              .onBlur(() => {
                this.searchFocused = false;
                this.imeComposing = false;
                this.syncSearchRowVisible();
              })
              .onChange((v: string, previewText?: PreviewText) => {
                this.handleSearchInputChange(v, previewText);
              })
              .onSubmit((_enterKey: EnterKeyType, event: SubmitEvent) => {
                Haptics.tap();
                const submitted: string = event !== undefined && event.text !== undefined
                  ? event.text
                  : this.latestInputText;
                this.commitSearch(submitted, false);
              })
            if (this.draftKeyword !== '' || this.appliedKeyword !== '') {
              SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                .fontSize(15)
                .fontColor([Mat.floatingSubIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength)])
                .accessibilityText('清空搜索关键词')
                .onClick(() => {
                  Haptics.tap();
                  this.clearSearch();
                })
            }
            if (this.draftKeyword.trim() !== '') {
              Text('搜索')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tap();
                  this.commitSearch(this.latestInputText, true);
                })
            }
          }
          .width('100%')
          .height(38)
          .padding({ left: 12, right: this.draftKeyword.trim() !== '' ? 8 : 12 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
          .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality, this.glassStrength))
          .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
          .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
          .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
          .alignItems(VerticalAlign.Center)
          .transition(TransitionEffect.OPACITY.animation({ duration: 160, curve: Motion.std }))
        }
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
      Swiper(this.tabSwiperCtrl) {
        this.historyTabPane('all')
        this.historyTabPane('archive')
        this.historyTabPane('live')
      }
      .index(this.tabSwiperInitIdx)
      .loop(false)
      .indicator(false)
      .cachedCount(2)
      .effectMode(EdgeEffect.Spring)
      .duration(260)
      .curve(Curve.FastOutSlowIn)
      .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer) => {
        if (current.isBuiltIn() && current.getType() === GestureControl.GestureType.PAN_GESTURE) {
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
        const clampedProg: number = Math.max(0, Math.min(HISTORY_FILTER_TABS.length - 1, rawProg));
        if (Math.abs(clampedProg - this.lastDragProg) > 0.004) {
          this.lastDragProg = clampedProg;
          this.dragProgress = clampedProg;
        }
        if (off < -6 && (index + 1) < HISTORY_FILTER_TABS.length) {
          this.ensureTabLoaded(this.tabIdAt(index + 1));
        } else if (off > 6 && (index - 1) >= 0) {
          this.ensureTabLoaded(this.tabIdAt(index - 1));
        }
      })
      .onAnimationStart((_fromIdx: number, targetIdx: number) => {
        this.dragProgress = -1;
        this.lastDragProg = -1;
        if (this.programmaticTargetIdx >= 0 && targetIdx !== this.programmaticTargetIdx) {
          return;
        }
        this.commitTabIndex(targetIdx, this.gestureSwipeActive);
      })
      .onAnimationEnd((idx: number) => {
        this.gestureSwipeActive = false;
        this.dragProgress = -1;
        this.lastDragProg = -1;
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
        this.commitTabIndex(idx, true);
      })
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: this.historyTitleH() },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
    .onShown(() => {
      this.refreshVisibleProgress();
      if (this.tabLoaded['live'] && !this.loadingOf('live') && !this.liveStatusRefreshing) {
        if (this.liveItems.length > 0) {
          void this.refreshLiveStatusesInPlace(false);
        } else {
          void this.loadTab('live', true);
        }
      }
    })
  }
}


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
  @State private bangumis: VideoCardItem[] = [];
  @State private cinemas: VideoCardItem[] = [];
  @State private loading: boolean = true;
  @State private createSheetOpen: boolean = false;
  @State private newFolderTitle: string = '';
  @State private newFolderIntro: string = '';
  @State private newFolderPrivate: boolean = false;
  @State private hdrEntered: boolean = true;
  private sweepTimer: number = -1;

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
    this.loading = true;
    const mid: number = BiliHttp.cookieMid();
    if (mid > 0) {
      const res = await Promise.all([
        BiliUserApi.fetchFavFoldersWithFirstCovers(mid),
        BiliUserApi.fetchBangumiFollows(mid, 1),
        BiliUserApi.fetchBangumiFollows(mid, 2)
      ]);
      this.folders = res[0];
      this.bangumis = res[1];
      this.cinemas = res[2];
    }
    this.loading = false;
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
                        if (f.cover !== '') {
                          Image(f.cover)
                            .width('100%')
                            .aspectRatio(1.65)
                            .borderRadius(Tokens.rMd)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(Tokens.surface2)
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
                }, (f: FavFolderItem) => String(f.id))
              }
              .lanes(resolveFolderColumns(this.winWidthVp), 10)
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
                            ownerName: item.tname !== '' ? item.tname : '追番',
                            ownerMid: 0,
                            ownerFace: '',
                            duration: 0,
                            isBangumi: true,
                            seasonId: item.aid,
                            epId: 0
                          };
                          this.stack.pushPathByName('player', p);
                        }
                      })
                    }
                  }, (item: VideoCardItem) => item.id + '_' + item.progressSec)
                }
                .lanes(resolveListColumns(this.winWidthVp), 10)
                .contentStartOffset(this.favContentTopPad())
                .contentEndOffset(this.bottomInset + 20)
                .width('100%')
                .height('100%')
                .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
                .scrollBar(BarState.Off)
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

const FAV_ORDER_TABS: SegmentOption[] = [
  { id: 'mtime', label: '最近收藏' },
  { id: 'view', label: '最多播放' },
  { id: 'pubtime', label: '最新发布' }
];

/** 单个收藏夹详情页（夹内搜索 / 排序 / 编辑名称隐私 / 批量移动复制与移除 / 连播，对齐 PiliNara） */
@Component
export struct FavDetailPage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: FavDetailRouteParam = { mediaId: 0, title: '', cover: '', mediaCount: 0 };
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('audioActive') audioActive: boolean = false;
  @StorageLink('audioPlayerSheetOpen') audioPlayerSheetOpen: boolean = false;

  @State private folderTitle: string = '';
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
  @State private editSheetOpen: boolean = false;
  @State private editTitleDraft: string = '';
  @State private editIntroDraft: string = '';
  @State private editPrivate: boolean = false;
  @State private moveSheetOpen: boolean = false;
  @State private targetFolders: FavFolderItem[] = [];
  @State private hdrEntered: boolean = true;
  private pageNum: number = 1;
  private pageAlive: boolean = true;
  private sweepTimer: number = -1;

  aboutToAppear(): void {
    this.pageAlive = true;
    this.folderTitle = this.param.title !== '' ? this.param.title : '收藏夹';
    this.editTitleDraft = this.folderTitle;
    this.totalCount = this.param.mediaCount;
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
    this.loadingAll = false;
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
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
    const res: FavFolderPageResult = await BiliUserApi.fetchFavFolderVideosPage(
      this.param.mediaId,
      this.pageNum,
      this.keyword,
      this.sortOrder,
      40
    );
    if (!this.pageAlive) {
      return;
    }
    if (res.totalCount > 0) {
      this.totalCount = res.totalCount;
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

  private removeOne(item: VideoCardItem): void {
    void BiliUserApi.removeFavResource(this.param.mediaId, item.aid).then((ok: boolean) => {
      if (ok) {
        Haptics.soft();
        this.items = this.items.filter((v: VideoCardItem) => v.aid !== item.aid);
        Toast.ok('已移出该收藏夹');
      } else {
        Toast.err('移除失败');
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

  private batchRemoveSelected(): void {
    if (this.selectedAids.length === 0) {
      Toast.info('请先勾选要移除的视频');
      return;
    }
    const ids: number[] = this.selectedAids.slice();
    Haptics.warn();
    void BiliUserApi.batchDeleteFavResources(this.param.mediaId, ids).then((ok: boolean) => {
      if (ok) {
        this.items = this.items.filter((v: VideoCardItem) => ids.indexOf(v.aid) < 0);
        this.selectedAids = [];
        this.batchMode = false;
        Toast.ok('已批量移出 ' + ids.length + ' 个视频');
      } else {
        Toast.err('批量移出失败');
      }
    });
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
        .onClick(() => {
          const t: string = this.editTitleDraft.trim();
          if (t === '') {
            Toast.info('名称不能为空');
            return;
          }
          void BiliUserApi.editFavFolder(this.param.mediaId, t, this.editIntroDraft, this.editPrivate).then((ok: boolean) => {
            if (ok) {
              this.folderTitle = t;
              this.editSheetOpen = false;
              Haptics.success();
              Toast.ok('收藏夹信息已更新');
            } else {
              Toast.err('保存失败（默认收藏夹不可重命名）');
            }
          });
        })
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
    .padding({ top: 10, bottom: (this.audioActive && !this.audioPlayerSheetOpen) ? (this.bottomInset + 96) : (this.bottomInset + 20) })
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
    const rightReserve: number = (this.items.length > 0 && !this.batchMode) ? 124 : 76;
    const pad: number = resolvePagePad(this.winWidthVp);
    return Math.max(108, this.winWidthVp - pad * 2 - 40 - 10 - rightReserve);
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
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_BACK_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)

          Row() {
            FloatingTitlePill({
              title: this.folderTitle,
              subtitle: this.keyword.trim() === ''
                ? ('已载 ' + this.items.length + ' / ' + Math.max(this.totalCount, this.items.length) + ' 个视频')
                : ('筛选结果 ' + this.items.length + ' 个'),
              maxWidthVp: this.favDetailTitlePillMaxW()
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)

          Blank()
            .hitTestBehavior(HitTestMode.None)

          Row({ space: 6 }) {
            FloatingTextPill({
              label: this.batchMode ? '完成' : '管理',
              accentText: true,
              onTap: () => {
                this.batchMode = !this.batchMode;
                if (!this.batchMode) {
                  this.selectedAids = [];
                }
              }
            })

            if (this.items.length > 0 && !this.batchMode) {
              GlassSymbolButton({
                symbol: $r('sys.symbol.play_fill'),
                label: '连播收藏夹',
                btnSize: 40,
                iconSize: 17,
                accentTint: true,
                onTap: () => {
                  HeroTransition.clearPendingPlayerSource();
                  Haptics.confirm();
                  pushVideoFromCard(this.stack, this.items[0], this.items, 0);
                }
              })
            }
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .alignItems(VerticalAlign.Center)

        // 第二行：最近收藏 / 最多播放 / 最新发布 悬浮液态玻璃分段胶囊 + 编辑胶囊
        Row({ space: 8 }) {
          SlidingSegment({
            options: FAV_ORDER_TABS,
            selected: this.sortOrder,
            compact: true,
            floatingGlass: true,
            inMaterialScope: true,
            onSelect: (id: string) => {
              if (this.sortOrder !== id) {
                this.sortOrder = id;
                void this.load(true);
              }
            }
          })
          Blank()
            .hitTestBehavior(HitTestMode.None)
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.square_and_pencil'))
              .fontSize(12.5)
              .maxFontScale(1.15)
              .fontColor([Mat.floatingIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength)])
            Text('编辑')
              .fontSize(Tokens.fsCaption)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor(Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
              .maxLines(1)
          }
          .height(32)
          .padding({ left: 11, right: 12 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
          .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality, this.glassStrength))
          .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
          .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
          .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            this.editTitleDraft = this.folderTitle;
            this.editSheetOpen = true;
          })
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .alignItems(VerticalAlign.Center)

        // 第三行：悬浮液态玻璃夹内搜索胶囊
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(15)
            .maxFontScale(1.15)
            .fontColor([Mat.floatingSubIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength)])
          TextInput({ text: this.keyword, placeholder: '夹内搜索...' })
            .layoutWeight(1)
            .height(36)
            .fontSize(Tokens.fsFoot)
            .placeholderFont({ size: Tokens.fsFoot })
            .maxFontScale(1.18)
            .padding({ left: 2, right: 2, top: 0, bottom: 0 })
            .fontColor(Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
            .placeholderColor(Mat.floatingSubFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
            .backgroundColor(Color.Transparent)
            .onChange((v: string) => { this.keyword = v; })
            .onSubmit(() => { void this.load(true); })
          if (this.keyword !== '') {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
              .fontSize(15)
              .maxFontScale(1.15)
              .fontColor([Mat.floatingSubIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength)])
              .onClick(() => {
                Haptics.tap();
                this.keyword = '';
                void this.load(true);
              })
          }
        }
        .width('100%')
        .height(38)
        .padding({ left: 12, right: 12 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
        .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality, this.glassStrength))
        .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
        .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
        .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
        .alignItems(VerticalAlign.Center)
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
            EmptyStateView({ symbol: $r('sys.symbol.folder'), title: '该收藏夹暂无匹配视频' })
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ top: this.favDetailContentTopPad() })
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 10 }) {
            ListItemGroup({ space: 10, footer: () => { this.favDetailFooter(); } }) {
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
                        entered: true,
                        onOpen: (v: VideoCardItem) => {
                          if (this.batchMode) {
                            this.toggleSelectAid(v.aid);
                          } else {
                            pushVideoFromCard(this.stack, v, this.items, idx);
                          }
                        }
                      })
                    }
                    .layoutWeight(1)

                    if (!this.batchMode) {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.trash'))
                          .fontSize(15)
                          .fontColor([Tokens.dim2])
                      }
                      .width(32)
                      .height(32)
                      .borderRadius(16)
                      .backgroundColor(Tokens.surface2)
                      .flexShrink(0)
                      .onClick(() => {
                        this.removeOne(item);
                      })
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
              }, (item: VideoCardItem) => item.id + '_' + this.batchMode + '_' + (this.selectedAids.indexOf(item.aid) >= 0 ? '1' : '0'))
            }
          }
          .lanes(resolveListColumns(this.winWidthVp, 720), 10)
          .contentStartOffset(this.favDetailContentTopPad())
          .layoutWeight(1)
          .width('100%')
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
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
            Text('批量移出')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.err)
              .onClick(() => { this.batchRemoveSelected(); })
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
      .backgroundColor(Tokens.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: this.favDetailTitleH() },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}


const MSG_TABS: SegmentOption[] = [
  { id: 'whisper', label: '私信' },
  { id: 'reply', label: '回复' },
  { id: 'at', label: '@我' },
  { id: 'like', label: '点赞' }
];

interface ResolvedMessageTarget {
  route: string; // 'player' | 'bangumi' | 'dynamic' | 'article' | 'comment_sheet' | 'none'
  bvid: string;
  aid: number;
  epId: number;
  seasonId: number;
  dynId: string;
  cvId: string;
  isOpus: boolean;
  commentJump: CommentJumpTarget | null;
}

function readUrlQueryParam(url: string, key: string): string {
  const qIdx: number = url.indexOf('?');
  if (qIdx < 0) {
    return '';
  }
  const hashIdx: number = url.indexOf('#', qIdx);
  const query: string = hashIdx >= 0 ? url.substring(qIdx + 1, hashIdx) : url.substring(qIdx + 1);
  if (query === '') {
    return '';
  }
  const pairs: string[] = query.split('&');
  for (let i = 0; i < pairs.length; i++) {
    const eq: number = pairs[i].indexOf('=');
    if (eq > 0 && pairs[i].substring(0, eq) === key) {
      const val: string = pairs[i].substring(eq + 1).trim();
      if (val !== '' && val !== '0') {
        return val;
      }
    }
  }
  return '';
}

function isPureDigits(s: string): boolean {
  return /^\d+$/.test(s) && s !== '0';
}

function resolveMessageTarget(m: MessageFeedItem, resolvedUrl: string = ''): ResolvedMessageTarget {
  const nativeUri: string = (m.nativeUri ?? '').trim();
  const webUri: string = resolvedUrl !== '' ? resolvedUrl.trim() : (m.uri ?? '').trim();
  const combined: string = nativeUri + ' ' + webUri;

  const qRoot: string = readUrlQueryParam(nativeUri, 'comment_root_id') || readUrlQueryParam(webUri, 'comment_root_id');
  const qSub: string = readUrlQueryParam(nativeUri, 'comment_secondary_id') || readUrlQueryParam(webUri, 'comment_secondary_id');
  const hashMatch = combined.match(/#reply(\d+)/i);
  const hashRpid: string = hashMatch !== null && hashMatch.length > 1 ? hashMatch[1] : '';

  let detailType: number = 0;
  let detailOid: string = '';
  let detailRoot: string = '';
  let detailSub: string = '';
  const detailMatch = nativeUri.match(/bilibili:\/\/comment\/detail\/(\d+)\/(\d+)\/(\d+)(?:\/(\d+))?/i);
  if (detailMatch !== null && detailMatch.length >= 4) {
    detailType = Number(detailMatch[1]);
    detailOid = detailMatch[2];
    detailRoot = detailMatch[3];
    detailSub = detailMatch.length > 4 && detailMatch[4] !== undefined ? detailMatch[4] : '';
  }

  const bizId: number = (m.businessId ?? 0) > 0 ? (m.businessId ?? 0) : detailType;
  const subId: string = (m.subjectId ?? '') !== '' ? (m.subjectId ?? '') : detailOid;

  let bvid: string = m.bvid.trim();
  if (bvid === '') {
    const bvMatch = combined.match(/BV1[0-9A-Za-z]{9}/);
    if (bvMatch !== null && bvMatch.length > 0) {
      bvid = bvMatch[0];
    }
  }
  let aid: number = 0;
  const avMatch = combined.match(/(?:\/video\/av|bilibili:\/\/video\/)(\d+)/i);
  if (avMatch !== null && avMatch.length > 1) {
    aid = Number(avMatch[1]);
  }
  if (aid <= 0 && bvid !== '') {
    aid = bvToAv(bvid);
  }
  if (aid <= 0 && bizId === 1 && isPureDigits(subId)) {
    const parsedAid: number = Number(subId);
    if (Number.isFinite(parsedAid) && parsedAid > 0) {
      aid = Math.floor(parsedAid);
    }
  }
  if (bvid === '' && aid > 0) {
    bvid = avToBv(aid);
  }

  let epId: number = 0;
  const epMatch = combined.match(/(?:\/bangumi\/play\/ep|bilibili:\/\/pgc\/season\/ep\/)(\d+)/i);
  if (epMatch !== null && epMatch.length > 1) {
    epId = Number(epMatch[1]);
  }
  let seasonId: number = 0;
  const ssMatch = combined.match(/(?:\/bangumi\/play\/ss|bilibili:\/\/pgc\/season\/)(\d+)/i);
  if (ssMatch !== null && ssMatch.length > 1) {
    seasonId = Number(ssMatch[1]);
  }

  let cvId: string = '';
  const cvMatch = combined.match(/(?:\/read\/cv|bilibili:\/\/article\/)(\d+)/i);
  if (cvMatch !== null && cvMatch.length > 1) {
    cvId = cvMatch[1];
  } else if (bizId === 12 && isPureDigits(subId)) {
    cvId = subId;
  }

  let opusId: string = '';
  const opusMatch = combined.match(/(?:\/opus\/|bilibili:\/\/opus\/detail\/)(\d+)/i);
  if (opusMatch !== null && opusMatch.length > 1) {
    opusId = opusMatch[1];
  }

  let dynId: string = '';
  const dynMatch = combined.match(/(?:t\.bilibili\.com\/|m\.bilibili\.com\/dynamic\/|bilibili:\/\/following\/detail\/)(\d+)/i);
  if (dynMatch !== null && dynMatch.length > 1) {
    dynId = dynMatch[1];
  } else if (opusId !== '' && bizId !== 12) {
    dynId = opusId;
  } else if (bizId === 17 && isPureDigits(subId)) {
    dynId = subId;
  }

  const isCommentNotice: boolean = m.kind === 'reply' ||
    (m.itemType ?? '') === 'reply' ||
    (m.rootId ?? '') !== '' ||
    (m.sourceId ?? '') !== '' ||
    qRoot !== '' ||
    qSub !== '' ||
    hashRpid !== '' ||
    detailRoot !== '';

  let commentJump: CommentJumpTarget | null = null;
  if (isCommentNotice) {
    let cType: number = bizId;
    if (cType <= 0) {
      if (epId > 0 || seasonId > 0 || bvid !== '' || aid > 0) {
        cType = 1;
      } else if (cvId !== '') {
        cType = 12;
      } else if (dynId !== '') {
        cType = 17;
      }
    }
    let cOid: string = subId;
    if (cOid === '') {
      if (aid > 0) {
        cOid = String(aid);
      } else if (cvId !== '') {
        cOid = cvId;
      } else if (dynId !== '') {
        cOid = dynId;
      }
    }
    let rootId: string = '';
    let targetRpid: string = '';
    if (m.kind === 'like') {
      const rawRoot: string = (m.rootId ?? '') || qRoot || detailRoot;
      const rawSub: string = qSub || detailSub || (m.itemId ?? '') || hashRpid;
      if (rawRoot !== '') {
        rootId = rawRoot;
        targetRpid = rawSub !== '' ? rawSub : rawRoot;
      } else if (rawSub !== '') {
        rootId = rawSub;
        targetRpid = rawSub;
      }
    } else {
      const rawRoot: string = (m.rootId ?? '') || qRoot || detailRoot;
      const rawSource: string = (m.sourceId ?? '') || qSub || detailSub || hashRpid;
      if (rawRoot !== '') {
        rootId = rawRoot;
        targetRpid = rawSource !== '' ? rawSource : rawRoot;
      } else if (rawSource !== '') {
        rootId = rawSource;
        targetRpid = rawSource;
      } else if ((m.targetId ?? '') !== '') {
        rootId = m.targetId ?? '';
        targetRpid = rootId;
      }
    }
    if (rootId !== '' || targetRpid !== '') {
      commentJump = {
        oid: cOid,
        type: cType,
        rootId: rootId !== '' ? rootId : targetRpid,
        targetRpid: targetRpid !== '' ? targetRpid : rootId,
        autoReply: m.kind !== 'like',
        hintUserName: m.userName,
        hintContent: m.summary,
        hintUserMid: m.userMid,
        hintUserAvatar: m.userAvatar
      };
    }
  }

  let route: string = 'none';
  let isOpus: boolean = false;
  if (epId > 0 || seasonId > 0) {
    route = 'bangumi';
  } else if (bvid !== '' || aid > 0) {
    route = 'player';
  } else if (cvId !== '') {
    route = 'article';
  } else if (opusId !== '' && bizId === 12) {
    route = 'article';
    cvId = opusId;
    isOpus = true;
  } else if (dynId !== '') {
    route = 'dynamic';
  } else if (commentJump !== null && commentJump.oid !== '' && commentJump.type > 0) {
    route = 'comment_sheet';
  }

  return {
    route: route,
    bvid: bvid,
    aid: aid,
    epId: epId,
    seasonId: seasonId,
    dynId: dynId,
    cvId: cvId,
    isOpus: isOpus,
    commentJump: commentJump
  };
}

/** 统一消息中心页（含完整私信会话列表 + 回复 / @我 / 点赞，支持评论直达、快捷回复与长按操作菜单，对齐 PiliNara） */
@Component
export struct MessagesPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('commentEnterToSend') commentEnterToSend: boolean = PrefsStore.settings().commentEnterToSend;
  @StorageLink('msgUnreadWhisper') unreadWhisper: number = 0;
  @StorageLink('msgUnreadReply') unreadReply: number = 0;
  @StorageLink('msgUnreadAt') unreadAt: number = 0;
  @StorageLink('msgUnreadLike') unreadLike: number = 0;
  @StorageLink('mineUnreadMsg') mineUnreadMsg: number = 0;

  @State private tab: string = 'whisper';
  @State private tabDragProgress: number = -1;
  @State private readFeedRev: number = 0;
  @State private sessions: WhisperSessionItem[] = [];
  @State private replyList: MessageFeedItem[] = [];
  @State private atList: MessageFeedItem[] = [];
  @State private likeList: MessageFeedItem[] = [];
  @State private loadingWhisper: boolean = true;
  @State private loadingReply: boolean = false;
  @State private loadingAt: boolean = false;
  @State private loadingLike: boolean = false;
  @State private refreshingWhisper: boolean = false;
  @State private refreshingReply: boolean = false;
  @State private refreshingAt: boolean = false;
  @State private refreshingLike: boolean = false;
  @State private actionSheetOpen: boolean = false;
  @State private actionSession: WhisperSessionItem | null = null;
  @State private actionFeed: MessageFeedItem | null = null;
  @State private actionBusy: boolean = false;
  @State private isLoggedIn: boolean = false;
  @State private markingAllRead: boolean = false;
  @State private unreadSysMsg: number = 0;
  @State private hiddenWhisperUnread: number = 0;
  @State private clearingHiddenWhisper: boolean = false;

  private tabSwiperCtrl: SwiperController = new SwiperController();
  private tabSwiperInitIdx: number = 0;
  private loadedTabs: Set<string> = new Set<string>();
  private loadingTabs: Set<string> = new Set<string>();
  private loadSeqs: Map<string, number> = new Map<string, number>();
  private swiperDragging: boolean = false;
  private gestureSwipeActive: boolean = false;
  private lastSwipeEndAt: number = 0;
  private lastDragProg: number = -1;
  private programmaticTargetIdx: number = -1;
  private programmaticTimer: number = -1;
  private dragGuardTimer: number = -1;
  private lastLoggedIn: boolean = false;
  private suppressClickUntilMs: number = 0;
  private readFeedItemIds: Set<string> = new Set<string>();
  private visitedFeedTabs: Set<string> = new Set<string>();
  private unreadFetchSeq: number = 0;
  private lastUnreadRefreshAt: number = 0;
  private lastServerWhisperUnread: number = 0;
  private serverWhisperFetched: boolean = false;

  // 快捷评论楼层查看与回复半模态（供“快捷回复”或无独立正文页的评论通知兜底使用）
  @State private threadSheetOpen: boolean = false;
  @State private threadLoading: boolean = false;
  @State private threadError: string = '';
  @State private threadRoot: CommentItem | null = null;
  @State private threadReplies: CommentItem[] = [];
  @State private threadLoadingMore: boolean = false;
  @State private threadHasMore: boolean = false;
  @State private threadHighlightRpid: string = '';
  @State private threadReplyTarget: CommentItem | null = null;
  @State private threadDraft: string = '';
  @State private threadPics: UploadedDynPic[] = [];
  @State private threadUploading: boolean = false;
  @State private threadEmoteOpen: boolean = false;
  @State private threadSourceMsg: MessageFeedItem | null = null;
  private threadPage: number = 1;
  private threadReqSeq: number = 0;
  private threadScroller: Scroller = new Scroller();
  private pageDisposed: boolean = false;
  @State private hdrEntered: boolean = true;
  private sweepTimer: number = -1;

  aboutToAppear(): void {
    this.lastLoggedIn = BiliHttp.hasLoginCookie();
    this.isLoggedIn = this.lastLoggedIn;
    this.tabSwiperInitIdx = this.tabIndexOf(this.tab);
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.sweepTimer = setTimeout(() => {
        this.sweepTimer = -1;
        this.hdrEntered = true;
      }, 24);
    } else {
      this.hdrEntered = true;
    }
    void this.refreshUnreadCounts();
    this.ensureTabLoaded(this.tab);
  }

  private totalUnreadCount(): number {
    return Math.max(0, this.unreadWhisper) +
      Math.max(0, this.unreadReply) +
      Math.max(0, this.unreadAt) +
      Math.max(0, this.unreadLike);
  }

  private syncMineUnreadTotal(): void {
    const total: number = this.totalUnreadCount();
    this.mineUnreadMsg = total;
    AppStorage.setOrCreate('mineUnreadMsg', total);
  }

  private resetLocalUnread(): void {
    this.unreadWhisper = 0;
    this.unreadReply = 0;
    this.unreadAt = 0;
    this.unreadLike = 0;
    this.unreadSysMsg = 0;
    this.hiddenWhisperUnread = 0;
    this.lastServerWhisperUnread = 0;
    AppStorage.setOrCreate('msgUnreadWhisper', 0);
    AppStorage.setOrCreate('msgUnreadReply', 0);
    AppStorage.setOrCreate('msgUnreadAt', 0);
    AppStorage.setOrCreate('msgUnreadLike', 0);
    this.syncMineUnreadTotal();
  }

  private hasLocalUnreadFeedDots(): boolean {
    const lists: MessageFeedItem[][] = [this.replyList, this.atList, this.likeList];
    for (let i = 0; i < lists.length; i++) {
      const arr: MessageFeedItem[] = lists[i];
      for (let j = 0; j < arr.length; j++) {
        if (arr[j].isUnread === true && !this.readFeedItemIds.has(arr[j].id)) {
          return true;
        }
      }
    }
    return false;
  }

  private clearAllLocalFeedDots(): void {
    let changed: boolean = false;
    const lists: MessageFeedItem[][] = [this.replyList, this.atList, this.likeList];
    for (let i = 0; i < lists.length; i++) {
      const arr: MessageFeedItem[] = lists[i];
      for (let j = 0; j < arr.length; j++) {
        if (arr[j].isUnread === true && !this.readFeedItemIds.has(arr[j].id)) {
          this.readFeedItemIds.add(arr[j].id);
          changed = true;
        }
      }
    }
    if (changed) {
      this.readFeedRev += 1;
    }
  }

  private unreadHeaderSubtitle(): string {
    if (!this.isLoggedIn) {
      return '';
    }
    const total: number = this.totalUnreadCount();
    if (total <= 0) {
      return '';
    }
    return (total > 99 ? '99+' : String(total)) + ' 条未读';
  }

  private markAllReadLabel(): string {
    return this.markingAllRead ? '处理中...' : '全部已读';
  }

  private hasMarkAllReadAccent(): boolean {
    if (!this.isLoggedIn || this.markingAllRead) {
      return false;
    }
    if (this.totalUnreadCount() > 0 || this.unreadSysMsg > 0) {
      return true;
    }
    return this.readFeedRev >= 0 && this.hasLocalUnreadFeedDots();
  }

  private getTabUnread(kind: string): number {
    if (kind === 'whisper') {
      return this.unreadWhisper;
    }
    if (kind === 'reply') {
      return this.unreadReply;
    }
    if (kind === 'at') {
      return this.unreadAt;
    }
    if (kind === 'like') {
      return this.unreadLike;
    }
    return 0;
  }

  private setTabUnread(kind: string, val: number): void {
    const clean: number = Math.max(0, Math.floor(val));
    if (kind === 'whisper') {
      this.unreadWhisper = clean;
      AppStorage.setOrCreate('msgUnreadWhisper', clean);
    } else if (kind === 'reply') {
      this.unreadReply = clean;
      AppStorage.setOrCreate('msgUnreadReply', clean);
    } else if (kind === 'at') {
      this.unreadAt = clean;
      AppStorage.setOrCreate('msgUnreadAt', clean);
    } else if (kind === 'like') {
      this.unreadLike = clean;
      AppStorage.setOrCreate('msgUnreadLike', clean);
    }
    this.syncMineUnreadTotal();
  }

  private visibleWhisperUnreadSum(items: WhisperSessionItem[]): number {
    let sum: number = 0;
    for (let i = 0; i < items.length; i++) {
      if (items[i].unreadCount > 0) {
        sum += Math.floor(items[i].unreadCount);
      }
    }
    return sum;
  }

  private syncWhisperUnreadFromSessions(items: WhisperSessionItem[], fromUserAction: boolean = false): void {
    const visibleSum: number = this.visibleWhisperUnreadSum(items);
    const prevWhisper: number = this.unreadWhisper;
    const totalWhisper: number = visibleSum + (fromUserAction ? 0 : this.hiddenWhisperUnread);
    if (fromUserAction && totalWhisper === 0) {
      this.hiddenWhisperUnread = 0;
      const clearedBaseline: number = Math.max(this.lastServerWhisperUnread, prevWhisper);
      BiliUserApi.markMessageUnreadKindCleared('whisper', clearedBaseline);
      this.lastServerWhisperUnread = 0;
    }
    this.unreadWhisper = totalWhisper;
    AppStorage.setOrCreate('msgUnreadWhisper', totalWhisper);
    this.syncMineUnreadTotal();
  }

  private async handleClearHiddenWhisperUnread(): Promise<void> {
    if (this.clearingHiddenWhisper || this.markingAllRead || this.actionBusy) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    this.clearingHiddenWhisper = true;
    Haptics.confirm();
    try {
      const targets: UnreadWhisperTarget[] = await BiliUserApi.fetchUnreadWhisperTargets();
      const batchSize: number = 4;
      for (let i = 0; i < targets.length; i += batchSize) {
        const batch: UnreadWhisperTarget[] = targets.slice(i, i + batchSize);
        await Promise.all(
          batch.map((t: UnreadWhisperTarget) => BiliUserApi.ackWhisperSession(t.talkerId, t.maxSeqno, t.sessionType))
        );
      }
      if (!this.pageDisposed) {
        const clearedBaseline: number = Math.max(this.lastServerWhisperUnread, this.unreadWhisper);
        this.hiddenWhisperUnread = 0;
        if (this.visibleWhisperUnreadSum(this.sessions) === 0) {
          BiliUserApi.markMessageUnreadKindCleared('whisper', clearedBaseline);
          this.lastServerWhisperUnread = 0;
        }
        this.syncWhisperUnreadFromSessions(this.sessions, this.visibleWhisperUnreadSum(this.sessions) === 0);
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
        Haptics.success();
        Toast.ok('已标记私信未读为已读');
      }
    } finally {
      if (!this.pageDisposed) {
        this.clearingHiddenWhisper = false;
      }
    }
  }

  private clearFeedTabUnread(kind: string, clearedHint: number = 0): number {
    if (kind !== 'reply' && kind !== 'at' && kind !== 'like') {
      return 0;
    }
    const prev: number = this.getTabUnread(kind);
    const baseline: number = Math.max(prev, Math.floor(clearedHint));
    this.visitedFeedTabs.add(kind);
    if (baseline > 0) {
      BiliUserApi.markMessageUnreadKindCleared(kind, baseline);
    }
    if (prev > 0) {
      this.setTabUnread(kind, 0);
    }
    return prev;
  }

  private markFeedItemRead(m: MessageFeedItem): void {
    if (m.isUnread === true && !this.readFeedItemIds.has(m.id)) {
      this.readFeedItemIds.add(m.id);
      this.readFeedRev += 1;
    }
  }

  private async refreshUnreadCounts(): Promise<void> {
    const seq: number = ++this.unreadFetchSeq;
    this.lastUnreadRefreshAt = Date.now();
    if (!BiliHttp.hasLoginCookie()) {
      this.resetLocalUnread();
      return;
    }
    const bd: MessageUnreadBreakdown = await BiliUserApi.fetchMessageUnreadBreakdown();
    if (this.pageDisposed || seq !== this.unreadFetchSeq || this.markingAllRead) {
      return;
    }
    if (bd.whisperOk) {
      this.serverWhisperFetched = true;
      this.lastServerWhisperUnread = bd.whisper;
      if (!this.loadedTabs.has('whisper')) {
        this.unreadWhisper = bd.whisper;
        AppStorage.setOrCreate('msgUnreadWhisper', bd.whisper);
      } else {
        const visibleSum: number = this.visibleWhisperUnreadSum(this.sessions);
        this.hiddenWhisperUnread = Math.max(0, bd.whisper - visibleSum);
        const nextWhisper: number = visibleSum + this.hiddenWhisperUnread;
        this.unreadWhisper = nextWhisper;
        AppStorage.setOrCreate('msgUnreadWhisper', nextWhisper);
      }
    }
    if (bd.feedOk) {
      const nextReply: number = this.visitedFeedTabs.has('reply') ? 0 : bd.reply;
      const nextAt: number = this.visitedFeedTabs.has('at') ? 0 : bd.at;
      const nextLike: number = this.visitedFeedTabs.has('like') ? 0 : bd.like;
      this.unreadReply = nextReply;
      this.unreadAt = nextAt;
      this.unreadLike = nextLike;
      this.unreadSysMsg = bd.sysMsg;
      AppStorage.setOrCreate('msgUnreadReply', nextReply);
      AppStorage.setOrCreate('msgUnreadAt', nextAt);
      AppStorage.setOrCreate('msgUnreadLike', nextLike);
    }
    if (bd.feedOk || bd.whisperOk) {
      this.syncMineUnreadTotal();
    }
  }

  private activateTab(kind: string): void {
    if (kind === 'reply' || kind === 'at' || kind === 'like') {
      const prevUnread: number = this.getTabUnread(kind);
      if (prevUnread > 0) {
        void this.loadTab(kind, false, false, prevUnread);
        return;
      }
    }
    this.ensureTabLoaded(kind);
  }

  aboutToDisappear(): void {
    this.syncMineUnreadTotal();
    this.pageDisposed = true;
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
    this.clearProgrammaticTimer();
    this.clearDragGuardTimer();
  }

  private tabIndexOf(id: string): number {
    for (let i = 0; i < MSG_TABS.length; i++) {
      if (MSG_TABS[i].id === id) {
        return i;
      }
    }
    return 0;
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
    if (this.tabDragProgress >= 0) {
      this.tabDragProgress = -1;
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
    return this.swiperDragging || (Date.now() - this.lastSwipeEndAt) < 180;
  }

  private setTabLoading(kind: string, val: boolean): void {
    if (kind === 'whisper') {
      this.loadingWhisper = val;
    } else if (kind === 'reply') {
      this.loadingReply = val;
    } else if (kind === 'at') {
      this.loadingAt = val;
    } else {
      this.loadingLike = val;
    }
  }

  private setTabRefreshing(kind: string, val: boolean): void {
    if (kind === 'whisper') {
      this.refreshingWhisper = val;
    } else if (kind === 'reply') {
      this.refreshingReply = val;
    } else if (kind === 'at') {
      this.refreshingAt = val;
    } else {
      this.refreshingLike = val;
    }
  }

  private hasTabData(kind: string): boolean {
    if (kind === 'whisper') {
      return this.sessions.length > 0;
    }
    if (kind === 'reply') {
      return this.replyList.length > 0;
    }
    if (kind === 'at') {
      return this.atList.length > 0;
    }
    return this.likeList.length > 0;
  }

  private ensureTabLoaded(kind: string): void {
    if (this.loadedTabs.has(kind) || this.loadingTabs.has(kind)) {
      return;
    }
    void this.loadTab(kind, false);
  }

  private async loadTab(kind: string, isPullRefresh: boolean, silent: boolean = false, expectedUnread: number = 0): Promise<void> {
    const seq: number = (this.loadSeqs.get(kind) ?? 0) + 1;
    this.loadSeqs.set(kind, seq);
    this.loadingTabs.add(kind);
    if (isPullRefresh) {
      this.setTabRefreshing(kind, true);
    } else if (!silent && !this.hasTabData(kind)) {
      this.setTabLoading(kind, true);
    }

    if (!BiliHttp.hasLoginCookie()) {
      if (kind === 'whisper') {
        this.sessions = [];
      } else if (kind === 'reply') {
        this.replyList = [];
      } else if (kind === 'at') {
        this.atList = [];
      } else {
        this.likeList = [];
      }
      this.loadedTabs.add(kind);
      this.loadingTabs.delete(kind);
      this.setTabLoading(kind, false);
      this.setTabRefreshing(kind, false);
      return;
    }

    try {
      if (kind === 'whisper') {
        const res: WhisperSessionsResult = await BiliUserApi.fetchWhisperSessionsResult();
        if (this.pageDisposed || (this.loadSeqs.get(kind) ?? 0) !== seq) {
          return;
        }
        if (res.ok) {
          this.sessions = res.items;
          const visibleSum: number = this.visibleWhisperUnreadSum(res.items);
          const expectedWhisper: number = this.serverWhisperFetched ? this.lastServerWhisperUnread : this.unreadWhisper;
          this.hiddenWhisperUnread = Math.max(0, expectedWhisper - visibleSum);
          this.syncWhisperUnreadFromSessions(res.items, false);
        }
      } else {
        const unreadHint: number = expectedUnread > 0 ? expectedUnread : this.getTabUnread(kind);
        const page: MessageFeedFetchResult = await BiliUserApi.fetchMessagesWithStatus(kind);
        if (this.pageDisposed || (this.loadSeqs.get(kind) ?? 0) !== seq) {
          return;
        }
        if (page.ok) {
          const items: MessageFeedItem[] = page.items;
          let marked: number = 0;
          if (items.length > 0) {
            if (kind === 'like' && page.latestCount > 0) {
              const cap: number = Math.min(items.length, page.latestCount);
              for (let i = 0; i < cap; i++) {
                items[i].isUnread = true;
                marked += 1;
              }
            } else if (page.lastViewAt > 0) {
              for (let i = 0; i < items.length; i++) {
                if (items[i].timeSec > page.lastViewAt) {
                  items[i].isUnread = true;
                  marked += 1;
                }
              }
            }
            if (marked === 0 && unreadHint > 0) {
              const cap: number = Math.min(items.length, unreadHint);
              for (let i = 0; i < cap; i++) {
                items[i].isUnread = true;
                marked += 1;
              }
            }
          }
          if (kind === 'reply') {
            this.replyList = items;
          } else if (kind === 'at') {
            this.atList = items;
          } else {
            this.likeList = items;
          }
          this.clearFeedTabUnread(kind, Math.max(unreadHint, marked));
        }
      }
      this.loadedTabs.add(kind);
      if (isPullRefresh) {
        void this.refreshUnreadCounts();
      }
    } finally {
      if (!this.pageDisposed && (this.loadSeqs.get(kind) ?? 0) === seq) {
        this.loadingTabs.delete(kind);
        this.setTabLoading(kind, false);
        this.setTabRefreshing(kind, false);
      }
    }
  }

  private commitSwiperTarget(targetIdx: number, playHaptic: boolean): void {
    if (targetIdx < 0 || targetIdx >= MSG_TABS.length) {
      return;
    }
    this.tabSwiperInitIdx = targetIdx;
    const nextId: string = MSG_TABS[targetIdx].id;
    if (this.tab !== nextId) {
      if (playHaptic) {
        Haptics.tick();
      }
      this.tab = nextId;
    }
    this.activateTab(nextId);
  }

  private selectTabProgrammatically(nextId: string): void {
    const targetIdx: number = this.tabIndexOf(nextId);
    const resolvedId: string = MSG_TABS[targetIdx].id;
    const curIdx: number = this.tabIndexOf(this.tab);

    if (this.tab === resolvedId) {
      if (resolvedId !== 'whisper' && this.getTabUnread(resolvedId) > 0) {
        this.activateTab(resolvedId);
      }
      return;
    }

    this.resetDragProgress();
    this.swiperDragging = false;
    this.gestureSwipeActive = false;
    this.tab = resolvedId;
    this.tabSwiperInitIdx = targetIdx;
    this.activateTab(resolvedId);

    this.clearProgrammaticTimer();
    this.programmaticTargetIdx = targetIdx;
    this.programmaticTimer = setTimeout(() => {
      this.programmaticTimer = -1;
      this.programmaticTargetIdx = -1;
    }, 450);

    try {
      const animMode: SwiperAnimationMode = Math.abs(targetIdx - curIdx) > 1
        ? SwiperAnimationMode.FAST_ANIMATION
        : SwiperAnimationMode.DEFAULT_ANIMATION;
      this.tabSwiperCtrl.changeIndex(targetIdx, animMode);
    } catch (_e) {
    }
  }

  private messageActionLabel(m: MessageFeedItem): string {
    if (m.kind === 'reply') {
      return '回复了你';
    }
    if (m.kind === 'at') {
      return '@了你';
    }
    const cnt: number = m.likeCounts ?? 0;
    if (cnt > 1) {
      return '等' + String(cnt) + '人赞了';
    }
    return '赞了你';
  }

  private messageJumpHint(m: MessageFeedItem): string {
    const resolved: ResolvedMessageTarget = resolveMessageTarget(m);
    if (resolved.commentJump !== null) {
      return m.kind === 'like' ? '查看评论' : '跳转评论并回复';
    }
    if (resolved.route === 'player' || resolved.route === 'bangumi') {
      return '查看视频';
    }
    if (resolved.route === 'dynamic') {
      return '查看动态';
    }
    if (resolved.route === 'article') {
      return '查看专栏';
    }
    return '';
  }

  private canQuickReply(m: MessageFeedItem): boolean {
    if (m.kind === 'like') {
      return false;
    }
    const resolved: ResolvedMessageTarget = resolveMessageTarget(m);
    return resolved.commentJump !== null &&
      resolved.commentJump.oid !== '' &&
      resolved.commentJump.type > 0 &&
      resolved.commentJump.rootId !== '';
  }

  private navigateByResolved(m: MessageFeedItem, res: ResolvedMessageTarget): boolean {
    if (res.route === 'bangumi') {
      HeroTransition.clearPendingPlayerSource();
      PlayPreloadCache.warmBangumi(res.seasonId, res.epId, false);
      const bp: PlayerRouteParam = {
        bvid: res.bvid,
        aid: res.aid,
        cid: 0,
        title: m.targetTitle !== '' ? m.targetTitle : (res.epId > 0 ? ('番剧 ep' + res.epId) : ('番剧 ss' + res.seasonId)),
        cover: m.targetCover,
        ownerName: '',
        ownerMid: 0,
        ownerFace: '',
        duration: 0,
        isBangumi: true,
        seasonId: res.seasonId > 0 ? res.seasonId : undefined,
        epId: res.epId > 0 ? res.epId : undefined,
        initialTab: res.commentJump !== null ? 'comments' : undefined,
        commentJump: res.commentJump !== null ? res.commentJump : undefined
      };
      this.stack.pushPathByName('player', bp);
      return true;
    }
    if (res.route === 'player') {
      HeroTransition.clearPendingPlayerSource();
      if (res.bvid !== '') {
        PlayPreloadCache.warmVideo(res.bvid, 0);
      }
      const vp: PlayerRouteParam = {
        bvid: res.bvid,
        aid: res.aid,
        cid: 0,
        title: m.targetTitle !== '' ? m.targetTitle : (res.bvid !== '' ? res.bvid : ('av' + res.aid)),
        cover: m.targetCover,
        ownerName: '',
        ownerMid: 0,
        ownerFace: '',
        duration: 0,
        initialTab: res.commentJump !== null ? 'comments' : undefined,
        commentJump: res.commentJump !== null ? res.commentJump : undefined
      };
      this.stack.pushPathByName('player', vp);
      return true;
    }
    if (res.route === 'article') {
      const ap: ArticleDetailRouteParam = {
        id: res.cvId,
        isOpus: res.isOpus,
        title: m.targetTitle,
        cover: m.targetCover,
        commentJump: res.commentJump !== null ? res.commentJump : undefined
      };
      this.stack.pushPathByName('article_detail', ap);
      return true;
    }
    if (res.route === 'dynamic') {
      const seedDyn: DynamicFeedItem = {
        id: res.dynId,
        type: '',
        authorMid: 0,
        authorName: '',
        authorFace: '',
        pubTime: '',
        pubAction: '',
        text: m.targetTitle,
        images: [],
        videoBvid: '',
        videoAid: 0,
        videoTitle: '',
        videoCover: '',
        videoDurationText: '',
        videoPlayText: '',
        likeCount: 0,
        commentCount: 0,
        forwardCount: 0,
        isLiked: false,
        commentOid: res.commentJump !== null ? res.commentJump.oid : '',
        commentType: res.commentJump !== null && res.commentJump.type > 0
          ? res.commentJump.type
          : ((m.businessId ?? 0) > 0 ? (m.businessId ?? 17) : 17),
        origAuthorName: '',
        origText: '',
        origVideoBvid: '',
        origVideoTitle: '',
        origVideoCover: ''
      };
      const dp: DynamicDetailRouteParam = {
        item: seedDyn,
        focusComment: res.commentJump !== null,
        commentJump: res.commentJump !== null ? res.commentJump : undefined
      };
      this.stack.pushPathByName('dynamic_detail', dp);
      return true;
    }
    if (res.route === 'comment_sheet' && res.commentJump !== null) {
      this.openQuickCommentDrawer(m, res.commentJump);
      return true;
    }
    return false;
  }

  private async handleMessageClick(m: MessageFeedItem): Promise<void> {
    Haptics.tap();
    this.markFeedItemRead(m);
    let res: ResolvedMessageTarget = resolveMessageTarget(m);
    if (this.navigateByResolved(m, res)) {
      return;
    }
    const rawUri: string = (m.uri ?? '').trim();
    if (rawUri !== '' && /(?:b23\.tv|b22\.top)/i.test(rawUri)) {
      Toast.info('正在解析目标链接...');
      const resolvedUrl: string = await BiliHttp.resolveRedirectUrl(rawUri);
      if (this.pageDisposed) {
        return;
      }
      if (resolvedUrl !== '') {
        res = resolveMessageTarget(m, resolvedUrl);
        if (this.navigateByResolved(m, res)) {
          return;
        }
      }
    }
    if (res.commentJump !== null && res.commentJump.oid !== '' && res.commentJump.type > 0) {
      this.openQuickCommentDrawer(m, res.commentJump);
      return;
    }
    Toast.info('该通知暂不支持直接跳转原内容');
  }

  private openQuickCommentDrawer(m: MessageFeedItem, jump: CommentJumpTarget): void {
    const seq: number = ++this.threadReqSeq;
    this.threadSourceMsg = m;
    this.threadRoot = null;
    this.threadReplies = [];
    this.threadError = '';
    this.threadLoading = true;
    this.threadLoadingMore = false;
    this.threadHasMore = false;
    this.threadPage = 1;
    this.threadHighlightRpid = jump.targetRpid !== '' ? jump.targetRpid : jump.rootId;
    this.threadReplyTarget = null;
    this.threadDraft = '';
    this.threadPics = [];
    this.threadUploading = false;
    this.threadEmoteOpen = false;
    this.threadSheetOpen = true;
    void BiliVideoApi.fetchCommentThread(jump.oid, jump.type, jump.rootId, jump.targetRpid).then((tr: CommentThreadResult) => {
      if (this.pageDisposed || seq !== this.threadReqSeq) {
        return;
      }
      this.threadLoading = false;
      if (!tr.ok || tr.root === null) {
        this.threadError = tr.errorMsg !== '' ? tr.errorMsg : '未找到对应评论，可能已被删除';
        return;
      }
      this.threadRoot = tr.root;
      this.threadReplies = tr.replies;
      this.threadHasMore = tr.hasMore;
      let matchedIdx: number = -1;
      let matchedSub: CommentItem | null = null;
      if (this.threadHighlightRpid !== '' && this.threadHighlightRpid !== tr.root.rpid) {
        for (let i = 0; i < tr.replies.length; i++) {
          if (tr.replies[i].rpid === this.threadHighlightRpid) {
            matchedIdx = i;
            matchedSub = tr.replies[i];
            break;
          }
        }
      }
      this.threadReplyTarget = (matchedSub !== null && jump.autoReply !== false) ? matchedSub : null;
      if (matchedIdx >= 0) {
        const targetIdx: number = matchedIdx + 1;
        setTimeout(() => {
          if (!this.pageDisposed && this.threadSheetOpen) {
            try {
              this.threadScroller.scrollToIndex(targetIdx, true, ScrollAlign.CENTER);
            } catch (_e) {
            }
          }
        }, 150);
      }
    });
  }

  private async loadMoreThreadReplies(): Promise<void> {
    if (this.threadRoot === null || this.threadLoading || this.threadLoadingMore || !this.threadHasMore) {
      return;
    }
    const root: CommentItem = this.threadRoot;
    this.threadLoadingMore = true;
    const nextPage: number = this.threadPage + 1;
    const more: CommentItem[] = await BiliVideoApi.fetchSubComments(root.oid, root.type, root.rpid, nextPage);
    if (!this.pageDisposed && this.threadRoot !== null && this.threadRoot.rpid === root.rpid) {
      if (more.length > 0) {
        const seen: Set<string> = new Set<string>();
        for (let i = 0; i < this.threadReplies.length; i++) {
          seen.add(this.threadReplies[i].rpid);
        }
        const merged: CommentItem[] = this.threadReplies.slice();
        let added: number = 0;
        for (let i = 0; i < more.length; i++) {
          if (!seen.has(more[i].rpid)) {
            seen.add(more[i].rpid);
            merged.push(more[i]);
            added += 1;
          }
        }
        this.threadReplies = merged;
        this.threadPage = nextPage;
        this.threadHasMore = added > 0 && more.length >= 10;
      } else {
        this.threadHasMore = false;
      }
    }
    this.threadLoadingMore = false;
  }

  private toggleThreadRootLike(): void {
    if (this.threadRoot === null) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再点赞');
      return;
    }
    const c: CommentItem = this.threadRoot;
    const nextLiked: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLiked).then((ok: boolean) => {
      if (ok && !this.pageDisposed) {
        if (this.threadRoot !== null && this.threadRoot.rpid === c.rpid) {
          const cur: CommentItem = this.threadRoot;
          const delta: number = (cur.isLiked === nextLiked) ? 0 : (nextLiked ? 1 : -1);
          this.threadRoot = {
            rpid: cur.rpid, oid: cur.oid, type: cur.type, mid: cur.mid, uname: cur.uname,
            avatar: cur.avatar, level: cur.level, content: cur.content,
            likeCount: Math.max(0, cur.likeCount + delta),
            replyCount: cur.replyCount, isLiked: nextLiked, isDisliked: nextLiked ? false : cur.isDisliked,
            ctime: cur.ctime, location: cur.location, isTop: cur.isTop, isUpOwner: cur.isUpOwner,
            subReplies: cur.subReplies, isGoods: cur.isGoods, images: cur.images, jumpLinks: cur.jumpLinks,
            upLiked: cur.upLiked, upReplied: cur.upReplied,
            sign: cur.sign, vipStatus: cur.vipStatus, officialVerify: cur.officialVerify,
            aiBotScore: cur.aiBotScore, aiBotReason: cur.aiBotReason, aiBotRuleHit: cur.aiBotRuleHit,
            rootRpid: cur.rootRpid, parentRpid: cur.parentRpid, dialogRpid: cur.dialogRpid
          };
        }
      } else if (!ok) {
        Toast.err('点赞失败，请稍后重试');
      }
    });
  }

  private toggleThreadReplyLike(c: CommentItem, idx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再点赞');
      return;
    }
    const nextLiked: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLiked).then((ok: boolean) => {
      if (ok && !this.pageDisposed) {
        const cloned: CommentItem[] = this.threadReplies.slice();
        if (idx >= 0 && idx < cloned.length) {
          const cur: CommentItem = cloned[idx];
          cloned[idx] = {
            rpid: cur.rpid, oid: cur.oid, type: cur.type, mid: cur.mid, uname: cur.uname,
            avatar: cur.avatar, level: cur.level, content: cur.content,
            likeCount: Math.max(0, cur.likeCount + (nextLiked ? 1 : -1)),
            replyCount: cur.replyCount, isLiked: nextLiked, isDisliked: nextLiked ? false : cur.isDisliked,
            ctime: cur.ctime, location: cur.location, isTop: cur.isTop, isUpOwner: cur.isUpOwner,
            subReplies: cur.subReplies, isGoods: cur.isGoods, images: cur.images, jumpLinks: cur.jumpLinks,
            upLiked: cur.upLiked, upReplied: cur.upReplied,
            sign: cur.sign, vipStatus: cur.vipStatus, officialVerify: cur.officialVerify,
            aiBotScore: cur.aiBotScore, aiBotReason: cur.aiBotReason, aiBotRuleHit: cur.aiBotRuleHit
          };
          this.threadReplies = cloned;
        }
      } else {
        Toast.err('点赞失败，请稍后重试');
      }
    });
  }

  private async pickThreadPics(): Promise<void> {
    if (this.threadUploading) {
      return;
    }
    const next: UploadedDynPic[] | null = await pickAndUploadCommentPics(
      this.threadPics,
      9,
      (u: boolean) => { this.threadUploading = u; }
    );
    if (next !== null) {
      this.threadPics = next;
    }
  }

  private submitThreadReply(): void {
    const raw: string = this.threadDraft.trim();
    if ((raw === '' && this.threadPics.length === 0) || this.threadRoot === null) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可回复评论');
      return;
    }
    if (this.threadUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const root: CommentItem = this.threadRoot;
    const childTarget: CommentItem | null = this.threadReplyTarget;
    const textPart: string = raw !== '' ? raw : '[图片]';
    const finalMsg: string = childTarget !== null ? ('回复 @' + childTarget.uname + ' :' + textPart) : textPart;
    const parentId: string = childTarget !== null ? childTarget.rpid : root.rpid;
    const pics: UploadedDynPic[] = this.threadPics.slice();
    Haptics.confirm();
    void BiliVideoApi.postComment(root.oid, root.type, finalMsg, root.rpid, parentId, pics).then((ok: boolean) => {
      if (this.pageDisposed) {
        return;
      }
      if (ok) {
        this.threadDraft = '';
        this.threadPics = [];
        this.threadReplyTarget = null;
        this.threadEmoteOpen = false;
        Haptics.success();
        Toast.ok(pics.length > 0 ? '带图回复已发送' : '回复已发送');
        void BiliVideoApi.fetchSubComments(root.oid, root.type, root.rpid, 1).then((list: CommentItem[]) => {
          if (!this.pageDisposed && this.threadRoot !== null && this.threadRoot.rpid === root.rpid && list.length > 0) {
            this.threadReplies = list;
          }
        });
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '发送回复失败');
      }
    });
  }

  @Builder
  quickCommentDrawer() {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(this.threadRoot !== null ? ('回复 @' + PrefsStore.formatUpName(this.threadRoot.mid, this.threadRoot.uname)) : '评论详情')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.threadRoot !== null) {
            Text('共 ' + Math.max(this.threadRoot.replyCount, this.threadReplies.length) + ' 条回复')
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.threadSourceMsg !== null && resolveMessageTarget(this.threadSourceMsg).route !== 'comment_sheet' && resolveMessageTarget(this.threadSourceMsg).route !== 'none') {
          Text('查看原内容')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .onClick(() => {
              const src: MessageFeedItem | null = this.threadSourceMsg;
              this.threadSheetOpen = false;
              if (src !== null) {
                void this.handleMessageClick(src);
              }
            })
        }

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([Tokens.dim])
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(Tokens.surface2)
        .onClick(() => {
          this.threadSheetOpen = false;
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 20, bottom: 12 })
      .border({ width: { bottom: 0.5 }, color: Tokens.lineSoft })

      if (this.threadLoading) {
        Column({ space: 8 }) {
          LoadingProgress().width(28).height(28).color(Tokens.accent)
          Text('正在定位评论...').fontSize(Tokens.fsCaption).fontColor(Tokens.dim2)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.threadError !== '' || this.threadRoot === null) {
        Column({ space: 8 }) {
          Text(this.threadError !== '' ? this.threadError : '未找到对应评论，可能已被删除')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim2)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 12, scroller: this.threadScroller }) {
          ListItem() {
            SubReplyRootBlock({
              root: this.threadRoot,
              replyCount: Math.max(this.threadRoot.replyCount, this.threadReplies.length),
              isUpOwner: this.threadRoot.isUpOwner,
              isHighlighted: this.threadHighlightRpid === this.threadRoot.rpid,
              horizontalPad: 16,
              thumbSize: 72,
              keyPrefix: 'msg_root_',
              onOpenUpSpace: (rc: CommentItem) => {
                if (rc.mid > 0) {
                  Haptics.tap();
                  this.threadSheetOpen = false;
                  const up: UpSpaceRouteParam = { mid: rc.mid, name: rc.uname, face: rc.avatar };
                  this.stack.pushPathByName('up_space', up);
                }
              },
              onOpenLink: (link: CommentJumpLink) => {
                void BiliLinkNavigator.open({
                  stack: this.stack,
                  rawUrl: link.url !== '' ? link.url : link.key,
                  titleHint: link.title,
                  onBeforeNavigate: () => {
                    this.threadSheetOpen = false;
                  }
                });
              },
              onToggleLike: (_rc: CommentItem) => {
                this.toggleThreadRootLike();
              },
              onReplyRoot: (_rc: CommentItem) => {
                this.threadReplyTarget = null;
              }
            })
          }

          if (this.threadReplies.length === 0) {
            ListItem() {
              Column() {
                Text('暂无其他回复，在下方直接回复该评论')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .padding({ top: 32, bottom: 24 })
              .alignItems(HorizontalAlign.Center)
            }
          }

          ForEach(this.threadReplies, (c: CommentItem, idx: number) => {
            ListItem() {
              Row({ space: 10 }) {
                Image(c.avatar)
                  .width(30).height(30).borderRadius(15).objectFit(ImageFit.Cover).backgroundColor(Tokens.surface2)
                  .onClick(() => {
                    if (c.mid > 0) {
                      Haptics.tap();
                      this.threadSheetOpen = false;
                      const up: UpSpaceRouteParam = { mid: c.mid, name: c.uname, face: c.avatar };
                      this.stack.pushPathByName('up_space', up);
                    }
                  })
                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                      Text(PrefsStore.formatUpName(c.mid, c.uname))
                        .fontSize(Tokens.fsCaption)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.dim)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .flexShrink(1)
                      if (this.threadHighlightRpid !== '' && c.rpid === this.threadHighlightRpid) {
                        Text('定位回复')
                          .fontSize(9.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.accent)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(Tokens.accentSoft)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                    }
                    .layoutWeight(1)
                    Text(Format.relativeTime(c.ctime))
                      .fontSize(10.5)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                      .flexShrink(0)
                  }
                  .width('100%')
                  RichEmoteText({
                    content: c.content,
                    fontSizeVal: Tokens.fsBody,
                    fontColorVal: Tokens.fg,
                    lineHeightVal: 20,
                    enableLinks: true,
                    jumpLinks: c.jumpLinks ?? [],
                    onLinkClick: (link: CommentJumpLink) => {
                      void BiliLinkNavigator.open({
                        stack: this.stack,
                        rawUrl: link.url !== '' ? link.url : link.key,
                        titleHint: link.title,
                        onBeforeNavigate: () => {
                          this.threadSheetOpen = false;
                        }
                      });
                    }
                  })
                  if (c.images !== undefined && c.images.length > 0) {
                    CommentImageStrip({
                      images: c.images,
                      thumbSize: 72,
                      keyPrefix: 'msg_sub_' + c.rpid
                    })
                  }
                  Row({ space: 4 }) {
                    Row({ space: 4 }) {
                      SymbolGlyph(c.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                        .fontSize(15.5)
                        .fontColor([c.isLiked ? Tokens.accent : Tokens.dim2])
                      Text(c.likeCount > 0 ? Format.count(c.likeCount) : '赞')
                        .fontSize(12)
                        .fontWeight(c.isLiked ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor(c.isLiked ? Tokens.accent : Tokens.dim2)
                    }
                    .constraintSize({ minWidth: 50, minHeight: 38 })
                    .padding({ top: 8, bottom: 8, left: 8, right: 12 })
                    .margin({ left: -8 })
                    .borderRadius(Tokens.rSm)
                    .alignItems(VerticalAlign.Center)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                    .onClick(() => {
                      this.toggleThreadReplyLike(c, idx);
                    })

                    Row({ space: 4 }) {
                      SymbolGlyph($r('sys.symbol.message'))
                        .fontSize(14)
                        .fontColor([Tokens.dim2])
                      Text('回复')
                        .fontSize(12)
                        .fontColor(Tokens.dim2)
                    }
                    .constraintSize({ minWidth: 62, minHeight: 38 })
                    .padding({ top: 8, bottom: 8, left: 10, right: 12 })
                    .borderRadius(Tokens.rSm)
                    .justifyContent(FlexAlign.Center)
                    .alignItems(VerticalAlign.Center)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                    .onClick(() => {
                      Haptics.tap();
                      this.threadReplyTarget = c;
                    })

                    if (BiliVideoApi.canDeleteComment(c, 0)) {
                      Blank()
                      Row({ space: 3 }) {
                        SymbolGlyph($r('sys.symbol.trash'))
                          .fontSize(13)
                          .fontColor([Tokens.dim2])
                        Text('删除')
                          .fontSize(11.5)
                          .fontColor(Tokens.dim2)
                      }
                      .constraintSize({ minHeight: 36 })
                      .padding({ top: 7, bottom: 7, left: 8, right: 6 })
                      .borderRadius(Tokens.rSm)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        Haptics.tap();
                        AppCtx.confirm('删除回复', '确定要删除这条回复吗？删除后无法恢复。', '删除', () => {
                          const root: CommentItem | null = this.threadRoot;
                          const oid: string = c.oid !== '' ? c.oid : (root !== null ? root.oid : '');
                          const ctype: number = c.type > 0 ? c.type : (root !== null && root.type > 0 ? root.type : 1);
                          void BiliVideoApi.deleteComment(oid, ctype, c.rpid).then((ok: boolean) => {
                            if (ok) {
                              this.threadReplies = this.threadReplies.filter((it: CommentItem) => it.rpid !== c.rpid);
                              if (this.threadReplyTarget !== null && this.threadReplyTarget.rpid === c.rpid) {
                                this.threadReplyTarget = null;
                              }
                              Haptics.success();
                              Toast.ok('已删除回复');
                            } else {
                              Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '删除回复失败');
                            }
                          });
                        }, true);
                      })
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 6, bottom: 6 })
              .backgroundColor(this.threadHighlightRpid !== '' && c.rpid === this.threadHighlightRpid ? Tokens.accentSoft : Color.Transparent)
              .alignItems(VerticalAlign.Top)
            }
          }, (c: CommentItem) => c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + c.likeCount + '_' + (this.threadHighlightRpid === c.rpid ? 'hl' : ''))

          if (this.threadReplies.length > 0) {
            ListItem() {
              Row() {
                if (this.threadLoadingMore) {
                  LoadingProgress().width(18).height(18).color(Tokens.accent)
                } else if (!this.threadHasMore) {
                  Text('已显示全部回复').fontSize(11).fontColor(Tokens.dim2)
                }
              }
              .width('100%')
              .height(36)
              .justifyContent(FlexAlign.Center)
            }
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ top: 0, bottom: 8 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
        .onReachEnd(() => {
          void this.loadMoreThreadReplies();
        })
      }

      if (this.threadRoot !== null) {
        Column({ space: 6 }) {
          if (this.threadReplyTarget !== null) {
            Row({ space: 8 }) {
              Text('正在回复 @' + PrefsStore.formatUpName(this.threadReplyTarget.mid, this.threadReplyTarget.uname))
                .fontSize(11.5)
                .fontColor(Tokens.accent)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Text('取消')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
                .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                .flexShrink(0)
                .onClick(() => { this.threadReplyTarget = null; })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          CommentPicStrip({
            pics: this.threadPics,
            uploading: this.threadUploading,
            onRemove: (idx: number) => {
              const next: UploadedDynPic[] = this.threadPics.slice();
              next.splice(idx, 1);
              this.threadPics = next;
            },
            onAddMore: () => {
              void this.pickThreadPics();
            }
          })
          if (this.threadEmoteOpen) {
            EmotePickerBar({
              onPick: (tok: string) => {
                this.threadDraft = this.threadDraft + tok;
              }
            })
          }
          Row({ space: 8 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.face_smiling'))
                .fontSize(18)
                .fontColor([this.threadEmoteOpen ? Tokens.accent : Tokens.dim])
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(Tokens.surface2)
            .onClick(() => {
              Haptics.tick();
              this.threadEmoteOpen = !this.threadEmoteOpen;
            })

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.picture_on_square'))
                .fontSize(17)
                .fontColor([(this.threadPics.length > 0 || this.threadUploading) ? Tokens.accent : Tokens.dim])
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(this.threadPics.length > 0 ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              Haptics.tap();
              void this.pickThreadPics();
            })

            TextArea({
              text: this.threadDraft,
              placeholder: this.threadReplyTarget !== null
                ? ('回复 @' + PrefsStore.formatUpName(this.threadReplyTarget.mid, this.threadReplyTarget.uname) + '...')
                : ('回复 @' + PrefsStore.formatUpName(this.threadRoot.mid, this.threadRoot.uname) + '...')
            })
              .layoutWeight(1)
              .constraintSize({ minHeight: 36, maxHeight: 108 })
              .fontSize(Tokens.fsBody)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .placeholderFont({ size: Tokens.fsBody })
              .backgroundColor(Tokens.surface2)
              .borderRadius(18)
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .enterKeyType(this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE)
              .onChange((v: string) => { this.threadDraft = v; })
              .onSubmit((enterKey: EnterKeyType) => {
                if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
                  this.submitThreadReply();
                }
              })

            Text('发送')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .onClick(() => { this.submitThreadReply(); })
          }
          .width('100%')
          .alignItems(VerticalAlign.Bottom)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: this.bottomInset + 14 })
        .backgroundColor(Tokens.bg)
        .border({ width: { top: 0.5 }, color: Tokens.lineSoft })
      }
    }
    .width('100%')
    .height('100%')
  }

  private feedKindLabel(kind: string): string {
    if (kind === 'reply') {
      return '回复我的';
    }
    if (kind === 'at') {
      return '@我的';
    }
    if (kind === 'like') {
      return '收到的赞';
    }
    return '消息通知';
  }

  private feedBodyText(m: MessageFeedItem): string {
    if (m.summary.trim() !== '') {
      return m.summary.trim();
    }
    return m.targetTitle.trim();
  }

  private openSessionMenu(s: WhisperSessionItem, fromLongPress: boolean): void {
    if (fromLongPress) {
      Haptics.long();
      this.suppressClickUntilMs = Date.now() + 450;
    } else {
      Haptics.tap();
    }
    this.actionSession = s;
    this.actionFeed = null;
    this.actionSheetOpen = true;
  }

  private openFeedMenu(m: MessageFeedItem, fromLongPress: boolean): void {
    if (fromLongPress) {
      Haptics.long();
      this.suppressClickUntilMs = Date.now() + 450;
    } else {
      Haptics.tap();
    }
    this.actionFeed = m;
    this.actionSession = null;
    this.actionSheetOpen = true;
  }

  private openUserSpace(mid: number, name: string, face: string): void {
    if (mid <= 0) {
      return;
    }
    Haptics.tap();
    const up: UpSpaceRouteParam = { mid: mid, name: name, face: face };
    this.stack.pushPathByName('up_space', up);
  }

  private openWhisperChat(
    talkerId: number,
    uname: string,
    face: string,
    sessionType: number = 1,
    maxSeqno: string = ''
  ): void {
    if (talkerId <= 0) {
      return;
    }
    Haptics.tap();
    const wp: WhisperChatRouteParam = {
      talkerId: talkerId,
      uname: uname,
      face: face,
      sessionType: sessionType,
      maxSeqno: maxSeqno
    };
    this.stack.pushPathByName('whisper_chat', wp);
  }

  private openWhisperSession(s: WhisperSessionItem): void {
    if (s.talkerId <= 0) {
      return;
    }
    const sType: number = s.sessionType ?? 1;
    const seqno: string = (s.maxSeqno ?? '').trim();
    if (s.unreadCount > 0) {
      BiliUserApi.markWhisperTalkerCleared(s.talkerId, sType, seqno);
      const updated: WhisperSessionItem[] = [];
      for (let i = 0; i < this.sessions.length; i++) {
        const cur: WhisperSessionItem = this.sessions[i];
        if (cur.talkerId === s.talkerId && (cur.sessionType ?? 1) === sType) {
          updated.push({
            talkerId: cur.talkerId,
            sessionType: cur.sessionType ?? 1,
            uname: cur.uname,
            face: cur.face,
            lastMsg: cur.lastMsg,
            lastTimeSec: cur.lastTimeSec,
            unreadCount: 0,
            topTs: cur.topTs ?? 0,
            maxSeqno: cur.maxSeqno ?? ''
          });
        } else {
          updated.push(cur);
        }
      }
      this.sessions = updated;
      this.syncWhisperUnreadFromSessions(updated, this.hiddenWhisperUnread === 0);
      void BiliUserApi.ackWhisperSession(s.talkerId, seqno, sType);
    }
    this.openWhisperChat(s.talkerId, s.uname, s.face, sType, seqno);
  }

  private openRelatedVideo(bvid: string, title: string, cover: string): void {
    if (bvid === '') {
      return;
    }
    HeroTransition.clearPendingPlayerSource();
    Haptics.tap();
    const p: PlayerRouteParam = {
      bvid: bvid,
      aid: 0,
      cid: 0,
      title: title,
      cover: cover,
      ownerName: '',
      ownerMid: 0,
      ownerFace: '',
      duration: 0
    };
    this.stack.pushPathByName('player', p);
  }

  private sortSessions(items: WhisperSessionItem[]): WhisperSessionItem[] {
    const copy: WhisperSessionItem[] = items.slice();
    copy.sort((a: WhisperSessionItem, b: WhisperSessionItem) => {
      const aTop: number = a.topTs ?? 0;
      const bTop: number = b.topTs ?? 0;
      if (aTop > 0 && bTop <= 0) {
        return -1;
      }
      if (aTop <= 0 && bTop > 0) {
        return 1;
      }
      if (aTop > 0 && bTop > 0 && aTop !== bTop) {
        return bTop - aTop;
      }
      const aUnread: boolean = a.unreadCount > 0;
      const bUnread: boolean = b.unreadCount > 0;
      if (aUnread && !bUnread) {
        return -1;
      }
      if (!aUnread && bUnread) {
        return 1;
      }
      return b.lastTimeSec - a.lastTimeSec;
    });
    return copy;
  }

  private async handleToggleSessionTop(s: WhisperSessionItem): Promise<void> {
    if (this.actionBusy) {
      return;
    }
    const nextTop: boolean = (s.topTs ?? 0) <= 0;
    const sType: number = s.sessionType ?? 1;
    this.actionBusy = true;
    this.actionSheetOpen = false;
    const ok: boolean = await BiliUserApi.setWhisperSessionTop(s.talkerId, nextTop, sType);
    this.actionBusy = false;
    if (ok) {
      const updated: WhisperSessionItem[] = [];
      const newTopTs: number = nextTop ? Date.now() * 1000 : 0;
      for (let i = 0; i < this.sessions.length; i++) {
        const cur: WhisperSessionItem = this.sessions[i];
        if (cur.talkerId === s.talkerId && (cur.sessionType ?? 1) === sType) {
          updated.push({
            talkerId: cur.talkerId,
            sessionType: cur.sessionType ?? 1,
            uname: cur.uname,
            face: cur.face,
            lastMsg: cur.lastMsg,
            lastTimeSec: cur.lastTimeSec,
            unreadCount: cur.unreadCount,
            topTs: newTopTs,
            maxSeqno: cur.maxSeqno ?? ''
          });
        } else {
          updated.push(cur);
        }
      }
      this.sessions = this.sortSessions(updated);
      Haptics.success();
      Toast.ok(nextTop ? '已置顶该会话' : '已取消置顶');
    } else {
      Toast.err(nextTop ? '置顶会话失败，请稍后重试' : '取消置顶失败，请稍后重试');
    }
  }

  private async handleMarkSessionRead(s: WhisperSessionItem): Promise<void> {
    if (this.actionBusy) {
      return;
    }
    const sType: number = s.sessionType ?? 1;
    this.actionBusy = true;
    this.actionSheetOpen = false;
    const ok: boolean = await BiliUserApi.ackWhisperSession(s.talkerId, s.maxSeqno ?? '', sType);
    this.actionBusy = false;
    if (ok) {
      const updated: WhisperSessionItem[] = [];
      for (let i = 0; i < this.sessions.length; i++) {
        const cur: WhisperSessionItem = this.sessions[i];
        if (cur.talkerId === s.talkerId && (cur.sessionType ?? 1) === sType) {
          updated.push({
            talkerId: cur.talkerId,
            sessionType: cur.sessionType ?? 1,
            uname: cur.uname,
            face: cur.face,
            lastMsg: cur.lastMsg,
            lastTimeSec: cur.lastTimeSec,
            unreadCount: 0,
            topTs: cur.topTs ?? 0,
            maxSeqno: cur.maxSeqno ?? ''
          });
        } else {
          updated.push(cur);
        }
      }
      this.sessions = updated;
      this.syncWhisperUnreadFromSessions(updated, this.hiddenWhisperUnread === 0);
      AppStorage.setOrCreate('mineAssetsTick', Date.now());
      Haptics.success();
      Toast.ok('已标记为已读');
    } else {
      Toast.err('标记已读失败，请稍后重试');
    }
  }

  private async handleMarkAllRead(): Promise<void> {
    if (this.markingAllRead || this.actionBusy) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    this.markingAllRead = true;
    this.unreadFetchSeq += 1;
    Haptics.confirm();
    try {
      const bdPromise: Promise<MessageUnreadBreakdown> = BiliUserApi.fetchMessageUnreadBreakdown();
      const targetsPromise: Promise<UnreadWhisperTarget[]> = BiliUserApi.fetchUnreadWhisperTargets();
      const sessionsPromise: Promise<WhisperSessionItem[]> = this.loadedTabs.has('whisper')
        ? Promise.resolve(this.sessions)
        : BiliUserApi.fetchWhisperSessions();
      const bd: MessageUnreadBreakdown = await bdPromise;
      const remoteTargets: UnreadWhisperTarget[] = await targetsPromise;
      const loadedSessions: WhisperSessionItem[] = await sessionsPromise;

      if (!this.pageDisposed && !this.loadedTabs.has('whisper') && loadedSessions.length > 0) {
        this.sessions = loadedSessions;
        this.loadedTabs.add('whisper');
      }

      const targetMap: Map<string, UnreadWhisperTarget> = new Map<string, UnreadWhisperTarget>();
      const currentSessions: WhisperSessionItem[] = this.sessions.length > 0 ? this.sessions : loadedSessions;
      for (let i = 0; i < currentSessions.length; i++) {
        const cur: WhisperSessionItem = currentSessions[i];
        if (cur.unreadCount > 0 && cur.talkerId > 0) {
          const sType: number = cur.sessionType ?? 1;
          const key: string = String(cur.talkerId) + '_' + String(sType);
          targetMap.set(key, {
            talkerId: cur.talkerId,
            sessionType: sType,
            unreadCount: cur.unreadCount,
            maxSeqno: cur.maxSeqno ?? ''
          });
        }
      }
      for (let i = 0; i < remoteTargets.length; i++) {
        const rt: UnreadWhisperTarget = remoteTargets[i];
        const key: string = String(rt.talkerId) + '_' + String(rt.sessionType);
        const existing: UnreadWhisperTarget | undefined = targetMap.get(key);
        if (existing === undefined || (existing.maxSeqno === '' && rt.maxSeqno !== '')) {
          targetMap.set(key, rt);
        }
      }
      const unreadTargets: UnreadWhisperTarget[] = [];
      targetMap.forEach((v: UnreadWhisperTarget) => {
        unreadTargets.push(v);
      });

      const needReply: boolean = bd.reply > 0 || this.unreadReply > 0 || !bd.feedOk;
      const needAt: boolean = bd.at > 0 || this.unreadAt > 0 || !bd.feedOk;
      const needLike: boolean = bd.like > 0 || this.unreadLike > 0 || !bd.feedOk;
      const needSysMsg: boolean = bd.sysMsg > 0 || this.unreadSysMsg > 0 || !bd.feedOk;
      const hasAnyWork: boolean = unreadTargets.length > 0 || needReply || needAt || needLike || needSysMsg ||
        bd.whisper > 0 || this.totalUnreadCount() > 0;
      const hasLocalDots: boolean = !this.pageDisposed && this.hasLocalUnreadFeedDots();

      if (!hasAnyWork && !hasLocalDots) {
        if (!this.pageDisposed) {
          this.resetLocalUnread();
          Toast.info('当前没有未读消息');
        } else {
          AppStorage.setOrCreate('msgUnreadWhisper', 0);
          AppStorage.setOrCreate('msgUnreadReply', 0);
          AppStorage.setOrCreate('msgUnreadAt', 0);
          AppStorage.setOrCreate('msgUnreadLike', 0);
          AppStorage.setOrCreate('mineUnreadMsg', 0);
        }
        return;
      }
      if (!hasAnyWork && hasLocalDots) {
        this.clearAllLocalFeedDots();
        this.resetLocalUnread();
        Haptics.success();
        Toast.ok('已全部标记为已读');
        return;
      }

      let succeededCount: number = 0;
      let failedCount: number = 0;
      let replyRemaining: number = needReply ? Math.max(bd.reply, this.unreadReply) : 0;
      let atRemaining: number = needAt ? Math.max(bd.at, this.unreadAt) : 0;
      let likeRemaining: number = needLike ? Math.max(bd.like, this.unreadLike) : 0;
      let sysRemaining: number = needSysMsg ? Math.max(bd.sysMsg, this.unreadSysMsg) : 0;

      const replyBaseline: number = Math.max(bd.reply, this.unreadReply);
      const atBaseline: number = Math.max(bd.at, this.unreadAt);
      const likeBaseline: number = Math.max(bd.like, this.unreadLike);
      const whisperBaseline: number = Math.max(bd.whisper, this.lastServerWhisperUnread, this.unreadWhisper);

      const feedTasks: Promise<void>[] = [];
      if (needReply) {
        feedTasks.push(BiliUserApi.fetchMessagesWithStatus('reply').then((res: MessageFeedFetchResult) => {
          if (res.ok) {
            succeededCount += 1;
            replyRemaining = 0;
            BiliUserApi.markMessageUnreadKindCleared('reply', replyBaseline);
            if (!this.pageDisposed) {
              this.replyList = res.items;
              this.loadedTabs.add('reply');
              this.visitedFeedTabs.add('reply');
            }
          } else {
            failedCount += 1;
          }
        }));
      }
      if (needAt) {
        feedTasks.push(BiliUserApi.fetchMessagesWithStatus('at').then((res: MessageFeedFetchResult) => {
          if (res.ok) {
            succeededCount += 1;
            atRemaining = 0;
            BiliUserApi.markMessageUnreadKindCleared('at', atBaseline);
            if (!this.pageDisposed) {
              this.atList = res.items;
              this.loadedTabs.add('at');
              this.visitedFeedTabs.add('at');
            }
          } else {
            failedCount += 1;
          }
        }));
      }
      if (needLike) {
        feedTasks.push(BiliUserApi.fetchMessagesWithStatus('like').then((res: MessageFeedFetchResult) => {
          if (res.ok) {
            succeededCount += 1;
            likeRemaining = 0;
            BiliUserApi.markMessageUnreadKindCleared('like', likeBaseline);
            if (!this.pageDisposed) {
              this.likeList = res.items;
              this.loadedTabs.add('like');
              this.visitedFeedTabs.add('like');
            }
          } else {
            failedCount += 1;
          }
        }));
      }
      if (needSysMsg) {
        feedTasks.push(BiliUserApi.markSystemMessagesRead().then((ok: boolean) => {
          if (ok) {
            succeededCount += 1;
            sysRemaining = 0;
          } else {
            failedCount += 1;
          }
        }));
      }

      const ackedKeys: Set<string> = new Set<string>();
      let whisperFailedUnread: number = 0;
      let whisperFailedTasks: number = 0;
      const ackWhisperAll = async (): Promise<void> => {
        const batchSize: number = 4;
        for (let i = 0; i < unreadTargets.length; i += batchSize) {
          const batch: UnreadWhisperTarget[] = unreadTargets.slice(i, i + batchSize);
          const resList: boolean[] = await Promise.all(
            batch.map((t: UnreadWhisperTarget) => BiliUserApi.ackWhisperSession(t.talkerId, t.maxSeqno, t.sessionType))
          );
          for (let j = 0; j < batch.length; j++) {
            const t: UnreadWhisperTarget = batch[j];
            if (resList[j]) {
              ackedKeys.add(String(t.talkerId) + '_' + String(t.sessionType));
              succeededCount += 1;
            } else {
              failedCount += 1;
              whisperFailedTasks += 1;
              whisperFailedUnread += t.unreadCount;
            }
          }
        }
      };

      const feedDone: Promise<void[]> = Promise.all(feedTasks);
      const whisperDone: Promise<void> = ackWhisperAll();
      await feedDone;
      await whisperDone;

      const whisperRemaining: number = whisperFailedTasks > 0 ? whisperFailedUnread : 0;
      if (whisperRemaining === 0) {
        BiliUserApi.markMessageUnreadKindCleared('whisper', whisperBaseline);
      }
      const nextTotal: number = replyRemaining + atRemaining + likeRemaining + whisperRemaining;

      if (!this.pageDisposed) {
        if (ackedKeys.size > 0 && this.sessions.length > 0) {
          const updatedSessions: WhisperSessionItem[] = [];
          for (let i = 0; i < this.sessions.length; i++) {
            const cur: WhisperSessionItem = this.sessions[i];
            const key: string = String(cur.talkerId) + '_' + String(cur.sessionType ?? 1);
            if (ackedKeys.has(key) && cur.unreadCount > 0) {
              updatedSessions.push({
                talkerId: cur.talkerId,
                sessionType: cur.sessionType ?? 1,
                uname: cur.uname,
                face: cur.face,
                lastMsg: cur.lastMsg,
                lastTimeSec: cur.lastTimeSec,
                unreadCount: 0,
                topTs: cur.topTs ?? 0,
                maxSeqno: cur.maxSeqno ?? ''
              });
            } else {
              updatedSessions.push(cur);
            }
          }
          this.sessions = updatedSessions;
        }
        this.clearAllLocalFeedDots();
        this.hiddenWhisperUnread = 0;
        this.lastServerWhisperUnread = whisperRemaining;
        this.unreadReply = replyRemaining;
        this.unreadAt = atRemaining;
        this.unreadLike = likeRemaining;
        this.unreadSysMsg = sysRemaining;
        this.unreadWhisper = whisperRemaining;
        this.mineUnreadMsg = nextTotal;
      }

      AppStorage.setOrCreate('msgUnreadReply', replyRemaining);
      AppStorage.setOrCreate('msgUnreadAt', atRemaining);
      AppStorage.setOrCreate('msgUnreadLike', likeRemaining);
      AppStorage.setOrCreate('msgUnreadWhisper', whisperRemaining);
      AppStorage.setOrCreate('mineUnreadMsg', nextTotal);
      AppStorage.setOrCreate('mineAssetsTick', Date.now());

      if (!this.pageDisposed) {
        if (failedCount === 0) {
          Haptics.success();
          Toast.ok('已全部标记为已读');
        } else if (succeededCount > 0) {
          Haptics.warn();
          Toast.info('部分消息标记已读失败，请稍后重试');
        } else {
          Haptics.warn();
          Toast.err('标记已读失败，请稍后重试');
        }
      }
    } finally {
      if (!this.pageDisposed) {
        this.markingAllRead = false;
      }
    }
  }

  private confirmDeleteSession(s: WhisperSessionItem): void {
    this.actionSheetOpen = false;
    const displayName: string = PrefsStore.formatUpName(s.talkerId, s.uname);
    setTimeout(() => {
      if (this.pageDisposed) {
        return;
      }
      AppCtx.confirm(
        '删除私信会话',
        '确定从私信列表中移除与「' + displayName + '」的会话吗？（云端历史聊天记录不会被清空）',
        '删除',
        () => {
          void this.performDeleteSession(s);
        },
        true
      );
    }, 60);
  }

  private async performDeleteSession(s: WhisperSessionItem): Promise<void> {
    if (this.actionBusy) {
      return;
    }
    const rawType: number = s.sessionType ?? 1;
    const sType: number = rawType > 0 ? Math.floor(rawType) : 1;
    this.actionBusy = true;
    try {
      const ok: boolean = await BiliUserApi.removeWhisperSession(s.talkerId, sType);
      if (this.pageDisposed) {
        return;
      }
      if (ok) {
        const nextSessions: WhisperSessionItem[] = this.sessions.filter((it: WhisperSessionItem) => {
          const itRawType: number = it.sessionType ?? 1;
          const itType: number = itRawType > 0 ? Math.floor(itRawType) : 1;
          return !(it.talkerId === s.talkerId && itType === sType);
        });
        this.sessions = nextSessions;
        this.syncWhisperUnreadFromSessions(nextSessions, this.hiddenWhisperUnread === 0);
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
        Haptics.warn();
        Toast.ok('已删除该私信会话');
      } else {
        Toast.err('删除会话失败，请稍后重试');
      }
    } finally {
      this.actionBusy = false;
    }
  }

  private confirmDeleteFeed(m: MessageFeedItem): void {
    this.actionSheetOpen = false;
    const rawId: string = (m.rawId ?? '').trim();
    if (rawId === '') {
      Toast.err('该消息缺少记录标识，暂不支持删除');
      return;
    }
    setTimeout(() => {
      if (this.pageDisposed) {
        return;
      }
      AppCtx.confirm(
        '删除该条消息',
        '确定从消息中心删除这条「' + this.feedKindLabel(m.kind) + '」记录吗？删除后无法恢复。',
        '删除',
        () => {
          void this.performDeleteFeed(m);
        },
        true
      );
    }, 60);
  }

  private async performDeleteFeed(m: MessageFeedItem): Promise<void> {
    if (this.actionBusy) {
      return;
    }
    const rawId: string = (m.rawId ?? '').trim();
    if (rawId === '') {
      return;
    }
    this.actionBusy = true;
    try {
      const ok: boolean = await BiliUserApi.deleteMessageFeed(m.kind, rawId);
      if (this.pageDisposed) {
        return;
      }
      if (ok) {
        const keepItem = (it: MessageFeedItem): boolean => {
          if (it.id === m.id) {
            return false;
          }
          const itRaw: string = (it.rawId ?? '').trim();
          return itRaw === '' || itRaw !== rawId;
        };
        if (m.kind === 'reply') {
          this.replyList = this.replyList.filter(keepItem);
        } else if (m.kind === 'at') {
          this.atList = this.atList.filter(keepItem);
        } else {
          this.likeList = this.likeList.filter(keepItem);
        }
        this.readFeedItemIds.delete(m.id);
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
        Haptics.warn();
        Toast.ok('已删除该条消息');
      } else {
        Toast.err('删除失败，请稍后重试');
      }
    } finally {
      this.actionBusy = false;
    }
  }

  private menuPreviewAvatar(): string {
    if (this.actionSession !== null) {
      return this.actionSession.face;
    }
    if (this.actionFeed !== null) {
      return this.actionFeed.userAvatar;
    }
    return '';
  }

  private menuPreviewTitle(): string {
    if (this.actionSession !== null) {
      return PrefsStore.formatUpName(this.actionSession.talkerId, this.actionSession.uname);
    }
    if (this.actionFeed !== null) {
      return PrefsStore.formatUpName(this.actionFeed.userMid, this.actionFeed.userName);
    }
    return '';
  }

  private menuPreviewSubtitle(): string {
    if (this.actionSession !== null) {
      return this.actionSession.lastMsg;
    }
    if (this.actionFeed !== null) {
      const body: string = this.feedBodyText(this.actionFeed);
      return body !== '' ? body : this.feedKindLabel(this.actionFeed.kind);
    }
    return '';
  }

  @Builder
  actionMenuRow(sym: Resource, label: string, ink: string, action: () => void) {
    Row({ space: 12 }) {
      SymbolGlyph(sym)
        .fontSize(17)
        .fontColor([ink])
      Text(label)
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(ink)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 13, bottom: 13 })
    .borderRadius(Tokens.rMd)
    .backgroundColor(Tokens.surface2)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick(() => {
      Haptics.tap();
      action();
    })
  }

  @Builder
  messageActionSheet() {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        if (this.menuPreviewAvatar() !== '') {
          Image(this.menuPreviewAvatar())
            .width(36)
            .height(36)
            .borderRadius(18)
            .objectFit(ImageFit.Cover)
            .backgroundColor(Tokens.surface3)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.person_fill')).fontSize(16).fontColor([Tokens.dim2])
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .backgroundColor(Tokens.surface3)
        }

        Column({ space: 2 }) {
          Text(this.menuPreviewTitle())
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.menuPreviewSubtitle())
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({ left: 4, right: 4, top: 2, bottom: 6 })

      if (this.actionSession !== null) {
        this.actionMenuRow(
          $r('sys.symbol.chevron_up'),
          (this.actionSession.topTs ?? 0) > 0 ? '取消置顶' : '置顶会话',
          (this.actionSession.topTs ?? 0) > 0 ? Tokens.accent : Tokens.fg,
          () => {
            if (this.actionSession !== null) {
              void this.handleToggleSessionTop(this.actionSession);
            }
          }
        )

        if (this.actionSession.unreadCount > 0) {
          this.actionMenuRow(
            $r('sys.symbol.checkmark_circle_fill'),
            '标记已读',
            Tokens.fg,
            () => {
              if (this.actionSession !== null) {
                void this.handleMarkSessionRead(this.actionSession);
              }
            }
          )
        }

        if ((this.actionSession.sessionType ?? 1) === 1 && this.actionSession.talkerId > 0) {
          this.actionMenuRow(
            $r('sys.symbol.person'),
            '查看对方主页',
            Tokens.fg,
            () => {
              if (this.actionSession !== null) {
                const target: WhisperSessionItem = this.actionSession;
                this.actionSheetOpen = false;
                this.openUserSpace(target.talkerId, target.uname, target.face);
              }
            }
          )
        }

        if (this.actionSession.lastMsg.trim() !== '') {
          this.actionMenuRow(
            $r('sys.symbol.doc_plaintext'),
            '复制最近消息',
            Tokens.fg,
            () => {
              if (this.actionSession !== null) {
                const txt: string = this.actionSession.lastMsg.trim();
                this.actionSheetOpen = false;
                if (Format.copyText(txt)) {
                  Haptics.success();
                  Toast.ok('已复制消息内容');
                }
              }
            }
          )
        }

        this.actionMenuRow(
          $r('sys.symbol.trash'),
          '删除会话',
          Tokens.err,
          () => {
            if (this.actionSession !== null) {
              this.confirmDeleteSession(this.actionSession);
            }
          }
        )
      } else if (this.actionFeed !== null) {
        if (this.actionFeed.bvid !== '') {
          this.actionMenuRow(
            $r('sys.symbol.play_circle'),
            '打开相关视频',
            Tokens.fg,
            () => {
              if (this.actionFeed !== null) {
                const target: MessageFeedItem = this.actionFeed;
                this.actionSheetOpen = false;
                this.openRelatedVideo(target.bvid, target.targetTitle, target.targetCover);
              }
            }
          )
        }

        if (this.actionFeed.userMid > 0) {
          this.actionMenuRow(
            $r('sys.symbol.person'),
            '查看对方主页',
            Tokens.fg,
            () => {
              if (this.actionFeed !== null) {
                const target: MessageFeedItem = this.actionFeed;
                this.actionSheetOpen = false;
                this.openUserSpace(target.userMid, target.userName, target.userAvatar);
              }
            }
          )

          this.actionMenuRow(
            $r('sys.symbol.message'),
            '发私信给 TA',
            Tokens.fg,
            () => {
              if (this.actionFeed !== null) {
                const target: MessageFeedItem = this.actionFeed;
                this.actionSheetOpen = false;
                this.openWhisperChat(target.userMid, target.userName, target.userAvatar);
              }
            }
          )
        }

        if (this.feedBodyText(this.actionFeed) !== '') {
          this.actionMenuRow(
            $r('sys.symbol.doc_plaintext'),
            '复制消息内容',
            Tokens.fg,
            () => {
              if (this.actionFeed !== null) {
                const txt: string = this.feedBodyText(this.actionFeed);
                this.actionSheetOpen = false;
                if (Format.copyText(txt)) {
                  Haptics.success();
                  Toast.ok('已复制消息内容');
                }
              }
            }
          )
        }

        this.actionMenuRow(
          $r('sys.symbol.trash'),
          '删除该条消息',
          Tokens.err,
          () => {
            if (this.actionFeed !== null) {
              this.confirmDeleteFeed(this.actionFeed);
            }
          }
        )
      }

      Text('取消')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.dim)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 12, bottom: 12 })
        .margin({ top: 4 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface3)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => {
          Haptics.soft();
          this.actionSheetOpen = false;
        })
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: Math.max(24, this.bottomInset + 14) })
  }

  @Builder
  hiddenWhisperBanner() {
    Row({ space: 10 }) {
      Row()
        .width(8)
        .height(8)
        .borderRadius(4)
        .backgroundColor('#EF4444')
        .flexShrink(0)
      Text('另有 ' + (this.hiddenWhisperUnread > 99 ? '99+' : String(this.hiddenWhisperUnread)) + ' 条折叠或系统通知私信未读')
        .fontSize(Tokens.fsCaption)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.fg)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      Text(this.clearingHiddenWhisper ? '处理中...' : '标为已读')
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFF')
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .borderRadius(Tokens.rPill)
        .backgroundColor('#EF4444')
        .flexShrink(0)
        .onClick(() => {
          void this.handleClearHiddenWhisperUnread();
        })
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(Mat.cardBg(this.hdsOn))
    .border({ width: 0.8, color: this.themeDark ? '#44EF4444' : '#33EF4444' })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  whisperPane() {
    Column() {
      if (this.loadingWhisper && this.sessions.length === 0) {
        Column() {
          LoadingProgress().width(30).height(30).color(Tokens.accent)
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ top: this.msgContentTopPad() })
        .justifyContent(FlexAlign.Center)
      } else if (this.sessions.length === 0) {
        Column({ space: 12 }) {
          if (this.hiddenWhisperUnread > 0) {
            Column() {
              this.hiddenWhisperBanner()
            }
            .width('100%')
            .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
          }
          EmptyStateView({
            symbol: $r('sys.symbol.message'),
            title: BiliHttp.hasLoginCookie() ? '暂时没有私信会话' : '登录后查看并回复私信消息',
            actionLabel: BiliHttp.hasLoginCookie() ? '' : '去登录',
            onAction: () => {
              this.stack.pushPathByName('login', null);
            }
          })
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ top: this.msgContentTopPad() })
        .justifyContent(FlexAlign.Center)
      } else {
        Refresh({ refreshing: $$this.refreshingWhisper }) {
          List({ space: 10 }) {
            if (this.hiddenWhisperUnread > 0) {
              ListItem() {
                this.hiddenWhisperBanner()
              }
            }
            ForEach(this.sessions, (s: WhisperSessionItem) => {
              ListItem() {
                Row({ space: 10 }) {
                  Stack({ alignContent: Alignment.TopEnd }) {
                    if (s.face !== '') {
                      Image(s.face)
                        .width(44)
                        .height(44)
                        .borderRadius(22)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface2)
                    } else {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.person_fill')).fontSize(20).fontColor([Tokens.dim2])
                      }
                      .width(44)
                      .height(44)
                      .borderRadius(22)
                      .backgroundColor(Tokens.surface2)
                    }
                    if (s.unreadCount > 0) {
                      Text(s.unreadCount > 99 ? '99+' : String(s.unreadCount))
                        .fontSize(9.5)
                        .fontWeight(FontWeight.Bold)
                        .fontColor('#FFFFFF')
                        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                        .borderRadius(999)
                        .backgroundColor('#EF4444')
                        .border({ width: 1.5, color: Tokens.surface })
                    }
                  }

                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Text(PrefsStore.formatUpName(s.talkerId, s.uname))
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                      if ((s.topTs ?? 0) > 0) {
                        Text('置顶')
                          .fontSize(9.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.accent)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(Tokens.accentSoft)
                          .flexShrink(0)
                      }
                      Text(Format.relativeTime(s.lastTimeSec))
                        .fontSize(11)
                        .fontColor(Tokens.dim2)
                        .flexShrink(0)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    Text(s.lastMsg)
                      .fontSize(Tokens.fsFoot)
                      .fontColor(Tokens.dim)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
                      .fontSize(14)
                      .fontColor([Tokens.dim2])
                  }
                  .width(28)
                  .height(28)
                  .borderRadius(14)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
                  .onClick(() => {
                    this.openSessionMenu(s, false);
                  })
                }
                .width('100%')
                .padding(12)
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(s.unreadCount > 0
                  ? { width: 0.9, color: this.themeDark ? '#55EF4444' : '#40EF4444' }
                  : Mat.cardBorder(this.hdsOn))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                .gesture(
                  LongPressGesture({ repeat: false, duration: 420 })
                    .onAction(() => {
                      this.openSessionMenu(s, true);
                    })
                )
                .onClick(() => {
                  if (this.isSwipeClickBlocked() || Date.now() < this.suppressClickUntilMs) {
                    return;
                  }
                  this.openWhisperSession(s);
                })
              }
            }, (s: WhisperSessionItem) => String(s.talkerId) + '_' + String(s.sessionType ?? 1) + '_' + String(s.topTs ?? 0) + '_' + String(s.unreadCount))
          }
          .lanes(resolveListColumns(this.winWidthVp), 10)
          .contentStartOffset(this.msgContentTopPad())
          .contentEndOffset(this.bottomInset + 20)
          .width('100%')
          .height('100%')
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }
        .onRefreshing(() => {
          Haptics.soft();
          void this.loadTab('whisper', true);
        })
        .width('100%')
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  feedListView(kind: string, emptyTitle: string, emptySymbol: Resource) {
    // 直接在组件 @Builder 内读取 @State 列表，规避 ArkUI 多参按值传递导致删除/刷新后 UI 不更新的缺陷
    if ((kind === 'reply' ? this.replyList : (kind === 'at' ? this.atList : this.likeList)).length === 0) {
      Column() {
        EmptyStateView({
          symbol: emptySymbol,
          title: BiliHttp.hasLoginCookie() ? emptyTitle : '登录后查看消息通知',
          actionLabel: BiliHttp.hasLoginCookie() ? '' : '去登录',
          onAction: () => {
            this.stack.pushPathByName('login', null);
          }
        })
      }
      .width('100%')
      .height('100%')
      .padding({ top: this.msgContentTopPad() })
      .justifyContent(FlexAlign.Center)
    } else {
      List({ space: 10 }) {
        ForEach(
          kind === 'reply' ? this.replyList : (kind === 'at' ? this.atList : this.likeList),
          (m: MessageFeedItem) => {
          ListItem() {
            Row({ space: 10 }) {
              Stack({ alignContent: Alignment.TopEnd }) {
                if (m.userAvatar !== '') {
                  Image(m.userAvatar)
                    .width(40)
                    .height(40)
                    .borderRadius(20)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                    .onClick(() => {
                      if (this.isSwipeClickBlocked() || Date.now() < this.suppressClickUntilMs) {
                        return;
                      }
                      this.markFeedItemRead(m);
                      if (m.userMid > 0) {
                        Haptics.tap();
                        const up: UpSpaceRouteParam = { mid: m.userMid, name: m.userName, face: m.userAvatar };
                        this.stack.pushPathByName('up_space', up);
                      }
                    })
                } else {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.person_fill')).fontSize(18).fontColor([Tokens.dim2])
                  }
                  .width(40)
                  .height(40)
                  .borderRadius(20)
                  .backgroundColor(Tokens.surface2)
                }

                if (this.readFeedRev >= 0 && m.isUnread === true && !this.readFeedItemIds.has(m.id)) {
                  Row()
                    .id('msg_feed_unread_dot_' + m.id)
                    .width(9)
                    .height(9)
                    .borderRadius(4.5)
                    .backgroundColor('#EF4444')
                    .border({ width: 1.5, color: Tokens.surface })
                    .hitTestBehavior(HitTestMode.None)
                }
              }
              .width(40)
              .height(40)
              .flexShrink(0)
              Column({ space: 5 }) {
                Row({ space: 6 }) {
                  Row({ space: 4 }) {
                    Text(PrefsStore.formatUpName(m.userMid, m.userName))
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .constraintSize({ maxWidth: '62%' })
                    Text(this.messageActionLabel(m))
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                  }
                  .layoutWeight(1)
                  .alignItems(VerticalAlign.Center)
                  if (this.readFeedRev >= 0 && m.isUnread === true && !this.readFeedItemIds.has(m.id)) {
                    Text('未读')
                      .id('msg_feed_unread_tag_' + m.id)
                      .fontSize(9.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor('#EF4444')
                      .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                      .borderRadius(4)
                      .backgroundColor(this.themeDark ? '#2EEF4444' : '#18EF4444')
                      .flexShrink(0)
                  }
                  Text(Format.relativeTime(m.timeSec))
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                    .flexShrink(0)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                if (m.summary !== '') {
                  Text(m.summary)
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.fg)
                    .lineHeight(19)
                    .maxLines(3)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .wordBreak(WordBreak.BREAK_WORD)
                    .width('100%')
                }

                if ((m.quotedContent ?? '') !== '' && (m.quotedContent ?? '') !== m.summary) {
                  Row() {
                    Text(m.quotedContent ?? '')
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(6)
                  .backgroundColor(Tokens.surface2)
                } else if (m.targetTitle !== '' && m.targetTitle !== m.summary) {
                  Row() {
                    Text(m.targetTitle)
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(6)
                  .backgroundColor(Tokens.surface2)
                }

                Row({ space: 8 }) {
                  if ((m.business ?? '') !== '') {
                    Text(m.business ?? '')
                      .fontSize(10.5)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                  }
                  Blank()
                  if (this.canQuickReply(m)) {
                    Text('快捷回复')
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accent)
                      .padding({ left: 9, right: 9, top: 3, bottom: 3 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.accentSoft)
                      .onClick(() => {
                        if (this.isSwipeClickBlocked() || Date.now() < this.suppressClickUntilMs) {
                          return;
                        }
                        Haptics.tap();
                        this.markFeedItemRead(m);
                        const resolved: ResolvedMessageTarget = resolveMessageTarget(m);
                        if (resolved.commentJump !== null) {
                          this.openQuickCommentDrawer(m, resolved.commentJump);
                        }
                      })
                  }
                  if (this.messageJumpHint(m) !== '') {
                    Row({ space: 2 }) {
                      Text(this.messageJumpHint(m))
                        .fontSize(11)
                        .fontColor(Tokens.dim2)
                      SymbolGlyph($r('sys.symbol.chevron_right'))
                        .fontSize(11)
                        .fontColor([Tokens.dim2])
                    }
                    .alignItems(VerticalAlign.Center)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                .padding({ top: 2 })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Column({ space: 4 }) {
                if (m.targetCover !== '') {
                  Image(m.targetCover)
                    .width(50)
                    .height(50)
                    .borderRadius(Tokens.rSm)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                }
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
                    .fontSize(14)
                    .fontColor([Tokens.dim2])
                }
                .width(26)
                .height(26)
                .borderRadius(13)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
                .onClick(() => {
                  this.openFeedMenu(m, false);
                })
              }
              .alignItems(HorizontalAlign.End)
              .flexShrink(0)
            }
            .width('100%')
            .padding(12)
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border((this.readFeedRev >= 0 && m.isUnread === true && !this.readFeedItemIds.has(m.id))
              ? { width: 0.9, color: this.themeDark ? '#55EF4444' : '#40EF4444' }
              : Mat.cardBorder(this.hdsOn))
            .alignItems(VerticalAlign.Top)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .gesture(
              LongPressGesture({ repeat: false, duration: 420 })
                .onAction(() => {
                  this.openFeedMenu(m, true);
                })
            )
            .onClick(() => {
              if (this.isSwipeClickBlocked() || Date.now() < this.suppressClickUntilMs) {
                return;
              }
              void this.handleMessageClick(m);
            })
          }
        }, (m: MessageFeedItem) => m.id + '_' + (m.isUnread === true ? '1' : '0'))
      }
      .lanes(resolveListColumns(this.winWidthVp), 10)
      .contentStartOffset(this.msgContentTopPad())
      .contentEndOffset(this.bottomInset + 20)
      .width('100%')
      .height('100%')
      .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private msgTitleH(): number {
    return this.topInset + 108;
  }

  private msgContentTopPad(): number {
    return this.topInset + 102;
  }

  private msgTitlePillMaxW(): number {
    const rightReserve: number = this.markingAllRead ? 96 : 114;
    const pad: number = resolvePagePad(this.winWidthVp);
    return Math.max(112, this.winWidthVp - pad * 2 - 40 - 10 - rightReserve);
  }

  @Builder
  pageTopBar() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.topBarMaskStyle !== 'none') {
        TopGradientBlurBackdrop({
          maskHeightVp: this.msgTitleH(),
          topInset: this.topInset,
          doubleRow: true,
          immersive: false
        })
          .zIndex(0)
      }

      Column({ space: 8 }) {
        // 第一行：悬浮返回圆钮 + 消息中心液态玻璃标题胶囊 + 右侧「全部已读」胶囊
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
              title: '消息中心',
              subtitle: this.unreadHeaderSubtitle(),
              maxWidthVp: this.msgTitlePillMaxW()
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)

          Blank()
            .hitTestBehavior(HitTestMode.None)

          Row() {
            FloatingTextPill({
              label: this.markAllReadLabel(),
              leadingSymbol: this.markingAllRead ? undefined : $r('sys.symbol.checkmark'),
              accentText: this.hasMarkAllReadAccent(),
              onTap: () => {
                void this.handleMarkAllRead();
              }
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .alignItems(VerticalAlign.Center)

        // 第二行：私信 / 回复 / @我 / 点赞 悬浮液态玻璃分段胶囊（置于 NavDestination.title 作用域内激活原生沉浸光感）
        Row() {
          SlidingSegment({
            options: MSG_TABS,
            selected: this.tab,
            dragProgress: this.tabDragProgress,
            compact: true,
            floatingGlass: true,
            inMaterialScope: true,
            badgeCounts: [this.unreadWhisper, this.unreadReply, this.unreadAt, this.unreadLike],
            showBadgeCount: true,
            onSelect: (id: string) => {
              this.selectTabProgrammatically(id);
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
      Column() {
        Swiper(this.tabSwiperCtrl) {
          this.whisperPane()

          Column() {
            if (this.loadingReply && this.replyList.length === 0) {
              Column() {
                LoadingProgress().width(30).height(30).color(Tokens.accent)
              }
              .width('100%')
              .layoutWeight(1)
              .padding({ top: this.msgContentTopPad() })
              .justifyContent(FlexAlign.Center)
            } else {
              Refresh({ refreshing: $$this.refreshingReply }) {
                this.feedListView('reply', '暂时没有回复消息', $r('sys.symbol.message'))
              }
              .onRefreshing(() => {
                Haptics.soft();
                void this.loadTab('reply', true);
              })
              .width('100%')
              .layoutWeight(1)
            }
          }
          .width('100%')
          .height('100%')

          Column() {
            if (this.loadingAt && this.atList.length === 0) {
              Column() {
                LoadingProgress().width(30).height(30).color(Tokens.accent)
              }
              .width('100%')
              .layoutWeight(1)
              .padding({ top: this.msgContentTopPad() })
              .justifyContent(FlexAlign.Center)
            } else {
              Refresh({ refreshing: $$this.refreshingAt }) {
                this.feedListView('at', '暂时没有 @我的消息', $r('sys.symbol.bell'))
              }
              .onRefreshing(() => {
                Haptics.soft();
                void this.loadTab('at', true);
              })
              .width('100%')
              .layoutWeight(1)
            }
          }
          .width('100%')
          .height('100%')

          Column() {
            if (this.loadingLike && this.likeList.length === 0) {
              Column() {
                LoadingProgress().width(30).height(30).color(Tokens.accent)
              }
              .width('100%')
              .layoutWeight(1)
              .padding({ top: this.msgContentTopPad() })
              .justifyContent(FlexAlign.Center)
            } else {
              Refresh({ refreshing: $$this.refreshingLike }) {
                this.feedListView('like', '暂时没有收到的赞', $r('sys.symbol.hand_thumbsup'))
              }
              .onRefreshing(() => {
                Haptics.soft();
                void this.loadTab('like', true);
              })
              .width('100%')
              .layoutWeight(1)
            }
          }
          .width('100%')
          .height('100%')
        }
        .index(this.tabSwiperInitIdx)
        .loop(false)
        .indicator(false)
        .cachedCount(3)
        .effectMode(EdgeEffect.Spring)
        .duration(260)
        .curve(Curve.FastOutSlowIn)
        .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer) => {
          if (current.isBuiltIn() && current.getType() === GestureControl.GestureType.PAN_GESTURE) {
            if (event.fingerList !== undefined && event.fingerList.length > 0 && event.fingerList[0] !== undefined) {
              const startX: number = event.fingerList[0].globalX;
              if (startX < 24 || startX > (this.winWidthVp - 24)) {
                return GestureJudgeResult.REJECT;
              }
            }
            const panEvt: PanGestureEvent = event as PanGestureEvent;
            const absX: number = Math.abs(panEvt.offsetX);
            const absY: number = Math.abs(panEvt.offsetY);
            if ((absX > 0 || absY > 0) && absX < absY * 1.1) {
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
          const off: number = extraInfo.currentOffset;
          const width: number = this.winWidthVp > 100 ? this.winWidthVp : 390;
          const rawProg: number = index - (off / width);
          const clampedProg: number = Math.max(0, Math.min(MSG_TABS.length - 1, rawProg));
          if (Math.abs(clampedProg - this.lastDragProg) > 0.004) {
            this.lastDragProg = clampedProg;
            this.tabDragProgress = clampedProg;
          }
          if (off < -6 && (index + 1) < MSG_TABS.length) {
            const nextId: string = MSG_TABS[index + 1].id;
            if (nextId === 'whisper') {
              this.ensureTabLoaded(nextId);
            }
          } else if (off > 6 && (index - 1) >= 0) {
            const prevId: string = MSG_TABS[index - 1].id;
            if (prevId === 'whisper') {
              this.ensureTabLoaded(prevId);
            }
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
            this.scheduleDragResetGuard();
          }
        })
        .layoutWeight(1)
        .width('100%')

        // 独立 0x0 锚点挂载长按操作菜单半模态
        Row().width(0).height(0)
          .bindSheet($$this.actionSheetOpen, this.messageActionSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.actionSheetOpen = false;
            this.actionSession = null;
            this.actionFeed = null;
          }))
        // 独立 0x0 锚点挂载快捷评论回复抽屉半模态
        Row().width(0).height(0)
          .bindSheet($$this.threadSheetOpen, this.quickCommentDrawer(), Mat.sheetOpts(this.hdsOn, '74%', () => {
            this.threadSheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: this.msgTitleH() },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
    .onShown(() => {
      const nowLoggedIn: boolean = BiliHttp.hasLoginCookie();
      if (nowLoggedIn !== this.lastLoggedIn) {
        this.lastLoggedIn = nowLoggedIn;
        this.isLoggedIn = nowLoggedIn;
        this.loadedTabs.clear();
        this.visitedFeedTabs.clear();
        this.readFeedItemIds.clear();
        this.serverWhisperFetched = false;
        BiliUserApi.resetUnreadClearGuards();
        this.resetLocalUnread();
        void this.refreshUnreadCounts();
        void this.loadTab(this.tab, false);
      } else if (nowLoggedIn) {
        if (this.tab === 'whisper' && this.loadedTabs.has('whisper')) {
          void this.loadTab('whisper', false, true);
        }
        if (!this.markingAllRead && (Date.now() - this.lastUnreadRefreshAt) > 1500) {
          void this.refreshUnreadCounts();
        }
      }
    })
    .onBackPressed(() => {
      const openImg: string | undefined = AppStorage.get<string>('bigImg');
      if (openImg !== undefined && openImg !== '') {
        AppStorage.setOrCreate('bigImgCloseReq', Date.now());
        return true;
      }
      return false;
    })
  }
}


const OFFLINE_VIEW_TABS: SegmentOption[] = [
  { id: 'all', label: '全部缓存' },
  { id: 'folders', label: '文件夹' }
];

interface OfflineCacheGroup {
  key: string;
  title: string;
  cover: string;
  ownerName: string;
  totalBytes: number;
  items: OfflineCacheItem[];
  previewParts: string;
  isSeason: boolean;
}

/** 个人资产页（AI 总结库 / 视频笔记库 / 离线缓存管理 + 合集分P分组与批量清理无用P，对齐 PiliPro） */
@Component
export struct PersonalHubPage {
  @Consume('stack') stack: NavPathStack;
  @Prop mode: string = 'ai'; // 'ai' | 'notes' | 'offline'
  @Prop offlineParam?: OfflineHubRouteParam = undefined;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('mineAssetsTick') @Watch('onOfflineSyncTick') mineAssetsTick: number = 0;
  @StorageLink('offlineQueueTick') @Watch('onOfflineSyncTick') offlineQueueTick: number = 0;

  @State private summaries: AiSummaryItem[] = [];
  @State private notes: VideoNoteItem[] = [];
  @State private caches: OfflineCacheItem[] = [];
  @State private cacheFolders: OfflineCacheFolder[] = [];
  @State private queueTasks: OfflineQueueTaskSnapshot[] = [];
  @State private offlineTab: string = 'all'; // 'all' | 'folders'
  @State private activeFolderId: string = ''; // '' = 根目录/未归档列表，非空 = 正在查看指定文件夹
  @State private activeGroupKey: string = ''; // '' = 全部缓存根视图，非空 = 正在查看某多P/合集内分P列表
  @State private editMode: boolean = false;
  @State private selectedKeys: string[] = [];
  @State private newFolderDraft: string = '';
  @State private createFolderOpen: boolean = false;
  @State private movingCache: OfflineCacheItem | null = null;
  @State private moveSheetOpen: boolean = false;
  @State private hdrEntered: boolean = true;

  private sweepTimer: number = -1;
  private focusApplied: boolean = false;
  private aiListScroller: ListScroller = new ListScroller();

  aboutToAppear(): void {
    this.reload();
    this.applyInitialFocusIfNeeded();
    if (this.mode === 'offline' && Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.sweepTimer = setTimeout(() => {
        this.sweepTimer = -1;
        this.hdrEntered = true;
      }, 24);
    } else {
      this.hdrEntered = true;
    }
  }

  aboutToDisappear(): void {
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
  }

  private sameAiSummaryList(a: AiSummaryItem[], b: AiSummaryItem[]): boolean {
    if (a.length !== b.length) {
      return false;
    }
    for (let i = 0; i < a.length; i++) {
      if (a[i].bvid !== b[i].bvid || a[i].updatedAt !== b[i].updatedAt) {
        return false;
      }
    }
    return true;
  }

  private onOfflineSyncTick(): void {
    if (this.mode === 'ai') {
      const fresh: AiSummaryItem[] = PrefsStore.loadAiSummaries();
      if (!this.sameAiSummaryList(this.summaries, fresh)) {
        this.summaries = fresh;
      }
    } else if (this.mode === 'offline') {
      this.caches = PrefsStore.loadOfflineCaches();
      this.queueTasks = OfflineCacheManager.tasksSnapshot();
      this.reconcileActiveGroupAndSelection();
    }
  }

  private deleteAiSummaryItem(item: AiSummaryItem): void {
    Haptics.soft();
    try {
      this.aiListScroller.closeAllSwipeActions();
    } catch (_e) {
    }
    const nextList: AiSummaryItem[] = PrefsStore.deleteAiSummary(item.bvid);
    try {
      this.getUIContext().animateTo({ duration: 220, curve: Motion.std }, () => {
        this.summaries = nextList;
      });
    } catch (_e) {
      this.summaries = nextList;
    }
    Toast.ok('已删除 AI 总结');
  }

  @Builder
  aiSummarySwipeEnd(item: AiSummaryItem) {
    Row() {
      Column({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.trash'))
          .fontSize(19)
          .fontColor(['#FFFFFF'])
        Text('删除')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
      }
      .width(74)
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .borderRadius(Tokens.rCard)
      .backgroundColor(this.themeDark ? Tokens.err : Tokens.err)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .accessibilityText('删除此条 AI 总结')
      .onClick(() => {
        this.deleteAiSummaryItem(item);
      })
    }
    .height('100%')
    .padding({ left: 10 })
    .alignItems(VerticalAlign.Center)
  }

  private reload(): void {
    this.summaries = PrefsStore.loadAiSummaries();
    this.notes = PrefsStore.loadNotes();
    this.caches = PrefsStore.loadOfflineCaches();
    this.cacheFolders = PrefsStore.loadCacheFolders();
    this.queueTasks = OfflineCacheManager.tasksSnapshot();
    this.reconcileActiveGroupAndSelection();
  }

  private resolveCacheGroupKey(c: OfflineCacheItem): string {
    const gk: string = (c.groupKey ?? '').trim();
    if (gk !== '') {
      return gk;
    }
    return 'bvid:' + c.bvid;
  }

  private cacheItemKey(c: OfflineCacheItem): string {
    return c.bvid + '_' + String(c.cid);
  }

  private sortGroupItems(items: OfflineCacheItem[]): OfflineCacheItem[] {
    const out: OfflineCacheItem[] = items.slice();
    out.sort((a: OfflineCacheItem, b: OfflineCacheItem) => {
      const ia: number = a.partIndex ?? 0;
      const ib: number = b.partIndex ?? 0;
      if (ia > 0 && ib > 0 && ia !== ib) {
        return ia - ib;
      }
      return a.createdAt - b.createdAt;
    });
    return out;
  }

  private buildOfflineGroups(source: OfflineCacheItem[]): OfflineCacheGroup[] {
    const groupMap: Map<string, OfflineCacheItem[]> = new Map<string, OfflineCacheItem[]>();
    const order: string[] = [];
    for (let i = 0; i < source.length; i++) {
      const item: OfflineCacheItem = source[i];
      const gk: string = this.resolveCacheGroupKey(item);
      let arr: OfflineCacheItem[] | undefined = groupMap.get(gk);
      if (arr === undefined) {
        arr = [];
        groupMap.set(gk, arr);
        order.push(gk);
      }
      arr.push(item);
    }
    const groups: OfflineCacheGroup[] = [];
    for (let i = 0; i < order.length; i++) {
      const gk: string = order[i];
      const rawItems: OfflineCacheItem[] = groupMap.get(gk) ?? [];
      if (rawItems.length === 0) {
        continue;
      }
      const sorted: OfflineCacheItem[] = rawItems.length > 1 ? this.sortGroupItems(rawItems) : rawItems;
      let totalBytes: number = 0;
      let cover: string = '';
      let ownerName: string = '';
      let groupTitle: string = '';
      const partNames: string[] = [];
      for (let j = 0; j < sorted.length; j++) {
        const it: OfflineCacheItem = sorted[j];
        totalBytes += it.sizeBytes;
        if (cover === '' && it.cover !== '') {
          cover = it.cover;
        }
        if (ownerName === '' && it.ownerName !== '') {
          ownerName = it.ownerName;
        }
        if (groupTitle === '' && (it.groupTitle ?? '') !== '') {
          groupTitle = it.groupTitle ?? '';
        }
        if (partNames.length < 3) {
          const pName: string = (it.partTitle ?? '').trim() !== ''
            ? (it.partTitle ?? '').trim()
            : ((it.partIndex ?? 0) > 0 ? ('P' + String(it.partIndex)) : it.title);
          partNames.push(pName);
        }
      }
      if (groupTitle === '') {
        groupTitle = sorted[0].title;
      }
      const preview: string = partNames.join('、') + (sorted.length > 3 ? (' 等 ' + String(sorted.length) + ' 项') : '');
      groups.push({
        key: gk,
        title: groupTitle,
        cover: cover,
        ownerName: ownerName,
        totalBytes: totalBytes,
        items: sorted,
        previewParts: preview,
        isSeason: gk.indexOf('season:') === 0 || gk.indexOf('season_title:') === 0
      });
    }
    return groups;
  }

  private cachesInGroup(groupKey: string): OfflineCacheItem[] {
    const out: OfflineCacheItem[] = [];
    for (let i = 0; i < this.caches.length; i++) {
      if (this.resolveCacheGroupKey(this.caches[i]) === groupKey) {
        out.push(this.caches[i]);
      }
    }
    return this.sortGroupItems(out);
  }

  private activeGroupTitle(): string {
    if (this.activeGroupKey === '') {
      return '';
    }
    const items: OfflineCacheItem[] = this.cachesInGroup(this.activeGroupKey);
    if (items.length === 0) {
      return '合集分P';
    }
    for (let i = 0; i < items.length; i++) {
      const gt: string = (items[i].groupTitle ?? '').trim();
      if (gt !== '') {
        return gt;
      }
    }
    return items[0].title;
  }

  private applyInitialFocusIfNeeded(): void {
    if (this.focusApplied || this.mode !== 'offline' || this.offlineParam === undefined) {
      return;
    }
    this.focusApplied = true;
    const focusGk: string = (this.offlineParam.focusGroupKey ?? '').trim();
    const focusBvid: string = (this.offlineParam.focusBvid ?? '').trim();
    const candidateKeys: string[] = [];
    if (focusGk !== '') {
      candidateKeys.push(focusGk);
    }
    if (focusBvid !== '') {
      const bk: string = 'bvid:' + focusBvid;
      if (candidateKeys.indexOf(bk) < 0) {
        candidateKeys.push(bk);
      }
    }
    for (let i = 0; i < candidateKeys.length; i++) {
      const matched: OfflineCacheItem[] = this.cachesInGroup(candidateKeys[i]);
      if (matched.length >= 2) {
        this.offlineTab = 'all';
        this.activeFolderId = '';
        this.activeGroupKey = candidateKeys[i];
        return;
      }
    }
  }

  private reconcileActiveGroupAndSelection(): void {
    if (this.activeGroupKey !== '' && this.cachesInGroup(this.activeGroupKey).length === 0) {
      this.activeGroupKey = '';
      this.editMode = false;
      this.selectedKeys = [];
      return;
    }
    if (this.selectedKeys.length > 0) {
      const validKeys: Set<string> = new Set<string>();
      const curList: OfflineCacheItem[] = this.activeOfflineCaches();
      for (let i = 0; i < curList.length; i++) {
        validKeys.add(this.cacheItemKey(curList[i]));
      }
      const nextSel: string[] = [];
      for (let i = 0; i < this.selectedKeys.length; i++) {
        if (validKeys.has(this.selectedKeys[i])) {
          nextSel.push(this.selectedKeys[i]);
        }
      }
      this.selectedKeys = nextSel;
    }
  }

  private isKeySelected(key: string): boolean {
    return this.selectedKeys.indexOf(key) >= 0;
  }

  private toggleKeySelected(key: string): void {
    Haptics.tick();
    const idx: number = this.selectedKeys.indexOf(key);
    if (idx >= 0) {
      const next: string[] = [];
      for (let i = 0; i < this.selectedKeys.length; i++) {
        if (i !== idx) {
          next.push(this.selectedKeys[i]);
        }
      }
      this.selectedKeys = next;
    } else {
      const next: string[] = this.selectedKeys.slice();
      next.push(key);
      this.selectedKeys = next;
    }
  }

  private isAllVisibleSelected(): boolean {
    const list: OfflineCacheItem[] = this.activeOfflineCaches();
    return list.length > 0 && this.selectedKeys.length >= list.length;
  }

  private toggleSelectAllVisible(): void {
    Haptics.tick();
    const list: OfflineCacheItem[] = this.activeOfflineCaches();
    if (this.isAllVisibleSelected()) {
      this.selectedKeys = [];
    } else {
      const all: string[] = [];
      for (let i = 0; i < list.length; i++) {
        all.push(this.cacheItemKey(list[i]));
      }
      this.selectedKeys = all;
    }
  }

  private selectedTotalBytes(): number {
    if (this.selectedKeys.length === 0) {
      return 0;
    }
    const selSet: Set<string> = new Set<string>(this.selectedKeys);
    let total: number = 0;
    for (let i = 0; i < this.caches.length; i++) {
      if (selSet.has(this.cacheItemKey(this.caches[i]))) {
        total += this.caches[i].sizeBytes;
      }
    }
    return total;
  }

  private deleteSelectedCaches(): void {
    if (this.selectedKeys.length === 0) {
      Toast.info('请先勾选要删除的分 P');
      return;
    }
    const count: number = this.selectedKeys.length;
    const freedBytes: number = this.selectedTotalBytes();
    Haptics.soft();
    this.caches = PrefsStore.deleteOfflineCaches(this.selectedKeys);
    this.selectedKeys = [];
    this.reconcileActiveGroupAndSelection();
    if (this.activeOfflineCaches().length === 0) {
      this.editMode = false;
    }
    Toast.ok('已删除 ' + String(count) + ' 个缓存，释放 ' + Format.bytes(freedBytes));
  }

  private totalBytesOf(items: OfflineCacheItem[]): number {
    let total: number = 0;
    for (let i = 0; i < items.length; i++) {
      total += items[i].sizeBytes;
    }
    return total;
  }

  private displayTitleOf(c: OfflineCacheItem, inGroup: boolean): string {
    const pt: string = (c.partTitle ?? '').trim();
    if (inGroup && pt !== '') {
      return pt;
    }
    return c.title;
  }

  private cachesInFolder(folderId: string): OfflineCacheItem[] {
    const out: OfflineCacheItem[] = [];
    for (let i = 0; i < this.caches.length; i++) {
      const fid: string = this.caches[i].folderId ?? '';
      if (fid === folderId) {
        out.push(this.caches[i]);
      }
    }
    return out;
  }

  private folderNameOf(folderId: string): string {
    if (folderId === '') {
      return '默认未归档';
    }
    for (let i = 0; i < this.cacheFolders.length; i++) {
      if (this.cacheFolders[i].id === folderId) {
        return this.cacheFolders[i].name;
      }
    }
    return '离线文件夹';
  }

  private async exportCacheToSystemFolder(c: OfflineCacheItem): Promise<void> {
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null || c.filePath === '') {
      Toast.err('未找到本地缓存文件');
      return;
    }
    Haptics.tap();
    const cleaned: string = c.title.replace(/[\\/:*?"<>|\r\n\t]/g, '_').replace(/\s+/g, ' ').trim();
    const fileName: string = (cleaned !== '' ? cleaned.slice(0, 56) : c.bvid) + '_' + c.bvid + '.mp4';
    try {
      const saveOpts: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      saveOpts.newFileNames = [fileName];
      saveOpts.fileSuffixChoices = ['MP4 视频|.mp4'];
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
      const uris: Array<string> = await docPicker.save(saveOpts);
      if (uris.length === 0 || uris[0] === '') {
        return;
      }
      const srcFd = fileIo.openSync(c.filePath, fileIo.OpenMode.READ_ONLY);
      const dstFd = fileIo.openSync(uris[0], fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      fileIo.copyFileSync(srcFd.fd, dstFd.fd);
      fileIo.closeSync(srcFd.fd);
      fileIo.closeSync(dstFd.fd);
      Haptics.success();
      Toast.ok('已导出至所选系统文件夹');
    } catch (_e) {
      Toast.err('导出至系统文件夹失败');
    }
  }

  private playCacheList(list: OfflineCacheItem[], startIdx: number): void {
    if (list.length === 0) {
      return;
    }
    const cards: VideoCardItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const c: OfflineCacheItem = list[i];
      cards.push({
        id: 'off_' + c.bvid + '_' + c.cid,
        bvid: c.bvid,
        aid: 0,
        cid: c.cid,
        title: c.title,
        cover: c.cover,
        ownerName: c.ownerName,
        ownerMid: 0,
        ownerFace: '',
        viewCount: 0,
        danmakuCount: 0,
        likeCount: 0,
        duration: c.durationSec,
        pubdate: 0,
        tname: '',
        badgeText: c.qualityLabel,
        isLive: false,
        roomId: 0,
        progressSec: 0
      });
    }
    const idx: number = Math.max(0, Math.min(cards.length - 1, startIdx));
    pushVideoFromCard(this.stack, cards[idx], cards, idx);
  }

  @Builder
  createFolderSheet() {
    Column({ space: 12 }) {
      Text('新建离线缓存文件夹')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')
      TextInput({ text: this.newFolderDraft, placeholder: '输入文件夹名称（如：番剧、学习课程、音乐）' })
        .width('100%')
        .height(42)
        .fontSize(Tokens.fsBody)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .padding({ left: 12, right: 12 })
        .onChange((v: string) => { this.newFolderDraft = v; })
      Text('创建文件夹')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accentInk)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 11, bottom: 11 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accent)
        .onClick(() => {
          const name: string = this.newFolderDraft.trim();
          if (name === '') {
            Toast.info('请输入文件夹名称');
            return;
          }
          this.cacheFolders = PrefsStore.createCacheFolder(name);
          this.newFolderDraft = '';
          this.createFolderOpen = false;
          Haptics.success();
          Toast.ok('已创建文件夹「' + name + '」');
        })
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 })
  }

  @Builder
  moveCacheSheet() {
    Column({ space: 10 }) {
      Text('归档至离线文件夹')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      Row() {
        Text('默认未归档')
          .fontSize(Tokens.fsBody)
          .fontColor(Tokens.fg)
        Blank()
        if (this.movingCache !== null && (this.movingCache.folderId ?? '') === '') {
          SymbolGlyph($r('sys.symbol.checkmark')).fontSize(15).fontColor([Tokens.accent])
        }
      }
      .width('100%')
      .padding(12)
      .borderRadius(Tokens.rMd)
      .backgroundColor(Tokens.surface2)
      .onClick(() => {
        if (this.movingCache !== null) {
          this.caches = PrefsStore.moveOfflineCacheToFolder(this.movingCache.bvid, this.movingCache.cid, '');
          this.moveSheetOpen = false;
          Haptics.tick();
          Toast.ok('已移出文件夹');
        }
      })

      ForEach(this.cacheFolders, (f: OfflineCacheFolder) => {
        Row() {
          SymbolGlyph($r('sys.symbol.folder')).fontSize(16).fontColor([Tokens.accent]).margin({ right: 8 })
          Text(f.name)
            .fontSize(Tokens.fsBody)
            .fontColor(Tokens.fg)
            .layoutWeight(1)
          if (this.movingCache !== null && this.movingCache.folderId === f.id) {
            SymbolGlyph($r('sys.symbol.checkmark')).fontSize(15).fontColor([Tokens.accent])
          }
        }
        .width('100%')
        .padding(12)
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface2)
        .onClick(() => {
          if (this.movingCache !== null) {
            this.caches = PrefsStore.moveOfflineCacheToFolder(this.movingCache.bvid, this.movingCache.cid, f.id);
            this.moveSheetOpen = false;
            Haptics.success();
            Toast.ok('已移入「' + f.name + '」');
          }
        })
      }, (f: OfflineCacheFolder) => f.id)
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 })
  }

  private pageTitle(): string {
    if (this.mode === 'notes') {
      return '视频笔记';
    }
    if (this.mode === 'offline') {
      return '离线缓存';
    }
    return 'AI 总结';
  }

  private openByBvid(bvid: string, title: string, cover: string): void {
    HeroTransition.clearPendingPlayerSource();
    const p: PlayerRouteParam = {
      bvid: bvid,
      aid: 0,
      cid: 0,
      title: title,
      cover: cover,
      ownerName: '',
      ownerMid: 0,
      ownerFace: '',
      duration: 0
    };
    this.stack.pushPathByName('player', p);
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private activeOfflineCaches(): OfflineCacheItem[] {
    if (this.offlineTab === 'folders' && this.activeFolderId !== '') {
      return this.cachesInFolder(this.activeFolderId);
    }
    if (this.offlineTab === 'all' && this.activeGroupKey !== '') {
      return this.cachesInGroup(this.activeGroupKey);
    }
    return this.caches;
  }

  private visibleQueueTasks(): OfflineQueueTaskSnapshot[] {
    if (this.offlineTab === 'folders') {
      return [];
    }
    if (this.activeGroupKey === '') {
      return this.queueTasks;
    }
    const out: OfflineQueueTaskSnapshot[] = [];
    for (let i = 0; i < this.queueTasks.length; i++) {
      const t: OfflineQueueTaskSnapshot = this.queueTasks[i];
      const gk: string = t.groupKey !== '' ? t.groupKey : ('bvid:' + t.bvid);
      if (gk === this.activeGroupKey) {
        out.push(t);
      }
    }
    return out;
  }

  private isGroupedRootView(): boolean {
    return this.offlineTab === 'all' && this.activeGroupKey === '' && !this.editMode;
  }

  private hasOfflineBackRow(): boolean {
    return (this.offlineTab === 'folders' && this.activeFolderId !== '') ||
      (this.offlineTab === 'all' && this.activeGroupKey !== '');
  }

  private hasOfflineRightAction(): boolean {
    return (this.offlineTab === 'folders' && this.activeFolderId === '') || this.activeOfflineCaches().length > 0;
  }

  private offlineTitleH(): number {
    return this.topInset + (this.hasOfflineBackRow() ? 150 : 108);
  }

  private offlineContentTopPad(): number {
    return this.topInset + (this.hasOfflineBackRow() ? 144 : 102);
  }

  private offlineTitlePillMaxW(): number {
    const showingDualPills: boolean = !this.editMode &&
      !(this.offlineTab === 'folders' && this.activeFolderId === '') &&
      this.activeOfflineCaches().length > 0;
    const rightReserve: number = showingDualPills ? 152 : (this.hasOfflineRightAction() ? 124 : 12);
    const pad: number = resolvePagePad(this.winWidthVp);
    return Math.max(96, this.winWidthVp - pad * 2 - 40 - 10 - rightReserve);
  }

  private handleOfflineBack(): boolean {
    if (this.mode !== 'offline') {
      return false;
    }
    if (this.editMode) {
      Haptics.tick();
      this.editMode = false;
      this.selectedKeys = [];
      return true;
    }
    if (this.offlineTab === 'all' && this.activeGroupKey !== '') {
      Haptics.tick();
      this.activeGroupKey = '';
      return true;
    }
    if (this.offlineTab === 'folders' && this.activeFolderId !== '') {
      Haptics.tick();
      this.activeFolderId = '';
      return true;
    }
    return false;
  }

  @Builder
  offlineQueueSection() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        LoadingProgress()
          .width(15)
          .height(15)
          .color(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
        Text('正在缓存 (' + String(this.visibleQueueTasks().length) + ')')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .layoutWeight(1)
        Text('全部取消')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.err)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            OfflineCacheManager.cancelAll();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      ForEach(this.visibleQueueTasks(), (t: OfflineQueueTaskSnapshot) => {
        Column({ space: 6 }) {
          Row({ space: 10 }) {
            Column({ space: 3 }) {
              Text(t.partTitle !== '' ? t.partTitle : t.title)
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(t.status === 'downloading'
                ? ('缓存中 ' + String(t.progress) + '%' +
                  (t.totalBytes > 0
                    ? (' · ' + Format.bytes(t.writtenBytes) + ' / ' + Format.bytes(t.totalBytes))
                    : (t.writtenBytes > 0 ? (' · ' + Format.bytes(t.writtenBytes)) : '')) +
                  ' · ' + t.qualityLabel)
                : ('排队等待 · ' + t.qualityLabel + ' · ' + t.folderName))
                .fontSize(11)
                .fontColor(t.status === 'downloading' ? Tokens.accent : Tokens.dim2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(13)
                .fontColor([Tokens.err])
            }
            .width(28)
            .height(28)
            .borderRadius(14)
            .backgroundColor(Tokens.surface2)
            .accessibilityText('取消缓存')
            .onClick(() => {
              OfflineCacheManager.cancelTask(t.bvid, t.cid);
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (t.status === 'downloading') {
            Row() {
              Row()
                .width(String(Math.max(4, t.progress)) + '%')
                .height(3)
                .borderRadius(1.5)
                .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            }
            .width('100%')
            .height(3)
            .borderRadius(1.5)
            .backgroundColor(Tokens.surface3)
          }
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface2)
      }, (t: OfflineQueueTaskSnapshot) => 'q_' + t.key + '_' + t.status + '_' + t.progress)
    }
    .width('100%')
    .padding(12)
    .margin({ bottom: 10 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(Mat.cardBg(this.hdsOn))
    .border(Mat.cardBorder(this.hdsOn))
  }

  @Builder
  offlineListGroupHeader() {
    Column({ space: 0 }) {
      if (this.visibleQueueTasks().length > 0) {
        this.offlineQueueSection()
      }
      if (this.offlineTab === 'all' && this.activeGroupKey !== '' && this.activeOfflineCaches().length > 0) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(this.activeGroupTitle())
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('已缓存 ' + String(this.activeOfflineCaches().length) + ' 个分 P · 共占用 ' +
              Format.bytes(this.totalBytesOf(this.activeOfflineCaches())))
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Text(this.editMode ? '退出管理' : '批量删无用P')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.editMode ? Tokens.fg : Tokens.err)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.editMode ? Tokens.surface2 : '#1AE53945')
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              Haptics.tick();
              this.editMode = !this.editMode;
              if (!this.editMode) {
                this.selectedKeys = [];
              }
            })
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .margin({ bottom: 10 })
        .borderRadius(Tokens.rCard)
        .backgroundColor(Mat.cardBg(this.hdsOn))
        .border(Mat.cardBorder(this.hdsOn))
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
  }

  @Builder
  offlineCacheItemCard(c: OfflineCacheItem, cIdx: number, inGroup: boolean, playSource: OfflineCacheItem[]) {
    Row({ space: 10 }) {
      if (this.editMode) {
        Stack({ alignContent: Alignment.Center }) {
          if (this.isKeySelected(this.cacheItemKey(c))) {
            SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
              .fontSize(22)
              .fontColor([Tokens.err])
          } else {
            Row()
              .width(20)
              .height(20)
              .borderRadius(10)
              .border({ width: 1.6, color: Tokens.dim2 })
          }
        }
        .width(26)
        .height(26)
        .flexShrink(0)
      }

      Stack({ alignContent: Alignment.BottomEnd }) {
        if (c.cover !== '') {
          Image(c.cover)
            .id('hl_off_' + c.bvid + '_' + c.cid)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .backgroundColor(Tokens.surface2)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.play_square'))
              .fontSize(20)
              .fontColor([Tokens.dim2])
          }
          .width('100%')
          .height('100%')
          .backgroundColor(Tokens.surface2)
        }

        if ((c.partIndex ?? 0) > 0 && inGroup) {
          Text('P' + String(c.partIndex))
            .fontSize(9.5)
            .maxFontScale(1.15)
            .maxLines(1)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
            .borderRadius(5)
            .backgroundColor('#99000000')
            .position({ x: 4, y: 4 })
            .hitTestBehavior(HitTestMode.None)
        }

        if (c.durationSec > 0) {
          Text(Format.duration(c.durationSec))
            .fontSize(9.5)
            .maxFontScale(1.15)
            .maxLines(1)
            .fontColor('#FFFFFF')
            .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
            .borderRadius(4)
            .backgroundColor('#8C000000')
            .margin({ right: 4, bottom: 4 })
            .hitTestBehavior(HitTestMode.None)
        }
      }
      .width(this.editMode ? 96 : 112)
      .height(this.editMode ? 58 : 66)
      .borderRadius(Tokens.rMd)
      .clip(true)
      .backgroundColor(Tokens.surface2)
      .flexShrink(0)

      Column({ space: 4 }) {
        Text(this.displayTitleOf(c, inGroup))
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(
          c.qualityLabel + ' · ' + Format.bytes(c.sizeBytes) +
          ((c.folderId ?? '') !== '' ? (' · ' + this.folderNameOf(c.folderId ?? '')) : '')
        )
          .fontSize(11)
          .fontColor(Tokens.dim2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (!this.editMode) {
        Row({ space: 2 }) {
          SymbolGlyph($r('sys.symbol.arrow_down_circle'))
            .fontSize(16)
            .fontColor([Tokens.dim])
            .padding(6)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
            .accessibilityText('导出至系统文件夹')
            .onClick(() => {
              void this.exportCacheToSystemFolder(c);
            })

          SymbolGlyph($r('sys.symbol.folder'))
            .fontSize(16)
            .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
            .padding(6)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
            .accessibilityText('归档至文件夹')
            .onClick(() => {
              Haptics.tap();
              this.movingCache = c;
              this.moveSheetOpen = true;
            })

          SymbolGlyph($r('sys.symbol.trash'))
            .fontSize(16)
            .fontColor([Tokens.err])
            .padding(6)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
            .accessibilityText('删除此缓存')
            .onClick(() => {
              const freed: string = Format.bytes(c.sizeBytes);
              Haptics.soft();
              this.caches = PrefsStore.deleteOfflineCache(c.bvid, c.cid);
              this.reconcileActiveGroupAndSelection();
              Toast.ok('已删除缓存，释放 ' + freed);
            })
        }
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
      }
    }
    .width('100%')
    .padding(10)
    .borderRadius(Tokens.rCard)
    .backgroundColor(this.editMode && this.isKeySelected(this.cacheItemKey(c))
      ? Tokens.accentTintCard
      : Mat.cardBg(this.hdsOn))
    .border(this.editMode && this.isKeySelected(this.cacheItemKey(c))
      ? { width: 1, color: Tokens.accentTintBorder }
      : Mat.cardBorder(this.hdsOn))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .onClick(() => {
      if (this.editMode) {
        this.toggleKeySelected(this.cacheItemKey(c));
        return;
      }
      Haptics.tap();
      HeroTransition.captureForPlayer(
        this.getUIContext(),
        'hl_off_' + c.bvid + '_' + c.cid,
        Tokens.rMd,
        HeroTransition.playerMatchKey(c.bvid)
      );
      this.playCacheList(playSource, cIdx);
    })
  }

  @Builder
  offlineTopBar() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.topBarMaskStyle !== 'none') {
        TopGradientBlurBackdrop({
          maskHeightVp: this.offlineTitleH(),
          topInset: this.topInset,
          doubleRow: this.offlineTitleH() > this.topInset + FloatingBarSpec.SINGLE_H + 16,
          immersive: false
        })
          .zIndex(0)
      }

      Column({ space: 8 }) {
        // 第一行：悬浮返回圆钮 + 离线缓存标题胶囊 + 右侧悬浮操作玻璃胶囊（新建文件夹 / 管理 / 连播）
        Row({ space: 10 }) {
          Row() {
            GlassSymbolButton({
              symbol: $r('sys.symbol.chevron_left'),
              label: '返回',
              btnSize: 40,
              iconSize: 20,
              onTap: () => {
                if (!this.handleOfflineBack()) {
                  this.stack.pop();
                }
              }
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_BACK_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)

          Row() {
            FloatingTitlePill({
              title: '离线缓存',
              subtitle: '',
              maxWidthVp: this.offlineTitlePillMaxW()
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)

          Blank()
            .hitTestBehavior(HitTestMode.None)

          if (this.offlineTab === 'folders' && this.activeFolderId === '') {
            Row() {
              FloatingTextPill({
                label: '新建文件夹',
                leadingSymbol: $r('sys.symbol.plus'),
                accentText: true,
                onTap: () => {
                  this.createFolderOpen = true;
                }
              })
            }
            .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
            .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
            .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
            .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
          } else if (this.activeOfflineCaches().length > 0) {
            Row({ space: 6 }) {
              if (this.editMode) {
                FloatingTextPill({
                  label: '完成',
                  accentText: true,
                  onTap: () => {
                    Haptics.tick();
                    this.editMode = false;
                    this.selectedKeys = [];
                  }
                })
              } else {
                FloatingTextPill({
                  label: '管理',
                  accentText: false,
                  onTap: () => {
                    Haptics.tick();
                    this.editMode = true;
                    this.selectedKeys = [];
                  }
                })
                FloatingTextPill({
                  label: '连播',
                  leadingSymbol: $r('sys.symbol.play_fill'),
                  accentText: true,
                  onTap: () => {
                    HeroTransition.clearPendingPlayerSource();
                    Haptics.confirm();
                    this.playCacheList(this.activeOfflineCaches(), 0);
                  }
                })
              }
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

        // 第二行：全部缓存 / 文件夹 悬浮液态玻璃分段胶囊（对齐首页与搜索页原生沉浸光感）
        Row() {
          SlidingSegment({
            options: OFFLINE_VIEW_TABS,
            selected: this.offlineTab,
            compact: true,
            floatingGlass: true,
            inMaterialScope: true,
            onSelect: (id: string) => {
              this.offlineTab = id;
              this.editMode = false;
              this.selectedKeys = [];
              if (id === 'all') {
                this.activeFolderId = '';
              } else {
                this.activeGroupKey = '';
              }
            }
          })
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)

        // 第三行（查看子文件夹 或 查看合集/多P分P列表时出现）：悬浮液态玻璃返回胶囊
        if (this.hasOfflineBackRow()) {
          Row() {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.chevron_left'))
                .fontSize(13)
                .maxFontScale(1.15)
                .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
              Text(this.offlineTab === 'folders'
                ? ('返回文件夹列表 · ' + this.folderNameOf(this.activeFolderId))
                : ('返回全部缓存 · ' + this.activeGroupTitle()))
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: Math.max(180, this.winWidthVp - resolvePagePad(this.winWidthVp) * 2 - 48) })
            }
            .height(34)
            .padding({ left: 12, right: 14 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
            .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality, this.glassStrength))
            .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
            .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
            .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tick();
              this.editMode = false;
              this.selectedKeys = [];
              if (this.offlineTab === 'folders') {
                this.activeFolderId = '';
              } else {
                this.activeGroupKey = '';
              }
            })
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .transition(TransitionEffect.OPACITY.animation({ duration: 160, curve: Motion.std }))
        }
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

  @Builder
  pageTopBar() {
    if (this.mode === 'offline') {
      this.offlineTopBar()
    } else {
      SubPageHeader({
        title: this.pageTitle(),
        onBack: () => {
          this.stack.pop();
        }
      })
    }
  }

  build() {
    NavDestination() {
      Column() {
        if (this.mode === 'ai') {
          if (this.summaries.length === 0) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
            EmptyStateView({
              symbol: $r('sys.symbol.wand_and_stars'),
              title: '还没有 AI 总结记录',
              desc: '在视频播放页切换「AI 总结」即可一键生成并自动归档'
            })
          } else {
            List({ space: 10, scroller: this.aiListScroller }) {
              ListItem() {
                Row().width('100%').height(FloatingBarSpec.contentTopPad(this.topInset, false))
              }
              ForEach(this.summaries, (item: AiSummaryItem) => {
                ListItem() {
                  Column({ space: 8 }) {
                    Text(item.title)
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .maxLines(2)
                    Text(item.summary)
                      .fontSize(Tokens.fsFoot)
                      .fontColor(Tokens.dim)
                      .lineHeight(20)
                      .maxLines(4)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .width('100%')
                  .padding(14)
                  .borderRadius(Tokens.rCard)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .alignItems(HorizontalAlign.Start)
                  .onClick(() => {
                    Haptics.tap();
                    try {
                      this.aiListScroller.closeAllSwipeActions();
                    } catch (_e) {
                    }
                    this.openByBvid(item.bvid, item.title, item.cover);
                  })
                }
                .swipeAction({
                  end: {
                    builder: () => {
                      this.aiSummarySwipeEnd(item);
                    },
                    actionAreaDistance: 84,
                    onAction: () => {
                      this.deleteAiSummaryItem(item);
                    },
                    onEnterActionArea: () => {
                      Haptics.tick();
                    }
                  },
                  edgeEffect: SwipeEdgeEffect.Spring
                })
              }, (item: AiSummaryItem) => item.bvid)
            }
            .layoutWeight(1)
            .width('100%')
            .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), bottom: this.bottomInset + 20 })
            .scrollBar(BarState.Off)
          }
        } else if (this.mode === 'notes') {
          if (this.notes.length === 0) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
            EmptyStateView({
              symbol: $r('sys.symbol.square_and_pencil'),
              title: '还没有视频笔记',
              desc: '在视频播放页评论区点击「记笔记」即可记录带时间戳的灵感'
            })
          } else {
            List({ space: 10 }) {
              ListItem() {
                Row().width('100%').height(FloatingBarSpec.contentTopPad(this.topInset, false))
              }
              ForEach(this.notes, (n: VideoNoteItem) => {
                ListItem() {
                  Column({ space: 6 }) {
                    Row() {
                      Text(n.title)
                        .fontSize(Tokens.fsFoot)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                      Text(Format.duration(n.timestampSec))
                        .fontSize(11)
                        .fontColor(Tokens.accent)
                        .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accentSoft)
                    }
                    .width('100%')

                    Text(n.content)
                      .fontSize(Tokens.fsBody)
                      .fontColor(Tokens.dim)
                      .lineHeight(20)

                    Row() {
                      Blank()
                      Text('删除')
                        .fontSize(11.5)
                        .fontColor(Tokens.err)
                        .onClick(() => {
                          Haptics.soft();
                          this.notes = PrefsStore.deleteNote(n.id);
                          Toast.ok('已删除笔记');
                        })
                    }
                    .width('100%')
                  }
                  .width('100%')
                  .padding(14)
                  .borderRadius(Tokens.rCard)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .alignItems(HorizontalAlign.Start)
                  .onClick(() => {
                    Haptics.tap();
                    this.openByBvid(n.bvid, n.title, n.cover);
                  })
                }
              }, (n: VideoNoteItem) => n.id)
            }
            .layoutWeight(1)
            .width('100%')
            .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: this.bottomInset + 20 })
            .scrollBar(BarState.Off)
          }
        } else {
          // 离线缓存管理（内容全屏穿透顶栏羽化模糊与悬浮液态玻璃胶囊）
          Column() {
            if (this.offlineTab === 'folders' && this.activeFolderId === '') {
              List({ space: 10 }) {
                // 默认未归档文件夹
                ListItem() {
                  Row({ space: 12 }) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.folder_fill'))
                        .fontSize(22)
                        .fontColor([Tokens.dim])
                    }
                    .width(44)
                    .height(44)
                    .borderRadius(12)
                    .backgroundColor(Tokens.surface2)

                    Column({ space: 3 }) {
                      Text('默认未归档')
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                      Text(this.cachesInFolder('').length + ' 个离线视频')
                        .fontSize(11.5)
                        .fontColor(Tokens.dim2)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(14).fontColor([Tokens.dim2])
                  }
                  .width('100%')
                  .padding(12)
                  .borderRadius(Tokens.rCard)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onClick(() => {
                    Haptics.tap();
                    this.offlineTab = 'all';
                  })
                }

                ForEach(this.cacheFolders, (f: OfflineCacheFolder) => {
                  ListItem() {
                    Row({ space: 12 }) {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.folder_fill'))
                          .fontSize(22)
                          .fontColor([Tokens.accent])
                      }
                      .width(44)
                      .height(44)
                      .borderRadius(12)
                      .backgroundColor(Tokens.accentSoft)

                      Column({ space: 3 }) {
                        Text(f.name)
                          .fontSize(Tokens.fsBody)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.fg)
                        Text(this.cachesInFolder(f.id).length + ' 个离线视频')
                          .fontSize(11.5)
                          .fontColor(Tokens.dim2)
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      SymbolGlyph($r('sys.symbol.trash'))
                        .fontSize(15)
                        .fontColor([Tokens.dim2])
                        .padding(6)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
                        .onClick(() => {
                          Haptics.soft();
                          this.cacheFolders = PrefsStore.deleteCacheFolder(f.id);
                          this.caches = PrefsStore.loadOfflineCaches();
                          Toast.ok('已删除文件夹，视频已保留在全部缓存');
                        })
                    }
                    .width('100%')
                    .padding(12)
                    .borderRadius(Tokens.rCard)
                    .backgroundColor(Mat.cardBg(this.hdsOn))
                    .border(Mat.cardBorder(this.hdsOn))
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                    .onClick(() => {
                      Haptics.tap();
                      this.activeFolderId = f.id;
                    })
                  }
                }, (f: OfflineCacheFolder) => f.id + '_' + this.cachesInFolder(f.id).length)
              }
              .lanes(resolveListColumns(this.winWidthVp, 760), 10)
              .contentStartOffset(this.offlineContentTopPad())
              .contentEndOffset(this.bottomInset + 20)
              .layoutWeight(1)
              .width('100%')
              .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
              .scrollBar(BarState.Off)
            } else if (this.activeOfflineCaches().length === 0 && this.visibleQueueTasks().length === 0) {
              Column() {
                EmptyStateView({
                  symbol: $r('sys.symbol.arrow_down_circle'),
                  title: this.activeFolderId !== '' ? '该文件夹暂无视频' : '暂无离线缓存',
                  desc: this.activeFolderId !== ''
                    ? '在「全部缓存」中点击视频右侧文件夹图标即可归档移入'
                    : '在视频播放页点击「缓存」即可选择分 P 离线保存'
                })
              }
              .layoutWeight(1)
              .width('100%')
              .padding({ top: this.offlineContentTopPad() })
              .justifyContent(FlexAlign.Center)
            } else if (this.isGroupedRootView()) {
              List({ space: 10 }) {
                ListItemGroup({ header: () => { this.offlineListGroupHeader(); }, space: 10 }) {
                  ForEach(
                    this.buildOfflineGroups(this.caches),
                    (g: OfflineCacheGroup) => {
                      ListItem() {
                        if (g.items.length >= 2) {
                          // 多 P / 合集聚合卡片：点击进入按分 P 查看与删除无用 P
                          Row({ space: 10 }) {
                            Stack({ alignContent: Alignment.BottomEnd }) {
                              if (g.cover !== '') {
                                Image(g.cover)
                                  .width('100%')
                                  .height('100%')
                                  .objectFit(ImageFit.Cover)
                                  .backgroundColor(Tokens.surface2)
                              } else {
                                Stack({ alignContent: Alignment.Center }) {
                                  SymbolGlyph($r('sys.symbol.rectangle_stack'))
                                    .fontSize(22)
                                    .fontColor([Tokens.dim2])
                                }
                                .width('100%')
                                .height('100%')
                                .backgroundColor(Tokens.surface2)
                              }

                              Text(g.isSeason ? '合集' : '多P')
                                .fontSize(9.5)
                                .maxFontScale(1.15)
                                .maxLines(1)
                                .fontWeight(FontWeight.Bold)
                                .fontColor(Tokens.accentInk)
                                .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                                .borderRadius(5)
                                .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                                .position({ x: 4, y: 4 })
                                .hitTestBehavior(HitTestMode.None)

                              Text('共 ' + String(g.items.length) + ' P')
                                .fontSize(9.5)
                                .maxFontScale(1.15)
                                .maxLines(1)
                                .fontWeight(FontWeight.Bold)
                                .fontColor('#FFFFFF')
                                .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                                .borderRadius(4)
                                .backgroundColor('#A6000000')
                                .margin({ right: 4, bottom: 4 })
                                .hitTestBehavior(HitTestMode.None)
                            }
                            .width(112)
                            .height(66)
                            .borderRadius(Tokens.rMd)
                            .clip(true)
                            .backgroundColor(Tokens.surface2)
                            .flexShrink(0)

                            Column({ space: 4 }) {
                              Text(g.title)
                                .fontSize(Tokens.fsFoot)
                                .fontWeight(FontWeight.Bold)
                                .fontColor(Tokens.fg)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                              Text(String(g.items.length) + ' 个分P · ' + Format.bytes(g.totalBytes))
                                .fontSize(11)
                                .fontWeight(FontWeight.Medium)
                                .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                              Text('含：' + g.previewParts)
                                .fontSize(11)
                                .fontColor(Tokens.dim2)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                            }
                            .layoutWeight(1)
                            .alignItems(HorizontalAlign.Start)

                            Row({ space: 3 }) {
                              Text('管理分P')
                                .fontSize(11)
                                .fontWeight(FontWeight.Medium)
                                .fontColor(Tokens.dim)
                              SymbolGlyph($r('sys.symbol.chevron_right'))
                                .fontSize(13)
                                .fontColor([Tokens.dim2])
                            }
                            .padding({ left: 8, right: 6, top: 5, bottom: 5 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor(Tokens.surface2)
                            .alignItems(VerticalAlign.Center)
                            .flexShrink(0)
                          }
                          .width('100%')
                          .padding(10)
                          .borderRadius(Tokens.rCard)
                          .backgroundColor(Mat.cardBg(this.hdsOn))
                          .border(Mat.cardBorder(this.hdsOn))
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                          .onClick(() => {
                            Haptics.tap();
                            this.activeGroupKey = g.key;
                          })
                        } else {
                          this.offlineCacheItemCard(g.items[0], this.caches.indexOf(g.items[0]), false, this.caches)
                        }
                      }
                    },
                    (g: OfflineCacheGroup) => 'og_' + g.key + '_' + String(g.items.length) + '_' + String(g.totalBytes) + '_' + (g.items.length > 0 ? (g.items[0].folderId ?? '') : '')
                  )
                }
              }
              .lanes(resolveListColumns(this.winWidthVp, 760), 10)
              .contentStartOffset(this.offlineContentTopPad())
              .contentEndOffset(this.bottomInset + 20)
              .layoutWeight(1)
              .width('100%')
              .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
              .scrollBar(BarState.Off)
            } else {
              List({ space: 10 }) {
                ListItemGroup({ header: () => { this.offlineListGroupHeader(); }, space: 10 }) {
                  ForEach(
                    this.activeOfflineCaches(),
                    (c: OfflineCacheItem, cIdx: number) => {
                      ListItem() {
                        this.offlineCacheItemCard(c, cIdx, this.activeGroupKey !== '', this.activeOfflineCaches())
                      }
                    },
                    (c: OfflineCacheItem) => c.bvid + '_' + c.cid + '_' + (c.folderId ?? '') + '_' + (this.editMode ? 'e' : 'n') + '_' + (this.isKeySelected(this.cacheItemKey(c)) ? '1' : '0')
                  )
                }
              }
              .lanes(resolveListColumns(this.winWidthVp, 760), 10)
              .contentStartOffset(this.offlineContentTopPad())
              .contentEndOffset(this.editMode ? 16 : (this.bottomInset + 20))
              .layoutWeight(1)
              .width('100%')
              .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
              .scrollBar(BarState.Off)
            }

            // 底部批量删除操作栏（管理模式：多选勾选合集中无用 P 一键释放磁盘空间）
            if (this.editMode && this.activeOfflineCaches().length > 0) {
              Row({ space: 10 }) {
                Row({ space: 6 }) {
                  SymbolGlyph(this.isAllVisibleSelected()
                    ? $r('sys.symbol.checkmark_circle_fill')
                    : $r('sys.symbol.list_bullet'))
                    .fontSize(15)
                    .fontColor([this.isAllVisibleSelected() ? Tokens.accent : Tokens.fg])
                  Text(this.isAllVisibleSelected() ? '取消全选' : '全选')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                }
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  this.toggleSelectAllVisible();
                })

                Column({ space: 1 }) {
                  Text('已选 ' + String(this.selectedKeys.length) + ' 项')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  if (this.selectedKeys.length > 0) {
                    Text('可释放 ' + Format.bytes(this.selectedTotalBytes()))
                      .fontSize(10.5)
                      .fontColor(Tokens.dim2)
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Text(this.selectedKeys.length > 0
                  ? ('删除所选 (' + String(this.selectedKeys.length) + ')')
                  : '删除所选')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .padding({ left: 16, right: 16, top: 10, bottom: 10 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.selectedKeys.length > 0 ? Tokens.err : Tokens.dim2)
                  .opacity(this.selectedKeys.length > 0 ? 1 : 0.55)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    this.deleteSelectedCaches();
                  })
              }
              .width('100%')
              .padding({
                left: resolvePagePad(this.winWidthVp),
                right: resolvePagePad(this.winWidthVp),
                top: 10,
                bottom: Math.max(12, this.bottomInset)
              })
              .backgroundColor(Tokens.surface)
              .border({ width: { top: 0.8 }, color: Tokens.line })
              .alignItems(VerticalAlign.Center)
            }

            Row().width(0).height(0)
              .bindSheet($$this.createFolderOpen, this.createFolderSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
                this.createFolderOpen = false;
              }))
            Row().width(0).height(0)
              .bindSheet($$this.moveSheetOpen, this.moveCacheSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
                this.moveSheetOpen = false;
              }))
          }
          .layoutWeight(1)
          .width('100%')
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .title(
      {
        builder: () => { this.pageTopBar(); },
        height: this.mode === 'offline' ? this.offlineTitleH() : FloatingBarSpec.titleH(this.topInset, false)
      },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
    .onShown(() => {
      this.reload();
    })
    .onBackPressed(() => {
      return this.handleOfflineBack();
    })
  }
}

const REL_TABS: SegmentOption[] = [
  { id: 'following', label: '关注' },
  { id: 'follower', label: '粉丝' }
];

/** 关注 / 粉丝关系管理页（含完整关注分组 CRUD 与 UP 主分组分配，对齐 PiliNara） */
@Component
export struct RelationsPage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: RelationsRouteParam = { mid: 0, mode: 'following', title: '关注与粉丝' };
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;

  @State private mode: string = 'following';
  @State private list: RelationUserItem[] = [];
  @State private loading: boolean = true;
  @State private loadingMore: boolean = false;
  @State private hasMore: boolean = false;
  @State private loadError: boolean = false;
  @State private emptyHint: string = '';
  @State private totalCount: number = -1;
  @State private groups: FollowGroupItem[] = [];
  @State private activeTagId: number = -1; // -1 = 全部关注
  @State private createGroupOpen: boolean = false;
  @State private newGroupDraft: string = '';
  @State private assignTarget: RelationUserItem | null = null;
  @State private assignSheetOpen: boolean = false;
  @State private manageTarget: RelationUserItem | null = null;
  @State private manageSheetOpen: boolean = false;
  @State private actionBusyMid: number = 0;
  private pageNum: number = 1;
  private loadSeq: number = 0;

  aboutToAppear(): void {
    this.mode = this.param.mode === 'follower' ? 'follower' : 'following';
    if (this.isSelfAccount()) {
      void this.loadGroups();
    }
    void this.load(true);
  }

  private isSelfAccount(): boolean {
    const myMid: number = BiliHttp.cookieMid();
    return myMid > 0 && (this.param.mid <= 0 || this.param.mid === myMid);
  }

  private resolvedPageTitle(): string {
    const raw: string = this.param.title.trim();
    if (raw === '' || raw === '我的关注' || raw === '我的粉丝') {
      return this.isSelfAccount()
        ? (this.mode === 'follower' ? '我的粉丝' : '我的关注')
        : (this.mode === 'follower' ? '粉丝列表' : '关注列表');
    }
    if (raw.endsWith(' 的关注') || raw.endsWith(' 的粉丝')) {
      const prefix: string = raw.substring(0, raw.length - 4);
      return prefix + (this.mode === 'follower' ? ' 的粉丝' : ' 的关注');
    }
    return raw;
  }

  private activeGroupExpectedTotal(): number {
    if (this.mode !== 'following' || this.activeTagId < 0) {
      return -1;
    }
    for (let i = 0; i < this.groups.length; i++) {
      if (this.groups[i].tagId === this.activeTagId) {
        return Math.max(0, this.groups[i].count);
      }
    }
    return -1;
  }

  private async loadGroups(): Promise<void> {
    this.groups = await BiliUserApi.fetchFollowGroups();
  }

  private async load(reset: boolean): Promise<void> {
    if (!reset && (this.loading || this.loadingMore || !this.hasMore)) {
      return;
    }
    const seq: number = ++this.loadSeq;
    if (reset) {
      this.pageNum = 1;
      this.loading = true;
      this.loadingMore = false;
      this.hasMore = false;
      this.loadError = false;
      this.emptyHint = '';
      this.totalCount = -1;
    } else {
      this.loadingMore = true;
      this.loadError = false;
    }
    const targetMid: number = this.param.mid > 0 ? this.param.mid : BiliHttp.cookieMid();
    const usingGroup: boolean = this.mode === 'following' && this.activeTagId >= 0 && this.isSelfAccount();
    const res: RelationsPageResult = usingGroup
      ? await BiliUserApi.fetchFollowGroupUsers(this.activeTagId, this.pageNum)
      : await BiliUserApi.fetchRelations(targetMid, this.mode, this.pageNum);
    if (seq !== this.loadSeq) {
      return;
    }
    if (!res.ok) {
      this.loadError = true;
      if (reset) {
        this.list = [];
        this.hasMore = false;
        this.emptyHint = res.message;
      }
      this.loading = false;
      this.loadingMore = false;
      return;
    }
    this.loadError = false;
    let addedCount: number = 0;
    let nextList: RelationUserItem[];
    if (reset) {
      const seen: Set<number> = new Set<number>();
      nextList = [];
      for (let i = 0; i < res.items.length; i++) {
        if (!seen.has(res.items[i].mid)) {
          seen.add(res.items[i].mid);
          nextList.push(res.items[i]);
          addedCount += 1;
        }
      }
    } else {
      const seen: Set<number> = new Set<number>();
      nextList = this.list.slice();
      for (let i = 0; i < nextList.length; i++) {
        seen.add(nextList[i].mid);
      }
      for (let i = 0; i < res.items.length; i++) {
        if (!seen.has(res.items[i].mid)) {
          seen.add(res.items[i].mid);
          nextList.push(res.items[i]);
          addedCount += 1;
        }
      }
    }
    this.list = nextList;
    if (res.total >= 0) {
      this.totalCount = res.total;
    } else if (usingGroup) {
      const expected: number = this.activeGroupExpectedTotal();
      if (expected >= 0) {
        this.totalCount = expected;
      }
    }
    let nextHasMore: boolean = res.hasMore && res.items.length > 0;
    if (!reset && addedCount === 0) {
      nextHasMore = false;
    }
    if (this.totalCount >= 0 && nextList.length >= this.totalCount) {
      nextHasMore = false;
    }
    this.hasMore = nextHasMore;
    if (res.items.length > 0) {
      this.pageNum += 1;
    }
    this.loading = false;
    this.loadingMore = false;
  }

  @Builder
  createGroupSheet() {
    Column({ space: 12 }) {
      Text('新建关注分组')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')
      TextInput({ text: this.newGroupDraft, placeholder: '输入分组名称（如：数码、音乐、游戏）' })
        .width('100%')
        .height(40)
        .fontSize(Tokens.fsBody)
        .fontColor(Tokens.fg)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .onChange((v: string) => { this.newGroupDraft = v; })
      Text('创建分组')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accentInk)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 11, bottom: 11 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accent)
        .onClick(() => {
          const nm: string = this.newGroupDraft.trim();
          if (nm === '') {
            Toast.info('请输入分组名');
            return;
          }
          void BiliUserApi.createFollowGroup(nm).then((ok: boolean) => {
            if (ok) {
              this.newGroupDraft = '';
              this.createGroupOpen = false;
              Haptics.success();
              Toast.ok('已新建分组「' + nm + '」');
              void this.loadGroups();
            } else {
              Toast.err('创建分组失败');
            }
          });
        })
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 })
  }

  @Builder
  assignGroupSheet() {
    Column({ space: 10 }) {
      Text(this.assignTarget !== null ? ('设置「' + this.assignTarget.uname + '」的分组') : '分配关注分组')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')
      ForEach(this.groups, (g: FollowGroupItem) => {
        Row() {
          Text(g.name + ' (' + g.count + ')')
            .fontSize(Tokens.fsBody)
            .fontColor(Tokens.fg)
            .layoutWeight(1)
          Text('移入')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.accent)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
        }
        .width('100%')
        .padding(12)
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface2)
        .onClick(() => {
          if (this.assignTarget !== null) {
            const target: RelationUserItem = this.assignTarget;
            void BiliUserApi.assignFollowGroups(target.mid, [g.tagId]).then((ok: boolean) => {
              this.assignSheetOpen = false;
              if (ok) {
                Haptics.success();
                Toast.ok('已移入「' + g.name + '」');
                void this.loadGroups();
              } else {
                Toast.err('分配分组失败');
              }
            });
          }
        })
      }, (g: FollowGroupItem) => String(g.tagId))
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 })
  }

  private findUserIndexByMid(mid: number): number {
    for (let i = 0; i < this.list.length; i++) {
      if (this.list[i].mid === mid) {
        return i;
      }
    }
    return -1;
  }

  private removeUserFromList(mid: number): void {
    const nextList: RelationUserItem[] = this.list.filter((item: RelationUserItem) => item.mid !== mid);
    if (nextList.length !== this.list.length) {
      this.list = nextList;
      if (this.totalCount > 0) {
        this.totalCount = Math.max(nextList.length, this.totalCount - 1);
      }
    }
  }

  private updateUserFollowState(mid: number, followed: boolean, mutual: boolean): void {
    const idx: number = this.findUserIndexByMid(mid);
    if (idx < 0) {
      return;
    }
    const cur: RelationUserItem = this.list[idx];
    const cloned: RelationUserItem[] = this.list.slice();
    cloned[idx] = {
      mid: cur.mid,
      uname: cur.uname,
      face: cur.face,
      sign: cur.sign,
      isFollowed: followed,
      isMutual: mutual
    };
    this.list = cloned;
  }

  private openManageSheet(u: RelationUserItem): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录');
      return;
    }
    Haptics.tap();
    this.manageTarget = u;
    this.manageSheetOpen = true;
  }

  private async executeFollowChange(u: RelationUserItem, nextFollow: boolean, removeOnUnfollow: boolean): Promise<void> {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录');
      return;
    }
    if (this.actionBusyMid === u.mid) {
      return;
    }
    this.actionBusyMid = u.mid;
    const res: RelationActionResult = await BiliUserApi.modifyRelationDetailed(u.mid, nextFollow ? 1 : 2);
    this.actionBusyMid = 0;
    if (res.ok) {
      Haptics.success();
      if (!nextFollow && removeOnUnfollow) {
        this.removeUserFromList(u.mid);
        if (this.isSelfAccount()) {
          void this.loadGroups();
        }
      } else {
        const nextMutual: boolean = nextFollow && this.mode === 'follower' && this.isSelfAccount();
        this.updateUserFollowState(u.mid, nextFollow, nextMutual);
      }
      AppStorage.setOrCreate('authRefreshTick', Date.now());
      Toast.ok(nextFollow ? (this.mode === 'follower' && this.isSelfAccount() ? '已回关' : '已关注') : '已取消关注');
    } else {
      Toast.err(res.message !== '' ? res.message : '操作失败');
    }
  }

  private async executeRemoveFollower(u: RelationUserItem): Promise<void> {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录');
      return;
    }
    if (this.actionBusyMid === u.mid) {
      return;
    }
    this.actionBusyMid = u.mid;
    const res: RelationActionResult = await BiliUserApi.removeFollower(u.mid);
    this.actionBusyMid = 0;
    if (res.ok) {
      Haptics.success();
      this.removeUserFromList(u.mid);
      AppStorage.setOrCreate('authRefreshTick', Date.now());
      Toast.ok('已移除粉丝');
    } else {
      Toast.err(res.message !== '' ? res.message : '移除粉丝失败');
    }
  }

  private handleFollowPillClick(u: RelationUserItem): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录');
      return;
    }
    if (u.isFollowed) {
      if (this.isSelfAccount()) {
        this.openManageSheet(u);
      } else {
        void this.executeFollowChange(u, false, false);
      }
    } else {
      void this.executeFollowChange(u, true, false);
    }
  }

  @Builder
  manageUserSheet() {
    Column({ space: 10 }) {
      if (this.manageTarget !== null) {
        Row({ space: 10 }) {
          Image(this.manageTarget.face)
            .width(40)
            .height(40)
            .borderRadius(20)
            .objectFit(ImageFit.Cover)
            .backgroundColor(Tokens.surface2)
          Column({ space: 2 }) {
            Text(PrefsStore.formatUpName(this.manageTarget.mid, this.manageTarget.uname))
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.mode === 'follower' ? '管理粉丝关系（移除后对方将不再关注你）' : '管理已关注 UP 主')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding({ bottom: 4 })

        if (this.mode === 'following' && this.isSelfAccount() && this.groups.length > 0 && this.manageTarget.isFollowed) {
          Text('调整关注分组')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .textAlign(TextAlign.Center)
            .width('100%')
            .padding({ top: 12, bottom: 12 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              const target: RelationUserItem | null = this.manageTarget;
              this.manageSheetOpen = false;
              if (target !== null) {
                Haptics.tap();
                this.assignTarget = target;
                this.assignSheetOpen = true;
              }
            })
        }

        if (this.manageTarget.isFollowed) {
          Text('取消关注')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.err)
            .textAlign(TextAlign.Center)
            .width('100%')
            .padding({ top: 12, bottom: 12 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              const target: RelationUserItem | null = this.manageTarget;
              this.manageSheetOpen = false;
              if (target !== null) {
                Haptics.warn();
                void this.executeFollowChange(target, false, this.mode === 'following' && this.isSelfAccount());
              }
            })
        } else if (this.mode === 'follower' && this.isSelfAccount()) {
          Text('回关 TA')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .textAlign(TextAlign.Center)
            .width('100%')
            .padding({ top: 12, bottom: 12 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.accentSoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              const target: RelationUserItem | null = this.manageTarget;
              this.manageSheetOpen = false;
              if (target !== null) {
                Haptics.tap();
                void this.executeFollowChange(target, true, false);
              }
            })
        }

        if (this.mode === 'follower' && this.isSelfAccount()) {
          Text('移除粉丝')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.err)
            .textAlign(TextAlign.Center)
            .width('100%')
            .padding({ top: 12, bottom: 12 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              const target: RelationUserItem | null = this.manageTarget;
              this.manageSheetOpen = false;
              if (target !== null) {
                Haptics.warn();
                void this.executeRemoveFollower(target);
              }
            })
        }

        Text('查看 TA 的空间')
          .fontSize(Tokens.fsBody)
          .fontColor(Tokens.fg)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 12, bottom: 12 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            const target: RelationUserItem | null = this.manageTarget;
            this.manageSheetOpen = false;
            if (target !== null) {
              Haptics.tap();
              const p: UpSpaceRouteParam = { mid: target.mid, name: target.uname, face: target.face };
              this.stack.pushPathByName('up_space', p);
            }
          })

        Text('取消')
          .fontSize(Tokens.fsBody)
          .fontColor(Tokens.dim)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 10, bottom: 10 })
          .onClick(() => {
            this.manageSheetOpen = false;
          })
      }
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 12, bottom: this.bottomInset + 20 })
  }

  @Builder
  relationsLoadMoreFooter() {
    Row({ space: 8 }) {
      if (this.loadingMore) {
        LoadingProgress().width(16).height(16).color(Tokens.accent)
        Text('正在加载...')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
      } else if (this.loadError) {
        Text('加载失败，点击重试')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.accent)
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .onClick(() => {
            Haptics.tap();
            void this.load(false);
          })
      } else if (this.hasMore) {
        Text('加载更多')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim)
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            Haptics.tap();
            void this.load(false);
          })
      } else {
        Text('已加载全部 · 共 ' + this.list.length + ' 人')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .padding({ top: 12, bottom: this.bottomInset + 24 })
  }

  @Builder
  pageTopBar() {
    SubPageHeader({
      title: this.resolvedPageTitle(),
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Column() {
        Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

        Row() {
          SlidingSegment({
            options: REL_TABS,
            selected: this.mode,
            compact: true,
            onSelect: (id: string) => {
              this.mode = id;
              this.activeTagId = -1;
              void this.load(true);
            }
          })
          Blank()
          if (this.mode === 'following' && this.isSelfAccount()) {
            Text('+ 新建分组')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .onClick(() => {
                Haptics.tap();
                this.createGroupOpen = true;
              })
          }
        }
        .width('100%')
        .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), bottom: 8 })

        // 关注分组筛选与长按删除条（本人账号）
        if (this.mode === 'following' && this.isSelfAccount() && this.groups.length > 0) {
          Scroll() {
            Row({ space: 6 }) {
              Text('全部关注')
                .fontSize(11.5)
                .fontWeight(this.activeTagId < 0 ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.activeTagId < 0 ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.activeTagId < 0 ? Tokens.accent : Tokens.surface2)
                .onClick(() => {
                  Haptics.tick();
                  this.activeTagId = -1;
                  void this.load(true);
                })
              ForEach(this.groups, (g: FollowGroupItem) => {
                Text(g.name + ' ' + g.count)
                  .fontSize(11.5)
                  .fontWeight(this.activeTagId === g.tagId ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.activeTagId === g.tagId ? Tokens.accentInk : Tokens.fg)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.activeTagId === g.tagId ? Tokens.accent : Tokens.surface2)
                  .onClick(() => {
                    Haptics.tick();
                    this.activeTagId = g.tagId;
                    void this.load(true);
                  })
                  .gesture(
                    LongPressGesture({ repeat: false, duration: 480 })
                      .onAction(() => {
                        if (g.tagId > 0) {
                          Haptics.warn();
                          void BiliUserApi.deleteFollowGroup(g.tagId).then((ok: boolean) => {
                            if (ok) {
                              Toast.ok('已删除分组「' + g.name + '」');
                              if (this.activeTagId === g.tagId) {
                                this.activeTagId = -1;
                              }
                              void this.loadGroups();
                              void this.load(true);
                            } else {
                              Toast.err('系统内置分组不可删除');
                            }
                          });
                        }
                      })
                  )
              }, (g: FollowGroupItem) => String(g.tagId) + '_' + g.count)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), bottom: 10 })
        }

        if (this.loading && this.list.length === 0) {
          Column() {
            LoadingProgress().width(30).height(30).color(Tokens.accent)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.list.length === 0) {
          EmptyStateView({
            symbol: $r('sys.symbol.person_2'),
            title: this.emptyHint !== ''
              ? this.emptyHint
              : (this.mode === 'follower' ? '暂无粉丝数据或已设隐私' : '暂无关注列表')
          })
        } else {
          List({ space: 10 }) {
            ListItemGroup({ space: 10, footer: () => { this.relationsLoadMoreFooter(); } }) {
              ForEach(this.list, (u: RelationUserItem) => {
                ListItem() {
                  Row({ space: 10 }) {
                    Image(u.face)
                      .width(42)
                      .height(42)
                      .borderRadius(21)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface2)
                      .flexShrink(0)
                    Column({ space: 3 }) {
                      Text(PrefsStore.formatUpName(u.mid, u.uname))
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                      if (u.sign !== '') {
                        Text(u.sign)
                          .fontSize(Tokens.fsCaption)
                          .fontColor(Tokens.dim2)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width('100%')
                      }
                    }
                    .layoutWeight(1)
                    .constraintSize({ minWidth: 0 })
                    .alignItems(HorizontalAlign.Start)

                    Row({ space: 6 }) {
                      if (this.mode === 'following' && this.isSelfAccount() && this.groups.length > 0 && u.isFollowed) {
                        Text('分组')
                          .fontSize(11)
                          .fontColor(Tokens.accent)
                          .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(Tokens.accentSoft)
                          .flexShrink(0)
                          .onClick(() => {
                            Haptics.tap();
                            this.assignTarget = u;
                            this.assignSheetOpen = true;
                          })
                      }

                      Row({ space: 3 }) {
                        Text(u.isFollowed
                          ? (u.isMutual ? '已互粉' : '已关注')
                          : (this.mode === 'follower' && this.isSelfAccount() ? '回关' : '+ 关注'))
                          .fontSize(Tokens.fsCaption)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(u.isFollowed ? Tokens.dim : Tokens.accentInk)
                        if (u.isFollowed && this.isSelfAccount()) {
                          SymbolGlyph($r('sys.symbol.chevron_down'))
                            .fontSize(10)
                            .fontColor([Tokens.dim2])
                        }
                      }
                      .padding({ left: 11, right: (u.isFollowed && this.isSelfAccount()) ? 9 : 11, top: 6, bottom: 6 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(u.isFollowed ? Tokens.surface2 : Tokens.accent)
                      .opacity(this.actionBusyMid === u.mid ? 0.55 : 1)
                      .alignItems(VerticalAlign.Center)
                      .flexShrink(0)
                      .onClick(() => {
                        this.handleFollowPillClick(u);
                      })

                      if (this.mode === 'follower' && this.isSelfAccount()) {
                        Text('移除')
                          .fontSize(Tokens.fsCaption)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.err)
                          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(Tokens.surface2)
                          .opacity(this.actionBusyMid === u.mid ? 0.55 : 1)
                          .flexShrink(0)
                          .onClick(() => {
                            this.openManageSheet(u);
                          })
                      }
                    }
                    .alignItems(VerticalAlign.Center)
                    .flexShrink(0)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  .padding(12)
                  .borderRadius(Tokens.rCard)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .onClick(() => {
                    Haptics.tap();
                    const p: UpSpaceRouteParam = { mid: u.mid, name: u.uname, face: u.face };
                    this.stack.pushPathByName('up_space', p);
                  })
                }
              }, (u: RelationUserItem) => this.mode + '_' + this.activeTagId + '_' + u.mid + '_' + (u.isFollowed ? '1' : '0') + '_' + (u.isMutual ? 'm' : 'n') + '_' + (this.actionBusyMid === u.mid ? 'b' : 'i'))
            }
          }
          .lanes(resolveListColumns(this.winWidthVp), 10)
          .layoutWeight(1)
          .width('100%')
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
          .scrollBar(BarState.Off)
          .onReachEnd(() => {
            if (this.hasMore && !this.loading && !this.loadingMore && !this.loadError) {
              void this.load(false);
            }
          })
        }

        Row().width(0).height(0)
          .bindSheet($$this.createGroupOpen, this.createGroupSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.createGroupOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.assignSheetOpen, this.assignGroupSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.assignSheetOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.manageSheetOpen, this.manageUserSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.manageSheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
