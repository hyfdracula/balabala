import { resolveListColumns, resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { ChargeContentLabel, ChargeCoverBadge, ChargeInlineBadge } from '../../common/ChargeContentLabel';
import { EmptyStateView, FloatingBarSpec, SubPageHeader } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { Mat } from '../../common/Mat';
import { SafeArea } from '../../common/SafeArea';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  ArticleDetailRouteParam,
  DynamicDetailRouteParam,
  DynamicFeedItem,
  PlayerRouteParam,
  RelationsRouteParam,
  UpSpaceRouteParam,
  VideoCardItem
} from '../../common/Types';
import { BiliUserApi, DynamicFeedPage, UpSpaceInfo, UpVideosPage } from '../../core/api/BiliUserApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { VideoCardView } from '../home/VideoCardView';
import { DynamicReserveCard } from '../dynamic/DynamicReserveCard';

const UP_MAIN_TABS: SegmentOption[] = [
  { id: 'video', label: '投稿视频' },
  { id: 'dynamic', label: '动态' }
];

const UP_SORT_TABS: SegmentOption[] = [
  { id: 'pubdate', label: '最新' },
  { id: 'click', label: '最多播放' },
  { id: 'stow', label: '最多收藏' }
];

/**
 * UP 主空间页：资料头、关注/取关按钮与投稿视频列表。
 */
