import { ComponentContent } from '@kit.ArkUI';
import { BREAKPOINT_SM_END, resolvePagePad } from '../../common/Adaptive';
import { AppCtx } from '../../common/AppCtx';
import { ChargeContentLabel, ChargeCoverBadge } from '../../common/ChargeContentLabel';
import {
  CoverViewCountBadge,
  CoverViewCountPlan,
  resolveCoverViewCountPlan,
  SHOW_COVER_VIEW_COUNT_DEFAULT
} from '../../common/CoverViewCountPolicy';
import { FloatingBarSpec, ShellBottomSpacer } from '../../common/Chrome';
import {
  FloatingRefreshController,
  FloatingRefreshTopSpacer,
  createHiddenRefreshContent,
  disposeHiddenRefreshContent
} from '../../common/FloatingRefreshIndicator';
import {
  PULL_REFRESH_TRIGGER_OFFSET_VP,
  shouldSuppressDuplicateOnRefreshing
} from '../../common/PullRefreshIndicatorPolicy';
import { DOCK_BOTTOM_OFFSET_DEFAULT, resolveDockContentReserveVp } from '../../common/DockConfig';
import {
  TABLET_NAV_MODE_BOTTOM,
  isShellSideRailActive,
  resolveSideRailContentBottomReserveVp
} from '../../common/TabletNavPolicy';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { normalizeUpSpaceAvatarUrl, UP_SPACE_AVATAR_RADIUS_VP } from '../up/UpSpaceAvatarRules';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import { VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { PageTransitionEngine } from '../../common/PageTransitionEngine';
import { shouldDeferForegroundResumeHydration } from '../../common/PageTransitionPolicy';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  AccountProfile,
  AiSummaryItem,
  FavDetailRouteParam,
  FavFolderItem,
  MessageUnreadCounts,
  OfflineCacheItem,
  PlayerRouteParam,
  RelationsRouteParam,
  SavedAccountEntry,
  UpSpaceRouteParam,
  VideoCardItem,
  VideoNoteItem
} from '../../common/Types';
import { BiliAuthApi, ProfileFetchResult, emptyAccountProfile } from '../../core/api/BiliAuthApi';
import { BangumiFollowPageResult, BiliUserApi, FavFolderActionResult, HistoryPageResult, WatchLaterPageResult } from '../../core/api/BiliUserApi';
import {
  buildDeleteFavFolderConfirmMessage,
  canDeleteFavFolderItem,
  removeFavFolderById
} from '../../core/api/FavFolderHelper';
import { BiliVideoApi, WatchLaterActionResult } from '../../core/api/BiliVideoApi';
import {
  applyWatchLaterRemovalToList,
  filterGuardedRemovedWatchLater,
  findWatchLaterItemIndex,
  sharedWatchLaterStore,
  watchLaterItemKey
} from '../../core/api/WatchLaterStateHelper';
import { BiliHttp } from '../../core/net/BiliHttp';
import {
  buildPlayerRouteFromOfflineCache,
  buildVideoCardFromOfflineCache
} from '../../core/player/OfflinePlaybackRules';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { VideoCoverMoreButton } from '../home/VideoCardView';
import { VideoDetailPreview } from '../home/VideoDetailPreviewHost';
import {
  MinePageBoxLayout,
  resolveMinePageBoxLayout,
  resolvePlayerPanelUsesSurfaceBg
} from '../player/PlayerInfoBoxStylePolicy';
import { makeSettingsAnchorParam } from '../settings/SettingsRegistry';
import { setShellTabScrolled } from '../shell/ShellTopBar';
import {
  MineShortcutsSheetContent,
  MineShortcutTile,
  mineShortcutSymbol
} from './MineShortcutComponents';
import { MineHistoryCard, MineHistoryEntry } from './MineHistoryCard';
import { mergeLocalWatchProgressCards, resolveVideoCardAutoResumeMs } from './MineNavHelper';
import { HISTORY_LOCAL_MERGE_WINDOW_SEC, mergeCloudHistoryWithRecentLocal } from './HistoryHelpers';
import {
  MINE_HISTORY_PREVIEW_LIMIT,
  mineHistoryCardStableKey,
  resolveVisibleMineModules
} from './MineModulesConfig';
import { pushVideoFromCard } from './MineNavHelper';
import {
  MINE_SHORTCUT_AI,
  MINE_SHORTCUT_BANGUMI,
  MINE_SHORTCUT_FAVORITES,
  MINE_SHORTCUT_FOLLOWING,
  MINE_SHORTCUT_HISTORY,
  MINE_SHORTCUT_MESSAGES,
  MINE_SHORTCUT_NOTES,
  MINE_SHORTCUT_OFFLINE,
  MINE_SHORTCUT_WATCH_LATER,
  MineShortcutRowSpec,
  chunkMineShortcutRows,
  formatMineShortcutCountDisplay,
  mineShortcutTitle,
  resolveVisibleMineShortcuts,
  sumFavoriteMediaCounts
} from './MineShortcutsConfig';

/**
 * 旗舰重构「我的」页（完全落地一屏高频直达设计）：
 * 1) 顶栏合并为单一「消息中心」+「设置」两枚玻璃按钮，上滑启用高密度磨砂彻底杜绝穿帮；
 * 2) 压缩顶部个人抬头卡（UID/硬币/经验下沉至个人空间弹层），首屏直接释放 ~95vp 空间；
 * 3) 首屏上半区可自定义 Bento 快捷入口（默认 4 项，支持自由增删收藏/稍后再看/追番/消息/关注与排序，全独立 @Component 实时刷新）；
 * 4) 紧凑「历史记录 / 稍后再看 / 我的收藏」等可自定义底部模块；
 * 5) 「我的收藏」采用叠层文件夹轮廓 + 首个视频真实封面 + 数量角标，整合「追番 · 影视 | 全部 >」。
 */
