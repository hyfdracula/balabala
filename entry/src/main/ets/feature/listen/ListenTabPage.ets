import { ComponentContent } from '@kit.ArkUI';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import {
  columnsTemplateOf,
  resolveFolderColumns,
  resolveListColumns,
  resolvePagePad
} from '../../common/Adaptive';
import { EmptyStateView, FloatingBarSpec } from '../../common/Chrome';
import {
  DOCK_BOTTOM_OFFSET_DEFAULT,
  DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT,
  resolveDockContentReserveVp
} from '../../common/DockConfig';
import {
  AUDIO_MINI_BAR_SHELL_EXTRA_VP,
  isBottomAudioMiniBarOccupying,
  resolveShellTabBottomReserveVp
} from '../../common/SafeAreaReservePolicy';
import {
  TABLET_NAV_MODE_BOTTOM,
  isShellSideRailActive,
  resolveSideRailContentBottomReserveVp
} from '../../common/TabletNavPolicy';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import { SleepTimerSheetView } from '../../common/SleepTimerSheet';
import { StorageKeys } from '../../common/StorageKeys';
import {
  FloatingRefreshController,
  FloatingRefreshTopSpacer,
  createHiddenRefreshContent,
  disposeHiddenRefreshContent
} from '../../common/FloatingRefreshIndicator';
import { PULL_REFRESH_TRIGGER_OFFSET_VP } from '../../common/PullRefreshIndicatorPolicy';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  AudioTrackItem,
  FavFolderItem,
  ListenUpSourceItem,
  LocalAudioPlaylist,
  OfflineCacheItem,
  PlayerRouteParam,
  UpSpaceRouteParam,
  VideoCardItem
} from '../../common/Types';
import { BiliFeedApi, FeedResult } from '../../core/api/BiliFeedApi';
import { BiliUserApi, FavFolderPageResult } from '../../core/api/BiliUserApi';
import { filterGuardedRemovedWatchLater, sharedWatchLaterStore } from '../../core/api/WatchLaterStateHelper';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { setDockHidden, setShellTabScrolled, setTopBarHidden, TopBarScrollTracker } from '../shell/ShellTopBar';
import {
  DEFAULT_LISTEN_PLAYLIST_ORDER,
  DEFAULT_LISTEN_PLAYLIST_ORDER_KEY,
  LISTEN_PLAYLIST_SECTION_FAV,
  LISTEN_PLAYLIST_SECTION_LOCAL,
  LISTEN_PLAYLIST_SECTION_OFFLINE,
  ListenPlaylistSectionId,
  applyLocalPlaylistTopPin,
  isLocalPlaylistPinnedTop,
  normalizeListenPlaylistOrder,
  parseListenPlaylistOrderKey,
  resolveVisibleListenPlaylistSections
} from './ListenPlaylistOrderConfig';
import { ListenPlaylistOrderSheetContent } from './ListenPlaylistOrderSheet';
import { LISTEN_UP_SOURCE_SORT_PUBDATE } from './ListenUpSourceRules';
import { ListenUpSourcesPane } from './ListenUpSourcesPane';

interface ListenPartitionOpt {
  rid: number;
  label: string;
}

const LISTEN_PARTITIONS: ListenPartitionOpt[] = [
  { rid: 3, label: '音乐榜' },
  { rid: 119, label: '鬼畜' },
  { rid: 36, label: '知识' },
  { rid: 0, label: '全站' }
];

const MUSIC_HOT_TAGS: string[] = ['纯音乐', '翻唱', '周杰伦', '白噪音', '钢琴曲', '播客', 'ACG 音乐', '爵士'];

/**
 * 独立「听」音频空间主页面（参考 BiliPai 独立入口并融合 BiliMusic 音频能力）：
 * - 发现（音乐区排行榜/知识播客/全站热听 + 一键随机/全部连播）
 * - 歌单（B 站收藏夹一键歌单 + 本地自建歌单 + 离线缓存音频）
 * - 听单（稍后再看听单 + 最近听过 + 站内搜歌/播客）
 * - 电台（B 站电台直播分区纯音频收听）
 */
@Component
export struct ListenTabPage {
  @Consume('stack') stack: NavPathStack;

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') @Watch('onWinWidthChanged') winWidthVp: number = 390;
  @StorageLink('playerRouteActive') @Watch('onListenVisibilityDepChange') playerRouteActive: boolean = false;
  @StorageLink('navStackDepth') @Watch('onListenVisibilityDepChange') navStackDepth: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('topBarAutoHide') topBarAutoHide: boolean = false;
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink(StorageKeys.DOCK_BOTTOM_OFFSET_VP) dockBottomOffsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT;
  @StorageLink(StorageKeys.DOCK_FOLLOW_SYSTEM_HEIGHT) dockFollowSystemHeight: boolean = DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT;
  @StorageLink(StorageKeys.TABLET_NAV_MODE) tabletNavMode: string = TABLET_NAV_MODE_BOTTOM;
  @StorageLink('authRev') @Watch('onAuthRev') authRev: number = 0;
  @StorageLink(StorageKeys.MINE_ASSETS_TICK) @Watch('onMineAssetsTick') mineAssetsTick: number = 0;
  @StorageLink(StorageKeys.WATCH_LATER_REV) @Watch('onWatchLaterRevChanged') watchLaterRev: number = 0;
  @StorageLink('shellTab') @Watch('onShellTabChanged') shellTab: number = 0;
  @StorageLink('tabReselectTick') @Watch('onTabReselect') tabReselectTick: string = '';

  @StorageLink('listenActiveSub') @Watch('onSubTabChanged') listenActiveSub: string = 'music';
  @StorageLink('listenQueueSub') listenQueueSub: string = 'search';
  @StorageLink('listenPlaylistRev') @Watch('reloadLocalPlaylists') listenPlaylistRev: number = 0;
  @StorageLink(StorageKeys.LISTEN_PLAYLIST_ORDER_KEY) @Watch('onPlaylistOrderKeyChanged') listenPlaylistOrderKey: string =
    DEFAULT_LISTEN_PLAYLIST_ORDER_KEY;
  @StorageLink(StorageKeys.LISTEN_PLAYLIST_DETAIL_OPEN) listenPlaylistDetailOpen: boolean = false;
  @StorageLink(StorageKeys.LISTEN_RESET_PLAYLIST_DETAIL_TICK) @Watch('onResetPlaylistDetailTick') listenResetDetailTick: number = 0;
  @StorageLink(StorageKeys.LISTEN_UP_SOURCES_REV) listenUpSourcesRev: number = 0;
  @StorageLink('listenSearchFocusTick') @Watch('onSearchTrigger') listenSearchFocusTick: number = 0;

  @StorageLink('audioActive') audioActive: boolean = false;
  @StorageLink(StorageKeys.AUDIO_PLAYER_SHEET_OPEN) audioPlayerSheetOpen: boolean = false;
  @StorageLink('audioMiniRightMode') audioMiniRightMode: boolean = false;
  @StorageLink('audioPlaying') audioPlaying: boolean = false;
  @StorageLink('audioTrackKey') audioTrackKey: string = '';
  @StorageLink('audioTitle') audioTitle: string = '';
  @StorageLink('audioArtist') audioArtist: string = '';
  @StorageLink('audioCover') audioCover: string = '';
  @StorageLink('audioQualityLabel') audioQualityLabel: string = '音频';
  @StorageLink('audioSleepMode') audioSleepMode: number = 0;
  @StorageLink('audioSleepRemainSec') audioSleepRemainSec: number = 0;

  // 发现：分区排行
  @State private activeRid: number = 3;
  private musicSearchSeq: number = 0;
  @State private musicItems: VideoCardItem[] = [];
  @State private musicLoading: boolean = false;
  @State private musicError: string = '';
  @State private musicRefreshing: boolean = false;

  // 歌单：B 站收藏夹 + 本地自建歌单 + 离线缓存
  @State private isLoggedIn: boolean = false;
  @State private favFolders: FavFolderItem[] = [];
  @State private favFoldersLoading: boolean = false;
  @State @Watch('syncPlaylistDetailFlag') private selectedFavFolder: FavFolderItem | null = null;
  @State private favFolderTracks: VideoCardItem[] = [];
  @State private favFolderLoading: boolean = false;
  @State private favFilterText: string = '';
  @State private localPlaylists: LocalAudioPlaylist[] = [];
  @State @Watch('syncPlaylistDetailFlag') private selectedLocalPlaylist: LocalAudioPlaylist | null = null;
  @State private offlineCaches: OfflineCacheItem[] = [];
  @State private playlistOrder: ListenPlaylistSectionId[] = DEFAULT_LISTEN_PLAYLIST_ORDER.slice();
  @State private playlistOrderSheetOpen: boolean = false;

  // 听单：稍后再看 / 最近听过 / 搜歌
  @State private watchLaterItems: VideoCardItem[] = [];
  @State private watchLaterLoading: boolean = false;
  @State private recentTracks: AudioTrackItem[] = [];
  @State private searchDraft: string = '';
  @State private searchScopeMusicOnly: boolean = true;
  @State private searchResults: VideoCardItem[] = [];
  @State private searchLoading: boolean = false;
  @State private searchError: string = '';
  @State private hasSearched: boolean = false;

  // 电台：B 站电台直播
  @State private radioItems: VideoCardItem[] = [];
  @State private radioLoading: boolean = false;
  @State private radioError: string = '';

  // 来源：UP 主自动连播刷新触发器
  @State private sourcesRefreshTick: number = 0;

  // 半模态弹窗（创建歌单 / 单曲操作）
  @State private appliedWinWidthVp: number = 390;
  @State private sheetKind: string = ''; // '' | 'create_pl' | 'track_menu' | 'sleep'
  @State private sheetOpen: boolean = false;
  @State private newPlDraft: string = '';
  @State private menuTrack: AudioTrackItem | null = null;

