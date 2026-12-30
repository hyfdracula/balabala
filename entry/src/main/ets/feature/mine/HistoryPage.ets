import { resolveListColumns, resolvePagePad } from '../../common/Adaptive';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import {
  EmptyStateView,
  FloatingBarSpec,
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
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { VideoCardItem } from '../../common/Types';
import {
  BiliUserApi,
  HistoryPageResult,
  LiveRoomBrief,
  LiveRoomsStatusBatchResult
} from '../../core/api/BiliUserApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { WatchProgressSync } from '../../core/storage/WatchProgressSync';
import {
  VideoListBoxLayout,
  resolvePlayerPanelUsesSurfaceBg,
  resolveVideoListBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';
import { makeSettingsAnchorParam } from '../settings/SettingsRegistry';
import { HistoryCardRow, HistoryRowEntry } from './HistoryCardRow';
import {
  findSingleDeletedKeyIndex,
  HISTORY_DELETE_GUARD_MS,
  HISTORY_LIVE_AUTO_REFRESH_COOLDOWN_MS,
  HISTORY_LOCAL_MERGE_WINDOW_SEC,
  HistoryEmptyActionKind,
  HistoryEmptyGuide,
  HistoryMutationPlan,
  historyEffectiveWatchTs,
  historyItemKey,
  HistoryReturnSyncAction,
  HistoryReturnSyncPlan,
  historyRowStableKey,
  mergeCloudHistoryWithRecentLocal,
  resolveHistoryEmptyGuide,
  resolveHistoryMutationPlan,
  resolveHistoryReturnSyncPlan,
  resolveHistoryVisibleTickAction,
  selectLocalHistoryForTab,
  shouldUseLocalHistorySource
} from './HistoryHelpers';
import { mergeLocalWatchProgressCards, pushVideoFromCard } from './MineNavHelper';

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
  @StorageLink(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP) titleBtnRightReserveVp: number = 0;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_TOP_BAR_ON) glassTopBarOn: boolean = GLASS_TOP_BAR_ON_DEFAULT;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('audioActive') audioActive: boolean = false;
  @StorageLink('audioPlayerSheetOpen') audioPlayerSheetOpen: boolean = false;
  @StorageLink('audioMiniRightMode') audioMiniRightMode: boolean = false;
  @StorageLink(StorageKeys.MINE_HISTORY_TICK) @Watch('onHistoryTick') mineHistoryTick: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private listBox(): VideoListBoxLayout {
    return resolveVideoListBoxLayout(
      this.playerInfoBoxStyle,
      resolveListColumns(this.winWidthVp, 720),
      resolvePagePad(this.winWidthVp)
    );
  }

  private pageRootBg(): string {
    return resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark) ? this.pal.surface : this.pal.bg;
  }
  @StorageLink(StorageKeys.GENERAL_REV) @Watch('onGeneralPrefsChanged') generalRev: number = 0;
  @StorageLink(StorageKeys.AUTH_REFRESH_TICK) @Watch('onAuthRefreshChanged') authRefreshTick: number = 0;

  @State private allVisibleCount: number = 0;
  @State private archiveVisibleCount: number = 0;
  @State private liveVisibleCount: number = 0;
  @State private allTotalCount: number = 0;
  @State private archiveTotalCount: number = 0;
  @State private liveTotalCount: number = 0;
  @State private hasAnyHistoryItems: boolean = false;
  @State private liveNowVisibleCount: number = 0;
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
  @State private incognitoMode: boolean = PrefsStore.settings().incognitoMode;
  @State private loggedIn: boolean = BiliHttp.hasLoginCookie();
  @State private localOnly: boolean = PrefsStore.loadHistoryLocalOnly();

  private allItems: VideoCardItem[] = [];
  private archiveItems: VideoCardItem[] = [];
  private liveItems: VideoCardItem[] = [];
  private readonly allDataSource: ArrayDataSource<HistoryRowEntry> = new ArrayDataSource<HistoryRowEntry>();
  private readonly archiveDataSource: ArrayDataSource<HistoryRowEntry> = new ArrayDataSource<HistoryRowEntry>();
  private readonly liveDataSource: ArrayDataSource<HistoryRowEntry> = new ArrayDataSource<HistoryRowEntry>();
  private readonly tabEntryCache: Record<string, Map<string, HistoryRowEntry>> = {
    'all': new Map<string, HistoryRowEntry>(),
    'archive': new Map<string, HistoryRowEntry>(),
    'live': new Map<string, HistoryRowEntry>()
  };
  private readonly tabRenderedKeys: Record<string, string[]> = { 'all': [], 'archive': [], 'live': [] };
  private readonly allScroller: Scroller = new Scroller();
  private readonly archiveScroller: Scroller = new Scroller();
  private readonly liveScroller: Scroller = new Scroller();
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
  private historyTickTimer: number = -1;
  private returnSyncTimer: number = -1;
  private selfEmitTick: number = 0;
  private pageVisible: boolean = true;
  private pendingAuthReload: boolean = false;
  private pendingHistoryTick: boolean = false;
  private deletedKeyUntilMs: Map<string, number> = new Map<string, number>();
  private clearedAllUntilMs: number = 0;
  private pageDisposed: boolean = false;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('history');

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.pageVisible = true;
    this.incognitoMode = PrefsStore.settings().incognitoMode;
    this.loggedIn = BiliHttp.hasLoginCookie();
    this.localOnly = PrefsStore.loadHistoryLocalOnly();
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
    this.pageVisible = false;
    this.pageTrans.unbind();
    Motion.endTransitionPriority('history_swiper');
    this.cancelSearchDebounce();
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
    this.cancelPendingSyncTimers();
  }

  private cancelPendingSyncTimers(): void {
    if (this.historyTickTimer >= 0) {
      clearTimeout(this.historyTickTimer);
      this.historyTickTimer = -1;
    }
    if (this.returnSyncTimer >= 0) {
      clearTimeout(this.returnSyncTimer);
      this.returnSyncTimer = -1;
    }
  }

  private emitSelfHistoryTick(): void {
    const tick: number = Date.now();
    this.selfEmitTick = tick;
    AppStorage.setOrCreate(StorageKeys.MINE_HISTORY_TICK, tick);
  }

  private onGeneralPrefsChanged(): void {
    this.incognitoMode = PrefsStore.settings().incognitoMode;
  }

  private onAuthRefreshChanged(): void {
    const nextLogin: boolean = BiliHttp.hasLoginCookie();
    if (nextLogin === this.loggedIn) {
      return;
    }
    this.loggedIn = nextLogin;
    this.tabLoaded['all'] = false;
    this.tabLoaded['archive'] = false;
    this.tabLoaded['live'] = false;
    if (this.pageVisible && !this.pageDisposed) {
      void this.loadTab(this.historyTab, true);
    } else {
      this.pendingAuthReload = true;
    }
  }

  private onHistoryTick(): void {
    if (this.pageDisposed || this.mineHistoryTick === 0 || this.mineHistoryTick === this.selfEmitTick) {
      return;
    }
    if (!this.pageVisible) {
      this.pendingHistoryTick = true;
      return;
    }
    if (this.historyTickTimer >= 0) {
      clearTimeout(this.historyTickTimer);
    }
    this.historyTickTimer = setTimeout(() => {
      this.historyTickTimer = -1;
      if (this.pageDisposed || !this.pageVisible) {
        return;
      }
      const action: HistoryReturnSyncAction = resolveHistoryVisibleTickAction(
        this.itemsOf(this.historyTab).length,
        Date.now() < this.clearedAllUntilMs
      );
      if (action === 'full_reload') {
        this.reloadCurrentTabSilently();
      } else if (HeroTransition.isPopInFlight()) {
        this.scheduleReturnSync(() => {
          this.refreshVisibleProgress();
        });
      } else {
        this.refreshVisibleProgress();
      }
    }, 160);
  }

  private scheduleReturnSync(task: () => void): void {
    if (this.returnSyncTimer >= 0) {
      clearTimeout(this.returnSyncTimer);
      this.returnSyncTimer = -1;
    }
    if (!HeroTransition.isPopInFlight()) {
      task();
      return;
    }
    const waitMs: number = HeroTransition.playerCloseDuration(false, this.animationSpeed) + 40;
    this.returnSyncTimer = setTimeout(() => {
      this.returnSyncTimer = -1;
      if (this.pageDisposed || !this.pageVisible) {
        return;
      }
      task();
    }, waitMs);
  }

  private reloadCurrentTabSilently(): void {
    const activeTab: string = this.historyTab;
    for (let i = 0; i < HISTORY_FILTER_TABS.length; i++) {
      const id: string = HISTORY_FILTER_TABS[i].id;
      if (id !== activeTab) {
        this.tabLoaded[id] = false;
      }
    }
    const hasShownItems: boolean = this.itemsOf(activeTab).length > 0;
    void this.loadTab(activeTab, true, hasShownItems);
  }

  private activeDeletedKeys(nowMs: number): Set<string> {
    const out: Set<string> = new Set<string>();
    const expired: string[] = [];
    this.deletedKeyUntilMs.forEach((untilMs: number, key: string) => {
      if (untilMs > nowMs) {
        out.add(key);
      } else {
        expired.push(key);
      }
    });
    for (let i = 0; i < expired.length; i++) {
      this.deletedKeyUntilMs.delete(expired[i]);
    }
    return out;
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
    this.syncTabDataSource(tab);
  }

  private dataSourceOf(tab: string): ArrayDataSource<HistoryRowEntry> {
    if (tab === 'archive') {
      return this.archiveDataSource;
    }
    if (tab === 'live') {
      return this.liveDataSource;
    }
    return this.allDataSource;
  }

  private scrollerOf(tab: string): Scroller {
    if (tab === 'archive') {
      return this.archiveScroller;
    }
    if (tab === 'live') {
      return this.liveScroller;
    }
    return this.allScroller;
  }

  private visibleCountOf(tab: string): number {
    if (tab === 'archive') {
      return this.archiveVisibleCount;
    }
    if (tab === 'live') {
      return this.liveVisibleCount;
    }
    return this.allVisibleCount;
  }

  private setVisibleCountOf(tab: string, n: number): void {
    if (tab === 'archive') {
      if (this.archiveVisibleCount !== n) {
        this.archiveVisibleCount = n;
      }
    } else if (tab === 'live') {
      if (this.liveVisibleCount !== n) {
        this.liveVisibleCount = n;
      }
    } else {
      if (this.allVisibleCount !== n) {
        this.allVisibleCount = n;
      }
    }
  }

  private totalCountOf(tab: string): number {
    if (tab === 'archive') {
      return this.archiveTotalCount;
    }
    if (tab === 'live') {
      return this.liveTotalCount;
    }
    return this.allTotalCount;
  }

  private setTotalCountOf(tab: string, n: number): void {
    if (tab === 'archive') {
      if (this.archiveTotalCount !== n) {
        this.archiveTotalCount = n;
      }
    } else if (tab === 'live') {
      if (this.liveTotalCount !== n) {
        this.liveTotalCount = n;
      }
    } else {
      if (this.allTotalCount !== n) {
        this.allTotalCount = n;
      }
    }
  }

  private syncTabDataSource(tab: string): void {
    const filtered: VideoCardItem[] = this.filteredItemsOf(tab);
    let cache: Map<string, HistoryRowEntry> | undefined = this.tabEntryCache[tab];
    if (cache === undefined) {
      cache = new Map<string, HistoryRowEntry>();
      this.tabEntryCache[tab] = cache;
    }
    const rows: HistoryRowEntry[] = [];
    const nextKeys: string[] = [];
    const seenKeys: Set<string> = new Set<string>();
    for (let i = 0; i < filtered.length; i++) {
      const it: VideoCardItem = filtered[i];
      const stableKey: string = this.historyKeyOf(it);
      const rowKey: string = historyRowStableKey(tab, it);
      if (seenKeys.has(rowKey)) {
        continue;
      }
      seenKeys.add(rowKey);
      let entry: HistoryRowEntry | undefined = cache.get(stableKey);
      if (entry !== undefined) {
        entry.updateFrom(it);
      } else {
        entry = new HistoryRowEntry(stableKey, it);
        cache.set(stableKey, entry);
      }
      rows.push(entry);
      nextKeys.push(rowKey);
    }

    if (this.appliedKeyword.trim() === '') {
      const staleKeys: string[] = [];
      cache.forEach((_v: HistoryRowEntry, k: string) => {
        if (!seenKeys.has(tab + '_' + k)) {
          staleKeys.push(k);
        }
      });
      for (let i = 0; i < staleKeys.length; i++) {
        cache.delete(staleKeys[i]);
      }
    }

    const ds: ArrayDataSource<HistoryRowEntry> = this.dataSourceOf(tab);
    const prevKeys: string[] = this.tabRenderedKeys[tab] ?? [];
    const singleDelIdx: number = findSingleDeletedKeyIndex(prevKeys, nextKeys);
    if (singleDelIdx >= 0 && singleDelIdx < ds.totalCount()) {
      ds.removeAt(singleDelIdx);
    } else {
      ds.sync(
        rows,
        (row: HistoryRowEntry) => tab + '_' + row.stableKey,
        (a: HistoryRowEntry, b: HistoryRowEntry) => a === b
      );
    }
    this.tabRenderedKeys[tab] = nextKeys;
    this.setVisibleCountOf(tab, rows.length);
    this.setTotalCountOf(tab, this.itemsOf(tab).length);
    const nextAny: boolean = this.allItems.length > 0 || this.archiveItems.length > 0 || this.liveItems.length > 0;
    if (this.hasAnyHistoryItems !== nextAny) {
      this.hasAnyHistoryItems = nextAny;
    }
    if (tab === 'live') {
      const nextLiveNow: number = this.countLiveNowItems(filtered);
      if (this.liveNowVisibleCount !== nextLiveNow) {
        this.liveNowVisibleCount = nextLiveNow;
      }
    }
  }

  private syncAllTabDataSources(): void {
    this.syncTabDataSource('all');
    this.syncTabDataSource('archive');
    this.syncTabDataSource('live');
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
    return this.hasAnyHistoryItems;
  }

  private ensureTabLoaded(tab: string): void {
    if (!this.tabLoaded[tab] && !this.loadingOf(tab)) {
      void this.loadTab(tab, true);
    } else if (tab === 'live' && this.liveItems.length > 0 && !this.liveStatusRefreshing &&
      (Date.now() - this.lastLiveStatusRefreshMs) >= HISTORY_LIVE_AUTO_REFRESH_COOLDOWN_MS) {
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

  private mutationPlan(): HistoryMutationPlan {
    return resolveHistoryMutationPlan(this.loggedIn, this.localOnly);
  }

  private setLocalOnlyMode(next: boolean, showToast: boolean = true): void {
    if (next === this.localOnly) {
      return;
    }
    this.localOnly = next;
    PrefsStore.saveHistoryLocalOnly(next);
    this.liveStatusRefreshSeq += 1;
    this.liveStatusRefreshing = false;
    this.lastLiveStatusRefreshMs = 0;
    for (let i = 0; i < HISTORY_FILTER_TABS.length; i++) {
      const id: string = HISTORY_FILTER_TABS[i].id;
      this.tabLoadSeq[id] = (this.tabLoadSeq[id] ?? 0) + 1;
      this.tabLoaded[id] = false;
      this.tabNextMax[id] = 0;
      this.tabNextViewAt[id] = 0;
      this.tabNextBusiness[id] = '';
      this.tabLastAutoLoadMs[id] = 0;
      this.setItemsOf(id, []);
      this.setHasMoreOf(id, false);
      this.setLoadingMoreOf(id, false);
      this.setLoadingOf(id, false);
    }
    this.syncSearchRowVisible();
    if (showToast) {
      Haptics.tick();
      if (next) {
        Toast.info(this.loggedIn ? '已切换为仅查看本机记录' : '已固定仅查看本机记录');
      } else {
        Toast.info(this.loggedIn ? '已切换为全部历史（云端与本机）' : '已切回全部历史（登录后可同步云端）');
      }
    }
    void this.loadTab(this.historyTab, true, next && this.historyTab !== 'live');
  }

  private historyKeyOf(it: VideoCardItem): string {
    return historyItemKey(it);
  }

  private localHistoryForTab(tab: string, applyDeleteGuard: boolean = false): VideoCardItem[] {
    if (applyDeleteGuard) {
      const nowMs: number = Date.now();
      return selectLocalHistoryForTab(
        PrefsStore.loadLocalHistory(),
        tab,
        this.activeDeletedKeys(nowMs),
        nowMs < this.clearedAllUntilMs
      );
    }
    return selectLocalHistoryForTab(PrefsStore.loadLocalHistory(), tab);
  }

  private mergeFirstPageWithLocal(cloudItems: VideoCardItem[], tab: string, cloudOk: boolean): VideoCardItem[] {
    const nowMs: number = Date.now();
    return mergeCloudHistoryWithRecentLocal(
      cloudItems,
      this.localHistoryForTab(tab),
      Math.floor(nowMs / 1000),
      this.activeDeletedKeys(nowMs),
      HISTORY_LOCAL_MERGE_WINDOW_SEC,
      cloudOk,
      nowMs < this.clearedAllUntilMs
    );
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
      const timeDiff: number = historyEffectiveWatchTs(b.item) - historyEffectiveWatchTs(a.item);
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
            liveStatus: fallbackStatus,
            localWatchedAtSec: cur.localWatchedAtSec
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
        liveStatus: st,
        localWatchedAtSec: cur.localWatchedAtSec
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
      this.setItemsOf('all', this.applyLiveStatusBatchToList(this.allItems, batch, false));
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
      this.setItemsOf('live', this.sortLiveHistoryItems(updatedCurrent));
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
    if (this.pageDisposed || !this.pageVisible || HeroTransition.isPopInFlight() ||
      this.historyTab !== tab || this.appliedKeyword !== '') {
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

  private async loadTab(tab: string, reset: boolean, silent: boolean = false): Promise<void> {
    if (!reset && (this.loadingOf(tab) || this.loadingMoreOf(tab) || !this.hasMoreOf(tab))) {
      return;
    }
    const seq: number = (this.tabLoadSeq[tab] ?? 0) + 1;
    this.tabLoadSeq[tab] = seq;
    if (reset) {
      if (!silent) {
        this.setLoadingOf(tab, true);
      }
      this.setLoadingMoreOf(tab, false);
      this.tabNextMax[tab] = 0;
      this.tabNextViewAt[tab] = 0;
      this.tabNextBusiness[tab] = '';
      this.tabLastAutoLoadMs[tab] = 0;
    } else {
      this.setLoadingMoreOf(tab, true);
    }
    let nextItems: VideoCardItem[] = [];
    const useLocalOnlySource: boolean = shouldUseLocalHistorySource(BiliHttp.hasLoginCookie(), this.localOnly);
    if (!useLocalOnlySource) {
      const merged: VideoCardItem[] = reset ? [] : this.itemsOf(tab).slice();
      const seen: Set<string> = new Set<string>();
      for (let i = 0; i < merged.length; i++) {
        seen.add(this.historyKeyOf(merged[i]));
      }
      const initialCount: number = merged.length;
      let rounds: number = 0;
      let hasMoreNow: boolean = false;
      let anyCloudOk: boolean = false;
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
        if (res.ok !== false) {
          anyCloudOk = true;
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
      nextItems = reset ? this.mergeFirstPageWithLocal(merged, tab, anyCloudOk) : merged;
    } else {
      nextItems = this.localHistoryForTab(tab, !this.localOnly);
      this.setHasMoreOf(tab, false);
    }

    if (reset && !silent) {
      await Motion.awaitTransitionSettle(500);
      if (this.pageDisposed || seq !== this.tabLoadSeq[tab]) {
        return;
      }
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
            this.setItemsOf('all', this.applyLiveStatusBatchToList(this.allItems, enriched.batch, false));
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
    return mergeLocalWatchProgressCards(list);
  }

  private refreshVisibleProgress(): void {
    const nextAll: VideoCardItem[] | null = this.refreshProgressInList(this.allItems);
    if (nextAll !== null) {
      this.setItemsOf('all', nextAll);
    }
    const nextArc: VideoCardItem[] | null = this.refreshProgressInList(this.archiveItems);
    if (nextArc !== null) {
      this.setItemsOf('archive', nextArc);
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
    const plan: HistoryMutationPlan = this.mutationPlan();
    Haptics.soft();
    const targetKey: string = this.historyKeyOf(item);
    if (plan.useCloudGuard) {
      this.deletedKeyUntilMs.set(targetKey, Date.now() + HISTORY_DELETE_GUARD_MS);
    }
    PrefsStore.deleteLocalHistoryEntry(item);
    if (plan.useCloudGuard) {
      WatchProgressSync.onHistoryItemDeleted(item.bvid, item.epId ?? 0);
    }
    this.setItemsOf('all', this.allItems.filter((v: VideoCardItem) => this.historyKeyOf(v) !== targetKey));
    this.setItemsOf('archive', this.archiveItems.filter((v: VideoCardItem) => this.historyKeyOf(v) !== targetKey));
    this.setItemsOf('live', this.liveItems.filter((v: VideoCardItem) => this.historyKeyOf(v) !== targetKey));
    this.syncSearchRowVisible();
    const biz: string = item.historyBusiness !== undefined && item.historyBusiness !== ''
      ? item.historyBusiness
      : (item.isLive ? 'live' : (item.isBangumi === true ? 'pgc' : 'archive'));
    const oid: number = item.isLive
      ? (item.roomId > 0 ? item.roomId : item.aid)
      : (biz === 'pgc' && (item.seasonId ?? 0) > 0 ? (item.seasonId ?? item.aid) : item.aid);
    this.emitSelfHistoryTick();
    if (plan.affectCloud && oid > 0) {
      void BiliUserApi.deleteHistoryItem(oid, biz).then(() => {
        this.emitSelfHistoryTick();
      });
    }
    Toast.ok(plan.deleteToast);
  }

  private clearAll(): void {
    const plan: HistoryMutationPlan = this.mutationPlan();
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
    if (plan.useCloudGuard) {
      this.clearedAllUntilMs = Date.now() + HISTORY_DELETE_GUARD_MS;
      this.deletedKeyUntilMs.clear();
    }
    PrefsStore.clearLocalHistory();
    if (plan.useCloudGuard) {
      WatchProgressSync.onHistoryCleared();
    }
    this.setItemsOf('all', []);
    this.setItemsOf('archive', []);
    this.setItemsOf('live', []);
    this.allHasMore = false;
    this.archiveHasMore = false;
    this.liveHasMore = false;
    this.allLoadingMore = false;
    this.archiveLoadingMore = false;
    this.liveLoadingMore = false;
    this.syncSearchRowVisible();
    this.emitSelfHistoryTick();
    if (plan.affectCloud) {
      void BiliUserApi.clearHistory().then(() => {
        this.emitSelfHistoryTick();
      });
    }
    Toast.ok(plan.clearToast);
  }

  private emptyGuideOf(tab: string): HistoryEmptyGuide {
    return resolveHistoryEmptyGuide(
      tab,
      this.totalCountOf(tab),
      this.appliedKeyword.trim() !== '',
      this.incognitoMode,
      this.loggedIn,
      this.localOnly
    );
  }

  private emptySymbolOf(tab: string): Resource {
    const kind: string = this.emptyGuideOf(tab).iconKind;
    if (kind === 'incognito') {
      return $r('sys.symbol.eye_slash');
    }
    if (kind === 'search') {
      return $r('sys.symbol.magnifyingglass');
    }
    return $r('sys.symbol.play_circle');
  }

  private handleEmptyGuideAction(kind: HistoryEmptyActionKind): void {
    if (kind === 'clear_search') {
      this.clearSearch();
      return;
    }
    if (kind === 'disable_incognito') {
      const cfg: AppSettings = PrefsStore.settings();
      cfg.incognitoMode = false;
      PrefsStore.saveSettings(cfg);
      this.incognitoMode = false;
      Haptics.success();
      Toast.ok('已关闭无痕观看模式，后续观看将自动记录历史');
      return;
    }
    if (kind === 'open_login') {
      this.stack.pushPathByName('login', null);
      return;
    }
    if (kind === 'disable_local_only') {
      this.setLocalOnlyMode(false, true);
      return;
    }
    if (kind === 'open_story_settings') {
      this.stack.pushPathByName('settings_player', makeSettingsAnchorParam('story_quick_swipe'));
    }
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

  private setAppliedKeyword(nextApplied: string): void {
    if (this.appliedKeyword !== nextApplied) {
      this.appliedKeyword = nextApplied;
      this.syncAllTabDataSources();
    }
  }

  private scheduleSearchApply(): void {
    this.cancelSearchDebounce();
    this.searchDebounceTimer = setTimeout(() => {
      this.searchDebounceTimer = -1;
      if (this.pageDisposed || this.imeComposing) {
        return;
      }
      this.setAppliedKeyword(this.latestInputText.trim());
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
    this.setAppliedKeyword(rawText.trim());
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
    this.setAppliedKeyword('');
    this.syncSearchRowVisible();
  }

  private historyTitleH(): number {
    return this.topInset + (this.searchRowVisible ? 154 : 108);
  }

  private historyContentTopPad(): number {
    return this.topInset + (this.searchRowVisible ? 148 : 102);
  }

  private historyTitlePillMaxW(): number {
    const rightReserve: number = this.hasAnyItems() ? (this.localOnly ? 116 : 92) : 12;
    const pad: number = resolvePagePad(this.winWidthVp);
    return Math.max(132, this.winWidthVp - pad * 2 - 40 - 10 - rightReserve);
  }

  @Builder
  historyLoadMoreFooter(tab: string) {
    Row({ space: 8 }) {
      if (this.loadingMoreOf(tab)) {
        LoadingProgress().width(18).height(18).color(this.pal.accent)
        Text('正在加载更早记录...')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim2)
      } else if (this.hasMoreOf(tab)) {
        Text(this.appliedKeyword !== '' ? '加载更早记录继续筛选' : '加载更早记录')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim)
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            void this.loadTab(tab, false);
          })
      } else if (this.visibleCountOf(tab) > 0) {
        Text(this.localOnly
          ? ('已展示全部 ' + this.visibleCountOf(tab) + ' 条本机记录')
          : ('已展示全部 ' + this.visibleCountOf(tab) + ' 条记录'))
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim2)
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .padding({ top: 10, bottom: (this.audioActive && !this.audioPlayerSheetOpen && !this.audioMiniRightMode) ? (this.bottomInset + 96) : (this.bottomInset + 20) })
  }

  @Builder
  liveHistoryStatusBar() {
    Row({ space: 6 }) {
      Row()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor(this.liveNowVisibleCount > 0 ? this.pal.accent : this.pal.dim2)
      Text(
        this.liveNowVisibleCount > 0
          ? ('正在直播 ' + this.liveNowVisibleCount + ' · 已置顶排列')
          : '当前暂无正在开播的直播间'
      )
        .fontSize(11.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.liveNowVisibleCount > 0 ? this.pal.fg : this.pal.dim2)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.arrow_clockwise'))
          .fontSize(11.5)
          .fontColor([this.liveStatusRefreshing ? this.pal.dim2 : this.pal.accent])
        Text(this.liveStatusRefreshing ? '刷新中' : '刷新状态')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.liveStatusRefreshing ? this.pal.dim2 : this.pal.accent)
      }
      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.pal.accentSoft)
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
  historyTabPane(tab: string) {
    Column() {
      if (this.loadingOf(tab)) {
        Column() {
          LoadingProgress().width(32).height(32).color(this.pal.accent)
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.historyContentTopPad() })
        .justifyContent(FlexAlign.Center)
      } else if (this.visibleCountOf(tab) === 0) {
        Column() {
          EmptyStateView({
            symbol: this.emptySymbolOf(tab),
            title: this.emptyGuideOf(tab).title,
            desc: this.emptyGuideOf(tab).desc,
            actionLabel: this.emptyGuideOf(tab).actionLabel,
            onAction: () => {
              this.handleEmptyGuideAction(this.emptyGuideOf(tab).actionKind);
            }
          })
            .id('history_empty_view_' + tab)

          if (this.emptyGuideOf(tab).secondaryLabel !== '') {
            Row({ space: 4 }) {
              Text(this.emptyGuideOf(tab).secondaryLabel)
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(12)
                .fontColor([this.pal.accent])
            }
            .id('history_empty_secondary_' + tab)
            .padding({ left: 14, right: 12, top: 7, bottom: 7 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accentSoft)
            .margin({ top: -46 })
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tap();
              this.handleEmptyGuideAction(this.emptyGuideOf(tab).secondaryKind);
            })
          }
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.historyContentTopPad() })
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: this.listBox().listSpace, scroller: this.scrollerOf(tab) }) {
          if (tab === 'live') {
            ListItemGroup({
              space: this.listBox().listSpace,
              header: () => { this.liveHistoryStatusBar(); },
              footer: () => { this.historyLoadMoreFooter(tab); }
            }) {
              LazyForEach(this.dataSourceOf(tab), (entry: HistoryRowEntry) => {
                ListItem() {
                  HistoryCardRow({
                    entry: entry,
                    allowCoverPubTime: false,
                    onOpen: (v: VideoCardItem) => {
                      pushVideoFromCard(this.stack, v);
                    },
                    onDelete: (v: VideoCardItem) => {
                      this.deleteOne(v);
                    }
                  })
                }
              }, (entry: HistoryRowEntry) => tab + '_' + entry.stableKey)
            }
          } else {
            ListItemGroup({
              space: this.listBox().listSpace,
              footer: () => { this.historyLoadMoreFooter(tab); }
            }) {
              LazyForEach(this.dataSourceOf(tab), (entry: HistoryRowEntry) => {
                ListItem() {
                  HistoryCardRow({
                    entry: entry,
                    allowCoverPubTime: false,
                    onOpen: (v: VideoCardItem) => {
                      pushVideoFromCard(this.stack, v);
                    },
                    onDelete: (v: VideoCardItem) => {
                      this.deleteOne(v);
                    }
                  })
                }
              }, (entry: HistoryRowEntry) => tab + '_' + entry.stableKey)
            }
          }
        }
        .id('history_list_' + tab)
        .cachedCount(6)
        .lanes(resolveListColumns(this.winWidthVp, 720), this.listBox().laneGutter)
        .contentStartOffset(this.historyContentTopPad())
        .width('100%')
        .height('100%')
        .padding({ left: this.listBox().outerPadH, right: this.listBox().outerPadH })
        .scrollBar(BarState.Off)
        .onScrollVisibleContentChange((_start: VisibleListContentInfo, end: VisibleListContentInfo) => {
          const total: number = this.visibleCountOf(tab);
          if (total <= 0) {
            return;
          }
          if (end.itemGroupArea === ListItemGroupArea.IN_FOOTER_AREA ||
            (end.itemIndexInGroup !== undefined && total >= 6 && end.itemIndexInGroup >= total - 4)) {
            this.maybeAutoLoadMore(tab);
          }
        })
        .onReachEnd(() => {
          if (this.visibleCountOf(tab) > 0) {
            this.maybeAutoLoadMore(tab);
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  private isTopBarGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn);
  }

  @Builder
  localOnlyFilterPill() {
    Row({ space: 4 }) {
      SymbolGlyph(this.localOnly ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.funnel'))
        .fontSize(this.localOnly ? 13 : 12.5)
        .maxFontScale(1.15)
        .fontColor([this.localOnly
          ? this.pal.accentInk
          : Mat.floatingSubIcon(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
      Text('仅本机')
        .fontSize(Tokens.fsCaption)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.localOnly
          ? this.pal.accentInk
          : Mat.floatingFg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
        .maxLines(1)
    }
    .id('history_local_only_btn')
    .height(36)
    .padding({ left: this.localOnly ? 10 : 11, right: 12 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(this.localOnly
      ? this.pal.accent
      : Mat.floatingBg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
    .backgroundEffect(this.localOnly
      ? undefined
      : Mat.floatingEffect(this.isTopBarGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
    .border(this.localOnly
      ? { width: 0, color: Color.Transparent }
      : Mat.floatingBorder(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
    .shadow(this.localOnly
      ? (Motion.isFlagship(this.motionMode)
        ? { radius: 10, color: this.pal.accentGlow, offsetY: 2 }
        : Mat.floatingShadow(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
      : Mat.floatingShadow(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.capsule(this.localOnly ? false : this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .accessibilityText(this.localOnly ? '仅查看本机记录，已开启，点击切回全部历史' : '仅查看本机记录，点击开启')
    .onClick(() => {
      this.setLocalOnlyMode(!this.localOnly, true);
    })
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
          .hitTestBehavior(HitTestMode.None)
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
              subtitle: this.localOnly ? '仅本机记录' : '',
              dotColor: this.localOnly ? this.pal.accent : '',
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
                  .fontColor([this.pal.err])
                Text(this.mutationPlan().clearButtonLabel)
                  .fontSize(Tokens.fsFoot)
                  .maxFontScale(1.15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.err)
                  .maxLines(1)
              }
              .id('history_clear_btn')
              .height(40)
              .padding({ left: 13, right: 14 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Mat.floatingBg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
              .backgroundEffect(Mat.floatingEffect(this.isTopBarGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
              .border(Mat.floatingBorder(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
              .shadow(Mat.floatingShadow(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
              .systemMaterial(Mat.capsule(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .accessibilityText(this.mutationPlan().clearAccessibilityText)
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

        // 第二行：左侧全部/视频/直播悬浮液态玻璃分段胶囊 + 右侧「仅本机」来源筛选胶囊（正交组合，零额外顶栏高度）
        Row({ space: 8 }) {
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

          Blank()
            .hitTestBehavior(HitTestMode.None)

          this.localOnlyFilterPill()
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)

        // 第三行：悬浮液态玻璃历史搜索胶囊
        if (this.searchRowVisible) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(15)
              .maxFontScale(1.15)
              .fontColor([Mat.floatingSubIcon(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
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
              .fontColor(Mat.floatingFg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
              .placeholderColor(Mat.floatingSubFg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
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
                .fontColor([Mat.floatingSubIcon(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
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
                .fontColor(this.pal.accent)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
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
          .backgroundColor(Mat.floatingBg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
          .backgroundEffect(Mat.floatingEffect(this.isTopBarGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
          .border(Mat.floatingBorder(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
          .shadow(Mat.floatingShadow(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
          .systemMaterial(Mat.capsule(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
          .alignItems(VerticalAlign.Center)
          .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed)))
        }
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
      .duration(Motion.swiperDuration(330, this.animationSpeed))
      .curve(Motion.swiperSpringFor(this.animationSpeed, this.motionMode))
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
        Motion.beginTransitionPriority('history_swiper', Motion.swiperPriorityHoldMs(this.animationSpeed));
        this.dragProgress = -1;
        this.lastDragProg = -1;
        if (this.programmaticTargetIdx >= 0 && targetIdx !== this.programmaticTargetIdx) {
          return;
        }
        this.commitTabIndex(targetIdx, this.gestureSwipeActive);
      })
      .onAnimationEnd((idx: number) => {
        Motion.endTransitionPriority('history_swiper');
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
      .backgroundColor(this.pal.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: this.historyTitleH() },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(this.pageRootBg())
    .onShown(() => {
      this.pageVisible = true;
      this.incognitoMode = PrefsStore.settings().incognitoMode;
      const nextLogin: boolean = BiliHttp.hasLoginCookie();
      if (nextLogin !== this.loggedIn) {
        this.loggedIn = nextLogin;
        this.tabLoaded['all'] = false;
        this.tabLoaded['archive'] = false;
        this.tabLoaded['live'] = false;
        this.pendingAuthReload = true;
      }
      const nowMs: number = Date.now();
      const plan: HistoryReturnSyncPlan = resolveHistoryReturnSyncPlan({
        pendingAuthReload: this.pendingAuthReload,
        pendingHistoryTick: this.pendingHistoryTick,
        activeTab: this.historyTab,
        activeTabItemCount: this.itemsOf(this.historyTab).length,
        clearedAllGuardActive: nowMs < this.clearedAllUntilMs,
        liveTabLoaded: this.tabLoaded['live'] === true,
        liveItemCount: this.liveItems.length,
        msSinceLastLiveRefresh: this.lastLiveStatusRefreshMs > 0 ? (nowMs - this.lastLiveStatusRefreshMs) : -1
      });
      this.pendingAuthReload = false;
      this.pendingHistoryTick = false;
      if (plan.action === 'full_reload') {
        this.scheduleReturnSync(() => {
          this.reloadCurrentTabSilently();
        });
      } else {
        this.scheduleReturnSync(() => {
          this.refreshVisibleProgress();
          if (plan.refreshLiveStatuses && !this.loadingOf('live') && !this.liveStatusRefreshing) {
            void this.refreshLiveStatusesInPlace(false);
          } else if (plan.reloadEmptyLiveTab && !this.loadingOf('live')) {
            void this.loadTab('live', true);
          }
        });
      }
    })
    .onHidden(() => {
      this.pageVisible = false;
      this.cancelPendingSyncTimers();
    })
  }
}
