import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { UpSpaceRouteParam } from '../../common/Types';
import {
  AccountBlacklistActionResult,
  AccountBlacklistPageResult,
  AccountBlacklistUserItem,
  mergeAccountBlacklistToLocalEntries,
  normalizeAccountBlockSyncMode,
  sharedAccountBlacklistCache
} from '../../core/api/AccountBlacklistHelper';
import { BiliUserApi } from '../../core/api/BiliUserApi';
import { BlockUserCoordinator } from '../../core/filter/BlockUserCoordinator';
import { HomeFilterEngine, parseBlockedUpInput } from '../../core/filter/HomeFilterEngine';
import {
  buildLocalBlacklistDisplayItems,
  countUniqueLocalBlockedUps,
  DEFAULT_LOCAL_BLACKLIST_SORT,
  formatAccountBlacklistMtime,
  formatLocalBlacklistTimeCompact,
  LOCAL_BLACKLIST_COLLAPSE_LIMIT,
  LOCAL_BLACKLIST_SORT_OPTIONS,
  LocalBlacklistDisplayItem,
  LocalBlacklistSortMode,
  LocalBlacklistSortOption,
  localBlacklistSortSummary,
  normalizeLocalBlacklistSort,
  resolveAccountImportBlockedAtMs,
  resolveBlockedUpDisplayTitle,
  resolveBlockedUpPrimaryMeta,
  sanitizeBlockedUpNote
} from '../../core/filter/LocalBlacklistHelper';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AppSettings, BlockedUpEntry, PrefsStore } from '../../core/storage/PrefsStore';
import { LocalBlacklistEditorSheet } from './LocalBlacklistSheet';
import {
  SettingsBottomSpacer,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsToggleRow,
  VividSpinIcon,
  settingsCardBorder,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH
} from './SettingsWidgets';
import {
  UnifiedRuleRowItem,
  UnifiedUpRowItem,
  buildUnifiedRuleRows,
  buildUnifiedWhitelistUpRows,
  filterUnifiedRuleRows,
  filterUnifiedUpRows,
  formatListCountLabel,
  hasDuplicateUpEntry,
  parseUpRuleInput,
  shouldShowListSearchToggle
} from './UpListHelpers';
import {
  UnifiedListSearchBar,
  UnifiedRuleRowView,
  UnifiedUpRowView
} from './UpListWidgets';

interface RemarkItemView {
  mid: string;
  remark: string;
}

/**
 * 黑白名单与 UP 备注管理二级页：
 * 集中管理拉黑同步策略、B 站账号黑名单（全端同步）、本地无限屏蔽 UP 黑名单、共享 UP 白名单、
 * UP 本地备注与全局标题屏蔽词/正则；支持 settingsRev / accountBlacklistTick 与 onShown 热同步。
 */
