import { resolveListColumns, resolvePagePad } from '../../common/Adaptive';
import { EmptyStateView, FloatingBarSpec, SubPageHeader } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import {
  isBottomAudioMiniBarOccupying,
  resolveSubPageBottomReserveVp
} from '../../common/SafeAreaReservePolicy';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { openWhisperChatWithGuard } from '../../common/WhisperEntryHelper';
import { canShowWhisperEntry } from '../../common/WhisperEntryRules';
import {
  FollowGroupItem,
  RelationUserItem,
  RelationsRouteParam,
  UpSpaceRouteParam
} from '../../common/Types';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import {
  AccountBlacklistActionResult,
  AccountBlacklistPageResult,
  BiliUserApi,
  RelationActionResult,
  RelationsPageResult
} from '../../core/api/BiliUserApi';
import { BlockUserCoordinator } from '../../core/filter/BlockUserCoordinator';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  VideoListBoxLayout,
  resolvePlayerPanelUsesSurfaceBg,
  resolveVideoListBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';
import { makeSettingsAnchorParam } from '../settings/SettingsRegistry';
import {
  filterRelationUsersLocal,
  mergeRelationSearchResults,
  normalizeRelationSearchQuery,
  RELATIONS_SEARCH_DEBOUNCE_MS,
  RelationSearchStrategy,
  RelationsEmptyCopy,
  resolveRelationsEmptyCopy,
  resolveRelationsFooterSummary,
  resolveRelationSearchStrategy
} from './RelationsSearchHelpers';

const REL_TABS: SegmentOption[] = [
  { id: 'following', label: '关注' },
  { id: 'follower', label: '粉丝' }
];

