import { photoAccessHelper } from '@kit.MediaLibraryKit';
import {
  dynLayoutLabel,
  nextDynLayout,
  resolveDynamicColumns,
  resolveEffectiveDynLayout
} from '../../common/Adaptive';
import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import { DafeiyuCommentBanner } from '../../common/DafeiyuCommentBanner';
import { EmptyStateView, FloatingBarSpec } from '../../common/Chrome';
import { CommentImageStrip, CommentPicStrip, pickAndUploadCommentPics } from '../../common/CommentPicHelper';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { EmotePickerBar, RichEmoteText } from '../../common/RichEmoteText';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  ArticleDetailRouteParam,
  CommentItem,
  DynamicDetailRouteParam,
  DynamicFeedItem,
  DynamicLiveUpItem,
  DynamicUpItem,
  PlayerRouteParam,
  UploadedDynPic,
  UpSpaceRouteParam
} from '../../common/Types';
import { BiliUserApi, DynamicFeedPage, DynamicPortalResult } from '../../core/api/BiliUserApi';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { DynBucketEntry, DynamicFeedCard, DynamicLayoutCalc, DynMasonryLayout } from './DynamicCardView';

/**
 * 动态页主视图：
 * - 顶部关注 UP 主横滑头像栏（带未读圆点与高亮选中环）；
 * - 左右切换 UP 主（点击头像或左右轻扫手势）采用 Motion.horizontalSlide 方向性弹簧视差过渡，告别生硬直刷；
 * - 图片支持全屏 geometryTransition 一镜到底查看，评论支持液态玻璃高帧率半模态。
 */