  private mainScroller: Scroller = new Scroller();
  private musicScroller: Scroller = new Scroller();
  private readonly musicSource: ArrayDataSource<VideoCardItem> = new ArrayDataSource<VideoCardItem>();
  private pullRefreshCtrl: FloatingRefreshController = new FloatingRefreshController();
  private hiddenRefreshContent: ComponentContent<Object> | undefined = undefined;
  private topTracker: TopBarScrollTracker = new TopBarScrollTracker();
  private scrollViewportH: number = 0;
  private scrollContentH: number = 0;
  private musicLoadedRid: number = -1;
  private musicLoadSeq: number = 0;
  private pageDisposed: boolean = false;
  private favLoadedOnce: boolean = false;
  private favFoldersLoadSeq: number = 0;
  private wlLoadedOnce: boolean = false;
  private radioLoadedOnce: boolean = false;

  private pendingWinWidthSync: boolean = false;

  private isListenForegroundVisible(): boolean {
    return !this.playerRouteActive && this.navStackDepth === 0 && this.shellTab === 3;
  }

  private onListenVisibilityDepChange(): void {
    if (this.isListenForegroundVisible() && this.pendingWinWidthSync) {
      this.pendingWinWidthSync = false;
      if (Math.abs(this.winWidthVp - this.appliedWinWidthVp) > 1) {
        this.appliedWinWidthVp = this.winWidthVp;
      }
    }
  }

