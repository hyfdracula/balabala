import { resolveListColumns, resolvePagePad } from '../../common/Adaptive';
import { EmptyStateView, FloatingBarSpec, SubPageHeader } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  FollowGroupItem,
  RelationUserItem,
  RelationsRouteParam,
  UpSpaceRouteParam
} from '../../common/Types';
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
import { makeSettingsAnchorParam } from '../settings/SettingsRegistry';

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
  @StorageLink('accountBlacklistTick') @Watch('onAccountBlacklistTick') accountBlacklistTick: number = 0;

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
  private lastBlacklistTick: number = -1;

  aboutToAppear(): void {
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
    const usingGroup: boolean = this.mode === 'following' && this.activeTagId >= 0 && this.isSelfAccount();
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
    } else {
      res = usingGroup
        ? await BiliUserApi.fetchFollowGroupUsers(this.activeTagId, this.pageNum)
        : await BiliUserApi.fetchRelations(targetMid, this.mode, this.pageNum);
    }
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
            options: this.isSelfAccount() ? REL_TABS_SELF : REL_TABS,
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
            symbol: this.mode === 'blacklist' ? $r('sys.symbol.nosign') : $r('sys.symbol.person_2'),
            title: this.emptyHint !== ''
              ? this.emptyHint
              : (this.mode === 'blacklist'
                ? 'B 站账号黑名单为空'
                : (this.mode === 'follower' ? '暂无粉丝数据或已设隐私' : '暂无关注列表'))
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