@Component
export struct DynamicTabPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') @Watch('onWinWidthChange') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('dynLayout') @Watch('onExternalDynLayout') dynLayout: string = '';
  @StorageLink('dynShowUpBar') dynShowUpBar: boolean = true;
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink('shellTab') @Watch('onShellTabChange') shellTab: number = 0;
  @StorageLink('authRefreshTick') @Watch('onAuthRefresh') authRefreshTick: number = 0;
  @StorageLink('dynFilterType') @Watch('onExternalFilterType') syncedFilterType: string = 'all';
  @StorageLink('dynComposeTick') @Watch('onExternalCompose') dynComposeTick: number = 0;
  @StorageLink('dynResetUpTick') @Watch('onExternalResetUp') dynResetUpTick: number = 0;
  @StorageLink('dynCycleLayoutTick') @Watch('onCycleLayoutTick') dynCycleLayoutTick: number = 0;
  @StorageLink('settingsRev') @Watch('onGlobalSettingsRev') settingsRev: number = 0;
  @StorageLink('aiCommentFilterMode') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('aiCommentThreshold') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink('aiCommentAvatarScan') aiCommentAvatarScan: boolean = PrefsStore.settings().aiCommentAvatarScan;

  @Provide('dynLayoutMode') layoutMode: string = 'large';
  @Provide('dynCardWidthVp') cardWidthVp: number = 362;
  @Provide('dynItemRev') dynItemRev: number = 0;

  @State private loggedIn: boolean = false;
  @State private liveUps: DynamicLiveUpItem[] = [];
  @State private upList: DynamicUpItem[] = [];
  @State private selectedUpIdx: number = 0; // 0 = 全部关注, 1..N = upList[idx-1]
  @State private selectedMid: number = 0;
  @State private filterType: string = 'all';
  @State private items: DynamicFeedItem[] = [];
  @State private resolvedCols: number = 1;
  @State private columnBuckets: DynBucketEntry[][] = [[]];
  @State private loading: boolean = false;
  @State private refreshing: boolean = false;
  @State private loadingMore: boolean = false;
  @State private errorMsg: string = '';
  @State private scrolled: boolean = false;
  @State private slideForward: boolean = true;
  @State private feedPaneKey: string = 'dyn_0_all';
  @State private hdrEntered: boolean = true;

  // 动态评论浮层
  @State private commentSheetOpen: boolean = false;
  @State private commentTarget: DynamicFeedItem | null = null;
  @State private comments: CommentItem[] = [];
  @State private commentsLoading: boolean = false;
  @State private commentSortMode: number = 3; // 3=热度 2=时间
  @State private commentDraft: string = '';
  @State private commentPics: UploadedDynPic[] = [];
  @State private commentUploading: boolean = false;
  @State private unfoldedAiCommentIds: string[] = [];
  private pageDisposed: boolean = false;
  private lastAiFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  private lastAiConfigSig: string = AiCommentGuard.configSignature(PrefsStore.settings());
  private lastDynFilterSig: string = '';
  private readonly aiCmtScopeKey: string = 'dyntab_cmt_' + String(Date.now());

  // 发动态 / 转发动态半模态（支持多图 BFS 上传 + B 站表情选择，对齐 PiliNara）
  @State private composeSheetOpen: boolean = false;
  @State private composeRepostTarget: DynamicFeedItem | null = null;
  @State private composeDraft: string = '';
  @State private composeSending: boolean = false;
  @State private composePics: UploadedDynPic[] = [];
  @State private composeUploading: boolean = false;
  @State private composeEmoteOpen: boolean = false;

  private scroller: Scroller = new Scroller();
  private upScroller: Scroller = new Scroller();
  private itemById: Map<string, DynamicFeedItem> = new Map<string, DynamicFeedItem>();
  private indexById: Map<string, number> = new Map<string, number>();
  private estMaxColH: number = 0;
  private nextOffset: string = '';
  private hasMore: boolean = false;
  private pageNum: number = 1;
  private feedReqSeq: number = 0;
  private hdrTimer: number = -1;
  private layoutScrollTimer: number = -1;

  aboutToAppear(): void {
    this.loggedIn = BiliHttp.hasLoginCookie();
    this.lastDynFilterSig = this.computeDynFilterSig(PrefsStore.settings());
    this.recomputeLayout(false, false);
    this.syncTopBarState();
    void this.initLoad();
    if (this.shellTab === 1) {
      this.triggerHeaderSweep();
    }
  }

  private computeDynFilterSig(cfg: AppSettings): string {
    return (cfg.blockGoodsDyn ? '1' : '0') + '|' +
      (cfg.blockChargeDyn ? '1' : '0') + '|' +
      (cfg.blockDynVideo ? '1' : '0') + '|' +
      cfg.dynBlockedKeywords.join('\u0001') + '|' +
      String(cfg.homeFilter.blockedUps.length) + '|' +
      String(cfg.homeFilter.whitelistUps.length);
  }

  private applyPortalResult(portal: DynamicPortalResult, keepPrevUpsIfEmpty: boolean): void {
    this.liveUps = portal.liveUps;
    if (portal.ups.length > 0 || !keepPrevUpsIfEmpty) {
      this.upList = portal.ups;
    }
    if (this.selectedMid > 0) {
      let matchedIdx: number = 0;
      for (let i = 0; i < this.upList.length; i++) {
        if (this.upList[i].mid === this.selectedMid) {
          matchedIdx = i + 1;
          break;
        }
      }
      this.selectedUpIdx = matchedIdx;
    }
  }

  private lookupItemById(id: string): DynamicFeedItem | null {
    const found: DynamicFeedItem | undefined = this.itemById.get(id);
    return found !== undefined ? found : null;
  }

  private lookupIndexById(id: string): number {
    const idx: number | undefined = this.indexById.get(id);
    return idx !== undefined ? idx : 0;
  }

  private estimateHeaderOffsetVp(): number {
    let h: number = FloatingBarSpec.contentTopPad(this.topInset, false);
    if (this.dynShowUpBar && this.liveUps.length > 0) {
      h += 96;
    }
    if (this.dynShowUpBar && this.upList.length > 0) {
      h += 88;
    }
    return h;
  }

  private setDynamicItems(next: DynamicFeedItem[]): void {
    this.itemById.clear();
    this.indexById.clear();
    for (let i = 0; i < next.length; i++) {
      this.itemById.set(next[i].id, next[i]);
      this.indexById.set(next[i].id, i);
    }
    this.items = next;
    const masonry: DynMasonryLayout = DynamicLayoutCalc.distribute(
      next,
      this.resolvedCols,
      this.layoutMode,
      this.cardWidthVp
    );
    this.columnBuckets = masonry.buckets;
    this.estMaxColH = masonry.maxColHeight;
    this.dynItemRev += 1;
  }

  private recomputeLayout(preserveScroll: boolean, animateSwitch: boolean, layoutOverride?: string): void {
    const effLayout: string = layoutOverride !== undefined
      ? layoutOverride
      : resolveEffectiveDynLayout(this.dynLayout, this.winWidthVp);
    const nextCols: number = resolveDynamicColumns(this.winWidthVp, effLayout);
    const feedW: number = DynamicLayoutCalc.effectiveFeedWidth(this.winWidthVp, effLayout);
    const nextCardW: number = DynamicLayoutCalc.cardWidthOf(feedW, nextCols, effLayout);
    const masonry: DynMasonryLayout = DynamicLayoutCalc.distribute(this.items, nextCols, effLayout, nextCardW);

    let targetScrollY: number = -1;
    if (preserveScroll && this.estMaxColH > 120 && masonry.maxColHeight > 0 && this.items.length > 0) {
      try {
        const off = this.scroller.currentOffset();
        const curY: number = off !== undefined ? off.yOffset : 0;
        const hdrOff: number = this.estimateHeaderOffsetVp();
        if (curY > hdrOff + 24) {
          const ratio: number = (curY - hdrOff) / Math.max(1, this.estMaxColH);
          targetScrollY = Math.max(0, hdrOff + ratio * masonry.maxColHeight);
        }
      } catch (_e) {
      }
    }

    const apply = (): void => {
      this.layoutMode = effLayout;
      this.resolvedCols = nextCols;
      this.cardWidthVp = nextCardW;
      this.columnBuckets = masonry.buckets;
      this.estMaxColH = masonry.maxColHeight;
    };

    if (animateSwitch) {
      try {
        this.getUIContext().animateTo(Motion.flagshipSpring(), () => {
          apply();
        });
      } catch (_e) {
        apply();
      }
    } else {
      apply();
    }

    if (targetScrollY >= 0) {
      if (this.layoutScrollTimer >= 0) {
        clearTimeout(this.layoutScrollTimer);
      }
      const scrollTarget: number = targetScrollY;
      this.layoutScrollTimer = setTimeout(() => {
        this.layoutScrollTimer = -1;
        try {
          this.scroller.scrollTo({
            xOffset: 0,
            yOffset: scrollTarget,
            animation: animateSwitch ? { curve: Motion.layoutMorphScroll } : false
          });
        } catch (_e) {
        }
      }, 24);
    }
  }

  private onWinWidthChange(): void {
    this.recomputeLayout(true, false);
  }

  private onExternalDynLayout(): void {
    const eff: string = resolveEffectiveDynLayout(this.dynLayout, this.winWidthVp);
    const cols: number = resolveDynamicColumns(this.winWidthVp, eff);
    if (eff !== this.layoutMode || cols !== this.resolvedCols) {
      this.recomputeLayout(true, true);
    }
  }

  private onCycleLayoutTick(): void {
    if (this.dynCycleLayoutTick > 0) {
      this.cycleLayoutQuick();
    }
  }

  private cycleLayoutQuick(): void {
    const curEff: string = resolveEffectiveDynLayout(this.dynLayout, this.winWidthVp);
    const nextLayout: string = nextDynLayout(curEff);
    // 先完成本页布局切换与滚动锚定，再回写 AppStorage/持久化，避免 @Watch 重复触发
    this.recomputeLayout(true, true, nextLayout);
    this.dynLayout = nextLayout;
    const cfg: AppSettings = PrefsStore.settings();
    cfg.dynLayout = nextLayout;
    PrefsStore.saveSettings(cfg);
    Haptics.tick();

    const baseLabel: string = dynLayoutLabel(nextLayout);
    const cols: number = this.resolvedCols;
    const showColsSuffix: boolean = (nextLayout === 'list' && cols > 1)
      || (nextLayout === 'grid2' && cols > 2)
      || (nextLayout === 'grid3' && cols > 3);
    Toast.info('已切换为「' + (showColsSuffix ? (baseLabel + ' · ' + cols + '列') : baseLabel) + '」');
  }

  private syncTopBarState(): void {
    AppStorage.setOrCreate('dynLoggedIn', this.loggedIn);
    AppStorage.setOrCreate('dynSelectedMid', this.selectedMid);
    const upName: string = this.selectedUpIdx > 0 && (this.selectedUpIdx - 1) < this.upList.length
      ? PrefsStore.formatUpName(this.upList[this.selectedUpIdx - 1].mid, this.upList[this.selectedUpIdx - 1].uname)
      : '';
    AppStorage.setOrCreate('dynSelectedUpName', upName);
    this.syncedFilterType = this.filterType;
  }

  private onExternalFilterType(): void {
    if (this.syncedFilterType !== '' && this.syncedFilterType !== this.filterType) {
      this.filterType = this.syncedFilterType;
      this.setDynamicItems([]);
      this.feedPaneKey = 'dyn_' + this.selectedMid + '_' + this.filterType + '_' + Date.now();
      void this.loadFeed(true);
    }
  }

  private onExternalCompose(): void {
    if (this.dynComposeTick > 0 && this.loggedIn) {
      this.openComposeSheet(null);
    }
  }

  private onExternalResetUp(): void {
    if (this.dynResetUpTick > 0 && this.selectedMid > 0) {
      this.selectUpIndex(0);
    }
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    AiCommentGuard.invalidateScope(this.aiCmtScopeKey);
    if (this.hdrTimer >= 0) {
      clearTimeout(this.hdrTimer);
      this.hdrTimer = -1;
    }
    if (this.layoutScrollTimer >= 0) {
      clearTimeout(this.layoutScrollTimer);
      this.layoutScrollTimer = -1;
    }
  }

  private onShellTabChange(): void {
    if (this.shellTab === 1) {
      this.triggerHeaderSweep();
      const nowLogged: boolean = BiliHttp.hasLoginCookie();
      const authChanged: boolean = nowLogged !== this.loggedIn;
      this.loggedIn = nowLogged;
      if (nowLogged && (authChanged || (this.items.length === 0 && !this.loading))) {
        void this.initLoad();
      }
    }
  }

  private triggerHeaderSweep(): void {
    if (!Motion.isFlagship(this.motionMode) || Motion.isEnterSuppressed()) {
      this.hdrEntered = true;
      return;
    }
    this.hdrEntered = false;
    if (this.hdrTimer >= 0) {
      clearTimeout(this.hdrTimer);
    }
    this.hdrTimer = setTimeout(() => {
      this.hdrTimer = -1;
      this.hdrEntered = true;
    }, 24);
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private onAuthRefresh(): void {
    this.loggedIn = BiliHttp.hasLoginCookie();
    void this.initLoad();
  }

  private async initLoad(): Promise<void> {
    this.loggedIn = BiliHttp.hasLoginCookie();
    this.syncTopBarState();
    if (!this.loggedIn) {
      this.feedReqSeq += 1;
      this.liveUps = [];
      this.upList = [];
      this.selectedUpIdx = 0;
      this.selectedMid = 0;
      this.errorMsg = '';
      this.setDynamicItems([]);
      this.loading = false;
      this.refreshing = false;
      this.loadingMore = false;
      return;
    }
    if (this.items.length === 0) {
      this.loading = true;
    }
    const pair = await Promise.all([
      BiliUserApi.fetchDynamicPortal(),
      this.loadFeed(true)
    ]);
    if (this.pageDisposed) {
      return;
    }
    this.applyPortalResult(pair[0], false);
    this.syncTopBarState();
  }

  private async refreshPortalAndFeed(): Promise<void> {
    if (!BiliHttp.hasLoginCookie()) {
      this.refreshing = false;
      return;
    }
    try {
      const pair = await Promise.all([
        BiliUserApi.fetchDynamicPortal(),
        this.loadFeed(true)
      ]);
      if (this.pageDisposed) {
        return;
      }
      this.applyPortalResult(pair[0], true);
      this.syncTopBarState();
    } finally {
      if (!this.pageDisposed) {
        this.refreshing = false;
      }
    }
  }

  private openLiveRoom(roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string): void {
    if (roomId <= 0) {
      return;
    }
    Haptics.tap();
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

  private async loadFeed(reset: boolean): Promise<void> {
    if (!BiliHttp.hasLoginCookie()) {
      this.loading = false;
      this.refreshing = false;
      this.loadingMore = false;
      return;
    }
    let reqSeq: number = this.feedReqSeq;
    let reqPage: number = this.pageNum;
    if (reset) {
      reqSeq = ++this.feedReqSeq;
      this.nextOffset = '';
      this.pageNum = 1;
      reqPage = 1;
      this.errorMsg = '';
      this.loadingMore = false;
      if (this.items.length === 0) {
        this.loading = true;
      } else {
        this.refreshing = true;
      }
    } else {
      if (this.loadingMore || this.loading || !this.hasMore) {
        return;
      }
      reqPage = this.pageNum + 1;
      this.loadingMore = true;
    }
    const targetMid: number = this.selectedMid;
    const targetType: string = this.filterType;
    const page: DynamicFeedPage = await BiliUserApi.fetchDynamicFeed(
      targetMid,
      targetType,
      reset ? '' : this.nextOffset,
      reqPage
    );
    if (this.pageDisposed || reqSeq !== this.feedReqSeq || this.selectedMid !== targetMid || this.filterType !== targetType) {
      return;
    }
    this.loading = false;
    this.refreshing = false;
    this.loadingMore = false;
    this.nextOffset = page.offset;
    this.hasMore = page.hasMore;
    this.pageNum = reqPage;
    this.errorMsg = page.error;
    if (reset) {
      this.setDynamicItems(page.items);
    } else {
      const merged: DynamicFeedItem[] = this.items.slice();
      for (let i = 0; i < page.items.length; i++) {
        if (!this.itemById.has(page.items[i].id)) {
          merged.push(page.items[i]);
        }
      }
      this.setDynamicItems(merged);
    }
  }

  /** 带方向性弹簧视差过渡的 UP 主切换 */
  private selectUpIndex(nextIdx: number): void {
    const total: number = this.upList.length + 1;
    if (nextIdx < 0 || nextIdx >= total || nextIdx === this.selectedUpIdx) {
      return;
    }
    const forward: boolean = nextIdx > this.selectedUpIdx;
    Haptics.tick();
    const nextMid: number = nextIdx === 0 ? 0 : this.upList[nextIdx - 1].mid;
    // 切换并立即消除未读小红点
    if (nextIdx > 0 && this.upList[nextIdx - 1].hasUpdate) {
      const cloned: DynamicUpItem[] = this.upList.slice();
      cloned[nextIdx - 1] = {
        mid: cloned[nextIdx - 1].mid,
        uname: cloned[nextIdx - 1].uname,
        face: cloned[nextIdx - 1].face,
        hasUpdate: false,
        isLive: cloned[nextIdx - 1].isLive,
        roomId: cloned[nextIdx - 1].roomId,
        liveTitle: cloned[nextIdx - 1].liveTitle
      };
      this.upList = cloned;
    }

    this.getUIContext().animateTo(Motion.flagshipParallax(), () => {
      this.slideForward = forward;
      this.selectedUpIdx = nextIdx;
      this.selectedMid = nextMid;
      this.setDynamicItems([]);
      this.feedPaneKey = 'dyn_' + nextMid + '_' + this.filterType + '_' + Date.now();
    });
    this.syncTopBarState();
    this.scroller.scrollEdge(Edge.Top);
    void this.loadFeed(true);
  }

  private openVideoCard(bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string): void {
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
      duration: 0,
      geoId: 'dyn_v_' + bvid
    };
    this.stack.pushPathByName('player', p);
  }

  private openBigImage(url: string, geoId: string): void {
    Haptics.tap();
    HeroTransition.openBigImage(this.getUIContext(), url, geoId, Tokens.rSm);
  }

  private toggleLike(item: DynamicFeedItem, idx: number): void {
    const nextLiked: boolean = !item.isLiked;
    Haptics.tap();
    void BiliUserApi.thumbDynamic(item.id, nextLiked).then((ok: boolean) => {
      if (ok) {
        const cloned: DynamicFeedItem[] = this.items.slice();
        if (idx >= 0 && idx < cloned.length) {
          const cur: DynamicFeedItem = cloned[idx];
          const updated: DynamicFeedItem = {
            id: cur.id,
            type: cur.type,
            authorMid: cur.authorMid,
            authorName: cur.authorName,
            authorFace: cur.authorFace,
            pubTime: cur.pubTime,
            pubAction: cur.pubAction,
            text: cur.text,
            images: cur.images,
            videoBvid: cur.videoBvid,
            videoAid: cur.videoAid,
            videoTitle: cur.videoTitle,
            videoCover: cur.videoCover,
            videoDurationText: cur.videoDurationText,
            videoPlayText: cur.videoPlayText,
            likeCount: Math.max(0, cur.likeCount + (nextLiked ? 1 : -1)),
            commentCount: cur.commentCount,
            forwardCount: cur.forwardCount,
            isLiked: nextLiked,
            commentOid: cur.commentOid,
            commentType: cur.commentType,
            origAuthorName: cur.origAuthorName,
            origText: cur.origText,
            origVideoBvid: cur.origVideoBvid,
            origVideoTitle: cur.origVideoTitle,
            origVideoCover: cur.origVideoCover,
            isGoods: cur.isGoods,
            isChargeOnly: cur.isChargeOnly,
            liveRoomId: cur.liveRoomId,
            liveTitle: cur.liveTitle,
            liveCover: cur.liveCover,
            liveArea: cur.liveArea,
            liveStatus: cur.liveStatus,
            reserve: cur.reserve,
            origReserve: cur.origReserve
          };
          cloned[idx] = updated;
          this.items = cloned;
          this.itemById.set(updated.id, updated);
          this.dynItemRev += 1;
        }
      } else {
        Toast.err('点赞操作失败');
      }
    });
  }

  private openDynamicDetail(item: DynamicFeedItem, focusComment: boolean = false): void {
    Haptics.tap();
    if (!focusComment && item.type === 'DYNAMIC_TYPE_ARTICLE' && item.id !== '') {
      const ap: ArticleDetailRouteParam = {
        id: item.id,
        isOpus: true,
        title: item.videoTitle !== '' ? item.videoTitle : item.text.substring(0, 36),
        cover: item.images.length > 0 ? item.images[0] : '',
        authorName: item.authorName,
        authorMid: item.authorMid
      };
      this.stack.pushPathByName('article_detail', ap);
      return;
    }
    const p: DynamicDetailRouteParam = { item: item, focusComment: focusComment };
    this.stack.pushPathByName('dynamic_detail', p);
  }

  private openCommentDrawer(item: DynamicFeedItem): void {
    this.openDynamicDetail(item, true);
  }

  private isDynTabUpComment(c: CommentItem): boolean {
    if (c.isUpOwner) {
      return true;
    }
    return this.commentTarget !== null && this.commentTarget.authorMid > 0 && c.mid > 0 && c.mid === this.commentTarget.authorMid;
  }

  private onGlobalSettingsRev(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const nextDynSig: string = this.computeDynFilterSig(cfg);
    if (nextDynSig !== this.lastDynFilterSig) {
      this.lastDynFilterSig = nextDynSig;
      if (this.loggedIn) {
        void this.loadFeed(true);
      }
    }
    const prevMode: string = this.lastAiFilterMode;
    const nextSig: string = AiCommentGuard.configSignature(cfg);
    if (nextSig === this.lastAiConfigSig) {
      return;
    }
    this.lastAiFilterMode = cfg.aiCommentFilterMode;
    this.lastAiConfigSig = nextSig;
    this.unfoldedAiCommentIds = [];
    if (prevMode === 'hide' && this.commentTarget !== null) {
      this.reloadDynComments(this.commentTarget);
      return;
    }
    if (this.comments.length > 0) {
      const upMid: number = this.commentTarget !== null ? this.commentTarget.authorMid : 0;
      this.comments = HomeFilterEngine.reapplyCommentFilter(this.comments, upMid, false);
      this.scheduleDynTabAvatarScan(this.comments, upMid, true);
    }
  }

  private isAiUnfolded(rpid: string): boolean {
    return this.unfoldedAiCommentIds.indexOf(rpid) >= 0;
  }

  private unfoldAiComment(rpid: string): void {
    if (this.unfoldedAiCommentIds.indexOf(rpid) < 0) {
      this.unfoldedAiCommentIds = this.unfoldedAiCommentIds.concat([rpid]);
    }
  }

  private isAiFolded(c: CommentItem): boolean {
    return AiCommentGuard.shouldFold(c, this.aiCommentFilterMode, this.aiCommentThreshold, this.isAiUnfolded(c.rpid));
  }

  private blockDynTabAiCommentUser(c: CommentItem): void {
    if (c.mid <= 0) {
      return;
    }
    PrefsStore.addLocalBlockedUp(c.mid, c.uname);
    if (this.commentTarget !== null) {
      const oid: string = this.commentTarget.commentOid !== '' ? this.commentTarget.commentOid : this.commentTarget.id;
      const ctype: number = this.commentTarget.commentType > 0 ? this.commentTarget.commentType : 17;
      AiCommentGuard.notifyBlockedMidsInScope(oid, ctype, [c.mid]);
    }
    this.comments = AiCommentGuard.removeMidFromList(this.comments, c.mid);
    Toast.ok('已拉黑该用户并移除评论');
  }

  private batchBlockDynTabAiMids(mids: number[]): void {
    if (mids.length === 0) {
      return;
    }
    this.comments = AiCommentGuard.removeMidsFromList(this.comments, mids);
  }

  private scheduleDynTabAvatarScan(list: CommentItem[], upMid: number, resetScope: boolean): void {
    AiCommentGuard.scheduleGreyZoneScan(
      this.aiCmtScopeKey,
      list,
      upMid,
      (rpid: string, newScore: number, newReason: string, mode: string) => {
        if (this.pageDisposed) {
          return;
        }
        const next: CommentItem[] | null = AiCommentGuard.applyAvatarHitToList(
          this.comments, rpid, newScore, newReason, mode
        );
        if (next !== null) {
          this.comments = next;
        }
      },
      resetScope
    );
  }

  private reloadDynComments(item: DynamicFeedItem): void {
    this.commentsLoading = true;
    this.unfoldedAiCommentIds = [];
    AiCommentGuard.invalidateScope(this.aiCmtScopeKey);
    void BiliVideoApi.fetchComments(item.commentOid, item.commentType, 1, this.commentSortMode, item.authorMid).then((list: CommentItem[]) => {
      if (this.pageDisposed) {
        return;
      }
      this.comments = list;
      this.commentsLoading = false;
      this.scheduleDynTabAvatarScan(list, item.authorMid, true);
    });
  }

  private openComposeSheet(repostTarget: DynamicFeedItem | null): void {
    Haptics.tap();
    this.composeRepostTarget = repostTarget;
    this.composeDraft = '';
    this.composePics = [];
    this.composeUploading = false;
    this.composeEmoteOpen = false;
    this.composeSending = false;
    this.composeSheetOpen = true;
  }

  private async pickComposeImages(): Promise<void> {
    if (this.composeUploading || this.composePics.length >= 9) {
      return;
    }
    try {
      const opts: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
      opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      opts.maxSelectNumber = Math.max(1, 9 - this.composePics.length);
      const picker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const res: photoAccessHelper.PhotoSelectResult = await picker.select(opts);
      if (res.photoUris === undefined || res.photoUris.length === 0) {
        return;
      }
      this.composeUploading = true;
      const next: UploadedDynPic[] = this.composePics.slice();
      for (let i = 0; i < res.photoUris.length; i++) {
        const up: UploadedDynPic | null = await BiliUserApi.uploadDynamicImage(res.photoUris[i]);
        if (up !== null) {
          next.push(up);
        }
      }
      this.composePics = next;
      this.composeUploading = false;
      if (next.length > 0) {
        Haptics.success();
        Toast.ok('图片已上传（' + next.length + '/9）');
      } else {
        Toast.err('图片上传失败，请检查登录态或网络');
      }
    } catch (_e) {
      this.composeUploading = false;
    }
  }

  private submitCompose(): void {
    if (this.composeSending || this.composeUploading) {
      return;
    }
    const text: string = this.composeDraft.trim();
    if (this.composeRepostTarget === null && text === '' && this.composePics.length === 0) {
      Toast.info('请先输入动态内容或选择图片');
      return;
    }
    this.composeSending = true;
    Haptics.confirm();
    const task: Promise<boolean> = this.composeRepostTarget !== null
      ? BiliUserApi.repostDynamic(this.composeRepostTarget.id, text)
      : (this.composePics.length > 0
        ? BiliUserApi.createRichDynamic(text, this.composePics)
        : BiliUserApi.createTextDynamic(text));
    void task.then((ok: boolean) => {
      this.composeSending = false;
      if (ok) {
        Haptics.success();
        Toast.ok(this.composeRepostTarget !== null ? '转发成功' : '动态已发布');
        this.composeSheetOpen = false;
        this.composeDraft = '';
        this.composePics = [];
        this.composeEmoteOpen = false;
        this.composeRepostTarget = null;
        void this.loadFeed(true);
      } else {
        Toast.err(this.composeRepostTarget !== null ? '转发失败，请检查登录状态' : '发布失败，请检查登录状态');
      }
    });
  }

  private handleDeleteDynamic(item: DynamicFeedItem): void {
    Haptics.warn();
    void BiliUserApi.deleteDynamic(item.id).then((ok: boolean) => {
      if (ok) {
        this.setDynamicItems(this.items.filter((d: DynamicFeedItem) => d.id !== item.id));
        Toast.ok('已删除该条动态');
      } else {
        Toast.err('删除失败');
      }
    });
  }

  private async pickDynCommentPics(): Promise<void> {
    if (this.commentUploading) {
      return;
    }
    const next: UploadedDynPic[] | null = await pickAndUploadCommentPics(
      this.commentPics,
      9,
      (u: boolean) => { this.commentUploading = u; }
    );
    if (next !== null) {
      this.commentPics = next;
    }
  }

  private submitDynComment(): void {
    if (this.commentTarget === null) {
      return;
    }
    const msg: string = this.commentDraft.trim();
    if (msg === '' && this.commentPics.length === 0) {
      return;
    }
    if (this.commentUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const target: DynamicFeedItem = this.commentTarget;
    const pics: UploadedDynPic[] = this.commentPics.slice();
    Haptics.confirm();
    void BiliVideoApi.postComment(target.commentOid, target.commentType, msg, '', '', pics).then((ok: boolean) => {
      if (ok) {
        this.commentDraft = '';
        this.commentPics = [];
        Toast.ok(pics.length > 0 ? '带图评论已发送' : '评论已发送');
        this.reloadDynComments(target);
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '发送评论失败');
      }
    });
  }

  @Builder
  composeSheetBuilder() {
    Column({ space: 12 }) {
      Row() {
        Text(this.composeRepostTarget !== null ? '转发动态' : '发布新动态')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Text(this.composeSending ? '发送中...' : '发布')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 16, right: 16, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .opacity(this.composeSending ? 0.6 : 1)
          .onClick(() => {
            this.submitCompose();
          })
      }
      .width('100%')

      if (this.composeRepostTarget !== null) {
        Column({ space: 4 }) {
          Text('@' + this.composeRepostTarget.authorName)
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
          Text(this.composeRepostTarget.text !== '' ? this.composeRepostTarget.text : this.composeRepostTarget.videoTitle)
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .padding(10)
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface2)
        .alignItems(HorizontalAlign.Start)
      }

      TextArea({
        text: this.composeDraft,
        placeholder: this.composeRepostTarget !== null ? '说说你的看法（可选）...' : '分享此刻的想法、图片或日常...'
      })
        .width('100%')
        .height(120)
        .fontSize(Tokens.fsBody)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .onChange((v: string) => {
          this.composeDraft = v;
        })

      // 已上传图片预览条（支持点击移除）
      if (this.composeRepostTarget === null && this.composePics.length > 0) {
        Scroll() {
          Row({ space: 8 }) {
            ForEach(this.composePics, (pic: UploadedDynPic, idx: number) => {
              Stack({ alignContent: Alignment.TopEnd }) {
                Image(pic.imgSrc)
                  .width(68)
                  .height(68)
                  .borderRadius(8)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(Tokens.surface2)
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.xmark')).fontSize(10).fontColor(['#FFFFFF'])
                }
                .width(18)
                .height(18)
                .borderRadius(9)
                .backgroundColor('#99000000')
                .margin({ top: 3, right: 3 })
                .onClick(() => {
                  Haptics.soft();
                  const next: UploadedDynPic[] = this.composePics.slice();
                  next.splice(idx, 1);
                  this.composePics = next;
                })
              }
            }, (pic: UploadedDynPic, idx: number) => pic.imgSrc + '_' + idx)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
      }

      // 工具栏：选择图片上传 + B 站表情面板
      Row({ space: 10 }) {
        if (this.composeRepostTarget === null) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.picture_on_square'))
              .fontSize(15)
              .fontColor([Tokens.accent])
            Text(this.composeUploading ? '上传中...' : ('加图片 (' + this.composePics.length + '/9)'))
              .fontSize(12)
              .fontColor(Tokens.accent)
          }
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .onClick(() => { void this.pickComposeImages(); })
        }

        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.face_smiling'))
            .fontSize(15)
            .fontColor([this.composeEmoteOpen ? Tokens.accent : Tokens.dim])
          Text('表情')
            .fontSize(12)
            .fontColor(this.composeEmoteOpen ? Tokens.accent : Tokens.dim)
        }
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.composeEmoteOpen ? Tokens.accentSoft : Tokens.surface2)
        .onClick(() => {
          Haptics.tick();
          this.composeEmoteOpen = !this.composeEmoteOpen;
        })
      }
      .width('100%')

      if (this.composeEmoteOpen) {
        EmotePickerBar({
          onPick: (tok: string) => {
            this.composeDraft = this.composeDraft + tok;
          }
        })
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 26 })
  }

  @Builder
  commentSheetBuilder() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('动态评论')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Row({ space: 6 }) {
          Text('按热度')
            .fontSize(Tokens.fsCaption)
            .fontWeight(this.commentSortMode === 3 ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.commentSortMode === 3 ? Tokens.accent : Tokens.dim2)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.commentSortMode === 3 ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              if (this.commentSortMode !== 3 && this.commentTarget !== null) {
                Haptics.tick();
                this.commentSortMode = 3;
                this.reloadDynComments(this.commentTarget);
              }
            })
          Text('按时间')
            .fontSize(Tokens.fsCaption)
            .fontWeight(this.commentSortMode === 2 ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.commentSortMode === 2 ? Tokens.accent : Tokens.dim2)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.commentSortMode === 2 ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              if (this.commentSortMode !== 2 && this.commentTarget !== null) {
                Haptics.tick();
                this.commentSortMode = 2;
                this.reloadDynComments(this.commentTarget);
              }
            })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 6 })

      if (this.commentTarget !== null) {
        Row() {
          DafeiyuCommentBanner({
            oid: this.commentTarget.commentOid !== '' ? this.commentTarget.commentOid : this.commentTarget.id,
            commentType: this.commentTarget.commentType > 0 ? this.commentTarget.commentType : 17,
            inSheet: true,
            compact: true,
            onBatchBlock: (mids: number[]) => { this.batchBlockDynTabAiMids(mids); },
            onOpenFullSettings: () => {
              this.commentSheetOpen = false;
              this.stack.pushPathByName('settings_dafeiyu', null);
            }
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 4, bottom: 2 })
      }

      if (this.commentsLoading) {
        Column() {
          LoadingProgress().width(28).height(28).color(Tokens.accent)
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.comments.length === 0) {
        Column() {
          Text('暂无评论，来抢个沙发')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim2)
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 10 }) {
          ForEach(this.comments, (c: CommentItem) => {
            ListItem() {
              if (this.isAiFolded(c)) {
                Row() {
                  AiCommentFoldBar({
                    reason: c.aiBotReason ?? '',
                    score: c.aiBotScore ?? 0,
                    isRuleHit: c.aiBotRuleHit === true,
                    canBlock: c.mid > 0,
                    onExpand: () => { this.unfoldAiComment(c.rpid); },
                    onBlock: () => { this.blockDynTabAiCommentUser(c); }
                  })
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 2, bottom: 2 })
              } else {
              Row({ space: 10 }) {
                Image(c.avatar)
                  .width(34)
                  .height(34)
                  .borderRadius(17)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(Tokens.surface2)
                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                      Text(c.uname)
                        .fontSize(Tokens.fsCaption)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.dim)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .flexShrink(1)
                      if (this.isDynTabUpComment(c)) {
                        Text('UP')
                          .fontSize(9.5)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                          .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                          .borderRadius(4)
                          .backgroundColor(Tokens.accent)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                      if (c.level > 0) {
                        Text('LV' + c.level)
                          .fontSize(9)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(Tokens.levelBg)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                      if (c.isTop) {
                        Text('置顶')
                          .fontSize(9.5)
                          .fontColor(Tokens.accent)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(Tokens.accentSoft)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                      if (c.upLiked === true) {
                        Text('UP赞过')
                          .fontSize(9.5)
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
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                      .flexShrink(0)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  RichEmoteText({
                    content: c.content,
                    fontSizeVal: Tokens.fsBody,
                    fontColorVal: Tokens.fg,
                    lineHeightVal: 20
                  })
                  if (c.images !== undefined && c.images.length > 0) {
                    CommentImageStrip({
                      images: c.images,
                      thumbSize: 72,
                      keyPrefix: 'dtab_ci_' + c.rpid
                    })
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
              .padding({ left: 16, right: 16, top: 4, bottom: 4 })
              }
            }
          }, (c: CommentItem) => c.rpid + '_' + (this.isDynTabUpComment(c) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + '_' + (this.isAiFolded(c) ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? '')) : 'an'))
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
      }

      Column({ space: 8 }) {
        CommentPicStrip({
          pics: this.commentPics,
          uploading: this.commentUploading,
          onRemove: (idx: number) => {
            const next: UploadedDynPic[] = this.commentPics.slice();
            next.splice(idx, 1);
            this.commentPics = next;
          },
          onAddMore: () => {
            void this.pickDynCommentPics();
          }
        })
        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.picture_on_square'))
              .fontSize(17)
              .fontColor([(this.commentPics.length > 0 || this.commentUploading) ? Tokens.accent : Tokens.dim])
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .backgroundColor(this.commentPics.length > 0 ? Tokens.accentSoft : Tokens.surface2)
          .onClick(() => {
            Haptics.tap();
            void this.pickDynCommentPics();
          })

          TextInput({ text: this.commentDraft, placeholder: '发一条友善的评论...' })
            .layoutWeight(1)
            .height(38)
            .fontSize(Tokens.fsBody)
            .fontColor(Tokens.fg)
            .placeholderColor(Tokens.dim2)
            .backgroundColor(Tokens.surface2)
            .borderRadius(Tokens.rPill)
            .padding({ left: 14, right: 14 })
            .onChange((v: string) => {
              this.commentDraft = v;
            })
            .onSubmit(() => {
              this.submitDynComment();
            })

          Text('发送')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accentInk)
            .padding({ left: 14, right: 14, top: 9, bottom: 9 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
            .onClick(() => {
              this.submitDynComment();
            })
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 6, bottom: 16 })
    }
    .width('100%')
    .height('100%')
  }

  private openAuthorSpace(item: DynamicFeedItem): void {
    if (item.authorMid > 0) {
      Haptics.tap();
      const p: UpSpaceRouteParam = { mid: item.authorMid, name: item.authorName, face: item.authorFace };
      this.stack.pushPathByName('up_space', p);
    }
  }

  @Builder
  masonryColumn(colIdx: number) {
    Column({ space: DynamicLayoutCalc.rowGap(this.layoutMode, this.cardWidthVp) }) {
      ForEach(
        this.columnBuckets.length > colIdx ? this.columnBuckets[colIdx] : [],
        (entry: DynBucketEntry) => {
          DynamicFeedCard({
            itemId: entry.item.id,
            seedItem: entry.item,
            lookupItem: (id: string) => this.lookupItemById(id),
            lookupIndex: (id: string) => this.lookupIndexById(id),
            onOpenDetail: (d: DynamicFeedItem, focusComment: boolean) => {
              this.openDynamicDetail(d, focusComment);
            },
            onOpenAuthor: (d: DynamicFeedItem) => {
              this.openAuthorSpace(d);
            },
            onOpenVideo: (bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
              this.openVideoCard(bvid, aid, title, cover, upName, upMid, upFace);
            },
            onOpenLive: (roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
              this.openLiveRoom(roomId, title, cover, upName, upMid, upFace);
            },
            onOpenImage: (url: string, geoId: string) => {
              this.openBigImage(url, geoId);
            },
            onToggleLike: (d: DynamicFeedItem, idx: number) => {
              this.toggleLike(d, idx);
            },
            onOpenRepost: (d: DynamicFeedItem) => {
              this.openComposeSheet(d);
            },
            onDelete: (d: DynamicFeedItem) => {
              this.handleDeleteDynamic(d);
            }
          })
        },
        (entry: DynBucketEntry) => entry.item.id
      )
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (!this.loggedIn) {
        Column() {
          Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false) + 12)
          EmptyStateView({
            symbol: $r('sys.symbol.bolt_fill'),
            title: '登录后查看动态',
            desc: '',
            actionLabel: '去登录',
            onAction: () => {
              this.stack.pushPathByName('login', null);
            }
          })
        }
        .width('100%')
        .height('100%')
      } else {
        Refresh({ refreshing: $$this.refreshing }) {
          Scroll(this.scroller) {
            Column({ space: 12 }) {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

              // 顶部关注开播直播横滑栏（点击直达关注 UP 的直播间）
              if (this.dynShowUpBar && this.liveUps.length > 0) {
                Column({ space: 6 }) {
                  Row({ space: 6 }) {
                    Row()
                      .width(7)
                      .height(7)
                      .borderRadius(3.5)
                      .backgroundColor(Tokens.accent)
                    Text('正在直播 (' + this.liveUps.length + ')')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                    Blank()
                    Text('全部关注直播 >')
                      .fontSize(11.5)
                      .fontColor(Tokens.accent)
                      .onClick(() => {
                        Haptics.tap();
                        AppStorage.setOrCreate('homeActiveTab', 'live');
                        AppStorage.setOrCreate('homeLiveAreaId', -1);
                        this.shellTab = 0;
                      })
                  }
                  .width('100%')
                  .padding({ left: Tokens.pagePad, right: Tokens.pagePad })

                  Scroll() {
                    Row({ space: 10 }) {
                      ForEach(this.liveUps, (lu: DynamicLiveUpItem) => {
                        Row({ space: 9 }) {
                          Stack({ alignContent: Alignment.Bottom }) {
                            Image(lu.face)
                              .width(42)
                              .height(42)
                              .borderRadius(21)
                              .objectFit(ImageFit.Cover)
                              .backgroundColor(Tokens.surface2)
                              .border({ width: 2, color: Tokens.accent })
                            Text('直播')
                              .fontSize(8.5)
                              .fontWeight(FontWeight.Bold)
                              .fontColor('#FFFFFF')
                              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                              .borderRadius(Tokens.rPill)
                              .backgroundColor(Tokens.accent)
                              .offset({ y: 3 })
                          }
                          .width(42)
                          .height(46)

                          Column({ space: 2 }) {
                            Text(this.upRemarkRev >= 0 ? PrefsStore.formatUpName(lu.mid, lu.uname) : lu.uname)
                              .fontSize(Tokens.fsCaption)
                              .fontWeight(FontWeight.Bold)
                              .fontColor(Tokens.fg)
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                            if (lu.title !== '') {
                              Text(lu.title)
                                .fontSize(11)
                                .fontColor(Tokens.dim)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                            }
                          }
                          .alignItems(HorizontalAlign.Start)
                          .constraintSize({ maxWidth: 132 })
                        }
                        .padding({ left: 10, right: 12, top: 7, bottom: 7 })
                        .borderRadius(Tokens.rMd)
                        .backgroundColor(Mat.cardBg(this.hdsOn))
                        .border(Mat.cardBorder(this.hdsOn))
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                        .onClick(() => {
                          HeroTransition.clearPendingPlayerSource();
                          this.openLiveRoom(lu.roomId, lu.title, lu.cover, lu.uname, lu.mid, lu.face);
                        })
                      }, (lu: DynamicLiveUpItem) => 'dlive_' + lu.roomId)
                    }
                    .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 2, bottom: 2 })
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .align(Alignment.Start)
                  .scrollBar(BarState.Off)
                  .width('100%')
                }
                .width('100%')
              }

              // 顶部关注 UP 主横滑栏（受「动态评论 / 显示 UP 列表」控制）
              if (this.dynShowUpBar && this.upList.length > 0) {
                Scroll(this.upScroller) {
                  Row({ space: 14 }) {
                    // 全部按钮
                    Column({ space: 5 }) {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.wand_and_stars'))
                          .fontSize(20)
                          .fontColor([this.selectedUpIdx === 0 ? Tokens.accentInk : Tokens.accent])
                      }
                      .width(48)
                      .height(48)
                      .borderRadius(24)
                      .backgroundColor(this.selectedUpIdx === 0 ? Tokens.accent : Tokens.accentSoft)
                      .border({ width: this.selectedUpIdx === 0 ? 2 : 0, color: Tokens.accent })

                      Text('全部')
                        .fontSize(11.5)
                        .fontWeight(this.selectedUpIdx === 0 ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(this.selectedUpIdx === 0 ? Tokens.accent : Tokens.dim)
                    }
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                    .onClick(() => {
                      this.selectUpIndex(0);
                    })

                    ForEach(this.upList, (up: DynamicUpItem, i: number) => {
                      Column({ space: 5 }) {
                        Stack({ alignContent: Alignment.TopEnd }) {
                          Image(up.face)
                            .width(48)
                            .height(48)
                            .borderRadius(24)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(Tokens.surface2)
                            .border({
                              width: this.selectedUpIdx === i + 1 ? 2.2 : 0,
                              color: Tokens.accent
                            })

                          if (up.hasUpdate) {
                            Row()
                              .width(10)
                              .height(10)
                              .borderRadius(5)
                              .backgroundColor(Tokens.accent)
                              .border({ width: 1.5, color: Tokens.bg })
                          }
                        }
                        .width(48)
                        .height(48)

                        Text(this.upRemarkRev >= 0 ? PrefsStore.formatUpName(up.mid, up.uname) : up.uname)
                          .fontSize(11.5)
                          .fontWeight(this.selectedUpIdx === i + 1 ? FontWeight.Bold : FontWeight.Normal)
                          .fontColor(this.selectedUpIdx === i + 1 ? Tokens.accent : Tokens.dim)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width(56)
                          .textAlign(TextAlign.Center)
                      }
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        this.selectUpIndex(i + 1);
                      })
                    }, (up: DynamicUpItem) => String(up.mid))
                  }
                  .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 4, bottom: 4 })
                }
                .scrollable(ScrollDirection.Horizontal)
                .align(Alignment.Start)
                .scrollBar(BarState.Off)
                .width('100%')
              }

              // 带方向性弹簧视差过渡的动态流主体（支持左右滑手势直接切换 UP 主！）
              ForEach([this.feedPaneKey], (_key: string) => {
                Column({ space: 10 }) {
                  if (this.loading && this.items.length === 0) {
                    Column({ space: 10 }) {
                      LoadingProgress().width(30).height(30).color(Tokens.accent)
                      Text('正在加载动态...').fontSize(Tokens.fsCaption).fontColor(Tokens.dim2)
                    }
                    .width('100%')
                    .padding({ top: 80, bottom: 80 })
                    .alignItems(HorizontalAlign.Center)
                  } else if (this.items.length === 0) {
                    EmptyStateView({
                      symbol: $r('sys.symbol.bolt'),
                      title: '暂时没有动态',
                      desc: this.errorMsg,
                      actionLabel: '重新加载',
                      onAction: () => {
                        void this.initLoad();
                      }
                    })
                  } else {
                    Column() {
                      Row({ space: DynamicLayoutCalc.colGap(this.layoutMode, this.cardWidthVp) }) {
                        this.masonryColumn(0)
                        if (this.resolvedCols >= 2) {
                          this.masonryColumn(1)
                        }
                        if (this.resolvedCols >= 3) {
                          this.masonryColumn(2)
                        }
                        if (this.resolvedCols >= 4) {
                          this.masonryColumn(3)
                        }
                        if (this.resolvedCols >= 5) {
                          this.masonryColumn(4)
                        }
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Top)
                    }
                    .width('100%')
                    .constraintSize(
                      this.layoutMode === 'large' && DynamicLayoutCalc.largeReadingMaxWidth(this.winWidthVp) > 0
                        ? { maxWidth: DynamicLayoutCalc.largeReadingMaxWidth(this.winWidthVp) }
                        : {}
                    )

                    if (this.hasMore) {
                      Row({ space: 8 }) {
                        if (this.loadingMore) {
                          LoadingProgress().width(18).height(18).color(Tokens.accent)
                          Text('正在加载更多...').fontSize(Tokens.fsCaption).fontColor(Tokens.dim2)
                        } else {
                          Text('加载更多动态')
                            .fontSize(Tokens.fsCaption)
                            .fontColor(Tokens.dim2)
                            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor(Tokens.surface2)
                            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                            .onClick(() => {
                              Haptics.tap();
                              void this.loadFeed(false);
                            })
                        }
                      }
                      .width('100%')
                      .justifyContent(FlexAlign.Center)
                      .padding({ top: 6 })
                    }
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Center)
                .padding({ left: Tokens.pagePad, right: Tokens.pagePad })
                .transition(Motion.horizontalSlide(this.slideForward, this.motionMode))
              }, (k: string) => k)

              Blank().height(this.bottomInset + Tokens.dockReserve + 18)
            }
            .width('100%')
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
          })
          .onScrollEdge((edge: Edge) => {
            if (edge === Edge.Bottom && this.hasMore && !this.loading && !this.loadingMore && this.items.length > 0) {
              void this.loadFeed(false);
            }
          })
          .gesture(
            SwipeGesture({ direction: SwipeDirection.Horizontal, speed: 120 })
              .onAction((event: GestureEvent) => {
                if (this.upList.length === 0) {
                  return;
                }
                // 左滑切下一个 UP，右滑切上一个 UP
                if (event.angle < -120 || event.angle > 120) {
                  this.selectUpIndex(this.selectedUpIdx + 1);
                } else if (event.angle > -60 && event.angle < 60) {
                  this.selectUpIndex(this.selectedUpIdx - 1);
                }
              })
          )
        }
        .onRefreshing(() => {
          Haptics.soft();
          void this.refreshPortalAndFeed();
        })
        .width('100%')
        .height('100%')
      }

      // 独立 0x0 锚点挂载动态评论半模态
      Row()
        .width(0)
        .height(0)
        .bindSheet(
          $$this.commentSheetOpen,
          this.commentSheetBuilder(),
          Mat.sheetOpts(this.hdsOn, '68%', () => {
            this.commentSheetOpen = false;
          })
        )

      // 独立 0x0 锚点挂载发动态 / 转发半模态
      Row()
        .width(0)
        .height(0)
        .bindSheet(
          $$this.composeSheetOpen,
          this.composeSheetBuilder(),
          Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.composeSheetOpen = false;
          })
        )
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Tokens.bg)
  }
}