const REL_TABS_SELF: SegmentOption[] = [
  { id: 'following', label: '关注' },
  { id: 'follower', label: '粉丝' },
  { id: 'blacklist', label: '黑名单' }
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
  @StorageLink(StorageKeys.UP_REMARK_REV) upRemarkRev: number = 0;
  @StorageLink('accountBlacklistTick') @Watch('onAccountBlacklistTick') accountBlacklistTick: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.AUDIO_ACTIVE) audioActive: boolean = false;
  @StorageLink(StorageKeys.AUDIO_PLAYER_SHEET_OPEN) audioPlayerSheetOpen: boolean = false;
  @StorageLink(StorageKeys.AUDIO_MINI_RIGHT_MODE) audioMiniRightMode: boolean = false;

  private resolvedFooterBottomPad(): number {
    return resolveSubPageBottomReserveVp(
      this.bottomInset,
      24,
      isBottomAudioMiniBarOccupying(this.audioActive, this.audioPlayerSheetOpen, this.audioMiniRightMode)
    );
  }

  private listBox(): VideoListBoxLayout {
    return resolveVideoListBoxLayout(
      this.playerInfoBoxStyle,
      resolveListColumns(this.winWidthVp),
      resolvePagePad(this.winWidthVp)
    );
  }

  private pageRootBg(): string {
    return resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark) ? Tokens.surface : Tokens.bg;
  }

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
  @State private searchDraft: string = '';
  @State private appliedSearchQuery: string = '';
  @State private createGroupOpen: boolean = false;
  @State private newGroupDraft: string = '';
  @State private assignTarget: RelationUserItem | null = null;
  @State private assignSheetOpen: boolean = false;
  @State private manageTarget: RelationUserItem | null = null;
  @State private manageSheetOpen: boolean = false;
  @State private actionBusyMid: number = 0;
  private pageNum: number = 1;
  private loadSeq: number = 0;
  private lastBlacklistTick: number = -1;
  private pageDisposed: boolean = false;
  private latestSearchText: string = '';
  private searchImeComposing: boolean = false;
  private searchDebounceTimer: number = -1;
  private searchInputCtrl: TextInputController = new TextInputController();
  private followingBrowseCache: RelationUserItem[] = [];
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('relations');

  aboutToAppear(): void {
    this.pageDisposed = false;
    if (this.param.mode === 'blacklist' && this.isSelfAccount()) {
      this.mode = 'blacklist';
    } else {
      this.mode = this.param.mode === 'follower' ? 'follower' : 'following';
    }
    if (this.isSelfAccount()) {
      void this.loadGroups();
    }
    void this.load(true);
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.pageTrans.unbind();
    this.cancelSearchDebounce();
  }

  private activeGroupName(): string {
    if (this.activeTagId < 0) {
      return '';
    }
    for (let i = 0; i < this.groups.length; i++) {
      if (this.groups[i].tagId === this.activeTagId) {
        return this.groups[i].name;
      }
    }
    return '';
  }

  private currentSearchStrategy(): RelationSearchStrategy {
    return resolveRelationSearchStrategy(this.mode, this.isSelfAccount(), this.activeTagId, this.appliedSearchQuery);
  }

  private displayedList(): RelationUserItem[] {
    if (this.currentSearchStrategy() === 'local_group') {
      return filterRelationUsersLocal(this.list, this.appliedSearchQuery, (mid: number) => PrefsStore.getUpRemark(mid));
    }
    return this.list;
  }

  private cacheFollowingUsers(items: RelationUserItem[]): void {
    if (items.length === 0) {
      return;
    }
    const indexByMid: Map<number, number> = new Map<number, number>();
    for (let i = 0; i < this.followingBrowseCache.length; i++) {
      indexByMid.set(this.followingBrowseCache[i].mid, i);
    }
    for (let i = 0; i < items.length; i++) {
      const u: RelationUserItem = items[i];
      if (u.mid <= 0) {
        continue;
      }
      const existingIdx: number | undefined = indexByMid.get(u.mid);
      if (existingIdx !== undefined) {
        this.followingBrowseCache[existingIdx] = u;
      } else {
        indexByMid.set(u.mid, this.followingBrowseCache.length);
        this.followingBrowseCache.push(u);
      }
    }
  }

  private cancelSearchDebounce(): void {
    if (this.searchDebounceTimer >= 0) {
      clearTimeout(this.searchDebounceTimer);
      this.searchDebounceTimer = -1;
    }
  }

  private applySearchQuery(rawText: string): void {
    const nextQ: string = normalizeRelationSearchQuery(rawText);
    if (nextQ === this.appliedSearchQuery) {
      return;
    }
    const prevStrategy: RelationSearchStrategy = this.currentSearchStrategy();
    this.appliedSearchQuery = nextQ;
    const nextStrategy: RelationSearchStrategy = this.currentSearchStrategy();
    if (prevStrategy === 'server_all' || nextStrategy === 'server_all') {
      void this.load(true);
    }
  }

  private scheduleSearchApply(): void {
    this.cancelSearchDebounce();
    this.searchDebounceTimer = setTimeout(() => {
      this.searchDebounceTimer = -1;
      if (this.pageDisposed || this.searchImeComposing) {
        return;
      }
      this.applySearchQuery(this.latestSearchText);
    }, RELATIONS_SEARCH_DEBOUNCE_MS);
  }

  private handleSearchInputChange(v: string, previewText?: PreviewText): void {
    this.latestSearchText = v;
    const composing: boolean = previewText !== undefined && previewText.value.length > 0;
    this.searchImeComposing = composing;
    if (composing) {
      // 输入法拼音组词/选字预上屏阶段不回写受控状态、不触发检索刷新，防止打断选字
      this.cancelSearchDebounce();
      return;
    }
    if (this.searchDraft !== v) {
      this.searchDraft = v;
    }
    this.scheduleSearchApply();
  }

  private commitSearch(rawText: string, dismissKeyboard: boolean): void {
    this.cancelSearchDebounce();
    this.searchImeComposing = false;
    this.latestSearchText = rawText;
    if (this.searchDraft !== rawText) {
      this.searchDraft = rawText;
    }
    if (dismissKeyboard) {
      try {
        this.searchInputCtrl.stopEditing();
      } catch (_e) {
      }
    }
    this.applySearchQuery(rawText);
  }

  private clearSearch(reloadIfNeeded: boolean): void {
    this.cancelSearchDebounce();
    this.searchImeComposing = false;
    const hadServerSearch: boolean = this.currentSearchStrategy() === 'server_all';
    this.latestSearchText = '';
    this.searchDraft = '';
    this.appliedSearchQuery = '';
    try {
      this.searchInputCtrl.stopEditing();
    } catch (_e) {
    }
    if (reloadIfNeeded && hadServerSearch) {
      void this.load(true);
    }
  }

  private switchSearchToAllFollowings(): void {
    Haptics.tick();
    this.activeTagId = -1;
    void this.load(true);
  }

  private onAccountBlacklistTick(): void {
    if (this.accountBlacklistTick === this.lastBlacklistTick) {
      return;
    }
    this.lastBlacklistTick = this.accountBlacklistTick;
    if (this.mode === 'blacklist' && this.isSelfAccount()) {
      void this.load(true);
    }
  }

  private isSelfAccount(): boolean {
    const myMid: number = BiliHttp.cookieMid();
    return myMid > 0 && (this.param.mid <= 0 || this.param.mid === myMid);
  }

  private resolvedPageTitle(): string {
    if (this.mode === 'blacklist' && this.isSelfAccount()) {
      return '账号黑名单';
    }
    const raw: string = this.param.title.trim();
    if (raw === '' || raw === '我的关注' || raw === '我的粉丝' || raw === '账号黑名单') {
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
    const searchStrategy: RelationSearchStrategy = this.currentSearchStrategy();
    const usingServerSearch: boolean = searchStrategy === 'server_all';
    const usingGroup: boolean = this.mode === 'following' && this.activeTagId >= 0 && this.isSelfAccount();
    const activeSearchQuery: string = this.appliedSearchQuery;
    let res: RelationsPageResult;
    if (this.mode === 'blacklist' && this.isSelfAccount()) {
      const blRes: AccountBlacklistPageResult = await BiliUserApi.fetchAccountBlacklist(this.pageNum, 50);
      const mapped: RelationUserItem[] = [];
      for (let i = 0; i < blRes.items.length; i++) {
        mapped.push({
          mid: blRes.items[i].mid,
          uname: blRes.items[i].uname,
          face: blRes.items[i].face,
          sign: blRes.items[i].sign,
          isFollowed: false,
          isMutual: false
        });
      }
      res = {
        items: mapped,
        total: blRes.total,
        hasMore: blRes.hasMore,
        ok: blRes.ok,
        message: blRes.message
      };
    } else if (usingServerSearch) {
      res = await BiliUserApi.searchFollowings(targetMid, activeSearchQuery, this.pageNum);
    } else {
      res = usingGroup
        ? await BiliUserApi.fetchFollowGroupUsers(this.activeTagId, this.pageNum)
        : await BiliUserApi.fetchRelations(targetMid, this.mode, this.pageNum);
    }
    if (reset) {
      await Motion.awaitTransitionSettle(500);
    }
    if (this.pageDisposed || seq !== this.loadSeq) {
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
    if (!usingServerSearch && this.mode === 'following' && this.isSelfAccount() && res.items.length > 0) {
      this.cacheFollowingUsers(res.items);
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
      if (usingServerSearch) {
        nextList = mergeRelationSearchResults(
          nextList,
          this.followingBrowseCache,
          activeSearchQuery,
          (mid: number) => PrefsStore.getUpRemark(mid)
        );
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
    if (!usingServerSearch && this.totalCount >= 0 && nextList.length >= this.totalCount) {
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
    if (this.followingBrowseCache.length > 0) {
      this.followingBrowseCache = this.followingBrowseCache.filter((item: RelationUserItem) => item.mid !== mid);
    }
  }

  private updateUserFollowState(mid: number, followed: boolean, mutual: boolean): void {
    const idx: number = this.findUserIndexByMid(mid);
    if (idx >= 0) {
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
    for (let i = 0; i < this.followingBrowseCache.length; i++) {
      if (this.followingBrowseCache[i].mid === mid) {
        const curC: RelationUserItem = this.followingBrowseCache[i];
        this.followingBrowseCache[i] = {
          mid: curC.mid,
          uname: curC.uname,
          face: curC.face,
          sign: curC.sign,
          isFollowed: followed,
          isMutual: mutual
        };
        break;
      }
    }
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

  private openWhisperToUser(u: RelationUserItem): void {
    openWhisperChatWithGuard(this.stack, {
      mid: u.mid,
      uname: u.uname,
      face: u.face
    });
  }

  private shouldShowInlineRowWhisperBtn(u: RelationUserItem): boolean {
    if (this.mode === 'blacklist' || !canShowWhisperEntry(u.mid, BiliHttp.cookieMid())) {
      return false;
    }
    if (!this.isSelfAccount()) {
      return true;
    }
    return resolveListColumns(this.winWidthVp) === 1 && this.winWidthVp >= 360;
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

  private executeBlockUserFromRelations(u: RelationUserItem): void {
    BlockUserCoordinator.confirmSyncToAccountBlacklist(
      u.mid,
      u.uname,
      11,
      (accountBlocked: boolean, res: AccountBlacklistActionResult) => {
        if (accountBlocked && res.ok) {
          this.removeUserFromList(u.mid);
          if (this.isSelfAccount()) {
            void this.loadGroups();
          }
          AppStorage.setOrCreate('authRefreshTick', Date.now());
        }
      }
    );
  }

  private executeUnblockUserFromBlacklist(u: RelationUserItem): void {
    BlockUserCoordinator.confirmRemoveFromAccountBlacklist(
      u.mid,
      u.uname,
      (stillAccountBlocked: boolean, _stillLocalBlocked: boolean, res: AccountBlacklistActionResult) => {
        if (!stillAccountBlocked && res.ok) {
          this.removeUserFromList(u.mid);
        }
      }
    );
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

        if (this.mode !== 'blacklist' && canShowWhisperEntry(this.manageTarget.mid, BiliHttp.cookieMid())) {
          Text('发私信给 TA')
            .id('relations_manage_whisper_btn')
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
                this.openWhisperToUser(target);
              }
            })
        }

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

        if (this.isSelfAccount() && this.mode !== 'blacklist') {
          Text('拉黑该用户（同步 B 站账号）')
            .id('relations_manage_block_btn')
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
                this.executeBlockUserFromRelations(target);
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
        Text(resolveRelationsFooterSummary(
          this.currentSearchStrategy(),
          this.displayedList().length,
          this.activeGroupName()
        ))
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .padding({ top: 12, bottom: this.resolvedFooterBottomPad() })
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
            options: this.isSelfAccount() ? REL_TABS_SELF : REL_TABS,
            selected: this.mode,
            compact: true,
            onSelect: (id: string) => {
              this.mode = id;
              this.activeTagId = -1;
              this.clearSearch(false);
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
          } else if (this.mode === 'blacklist' && this.isSelfAccount()) {
            Text('同步设置')
              .id('relations_blacklist_settings_btn')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .onClick(() => {
                Haptics.tap();
                this.stack.pushPathByName('settings_blacklist', makeSettingsAnchorParam('bl_account'));
              })
          }
        }
        .width('100%')
        .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), bottom: 8 })

        // 我的关注 UP 主搜索栏（全部关注走 B 站服务端检索 + 本地备注/UID 匹配，分组内支持本地筛选与一键切全量检索）
        if (this.mode === 'following' && this.isSelfAccount()) {
          Column({ space: 6 }) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(15)
                .maxFontScale(1.15)
                .fontColor([Tokens.dim2])
                .flexShrink(0)
              TextInput({
                text: this.searchDraft,
                placeholder: '搜索已关注的 UP 主（昵称 / 备注 / UID）',
                controller: this.searchInputCtrl
              })
                .id('relations_search_input')
                .layoutWeight(1)
                .height(36)
                .fontSize(Tokens.fsFoot)
                .placeholderFont({ size: Tokens.fsFoot })
                .maxFontScale(1.18)
                .padding({ left: 2, right: 2, top: 0, bottom: 0 })
                .fontColor(Tokens.fg)
                .placeholderColor(Tokens.dim2)
                .backgroundColor(Color.Transparent)
                .enterKeyType(EnterKeyType.Search)
                .onChange((v: string, previewText?: PreviewText) => {
                  this.handleSearchInputChange(v, previewText);
                })
                .onSubmit((_enterKey: EnterKeyType, event: SubmitEvent) => {
                  Haptics.tap();
                  const submitted: string = event !== undefined && event.text !== undefined
                    ? event.text
                    : this.latestSearchText;
                  this.commitSearch(submitted, true);
                })
              if (this.loading && this.currentSearchStrategy() === 'server_all') {
                LoadingProgress()
                  .width(15)
                  .height(15)
                  .color(Tokens.accent)
                  .flexShrink(0)
              }
              if (this.searchDraft !== '' || this.appliedSearchQuery !== '') {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                    .fontSize(16)
                    .fontColor([Tokens.dim2])
                }
                .id('relations_search_clear_btn')
                .accessibilityText('清空搜索关键词')
                .width(26)
                .height(26)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                .onClick(() => {
                  Haptics.tap();
                  this.clearSearch(true);
                })
              }
              if (this.searchDraft.trim() !== '') {
                Text('搜索')
                  .id('relations_search_submit_btn')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tap();
                    this.commitSearch(this.latestSearchText, true);
                  })
              }
            }
            .width('100%')
            .height(38)
            .padding({ left: 12, right: this.searchDraft.trim() !== '' ? 8 : 12 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .alignItems(VerticalAlign.Center)

            if (this.currentSearchStrategy() === 'local_group') {
              Row({ space: 8 }) {
                Text('正在「' + (this.activeGroupName() !== '' ? this.activeGroupName() : '当前分组') + '」分组中筛选')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text('搜全部关注')
                  .id('relations_search_all_btn')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 9, right: 9, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.switchSearchToAllFollowings();
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
          }
          .width('100%')
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), bottom: 8 })
        }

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

        if (this.loading && this.displayedList().length === 0) {
          Column() {
            LoadingProgress().width(30).height(30).color(Tokens.accent)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.displayedList().length === 0) {
          EmptyStateView({
            symbol: this.mode === 'blacklist'
              ? $r('sys.symbol.nosign')
              : (this.currentSearchStrategy() !== 'none' ? $r('sys.symbol.magnifyingglass') : $r('sys.symbol.person_2')),
            title: resolveRelationsEmptyCopy(
              this.mode, this.emptyHint, this.currentSearchStrategy(), this.appliedSearchQuery, this.activeGroupName()
            ).title,
            desc: resolveRelationsEmptyCopy(
              this.mode, this.emptyHint, this.currentSearchStrategy(), this.appliedSearchQuery, this.activeGroupName()
            ).desc,
            actionLabel: resolveRelationsEmptyCopy(
              this.mode, this.emptyHint, this.currentSearchStrategy(), this.appliedSearchQuery, this.activeGroupName()
            ).actionLabel,
            onAction: () => {
              const emptyCopy: RelationsEmptyCopy = resolveRelationsEmptyCopy(
                this.mode, this.emptyHint, this.currentSearchStrategy(), this.appliedSearchQuery, this.activeGroupName()
              );
              if (emptyCopy.actionKind === 'search_all') {
                this.switchSearchToAllFollowings();
              } else if (emptyCopy.actionKind === 'clear_search') {
                this.clearSearch(true);
              }
            }
          })
        } else {
          List({ space: this.listBox().listSpace }) {
            ListItemGroup({ space: this.listBox().listSpace, footer: () => { this.relationsLoadMoreFooter(); } }) {
              ForEach(this.displayedList(), (u: RelationUserItem) => {
                ListItem() {
                  Row({ space: 10 }) {
                    VerifiedAvatarView({
                      srcUrl: u.face,
                      avatarSize: 42,
                      officialVerify: u.officialVerify ?? -1
                    })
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
                      if (this.mode === 'blacklist' && this.isSelfAccount()) {
                        Text('移出黑名单')
                          .id('relations_unblock_btn_' + u.mid)
                          .fontSize(Tokens.fsCaption)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.err)
                          .padding({ left: 11, right: 11, top: 6, bottom: 6 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(Tokens.surface2)
                          .flexShrink(0)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                          .onClick(() => {
                            this.executeUnblockUserFromBlacklist(u);
                          })
                      } else {
                        if (this.shouldShowInlineRowWhisperBtn(u)) {
                          Stack({ alignContent: Alignment.Center }) {
                            SymbolGlyph($r('sys.symbol.message'))
                              .fontSize(13.5)
                              .fontColor([Tokens.accent])
                          }
                          .id('relations_row_whisper_btn_' + String(u.mid))
                          .accessibilityText('发私信')
                          .width(28)
                          .height(28)
                          .borderRadius(14)
                          .backgroundColor(Tokens.accentSoft)
                          .flexShrink(0)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                          .onClick(() => {
                            this.openWhisperToUser(u);
                          })
                        }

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
                    }
                    .alignItems(VerticalAlign.Center)
                    .flexShrink(0)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  .padding(this.listBox().flatContinuous
                    ? { left: this.listBox().flatPadH, right: this.listBox().flatPadH, top: 11, bottom: 11 }
                    : 12)
                  .borderRadius(this.listBox().flatContinuous ? 0 : Tokens.rCard)
                  .backgroundColor(this.listBox().flatContinuous
                    ? (!this.themeDark ? Tokens.surface : Color.Transparent)
                    : Mat.cardBg(this.hdsOn))
                  .border(this.listBox().flatContinuous
                    ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
                    : Mat.cardBorder(this.hdsOn))
                  .onClick(() => {
                    Haptics.tap();
                    const p: UpSpaceRouteParam = { mid: u.mid, name: u.uname, face: u.face };
                    this.stack.pushPathByName('up_space', p);
                  })
                }
              }, (u: RelationUserItem) => this.mode + '_' + this.activeTagId + '_' + this.upRemarkRev + '_' + u.mid + '_' + (u.isFollowed ? '1' : '0') + '_' + (u.isMutual ? 'm' : 'n') + '_' + (this.actionBusyMid === u.mid ? 'b' : 'i'))
            }
          }
          .lanes(resolveListColumns(this.winWidthVp), this.listBox().laneGutter)
          .layoutWeight(1)
          .width('100%')
          .padding({ left: this.listBox().outerPadH, right: this.listBox().outerPadH })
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
      .backgroundColor(this.pageRootBg())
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
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(this.pageRootBg())
  }
}