  private onWinWidthChanged(): void {
    if (!this.isListenForegroundVisible()) {
      this.pendingWinWidthSync = true;
      return;
    }
    this.pendingWinWidthSync = false;
    if (Math.abs(this.winWidthVp - this.appliedWinWidthVp) > 1) {
      this.appliedWinWidthVp = this.winWidthVp;
    }
  }

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.hiddenRefreshContent = createHiddenRefreshContent(this.getUIContext());
    this.appliedWinWidthVp = this.winWidthVp;
    this.isLoggedIn = BiliHttp.hasLoginCookie();
    this.localPlaylists = PrefsStore.loadLocalAudioPlaylists();
    this.offlineCaches = PrefsStore.loadOfflineCaches();
    this.playlistOrder = normalizeListenPlaylistOrder(PrefsStore.settings().listenPlaylistOrder);
    this.syncPlaylistDetailFlag();
    this.recentTracks = PrefsStore.loadRecentAudioTracks();
    if (this.isLoggedIn && this.listenQueueSub === 'search' && this.watchLaterItems.length === 0) {
      this.listenQueueSub = 'watch_later';
    }
    if (this.shellTab === 3) {
      this.ensureActiveSubLoaded(false);
    }
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.listenPlaylistDetailOpen = false;
    this.pullRefreshCtrl.reset();
    disposeHiddenRefreshContent(this.hiddenRefreshContent);
    this.hiddenRefreshContent = undefined;
  }

  private onShellTabChanged(): void {
    if (this.shellTab === 3) {
      this.onListenVisibilityDepChange();
      this.isLoggedIn = BiliHttp.hasLoginCookie();
      this.reloadLocalPlaylists();
      this.playlistOrder = normalizeListenPlaylistOrder(PrefsStore.settings().listenPlaylistOrder);
      this.recentTracks = PrefsStore.loadRecentAudioTracks();
      this.offlineCaches = PrefsStore.loadOfflineCaches();
      this.ensureActiveSubLoaded(false);
    }
  }

  private onAuthRev(): void {
    this.isLoggedIn = BiliHttp.hasLoginCookie();
    this.favFoldersLoadSeq += 1;
    this.favLoadedOnce = false;
    this.wlLoadedOnce = false;
    this.selectedFavFolder = null;
    if (this.shellTab === 3) {
      this.ensureActiveSubLoaded(true);
    }
  }

  private onMineAssetsTick(): void {
    if (!this.isLoggedIn) {
      return;
    }
    this.favLoadedOnce = false;
    if (this.isListenForegroundVisible() && this.listenActiveSub === 'playlist') {
      void this.loadFavFolders();
    }
  }

  private onWatchLaterRevChanged(): void {
    if (!this.isLoggedIn || !BiliHttp.hasLoginCookie()) {
      return;
    }
    if (this.watchLaterItems.length > 0) {
      const pruned = filterGuardedRemovedWatchLater<VideoCardItem>(
        sharedWatchLaterStore,
        BiliHttp.authIdentityTag(),
        this.watchLaterItems,
        this.watchLaterItems.length
      );
      if (pruned.removedCount > 0) {
        this.watchLaterItems = pruned.items;
      }
    }
    this.wlLoadedOnce = false;
    if (this.isListenForegroundVisible() && this.listenActiveSub === 'queue' && this.listenQueueSub === 'watch_later') {
      void this.loadWatchLater();
    }
  }

  private onSubTabChanged(): void {
    setTopBarHidden(false);
    setDockHidden(false);
    this.topTracker.reset(0);
    if (this.shellTab === 3) {
      this.ensureActiveSubLoaded(false);
    }
  }

  private onTabReselect(): void {
    if (!this.tabReselectTick.startsWith('3|')) {
      return;
    }
    try {
      if (this.listenActiveSub === 'music') {
        this.musicScroller.scrollEdge(Edge.Top);
      } else {
        this.mainScroller.scrollEdge(Edge.Top);
      }
    } catch (_e) {
    }
    this.topTracker.reset(0);
    setTopBarHidden(false);
    setDockHidden(false);
    this.ensureActiveSubLoaded(true);
  }

  private onSearchTrigger(): void {
    if (this.listenSearchFocusTick <= 0) {
      return;
    }
    this.listenActiveSub = 'queue';
    this.listenQueueSub = 'search';
    this.topTracker.reset(0);
    setTopBarHidden(false);
    setDockHidden(false);
    try {
      this.mainScroller.scrollEdge(Edge.Top);
    } catch (_e) {
    }
  }

  private syncPlaylistDetailFlag(): void {
    const isOpen: boolean = this.selectedFavFolder !== null || this.selectedLocalPlaylist !== null;
    if (this.listenPlaylistDetailOpen !== isOpen) {
      this.listenPlaylistDetailOpen = isOpen;
    }
  }

  private onResetPlaylistDetailTick(): void {
    if (this.listenResetDetailTick > 0 && (this.selectedFavFolder !== null || this.selectedLocalPlaylist !== null)) {
      Haptics.soft();
      this.selectedFavFolder = null;
      this.selectedLocalPlaylist = null;
    }
  }

  private onPlaylistOrderKeyChanged(): void {
    this.playlistOrder = parseListenPlaylistOrderKey(this.listenPlaylistOrderKey);
  }

  private visiblePlaylistSections(): ListenPlaylistSectionId[] {
    return resolveVisibleListenPlaylistSections(this.playlistOrder, this.offlineCaches.length > 0);
  }

  private toggleLocalPlaylistsTop(): void {
    Haptics.tick();
    const pinned: boolean = isLocalPlaylistPinnedTop(this.playlistOrder);
    const next: ListenPlaylistSectionId[] = applyLocalPlaylistTopPin(this.playlistOrder, !pinned);
    const cfg: AppSettings = PrefsStore.settings();
    cfg.listenPlaylistOrder = next;
    PrefsStore.saveSettings(cfg);
    this.playlistOrder = next;
    Toast.ok(!pinned ? '已将自建歌单置顶，B 站收藏夹排在下方' : '已恢复默认排序（B 站收藏夹在前）');
  }

  private openPlaylistOrderSheet(): void {
    Haptics.tick();
    this.playlistOrder = normalizeListenPlaylistOrder(PrefsStore.settings().listenPlaylistOrder);
    this.playlistOrderSheetOpen = true;
  }

  private reloadLocalPlaylists(): void {
    this.localPlaylists = PrefsStore.loadLocalAudioPlaylists();
    if (this.selectedLocalPlaylist !== null) {
      const targetId: string = this.selectedLocalPlaylist.id;
      let matched: LocalAudioPlaylist | null = null;
      for (let i = 0; i < this.localPlaylists.length; i++) {
        if (this.localPlaylists[i].id === targetId) {
          matched = this.localPlaylists[i];
          break;
        }
      }
      this.selectedLocalPlaylist = matched;
    }
  }

  private ensureActiveSubLoaded(force: boolean): void {
    if (this.listenActiveSub === 'music') {
      if (force || this.musicLoadedRid !== this.activeRid || this.musicItems.length === 0) {
        void this.loadMusicPartition(this.activeRid);
      }
    } else if (this.listenActiveSub === 'playlist') {
      this.reloadLocalPlaylists();
      this.offlineCaches = PrefsStore.loadOfflineCaches();
      if (this.isLoggedIn && (force || !this.favLoadedOnce)) {
        void this.loadFavFolders();
      }
    } else if (this.listenActiveSub === 'queue') {
      this.recentTracks = PrefsStore.loadRecentAudioTracks();
      if (this.isLoggedIn && (force || !this.wlLoadedOnce)) {
        void this.loadWatchLater();
      }
    } else if (this.listenActiveSub === 'radio') {
      if (force || !this.radioLoadedOnce || this.radioItems.length === 0) {
        void this.loadRadioLives();
      }
    } else if (this.listenActiveSub === 'sources') {
      if (force) {
        this.sourcesRefreshTick += 1;
      }
    }
  }

  private async loadMusicPartition(rid: number): Promise<void> {
    this.activeRid = rid;
    const seq: number = ++this.musicLoadSeq;
    this.musicLoading = true;
    this.musicError = '';
    try {
      const res: FeedResult = await BiliFeedApi.fetchRanking(rid);
      if (Motion.isTransitionPriorityActive()) {
        await Motion.awaitTransitionSettle(420);
      }
      if (this.pageDisposed || seq !== this.musicLoadSeq || this.activeRid !== rid) {
        return;
      }
      if (res.items.length > 0) {
        this.musicItems = res.items;
        this.musicSource.sync(res.items, (it: VideoCardItem): string => 'm_' + it.id);
        this.musicLoadedRid = rid;
      } else {
        this.musicItems = [];
        this.musicSource.sync([], (it: VideoCardItem): string => 'm_' + it.id);
        this.musicError = res.error !== '' ? res.error : '暂未获取到音频推荐';
      }
    } catch (_e) {
      if (!this.pageDisposed && seq === this.musicLoadSeq) {
        this.musicError = '加载音乐排行失败，请稍后重试';
      }
    } finally {
      if (!this.pageDisposed && seq === this.musicLoadSeq) {
        this.musicLoading = false;
        this.musicRefreshing = false;
      }
    }
  }

  private async loadFavFolders(): Promise<void> {
    const mid: number = BiliHttp.cookieMid();
    if (!this.isLoggedIn || mid <= 0) {
      return;
    }
    const seq: number = ++this.favFoldersLoadSeq;
    this.favFoldersLoading = true;
    try {
      const list: FavFolderItem[] = await BiliUserApi.fetchFavFoldersWithFirstCovers(mid);
      if (seq !== this.favFoldersLoadSeq || !this.isLoggedIn || BiliHttp.cookieMid() !== mid) {
        return;
      }
      this.favFolders = list;
      this.favLoadedOnce = true;
      if (this.selectedFavFolder !== null) {
        const selId: number = this.selectedFavFolder.id;
        let matched: FavFolderItem | null = null;
        for (let i = 0; i < list.length; i++) {
          if (list[i].id === selId) {
            matched = list[i];
            break;
          }
        }
        this.selectedFavFolder = matched;
        if (matched === null) {
          this.favFolderTracks = [];
        }
      }
    } catch (_e) {
    } finally {
      if (seq === this.favFoldersLoadSeq) {
        this.favFoldersLoading = false;
      }
    }
  }

  private async openFavFolderDetail(folder: FavFolderItem): Promise<void> {
    Haptics.tap();
    this.selectedFavFolder = folder;
    this.favFilterText = '';
    this.favFolderTracks = [];
    this.favFolderLoading = true;
    try {
      const page1: FavFolderPageResult = await BiliUserApi.fetchFavFolderVideosPage(folder.id, 1, '', 'mtime', 40);
      if (this.selectedFavFolder === null || this.selectedFavFolder.id !== folder.id) {
        // 已切换到其他收藏夹，丢弃过期内容
        return;
      }
      this.favFolderTracks = page1.items;
    } catch (_e) {
      Toast.err('加载收藏夹内容失败');
    } finally {
      if (this.selectedFavFolder === null || this.selectedFavFolder.id === folder.id) {
        this.favFolderLoading = false;
      }
    }
  }

  private filteredFavTracks(): VideoCardItem[] {
    const q: string = this.favFilterText.trim().toLowerCase();
    if (q === '') {
      return this.favFolderTracks;
    }
    const out: VideoCardItem[] = [];
    for (let i = 0; i < this.favFolderTracks.length; i++) {
      const it: VideoCardItem = this.favFolderTracks[i];
      if (it.title.toLowerCase().indexOf(q) >= 0 || it.ownerName.toLowerCase().indexOf(q) >= 0) {
        out.push(it);
      }
    }
    return out;
  }

  private async loadWatchLater(): Promise<void> {
    if (!this.isLoggedIn) {
      return;
    }
    this.watchLaterLoading = true;
    try {
      const list: VideoCardItem[] = await BiliUserApi.fetchWatchLater(1, 30);
      this.watchLaterItems = list;
      this.wlLoadedOnce = true;
    } catch (_e) {
    } finally {
      this.watchLaterLoading = false;
    }
  }

  private async executeMusicSearch(overrideKeyword: string = ''): Promise<void> {
    const kw: string = (overrideKeyword !== '' ? overrideKeyword : this.searchDraft).trim();
    if (kw === '') {
      Toast.info('请输入歌名、歌手、UP 主或播客关键词');
      return;
    }
    this.searchDraft = kw;
    this.searchLoading = true;
    this.searchError = '';
    this.hasSearched = true;
    const seq: number = ++this.musicSearchSeq;
    try {
      const tids: number = this.searchScopeMusicOnly ? 3 : 0;
      const res: FeedResult = await BiliFeedApi.searchMusicVideos(kw, 1, 'totalrank', tids);
      if (seq !== this.musicSearchSeq) {
        // 已发起更新的搜索，丢弃旧关键词结果
        return;
      }
      this.searchResults = res.items;
      if (res.items.length === 0 && res.error !== '') {
        this.searchError = res.error;
      }
    } catch (_e) {
      if (seq === this.musicSearchSeq) {
        this.searchError = '搜索失败，请检查网络后重试';
      }
    } finally {
      if (seq === this.musicSearchSeq) {
        this.searchLoading = false;
      }
    }
  }

  private async loadRadioLives(): Promise<void> {
    this.radioLoading = true;
    this.radioError = '';
    try {
      const res: FeedResult = await BiliFeedApi.fetchLiveByArea(5, 1, 24);
      this.radioItems = res.items;
      this.radioLoadedOnce = true;
      if (res.items.length === 0 && res.error !== '') {
        this.radioError = res.error;
      }
    } catch (_e) {
      this.radioError = '加载电台直播失败';
    } finally {
      this.radioLoading = false;
    }
  }

  private playCardList(cards: VideoCardItem[], startIdx: number, sourceTag: string, shuffle: boolean = false): void {
    if (cards.length === 0) {
      Toast.info('当前列表为空');
      return;
    }
    Haptics.tap();
    const tracks: AudioTrackItem[] = [];
    for (let i = 0; i < cards.length; i++) {
      tracks.push(AudioPlayerManager.fromVideoCard(cards[i], sourceTag));
    }
    const mgr: AudioPlayerManager = AudioPlayerManager.shared();
    if (shuffle) {
      mgr.setLoopMode('random');
      const pick: number = Math.floor(Math.random() * tracks.length);
      void mgr.playQueue(tracks, pick, 0, true);
      Toast.ok('已开启随机连播（' + String(tracks.length) + ' 首）');
    } else {
      const safeIdx: number = Math.max(0, Math.min(tracks.length - 1, startIdx));
      void mgr.playQueue(tracks, safeIdx, 0, true);
    }
  }

  private openTrackMenu(track: AudioTrackItem): void {
    Haptics.tick();
    this.menuTrack = track;
    this.localPlaylists = PrefsStore.loadLocalAudioPlaylists();
    this.sheetKind = 'track_menu';
    this.sheetOpen = true;
  }

  private openCreatePlaylistSheet(): void {
    Haptics.tick();
    this.newPlDraft = '';
    this.sheetKind = 'create_pl';
    this.sheetOpen = true;
  }

  private openSleepSheet(): void {
    Haptics.tick();
    this.sheetKind = 'sleep';
    this.sheetOpen = true;
  }

  private isTrackPlayingKey(key: string): boolean {
    return this.audioActive && this.audioTrackKey === key;
  }

  private bottomSafePadding(): number {
    const audioOcc: boolean = isBottomAudioMiniBarOccupying(
      this.audioActive,
      this.audioPlayerSheetOpen,
      this.audioMiniRightMode
    );
    const extra: number = audioOcc ? AUDIO_MINI_BAR_SHELL_EXTRA_VP : 18;
    if (isShellSideRailActive(this.tabletNavMode, this.winWidthVp)) {
      const sideBase: number = resolveSideRailContentBottomReserveVp(this.bottomInset, extra);
      return audioOcc
        ? Math.max(sideBase, resolveShellTabBottomReserveVp(
          this.bottomInset, Tokens.dockReserve, 18, this.dockBottomOffsetVp, true, true, false,
          this.dockFollowSystemHeight
        ))
        : sideBase;
    }
    const dockBase: number = resolveDockContentReserveVp(
      this.bottomInset,
      Tokens.dockReserve,
      extra,
      this.dockBottomOffsetVp
    );
    return audioOcc
      ? Math.max(dockBase, resolveShellTabBottomReserveVp(
        this.bottomInset, Tokens.dockReserve, 18, this.dockBottomOffsetVp, false, true, false,
        this.dockFollowSystemHeight
      ))
      : dockBase;
  }

  private sleepPillText(): string {
    if (this.audioSleepMode === -1) {
      return '播完本曲停';
    }
    if (this.audioSleepMode > 0 && this.audioSleepRemainSec > 0) {
      return Format.duration(this.audioSleepRemainSec);
    }
    return '定时关闭';
  }

  @Builder
  heroQuickCard() {
    Row({ space: 12 }) {
      // 左侧封面/耳机视觉徽标
      Stack({ alignContent: Alignment.Center }) {
        if (this.audioActive && this.audioCover !== '') {
          Image(this.audioCover)
            .width(56)
            .height(56)
            .borderRadius(14)
            .objectFit(ImageFit.Cover)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.headphones'))
              .fontSize(26)
              .maxFontScale(1.15)
              .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
          }
          .width(56)
          .height(56)
          .borderRadius(14)
          .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
        }
      }
      .width(56)
      .height(56)
      .flexShrink(0)

      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Text(this.audioActive ? (this.audioPlaying ? '正在聆听' : '上次续听') : 'BiliMusic 随身听')
            .fontSize(11)
            .maxFontScale(1.15)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontWeight(FontWeight.Bold)
            .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(6)
            .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
            .constraintSize({ minWidth: 0 })
            .flexShrink(1)
          if (this.audioActive) {
            Text(this.audioQualityLabel)
              .fontSize(10.5)
              .maxFontScale(1.15)
              .maxLines(1)
              .fontColor(Tokens.dim)
              .flexShrink(0)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        Text(this.audioActive && this.audioTitle !== ''
          ? this.audioTitle
          : '纯音频省流连播')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(this.audioActive && this.audioArtist !== ''
          ? (this.audioArtist + ' · 点击展开音乐台')
          : '音乐、播客、电台后台随心听')
          .fontSize(11.5)
          .fontColor(Tokens.dim)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(HorizontalAlign.Start)

      // 右侧快捷主操作按钮
      if (this.audioActive) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(this.audioPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
            .fontSize(19)
            .maxFontScale(1.15)
            .fontColor([Tokens.accentInk])
        }
        .width(40)
        .height(40)
        .borderRadius(20)
        .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          Haptics.tap();
          AudioPlayerManager.shared().togglePlayPause();
        })
      } else {
        Text('随机听')
          .fontSize(12.5)
          .maxFontScale(1.18)
          .maxLines(1)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.accentInk)
          .padding({
            left: this.appliedWinWidthVp < 350 ? 11 : 14,
            right: this.appliedWinWidthVp < 350 ? 11 : 14,
            top: 9,
            bottom: 9
          })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            if (this.musicItems.length > 0) {
              this.playCardList(this.musicItems, 0, '音乐榜', true);
            } else {
              void this.loadMusicPartition(3);
            }
          })
      }
    }
    .width('100%')
    .padding(14)
    .borderRadius(Tokens.rLg)
    .backgroundColor(this.accentRev >= 0 ? Tokens.accentTintCard : Tokens.accentTintCard)
    .border({ width: 0.8, color: this.accentRev >= 0 ? Tokens.accentTintBorder : Tokens.accentTintBorder })
    .clip(true)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .onClick(() => {
      if (this.audioActive) {
        Haptics.tap();
        AppStorage.setOrCreate('audioPlayerSheetOpen', true);
      } else if (this.musicItems.length > 0) {
        this.playCardList(this.musicItems, 0, '音乐榜', true);
      }
    })
  }

  @Builder
  videoTrackRow(item: VideoCardItem, idx: number, allCards: VideoCardItem[], sourceTag: string) {
    Row({ space: 11 }) {
      // 封面缩略图
      Stack({ alignContent: Alignment.BottomEnd }) {
        Image(item.cover)
          .width(74)
          .height(54)
          .borderRadius(10)
          .objectFit(ImageFit.Cover)
          .backgroundColor(Tokens.surface2)
        if (this.isTrackPlayingKey(AudioPlayerManager.makeTrackKey(item.bvid, item.cid, item.isLive ? item.roomId : 0))) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.music_fill'))
              .fontSize(17)
              .fontColor(['#FFFFFF'])
          }
          .width(74)
          .height(54)
          .borderRadius(10)
          .backgroundColor('#7A0B0D12')
        }
        if (item.duration > 0) {
          Text(Format.duration(item.duration))
            .fontSize(10)
            .maxFontScale(1.15)
            .maxLines(1)
            .fontColor('#FFFFFF')
            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
            .borderRadius(4)
            .backgroundColor('#A6000000')
            .margin({ right: 4, bottom: 4 })
        }
      }
      .width(74)
      .height(54)
      .borderRadius(10)
      .clip(true)
      .flexShrink(0)

      Column({ space: 4 }) {
        Text(item.title)
          .fontSize(13.5)
          .fontWeight(this.isTrackPlayingKey(AudioPlayerManager.makeTrackKey(item.bvid, item.cid, item.isLive ? item.roomId : 0))
            ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.isTrackPlayingKey(AudioPlayerManager.makeTrackKey(item.bvid, item.cid, item.isLive ? item.roomId : 0))
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : Tokens.fg)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Row({ space: 6 }) {
          Text(item.ownerName !== '' ? item.ownerName : 'UP 主')
            .fontSize(11.5)
            .fontColor(Tokens.dim)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .flexShrink(1)
          if (item.viewCount > 0) {
            Text('· ' + Format.count(item.viewCount) + '播放')
              .fontSize(11)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .flexShrink(0)
          }
        }
        .width('100%')
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(HorizontalAlign.Start)

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.plus'))
          .fontSize(16)
          .maxFontScale(1.15)
          .fontColor([Tokens.dim])
      }
      .width(34)
      .height(34)
      .borderRadius(17)
      .backgroundColor(Tokens.surface2)
      .flexShrink(0)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
      .onClick(() => {
        this.openTrackMenu(AudioPlayerManager.fromVideoCard(item, sourceTag));
      })
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 9, bottom: 9 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(Mat.cardBg(this.hdsOn))
    .border(Mat.cardBorder(this.hdsOn))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .onClick(() => {
      const realIdx: number = allCards.indexOf(item);
      this.playCardList(allCards, realIdx >= 0 ? realIdx : idx, sourceTag, false);
    })
  }

  @Builder
  audioTrackRow(tr: AudioTrackItem, idx: number, allTracks: AudioTrackItem[], removablePlId: string = '') {
    Row({ space: 11 }) {
      Stack({ alignContent: Alignment.Center }) {
        if (tr.cover !== '') {
          Image(tr.cover)
            .width(52)
            .height(52)
            .borderRadius(10)
            .objectFit(ImageFit.Cover)
        } else {
          Row()
            .width(52)
            .height(52)
            .borderRadius(10)
            .backgroundColor(Tokens.surface2)
        }
        if (this.isTrackPlayingKey(tr.key)) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.music_fill'))
              .fontSize(16)
              .fontColor(['#FFFFFF'])
          }
          .width(52)
          .height(52)
          .borderRadius(10)
          .backgroundColor('#7A0B0D12')
        }
      }
      .width(52)
      .height(52)

      Column({ space: 3 }) {
        Text(tr.title)
          .fontSize(13.5)
          .fontWeight(this.isTrackPlayingKey(tr.key) ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.isTrackPlayingKey(tr.key)
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : Tokens.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text((tr.artist !== '' ? tr.artist : '音频') + (tr.durationSec > 0 ? (' · ' + Format.duration(tr.durationSec)) : '') +
          ((tr.sourceTag ?? '') !== '' ? (' · ' + (tr.sourceTag ?? '')) : ''))
          .fontSize(11.5)
          .fontColor(Tokens.dim)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (removablePlId !== '') {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.trash'))
            .fontSize(15)
            .fontColor([Tokens.dim])
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .onClick(() => {
          Haptics.soft();
          this.localPlaylists = PrefsStore.removeTrackFromLocalAudioPlaylist(removablePlId, tr.key);
          this.reloadLocalPlaylists();
          Toast.info('已从歌单移除');
        })
      } else {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(15)
            .fontColor([Tokens.dim])
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(Tokens.surface2)
        .onClick(() => {
          this.openTrackMenu(tr);
        })
      }
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(Mat.cardBg(this.hdsOn))
    .border(Mat.cardBorder(this.hdsOn))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .onClick(() => {
      Haptics.tap();
      void AudioPlayerManager.shared().playQueue(allTracks, idx, 0, true);
    })
  }

  @Builder
  discoverHeaderBlock() {
    Column({ space: 12 }) {
      FloatingRefreshTopSpacer({
        topPadVp: Math.max(0, FloatingBarSpec.contentTopPad(this.topInset, false) - 12),
        refreshing: this.musicRefreshing,
        triggerOffsetVp: PULL_REFRESH_TRIGGER_OFFSET_VP,
        indicatorId: 'listen_pull_refresh_indicator',
        controller: this.pullRefreshCtrl
      })
      this.heroQuickCard()

      // 分区筛选芯片 + 全部连播 / 定时关闭按钮
      Row({ space: 8 }) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(LISTEN_PARTITIONS, (p: ListenPartitionOpt) => {
              Text(p.label)
                .fontSize(12.5)
                .maxFontScale(1.18)
                .maxLines(1)
                .fontWeight(this.activeRid === p.rid ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.activeRid === p.rid ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.activeRid === p.rid
                  ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                  : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  if (this.activeRid !== p.rid) {
                    Haptics.tick();
                    void this.loadMusicPartition(p.rid);
                  }
                })
            }, (p: ListenPartitionOpt) => 'lp_' + String(p.rid))
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.clock'))
            .fontSize(12)
            .maxFontScale(1.15)
            .fontColor([this.audioSleepMode !== 0 ? Tokens.accent : Tokens.dim])
          Text(this.sleepPillText())
            .fontSize(11.5)
            .maxFontScale(1.18)
            .maxLines(1)
            .fontColor(this.audioSleepMode !== 0 ? Tokens.accent : Tokens.dim)
        }
        .padding({ left: 9, right: 9, top: 6, bottom: 6 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.audioSleepMode !== 0 ? Tokens.accentSoft : Tokens.surface2)
        .flexShrink(0)
        .onClick(() => {
          this.openSleepSheet();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.musicItems.length > 0) {
        Row({ space: 8 }) {
          Text('共 ' + String(this.musicItems.length) + ' 首热门音频')
            .fontSize(12)
            .fontColor(Tokens.dim)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .layoutWeight(1)
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.play_fill'))
              .fontSize(12)
              .maxFontScale(1.15)
              .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
            Text('全部连播')
              .fontSize(12)
              .maxFontScale(1.18)
              .maxLines(1)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          }
          .padding({ left: 10, right: 11, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
          .flexShrink(0)
          .onClick(() => {
            this.playCardList(this.musicItems, 0, '音乐榜', false);
          })
        }
        .width('100%')
      }

      if (this.musicLoading && this.musicItems.length === 0) {
        Column({ space: 10 }) {
          LoadingProgress()
            .width(30)
            .height(30)
            .color(Tokens.accent)
          Text('正在加载热门音乐与音频...')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim)
        }
        .width('100%')
        .padding({ top: 56, bottom: 56 })
        .alignItems(HorizontalAlign.Center)
      } else if (this.musicError !== '' && this.musicItems.length === 0) {
        EmptyStateView({
          symbol: $r('sys.symbol.headphones'),
          title: '加载音频榜单失败',
          desc: this.musicError,
          actionLabel: '重试',
          onAction: () => {
            void this.loadMusicPartition(this.activeRid);
          }
        })
      }
    }
    .width('100%')
    .padding({ bottom: this.musicItems.length > 0 ? 12 : 0 })
  }

  @Builder
  discoverFooterBlock() {
    Blank().height(this.bottomSafePadding())
  }

  @Builder
  playlistFavFoldersSection() {
    Column({ space: 10 }) {
      Row() {
        Text('B 站收藏夹歌单')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
          .layoutWeight(1)
        if (this.isLoggedIn) {
          Text('刷新')
            .fontSize(12)
            .fontColor(this.pal.dim)
            .onClick(() => {
              void this.loadFavFolders();
            })
        }
      }
      .width('100%')

      if (!this.isLoggedIn) {
        Row({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.star_fill'))
              .fontSize(22)
              .fontColor([this.pal.accent])
          }
          .width(44)
          .height(44)
          .borderRadius(12)
          .backgroundColor(this.pal.accentSoft)

          Column({ space: 3 }) {
            Text('登录同步 B 站收藏夹变歌单')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
            Text('将收藏的翻唱、MV、歌单合集一键连播')
              .fontSize(12)
              .fontColor(this.pal.dim)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Text('去登录')
            .fontSize(12.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.accentInk)
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accent)
            .onClick(() => {
              Haptics.tap();
              this.stack.pushPathByName('login', null);
            })
        }
        .width('100%')
        .padding(14)
        .borderRadius(Tokens.rCard)
        .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
        .border(Mat.cardBorder(this.hdsOn, this.pal))
      } else if (this.favFoldersLoading && this.favFolders.length === 0) {
        Row() {
          LoadingProgress().width(24).height(24).color(this.pal.accent)
          Text('正在同步 B 站收藏夹...').fontSize(12.5).fontColor(this.pal.dim).margin({ left: 8 })
        }
        .width('100%')
        .padding({ top: 18, bottom: 18 })
        .justifyContent(FlexAlign.Center)
      } else if (this.favFolders.length === 0) {
        Text('暂无可读取的收藏夹')
          .fontSize(12.5)
          .fontColor(this.pal.dim2)
          .padding({ top: 8, bottom: 8 })
      } else {
        Grid() {
          ForEach(this.favFolders, (folder: FavFolderItem) => {
            GridItem() {
              Column({ space: 6 }) {
                Stack({ alignContent: Alignment.BottomEnd }) {
                  if (folder.cover !== '') {
                    Image(folder.cover)
                      .width('100%')
                      .aspectRatio(1.45)
                      .borderRadius(12)
                      .objectFit(ImageFit.Cover)
                  } else {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.folder_fill'))
                        .fontSize(28)
                        .fontColor([this.pal.accent])
                    }
                    .width('100%')
                    .aspectRatio(1.45)
                    .borderRadius(12)
                    .backgroundColor(this.pal.accentSoft)
                  }
                  Text(String(folder.mediaCount) + ' 首')
                    .fontSize(10.5)
                    .maxFontScale(1.15)
                    .maxLines(1)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#A6000000')
                    .margin({ right: 6, bottom: 6 })
                }
                .width('100%')
                .borderRadius(12)
                .clip(true)

                Text(folder.title)
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
              .width('100%')
              .padding(8)
              .borderRadius(Tokens.rCard)
              .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
              .border(Mat.cardBorder(this.hdsOn, this.pal))
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                void this.openFavFolderDetail(folder);
              })
            }
          }, (folder: FavFolderItem) => 'ff_' + String(folder.id))
        }
        .columnsTemplate(columnsTemplateOf(resolveFolderColumns(this.appliedWinWidthVp)))
        .columnsGap(10)
        .rowsGap(10)
        .width('100%')
      }
    }
    .id('listen_playlist_section_fav')
    .width('100%')
  }

  @Builder
  playlistLocalSection() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('本地自建歌单（' + String(this.localPlaylists.length) + '）')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 0 })
          .layoutWeight(1)
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(13)
            .maxFontScale(1.15)
            .fontColor([this.pal.accent])
          Text('新建歌单')
            .fontSize(12)
            .maxFontScale(1.18)
            .maxLines(1)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
        }
        .id('listen_playlist_create_btn')
        .padding({ left: 10, right: 11, top: 5, bottom: 5 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.accentSoft)
        .flexShrink(0)
        .onClick(() => {
          this.openCreatePlaylistSheet();
        })
      }
      .width('100%')

      if (this.localPlaylists.length === 0) {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.folder'))
            .fontSize(20)
            .fontColor([this.pal.dim2])
          Text('创建专属本地歌单，把 B 站翻唱、学习播客、白噪音自由分类')
            .fontSize(12.5)
            .fontColor(this.pal.dim)
            .layoutWeight(1)
        }
        .width('100%')
        .padding(14)
        .borderRadius(Tokens.rCard)
        .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
        .border(Mat.cardBorder(this.hdsOn, this.pal))
        .onClick(() => {
          this.openCreatePlaylistSheet();
        })
      } else {
        Column({ space: 8 }) {
          ForEach(this.localPlaylists, (pl: LocalAudioPlaylist) => {
            Row({ space: 12 }) {
              if (pl.cover !== '') {
                Image(pl.cover)
                  .width(50)
                  .height(50)
                  .borderRadius(10)
                  .objectFit(ImageFit.Cover)
              } else {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.headphones'))
                    .fontSize(20)
                    .fontColor([this.pal.accent])
                }
                .width(50)
                .height(50)
                .borderRadius(10)
                .backgroundColor(this.pal.accentSoft)
              }

              Column({ space: 3 }) {
                Text(pl.name)
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.pal.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(String(pl.tracks.length) + ' 首曲目')
                  .fontSize(12)
                  .fontColor(this.pal.dim)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (pl.tracks.length > 0) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.play_fill'))
                    .fontSize(15)
                    .fontColor([this.pal.accent])
                }
                .width(34)
                .height(34)
                .borderRadius(17)
                .backgroundColor(this.pal.accentSoft)
                .onClick(() => {
                  Haptics.tap();
                  void AudioPlayerManager.shared().playQueue(pl.tracks, 0, 0, true);
                })
              }

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.trash'))
                  .fontSize(14)
                  .fontColor([this.pal.dim2])
              }
              .width(30)
              .height(30)
              .borderRadius(15)
              .onClick(() => {
                Haptics.soft();
                this.localPlaylists = PrefsStore.deleteLocalAudioPlaylist(pl.id);
                Toast.info('已删除歌单「' + pl.name + '」');
              })
            }
            .width('100%')
            .padding({ left: 10, right: 10, top: 9, bottom: 9 })
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
            .border(Mat.cardBorder(this.hdsOn, this.pal))
            .onClick(() => {
              Haptics.tap();
              this.selectedLocalPlaylist = pl;
            })
          }, (pl: LocalAudioPlaylist) => 'lpl_' + pl.id + '_' + String(pl.tracks.length))
        }
        .width('100%')
      }
    }
    .id('listen_playlist_section_local')
    .width('100%')
  }

  @Builder
  playlistOfflineSection() {
    if (this.offlineCaches.length > 0) {
      Column({ space: 10 }) {
        Row() {
          Text('本地离线音频（' + String(this.offlineCaches.length) + '）')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .layoutWeight(1)
          Text('全部离线听')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
            .onClick(() => {
              const list: AudioTrackItem[] = [];
              for (let i = 0; i < this.offlineCaches.length; i++) {
                list.push(AudioPlayerManager.fromOfflineCache(this.offlineCaches[i]));
              }
              void AudioPlayerManager.shared().playQueue(list, 0, 0, true);
            })
        }
        .width('100%')

        Column({ space: 8 }) {
          ForEach(this.offlineCaches, (c: OfflineCacheItem, idx: number) => {
            this.audioTrackRow(
              AudioPlayerManager.fromOfflineCache(c),
              idx,
              this.offlineCaches.map((x: OfflineCacheItem) => AudioPlayerManager.fromOfflineCache(x))
            )
          }, (c: OfflineCacheItem) => 'oc_' + c.bvid + '_' + String(c.cid))
        }
        .width('100%')
      }
      .id('listen_playlist_section_offline')
      .width('100%')
    }
  }

  @Builder
  playlistOrderSheetBuilder() {
    ListenPlaylistOrderSheetContent({
      bottomInset: this.bottomInset,
      idPrefix: 'listen_playlist_order',
      showCounts: true,
      isLoggedIn: this.isLoggedIn,
      favFolderCount: this.favFolders.length,
      localPlaylistCount: this.localPlaylists.length,
      offlineCacheCount: this.offlineCaches.length,
      onClose: () => {
        this.playlistOrderSheetOpen = false;
      }
    })
  }

  @Builder
  playlistPane() {
    Column({ space: 14 }) {
      // 1. 收藏夹钻取详情态
      if (this.selectedFavFolder !== null) {
        Row({ space: 8 }) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(14)
              .fontColor([Tokens.accent])
            Text('返回歌单')
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
          }
          .padding({ left: 10, right: 12, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .onClick(() => {
            Haptics.soft();
            this.selectedFavFolder = null;
          })

          Text(this.selectedFavFolder.title)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (this.favFolderTracks.length > 0) {
            Text('全部连播')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accentInk)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .onClick(() => {
                this.playCardList(this.filteredFavTracks(), 0, this.selectedFavFolder?.title ?? '收藏夹', false);
              })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        TextInput({ text: this.favFilterText, placeholder: '在当前收藏夹内筛歌 / 筛 UP 主...' })
          .width('100%')
          .height(38)
          .fontSize(13)
          .placeholderFont({ size: 13 })
          .maxFontScale(1.18)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .backgroundColor(Tokens.surface2)
          .borderRadius(Tokens.rPill)
          .padding({ left: 14, right: 14, top: 0, bottom: 0 })
          .onChange((v: string) => { this.favFilterText = v; })

        if (this.favFolderLoading) {
          Column() {
            LoadingProgress().width(28).height(28).color(Tokens.accent)
          }
          .width('100%')
          .padding({ top: 48, bottom: 48 })
          .alignItems(HorizontalAlign.Center)
        } else if (this.filteredFavTracks().length === 0) {
          EmptyStateView({
            symbol: $r('sys.symbol.folder'),
            title: '当前收藏夹暂无匹配曲目',
            desc: '换个筛选词或返回查看其他收藏夹'
          })
        } else {
          Grid() {
            ForEach(this.filteredFavTracks(), (item: VideoCardItem, idx: number) => {
              GridItem() {
                this.videoTrackRow(item, idx, this.filteredFavTracks(), this.selectedFavFolder?.title ?? '收藏夹')
              }
            }, (item: VideoCardItem) => 'fv_' + item.id)
          }
          .columnsTemplate(columnsTemplateOf(resolveListColumns(this.appliedWinWidthVp, 640)))
          .columnsGap(10)
          .rowsGap(8)
          .width('100%')
        }
      } else if (this.selectedLocalPlaylist !== null) {
        // 2. 本地自建歌单详情态
        Row({ space: 8 }) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(14)
              .fontColor([Tokens.accent])
            Text('返回歌单')
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
          }
          .padding({ left: 10, right: 12, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .onClick(() => {
            Haptics.soft();
            this.selectedLocalPlaylist = null;
          })

          Text(this.selectedLocalPlaylist.name)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (this.selectedLocalPlaylist.tracks.length > 0) {
            Text('全部连播')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accentInk)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .onClick(() => {
                if (this.selectedLocalPlaylist !== null) {
                  void AudioPlayerManager.shared().playQueue(this.selectedLocalPlaylist.tracks, 0, 0, true);
                }
              })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.selectedLocalPlaylist.tracks.length === 0) {
          EmptyStateView({
            symbol: $r('sys.symbol.headphones'),
            title: '歌单还是空的',
            desc: '在「发现」或「搜歌」点曲目右侧 + 号即可加入该歌单'
          })
        } else {
          Column({ space: 8 }) {
            ForEach(this.selectedLocalPlaylist.tracks, (tr: AudioTrackItem, idx: number) => {
              this.audioTrackRow(tr, idx, this.selectedLocalPlaylist?.tracks ?? [], this.selectedLocalPlaylist?.id ?? '')
            }, (tr: AudioTrackItem, idx: number) => 'lpt_' + String(idx) + '_' + tr.key)
          }
          .width('100%')
        }
      } else {
        // 3. 歌单总览：支持自建歌单置顶与自定义板块顺序（默认保持 B 站收藏夹在前，且收藏夹内部保持 B 站原顺序）
        Row({ space: 8 }) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.pin'))
              .fontSize(12.5)
              .maxFontScale(1.15)
              .fontColor([isLocalPlaylistPinnedTop(this.playlistOrder) ? this.pal.accent : this.pal.dim])
            Text(isLocalPlaylistPinnedTop(this.playlistOrder) ? '自建已置顶' : '自建置顶')
              .fontSize(12)
              .maxFontScale(1.18)
              .maxLines(1)
              .fontWeight(isLocalPlaylistPinnedTop(this.playlistOrder) ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(isLocalPlaylistPinnedTop(this.playlistOrder) ? this.pal.accent : this.pal.fg)
          }
          .id('listen_playlist_pin_local_btn')
          .accessibilityText(isLocalPlaylistPinnedTop(this.playlistOrder)
            ? '取消自建歌单置顶，恢复收藏夹在前'
            : '将本地自建歌单置顶显示')
          .padding({ left: 10, right: 11, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(isLocalPlaylistPinnedTop(this.playlistOrder) ? this.pal.accentSoft : this.pal.surface2)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.toggleLocalPlaylistsTop();
          })

          Blank()

          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
              .fontSize(12.5)
              .maxFontScale(1.15)
              .fontColor([this.pal.dim])
            Text(this.appliedWinWidthVp < 340 ? '排序' : '板块排序')
              .fontSize(12)
              .maxFontScale(1.18)
              .maxLines(1)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim)
          }
          .id('listen_playlist_order_btn')
          .accessibilityText('自定义歌单页板块排序')
          .padding({ left: 10, right: 11, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.surface2)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.openPlaylistOrderSheet();
          })
        }
        .id('listen_playlist_order_bar')
        .width('100%')
        .alignItems(VerticalAlign.Center)

        ForEach(this.visiblePlaylistSections(), (secId: ListenPlaylistSectionId) => {
          if (secId === LISTEN_PLAYLIST_SECTION_FAV) {
            this.playlistFavFoldersSection()
          } else if (secId === LISTEN_PLAYLIST_SECTION_LOCAL) {
            this.playlistLocalSection()
          } else if (secId === LISTEN_PLAYLIST_SECTION_OFFLINE) {
            this.playlistOfflineSection()
          }
        }, (secId: ListenPlaylistSectionId) => 'lps_' + secId)
      }
    }
    .width('100%')
  }

  @Builder
  queueAndSearchPane() {
    Column({ space: 12 }) {
      // 听单子视图切换胶囊：搜歌/播客 | 最近听过 | 稍后再看
      Scroll() {
        Row({ space: 8 }) {
          ForEach(['search', 'recent', 'watch_later'], (tabId: string) => {
            Text(tabId === 'search' ? '搜歌 / 播客' : (tabId === 'recent' ? '最近听过' : '稍后再看'))
              .fontSize(12.5)
              .maxFontScale(1.18)
              .maxLines(1)
              .fontWeight(this.listenQueueSub === tabId ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.listenQueueSub === tabId ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 13, right: 13, top: 7, bottom: 7 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.listenQueueSub === tabId
                ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                this.listenQueueSub = tabId;
                if (tabId === 'recent') {
                  this.recentTracks = PrefsStore.loadRecentAudioTracks();
                } else if (tabId === 'watch_later' && this.isLoggedIn && !this.wlLoadedOnce) {
                  void this.loadWatchLater();
                }
              })
          }, (tabId: string) => 'qs_' + tabId)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')

      if (this.listenQueueSub === 'search') {
        Row({ space: 8 }) {
          TextInput({ text: this.searchDraft, placeholder: '搜索歌曲、翻唱、白噪音或播客...' })
            .layoutWeight(1)
            .height(42)
            .fontSize(13.5)
            .placeholderFont({ size: 13.5 })
            .maxFontScale(1.18)
            .fontColor(Tokens.fg)
            .placeholderColor(Tokens.dim2)
            .backgroundColor(Tokens.surface2)
            .borderRadius(Tokens.rPill)
            .padding({ left: 14, right: 14, top: 0, bottom: 0 })
            .enterKeyType(EnterKeyType.Search)
            .onChange((v: string) => { this.searchDraft = v; })
            .onSubmit(() => {
              void this.executeMusicSearch();
            })
          Text('搜索')
            .fontSize(13)
            .maxFontScale(1.18)
            .maxLines(1)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.accentInk)
            .padding({ left: 16, right: 16, top: 11, bottom: 11 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            .flexShrink(0)
            .onClick(() => {
              Haptics.tap();
              void this.executeMusicSearch();
            })
        }
        .width('100%')

        // 范围切换（音乐区 / 全站）+ 热搜标签
        Row({ space: 8 }) {
          Text(this.searchScopeMusicOnly ? '范围：音乐区优先' : '范围：全站音视频')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .onClick(() => {
              Haptics.tick();
              this.searchScopeMusicOnly = !this.searchScopeMusicOnly;
              if (this.hasSearched && this.searchDraft.trim() !== '') {
                void this.executeMusicSearch();
              }
            })
          if (this.searchResults.length > 0) {
            Blank()
            Text('全部连播')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .onClick(() => {
                this.playCardList(this.searchResults, 0, '搜歌', false);
              })
          }
        }
        .width('100%')

        if (!this.hasSearched) {
          Column({ space: 8 }) {
            Text('热门音乐与伴听标签')
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.dim)
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(MUSIC_HOT_TAGS, (tag: string) => {
                Text(tag)
                  .fontSize(12.5)
                  .fontColor(Tokens.fg)
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .margin({ right: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .onClick(() => {
                    Haptics.tap();
                    void this.executeMusicSearch(tag);
                  })
              }, (tag: string) => 'ht_' + tag)
            }
            .width('100%')
          }
          .width('100%')
          .padding({ top: 4 })
        } else if (this.searchLoading) {
          Column({ space: 8 }) {
            LoadingProgress().width(28).height(28).color(Tokens.accent)
            Text('正在搜索音频资源...').fontSize(12.5).fontColor(Tokens.dim)
          }
          .width('100%')
          .padding({ top: 44, bottom: 44 })
          .alignItems(HorizontalAlign.Center)
        } else if (this.searchResults.length === 0) {
          EmptyStateView({
            symbol: $r('sys.symbol.magnifyingglass'),
            title: '未找到相关音频',
            desc: this.searchError !== '' ? this.searchError : '可切换为「全站音视频」范围再试'
          })
        } else {
          Grid() {
            ForEach(this.searchResults, (item: VideoCardItem, idx: number) => {
              GridItem() {
                this.videoTrackRow(item, idx, this.searchResults, '搜歌')
              }
            }, (item: VideoCardItem) => 'sr_' + item.id)
          }
          .columnsTemplate(columnsTemplateOf(resolveListColumns(this.appliedWinWidthVp, 640)))
          .columnsGap(10)
          .rowsGap(8)
          .width('100%')
        }
      } else if (this.listenQueueSub === 'recent') {
        if (this.recentTracks.length === 0) {
          EmptyStateView({
            symbol: $r('sys.symbol.clock'),
            title: '还没有最近收听记录',
            desc: '在「发现」或「歌单」播放任意音频后会自动归档到这里'
          })
        } else {
          Row() {
            Text('最近收听（' + String(this.recentTracks.length) + '）')
              .fontSize(12.5)
              .fontColor(Tokens.dim)
              .layoutWeight(1)
            Text('全部连播')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .margin({ right: 14 })
              .onClick(() => {
                void AudioPlayerManager.shared().playQueue(this.recentTracks, 0, 0, true);
              })
            Text('清空')
              .fontSize(12)
              .fontColor(Tokens.dim2)
              .onClick(() => {
                Haptics.soft();
                PrefsStore.clearRecentAudioTracks();
                this.recentTracks = [];
                Toast.info('已清空最近收听');
              })
          }
          .width('100%')

          Column({ space: 8 }) {
            ForEach(this.recentTracks, (tr: AudioTrackItem, idx: number) => {
              this.audioTrackRow(tr, idx, this.recentTracks)
            }, (tr: AudioTrackItem, idx: number) => 'rec_' + String(idx) + '_' + tr.key)
          }
          .width('100%')
        }
      } else {
        // 稍后再看听单
        if (!this.isLoggedIn) {
          EmptyStateView({
            symbol: $r('sys.symbol.clock_fill'),
            title: '登录后同步「稍后再看」听单',
            desc: '把长视频、播客与音乐合集加入稍后再看，一键纯音频连播',
            actionLabel: '去登录',
            onAction: () => {
              this.stack.pushPathByName('login', null);
            }
          })
        } else if (this.watchLaterLoading && this.watchLaterItems.length === 0) {
          Column() {
            LoadingProgress().width(28).height(28).color(Tokens.accent)
          }
          .width('100%')
          .padding({ top: 48, bottom: 48 })
          .alignItems(HorizontalAlign.Center)
        } else if (this.watchLaterItems.length === 0) {
          EmptyStateView({
            symbol: $r('sys.symbol.clock'),
            title: '稍后再看列表为空',
            desc: '在视频页点击「稍后再看」即可自动同步到这里作为播客听单'
          })
        } else {
          Row() {
            Text('稍后再看（' + String(this.watchLaterItems.length) + '）')
              .fontSize(12.5)
              .fontColor(Tokens.dim)
              .layoutWeight(1)
            Text('全部纯音频连播')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .onClick(() => {
                this.playCardList(this.watchLaterItems, 0, '稍后再看', false);
              })
          }
          .width('100%')

          Grid() {
            ForEach(this.watchLaterItems, (item: VideoCardItem, idx: number) => {
              GridItem() {
                this.videoTrackRow(item, idx, this.watchLaterItems, '稍后再看')
              }
            }, (item: VideoCardItem) => 'wla_' + item.id)
          }
          .columnsTemplate(columnsTemplateOf(resolveListColumns(this.appliedWinWidthVp, 640)))
          .columnsGap(10)
          .rowsGap(8)
          .width('100%')
        }
      }
    }
    .width('100%')
  }

  @Builder
  radioPane() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.radio'))
          .fontSize(16)
          .fontColor([Tokens.accent])
        Text('B 站电台直播 · 纯音频后台伴听')
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
          .layoutWeight(1)
        Text('换一批')
          .fontSize(12)
          .fontColor(Tokens.accent)
          .onClick(() => {
            Haptics.tick();
            void this.loadRadioLives();
          })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .borderRadius(Tokens.rCard)
      .backgroundColor(Mat.cardBg(this.hdsOn))
      .border(Mat.cardBorder(this.hdsOn))

      if (this.radioLoading && this.radioItems.length === 0) {
        Column({ space: 8 }) {
          LoadingProgress().width(28).height(28).color(Tokens.accent)
          Text('正在加载电台直播间...').fontSize(12.5).fontColor(Tokens.dim)
        }
        .width('100%')
        .padding({ top: 52, bottom: 52 })
        .alignItems(HorizontalAlign.Center)
      } else if (this.radioItems.length === 0) {
        EmptyStateView({
          symbol: $r('sys.symbol.headphones'),
          title: '暂无在线电台直播',
          desc: this.radioError !== '' ? this.radioError : '点击刷新重新获取电台频道',
          actionLabel: '刷新',
          onAction: () => {
            void this.loadRadioLives();
          }
        })
      } else {
        Grid() {
          ForEach(this.radioItems, (item: VideoCardItem, idx: number) => {
            GridItem() {
              Row({ space: 11 }) {
                Stack({ alignContent: Alignment.TopStart }) {
                  Image(item.cover)
                    .width(74)
                    .height(54)
                    .borderRadius(10)
                    .objectFit(ImageFit.Cover)
                  Text('LIVE')
                    .fontSize(9.5)
                    .maxFontScale(1.15)
                    .maxLines(1)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                    .borderRadius(4)
                    .backgroundColor('#E53945')
                    .margin({ left: 4, top: 4 })
                }
                .width(74)
                .height(54)
                .borderRadius(10)
                .clip(true)
                .flexShrink(0)

                Column({ space: 4 }) {
                  Text(item.title)
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.isTrackPlayingKey(AudioPlayerManager.makeTrackKey('', 0, item.roomId))
                      ? Tokens.accent : Tokens.fg)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text(item.ownerName + (item.viewCount > 0 ? (' · ' + Format.count(item.viewCount) + ' 人气') : ''))
                    .fontSize(11.5)
                    .fontColor(Tokens.dim)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.headphones'))
                    .fontSize(16)
                    .fontColor([Tokens.accent])
                }
                .width(34)
                .height(34)
                .borderRadius(17)
                .backgroundColor(Tokens.accentSoft)
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 9, bottom: 9 })
              .borderRadius(Tokens.rCard)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
              .onClick(() => {
                this.playCardList(this.radioItems, idx, '电台', false);
              })
            }
          }, (item: VideoCardItem) => 'rd_' + item.id)
        }
        .columnsTemplate(columnsTemplateOf(resolveListColumns(this.appliedWinWidthVp, 640)))
        .columnsGap(10)
        .rowsGap(8)
        .width('100%')
      }
    }
    .width('100%')
  }

  @Builder
  sheetBuilder() {
    Column({ space: 12 }) {
      if (this.sheetKind === 'create_pl') {
        Text('新建本地歌单')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')
        TextInput({ text: this.newPlDraft, placeholder: '输入歌单名（如：学习伴听 / 翻唱精选）' })
          .width('100%')
          .height(42)
          .fontSize(Tokens.fsBody)
          .placeholderFont({ size: Tokens.fsBody })
          .maxFontScale(1.18)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .backgroundColor(Tokens.surface2)
          .borderRadius(Tokens.rMd)
          .padding({ left: 12, right: 12, top: 0, bottom: 0 })
          .onChange((v: string) => { this.newPlDraft = v; })
        Text('创建歌单')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.accentInk)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .onClick(() => {
            const name: string = this.newPlDraft.trim();
            if (name === '') {
              Toast.info('请先输入歌单名称');
              return;
            }
            this.localPlaylists = PrefsStore.createLocalAudioPlaylist(name);
            this.sheetOpen = false;
            Haptics.success();
            Toast.ok('已新建歌单「' + name + '」');
          })
      } else if (this.sheetKind === 'sleep') {
        SleepTimerSheetView({
          isLive: false,
          isAudioContext: true,
          bottomInset: this.bottomInset,
          showHeader: true,
          embedded: true,
          idPrefix: 'listen_sleep_sheet',
          onDismiss: () => {
            this.sheetOpen = false;
          }
        })
      } else if (this.sheetKind === 'track_menu' && this.menuTrack !== null) {
        Text(this.menuTrack.title)
          .fontSize(Tokens.fsSub)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Row({ space: 8 }) {
          Text('下一首播放')
            .fontSize(13)
            .maxFontScale(1.18)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .padding({ left: 6, right: 6, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.accentSoft)
            .onClick(() => {
              if (this.menuTrack !== null) {
                AudioPlayerManager.shared().enqueueNext(this.menuTrack);
              }
              this.sheetOpen = false;
            })
          Text('加入队列末尾')
            .fontSize(13)
            .maxFontScale(1.18)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .padding({ left: 6, right: 6, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.surface2)
            .onClick(() => {
              if (this.menuTrack !== null) {
                AudioPlayerManager.shared().appendToQueue(this.menuTrack);
              }
              this.sheetOpen = false;
            })
          if (!this.menuTrack.isLive && this.menuTrack.bvid !== '') {
            Text('看原视频')
              .fontSize(13)
              .maxFontScale(1.18)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .padding({ left: 6, right: 6, top: 10, bottom: 10 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .onClick(() => {
                const tr: AudioTrackItem | null = this.menuTrack;
                this.sheetOpen = false;
                if (tr !== null) {
                  const p: PlayerRouteParam = {
                    bvid: tr.bvid,
                    aid: tr.aid,
                    cid: tr.cid,
                    title: tr.title,
                    cover: tr.cover,
                    ownerName: tr.artist,
                    ownerMid: tr.artistMid,
                    ownerFace: tr.artistFace,
                    duration: tr.durationSec,
                    forcePlayerPage: true
                  };
                  pushFreshPlayerRoute(this.stack, p);
                }
              })
          }
        }
        .width('100%')

        if (this.menuTrack.artistMid > 0) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.headphones'))
              .fontSize(15)
              .fontColor([this.listenUpSourcesRev >= 0 && PrefsStore.isListenUpSource(this.menuTrack.artistMid)
                ? Tokens.accent : Tokens.fg])
              .flexShrink(0)
            Text(
              this.listenUpSourcesRev >= 0 && PrefsStore.isListenUpSource(this.menuTrack.artistMid)
                ? ('已加入听视频来源：' + (this.menuTrack.artist !== '' ? this.menuTrack.artist : '该 UP 主') + '（点击移出）')
                : ('将 UP 主「' + (this.menuTrack.artist !== '' ? this.menuTrack.artist : '该 UP 主') + '」加入听视频来源')
            )
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.listenUpSourcesRev >= 0 && PrefsStore.isListenUpSource(this.menuTrack.artistMid)
                ? Tokens.accent : Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .id('listen_track_menu_up_source_btn')
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.listenUpSourcesRev >= 0 && PrefsStore.isListenUpSource(this.menuTrack.artistMid)
            ? Tokens.accentSoft : Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            const tr: AudioTrackItem | null = this.menuTrack;
            if (tr !== null && tr.artistMid > 0) {
              const upName: string = tr.artist !== '' ? tr.artist : ('UP ' + String(tr.artistMid));
              const added: boolean = PrefsStore.toggleListenUpSource({
                mid: tr.artistMid,
                name: upName,
                face: tr.artistFace,
                sign: '',
                fans: 0,
                addedAt: Date.now(),
                lastPlayedAt: 0,
                totalVideos: 0,
                sortOrder: LISTEN_UP_SOURCE_SORT_PUBDATE
              });
              if (added) {
                Haptics.success();
                Toast.ok('已加入听视频来源「' + upName + '」');
              } else {
                Haptics.soft();
                Toast.info('已移出听视频来源「' + upName + '」');
              }
            }
            this.sheetOpen = false;
          })
        }

        Text('加入本地自建歌单')
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.dim)
          .width('100%')
          .margin({ top: 4 })

        if (this.localPlaylists.length === 0) {
          Text('+ 新建第一个本地歌单并加入')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .textAlign(TextAlign.Center)
            .width('100%')
            .padding({ top: 11, bottom: 11 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.accentSoft)
            .onClick(() => {
              const list: LocalAudioPlaylist[] = PrefsStore.createLocalAudioPlaylist('我喜欢的音频');
              if (list.length > 0 && this.menuTrack !== null) {
                this.localPlaylists = PrefsStore.addTrackToLocalAudioPlaylist(list[0].id, this.menuTrack);
                Toast.ok('已新建「我喜欢的音频」并加入');
              }
              this.sheetOpen = false;
            })
        } else {
          Column({ space: 6 }) {
            ForEach(this.localPlaylists, (pl: LocalAudioPlaylist) => {
              Row({ space: 10 }) {
                SymbolGlyph($r('sys.symbol.folder_fill'))
                  .fontSize(16)
                  .fontColor([Tokens.accent])
                Text(pl.name)
                  .fontSize(Tokens.fsBody)
                  .fontColor(Tokens.fg)
                  .layoutWeight(1)
                Text(String(pl.tracks.length) + ' 首')
                  .fontSize(12)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .onClick(() => {
                if (this.menuTrack !== null) {
                  this.localPlaylists = PrefsStore.addTrackToLocalAudioPlaylist(pl.id, this.menuTrack);
                  Toast.ok('已加入歌单「' + pl.name + '」');
                }
                this.sheetOpen = false;
              })
            }, (pl: LocalAudioPlaylist) => 'tm_pl_' + pl.id)
          }
          .width('100%')
        }
      }
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 18, bottom: Math.max(20, this.bottomInset + 14) })
  }

  build() {
    Stack() {
      Refresh({ refreshing: $$this.musicRefreshing, refreshingContent: this.hiddenRefreshContent }) {
        if (this.listenActiveSub === 'music') {
          List({ space: 8, scroller: this.musicScroller }) {
            ListItemGroup({
              space: 8,
              header: () => { this.discoverHeaderBlock(); },
              footer: () => { this.discoverFooterBlock(); }
            }) {
              LazyForEach(this.musicSource, (item: VideoCardItem, idx: number) => {
                ListItem() {
                  this.videoTrackRow(item, idx, this.musicItems, '音乐榜')
                }
              }, (item: VideoCardItem) => 'm_' + item.id)
            }
          }
          .id('listen_music_list')
          .width('100%')
          .height('100%')
          .padding({
            left: resolvePagePad(this.appliedWinWidthVp),
            right: resolvePagePad(this.appliedWinWidthVp)
          })
          .cachedCount(4)
          .lanes(resolveListColumns(this.appliedWinWidthVp, 640), 10)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
            const h: number = Number(n.height ?? 0);
            if (Number.isFinite(h) && h > 160) {
              this.scrollViewportH = h;
            }
          })
          .onDidScroll((_scrollOffset: number, scrollState: ScrollState) => {
            try {
              const off = this.musicScroller.currentOffset();
              const y: number = off.yOffset;
              setShellTabScrolled('3', y > 12);
              const estContentH: number = Math.max(this.scrollViewportH + 200, this.musicItems.length * 84 + 360);
              if (this.shellTab === 3 && (this.topBarAutoHide || this.dockAutoHide)) {
                const act: number = this.topTracker.onScroll(y, this.scrollViewportH, estContentH, scrollState);
                if (act > 0) {
                  if (this.topBarAutoHide) {
                    setTopBarHidden(true);
                  }
                  if (this.dockAutoHide) {
                    setDockHidden(true);
                  }
                } else if (act < 0) {
                  if (this.topBarAutoHide) {
                    setTopBarHidden(false);
                  }
                  if (this.dockAutoHide) {
                    setDockHidden(false);
                  }
                }
              } else {
                this.topTracker.reset(y);
              }
            } catch (_e) {
            }
          })
          .onScrollStop(() => {
            try {
              const y: number = this.musicScroller.currentOffset().yOffset;
              setShellTabScrolled('3', y > 12);
              this.topTracker.resetAccum();
              if (this.shellTab === 3 && y <= 20) {
                setTopBarHidden(false);
                setDockHidden(false);
              }
            } catch (_e) {
            }
          })
          .onReachStart(() => {
            if (this.shellTab === 3) {
              this.topTracker.reset(0);
              setTopBarHidden(false);
              setDockHidden(false);
              setShellTabScrolled('3', false);
            }
          })
        } else {
          Scroll(this.mainScroller) {
            Column({ space: 12 }) {
              FloatingRefreshTopSpacer({
                topPadVp: Math.max(0, FloatingBarSpec.contentTopPad(this.topInset, false) - 12),
                refreshing: this.musicRefreshing,
                triggerOffsetVp: PULL_REFRESH_TRIGGER_OFFSET_VP,
                indicatorId: 'listen_pull_refresh_indicator',
                controller: this.pullRefreshCtrl
              })
              if (this.listenActiveSub === 'playlist') {
                this.playlistPane()
              } else if (this.listenActiveSub === 'queue') {
                this.queueAndSearchPane()
              } else if (this.listenActiveSub === 'sources') {
                ListenUpSourcesPane({
                  appliedWinWidthVp: this.appliedWinWidthVp,
                  bottomInset: this.bottomInset,
                  refreshTick: this.sourcesRefreshTick,
                  onOpenTrackMenu: (tr: AudioTrackItem) => {
                    this.openTrackMenu(tr);
                  },
                  onOpenUpSpace: (src: ListenUpSourceItem) => {
                    const p: UpSpaceRouteParam = {
                      mid: src.mid,
                      name: src.name,
                      face: src.face
                    };
                    this.stack.pushPathByName('up_space', p);
                  },
                  onNeedLogin: () => {
                    this.stack.pushPathByName('login', null);
                  }
                })
              } else {
                this.radioPane()
              }
            }
            .width('100%')
            .padding({
              left: resolvePagePad(this.appliedWinWidthVp),
              right: resolvePagePad(this.appliedWinWidthVp),
              top: 0,
              bottom: this.bottomSafePadding()
            })
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
              const h: number = Number(n.height ?? 0);
              if (Number.isFinite(h) && h > 0) {
                this.scrollContentH = h;
              }
            })
          }
          .width('100%')
          .height('100%')
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
            const h: number = Number(n.height ?? 0);
            if (Number.isFinite(h) && h > 160) {
              this.scrollViewportH = h;
            }
          })
          .onDidScroll((_dx: number, _dy: number, scrollState: ScrollState) => {
            try {
              const off = this.mainScroller.currentOffset();
              const y: number = off.yOffset;
              setShellTabScrolled('3', y > 12);
              if (this.shellTab === 3 && (this.topBarAutoHide || this.dockAutoHide)) {
                const act: number = this.topTracker.onScroll(y, this.scrollViewportH, this.scrollContentH, scrollState);
                if (act > 0) {
                  if (this.topBarAutoHide) {
                    setTopBarHidden(true);
                  }
                  if (this.dockAutoHide) {
                    setDockHidden(true);
                  }
                } else if (act < 0) {
                  if (this.topBarAutoHide) {
                    setTopBarHidden(false);
                  }
                  if (this.dockAutoHide) {
                    setDockHidden(false);
                  }
                }
              } else {
                this.topTracker.reset(y);
              }
            } catch (_e) {
            }
          })
          .onScrollStop(() => {
            try {
              const y: number = this.mainScroller.currentOffset().yOffset;
              setShellTabScrolled('3', y > 12);
              this.topTracker.resetAccum();
              if (this.shellTab === 3 && y <= 20) {
                setTopBarHidden(false);
                setDockHidden(false);
              }
            } catch (_e) {
            }
          })
          .onScrollEdge((edge: Edge) => {
            if (edge === Edge.Top && this.shellTab === 3) {
              this.topTracker.reset(0);
              setTopBarHidden(false);
              setDockHidden(false);
              setShellTabScrolled('3', false);
            }
          })
        }
      }
      .width('100%')
      .height('100%')
      .refreshOffset(PULL_REFRESH_TRIGGER_OFFSET_VP)
      .pullToRefresh(true)
      .onOffsetChange((offset: number) => {
        this.pullRefreshCtrl.notifyOffset(offset, PULL_REFRESH_TRIGGER_OFFSET_VP);
      })
      .onStateChange((state: RefreshStatus) => {
        this.pullRefreshCtrl.notifyState(state);
      })
      .onRefreshing(() => {
        this.topTracker.reset(0);
        setTopBarHidden(false);
        setDockHidden(false);
        setShellTabScrolled('3', false);
        this.ensureActiveSubLoaded(true);
        setTimeout(() => {
          this.musicRefreshing = false;
        }, 650);
      })

      // 独立 0x0 锚点承载歌单创建 / 曲目菜单 / 定时关闭弹窗
      Row()
        .width(0)
        .height(0)
        .bindSheet($$this.sheetOpen, this.sheetBuilder(), {
          detents: [SheetSize.FIT_CONTENT],
          backgroundColor: Tokens.surface,
          showClose: false,
          dragBar: true,
          onDisappear: () => {
            this.sheetOpen = false;
          }
        })

      // 独立 0x0 锚点承载歌单板块排序弹窗（避免与歌单创建/曲目菜单共享槽位并联动原生液态玻璃）
      Row()
        .width(0)
        .height(0)
        .bindSheet(
          $$this.playlistOrderSheetOpen,
          this.playlistOrderSheetBuilder(),
          Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.playlistOrderSheetOpen = false;
          })
        )
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Tokens.bg)
  }
}