@Component
export struct SettingsBlacklistPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_blacklist');
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;
  @StorageLink('accountBlacklistTick') @Watch('onAccountBlacklistTick') accountBlacklistTick: number = 0;

  @State private accountBlockSyncMode: string = 'local_only';
  @State private loggedIn: boolean = false;
  @State private accountBlackList: AccountBlacklistUserItem[] = [];
  @State private accountBlackTotal: number = -1;
  @State private accountBlackLoading: boolean = false;
  @State private accountBlackLoadingMore: boolean = false;
  @State private accountBlackHasMore: boolean = false;
  @State private accountBlackError: string = '';
  @State private accountBusyMid: number = 0;

  @State private blockedMids: number[] = [];
  @State private blockedUps: BlockedUpEntry[] = [];
  @State private localSortMode: LocalBlacklistSortMode = DEFAULT_LOCAL_BLACKLIST_SORT;
  @State private localSearchQuery: string = '';
  @State private localDisplayItems: LocalBlacklistDisplayItem[] = [];
  @State private localListExpanded: boolean = false;
  @State private editorSheetOpen: boolean = false;
  @State private editorSheetMode: string = 'edit';
  @State private editorMid: number = 0;
  @State private editorName: string = '';
  @State private editorBlockedAt: number = 0;
  @State private editorNote: string = '';
  @State private editorOpenSeq: number = 0;
  @State private whitelistUps: BlockedUpEntry[] = [];
  @State private whitelistUpRows: UnifiedUpRowItem[] = [];
  @State private whitelistSearchOpen: boolean = false;
  @State private whitelistSearchQuery: string = '';
  @State private whitelistAddOpen: boolean = false;
  @State private whitelistAddDraft: string = '';
  @State private remarkItems: RemarkItemView[] = [];
  @State private remarkReplaceName: boolean = false;
  @State private blockedKws: string[] = [];
  @State private blockedKwRows: UnifiedRuleRowItem[] = [];
  @State private kwSearchOpen: boolean = false;
  @State private kwSearchQuery: string = '';
  @State private kwDraft: string = '';
  @State private entered: boolean = true;
  @State private highlightAnchor: string = '';

  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;
  private lastAccountTick: number = -1;
  private accountPage: number = 1;
  private accountReqSeq: number = 0;
  private pageDisposed: boolean = false;
  private cachedEditorSheetOpts: SheetOptions | null = null;
  private readonly searchFocusToken: string = KeyboardShortcuts.allocId('bl_local_search');

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.reload();
    void this.loadAccountBlacklist(true);
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
    }
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.entered = false;

      this.wave.armEnter(() => {

        this.entered = true;

      });
    } else {
      this.entered = true;
    }
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.pageTrans.unbind();
    this.accountReqSeq += 1;
    KeyboardShortcuts.setTextInputFocused(this.searchFocusToken, false);
    this.wave.cancelEnter();
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY);
  }

  private blockedUpTotalCount(): number {
    return countUniqueLocalBlockedUps(this.blockedUps, this.blockedMids);
  }

  private filteredWhitelistRows(): UnifiedUpRowItem[] {
    return filterUnifiedUpRows(this.whitelistUpRows, this.whitelistSearchQuery);
  }

  private filteredKwRows(): UnifiedRuleRowItem[] {
    return filterUnifiedRuleRows(this.blockedKwRows, this.kwSearchQuery);
  }

  private rebuildLocalDisplayItems(): void {
    this.localDisplayItems = buildLocalBlacklistDisplayItems(
      this.blockedUps,
      this.blockedMids,
      this.localSortMode,
      this.localSearchQuery
    );
  }

  private visibleLocalItems(): LocalBlacklistDisplayItem[] {
    if (this.localSearchQuery.trim() !== '' || this.localListExpanded) {
      return this.localDisplayItems;
    }
    if (this.localDisplayItems.length <= LOCAL_BLACKLIST_COLLAPSE_LIMIT) {
      return this.localDisplayItems;
    }
    return this.localDisplayItems.slice(0, LOCAL_BLACKLIST_COLLAPSE_LIMIT);
  }

  private setLocalSortMode(mode: LocalBlacklistSortMode): void {
    const norm: LocalBlacklistSortMode = normalizeLocalBlacklistSort(mode);
    if (norm === this.localSortMode) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    cfg.localBlacklistSort = norm;
    PrefsStore.saveSettings(cfg);
    this.localSortMode = norm;
    this.rebuildLocalDisplayItems();
    Haptics.tick();
  }

  private openAddLocalSheet(): void {
    this.editorSheetMode = 'add';
    this.editorMid = 0;
    this.editorName = '';
    this.editorBlockedAt = 0;
    this.editorNote = '';
    this.editorOpenSeq += 1;
    this.editorSheetOpen = true;
    Haptics.tap();
  }

  private findLocalItemByKey(key: string): LocalBlacklistDisplayItem | null {
    const list: LocalBlacklistDisplayItem[] = this.localDisplayItems;
    for (let i = 0; i < list.length; i++) {
      if (list[i].key === key) {
        return list[i];
      }
    }
    return null;
  }

  private isFirstVisibleLocalKey(key: string): boolean {
    const vis: LocalBlacklistDisplayItem[] = this.visibleLocalItems();
    return vis.length > 0 && vis[0].key === key;
  }

  private localItemTitleOf(key: string, fallback: LocalBlacklistDisplayItem): string {
    const cur: LocalBlacklistDisplayItem = this.findLocalItemByKey(key) ?? fallback;
    return resolveBlockedUpDisplayTitle(cur.mid, cur.name);
  }

  private localItemPrimaryMetaOf(key: string, fallback: LocalBlacklistDisplayItem): string {
    const cur: LocalBlacklistDisplayItem = this.findLocalItemByKey(key) ?? fallback;
    return resolveBlockedUpPrimaryMeta(cur.mid, cur.name);
  }

  private localItemTimeMetaOf(key: string, fallback: LocalBlacklistDisplayItem): string {
    const cur: LocalBlacklistDisplayItem = this.findLocalItemByKey(key) ?? fallback;
    return formatLocalBlacklistTimeCompact(cur.blockedAt);
  }

  private localItemNoteOf(key: string, fallback: LocalBlacklistDisplayItem): string {
    const cur: LocalBlacklistDisplayItem = this.findLocalItemByKey(key) ?? fallback;
    return cur.note;
  }

  private openEditLocalNoteByKey(key: string, fallback: LocalBlacklistDisplayItem): void {
    const cur: LocalBlacklistDisplayItem = this.findLocalItemByKey(key) ?? fallback;
    this.openEditLocalNoteSheet(cur);
  }

  private openLocalItemPrimaryByKey(key: string, fallback: LocalBlacklistDisplayItem): void {
    const cur: LocalBlacklistDisplayItem = this.findLocalItemByKey(key) ?? fallback;
    if (cur.mid > 0) {
      this.openUpSpace(cur.mid, cur.name);
    } else {
      this.openEditLocalNoteSheet(cur);
    }
  }

  private syncLocalItemByKey(key: string, fallback: LocalBlacklistDisplayItem): void {
    const cur: LocalBlacklistDisplayItem = this.findLocalItemByKey(key) ?? fallback;
    this.syncLocalUserToAccount(cur.mid, cur.name);
  }

  private removeLocalItemByKey(key: string, fallback: LocalBlacklistDisplayItem): void {
    const cur: LocalBlacklistDisplayItem = this.findLocalItemByKey(key) ?? fallback;
    this.removeLocalItem(cur);
  }

  private openEditLocalNoteSheet(item: LocalBlacklistDisplayItem): void {
    this.editorSheetMode = 'edit';
    this.editorMid = item.mid;
    this.editorName = item.name;
    this.editorBlockedAt = item.blockedAt;
    this.editorNote = item.note;
    this.editorOpenSeq += 1;
    this.editorSheetOpen = true;
    Haptics.tap();
  }

  private handleSubmitAddLocal(rawTarget: string, note: string): void {
    const parsed: BlockedUpEntry | null = parseBlockedUpInput(rawTarget);
    if (parsed === null) {
      Toast.info('请输入有效的 UP 主 UID 或昵称');
      return;
    }
    PrefsStore.addLocalBlockedUp(parsed.mid, parsed.name, sanitizeBlockedUpNote(note), Date.now());
    this.editorSheetOpen = false;
    this.reload();
    Haptics.success();
    Toast.ok('已加入本地无限黑名单');
  }

  private handleSubmitEditNote(mid: number, name: string, note: string): void {
    const cleanNote: string = sanitizeBlockedUpNote(note);
    PrefsStore.updateLocalBlockedUpNote(mid, name, cleanNote);
    this.editorSheetOpen = false;
    this.reload();
    Haptics.success();
    Toast.ok(cleanNote !== '' ? '已保存拉黑备注' : '已清空拉黑备注');
  }

  private editorSheetOpts(): SheetOptions {
    if (!this.editorSheetOpen && this.cachedEditorSheetOpts !== null) {
      return this.cachedEditorSheetOpts;
    }
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
      this.editorSheetOpen = false;
    }, false, true);
    opts.preferType = SheetType.BOTTOM;
    opts.keyboardAvoidMode = SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE;
    this.cachedEditorSheetOpts = opts;
    return opts;
  }

  @Builder
  localEditorSheet() {
    LocalBlacklistEditorSheet({
      mode: this.editorSheetMode,
      targetMid: this.editorMid,
      targetName: this.editorName,
      targetBlockedAt: this.editorBlockedAt,
      targetNote: this.editorNote,
      openSeq: this.editorOpenSeq,
      onSubmitAdd: (rawTarget: string, note: string) => {
        this.handleSubmitAddLocal(rawTarget, note);
      },
      onSubmitNote: (mid: number, name: string, note: string) => {
        this.handleSubmitEditNote(mid, name, note);
      },
      onOpenUpSpace: (mid: number, name: string) => {
        this.editorSheetOpen = false;
        this.openUpSpace(mid, name);
      },
      onClose: () => {
        this.editorSheetOpen = false;
      }
    })
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.reload();
  }

  private onAccountBlacklistTick(): void {
    if (this.accountBlacklistTick === this.lastAccountTick) {
      return;
    }
    this.lastAccountTick = this.accountBlacklistTick;
    this.reload();
    if (this.loggedIn) {
      void this.loadAccountBlacklist(true);
    }
  }

  private scheduleHighlightClear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
    }
    this.highlightTimer = setTimeout(() => {
      this.highlightTimer = -1;
      this.highlightAnchor = '';
    }, 2400);
  }

  private recordAnchor(id: string, area: Area): void {
    const y: number = Number(area.position.y);
    if (Number.isFinite(y) && y >= 0 && !this.anchorScrolled && this.anchorId === id) {
      this.anchorScrolled = true;
      const targetY: number = Math.max(0, y - FloatingBarSpec.contentTopPad(this.topInset, false) - 12);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    }
  }

  private reload(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.lastRev = this.settingsRev;
    this.loggedIn = BiliHttp.hasLoginCookie();
    this.accountBlockSyncMode = normalizeAccountBlockSyncMode(cfg.accountBlockSyncMode);
    this.blockedMids = PrefsStore.loadBlockedMids();
    this.blockedUps = cfg.homeFilter.blockedUps.slice();
    this.localSortMode = normalizeLocalBlacklistSort(cfg.localBlacklistSort);
    this.rebuildLocalDisplayItems();
    this.whitelistUps = cfg.homeFilter.whitelistUps.slice();
    this.whitelistUpRows = buildUnifiedWhitelistUpRows(this.whitelistUps);
    if (this.whitelistUpRows.length === 0) {
      this.whitelistSearchOpen = false;
      this.whitelistSearchQuery = '';
    }
    this.remarkReplaceName = cfg.remarkReplaceName;
    const rmList: RemarkItemView[] = [];
    const rks: string[] = Object.keys(cfg.upRemarks);
    for (let i = 0; i < rks.length; i++) {
      const rv: string = cfg.upRemarks[rks[i]];
      if (rv !== undefined && rv.trim() !== '') {
        rmList.push({ mid: rks[i], remark: rv });
      }
    }
    this.remarkItems = rmList;

    const legacyKws: string[] = PrefsStore.loadBlockedKeywords().slice();
    this.blockedKwRows = buildUnifiedRuleRows(cfg.homeFilter.blockedKeywords, 'blocked_kw', legacyKws);
    const kws: string[] = [];
    for (let i = 0; i < this.blockedKwRows.length; i++) {
      kws.push(this.blockedKwRows[i].text);
    }
    this.blockedKws = kws;
    if (this.blockedKwRows.length === 0) {
      this.kwSearchOpen = false;
      this.kwSearchQuery = '';
    }
  }

  private async loadAccountBlacklist(reset: boolean): Promise<void> {
    this.loggedIn = BiliHttp.hasLoginCookie();
    if (!this.loggedIn) {
      this.accountBlackList = [];
      this.accountBlackTotal = -1;
      this.accountBlackHasMore = false;
      this.accountBlackLoading = false;
      this.accountBlackLoadingMore = false;
      this.accountBlackError = '';
      return;
    }
    if (!reset && (this.accountBlackLoading || this.accountBlackLoadingMore || !this.accountBlackHasMore)) {
      return;
    }
    const seq: number = ++this.accountReqSeq;
    const reqPage: number = reset ? 1 : (this.accountPage + 1);
    if (reset) {
      this.accountBlackLoading = true;
      this.accountBlackLoadingMore = false;
      this.accountBlackError = '';
    } else {
      this.accountBlackLoadingMore = true;
    }
    const res: AccountBlacklistPageResult = await BiliUserApi.fetchAccountBlacklist(reqPage, 50);
    if (this.pageDisposed || seq !== this.accountReqSeq) {
      return;
    }
    this.accountBlackLoading = false;
    this.accountBlackLoadingMore = false;
    if (!res.ok) {
      if (reset) {
        this.accountBlackError = res.message !== '' ? res.message : '加载 B 站账号黑名单失败';
      } else {
        Toast.err(res.message !== '' ? res.message : '加载更多黑名单失败');
      }
      return;
    }
    this.accountBlackError = '';
    this.accountPage = reqPage;
    if (res.total >= 0) {
      this.accountBlackTotal = res.total;
    }
    if (reset) {
      const seen: Set<number> = new Set<number>();
      const next: AccountBlacklistUserItem[] = [];
      for (let i = 0; i < res.items.length; i++) {
        if (!seen.has(res.items[i].mid)) {
          seen.add(res.items[i].mid);
          next.push(res.items[i]);
        }
      }
      this.accountBlackList = next;
    } else {
      const seen: Set<number> = new Set<number>();
      const next: AccountBlacklistUserItem[] = this.accountBlackList.slice();
      for (let i = 0; i < next.length; i++) {
        seen.add(next[i].mid);
      }
      let added: number = 0;
      for (let i = 0; i < res.items.length; i++) {
        if (!seen.has(res.items[i].mid)) {
          seen.add(res.items[i].mid);
          next.push(res.items[i]);
          added += 1;
        }
      }
      this.accountBlackList = next;
      if (added === 0) {
        this.accountBlackHasMore = false;
        AppStorage.setOrCreate('accountBlacklistSyncRev', Date.now());
        return;
      }
    }
    this.accountBlackHasMore = res.hasMore;
    AppStorage.setOrCreate('accountBlacklistSyncRev', Date.now());
  }

  private isKnownAccountBlacklisted(mid: number): boolean {
    if (mid <= 0) {
      return false;
    }
    for (let i = 0; i < this.accountBlackList.length; i++) {
      if (this.accountBlackList[i].mid === mid) {
        return true;
      }
    }
    const selfMid: number = BiliHttp.cookieMid();
    return selfMid > 0 && sharedAccountBlacklistCache.getCachedState(selfMid, mid) === true;
  }

  private isLocallyBlocked(mid: number): boolean {
    if (mid <= 0) {
      return false;
    }
    if (this.blockedMids.indexOf(mid) >= 0) {
      return true;
    }
    for (let i = 0; i < this.blockedUps.length; i++) {
      if (this.blockedUps[i].mid === mid) {
        return true;
      }
    }
    return false;
  }

  private importAccountBlacklistToLocal(): void {
    if (this.accountBlackList.length === 0) {
      Toast.info('当前无可导入的账号黑名单');
      return;
    }
    const outcome = mergeAccountBlacklistToLocalEntries(
      this.accountBlackList,
      this.blockedUps,
      this.blockedMids
    );
    if (outcome.added.length === 0) {
      Toast.info('已加载的账号黑名单均已在本地屏蔽列表中');
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const nowMs: number = Date.now();
    for (let i = 0; i < outcome.added.length; i++) {
      const entry = outcome.added[i];
      PrefsStore.addBlockedMid(entry.mid);
      const blockedAtMs: number = resolveAccountImportBlockedAtMs(entry.mid, this.accountBlackList, nowMs);
      cfg.homeFilter.blockedUps.push({ mid: entry.mid, name: entry.name, blockedAt: blockedAtMs });
    }
    PrefsStore.saveSettings(cfg);
    Haptics.success();
    this.reload();
    Toast.ok('已将 ' + outcome.added.length + ' 位账号黑名单用户导入本地屏蔽');
  }

  private syncLocalUserToAccount(mid: number, uname: string): void {
    if (mid <= 0 || this.accountBusyMid === mid) {
      return;
    }
    BlockUserCoordinator.confirmSyncToAccountBlacklist(mid, uname, 11, (accountBlocked: boolean, res: AccountBlacklistActionResult) => {
      if (this.pageDisposed) {
        return;
      }
      this.accountBusyMid = 0;
      if (accountBlocked && res.ok) {
        if (!this.isKnownAccountBlacklisted(mid)) {
          const item: AccountBlacklistUserItem = {
            mid: mid,
            uname: uname !== '' ? uname : ('UID ' + mid),
            face: '',
            sign: '',
            mtime: Math.floor(Date.now() / 1000)
          };
          this.accountBlackList = [item].concat(this.accountBlackList);
          if (this.accountBlackTotal >= 0) {
            this.accountBlackTotal += 1;
          }
        }
        this.reload();
      }
    });
  }

  private removeAccountBlockedUser(u: AccountBlacklistUserItem): void {
    if (u.mid <= 0 || this.accountBusyMid === u.mid) {
      return;
    }
    BlockUserCoordinator.confirmRemoveFromAccountBlacklist(
      u.mid,
      u.uname,
      (stillAccountBlocked: boolean, _stillLocalBlocked: boolean, res: AccountBlacklistActionResult) => {
        if (this.pageDisposed) {
          return;
        }
        this.accountBusyMid = 0;
        if (!stillAccountBlocked && res.ok) {
          this.accountBlackList = this.accountBlackList.filter((item: AccountBlacklistUserItem) => item.mid !== u.mid);
          if (this.accountBlackTotal > 0) {
            this.accountBlackTotal = Math.max(this.accountBlackList.length, this.accountBlackTotal - 1);
          }
          this.reload();
        }
      }
    );
  }

  private openUpSpace(mid: number, name: string, face: string = ''): void {
    if (mid <= 0) {
      return;
    }
    Haptics.tap();
    const p: UpSpaceRouteParam = { mid: mid, name: name, face: face };
    this.stack.pushPathByName('up_space', p);
  }

  private removeMid(mid: number): void {
    const inAccount: boolean = this.isKnownAccountBlacklisted(mid);
    PrefsStore.removeLocalBlockedUp(mid);
    this.reload();
    Toast.ok(inAccount ? '已解除本地屏蔽（B 站账号黑名单可在上方移出）' : '已解除对该 UP 主的屏蔽');
  }

  private removeWhitelistRow(row: UnifiedUpRowItem): void {
    const cfg: AppSettings = PrefsStore.settings();
    const lowerTarget: string = row.name.trim().toLowerCase();
    cfg.homeFilter.whitelistUps = cfg.homeFilter.whitelistUps.filter((b: BlockedUpEntry) => {
      if (row.mid > 0) {
        return b.mid !== row.mid;
      }
      return !(b.mid <= 0 && (b.name ?? '').trim().toLowerCase() === lowerTarget);
    });
    PrefsStore.saveSettings(cfg);
    this.reload();
    Toast.ok('已移出共享白名单');
  }

  private addWhitelistFromDraft(): void {
    const parsed = parseUpRuleInput(this.whitelistAddDraft);
    if (parsed === null) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (hasDuplicateUpEntry(cfg.homeFilter.whitelistUps, parsed)) {
      this.whitelistAddDraft = '';
      Toast.info('该 UP 已在共享白名单中');
      return;
    }
    cfg.homeFilter.whitelistUps.push({ mid: parsed.mid, name: parsed.name });
    PrefsStore.saveSettings(cfg);
    this.whitelistAddDraft = '';
    this.reload();
    Haptics.tick();
    Toast.ok('已加入共享白名单');
  }

  private removeLocalItem(item: LocalBlacklistDisplayItem): void {
    if (item.mid > 0) {
      this.removeMid(item.mid);
      return;
    }
    PrefsStore.removeLocalBlockedUpEntry(0, item.name);
    this.reload();
    Toast.ok('已解除对该 UP 主的屏蔽');
  }

  private removeRemark(midStr: string): void {
    const mid: number = Number(midStr);
    if (mid > 0) {
      PrefsStore.setUpRemark(mid, '');
      this.reload();
      Toast.ok('已清除该 UP 主备注');
    }
  }

  private addKeyword(): void {
    const kw: string = this.kwDraft.trim();
    if (kw === '') {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.homeFilter.blockedKeywords.indexOf(kw) < 0) {
      cfg.homeFilter.blockedKeywords.push(kw);
      cfg.homeFilter = HomeFilterEngine.syncActiveProfile(cfg.homeFilter);
      PrefsStore.saveSettings(cfg);
    }
    this.kwDraft = '';
    this.reload();
    Haptics.tick();
  }

  private removeKeyword(kw: string): void {
    const nextLegacy: string[] = [];
    const oldLegacy: string[] = PrefsStore.loadBlockedKeywords();
    for (let i = 0; i < oldLegacy.length; i++) {
      if (oldLegacy[i] !== kw) {
        nextLegacy.push(oldLegacy[i]);
      }
    }
    PrefsStore.saveBlockedKeywords(nextLegacy);
    const cfg: AppSettings = PrefsStore.settings();
    const nextF: string[] = [];
    for (let i = 0; i < cfg.homeFilter.blockedKeywords.length; i++) {
      if (cfg.homeFilter.blockedKeywords[i] !== kw) {
        nextF.push(cfg.homeFilter.blockedKeywords[i]);
      }
    }
    cfg.homeFilter.blockedKeywords = nextF;
    cfg.homeFilter = HomeFilterEngine.syncActiveProfile(cfg.homeFilter);
    PrefsStore.saveSettings(cfg);
    this.reload();
  }

  private accountSummaryText(): string {
    if (this.accountBlackTotal >= 0) {
      return '共 ' + this.accountBlackTotal + ' 人（已加载 ' + this.accountBlackList.length + ' 人）';
    }
    return '已加载 ' + this.accountBlackList.length + ' 人';
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '黑白名单与 UP 备注',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column() {
            Column({ space: 12 }) {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

              SettingsGroupTitle({
                label: '拉黑与账号黑名单同步策略',
                entered: this.entered,
                distanceVp: this.cardDist('g_bl_sync', 0)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_bl_sync', n); })
              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.arrow_2_circlepath'),
                  title: '快捷拉黑时询问同步到 B 站账号',
                  subtitle: '默认关闭（仅加入本地无限黑名单，不占 B 站限额）；开启后在评论或卡片快捷拉黑时弹出二次确认，可选仅本地或同步 B 站账号',
                  isOn: this.accountBlockSyncMode === 'ask',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_bl_sync', 40),
                  onChanged: (v: boolean) => {
                    const cfg: AppSettings = PrefsStore.settings();
                    cfg.accountBlockSyncMode = v ? 'ask' : 'local_only';
                    PrefsStore.saveSettings(cfg);
                    this.accountBlockSyncMode = cfg.accountBlockSyncMode;
                    Haptics.tick();
                    Toast.ok(v ? '已开启：快捷拉黑时将弹出确认选择是否同步 B 站账号' : '已切换为默认仅本地无限屏蔽');
                  }
                })
                .id('blacklist_sync_ask_toggle')

                SettingsDivider()
                Text('提示：同步到 B 站账号黑名单会在官方全端生效，且会自动取消关注并移除对方粉丝，受 B 站黑名单人数上限限制；评论区大肥鱼批量拉黑为防风控始终仅写入本地。')
                  .fontSize(11.5)
                  .fontColor(this.pal.dim2)
                  .lineHeight(17)
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 10, bottom: 12 })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'bl_sync_policy', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_bl_sync', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_bl_sync')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_bl_sync', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_bl_sync', n);
                this.recordAnchor('bl_sync_policy', n);
              })

              SettingsGroupTitle({
                label: 'B 站账号黑名单（全端同步）',
                entered: this.entered,
                distanceVp: this.cardDist('g_bl_acc', 160)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_bl_acc', n); })
              Column({ space: 0 }) {
                if (!this.loggedIn) {
                  Row({ space: 10 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.shield_checkered'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_bl_acc', 200),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('登录 B 站账号后，可查看、导入本地并随时移出官方账号黑名单')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(this.pal.dim2)
                      .lineHeight(18)
                      .layoutWeight(1)
                    Text('去登录')
                      .id('blacklist_account_login_btn')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accentInk)
                      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.pal.accent)
                      .flexShrink(0)
                      .onClick(() => {
                        Haptics.tap();
                        this.stack.pushPathByName('login', null);
                      })
                  }
                  .width('100%')
                  .padding(14)
                  .alignItems(VerticalAlign.Center)
                } else {
                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.shield_checkered'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_bl_acc', 200),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text(this.accountBlackLoading && this.accountBlackList.length === 0
                      ? '正在同步 B 站账号黑名单...'
                      : this.accountSummaryText())
                      .fontSize(Tokens.fsCaption)
                      .fontColor(this.pal.dim)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)

                    if (this.accountBlackList.length > 0) {
                      Text('导入本地')
                        .id('blacklist_account_import_btn')
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal.accent)
                        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.pal.accentSoft)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                        .onClick(() => {
                          this.importAccountBlacklistToLocal();
                        })
                    }

                    Row({ space: 3 }) {
                      SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                        .fontSize(11.5)
                        .fontColor([this.pal.dim])
                      Text('刷新')
                        .fontSize(11.5)
                        .fontColor(this.pal.dim)
                    }
                    .id('blacklist_account_refresh_btn')
                    .padding({ left: 9, right: 10, top: 5, bottom: 5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.pal.surface2)
                    .alignItems(VerticalAlign.Center)
                    .flexShrink(0)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      Haptics.tick();
                      void this.loadAccountBlacklist(true);
                    })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 11, bottom: 11 })
                  .alignItems(VerticalAlign.Center)

                  if (this.accountBlackLoading && this.accountBlackList.length === 0) {
                    SettingsDivider()
                    Row({ space: 8 }) {
                      LoadingProgress().width(18).height(18).color(this.pal.accent)
                      Text('正在拉取官方黑名单...')
                        .fontSize(Tokens.fsCaption)
                        .fontColor(this.pal.dim2)
                    }
                    .width('100%')
                    .justifyContent(FlexAlign.Center)
                    .padding({ top: 18, bottom: 18 })
                  } else if (this.accountBlackError !== '' && this.accountBlackList.length === 0) {
                    SettingsDivider()
                    Column({ space: 8 }) {
                      Text(this.accountBlackError)
                        .fontSize(Tokens.fsCaption)
                        .fontColor(this.pal.err)
                        .textAlign(TextAlign.Center)
                      Text('点击重试')
                        .fontSize(Tokens.fsCaption)
                        .fontColor(this.pal.accent)
                        .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.pal.accentSoft)
                        .onClick(() => {
                          Haptics.tap();
                          void this.loadAccountBlacklist(true);
                        })
                    }
                    .width('100%')
                    .alignItems(HorizontalAlign.Center)
                    .padding(16)
                  } else if (this.accountBlackList.length === 0) {
                    SettingsDivider()
                    Text('当前 B 站账号黑名单为空；可在任意 UP 主空间、评论或下方本地列表同步拉黑')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(this.pal.dim2)
                      .lineHeight(18)
                      .width('100%')
                      .padding(14)
                  } else {
                    ForEach(this.accountBlackList, (u: AccountBlacklistUserItem) => {
                      Column() {
                        SettingsDivider()
                        Row({ space: 10 }) {
                          if (u.face !== '') {
                            Image(u.face)
                              .width(34)
                              .height(34)
                              .borderRadius(17)
                              .objectFit(ImageFit.Cover)
                              .backgroundColor(this.pal.surface2)
                              .flexShrink(0)
                          } else {
                            Stack({ alignContent: Alignment.Center }) {
                              SymbolGlyph($r('sys.symbol.person'))
                                .fontSize(15)
                                .fontColor([this.pal.dim2])
                            }
                            .width(34)
                            .height(34)
                            .borderRadius(17)
                            .backgroundColor(this.pal.surface2)
                            .flexShrink(0)
                          }

                          Column({ space: 2 }) {
                            Row({ space: 6 }) {
                              Text(u.uname !== '' ? u.uname : ('UID ' + u.mid))
                                .fontSize(Tokens.fsBody)
                                .fontWeight(FontWeight.Medium)
                                .fontColor(this.pal.fg)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .constraintSize({ minWidth: 0 })
                                .flexShrink(1)
                              if (this.isLocallyBlocked(u.mid)) {
                                Text('本地已屏蔽')
                                  .fontSize(10)
                                  .fontColor(this.pal.dim)
                                  .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                                  .borderRadius(Tokens.rSm)
                                  .backgroundColor(this.pal.surface2)
                                  .flexShrink(0)
                              }
                            }
                            .width('100%')
                            .alignItems(VerticalAlign.Center)

                            Text(u.mtime > 0
                              ? ('UID ' + u.mid + ' · ' + formatAccountBlacklistMtime(u.mtime))
                              : ('UID ' + u.mid))
                              .fontSize(11)
                              .fontColor(this.pal.dim2)
                              .lineHeight(15)
                              .maxLines(2)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                              .width('100%')
                          }
                          .layoutWeight(1)
                          .constraintSize({ minWidth: 0 })
                          .alignItems(HorizontalAlign.Start)
                          .onClick(() => {
                            this.openUpSpace(u.mid, u.uname, u.face);
                          })

                          Text('移出')
                            .id('blacklist_account_remove_' + u.mid)
                            .fontSize(Tokens.fsCaption)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.pal.err)
                            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor(this.pal.surface2)
                            .flexShrink(0)
                            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                            .onClick(() => {
                              this.removeAccountBlockedUser(u);
                            })
                        }
                        .width('100%')
                        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                        .alignItems(VerticalAlign.Center)
                      }
                      .width('100%')
                    }, (u: AccountBlacklistUserItem) => 'acc_bl_' + u.mid)

                    if (this.accountBlackHasMore) {
                      SettingsDivider()
                      Row({ space: 6 }) {
                        if (this.accountBlackLoadingMore) {
                          LoadingProgress().width(14).height(14).color(this.pal.accent)
                          Text('正在加载更多...')
                            .fontSize(Tokens.fsCaption)
                            .fontColor(this.pal.dim2)
                        } else {
                          Text('加载更多 B 站黑名单')
                            .id('blacklist_account_more_btn')
                            .fontSize(Tokens.fsCaption)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.pal.accent)
                        }
                      }
                      .width('100%')
                      .justifyContent(FlexAlign.Center)
                      .padding({ top: 11, bottom: 12 })
                      .onClick(() => {
                        if (!this.accountBlackLoadingMore) {
                          Haptics.tick();
                          void this.loadAccountBlacklist(false);
                        }
                      })
                    }
                  }
                }
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'bl_account', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_bl_acc', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_bl_acc')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_bl_acc', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_bl_acc', n);
                this.recordAnchor('bl_account', n);
              })

              SettingsGroupTitle({
                label: '本地无限屏蔽 UP 黑名单（不占 B 站限额）',
                entered: this.entered,
                distanceVp: this.cardDist('g_bl_ups', 320)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_bl_ups', n); })
              Column() {
                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.person_badge_nosign'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_bl_ups', 360),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('已屏蔽 UP 主')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                    .layoutWeight(1)
                  Text(formatListCountLabel(
                    this.localDisplayItems.length,
                    this.blockedUpTotalCount(),
                    '人',
                    this.localSearchQuery
                  ))
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.pal.dim2)
                    .flexShrink(0)
                  Row({ space: 3 }) {
                    SymbolGlyph($r('sys.symbol.plus'))
                      .fontSize(11.5)
                      .fontColor([this.pal.accent])
                    Text('添加')
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                  }
                  .id('blacklist_local_add_btn')
                  .padding({ left: 9, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accentSoft)
                  .alignItems(VerticalAlign.Center)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.openAddLocalSheet();
                  })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 11, bottom: 11 })
                .alignItems(VerticalAlign.Center)

                SettingsDivider()

                // 排序切换栏、排序规则说明与统一搜索条
                Column({ space: 8 }) {
                  Row({ space: 6 }) {
                    Text('排序')
                      .fontSize(11.5)
                      .fontColor(this.pal.dim2)
                      .flexShrink(0)
                    ForEach(LOCAL_BLACKLIST_SORT_OPTIONS, (opt: LocalBlacklistSortOption) => {
                      Text(opt.label)
                        .id('blacklist_local_sort_' + opt.id)
                        .fontSize(11.5)
                        .fontWeight(this.localSortMode === opt.id ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor(this.localSortMode === opt.id ? this.pal.accent : this.pal.dim)
                        .padding({ left: 10, right: 10, top: 4.5, bottom: 4.5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.localSortMode === opt.id ? this.pal.accentSoft : this.pal.surface2)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                        .onClick(() => {
                          this.setLocalSortMode(opt.id);
                        })
                    }, (opt: LocalBlacklistSortOption) => opt.id)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Text(localBlacklistSortSummary(this.localSortMode))
                    .fontSize(11)
                    .fontColor(this.pal.dim2)
                    .lineHeight(16)
                    .width('100%')

                  if (this.blockedUpTotalCount() > 0) {
                    UnifiedListSearchBar({
                      query: this.localSearchQuery,
                      placeholder: '搜索 UP 昵称、UID 或拉黑备注...',
                      inputId: 'blacklist_local_search_input',
                      clearBtnId: 'blacklist_local_search_clear_btn',
                      onQueryChange: (v: string) => {
                        this.localSearchQuery = v;
                        this.rebuildLocalDisplayItems();
                      },
                      onClear: () => {
                        this.localSearchQuery = '';
                        this.rebuildLocalDisplayItems();
                      }
                    })
                  }
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })

                SettingsDivider()

                if (this.blockedUpTotalCount() === 0) {
                  Text('暂无屏蔽的 UP 主，可在首页卡片「⋯」菜单、评论、UP 空间或点击右上角「添加」一键屏蔽')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.pal.dim2)
                    .lineHeight(18)
                    .padding(14)
                    .width('100%')
                } else if (this.localDisplayItems.length === 0) {
                  Text('未找到匹配「' + this.localSearchQuery.trim() + '」的本地黑名单条目')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.pal.dim2)
                    .padding(14)
                    .width('100%')
                } else {
                  ForEach(this.visibleLocalItems(), (item: LocalBlacklistDisplayItem) => {
                    Column() {
                      if (!this.isFirstVisibleLocalKey(item.key)) {
                        SettingsDivider()
                      }
                      UnifiedUpRowView({
                        kind: 'blocked',
                        mid: item.mid,
                        primaryText: this.localItemTitleOf(item.key, item),
                        secondaryText: this.localItemPrimaryMetaOf(item.key, item),
                        extraMetaText: this.localItemTimeMetaOf(item.key, item),
                        noteText: this.localItemNoteOf(item.key, item),
                        canOpenSpace: item.mid > 0,
                        rowClickable: true,
                        inSheet: false,
                        loggedIn: this.loggedIn,
                        showAccountSync: true,
                        showEditNote: true,
                        editNoteBtnId: 'blacklist_local_note_' + item.key,
                        actionLabel: '解除',
                        accentAction: true,
                        rowId: 'blacklist_local_row_' + item.key,
                        syncBtnId: item.mid > 0 ? ('blacklist_local_sync_' + String(item.mid)) : '',
                        removeBtnId: 'blacklist_local_remove_' + item.key,
                        checkAccountBlocked: (mid: number) => this.isKnownAccountBlacklisted(mid),
                        onOpenSpace: () => {
                          this.openLocalItemPrimaryByKey(item.key, item);
                        },
                        onEditNote: () => {
                          this.openEditLocalNoteByKey(item.key, item);
                        },
                        onSyncAccount: () => {
                          this.syncLocalItemByKey(item.key, item);
                        },
                        onRemove: () => {
                          this.removeLocalItemByKey(item.key, item);
                        }
                      })
                    }
                    .width('100%')
                  }, (item: LocalBlacklistDisplayItem) => item.key)

                  if (this.localSearchQuery.trim() === '' && this.localDisplayItems.length > LOCAL_BLACKLIST_COLLAPSE_LIMIT) {
                    SettingsDivider()
                    Row() {
                      Text(this.localListExpanded
                        ? '收起列表（保留前 ' + String(LOCAL_BLACKLIST_COLLAPSE_LIMIT) + ' 人）'
                        : ('展开全部 ' + String(this.localDisplayItems.length) + ' 人'))
                        .id('blacklist_local_expand_btn')
                        .fontSize(Tokens.fsCaption)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal.accent)
                    }
                    .width('100%')
                    .justifyContent(FlexAlign.Center)
                    .padding({ top: 11, bottom: 12 })
                    .onClick(() => {
                      Haptics.tick();
                      this.localListExpanded = !this.localListExpanded;
                    })
                  }
                }
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'bl_ups', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_bl_ups', 360), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_bl_ups')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_bl_ups', 360), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_bl_ups', n);
                this.recordAnchor('bl_ups', n);
              })

              SettingsGroupTitle({
                label: '共享 UP 白名单（全站豁免关键词与质量过滤）',
                entered: this.entered,
                distanceVp: this.cardDist('g_bl_white', 480)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_bl_white', n); })
              Column() {
                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.person_badge_checkmark'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_bl_white', 520),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('豁免白名单 UP 主')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                    .layoutWeight(1)
                  Text(formatListCountLabel(
                    this.filteredWhitelistRows().length,
                    this.whitelistUpRows.length,
                    '人',
                    this.whitelistSearchQuery
                  ))
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.pal.dim2)
                    .flexShrink(0)

                  if (shouldShowListSearchToggle(this.whitelistUpRows.length, this.whitelistSearchOpen)) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.magnifyingglass'))
                        .fontSize(13)
                        .fontColor([this.whitelistSearchOpen ? this.pal.accent : this.pal.dim])
                    }
                    .id('blacklist_whitelist_search_toggle')
                    .accessibilityText('搜索白名单 UP')
                    .width(28)
                    .height(28)
                    .borderRadius(14)
                    .backgroundColor(this.whitelistSearchOpen ? this.pal.accentSoft : this.pal.surface2)
                    .flexShrink(0)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                    .onClick(() => {
                      Haptics.tick();
                      this.whitelistSearchOpen = !this.whitelistSearchOpen;
                      if (!this.whitelistSearchOpen) {
                        this.whitelistSearchQuery = '';
                      }
                    })
                  }

                  Text(this.whitelistAddOpen ? '收起' : '+ 添加')
                    .id('blacklist_whitelist_add_toggle')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.whitelistAddOpen ? this.pal.dim : this.pal.accent)
                    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.whitelistAddOpen ? this.pal.surface2 : this.pal.accentSoft)
                    .flexShrink(0)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      Haptics.tick();
                      this.whitelistAddOpen = !this.whitelistAddOpen;
                      if (!this.whitelistAddOpen) {
                        this.whitelistAddDraft = '';
                      }
                    })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 11, bottom: 11 })
                .alignItems(VerticalAlign.Center)

                if (this.whitelistAddOpen) {
                  SettingsDivider()
                  Row({ space: 8 }) {
                    TextInput({ text: this.whitelistAddDraft, placeholder: '输入要豁免的 UP UID 或昵称...' })
                      .id('blacklist_whitelist_add_input')
                      .layoutWeight(1)
                      .height(36)
                      .fontSize(Tokens.fsFoot)
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.pal.surface2)
                      .fontColor(this.pal.fg)
                      .placeholderColor(this.pal.dim2)
                      .padding({ left: 14, right: 14 })
                      .onFocus(() => { KeyboardShortcuts.setTextInputFocused(this.searchFocusToken, true); })
                      .onBlur(() => { KeyboardShortcuts.setTextInputFocused(this.searchFocusToken, false); })
                      .onChange((v: string) => { this.whitelistAddDraft = v; })
                      .onSubmit(() => { this.addWhitelistFromDraft(); })
                    Text('添加')
                      .id('blacklist_whitelist_add_btn')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.pal.accentInk)
                      .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.pal.accent)
                      .flexShrink(0)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => { this.addWhitelistFromDraft(); })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                }

                if (this.whitelistSearchOpen) {
                  SettingsDivider()
                  Row() {
                    UnifiedListSearchBar({
                      query: this.whitelistSearchQuery,
                      placeholder: '搜索白名单 UP（昵称或 UID）...',
                      inputId: 'blacklist_whitelist_search_input',
                      onQueryChange: (v: string) => { this.whitelistSearchQuery = v; },
                      onClear: () => { this.whitelistSearchQuery = ''; }
                    })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                }

                if (this.whitelistUpRows.length === 0) {
                  SettingsDivider()
                  Text('暂无白名单 UP，可在视频卡片「⋯」菜单、UP 空间或点右上角「+ 添加」加入')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.pal.dim2)
                    .lineHeight(18)
                    .padding(14)
                    .width('100%')
                } else if (this.filteredWhitelistRows().length === 0) {
                  SettingsDivider()
                  Text('未找到匹配「' + this.whitelistSearchQuery.trim() + '」的白名单 UP')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.pal.dim2)
                    .padding(14)
                    .width('100%')
                } else {
                  ForEach(this.filteredWhitelistRows(), (row: UnifiedUpRowItem) => {
                    Column() {
                      SettingsDivider()
                      UnifiedUpRowView({
                        kind: 'whitelist',
                        mid: row.mid,
                        primaryText: row.primaryText,
                        secondaryText: row.secondaryText,
                        canOpenSpace: row.canOpenSpace,
                        inSheet: false,
                        loggedIn: this.loggedIn,
                        showAccountSync: false,
                        actionLabel: '移出',
                        accentAction: false,
                        rowId: 'blacklist_whitelist_row_' + row.stableKey,
                        removeBtnId: 'blacklist_whitelist_remove_' + row.stableKey,
                        onOpenSpace: () => {
                          if (row.mid > 0) {
                            this.openUpSpace(row.mid, row.name);
                          }
                        },
                        onRemove: () => {
                          this.removeWhitelistRow(row);
                        }
                      })
                    }
                    .width('100%')
                  }, (row: UnifiedUpRowItem) => row.stableKey)
                }
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'bl_whitelist', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_bl_white', 520), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_bl_white')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_bl_white', 520), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_bl_white', n);
                this.recordAnchor('bl_whitelist', n);
              })

              SettingsGroupTitle({
                label: 'UP 本地备注（UpRemarks）',
                entered: this.entered,
                distanceVp: this.cardDist('g_bl_remarks', 640)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_bl_remarks', n); })
              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.square_and_pencil'),
                  title: '用备注全局替换 UP 原昵称',
                  subtitle: '关闭时显示为「原昵称 (备注)」；在任意 UP 主空间页可随时编辑备注',
                  isOn: this.remarkReplaceName,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_bl_remarks', 680),
                  onChanged: (v: boolean) => {
                    const cfg: AppSettings = PrefsStore.settings();
                    cfg.remarkReplaceName = v;
                    PrefsStore.saveSettings(cfg);
                    this.reload();
                  }
                })
                if (this.remarkItems.length === 0) {
                  SettingsDivider()
                  Text('暂未设置 UP 备注，进入任意 UP 主空间点击「设备注」即可添加')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.pal.dim2)
                    .padding(14)
                    .width('100%')
                } else {
                  ForEach(this.remarkItems, (rm: RemarkItemView) => {
                    Column() {
                      SettingsDivider()
                      UnifiedUpRowView({
                        kind: 'remark',
                        mid: Number(rm.mid),
                        primaryText: rm.remark,
                        secondaryText: 'UID ' + rm.mid,
                        canOpenSpace: Number(rm.mid) > 0,
                        inSheet: false,
                        loggedIn: this.loggedIn,
                        showAccountSync: false,
                        actionLabel: '清除',
                        accentAction: false,
                        dangerAction: true,
                        rowId: 'blacklist_remark_row_' + rm.mid,
                        removeBtnId: 'blacklist_remark_remove_' + rm.mid,
                        onOpenSpace: () => {
                          this.openUpSpace(Number(rm.mid), rm.remark);
                        },
                        onRemove: () => {
                          this.removeRemark(rm.mid);
                        }
                      })
                    }
                    .width('100%')
                  }, (rm: RemarkItemView) => 'rm_' + rm.mid)
                }
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'bl_remarks', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_bl_remarks', 680), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_bl_remarks')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_bl_remarks', 680), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_bl_remarks', n);
                this.recordAnchor('bl_remarks', n);
              })

              SettingsGroupTitle({
                label: '全局标题屏蔽词 / 正则',
                entered: this.entered,
                distanceVp: this.cardDist('g_bl_kw', 800)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_bl_kw', n); })
              Column() {
                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.nosign'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_bl_kw', 840),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('标题关键词与正则过滤')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                    .layoutWeight(1)
                  Text(formatListCountLabel(
                    this.filteredKwRows().length,
                    this.blockedKwRows.length,
                    '条',
                    this.kwSearchQuery
                  ))
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.pal.dim2)
                    .flexShrink(0)

                  if (shouldShowListSearchToggle(this.blockedKwRows.length, this.kwSearchOpen)) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.magnifyingglass'))
                        .fontSize(13)
                        .fontColor([this.kwSearchOpen ? this.pal.accent : this.pal.dim])
                    }
                    .id('blacklist_kw_search_toggle')
                    .accessibilityText('搜索标题屏蔽词')
                    .width(28)
                    .height(28)
                    .borderRadius(14)
                    .backgroundColor(this.kwSearchOpen ? this.pal.accentSoft : this.pal.surface2)
                    .flexShrink(0)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                    .onClick(() => {
                      Haptics.tick();
                      this.kwSearchOpen = !this.kwSearchOpen;
                      if (!this.kwSearchOpen) {
                        this.kwSearchQuery = '';
                      }
                    })
                  }
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 11, bottom: 11 })
                .alignItems(VerticalAlign.Center)

                SettingsDivider()

                Row({ space: 8 }) {
                  TextInput({ text: this.kwDraft, placeholder: '输入屏蔽标题词或 /正则/...' })
                    .id('blacklist_kw_add_input')
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsFoot)
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.pal.surface2)
                    .fontColor(this.pal.fg)
                    .placeholderColor(this.pal.dim2)
                    .padding({ left: 14, right: 14 })
                    .onFocus(() => { KeyboardShortcuts.setTextInputFocused(this.searchFocusToken, true); })
                    .onBlur(() => { KeyboardShortcuts.setTextInputFocused(this.searchFocusToken, false); })
                    .onChange((v: string) => { this.kwDraft = v; })
                    .onSubmit(() => { this.addKeyword(); })
                  Text('添加')
                    .id('blacklist_kw_add_btn')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.pal.accentInk)
                    .padding({ left: 14, right: 14, top: 9, bottom: 9 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.pal.accent)
                    .flexShrink(0)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => { this.addKeyword(); })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })

                if (this.kwSearchOpen) {
                  SettingsDivider()
                  Row() {
                    UnifiedListSearchBar({
                      query: this.kwSearchQuery,
                      placeholder: '搜索已添加的屏蔽词或正则...',
                      inputId: 'blacklist_kw_search_input',
                      onQueryChange: (v: string) => { this.kwSearchQuery = v; },
                      onClear: () => { this.kwSearchQuery = ''; }
                    })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                }

                if (this.blockedKwRows.length === 0) {
                  SettingsDivider()
                  Text('暂无屏蔽关键词，支持普通子串与 /广告|推广/i 格式正则表达式')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.pal.dim2)
                    .lineHeight(18)
                    .padding(14)
                    .width('100%')
                } else if (this.filteredKwRows().length === 0) {
                  SettingsDivider()
                  Text('未找到匹配「' + this.kwSearchQuery.trim() + '」的屏蔽词')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.pal.dim2)
                    .padding(14)
                    .width('100%')
                } else {
                  ForEach(this.filteredKwRows(), (row: UnifiedRuleRowItem) => {
                    Column() {
                      SettingsDivider()
                      UnifiedRuleRowView({
                        text: row.text,
                        isRegex: row.isRegex,
                        inSheet: false,
                        actionLabel: '移除',
                        removeBtnId: 'blacklist_kw_remove_' + row.text,
                        onRemove: () => {
                          this.removeKeyword(row.text);
                        }
                      })
                    }
                    .width('100%')
                  }, (row: UnifiedRuleRowItem) => row.stableKey)
                }
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'bl_keywords', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_bl_kw', 840), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_bl_kw')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_bl_kw', 840), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_bl_kw', n);
                this.recordAnchor('bl_keywords', n);
              })

              SettingsBottomSpacer()
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            .padding({ left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), top: 2 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .onDidScroll(() => {
          this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
        })
        .onScrollStop(() => {
          this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
        })
        .edgeEffect(EdgeEffect.Spring)

        // 独立 0x0 锚点承载编辑/添加拉黑备注半模态，避免多弹窗互相覆盖
        Column()
          .width(0)
          .height(0)
          .bindSheet($$this.editorSheetOpen, this.localEditorSheet(), this.editorSheetOpts())
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.pal.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .onShown(() => {
      this.reload();
      if (this.loggedIn && this.accountBlackList.length === 0 && !this.accountBlackLoading) {
        void this.loadAccountBlacklist(true);
      }
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Color.Transparent)
  }
}