@Component
export struct UpSpacePage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: UpSpaceRouteParam = { mid: 0, name: '', face: '' };
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;

  @State private info: UpSpaceInfo | null = null;
  @State private mainTab: string = 'video';
  @State private videos: VideoCardItem[] = [];
  @State private videosHasMore: boolean = false;
  @State private videosLoadingMore: boolean = false;
  @State private videosTotalCount: number = 0;
  @State private dynamics: DynamicFeedItem[] = [];
  @State private dynLoading: boolean = false;
  @State private dynHasMore: boolean = false;
  @State private sortBy: string = 'pubdate';
  @State private searchKeyword: string = '';
  @State private loading: boolean = true;
  @State private followed: boolean = false;
  @State private blocked: boolean = false;
  @State private whitelisted: boolean = false;
  @State private localRemark: string = '';
  @State private remarkSheetOpen: boolean = false;
  @State private remarkDraft: string = '';
  @State private replaceNameOn: boolean = false;
  private pageNum: number = 1;
  private lastRawVideoAid: number = 0;
  private videoReqSeq: number = 0;
  private dynOffset: string = '';

  aboutToAppear(): void {
    SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg);
    this.blocked = PrefsStore.isBlockedUp(this.param.mid);
    this.whitelisted = PrefsStore.isWhitelistedUp(this.param.mid);
    this.localRemark = PrefsStore.getUpRemark(this.param.mid);
    this.replaceNameOn = PrefsStore.settings().remarkReplaceName;
    if (PrefsStore.settings().upSpaceDefaultTab === 'dynamics') {
      this.mainTab = 'dynamic';
      void this.loadDynamics(true);
    }
    void this.loadAll();
  }

  private async loadAll(): Promise<void> {
    this.loading = true;
    const reqSeq: number = ++this.videoReqSeq;
    const res = await Promise.all([
      BiliUserApi.fetchUpSpaceInfo(this.param.mid),
      BiliUserApi.fetchUpVideosPage(this.param.mid, 1, this.sortBy, this.searchKeyword, 0)
    ]);
    this.info = res[0];
    if (res[0] !== null) {
      this.followed = res[0].isFollowed;
    }
    if (reqSeq !== this.videoReqSeq) {
      return;
    }
    const vPage: UpVideosPage = res[1];
    this.videos = vPage.items;
    this.videosTotalCount = vPage.totalCount;
    this.lastRawVideoAid = vPage.lastAid;
    this.videosHasMore = vPage.ok && vPage.hasMore && (vPage.totalCount <= 0 || vPage.items.length < vPage.totalCount);
    this.videosLoadingMore = false;
    this.pageNum = 2;
    this.loading = false;
  }

  private async loadDynamics(reset: boolean): Promise<void> {
    if (reset) {
      this.dynOffset = '';
      this.dynLoading = true;
    }
    const upName: string = this.info !== null && this.info.name !== '' ? this.info.name : this.param.name;
    const upFace: string = this.info !== null && this.info.face !== '' ? this.info.face : this.param.face;
    const page: DynamicFeedPage = await BiliUserApi.fetchUpDynamics(
      this.param.mid,
      reset ? '' : this.dynOffset,
      upName,
      upFace
    );
    this.dynOffset = page.offset;
    this.dynHasMore = page.hasMore;
    if (reset) {
      this.dynamics = page.items;
    } else {
      const merged: DynamicFeedItem[] = this.dynamics.slice();
      for (let i = 0; i < page.items.length; i++) {
        merged.push(page.items[i]);
      }
      this.dynamics = merged;
    }
    this.dynLoading = false;
  }

  private videoCols(): number {
    return resolveListColumns(this.winWidthVp);
  }

  private videoRows(): VideoCardItem[][] {
    const cols: number = this.videoCols();
    const rows: VideoCardItem[][] = [];
    for (let i = 0; i < this.videos.length; i += cols) {
      rows.push(this.videos.slice(i, i + cols));
    }
    return rows;
  }

  private openDynamicDetail(d: DynamicFeedItem): void {
    Haptics.tap();
    if (d.type === 'DYNAMIC_TYPE_ARTICLE' && d.id !== '') {
      const ap: ArticleDetailRouteParam = {
        id: d.id,
        isOpus: true,
        title: d.videoTitle !== '' ? d.videoTitle : d.text.substring(0, 36),
        cover: d.images.length > 0 ? d.images[0] : '',
        authorName: d.authorName,
        authorMid: d.authorMid
      };
      this.stack.pushPathByName('article_detail', ap);
      return;
    }
    const p: DynamicDetailRouteParam = { item: d, focusComment: false };
    this.stack.pushPathByName('dynamic_detail', p);
  }

  private canOpenOrigDetail(d: DynamicFeedItem): boolean {
    return d.origItem !== undefined && d.origItem.id !== '' && d.origItem.id !== '0' && d.origItem.type !== 'DYNAMIC_TYPE_NONE';
  }

  private openOrigAuthor(d: DynamicFeedItem): void {
    if (d.origItem !== undefined && d.origItem.authorMid > 0) {
      if (d.origItem.authorMid === this.param.mid) {
        return;
      }
      Haptics.tap();
      const p: UpSpaceRouteParam = {
        mid: d.origItem.authorMid,
        name: d.origItem.authorName !== '' ? d.origItem.authorName : d.origAuthorName,
        face: d.origItem.authorFace
      };
      this.stack.pushPathByName('up_space', p);
      return;
    }
    if (this.canOpenOrigDetail(d) && d.origItem !== undefined) {
      this.openDynamicDetail(d.origItem);
    } else {
      this.openDynamicDetail(d);
    }
  }

  private openDynVideo(bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string): void {
    if (bvid === '') {
      return;
    }
    PlayPreloadCache.warmVideo(bvid, 0);
    const p: PlayerRouteParam = {
      bvid: bvid,
      aid: aid,
      cid: 0,
      title: title,
      cover: cover,
      ownerName: upName,
      ownerMid: upMid,
      ownerFace: upFace,
      duration: 0
    };
    this.stack.pushPathByName('player', p);
  }

  private openDynLive(roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string): void {
    if (roomId <= 0) {
      return;
    }
    HeroTransition.clearPendingPlayerSource();
    const p: PlayerRouteParam = {
      bvid: '',
      aid: roomId,
      cid: roomId,
      title: title !== '' ? title : (upName + ' 的直播间'),
      cover: cover !== '' ? cover : upFace,
      ownerName: upName,
      ownerMid: upMid,
      ownerFace: upFace,
      duration: 0,
      isLive: true,
      roomId: roomId
    };
    this.stack.pushPathByName('player', p);
  }

  private async loadVideos(reset: boolean): Promise<void> {
    if (!reset && (this.videosLoadingMore || !this.videosHasMore)) {
      return;
    }
    const reqSeq: number = ++this.videoReqSeq;
    if (reset) {
      this.pageNum = 1;
      this.lastRawVideoAid = 0;
      this.videosHasMore = false;
      this.videosLoadingMore = false;
      this.loading = true;
    } else {
      this.videosLoadingMore = true;
    }
    const prevLastAid: number = reset ? 0 : (this.lastRawVideoAid > 0
      ? this.lastRawVideoAid
      : (this.videos.length > 0 ? this.videos[this.videos.length - 1].aid : 0));
    const vPage: UpVideosPage = await BiliUserApi.fetchUpVideosPage(
      this.param.mid,
      this.pageNum,
      this.sortBy,
      this.searchKeyword,
      prevLastAid
    );
    if (reqSeq !== this.videoReqSeq) {
      return;
    }
    if (!vPage.ok) {
      if (reset) {
        this.videos = [];
        this.videosHasMore = false;
      } else {
        Toast.err('加载更多投稿失败，请重试');
      }
      this.loading = false;
      this.videosLoadingMore = false;
      return;
    }
    if (vPage.totalCount > 0) {
      this.videosTotalCount = vPage.totalCount;
    }
    this.lastRawVideoAid = vPage.lastAid;
    if (reset) {
      this.videos = vPage.items;
      this.videosHasMore = vPage.hasMore && (this.videosTotalCount <= 0 || this.videos.length < this.videosTotalCount);
      if (vPage.items.length > 0 || vPage.hasMore) {
        this.pageNum = 2;
      }
    } else {
      const seen: Set<string> = new Set<string>();
      const merged: VideoCardItem[] = [];
      for (let i = 0; i < this.videos.length; i++) {
        seen.add(this.videos[i].bvid);
        merged.push(this.videos[i]);
      }
      let addedCount: number = 0;
      for (let i = 0; i < vPage.items.length; i++) {
        const it: VideoCardItem = vPage.items[i];
        if (!seen.has(it.bvid)) {
          seen.add(it.bvid);
          merged.push(it);
          addedCount += 1;
        }
      }
      this.videos = merged;
      if (addedCount > 0 || (this.searchKeyword.trim() !== '' && vPage.lastAid !== prevLastAid)) {
        this.pageNum += 1;
      }
      const reachedTotal: boolean = this.videosTotalCount > 0 && this.searchKeyword.trim() === '' && merged.length >= this.videosTotalCount;
      const stalled: boolean = addedCount === 0 && (this.searchKeyword.trim() === '' || vPage.lastAid === prevLastAid);
      this.videosHasMore = vPage.hasMore && !reachedTotal && !stalled;
    }
    this.loading = false;
    this.videosLoadingMore = false;
  }

  private toggleFollow(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const next: boolean = !this.followed;
    void BiliUserApi.modifyRelation(this.param.mid, next).then((ok: boolean) => {
      if (ok) {
        this.followed = next;
        if (next) {
          Haptics.success();
          Toast.ok('已关注');
        } else {
          Haptics.soft();
          Toast.info('已取消关注');
        }
      } else {
        Toast.err('操作失败');
      }
    });
  }

  private rawUpName(): string {
    return this.info !== null && this.info.name !== '' ? this.info.name : this.param.name;
  }

  private displayUpName(): string {
    const _rev: number = this.upRemarkRev;
    if (_rev < 0) {
      return this.rawUpName();
    }
    return PrefsStore.formatUpName(this.param.mid, this.rawUpName());
  }

  private toggleBlock(): void {
    if (this.param.mid <= 0) {
      return;
    }
    if (this.blocked) {
      PrefsStore.removeLocalBlockedUp(this.param.mid);
      this.blocked = false;
      Haptics.soft();
      Toast.ok('已取消屏蔽该 UP 主');
    } else {
      PrefsStore.addLocalBlockedUp(this.param.mid, this.rawUpName());
      this.blocked = true;
      Haptics.warn();
      Toast.ok('已加入本地无限黑名单，全站自动屏蔽');
    }
  }

  private toggleWhitelist(): void {
    if (this.param.mid <= 0) {
      return;
    }
    const added: boolean = PrefsStore.toggleWhitelistUp(this.param.mid, this.rawUpName());
    this.whitelisted = added;
    Haptics.tick();
    Toast.ok(added ? '已加入共享白名单（豁免关键词与阈值过滤）' : '已移出共享白名单');
  }

  private openRemarkSheet(): void {
    this.remarkDraft = this.localRemark;
    this.replaceNameOn = PrefsStore.settings().remarkReplaceName;
    this.remarkSheetOpen = true;
  }

  private saveRemark(): void {
    PrefsStore.setUpRemark(this.param.mid, this.remarkDraft);
    const cfg = PrefsStore.settings();
    if (cfg.remarkReplaceName !== this.replaceNameOn) {
      cfg.remarkReplaceName = this.replaceNameOn;
      PrefsStore.saveSettings(cfg);
    }
    this.localRemark = PrefsStore.getUpRemark(this.param.mid);
    this.remarkSheetOpen = false;
    Haptics.success();
    Toast.ok(this.localRemark !== '' ? ('已设置备注：' + this.localRemark) : '已清除该 UP 主备注');
  }

  @Builder
  remarkSheetBuilder() {
    Column({ space: 12 }) {
      Text('设置 UP 主本地备注')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      Text('原昵称：' + this.rawUpName() + '（UID ' + this.param.mid + '）')
        .fontSize(Tokens.fsCaption)
        .fontColor(Tokens.dim2)
        .width('100%')

      TextInput({ text: this.remarkDraft, placeholder: '输入备注名（留空则清除）...' })
        .width('100%')
        .height(42)
        .fontSize(Tokens.fsBody)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .padding({ left: 12, right: 12 })
        .onChange((v: string) => { this.remarkDraft = v; })

      Row() {
        Column({ space: 2 }) {
          Text('全局用备注替换原昵称')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.fg)
          Text('关闭时显示为「原昵称 (备注)」')
            .fontSize(11)
            .fontColor(Tokens.dim2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.replaceNameOn })
          .selectedColor(Tokens.accent)
          .onChange((v: boolean) => { this.replaceNameOn = v; })
      }
      .width('100%')
      .padding({ top: 4, bottom: 4 })

      Row({ space: 10 }) {
        if (this.localRemark !== '') {
          Text('清除备注')
            .fontSize(Tokens.fsBody)
            .fontColor(Tokens.err)
            .textAlign(TextAlign.Center)
            .layoutWeight(0.6)
            .padding({ top: 11, bottom: 11 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
            .onClick(() => {
              this.remarkDraft = '';
              this.saveRemark();
            })
        }
        Text('保存备注')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.accentInk)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .padding({ top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .onClick(() => { this.saveRemark(); })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 26 })
  }

  private openRelations(mode: string): void {
    if (this.param.mid <= 0) {
      return;
    }
    Haptics.tap();
    const p: RelationsRouteParam = {
      mid: this.param.mid,
      mode: mode,
      title: (this.info !== null && this.info.name !== '' ? this.info.name : this.param.name)
        + (mode === 'follower' ? ' 的粉丝' : ' 的关注')
    };
    this.stack.pushPathByName('relations', p);
  }

  private openUpLiveRoom(): void {
    if (this.info === null || (this.info.liveRoomId ?? 0) <= 0) {
      return;
    }
    HeroTransition.clearPendingPlayerSource();
    Haptics.tap();
    const rid: number = this.info.liveRoomId ?? 0;
    const upName: string = this.rawUpName();
    const upFace: string = this.info.face !== '' ? this.info.face : this.param.face;
    const p: PlayerRouteParam = {
      bvid: '',
      aid: rid,
      cid: rid,
      title: (this.info.liveTitle !== undefined && this.info.liveTitle !== '') ? this.info.liveTitle : (upName + ' 的直播间'),
      cover: (this.info.liveCover !== undefined && this.info.liveCover !== '') ? this.info.liveCover : upFace,
      ownerName: upName,
      ownerMid: this.param.mid,
      ownerFace: upFace,
      duration: 0,
      isLive: true,
      roomId: rid
    };
    this.stack.pushPathByName('player', p);
  }

  @Builder
  pageTopBar() {
    SubPageHeader({
      title: this.displayUpName(),
      subtitle: this.info !== null ? ('粉丝 ' + Format.count(this.info.follower)) : '',
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll() {
          Column({ space: 12 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            // 资料卡片
              Column({ space: 10 }) {
                Row({ space: 12 }) {
                  Stack({ alignContent: Alignment.Bottom }) {
                    Image(this.info !== null && this.info.face !== '' ? this.info.face : this.param.face)
                      .width(56)
                      .height(56)
                      .borderRadius(28)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface2)
                      .border({
                        width: (this.info !== null && this.info.liveStatus === 1 && (this.info.liveRoomId ?? 0) > 0) ? 2.2 : 0,
                        color: Tokens.accent
                      })
                    if (this.info !== null && this.info.liveStatus === 1 && (this.info.liveRoomId ?? 0) > 0) {
                      Text('直播中')
                        .fontSize(9)
                        .fontWeight(FontWeight.Bold)
                        .fontColor('#FFFFFF')
                        .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accent)
                        .offset({ y: 4 })
                    }
                  }
                  .width(56)
                  .height(60)
                  .flexShrink(0)
                  .onClick(() => {
                    if (this.info !== null && this.info.liveStatus === 1 && (this.info.liveRoomId ?? 0) > 0) {
                      this.openUpLiveRoom();
                    }
                  })

                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Text(this.displayUpName())
                        .fontSize(Tokens.fsTitle)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(Tokens.fg)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .constraintSize({ minWidth: 0 })
                        .flexShrink(1)
                      if (this.info !== null && this.info.level > 0) {
                        Text('LV' + this.info.level)
                          .fontSize(10)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(Tokens.levelBg)
                          .flexShrink(0)
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    if (this.info !== null) {
                      Row({ space: 10 }) {
                        Text('关注 ' + Format.count(this.info.following))
                          .fontSize(Tokens.fsCaption)
                          .fontColor(Tokens.dim2)
                          .onClick(() => { this.openRelations('following'); })
                        Text('粉丝 ' + Format.count(this.info.follower))
                          .fontSize(Tokens.fsCaption)
                          .fontColor(Tokens.dim2)
                          .onClick(() => { this.openRelations('follower'); })
                      }
                    }
                  }
                  .layoutWeight(1)
                  .constraintSize({ minWidth: 0 })
                  .alignItems(HorizontalAlign.Start)

                  Text(this.followed ? '已关注' : '+ 关注')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.followed ? Tokens.dim : Tokens.accentInk)
                    .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.followed ? Tokens.surface2 : Tokens.accent)
                    .flexShrink(0)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      this.toggleFollow();
                    })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                // PiliNara 快捷管理行：本地备注 / 共享白名单 / 本地无限屏蔽
                Row({ space: 8 }) {
                  Row({ space: 4 }) {
                    SymbolGlyph($r('sys.symbol.square_and_pencil'))
                      .fontSize(12)
                      .fontColor([this.localRemark !== '' ? Tokens.accent : Tokens.dim])
                      .flexShrink(0)
                    Text(this.localRemark !== '' ? ('备注：' + this.localRemark) : '设备注')
                      .fontSize(11.5)
                      .fontColor(this.localRemark !== '' ? Tokens.accent : Tokens.dim)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .constraintSize({ minWidth: 0 })
                      .flexShrink(1)
                  }
                  .constraintSize({ maxWidth: '52%' })
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.localRemark !== '' ? Tokens.accentSoft : Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tap();
                    this.openRemarkSheet();
                  })

                  Row({ space: 4 }) {
                    SymbolGlyph($r('sys.symbol.star_fill'))
                      .fontSize(12)
                      .fontColor([this.whitelisted ? Tokens.accent : Tokens.dim])
                    Text(this.whitelisted ? '已加白名单' : '白名单')
                      .fontSize(11.5)
                      .fontColor(this.whitelisted ? Tokens.accent : Tokens.dim)
                  }
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.whitelisted ? Tokens.accentSoft : Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.toggleWhitelist();
                  })

                  Text(this.blocked ? '已屏蔽' : '屏蔽')
                    .fontSize(11.5)
                    .fontColor(this.blocked ? Tokens.err : Tokens.dim)
                    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.surface2)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      this.toggleBlock();
                    })
                }
                .width('100%')

                if (this.info !== null && this.info.liveStatus === 1 && (this.info.liveRoomId ?? 0) > 0) {
                  Row({ space: 8 }) {
                    Row()
                      .width(7)
                      .height(7)
                      .borderRadius(3.5)
                      .backgroundColor(Tokens.accent)
                    Text('正在直播')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.accent)
                    Text((this.info.liveTitle !== undefined && this.info.liveTitle !== '') ? this.info.liveTitle : '点击进入直播间')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.fg)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                    Text('进入 >')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accent)
                  }
                  .width('100%')
                  .padding({ left: 12, right: 12, top: 9, bottom: 9 })
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(Tokens.accentSoft)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onClick(() => {
                    this.openUpLiveRoom();
                  })
                }

                if (this.info !== null && this.info.sign !== '') {
                  Text(this.info.sign)
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.dim)
                    .lineHeight(19)
                    .width('100%')
                }
              }
              .width('100%')
              .padding(14)
              .borderRadius(Tokens.rCard)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))

            // 主页签切换：投稿视频 / 动态
            Row() {
              SlidingSegment({
                options: UP_MAIN_TABS,
                selected: this.mainTab,
                compact: true,
                onSelect: (id: string) => {
                  this.mainTab = id;
                  if (id === 'dynamic' && this.dynamics.length === 0) {
                    void this.loadDynamics(true);
                  }
                }
              })
              Blank()
              if (this.mainTab === 'video') {
                SlidingSegment({
                  options: UP_SORT_TABS,
                  selected: this.sortBy,
                  compact: true,
                  onSelect: (id: string) => {
                    this.sortBy = id;
                    void this.loadVideos(true);
                  }
                })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.mainTab === 'dynamic') {
              if (this.dynLoading && this.dynamics.length === 0) {
                Column() {
                  LoadingProgress().width(30).height(30).color(Tokens.accent)
                }
                .width('100%')
                .padding({ top: 60, bottom: 60 })
                .alignItems(HorizontalAlign.Center)
              } else if (this.dynamics.length === 0) {
                EmptyStateView({ symbol: $r('sys.symbol.bolt'), title: '暂无动态内容' })
              } else {
                Column({ space: 10 }) {
                  ForEach(this.dynamics, (d: DynamicFeedItem) => {
                    Column({ space: 8 }) {
                      Row({ space: 8 }) {
                        Image(d.authorFace !== '' ? d.authorFace : (this.info !== null ? this.info.face : this.param.face))
                          .width(34)
                          .height(34)
                          .borderRadius(17)
                          .objectFit(ImageFit.Cover)
                          .backgroundColor(Tokens.surface2)
                        Column({ space: 2 }) {
                          Text(d.authorName !== '' ? d.authorName : this.param.name)
                            .fontSize(Tokens.fsFoot)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(Tokens.fg)
                          Text((d.pubTime !== '' && d.pubAction !== '')
                            ? (d.pubTime + ' · ' + d.pubAction)
                            : (d.pubTime !== '' ? d.pubTime : d.pubAction))
                            .fontSize(11)
                            .fontColor(Tokens.dim2)
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)
                        if (this.chargeVideoRev >= 0 && ChargeContentLabel.isDynamicChargeOnly(d) &&
                          !(d.videoCover !== '' && d.videoTitle !== '')) {
                          ChargeInlineBadge({ compact: true })
                        }
                        SymbolGlyph($r('sys.symbol.chevron_right'))
                          .fontSize(13)
                          .fontColor([Tokens.dim2])
                      }
                      .width('100%')

                      if (d.text !== '') {
                        Text(d.text)
                          .fontSize(Tokens.fsBody)
                          .fontColor(Tokens.fg)
                          .lineHeight(20)
                          .maxLines(4)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width('100%')
                      }

                      if (d.videoCover !== '' && d.videoTitle !== '') {
                        Row({ space: 10 }) {
                          Stack({ alignContent: Alignment.TopStart }) {
                            Image(d.videoCover)
                              .width(108)
                              .height(64)
                              .borderRadius(Tokens.rSm)
                              .objectFit(ImageFit.Cover)
                            if (this.chargeVideoRev >= 0 && ChargeContentLabel.isDynamicChargeOnly(d)) {
                              ChargeCoverBadge({ compact: true })
                                .position({ x: 4, y: 4 })
                            }
                          }
                          .flexShrink(0)
                          Text(d.videoTitle)
                            .fontSize(Tokens.fsFoot)
                            .fontColor(Tokens.fg)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .layoutWeight(1)
                        }
                        .width('100%')
                        .padding(8)
                        .borderRadius(Tokens.rMd)
                        .backgroundColor(Tokens.surface2)
                      } else if (d.images.length > 0) {
                        Row({ space: 6 }) {
                          ForEach(d.images.slice(0, 3), (img: string, idx: number) => {
                            Image(img)
                              .width(86)
                              .height(86)
                              .borderRadius(Tokens.rSm)
                              .objectFit(ImageFit.Cover)
                              .backgroundColor(Tokens.surface2)
                          }, (img: string, idx: number) => d.id + '_uimg_' + idx)
                        }
                        .width('100%')
                      }

                      if (d.origAuthorName !== '' || d.origText !== '' || d.origVideoTitle !== '' || d.origItem !== undefined) {
                        Column({ space: 6 }) {
                          if (d.origAuthorName !== '' || this.canOpenOrigDetail(d)) {
                            Row({ space: 4 }) {
                              if (d.origAuthorName !== '') {
                                Text('@' + (d.origItem !== undefined && d.origItem.authorMid > 0
                                  ? PrefsStore.formatUpName(d.origItem.authorMid, d.origItem.authorName !== '' ? d.origItem.authorName : d.origAuthorName)
                                  : d.origAuthorName))
                                  .fontSize(Tokens.fsCaption)
                                  .fontWeight(FontWeight.Medium)
                                  .fontColor(Tokens.accent)
                                  .maxLines(1)
                                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                                  .constraintSize({ maxWidth: '72%' })
                                  .padding({ top: 1, bottom: 1, right: 6 })
                                  .onClick(() => {
                                    this.openOrigAuthor(d);
                                  })
                              }
                              Blank()
                              if (this.canOpenOrigDetail(d)) {
                                Row({ space: 1 }) {
                                  Text('原动态')
                                    .fontSize(10.5)
                                    .fontColor(Tokens.dim2)
                                  SymbolGlyph($r('sys.symbol.chevron_right'))
                                    .fontSize(10)
                                    .fontColor([Tokens.dim2])
                                }
                              }
                            }
                            .width('100%')
                            .alignItems(VerticalAlign.Center)
                          }
                          if (d.origText !== '') {
                            Text(d.origText)
                              .fontSize(Tokens.fsFoot)
                              .fontColor(Tokens.dim)
                              .lineHeight(19)
                              .maxLines(3)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                              .width('100%')
                          }
                          if (d.origVideoCover !== '' && d.origVideoTitle !== '') {
                            Row({ space: 8 }) {
                              Image(d.origVideoCover)
                                .width(92)
                                .height(54)
                                .borderRadius(Tokens.rSm)
                                .objectFit(ImageFit.Cover)
                              Text(d.origVideoTitle)
                                .fontSize(Tokens.fsFoot)
                                .fontColor(Tokens.fg)
                                .maxLines(2)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .layoutWeight(1)
                            }
                            .width('100%')
                            .onClick(() => {
                              this.openDynVideo(
                                d.origVideoBvid,
                                d.origItem !== undefined ? d.origItem.videoAid : 0,
                                d.origVideoTitle,
                                d.origVideoCover,
                                d.origAuthorName,
                                d.origItem !== undefined ? d.origItem.authorMid : 0,
                                d.origItem !== undefined ? d.origItem.authorFace : ''
                              );
                            })
                          } else if (d.origItem !== undefined && (d.origItem.liveRoomId ?? 0) > 0) {
                            Row({ space: 8 }) {
                              Image((d.origItem.liveCover !== undefined && d.origItem.liveCover !== '')
                                ? d.origItem.liveCover
                                : d.origItem.authorFace)
                                .width(92)
                                .height(54)
                                .borderRadius(Tokens.rSm)
                                .objectFit(ImageFit.Cover)
                                .backgroundColor(Tokens.surface3)
                              Column({ space: 3 }) {
                                Text((d.origItem.liveStatus ?? 1) === 1 ? '直播中' : '未开播')
                                  .fontSize(9.5)
                                  .fontWeight(FontWeight.Bold)
                                  .fontColor('#FFFFFF')
                                  .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                                  .borderRadius(Tokens.rPill)
                                  .backgroundColor((d.origItem.liveStatus ?? 1) === 1 ? Tokens.accent : '#99000000')
                                Text((d.origItem.liveTitle !== undefined && d.origItem.liveTitle !== '')
                                  ? d.origItem.liveTitle
                                  : (d.origAuthorName + ' 的直播间'))
                                  .fontSize(Tokens.fsFoot)
                                  .fontColor(Tokens.fg)
                                  .maxLines(2)
                                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                              }
                              .layoutWeight(1)
                              .alignItems(HorizontalAlign.Start)
                            }
                            .width('100%')
                            .onClick(() => {
                              if (d.origItem !== undefined) {
                                this.openDynLive(
                                  d.origItem.liveRoomId ?? 0,
                                  d.origItem.liveTitle ?? '',
                                  d.origItem.liveCover ?? '',
                                  d.origItem.authorName !== '' ? d.origItem.authorName : d.origAuthorName,
                                  d.origItem.authorMid,
                                  d.origItem.authorFace
                                );
                              }
                            })
                          } else if (d.origItem !== undefined && d.origItem.images.length === 1) {
                            Image(d.origItem.images[0])
                              .id('hl_up_oimg_' + d.id + '_0')
                              .width('100%')
                              .constraintSize({ maxHeight: 190 })
                              .borderRadius(Tokens.rSm)
                              .objectFit(ImageFit.Cover)
                              .backgroundColor(Tokens.surface3)
                              .onClick(() => {
                                if (d.origItem !== undefined && d.origItem.images.length > 0) {
                                  Haptics.tap();
                                  HeroTransition.openBigImage(
                                    this.getUIContext(),
                                    d.origItem.images[0],
                                    'hl_up_oimg_' + d.id + '_0',
                                    Tokens.rSm
                                  );
                                }
                              })
                          } else if (d.origItem !== undefined && d.origItem.images.length > 1) {
                            Row({ space: 6 }) {
                              ForEach(d.origItem.images.slice(0, 3), (img: string, idx: number) => {
                                Stack({ alignContent: Alignment.Center }) {
                                  Image(img)
                                    .id('hl_up_oimg_' + d.id + '_' + idx)
                                    .width('100%')
                                    .aspectRatio(1)
                                    .borderRadius(Tokens.rSm)
                                    .objectFit(ImageFit.Cover)
                                    .backgroundColor(Tokens.surface3)
                                  if (d.origItem !== undefined && d.origItem.images.length > 3 && idx === 2) {
                                    Stack({ alignContent: Alignment.Center }) {
                                      Text('+' + (d.origItem.images.length - 3))
                                        .fontSize(13)
                                        .fontWeight(FontWeight.Bold)
                                        .fontColor('#FFFFFF')
                                    }
                                    .width('100%')
                                    .aspectRatio(1)
                                    .borderRadius(Tokens.rSm)
                                    .backgroundColor('#80000000')
                                  }
                                }
                                .layoutWeight(1)
                                .onClick(() => {
                                  if (d.origItem !== undefined && d.origItem.images.length > 0) {
                                    Haptics.tap();
                                    const nodeIds: string[] = [];
                                    const maxShown: number = Math.min(3, d.origItem.images.length);
                                    for (let k = 0; k < maxShown; k++) {
                                      nodeIds.push('hl_up_oimg_' + d.id + '_' + k);
                                    }
                                    HeroTransition.openBigImageGallery(
                                      this.getUIContext(),
                                      d.origItem.images,
                                      idx,
                                      nodeIds,
                                      Tokens.rSm
                                    );
                                  }
                                })
                              }, (img: string, idx: number) => d.id + '_uoimg_' + idx + '_' + img)
                              if (d.origItem.images.length === 2) {
                                Blank().layoutWeight(1)
                              }
                            }
                            .width('100%')
                          }
                        }
                        .width('100%')
                        .padding(10)
                        .borderRadius(Tokens.rMd)
                        .backgroundColor(Tokens.surface2)
                        .alignItems(HorizontalAlign.Start)
                        .clickEffect(this.canOpenOrigDetail(d) ? { level: ClickEffectLevel.LIGHT, scale: 0.985 } : null)
                        .onClick(() => {
                          if (this.canOpenOrigDetail(d) && d.origItem !== undefined) {
                            this.openDynamicDetail(d.origItem);
                          } else {
                            this.openDynamicDetail(d);
                          }
                        })
                      }

                      if (d.reserve !== undefined) {
                        DynamicReserveCard({
                          reserve: d.reserve,
                          compact: true,
                          authorName: d.authorName !== '' ? d.authorName : this.param.name,
                          authorMid: d.authorMid > 0 ? d.authorMid : this.param.mid,
                          authorFace: d.authorFace !== '' ? d.authorFace : (this.info !== null ? this.info.face : this.param.face),
                          onOpenVideo: (bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                            this.openDynVideo(bvid, aid, title, cover, upName, upMid, upFace);
                          },
                          onOpenLive: (roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                            this.openDynLive(roomId, title, cover, upName, upMid, upFace);
                          }
                        })
                      } else if (d.origReserve !== undefined) {
                        DynamicReserveCard({
                          reserve: d.origReserve,
                          compact: true,
                          authorName: d.origAuthorName !== '' ? d.origAuthorName : this.param.name,
                          authorMid: d.origReserve.upMid,
                          authorFace: '',
                          onOpenVideo: (bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                            this.openDynVideo(bvid, aid, title, cover, upName, upMid, upFace);
                          },
                          onOpenLive: (roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                            this.openDynLive(roomId, title, cover, upName, upMid, upFace);
                          }
                        })
                      }

                      Row({ space: 16 }) {
                        Text('赞 ' + Format.count(d.likeCount)).fontSize(11).fontColor(Tokens.dim2)
                        Text('评 ' + Format.count(d.commentCount)).fontSize(11).fontColor(Tokens.dim2)
                        Text('转 ' + Format.count(d.forwardCount)).fontSize(11).fontColor(Tokens.dim2)
                        Blank()
                        Text('查看详情').fontSize(11).fontColor(Tokens.accent)
                      }
                      .width('100%')
                    }
                    .width('100%')
                    .padding(14)
                    .borderRadius(Tokens.rCard)
                    .backgroundColor(Mat.cardBg(this.hdsOn))
                    .border(Mat.cardBorder(this.hdsOn))
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                    .onClick(() => {
                      this.openDynamicDetail(d);
                    })
                  }, (d: DynamicFeedItem) => d.id)

                  if (this.dynHasMore) {
                    Row() {
                      Text('加载更多动态')
                        .fontSize(Tokens.fsCaption)
                        .fontColor(Tokens.dim2)
                        .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.surface2)
                        .onClick(() => {
                          void this.loadDynamics(false);
                        })
                    }
                    .width('100%')
                    .justifyContent(FlexAlign.Center)
                    .padding({ top: 6 })
                  }
                }
                .width('100%')
                .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
              }
            } else {
            // 空间内投稿搜索（对齐 PiliPlus）
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(15)
                .fontColor([Tokens.dim2])
              TextInput({ text: this.searchKeyword, placeholder: '搜索该 UP 主的投稿视频...' })
                .layoutWeight(1)
                .height(36)
                .fontSize(Tokens.fsFoot)
                .fontColor(Tokens.fg)
                .placeholderColor(Tokens.dim2)
                .backgroundColor(Color.Transparent)
                .onChange((v: string) => {
                  this.searchKeyword = v;
                })
                .onSubmit(() => {
                  void this.loadVideos(true);
                })
              if (this.searchKeyword !== '') {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(13)
                  .fontColor([Tokens.dim2])
                  .padding(4)
                  .onClick(() => {
                    this.searchKeyword = '';
                    void this.loadVideos(true);
                  })
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

            if (this.loading && this.videos.length === 0) {
              Column() {
                LoadingProgress().width(30).height(30).color(Tokens.accent)
              }
              .width('100%')
              .padding({ top: 60, bottom: 60 })
              .alignItems(HorizontalAlign.Center)
            } else if (this.videos.length === 0) {
              EmptyStateView({ symbol: $r('sys.symbol.play_video'), title: '暂无投稿视频' })
            } else {
              Column({ space: 10 }) {
                if (this.videoCols() <= 1) {
                  ForEach(this.videos, (item: VideoCardItem) => {
                    VideoCardView({
                      item: item,
                      columns: 1,
                      entered: true,
                      onOpen: (v: VideoCardItem) => {
                        if (!v.isLive && v.bvid !== '') {
                          PlayPreloadCache.warmVideo(v.bvid, v.cid);
                        }
                        const p: PlayerRouteParam = {
                          bvid: v.bvid,
                          aid: v.aid,
                          cid: v.cid,
                          title: v.title,
                          cover: v.cover,
                          ownerName: v.ownerName,
                          ownerMid: v.ownerMid,
                          ownerFace: this.info !== null ? this.info.face : this.param.face,
                          duration: v.duration,
                          isChargeOnly: v.isChargeOnly
                        };
                        this.stack.pushPathByName('player', p);
                      }
                    })
                  }, (item: VideoCardItem) => item.id)
                } else {
                  ForEach(this.videoRows(), (rowItems: VideoCardItem[], rIdx: number) => {
                    Row({ space: 10 }) {
                      ForEach(rowItems, (item: VideoCardItem) => {
                        Column() {
                          VideoCardView({
                            item: item,
                            columns: 1,
                            compactList: this.winWidthVp < 760,
                            entered: true,
                            onOpen: (v: VideoCardItem) => {
                              if (!v.isLive && v.bvid !== '') {
                                PlayPreloadCache.warmVideo(v.bvid, v.cid);
                              }
                              const p: PlayerRouteParam = {
                                bvid: v.bvid,
                                aid: v.aid,
                                cid: v.cid,
                                title: v.title,
                                cover: v.cover,
                                ownerName: v.ownerName,
                                ownerMid: v.ownerMid,
                                ownerFace: this.info !== null ? this.info.face : this.param.face,
                                duration: v.duration,
                                isChargeOnly: v.isChargeOnly
                              };
                              this.stack.pushPathByName('player', p);
                            }
                          })
                        }
                        .layoutWeight(1)
                      }, (item: VideoCardItem) => item.id)
                      if (rowItems.length < this.videoCols()) {
                        Blank().layoutWeight(this.videoCols() - rowItems.length)
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Top)
                  }, (rowItems: VideoCardItem[], rIdx: number) => 'uvr_' + rIdx + '_' + rowItems.length + '_' + this.videoCols())
                }

                if (this.videosLoadingMore) {
                  Row({ space: 6 }) {
                    LoadingProgress().width(16).height(16).color(Tokens.accent)
                    Text('正在加载更多...')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                  .alignItems(VerticalAlign.Center)
                  .padding({ top: 8, bottom: 4 })
                } else if (this.videosHasMore) {
                  Row() {
                    Text('加载更多投稿')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.surface2)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                      .onClick(() => {
                        void this.loadVideos(false);
                      })
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                  .padding({ top: 6 })
                } else if (this.videos.length > 0) {
                  Row() {
                    Text('已加载全部投稿')
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                  .padding({ top: 10, bottom: 4 })
                }
              }
              .width('100%')
            }
            }

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 4 })
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.remarkSheetOpen, this.remarkSheetBuilder(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.remarkSheetOpen = false;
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
    .onShown(() => {
      SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg);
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
