import { ComponentContent } from '@kit.ArkUI';
import { resolveListColumns, resolvePagePad } from '../../common/Adaptive';
import { AppCtx } from '../../common/AppCtx';
import { ChargedCommentBadge } from '../../common/ChargedCommentBadge';
import { BiliLinkNavigator } from '../../common/BiliLinkNavigator';
import { isShortLinkHostUrl } from '../../common/BiliLinkParser';
import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import {
  EmptyStateView,
  FloatingBarSpec,
  FloatingTextPill,
  FloatingTitlePill,
  GlassSymbolButton,
  TOP_BAR_MASK_DEFAULT,
  TopBarMaskStyle,
  TopGradientBlurBackdrop
} from '../../common/Chrome';
import {
  ActiveMentionSpanQuery,
  buildLocalMentionCandidates,
  buildMentionAtNameToMidPayload,
  CommentMentionUser,
  resolveCommentMentionColor,
  resolveCommentMentionSoftColor
} from '../../common/CommentMentionHelper';
import { CommentMentionPickerBar, syncDraftMentionNames } from '../../common/CommentMentionPickerBar';
import {
  CommentImageStrip,
  CommentPicStrip,
  pickAndUploadCommentPics
} from '../../common/CommentPicHelper';
import {
  COMMENT_SEND_IMMERSIVE_DEFAULT,
  CommentComposerFieldSpec,
  resolveCommentComposerFieldSpec,
  resolveCommentSendGlassActive
} from '../../common/CommentSendGlassPolicy';
import { CommentSendGlassButton } from '../../common/CommentSendGlassUi';
import { EmoteRichInput, EmoteRichInputController } from '../../common/EmoteRichInput';
import {
  FloatingRefreshController,
  FloatingRefreshOverlay,
  createHiddenRefreshContent,
  disposeHiddenRefreshContent
} from '../../common/FloatingRefreshIndicator';
import { FoldableCommentText } from '../../common/FoldableCommentText';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import {
  GLASS_COMMENT_ON_DEFAULT,
  GLASS_REGION_COMMENT,
  GLASS_REGION_SHEET,
  GLASS_SHEET_ON_DEFAULT,
  GlassRegion,
  Mat,
  resolveRegionGlassActive
} from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { PULL_REFRESH_TRIGGER_OFFSET_VP } from '../../common/PullRefreshIndicatorPolicy';
import {
  isBottomAudioMiniBarOccupying,
  resolveSubPageBottomReserveVp
} from '../../common/SafeAreaReservePolicy';
import { VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { EmotePickerBar } from '../../common/RichEmoteText';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { SubReplyLoadPrevBar } from '../../common/SubReplyLoadPrevBar';
import { SubReplyRootBlock } from '../../common/SubReplyRootBlock';
import { SubReplySortBar } from '../../common/SubReplySortBar';
import {
  SubReplyComposerBackdrop,
  SubReplyFloatingFab,
  SubReplyPopupBarHeader,
  subReplyFabPosition,
  subReplyPopupCardBg,
  subReplyPopupCardBorder,
  subReplyPopupCardEffect,
  subReplyPopupCardShadow
} from '../../common/SubReplyComposerUi';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  ArticleDetailRouteParam,
  CommentItem,
  CommentJumpLink,
  CommentJumpTarget,
  DynamicDetailRouteParam,
  DynamicFeedItem,
  MessageFeedItem,
  PlayerRouteParam,
  UpSpaceRouteParam,
  UploadedDynPic,
  WhisperChatRouteParam,
  WhisperSessionItem
} from '../../common/Types';
import {
  BiliUserApi,
  MessageFeedFetchResult,
  MessageUnreadBreakdown,
  UnreadWhisperTarget,
  WhisperSessionsResult
} from '../../core/api/BiliUserApi';
import { BiliVideoApi, CommentThreadResult } from '../../core/api/BiliVideoApi';
import {
  buildChargedCommentStateSig,
  isChargedComment,
  resolveChargedCommentBadgeText,
  resolveChargedCommentToastText
} from '../../core/comment/ChargedCommentRules';
import { CommentThreadController } from '../../core/comment/CommentThreadController';
import {
  FlatCommentSpacingMetrics,
  resolveFlatCommentSpacing
} from '../../core/comment/CommentSpacingPolicy';
import {
  COMMENT_LONG_PRESS_DURATION_MS,
  CommentTapGuardState,
  createCommentTapGuardState,
  markCommentCardTouchDown,
  markCommentCardTouchFinish,
  markCommentLongPressEnd,
  markCommentLongPressStart,
  markCommentTextCopied,
  markCommentTextSelectionChange,
  resetCommentTapGuard,
  resolveCommentCopyToastText,
  shouldEnableCommentTextSelection,
  shouldEnableWholeCommentLongPress
} from '../../core/comment/CommentCopyPolicy';
import {
  hasSubReplyPendingDraft,
  isSubReplyFabMode,
  resolveSubReplyBackStep,
  resolveSubReplyEmptyHint,
  resolveSubReplyFabAnchorLeft,
  resolveSubReplyListBottomPadVp,
  shouldInterceptSubReplySheetDismissReason,
  shouldShowSubReplyFab,
  shouldShowSubReplyInlineBar,
  shouldShowSubReplyPopupComposer,
  shouldSpringBackSubReplySheetOnDismiss,
  SubReplyBackStep
} from '../../core/comment/SubReplyInputPolicy';
import {
  buildCommentUpSpaceRoute,
  cloneCommentWithReplyDelta,
  CommentJumpMatch,
  computeSubReplyTargetListIndex,
  resolveCommentJumpMatch,
  SUB_REPLY_SORT_DEFAULT,
  toggleIdInList
} from '../../core/comment/CommentThreadHelpers';
import { HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import { BiliHttp } from '../../core/net/BiliHttp';
import { avToBv, bvToAv } from '../../core/net/Md5';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  SubReplySheetBoxLayout,
  SubReplySheetChromePolicy,
  VideoListBoxLayout,
  resolvePlayerPanelUsesSurfaceBg,
  resolveSubReplySheetBoxLayout,
  resolveSubReplySheetChrome,
  resolveVideoListBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';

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
  @StorageLink(StorageKeys.AUDIO_ACTIVE) audioActive: boolean = false;
  @StorageLink(StorageKeys.AUDIO_PLAYER_SHEET_OPEN) audioPlayerSheetOpen: boolean = false;
  @StorageLink(StorageKeys.AUDIO_MINI_RIGHT_MODE) audioMiniRightMode: boolean = false;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_COMMENT_ON) glassCommentOn: boolean = GLASS_COMMENT_ON_DEFAULT;
  @StorageLink(StorageKeys.COMMENT_SEND_IMMERSIVE) commentSendImmersive: boolean = COMMENT_SEND_IMMERSIVE_DEFAULT;
  @StorageLink(StorageKeys.GLASS_SHEET_ON) glassSheetOn: boolean = GLASS_SHEET_ON_DEFAULT;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private msgListBox(): VideoListBoxLayout {
    return resolveVideoListBoxLayout(
      this.playerInfoBoxStyle,
      resolveListColumns(this.winWidthVp),
      resolvePagePad(this.winWidthVp)
    );
  }

  private msgPageRootBg(): string {
    return resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark) ? this.pal.surface : this.pal.bg;
  }
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('commentEnterToSend') commentEnterToSend: boolean = PrefsStore.settings().commentEnterToSend;
  @StorageLink(StorageKeys.COMMENT_CARD_SPACING) commentCardSpacing: string = PrefsStore.settings().commentCardSpacing;
  @StorageLink(StorageKeys.COMMENT_COPY_MODE) commentCopyMode: string = PrefsStore.settings().commentCopyMode;
  @StorageLink(StorageKeys.SUB_REPLY_INPUT_MODE) subReplyInputMode: string = PrefsStore.settings().subReplyInputMode;
  @StorageLink(StorageKeys.DOCK_GLASS_STRENGTH) glassStrength: number = 80;
  @StorageLink(StorageKeys.SMART_GRIP_ON) smartGripOn: boolean = false;
  @StorageLink(StorageKeys.SMART_GRIP_SIDE) smartGripSide: string = 'right';
  @StorageLink(StorageKeys.WIN_HEIGHT_VP) winHeightVp: number = 844;
  @StorageLink('filterRev') @Watch('onFilterSettingsRev') filterRev: number = 0;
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
  private pullRefreshWhisperCtrl: FloatingRefreshController = new FloatingRefreshController();
  private pullRefreshReplyCtrl: FloatingRefreshController = new FloatingRefreshController();
  private pullRefreshAtCtrl: FloatingRefreshController = new FloatingRefreshController();
  private pullRefreshLikeCtrl: FloatingRefreshController = new FloatingRefreshController();
  private hiddenRefreshWhisper: ComponentContent<Object> | undefined = undefined;
  private hiddenRefreshReply: ComponentContent<Object> | undefined = undefined;
  private hiddenRefreshAt: ComponentContent<Object> | undefined = undefined;
  private hiddenRefreshLike: ComponentContent<Object> | undefined = undefined;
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
  @State private expandedThreadCommentIds: string[] = [];
  @State private threadSubLoading: boolean = false;
  @State private threadLoadingMore: boolean = false;
  @State private threadHasMore: boolean = false;
  @State private threadHasPrev: boolean = false;
  @State private threadLoadingPrev: boolean = false;
  @State private threadSortMode: number = SUB_REPLY_SORT_DEFAULT;
  @State private threadHighlightRpid: string = '';
  @State private threadReplyTarget: CommentItem | null = null;
  @State private threadDraft: string = '';
  private readonly threadInputCtrl: EmoteRichInputController = new EmoteRichInputController();
  private readonly threadCopyTapGuard: CommentTapGuardState = createCommentTapGuardState();
  @State private threadPics: UploadedDynPic[] = [];
  @State private threadUploading: boolean = false;
  @State private threadEmoteOpen: boolean = false;
  @State private threadComposerOpen: boolean = false;
  @State private threadMentionQuery: ActiveMentionSpanQuery | null = null;
  @State private threadMentionDismissedStart: number = -1;
  @State private threadMentionNames: string[] = [];
  private threadSelectedMentions: Record<string, number> = {};
  @State private threadSourceMsg: MessageFeedItem | null = null;
  private threadReqSeq: number = 0;
  private threadComposerFocusTimer: number = -1;
  private threadScrollTimer: number = -1;

  private clearThreadComposerFocusTimer(): void {
    if (this.threadComposerFocusTimer >= 0) {
      clearTimeout(this.threadComposerFocusTimer);
      this.threadComposerFocusTimer = -1;
    }
  }

  private clearThreadScrollTimer(): void {
    if (this.threadScrollTimer >= 0) {
      clearTimeout(this.threadScrollTimer);
      this.threadScrollTimer = -1;
    }
  }

  private isThreadFabAnchoredLeft(): boolean {
    return resolveSubReplyFabAnchorLeft(this.smartGripOn, this.smartGripSide);
  }

  private isThreadCompactViewport(): boolean {
    return this.winHeightVp > 100 && this.winHeightVp <= 460;
  }

  private openThreadComposerAndFocus(): void {
    if (isSubReplyFabMode(this.subReplyInputMode)) {
      if (!this.threadComposerOpen) {
        this.threadComposerOpen = true;
      }
      this.clearThreadComposerFocusTimer();
      this.threadComposerFocusTimer = setTimeout(() => {
        this.threadComposerFocusTimer = -1;
        if (!this.pageDisposed && this.threadSheetOpen && this.threadComposerOpen) {
          try {
            focusControl.requestFocus('msg_thread_reply_input');
          } catch (_e) {
          }
        }
      }, 60);
      return;
    }
    try {
      focusControl.requestFocus('msg_thread_reply_input');
    } catch (_e) {
    }
  }

  private collapseThreadComposer(): void {
    this.clearThreadComposerFocusTimer();
    this.threadInputCtrl.stopEditing();
    this.threadEmoteOpen = false;
    this.threadComposerOpen = false;
  }
  private threadScroller: Scroller = new Scroller();
  private readonly threadCtrl: CommentThreadController = new CommentThreadController('msg');
  private pageDisposed: boolean = false;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('messages');
  @State private hdrEntered: boolean = true;
  private sweepTimer: number = -1;

  aboutToAppear(): void {
    const uiCtx: UIContext = this.getUIContext();
    this.hiddenRefreshWhisper = createHiddenRefreshContent(uiCtx);
    this.hiddenRefreshReply = createHiddenRefreshContent(uiCtx);
    this.hiddenRefreshAt = createHiddenRefreshContent(uiCtx);
    this.hiddenRefreshLike = createHiddenRefreshContent(uiCtx);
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

  private onFilterSettingsRev(): void {
    if (this.pageDisposed || this.filterRev < 0) {
      return;
    }
    if (this.threadRoot !== null && HomeFilterEngine.isCommentBlockedByLocalUser(this.threadRoot)) {
      this.threadSheetOpen = false;
      this.threadRoot = null;
      this.threadReplies = [];
      this.threadReplyTarget = null;
      this.threadCtrl.invalidateSubSession();
      return;
    }
    if (this.threadReplies.length > 0) {
      const filtered: CommentItem[] = HomeFilterEngine.filterLocalBlockedComments(this.threadReplies);
      if (filtered !== this.threadReplies) {
        this.threadReplies = filtered;
        if (this.threadReplyTarget !== null && HomeFilterEngine.isCommentBlockedByLocalUser(this.threadReplyTarget)) {
          this.threadReplyTarget = null;
        }
      }
    }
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
      const clearedBaseline: number = Math.max(this.lastServerWhisperUnread, this.unreadWhisper, this.hiddenWhisperUnread);
      try {
        await BiliUserApi.clearWhisperPageUnread(1);
      } catch (_pageErr) {
      }
      let targets: UnreadWhisperTarget[] = [];
      try {
        targets = await BiliUserApi.fetchUnreadWhisperTargets();
      } catch (_targetErr) {
        targets = [];
      }
      const batchSize: number = 4;
      for (let i = 0; i < targets.length; i += batchSize) {
        const batch: UnreadWhisperTarget[] = targets.slice(i, i + batchSize);
        await Promise.all(
          batch.map((t: UnreadWhisperTarget) => BiliUserApi.ackWhisperSession(t.talkerId, t.maxSeqno, t.sessionType))
        );
      }
      const refreshed: boolean = await this.reloadWhisperAfterClear();
      if (!this.pageDisposed) {
        const visibleSum: number = this.visibleWhisperUnreadSum(this.sessions);
        const whisperTabLoaded: boolean = this.loadedTabs.has('whisper');
        const fullyCleared: boolean = refreshed && this.hiddenWhisperUnread <= 0 &&
          (!whisperTabLoaded || visibleSum === 0);
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
        if (fullyCleared) {
          BiliUserApi.markMessageUnreadKindCleared('whisper', clearedBaseline);
          Haptics.success();
          Toast.ok('已标记私信未读为已读');
        } else {
          Haptics.warn();
          Toast.err('标记已读未完成，请稍后重试');
        }
      }
    } catch (_e) {
      if (!this.pageDisposed) {
        Haptics.warn();
        Toast.err('标记已读失败，请稍后重试');
      }
    } finally {
      if (!this.pageDisposed) {
        this.clearingHiddenWhisper = false;
      }
    }
  }

  /** 整页已读后重新拉取会话列表与未读汇总，仅在服务端明确确认后更新本地未读状态 */
  private async reloadWhisperAfterClear(): Promise<boolean> {
    this.unreadFetchSeq += 1;
    const needSessions: boolean = this.loadedTabs.has('whisper') || this.sessions.length > 0;
    const bdPromise: Promise<MessageUnreadBreakdown> = BiliUserApi.fetchMessageUnreadBreakdown();
    const emptySessions: WhisperSessionsResult = { ok: true, items: [] };
    const sessionsPromise: Promise<WhisperSessionsResult> = needSessions
      ? BiliUserApi.fetchWhisperSessionsResult()
      : Promise.resolve(emptySessions);
    const bd: MessageUnreadBreakdown = await bdPromise;
    const sessionsRes: WhisperSessionsResult = await sessionsPromise;
    if (this.pageDisposed || !bd.whisperOk || !sessionsRes.ok) {
      return false;
    }
    if (needSessions) {
      this.sessions = sessionsRes.items;
      this.serverWhisperFetched = true;
    }
    const visibleSum: number = this.visibleWhisperUnreadSum(this.sessions);
    const nextHidden: number = needSessions ? Math.max(0, bd.whisper - visibleSum) : bd.whisper;
    const nextWhisper: number = needSessions ? visibleSum + nextHidden : bd.whisper;
    this.hiddenWhisperUnread = nextHidden;
    this.unreadWhisper = nextWhisper;
    this.lastServerWhisperUnread = bd.whisper;
    AppStorage.setOrCreate('msgUnreadWhisper', nextWhisper);
    this.syncMineUnreadTotal();
    return true;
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
    this.pullRefreshWhisperCtrl.reset();
    this.pullRefreshReplyCtrl.reset();
    this.pullRefreshAtCtrl.reset();
    this.pullRefreshLikeCtrl.reset();
    disposeHiddenRefreshContent(this.hiddenRefreshWhisper);
    disposeHiddenRefreshContent(this.hiddenRefreshReply);
    disposeHiddenRefreshContent(this.hiddenRefreshAt);
    disposeHiddenRefreshContent(this.hiddenRefreshLike);
    this.hiddenRefreshWhisper = undefined;
    this.hiddenRefreshReply = undefined;
    this.hiddenRefreshAt = undefined;
    this.hiddenRefreshLike = undefined;
    resetCommentTapGuard(this.threadCopyTapGuard);
    this.pageTrans.unbind();
    Motion.endTransitionPriority('msg_swiper');
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
    this.clearProgrammaticTimer();
    this.clearDragGuardTimer();
    this.clearThreadComposerFocusTimer();
    this.clearThreadScrollTimer();
    this.threadCtrl.dispose();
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
        if (!isPullRefresh) {
          await Motion.awaitTransitionSettle(500);
        }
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
        if (!isPullRefresh) {
          await Motion.awaitTransitionSettle(500);
        }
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

  private resetInactivePullRefreshIndicators(activeKind: string): void {
    if (activeKind !== 'whisper' && !this.refreshingWhisper) {
      this.pullRefreshWhisperCtrl.reset();
    }
    if (activeKind !== 'reply' && !this.refreshingReply) {
      this.pullRefreshReplyCtrl.reset();
    }
    if (activeKind !== 'at' && !this.refreshingAt) {
      this.pullRefreshAtCtrl.reset();
    }
    if (activeKind !== 'like' && !this.refreshingLike) {
      this.pullRefreshLikeCtrl.reset();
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
    this.resetInactivePullRefreshIndicators(nextId);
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
      pushFreshPlayerRoute(this.stack, bp);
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
      pushFreshPlayerRoute(this.stack, vp);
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
    if (rawUri !== '' && isShortLinkHostUrl(rawUri)) {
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

  private isThreadCommentExpanded(key: string): boolean {
    return this.expandedThreadCommentIds.indexOf(key) >= 0;
  }

  private toggleThreadCommentExpanded(key: string): void {
    Haptics.tick();
    this.expandedThreadCommentIds = toggleIdInList(this.expandedThreadCommentIds, key);
  }

  private openQuickCommentDrawer(m: MessageFeedItem, jump: CommentJumpTarget): void {
    const seq: number = ++this.threadReqSeq;
    this.threadSourceMsg = m;
    this.threadRoot = null;
    this.threadReplies = [];
    this.expandedThreadCommentIds = [];
    this.threadError = '';
    this.threadLoading = true;
    this.threadSubLoading = false;
    this.threadLoadingMore = false;
    this.threadHasMore = false;
    this.threadHasPrev = false;
    this.threadLoadingPrev = false;
    this.clearThreadScrollTimer();
    this.threadSortMode = this.threadCtrl.bindExternalSubThread(SUB_REPLY_SORT_DEFAULT, 1);
    this.threadHighlightRpid = jump.targetRpid !== '' ? jump.targetRpid : jump.rootId;
    this.threadReplyTarget = null;
    this.threadDraft = '';
    this.threadPics = [];
    this.threadUploading = false;
    this.threadEmoteOpen = false;
    this.threadComposerOpen = false;
    this.clearThreadComposerFocusTimer();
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
      this.threadHasPrev = tr.hasPrev === true;
      this.threadLoadingPrev = false;
      this.threadSortMode = this.threadCtrl.bindExternalSubThread(SUB_REPLY_SORT_DEFAULT, 1);
      const match: CommentJumpMatch = resolveCommentJumpMatch(tr.replies, tr.root.rpid, this.threadHighlightRpid);
      const matchedSub: CommentItem | null = match.matchedSub;
      this.threadReplyTarget = (matchedSub !== null && jump.autoReply !== false) ? matchedSub : null;
      this.threadComposerOpen = this.threadReplyTarget !== null && isSubReplyFabMode(this.subReplyInputMode);
      const targetIdx: number = computeSubReplyTargetListIndex(
        tr.replies, tr.root.rpid, this.threadHighlightRpid, true, this.threadHasPrev && tr.replies.length > 0
      );
      if (targetIdx >= 0) {
        this.clearThreadScrollTimer();
        this.threadScrollTimer = setTimeout(() => {
          this.threadScrollTimer = -1;
          if (!this.pageDisposed && this.threadSheetOpen) {
            try {
              this.threadScroller.scrollToIndex(targetIdx, false, ScrollAlign.CENTER);
            } catch (_e) {
            }
          }
        }, 150);
      }
    });
  }

  private switchThreadReplySort(mode: number): void {
    if (this.threadRoot === null) {
      return;
    }
    this.clearThreadScrollTimer();
    this.threadCtrl.switchSubReplySort({
      root: this.threadRoot,
      nextMode: mode,
      fallbackUpMid: 0,
      getActiveRootRpid: (): string => this.threadRoot !== null ? this.threadRoot.rpid : '',
      onStart: (effectiveSort: number) => {
        this.threadHighlightRpid = '';
        this.threadSortMode = effectiveSort;
        this.threadHasMore = true;
        this.threadHasPrev = false;
        this.threadLoadingPrev = false;
        this.threadLoadingMore = false;
        this.threadSubLoading = true;
        this.threadReplies = [];
      },
      onResult: (list: CommentItem[], hasMore: boolean) => {
        this.threadReplies = list;
        this.threadHasMore = hasMore;
        this.threadSubLoading = false;
        try {
          this.threadScroller.scrollToIndex(0, false);
        } catch (_se) {
        }
      }
    });
  }

  private loadMoreThreadReplies(): void {
    if (this.threadRoot === null || this.threadLoading || this.threadSubLoading || this.threadLoadingMore || !this.threadHasMore) {
      return;
    }
    void this.threadCtrl.loadMoreSubReplies({
      root: this.threadRoot,
      fallbackUpMid: 0,
      getActiveRootRpid: (): string => this.threadRoot !== null ? this.threadRoot.rpid : '',
      getCurrentList: (): CommentItem[] => this.threadReplies,
      onStart: () => {
        this.threadLoadingMore = true;
      },
      onMerged: (nextList: CommentItem[], _newlyFetched: CommentItem[], hasMore: boolean) => {
        this.threadReplies = nextList;
        this.threadHasMore = hasMore;
      },
      onFinish: () => {
        this.threadLoadingMore = false;
      }
    });
  }

  private loadPrevThreadReplies(): void {
    if (this.threadRoot === null || this.threadLoading || this.threadSubLoading || this.threadLoadingPrev || !this.threadHasPrev) {
      return;
    }
    const activeRootRpid: string = this.threadRoot.rpid;
    void this.threadCtrl.loadPrevSubReplies({
      root: this.threadRoot,
      fallbackUpMid: 0,
      getActiveRootRpid: (): string => this.threadRoot !== null ? this.threadRoot.rpid : '',
      getCurrentList: (): CommentItem[] => this.threadReplies,
      onStart: () => {
        this.threadLoadingPrev = true;
      },
      onPrepended: (nextList: CommentItem[], _newlyFetched: CommentItem[], addedCount: number, hasPrev: boolean) => {
        this.threadReplies = nextList;
        this.threadHasPrev = hasPrev;
        if (addedCount > 0) {
          const leading: number = 1 + (hasPrev ? 1 : 0);
          const boundaryIdx: number = leading + addedCount;
          this.clearThreadScrollTimer();
          this.threadScrollTimer = setTimeout(() => {
            this.threadScrollTimer = -1;
            if (!this.pageDisposed && this.threadSheetOpen &&
              this.threadRoot !== null && this.threadRoot.rpid === activeRootRpid) {
              try {
                this.threadScroller.scrollToIndex(boundaryIdx, false, ScrollAlign.CENTER);
              } catch (_e) {
              }
            }
          }, 40);
        }
      },
      onFinish: () => {
        this.threadLoadingPrev = false;
      }
    });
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
            isCharged: cur.isCharged, chargedDesc: cur.chargedDesc,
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
            isCharged: cur.isCharged, chargedDesc: cur.chargedDesc,
            sign: cur.sign, vipStatus: cur.vipStatus, officialVerify: cur.officialVerify,
            aiBotScore: cur.aiBotScore, aiBotReason: cur.aiBotReason, aiBotRuleHit: cur.aiBotRuleHit,
            rootRpid: cur.rootRpid, parentRpid: cur.parentRpid, dialogRpid: cur.dialogRpid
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

  private isThreadMentionPickerVisible(): boolean {
    return this.threadMentionQuery !== null &&
      this.threadMentionQuery.replaceStart !== this.threadMentionDismissedStart;
  }

  private localThreadMentionCandidates(): CommentMentionUser[] {
    const extra: CommentItem[] = [];
    if (this.threadRoot !== null) {
      extra.push(this.threadRoot);
    }
    if (this.threadReplyTarget !== null) {
      extra.push(this.threadReplyTarget);
    }
    return buildLocalMentionCandidates(0, '', '', this.threadReplies, extra, 12);
  }

  private handleThreadMentionButtonTap(): void {
    Haptics.tick();
    if (this.isThreadMentionPickerVisible()) {
      this.threadMentionDismissedStart = this.threadMentionQuery !== null ? this.threadMentionQuery.replaceStart : -1;
      return;
    }
    if (this.threadEmoteOpen) {
      this.threadEmoteOpen = false;
    }
    if (this.threadMentionQuery !== null) {
      this.threadMentionDismissedStart = -1;
      return;
    }
    this.threadMentionDismissedStart = -1;
    this.threadInputCtrl.insertText('@');
  }

  private handlePickThreadMention(u: CommentMentionUser): void {
    const q: ActiveMentionSpanQuery | null = this.threadMentionQuery;
    this.threadSelectedMentions[u.uname] = u.mid;
    this.threadMentionQuery = null;
    this.threadMentionDismissedStart = -1;
    this.threadInputCtrl.insertMention(
      u.uname,
      q !== null ? q.replaceStart : -1,
      q !== null ? q.replaceEnd : -1
    );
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
    const targetRpid: string = childTarget !== null ? childTarget.rpid : '';
    const parentId: string = childTarget !== null ? childTarget.rpid : root.rpid;
    const pics: UploadedDynPic[] = this.threadPics.slice();
    const atMap: Record<string, number> = buildMentionAtNameToMidPayload(raw, this.threadSelectedMentions);
    Haptics.confirm();
    void BiliVideoApi.postComment(
      root.oid, root.type, finalMsg, root.rpid, parentId, pics, Object.keys(atMap).length > 0 ? atMap : undefined
    ).then((ok: boolean) => {
      if (this.pageDisposed) {
        return;
      }
      if (ok) {
        this.threadDraft = '';
        this.threadPics = [];
        this.threadReplyTarget = null;
        this.threadEmoteOpen = false;
        this.threadComposerOpen = false;
        this.threadMentionQuery = null;
        this.threadMentionDismissedStart = -1;
        this.threadMentionNames = [];
        this.threadSelectedMentions = {};
        this.clearThreadComposerFocusTimer();
        this.threadInputCtrl.stopEditing();
        Haptics.success();
        Toast.ok(pics.length > 0 ? '带图回复已发送' : '回复已发送');
        const posted: CommentItem | null = BiliVideoApi.lastPostedComment;
        if (this.threadRoot !== null && this.threadRoot.rpid === root.rpid) {
          this.threadRoot = cloneCommentWithReplyDelta(this.threadRoot, 1, '', false, posted);
        }
        this.threadCtrl.refreshSubRepliesAfterPost({
          root: root,
          posted: posted,
          replyTargetRpid: targetRpid,
          fallbackUpMid: 0,
          currentHasPrev: this.threadHasPrev,
          currentHasMore: this.threadHasMore,
          getActiveRootRpid: (): string => this.threadRoot !== null ? this.threadRoot.rpid : '',
          getCurrentList: (): CommentItem[] => this.threadReplies,
          onResult: (nextList: CommentItem[], hasMore: boolean, preservePosition?: boolean) => {
            if (nextList.length > 0) {
              this.threadReplies = nextList;
              this.threadHasMore = hasMore;
              if (preservePosition !== true) {
                this.threadHasPrev = false;
                this.threadLoadingPrev = false;
              }
            }
          }
        });
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '发送回复失败');
      }
    });
  }

  private openThreadCommentAuthorSpace(c: CommentItem): void {
    const up: UpSpaceRouteParam | null = buildCommentUpSpaceRoute(c);
    if (up === null) {
      return;
    }
    Haptics.tap();
    this.threadSheetOpen = false;
    this.stack.pushPathByName('up_space', up);
  }

  @Builder
  quickCommentDrawer() {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(this.threadRoot !== null ? ('回复 @' + PrefsStore.formatUpName(this.threadRoot.mid, this.threadRoot.uname)) : '评论详情')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.threadRoot !== null) {
            Text('共 ' + Math.max(this.threadRoot.replyCount, this.threadReplies.length) + ' 条回复')
              .fontSize(11)
              .fontColor(this.pal.dim2)
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.threadSourceMsg !== null && resolveMessageTarget(this.threadSourceMsg).route !== 'comment_sheet' && resolveMessageTarget(this.threadSourceMsg).route !== 'none') {
          Text('查看原内容')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(this.threadCommentBox().chipRadius)
            .backgroundColor(this.pal.accentSoft)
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
            .fontColor([this.pal.dim])
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(this.pal.surface2)
        .onClick(() => {
          this.threadSheetOpen = false;
        })
      }
      .width('100%')
      .padding({
        left: this.threadCommentBox().continuous ? this.threadCommentBox().padH : 16,
        right: this.threadCommentBox().continuous ? this.threadCommentBox().padH : 16,
        top: this.threadCommentBox().continuous ? 16 : 20,
        bottom: this.threadCommentBox().continuous ? 10 : 12
      })
      .border({ width: { bottom: 0.5 }, color: this.pal.lineSoft })

      if (!this.threadLoading && this.threadRoot !== null && this.threadError === '') {
        SubReplySortBar({
          sortMode: this.threadSortMode,
          idPrefix: 'msg',
          horizontalPad: 16,
          onSelectSort: (mode: number) => {
            this.switchThreadReplySort(mode);
          }
        })
      }

      Stack({ alignContent: Alignment.TopStart }) {
        Column() {
      if (this.threadLoading) {
        Column({ space: 8 }) {
          LoadingProgress().width(28).height(28).color(this.pal.accent)
          Text('正在定位评论...').fontSize(Tokens.fsCaption).fontColor(this.pal.dim2)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.threadError !== '' || this.threadRoot === null) {
        Column({ space: 8 }) {
          Text(this.threadError !== '' ? this.threadError : '未找到对应评论，可能已被删除')
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.dim2)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: this.threadCommentBox().listSpace, scroller: this.threadScroller }) {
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
                this.openThreadCommentAuthorSpace(rc);
              },
              onOpenLink: (link: CommentJumpLink) => {
                void BiliLinkNavigator.open({
                  stack: this.stack,
                  rawUrl: link.url !== '' ? link.url : link.key,
                  titleHint: link.title,
                  linkKind: link.kind,
                  picUrls: link.picUrls,
                  picRid: link.picRid,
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
                this.openThreadComposerAndFocus();
              }
            })
          }

          if (this.threadReplies.length === 0 && this.threadSubLoading) {
            ListItem() {
              Column() {
                LoadingProgress().width(24).height(24).color(this.pal.accent)
              }
              .width('100%')
              .padding({ top: 32, bottom: 24 })
              .alignItems(HorizontalAlign.Center)
            }
          } else if (this.threadReplies.length === 0 && !this.threadSubLoading) {
            ListItem() {
              Column() {
                Text(resolveSubReplyEmptyHint(this.subReplyInputMode, this.isThreadFabAnchoredLeft()))
                  .fontSize(Tokens.fsFoot)
                  .fontColor(this.pal.dim2)
              }
              .width('100%')
              .padding({ top: 32, bottom: 24 })
              .alignItems(HorizontalAlign.Center)
            }
          }

          if (this.threadHasPrev && this.threadReplies.length > 0) {
            ListItem() {
              SubReplyLoadPrevBar({
                loading: this.threadLoadingPrev,
                idPrefix: 'msg',
                onLoadPrev: () => {
                  this.loadPrevThreadReplies();
                }
              })
            }
          }

          ForEach(this.threadReplies, (c: CommentItem, idx: number) => {
            ListItem() {
              Row({ space: this.threadCommentBox().rowGap }) {
                VerifiedAvatarView({
                  srcUrl: c.avatar,
                  avatarSize: this.threadCommentBox().avatarSize,
                  officialVerify: c.officialVerify ?? -1,
                  onTap: () => {
                    this.openThreadCommentAuthorSpace(c);
                  }
                })
                  .id('msg_sub_avatar_' + c.rpid)
                  .accessibilityText('查看 ' + PrefsStore.formatUpName(c.mid, c.uname) + ' 的主页')
                Column({ space: this.threadCommentBox().contentGap }) {
                  Row({ space: 6 }) {
                    Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                      Text(PrefsStore.formatUpName(c.mid, c.uname))
                        .fontSize(Tokens.fsCaption)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal.dim)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .flexShrink(1)
                        .onClick(() => {
                          this.openThreadCommentAuthorSpace(c);
                        })
                      if (this.threadHighlightRpid !== '' && c.rpid === this.threadHighlightRpid) {
                        Text('定位回复')
                          .fontSize(9.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.pal.accent)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(this.pal.accentSoft)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                    }
                    .layoutWeight(1)
                    Text(Format.relativeTime(c.ctime))
                      .fontSize(10.5)
                      .fontColor(this.pal.dim2)
                      .maxLines(1)
                      .flexShrink(0)
                  }
                  .width('100%')
                  if (isChargedComment(c)) {
                    ChargedCommentBadge({
                      label: resolveChargedCommentBadgeText(c, false),
                      toastHint: resolveChargedCommentToastText(c),
                      badgeId: 'msg_sub_charged_badge_' + c.rpid
                    })
                  }
                  FoldableCommentText({
                    content: c.content,
                    fontSizeVal: Tokens.fsBody,
                    fontColorVal: this.pal.fg,
                    lineHeightVal: 20,
                    enableLinks: true,
                    jumpLinks: c.jumpLinks ?? [],
                    copyable: shouldEnableCommentTextSelection(this.commentCopyMode),
                    expanded: this.isThreadCommentExpanded('msub_' + c.rpid),
                    sceneKey: 'msg_sub',
                    toggleId: 'msg_sub_comment_fold_btn_' + c.rpid,
                    compactToggle: this.isThreadCompactViewport(),
                    copyTapGuard: this.threadCopyTapGuard,
                    onToggleExpanded: () => {
                      this.toggleThreadCommentExpanded('msub_' + c.rpid);
                    },
                    onSelectionActiveChange: (active: boolean) => {
                      markCommentTextSelectionChange(this.threadCopyTapGuard, active, Date.now());
                    },
                    onCopyText: (_copied: string) => {
                      markCommentTextCopied(this.threadCopyTapGuard, Date.now());
                    },
                    onLinkClick: (link: CommentJumpLink) => {
                      void BiliLinkNavigator.open({
                        stack: this.stack,
                        rawUrl: link.url !== '' ? link.url : link.key,
                        titleHint: link.title,
                        linkKind: link.kind,
                        picUrls: link.picUrls,
                        picRid: link.picRid,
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
                        .fontColor([c.isLiked ? this.pal.accent : this.pal.dim2])
                      Text(c.likeCount > 0 ? Format.count(c.likeCount) : '赞')
                        .fontSize(12)
                        .fontWeight(c.isLiked ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor(c.isLiked ? this.pal.accent : this.pal.dim2)
                    }
                    .constraintSize({ minWidth: 50, minHeight: this.threadCommentSpacing().actionMinHeight })
                    .padding({ top: this.threadCommentSpacing().actionPadV, bottom: this.threadCommentSpacing().actionPadV, left: 8, right: 12 })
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
                        .fontColor([this.pal.dim2])
                      Text('回复')
                        .fontSize(12)
                        .fontColor(this.pal.dim2)
                    }
                    .constraintSize({ minWidth: 62, minHeight: this.threadCommentSpacing().actionMinHeight })
                    .padding({ top: this.threadCommentSpacing().actionPadV, bottom: this.threadCommentSpacing().actionPadV, left: 10, right: 12 })
                    .borderRadius(Tokens.rSm)
                    .justifyContent(FlexAlign.Center)
                    .alignItems(VerticalAlign.Center)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                    .onClick(() => {
                      Haptics.tap();
                      this.threadReplyTarget = c;
                      this.openThreadComposerAndFocus();
                    })

                    if (BiliVideoApi.canDeleteComment(c, 0)) {
                      Blank()
                      Row({ space: 3 }) {
                        SymbolGlyph($r('sys.symbol.trash'))
                          .fontSize(13)
                          .fontColor([this.pal.dim2])
                        Text('删除')
                          .fontSize(11.5)
                          .fontColor(this.pal.dim2)
                      }
                      .constraintSize({ minHeight: this.threadCommentSpacing().secondaryActionMinHeight })
                      .padding({ top: this.threadCommentSpacing().secondaryActionPadV, bottom: this.threadCommentSpacing().secondaryActionPadV, left: 8, right: 6 })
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
              .padding({
                left: this.threadCommentBox().padH,
                right: this.threadCommentBox().padH,
                top: this.threadCommentBox().padTop,
                bottom: this.threadCommentBox().padBottom
              })
              .backgroundColor(this.threadHighlightRpid !== '' && c.rpid === this.threadHighlightRpid ? this.pal.accentSoft : Color.Transparent)
              .border(this.threadCommentBox().showBottomDivider
                ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
                : { width: 0, color: Color.Transparent })
              .alignItems(VerticalAlign.Top)
              .onTouch((ev: TouchEvent) => {
                if (ev.type === TouchType.Down) {
                  markCommentCardTouchDown(this.threadCopyTapGuard);
                } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
                  markCommentCardTouchFinish(this.threadCopyTapGuard, Date.now());
                }
              })
              .onGestureRecognizerJudgeBegin((_ev: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
                if (!current.isBuiltIn() && current.getType() === GestureControl.GestureType.LONG_PRESS_GESTURE) {
                  return shouldEnableWholeCommentLongPress(this.commentCopyMode)
                    ? GestureJudgeResult.CONTINUE
                    : GestureJudgeResult.REJECT;
                }
                return GestureJudgeResult.CONTINUE;
              })
              .parallelGesture(
                LongPressGesture({ repeat: false, duration: COMMENT_LONG_PRESS_DURATION_MS })
                  .onAction(() => {
                    if (!shouldEnableWholeCommentLongPress(this.commentCopyMode)) {
                      return;
                    }
                    markCommentLongPressStart(this.threadCopyTapGuard, Date.now());
                    if (Format.copyText(c.content)) {
                      Haptics.success();
                      Toast.ok(resolveCommentCopyToastText('sub'));
                    }
                  })
                  .onActionCancel(() => {
                    markCommentLongPressEnd(this.threadCopyTapGuard, Date.now());
                  })
              )
            }
          }, (c: CommentItem) => c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + c.likeCount + buildChargedCommentStateSig(c) + '_' + (this.isThreadCommentExpanded('msub_' + c.rpid) ? 'e' : 'c') + '_' + (this.threadHighlightRpid === c.rpid ? 'hl' : ''))

          if (this.threadReplies.length > 0) {
            ListItem() {
              Column() {
                Row() {
                  if (this.threadLoadingMore) {
                    LoadingProgress().width(18).height(18).color(this.pal.accent)
                  } else if (!this.threadHasMore) {
                    Text('已显示全部回复').fontSize(11).fontColor(this.pal.dim2)
                  }
                }
                .width('100%')
                .height(36)
                .justifyContent(FlexAlign.Center)
              }
              .width('100%')
              .padding({ bottom: resolveSubReplyListBottomPadVp(this.subReplyInputMode, this.isThreadCompactViewport(), this.bottomInset) })
            }
          } else {
            ListItem() {
              Column()
                .width('100%')
                .height(resolveSubReplyListBottomPadVp(this.subReplyInputMode, this.isThreadCompactViewport(), this.bottomInset))
            }
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({
          top: 0,
          bottom: 0
        })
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
        }
        .width('100%')
        .height('100%')

        if (shouldShowSubReplyFab(this.subReplyInputMode, this.threadComposerOpen, this.threadRoot !== null)) {
          SubReplyFloatingFab({
            btnId: 'msg_sub_reply_fab_btn',
            compact: this.isThreadCompactViewport(),
            hasDraft: hasSubReplyPendingDraft(this.threadDraft, this.threadPics.length),
            onOpen: () => {
              this.openThreadComposerAndFocus();
            }
          })
            .position(subReplyFabPosition(this.isThreadFabAnchoredLeft(), 16, Math.max(18, this.bottomInset + 8)))
        }

        if (this.threadRoot !== null && shouldShowSubReplyPopupComposer(this.subReplyInputMode, this.threadComposerOpen)) {
          Stack({ alignContent: Alignment.Bottom }) {
            SubReplyComposerBackdrop({
              scrimId: 'msg_sub_reply_scrim',
              onDismiss: () => {
                this.collapseThreadComposer();
              }
            })
            this.msgThreadComposerBody(true)
          }
          .width('100%')
          .height('100%')
        }
      }
      .layoutWeight(1)
      .width('100%')

      if (this.threadRoot !== null && shouldShowSubReplyInlineBar(this.subReplyInputMode)) {
        this.msgThreadComposerBody(false)
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private msgThreadComposerBody(popup: boolean) {
    Column({ space: 6 }) {
      if (popup) {
        SubReplyPopupBarHeader({
          hasReplyTarget: this.threadReplyTarget !== null,
          replyTargetName: this.threadReplyTarget !== null
            ? PrefsStore.formatUpName(this.threadReplyTarget.mid, this.threadReplyTarget.uname)
            : '',
          rootName: this.threadRoot !== null
            ? PrefsStore.formatUpName(this.threadRoot.mid, this.threadRoot.uname)
            : '',
          closeBtnId: 'msg_sub_composer_close_btn',
          onClearReplyTarget: () => {
            this.threadReplyTarget = null;
          },
          onCollapse: () => {
            this.collapseThreadComposer();
          }
        })
      } else if (this.threadReplyTarget !== null) {
        Row({ space: 8 }) {
          Text('正在回复 @' + PrefsStore.formatUpName(this.threadReplyTarget.mid, this.threadReplyTarget.uname))
            .fontSize(11.5)
            .fontColor(this.pal.accent)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text('取消')
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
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
      if (this.isThreadMentionPickerVisible()) {
        CommentMentionPickerBar({
          query: this.threadMentionQuery !== null ? this.threadMentionQuery.query : '',
          localCandidates: this.localThreadMentionCandidates(),
          idPrefix: 'msg_thread_mention',
          onPick: (u: CommentMentionUser) => {
            this.handlePickThreadMention(u);
          },
          onDismiss: () => {
            this.threadMentionDismissedStart = this.threadMentionQuery !== null ? this.threadMentionQuery.replaceStart : -1;
          }
        })
      } else if (this.threadEmoteOpen) {
        EmotePickerBar({
          onPick: (tok: string) => {
            this.threadInputCtrl.insertEmote(tok);
          }
        })
      }
      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.face_smiling'))
            .fontSize(18)
            .fontColor([this.threadEmoteOpen ? this.pal.accent : this.pal.dim])
        }
        .id('msg_thread_emote_btn')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.threadFieldSpec().bgColor)
        .border(this.threadFieldBorder())
        .onClick(() => {
          Haptics.tick();
          if (this.threadMentionQuery !== null) {
            this.threadMentionDismissedStart = this.threadMentionQuery.replaceStart;
          }
          if (!this.threadEmoteOpen) {
            this.threadInputCtrl.stopEditing();
          }
          this.threadEmoteOpen = !this.threadEmoteOpen;
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.at'))
            .fontSize(16.5)
            .fontColor([this.isThreadMentionPickerVisible() ? resolveCommentMentionColor(this.themeDark, this.pal.accent) : this.pal.dim])
        }
        .id('msg_thread_mention_btn')
        .accessibilityText('提及用户')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.isThreadMentionPickerVisible()
          ? resolveCommentMentionSoftColor(this.themeDark, this.pal.accentSoft)
          : this.threadFieldSpec().bgColor)
        .border(this.isThreadMentionPickerVisible() ? { width: 0, color: Color.Transparent } : this.threadFieldBorder())
        .onClick(() => {
          this.handleThreadMentionButtonTap();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.picture_on_square'))
            .fontSize(17)
            .fontColor([(this.threadPics.length > 0 || this.threadUploading) ? this.pal.accent : this.pal.dim])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.threadPics.length > 0 ? this.pal.accentSoft : this.threadFieldSpec().bgColor)
        .border(this.threadPics.length > 0 ? { width: 0, color: Color.Transparent } : this.threadFieldBorder())
        .onClick(() => {
          Haptics.tap();
          void this.pickThreadPics();
        })

        EmoteRichInput({
          text: this.threadDraft,
          placeholder: this.threadReplyTarget !== null
            ? ('回复 @' + PrefsStore.formatUpName(this.threadReplyTarget.mid, this.threadReplyTarget.uname) + '...')
            : (this.threadRoot !== null ? ('回复 @' + PrefsStore.formatUpName(this.threadRoot.mid, this.threadRoot.uname) + '...') : '发表回复...'),
          inputId: 'msg_thread_reply_input',
          minHeightVal: 36,
          maxHeightVal: 108,
          fontSizeVal: Tokens.fsBody,
          bgColorVal: this.threadFieldSpec().bgColor,
          borderOpts: this.threadFieldBorder(),
          borderRadiusVal: 18,
          padLeft: 12,
          padRight: 12,
          padTop: 8,
          padBottom: 8,
          enterKey: this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE,
          autoFocus: popup,
          enableMentionHighlight: true,
          mentionNames: this.threadMentionNames,
          inputController: this.threadInputCtrl,
          onDraftChange: (v: string) => {
            this.threadMentionNames = syncDraftMentionNames(v, this.threadSelectedMentions, this.localThreadMentionCandidates());
            this.threadDraft = v;
          },
          onMentionQueryChange: (q: ActiveMentionSpanQuery | null) => {
            this.threadMentionQuery = q;
            if (q === null) {
              this.threadMentionDismissedStart = -1;
            } else if (q.replaceStart !== this.threadMentionDismissedStart && this.threadEmoteOpen) {
              this.threadEmoteOpen = false;
            }
          },
          onSubmitInput: (enterKey: EnterKeyType) => {
            if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
              this.submitThreadReply();
            }
          }
        })
          .layoutWeight(1)

        CommentSendGlassButton({
          hasContent: this.threadDraft.trim() !== '' || this.threadPics.length > 0,
          padH: 14,
          padV: 8,
          fontSizeVal: Tokens.fsCaption,
          onSend: () => {
            this.submitThreadReply();
          }
        })
          .id('msg_thread_send_btn')
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .padding({
      left: 16,
      right: 16,
      top: popup ? 12 : 8,
      bottom: this.bottomInset + 14
    })
    .borderRadius(popup ? {
      topLeft: this.threadCommentBox().popupComposerTopRadius,
      topRight: this.threadCommentBox().popupComposerTopRadius,
      bottomLeft: 0,
      bottomRight: 0
    } : 0)
    .backgroundColor(popup ? subReplyPopupCardBg(this.isCommentGlassOn(), this.materialQuality, this.pal) : this.pal.bg)
    .backgroundEffect(popup ? subReplyPopupCardEffect(this.isCommentGlassOn(), this.themeDark, this.materialQuality, this.glassStrength) : undefined)
    .border(popup ? subReplyPopupCardBorder(this.isCommentGlassOn(), this.themeDark, this.materialQuality, this.pal) : { width: { top: 0.5 }, color: this.pal.lineSoft })
    .shadow(popup ? subReplyPopupCardShadow(this.themeDark) : undefined)
    .clip(popup)
    .onClick(() => {
    })
  }

  private threadFieldSpec(): CommentComposerFieldSpec {
    const active: boolean = resolveCommentSendGlassActive(
      this.hdsOn,
      this.materialQuality,
      this.glassCommentOn,
      this.commentSendImmersive
    );
    return resolveCommentComposerFieldSpec(active, this.themeDark, this.glassStrength, this.pal.surface2);
  }

  private threadFieldBorder(): BorderOptions {
    const spec: CommentComposerFieldSpec = this.threadFieldSpec();
    return { width: spec.borderWidth, color: spec.borderColor };
  }

  private threadCommentSpacing(): FlatCommentSpacingMetrics {
    return resolveFlatCommentSpacing(this.commentCardSpacing, 16, 12, 6, 6, 30, 38, 8);
  }

  private threadCommentBox(): SubReplySheetBoxLayout {
    return resolveSubReplySheetBoxLayout(this.playerInfoBoxStyle, this.commentCardSpacing, 16, 12, 6, 6, 30, 38, 8);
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
    pushFreshPlayerRoute(this.stack, p);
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

      let whisperFailedTasks: number = 0;
      const ackWhisperAll = async (): Promise<void> => {
        let pageClearOk: boolean = false;
        try {
          pageClearOk = await BiliUserApi.clearWhisperPageUnread(1);
        } catch (_clearErr) {
          pageClearOk = false;
        }
        let residualTargets: UnreadWhisperTarget[] = pageClearOk ? [] : unreadTargets;
        try {
          residualTargets = await BiliUserApi.fetchUnreadWhisperTargets();
        } catch (_residualErr) {
          residualTargets = pageClearOk ? [] : unreadTargets;
        }
        const batchSize: number = 4;
        for (let i = 0; i < residualTargets.length; i += batchSize) {
          const batch: UnreadWhisperTarget[] = residualTargets.slice(i, i + batchSize);
          const resList: boolean[] = await Promise.all(
            batch.map((t: UnreadWhisperTarget) => BiliUserApi.ackWhisperSession(t.talkerId, t.maxSeqno, t.sessionType))
          );
          for (let j = 0; j < batch.length; j++) {
            const t: UnreadWhisperTarget = batch[j];
            if (resList[j]) {
              succeededCount += 1;
            } else {
              failedCount += 1;
              whisperFailedTasks += 1;
            }
          }
        }
      };

      const feedDone: Promise<void[]> = Promise.all(feedTasks);
      const whisperDone: Promise<void> = ackWhisperAll();
      await feedDone;
      await whisperDone;

      const whisperRefreshed: boolean = await this.reloadWhisperAfterClear();
      let whisperRemaining: number = whisperRefreshed ? this.unreadWhisper : whisperBaseline;
      if (whisperRemaining === 0) {
        failedCount = Math.max(0, failedCount - whisperFailedTasks);
        BiliUserApi.markMessageUnreadKindCleared('whisper', whisperBaseline);
      } else if (whisperFailedTasks === 0) {
        failedCount += 1;
      }
      const nextTotal: number = replyRemaining + atRemaining + likeRemaining + whisperRemaining;

      if (!this.pageDisposed) {
        this.clearAllLocalFeedDots();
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
    .backgroundColor(this.pal.surface2)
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
            .backgroundColor(this.pal.surface3)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.person_fill')).fontSize(16).fontColor([this.pal.dim2])
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .backgroundColor(this.pal.surface3)
        }

        Column({ space: 2 }) {
          Text(this.menuPreviewTitle())
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.menuPreviewSubtitle())
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.dim)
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
          (this.actionSession.topTs ?? 0) > 0 ? this.pal.accent : this.pal.fg,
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
            this.pal.fg,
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
            this.pal.fg,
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
            this.pal.fg,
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
          this.pal.err,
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
            this.pal.fg,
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
            this.pal.fg,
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
            this.pal.fg,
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
            this.pal.fg,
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
          this.pal.err,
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
        .fontColor(this.pal.dim)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 12, bottom: 12 })
        .margin({ top: 4 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.pal.surface3)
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
        .fontColor(this.pal.fg)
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
    .padding(this.msgListBox().flatContinuous
      ? { left: this.msgListBox().flatPadH, right: this.msgListBox().flatPadH, top: 10, bottom: 10 }
      : { left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(this.msgListBox().flatContinuous ? 0 : Tokens.rCard)
    .backgroundColor(this.msgListBox().flatContinuous
      ? (!this.themeDark ? this.pal.surface : Color.Transparent)
      : Mat.cardBg(this.hdsOn, this.pal))
    .border(this.msgListBox().flatContinuous
      ? { width: { bottom: 0.5 }, color: this.themeDark ? '#44EF4444' : '#33EF4444' }
      : { width: 0.8, color: this.themeDark ? '#44EF4444' : '#33EF4444' })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  whisperPane() {
    Column() {
      if (this.loadingWhisper && this.sessions.length === 0) {
        Column() {
          LoadingProgress().width(30).height(30).color(this.pal.accent)
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ top: this.msgContentTopPad() })
        .justifyContent(FlexAlign.Center)
      } else {
        Stack({ alignContent: Alignment.Top }) {
          Refresh({ refreshing: $$this.refreshingWhisper, refreshingContent: this.hiddenRefreshWhisper }) {
            if (this.sessions.length === 0) {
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
              .height('100%')
              .padding({ top: this.msgContentTopPad() })
              .justifyContent(FlexAlign.Center)
            } else {
              List({ space: this.msgListBox().listSpace }) {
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
                        .backgroundColor(this.pal.surface2)
                    } else {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.person_fill')).fontSize(20).fontColor([this.pal.dim2])
                      }
                      .width(44)
                      .height(44)
                      .borderRadius(22)
                      .backgroundColor(this.pal.surface2)
                    }
                    if (s.unreadCount > 0) {
                      Text(s.unreadCount > 99 ? '99+' : String(s.unreadCount))
                        .fontSize(9.5)
                        .fontWeight(FontWeight.Bold)
                        .fontColor('#FFFFFF')
                        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                        .borderRadius(999)
                        .backgroundColor('#EF4444')
                        .border({ width: 1.5, color: this.pal.surface })
                    }
                  }

                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Text(PrefsStore.formatUpName(s.talkerId, s.uname))
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal.fg)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                      if ((s.topTs ?? 0) > 0) {
                        Text('置顶')
                          .fontSize(9.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.pal.accent)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(this.pal.accentSoft)
                          .flexShrink(0)
                      }
                      Text(Format.relativeTime(s.lastTimeSec))
                        .fontSize(11)
                        .fontColor(this.pal.dim2)
                        .flexShrink(0)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    Text(s.lastMsg)
                      .fontSize(Tokens.fsFoot)
                      .fontColor(this.pal.dim)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
                      .fontSize(14)
                      .fontColor([this.pal.dim2])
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
                .padding(this.msgListBox().flatContinuous
                  ? { left: this.msgListBox().flatPadH, right: this.msgListBox().flatPadH, top: 12, bottom: 12 }
                  : 12)
                .borderRadius(this.msgListBox().flatContinuous ? 0 : Tokens.rCard)
                .backgroundColor(this.msgListBox().flatContinuous
                  ? (!this.themeDark ? this.pal.surface : Color.Transparent)
                  : Mat.cardBg(this.hdsOn, this.pal))
                .border(this.msgListBox().flatContinuous
                  ? { width: { bottom: 0.5 }, color: s.unreadCount > 0 ? (this.themeDark ? '#55EF4444' : '#40EF4444') : this.pal.lineSoft }
                  : (s.unreadCount > 0
                    ? { width: 0.9, color: this.themeDark ? '#55EF4444' : '#40EF4444' }
                    : Mat.cardBorder(this.hdsOn, this.pal)))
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
          .lanes(resolveListColumns(this.winWidthVp), this.msgListBox().laneGutter)
          .contentStartOffset(this.msgContentTopPad())
          .contentEndOffset(this.resolvedBottomOffset(20))
          .width('100%')
          .height('100%')
              .padding({ left: this.msgListBox().outerPadH, right: this.msgListBox().outerPadH })
              .scrollBar(BarState.Off)
              .edgeEffect(EdgeEffect.Spring)
            }
          }
          .refreshOffset(PULL_REFRESH_TRIGGER_OFFSET_VP)
          .pullToRefresh(true)
          .onOffsetChange((offset: number) => {
            this.pullRefreshWhisperCtrl.notifyOffset(offset, PULL_REFRESH_TRIGGER_OFFSET_VP);
          })
          .onStateChange((state: RefreshStatus) => {
            this.pullRefreshWhisperCtrl.notifyState(state);
          })
          .onRefreshing(() => {
            Haptics.soft();
            void this.loadTab('whisper', true);
          })
          .width('100%')
          .height('100%')

          FloatingRefreshOverlay({
            firstCardRestTopVp: this.msgContentTopPad(),
            refreshing: this.refreshingWhisper,
            triggerOffsetVp: PULL_REFRESH_TRIGGER_OFFSET_VP,
            indicatorId: 'messages_pull_refresh_whisper',
            controller: this.pullRefreshWhisperCtrl
          })
        }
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
      List({ space: this.msgListBox().listSpace }) {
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
                    .backgroundColor(this.pal.surface2)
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
                    SymbolGlyph($r('sys.symbol.person_fill')).fontSize(18).fontColor([this.pal.dim2])
                  }
                  .width(40)
                  .height(40)
                  .borderRadius(20)
                  .backgroundColor(this.pal.surface2)
                }

                if (this.readFeedRev >= 0 && m.isUnread === true && !this.readFeedItemIds.has(m.id)) {
                  Row()
                    .id('msg_feed_unread_dot_' + m.id)
                    .width(9)
                    .height(9)
                    .borderRadius(4.5)
                    .backgroundColor('#EF4444')
                    .border({ width: 1.5, color: this.pal.surface })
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
                      .fontColor(this.pal.fg)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .constraintSize({ maxWidth: '62%' })
                    Text(this.messageActionLabel(m))
                      .fontSize(11.5)
                      .fontColor(this.pal.dim2)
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
                    .fontColor(this.pal.dim2)
                    .flexShrink(0)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                if (m.summary !== '') {
                  Text(m.summary)
                    .fontSize(Tokens.fsFoot)
                    .fontColor(this.pal.fg)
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
                      .fontColor(this.pal.dim2)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(6)
                  .backgroundColor(this.pal.surface2)
                } else if (m.targetTitle !== '' && m.targetTitle !== m.summary) {
                  Row() {
                    Text(m.targetTitle)
                      .fontSize(11.5)
                      .fontColor(this.pal.dim2)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(6)
                  .backgroundColor(this.pal.surface2)
                }

                Row({ space: 8 }) {
                  if ((m.business ?? '') !== '') {
                    Text(m.business ?? '')
                      .fontSize(10.5)
                      .fontColor(this.pal.dim2)
                      .maxLines(1)
                  }
                  Blank()
                  if (this.canQuickReply(m)) {
                    Text('快捷回复')
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                      .padding({ left: 9, right: 9, top: 3, bottom: 3 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.pal.accentSoft)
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
                        .fontColor(this.pal.dim2)
                      SymbolGlyph($r('sys.symbol.chevron_right'))
                        .fontSize(11)
                        .fontColor([this.pal.dim2])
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
                    .backgroundColor(this.pal.surface2)
                }
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
                    .fontSize(14)
                    .fontColor([this.pal.dim2])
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
            .padding(this.msgListBox().flatContinuous
              ? { left: this.msgListBox().flatPadH, right: this.msgListBox().flatPadH, top: 12, bottom: 12 }
              : 12)
            .borderRadius(this.msgListBox().flatContinuous ? 0 : Tokens.rCard)
            .backgroundColor(this.msgListBox().flatContinuous
              ? (!this.themeDark ? this.pal.surface : Color.Transparent)
              : Mat.cardBg(this.hdsOn, this.pal))
            .border(this.msgListBox().flatContinuous
              ? {
                  width: { bottom: 0.5 },
                  color: (this.readFeedRev >= 0 && m.isUnread === true && !this.readFeedItemIds.has(m.id))
                    ? (this.themeDark ? '#55EF4444' : '#40EF4444')
                    : this.pal.lineSoft
                }
              : ((this.readFeedRev >= 0 && m.isUnread === true && !this.readFeedItemIds.has(m.id))
                ? { width: 0.9, color: this.themeDark ? '#55EF4444' : '#40EF4444' }
                : Mat.cardBorder(this.hdsOn, this.pal)))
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
      .lanes(resolveListColumns(this.winWidthVp), this.msgListBox().laneGutter)
      .contentStartOffset(this.msgContentTopPad())
      .contentEndOffset(this.resolvedBottomOffset(20))
      .width('100%')
      .height('100%')
      .padding({ left: this.msgListBox().outerPadH, right: this.msgListBox().outerPadH })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private resolvedBottomOffset(baseExtraVp: number = 20): number {
    return resolveSubPageBottomReserveVp(
      this.bottomInset,
      baseExtraVp,
      isBottomAudioMiniBarOccupying(this.audioActive, this.audioPlayerSheetOpen, this.audioMiniRightMode)
    );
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
          .hitTestBehavior(HitTestMode.None)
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

  private isCommentGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassCommentOn);
  }

  private buildSheetOpts(height: SheetSize | Length, onDisappear: () => void, region: GlassRegion = GLASS_REGION_SHEET): SheetOptions {
    const _dark: boolean = this.themeDark;
    const _qual: string = this.materialQuality;
    const _regionGuard: boolean = region === GLASS_REGION_COMMENT ? this.glassCommentOn : this.glassSheetOn;
    if (_dark && _qual === '__unused__' && !_regionGuard) {
      return {};
    }
    const glassOn: boolean = region === GLASS_REGION_COMMENT ? this.isCommentGlassOn() : this.hdsOn;
    const opts: SheetOptions = Mat.sheetOpts(glassOn, height, onDisappear, false, true, false, this.glassStrength, this.pal, region);
    if (region === GLASS_REGION_COMMENT && height !== SheetSize.FIT_CONTENT) {
      const sheetChrome: SubReplySheetChromePolicy = resolveSubReplySheetChrome(this.playerInfoBoxStyle, false, false);
      if (sheetChrome.overrideRadius) {
        opts.radius = { topLeft: sheetChrome.topRadiusVp, topRight: sheetChrome.topRadiusVp, bottomLeft: 0, bottomRight: 0 };
      }
    }
    return opts;
  }

  private threadSheetOpts(): SheetOptions {
    const opts: SheetOptions = this.buildSheetOpts('74%', () => {
      this.threadSheetOpen = false;
      this.collapseThreadComposer();
    }, GLASS_REGION_COMMENT);
    const isSideSheet: boolean = opts.preferType === SheetType.SIDE;
    opts.keyboardAvoidMode = SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE;
    opts.onWillSpringBackWhenDismiss = (springBackAction: SpringBackAction) => {
      if (shouldSpringBackSubReplySheetOnDismiss(
        isSideSheet,
        this.threadEmoteOpen,
        this.threadComposerOpen,
        this.subReplyInputMode,
        false
      )) {
        springBackAction.springBack();
      }
    };
    opts.onWillDismiss = (action: DismissSheetAction) => {
      if (shouldInterceptSubReplySheetDismissReason(action.reason, DismissReason.PRESS_BACK, DismissReason.SLIDE)) {
        const step: SubReplyBackStep = resolveSubReplyBackStep(
          this.threadEmoteOpen,
          this.threadComposerOpen,
          this.subReplyInputMode,
          false
        );
        if (step === 'close_emote') {
          Haptics.tick();
          this.threadEmoteOpen = false;
          return;
        }
        if (step === 'close_composer') {
          Haptics.tick();
          this.collapseThreadComposer();
          return;
        }
      }
      action.dismiss();
    };
    return opts;
  }

  build() {
    NavDestination() {
      Column() {
        Swiper(this.tabSwiperCtrl) {
          this.whisperPane()

          Column() {
            if (this.loadingReply && this.replyList.length === 0) {
              Column() {
                LoadingProgress().width(30).height(30).color(this.pal.accent)
              }
              .width('100%')
              .layoutWeight(1)
              .padding({ top: this.msgContentTopPad() })
              .justifyContent(FlexAlign.Center)
            } else {
              Stack({ alignContent: Alignment.Top }) {
                Refresh({ refreshing: $$this.refreshingReply, refreshingContent: this.hiddenRefreshReply }) {
                  this.feedListView('reply', '暂时没有回复消息', $r('sys.symbol.message'))
                }
                .refreshOffset(PULL_REFRESH_TRIGGER_OFFSET_VP)
                .pullToRefresh(true)
                .onOffsetChange((offset: number) => {
                  this.pullRefreshReplyCtrl.notifyOffset(offset, PULL_REFRESH_TRIGGER_OFFSET_VP);
                })
                .onStateChange((state: RefreshStatus) => {
                  this.pullRefreshReplyCtrl.notifyState(state);
                })
                .onRefreshing(() => {
                  Haptics.soft();
                  void this.loadTab('reply', true);
                })
                .width('100%')
                .height('100%')

                FloatingRefreshOverlay({
                  firstCardRestTopVp: this.msgContentTopPad(),
                  refreshing: this.refreshingReply,
                  triggerOffsetVp: PULL_REFRESH_TRIGGER_OFFSET_VP,
                  indicatorId: 'messages_pull_refresh_reply',
                  controller: this.pullRefreshReplyCtrl
                })
              }
              .width('100%')
              .layoutWeight(1)
            }
          }
          .width('100%')
          .height('100%')

          Column() {
            if (this.loadingAt && this.atList.length === 0) {
              Column() {
                LoadingProgress().width(30).height(30).color(this.pal.accent)
              }
              .width('100%')
              .layoutWeight(1)
              .padding({ top: this.msgContentTopPad() })
              .justifyContent(FlexAlign.Center)
            } else {
              Stack({ alignContent: Alignment.Top }) {
                Refresh({ refreshing: $$this.refreshingAt, refreshingContent: this.hiddenRefreshAt }) {
                  this.feedListView('at', '暂时没有 @我的消息', $r('sys.symbol.bell'))
                }
                .refreshOffset(PULL_REFRESH_TRIGGER_OFFSET_VP)
                .pullToRefresh(true)
                .onOffsetChange((offset: number) => {
                  this.pullRefreshAtCtrl.notifyOffset(offset, PULL_REFRESH_TRIGGER_OFFSET_VP);
                })
                .onStateChange((state: RefreshStatus) => {
                  this.pullRefreshAtCtrl.notifyState(state);
                })
                .onRefreshing(() => {
                  Haptics.soft();
                  void this.loadTab('at', true);
                })
                .width('100%')
                .height('100%')

                FloatingRefreshOverlay({
                  firstCardRestTopVp: this.msgContentTopPad(),
                  refreshing: this.refreshingAt,
                  triggerOffsetVp: PULL_REFRESH_TRIGGER_OFFSET_VP,
                  indicatorId: 'messages_pull_refresh_at',
                  controller: this.pullRefreshAtCtrl
                })
              }
              .width('100%')
              .layoutWeight(1)
            }
          }
          .width('100%')
          .height('100%')

          Column() {
            if (this.loadingLike && this.likeList.length === 0) {
              Column() {
                LoadingProgress().width(30).height(30).color(this.pal.accent)
              }
              .width('100%')
              .layoutWeight(1)
              .padding({ top: this.msgContentTopPad() })
              .justifyContent(FlexAlign.Center)
            } else {
              Stack({ alignContent: Alignment.Top }) {
                Refresh({ refreshing: $$this.refreshingLike, refreshingContent: this.hiddenRefreshLike }) {
                  this.feedListView('like', '暂时没有收到的赞', $r('sys.symbol.hand_thumbsup'))
                }
                .refreshOffset(PULL_REFRESH_TRIGGER_OFFSET_VP)
                .pullToRefresh(true)
                .onOffsetChange((offset: number) => {
                  this.pullRefreshLikeCtrl.notifyOffset(offset, PULL_REFRESH_TRIGGER_OFFSET_VP);
                })
                .onStateChange((state: RefreshStatus) => {
                  this.pullRefreshLikeCtrl.notifyState(state);
                })
                .onRefreshing(() => {
                  Haptics.soft();
                  void this.loadTab('like', true);
                })
                .width('100%')
                .height('100%')

                FloatingRefreshOverlay({
                  firstCardRestTopVp: this.msgContentTopPad(),
                  refreshing: this.refreshingLike,
                  triggerOffsetVp: PULL_REFRESH_TRIGGER_OFFSET_VP,
                  indicatorId: 'messages_pull_refresh_like',
                  controller: this.pullRefreshLikeCtrl
                })
              }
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
          Motion.beginTransitionPriority('msg_swiper', Motion.swiperPriorityHoldMs(this.animationSpeed));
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
          Motion.endTransitionPriority('msg_swiper');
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
          .bindSheet($$this.actionSheetOpen, this.messageActionSheet(), this.buildSheetOpts(SheetSize.FIT_CONTENT, () => {
            this.actionSheetOpen = false;
            this.actionSession = null;
            this.actionFeed = null;
          }))
        // 独立 0x0 锚点挂载快捷评论回复抽屉半模态
        Row().width(0).height(0)
          .bindSheet($$this.threadSheetOpen, this.quickCommentDrawer(), this.threadSheetOpts())
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.msgPageRootBg())
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: this.msgTitleH() },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(this.msgPageRootBg())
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
      if (this.threadSheetOpen) {
        const step: SubReplyBackStep = resolveSubReplyBackStep(
          this.threadEmoteOpen,
          this.threadComposerOpen,
          this.subReplyInputMode,
          false
        );
        if (step === 'close_emote') {
          this.threadEmoteOpen = false;
          return true;
        }
        if (step === 'close_composer') {
          this.collapseThreadComposer();
          return true;
        }
        this.collapseThreadComposer();
        this.threadSheetOpen = false;
        return true;
      }
      return false;
    })
  }
}