@Component
export struct MineTabPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') @Watch('onWinWidthChange') winWidthVp: number = 390;
  @StorageLink('effectiveFontScale') effectiveFontScale: number = 1.0;
  @StorageLink('navStackDepth') @Watch('onMineVisibilityDepChange') navStackDepth: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('showVipBadge') showVipBadge: boolean = true;
  @StorageLink('hideMessageEntry') hideMessageEntry: boolean = false;
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink(StorageKeys.DOCK_BOTTOM_OFFSET_VP) dockBottomOffsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT;
  @StorageLink(StorageKeys.TABLET_NAV_MODE) tabletNavMode: string = TABLET_NAV_MODE_BOTTOM;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('shellTab') @Watch('onShellTabChange') shellTab: number = 0;
  @StorageLink('authRefreshTick') @Watch('onRefreshSignal') authRefreshTick: number = 0;
  @StorageLink('appForegroundResumeTick') @Watch('onForegroundResume') appForegroundResumeTick: number = 0;
  @StorageLink('mineAssetsTick') @Watch('onAssetsSignal') mineAssetsTick: number = 0;
  @StorageLink(StorageKeys.WATCH_LATER_REV) @Watch('onWatchLaterRevSignal') watchLaterRev: number = 0;
  @StorageLink('mineHistoryTick') @Watch('onHistorySignal') mineHistoryTick: number = 0;
  @StorageLink('bangumiFollowTick') @Watch('onBangumiSignal') bangumiFollowTick: number = 0;
  @StorageLink('playerRouteActive') @Watch('onPlayerRouteActiveChange') playerRouteActive: boolean = false;
  @StorageLink('generalRev') @Watch('onMineSettingsChange') generalRev: number = 0;
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;
  @StorageLink(StorageKeys.SHOW_COVER_VIEW_COUNT) showCoverViewCount: boolean = SHOW_COVER_VIEW_COUNT_DEFAULT;
  @StorageLink('mineProfileTapTick') @Watch('onMineProfileTap') mineProfileTapTick: number = 0;
  @StorageLink('mineUnreadMsg') unreadMsgCount: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private mineBox(): MinePageBoxLayout {
    return resolveMinePageBoxLayout(
      this.playerInfoBoxStyle,
      this.appliedWinWidthVp,
      resolvePagePad(this.appliedWinWidthVp),
      this.isWideBento()
    );
  }

  private minePageBg(): string {
    if (this.mineBox().usesSurfaceBg && resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark)) {
      return Tokens.surface;
    }
    return Tokens.bg;
  }

  @State private profile: AccountProfile = emptyAccountProfile();
  private historyItems: VideoCardItem[] = [];
  @State private historyEntries: MineHistoryEntry[] = [];
  @State private watchLaterItems: VideoCardItem[] = [];
  @State private watchLaterCount: number = 0;
  @State private favFolders: FavFolderItem[] = [];
  @State private favTotalCount: number = 0;
  @State private bangumiItems: VideoCardItem[] = [];
  @State private bangumiCount: number = 0;
  @State private todayCoinExp: number = 0;
  @State private showWatchLaterPreview: boolean = true;
  @State private cardOrder: string[] = ['bento', 'history', 'watch_later', 'favorites'];
  @State private mineShortcuts: string[] = PrefsStore.settings().mineShortcuts.slice();
  @State private mineModules: string[] = PrefsStore.settings().mineModules.slice();
  @State private simpleMineIds: string[] = PrefsStore.settings().simpleMineVisibleIds.slice();
  @State private aiSummaryItems: AiSummaryItem[] = [];
  @State private noteItems: VideoNoteItem[] = [];
  @State private offlineItems: OfflineCacheItem[] = [];
  @State private aiSummaryCount: number = 0;
  @State private noteCount: number = 0;
  @State private offlineCount: number = 0;
  @State private offlineBytes: number = 0;
  @State private scrolled: boolean = false;
  @State private refreshing: boolean = false;
  @State private profileSheetOpen: boolean = false;
  @State private shortcutSheetOpen: boolean = false;
  @State private hdrEntered: boolean = true;
  @State private entered: boolean = true;
  @State private appliedWinWidthVp: number = 390;

  private wave: BloomWaveTracker = new BloomWaveTracker();
  private scroller: Scroller = new Scroller();
  private readonly profileAvatarHeroId: string = HeroTransition.allocId('mine_profile_avatar');
  private pullRefreshCtrl: FloatingRefreshController = new FloatingRefreshController();
  private hiddenRefreshContent: ComponentContent<Object> | undefined = undefined;
  private refreshInFlight: boolean = false;
  private enterTimer: number = -1;
  private deferredInitTimer: number = -1;
  private visibilityHydrationTimer: number = -1;
  private visibilityHydrationSeq: number = 0;
  private pageDisposed: boolean = false;
  private initialReloadStarted: boolean = false;
  private wasMineForeground: boolean = false;
  private profileNeedsRetry: boolean = false;
  private reloadSeq: number = 0;
  private historyRefreshSeq: number = 0;
  private watchLaterRefreshSeq: number = 0;
  private lastHistoryRefreshAt: number = 0;
  private removingWatchLaterKeys: Set<string> = new Set<string>();
  private pendingAssetsReload: boolean = false;
  private pendingHistoryReload: boolean = false;
  private pendingBangumiReload: boolean = false;
  private pendingWinWidthSync: boolean = false;
  private lastWlLongPressAt: number = 0;
  private lastFavLongPressAt: number = 0;
  private deletingFavFolderId: number = 0;

  private isMineForegroundVisible(): boolean {
    return !this.playerRouteActive && this.navStackDepth === 0 && this.shellTab === 2;
  }

  private shouldStackBentoTile(): boolean {
    return this.effectiveFontScale > 1.12 || this.appliedWinWidthVp < 360;
  }

  private handleVisibilityTransition(fromTabSwitch: boolean = false): void {
    const nowVisible: boolean = this.isMineForegroundVisible();
    const becameVisible: boolean = nowVisible && !this.wasMineForeground;
    this.wasMineForeground = nowVisible;
    if (!nowVisible) {
      return;
    }
    if (this.pendingWinWidthSync) {
      this.pendingWinWidthSync = false;
      if (Math.abs(this.winWidthVp - this.appliedWinWidthVp) > 1) {
        this.appliedWinWidthVp = this.winWidthVp;
      }
    }
    if (fromTabSwitch) {
      this.triggerEntrance();
    }
    const runDeferredHydration = (): void => {
      if (this.pageDisposed || !this.isMineForegroundVisible()) {
        return;
      }
      if (!this.initialReloadStarted) {
        if (this.deferredInitTimer >= 0) {
          clearTimeout(this.deferredInitTimer);
          this.deferredInitTimer = -1;
        }
        void this.reloadAll();
        return;
      }
      if (BiliHttp.hasLoginCookie() && (!this.profile.isLogin || this.profileNeedsRetry) && !this.refreshing) {
        void this.reloadAll();
        return;
      }
      const hadAssets: boolean = this.pendingAssetsReload;
      const hadHistory: boolean = this.pendingHistoryReload;
      const hadBangumi: boolean = this.pendingBangumiReload;
      if (hadAssets) {
        this.pendingAssetsReload = false;
        this.reloadLocalCounts();
        if (BiliHttp.hasLoginCookie()) {
          void this.refreshWatchLaterCount();
          void this.refreshFavFoldersLight();
        }
      }
      if (hadBangumi) {
        this.pendingBangumiReload = false;
        if (this.profile.isLogin && this.profile.mid > 0 && this.needsBangumiData()) {
          void this.loadBangumiPreview(this.profile.mid);
        }
      }
      if (hadHistory || hadAssets || becameVisible || fromTabSwitch) {
        void this.refreshHistoryPreview(hadHistory || hadAssets);
      }
    };
    if (shouldDeferForegroundResumeHydration(
      Motion.isTransitionPriorityActive(),
      PageTransitionEngine.isTransitionInFlight()
    )) {
      const hydrationSeq: number = ++this.visibilityHydrationSeq;
      if (this.visibilityHydrationTimer >= 0) {
        clearTimeout(this.visibilityHydrationTimer);
        this.visibilityHydrationTimer = -1;
      }
      void Motion.awaitTransitionSettle(620).then(() => {
        if (this.pageDisposed || hydrationSeq !== this.visibilityHydrationSeq || !this.isMineForegroundVisible()) {
          return;
        }
        this.visibilityHydrationTimer = setTimeout(() => {
          this.visibilityHydrationTimer = -1;
          if (this.pageDisposed || hydrationSeq !== this.visibilityHydrationSeq || !this.isMineForegroundVisible()) {
            return;
          }
          runDeferredHydration();
        }, 60);
      });
      return;
    }
    runDeferredHydration();
  }

  private onMineVisibilityDepChange(): void {
    this.handleVisibilityTransition(false);
  }

  private onWinWidthChange(): void {
    if (!this.isMineForegroundVisible()) {
      this.pendingWinWidthSync = true;
      return;
    }
    this.pendingWinWidthSync = false;
    if (Math.abs(this.winWidthVp - this.appliedWinWidthVp) > 1) {
      this.appliedWinWidthVp = this.winWidthVp;
    }
  }

  private buildHydratedLocalProfile(): AccountProfile | null {
    if (!BiliHttp.hasLoginCookie()) {
      return null;
    }
    const cookieMid: number = BiliHttp.cookieMid();
    const cached: AccountProfile | null = PrefsStore.loadCachedProfile();
    if (cached !== null && cached.isLogin && cached.mid > 0 && (cookieMid <= 0 || cached.mid === cookieMid)) {
      return cached;
    }
    const saved: SavedAccountEntry[] = PrefsStore.loadSavedAccounts();
    for (let i = 0; i < saved.length; i++) {
      if (cookieMid > 0 && saved[i].mid === cookieMid) {
        const p: AccountProfile = emptyAccountProfile();
        p.isLogin = true;
        p.mid = saved[i].mid;
        p.uname = saved[i].uname !== '' ? saved[i].uname : ('UID ' + saved[i].mid);
        p.face = saved[i].face;
        return p;
      }
    }
    if (cookieMid > 0) {
      const fallback: AccountProfile = emptyAccountProfile();
      fallback.isLogin = true;
      fallback.mid = cookieMid;
      fallback.uname = 'UID ' + cookieMid;
      return fallback;
    }
    return null;
  }

  aboutToAppear(): void {
    this.hiddenRefreshContent = createHiddenRefreshContent(this.getUIContext());
    this.pageDisposed = false;
    this.appliedWinWidthVp = this.winWidthVp;
    this.wasMineForeground = this.isMineForegroundVisible();
    const hydrated: AccountProfile | null = this.buildHydratedLocalProfile();
    if (hydrated !== null) {
      this.profile = hydrated;
      this.syncTopBarState();
    }
    this.reloadLocalCounts();
    if (this.shellTab === 2) {
      void this.reloadAll();
      this.triggerEntrance();
    } else {
      // 冷启动默认停留在首页时，延后「我的」页 5 路后台请求，避免与首页首屏滑动抢占网络与主线程
      this.deferredInitTimer = setTimeout(() => {
        this.deferredInitTimer = -1;
        if (!this.pageDisposed && !this.initialReloadStarted) {
          void this.reloadAll();
        }
      }, 850);
    }
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.pullRefreshCtrl.reset();
    disposeHiddenRefreshContent(this.hiddenRefreshContent);
    this.hiddenRefreshContent = undefined;
    this.removingWatchLaterKeys.clear();
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.deferredInitTimer >= 0) {
      clearTimeout(this.deferredInitTimer);
      this.deferredInitTimer = -1;
    }
    if (this.visibilityHydrationTimer >= 0) {
      clearTimeout(this.visibilityHydrationTimer);
      this.visibilityHydrationTimer = -1;
    }
  }

  private onShellTabChange(): void {
    if (this.shellTab === 2) {
      this.handleVisibilityTransition(true);
    } else {
      this.wasMineForeground = false;
    }
  }

  private onPlayerRouteActiveChange(): void {
    if (!this.playerRouteActive && this.shellTab === 2) {
      this.pendingHistoryReload = true;
    }
    this.handleVisibilityTransition(false);
  }

  private onForegroundResume(): void {
    if (this.profileNeedsRetry && BiliHttp.hasLoginCookie() && !this.refreshing) {
      void this.reloadAll();
      return;
    }
    if (this.isMineForegroundVisible() && !this.refreshing) {
      void this.refreshHistoryPreview(false);
    }
  }

  private triggerEntrance(): void {
    if (!Motion.isFlagship(this.motionMode) || Motion.isEnterSuppressed()) {
      this.hdrEntered = true;
      this.entered = true;
      return;
    }
    this.wave.reset();
    this.hdrEntered = false;
    this.entered = false;
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
    }
    this.enterTimer = setTimeout(() => {
      this.enterTimer = -1;
      this.hdrEntered = true;
      this.entered = true;
      this.wave.markSettled();
    }, 28);
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private onRefreshSignal(): void {
    void this.reloadAll();
  }

  private onAssetsSignal(): void {
    // 非「我的」页签、播放页位于栈顶或存在二级页时延后刷新本地资产与历史，避免视频打开/关闭动画首帧在后台同步解析与重绘
    if (!this.isMineForegroundVisible()) {
      this.pendingAssetsReload = true;
      return;
    }
    this.pendingAssetsReload = false;
    this.reloadLocalCounts();
    if (BiliHttp.hasLoginCookie()) {
      void this.refreshWatchLaterCount();
      void this.refreshFavFoldersLight();
      void this.refreshHistoryPreview(true);
    }
  }

  private onHistorySignal(): void {
    if (!this.isMineForegroundVisible()) {
      this.pendingHistoryReload = true;
      return;
    }
    void this.refreshHistoryPreview(true);
  }

  private onBangumiSignal(): void {
    if (!this.isMineForegroundVisible()) {
      this.pendingBangumiReload = true;
      return;
    }
    this.pendingBangumiReload = false;
    if (this.profile.isLogin && this.profile.mid > 0 && this.needsBangumiData()) {
      void this.loadBangumiPreview(this.profile.mid);
    }
  }

  private syncHistoryEntries(items: VideoCardItem[]): void {
    const existingByKey: Map<string, MineHistoryEntry> = new Map<string, MineHistoryEntry>();
    for (let i = 0; i < this.historyEntries.length; i++) {
      existingByKey.set(this.historyEntries[i].stableKey, this.historyEntries[i]);
    }
    const maxPreview: number = Math.min(items.length, MINE_HISTORY_PREVIEW_LIMIT);
    const nextEntries: MineHistoryEntry[] = [];
    const seenKeys: Set<string> = new Set<string>();
    for (let i = 0; i < items.length && nextEntries.length < maxPreview; i++) {
      const it: VideoCardItem = items[i];
      const key: string = mineHistoryCardStableKey(it);
      if (key === '' || seenKeys.has(key)) {
        continue;
      }
      seenKeys.add(key);
      const prev: MineHistoryEntry | undefined = existingByKey.get(key);
      if (prev !== undefined) {
        prev.updateFrom(it);
        nextEntries.push(prev);
      } else {
        nextEntries.push(new MineHistoryEntry(key, it));
      }
    }
    let listChanged: boolean = nextEntries.length !== this.historyEntries.length;
    if (!listChanged) {
      for (let i = 0; i < nextEntries.length; i++) {
        if (nextEntries[i] !== this.historyEntries[i]) {
          listChanged = true;
          break;
        }
      }
    }
    if (listChanged) {
      this.historyEntries = nextEntries;
    }
  }

  private applyHistoryItems(items: VideoCardItem[]): void {
    this.historyItems = items;
    this.syncHistoryEntries(items);
  }

  private applyFavFolders(folders: FavFolderItem[]): void {
    this.favFolders = folders;
    const counts: number[] = [];
    for (let i = 0; i < folders.length; i++) {
      counts.push(folders[i].mediaCount);
    }
    this.favTotalCount = sumFavoriteMediaCounts(counts);
  }

  private needsBangumiData(): boolean {
    return this.mineModules.indexOf('bangumi') >= 0 ||
      this.mineShortcuts.indexOf(MINE_SHORTCUT_BANGUMI) >= 0;
  }

  private needsFavoritesData(): boolean {
    return this.mineModules.indexOf('favorites') >= 0 ||
      this.mineShortcuts.indexOf(MINE_SHORTCUT_FAVORITES) >= 0;
  }

  private mergeLocalProgressIntoHistory(list: VideoCardItem[]): VideoCardItem[] {
    const merged: VideoCardItem[] | null = mergeLocalWatchProgressCards(list);
    return merged !== null ? merged : list;
  }

  private mergeCloudPreviewWithRecentLocal(cloudItems: VideoCardItem[]): VideoCardItem[] {
    const merged: VideoCardItem[] = mergeCloudHistoryWithRecentLocal(
      cloudItems,
      PrefsStore.loadLocalHistory(),
      Math.floor(Date.now() / 1000),
      undefined,
      HISTORY_LOCAL_MERGE_WINDOW_SEC,
      true
    );
    return this.mergeLocalProgressIntoHistory(merged);
  }

  /** 静默增量刷新「我的」页历史记录预览（不触发下拉刷新转圈，自动同步最新观看与删除/清空状态） */
  private async refreshHistoryPreview(force: boolean = false): Promise<void> {
    if (this.pageDisposed || this.refreshing) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      this.pendingHistoryReload = false;
      this.applyHistoryItems(PrefsStore.loadLocalHistory());
      return;
    }
    const now: number = Date.now();
    if (!force && (now - this.lastHistoryRefreshAt) < 2000) {
      return;
    }
    this.pendingHistoryReload = false;
    this.lastHistoryRefreshAt = now;
    const seq: number = ++this.historyRefreshSeq;
    const res: HistoryPageResult = await BiliUserApi.fetchHistory(0, 0, 12);
    if (shouldDeferForegroundResumeHydration(
      Motion.isTransitionPriorityActive(),
      PageTransitionEngine.isTransitionInFlight()
    )) {
      await Motion.awaitTransitionSettle(620);
    }
    if (this.pageDisposed || seq !== this.historyRefreshSeq || !BiliHttp.hasLoginCookie()) {
      return;
    }
    if (res.ok === false) {
      if (this.historyItems.length === 0) {
        const localFallback: VideoCardItem[] = PrefsStore.loadLocalHistory();
        if (localFallback.length > 0) {
          this.applyHistoryItems(localFallback);
        }
      }
      return;
    }
    this.applyHistoryItems(this.mergeCloudPreviewWithRecentLocal(res.items));
  }

  private onMineSettingsChange(): void {
    const cfg = PrefsStore.settings();
    this.showWatchLaterPreview = cfg.mineShowWatchLaterPreview;
    this.cardOrder = cfg.mineCardOrder.slice();
    this.mineShortcuts = cfg.mineShortcuts.slice();
    this.mineModules = cfg.mineModules.slice();
    this.simpleMineIds = cfg.simpleMineVisibleIds.slice();
    if (this.profile.isLogin && this.profile.mid > 0) {
      if (this.needsBangumiData() && this.bangumiItems.length === 0 && this.bangumiCount === 0) {
        void this.loadBangumiPreview(this.profile.mid);
      }
      if (this.needsFavoritesData() && this.favFolders.length === 0) {
        void this.refreshFavFoldersLight();
      }
    }
  }

  private visibleMineModules(): string[] {
    return resolveVisibleMineModules(this.mineModules, this.simpleSettingsMode, this.simpleMineIds);
  }

  private async loadBangumiPreview(mid: number): Promise<void> {
    if (mid <= 0 || this.pageDisposed) {
      return;
    }
    const res: [BangumiFollowPageResult, BangumiFollowPageResult] = await Promise.all([
      BiliUserApi.fetchBangumiFollowsPage(mid, 1, 1, 15),
      BiliUserApi.fetchBangumiFollowsPage(mid, 2, 1, 15)
    ]);
    if (this.pageDisposed || !BiliHttp.hasLoginCookie()) {
      return;
    }
    if (!res[0].ok && !res[1].ok) {
      return;
    }
    const combined: VideoCardItem[] = res[0].items.concat(res[1].items);
    this.bangumiItems = combined.slice(0, 14);
    const totalSum: number = (res[0].ok ? Math.max(0, res[0].total) : 0) +
      (res[1].ok ? Math.max(0, res[1].total) : 0);
    this.bangumiCount = totalSum > 0 ? totalSum : combined.length;
  }

  private isMineVisible(id: string): boolean {
    if (!this.simpleSettingsMode) {
      return true;
    }
    return this.simpleMineIds.indexOf(id) >= 0;
  }

  private isWideBento(): boolean {
    return this.appliedWinWidthVp >= BREAKPOINT_SM_END;
  }

  private visibleShortcutIds(): string[] {
    return resolveVisibleMineShortcuts(this.mineShortcuts, this.simpleSettingsMode, this.simpleMineIds);
  }

  private visibleShortcutRows(): MineShortcutRowSpec[] {
    return chunkMineShortcutRows(this.visibleShortcutIds(), this.isWideBento());
  }

  private shortcutRawCount(id: string): number {
    if (id === MINE_SHORTCUT_HISTORY) {
      return 0;
    }
    if (id === MINE_SHORTCUT_OFFLINE) {
      return this.offlineCount;
    }
    if (id === MINE_SHORTCUT_AI) {
      return this.aiSummaryCount;
    }
    if (id === MINE_SHORTCUT_NOTES) {
      return this.noteCount;
    }
    if (id === MINE_SHORTCUT_FAVORITES) {
      return this.favTotalCount;
    }
    if (id === MINE_SHORTCUT_WATCH_LATER) {
      return this.watchLaterCount;
    }
    if (id === MINE_SHORTCUT_BANGUMI) {
      return this.bangumiCount;
    }
    if (id === MINE_SHORTCUT_MESSAGES) {
      return this.unreadMsgCount;
    }
    if (id === MINE_SHORTCUT_FOLLOWING) {
      return this.profile.isLogin ? Math.max(0, this.profile.following) : 0;
    }
    return 0;
  }

  private shortcutShowCount(id: string): boolean {
    return formatMineShortcutCountDisplay(id, this.shortcutRawCount(id)).showCount;
  }

  private shortcutCount(id: string): number {
    return formatMineShortcutCountDisplay(id, this.shortcutRawCount(id)).count;
  }

  private shortcutPlusSign(id: string): boolean {
    return formatMineShortcutCountDisplay(id, this.shortcutRawCount(id)).plusSign;
  }

  private shortcutUnitText(id: string): string {
    return formatMineShortcutCountDisplay(id, this.shortcutRawCount(id)).unitText;
  }

  private shortcutCardDelay(rowIndex: number, colIndex: number): number {
    const rowKey: string = 'mine_row' + (rowIndex + 1);
    const fallbackY: number = 120 + rowIndex * 60 + colIndex * 20;
    return Motion.bloomDelayByDistance(this.wave.distanceOf(rowKey, fallbackY), Motion.BASE_DELAY_PRIMARY);
  }

  private openShortcut(id: string): void {
    if (id === MINE_SHORTCUT_HISTORY) {
      this.stack.pushPathByName('history', null);
    } else if (id === MINE_SHORTCUT_OFFLINE) {
      this.stack.pushPathByName('hub_offline', null);
    } else if (id === MINE_SHORTCUT_AI) {
      this.stack.pushPathByName('hub_ai', null);
    } else if (id === MINE_SHORTCUT_NOTES) {
      this.stack.pushPathByName('hub_notes', null);
    } else if (id === MINE_SHORTCUT_FAVORITES) {
      this.stack.pushPathByName('favorites', null);
    } else if (id === MINE_SHORTCUT_WATCH_LATER) {
      this.stack.pushPathByName('watch_later', null);
    } else if (id === MINE_SHORTCUT_BANGUMI) {
      this.stack.pushPathByName('favorites_bangumi', null);
    } else if (id === MINE_SHORTCUT_MESSAGES) {
      this.stack.pushPathByName('messages', null);
    } else if (id === MINE_SHORTCUT_FOLLOWING) {
      if (!this.profile.isLogin || this.profile.mid <= 0) {
        this.stack.pushPathByName('login', null);
      } else {
        const p: RelationsRouteParam = { mid: this.profile.mid, mode: 'following', title: '我的关注' };
        this.stack.pushPathByName('relations', p);
      }
    }
  }

  private reloadLocalCounts(): void {
    const cfg = PrefsStore.settings();
    this.showWatchLaterPreview = cfg.mineShowWatchLaterPreview;
    this.cardOrder = cfg.mineCardOrder.slice();
    this.mineShortcuts = cfg.mineShortcuts.slice();
    this.mineModules = cfg.mineModules.slice();
    this.simpleMineIds = cfg.simpleMineVisibleIds.slice();
    const summaries: AiSummaryItem[] = PrefsStore.loadAiSummaries();
    this.aiSummaryItems = summaries;
    this.aiSummaryCount = summaries.length;
    const notes: VideoNoteItem[] = PrefsStore.loadNotes();
    this.noteItems = notes;
    this.noteCount = notes.length;
    const caches: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
    this.offlineItems = caches;
    this.offlineCount = caches.length;
    let totalBytes: number = 0;
    for (let i = 0; i < caches.length; i++) {
      totalBytes += caches[i].sizeBytes;
    }
    this.offlineBytes = totalBytes;
    if (!BiliHttp.hasLoginCookie() || this.historyItems.length === 0) {
      const localHist: VideoCardItem[] = PrefsStore.loadLocalHistory();
      if (!BiliHttp.hasLoginCookie() || localHist.length > 0) {
        this.applyHistoryItems(localHist);
      }
    }
  }

  private async refreshWatchLaterCount(): Promise<void> {
    if (this.pageDisposed || !BiliHttp.hasLoginCookie()) {
      return;
    }
    const wlSeq: number = ++this.watchLaterRefreshSeq;
    const res: WatchLaterPageResult = await BiliUserApi.fetchWatchLaterWithCount(1, 50);
    if (this.pageDisposed || wlSeq !== this.watchLaterRefreshSeq || !BiliHttp.hasLoginCookie() || !res.ok) {
      return;
    }
    this.watchLaterItems = res.items;
    this.watchLaterCount = res.totalCount;
  }

  private onWatchLaterRevSignal(): void {
    if (this.pageDisposed || !BiliHttp.hasLoginCookie()) {
      return;
    }
    if (this.watchLaterItems.length > 0) {
      const pruned = filterGuardedRemovedWatchLater<VideoCardItem>(
        sharedWatchLaterStore,
        BiliHttp.authIdentityTag(),
        this.watchLaterItems,
        this.watchLaterCount
      );
      if (pruned.removedCount > 0) {
        this.watchLaterRefreshSeq += 1;
        this.watchLaterItems = pruned.items;
        this.watchLaterCount = pruned.totalCount;
      }
    }
    if (!this.isMineForegroundVisible()) {
      this.pendingAssetsReload = true;
    } else if (this.watchLaterItems.length < 10 && this.watchLaterCount > this.watchLaterItems.length) {
      void this.refreshWatchLaterCount();
    }
  }

  private watchLaterIndexOf(target: VideoCardItem): number {
    const idx: number = findWatchLaterItemIndex<VideoCardItem>(this.watchLaterItems, target.bvid, target.aid);
    return idx >= 0 ? idx : 0;
  }

  private removeWatchLaterItem(item: VideoCardItem): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再操作');
      return;
    }
    const key: string = watchLaterItemKey(item.bvid, item.aid, item.id);
    if (key === '' || this.removingWatchLaterKeys.has(key)) {
      return;
    }
    this.removingWatchLaterKeys.add(key);
    void BiliVideoApi.removeWatchLaterDetailed(item.bvid, item.aid).then((res: WatchLaterActionResult) => {
      this.removingWatchLaterKeys.delete(key);
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        Haptics.soft();
        this.watchLaterRefreshSeq += 1;
        const pruned = applyWatchLaterRemovalToList<VideoCardItem>(
          this.watchLaterItems,
          this.watchLaterCount,
          item.bvid,
          item.aid
        );
        this.watchLaterItems = pruned.items;
        this.watchLaterCount = pruned.totalCount;
        Toast.ok('已移出稍后再看');
        if (this.watchLaterItems.length < 10 && this.watchLaterCount > this.watchLaterItems.length) {
          void this.refreshWatchLaterCount();
        }
      } else {
        Toast.err(res.message !== '' ? res.message : '移出稍后再看失败');
      }
    }).catch(() => {
      this.removingWatchLaterKeys.delete(key);
      if (!this.pageDisposed) {
        Toast.err('移出稍后再看失败');
      }
    });
  }

  private async refreshFavFoldersLight(): Promise<void> {
    if (this.pageDisposed || !BiliHttp.hasLoginCookie() || !this.needsFavoritesData()) {
      return;
    }
    const mid: number = this.profile.mid > 0 ? this.profile.mid : BiliHttp.cookieMid();
    if (mid <= 0) {
      return;
    }
    const detail = await BiliUserApi.fetchFavFoldersDetailed(mid);
    if (this.pageDisposed || !BiliHttp.hasLoginCookie() || !detail.ok) {
      return;
    }
    const coverMap: Map<number, string> = new Map<number, string>();
    for (let i = 0; i < this.favFolders.length; i++) {
      if (this.favFolders[i].cover !== '') {
        coverMap.set(this.favFolders[i].id, this.favFolders[i].cover);
      }
    }
    const merged: FavFolderItem[] = [];
    for (let i = 0; i < detail.folders.length; i++) {
      const f: FavFolderItem = detail.folders[i];
      const existingCover: string = coverMap.get(f.id) ?? '';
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
    this.applyFavFolders(merged);
  }

  private onMineProfileTap(): void {
    if (this.mineProfileTapTick <= 0) {
      return;
    }
    if (!this.profile.isLogin) {
      this.stack.pushPathByName('login', null);
    } else {
      this.profileSheetOpen = true;
    }
  }

  private applyMessageUnreadCounts(counts: MessageUnreadCounts): void {
    const w: number = Math.max(0, Math.floor(counts.whisper));
    const r: number = Math.max(0, Math.floor(counts.reply));
    const a: number = Math.max(0, Math.floor(counts.at));
    const l: number = Math.max(0, Math.floor(counts.like));
    const total: number = w + r + a + l;
    AppStorage.setOrCreate('msgUnreadWhisper', w);
    AppStorage.setOrCreate('msgUnreadReply', r);
    AppStorage.setOrCreate('msgUnreadAt', a);
    AppStorage.setOrCreate('msgUnreadLike', l);
    AppStorage.setOrCreate('mineUnreadMsg', total);
    this.unreadMsgCount = total;
  }

  private clearMessageUnreadCounts(): void {
    BiliUserApi.resetUnreadClearGuards();
    AppStorage.setOrCreate('msgUnreadWhisper', 0);
    AppStorage.setOrCreate('msgUnreadReply', 0);
    AppStorage.setOrCreate('msgUnreadAt', 0);
    AppStorage.setOrCreate('msgUnreadLike', 0);
    AppStorage.setOrCreate('mineUnreadMsg', 0);
    this.unreadMsgCount = 0;
  }

  private syncTopBarState(): void {
    AppStorage.setOrCreate('mineLoggedIn', this.profile.isLogin);
    AppStorage.setOrCreate('mineStatusSub',
      this.profile.isLogin ? ('LV' + this.profile.level + ' · ' + this.profile.uname) : '点击登录账号');
    AppStorage.setOrCreate('mineUnreadMsg', this.unreadMsgCount);
  }

  private async reloadAll(): Promise<void> {
    this.initialReloadStarted = true;
    if (this.deferredInitTimer >= 0) {
      clearTimeout(this.deferredInitTimer);
      this.deferredInitTimer = -1;
    }
    const seq: number = ++this.reloadSeq;
    this.refreshing = true;
    this.refreshInFlight = true;
    this.pendingAssetsReload = false;
    this.pendingHistoryReload = false;
    this.pendingBangumiReload = false;
    this.reloadLocalCounts();
    if (!BiliHttp.hasLoginCookie()) {
      this.profileNeedsRetry = false;
      this.profile = emptyAccountProfile();
      this.applyHistoryItems(PrefsStore.loadLocalHistory());
      this.watchLaterItems = [];
      this.watchLaterCount = 0;
      this.applyFavFolders([]);
      this.bangumiItems = [];
      this.bangumiCount = 0;
      this.clearMessageUnreadCounts();
      this.todayCoinExp = 0;
      this.syncTopBarState();
      this.refreshing = false;
      this.refreshInFlight = false;
      return;
    }
    const res: ProfileFetchResult = await BiliAuthApi.fetchProfileWithStatus();
    if (this.pageDisposed || seq !== this.reloadSeq) {
      return;
    }
    if (res.authState === 'logged_in' && res.profile.isLogin && res.profile.mid > 0) {
      this.profileNeedsRetry = false;
      this.profile = res.profile;
      const ck: string = BiliHttp.cookieHeader();
      if (ck !== '') {
        PrefsStore.saveAccountEntry({
          mid: res.profile.mid,
          uname: res.profile.uname,
          face: res.profile.face,
          cookieStr: ck,
          updatedAt: Date.now()
        });
      }
      const unreadEpoch: number = BiliUserApi.unreadClearEpoch();
      // 各路数据到达后立即独立落盘到 @State，不再被多收藏夹封面串行补图拖慢历史记录与稍后再看首屏数量刷新
      const histTask: Promise<void> = BiliUserApi.fetchHistory(0, 0, 12).then((hRes: HistoryPageResult) => {
        if (this.pageDisposed || seq !== this.reloadSeq || !BiliHttp.hasLoginCookie()) {
          return;
        }
        if (hRes.ok === false) {
          if (this.historyItems.length === 0) {
            const localFallback: VideoCardItem[] = PrefsStore.loadLocalHistory();
            if (localFallback.length > 0) {
              this.applyHistoryItems(localFallback);
            }
          }
          return;
        }
        this.lastHistoryRefreshAt = Date.now();
        this.applyHistoryItems(this.mergeCloudPreviewWithRecentLocal(hRes.items));
      });
      const wlSeq: number = ++this.watchLaterRefreshSeq;
      const wlTask: Promise<void> = BiliUserApi.fetchWatchLaterWithCount(1, 50).then((wlRes: WatchLaterPageResult) => {
        if (this.pageDisposed || seq !== this.reloadSeq || wlSeq !== this.watchLaterRefreshSeq ||
          !BiliHttp.hasLoginCookie() || !wlRes.ok) {
          return;
        }
        this.watchLaterItems = wlRes.items;
        this.watchLaterCount = wlRes.totalCount;
      });
      const favTask: Promise<void> = BiliUserApi.fetchFavFoldersWithFirstCovers(res.profile.mid).then((folders: FavFolderItem[]) => {
        if (this.pageDisposed || seq !== this.reloadSeq || !BiliHttp.hasLoginCookie()) {
          return;
        }
        this.applyFavFolders(folders);
      });
      const msgTask: Promise<void> = BiliUserApi.fetchMessageUnreadCounts().then((counts: MessageUnreadCounts) => {
        if (this.pageDisposed || seq !== this.reloadSeq || !BiliHttp.hasLoginCookie()) {
          return;
        }
        if (unreadEpoch === BiliUserApi.unreadClearEpoch()) {
          this.applyMessageUnreadCounts(counts);
        }
      });
      const coinTask: Promise<void> = BiliUserApi.fetchTodayCoinExp().then((exp: number) => {
        if (this.pageDisposed || seq !== this.reloadSeq || !BiliHttp.hasLoginCookie()) {
          return;
        }
        this.todayCoinExp = exp;
      });
      if (this.needsBangumiData()) {
        void this.loadBangumiPreview(res.profile.mid);
      }
      await Promise.all([histTask, wlTask, favTask, msgTask, coinTask]);
      if (this.pageDisposed || seq !== this.reloadSeq) {
        return;
      }
    } else if (res.authState === 'transient_error' && BiliHttp.hasLoginCookie()) {
      // 网络抖动或冷启动风控时保留已登录态缓存，同时仍独立兜底拉取历史与稍后再看，避免快捷区停留在 0 条
      this.profileNeedsRetry = true;
      if (!this.profile.isLogin) {
        const hydrated: AccountProfile | null = this.buildHydratedLocalProfile();
        if (hydrated !== null) {
          this.profile = hydrated;
        }
      }
      if (this.historyItems.length === 0) {
        const localFallback: VideoCardItem[] = PrefsStore.loadLocalHistory();
        if (localFallback.length > 0) {
          this.applyHistoryItems(localFallback);
        }
      }
      const transientWlSeq: number = ++this.watchLaterRefreshSeq;
      await Promise.all([
        BiliUserApi.fetchHistory(0, 0, 12).then((hRes: HistoryPageResult) => {
          if (this.pageDisposed || seq !== this.reloadSeq || !BiliHttp.hasLoginCookie() || hRes.ok === false) {
            return;
          }
          this.lastHistoryRefreshAt = Date.now();
          this.applyHistoryItems(this.mergeCloudPreviewWithRecentLocal(hRes.items));
        }),
        BiliUserApi.fetchWatchLaterWithCount(1, 50).then((wlRes: WatchLaterPageResult) => {
          if (this.pageDisposed || seq !== this.reloadSeq || transientWlSeq !== this.watchLaterRefreshSeq ||
            !BiliHttp.hasLoginCookie() || !wlRes.ok) {
            return;
          }
          this.watchLaterItems = wlRes.items;
          this.watchLaterCount = wlRes.totalCount;
        })
      ]);
      if (this.pageDisposed || seq !== this.reloadSeq) {
        return;
      }
    } else {
      this.profileNeedsRetry = false;
      this.profile = emptyAccountProfile();
      this.applyHistoryItems(PrefsStore.loadLocalHistory());
      this.watchLaterRefreshSeq += 1;
      this.removingWatchLaterKeys.clear();
      this.watchLaterItems = [];
      this.watchLaterCount = 0;
      this.applyFavFolders([]);
      this.bangumiItems = [];
      this.bangumiCount = 0;
      this.clearMessageUnreadCounts();
      this.todayCoinExp = 0;
    }
    this.syncTopBarState();
    this.refreshing = false;
    this.refreshInFlight = false;
  }

  private openVideo(item: VideoCardItem): void {
    pushVideoFromCard(this.stack, item);
  }

  private openHistoryCard(item: VideoCardItem, heroId: string): void {
    const isPgc: boolean = item.isBangumi === true && ((item.seasonId ?? 0) > 0 || (item.epId ?? 0) > 0);
    HeroTransition.captureForPlayer(
      this.getUIContext(),
      heroId,
      Tokens.rMd,
      HeroTransition.playerMatchKey(
        item.bvid,
        item.roomId,
        isPgc ? (item.seasonId ?? 0) : 0,
        isPgc ? (item.epId ?? 0) : 0
      )
    );
    this.openVideo(item);
  }

  private openBangumi(item: VideoCardItem): void {
    if (item.aid <= 0) {
      return;
    }
    const p: PlayerRouteParam = {
      bvid: '',
      aid: 0,
      cid: 0,
      title: item.title,
      cover: item.cover,
      ownerName: item.tname !== '' ? item.tname : '追番',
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

  private openOfflineItem(item: OfflineCacheItem): void {
    const list: OfflineCacheItem[] = this.offlineItems.length > 0 ? this.offlineItems : [item];
    let idx: number = 0;
    for (let i = 0; i < list.length; i++) {
      if (list[i].bvid === item.bvid && list[i].cid === item.cid) {
        idx = i;
        break;
      }
    }
    const targetCard: VideoCardItem = buildVideoCardFromOfflineCache(list[idx]);
    const resumeStartMs: number | undefined = resolveVideoCardAutoResumeMs(targetCard);
    const p: PlayerRouteParam | null = buildPlayerRouteFromOfflineCache(list, idx, resumeStartMs);
    if (p !== null) {
      pushFreshPlayerRoute(this.stack, p);
    }
  }

  private openNoteVideo(note: VideoNoteItem): void {
    const p: PlayerRouteParam = {
      bvid: note.bvid,
      aid: 0,
      cid: 0,
      title: note.title,
      cover: note.cover,
      ownerName: '',
      ownerMid: 0,
      ownerFace: '',
      duration: 0,
      startMs: note.timestampSec > 0 ? Math.round(note.timestampSec * 1000) : undefined,
      forcePlayerPage: true
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private openFolder(folder: FavFolderItem): void {
    const p: FavDetailRouteParam = {
      mediaId: folder.id,
      title: folder.title,
      cover: folder.cover,
      mediaCount: folder.mediaCount,
      intro: folder.intro,
      attr: folder.attr
    };
    this.stack.pushPathByName('fav_detail', p);
  }

  private confirmDeleteFavFolder(folder: FavFolderItem): void {
    if (this.deletingFavFolderId > 0) {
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
        if (this.pageDisposed || this.deletingFavFolderId > 0) {
          return;
        }
        this.deletingFavFolderId = folder.id;
        void BiliUserApi.deleteFavFolderDetailed(folder.id).then((res: FavFolderActionResult) => {
          if (this.deletingFavFolderId === folder.id) {
            this.deletingFavFolderId = 0;
          }
          if (this.pageDisposed) {
            return;
          }
          if (res.ok) {
            this.applyFavFolders(removeFavFolderById(this.favFolders, folder.id));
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

  private openSelfSpace(): void {
    if (!this.profile.isLogin) {
      this.stack.pushPathByName('login', null);
      return;
    }
    const p: UpSpaceRouteParam = {
      mid: this.profile.mid,
      name: this.profile.uname,
      face: this.profile.face
    };
    this.stack.pushPathByName('up_space', p);
  }

  private watchLaterCoverViewCountPlan(item: VideoCardItem): CoverViewCountPlan {
    return resolveCoverViewCountPlan({
      enabled: this.showCoverViewCount,
      viewCount: item.viewCount,
      isLive: item.isLive,
      coverWidthVp: 156,
      compactGrid: false,
      isCompactCover: true
    });
  }

  private progressRatio(item: VideoCardItem): number {
    if (item.duration <= 0 || item.progressSec <= 0) {
      return 0;
    }
    return Math.min(1, Math.max(0.04, item.progressSec / item.duration));
  }

  @Builder
  watchLaterModuleSection() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text('稍后再看')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 0 })
          .layoutWeight(1)
        Row({ space: 2 }) {
          Text(this.profile.isLogin && this.watchLaterCount > 0 ? ('全部 ' + this.watchLaterCount) : '全部')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .maxLines(1)
            .maxFontScale(1.25)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .fontColor([Tokens.dim2])
            .maxFontScale(1.15)
        }
        .flexShrink(0)
        .onClick(() => {
          Haptics.tap();
          this.stack.pushPathByName('watch_later', null);
        })
      }
      .width('100%')
      .padding({ left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH })

      if (!this.profile.isLogin) {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.clock_fill'))
            .fontSize(18)
            .fontColor([Tokens.accent])
          Text('登录后即可同步稍后再看队列')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim)
            .layoutWeight(1)
          Text('去登录')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
        }
        .width('100%')
        .padding(this.mineBox().emptyCardFlat
          ? { left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH, top: 6, bottom: 4 }
          : 14)
        .borderRadius(this.mineBox().emptyCardRadius)
        .backgroundColor(this.mineBox().emptyCardFlat ? Color.Transparent : Mat.cardBg(this.hdsOn))
        .border(this.mineBox().emptyCardFlat ? { width: 0, color: Color.Transparent } : Mat.cardBorder(this.hdsOn))
        .onClick(() => {
          Haptics.tap();
          this.stack.pushPathByName('login', null);
        })
      } else if (this.watchLaterItems.length === 0) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.clock'))
            .fontSize(18)
            .fontColor([Tokens.dim2])
          Text('暂无稍后再看视频')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
        }
        .width('100%')
        .padding(this.mineBox().emptyCardFlat
          ? { left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH, top: 6, bottom: 4 }
          : 16)
        .borderRadius(this.mineBox().emptyCardRadius)
        .backgroundColor(this.mineBox().emptyCardFlat ? Color.Transparent : Mat.cardBg(this.hdsOn))
        .border(this.mineBox().emptyCardFlat ? { width: 0, color: Color.Transparent } : Mat.cardBorder(this.hdsOn))
      } else if (this.showWatchLaterPreview) {
        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.watchLaterItems.slice(0, 10), (item: VideoCardItem) => {
              Column({ space: 5 }) {
                Stack({ alignContent: Alignment.BottomStart }) {
                  Image(item.cover)
                    .id('hl_mine_wl_' + watchLaterItemKey(item.bvid, item.aid, item.id))
                    .width(156)
                    .height(90)
                    .borderRadius(this.mineBox().coverRadius)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)

                  if (this.chargeVideoRev >= 0 && ChargeContentLabel.isCardChargeOnly(item)) {
                    ChargeCoverBadge({ compact: true })
                      .position({ x: 5, y: 5 })
                  }

                  if (this.watchLaterCoverViewCountPlan(item).showOnCover || item.duration > 0) {
                    Row()
                      .width('100%')
                      .height(32)
                      .borderRadius({ bottomLeft: this.mineBox().coverRadius, bottomRight: this.mineBox().coverRadius })
                      .linearGradient({
                        angle: 180,
                        colors: [['#00000000', 0.0], ['#9E000000', 1.0]]
                      })
                      .hitTestBehavior(HitTestMode.None)

                    Row() {
                      Row() {
                        if (this.watchLaterCoverViewCountPlan(item).showOnCover) {
                          CoverViewCountBadge({
                            text: this.watchLaterCoverViewCountPlan(item).text,
                            iconSize: this.watchLaterCoverViewCountPlan(item).iconSize,
                            fontSize: this.watchLaterCoverViewCountPlan(item).fontSize,
                            maxFontScale: this.watchLaterCoverViewCountPlan(item).maxFontScale,
                            gap: this.watchLaterCoverViewCountPlan(item).gap
                          })
                        }
                      }
                      .layoutWeight(1)
                      .constraintSize({ minWidth: 0 })
                      .margin({ right: 4 })
                      .alignItems(VerticalAlign.Center)
                      .clip(true)

                      if (item.duration > 0) {
                        Text(Format.duration(item.duration))
                          .fontSize(10)
                          .maxFontScale(1.12)
                          .maxLines(1)
                          .fontColor('#FFFFFF')
                          .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                          .borderRadius(5)
                          .backgroundColor('#99000000')
                          .flexShrink(0)
                      }
                    }
                    .width('100%')
                    .padding({
                      left: 6,
                      right: 6,
                      bottom: (item.progressSec > 0 && item.duration > 0) ? 7 : 5
                    })
                    .alignItems(VerticalAlign.Center)
                    .hitTestBehavior(HitTestMode.None)
                  }

                  if (item.progressSec > 0 && item.duration > 0) {
                    Stack({ alignContent: Alignment.Start }) {
                      Row()
                        .width('100%')
                        .height(3.5)
                        .backgroundColor('#73000000')
                      Row()
                        .width(Math.round(156 * this.progressRatio(item)))
                        .height(3.5)
                        .backgroundColor(Tokens.accent)
                    }
                    .width(156)
                    .height(3.5)
                    .borderRadius({ bottomLeft: this.mineBox().coverRadius, bottomRight: this.mineBox().coverRadius })
                    .clip(true)
                  }
                }
                .width(156)
                .height(90)
                .borderRadius(this.mineBox().coverRadius)
                .clip(true)

                Text(item.title)
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width(156)

                Row({ space: 4 }) {
                  Text(this.upRemarkRev >= 0 ? PrefsStore.formatUpName(item.ownerMid, item.ownerName) : item.ownerName)
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  VideoCoverMoreButton({
                    item: item,
                    hideWatchLater: true,
                    compact: true,
                    inlineTone: true,
                    onRemoveWatchLater: (v: VideoCardItem) => {
                      this.removeWatchLaterItem(v);
                    }
                  })
                    .id('mine_wl_more_btn_' + watchLaterItemKey(item.bvid, item.aid, item.id))
                }
                .width(156)
                .alignItems(VerticalAlign.Center)
              }
              .alignItems(HorizontalAlign.Start)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .gesture(
                LongPressGesture({ repeat: false, duration: 420 })
                  .onAction(() => {
                    this.lastWlLongPressAt = Date.now();
                    Haptics.tap();
                    VideoDetailPreview.open({
                      item: item,
                      hideWatchLater: false,
                      onPlay: (v: VideoCardItem) => {
                        if (!v.isLive && v.bvid !== '') {
                          PlayPreloadCache.warmVideo(v.bvid, v.cid);
                        }
                        const wlStartMs: number | undefined = resolveVideoCardAutoResumeMs(v);
                        const p: PlayerRouteParam = {
                          bvid: v.bvid, aid: v.aid, cid: v.cid, title: v.title, cover: v.cover,
                          ownerName: v.ownerName, ownerMid: v.ownerMid, ownerFace: v.ownerFace,
                          duration: v.duration, startMs: wlStartMs,
                          startMsIsAutoResume: wlStartMs !== undefined ? true : undefined,
                          playlist: this.watchLaterItems, playlistIndex: this.watchLaterIndexOf(v),
                          playlistTitle: '稍后再看', playlistKind: 'watch_later',
                          videoWidth: v.width, videoHeight: v.height
                        };
                        pushFreshPlayerRoute(this.stack, p);
                      }
                    });
                  })
              )
              .onClick(() => {
                if ((Date.now() - this.lastWlLongPressAt) < 600) {
                  return;
                }
                Haptics.tap();
                HeroTransition.captureForPlayer(
                  this.getUIContext(),
                  'hl_mine_wl_' + watchLaterItemKey(item.bvid, item.aid, item.id),
                  Tokens.rMd,
                  HeroTransition.playerMatchKey(item.bvid, item.roomId)
                );
                if (!item.isLive && item.bvid !== '') {
                  PlayPreloadCache.warmVideo(item.bvid, item.cid);
                }
                const wlStartMs: number | undefined = resolveVideoCardAutoResumeMs(item);
                const p: PlayerRouteParam = {
                  bvid: item.bvid, aid: item.aid, cid: item.cid, title: item.title, cover: item.cover,
                  ownerName: item.ownerName, ownerMid: item.ownerMid, ownerFace: item.ownerFace,
                  duration: item.duration, startMs: wlStartMs,
                  startMsIsAutoResume: wlStartMs !== undefined ? true : undefined,
                  playlist: this.watchLaterItems, playlistIndex: this.watchLaterIndexOf(item),
                  playlistTitle: '稍后再看', playlistKind: 'watch_later',
                  videoWidth: item.width, videoHeight: item.height
                };
                pushFreshPlayerRoute(this.stack, p);
              })
            }, (item: VideoCardItem) => 'wl_' + watchLaterItemKey(item.bvid, item.aid, item.id) + '_' + item.progressSec)
          }
          .padding({ left: this.mineBox().scrollEdgePadH, right: this.mineBox().scrollEdgePadH })
        }
        .scrollable(ScrollDirection.Horizontal)
        .align(Alignment.Start)
        .scrollBar(BarState.Off)
        .width('100%')
      }
    }
    .width('100%')
    .padding(this.mineBox().sectionBottomDivider ? { top: 12, bottom: 12 } : 0)
    .border(this.mineBox().sectionBottomDivider
      ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
      : { width: 0, color: Color.Transparent })
  }

  @Builder
  favoritesModuleSection() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text('我的收藏')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 0 })
          .layoutWeight(1)
        Row({ space: 6 }) {
          Text('追番 · 影视')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim)
            .maxLines(1)
            .maxFontScale(1.22)
            .onClick(() => {
              Haptics.tap();
              this.stack.pushPathByName('favorites_bangumi', null);
            })
          Text('|')
            .fontSize(11)
            .maxFontScale(1.15)
            .fontColor(Tokens.line)
          Row({ space: 2 }) {
            Text('全部')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .maxFontScale(1.22)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(13)
              .fontColor([Tokens.dim2])
              .maxFontScale(1.15)
          }
          .onClick(() => {
            Haptics.tap();
            this.stack.pushPathByName('favorites', null);
          })
        }
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
      }
      .width('100%')
      .padding({ left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH })

      if (!this.profile.isLogin) {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.star_fill'))
            .fontSize(18)
            .fontColor([Tokens.accent])
          Text('登录后即可查看你的全部收藏夹、订阅合集、追番与追剧')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim)
            .layoutWeight(1)
          Text('去登录')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
        }
        .width('100%')
        .padding(this.mineBox().emptyCardFlat
          ? { left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH, top: 6, bottom: 4 }
          : 14)
        .borderRadius(this.mineBox().emptyCardRadius)
        .backgroundColor(this.mineBox().emptyCardFlat ? Color.Transparent : Mat.cardBg(this.hdsOn))
        .border(this.mineBox().emptyCardFlat ? { width: 0, color: Color.Transparent } : Mat.cardBorder(this.hdsOn))
        .onClick(() => {
          Haptics.tap();
          this.stack.pushPathByName('login', null);
        })
      } else if (this.favFolders.length === 0) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.folder'))
            .fontSize(18)
            .fontColor([Tokens.dim2])
          Text('还没有创建收藏夹')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
        }
        .width('100%')
        .padding(this.mineBox().emptyCardFlat
          ? { left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH, top: 6, bottom: 4 }
          : 16)
        .borderRadius(this.mineBox().emptyCardRadius)
        .backgroundColor(this.mineBox().emptyCardFlat ? Color.Transparent : Mat.cardBg(this.hdsOn))
        .border(this.mineBox().emptyCardFlat ? { width: 0, color: Color.Transparent } : Mat.cardBorder(this.hdsOn))
      } else {
        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.favFolders, (folder: FavFolderItem) => {
              Column({ space: 6 }) {
                Column() {
                  Row()
                    .width(136)
                    .height(5)
                    .borderRadius({ topLeft: this.mineBox().folderTabRadius, topRight: this.mineBox().folderTabRadius })
                    .backgroundColor(this.themeDark ? '#28FFFFFF' : '#1A18191C')

                  Stack({ alignContent: Alignment.BottomEnd }) {
                    if (folder.cover !== '') {
                      Image(folder.cover)
                        .width(156)
                        .height(92)
                        .borderRadius(this.mineBox().coverRadius)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface2)
                    } else {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.play_square'))
                          .fontSize(26)
                          .fontColor([Tokens.dim2])
                      }
                      .width(156)
                      .height(92)
                      .borderRadius(this.mineBox().coverRadius)
                      .backgroundColor(Tokens.surface2)
                    }

                    Text(String(folder.mediaCount))
                      .fontSize(11)
                      .maxFontScale(1.15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#FFFFFF')
                      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                      .borderRadius(6)
                      .backgroundColor('#99000000')
                      .margin({ right: 6, bottom: 6 })
                  }
                  .width(156)
                  .height(92)
                  .borderRadius(this.mineBox().coverRadius)
                  .clip(true)
                }
                .alignItems(HorizontalAlign.Center)

                Text(folder.title)
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width(156)
              }
              .alignItems(HorizontalAlign.Start)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .gesture(
                LongPressGesture({ repeat: false, duration: 420 })
                  .onAction(() => {
                    this.lastFavLongPressAt = Date.now();
                    this.confirmDeleteFavFolder(folder);
                  })
              )
              .onClick(() => {
                if ((Date.now() - this.lastFavLongPressAt) < 450) {
                  return;
                }
                Haptics.tap();
                this.openFolder(folder);
              })
            }, (folder: FavFolderItem) => String(folder.id) + '_' + folder.cover)
          }
          .padding({ left: this.mineBox().scrollEdgePadH, right: this.mineBox().scrollEdgePadH })
          .constraintSize({ minWidth: '100%' })
          .justifyContent(FlexAlign.Start)
        }
        .scrollable(ScrollDirection.Horizontal)
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .width('100%')
      }
    }
    .width('100%')
    .padding(this.mineBox().sectionBottomDivider ? { top: 12, bottom: 12 } : 0)
    .border(this.mineBox().sectionBottomDivider
      ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
      : { width: 0, color: Color.Transparent })
  }

  @Builder
  historyModuleSection() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text('历史记录')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 0 })
          .layoutWeight(1)
        Row({ space: 2 }) {
          Text('全部')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .maxLines(1)
            .maxFontScale(1.25)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .fontColor([Tokens.dim2])
            .maxFontScale(1.15)
        }
        .id('mine_history_all_btn')
        .flexShrink(0)
        .onClick(() => {
          Haptics.tap();
          this.stack.pushPathByName('history', null);
        })
      }
      .width('100%')
      .padding({ left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH })

      if (this.historyEntries.length === 0) {
        if (!this.profile.isLogin) {
          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.clock_fill'))
              .fontSize(18)
              .fontColor([Tokens.accent])
            Text('暂无观看历史，登录后可同步云端记录')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim)
              .layoutWeight(1)
            Text('去登录')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
          }
          .width('100%')
          .padding(this.mineBox().emptyCardFlat
            ? { left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH, top: 6, bottom: 4 }
            : 14)
          .borderRadius(this.mineBox().emptyCardRadius)
          .backgroundColor(this.mineBox().emptyCardFlat ? Color.Transparent : Mat.cardBg(this.hdsOn))
          .border(this.mineBox().emptyCardFlat ? { width: 0, color: Color.Transparent } : Mat.cardBorder(this.hdsOn))
          .onClick(() => {
            Haptics.tap();
            this.stack.pushPathByName('login', null);
          })
        } else {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.clock_fill'))
              .fontSize(18)
              .fontColor([Tokens.dim2])
            Text('暂无观看历史记录')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim2)
          }
          .width('100%')
          .padding(this.mineBox().emptyCardFlat
            ? { left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH, top: 6, bottom: 4 }
            : 16)
          .borderRadius(this.mineBox().emptyCardRadius)
          .backgroundColor(this.mineBox().emptyCardFlat ? Color.Transparent : Mat.cardBg(this.hdsOn))
          .border(this.mineBox().emptyCardFlat ? { width: 0, color: Color.Transparent } : Mat.cardBorder(this.hdsOn))
        }
      } else {
        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.historyEntries, (entry: MineHistoryEntry) => {
              MineHistoryCard({
                entry: entry,
                onOpen: (v: VideoCardItem, heroId: string) => {
                  this.openHistoryCard(v, heroId);
                }
              })
            }, (entry: MineHistoryEntry) => 'mh_' + entry.stableKey)
          }
          .padding({ left: this.mineBox().scrollEdgePadH, right: this.mineBox().scrollEdgePadH })
          .constraintSize({ minWidth: '100%' })
          .justifyContent(FlexAlign.Start)
        }
        .id('mine_history_scroll')
        .scrollable(ScrollDirection.Horizontal)
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .width('100%')
      }
    }
    .id('mine_history_section')
    .width('100%')
    .padding(this.mineBox().sectionBottomDivider ? { top: 12, bottom: 12 } : 0)
    .border(this.mineBox().sectionBottomDivider
      ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
      : { width: 0, color: Color.Transparent })
  }

  @Builder
  bangumiModuleSection() {
    Column({ space: 8 }) {
      Row() {
        Text('追番 · 影视')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Row({ space: 2 }) {
          Text('全部')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .fontColor([Tokens.dim2])
        }
        .onClick(() => {
          Haptics.tap();
          this.stack.pushPathByName('favorites_bangumi', null);
        })
      }
      .width('100%')
      .padding({ left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH })

      if (!this.profile.isLogin) {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.film'))
            .fontSize(18)
            .fontColor([Tokens.accent])
          Text('登录后即可同步你的追番与追剧列表')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim)
            .layoutWeight(1)
          Text('去登录')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
        }
        .width('100%')
        .padding(this.mineBox().emptyCardFlat
          ? { left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH, top: 6, bottom: 4 }
          : 14)
        .borderRadius(this.mineBox().emptyCardRadius)
        .backgroundColor(this.mineBox().emptyCardFlat ? Color.Transparent : Mat.cardBg(this.hdsOn))
        .border(this.mineBox().emptyCardFlat ? { width: 0, color: Color.Transparent } : Mat.cardBorder(this.hdsOn))
        .onClick(() => {
          Haptics.tap();
          this.stack.pushPathByName('login', null);
        })
      } else if (this.bangumiItems.length === 0) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.film'))
            .fontSize(18)
            .fontColor([Tokens.dim2])
          Text('暂无追番或追剧记录')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
        }
        .width('100%')
        .padding(this.mineBox().emptyCardFlat
          ? { left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH, top: 6, bottom: 4 }
          : 16)
        .borderRadius(this.mineBox().emptyCardRadius)
        .backgroundColor(this.mineBox().emptyCardFlat ? Color.Transparent : Mat.cardBg(this.hdsOn))
        .border(this.mineBox().emptyCardFlat ? { width: 0, color: Color.Transparent } : Mat.cardBorder(this.hdsOn))
      } else {
        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.bangumiItems.slice(0, 12), (item: VideoCardItem) => {
              Column({ space: 5 }) {
                Stack({ alignContent: Alignment.BottomStart }) {
                  Image(item.cover)
                    .id('hl_mine_bgm_' + item.id)
                    .width(102)
                    .height(136)
                    .borderRadius(this.mineBox().coverRadius)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)

                  if (item.badgeText !== '') {
                    Text(item.badgeText)
                      .fontSize(9.5)
                      .maxFontScale(1.15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#FFFFFF')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(5)
                      .backgroundColor('#A6000000')
                      .margin({ left: 5, right: 5, bottom: 5 })
                      .constraintSize({ maxWidth: 92 })
                  }
                }
                .width(102)
                .height(136)
                .borderRadius(this.mineBox().coverRadius)
                .clip(true)

                Text(item.title)
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width(102)

                if (item.ownerName !== '') {
                  Text(item.ownerName)
                    .fontSize(10.5)
                    .fontColor(Tokens.dim2)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width(102)
                }
              }
              .alignItems(HorizontalAlign.Start)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                Haptics.tap();
                HeroTransition.captureForPlayer(
                  this.getUIContext(),
                  'hl_mine_bgm_' + item.id,
                  this.mineBox().coverRadius,
                  HeroTransition.playerMatchKey('', 0, item.aid, 0)
                );
                this.openBangumi(item);
              })
            }, (item: VideoCardItem) => 'mbgm_' + item.id)
          }
          .padding({ left: this.mineBox().scrollEdgePadH, right: this.mineBox().scrollEdgePadH })
          .constraintSize({ minWidth: '100%' })
          .justifyContent(FlexAlign.Start)
        }
        .scrollable(ScrollDirection.Horizontal)
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .width('100%')
      }
    }
    .width('100%')
    .padding(this.mineBox().sectionBottomDivider ? { top: 12, bottom: 12 } : 0)
    .border(this.mineBox().sectionBottomDivider
      ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
      : { width: 0, color: Color.Transparent })
  }

  @Builder
  offlineModuleSection() {
    Column({ space: 8 }) {
      Row() {
        Text('离线缓存')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Row({ space: 2 }) {
          Text(this.offlineCount > 0 ? ('全部 ' + this.offlineCount) : '全部')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .fontColor([Tokens.dim2])
        }
        .onClick(() => {
          Haptics.tap();
          this.stack.pushPathByName('hub_offline', null);
        })
      }
      .width('100%')
      .padding({ left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH })

      if (this.offlineItems.length === 0) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.arrow_down_circle'))
            .fontSize(18)
            .fontColor([Tokens.dim2])
          Text('暂无本机离线缓存视频')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
        }
        .width('100%')
        .padding(this.mineBox().emptyCardFlat
          ? { left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH, top: 6, bottom: 4 }
          : 16)
        .borderRadius(this.mineBox().emptyCardRadius)
        .backgroundColor(this.mineBox().emptyCardFlat ? Color.Transparent : Mat.cardBg(this.hdsOn))
        .border(this.mineBox().emptyCardFlat ? { width: 0, color: Color.Transparent } : Mat.cardBorder(this.hdsOn))
      } else {
        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.offlineItems.slice(0, 10), (item: OfflineCacheItem) => {
              Column({ space: 5 }) {
                Stack({ alignContent: Alignment.BottomEnd }) {
                  if (item.cover !== '') {
                    Image(item.cover)
                      .width(156)
                      .height(90)
                      .borderRadius(this.mineBox().coverRadius)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface2)
                  } else {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.play_square'))
                        .fontSize(24)
                        .fontColor([Tokens.dim2])
                    }
                    .width(156)
                    .height(90)
                    .borderRadius(this.mineBox().coverRadius)
                    .backgroundColor(Tokens.surface2)
                  }

                  Text((item.qualityLabel !== '' ? (item.qualityLabel + ' · ') : '') + Format.bytes(item.sizeBytes))
                    .fontSize(10)
                    .maxFontScale(1.15)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: 146 })
                    .fontColor('#FFFFFF')
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(5)
                    .backgroundColor('#99000000')
                    .margin({ right: 5, bottom: 5 })
                }
                .width(156)
                .height(90)
                .borderRadius(this.mineBox().coverRadius)
                .clip(true)

                Text(item.title)
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width(156)

                Text(item.ownerName !== '' ? item.ownerName : Format.duration(item.durationSec))
                  .fontSize(11)
                  .fontColor(Tokens.dim2)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width(156)
              }
              .alignItems(HorizontalAlign.Start)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                Haptics.tap();
                this.openOfflineItem(item);
              })
            }, (item: OfflineCacheItem) => 'moff_' + item.bvid + '_' + item.cid)
          }
          .padding({ left: this.mineBox().scrollEdgePadH, right: this.mineBox().scrollEdgePadH })
          .constraintSize({ minWidth: '100%' })
          .justifyContent(FlexAlign.Start)
        }
        .scrollable(ScrollDirection.Horizontal)
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .width('100%')
      }
    }
    .width('100%')
    .padding(this.mineBox().sectionBottomDivider ? { top: 12, bottom: 12 } : 0)
    .border(this.mineBox().sectionBottomDivider
      ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
      : { width: 0, color: Color.Transparent })
  }

  @Builder
  aiSummaryModuleSection() {
    Column({ space: 8 }) {
      Row() {
        Text('AI 总结')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Row({ space: 2 }) {
          Text(this.aiSummaryCount > 0 ? ('全部 ' + this.aiSummaryCount) : '全部')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .fontColor([Tokens.dim2])
        }
        .onClick(() => {
          Haptics.tap();
          this.stack.pushPathByName('hub_ai', null);
        })
      }
      .width('100%')
      .padding({ left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH })

      if (this.aiSummaryItems.length === 0) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.wand_and_stars'))
            .fontSize(18)
            .fontColor([Tokens.dim2])
          Text('暂无已保存的 AI 视频总结')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
        }
        .width('100%')
        .padding(this.mineBox().emptyCardFlat
          ? { left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH, top: 6, bottom: 4 }
          : 16)
        .borderRadius(this.mineBox().emptyCardRadius)
        .backgroundColor(this.mineBox().emptyCardFlat ? Color.Transparent : Mat.cardBg(this.hdsOn))
        .border(this.mineBox().emptyCardFlat ? { width: 0, color: Color.Transparent } : Mat.cardBorder(this.hdsOn))
      } else {
        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.aiSummaryItems.slice(0, 8), (item: AiSummaryItem) => {
              Column({ space: 6 }) {
                Row({ space: 8 }) {
                  if (item.cover !== '') {
                    Image(item.cover)
                      .width(44)
                      .height(30)
                      .borderRadius(this.mineBox().continuous ? 4 : 6)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface2)
                  }
                  Text(item.title)
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Text(item.summary.replace(/\s+/g, ' ').trim())
                  .fontSize(11.5)
                  .fontColor(Tokens.dim)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .lineHeight(17)
                  .width('100%')
              }
              .width(216)
              .padding(12)
              .borderRadius(this.mineBox().textCardRadius)
              .backgroundColor(this.mineBox().textCardFlat ? Tokens.surface2 : Mat.cardBg(this.hdsOn))
              .border(this.mineBox().textCardFlat ? { width: 0.5, color: Tokens.lineSoft } : Mat.cardBorder(this.hdsOn))
              .alignItems(HorizontalAlign.Start)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                Haptics.tap();
                this.stack.pushPathByName('hub_ai', null);
              })
            }, (item: AiSummaryItem) => 'mai_' + item.bvid + '_' + item.updatedAt)
          }
          .padding({ left: this.mineBox().scrollEdgePadH, right: this.mineBox().scrollEdgePadH })
          .constraintSize({ minWidth: '100%' })
          .justifyContent(FlexAlign.Start)
        }
        .scrollable(ScrollDirection.Horizontal)
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .width('100%')
      }
    }
    .width('100%')
    .padding(this.mineBox().sectionBottomDivider ? { top: 12, bottom: 12 } : 0)
    .border(this.mineBox().sectionBottomDivider
      ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
      : { width: 0, color: Color.Transparent })
  }

  @Builder
  notesModuleSection() {
    Column({ space: 8 }) {
      Row() {
        Text('视频笔记')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Row({ space: 2 }) {
          Text(this.noteCount > 0 ? ('全部 ' + this.noteCount) : '全部')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .fontColor([Tokens.dim2])
        }
        .onClick(() => {
          Haptics.tap();
          this.stack.pushPathByName('hub_notes', null);
        })
      }
      .width('100%')
      .padding({ left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH })

      if (this.noteItems.length === 0) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.square_and_pencil'))
            .fontSize(18)
            .fontColor([Tokens.dim2])
          Text('暂无本地视频时间戳笔记')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
        }
        .width('100%')
        .padding(this.mineBox().emptyCardFlat
          ? { left: this.mineBox().sectionHeaderPadH, right: this.mineBox().sectionHeaderPadH, top: 6, bottom: 4 }
          : 16)
        .borderRadius(this.mineBox().emptyCardRadius)
        .backgroundColor(this.mineBox().emptyCardFlat ? Color.Transparent : Mat.cardBg(this.hdsOn))
        .border(this.mineBox().emptyCardFlat ? { width: 0, color: Color.Transparent } : Mat.cardBorder(this.hdsOn))
      } else {
        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.noteItems.slice(0, 8), (note: VideoNoteItem) => {
              Column({ space: 6 }) {
                Row({ space: 6 }) {
                  Text(Format.duration(note.timestampSec))
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accentSoft)
                  Text(note.title)
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Text(note.content.replace(/\s+/g, ' ').trim())
                  .fontSize(11.5)
                  .fontColor(Tokens.dim)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .lineHeight(17)
                  .width('100%')
              }
              .width(216)
              .padding(12)
              .borderRadius(this.mineBox().textCardRadius)
              .backgroundColor(this.mineBox().textCardFlat ? Tokens.surface2 : Mat.cardBg(this.hdsOn))
              .border(this.mineBox().textCardFlat ? { width: 0.5, color: Tokens.lineSoft } : Mat.cardBorder(this.hdsOn))
              .alignItems(HorizontalAlign.Start)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                Haptics.tap();
                if (note.bvid !== '') {
                  this.openNoteVideo(note);
                } else {
                  this.stack.pushPathByName('hub_notes', null);
                }
              })
            }, (note: VideoNoteItem) => 'mnote_' + note.id + '_' + note.updatedAt)
          }
          .padding({ left: this.mineBox().scrollEdgePadH, right: this.mineBox().scrollEdgePadH })
          .constraintSize({ minWidth: '100%' })
          .justifyContent(FlexAlign.Start)
        }
        .scrollable(ScrollDirection.Horizontal)
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .width('100%')
      }
    }
    .width('100%')
    .padding(this.mineBox().sectionBottomDivider ? { top: 12, bottom: 12 } : 0)
    .border(this.mineBox().sectionBottomDivider
      ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
      : { width: 0, color: Color.Transparent })
  }

  @Builder
  profileDetailSheet() {
    Column({ space: 14 }) {
      Row({ space: 12 }) {
        if (this.profile.face !== '') {
          Stack() {
            VerifiedAvatarView({
              srcUrl: this.profile.face,
              avatarSize: 56,
              officialVerify: this.profile.officialVerify ?? -1
            })
          }
          .id(this.profileAvatarHeroId)
          .width(56)
          .height(56)
          .borderRadius(28)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .accessibilityText('查看高清头像')
          .onClick(() => {
            const faceUrl: string = normalizeUpSpaceAvatarUrl(this.profile.face);
            if (faceUrl === '') {
              return;
            }
            Haptics.tap();
            HeroTransition.openBigImage(
              this.getUIContext(),
              faceUrl,
              this.profileAvatarHeroId,
              UP_SPACE_AVATAR_RADIUS_VP
            );
          })
        }
        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Text(this.profile.uname)
              .fontSize(Tokens.fsTitle)
              .maxFontScale(1.3)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ minWidth: 0 })
              .flexShrink(1)
            Text('LV' + this.profile.level)
              .fontSize(10.5)
              .maxFontScale(1.12)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.levelBg)
              .maxLines(1)
              .flexShrink(0)
          }
          .width('100%')
          Text('UID ' + this.profile.mid + ' · 硬币 ' + this.profile.coins)
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .constraintSize({ minWidth: 0 })
        .layoutWeight(1)
      }
      .width('100%')

      // 经验条收纳在二级账号详情面板，不占首页首屏空间
      Column({ space: 6 }) {
        Row() {
          Text('成长经验')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim)
          Blank()
          Text(this.profile.currentExp + ' / ' + this.profile.nextExp)
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
        }
        .width('100%')

        Progress({
          value: this.profile.currentExp,
          total: Math.max(1, this.profile.nextExp),
          type: ProgressType.Linear
        })
          .width('100%')
          .height(6)
          .color(Tokens.accent)
          .backgroundColor(Tokens.surface3)

        // PiliNara 每日投币经验进度指示
        Row() {
          Text('今日投币经验')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim)
          Blank()
          Text(this.todayCoinExp + ' / 50' + (this.todayCoinExp >= 50 ? '（已满）' : ''))
            .fontSize(Tokens.fsCaption)
            .fontColor(this.todayCoinExp >= 50 ? Tokens.accent : Tokens.dim2)
        }
        .width('100%')
        .padding({ top: 6 })

        Progress({
          value: this.todayCoinExp,
          total: 50,
          type: ProgressType.Linear
        })
          .width('100%')
          .height(5)
          .color(this.todayCoinExp >= 50 ? '#10B981' : Tokens.accent)
          .backgroundColor(Tokens.surface3)
      }
      .width('100%')
      .padding(14)
      .borderRadius(Tokens.rCard)
      .backgroundColor(Tokens.surface2)

      Row({ space: 8 }) {
        Text('关注 ' + this.profile.following)
          .fontSize(Tokens.fsFoot)
          .minFontSize(10)
          .maxFontSize(Tokens.fsFoot)
          .maxFontScale(1.2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .padding({ left: 6, right: 6, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            this.profileSheetOpen = false;
            const p: RelationsRouteParam = { mid: this.profile.mid, mode: 'following', title: '我的关注' };
            this.stack.pushPathByName('relations', p);
          })

        Text('粉丝 ' + this.profile.follower)
          .fontSize(Tokens.fsFoot)
          .minFontSize(10)
          .maxFontSize(Tokens.fsFoot)
          .maxFontScale(1.2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .padding({ left: 6, right: 6, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            this.profileSheetOpen = false;
            const p: RelationsRouteParam = { mid: this.profile.mid, mode: 'follower', title: '我的粉丝' };
            this.stack.pushPathByName('relations', p);
          })

        Text('切换账号')
          .fontSize(Tokens.fsFoot)
          .minFontSize(10)
          .maxFontSize(Tokens.fsFoot)
          .maxFontScale(1.2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accent)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .padding({ left: 6, right: 6, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.accentSoft)
          .onClick(() => {
            this.profileSheetOpen = false;
            this.stack.pushPathByName('login', null);
          })
      }
      .width('100%')

      Row({ space: 10 }) {
        Text('进入个人空间')
          .fontSize(Tokens.fsBody)
          .maxFontScale(1.22)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .padding({ left: 8, right: 8, top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .onClick(() => {
            this.profileSheetOpen = false;
            this.openSelfSpace();
          })

        Text('退出登录')
          .fontSize(Tokens.fsBody)
          .maxFontScale(1.22)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.err)
          .textAlign(TextAlign.Center)
          .layoutWeight(0.75)
          .padding({ left: 8, right: 8, top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            Haptics.warn();
            this.profileSheetOpen = false;
            void BiliAuthApi.logout().then(() => {
              Toast.ok('已退出当前账号');
              AppStorage.setOrCreate('authRefreshTick', Date.now());
            });
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 24 })
  }

  @Builder
  shortcutCustomizeSheet() {
    MineShortcutsSheetContent({
      hdsOn: this.hdsOn,
      onOpenMoreSettings: () => {
        this.shortcutSheetOpen = false;
        this.stack.pushPathByName('settings_mine_display', makeSettingsAnchorParam('mine_modules'));
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Refresh({ refreshing: $$this.refreshing, refreshingContent: this.hiddenRefreshContent }) {
        Scroll(this.scroller) {
          Column({ space: this.mineBox().sectionSpace }) {
            FloatingRefreshTopSpacer({
              topPadVp: FloatingBarSpec.contentTopPad(this.topInset, false),
              refreshing: this.refreshing,
              triggerOffsetVp: PULL_REFRESH_TRIGGER_OFFSET_VP,
              indicatorId: 'mine_pull_refresh_indicator',
              controller: this.pullRefreshCtrl
            })

            // 1. 紧凑型个人抬头卡（释放首屏高度）
            if (this.isMineVisible('mine_profile')) {
            Row({ space: 12 }) {
              if (this.profile.isLogin && this.profile.face !== '') {
                VerifiedAvatarView({
                  srcUrl: this.profile.face,
                  avatarSize: 48,
                  officialVerify: this.profile.officialVerify ?? -1
                })
              } else {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.person_fill'))
                    .fontSize(24)
                    .fontColor([Tokens.accent])
                }
                .width(48)
                .height(48)
                .borderRadius(24)
                .backgroundColor(Tokens.accentSoft)
              }

              Column({ space: 4 }) {
                Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
                  Text(this.profile.isLogin ? this.profile.uname : '点击登录 B 站账号')
                    .fontSize(17)
                    .maxFontScale(1.32)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: '100%' })
                    .margin({ right: 6, top: 1, bottom: 1 })

                  if (this.showVipBadge && this.profile.isLogin && this.profile.vipLabel !== '') {
                    Text(this.profile.vipLabel)
                      .fontSize(10)
                      .maxFontScale(1.12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#FFFFFF')
                      .maxLines(1)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.gold)
                      .margin({ right: 5, top: 1, bottom: 1 })
                  }
                  if (this.profile.isLogin && this.profile.level > 0) {
                    Text('LV' + this.profile.level)
                      .fontSize(10)
                      .maxFontScale(1.12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor('#FFFFFF')
                      .maxLines(1)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.levelBg)
                      .margin({ top: 1, bottom: 1 })
                  }
                }
                .width('100%')

                if (this.profile.isLogin) {
                  Text('关注 ' + this.profile.following + ' · 动态 ' + this.profile.dynamicCount + ' · 粉丝 ' + this.profile.follower)
                    .fontSize(Tokens.fsCaption)
                    .maxFontScale(1.3)
                    .fontColor(Tokens.dim2)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
              }
              .alignItems(HorizontalAlign.Start)
              .constraintSize({ minWidth: 0 })
              .layoutWeight(1)

              Row({ space: 2 }) {
                Text(this.profile.isLogin ? '空间' : '登录')
                  .fontSize(Tokens.fsCaption)
                  .maxFontScale(1.18)
                  .maxLines(1)
                  .fontColor(Tokens.dim2)
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(13)
                  .maxFontScale(1.15)
                  .fontColor([Tokens.dim2])
              }
              .flexShrink(0)
            }
            .id('mine_profile_card')
            .width('100%')
            .padding({
              left: this.mineBox().profilePadH,
              right: this.mineBox().profilePadH,
              top: this.mineBox().profilePadV,
              bottom: this.mineBox().profilePadV
            })
            .borderRadius(this.mineBox().profileRadius)
            .backgroundColor(this.mineBox().profileFlat ? Color.Transparent : Mat.cardBg(this.hdsOn))
            .border(this.mineBox().profileFlat
              ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
              : Mat.cardBorder(this.hdsOn))
            .shadow(this.mineBox().showShadow ? Mat.feedCardShadow(this.hdsOn) : undefined)
            .clip(true)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: this.mineBox().profileFlat ? 0.99 : 0.98 })
            .onClick(() => {
              Haptics.tap();
              if (this.profile.isLogin) {
                this.profileSheetOpen = true;
              } else {
                this.stack.pushPathByName('login', null);
              }
            })
            }

            // 2. 首屏高频快捷区（支持自定义增删收藏/稍后再看等入口与排序，长按卡片或点右上角「自定义」原地编辑）
            if (this.visibleShortcutIds().length > 0) {
              Column({ space: this.mineBox().shortcutGridFlat ? 6 : 8 }) {
                Row() {
                  Text('快捷入口')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.dim2)
                  Blank()
                  Row({ space: 4 }) {
                    SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
                      .fontSize(12)
                      .maxFontScale(1.15)
                      .fontColor([Tokens.dim2])
                    Text('自定义')
                      .fontSize(Tokens.fsCaption)
                      .maxFontScale(1.2)
                      .fontColor(Tokens.dim2)
                  }
                  .id('mine_bento_customize_btn')
                  .padding({ left: 8, right: 6, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    Haptics.tap();
                    this.shortcutSheetOpen = true;
                  })
                }
                .width('100%')
                .padding({
                  left: this.mineBox().sectionHeaderPadH,
                  right: this.mineBox().sectionHeaderPadH,
                  top: this.mineBox().shortcutGridFlat ? 10 : 0
                })
                .alignItems(VerticalAlign.Center)

                Column({ space: this.mineBox().shortcutRowGap }) {
                  ForEach(this.visibleShortcutRows(), (row: MineShortcutRowSpec) => {
                    Row({ space: this.mineBox().shortcutColGap }) {
                      ForEach(row.ids, (tileId: string, idx: number) => {
                        MineShortcutTile({
                          tileId: tileId,
                          title: mineShortcutTitle(tileId),
                          symbol: mineShortcutSymbol(tileId),
                          showCount: this.shortcutShowCount(tileId),
                          count: this.shortcutCount(tileId),
                          plusSign: this.shortcutPlusSign(tileId),
                          unitText: this.shortcutUnitText(tileId),
                          wide: this.isWideBento(),
                          stacked: this.shouldStackBentoTile(),
                          entered: this.entered,
                          cardDelay: this.shortcutCardDelay(row.rowIndex, idx),
                          hdsOn: this.hdsOn,
                          flatContinuous: this.mineBox().shortcutGridFlat,
                          showRightHairline: this.mineBox().shortcutGridFlat && idx < (row.ids.length - 1),
                          onTap: () => {
                            this.openShortcut(tileId);
                          },
                          onLongPressCustomize: () => {
                            this.shortcutSheetOpen = true;
                          }
                        })
                          .layoutWeight(1)
                      }, (tileId: string) => 'msc_' + tileId)
                    }
                    .width('100%')
                    .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
                      this.wave.recordSize('mine_row' + (row.rowIndex + 1), n);
                    })
                  }, (row: MineShortcutRowSpec) => 'mscr_' + row.rowIndex + '_' + row.ids.join(','))
                }
                .width('100%')
                .border(this.mineBox().shortcutGridFlat
                  ? { width: { top: 0.5 }, color: Tokens.lineSoft }
                  : { width: 0, color: Color.Transparent })
              }
              .width('100%')
            }

            // 3. 可自定义底部内容模块区（默认「历史记录」+「稍后再看」+「我的收藏」，支持自由增删与调整先后顺序）
            ForEach(this.visibleMineModules(), (modId: string) => {
              if (modId === 'watch_later') {
                this.watchLaterModuleSection()
              } else if (modId === 'favorites') {
                this.favoritesModuleSection()
              } else if (modId === 'history') {
                this.historyModuleSection()
              } else if (modId === 'bangumi') {
                this.bangumiModuleSection()
              } else if (modId === 'offline') {
                this.offlineModuleSection()
              } else if (modId === 'ai_summary') {
                this.aiSummaryModuleSection()
              } else if (modId === 'notes') {
                this.notesModuleSection()
              }
            }, (modId: string) => 'mine_mod_' + modId)

            // 留足悬浮底栏与迷你音频条呼吸空间，滚至末尾干净无遮挡
            ShellBottomSpacer({
              baseReserveVp: isShellSideRailActive(this.tabletNavMode, this.appliedWinWidthVp)
                ? resolveSideRailContentBottomReserveVp(this.bottomInset, 22)
                : resolveDockContentReserveVp(this.bottomInset, Tokens.dockReserve, 22, this.dockBottomOffsetVp),
              baseExtraVp: 22,
              winWidthVp: this.appliedWinWidthVp
            })
          }
          .width('100%')
          .constraintSize(this.appliedWinWidthVp >= 1080 ? { maxWidth: 960 } : {})
          .padding({ left: this.mineBox().outerPadH, right: this.mineBox().outerPadH })
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onDidScroll(() => {
          const y: number = this.scroller.currentOffset().yOffset;
          const isSc: boolean = y > 10;
          if (isSc !== this.scrolled) {
            this.scrolled = isSc;
          }
          setShellTabScrolled('2', isSc);
        })
      }
      .refreshOffset(PULL_REFRESH_TRIGGER_OFFSET_VP)
      .pullToRefresh(true)
      .onOffsetChange((offset: number) => {
        this.pullRefreshCtrl.notifyOffset(offset, PULL_REFRESH_TRIGGER_OFFSET_VP);
      })
      .onStateChange((state: RefreshStatus) => {
        this.pullRefreshCtrl.notifyState(state);
      })
      .onRefreshing(() => {
        if (shouldSuppressDuplicateOnRefreshing(this.refreshInFlight, false)) {
          return;
        }
        Haptics.soft();
        this.scrolled = false;
        setShellTabScrolled('2', false);
        void this.reloadAll();
      })
      .width('100%')
      .height('100%')

      // 独立 0x0 锚点挂载个人详情半模态
      Row()
        .width(0)
        .height(0)
        .bindSheet(
          $$this.profileSheetOpen,
          this.profileDetailSheet(),
          Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.profileSheetOpen = false;
          })
        )

      // 独立 0x0 锚点挂载快捷入口自定义半模态
      Row()
        .width(0)
        .height(0)
        .bindSheet(
          $$this.shortcutSheetOpen,
          this.shortcutCustomizeSheet(),
          Mat.sheetOpts(this.hdsOn, '74%', () => {
            this.shortcutSheetOpen = false;
          })
        )
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.minePageBg())
  }
}
