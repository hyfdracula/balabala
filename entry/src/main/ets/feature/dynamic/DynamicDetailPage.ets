import { CommonModifier } from '@kit.ArkUI';
import { isCompactHeight, isCompactWidth, isSquareOrWideScreen, resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import { AiCommentTagBadge, AiContentLabel, AiContentNoticeBanner, ContentNoticeKind } from '../../common/AiContentLabel';
import { AppCtx } from '../../common/AppCtx';
import { ChargeContentLabel, ChargeCoverBadge, ChargeInlineBadge } from '../../common/ChargeContentLabel';
import { BiliLinkNavigator } from '../../common/BiliLinkNavigator';
import { DafeiyuCommentBanner } from '../../common/DafeiyuCommentBanner';
import { EmptyStateView, FloatingBarSpec, SubPageHeader } from '../../common/Chrome';
import { CommentImageStrip, CommentPicStrip, pickAndUploadCommentPics } from '../../common/CommentPicHelper';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { GLASS_STRENGTH_DEFAULT, Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import { EmotePickerBar, RichEmoteText } from '../../common/RichEmoteText';
import { SafeArea } from '../../common/SafeArea';
import { SmartGrip } from '../../common/SmartGrip';
import { SubReplyRootBlock } from '../../common/SubReplyRootBlock';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  ArticleDetailRouteParam,
  CommentItem,
  CommentJumpLink,
  CommentJumpTarget,
  DynamicDetailRouteParam,
  DynamicFeedItem,
  DynamicQaJumpInfo,
  PlayerRouteParam,
  UpSpaceRouteParam,
  UploadedDynPic,
  VideoCardItem
} from '../../common/Types';
import { BiliUserApi } from '../../core/api/BiliUserApi';
import { BiliVideoApi, CommentThreadResult } from '../../core/api/BiliVideoApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { VideoCoverMoreButton } from '../home/VideoCardView';
import { VideoDetailPreview } from '../home/VideoDetailPreviewHost';
import { DynamicUpowerQaCard } from './DynamicQaCard';
import { DynamicReserveCard } from './DynamicReserveCard';

/**
 * 动态详情页（完整对齐 PiliPlus 动态详情）：
 * - 展示完整未截断动态正文、全部高清图片（一镜到底看大图）、关联视频卡片与转发原动态；
 * - 支持点赞、转发、删除（本人动态）、复制正文与作者空间直达；
 * - 内置完整评论区（按热度 / 按时间切换、评论带图查看、点赞/点踩、楼中楼详情抽屉与发评论）。
 */
@Component
export struct DynamicDetailPage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: DynamicDetailRouteParam = {
    item: {
      id: '', type: '', authorMid: 0, authorName: '', authorFace: '', pubTime: '', pubAction: '',
      text: '', images: [], videoBvid: '', videoAid: 0, videoTitle: '', videoCover: '',
      videoDurationText: '', videoPlayText: '', likeCount: 0, commentCount: 0, forwardCount: 0,
      isLiked: false, commentOid: '', commentType: 17, origAuthorName: '', origText: '',
      origVideoBvid: '', origVideoTitle: '', origVideoCover: ''
    }
  };
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('smartGripOn') smartGripOn: boolean = false;
  @StorageLink('smartGripSide') smartGripSide: string = 'right';
  @StorageLink('settingsRev') @Watch('onGlobalSettingsRev') settingsRev: number = 0;
  @StorageLink('aiCommentFilterMode') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('aiCommentThreshold') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink('aiCommentAvatarScan') aiCommentAvatarScan: boolean = PrefsStore.settings().aiCommentAvatarScan;
  @StorageLink('showAiContentLabel') showAiContentLabel: boolean = true;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;
  @StorageLink('commentEnterToSend') commentEnterToSend: boolean = PrefsStore.settings().commentEnterToSend;

  @State private dyn: DynamicFeedItem = this.param.item;
  @State private comments: CommentItem[] = [];
  @State private commentsLoading: boolean = true;
  @State private commentSortMode: number = 3; // 3=按热度 2=按时间
  @State private commentDraft: string = '';
  @State private commentPics: UploadedDynPic[] = [];
  @State private commentUploading: boolean = false;
  @State private replyToTarget: CommentItem | null = null;
  @State private commentComposeOpen: boolean = false;
  @State private commentEmoteOpen: boolean = false;

  // 楼中楼半模态
  @State private subSheetOpen: boolean = false;
  @State private subTarget: CommentItem | null = null;
  @State private subReplies: CommentItem[] = [];
  @State private subLoading: boolean = false;
  @State private subLoadingMore: boolean = false;
  @State private subHasMore: boolean = true;
  @State private subReplyTarget: CommentItem | null = null;
  @State private subReplyDraft: string = '';
  @State private subReplyPics: UploadedDynPic[] = [];
  @State private subReplyUploading: boolean = false;
  @State private subEmoteOpen: boolean = false;
  @State private expandedCommentIds: string[] = [];
  @State private unfoldedAiCommentIds: string[] = [];
  @State private subForceShowRoot: boolean = false;
  @State private highlightMainRpid: string = '';
  @State private highlightSubRpid: string = '';
  private pendingCommentJump: CommentJumpTarget | null = null;
  private subListScroller: Scroller = new Scroller();
  private subPage: number = 1;
  private commentReqSeq: number = 0;
  private pageDisposed: boolean = false;
  private lastAiFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  private lastAiConfigSig: string = AiCommentGuard.configSignature(PrefsStore.settings());
  private readonly aiMainScopeKey: string = 'dynd_main_' + String(Date.now());
  private readonly aiSubScopeKey: string = 'dynd_sub_' + String(Date.now());
  private readonly shortcutId: string = KeyboardShortcuts.allocId('dynd');
  private lastCommentLinkTapAt: number = 0;
  private lastVideoLongPressAt: number = 0;
  private readonly commentFabBarModifier: CommonModifier = new CommonModifier().clip(false);

  private commentFabSize(): number {
    return (this.winHeightVp > 100 && this.winHeightVp <= 460) ? 46 : 56;
  }

  // 转发动态半模态
  @State private repostSheetOpen: boolean = false;
  @State private repostDraft: string = '';

  private shouldShowDynNoticeBanner(): boolean {
    const k: ContentNoticeKind = AiContentLabel.classify(this.dyn.contentNotice, this.dyn.isAigc === true);
    if (k === 'none') {
      return false;
    }
    if ((k === 'ai_declared' || k === 'ai_suspected') && !this.showAiContentLabel) {
      return false;
    }
    return AiContentLabel.effectiveMessage(this.dyn.contentNotice, this.dyn.isAigc === true) !== '';
  }

  private hasVideoStat(raw: string | undefined): boolean {
    if (raw === undefined) {
      return false;
    }
    const s: string = raw.trim();
    return s !== '' && s !== '-' && s !== '0';
  }

  private dynVideoCard(): VideoCardItem {
    return {
      id: 'dyndet_' + this.dyn.id + '_' + this.dyn.videoBvid,
      bvid: this.dyn.videoBvid,
      aid: this.dyn.videoAid,
      cid: 0,
      title: this.dyn.videoTitle,
      cover: this.dyn.videoCover,
      ownerName: this.dyn.authorName,
      ownerMid: this.dyn.authorMid,
      ownerFace: this.dyn.authorFace,
      viewCount: 0,
      danmakuCount: 0,
      likeCount: 0,
      duration: 0,
      pubdate: 0,
      tname: '',
      badgeText: '',
      isLive: false,
      roomId: 0,
      progressSec: 0,
      isChargeOnly: this.chargeVideoRev >= 0 && ChargeContentLabel.isDynamicChargeOnly(this.dyn) ? true : undefined
    };
  }

  aboutToAppear(): void {
    SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg);
    this.commentSortMode = PrefsStore.settings().defaultCommentSort === 2 ? 2 : 3;
    this.dyn = this.param.item;
    if (this.param.commentJump !== undefined) {
      this.pendingCommentJump = this.param.commentJump;
      this.highlightMainRpid = this.param.commentJump.rootId !== ''
        ? this.param.commentJump.rootId
        : this.param.commentJump.targetRpid;
    }
    void this.loadFullDetailAndComments();
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
    AiCommentGuard.invalidateScope(this.aiMainScopeKey);
    AiCommentGuard.invalidateScope(this.aiSubScopeKey);
  }

  private onGlobalSettingsRev(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const prevMode: string = this.lastAiFilterMode;
    const nextSig: string = AiCommentGuard.configSignature(cfg);
    if (nextSig === this.lastAiConfigSig) {
      return;
    }
    this.lastAiFilterMode = cfg.aiCommentFilterMode;
    this.lastAiConfigSig = nextSig;
    this.unfoldedAiCommentIds = [];
    if (prevMode === 'hide') {
      void this.loadComments();
      if (this.subSheetOpen && this.subTarget !== null) {
        this.openSubReplies(this.subTarget);
      }
      return;
    }
    if (this.comments.length > 0) {
      this.comments = HomeFilterEngine.reapplyCommentFilter(this.comments, this.dyn.authorMid, false);
      this.scheduleMainAvatarScan(this.comments, true);
    }
    if (this.subReplies.length > 0) {
      this.subReplies = HomeFilterEngine.reapplyCommentFilter(this.subReplies, this.dyn.authorMid, true);
      this.scheduleSubAvatarScan(this.subReplies, true);
    }
  }

  private isAiUnfolded(key: string): boolean {
    return this.unfoldedAiCommentIds.indexOf(key) >= 0;
  }

  private unfoldAiComment(key: string): void {
    if (this.unfoldedAiCommentIds.indexOf(key) < 0) {
      this.unfoldedAiCommentIds = this.unfoldedAiCommentIds.concat([key]);
    }
  }

  private isAiFolded(c: CommentItem, key: string): boolean {
    return AiCommentGuard.shouldFold(c, this.aiCommentFilterMode, this.aiCommentThreshold, this.isAiUnfolded(key));
  }

  private blockDynAiCommentUser(c: CommentItem): void {
    if (c.mid <= 0) {
      return;
    }
    PrefsStore.addLocalBlockedUp(c.mid, c.uname);
    const oid: string = this.dyn.commentOid !== '' ? this.dyn.commentOid : this.dyn.id;
    const ctype: number = this.dyn.commentType > 0 ? this.dyn.commentType : 17;
    AiCommentGuard.notifyBlockedMidsInScope(oid, ctype, [c.mid]);
    this.comments = AiCommentGuard.removeMidFromList(this.comments, c.mid);
    this.subReplies = AiCommentGuard.removeMidFromList(this.subReplies, c.mid);
    Toast.ok('已拉黑该用户并移除评论');
  }

  private batchBlockDynAiMids(mids: number[]): void {
    if (mids.length === 0) {
      return;
    }
    this.comments = AiCommentGuard.removeMidsFromList(this.comments, mids);
    this.subReplies = AiCommentGuard.removeMidsFromList(this.subReplies, mids);
  }

  private scheduleMainAvatarScan(list: CommentItem[], resetScope: boolean): void {
    AiCommentGuard.scheduleGreyZoneScan(
      this.aiMainScopeKey,
      list,
      this.dyn.authorMid,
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

  private scheduleSubAvatarScan(list: CommentItem[], resetScope: boolean): void {
    AiCommentGuard.scheduleGreyZoneScan(
      this.aiSubScopeKey,
      list,
      this.dyn.authorMid,
      (rpid: string, newScore: number, newReason: string, mode: string) => {
        if (this.pageDisposed) {
          return;
        }
        const next: CommentItem[] | null = AiCommentGuard.applyAvatarHitToList(
          this.subReplies, rpid, newScore, newReason, mode
        );
        if (next !== null) {
          this.subReplies = next;
        }
      },
      resetScope,
      true
    );
  }

  private async loadFullDetailAndComments(): Promise<void> {
    if (this.dyn.id !== '') {
      const full: DynamicFeedItem | null = await BiliUserApi.fetchDynamicDetail(this.dyn.id);
      if (this.pageDisposed) {
        return;
      }
      if (full !== null) {
        const prev: DynamicFeedItem = this.dyn;
        this.dyn = {
          id: full.id !== '' ? full.id : prev.id,
          type: full.type !== '' ? full.type : prev.type,
          authorMid: full.isPgcAuthor === true ? 0 : (full.authorMid > 0 ? full.authorMid : prev.authorMid),
          authorName: full.authorName !== '' ? full.authorName : prev.authorName,
          authorFace: full.authorFace !== '' ? full.authorFace : prev.authorFace,
          pubTime: full.pubTime !== '' ? full.pubTime : prev.pubTime,
          pubAction: full.pubAction !== '' ? full.pubAction : prev.pubAction,
          text: full.text !== '' ? full.text : prev.text,
          images: full.images.length > 0 ? full.images : prev.images,
          videoBvid: full.videoBvid !== '' ? full.videoBvid : prev.videoBvid,
          videoAid: full.videoAid > 0 ? full.videoAid : prev.videoAid,
          videoTitle: full.videoTitle !== '' ? full.videoTitle : prev.videoTitle,
          videoCover: full.videoCover !== '' ? full.videoCover : prev.videoCover,
          videoDurationText: full.videoDurationText !== '' ? full.videoDurationText : prev.videoDurationText,
          videoPlayText: full.videoPlayText !== '' ? full.videoPlayText : prev.videoPlayText,
          videoDanmakuText: (full.videoDanmakuText !== undefined && full.videoDanmakuText !== '')
            ? full.videoDanmakuText
            : prev.videoDanmakuText,
          likeCount: Math.max(full.likeCount, prev.likeCount),
          commentCount: Math.max(full.commentCount, prev.commentCount),
          forwardCount: Math.max(full.forwardCount, prev.forwardCount),
          isLiked: full.isLiked || prev.isLiked,
          commentOid: full.commentOid !== '' ? full.commentOid : prev.commentOid,
          commentType: full.commentType > 0 ? full.commentType : prev.commentType,
          origAuthorName: full.origAuthorName !== '' ? full.origAuthorName : prev.origAuthorName,
          origText: full.origText !== '' ? full.origText : prev.origText,
          origVideoBvid: full.origVideoBvid !== '' ? full.origVideoBvid : prev.origVideoBvid,
          origVideoTitle: full.origVideoTitle !== '' ? full.origVideoTitle : prev.origVideoTitle,
          origVideoCover: full.origVideoCover !== '' ? full.origVideoCover : prev.origVideoCover,
          isGoods: full.isGoods ?? prev.isGoods,
          isChargeOnly: full.isChargeOnly ?? prev.isChargeOnly,
          liveRoomId: (full.liveRoomId ?? 0) > 0 ? full.liveRoomId : prev.liveRoomId,
          liveTitle: (full.liveTitle !== undefined && full.liveTitle !== '') ? full.liveTitle : prev.liveTitle,
          liveCover: (full.liveCover !== undefined && full.liveCover !== '') ? full.liveCover : prev.liveCover,
          liveArea: (full.liveArea !== undefined && full.liveArea !== '') ? full.liveArea : prev.liveArea,
          liveStatus: full.liveStatus ?? prev.liveStatus,
          reserve: full.reserve !== undefined ? full.reserve : prev.reserve,
          origReserve: full.origReserve !== undefined ? full.origReserve : prev.origReserve,
          origItem: full.origItem !== undefined ? full.origItem : prev.origItem,
          contentNotice: (full.contentNotice !== undefined && full.contentNotice !== '')
            ? full.contentNotice
            : prev.contentNotice,
          contentNoticeLink: (full.contentNoticeLink !== undefined && full.contentNoticeLink !== '')
            ? full.contentNoticeLink
            : prev.contentNoticeLink,
          isAigc: (full.isAigc === true || prev.isAigc === true) ? true : undefined,
          jumpLinks: (full.jumpLinks !== undefined && full.jumpLinks.length > 0) ? full.jumpLinks : prev.jumpLinks,
          upowerQa: full.upowerQa !== undefined ? full.upowerQa : prev.upowerQa,
          pgcSeasonId: (full.pgcSeasonId ?? 0) > 0 ? full.pgcSeasonId : prev.pgcSeasonId,
          pgcEpId: (full.pgcEpId ?? 0) > 0 ? full.pgcEpId : prev.pgcEpId,
          pgcTitle: (full.pgcTitle !== undefined && full.pgcTitle !== '') ? full.pgcTitle : prev.pgcTitle,
          pgcCover: (full.pgcCover !== undefined && full.pgcCover !== '') ? full.pgcCover : prev.pgcCover,
          pgcBadge: (full.pgcBadge !== undefined && full.pgcBadge !== '') ? full.pgcBadge : prev.pgcBadge,
          pgcJumpUrl: (full.pgcJumpUrl !== undefined && full.pgcJumpUrl !== '') ? full.pgcJumpUrl : prev.pgcJumpUrl,
          isPgcAuthor: (full.isPgcAuthor === true || prev.isPgcAuthor === true) ? true : undefined
        };
      }
    }
    await this.loadComments();
  }

  private isDynUpComment(c: CommentItem): boolean {
    if (c.isUpOwner) {
      return true;
    }
    return this.dyn.authorMid > 0 && c.mid > 0 && c.mid === this.dyn.authorMid;
  }

  private async loadComments(): Promise<void> {
    const oid: string = this.dyn.commentOid !== '' ? this.dyn.commentOid : this.dyn.id;
    const ctype: number = this.dyn.commentType > 0 ? this.dyn.commentType : 17;
    if (oid === '') {
      this.commentsLoading = false;
      if (this.pendingCommentJump !== null) {
        void this.consumePendingCommentJump('', ctype);
      }
      return;
    }
    const reqSeq: number = ++this.commentReqSeq;
    const reqSort: number = this.commentSortMode;
    this.commentsLoading = true;
    this.unfoldedAiCommentIds = [];
    AiCommentGuard.invalidateScope(this.aiMainScopeKey);
    const seekRpid: string = this.pendingCommentJump !== null
      ? (this.pendingCommentJump.targetRpid !== '' ? this.pendingCommentJump.targetRpid : this.pendingCommentJump.rootId)
      : '';
    const list: CommentItem[] = await BiliVideoApi.fetchComments(oid, ctype, 1, reqSort, this.dyn.authorMid, undefined, seekRpid);
    if (this.pageDisposed || reqSeq !== this.commentReqSeq || reqSort !== this.commentSortMode) {
      return;
    }
    this.comments = list;
    this.commentsLoading = false;
    this.scheduleMainAvatarScan(list, true);
    if (this.pendingCommentJump !== null) {
      void this.consumePendingCommentJump(oid, ctype);
    }
  }

  private async consumePendingCommentJump(resolvedOid: string, resolvedType: number): Promise<void> {
    const jump: CommentJumpTarget | null = this.pendingCommentJump;
    if (jump === null) {
      return;
    }
    this.pendingCommentJump = null;
    const oid: string = jump.oid !== '' ? jump.oid : resolvedOid;
    const ctype: number = jump.type > 0 ? jump.type : (resolvedType > 0 ? resolvedType : 17);
    const rootId: string = jump.rootId !== '' ? jump.rootId : jump.targetRpid;
    const targetId: string = jump.targetRpid !== '' ? jump.targetRpid : rootId;
    if (oid === '' || rootId === '') {
      return;
    }
    const thread: CommentThreadResult = await BiliVideoApi.fetchCommentThread(
      oid, ctype, rootId, targetId, this.dyn.authorMid
    );
    if (this.pageDisposed) {
      return;
    }
    if (!thread.ok || thread.root === null) {
      Toast.info(thread.errorMsg !== '' ? thread.errorMsg : '未找到对应评论，可能已被删除');
      return;
    }
    const rootItem: CommentItem = thread.root;
    this.highlightMainRpid = rootItem.rpid;
    this.highlightSubRpid = targetId;
    let existsInMain: boolean = false;
    for (let i = 0; i < this.comments.length; i++) {
      if (this.comments[i].rpid === rootItem.rpid) {
        existsInMain = true;
        break;
      }
    }
    if (!existsInMain) {
      this.comments = [rootItem].concat(this.comments);
    }
    this.subForceShowRoot = true;
    this.subTarget = rootItem;
    this.subReplies = thread.replies;
    this.subPage = 1;
    this.subHasMore = thread.hasMore;
    this.subLoadingMore = false;
    this.subLoading = false;
    this.subReplyDraft = '';
    this.subReplyPics = [];
    this.subReplyUploading = false;
    this.subEmoteOpen = false;
    let matchedIdx: number = -1;
    let matchedSub: CommentItem | null = null;
    if (targetId !== '' && targetId !== rootItem.rpid) {
      for (let i = 0; i < thread.replies.length; i++) {
        if (thread.replies[i].rpid === targetId) {
          matchedIdx = i;
          matchedSub = thread.replies[i];
          break;
        }
      }
    }
    this.subReplyTarget = (matchedSub !== null && jump.autoReply !== false) ? matchedSub : null;
    this.subSheetOpen = true;
    if (matchedIdx >= 0) {
      const targetListIdx: number = matchedIdx + 1;
      setTimeout(() => {
        if (!this.pageDisposed && this.subSheetOpen) {
          try {
            this.subListScroller.scrollToIndex(targetListIdx, true, ScrollAlign.CENTER);
          } catch (_e) {
          }
        }
      }, 150);
    }
  }

  private gridImageCols(total: number): number {
    return (total === 2 || total === 4) ? 2 : 3;
  }

  private gridFlatIndex(total: number, rIdx: number, cIdx: number): number {
    return rIdx * this.gridImageCols(total) + cIdx;
  }

  private chunkImages(imgs: string[]): string[][] {
    const cols: number = this.gridImageCols(imgs.length);
    const rows: string[][] = [];
    for (let i = 0; i < imgs.length; i += cols) {
      rows.push(imgs.slice(i, i + cols));
    }
    return rows;
  }

  private openBigImage(url: string, nodeId: string, radiusVp: number = Tokens.rSm): void {
    Haptics.tap();
    HeroTransition.openBigImage(this.getUIContext(), url, nodeId, radiusVp);
  }

  private openBigImageGallery(imgs: string[], idx: number, radiusVp: number = Tokens.rSm, idPrefix: string = ''): void {
    Haptics.tap();
    const prefix: string = idPrefix !== '' ? idPrefix : ('hl_dynd_img_' + this.dyn.id + '_');
    const ids: string[] = [];
    for (let i = 0; i < imgs.length; i++) {
      ids.push(prefix + String(i));
    }
    HeroTransition.openBigImageGallery(this.getUIContext(), imgs, idx, ids, radiusVp);
  }

  private origTarget(): DynamicFeedItem | null {
    return this.dyn.origItem !== undefined ? this.dyn.origItem : null;
  }

  private canOpenOrigDetail(): boolean {
    const orig: DynamicFeedItem | null = this.origTarget();
    return orig !== null && orig.id !== '' && orig.id !== '0' && orig.type !== 'DYNAMIC_TYPE_NONE';
  }

  private hasPgc(d: DynamicFeedItem): boolean {
    return (d.pgcEpId ?? 0) > 0 || (d.pgcSeasonId ?? 0) > 0;
  }

  private isPgcAuthorDyn(d: DynamicFeedItem): boolean {
    return d.isPgcAuthor === true && this.hasPgc(d);
  }

  private pgcCoverOf(d: DynamicFeedItem): string {
    if (d.pgcCover !== undefined && d.pgcCover !== '') {
      return d.pgcCover;
    }
    if (d.images.length > 0 && d.images[0] !== '') {
      return d.images[0];
    }
    return d.authorFace;
  }

  private pgcTitleOf(d: DynamicFeedItem): string {
    if (d.pgcTitle !== undefined && d.pgcTitle !== '') {
      return d.pgcTitle;
    }
    if (d.text !== '') {
      return d.text;
    }
    return d.authorName !== '' ? d.authorName : '追剧更新';
  }

  private pgcBadgeOf(d: DynamicFeedItem): string {
    return (d.pgcBadge !== undefined && d.pgcBadge !== '') ? d.pgcBadge : '追剧';
  }

  private openBangumi(d: DynamicFeedItem, heroNodeId: string = '', radiusVp: number = Tokens.rMd): void {
    const safeSid: number = (d.pgcSeasonId ?? 0) > 0 ? Math.floor(d.pgcSeasonId ?? 0) : 0;
    const safeEp: number = (d.pgcEpId ?? 0) > 0 ? Math.floor(d.pgcEpId ?? 0) : 0;
    if (safeSid <= 0 && safeEp <= 0) {
      return;
    }
    Haptics.tap();
    if (heroNodeId !== '') {
      HeroTransition.captureForPlayer(
        this.getUIContext(),
        heroNodeId,
        radiusVp,
        HeroTransition.playerMatchKey('', 0, safeSid, safeEp)
      );
    } else {
      HeroTransition.clearPendingPlayerSource();
    }
    PlayPreloadCache.warmBangumi(safeSid, safeEp, false);
    const p: PlayerRouteParam = {
      bvid: '',
      aid: 0,
      cid: 0,
      title: this.pgcTitleOf(d),
      cover: this.pgcCoverOf(d),
      ownerName: d.authorName !== '' ? d.authorName : this.pgcBadgeOf(d),
      ownerMid: 0,
      ownerFace: d.authorFace,
      duration: 0,
      geoId: 'dynd_pgc_' + String(safeEp > 0 ? safeEp : safeSid),
      isLive: false,
      roomId: 0,
      isBangumi: true,
      seasonId: safeSid > 0 ? safeSid : undefined,
      epId: safeEp > 0 ? safeEp : undefined
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private canOpenOrigAuthor(): boolean {
    const orig: DynamicFeedItem | null = this.origTarget();
    return orig !== null && (orig.authorMid > 0 || this.isPgcAuthorDyn(orig));
  }

  private origAuthorDisplayName(): string {
    const orig: DynamicFeedItem | null = this.origTarget();
    if (orig !== null && orig.authorMid > 0) {
      const name: string = orig.authorName !== '' ? orig.authorName : this.dyn.origAuthorName;
      return PrefsStore.formatUpName(orig.authorMid, name);
    }
    return this.dyn.origAuthorName;
  }

  private openOrigAuthor(): void {
    const orig: DynamicFeedItem | null = this.origTarget();
    if (orig !== null && this.isPgcAuthorDyn(orig)) {
      this.openBangumi(orig);
      return;
    }
    if (orig !== null && orig.authorMid > 0) {
      this.openUp(orig.authorMid, orig.authorName !== '' ? orig.authorName : this.dyn.origAuthorName, orig.authorFace);
      return;
    }
    if (this.canOpenOrigDetail()) {
      this.openOrigDynamic();
    }
  }

  private openOrigDynamic(): void {
    if ((Date.now() - this.lastCommentLinkTapAt) < 280) {
      return;
    }
    const orig: DynamicFeedItem | null = this.origTarget();
    if (orig === null || orig.id === '' || orig.id === '0' || orig.type === 'DYNAMIC_TYPE_NONE') {
      return;
    }
    Haptics.tap();
    if (orig.type === 'DYNAMIC_TYPE_ARTICLE') {
      const ap: ArticleDetailRouteParam = {
        id: orig.id,
        isOpus: true,
        title: orig.videoTitle !== '' ? orig.videoTitle : orig.text.substring(0, 36),
        cover: orig.images.length > 0 ? orig.images[0] : '',
        authorName: orig.authorName,
        authorMid: orig.authorMid
      };
      this.stack.pushPathByName('article_detail', ap);
      return;
    }
    const p: DynamicDetailRouteParam = { item: orig, focusComment: false };
    this.stack.pushPathByName('dynamic_detail', p);
  }

  private openUp(mid: number, name: string, face: string): void {
    if (mid <= 0) {
      return;
    }
    Haptics.tap();
    const p: UpSpaceRouteParam = { mid: mid, name: name, face: face };
    this.stack.pushPathByName('up_space', p);
  }

  private openVideo(bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string): void {
    if (bvid === '') {
      return;
    }
    Haptics.tap();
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
      geoId: 'dynd_v_' + bvid
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private openLiveRoom(roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string): void {
    if (roomId <= 0) {
      return;
    }
    HeroTransition.clearPendingPlayerSource();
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
    pushFreshPlayerRoute(this.stack, p);
  }

  private toggleDynLike(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const cur: DynamicFeedItem = this.dyn;
    const nextLiked: boolean = !cur.isLiked;
    Haptics.tap();
    void BiliUserApi.thumbDynamic(cur.id, nextLiked).then((ok: boolean) => {
      if (ok) {
        this.dyn = {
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
          videoDanmakuText: cur.videoDanmakuText,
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
          origReserve: cur.origReserve,
          origItem: cur.origItem,
          contentNotice: cur.contentNotice,
          contentNoticeLink: cur.contentNoticeLink,
          isAigc: cur.isAigc,
          jumpLinks: cur.jumpLinks,
          upowerQa: cur.upowerQa,
          pgcSeasonId: cur.pgcSeasonId,
          pgcEpId: cur.pgcEpId,
          pgcTitle: cur.pgcTitle,
          pgcCover: cur.pgcCover,
          pgcBadge: cur.pgcBadge,
          pgcJumpUrl: cur.pgcJumpUrl,
          isPgcAuthor: cur.isPgcAuthor
        };
      } else {
        Toast.err('点赞操作失败');
      }
    });
  }

  private submitRepost(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    Haptics.confirm();
    void BiliUserApi.repostDynamic(this.dyn.id, this.repostDraft).then((ok: boolean) => {
      if (ok) {
        this.repostSheetOpen = false;
        this.repostDraft = '';
        Haptics.success();
        Toast.ok('已转发该条动态');
      } else {
        Toast.err('转发失败');
      }
    });
  }

  private async pickMainCommentPics(): Promise<void> {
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

  private async pickSubCommentPics(): Promise<void> {
    if (this.subReplyUploading) {
      return;
    }
    const next: UploadedDynPic[] | null = await pickAndUploadCommentPics(
      this.subReplyPics,
      9,
      (u: boolean) => { this.subReplyUploading = u; }
    );
    if (next !== null) {
      this.subReplyPics = next;
    }
  }

  private submitComment(): void {
    const msg: string = this.commentDraft.trim();
    if (msg === '' && this.commentPics.length === 0) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再评论');
      return;
    }
    if (this.commentUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const oid: string = this.dyn.commentOid !== '' ? this.dyn.commentOid : this.dyn.id;
    const ctype: number = this.dyn.commentType > 0 ? this.dyn.commentType : 17;
    const rootId: string = this.replyToTarget !== null ? this.replyToTarget.rpid : '';
    const pics: UploadedDynPic[] = this.commentPics.slice();
    Haptics.confirm();
    void BiliVideoApi.postComment(oid, ctype, msg, rootId, '', pics).then((ok: boolean) => {
      if (ok) {
        this.commentDraft = '';
        this.commentPics = [];
        this.replyToTarget = null;
        this.commentComposeOpen = false;
        Haptics.success();
        Toast.ok(pics.length > 0 ? '带图评论已发送' : '评论已发送');
        void this.loadComments();
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '发送评论失败');
      }
    });
  }

  private cloneCommentWithLike(cur: CommentItem, nextLiked: boolean): CommentItem {
    const delta: number = (cur.isLiked === nextLiked) ? 0 : (nextLiked ? 1 : -1);
    return {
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

  private syncMainAndSubTargetLike(rpid: string, nextLiked: boolean): void {
    if (this.subTarget !== null && this.subTarget.rpid === rpid) {
      this.subTarget = this.cloneCommentWithLike(this.subTarget, nextLiked);
    }
    let changed: boolean = false;
    const cloned: CommentItem[] = this.comments.slice();
    for (let i = 0; i < cloned.length; i++) {
      if (cloned[i].rpid === rpid) {
        cloned[i] = this.cloneCommentWithLike(cloned[i], nextLiked);
        changed = true;
      }
    }
    if (changed) {
      this.comments = cloned;
    }
  }

  private toggleCommentLike(c: CommentItem, _idx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const nextLiked: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLiked).then((ok: boolean) => {
      if (ok && !this.pageDisposed) {
        this.syncMainAndSubTargetLike(c.rpid, nextLiked);
      } else if (!ok) {
        Toast.err('点赞失败，请稍后重试');
      }
    });
  }

  private toggleSubRootLike(): void {
    if (this.subTarget === null) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再点赞');
      return;
    }
    const c: CommentItem = this.subTarget;
    const nextLiked: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLiked).then((ok: boolean) => {
      if (ok && !this.pageDisposed) {
        this.syncMainAndSubTargetLike(c.rpid, nextLiked);
      } else if (!ok) {
        Toast.err('点赞失败，请稍后重试');
      }
    });
  }

  private hasDynUpReplied(c: CommentItem): boolean {
    if (c.upReplied === true) {
      return true;
    }
    for (let i = 0; i < c.subReplies.length; i++) {
      if (this.isDynUpComment(c.subReplies[i])) {
        return true;
      }
    }
    return false;
  }

  private isLongCommentText(text: string): boolean {
    if (text.length > 160) {
      return true;
    }
    let nl: number = 0;
    for (let i = 0; i < text.length; i++) {
      if (text.charCodeAt(i) === 10) {
        nl += 1;
        if (nl >= 5) {
          return true;
        }
      }
    }
    return false;
  }

  private isCommentExpanded(key: string): boolean {
    return this.expandedCommentIds.indexOf(key) >= 0;
  }

  private toggleCommentExpanded(key: string): void {
    Haptics.tick();
    const idx: number = this.expandedCommentIds.indexOf(key);
    if (idx >= 0) {
      const next: string[] = this.expandedCommentIds.slice();
      next.splice(idx, 1);
      this.expandedCommentIds = next;
    } else {
      this.expandedCommentIds = this.expandedCommentIds.concat([key]);
    }
  }

  private toggleSubReplyLike(c: CommentItem, idx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再点赞');
      return;
    }
    const nextLiked: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLiked).then((ok: boolean) => {
      if (ok) {
        const cloned: CommentItem[] = this.subReplies.slice();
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
          this.subReplies = cloned;
        }
      } else {
        Toast.err('点赞失败，请稍后重试');
      }
    });
  }

  private submitSubReplyNow(): void {
    const raw: string = this.subReplyDraft.trim();
    if ((raw === '' && this.subReplyPics.length === 0) || this.subTarget === null) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可回复评论');
      return;
    }
    if (this.subReplyUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const root: CommentItem = this.subTarget;
    const childTarget: CommentItem | null = this.subReplyTarget;
    const textPart: string = raw !== '' ? raw : '[图片]';
    const finalMsg: string = childTarget !== null ? ('回复 @' + childTarget.uname + ' :' + textPart) : textPart;
    const parentId: string = childTarget !== null ? childTarget.rpid : root.rpid;
    const pics: UploadedDynPic[] = this.subReplyPics.slice();
    Haptics.confirm();
    void BiliVideoApi.postComment(root.oid, root.type, finalMsg, root.rpid, parentId, pics).then((ok: boolean) => {
      if (ok) {
        const posted: CommentItem | null = BiliVideoApi.lastPostedComment;
        this.subReplyDraft = '';
        this.subReplyPics = [];
        this.subReplyTarget = null;
        this.subEmoteOpen = false;
        Haptics.success();
        Toast.ok(pics.length > 0 ? '带图回复已发送' : '回复已发送');
        void BiliVideoApi.fetchSubComments(root.oid, root.type, root.rpid, 1, this.dyn.authorMid).then((list: CommentItem[]) => {
          if (!this.pageDisposed) {
            let nextList: CommentItem[] = list.length > 0 ? list.slice() : this.subReplies.slice();
            if (posted !== null && posted.rpid !== '') {
              let hasPosted: boolean = false;
              for (let i = 0; i < nextList.length; i++) {
                if (nextList[i].rpid === posted.rpid) {
                  hasPosted = true;
                  break;
                }
              }
              if (!hasPosted) {
                nextList = [posted].concat(nextList);
              }
            }
            if (nextList.length > 0) {
              this.subReplies = nextList;
              this.scheduleSubAvatarScan(nextList, true);
            }
          }
        });
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '发送回复失败');
      }
    });
  }

  private confirmDeleteMainComment(c: CommentItem): void {
    if (!BiliVideoApi.canDeleteComment(c, this.dyn.authorMid)) {
      return;
    }
    Haptics.tap();
    AppCtx.confirm('删除评论', '确定要删除这条评论吗？删除后无法恢复。', '删除', () => {
      const targetOid: string = c.oid !== '' ? c.oid : this.dyn.commentOid;
      const targetType: number = c.type > 0 ? c.type : this.dyn.commentType;
      void BiliVideoApi.deleteComment(targetOid, targetType, c.rpid).then((ok: boolean) => {
        if (this.pageDisposed) {
          return;
        }
        if (ok) {
          this.comments = this.comments.filter((it: CommentItem) => it.rpid !== c.rpid);
          if (this.subTarget !== null && this.subTarget.rpid === c.rpid) {
            this.subSheetOpen = false;
            this.subTarget = null;
            this.subReplies = [];
            this.subReplyTarget = null;
          }
          Haptics.success();
          Toast.ok('已删除评论');
        } else {
          Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '删除评论失败');
        }
      });
    }, true);
  }

  private confirmDeleteSubReply(c: CommentItem): void {
    if (!BiliVideoApi.canDeleteComment(c, this.dyn.authorMid)) {
      return;
    }
    Haptics.tap();
    AppCtx.confirm('删除回复', '确定要删除这条回复吗？删除后无法恢复。', '删除', () => {
      const root: CommentItem | null = this.subTarget;
      const targetOid: string = c.oid !== '' ? c.oid : (root !== null ? root.oid : this.dyn.commentOid);
      const targetType: number = c.type > 0 ? c.type : (root !== null && root.type > 0 ? root.type : this.dyn.commentType);
      void BiliVideoApi.deleteComment(targetOid, targetType, c.rpid).then((ok: boolean) => {
        if (this.pageDisposed) {
          return;
        }
        if (ok) {
          this.subReplies = this.subReplies.filter((it: CommentItem) => it.rpid !== c.rpid);
          if (this.subReplyTarget !== null && this.subReplyTarget.rpid === c.rpid) {
            this.subReplyTarget = null;
          }
          Haptics.success();
          Toast.ok('已删除回复');
        } else {
          Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '删除回复失败');
        }
      });
    }, true);
  }

  private openSubReplies(c: CommentItem): void {
    Haptics.tap();
    this.subForceShowRoot = false;
    this.highlightSubRpid = '';
    this.subTarget = c;
    this.subReplyTarget = null;
    this.subReplyDraft = '';
    this.subReplyPics = [];
    this.subReplyUploading = false;
    this.subEmoteOpen = false;
    this.subReplies = c.subReplies.slice();
    this.subPage = 1;
    this.subHasMore = true;
    this.subLoadingMore = false;
    this.subLoading = true;
    this.subSheetOpen = true;
    AiCommentGuard.invalidateScope(this.aiSubScopeKey);
    const targetRpid: string = c.rpid;
    void BiliVideoApi.fetchSubComments(c.oid, c.type, c.rpid, 1, this.dyn.authorMid).then((list: CommentItem[]) => {
      if (!this.pageDisposed && this.subTarget !== null && this.subTarget.rpid === targetRpid) {
        if (list.length > 0) {
          this.subReplies = list;
          this.scheduleSubAvatarScan(list, true);
        }
        this.subHasMore = list.length >= 10;
        this.subLoading = false;
      }
    });
  }

  private async loadMoreSubReplies(): Promise<void> {
    if (this.subTarget === null || this.subLoading || this.subLoadingMore || !this.subHasMore) {
      return;
    }
    const root: CommentItem = this.subTarget;
    this.subLoadingMore = true;
    const nextPage: number = this.subPage + 1;
    const more: CommentItem[] = await BiliVideoApi.fetchSubComments(root.oid, root.type, root.rpid, nextPage, this.dyn.authorMid);
    if (this.subTarget !== null && this.subTarget.rpid === root.rpid) {
      if (more.length > 0) {
        const seen: Set<string> = new Set<string>();
        for (let i = 0; i < this.subReplies.length; i++) {
          seen.add(this.subReplies[i].rpid);
        }
        const merged: CommentItem[] = this.subReplies.slice();
        let added: number = 0;
        for (let i = 0; i < more.length; i++) {
          if (!seen.has(more[i].rpid)) {
            seen.add(more[i].rpid);
            merged.push(more[i]);
            added += 1;
          }
        }
        this.subReplies = merged;
        this.subPage = nextPage;
        this.subHasMore = added > 0 && more.length >= 10;
        this.scheduleSubAvatarScan(more, false);
      } else {
        this.subHasMore = false;
      }
    }
    this.subLoadingMore = false;
  }

  private openCommentLink(link: CommentJumpLink, closeSubSheet: boolean = false): void {
    this.lastCommentLinkTapAt = Date.now();
    void BiliLinkNavigator.open({
      stack: this.stack,
      rawUrl: link.url !== '' ? link.url : link.key,
      titleHint: link.title,
      onBeforeNavigate: () => {
        if (closeSubSheet) {
          this.subSheetOpen = false;
        }
      }
    });
  }

  @Builder
  subReplyDrawer() {
    Column({ space: 0 }) {
      // 紧凑顶栏：不重复展示楼主原评，释放全部可视区给楼中楼回复滚动浏览
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(this.subTarget !== null ? ('回复 @' + this.subTarget.uname) : '全部回复')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.subTarget !== null) {
            Text('共 ' + Math.max(this.subTarget.replyCount, this.subReplies.length) + ' 条回复')
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.subTarget !== null && !(this.subForceShowRoot || PrefsStore.settings().subReplyShowRoot)) {
          Row({ space: 4 }) {
            SymbolGlyph(this.subTarget.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
              .fontSize(14.5)
              .fontColor([this.subTarget.isLiked ? Tokens.accent : Tokens.dim])
            Text(this.subTarget.likeCount > 0 ? Format.count(this.subTarget.likeCount) : '赞楼主')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.subTarget.isLiked ? Tokens.accent : Tokens.dim)
              .maxLines(1)
          }
          .id('dyn_sub_header_root_like_btn')
          .accessibilityText(this.subTarget.isLiked ? '取消点赞楼主评论' : '点赞楼主评论')
          .height(34)
          .padding({ left: 11, right: 12 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.subTarget.isLiked ? Tokens.accentSoft : Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            this.toggleSubRootLike();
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
          this.subSheetOpen = false;
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 20, bottom: 12 })
      .border({ width: { bottom: 0.5 }, color: Tokens.lineSoft })

      if (this.subLoading && this.subReplies.length === 0 && !this.subForceShowRoot) {
        Column() {
          LoadingProgress().width(26).height(26).color(Tokens.accent)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.subReplies.length === 0 && !(this.subTarget !== null && (this.subForceShowRoot || PrefsStore.settings().subReplyShowRoot))) {
        Column() {
          Text('暂无回复').fontSize(Tokens.fsFoot).fontColor(Tokens.dim2)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 12, scroller: this.subListScroller }) {
          if ((this.subForceShowRoot || PrefsStore.settings().subReplyShowRoot) && this.subTarget !== null) {
            ListItem() {
              SubReplyRootBlock({
                root: this.subTarget,
                replyCount: Math.max(this.subTarget.replyCount, this.subReplies.length),
                isUpOwner: this.isDynUpComment(this.subTarget),
                isHighlighted: this.highlightSubRpid !== '' && this.highlightSubRpid === this.subTarget.rpid,
                horizontalPad: 16,
                thumbSize: 72,
                keyPrefix: 'dsubr_',
                canDelete: BiliVideoApi.canDeleteComment(this.subTarget, this.dyn.authorMid),
                onOpenUpSpace: (rc: CommentItem) => {
                  if (rc.mid > 0) {
                    Haptics.tap();
                    this.subSheetOpen = false;
                    this.openUp(rc.mid, rc.uname, rc.avatar);
                  }
                },
                onOpenLink: (link: CommentJumpLink) => {
                  this.openCommentLink(link, true);
                },
                onDelete: (rc: CommentItem) => {
                  this.confirmDeleteMainComment(rc);
                },
                onToggleLike: (_rc: CommentItem) => {
                  this.toggleSubRootLike();
                },
                onReplyRoot: (_rc: CommentItem) => {
                  this.subReplyTarget = null;
                }
              })
            }
          }
          if (this.subReplies.length === 0 && !this.subLoading) {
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
          ForEach(this.subReplies, (c: CommentItem, sIdx: number) => {
            ListItem() {
              if (this.isAiFolded(c, 'dsub_' + c.rpid) && c.rpid !== this.highlightSubRpid) {
                Row() {
                  AiCommentFoldBar({
                    reason: c.aiBotReason ?? '',
                    score: c.aiBotScore ?? 0,
                    isRuleHit: c.aiBotRuleHit === true,
                    canBlock: c.mid > 0,
                    compact: true,
                    onExpand: () => { this.unfoldAiComment('dsub_' + c.rpid); },
                    onBlock: () => { this.blockDynAiCommentUser(c); }
                  })
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 2, bottom: 2 })
              } else {
              Row({ space: 10 }) {
                Image(c.avatar)
                  .width(30)
                  .height(30)
                  .borderRadius(15)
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
                      if (this.isDynUpComment(c)) {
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
                          .fontSize(9.5)
                          .fontColor('#FFFFFF')
                          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(Tokens.levelBg)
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
                      if (this.highlightSubRpid !== '' && c.rpid === this.highlightSubRpid) {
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
                      if (AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold)) {
                        AiCommentTagBadge({
                          reason: c.aiBotReason ?? '',
                          score: c.aiBotScore ?? 0,
                          isRuleHit: c.aiBotRuleHit === true
                        })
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
                  .alignItems(VerticalAlign.Center)
                  RichEmoteText({
                    content: c.content,
                    fontSizeVal: Tokens.fsBody,
                    fontColorVal: Tokens.fg,
                    lineHeightVal: 20,
                    maxLinesVal: PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(c.content) && !this.isCommentExpanded('dsub_' + c.rpid)
                      ? PrefsStore.settings().commentFoldLines : 0,
                    enableLinks: true,
                    jumpLinks: c.jumpLinks ?? [],
                    onLinkClick: (link: CommentJumpLink) => {
                      this.openCommentLink(link, true);
                    }
                  })
                  if (PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(c.content)) {
                    Text(this.isCommentExpanded('dsub_' + c.rpid) ? '收起' : '展开全文')
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accent)
                      .padding({ top: 2, bottom: 2 })
                      .onClick(() => {
                        this.toggleCommentExpanded('dsub_' + c.rpid);
                      })
                  }
                  if (c.images !== undefined && c.images.length > 0) {
                    CommentImageStrip({
                      images: c.images,
                      thumbSize: 72,
                      keyPrefix: 'dsub_' + c.rpid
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
                      this.toggleSubReplyLike(c, sIdx);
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
                      this.subReplyTarget = c;
                    })

                    if (BiliVideoApi.canDeleteComment(c, this.dyn.authorMid)) {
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
                        this.confirmDeleteSubReply(c);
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
              .backgroundColor(this.highlightSubRpid !== '' && c.rpid === this.highlightSubRpid ? Tokens.accentSoft : Color.Transparent)
              .alignItems(VerticalAlign.Top)
              }
            }
          }, (c: CommentItem) => c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + c.likeCount + '_' + (this.isCommentExpanded('dsub_' + c.rpid) ? 'e' : 'c') + '_' + (this.isDynUpComment(c) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + '_' + (this.highlightSubRpid === c.rpid ? 'hl' : '') + '_' + this.aiCommentFilterMode + '_' + (this.isAiFolded(c, 'dsub_' + c.rpid) ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? '')) : (AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold) ? ('at' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0)) : 'an')))

          ListItem() {
            Row() {
              if (this.subLoadingMore) {
                LoadingProgress().width(18).height(18).color(Tokens.accent)
              } else if (!this.subHasMore) {
                Text('已显示全部回复').fontSize(11).fontColor(Tokens.dim2)
              }
            }
            .width('100%')
            .height(36)
            .justifyContent(FlexAlign.Center)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ top: ((this.subForceShowRoot || PrefsStore.settings().subReplyShowRoot) && this.subTarget !== null) ? 0 : 10, bottom: 8 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
        .onReachEnd(() => {
          void this.loadMoreSubReplies();
        })
      }

      // 动态楼中楼底部快捷回复输入框（支持回复楼主或任意子评论）
      Column({ space: 6 }) {
        if (this.subReplyTarget !== null) {
          Row({ space: 8 }) {
            Text('正在回复 @' + this.subReplyTarget.uname)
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
              .onClick(() => { this.subReplyTarget = null; })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        CommentPicStrip({
          pics: this.subReplyPics,
          uploading: this.subReplyUploading,
          onRemove: (idx: number) => {
            const next: UploadedDynPic[] = this.subReplyPics.slice();
            next.splice(idx, 1);
            this.subReplyPics = next;
          },
          onAddMore: () => {
            void this.pickSubCommentPics();
          }
        })
        if (this.subEmoteOpen) {
          EmotePickerBar({
            onPick: (tok: string) => {
              this.subReplyDraft = this.subReplyDraft + tok;
            }
          })
        }
        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.face_smiling'))
              .fontSize(18)
              .fontColor([this.subEmoteOpen ? Tokens.accent : Tokens.dim])
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            Haptics.tick();
            this.subEmoteOpen = !this.subEmoteOpen;
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.picture_on_square'))
              .fontSize(17)
              .fontColor([(this.subReplyPics.length > 0 || this.subReplyUploading) ? Tokens.accent : Tokens.dim])
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(this.subReplyPics.length > 0 ? Tokens.accentSoft : Tokens.surface2)
          .onClick(() => {
            Haptics.tap();
            void this.pickSubCommentPics();
          })

          TextArea({
            text: this.subReplyDraft,
            placeholder: this.subReplyTarget !== null
              ? ('回复 @' + this.subReplyTarget.uname + '...')
              : (this.subTarget !== null ? ('回复 @' + this.subTarget.uname + '...') : '发表回复...')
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
            .onChange((v: string) => { this.subReplyDraft = v; })
            .onSubmit((enterKey: EnterKeyType) => {
              if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
                this.submitSubReplyNow();
              }
            })

          Text('发送')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accentInk)
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
            .onClick(() => { this.submitSubReplyNow(); })
        }
        .width('100%')
        .alignItems(VerticalAlign.Bottom)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: Math.max(20, this.bottomInset + 10) })
      .border({ width: { top: 0.5 }, color: Tokens.lineSoft })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  commentComposeDrawer() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text(this.replyToTarget !== null ? ('回复 @' + this.replyToTarget.uname) : '发表评论')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([Tokens.dim])
        }
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(Tokens.surface2)
        .onClick(() => {
          this.commentComposeOpen = false;
          this.replyToTarget = null;
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      CommentPicStrip({
        pics: this.commentPics,
        uploading: this.commentUploading,
        onRemove: (idx: number) => {
          const next: UploadedDynPic[] = this.commentPics.slice();
          next.splice(idx, 1);
          this.commentPics = next;
        },
        onAddMore: () => {
          void this.pickMainCommentPics();
        }
      })

      if (this.commentEmoteOpen) {
        EmotePickerBar({
          onPick: (tok: string) => {
            this.commentDraft = this.commentDraft + tok;
          }
        })
      }

      Row({ space: 8 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.face_smiling'))
            .fontSize(19)
            .fontColor([this.commentEmoteOpen ? Tokens.accent : Tokens.dim])
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .backgroundColor(Tokens.surface2)
        .onClick(() => {
          Haptics.tick();
          this.commentEmoteOpen = !this.commentEmoteOpen;
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.picture_on_square'))
            .fontSize(18)
            .fontColor([(this.commentPics.length > 0 || this.commentUploading) ? Tokens.accent : Tokens.dim])
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .backgroundColor(this.commentPics.length > 0 ? Tokens.accentSoft : Tokens.surface2)
        .onClick(() => {
          Haptics.tap();
          void this.pickMainCommentPics();
        })

        TextArea({
          text: this.commentDraft,
          placeholder: this.replyToTarget !== null ? ('回复 @' + this.replyToTarget.uname + '...') : '发一条友善的评论...'
        })
          .layoutWeight(1)
          .constraintSize({ minHeight: 40, maxHeight: 116 })
          .fontSize(Tokens.fsBody)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .placeholderFont({ size: Tokens.fsBody })
          .backgroundColor(Tokens.surface2)
          .borderRadius(20)
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .enterKeyType(this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE)
          .defaultFocus(true)
          .onChange((v: string) => {
            this.commentDraft = v;
          })
          .onSubmit((enterKey: EnterKeyType) => {
            if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
              this.submitComment();
            }
          })

        Text('发送')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.submitComment();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 18, bottom: this.bottomInset + 20 })
  }

  @Builder
  repostDrawer() {
    Column({ space: 12 }) {
      Row() {
        Text('转发动态')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Text('发送')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 16, right: 16, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .onClick(() => {
            this.submitRepost();
          })
      }
      .width('100%')

      TextArea({ text: this.repostDraft, placeholder: '说说你的看法（可选）...' })
        .width('100%')
        .height(120)
        .fontSize(Tokens.fsBody)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .onChange((v: string) => {
          this.repostDraft = v;
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 20, bottom: 26 })
  }

  @Builder
  commentFabTabBar() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.square_and_pencil_fill'))
        .fontSize((this.winHeightVp > 100 && this.winHeightVp <= 460) ? 18 : 21)
        .maxFontScale(1.15)
        .fontColor([Mat.floatingIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength)])
    }
    .width('100%')
    .height('100%')
    .borderRadius(this.commentFabSize() / 2)
    .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, true, this.themeDark, this.materialQuality, this.glassStrength))
    .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
    .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .accessibilityText('发表评论')
    .onClick(() => {
      Haptics.tap();
      this.replyToTarget = null;
      this.commentComposeOpen = true;
    })
  }

  @Builder
  pageTopBar() {
    SubPageHeader({
      title: '动态详情',
      subtitle: this.dyn.authorName !== '' ? ('@' + this.dyn.authorName) : '',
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

            // 动态正文主卡片（完整展示不截断）
              Column({ space: 12 }) {
                Row({ space: 10 }) {
                  Image(this.dyn.authorFace)
                    .width(42)
                    .height(42)
                    .borderRadius(21)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                  Column({ space: 3 }) {
                    Text(PrefsStore.formatUpName(this.dyn.authorMid, this.dyn.authorName))
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                    Text((this.dyn.pubTime !== '' && this.dyn.pubAction !== '')
                      ? (this.dyn.pubTime + ' · ' + this.dyn.pubAction)
                      : (this.dyn.pubTime !== '' ? this.dyn.pubTime : this.dyn.pubAction))
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (this.chargeVideoRev >= 0 && ChargeContentLabel.isDynamicChargeOnly(this.dyn) &&
                    !(this.dyn.videoBvid !== '' && this.dyn.videoCover !== '')) {
                    ChargeInlineBadge({ compact: false })
                  }
                  if (this.isPgcAuthorDyn(this.dyn)) {
                    Text('影片')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.accent)
                      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.accentSoft)
                  } else if (this.dyn.authorMid > 0) {
                    Text('主页')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.accent)
                      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.accentSoft)
                  }
                }
                .width('100%')
                .onClick(() => {
                  if (this.isPgcAuthorDyn(this.dyn)) {
                    this.openBangumi(this.dyn);
                  } else {
                    this.openUp(this.dyn.authorMid, this.dyn.authorName, this.dyn.authorFace);
                  }
                })

                if (this.shouldShowDynNoticeBanner()) {
                  AiContentNoticeBanner({
                    message: this.dyn.contentNotice ?? '',
                    link: this.dyn.contentNoticeLink ?? '',
                    isAigc: this.dyn.isAigc === true,
                    onOpenLink: (url: string) => {
                      void BiliLinkNavigator.open({
                        stack: this.stack,
                        rawUrl: url,
                        titleHint: '内容说明'
                      });
                    }
                  })
                }

                if (this.dyn.text !== '') {
                  RichEmoteText({
                    content: this.dyn.text,
                    fontSizeVal: Tokens.fsSub,
                    fontColorVal: Tokens.fg,
                    lineHeightVal: 23,
                    enableLinks: true,
                    jumpLinks: this.dyn.jumpLinks ?? [],
                    onLinkClick: (link: CommentJumpLink) => {
                      this.openCommentLink(link, false);
                    }
                  })
                }

                // 关联视频卡片
                if (this.dyn.videoBvid !== '' && this.dyn.videoCover !== '') {
                  Column({ space: 8 }) {
                    Stack({ alignContent: Alignment.BottomStart }) {
                      Image(this.dyn.videoCover)
                        .id('hl_dynd_v_' + this.dyn.id)
                        .width('100%')
                        .aspectRatio(1.77)
                        .borderRadius(Tokens.rMd)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface2)

                      if (this.hasVideoStat(this.dyn.videoPlayText) || this.hasVideoStat(this.dyn.videoDanmakuText)) {
                        Row()
                          .width('100%')
                          .height(38)
                          .borderRadius({ bottomLeft: Tokens.rMd, bottomRight: Tokens.rMd })
                          .linearGradient({
                            angle: 180,
                            colors: [['#00000000', 0.0], ['#9E000000', 1.0]]
                          })
                          .hitTestBehavior(HitTestMode.None)
                      }

                      Column() {
                        Row() {
                          if (this.chargeVideoRev >= 0 && ChargeContentLabel.isDynamicChargeOnly(this.dyn)) {
                            ChargeCoverBadge({ compact: false })
                          }
                          Blank()
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Top)
                        .hitTestBehavior(HitTestMode.Transparent)

                        Blank()

                        if (this.dyn.videoDurationText !== '' ||
                          this.hasVideoStat(this.dyn.videoPlayText) ||
                          this.hasVideoStat(this.dyn.videoDanmakuText)) {
                          Row() {
                            Row({ space: 10 }) {
                              if (this.hasVideoStat(this.dyn.videoPlayText)) {
                                Row({ space: 2.5 }) {
                                  SymbolGlyph($r('sys.symbol.play_circle'))
                                    .fontSize(11.5)
                                    .maxFontScale(1.15)
                                    .fontColor(['#F2FFFFFF'])
                                  Text(this.dyn.videoPlayText)
                                    .fontSize(11)
                                    .maxFontScale(1.15)
                                    .fontColor('#F2FFFFFF')
                                    .maxLines(1)
                                }
                                .alignItems(VerticalAlign.Center)
                                .flexShrink(0)
                              }
                              if (this.hasVideoStat(this.dyn.videoDanmakuText)) {
                                Row({ space: 2.5 }) {
                                  SymbolGlyph($r('sys.symbol.list_bullet_square'))
                                    .fontSize(11.5)
                                    .maxFontScale(1.15)
                                    .fontColor(['#F2FFFFFF'])
                                  Text(this.dyn.videoDanmakuText ?? '')
                                    .fontSize(11)
                                    .maxFontScale(1.15)
                                    .fontColor('#F2FFFFFF')
                                    .maxLines(1)
                                }
                                .alignItems(VerticalAlign.Center)
                                .flexShrink(0)
                              }
                            }
                            .layoutWeight(1)
                            .margin({ right: 6 })
                            .alignItems(VerticalAlign.Center)
                            .clip(true)

                            if (this.dyn.videoDurationText !== '') {
                              Text(this.dyn.videoDurationText)
                                .fontSize(10.5)
                                .maxFontScale(1.15)
                                .fontColor('#FFFFFF')
                                .maxLines(1)
                                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                                .borderRadius(6)
                                .backgroundColor('#99000000')
                                .flexShrink(0)
                            }
                          }
                          .width('100%')
                          .alignItems(VerticalAlign.Center)
                          .hitTestBehavior(HitTestMode.None)
                        }
                      }
                      .width('100%')
                      .aspectRatio(1.77)
                      .padding(8)
                      .hitTestBehavior(HitTestMode.Transparent)
                    }
                    .width('100%')

                    Row({ space: 6 }) {
                      Text(this.dyn.videoTitle)
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                        .layoutWeight(1)

                      VideoCoverMoreButton({
                        item: this.dynVideoCard(),
                        compact: false,
                        inlineTone: true
                      })
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Bottom)
                  }
                  .width('100%')
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onTouch((ev: TouchEvent) => {
                    if (this.dyn.videoBvid !== '') {
                      if (ev.type === TouchType.Down) {
                        PlayPreloadCache.warmOnTouch(this.dyn.videoBvid, 0);
                      } else if (ev.type === TouchType.Cancel) {
                        PlayPreloadCache.cancelTouchPrewarm(this.dyn.videoBvid, 0);
                      }
                    }
                  })
                  .gesture(
                    LongPressGesture({ repeat: false, duration: 420 })
                      .onAction(() => {
                        if (this.dyn.videoBvid === '') {
                          return;
                        }
                        this.lastVideoLongPressAt = Date.now();
                        Haptics.tap();
                        VideoDetailPreview.open({
                          item: this.dynVideoCard(),
                          onPlay: () => {
                            this.openVideo(
                              this.dyn.videoBvid, this.dyn.videoAid, this.dyn.videoTitle, this.dyn.videoCover,
                              this.dyn.authorName, this.dyn.authorMid, this.dyn.authorFace
                            );
                          }
                        });
                      })
                  )
                  .onClick(() => {
                    if ((Date.now() - this.lastVideoLongPressAt) < 600) {
                      return;
                    }
                    HeroTransition.captureForPlayer(
                      this.getUIContext(),
                      'hl_dynd_v_' + this.dyn.id,
                      Tokens.rMd,
                      HeroTransition.playerMatchKey(this.dyn.videoBvid)
                    );
                    this.openVideo(
                      this.dyn.videoBvid, this.dyn.videoAid, this.dyn.videoTitle, this.dyn.videoCover,
                      this.dyn.authorName, this.dyn.authorMid, this.dyn.authorFace
                    );
                  })
                }

                // 追番 / 追剧 PGC 影片卡片
                if (this.dyn.videoBvid === '' && this.hasPgc(this.dyn)) {
                  Column({ space: 8 }) {
                    Stack({ alignContent: Alignment.BottomStart }) {
                      Image(this.pgcCoverOf(this.dyn))
                        .id('hl_dynd_pgc_' + this.dyn.id)
                        .width('100%')
                        .aspectRatio(1.77)
                        .borderRadius(Tokens.rMd)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface2)

                      Row()
                        .width('100%')
                        .height(38)
                        .borderRadius({ bottomLeft: Tokens.rMd, bottomRight: Tokens.rMd })
                        .linearGradient({
                          angle: 180,
                          colors: [['#00000000', 0.0], ['#9E000000', 1.0]]
                        })
                        .hitTestBehavior(HitTestMode.None)

                      Column() {
                        Row() {
                          Text(this.pgcBadgeOf(this.dyn))
                            .fontSize(10.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(Tokens.accentInk)
                            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor(Tokens.accent)
                          Blank()
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Top)
                        .hitTestBehavior(HitTestMode.None)

                        Blank()

                        Row() {
                          Row({ space: 10 }) {
                            if (this.hasVideoStat(this.dyn.videoPlayText)) {
                              Row({ space: 2.5 }) {
                                SymbolGlyph($r('sys.symbol.play_circle'))
                                  .fontSize(11.5)
                                  .maxFontScale(1.15)
                                  .fontColor(['#F2FFFFFF'])
                                Text(this.dyn.videoPlayText)
                                  .fontSize(11)
                                  .maxFontScale(1.15)
                                  .fontColor('#F2FFFFFF')
                                  .maxLines(1)
                              }
                              .alignItems(VerticalAlign.Center)
                              .flexShrink(0)
                            }
                            if (this.hasVideoStat(this.dyn.videoDanmakuText)) {
                              Row({ space: 2.5 }) {
                                SymbolGlyph($r('sys.symbol.list_bullet_square'))
                                  .fontSize(11.5)
                                  .maxFontScale(1.15)
                                  .fontColor(['#F2FFFFFF'])
                                Text(this.dyn.videoDanmakuText ?? '')
                                  .fontSize(11)
                                  .maxFontScale(1.15)
                                  .fontColor('#F2FFFFFF')
                                  .maxLines(1)
                              }
                              .alignItems(VerticalAlign.Center)
                              .flexShrink(0)
                            }
                          }
                          .layoutWeight(1)
                          .margin({ right: 6 })
                          .alignItems(VerticalAlign.Center)
                          .clip(true)

                          Row({ space: 4 }) {
                            SymbolGlyph($r('sys.symbol.play_fill'))
                              .fontSize(10.5)
                              .fontColor(['#FFFFFF'])
                            Text('去观看')
                              .fontSize(10.5)
                              .fontWeight(FontWeight.Medium)
                              .fontColor('#FFFFFF')
                          }
                          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor('#99000000')
                          .flexShrink(0)
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Center)
                        .hitTestBehavior(HitTestMode.None)
                      }
                      .width('100%')
                      .aspectRatio(1.77)
                      .padding(8)
                      .hitTestBehavior(HitTestMode.Transparent)
                    }
                    .width('100%')

                    Text(this.pgcTitleOf(this.dyn))
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                      .width('100%')
                  }
                  .width('100%')
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onTouch((ev: TouchEvent) => {
                    const sid: number = this.dyn.pgcSeasonId ?? 0;
                    const ep: number = this.dyn.pgcEpId ?? 0;
                    if (sid > 0 || ep > 0) {
                      if (ev.type === TouchType.Down) {
                        PlayPreloadCache.warmBangumi(sid, ep, true);
                      } else if (ev.type === TouchType.Cancel) {
                        PlayPreloadCache.cancelTouchBangumi(sid, ep);
                      }
                    }
                  })
                  .onClick(() => {
                    this.openBangumi(this.dyn, 'hl_dynd_pgc_' + this.dyn.id, Tokens.rMd);
                  })
                }

                // 直播开播动态卡片
                if ((this.dyn.liveRoomId ?? 0) > 0 && this.dyn.videoBvid === '') {
                  Column({ space: 8 }) {
                    Stack({ alignContent: Alignment.TopStart }) {
                      Image((this.dyn.liveCover !== undefined && this.dyn.liveCover !== '') ? this.dyn.liveCover : this.dyn.authorFace)
                        .width('100%')
                        .aspectRatio(1.77)
                        .borderRadius(Tokens.rMd)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface2)
                      Row({ space: 6 }) {
                        Text((this.dyn.liveStatus ?? 1) === 1 ? '直播中' : '未开播')
                          .fontSize(10.5)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor((this.dyn.liveStatus ?? 1) === 1 ? Tokens.accent : '#99000000')
                        if (this.dyn.liveArea !== undefined && this.dyn.liveArea !== '') {
                          Text(this.dyn.liveArea)
                            .fontSize(10.5)
                            .fontColor('#FFFFFF')
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor('#88000000')
                        }
                      }
                      .padding(8)
                    }
                    .width('100%')
                    if (this.dyn.liveTitle !== undefined && this.dyn.liveTitle !== '') {
                      Text(this.dyn.liveTitle)
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                        .width('100%')
                    }
                  }
                  .width('100%')
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onClick(() => {
                    this.openLiveRoom(
                      this.dyn.liveRoomId ?? 0,
                      this.dyn.liveTitle ?? '',
                      this.dyn.liveCover ?? '',
                      this.dyn.authorName,
                      this.dyn.authorMid,
                      this.dyn.authorFace
                    );
                  })
                }

                // 完整图片画廊
                if (this.dyn.images.length === 1) {
                  Image(this.dyn.images[0])
                    .id('hl_dynd_img_' + this.dyn.id + '_0')
                    .width('100%')
                    .constraintSize({ maxHeight: 360 })
                    .borderRadius(Tokens.rMd)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                    .onClick(() => {
                      this.openBigImage(this.dyn.images[0], 'hl_dynd_img_' + this.dyn.id + '_0', Tokens.rMd);
                    })
                } else if (this.dyn.images.length > 1) {
                  Column({ space: 6 }) {
                    ForEach(this.chunkImages(this.dyn.images), (rowImgs: string[], rIdx: number) => {
                      Row({ space: 6 }) {
                        ForEach(rowImgs, (imgUrl: string, cIdx: number) => {
                          Image(imgUrl)
                            .id('hl_dynd_img_' + this.dyn.id + '_' + this.gridFlatIndex(this.dyn.images.length, rIdx, cIdx))
                            .layoutWeight(1)
                            .aspectRatio(1)
                            .borderRadius(Tokens.rSm)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(Tokens.surface2)
                            .onClick(() => {
                              this.openBigImageGallery(
                                this.dyn.images,
                                this.gridFlatIndex(this.dyn.images.length, rIdx, cIdx),
                                Tokens.rSm
                              );
                            })
                        }, (imgUrl: string, cIdx: number) => 'dimg_r' + rIdx + '_c' + cIdx + '_' + imgUrl)
                        if (rowImgs.length < this.gridImageCols(this.dyn.images.length)) {
                          Blank().layoutWeight(this.gridImageCols(this.dyn.images.length) - rowImgs.length)
                        }
                      }
                      .width('100%')
                    }, (_row: string[], rIdx: number) => 'drow_' + rIdx + '_' + this.dyn.images.length)
                  }
                  .width('100%')
                }

                // 预约 / 预约抽奖活动卡片
                if (this.dyn.reserve !== undefined) {
                  DynamicReserveCard({
                    reserve: this.dyn.reserve,
                    isDetail: true,
                    authorName: this.dyn.authorName,
                    authorMid: this.dyn.authorMid,
                    authorFace: this.dyn.authorFace,
                    onOpenVideo: (bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                      this.openVideo(bvid, aid, title, cover, upName, upMid, upFace);
                    },
                    onOpenLive: (roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                      this.openLiveRoom(roomId, title, cover, upName, upMid, upFace);
                    }
                  })
                }

                // 充电专属问答快捷跳转卡片
                if (this.dyn.upowerQa !== undefined) {
                  DynamicUpowerQaCard({
                    qa: this.dyn.upowerQa,
                    isDetail: true,
                    authorName: this.dyn.authorName,
                    onOpen: (qa: DynamicQaJumpInfo) => {
                      this.openCommentLink({
                        key: qa.url,
                        title: qa.title !== '' ? qa.title : '充电专属问答',
                        url: qa.url,
                        kind: 'upower_qa'
                      }, false);
                    }
                  })
                }

                // 转发原动态完整展示（支持点击发布者进主页、点击引用卡片直达原动态详情）
                if (this.dyn.origAuthorName !== '' || this.dyn.origVideoTitle !== '' || this.dyn.origText !== '' ||
                  this.dyn.origReserve !== undefined || this.dyn.origItem !== undefined) {
                  Column({ space: 8 }) {
                    if (this.dyn.origAuthorName !== '' || this.canOpenOrigDetail()) {
                      Row({ space: 6 }) {
                        if (this.dyn.origAuthorName !== '') {
                          Text('@' + this.origAuthorDisplayName())
                            .fontSize(Tokens.fsCaption)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.accent)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .constraintSize({ maxWidth: '72%' })
                            .padding({ top: 2, bottom: 2, right: 6 })
                            .clickEffect(this.canOpenOrigAuthor() ? { level: ClickEffectLevel.LIGHT, scale: 0.96 } : null)
                            .onClick(() => {
                              this.openOrigAuthor();
                            })
                        }
                        Blank()
                        if (this.canOpenOrigDetail()) {
                          Row({ space: 2 }) {
                            Text('原动态')
                              .fontSize(11)
                              .fontColor(Tokens.dim2)
                            SymbolGlyph($r('sys.symbol.chevron_right'))
                              .fontSize(11)
                              .fontColor([Tokens.dim2])
                          }
                          .padding({ left: 6, top: 2, bottom: 2 })
                        }
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)
                    }
                    if (this.dyn.origText !== '') {
                      RichEmoteText({
                        content: this.dyn.origText,
                        fontSizeVal: Tokens.fsFoot,
                        fontColorVal: Tokens.dim,
                        lineHeightVal: 20,
                        enableLinks: true,
                        jumpLinks: this.dyn.origItem !== undefined ? (this.dyn.origItem.jumpLinks ?? []) : [],
                        onLinkClick: (link: CommentJumpLink) => {
                          this.openCommentLink(link, false);
                        }
                      })
                    }
                    if (this.dyn.origVideoBvid !== '' && this.dyn.origVideoCover !== '') {
                      Row({ space: 10 }) {
                        Stack({ alignContent: Alignment.TopStart }) {
                          Image(this.dyn.origVideoCover)
                            .id('hl_dynd_ov_' + this.dyn.id)
                            .width(116)
                            .height(68)
                            .borderRadius(Tokens.rSm)
                            .objectFit(ImageFit.Cover)
                          if (this.chargeVideoRev >= 0 && ChargeContentLabel.isOrigDynamicChargeOnly(this.dyn)) {
                            ChargeCoverBadge({ compact: true })
                              .position({ x: 4, y: 4 })
                          }
                        }
                        .flexShrink(0)
                        Text(this.dyn.origVideoTitle)
                          .fontSize(Tokens.fsFoot)
                          .fontColor(Tokens.fg)
                          .maxLines(3)
                          .layoutWeight(1)
                      }
                      .width('100%')
                      .onTouch((ev: TouchEvent) => {
                        if (this.dyn.origVideoBvid !== '') {
                          if (ev.type === TouchType.Down) {
                            PlayPreloadCache.warmOnTouch(this.dyn.origVideoBvid, 0);
                          } else if (ev.type === TouchType.Cancel) {
                            PlayPreloadCache.cancelTouchPrewarm(this.dyn.origVideoBvid, 0);
                          }
                        }
                      })
                      .onClick(() => {
                        const orig: DynamicFeedItem | null = this.origTarget();
                        HeroTransition.captureForPlayer(
                          this.getUIContext(),
                          'hl_dynd_ov_' + this.dyn.id,
                          Tokens.rSm,
                          HeroTransition.playerMatchKey(this.dyn.origVideoBvid)
                        );
                        this.openVideo(
                          this.dyn.origVideoBvid,
                          orig !== null ? orig.videoAid : 0,
                          this.dyn.origVideoTitle,
                          this.dyn.origVideoCover,
                          this.dyn.origAuthorName,
                          orig !== null ? orig.authorMid : 0,
                          orig !== null ? orig.authorFace : ''
                        );
                      })
                    } else if (this.dyn.origItem !== undefined && this.hasPgc(this.dyn.origItem)) {
                      Row({ space: 10 }) {
                        Stack({ alignContent: Alignment.TopStart }) {
                          Image(this.pgcCoverOf(this.dyn.origItem))
                            .id('hl_dynd_opgc_' + this.dyn.id)
                            .width(116)
                            .height(68)
                            .borderRadius(Tokens.rSm)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(Tokens.surface3)
                          Text(this.pgcBadgeOf(this.dyn.origItem))
                            .fontSize(9)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(Tokens.accentInk)
                            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor(Tokens.accent)
                            .margin(4)
                        }
                        .flexShrink(0)
                        Text(this.pgcTitleOf(this.dyn.origItem))
                          .fontSize(Tokens.fsFoot)
                          .fontColor(Tokens.fg)
                          .maxLines(3)
                          .layoutWeight(1)
                      }
                      .width('100%')
                      .onClick(() => {
                        const orig: DynamicFeedItem | null = this.origTarget();
                        if (orig !== null) {
                          this.openBangumi(orig, 'hl_dynd_opgc_' + this.dyn.id, Tokens.rSm);
                        }
                      })
                    } else if (this.dyn.origItem !== undefined && (this.dyn.origItem.liveRoomId ?? 0) > 0) {
                      Row({ space: 10 }) {
                        Image((this.dyn.origItem.liveCover !== undefined && this.dyn.origItem.liveCover !== '')
                          ? this.dyn.origItem.liveCover
                          : this.dyn.origItem.authorFace)
                          .width(104)
                          .height(60)
                          .borderRadius(Tokens.rSm)
                          .objectFit(ImageFit.Cover)
                          .backgroundColor(Tokens.surface3)
                        Column({ space: 4 }) {
                          Text((this.dyn.origItem.liveStatus ?? 1) === 1 ? '直播中' : '未开播')
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                            .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor((this.dyn.origItem.liveStatus ?? 1) === 1 ? Tokens.accent : '#99000000')
                          Text((this.dyn.origItem.liveTitle !== undefined && this.dyn.origItem.liveTitle !== '')
                            ? this.dyn.origItem.liveTitle
                            : (this.dyn.origAuthorName + ' 的直播间'))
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
                        const orig: DynamicFeedItem | null = this.origTarget();
                        if (orig !== null) {
                          this.openLiveRoom(
                            orig.liveRoomId ?? 0,
                            orig.liveTitle ?? '',
                            orig.liveCover ?? '',
                            orig.authorName !== '' ? orig.authorName : this.dyn.origAuthorName,
                            orig.authorMid,
                            orig.authorFace
                          );
                        }
                      })
                    } else if (this.dyn.origItem !== undefined && this.dyn.origItem.images.length === 1) {
                      Image(this.dyn.origItem.images[0])
                        .id('hl_dynd_oimg_' + this.dyn.id + '_0')
                        .width('100%')
                        .constraintSize({ maxHeight: 240 })
                        .borderRadius(Tokens.rSm)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface3)
                        .onClick(() => {
                          if (this.dyn.origItem !== undefined && this.dyn.origItem.images.length > 0) {
                            this.openBigImage(this.dyn.origItem.images[0], 'hl_dynd_oimg_' + this.dyn.id + '_0', Tokens.rSm);
                          }
                        })
                    } else if (this.dyn.origItem !== undefined && this.dyn.origItem.images.length > 1) {
                      Column({ space: 5 }) {
                        ForEach(this.chunkImages(this.dyn.origItem.images), (rowImgs: string[], rIdx: number) => {
                          Row({ space: 5 }) {
                            ForEach(rowImgs, (imgUrl: string, cIdx: number) => {
                              Image(imgUrl)
                                .id('hl_dynd_oimg_' + this.dyn.id + '_' + this.gridFlatIndex(this.dyn.origItem !== undefined ? this.dyn.origItem.images.length : 0, rIdx, cIdx))
                                .layoutWeight(1)
                                .aspectRatio(1)
                                .borderRadius(Tokens.rSm)
                                .objectFit(ImageFit.Cover)
                                .backgroundColor(Tokens.surface3)
                                .onClick(() => {
                                  if (this.dyn.origItem !== undefined && this.dyn.origItem.images.length > 0) {
                                    this.openBigImageGallery(
                                      this.dyn.origItem.images,
                                      this.gridFlatIndex(this.dyn.origItem.images.length, rIdx, cIdx),
                                      Tokens.rSm,
                                      'hl_dynd_oimg_' + this.dyn.id + '_'
                                    );
                                  }
                                })
                            }, (imgUrl: string, cIdx: number) => 'doimg_r' + rIdx + '_c' + cIdx + '_' + imgUrl)
                            if (rowImgs.length < this.gridImageCols(this.dyn.origItem !== undefined ? this.dyn.origItem.images.length : 0)) {
                              Blank().layoutWeight(this.gridImageCols(this.dyn.origItem !== undefined ? this.dyn.origItem.images.length : 0) - rowImgs.length)
                            }
                          }
                          .width('100%')
                        }, (_row: string[], rIdx: number) => 'dorow_' + rIdx + '_' + (this.dyn.origItem !== undefined ? this.dyn.origItem.images.length : 0))
                      }
                      .width('100%')
                    }
                    if (this.dyn.origReserve !== undefined) {
                      DynamicReserveCard({
                        reserve: this.dyn.origReserve,
                        isDetail: true,
                        inRepost: true,
                        authorName: this.dyn.origAuthorName !== '' ? this.dyn.origAuthorName : this.dyn.authorName,
                        authorMid: this.dyn.origReserve.upMid > 0
                          ? this.dyn.origReserve.upMid
                          : (this.dyn.origItem !== undefined ? this.dyn.origItem.authorMid : 0),
                        authorFace: this.dyn.origItem !== undefined ? this.dyn.origItem.authorFace : '',
                        onOpenVideo: (bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                          this.openVideo(bvid, aid, title, cover, upName, upMid, upFace);
                        },
                        onOpenLive: (roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                          this.openLiveRoom(roomId, title, cover, upName, upMid, upFace);
                        }
                      })
                    }
                    if (this.dyn.origItem !== undefined && this.dyn.origItem.upowerQa !== undefined) {
                      DynamicUpowerQaCard({
                        qa: this.dyn.origItem.upowerQa,
                        isDetail: true,
                        inRepost: true,
                        authorName: this.dyn.origAuthorName !== '' ? this.dyn.origAuthorName : this.dyn.authorName,
                        onOpen: (qa: DynamicQaJumpInfo) => {
                          this.openCommentLink({
                            key: qa.url,
                            title: qa.title !== '' ? qa.title : '充电专属问答',
                            url: qa.url,
                            kind: 'upower_qa'
                          }, false);
                        }
                      })
                    }
                  }
                  .width('100%')
                  .padding(12)
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(Tokens.surface2)
                  .alignItems(HorizontalAlign.Start)
                  .clickEffect(this.canOpenOrigDetail() && !this.isLongCommentText(this.dyn.origText)
                    ? { level: ClickEffectLevel.LIGHT, scale: 0.985 } : null)
                  .onClick(() => {
                    this.openOrigDynamic();
                  })
                }

                // 互动栏
                Row() {
                  Row({ space: 5 }) {
                    SymbolGlyph(this.dyn.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                      .fontSize(17)
                      .fontColor([this.dyn.isLiked ? Tokens.accent : Tokens.dim2])
                    Text(Format.count(this.dyn.likeCount))
                      .fontSize(Tokens.fsCaption)
                      .fontColor(this.dyn.isLiked ? Tokens.accent : Tokens.dim2)
                  }
                  .padding({ right: 22, top: 6, bottom: 2 })
                  .onClick(() => {
                    this.toggleDynLike();
                  })

                  Row({ space: 5 }) {
                    SymbolGlyph($r('sys.symbol.message'))
                      .fontSize(17)
                      .fontColor([Tokens.dim2])
                    Text(Format.count(Math.max(this.dyn.commentCount, this.comments.length)))
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                  }
                  .padding({ right: 22, top: 6, bottom: 2 })

                  Row({ space: 5 }) {
                    SymbolGlyph($r('sys.symbol.arrowshape_turn_up_right'))
                      .fontSize(16)
                      .fontColor([Tokens.dim2])
                    Text(Format.count(this.dyn.forwardCount))
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                  }
                  .padding({ right: 20, top: 6, bottom: 2 })
                  .onClick(() => {
                    Haptics.tap();
                    this.repostSheetOpen = true;
                  })

                  if (this.dyn.text !== '') {
                    Text('复制文案')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                      .padding({ left: 2, right: 8, top: 6, bottom: 2 })
                      .onClick(() => {
                        Format.copyText(this.dyn.text);
                        Haptics.soft();
                        Toast.ok('已复制动态内容');
                      })
                  }

                  Blank()
                }
                .width('100%')
                .border({ width: { top: 0.5 }, color: Tokens.lineSoft })
                .padding({ top: 6 })
              }
              .width('100%')
              .padding(16)
              .borderRadius(Tokens.rCard)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))

              // 评论区抬头与按热度/时间排序（紧邻标题左侧排布，避免被右下角悬浮发评论圆钮遮挡）
              Column() {
                Row({ space: 10 }) {
                  Text('评论 ' + Format.count(Math.max(this.dyn.commentCount, this.comments.length)))
                    .fontSize(Tokens.fsSection)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.fg)
                  Row({ space: 6 }) {
                    Text('按热度')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(this.commentSortMode === 3 ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(this.commentSortMode === 3 ? Tokens.accent : Tokens.dim2)
                      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.commentSortMode === 3 ? Tokens.accentSoft : Tokens.surface2)
                      .onClick(() => {
                        if (this.commentSortMode !== 3) {
                          Haptics.tick();
                          this.commentSortMode = 3;
                          void this.loadComments();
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
                        if (this.commentSortMode !== 2) {
                          Haptics.tick();
                          this.commentSortMode = 2;
                          void this.loadComments();
                        }
                      })
                  }
                }
                .width('100%')
                .padding({ top: 4 })

                DafeiyuCommentBanner({
                  oid: this.dyn.commentOid !== '' ? this.dyn.commentOid : this.dyn.id,
                  commentType: this.dyn.commentType > 0 ? this.dyn.commentType : 17,
                  inSheet: false,
                  compact: isCompactWidth(this.winWidthVp) || isCompactHeight(this.winHeightVp) || isSquareOrWideScreen(this.winWidthVp, this.winHeightVp),
                  padTop: 12,
                  onBatchBlock: (mids: number[]) => { this.batchBlockDynAiMids(mids); },
                  onOpenFullSettings: () => { this.stack.pushPathByName('settings_dafeiyu', null); }
                })
              }
              .width('100%')

              if (this.commentsLoading) {
                Column() {
                  LoadingProgress().width(28).height(28).color(Tokens.accent)
                }
                .width('100%')
                .padding({ top: 40, bottom: 40 })
                .alignItems(HorizontalAlign.Center)
              } else if (this.comments.length === 0) {
                EmptyStateView({
                  symbol: $r('sys.symbol.message'),
                  title: '暂无评论',
                  desc: '发一条友善的评论吧'
                })
              } else {
                Column({ space: 10 }) {
                  ForEach(this.comments, (c: CommentItem, idx: number) => {
                    if (this.isAiFolded(c, c.rpid) && c.rpid !== this.highlightMainRpid) {
                      AiCommentFoldBar({
                        reason: c.aiBotReason ?? '',
                        score: c.aiBotScore ?? 0,
                        isRuleHit: c.aiBotRuleHit === true,
                        canBlock: c.mid > 0,
                        onExpand: () => { this.unfoldAiComment(c.rpid); },
                        onBlock: () => { this.blockDynAiCommentUser(c); }
                      })
                    } else {
                    Column({ space: 8 }) {
                      Row({ space: 10 }) {
                        Image(c.avatar)
                          .width(34)
                          .height(34)
                          .borderRadius(17)
                          .objectFit(ImageFit.Cover)
                          .backgroundColor(Tokens.surface2)
                          .onClick(() => {
                            this.openUp(c.mid, c.uname, c.avatar);
                          })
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
                              if (this.isDynUpComment(c)) {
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
                                  .fontSize(9.5)
                                  .fontColor('#FFFFFF')
                                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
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
                              if (this.highlightMainRpid !== '' && c.rpid === this.highlightMainRpid) {
                                Text('定位评论')
                                  .fontSize(9.5)
                                  .fontWeight(FontWeight.Medium)
                                  .fontColor(Tokens.accent)
                                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                                  .borderRadius(4)
                                  .backgroundColor(Tokens.accentSoft)
                                  .margin({ left: 5 })
                                  .flexShrink(0)
                              }
                              if (AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold)) {
                                AiCommentTagBadge({
                                  reason: c.aiBotReason ?? '',
                                  score: c.aiBotScore ?? 0,
                                  isRuleHit: c.aiBotRuleHit === true
                                })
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
                          .alignItems(VerticalAlign.Center)

                          RichEmoteText({
                            content: c.content,
                            fontSizeVal: Tokens.fsBody,
                            fontColorVal: Tokens.fg,
                            lineHeightVal: 20,
                            maxLinesVal: PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(c.content) && !this.isCommentExpanded(c.rpid)
                              ? PrefsStore.settings().commentFoldLines : 0,
                            enableLinks: true,
                            jumpLinks: c.jumpLinks ?? [],
                            onLinkClick: (link: CommentJumpLink) => {
                              this.openCommentLink(link, false);
                            }
                          })

                          if (PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(c.content)) {
                            Text(this.isCommentExpanded(c.rpid) ? '收起' : '展开全文')
                              .fontSize(11.5)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(Tokens.accent)
                              .padding({ top: 2, bottom: 2 })
                              .onClick(() => {
                                this.toggleCommentExpanded(c.rpid);
                              })
                          }

                          if (c.images !== undefined && c.images.length > 0) {
                            CommentImageStrip({
                              images: c.images,
                              thumbSize: 76,
                              keyPrefix: 'dynd_ci_' + c.rpid
                            })
                          }

                          Row({ space: 14 }) {
                            Row({ space: 4 }) {
                              SymbolGlyph(c.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                                .fontSize(14)
                                .fontColor([c.isLiked ? Tokens.accent : Tokens.dim2])
                              Text(Format.count(c.likeCount))
                                .fontSize(11)
                                .fontColor(c.isLiked ? Tokens.accent : Tokens.dim2)
                            }
                            .onClick(() => {
                              this.toggleCommentLike(c, idx);
                            })

                            Text('回复')
                              .fontSize(11)
                              .fontColor(Tokens.dim2)
                              .onClick(() => {
                                Haptics.tap();
                                this.replyToTarget = c;
                                this.commentComposeOpen = true;
                              })

                            if (c.replyCount > 0 && !this.hasDynUpReplied(c)) {
                              Row({ space: 2 }) {
                                Text('共 ' + c.replyCount + ' 条回复')
                                  .fontSize(11.5)
                                  .fontColor(Tokens.accent)
                                SymbolGlyph($r('sys.symbol.chevron_right'))
                                  .fontSize(11)
                                  .fontColor([Tokens.accent])
                              }
                              .onClick(() => {
                                this.openSubReplies(c);
                              })
                            }

                            if (BiliVideoApi.canDeleteComment(c, this.dyn.authorMid)) {
                              Blank()
                              Row({ space: 2 }) {
                                SymbolGlyph($r('sys.symbol.trash'))
                                  .fontSize(12)
                                  .fontColor([Tokens.dim2])
                                Text('删除')
                                  .fontSize(11)
                                  .fontColor(Tokens.dim2)
                              }
                              .padding({ top: 2, bottom: 2, left: 6, right: 2 })
                              .alignItems(VerticalAlign.Center)
                              .onClick(() => {
                                this.confirmDeleteMainComment(c);
                              })
                            }
                          }
                          .width('100%')
                          .alignItems(VerticalAlign.Center)
                          .padding({ top: 4 })

                          if (c.replyCount > 0 && this.hasDynUpReplied(c)) {
                            Row({ space: 4 }) {
                              Text(c.replyCount > 1 ? ('UP主等人共 ' + c.replyCount + ' 条回复') : 'UP主共 1 条回复')
                                .fontSize(11.5)
                                .fontWeight(FontWeight.Medium)
                                .fontColor(Tokens.accent)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .flexShrink(1)
                              SymbolGlyph($r('sys.symbol.chevron_right'))
                                .fontSize(11)
                                .fontColor([Tokens.accent])
                                .flexShrink(0)
                            }
                            .padding({ left: 9, right: 8, top: 5, bottom: 5 })
                            .margin({ top: 2 })
                            .borderRadius(Tokens.rSm)
                            .backgroundColor(Tokens.accentSoft)
                            .alignItems(VerticalAlign.Center)
                            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                            .onClick(() => {
                              this.openSubReplies(c);
                            })
                          }
                        }
                        .layoutWeight(1)
                        .alignItems(HorizontalAlign.Start)
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Top)
                    }
                    .width('100%')
                    .padding(12)
                    .borderRadius(Tokens.rCard)
                    .backgroundColor(Mat.cardBg(this.hdsOn))
                    .border(this.highlightMainRpid !== '' && c.rpid === this.highlightMainRpid
                      ? { width: 1.2, color: Tokens.accent }
                      : Mat.cardBorder(this.hdsOn))
                    .onClick(() => {
                      if ((Date.now() - this.lastCommentLinkTapAt) < 280) {
                        return;
                      }
                      this.openSubReplies(c);
                    })
                    }
                  }, (c: CommentItem) => c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + c.likeCount + '_' + c.replyCount + '_' + (this.isCommentExpanded(c.rpid) ? 'e' : 'c') + '_' + (this.isDynUpComment(c) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + (this.hasDynUpReplied(c) ? 'r' : '') + '_' + (this.highlightMainRpid === c.rpid ? 'hl' : '') + '_' + this.aiCommentFilterMode + '_' + (this.isAiFolded(c, c.rpid) ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? '')) : (AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold) ? ('at' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0)) : 'an')))
                }
                .width('100%')
              }

              Blank().height(this.bottomInset + 86)
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 4 })
          }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        // 悬浮液态玻璃圆形发评论键（横向 Tabs BarPosition.End 作用域激活 API 26 原生 ImmersiveMaterial，随智感握姿左右切换）
        if (SmartGrip.isLeft(this.smartGripOn, this.smartGripSide)) {
          Stack() {
            Tabs({ barPosition: BarPosition.End, barModifier: this.commentFabBarModifier }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.commentFabTabBar())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width('100%')
            .height('100%')
            .clip(false)
            .expandSafeArea([], [])
            .backgroundColor(Color.Transparent)
          }
          .width(this.commentFabSize())
          .height(this.commentFabSize())
          .clip(false)
          .backgroundColor(Color.Transparent)
          .position({
            left: (this.winHeightVp > 100 && this.winHeightVp <= 460) ? 12 : 16,
            bottom: (this.winHeightVp > 100 && this.winHeightVp <= 460) ? Math.max(10, this.bottomInset + 8) : (this.bottomInset + 16)
          })
          .transition(SmartGrip.edgeTransition(true))
        } else {
          Stack() {
            Tabs({ barPosition: BarPosition.End, barModifier: this.commentFabBarModifier }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.commentFabTabBar())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width('100%')
            .height('100%')
            .clip(false)
            .expandSafeArea([], [])
            .backgroundColor(Color.Transparent)
          }
          .width(this.commentFabSize())
          .height(this.commentFabSize())
          .clip(false)
          .backgroundColor(Color.Transparent)
          .position({
            right: (this.winHeightVp > 100 && this.winHeightVp <= 460) ? 12 : 16,
            bottom: (this.winHeightVp > 100 && this.winHeightVp <= 460) ? Math.max(10, this.bottomInset + 8) : (this.bottomInset + 16)
          })
          .transition(SmartGrip.edgeTransition(false))
        }

        Row().width(0).height(0)
          .bindSheet($$this.subSheetOpen, this.subReplyDrawer(), Mat.sheetOpts(this.hdsOn, '74%', () => {
            this.subSheetOpen = false;
          }, false, true, false, this.glassStrength))

        Row().width(0).height(0)
          .bindSheet($$this.repostSheetOpen, this.repostDrawer(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.repostSheetOpen = false;
          }, false, true, false, this.glassStrength))

        Row().width(0).height(0)
          .bindSheet($$this.commentComposeOpen, this.commentComposeDrawer(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.commentComposeOpen = false;
            this.replyToTarget = null;
          }, false, true, false, this.glassStrength))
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
      KeyboardShortcuts.registerBackHandler(this.shortcutId, (): boolean => {
        if (this.commentComposeOpen) {
          this.commentComposeOpen = false;
          this.replyToTarget = null;
          return true;
        }
        if (this.subSheetOpen) {
          this.subSheetOpen = false;
          return true;
        }
        if (this.repostSheetOpen) {
          this.repostSheetOpen = false;
          return true;
        }
        return false;
      });
    })
    .onHidden(() => {
      KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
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
