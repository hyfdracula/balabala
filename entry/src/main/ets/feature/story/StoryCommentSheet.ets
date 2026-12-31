import { Adaptive } from '../../common/Adaptive';
import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import { AiCommentTagBadge } from '../../common/AiContentLabel';
import { AppCtx } from '../../common/AppCtx';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { BiliLinkNavigator } from '../../common/BiliLinkNavigator';
import { CachedAvatarImage } from '../../common/CachedAvatarImage';
import { ChargedCommentBadge } from '../../common/ChargedCommentBadge';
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
import { CommentSendGlassButton } from '../../common/CommentSendGlassUi';
import { DafeiyuCommentBanner } from '../../common/DafeiyuCommentBanner';
import { EmoteRichInput, EmoteRichInputController } from '../../common/EmoteRichInput';
import { FoldableCommentText } from '../../common/FoldableCommentText';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { CommentTimestampBar, EmotePickerBar, shouldBlockSelectableTextMouseScroll } from '../../common/RichEmoteText';
import { SubReplyLoadPrevBar } from '../../common/SubReplyLoadPrevBar';
import { SubReplyPreviewCard } from '../../common/SubReplyPreviewCard';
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
import { Toast } from '../../common/Toast';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  CommentItem,
  CommentJumpLink,
  UpSpaceRouteParam,
  UploadedDynPic
} from '../../common/Types';
import {
  BiliVideoApi,
  canViewSubDialog,
  CommentDialogPage,
  CommentFetchMeta,
  resolveCommentDialogId
} from '../../core/api/BiliVideoApi';
import {
  buildChargedCommentStateSig,
  isChargedComment,
  resolveChargedCommentBadgeText,
  resolveChargedCommentToastText
} from '../../core/comment/ChargedCommentRules';
import {
  buildCommentExpandToggleId
} from '../../core/comment/CommentExpandTogglePolicy';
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
  shouldBlockCommentCardTap,
  shouldEnableCommentTextSelection,
  shouldEnableWholeCommentLongPress
} from '../../core/comment/CommentCopyPolicy';
import {
  hasSubReplyPendingDraft,
  isSubReplyFabMode,
  resolveSubReplyEmptyHint,
  resolveSubReplyFabAnchorLeft,
  resolveSubReplyListBottomPadVp,
  shouldShowSubReplyFab,
  shouldShowSubReplyInlineBar,
  shouldShowSubReplyPopupComposer
} from '../../core/comment/SubReplyInputPolicy';
import {
  resolveSubReplyListTopPadVp,
  shouldShowSubReplyFullEmpty,
  shouldShowSubReplyFullLoading,
  shouldShowSubReplyHeaderLikePill,
  shouldShowSubReplyRoot
} from '../../core/comment/SubReplyRootPolicy';
import { CommentAiSyncResult, CommentThreadController } from '../../core/comment/CommentThreadController';
import {
  adjustCommentReplyCountInList,
  appendUniqueId,
  applyOptimisticCommentDislike,
  applyOptimisticCommentLike,
  buildCommentUpSpaceRoute,
  buildLocalBlocklistSnapshot,
  buildSubDialogLocalSeed,
  buildSubReplyPreviewStateSig,
  cloneCommentWithOwnerFlag,
  cloneCommentWithReplyDelta,
  cloneCommentWithUpdates,
  CommentDislikeMutation,
  CommentLikeMutation,
  CommentMergeResult,
  computeSubReplyScrollDelayMs,
  computeSubReplyTargetListIndex,
  findSubDialogAnchorScrollIndex,
  formatCommentHeaderTitle,
  formatSubDialogSubtitle,
  formatSubReplyContent,
  hasOwnerReplied,
  insertPostedSubDialogReplyInPlace,
  isCommentByOwner,
  mergeSubDialogRepliesPage,
  mergeUniqueComments,
  removeCommentByRpid,
  resolveSubDialogFirstPageOutcome,
  revertOptimisticCommentDislike,
  revertOptimisticCommentLike,
  shouldReloadCommentsOnFilterChange,
  SUB_REPLY_SORT_DEFAULT,
  SubDialogFirstPageOutcome,
  SubDialogMergeOutcome,
  SubReplyPostedInsertResult,
  toggleIdInList
} from '../../core/comment/CommentThreadHelpers';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AvatarCache } from '../../core/storage/AvatarCache';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  PlayerCommentBoxLayout,
  SubReplySheetBoxLayout,
  resolvePlayerCommentBoxLayout,
  resolvePlayerPanelUsesSurfaceBg,
  resolveSubReplySheetBoxLayout,
  resolveSubReplySheetChrome
} from '../player/PlayerInfoBoxStylePolicy';
import { storyResolveCommentSheetTotal } from './StoryActionCountRules';
import {
  StoryCommentBackStep,
  storyComputeSubReplyLayerStyle,
  storyResolveCommentBackStep,
  storyResolveCommentPaneCachedCount,
  storySheetBodyStartOffsetVp,
  storySheetBodyStartOpacity,
  StorySubReplyLayerStyle
} from './StoryCommentMotion';
import {
  captureStoryCommentScrollSnapshot,
  clearStoryCommentPaneScrollAnchor,
  cloneStoryCommentScrollSnapshot,
  computeStoryCommentScrollRefineDeltaVp,
  createStoryCommentPaneScrollState,
  resetStoryCommentPaneScrollState,
  resolveStoryCommentCacheValidation,
  resolveStoryCommentScrollRestoreTarget,
  selectStoryCommentScrollSnapshotForSave,
  StoryCommentCacheFilterContext,
  StoryCommentCacheValidationAction,
  StoryCommentFeedCacheEntry,
  StoryCommentOidSession,
  StoryCommentPaneScrollState,
  StoryCommentScrollRestoreTarget,
  StoryCommentScrollSnapshot,
  StoryCommentSessionStore
} from './StoryCommentSessionCache';
import { StorySubDialogView } from './StorySubDialogView';
import {
  computeStoryCommentSortDragProgress,
  computeStorySortPillRect,
  isStoryCommentSwipeClickBlocked,
  resolveStoryCommentDragPrefetchSort,
  shouldAcceptStoryCommentSortTarget,
  shouldRejectStoryCommentSortSwipe,
  shouldStorySortPaneLazyLoad,
  STORY_CMT_SWIPE_DRAG_EPSILON,
  STORY_COMMENT_SORT_HOT,
  STORY_COMMENT_SORT_TIME,
  storyIndexToSortMode,
  storyNormalizeCommentSortMode,
  storySortModeToIndex,
  StorySortPillRect,
  storyVisualSortMode
} from './StoryCommentSortSwipe';
import { storyCloneCommentWithLike } from './StorySlideAndHelpers';

export type StoryCommentMergeResult = CommentMergeResult;

/** 评论分页追加去重（按 rpid 保序），委托核心 CommentThreadHelpers 实现。 */
export function storyMergeUniqueComments(
  existing: CommentItem[],
  incoming: CommentItem[]
): StoryCommentMergeResult {
  return mergeUniqueComments(existing, incoming);
}

/** 评论抽屉标题文案（优先展示服务端总数，否则回退已加载条数）。 */
export function storyFormatCommentHeaderTitle(serverTotal: number, loadedCount: number): string {
  return formatCommentHeaderTitle(serverTotal, loadedCount);
}

/** 评论过滤规则变更后，判断是否必须重新拉取接口（而非仅本地二次过滤）。 */
export function storyShouldReloadCommentsOnFilterChange(
  prevMode: string,
  prevDropSig: string,
  nextDropSig: string,
  loadedCount: number,
  filteredOutCount: number,
  loadError: string
): boolean {
  return shouldReloadCommentsOnFilterChange(
    prevMode, prevDropSig, nextDropSig, loadedCount, filteredOutCount, loadError
  );
}

export interface StoryCommentSheetHooks {
  hasSubOrEmote: () => boolean;
  handleDismissBackGesture: () => boolean;
  handleBackPress: () => boolean;
  resetOnDismiss: () => void;
  captureBeforeDismiss?: () => void;
}

/**
 * Story 评论抽屉桥接控制器：
 * - 让 `StoryPage` 的 `bindSheet` 返回手势 / 侧滑防回弹 / 物理返回键无需持有 25 个评论 `@State`；
 * - 持久化当前 Story 会话内用户手动切换的排序模式（热度/时间），并按 `oid` 以有界 LRU 缓存在抽屉收起/重开间
 *   存活的双页签已加载评论分页与滚动位置快照，避免 `bindSheet` 销毁重建导致直接回顶与重复首屏拉取。
 */
export class StoryCommentSheetController {
  sortMode: number = 3;
  private activeToken: number = 0;
  private hooks: StoryCommentSheetHooks | null = null;
  private readonly sessions: StoryCommentSessionStore = new StoryCommentSessionStore();

  attach(hooks: StoryCommentSheetHooks): number {
    this.activeToken += 1;
    this.hooks = hooks;
    return this.activeToken;
  }

  detach(token: number): void {
    if (this.activeToken === token) {
      this.hooks = null;
    }
  }

  hasSubOrEmote(): boolean {
    return this.hooks !== null ? this.hooks.hasSubOrEmote() : false;
  }

  handleDismissBackGesture(): boolean {
    return this.hooks !== null ? this.hooks.handleDismissBackGesture() : false;
  }

  handleBackPress(): boolean {
    return this.hooks !== null ? this.hooks.handleBackPress() : false;
  }

  captureBeforeDismiss(): void {
    if (this.hooks !== null && this.hooks.captureBeforeDismiss !== undefined) {
      this.hooks.captureBeforeDismiss();
    }
  }

  resetOnDismiss(): void {
    if (this.hooks !== null) {
      this.hooks.resetOnDismiss();
    }
  }

  getSession(oid: string): StoryCommentOidSession | null {
    return this.sessions.get(oid);
  }

  saveSession(session: StoryCommentOidSession): void {
    this.sessions.put(session);
  }

  removeSession(oid: string): void {
    this.sessions.remove(oid);
  }

  clearSessions(): void {
    this.sessions.clear();
  }

  dispose(): void {
    this.hooks = null;
    this.sessions.clear();
  }
}

/**
 * 单个排序维度的主评论分页与滚动锚点模型（ArkUI V1 `@Observed`）：
 * - 按热度（mode=3）与按时间（mode=2）各持独立列表、页码、请求代次与滚动位，
 *   左右滑动切换或并发预拉时互不串台，且通过 `@ObjectLink` 隔离重绘。
 */
@Observed
class StoryCommentSortFeedModel {
  sortMode: number = STORY_COMMENT_SORT_HOT;
  comments: CommentItem[] = [];
  rev: number = 0;
  loading: boolean = false;
  loadingMore: boolean = false;
  hasMore: boolean = true;
  loadError: string = '';
  closed: boolean = false;
  filteredOutCount: number = 0;
  loaded: boolean = false;
  page: number = 1;
  reqSeq: number = 0;
  savedScrollY: number = 0;

  constructor(sortMode: number) {
    this.sortMode = storyNormalizeCommentSortMode(sortMode);
  }

  replaceComments(next: CommentItem[]): void {
    this.comments = next;
    this.rev += 1;
  }

  resetForOid(): void {
    this.reqSeq += 1;
    this.comments = [];
    this.rev += 1;
    this.loading = false;
    this.loadingMore = false;
    this.hasMore = true;
    this.loadError = '';
    this.closed = false;
    this.filteredOutCount = 0;
    this.loaded = false;
    this.page = 1;
    this.savedScrollY = 0;
  }

  invalidateForReload(): void {
    this.reqSeq += 1;
    this.comments = [];
    this.rev += 1;
    this.loading = false;
    this.loadingMore = false;
    this.hasMore = true;
    this.loadError = '';
    this.filteredOutCount = 0;
    this.loaded = false;
    this.page = 1;
    this.savedScrollY = 0;
  }
}

/**
 * 独立 Story 评论区与楼中楼抽屉组件：
 * - 自持主评论按热度/按时间双页签分页、左右滑动切换、AI 评论过滤与灰区头像扫描、点赞/删除/带图表情发评、楼中楼及滚动位恢复；
 * - 物理隔离在独立 `@Component` 内，评论区滑动、点赞、输入与展开不再触发 `StoryPage` 整树重排，
 *   且播放页 10Hz `currentMs` 进度心跳也不会驱动评论区重绘。
 */
@Component
export struct StoryCommentSheetView {
  getStack: () => NavPathStack = () => new NavPathStack();
  controller: StoryCommentSheetController = new StoryCommentSheetController();
  @Prop @Watch('onTargetOidChange') oid: string = '';
  @Prop ownerMid: number = 0;
  @Prop maxTimestampSec: number = 0;
  @Prop compact: boolean = false;
  @Prop expanded: boolean = false;
  @Prop flushDocked: boolean = false;
  @Prop hdsOn: boolean = false;
  @Prop themeDark: boolean = true;
  onToggleExpand: () => void = () => {};
  onRequestClose: () => void = () => {};
  onJumpTimestamp: (ts: number, label: string) => void = () => {};
  onServerTotalChange: (oid: string, total: number, closed: boolean) => void = () => {};

  @StorageLink('filterRev') @Watch('onGlobalSettingsRev') filterRev: number = 0;
  @StorageLink('aiCommentFilterMode') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('aiCommentThreshold') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink('commentEnterToSend') commentEnterToSend: boolean = PrefsStore.settings().commentEnterToSend;
  @StorageLink(StorageKeys.COMMENT_CARD_SPACING) commentCardSpacing: string = PrefsStore.settings().commentCardSpacing;
  @StorageLink(StorageKeys.COMMENT_COPY_MODE) commentCopyMode: string = PrefsStore.settings().commentCopyMode;
  @StorageLink(StorageKeys.SUB_REPLY_INPUT_MODE) subReplyInputMode: string = PrefsStore.settings().subReplyInputMode;
  @StorageLink(StorageKeys.SUB_REPLY_SHOW_ROOT) subReplyShowRoot: boolean = PrefsStore.settings().subReplyShowRoot;
  @StorageLink(StorageKeys.MATERIAL_QUALITY) materialQuality: string = 'exquisite';
  @StorageLink(StorageKeys.DOCK_GLASS_STRENGTH) glassStrength: number = 80;
  @StorageLink(StorageKeys.BOTTOM_INSET) bottomInset: number = 20;
  @StorageLink(StorageKeys.SMART_GRIP_ON) smartGripOn: boolean = false;
  @StorageLink(StorageKeys.SMART_GRIP_SIDE) smartGripSide: string = 'right';
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink(StorageKeys.PLAYER_WIN_WIDTH_VP) winWidthVp: number = Adaptive.currentWidthVp();
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  @State private hotFeed: StoryCommentSortFeedModel = new StoryCommentSortFeedModel(STORY_COMMENT_SORT_HOT);
  @State private timeFeed: StoryCommentSortFeedModel = new StoryCommentSortFeedModel(STORY_COMMENT_SORT_TIME);
  @State private activeLoadedCount: number = 0;
  @State private commentClosed: boolean = false;
  @State private commentServerTotal: number = 0;
  @State private commentSortMode: number = STORY_COMMENT_SORT_HOT;
  @State private sortSwiperInitIdx: number = 0;
  @State private sortDragProgress: number = -1;
  @State private hotPillX: number = 0;
  @State private hotPillW: number = 0;
  @State private hotPillH: number = 0;
  @State private timePillX: number = 0;
  @State private timePillW: number = 0;
  @State private timePillH: number = 0;
  @State private commentDraft: string = '';
  @State private commentPics: UploadedDynPic[] = [];
  @State private commentUploading: boolean = false;
  @State private commentEmoteOpen: boolean = false;
  @State private commentMentionQuery: ActiveMentionSpanQuery | null = null;
  @State private commentMentionDismissedStart: number = -1;
  @State private commentMentionNames: string[] = [];
  @State private expandedCommentIds: string[] = [];
  @State private unfoldedAiCommentIds: string[] = [];
  @State private lastJumpedKey: string = '';
  @State private lastJumpedSec: number = -1;

  @State private subRoot: CommentItem | null = null;
  @State private subPanelOpen: boolean = false;
  @State private subSlideProgress: number = 0;
  @State private sheetBodyEntered: boolean = false;
  @State private sheetWidthVp: number = 390;
  @State private subReplies: CommentItem[] = [];
  @State private subLoading: boolean = false;
  @State private subLoadingMore: boolean = false;
  @State private subHasMore: boolean = true;
  @State private subHasPrev: boolean = false;
  @State private subLoadingPrev: boolean = false;
  @State private highlightSubRpid: string = '';
  @State private subSortMode: number = SUB_REPLY_SORT_DEFAULT;
  @State private subReplyTarget: CommentItem | null = null;
  @State private subReplyDraft: string = '';
  @State private subReplyPics: UploadedDynPic[] = [];
  @State private subReplyUploading: boolean = false;
  @State private subEmoteOpen: boolean = false;
  @State private subComposerOpen: boolean = false;
  @State private subMentionQuery: ActiveMentionSpanQuery | null = null;
  @State private subMentionDismissedStart: number = -1;
  @State private subMentionNames: string[] = [];
  @State private subDialogOpen: boolean = false;
  @State private subDialogAnchorRpid: string = '';
  @State private subDialogReplies: CommentItem[] = [];
  @State private subDialogLoading: boolean = false;
  @State private subDialogLoadingMore: boolean = false;
  @State private subDialogHasMore: boolean = false;

  private commentOid: string = '';
  private subAnimSeq: number = 0;
  private subExitFallbackTimer: number = -1;
  private subScrollTimer: number = -1;
  private sheetEnterTimer: number = -1;
  private subListScroller: Scroller = new Scroller();
  private readonly subDialogScroller: Scroller = new Scroller();
  private subDialogId: string = '';
  private subDialogNextMinFloor: number = 0;
  private subDialogNextOffset: string = '';
  private subDialogReqSeq: number = 0;
  private subDialogScrollTimer: number = -1;
  private disposed: boolean = false;
  private ctrlToken: number = 0;
  private readonly threadCtrl: CommentThreadController = new CommentThreadController('story');
  private readonly hotListScroller: Scroller = new Scroller();
  private readonly timeListScroller: Scroller = new Scroller();
  private readonly hotScrollState: StoryCommentPaneScrollState = createStoryCommentPaneScrollState();
  private readonly timeScrollState: StoryCommentPaneScrollState = createStoryCommentPaneScrollState();
  private capturedForDismiss: boolean = false;
  private readonly sortSwiperCtrl: SwiperController = new SwiperController();
  private readonly commentInputCtrl: EmoteRichInputController = new EmoteRichInputController();
  private readonly subInputCtrl: EmoteRichInputController = new EmoteRichInputController();
  private readonly subCopyTapGuard: CommentTapGuardState = createCommentTapGuardState();
  private commentSelectedMentions: Record<string, number> = {};
  private subSelectedMentions: Record<string, number> = {};
  private swiperWidthVp: number = 390;
  private swiperDragging: boolean = false;
  private gestureSwipeActive: boolean = false;
  private lastSwipeEndAt: number = 0;
  private lastDragProg: number = -1;
  private programmaticTargetIdx: number = -1;
  private programmaticTimer: number = -1;
  private dragGuardTimer: number = -1;
  private subOpenedFromSortMode: number = STORY_COMMENT_SORT_HOT;
  private lastCommentLinkTapAt: number = 0;
  private commentScrollRestoreTimer: number = -1;
  private subComposerFocusTimer: number = -1;
  private commentTextSelecting: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  private feedFor(mode: number): StoryCommentSortFeedModel {
    return mode === STORY_COMMENT_SORT_TIME ? this.timeFeed : this.hotFeed;
  }

  private scrollerFor(mode: number): Scroller {
    return mode === STORY_COMMENT_SORT_TIME ? this.timeListScroller : this.hotListScroller;
  }

  private scrollStateFor(mode: number): StoryCommentPaneScrollState {
    return mode === STORY_COMMENT_SORT_TIME ? this.timeScrollState : this.hotScrollState;
  }

  private currentCacheFilterContext(): StoryCommentCacheFilterContext {
    const cfg: AppSettings = PrefsStore.settings();
    return {
      loginCookieMid: BiliHttp.cookieMid(),
      aiFilterMode: cfg.aiCommentFilterMode,
      aiConfigSig: AiCommentGuard.configSignature(cfg),
      dropFilterSig: AiCommentGuard.dropFilterSignature(cfg),
      blocklistSnap: buildLocalBlocklistSnapshot(cfg.homeFilter.blockedUps, PrefsStore.loadBlockedMids())
    };
  }

  private readLivePaneScrollSnapshot(mode: number): StoryCommentScrollSnapshot | null {
    const normSort: number = storyNormalizeCommentSortMode(mode);
    const feed: StoryCommentSortFeedModel = this.feedFor(normSort);
    const paneState: StoryCommentPaneScrollState = this.scrollStateFor(normSort);
    const scroller: Scroller = this.scrollerFor(normSort);
    if (this.commentOid === '' || feed.comments.length === 0) {
      return null;
    }
    const startIdx: number = paneState.liveStartIndex;
    let hasItemTopY: boolean = false;
    let itemTopY: number = 0;
    let yOffset: number = 0;
    try {
      const off = scroller.currentOffset();
      if (off !== undefined && off !== null && Number.isFinite(off.yOffset) && off.yOffset > 0) {
        yOffset = off.yOffset;
      }
    } catch (_e) {
    }
    try {
      const rect: RectResult = scroller.getItemRect(startIdx);
      if (rect !== undefined && rect !== null && Number.isFinite(rect.height) && rect.height > 0 && Number.isFinite(rect.y)) {
        hasItemTopY = true;
        itemTopY = rect.y;
      }
    } catch (_e) {
    }
    return captureStoryCommentScrollSnapshot(
      this.commentOid,
      normSort,
      feed.comments,
      startIdx,
      hasItemTopY,
      itemTopY,
      yOffset
    );
  }

  private capturePaneScrollSnapshot(mode: number, allowLiveRead: boolean): StoryCommentScrollSnapshot | null {
    const normSort: number = storyNormalizeCommentSortMode(mode);
    const paneState: StoryCommentPaneScrollState = this.scrollStateFor(normSort);
    const liveSnap: StoryCommentScrollSnapshot | null = (allowLiveRead && paneState.pendingRestore === null && paneState.listViewportH > 0)
      ? this.readLivePaneScrollSnapshot(normSort)
      : null;
    // 楼中楼覆盖在主评论之上时主列表已被禁用交互，若底层 Scroller 在遮挡/退场态偶然返回 0，则沿用进楼中楼前记录的有效锚点
    if (allowLiveRead && this.subPanelOpen && paneState.pendingRestore === null &&
      paneState.lastCaptured !== null && liveSnap === null) {
      return cloneStoryCommentScrollSnapshot(paneState.lastCaptured);
    }
    const chosen: StoryCommentScrollSnapshot | null = selectStoryCommentScrollSnapshotForSave(
      paneState,
      allowLiveRead,
      liveSnap
    );
    if (paneState.pendingRestore === null) {
      paneState.lastCaptured = cloneStoryCommentScrollSnapshot(chosen);
    }
    return chosen;
  }

  private buildFeedCacheEntry(mode: number, allowLiveRead: boolean): StoryCommentFeedCacheEntry {
    const normSort: number = storyNormalizeCommentSortMode(mode);
    const feed: StoryCommentSortFeedModel = this.feedFor(normSort);
    return {
      sortMode: normSort,
      comments: feed.comments.slice(),
      page: feed.page,
      hasMore: feed.hasMore,
      loaded: feed.loaded,
      closed: feed.closed,
      loadError: feed.loadError,
      filteredOutCount: feed.filteredOutCount,
      scroll: this.capturePaneScrollSnapshot(normSort, allowLiveRead)
    };
  }

  private captureSessionToController(allowLiveRead: boolean): void {
    const oid: string = this.commentOid.trim();
    if (oid === '') {
      return;
    }
    const hasAnyState: boolean =
      this.hotFeed.loaded ||
      this.timeFeed.loaded ||
      this.hotFeed.comments.length > 0 ||
      this.timeFeed.comments.length > 0 ||
      this.commentClosed ||
      this.commentServerTotal > 0;
    if (!hasAnyState) {
      return;
    }
    const allowHotLive: boolean = allowLiveRead && this.commentSortMode === STORY_COMMENT_SORT_HOT;
    const allowTimeLive: boolean = allowLiveRead && this.commentSortMode === STORY_COMMENT_SORT_TIME;
    this.controller.saveSession({
      oid: oid,
      hot: this.buildFeedCacheEntry(STORY_COMMENT_SORT_HOT, allowHotLive),
      time: this.buildFeedCacheEntry(STORY_COMMENT_SORT_TIME, allowTimeLive),
      commentServerTotal: this.commentServerTotal,
      commentClosed: this.commentClosed,
      expandedCommentIds: this.expandedCommentIds.slice(),
      unfoldedAiCommentIds: this.unfoldedAiCommentIds.slice(),
      lastJumpedKey: this.lastJumpedKey,
      lastJumpedSec: this.lastJumpedSec,
      filterCtx: this.currentCacheFilterContext()
    });
  }

  private hydrateFeedFromCache(
    mode: number,
    entry: StoryCommentFeedCacheEntry,
    action: StoryCommentCacheValidationAction
  ): void {
    const normSort: number = storyNormalizeCommentSortMode(mode);
    const feed: StoryCommentSortFeedModel = this.feedFor(normSort);
    const paneState: StoryCommentPaneScrollState = this.scrollStateFor(normSort);
    let nextComments: CommentItem[] = entry.comments.slice();
    if (action === 'filter_local_blocks') {
      nextComments = HomeFilterEngine.filterLocalBlockedComments(nextComments);
    } else if (action === 'reapply_ai_filter') {
      nextComments = HomeFilterEngine.reapplyCommentFilter(nextComments, this.ownerMid, false);
    }
    feed.reqSeq += 1;
    feed.replaceComments(nextComments);
    feed.loading = false;
    feed.loadingMore = false;
    feed.page = entry.page;
    feed.hasMore = entry.hasMore;
    feed.loaded = entry.loaded;
    feed.closed = entry.closed;
    feed.loadError = entry.loadError;
    feed.filteredOutCount = (entry.comments.length > 0 && nextComments.length === 0)
      ? entry.comments.length
      : entry.filteredOutCount;
    feed.savedScrollY = 0;

    const target: StoryCommentScrollRestoreTarget = resolveStoryCommentScrollRestoreTarget(
      entry.scroll,
      this.commentOid,
      normSort,
      nextComments,
      true
    );
    if (target.shouldRestore && entry.scroll !== null) {
      paneState.pendingRestore = cloneStoryCommentScrollSnapshot(entry.scroll);
      paneState.lastCaptured = cloneStoryCommentScrollSnapshot(entry.scroll);
      paneState.liveStartIndex = target.targetIndex;
    } else {
      clearStoryCommentPaneScrollAnchor(paneState);
    }
  }

  private restoreOrLoadForOid(nextOid: string): void {
    const cleanOid: string = nextOid.trim();
    if (cleanOid !== '') {
      const cached: StoryCommentOidSession | null = this.controller.getSession(cleanOid);
      if (cached !== null) {
        const validation: StoryCommentCacheValidationAction = resolveStoryCommentCacheValidation(
          cached,
          this.currentCacheFilterContext()
        );
        if (validation !== 'invalidate_reload') {
          this.commentOid = cleanOid;
          this.threadCtrl.invalidateAllScopes();
          this.resetSortSwipeTransientState();
          this.commentDraft = '';
          this.commentPics = [];
          this.commentUploading = false;
          this.commentEmoteOpen = false;
          this.clearCommentScrollRestoreTimer();
          this.subAnimSeq += 1;
          this.clearSubExitFallbackTimer();
          this.resetSubDialogState();
          this.subPanelOpen = false;
          this.subSlideProgress = 0;
          this.commentTextSelecting = false;
          this.subRoot = null;
          this.subReplies = [];
          this.subReplyTarget = null;
          this.subReplyDraft = '';
          this.subReplyPics = [];
          this.subReplyUploading = false;
          this.subEmoteOpen = false;
          this.subLoading = false;
          this.subLoadingMore = false;
          this.subHasMore = true;
          this.subSortMode = SUB_REPLY_SORT_DEFAULT;
          this.threadCtrl.invalidateSubSession();

          this.hydrateFeedFromCache(STORY_COMMENT_SORT_HOT, cached.hot, validation);
          this.hydrateFeedFromCache(STORY_COMMENT_SORT_TIME, cached.time, validation);
          this.commentClosed = cached.commentClosed;
          this.commentServerTotal = cached.commentServerTotal;
          this.expandedCommentIds = cached.expandedCommentIds.slice();
          this.unfoldedAiCommentIds = validation === 'reapply_ai_filter' ? [] : cached.unfoldedAiCommentIds.slice();
          this.lastJumpedKey = cached.lastJumpedKey;
          this.lastJumpedSec = cached.lastJumpedSec;

          const activeSort: number = storyNormalizeCommentSortMode(this.commentSortMode);
          this.commentSortMode = activeSort;
          this.sortSwiperInitIdx = storySortModeToIndex(activeSort);
          this.syncActiveLoadedCount();

          const activeFeed: StoryCommentSortFeedModel = this.feedFor(activeSort);
          if (validation === 'reapply_ai_filter' && activeFeed.comments.length > 0) {
            this.scheduleMainAvatarScan(activeSort, activeFeed.comments, true);
          }
          this.ensureSortPaneLoaded(activeSort);
          return;
        }
        this.controller.removeSession(cleanOid);
      }
    }
    this.resetAndLoadForOid(nextOid);
  }

  private inactiveSortMode(): number {
    return this.commentSortMode === STORY_COMMENT_SORT_TIME ? STORY_COMMENT_SORT_HOT : STORY_COMMENT_SORT_TIME;
  }

  private syncActiveLoadedCount(): void {
    const active: StoryCommentSortFeedModel = this.feedFor(this.commentSortMode);
    this.activeLoadedCount = active.comments.length;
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

  private resetSortDragProgress(): void {
    this.lastDragProg = -1;
    if (this.sortDragProgress >= 0) {
      this.sortDragProgress = -1;
    }
  }

  private resetSortSwipeTransientState(): void {
    this.clearProgrammaticTimer();
    this.clearDragGuardTimer();
    this.swiperDragging = false;
    this.gestureSwipeActive = false;
    this.lastSwipeEndAt = 0;
    this.programmaticTargetIdx = -1;
    this.resetSortDragProgress();
  }

  private scheduleDragResetGuard(): void {
    this.clearDragGuardTimer();
    if (!this.swiperDragging && this.sortDragProgress < 0) {
      return;
    }
    this.dragGuardTimer = setTimeout(() => {
      this.dragGuardTimer = -1;
      if (this.disposed) {
        return;
      }
      this.swiperDragging = false;
      this.gestureSwipeActive = false;
      this.resetSortDragProgress();
    }, 220);
  }

  private isSortSwipeClickBlocked(): boolean {
    return isStoryCommentSwipeClickBlocked(this.swiperDragging, this.lastSwipeEndAt, Date.now());
  }

  private sortPillMeasured(): boolean {
    return this.hotPillW > 1 && this.hotPillH > 1 && this.timePillW > 1 && this.timePillH > 1;
  }

  private visualSortMode(): number {
    return storyVisualSortMode(this.commentSortMode, this.sortDragProgress);
  }

  private currentSortPillRect(): StorySortPillRect {
    return computeStorySortPillRect(
      this.hotPillX, this.hotPillW, this.hotPillH,
      this.timePillX, this.timePillW, this.timePillH,
      this.commentSortMode,
      this.sortDragProgress
    );
  }

  private resetScrollerToTop(mode: number): void {
    try {
      this.scrollerFor(mode).scrollTo({ xOffset: 0, yOffset: 0, animation: false });
    } catch (_e) {
    }
  }

  private clearSubExitFallbackTimer(): void {
    if (this.subExitFallbackTimer >= 0) {
      clearTimeout(this.subExitFallbackTimer);
      this.subExitFallbackTimer = -1;
    }
  }

  private clearSubScrollTimer(): void {
    if (this.subScrollTimer >= 0) {
      clearTimeout(this.subScrollTimer);
      this.subScrollTimer = -1;
    }
  }

  private clearSheetEnterTimer(): void {
    if (this.sheetEnterTimer >= 0) {
      clearTimeout(this.sheetEnterTimer);
      this.sheetEnterTimer = -1;
    }
  }

  private flushStartFrame(applyStart: () => void): void {
    try {
      this.getUIContext().animateToImmediately({ duration: 0 }, applyStart);
    } catch (_e) {
      applyStart();
    }
  }

  private animateReading(fn: () => void): void {
    try {
      this.getUIContext().animateTo(Motion.readingOpts(this.animationSpeed), fn);
    } catch (_e) {
      fn();
    }
  }

  private subLayerStyle(): StorySubReplyLayerStyle {
    return storyComputeSubReplyLayerStyle(this.subSlideProgress, this.sheetWidthVp, Motion.isFlagship(this.motionMode));
  }

  private subSpacing(): FlatCommentSpacingMetrics {
    return resolveFlatCommentSpacing(this.commentCardSpacing, 16, 12, 2, 2, 30, 36, 7);
  }

  private subBox(): SubReplySheetBoxLayout {
    return resolveSubReplySheetBoxLayout(this.playerInfoBoxStyle, this.commentCardSpacing, 16, 12, 2, 2, 30, 36, 7);
  }

  private handleCommentBackStep(withHaptics: boolean): boolean {
    const step: StoryCommentBackStep = storyResolveCommentBackStep(
      this.subPanelOpen,
      this.subEmoteOpen,
      this.subDialogOpen,
      this.commentEmoteOpen,
      shouldShowSubReplyPopupComposer(this.subReplyInputMode, this.subComposerOpen)
    );
    if (step === 'dismiss_sheet') {
      return false;
    }
    if (withHaptics) {
      Haptics.tick();
    }
    if (step === 'close_sub_emote') {
      this.animateReading(() => {
        this.subEmoteOpen = false;
      });
    } else if (step === 'close_sub_composer') {
      this.collapseSubComposer();
    } else if (step === 'close_sub_dialog') {
      this.closeSubDialog();
    } else if (step === 'close_sub_panel') {
      this.closeSubReplies();
    } else if (step === 'close_main_emote') {
      this.animateReading(() => {
        this.commentEmoteOpen = false;
      });
    }
    return true;
  }

  aboutToAppear(): void {
    this.disposed = false;
    this.capturedForDismiss = false;
    resetStoryCommentPaneScrollState(this.hotScrollState);
    resetStoryCommentPaneScrollState(this.timeScrollState);
    const initSort: number = storyNormalizeCommentSortMode(this.controller.sortMode);
    this.commentSortMode = initSort;
    this.controller.sortMode = initSort;
    this.sortSwiperInitIdx = storySortModeToIndex(initSort);
    this.sheetBodyEntered = false;
    const hooks: StoryCommentSheetHooks = {
      hasSubOrEmote: (): boolean => {
        return this.subPanelOpen || this.subDialogOpen || this.commentEmoteOpen;
      },
      handleDismissBackGesture: (): boolean => {
        return this.handleCommentBackStep(true);
      },
      handleBackPress: (): boolean => {
        return this.handleCommentBackStep(false);
      },
      captureBeforeDismiss: (): void => {
        if (this.disposed) {
          return;
        }
        const allowLive: boolean = !this.capturedForDismiss;
        this.captureSessionToController(allowLive);
        this.capturedForDismiss = true;
      },
      resetOnDismiss: (): void => {
        this.subAnimSeq += 1;
        this.clearSubExitFallbackTimer();
        this.clearSubScrollTimer();
        this.clearSheetEnterTimer();
        this.resetSortSwipeTransientState();
        this.resetSubDialogState();
        this.subPanelOpen = false;
        this.subSlideProgress = 0;
        this.commentTextSelecting = false;
        this.subRoot = null;
        this.highlightSubRpid = '';
        this.subHasPrev = false;
        this.subLoadingPrev = false;
        this.subReplyTarget = null;
        this.subEmoteOpen = false;
        this.subComposerOpen = false;
        this.clearSubComposerFocusTimer();
        this.commentEmoteOpen = false;
        this.hotFeed.savedScrollY = 0;
        this.timeFeed.savedScrollY = 0;
        this.clearCommentScrollRestoreTimer();
      }
    };
    this.ctrlToken = this.controller.attach(hooks);
    this.restoreOrLoadForOid(this.oid);
    this.clearSheetEnterTimer();
    this.sheetEnterTimer = setTimeout(() => {
      this.sheetEnterTimer = -1;
      if (this.disposed) {
        return;
      }
      try {
        this.getUIContext().animateTo(Motion.sheetOpenAnim(this.motionMode, this.animationSpeed), () => {
          this.sheetBodyEntered = true;
        });
      } catch (_e) {
        this.sheetBodyEntered = true;
      }
    }, 16);
  }

  aboutToDisappear(): void {
    // 组件卸载阶段不再读取可能已解绑的 Scroller，仅落盘已捕获的滚动快照与最新评论数据变更
    this.captureSessionToController(false);
    this.disposed = true;
    this.hotFeed.reqSeq += 1;
    this.timeFeed.reqSeq += 1;
    this.subAnimSeq += 1;
    this.subDialogReqSeq += 1;
    this.commentTextSelecting = false;
    resetCommentTapGuard(this.subCopyTapGuard);
    this.threadCtrl.dispose();
    this.clearSubExitFallbackTimer();
    this.clearSubScrollTimer();
    this.clearSubDialogScrollTimer();
    this.clearSheetEnterTimer();
    this.clearCommentScrollRestoreTimer();
    this.clearSubComposerFocusTimer();
    this.resetSortSwipeTransientState();
    this.controller.detach(this.ctrlToken);
  }

  private onTargetOidChange(): void {
    if (this.disposed || this.oid === this.commentOid) {
      return;
    }
    this.captureSessionToController(!this.capturedForDismiss);
    this.capturedForDismiss = false;
    this.restoreOrLoadForOid(this.oid);
  }

  private notifyServerTotal(oid: string, total: number, closed: boolean): void {
    if (this.disposed || oid === '' || oid !== this.commentOid) {
      return;
    }
    const safeTotal: number = closed ? 0 : Math.max(0, Math.floor(Number.isFinite(total) ? total : 0));
    this.onServerTotalChange(oid, safeTotal, closed);
  }

  private resetAndLoadForOid(nextOid: string): void {
    this.commentOid = nextOid;
    this.threadCtrl.invalidateAllScopes();
    this.resetSortSwipeTransientState();
    this.hotFeed.resetForOid();
    this.timeFeed.resetForOid();
    clearStoryCommentPaneScrollAnchor(this.hotScrollState);
    clearStoryCommentPaneScrollAnchor(this.timeScrollState);
    this.resetScrollerToTop(STORY_COMMENT_SORT_HOT);
    this.resetScrollerToTop(STORY_COMMENT_SORT_TIME);
    this.activeLoadedCount = 0;
    this.commentClosed = false;
    this.commentServerTotal = 0;
    this.commentDraft = '';
    this.commentPics = [];
    this.commentUploading = false;
    this.commentEmoteOpen = false;
    this.expandedCommentIds = [];
    this.unfoldedAiCommentIds = [];
    this.lastJumpedKey = '';
    this.lastJumpedSec = -1;
    this.clearCommentScrollRestoreTimer();
    this.subAnimSeq += 1;
    this.clearSubExitFallbackTimer();
    this.resetSubDialogState();
    this.subPanelOpen = false;
    this.subSlideProgress = 0;
    this.commentTextSelecting = false;
    this.subRoot = null;
    this.subReplies = [];
    this.subReplyTarget = null;
    this.subReplyDraft = '';
    this.subReplyPics = [];
    this.subReplyUploading = false;
    this.subEmoteOpen = false;
    this.subLoading = false;
    this.subLoadingMore = false;
    this.subHasMore = true;
    this.subSortMode = SUB_REPLY_SORT_DEFAULT;
    this.threadCtrl.invalidateSubSession();
    const activeSort: number = storyNormalizeCommentSortMode(this.commentSortMode);
    this.commentSortMode = activeSort;
    this.sortSwiperInitIdx = storySortModeToIndex(activeSort);
    if (nextOid !== '') {
      void this.loadCommentsForSort(activeSort, true);
    }
  }

  private onGlobalSettingsRev(): void {
    if (this.disposed || this.filterRev < 0) {
      return;
    }
    this.syncAiCommentGuardFromPrefs();
  }

  private syncAiCommentGuardFromPrefs(): void {
    const activeSort: number = this.commentSortMode;
    const activeFeed: StoryCommentSortFeedModel = this.feedFor(activeSort);
    const otherFeed: StoryCommentSortFeedModel = this.feedFor(this.inactiveSortMode());
    const prevLen: number = activeFeed.comments.length;
    const res: CommentAiSyncResult = this.threadCtrl.syncAiFilterPrefs(
      this.ownerMid, activeFeed.comments, this.subReplies, activeFeed.filteredOutCount, activeFeed.loadError, this.subRoot
    );
    if (!res.changed) {
      return;
    }
    const blockOnly: boolean = res.blockOnlyChanged === true;
    if (!blockOnly) {
      this.unfoldedAiCommentIds = [];
    }
    if (res.subRootBlocked === true) {
      this.closeSubReplies();
    }
    if (res.needReload && this.commentOid !== '') {
      otherFeed.invalidateForReload();
      clearStoryCommentPaneScrollAnchor(this.scrollStateFor(this.inactiveSortMode()));
      void this.loadCommentsForSort(activeSort, true);
      if (res.subRootBlocked !== true && this.subRoot !== null) {
        this.openSubReplies(this.subRoot, true);
      }
      return;
    }
    if (res.nextMain !== null) {
      activeFeed.replaceComments(res.nextMain);
      if (res.nextMain.length === 0 && prevLen > 0) {
        activeFeed.filteredOutCount = prevLen;
      }
      this.syncActiveLoadedCount();
      if (!blockOnly) {
        this.scheduleMainAvatarScan(activeSort, activeFeed.comments, true);
      }
    }
    if (otherFeed.loaded) {
      if (blockOnly) {
        otherFeed.replaceComments(HomeFilterEngine.filterLocalBlockedComments(otherFeed.comments));
      } else {
        otherFeed.invalidateForReload();
        clearStoryCommentPaneScrollAnchor(this.scrollStateFor(this.inactiveSortMode()));
      }
    }
    if (res.subRootBlocked !== true && res.nextSub !== null) {
      this.subReplies = res.nextSub;
      if (!blockOnly) {
        this.scheduleSubAvatarScan(this.subReplies, true);
      }
    }
    if (res.subRootBlocked !== true && this.subDialogReplies.length > 0) {
      if (blockOnly) {
        this.subDialogReplies = HomeFilterEngine.filterLocalBlockedComments(this.subDialogReplies);
      } else {
        this.subDialogReplies = HomeFilterEngine.reapplyCommentFilter(this.subDialogReplies, this.ownerMid, true);
        this.scheduleSubDialogAvatarScan(this.subDialogReplies, this.subDialogReqSeq);
      }
    }
  }

  private sheetHeaderTopPad(): number {
    if (this.compact) {
      return 10;
    }
    return resolveSubReplySheetChrome(this.playerInfoBoxStyle, this.flushDocked, false).headerPadTop;
  }

  private sheetBg(): ResourceColor {
    if (!this.hdsOn) {
      return resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark) ? this.pal.surface : this.pal.bg;
    }
    // 叠加于原生 ImmersiveMaterial / Rosen 玻璃之上的校色薄纱：
    // 浅色下防止纯黑视频舞台将玻璃压灰导致深字对比度不足；深色下防止高亮视频画面冲淡次级信息，同时保留动态光感透射。
    return this.themeDark ? '#4D0F131C' : '#B8F6F8FC';
  }

  private dimColor(): string {
    if (!this.hdsOn) {
      return this.pal.dim;
    }
    return this.themeDark ? '#C8D0DE' : '#454C59';
  }

  private dim2Color(): string {
    if (!this.hdsOn) {
      return this.pal.dim2;
    }
    return this.themeDark ? '#B0BCCE' : '#555D6C';
  }

  private ctrlBg(): ResourceColor {
    if (!this.hdsOn) {
      return this.pal.surface2;
    }
    return this.themeDark ? '#24FFFFFF' : '#9EFFFFFF';
  }

  private dividerColor(): ResourceColor {
    if (!this.hdsOn) {
      return this.pal.lineSoft;
    }
    return this.themeDark ? '#26FFFFFF' : '#240F172A';
  }

  private glassBorder(): BorderOptions {
    if (!this.hdsOn) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    const rim: BorderOptions = {
      width: 0.5,
      color: this.themeDark ? '#26FFFFFF' : '#CCFFFFFF'
    };
    return rim;
  }

  private isAiUnfolded(key: string): boolean {
    return this.unfoldedAiCommentIds.indexOf(key) >= 0;
  }

  private unfoldAiComment(key: string): void {
    this.unfoldedAiCommentIds = appendUniqueId(this.unfoldedAiCommentIds, key);
  }

  private isAiFolded(c: CommentItem, key: string): boolean {
    return AiCommentGuard.shouldFold(c, this.aiCommentFilterMode, this.aiCommentThreshold, this.isAiUnfolded(key));
  }

  private blockAiCommentUser(c: CommentItem, forceAsk: boolean = false): void {
    this.threadCtrl.blockAiCommentUser(c, this.commentOid, 1, (mid: number) => {
      this.hotFeed.replaceComments(AiCommentGuard.removeMidFromList(this.hotFeed.comments, mid));
      this.timeFeed.replaceComments(AiCommentGuard.removeMidFromList(this.timeFeed.comments, mid));
      this.subReplies = AiCommentGuard.removeMidFromList(this.subReplies, mid);
      this.subDialogReplies = AiCommentGuard.removeMidFromList(this.subDialogReplies, mid);
      if (this.subRoot !== null && this.subRoot.mid > 0 && this.subRoot.mid === mid) {
        this.closeSubReplies();
      }
      this.syncActiveLoadedCount();
    }, forceAsk);
  }

  private batchBlockAiMids(mids: number[]): void {
    if (mids.length === 0) {
      return;
    }
    this.hotFeed.replaceComments(AiCommentGuard.removeMidsFromList(this.hotFeed.comments, mids));
    this.timeFeed.replaceComments(AiCommentGuard.removeMidsFromList(this.timeFeed.comments, mids));
    this.subReplies = AiCommentGuard.removeMidsFromList(this.subReplies, mids);
    this.subDialogReplies = AiCommentGuard.removeMidsFromList(this.subDialogReplies, mids);
    this.syncActiveLoadedCount();
  }

  private scheduleMainAvatarScan(sortMode: number, list: CommentItem[], resetScope: boolean): void {
    const targetMode: number = storyNormalizeCommentSortMode(sortMode);
    this.threadCtrl.scheduleMainAvatarScan(
      list,
      this.ownerMid,
      () => this.feedFor(targetMode).comments,
      (next: CommentItem[]) => {
        this.feedFor(targetMode).replaceComments(next);
        if (targetMode === this.commentSortMode) {
          this.syncActiveLoadedCount();
        }
      },
      resetScope
    );
  }

  private scheduleSubAvatarScan(list: CommentItem[], resetScope: boolean): void {
    this.threadCtrl.scheduleSubAvatarScan(
      list, this.ownerMid, () => this.subReplies, (next: CommentItem[]) => { this.subReplies = next; }, resetScope
    );
  }

  private scheduleSubDialogAvatarScan(list: CommentItem[], expectedSeq: number): void {
    this.threadCtrl.scheduleSubAvatarScan(
      list,
      this.ownerMid,
      () => this.subDialogReplies,
      (next: CommentItem[]) => { this.subDialogReplies = next; },
      false,
      () => !this.disposed && this.subDialogOpen && this.subDialogReqSeq === expectedSeq
    );
  }

  private isCommentExpanded(key: string): boolean {
    return this.expandedCommentIds.indexOf(key) >= 0;
  }

  private toggleCommentExpanded(key: string): void {
    Haptics.tick();
    this.expandedCommentIds = toggleIdInList(this.expandedCommentIds, key);
  }

  private isUpComment(c: CommentItem): boolean {
    return isCommentByOwner(c, this.ownerMid);
  }

  private async pickCommentPics(): Promise<void> {
    if (this.commentUploading) {
      return;
    }
    const next: UploadedDynPic[] | null = await pickAndUploadCommentPics(
      this.commentPics,
      9,
      (u: boolean) => { this.commentUploading = u; }
    );
    if (next !== null && !this.disposed) {
      this.commentPics = next;
    }
  }

  private async pickSubPics(): Promise<void> {
    if (this.subReplyUploading) {
      return;
    }
    const next: UploadedDynPic[] | null = await pickAndUploadCommentPics(
      this.subReplyPics,
      9,
      (u: boolean) => { this.subReplyUploading = u; }
    );
    if (next !== null && !this.disposed) {
      this.subReplyPics = next;
    }
  }

  private ensureSortPaneLoaded(sortMode: number): void {
    const normSort: number = storyNormalizeCommentSortMode(sortMode);
    const feed: StoryCommentSortFeedModel = this.feedFor(normSort);
    if (shouldStorySortPaneLazyLoad(
      feed.loaded, feed.loading, feed.loadError, feed.comments.length, this.commentClosed || feed.closed, this.commentOid
    )) {
      void this.loadCommentsForSort(normSort, true);
    }
  }

  private async loadCommentsForSort(sortMode: number, reset: boolean): Promise<void> {
    const oid: string = this.commentOid;
    const reqSort: number = storyNormalizeCommentSortMode(sortMode);
    const feed: StoryCommentSortFeedModel = this.feedFor(reqSort);
    if (oid === '') {
      feed.loading = false;
      feed.loadingMore = false;
      return;
    }
    if (this.commentClosed && !reset) {
      feed.loading = false;
      feed.loadingMore = false;
      feed.hasMore = false;
      return;
    }
    let reqSeq: number = feed.reqSeq;
    if (reset) {
      reqSeq = ++feed.reqSeq;
      feed.savedScrollY = 0;
      clearStoryCommentPaneScrollAnchor(this.scrollStateFor(reqSort));
      if (reqSort === this.subOpenedFromSortMode) {
        this.clearCommentScrollRestoreTimer();
      }
      this.resetScrollerToTop(reqSort);
      feed.page = 1;
      feed.loading = true;
      feed.hasMore = true;
      feed.loadingMore = false;
      feed.loadError = '';
      feed.closed = false;
      feed.filteredOutCount = 0;
    } else {
      if (feed.loading || feed.loadingMore || !feed.hasMore) {
        return;
      }
      feed.loadingMore = true;
    }
    const reqPage: number = reset ? 1 : (feed.page + 1);
    try {
      const list: CommentItem[] = await BiliVideoApi.fetchComments(oid, 1, reqPage, reqSort, this.ownerMid);
      if (this.disposed || this.commentOid !== oid || reqSeq !== feed.reqSeq) {
        return;
      }
      const meta: CommentFetchMeta = BiliVideoApi.getLastCommentFetchMeta(oid, 1, reqSort);
      if (reset) {
        feed.replaceComments(list);
        feed.page = 1;
        feed.loaded = true;
        feed.closed = meta.closed;
        feed.loadError = meta.ok ? '' : (meta.errorMsg !== '' ? meta.errorMsg : '评论加载失败');
        feed.filteredOutCount = (meta.ok && !meta.closed && list.length === 0 && meta.rawCount > 0)
          ? meta.filteredOutCount
          : 0;
        feed.hasMore = meta.ok && !meta.closed && meta.hasMore;
        feed.loading = false;
        if (meta.closed) {
          this.commentClosed = true;
          this.hotFeed.closed = true;
          this.timeFeed.closed = true;
          this.commentServerTotal = 0;
        } else if (meta.ok) {
          this.commentClosed = false;
          if (meta.serverTotalCount > 0) {
            this.commentServerTotal = meta.serverTotalCount;
          } else if (reqSort === this.commentSortMode && this.commentServerTotal === 0) {
            this.commentServerTotal = 0;
          }
        }
        if (reqSort === this.commentSortMode) {
          this.syncActiveLoadedCount();
        }
        const syncTotal: number = storyResolveCommentSheetTotal(
          meta.ok, meta.closed, meta.serverTotalCount, list.length, meta.rawCount
        );
        if (syncTotal >= 0 && (meta.closed || syncTotal > 0 || reqSort === this.commentSortMode)) {
          this.notifyServerTotal(oid, syncTotal, meta.closed);
        }
        AvatarCache.prefetchComments(list, 24);
        if (reqSort === this.commentSortMode) {
          this.scheduleMainAvatarScan(reqSort, list, true);
        }
      } else {
        if (!meta.ok) {
          feed.loadingMore = false;
          Toast.info('加载更多失败：' + (meta.errorMsg !== '' ? meta.errorMsg : '请稍后重试'));
          return;
        }
        if (meta.serverTotalCount > 0) {
          this.commentServerTotal = meta.serverTotalCount;
          this.notifyServerTotal(oid, meta.serverTotalCount, false);
        }
        if (list.length > 0) {
          const mergedRes: StoryCommentMergeResult = storyMergeUniqueComments(feed.comments, list);
          feed.replaceComments(mergedRes.merged);
          feed.filteredOutCount = 0;
          feed.page = reqPage;
          feed.hasMore = meta.hasMore;
          if (reqSort === this.commentSortMode) {
            this.syncActiveLoadedCount();
          }
          AvatarCache.prefetchComments(list, 24);
          if (reqSort === this.commentSortMode) {
            this.scheduleMainAvatarScan(reqSort, list, false);
          }
        } else if (meta.hasMore) {
          feed.page = reqPage;
          if (feed.comments.length === 0) {
            feed.filteredOutCount += meta.filteredOutCount;
          }
          feed.hasMore = true;
        } else {
          feed.hasMore = false;
        }
        feed.loadingMore = false;
      }
    } catch (_e) {
      if (!this.disposed && this.commentOid === oid && reqSeq === feed.reqSeq) {
        if (reset) {
          feed.loaded = true;
          feed.loadError = '评论加载异常';
          feed.loading = false;
        } else {
          feed.loadingMore = false;
        }
      }
    }
  }

  private commitSortIndex(idx: number, fromGesture: boolean): void {
    const nextMode: number = storyIndexToSortMode(idx);
    const targetIdx: number = storySortModeToIndex(nextMode);
    const changed: boolean = this.commentSortMode !== nextMode;
    this.sortSwiperInitIdx = targetIdx;
    if (changed) {
      if (fromGesture) {
        Haptics.tick();
      }
      this.commentSortMode = nextMode;
      this.controller.sortMode = nextMode;
      this.syncActiveLoadedCount();
    }
    this.ensureSortPaneLoaded(nextMode);
  }

  private switchCommentSort(mode: number): void {
    const nextMode: number = storyNormalizeCommentSortMode(mode);
    if (this.commentSortMode === nextMode) {
      return;
    }
    const targetIdx: number = storySortModeToIndex(nextMode);
    Haptics.tick();
    this.commentSortMode = nextMode;
    this.controller.sortMode = nextMode;
    this.sortSwiperInitIdx = targetIdx;
    this.resetSortDragProgress();
    this.syncActiveLoadedCount();
    this.programmaticTargetIdx = targetIdx;
    this.clearProgrammaticTimer();
    this.programmaticTimer = setTimeout(() => {
      this.programmaticTimer = -1;
      this.programmaticTargetIdx = -1;
    }, Math.max(260, Motion.swiperDuration(240, this.animationSpeed) + 120));
    this.ensureSortPaneLoaded(nextMode);
    try {
      this.sortSwiperCtrl.changeIndex(targetIdx, true);
    } catch (_e) {
      this.programmaticTargetIdx = -1;
      this.clearProgrammaticTimer();
    }
  }

  private applyLikeToFeed(feed: StoryCommentSortFeedModel, rpid: string, nextLike: boolean): void {
    let changed: boolean = false;
    const arr: CommentItem[] = feed.comments.slice();
    for (let i = 0; i < arr.length; i++) {
      if (arr[i].rpid === rpid) {
        arr[i] = storyCloneCommentWithLike(arr[i], nextLike);
        changed = true;
      }
    }
    if (changed) {
      feed.replaceComments(arr);
    }
  }

  private syncMainAndSubRootLike(rpid: string, nextLike: boolean): void {
    if (this.subRoot !== null && this.subRoot.rpid === rpid) {
      this.subRoot = storyCloneCommentWithLike(this.subRoot, nextLike);
    }
    this.applyLikeToFeed(this.hotFeed, rpid, nextLike);
    this.applyLikeToFeed(this.timeFeed, rpid, nextLike);
  }

  private toggleCommentLike(c: CommentItem): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞评论');
      return;
    }
    const nextLike: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLike).then((ok: boolean) => {
      if (ok && !this.disposed) {
        this.syncMainAndSubRootLike(c.rpid, nextLike);
      } else if (!ok) {
        Toast.err('点赞失败');
      }
    });
  }

  private toggleSubRootLike(): void {
    if (this.subRoot === null) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞评论');
      return;
    }
    const c: CommentItem = this.subRoot;
    const nextLike: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLike).then((ok: boolean) => {
      if (ok && !this.disposed) {
        this.syncMainAndSubRootLike(c.rpid, nextLike);
      } else if (!ok) {
        Toast.err('点赞失败');
      }
    });
  }

  private applyDislikeToFeed(feed: StoryCommentSortFeedModel, rpid: string, nextDislike: boolean): void {
    let changed: boolean = false;
    const arr: CommentItem[] = feed.comments.slice();
    for (let i = 0; i < arr.length; i++) {
      if (arr[i].rpid === rpid) {
        const cur: CommentItem = arr[i];
        const nextLiked: boolean = nextDislike ? false : cur.isLiked;
        const nextCount: number = (nextDislike && cur.isLiked) ? Math.max(0, cur.likeCount - 1) : cur.likeCount;
        arr[i] = cloneCommentWithUpdates(cur, nextLiked, nextCount, nextDislike);
        changed = true;
      }
    }
    if (changed) {
      feed.replaceComments(arr);
    }
  }

  private syncMainAndSubRootDislike(rpid: string, nextDislike: boolean): void {
    if (this.subRoot !== null && this.subRoot.rpid === rpid) {
      const cur: CommentItem = this.subRoot;
      const nextLiked: boolean = nextDislike ? false : cur.isLiked;
      const nextCount: number = (nextDislike && cur.isLiked) ? Math.max(0, cur.likeCount - 1) : cur.likeCount;
      this.subRoot = cloneCommentWithUpdates(cur, nextLiked, nextCount, nextDislike);
    }
    this.applyDislikeToFeed(this.hotFeed, rpid, nextDislike);
    this.applyDislikeToFeed(this.timeFeed, rpid, nextDislike);
  }

  private toggleCommentDislike(c: CommentItem): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点踩评论');
      return;
    }
    const nextDislike: boolean = c.isDisliked !== true;
    Haptics.tap();
    void BiliVideoApi.dislikeComment(c.oid, c.type, c.rpid, nextDislike).then((ok: boolean) => {
      if (ok && !this.disposed) {
        this.syncMainAndSubRootDislike(c.rpid, nextDislike);
      } else if (!ok) {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '操作失败');
      }
    });
  }

  private toggleSubRootDislike(): void {
    if (this.subRoot === null) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点踩评论');
      return;
    }
    const c: CommentItem = this.subRoot;
    const nextDislike: boolean = c.isDisliked !== true;
    Haptics.tap();
    void BiliVideoApi.dislikeComment(c.oid, c.type, c.rpid, nextDislike).then((ok: boolean) => {
      if (ok && !this.disposed) {
        this.syncMainAndSubRootDislike(c.rpid, nextDislike);
      } else if (!ok) {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '操作失败');
      }
    });
  }

  private clearCommentScrollRestoreTimer(): void {
    if (this.commentScrollRestoreTimer >= 0) {
      clearTimeout(this.commentScrollRestoreTimer);
      this.commentScrollRestoreTimer = -1;
    }
  }

  private closeSubReplies(): void {
    if (this.subRoot === null && !this.subPanelOpen) {
      return;
    }
    this.subAnimSeq += 1;
    const seq: number = this.subAnimSeq;
    this.subDialogReqSeq += 1;
    this.clearSubDialogScrollTimer();
    this.clearSubScrollTimer();
    this.clearSubExitFallbackTimer();
    this.threadCtrl.invalidateSubSession();
    this.subPanelOpen = false;
    this.highlightSubRpid = '';
    this.subHasPrev = false;
    this.subLoadingPrev = false;
    this.subReplyTarget = null;
    this.subEmoteOpen = false;
    this.subComposerOpen = false;
    this.clearSubComposerFocusTimer();
    this.subInputCtrl.stopEditing();
    const restoreSort: number = this.subOpenedFromSortMode;
    const targetY: number = this.feedFor(restoreSort).savedScrollY;
    const finalizeClose = (): void => {
      this.clearSubExitFallbackTimer();
      if (this.disposed || seq !== this.subAnimSeq || this.subPanelOpen) {
        return;
      }
      this.resetSubDialogState();
      this.subRoot = null;
      this.subSlideProgress = 0;
      if (targetY > 1) {
        this.clearCommentScrollRestoreTimer();
        this.commentScrollRestoreTimer = setTimeout(() => {
          this.commentScrollRestoreTimer = -1;
          if (this.disposed || this.subPanelOpen || this.subRoot !== null || this.commentSortMode !== restoreSort) {
            return;
          }
          try {
            const scroller: Scroller = this.scrollerFor(restoreSort);
            const off = scroller.currentOffset();
            const curY: number = off !== undefined ? off.yOffset : 0;
            if (Number.isFinite(curY) && curY < 1 && targetY > 20) {
              scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: false });
            }
          } catch (_e) {
          }
        }, 32);
      }
    };
    this.subExitFallbackTimer = setTimeout(() => {
      this.subExitFallbackTimer = -1;
      finalizeClose();
    }, Motion.subPanelCloseFallbackMs(this.motionMode, this.animationSpeed));
    try {
      this.getUIContext().animateTo(
        Motion.subPanelCloseAnim(this.motionMode, this.animationSpeed, finalizeClose),
        () => {
          this.subSlideProgress = 0;
        }
      );
    } catch (_e) {
      finalizeClose();
    }
  }

  private openSubReplies(c: CommentItem, preserveSort: boolean = false, targetSub?: CommentItem): void {
    Haptics.tap();
    this.clearCommentScrollRestoreTimer();
    this.clearSubExitFallbackTimer();
    this.clearSubScrollTimer();
    this.resetSortSwipeTransientState();
    this.subAnimSeq += 1;
    const anchorRpid: string = (targetSub !== undefined && targetSub.rpid !== '' && targetSub.rpid !== c.rpid)
      ? targetSub.rpid : '';
    const wasOpen: boolean = this.subPanelOpen;
    const openedAtMs: number = Date.now();
    if (!wasOpen) {
      const curSort: number = this.commentSortMode;
      this.subOpenedFromSortMode = curSort;
      try {
        const off = this.scrollerFor(curSort).currentOffset();
        const curY: number = off !== undefined ? off.yOffset : 0;
        this.feedFor(curSort).savedScrollY = Number.isFinite(curY) && curY > 0 ? curY : 0;
      } catch (_e) {
        this.feedFor(curSort).savedScrollY = 0;
      }
      const paneState: StoryCommentPaneScrollState = this.scrollStateFor(curSort);
      if (paneState.pendingRestore === null && paneState.listViewportH > 0) {
        paneState.lastCaptured = this.readLivePaneScrollSnapshot(curSort);
      }
    }
    const prepareSubData = (): void => {
      this.resetSubDialogState();
      this.subRoot = c;
      this.highlightSubRpid = anchorRpid;
      this.subHasPrev = false;
      this.subLoadingPrev = false;
      this.subPanelOpen = true;
      this.subReplyTarget = null;
      this.subReplyDraft = '';
      this.subReplyPics = [];
      this.subReplyUploading = false;
      this.subEmoteOpen = false;
      this.subComposerOpen = false;
      this.clearSubComposerFocusTimer();
      this.subReplies = HomeFilterEngine.filterLocalBlockedComments(c.subReplies.slice());
      if (!wasOpen) {
        this.subSlideProgress = 0;
      }
    };
    if (!wasOpen) {
      // 首帧零时长提交挂载态与起始右偏位置，随后启动 120Hz 物理弹簧推入，避免 ArkUI 同帧吞动画
      this.flushStartFrame(prepareSubData);
      try {
        this.getUIContext().animateTo(Motion.subPanelOpenAnim(this.motionMode, this.animationSpeed), () => {
          this.subSlideProgress = 1;
        });
      } catch (_e) {
        this.subSlideProgress = 1;
      }
    } else {
      prepareSubData();
      this.subSlideProgress = 1;
      try {
        this.subListScroller.scrollToIndex(0, false);
      } catch (_se) {
      }
    }
    this.threadCtrl.loadSubRepliesFirstPage({
      root: c,
      fallbackUpMid: this.ownerMid,
      preserveSort: preserveSort,
      anchorRpid: anchorRpid,
      getActiveRootRpid: (): string => (this.subPanelOpen && this.subRoot !== null) ? this.subRoot.rpid : '',
      onStart: (effectiveSort: number) => {
        this.subSortMode = effectiveSort;
        this.subHasMore = true;
        this.subHasPrev = false;
        this.subLoadingPrev = false;
        this.subLoadingMore = false;
        this.subLoading = true;
      },
      onResult: (list: CommentItem[], hasMore: boolean, _effectiveSort: number, fetchOk?: boolean, hasPrev?: boolean) => {
        if (list.length > 0 || fetchOk === true) {
          this.subReplies = list;
          if (list.length > 0) {
            AvatarCache.prefetchComments(list, 20);
            this.scheduleSubAvatarScan(list, true);
          }
        }
        this.subHasMore = hasMore;
        this.subHasPrev = hasPrev === true;
        this.subLoading = false;
        if (anchorRpid !== '') {
          const showRoot: boolean = shouldShowSubReplyRoot(true, false, this.subReplyShowRoot);
          const targetIdx: number = computeSubReplyTargetListIndex(
            this.subReplies, c.rpid, anchorRpid, showRoot, this.subHasPrev && this.subReplies.length > 0
          );
          if (targetIdx >= 0) {
            this.clearSubScrollTimer();
            const delayMs: number = computeSubReplyScrollDelayMs(wasOpen, openedAtMs, Date.now());
            this.subScrollTimer = setTimeout(() => {
              this.subScrollTimer = -1;
              if (!this.disposed && this.subPanelOpen && !this.subDialogOpen &&
                this.subRoot !== null && this.subRoot.rpid === c.rpid) {
                try {
                  this.subListScroller.scrollToIndex(targetIdx, false, ScrollAlign.CENTER);
                } catch (_e) {
                }
              }
            }, delayMs);
          } else {
            this.highlightSubRpid = '';
          }
        }
      }
    });
  }

  private switchSubReplySort(mode: number): void {
    if (!this.subPanelOpen || this.subRoot === null) {
      return;
    }
    this.clearSubScrollTimer();
    this.threadCtrl.switchSubReplySort({
      root: this.subRoot,
      nextMode: mode,
      fallbackUpMid: this.ownerMid,
      getActiveRootRpid: (): string => (this.subPanelOpen && this.subRoot !== null) ? this.subRoot.rpid : '',
      onStart: (effectiveSort: number) => {
        this.highlightSubRpid = '';
        this.subSortMode = effectiveSort;
        this.subHasMore = true;
        this.subHasPrev = false;
        this.subLoadingPrev = false;
        this.subLoadingMore = false;
        this.subLoading = true;
        this.subReplies = [];
      },
      onResult: (list: CommentItem[], hasMore: boolean) => {
        this.subReplies = list;
        if (list.length > 0) {
          AvatarCache.prefetchComments(list, 20);
          this.scheduleSubAvatarScan(list, true);
        }
        this.subHasMore = hasMore;
        this.subLoading = false;
        try {
          this.subListScroller.scrollToIndex(0, false);
        } catch (_se) {
        }
      }
    });
  }

  private loadMoreSubReplies(): void {
    if (!this.subPanelOpen || this.subRoot === null || this.subLoading || this.subLoadingMore || !this.subHasMore) {
      return;
    }
    void this.threadCtrl.loadMoreSubReplies({
      root: this.subRoot,
      fallbackUpMid: this.ownerMid,
      getActiveRootRpid: (): string => (this.subPanelOpen && this.subRoot !== null) ? this.subRoot.rpid : '',
      getCurrentList: (): CommentItem[] => this.subReplies,
      onStart: () => {
        this.subLoadingMore = true;
      },
      onMerged: (nextList: CommentItem[], newlyFetched: CommentItem[], hasMore: boolean) => {
        this.subReplies = nextList;
        this.subHasMore = hasMore;
        if (newlyFetched.length > 0) {
          AvatarCache.prefetchComments(newlyFetched, 20);
          this.scheduleSubAvatarScan(newlyFetched, false);
        }
      },
      onFinish: () => {
        this.subLoadingMore = false;
      }
    });
  }

  private loadPrevSubReplies(): void {
    if (!this.subPanelOpen || this.subRoot === null || this.subLoading || this.subLoadingPrev || !this.subHasPrev) {
      return;
    }
    const activeRootRpid: string = this.subRoot.rpid;
    void this.threadCtrl.loadPrevSubReplies({
      root: this.subRoot,
      fallbackUpMid: this.ownerMid,
      getActiveRootRpid: (): string => (this.subPanelOpen && this.subRoot !== null) ? this.subRoot.rpid : '',
      getCurrentList: (): CommentItem[] => this.subReplies,
      onStart: () => {
        this.subLoadingPrev = true;
      },
      onPrepended: (nextList: CommentItem[], newlyFetched: CommentItem[], addedCount: number, hasPrev: boolean) => {
        this.subReplies = nextList;
        this.subHasPrev = hasPrev;
        if (newlyFetched.length > 0) {
          AvatarCache.prefetchComments(newlyFetched, 20);
          this.scheduleSubAvatarScan(newlyFetched, false);
        }
        if (addedCount > 0) {
          const showRoot: boolean = shouldShowSubReplyRoot(true, false, this.subReplyShowRoot);
          const leading: number = (showRoot ? 1 : 0) + (hasPrev ? 1 : 0);
          const boundaryIdx: number = leading + addedCount;
          this.clearSubScrollTimer();
          this.subScrollTimer = setTimeout(() => {
            this.subScrollTimer = -1;
            if (!this.disposed && this.subPanelOpen && !this.subDialogOpen &&
              this.subRoot !== null && this.subRoot.rpid === activeRootRpid) {
              try {
                this.subListScroller.scrollToIndex(boundaryIdx, false, ScrollAlign.CENTER);
              } catch (_e) {
              }
            }
          }, 40);
        }
      },
      onFinish: () => {
        this.subLoadingPrev = false;
      }
    });
  }

  private clearSubDialogScrollTimer(): void {
    if (this.subDialogScrollTimer >= 0) {
      clearTimeout(this.subDialogScrollTimer);
      this.subDialogScrollTimer = -1;
    }
  }

  private resetSubDialogState(): void {
    this.subDialogReqSeq += 1;
    this.clearSubDialogScrollTimer();
    this.subDialogOpen = false;
    this.subDialogId = '';
    this.subDialogAnchorRpid = '';
    this.subDialogReplies = [];
    this.subDialogLoading = false;
    this.subDialogLoadingMore = false;
    this.subDialogHasMore = false;
    this.subDialogNextMinFloor = 0;
    this.subDialogNextOffset = '';
  }

  private closeSubDialog(): void {
    if (!this.subDialogOpen) {
      return;
    }
    this.resetSubDialogState();
  }

  private clearSubComposerFocusTimer(): void {
    if (this.subComposerFocusTimer >= 0) {
      clearTimeout(this.subComposerFocusTimer);
      this.subComposerFocusTimer = -1;
    }
  }

  private isSubFabAnchoredLeft(): boolean {
    return resolveSubReplyFabAnchorLeft(this.smartGripOn, this.smartGripSide);
  }

  private subListBottomPad(): number {
    return resolveSubReplyListBottomPadVp(this.subReplyInputMode, this.compact, this.bottomInset);
  }

  private focusSubReplyInput(): void {
    try {
      focusControl.requestFocus('story_sub_input');
    } catch (_e) {
    }
  }

  private openSubComposerAndFocus(): void {
    if (isSubReplyFabMode(this.subReplyInputMode)) {
      if (!this.subComposerOpen) {
        this.subComposerOpen = true;
      }
      this.clearSubComposerFocusTimer();
      this.subComposerFocusTimer = setTimeout(() => {
        this.subComposerFocusTimer = -1;
        if (!this.disposed && this.subPanelOpen && this.subComposerOpen) {
          this.focusSubReplyInput();
        }
      }, 60);
      return;
    }
    this.focusSubReplyInput();
  }

  private collapseSubComposer(): void {
    this.clearSubComposerFocusTimer();
    this.subInputCtrl.stopEditing();
    this.subEmoteOpen = false;
    this.subComposerOpen = false;
  }

  private openSubReplyDialog(c: CommentItem): void {
    if (this.subRoot === null) {
      return;
    }
    const root: CommentItem = this.subRoot;
    const dlgId: string = resolveCommentDialogId(c, root.rpid);
    if (dlgId === '') {
      Toast.info('该回复暂无关联对话');
      return;
    }
    const localSeed: CommentItem[] = HomeFilterEngine.filterLocalBlockedComments(
      buildSubDialogLocalSeed(this.subReplies, c, dlgId)
    );
    const seq: number = ++this.subDialogReqSeq;
    this.clearSubDialogScrollTimer();
    this.subDialogOpen = true;
    this.subDialogId = dlgId;
    this.subDialogAnchorRpid = c.rpid;
    this.subDialogReplies = localSeed;
    this.subDialogLoading = true;
    this.subDialogLoadingMore = false;
    this.subDialogHasMore = false;
    this.subDialogNextMinFloor = 0;
    this.subDialogNextOffset = '';

    void BiliVideoApi.fetchSubCommentDialog(
      root.oid, root.type, root.rpid, dlgId, 0, 20, this.ownerMid
    ).then((page: CommentDialogPage) => {
      if (this.disposed || seq !== this.subDialogReqSeq || !this.subDialogOpen ||
        this.subRoot === null || this.subRoot.rpid !== root.rpid) {
        return;
      }
      const outcome: SubDialogFirstPageOutcome = resolveSubDialogFirstPageOutcome(
        this.subDialogReplies,
        page.items,
        page.ok,
        c,
        HomeFilterEngine.isCommentBlockedByLocalUser(c)
      );
      this.subDialogReplies = outcome.items;
      if (outcome.useServerMeta) {
        this.subDialogNextMinFloor = page.nextMinFloor;
        this.subDialogNextOffset = page.nextOffset;
        this.subDialogHasMore = page.hasMore;
        if (page.items.length > 0) {
          AvatarCache.prefetchComments(page.items, 20);
          this.scheduleSubDialogAvatarScan(page.items, seq);
        }
        const targetIdx: number = findSubDialogAnchorScrollIndex(page.items, c.rpid, 1, 3);
        if (targetIdx >= 0) {
          this.clearSubDialogScrollTimer();
          this.subDialogScrollTimer = setTimeout(() => {
            this.subDialogScrollTimer = -1;
            if (!this.disposed && this.subPanelOpen && this.subDialogOpen && seq === this.subDialogReqSeq) {
              try {
                this.subDialogScroller.scrollToIndex(targetIdx, true, ScrollAlign.CENTER);
              } catch (_se) {
              }
            }
          }, 120);
        }
      }
      this.subDialogLoading = false;
    });
  }

  private async loadMoreSubReplyDialog(): Promise<void> {
    if (this.subRoot === null || !this.subDialogOpen || this.subDialogId === '' ||
      this.subDialogLoading || this.subDialogLoadingMore || !this.subDialogHasMore) {
      return;
    }
    const root: CommentItem = this.subRoot;
    const dlgId: string = this.subDialogId;
    const seq: number = this.subDialogReqSeq;
    this.subDialogLoadingMore = true;
    try {
      const page: CommentDialogPage = await BiliVideoApi.fetchSubCommentDialog(
        root.oid,
        root.type,
        root.rpid,
        dlgId,
        this.subDialogNextMinFloor,
        20,
        this.ownerMid,
        undefined,
        this.subDialogNextOffset
      );
      if (!this.disposed && seq === this.subDialogReqSeq && this.subDialogOpen &&
        this.subRoot !== null && this.subRoot.rpid === root.rpid) {
        const merged: SubDialogMergeOutcome = mergeSubDialogRepliesPage(
          this.subDialogReplies,
          page.items,
          this.subDialogNextMinFloor,
          page.nextMinFloor,
          page.nextOffset,
          page.hasMore
        );
        this.subDialogReplies = merged.merged;
        this.subDialogNextMinFloor = merged.nextMinFloor;
        this.subDialogNextOffset = merged.nextOffset;
        this.subDialogHasMore = merged.hasMore;
        if (page.items.length > 0) {
          AvatarCache.prefetchComments(page.items, 20);
          this.scheduleSubDialogAvatarScan(page.items, seq);
        }
      }
    } finally {
      if (!this.disposed && seq === this.subDialogReqSeq) {
        this.subDialogLoadingMore = false;
      }
    }
  }

  private toggleSubOrDialogLike(c: CommentItem): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞评论');
      return;
    }
    const subMut: CommentLikeMutation = applyOptimisticCommentLike(this.subReplies, c.rpid);
    const dlgMut: CommentLikeMutation = applyOptimisticCommentLike(this.subDialogReplies, c.rpid);
    if (!subMut.found && !dlgMut.found) {
      return;
    }
    Haptics.tick();
    const nextLiked: boolean = dlgMut.found ? dlgMut.nextLiked : subMut.nextLiked;
    if (subMut.found) {
      this.subReplies = subMut.list;
    }
    if (dlgMut.found) {
      this.subDialogReplies = dlgMut.list;
    }
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLiked).then((ok: boolean) => {
      if (!ok && !this.disposed) {
        if (subMut.found) {
          this.subReplies = revertOptimisticCommentLike(
            this.subReplies, c.rpid, subMut.prevLiked, subMut.prevLikeCount, subMut.prevDisliked
          );
        }
        if (dlgMut.found) {
          this.subDialogReplies = revertOptimisticCommentLike(
            this.subDialogReplies, c.rpid, dlgMut.prevLiked, dlgMut.prevLikeCount, dlgMut.prevDisliked
          );
        }
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '点赞失败，请稍后重试');
      }
    });
  }

  private toggleSubReplyLike(c: CommentItem, _sIdx: number): void {
    this.toggleSubOrDialogLike(c);
  }

  private toggleSubDialogLike(c: CommentItem, _dIdx: number): void {
    this.toggleSubOrDialogLike(c);
  }

  private toggleSubOrDialogDislike(c: CommentItem): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点踩评论');
      return;
    }
    const subMut: CommentDislikeMutation = applyOptimisticCommentDislike(this.subReplies, c.rpid);
    const dlgMut: CommentDislikeMutation = applyOptimisticCommentDislike(this.subDialogReplies, c.rpid);
    if (!subMut.found && !dlgMut.found) {
      return;
    }
    Haptics.tick();
    const nextDisliked: boolean = dlgMut.found ? dlgMut.nextDisliked : subMut.nextDisliked;
    if (subMut.found) {
      this.subReplies = subMut.list;
    }
    if (dlgMut.found) {
      this.subDialogReplies = dlgMut.list;
    }
    void BiliVideoApi.dislikeComment(c.oid, c.type, c.rpid, nextDisliked).then((ok: boolean) => {
      if (!ok && !this.disposed) {
        if (subMut.found) {
          this.subReplies = revertOptimisticCommentDislike(
            this.subReplies, c.rpid, subMut.prevDisliked, subMut.prevLiked, subMut.prevLikeCount
          );
        }
        if (dlgMut.found) {
          this.subDialogReplies = revertOptimisticCommentDislike(
            this.subDialogReplies, c.rpid, dlgMut.prevDisliked, dlgMut.prevLiked, dlgMut.prevLikeCount
          );
        }
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '操作失败，请稍后重试');
      }
    });
  }

  private toggleSubReplyDislike(c: CommentItem, _sIdx: number): void {
    this.toggleSubOrDialogDislike(c);
  }

  private toggleSubDialogDislike(c: CommentItem, _dIdx: number): void {
    this.toggleSubOrDialogDislike(c);
  }

  private isMainMentionPickerVisible(): boolean {
    return this.commentMentionQuery !== null &&
      this.commentMentionQuery.replaceStart !== this.commentMentionDismissedStart;
  }

  private isSubMentionPickerVisible(): boolean {
    return this.subMentionQuery !== null &&
      this.subMentionQuery.replaceStart !== this.subMentionDismissedStart;
  }

  private localMainMentionCandidates(): CommentMentionUser[] {
    return buildLocalMentionCandidates(0, '', '', this.feedFor(this.commentSortMode).comments, undefined, 12);
  }

  private localSubMentionCandidates(): CommentMentionUser[] {
    const extra: CommentItem[] = [];
    if (this.subRoot !== null) {
      extra.push(this.subRoot);
    }
    if (this.subReplyTarget !== null) {
      extra.push(this.subReplyTarget);
    }
    return buildLocalMentionCandidates(0, '', '', this.subReplies, extra, 12);
  }

  private handleMainMentionButtonTap(): void {
    Haptics.tick();
    if (this.isMainMentionPickerVisible()) {
      this.commentMentionDismissedStart = this.commentMentionQuery !== null ? this.commentMentionQuery.replaceStart : -1;
      return;
    }
    if (this.commentEmoteOpen) {
      this.animateReading(() => {
        this.commentEmoteOpen = false;
      });
    }
    if (this.commentMentionQuery !== null) {
      this.commentMentionDismissedStart = -1;
      return;
    }
    this.commentMentionDismissedStart = -1;
    this.commentInputCtrl.insertText('@');
  }

  private handlePickMainMention(u: CommentMentionUser): void {
    const q: ActiveMentionSpanQuery | null = this.commentMentionQuery;
    this.commentSelectedMentions[u.uname] = u.mid;
    this.commentMentionQuery = null;
    this.commentMentionDismissedStart = -1;
    this.commentInputCtrl.insertMention(
      u.uname,
      q !== null ? q.replaceStart : -1,
      q !== null ? q.replaceEnd : -1
    );
  }

  private handleSubMentionButtonTap(): void {
    Haptics.tick();
    if (this.isSubMentionPickerVisible()) {
      this.subMentionDismissedStart = this.subMentionQuery !== null ? this.subMentionQuery.replaceStart : -1;
      return;
    }
    if (this.subEmoteOpen) {
      this.animateReading(() => {
        this.subEmoteOpen = false;
      });
    }
    if (this.subMentionQuery !== null) {
      this.subMentionDismissedStart = -1;
      return;
    }
    this.subMentionDismissedStart = -1;
    this.subInputCtrl.insertText('@');
  }

  private handlePickSubMention(u: CommentMentionUser): void {
    const q: ActiveMentionSpanQuery | null = this.subMentionQuery;
    this.subSelectedMentions[u.uname] = u.mid;
    this.subMentionQuery = null;
    this.subMentionDismissedStart = -1;
    this.subInputCtrl.insertMention(
      u.uname,
      q !== null ? q.replaceStart : -1,
      q !== null ? q.replaceEnd : -1
    );
  }

  private submitSubReply(): void {
    if (this.subRoot === null) {
      return;
    }
    const raw: string = this.subReplyDraft.trim();
    if (raw === '' && this.subReplyPics.length === 0) {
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
    const root: CommentItem = this.subRoot;
    const target: CommentItem | null = this.subReplyTarget;
    const finalMsg: string = formatSubReplyContent(raw, target);
    const targetRpid: string = target !== null ? target.rpid : '';
    const parentRpid: string = target !== null ? target.rpid : root.rpid;
    const pics: UploadedDynPic[] = this.subReplyPics.slice();
    const atMap: Record<string, number> = buildMentionAtNameToMidPayload(raw, this.subSelectedMentions);
    Haptics.confirm();
    this.threadCtrl.postComment(root.oid, root.type, finalMsg, root.rpid, parentRpid, pics, (ok: boolean) => {
      if (!ok) {
        return;
      }
      const rawPosted: CommentItem | null = BiliVideoApi.lastPostedComment;
      const postedIsUp: boolean = rawPosted !== null && this.isUpComment(rawPosted);
      const posted: CommentItem | null = (rawPosted !== null && postedIsUp && !rawPosted.isUpOwner)
        ? cloneCommentWithOwnerFlag(rawPosted, true)
        : rawPosted;
      this.subReplyDraft = '';
      this.subReplyPics = [];
      this.subReplyTarget = null;
      this.subEmoteOpen = false;
      this.subComposerOpen = false;
      this.subMentionQuery = null;
      this.subMentionDismissedStart = -1;
      this.subMentionNames = [];
      this.subSelectedMentions = {};
      this.clearSubComposerFocusTimer();
      this.subInputCtrl.stopEditing();
      if (this.subRoot !== null && this.subRoot.rpid === root.rpid) {
        this.subRoot = cloneCommentWithReplyDelta(this.subRoot, 1, '', postedIsUp, posted);
      }
      this.hotFeed.replaceComments(adjustCommentReplyCountInList(this.hotFeed.comments, root.rpid, 1, '', postedIsUp, posted));
      this.timeFeed.replaceComments(adjustCommentReplyCountInList(this.timeFeed.comments, root.rpid, 1, '', postedIsUp, posted));
      const nextSubTotal: number = Math.max(this.commentServerTotal, this.activeLoadedCount) + 1;
      this.commentServerTotal = nextSubTotal;
      this.notifyServerTotal(this.commentOid, nextSubTotal, false);
      this.threadCtrl.refreshSubRepliesAfterPost({
        root: root,
        posted: posted,
        replyTargetRpid: targetRpid,
        fallbackUpMid: this.ownerMid,
        currentHasPrev: this.subHasPrev,
        currentHasMore: this.subHasMore,
        getActiveRootRpid: (): string => this.subRoot !== null ? this.subRoot.rpid : '',
        getCurrentList: (): CommentItem[] => this.subReplies,
        onResult: (nextList: CommentItem[], hasMore: boolean, preservePosition?: boolean) => {
          this.subReplies = nextList;
          this.subHasMore = hasMore;
          if (preservePosition !== true) {
            this.subHasPrev = false;
            this.subLoadingPrev = false;
            this.scheduleSubAvatarScan(nextList, true);
          } else if (posted !== null && posted.rpid !== '') {
            this.scheduleSubAvatarScan([posted], false);
          }
        }
      });
      if (this.subDialogOpen && this.subDialogId !== '') {
        if (posted !== null && posted.rpid !== '') {
          const dlgRes: SubReplyPostedInsertResult = insertPostedSubDialogReplyInPlace(
            this.subDialogReplies, posted, targetRpid
          );
          if (dlgRes.inserted) {
            this.subDialogReplies = dlgRes.list;
            this.scheduleSubDialogAvatarScan([posted], this.subDialogReqSeq);
          }
        } else if (this.subDialogReplies.length <= 20) {
          const activeDlgId: string = this.subDialogId;
          const activeSeq: number = this.subDialogReqSeq;
          void BiliVideoApi.fetchSubCommentDialog(
            root.oid, root.type, root.rpid, activeDlgId, 0, 20, this.ownerMid
          ).then((page: CommentDialogPage) => {
            if (!this.disposed && this.subDialogOpen && activeSeq === this.subDialogReqSeq &&
              this.subRoot !== null && this.subRoot.rpid === root.rpid && page.items.length > 0) {
              this.subDialogReplies = page.items;
              this.subDialogNextMinFloor = page.nextMinFloor;
              this.subDialogNextOffset = page.nextOffset;
              this.subDialogHasMore = page.hasMore;
              this.scheduleSubDialogAvatarScan(page.items, activeSeq);
            }
          });
        }
      }
    }, Object.keys(atMap).length > 0 ? atMap : undefined);
  }

  private confirmDeleteMainComment(c: CommentItem): void {
    if (!BiliVideoApi.canDeleteComment(c, this.ownerMid)) {
      return;
    }
    Haptics.tap();
    AppCtx.confirm('删除评论', '确定要删除这条评论吗？删除后无法恢复。', '删除', () => {
      this.threadCtrl.deleteComment(c, this.commentOid, 1, () => {
        this.hotFeed.replaceComments(removeCommentByRpid(this.hotFeed.comments, c.rpid));
        this.timeFeed.replaceComments(removeCommentByRpid(this.timeFeed.comments, c.rpid));
        this.syncActiveLoadedCount();
        if (this.commentServerTotal > 0) {
          this.commentServerTotal = Math.max(0, this.commentServerTotal - 1);
          this.notifyServerTotal(this.commentOid, this.commentServerTotal, false);
        }
        if (this.subRoot !== null && this.subRoot.rpid === c.rpid) {
          this.resetSubDialogState();
          this.subPanelOpen = false;
          this.subSlideProgress = 0;
          this.subRoot = null;
          this.subReplies = [];
          this.subReplyTarget = null;
        }
      });
    }, true);
  }

  private confirmDeleteSubReply(sc: CommentItem): void {
    if (!BiliVideoApi.canDeleteComment(sc, this.ownerMid)) {
      return;
    }
    Haptics.tap();
    AppCtx.confirm('删除回复', '确定要删除这条回复吗？删除后无法恢复。', '删除', () => {
      const root: CommentItem | null = this.subRoot;
      const fallbackOid: string = root !== null ? root.oid : this.commentOid;
      const fallbackType: number = root !== null && root.type > 0 ? root.type : 1;
      this.threadCtrl.deleteComment(sc, fallbackOid, fallbackType, () => {
        this.subReplies = removeCommentByRpid(this.subReplies, sc.rpid);
        this.subDialogReplies = removeCommentByRpid(this.subDialogReplies, sc.rpid);
        if (root !== null) {
          if (this.subRoot !== null && this.subRoot.rpid === root.rpid) {
            this.subRoot = cloneCommentWithReplyDelta(this.subRoot, -1, sc.rpid);
          }
          this.hotFeed.replaceComments(adjustCommentReplyCountInList(this.hotFeed.comments, root.rpid, -1, sc.rpid));
          this.timeFeed.replaceComments(adjustCommentReplyCountInList(this.timeFeed.comments, root.rpid, -1, sc.rpid));
        }
        if (this.subReplyTarget !== null && this.subReplyTarget.rpid === sc.rpid) {
          this.subReplyTarget = null;
        }
        if (this.commentServerTotal > 0) {
          this.commentServerTotal = Math.max(0, this.commentServerTotal - 1);
          this.notifyServerTotal(this.commentOid, this.commentServerTotal, false);
        }
      });
    }, true);
  }

  private submitComment(): void {
    const msg: string = this.commentDraft.trim();
    const oid: string = this.commentOid;
    if (oid === '' || (msg === '' && this.commentPics.length === 0)) {
      return;
    }
    if (this.commentUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const pics: UploadedDynPic[] = this.commentPics.slice();
    const atMap: Record<string, number> = buildMentionAtNameToMidPayload(msg, this.commentSelectedMentions);
    Haptics.confirm();
    this.threadCtrl.postComment(oid, 1, msg, '', '', pics, (ok: boolean) => {
      if (ok && this.commentOid === oid) {
        this.commentDraft = '';
        this.commentPics = [];
        this.commentEmoteOpen = false;
        this.commentMentionQuery = null;
        this.commentMentionDismissedStart = -1;
        this.commentMentionNames = [];
        this.commentSelectedMentions = {};
        const nextMainTotal: number = Math.max(this.commentServerTotal, this.activeLoadedCount) + 1;
        this.commentServerTotal = nextMainTotal;
        this.notifyServerTotal(oid, nextMainTotal, false);
        // 发评成功后重置非当前排序页签缓存，确保切到「按时间」时立即看到新发评论且锚点在顶部
        Motion.beginTransitionPriority('story_comment_sheet', 320);
        const otherMode: number = this.inactiveSortMode();
        this.feedFor(otherMode).invalidateForReload();
        clearStoryCommentPaneScrollAnchor(this.scrollStateFor(otherMode));
        this.resetScrollerToTop(otherMode);
        void this.loadCommentsForSort(this.commentSortMode, true);
      }
    }, Object.keys(atMap).length > 0 ? atMap : undefined);
  }

  private triggerTimestampJump(key: string, sec: number, label: string): void {
    this.lastCommentLinkTapAt = Date.now();
    this.lastJumpedKey = key;
    this.lastJumpedSec = sec;
    this.onJumpTimestamp(sec, label);
  }

  private attachPlayingAidToUpSpace(up: UpSpaceRouteParam): void {
    const curAid: number = Number(this.oid);
    if (Number.isFinite(curAid) && curAid > 0 && (this.ownerMid <= 0 || up.mid === this.ownerMid)) {
      up.playingAid = Math.floor(curAid);
    }
  }

  private openCommentAuthorSpace(c: CommentItem): void {
    const up: UpSpaceRouteParam | null = buildCommentUpSpaceRoute(c);
    if (up === null) {
      return;
    }
    const curAid: number = Number(this.oid);
    if (Number.isFinite(curAid) && curAid > 0 && (this.ownerMid <= 0 || up.mid === this.ownerMid)) {
      up.playingAid = Math.floor(curAid);
    }
    Haptics.tap();
    this.onRequestClose();
    this.getStack().pushPathByName('up_space', up);
  }

  @Builder
  private subReplyView() {
    Column({ space: 0 }) {
      if (this.subRoot !== null) {
        // 楼中楼全部回复 / 查看对话视图（支持无限加载、按设置隐藏楼主原消息、查看对话链、点赞、带图/表情回复）
        Row({ space: 8 }) {
          if (this.subDialogOpen) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.chevron_left'))
                .fontSize(16)
                .fontColor([this.pal.fg])
            }
            .width(32)
            .height(32)
            .borderRadius(16)
            .backgroundColor(this.ctrlBg())
            .border(this.glassBorder())
            .id('story_sub_dialog_back_btn')
            .accessibilityText('返回楼中楼')
            .onClick(() => {
              Haptics.tick();
              this.closeSubDialog();
            })
          } else {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.chevron_left'))
                .fontSize(16)
                .fontColor([this.pal.fg])
            }
            .width(32)
            .height(32)
            .borderRadius(16)
            .backgroundColor(this.ctrlBg())
            .border(this.glassBorder())
            .id('story_sub_back_btn')
            .accessibilityText('返回主评论')
            .onClick(() => {
              Haptics.tick();
              this.closeSubReplies();
            })
          }

          Column({ space: 2 }) {
            if (this.subDialogOpen) {
              Text('查看对话')
                .fontSize(Tokens.fsSection)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .onClick(() => {
                  Haptics.tick();
                  this.closeSubDialog();
                })
              Text(formatSubDialogSubtitle(this.subDialogReplies.length, this.subDialogHasMore))
                .fontSize(11.5)
                .fontColor(this.dim2Color())
            } else {
              Text('回复 @' + PrefsStore.formatUpName(this.subRoot.mid, this.subRoot.uname))
                .fontSize(Tokens.fsSection)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('共 ' + Math.max(this.subRoot.replyCount, this.subReplies.length) + ' 条回复')
                .fontSize(11.5)
                .fontColor(this.dim2Color())
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (shouldShowSubReplyHeaderLikePill(this.subRoot !== null, this.subDialogOpen, false, this.subReplyShowRoot)) {
            Row({ space: 4 }) {
              SymbolGlyph(this.subRoot.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                .fontSize(14)
                .fontColor([this.subRoot.isLiked ? this.pal.accent : this.dimColor()])
              Text(this.subRoot.likeCount > 0 ? Format.count(this.subRoot.likeCount) : '赞楼主')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.subRoot.isLiked ? this.pal.accent : this.dimColor())
                .maxLines(1)
            }
            .id('story_sub_header_root_like_btn')
            .accessibilityText(this.subRoot.isLiked ? '取消点赞楼主评论' : '点赞楼主评论')
            .height(32)
            .padding({ left: 10, right: 11 })
            .borderRadius(this.subBox().chipRadius)
            .backgroundColor(this.subRoot.isLiked ? this.pal.accentSoft : this.ctrlBg())
            .border(this.subRoot.isLiked ? { width: 0, color: Color.Transparent } : this.glassBorder())
            .alignItems(VerticalAlign.Center)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              this.toggleSubRootLike();
            })
          }

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.expanded
              ? $r('sys.symbol.arrow_down_right_and_arrow_up_left')
              : $r('sys.symbol.arrow_up_left_and_arrow_down_right'))
              .fontSize(14.5)
              .fontColor([this.expanded ? this.pal.accent : this.dimColor()])
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(this.expanded ? this.pal.accentSoft : this.ctrlBg())
          .border(this.expanded ? { width: 0, color: Color.Transparent } : this.glassBorder())
          .accessibilityText(this.expanded ? '还原评论区' : '铺满评论区')
          .onClick(() => {
            this.onToggleExpand();
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(15)
              .fontColor([this.dimColor()])
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(this.ctrlBg())
          .border(this.glassBorder())
          .id('story_sub_close_btn')
          .onClick(() => {
            // 关闭整个评论抽屉时保留当前楼中楼/查看对话画面随抽屉整体滑出，不提前清空状态闪回主评论；真正复位由宿主 onDisappear -> resetOnDismiss 接管
            this.hotFeed.savedScrollY = 0;
            this.timeFeed.savedScrollY = 0;
            this.clearCommentScrollRestoreTimer();
            this.onRequestClose();
          })
        }
        .width('100%')
        .padding({
          left: this.compact ? 14 : 16,
          right: this.compact ? 14 : 16,
          top: this.sheetHeaderTopPad(),
          bottom: this.compact ? 8 : 10
        })
        .border({ width: { bottom: 0.5 }, color: this.dividerColor() })

        if (!this.subDialogOpen) {
          SubReplySortBar({
            sortMode: this.subSortMode,
            idPrefix: 'story',
            horizontalPad: this.compact ? 14 : 16,
            forceGlass: this.hdsOn,
            glassDark: this.themeDark,
            onSelectSort: (mode: number) => {
              this.switchSubReplySort(mode);
            }
          })
        }

        Stack({ alignContent: Alignment.TopStart }) {
          Column() {
            if (shouldShowSubReplyFullLoading(this.subLoading, this.subReplies.length, this.subRoot !== null, false, this.subReplyShowRoot)) {
          Column() {
            LoadingProgress().width(28).height(28).color(this.pal.accent)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (shouldShowSubReplyFullEmpty(this.subLoading, this.subReplies.length, this.subRoot !== null, false, this.subReplyShowRoot)) {
          Column() {
            Text('暂无回复，来抢个沙发吧').fontSize(Tokens.fsFoot).fontColor(this.dim2Color())
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: this.subBox().listSpace, scroller: this.subListScroller }) {
            if (shouldShowSubReplyRoot(this.subRoot !== null, false, this.subReplyShowRoot) && this.subRoot !== null) {
              ListItem() {
                SubReplyRootBlock({
                  root: this.subRoot,
                  replyCount: Math.max(this.subRoot.replyCount, this.subReplies.length),
                  isUpOwner: this.isUpComment(this.subRoot),
                  isHighlighted: false,
                  horizontalPad: 16,
                  thumbSize: 70,
                  keyPrefix: 'ssubr_',
                  forceGlass: this.hdsOn,
                  canDelete: BiliVideoApi.canDeleteComment(this.subRoot, this.ownerMid),
                  showDislike: true,
                  enableTimestamps: true,
                  maxTimestampSec: this.maxTimestampSec,
                  externalActiveSec: this.lastJumpedKey === (this.oid + '_root_' + this.subRoot.rpid) ? this.lastJumpedSec : -1,
                  onOpenUpSpace: (rc: CommentItem) => {
                    this.openCommentAuthorSpace(rc);
                  },
                  onOpenLink: (link: CommentJumpLink) => {
                    void BiliLinkNavigator.open({
                      stack: this.getStack(),
                      rawUrl: link.url !== '' ? link.url : link.key,
                      titleHint: link.title,
                      linkKind: link.kind,
                      picUrls: link.picUrls,
                      picRid: link.picRid,
                      isPlayerOrStoryTop: true,
                      onDecorateUpSpace: (up: UpSpaceRouteParam) => {
                        this.attachPlayingAidToUpSpace(up);
                      },
                      onBeforeNavigate: () => {
                        this.onRequestClose();
                      }
                    });
                  },
                  onJumpTimestamp: (ts: number, label?: string) => {
                    this.triggerTimestampJump(this.oid + '_root_' + (this.subRoot !== null ? this.subRoot.rpid : ''), ts, label ?? '');
                  },
                  onDelete: (rc: CommentItem) => {
                    this.confirmDeleteMainComment(rc);
                  },
                  onToggleLike: (_rc: CommentItem) => {
                    this.toggleSubRootLike();
                  },
                  onToggleDislike: (_rc: CommentItem) => {
                    this.toggleSubRootDislike();
                  },
                  onReplyRoot: (_rc: CommentItem) => {
                    this.subReplyTarget = null;
                    this.openSubComposerAndFocus();
                  }
                })
              }
            }
            if (this.subReplies.length === 0 && this.subLoading) {
              ListItem() {
                Column() {
                  LoadingProgress().width(24).height(24).color(this.pal.accent)
                }
                .width('100%')
                .padding({ top: 28, bottom: 20 })
                .alignItems(HorizontalAlign.Center)
              }
            } else if (this.subReplies.length === 0 && !this.subLoading) {
              ListItem() {
                Column() {
                  Text(resolveSubReplyEmptyHint(this.subReplyInputMode, this.isSubFabAnchoredLeft()))
                    .fontSize(Tokens.fsFoot)
                    .fontColor(this.dim2Color())
                }
                .width('100%')
                .padding({ top: 28, bottom: 20 })
                .alignItems(HorizontalAlign.Center)
              }
            }

            if (this.subHasPrev && this.subReplies.length > 0) {
              ListItem() {
                SubReplyLoadPrevBar({
                  loading: this.subLoadingPrev,
                  idPrefix: 'story',
                  forceGlass: this.hdsOn,
                  glassDark: this.themeDark,
                  onLoadPrev: () => {
                    this.loadPrevSubReplies();
                  }
                })
              }
            }

            ForEach(this.subReplies, (sc: CommentItem, sIdx: number) => {
              ListItem() {
                if (this.isAiFolded(sc, 'ssub_' + sc.rpid) && sc.rpid !== this.highlightSubRpid) {
                  Row() {
                    AiCommentFoldBar({
                      reason: sc.aiBotReason ?? '',
                      score: sc.aiBotScore ?? 0,
                      isRuleHit: sc.aiBotRuleHit === true,
                      canBlock: sc.mid > 0,
                      compact: true,
                      onExpand: () => { this.unfoldAiComment('ssub_' + sc.rpid); },
                      onBlock: () => { this.blockAiCommentUser(sc); }
                    })
                  }
                  .width('100%')
                  .padding({
                    left: this.subBox().padH,
                    right: this.subBox().padH,
                    top: this.subBox().continuous ? 6 : 2,
                    bottom: this.subBox().continuous ? 6 : 2
                  })
                  .border(this.subBox().showBottomDivider
                    ? { width: { bottom: 0.5 }, color: this.dividerColor() }
                    : { width: 0, color: Color.Transparent })
                } else {
                  Row({ space: this.subBox().rowGap }) {
                    CachedAvatarImage({
                      srcUrl: sc.avatar,
                      avatarSize: this.subBox().avatarSize,
                      officialVerify: sc.officialVerify ?? -1,
                      onTap: () => {
                        this.openCommentAuthorSpace(sc);
                      }
                    })
                    Column({ space: this.subBox().contentGap }) {
                      Row({ space: 6 }) {
                        Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                          Text(PrefsStore.formatUpName(sc.mid, sc.uname))
                            .fontSize(Tokens.fsCaption)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.dimColor())
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .flexShrink(1)
                            .onClick(() => {
                              this.openCommentAuthorSpace(sc);
                            })
                          if (this.isUpComment(sc)) {
                            Text('UP')
                              .fontSize(9.5)
                              .fontWeight(FontWeight.Bold)
                              .fontColor('#FFFFFF')
                              .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                              .borderRadius(4)
                              .backgroundColor(this.pal.accent)
                              .margin({ left: 5 })
                              .flexShrink(0)
                          }
                          if (sc.level > 0) {
                            Text('LV' + sc.level)
                              .fontSize(9.5)
                              .fontColor('#FFFFFF')
                              .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                              .borderRadius(4)
                              .backgroundColor(this.pal.levelBg)
                              .margin({ left: 5 })
                              .flexShrink(0)
                          }
                          if (sc.upLiked === true) {
                            Text('UP赞过')
                              .fontSize(9.5)
                              .fontColor(this.pal.accent)
                              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                              .borderRadius(4)
                              .backgroundColor(this.pal.accentSoft)
                              .margin({ left: 5 })
                              .flexShrink(0)
                          }
                          if (AiCommentGuard.shouldShowAiTag(sc, this.aiCommentFilterMode, this.aiCommentThreshold)) {
                            AiCommentTagBadge({
                              reason: sc.aiBotReason ?? '',
                              score: sc.aiBotScore ?? 0,
                              isRuleHit: sc.aiBotRuleHit === true
                            })
                          }
                          if (this.highlightSubRpid !== '' && sc.rpid === this.highlightSubRpid) {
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
                        Text(Format.relativeTime(sc.ctime) + (sc.location !== '' ? (' · ' + sc.location.replace('IP属地：', '')) : ''))
                          .fontSize(10.5)
                          .fontColor(this.dim2Color())
                          .maxLines(1)
                          .flexShrink(0)
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)

                      if (isChargedComment(sc)) {
                        ChargedCommentBadge({
                          label: resolveChargedCommentBadgeText(sc, false),
                          toastHint: resolveChargedCommentToastText(sc),
                          forceGlass: this.hdsOn,
                          badgeId: 'story_sub_charged_badge_' + sc.rpid
                        })
                      }

                      FoldableCommentText({
                        content: sc.content,
                        fontSizeVal: Tokens.fsBody,
                        fontColorVal: this.pal.fg,
                        lineHeightVal: 20,
                        enableLinks: true,
                        mentionColorVal: resolveCommentMentionColor(this.themeDark, this.pal.accent),
                        jumpLinks: sc.jumpLinks ?? [],
                        enableTimestamps: true,
                        maxTimestampSec: this.maxTimestampSec,
                        copyable: shouldEnableCommentTextSelection(this.commentCopyMode),
                        expanded: this.isCommentExpanded('ssub_' + sc.rpid),
                        sceneKey: 'story_sub',
                        toggleId: buildCommentExpandToggleId('story_sub', sc.rpid),
                        compactToggle: this.compact,
                        copyTapGuard: this.subCopyTapGuard,
                        onToggleExpanded: () => {
                          this.toggleCommentExpanded('ssub_' + sc.rpid);
                        },
                        onSelectionActiveChange: (active: boolean) => {
                          markCommentTextSelectionChange(this.subCopyTapGuard, active, Date.now());
                        },
                        onCopyText: (_copied: string) => {
                          markCommentTextCopied(this.subCopyTapGuard, Date.now());
                        },
                        onLinkClick: (link: CommentJumpLink) => {
                          this.lastCommentLinkTapAt = Date.now();
                          void BiliLinkNavigator.open({
                            stack: this.getStack(),
                            rawUrl: link.url !== '' ? link.url : link.key,
                            titleHint: link.title,
                            linkKind: link.kind,
                            picUrls: link.picUrls,
                            picRid: link.picRid,
                            isPlayerOrStoryTop: true,
                            onDecorateUpSpace: (up: UpSpaceRouteParam) => {
                              this.attachPlayingAidToUpSpace(up);
                            },
                            onBeforeNavigate: () => {
                              this.onRequestClose();
                            }
                          });
                        },
                        onTimestampClick: (sec: number, label: string) => {
                          this.triggerTimestampJump(this.oid + '_sub_' + sc.rpid, sec, label);
                        }
                      })

                      if (Format.extractTimestampSec(sc.content, this.maxTimestampSec) >= 0) {
                        CommentTimestampBar({
                          content: sc.content,
                          maxDurationSec: this.maxTimestampSec,
                          compact: true,
                          externalActiveSec: this.lastJumpedKey === (this.oid + '_sub_' + sc.rpid) ? this.lastJumpedSec : -1,
                          onJump: (sec: number, label: string) => {
                            this.triggerTimestampJump(this.oid + '_sub_' + sc.rpid, sec, label);
                          }
                        })
                      }

                      if (sc.images !== undefined && sc.images.length > 0) {
                        CommentImageStrip({
                          images: sc.images,
                          thumbSize: 70,
                          keyPrefix: 'ssimg_' + sc.rpid
                        })
                      }

                      Row({ space: 4 }) {
                        if (PrefsStore.settings().swapCommentLikeDislike) {
                          Row() {
                            SymbolGlyph(sc.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                              .fontSize(15.5)
                              .fontColor([sc.isDisliked === true ? this.pal.accent : this.dim2Color()])
                          }
                          .id('story_sub_dislike_btn_' + sc.rpid)
                          .accessibilityText(sc.isDisliked === true ? '取消点踩' : '点踩回复')
                          .constraintSize({ minWidth: 40, minHeight: this.subSpacing().actionMinHeight })
                          .padding({ top: this.subSpacing().actionPadV, bottom: this.subSpacing().actionPadV, left: 9, right: 9 })
                          .margin({ left: -8 })
                          .borderRadius(Tokens.rSm)
                          .justifyContent(FlexAlign.Center)
                          .alignItems(VerticalAlign.Center)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                          .onClick(() => { this.toggleSubReplyDislike(sc, sIdx); })
                        }

                        Row({ space: 4 }) {
                          SymbolGlyph(sc.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                            .fontSize(15.5)
                            .fontColor([sc.isLiked ? this.pal.accent : this.dim2Color()])
                          Text(sc.likeCount > 0 ? Format.count(sc.likeCount) : '赞')
                            .fontSize(12)
                            .fontWeight(sc.isLiked ? FontWeight.Medium : FontWeight.Normal)
                            .fontColor(sc.isLiked ? this.pal.accent : this.dim2Color())
                        }
                        .id('story_sub_like_btn_' + sc.rpid)
                        .accessibilityText(sc.isLiked ? '取消点赞' : '点赞回复')
                        .constraintSize({ minWidth: 50, minHeight: this.subSpacing().actionMinHeight })
                        .padding({ top: this.subSpacing().actionPadV, bottom: this.subSpacing().actionPadV, left: 8, right: 12 })
                        .margin({ left: PrefsStore.settings().swapCommentLikeDislike ? 0 : -8 })
                        .borderRadius(Tokens.rSm)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => { this.toggleSubReplyLike(sc, sIdx); })

                        if (!PrefsStore.settings().swapCommentLikeDislike) {
                          Row() {
                            SymbolGlyph(sc.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                              .fontSize(15.5)
                              .fontColor([sc.isDisliked === true ? this.pal.accent : this.dim2Color()])
                          }
                          .id('story_sub_dislike_btn_' + sc.rpid)
                          .accessibilityText(sc.isDisliked === true ? '取消点踩' : '点踩回复')
                          .constraintSize({ minWidth: 40, minHeight: this.subSpacing().actionMinHeight })
                          .padding({ top: this.subSpacing().actionPadV, bottom: this.subSpacing().actionPadV, left: 9, right: 9 })
                          .borderRadius(Tokens.rSm)
                          .justifyContent(FlexAlign.Center)
                          .alignItems(VerticalAlign.Center)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                          .onClick(() => { this.toggleSubReplyDislike(sc, sIdx); })
                        }

                        Row({ space: 4 }) {
                          SymbolGlyph($r('sys.symbol.message'))
                            .fontSize(14)
                            .fontColor([this.dim2Color()])
                          Text('回复')
                            .fontSize(12)
                            .fontColor(this.dim2Color())
                        }
                        .id('story_sub_reply_btn_' + sc.rpid)
                        .constraintSize({ minWidth: 60, minHeight: this.subSpacing().actionMinHeight })
                        .padding({ top: this.subSpacing().actionPadV, bottom: this.subSpacing().actionPadV, left: 10, right: 12 })
                        .borderRadius(Tokens.rSm)
                        .justifyContent(FlexAlign.Center)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          Haptics.tap();
                          this.subReplyTarget = sc;
                          this.openSubComposerAndFocus();
                        })

                        if (this.subRoot !== null && canViewSubDialog(sc, this.subRoot.rpid, this.subReplies)) {
                          Row({ space: 3 }) {
                            SymbolGlyph($r('sys.symbol.message'))
                              .fontSize(12)
                              .fontColor([this.pal.accent])
                            Text('查看对话')
                              .fontSize(11.5)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(this.pal.accent)
                          }
                          .id('story_sub_view_dialog_btn_' + sc.rpid)
                          .accessibilityText('查看回复对话')
                          .constraintSize({ minHeight: 32 })
                          .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                          .borderRadius(this.subBox().chipRadius)
                          .backgroundColor(this.pal.accentSoft)
                          .alignItems(VerticalAlign.Center)
                          .flexShrink(0)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                          .onClick(() => {
                            Haptics.tap();
                            this.openSubReplyDialog(sc);
                          })
                        }

                        if ((sc.mid > 0 && sc.mid !== BiliHttp.cookieMid()) ||
                          BiliVideoApi.canDeleteComment(sc, this.ownerMid)) {
                          Blank()
                        }

                        if (sc.mid > 0 && sc.mid !== BiliHttp.cookieMid()) {
                          Stack({ alignContent: Alignment.Center }) {
                            SymbolGlyph($r('sys.symbol.nosign'))
                              .fontSize(13)
                              .fontColor([this.dim2Color()])
                          }
                          .id('story_sub_comment_block_btn_' + sc.rpid)
                          .accessibilityText('拉黑该用户')
                          .constraintSize({ minWidth: 30, minHeight: this.subSpacing().secondaryActionMinHeight })
                          .padding({ top: this.subSpacing().secondaryActionPadV, bottom: this.subSpacing().secondaryActionPadV, left: 6, right: 6 })
                          .borderRadius(Tokens.rSm)
                          .flexShrink(0)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                          .onClick(() => {
                            Haptics.tap();
                            this.blockAiCommentUser(sc, true);
                          })
                        }

                        if (BiliVideoApi.canDeleteComment(sc, this.ownerMid)) {
                          Row({ space: 2 }) {
                            SymbolGlyph($r('sys.symbol.trash'))
                              .fontSize(12.5)
                              .fontColor([this.dim2Color()])
                            Text('删除')
                              .fontSize(11.5)
                              .fontColor(this.dim2Color())
                          }
                          .constraintSize({ minHeight: this.subSpacing().secondaryActionMinHeight })
                          .padding({ top: this.subSpacing().secondaryActionPadV, bottom: this.subSpacing().secondaryActionPadV, left: 8, right: 6 })
                          .borderRadius(Tokens.rSm)
                          .alignItems(VerticalAlign.Center)
                          .flexShrink(0)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                          .onClick(() => {
                            this.confirmDeleteSubReply(sc);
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
                    left: this.subBox().padH,
                    right: this.subBox().padH,
                    top: this.subBox().padTop,
                    bottom: this.subBox().padBottom
                  })
                  .backgroundColor(this.highlightSubRpid !== '' && sc.rpid === this.highlightSubRpid ? this.pal.accentSoft : Color.Transparent)
                  .border(this.subBox().showBottomDivider
                    ? { width: { bottom: 0.5 }, color: this.dividerColor() }
                    : { width: 0, color: Color.Transparent })
                  .alignItems(VerticalAlign.Top)
                  .onTouch((ev: TouchEvent) => {
                    if (ev.type === TouchType.Down) {
                      markCommentCardTouchDown(this.subCopyTapGuard);
                    } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
                      markCommentCardTouchFinish(this.subCopyTapGuard, Date.now());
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
                        markCommentLongPressStart(this.subCopyTapGuard, Date.now());
                        if (Format.copyText(sc.content)) {
                          Haptics.success();
                          Toast.ok(resolveCommentCopyToastText('sub'));
                        }
                      })
                      .onActionCancel(() => {
                        markCommentLongPressEnd(this.subCopyTapGuard, Date.now());
                      })
                  )
                }
              }
            }, (sc: CommentItem) => sc.rpid + '_' + (sc.isLiked ? '1' : '0') + '_' + (sc.isDisliked === true ? '1' : '0') + '_' + sc.likeCount + '_' + (this.isCommentExpanded('ssub_' + sc.rpid) ? 'e' : 'c') + '_' + (this.isUpComment(sc) ? 'u' : '') + (sc.upLiked === true ? 'l' : '') + buildChargedCommentStateSig(sc) + '_' + (this.highlightSubRpid === sc.rpid ? 'hl' : '') + '_' + (this.subRoot !== null && canViewSubDialog(sc, this.subRoot.rpid, this.subReplies) ? 'd' : '') + '_' + this.aiCommentFilterMode + '_' + (this.isAiFolded(sc, 'ssub_' + sc.rpid) ? ('af' + (sc.aiBotRuleHit === true ? 'r' : '') + (sc.aiBotScore ?? 0) + (sc.aiBotReason ?? '')) : (AiCommentGuard.shouldShowAiTag(sc, this.aiCommentFilterMode, this.aiCommentThreshold) ? ('at' + (sc.aiBotRuleHit === true ? 'r' : '') + (sc.aiBotScore ?? 0)) : 'an')))

            ListItem() {
              Column() {
                Row() {
                  if (this.subLoadingMore) {
                    LoadingProgress().width(18).height(18).color(this.pal.accent)
                  } else if (!this.subHasMore) {
                    Text('已显示全部回复').fontSize(11).fontColor(this.dim2Color())
                  } else {
                    Text('上滑加载更多回复').fontSize(11).fontColor(this.dim2Color())
                  }
                }
                .width('100%')
                .height(36)
                .justifyContent(FlexAlign.Center)
              }
              .width('100%')
              .padding({ bottom: this.subListBottomPad() })
            }
          }
          .layoutWeight(1)
          .width('100%')
          .padding({
            top: resolveSubReplyListTopPadVp(this.subRoot !== null, false, this.subReplyShowRoot, this.compact),
            bottom: 0
          })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .nestedScroll({
            scrollForward: NestedScrollMode.SELF_FIRST,
            scrollBackward: NestedScrollMode.SELF_FIRST
          })
          .onWillScroll((_scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
            if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
              return { offsetRemain: 0 };
            }
            return undefined;
          })
          .onReachEnd(() => {
            void this.loadMoreSubReplies();
          })
            }
          }
          .width('100%')
          .height('100%')
          .visibility(this.subDialogOpen ? Visibility.None : Visibility.Visible)

          if (this.subDialogOpen) {
            StorySubDialogView({
              hasSubRoot: this.subRoot !== null,
              subRootMid: this.subRoot !== null ? this.subRoot.mid : 0,
              subRootUname: this.subRoot !== null ? this.subRoot.uname : '',
              oid: this.oid,
              ownerMid: this.ownerMid,
              maxTimestampSec: this.maxTimestampSec,
              compact: this.compact,
              hdsOn: this.hdsOn,
              themeDark: this.themeDark,
              subDialogAnchorRpid: this.subDialogAnchorRpid,
              subDialogReplies: this.subDialogReplies,
              subDialogLoading: this.subDialogLoading,
              subDialogLoadingMore: this.subDialogLoadingMore,
              subDialogHasMore: this.subDialogHasMore,
              expandedCommentIds: this.expandedCommentIds,
              unfoldedAiCommentIds: this.unfoldedAiCommentIds,
              lastJumpedKey: this.lastJumpedKey,
              lastJumpedSec: this.lastJumpedSec,
              scroller: this.subDialogScroller,
              onOpenAuthorSpace: (dc: CommentItem) => {
                this.openCommentAuthorSpace(dc);
              },
              onOpenLink: (link: CommentJumpLink) => {
                this.lastCommentLinkTapAt = Date.now();
                void BiliLinkNavigator.open({
                  stack: this.getStack(),
                  rawUrl: link.url !== '' ? link.url : link.key,
                  titleHint: link.title,
                  linkKind: link.kind,
                  picUrls: link.picUrls,
                  picRid: link.picRid,
                  isPlayerOrStoryTop: true,
                  onDecorateUpSpace: (up: UpSpaceRouteParam) => {
                    this.attachPlayingAidToUpSpace(up);
                  },
                  onBeforeNavigate: () => {
                    this.onRequestClose();
                  }
                });
              },
              onTriggerTimestampJump: (key: string, sec: number, label: string) => {
                this.triggerTimestampJump(key, sec, label);
              },
              onToggleExpanded: (key: string) => {
                this.toggleCommentExpanded(key);
              },
              onUnfoldAi: (key: string) => {
                this.unfoldAiComment(key);
              },
              onBlockAiUser: (dc: CommentItem, forceAsk: boolean) => {
                this.blockAiCommentUser(dc, forceAsk);
              },
              onToggleLike: (dc: CommentItem, dIdx: number) => {
                this.toggleSubDialogLike(dc, dIdx);
              },
              onToggleDislike: (dc: CommentItem, dIdx: number) => {
                this.toggleSubDialogDislike(dc, dIdx);
              },
              onSelectReplyTarget: (dc: CommentItem) => {
                this.subReplyTarget = dc;
                this.openSubComposerAndFocus();
              },
              onConfirmDelete: (dc: CommentItem) => {
                this.confirmDeleteSubReply(dc);
              },
              onLoadMore: () => {
                void this.loadMoreSubReplyDialog();
              }
            })
          }

          if (shouldShowSubReplyFab(this.subReplyInputMode, this.subComposerOpen, this.subRoot !== null)) {
            SubReplyFloatingFab({
              btnId: 'story_sub_reply_fab_btn',
              compact: this.compact,
              hasDraft: hasSubReplyPendingDraft(this.subReplyDraft, this.subReplyPics.length),
              usePlayerGlassTier: true,
              onOpen: () => {
                this.openSubComposerAndFocus();
              }
            })
              .position(subReplyFabPosition(this.isSubFabAnchoredLeft(), 16, Math.max(16, this.bottomInset + 6)))
          }

          if (shouldShowSubReplyPopupComposer(this.subReplyInputMode, this.subComposerOpen)) {
            Stack({ alignContent: Alignment.Bottom }) {
              SubReplyComposerBackdrop({
                scrimId: 'story_sub_reply_scrim',
                onDismiss: () => {
                  this.collapseSubComposer();
                }
              })
              this.storySubReplyComposerBody(true)
            }
            .width('100%')
            .height('100%')
          }
        }
        .layoutWeight(1)
        .width('100%')

        if (shouldShowSubReplyInlineBar(this.subReplyInputMode)) {
          this.storySubReplyComposerBody(false)
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.hdsOn ? Color.Transparent : this.pal.bg)
    .border({
      width: { left: this.subLayerStyle().showDividerRim ? 0.5 : 0 },
      color: this.dividerColor()
    })
    .translate({ x: this.subLayerStyle().subTranslateX })
    .opacity(this.subLayerStyle().subOpacity)
    .hitTestBehavior(this.subPanelOpen ? HitTestMode.Default : HitTestMode.None)
    .enabled(this.subPanelOpen)
  }

  @Builder
  private storySubReplyComposerBody(popup: boolean) {
    Column({ space: 6 }) {
      if (popup) {
        SubReplyPopupBarHeader({
          hasReplyTarget: this.subReplyTarget !== null,
          replyTargetName: this.subReplyTarget !== null
            ? PrefsStore.formatUpName(this.subReplyTarget.mid, this.subReplyTarget.uname)
            : '',
          rootName: this.subRoot !== null ? PrefsStore.formatUpName(this.subRoot.mid, this.subRoot.uname) : '',
          closeBtnId: 'story_sub_composer_close_btn',
          forceGlassCtrl: this.hdsOn,
          onClearReplyTarget: () => {
            this.animateReading(() => {
              this.subReplyTarget = null;
            });
          },
          onCollapse: () => {
            this.collapseSubComposer();
          }
        })
      } else if (this.subReplyTarget !== null) {
        Row({ space: 8 }) {
          Text('正在回复 @' + PrefsStore.formatUpName(this.subReplyTarget.mid, this.subReplyTarget.uname))
            .fontSize(11.5)
            .fontColor(this.pal.accent)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text('取消')
            .fontSize(11.5)
            .fontColor(this.dim2Color())
            .padding({ left: 4, right: 4, top: 2, bottom: 2 })
            .flexShrink(0)
            .onClick(() => {
              this.animateReading(() => {
                this.subReplyTarget = null;
              });
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .transition(Motion.panelTransition(this.motionMode, this.animationSpeed))
      }
      CommentPicStrip({
        pics: this.subReplyPics,
        uploading: this.subReplyUploading,
        onRemove: (idx: number) => {
          const next: UploadedDynPic[] = this.subReplyPics.slice();
          next.splice(idx, 1);
          this.subReplyPics = next;
        },
        onAddMore: () => { void this.pickSubPics(); }
      })
      if (this.isSubMentionPickerVisible()) {
        Column() {
          CommentMentionPickerBar({
            query: this.subMentionQuery !== null ? this.subMentionQuery.query : '',
            localCandidates: this.localSubMentionCandidates(),
            idPrefix: 'story_sub_mention',
            forceGlass: this.hdsOn,
            onPick: (u: CommentMentionUser) => {
              this.handlePickSubMention(u);
            },
            onDismiss: () => {
              this.subMentionDismissedStart = this.subMentionQuery !== null ? this.subMentionQuery.replaceStart : -1;
            }
          })
        }
        .width('100%')
        .transition(Motion.panelTransition(this.motionMode, this.animationSpeed))
      } else if (this.subEmoteOpen) {
        Column() {
          EmotePickerBar({
            onPick: (token: string) => {
              this.subInputCtrl.insertEmote(token);
            }
          })
        }
        .width('100%')
        .transition(Motion.panelTransition(this.motionMode, this.animationSpeed))
      }
      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.picture_on_square'))
            .fontSize(17)
            .fontColor([(this.subReplyPics.length > 0 || this.subReplyUploading) ? this.pal.accent : this.dimColor()])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.subReplyPics.length > 0 ? this.pal.accentSoft : this.ctrlBg())
        .border(this.subReplyPics.length > 0 ? { width: 0, color: Color.Transparent } : this.glassBorder())
        .onClick(() => {
          Haptics.tap();
          void this.pickSubPics();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.at'))
            .fontSize(16.5)
            .fontColor([this.isSubMentionPickerVisible() ? resolveCommentMentionColor(this.themeDark, this.pal.accent) : this.dimColor()])
        }
        .id('story_sub_mention_btn')
        .accessibilityText('提及用户')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.isSubMentionPickerVisible()
          ? resolveCommentMentionSoftColor(this.themeDark, this.pal.accentSoft)
          : this.ctrlBg())
        .border(this.isSubMentionPickerVisible() ? { width: 0, color: Color.Transparent } : this.glassBorder())
        .onClick(() => {
          this.handleSubMentionButtonTap();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.face'))
            .fontSize(17)
            .fontColor([this.subEmoteOpen ? this.pal.accent : this.dimColor()])
        }
        .id('story_sub_emote_btn')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.subEmoteOpen ? this.pal.accentSoft : this.ctrlBg())
        .border(this.subEmoteOpen ? { width: 0, color: Color.Transparent } : this.glassBorder())
        .onClick(() => {
          Haptics.tick();
          if (this.subMentionQuery !== null) {
            this.subMentionDismissedStart = this.subMentionQuery.replaceStart;
          }
          if (!this.subEmoteOpen) {
            this.subInputCtrl.stopEditing();
          }
          this.animateReading(() => {
            this.subEmoteOpen = !this.subEmoteOpen;
          });
        })

        EmoteRichInput({
          text: this.subReplyDraft,
          placeholder: this.subReplyTarget !== null ? ('回复 @' + this.subReplyTarget.uname + '...') : '回复这条评论...',
          inputId: 'story_sub_input',
          minHeightVal: 38,
          maxHeightVal: 108,
          fontSizeVal: Tokens.fsBody,
          fontColorVal: this.pal.fg,
          placeholderColorVal: this.dim2Color(),
          bgColorVal: this.ctrlBg(),
          borderOpts: this.glassBorder(),
          borderRadiusVal: 19,
          padLeft: 14,
          padRight: 14,
          padTop: 9,
          padBottom: 9,
          enterKey: this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE,
          autoFocus: popup,
          enableMentionHighlight: true,
          mentionNames: this.subMentionNames,
          inputController: this.subInputCtrl,
          onDraftChange: (v: string) => {
            this.subMentionNames = syncDraftMentionNames(v, this.subSelectedMentions, this.localSubMentionCandidates());
            this.subReplyDraft = v;
          },
          onInputFocus: () => {
            Motion.beginTransitionPriority('story_comment_ime', 420);
          },
          onInputBlur: () => {
            Motion.beginTransitionPriority('story_comment_ime', 320);
          },
          onMentionQueryChange: (q: ActiveMentionSpanQuery | null) => {
            this.subMentionQuery = q;
            if (q === null) {
              this.subMentionDismissedStart = -1;
            } else if (q.replaceStart !== this.subMentionDismissedStart && this.subEmoteOpen) {
              this.animateReading(() => {
                this.subEmoteOpen = false;
              });
            }
          },
          onSubmitInput: (enterKey: EnterKeyType) => {
            if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
              this.submitSubReply();
            }
          }
        })
          .layoutWeight(1)
        CommentSendGlassButton({
          hasContent: this.subReplyDraft.trim() !== '' || this.subReplyPics.length > 0,
          padH: 14,
          padV: 9,
          usePlayerGlassTier: true,
          onSend: () => {
            this.submitSubReply();
          }
        })
          .id('story_sub_send_btn')
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .padding({
      left: this.compact ? 12 : 14,
      right: this.compact ? 12 : 14,
      top: popup ? 12 : 6,
      bottom: popup ? Math.max(this.compact ? 12 : 18, this.bottomInset + 8) : (this.compact ? 10 : 18)
    })
    .borderRadius(popup ? {
      topLeft: this.subBox().popupComposerTopRadius,
      topRight: this.subBox().popupComposerTopRadius,
      bottomLeft: 0,
      bottomRight: 0
    } : 0)
    .backgroundColor(popup ? subReplyPopupCardBg(this.hdsOn, this.materialQuality, this.pal) : Color.Transparent)
    .backgroundEffect(popup ? subReplyPopupCardEffect(this.hdsOn, this.themeDark, this.materialQuality, this.glassStrength) : undefined)
    .border(popup ? subReplyPopupCardBorder(this.hdsOn, this.themeDark, this.materialQuality, this.pal) : { width: { top: 0.5 }, color: this.dividerColor() })
    .shadow(popup ? subReplyPopupCardShadow(this.themeDark) : undefined)
    .clip(popup)
    .onClick(() => {
    })
  }

  @Builder
  private mainCommentView() {
    Column({ space: 0 }) {
      // 主评论列表（支持左右滑动或点按顶栏胶囊在按热度/按时间间切换，保留各自页码游标与列表锚点）
      Row({ space: 8 }) {
        Text(storyFormatCommentHeaderTitle(this.commentServerTotal, this.activeLoadedCount))
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)

        Stack({ alignContent: Alignment.Start }) {
          if (this.sortPillMeasured()) {
            Row()
              .width(this.currentSortPillRect().w)
              .height(this.currentSortPillRect().h)
              .borderRadius(this.subBox().chipRadius)
              .backgroundColor(this.pal.accentSoft)
              .translate({ x: this.currentSortPillRect().x })
              .animation(this.sortDragProgress >= 0
                ? null
                : (Motion.isFlagship(this.motionMode)
                  ? Motion.flagshipSnappy(0, this.animationSpeed)
                  : { duration: Motion.scaleDuration(220, this.animationSpeed), curve: Curve.FastOutSlowIn }))
              .hitTestBehavior(HitTestMode.None)
          }

          Row({ space: 4 }) {
            Text('按热度')
              .id('story_cmt_sort_hot_btn')
              .accessibilityText('按热度排序，支持左右滑动评论区切换')
              .fontSize(11.5)
              .fontWeight(this.visualSortMode() === STORY_COMMENT_SORT_HOT ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.visualSortMode() === STORY_COMMENT_SORT_HOT ? this.pal.accent : this.dim2Color())
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(this.subBox().chipRadius)
              .backgroundColor(!this.sortPillMeasured() && this.visualSortMode() === STORY_COMMENT_SORT_HOT
                ? this.pal.accentSoft : Color.Transparent)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
                const w: number = Number(n.width ?? 0);
                const h: number = Number(n.height ?? 0);
                if (w > 1 && h > 1 && (Math.abs(this.hotPillX) > 0.5 || Math.abs(w - this.hotPillW) > 0.5 || Math.abs(h - this.hotPillH) > 0.5)) {
                  this.hotPillX = 0;
                  this.hotPillW = w;
                  this.hotPillH = h;
                  const nextTimeX: number = w + 4;
                  if (Math.abs(nextTimeX - this.timePillX) > 0.5) {
                    this.timePillX = nextTimeX;
                  }
                }
              })
              .onClick(() => { this.switchCommentSort(STORY_COMMENT_SORT_HOT); })

            Text('按时间')
              .id('story_cmt_sort_time_btn')
              .accessibilityText('按时间排序，支持左右滑动评论区切换')
              .fontSize(11.5)
              .fontWeight(this.visualSortMode() === STORY_COMMENT_SORT_TIME ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.visualSortMode() === STORY_COMMENT_SORT_TIME ? this.pal.accent : this.dim2Color())
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(this.subBox().chipRadius)
              .backgroundColor(!this.sortPillMeasured() && this.visualSortMode() === STORY_COMMENT_SORT_TIME
                ? this.pal.accentSoft : Color.Transparent)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
                const w: number = Number(n.width ?? 0);
                const h: number = Number(n.height ?? 0);
                const x: number = this.hotPillW > 1 ? (this.hotPillW + 4) : 0;
                if (w > 1 && h > 1 && (Math.abs(x - this.timePillX) > 0.5 || Math.abs(w - this.timePillW) > 0.5 || Math.abs(h - this.timePillH) > 0.5)) {
                  this.timePillX = x;
                  this.timePillW = w;
                  this.timePillH = h;
                }
              })
              .onClick(() => { this.switchCommentSort(STORY_COMMENT_SORT_TIME); })
          }
          .alignItems(VerticalAlign.Center)
        }

        Blank()
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(this.expanded
            ? $r('sys.symbol.arrow_down_right_and_arrow_up_left')
            : $r('sys.symbol.arrow_up_left_and_arrow_down_right'))
            .fontSize(14.5)
            .fontColor([this.expanded ? this.pal.accent : this.dimColor()])
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(this.expanded ? this.pal.accentSoft : this.ctrlBg())
        .border(this.expanded ? { width: 0, color: Color.Transparent } : this.glassBorder())
        .accessibilityText(this.expanded ? '还原评论区' : '铺满评论区')
        .id('story_cmt_expand_btn')
        .onClick(() => {
          this.onToggleExpand();
        })
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([this.dimColor()])
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(this.ctrlBg())
        .border(this.glassBorder())
        .id('story_cmt_close_btn')
        .onClick(() => {
          this.onRequestClose();
        })
      }
      .width('100%')
      .padding({
        left: this.compact ? 14 : 16,
        right: this.compact ? 14 : 16,
        top: this.sheetHeaderTopPad(),
        bottom: this.compact ? 8 : 10
      })
      .border({ width: { bottom: 0.5 }, color: this.dividerColor() })

      if (this.commentOid !== '') {
        DafeiyuCommentBanner({
          oid: this.commentOid,
          commentType: 1,
          inSheet: true,
          compact: true,
          padH: this.compact ? 14 : 16,
          padTop: this.compact ? 4 : 6,
          padBottom: 2,
          onBatchBlock: (mids: number[]) => { this.batchBlockAiMids(mids); },
          onOpenFullSettings: () => {
            this.onRequestClose();
            this.getStack().pushPathByName('settings_dafeiyu', null);
          }
        })
      }

      Swiper(this.sortSwiperCtrl) {
        StoryCommentSortPane({
          feed: this.hotFeed,
          feedRev: this.hotFeed.rev,
          isActivePane: this.commentSortMode === STORY_COMMENT_SORT_HOT,
          scroller: this.hotListScroller,
          scrollState: this.hotScrollState,
          getStack: this.getStack,
          oid: this.oid,
          ownerMid: this.ownerMid,
          maxTimestampSec: this.maxTimestampSec,
          compact: this.compact,
          hdsOn: this.hdsOn,
          themeDark: this.themeDark,
          commentServerTotal: this.commentServerTotal,
          commentClosed: this.commentClosed,
          expandedCommentIds: this.expandedCommentIds,
          unfoldedAiCommentIds: this.unfoldedAiCommentIds,
          lastJumpedKey: this.lastJumpedKey,
          lastJumpedSec: this.lastJumpedSec,
          isSwipeClickBlocked: (): boolean => this.isSortSwipeClickBlocked(),
          isLinkTapRecent: (): boolean => (Date.now() - this.lastCommentLinkTapAt) < 280,
          onMarkLinkTap: () => { this.lastCommentLinkTapAt = Date.now(); },
          onReload: () => { void this.loadCommentsForSort(STORY_COMMENT_SORT_HOT, true); },
          onLoadMore: () => { void this.loadCommentsForSort(STORY_COMMENT_SORT_HOT, false); },
          onOpenFilterSettings: () => {
            this.onRequestClose();
            this.getStack().pushPathByName('settings_dyn_comment', null);
          },
          onUnfoldAiComment: (key: string) => { this.unfoldAiComment(key); },
          onBlockAiCommentUser: (c: CommentItem, forceAsk: boolean) => { this.blockAiCommentUser(c, forceAsk); },
          onToggleCommentExpanded: (key: string) => { this.toggleCommentExpanded(key); },
          onToggleCommentLike: (c: CommentItem) => { this.toggleCommentLike(c); },
          onToggleCommentDislike: (c: CommentItem) => { this.toggleCommentDislike(c); },
          onOpenSubReplies: (c: CommentItem, targetSub?: CommentItem) => { this.openSubReplies(c, false, targetSub); },
          onConfirmDeleteMainComment: (c: CommentItem) => { this.confirmDeleteMainComment(c); },
          onRequestClose: () => { this.onRequestClose(); },
          onTriggerTimestampJump: (key: string, sec: number, label: string) => { this.triggerTimestampJump(key, sec, label); },
          onTextSelectionActiveChange: (active: boolean) => { this.commentTextSelecting = active; }
        })

        StoryCommentSortPane({
          feed: this.timeFeed,
          feedRev: this.timeFeed.rev,
          isActivePane: this.commentSortMode === STORY_COMMENT_SORT_TIME,
          scroller: this.timeListScroller,
          scrollState: this.timeScrollState,
          getStack: this.getStack,
          oid: this.oid,
          ownerMid: this.ownerMid,
          maxTimestampSec: this.maxTimestampSec,
          compact: this.compact,
          hdsOn: this.hdsOn,
          themeDark: this.themeDark,
          commentServerTotal: this.commentServerTotal,
          commentClosed: this.commentClosed,
          expandedCommentIds: this.expandedCommentIds,
          unfoldedAiCommentIds: this.unfoldedAiCommentIds,
          lastJumpedKey: this.lastJumpedKey,
          lastJumpedSec: this.lastJumpedSec,
          isSwipeClickBlocked: (): boolean => this.isSortSwipeClickBlocked(),
          isLinkTapRecent: (): boolean => (Date.now() - this.lastCommentLinkTapAt) < 280,
          onMarkLinkTap: () => { this.lastCommentLinkTapAt = Date.now(); },
          onReload: () => { void this.loadCommentsForSort(STORY_COMMENT_SORT_TIME, true); },
          onLoadMore: () => { void this.loadCommentsForSort(STORY_COMMENT_SORT_TIME, false); },
          onOpenFilterSettings: () => {
            this.onRequestClose();
            this.getStack().pushPathByName('settings_dyn_comment', null);
          },
          onUnfoldAiComment: (key: string) => { this.unfoldAiComment(key); },
          onBlockAiCommentUser: (c: CommentItem, forceAsk: boolean) => { this.blockAiCommentUser(c, forceAsk); },
          onToggleCommentExpanded: (key: string) => { this.toggleCommentExpanded(key); },
          onToggleCommentLike: (c: CommentItem) => { this.toggleCommentLike(c); },
          onToggleCommentDislike: (c: CommentItem) => { this.toggleCommentDislike(c); },
          onOpenSubReplies: (c: CommentItem, targetSub?: CommentItem) => { this.openSubReplies(c, false, targetSub); },
          onConfirmDeleteMainComment: (c: CommentItem) => { this.confirmDeleteMainComment(c); },
          onRequestClose: () => { this.onRequestClose(); },
          onTriggerTimestampJump: (key: string, sec: number, label: string) => { this.triggerTimestampJump(key, sec, label); },
          onTextSelectionActiveChange: (active: boolean) => { this.commentTextSelecting = active; }
        })
      }
      .id('story_cmt_sort_swiper')
      .index(this.sortSwiperInitIdx)
      .loop(false)
      .indicator(false)
      .cachedCount(1)
      .effectMode(EdgeEffect.Spring)
      .duration(Motion.swiperDuration(240, this.animationSpeed))
      .curve(Curve.FastOutSlowIn)
      .disableSwipe(this.subPanelOpen || this.subRoot !== null)
      .onSizeChange((_oldVal: SizeOptions, newVal: SizeOptions) => {
        const w: number = Number(newVal.width ?? 0);
        if (Number.isFinite(w) && w > 100 && Math.abs(w - this.swiperWidthVp) > 0.5) {
          this.swiperWidthVp = w;
        }
      })
      .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
        if (current.isBuiltIn() && current.getType() === GestureControl.GestureType.PAN_GESTURE) {
          const startX: number | null = (event.fingerList !== undefined && event.fingerList.length > 0 && event.fingerList[0] !== undefined)
            ? event.fingerList[0].globalX
            : null;
          const panEvt: PanGestureEvent = event as PanGestureEvent;
          if (shouldRejectStoryCommentSortSwipe(
            startX,
            this.winWidthVp,
            panEvt.offsetX,
            panEvt.offsetY,
            panEvt.velocityX,
            panEvt.velocityY,
            this.subPanelOpen || this.subRoot !== null || this.subSlideProgress > 0.01 || this.commentTextSelecting
          )) {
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
        const containerW: number = this.swiperWidthVp > 100
          ? this.swiperWidthVp
          : (this.sheetWidthVp > 100 ? this.sheetWidthVp : (this.winWidthVp > 100 ? this.winWidthVp : 390));
        const clampedProg: number = computeStoryCommentSortDragProgress(index, extraInfo.currentOffset, containerW);
        if (Math.abs(clampedProg - this.lastDragProg) > STORY_CMT_SWIPE_DRAG_EPSILON) {
          this.lastDragProg = clampedProg;
          this.sortDragProgress = clampedProg;
        }
        const prefetchSort: number = resolveStoryCommentDragPrefetchSort(index, extraInfo.currentOffset);
        if (prefetchSort > 0) {
          this.ensureSortPaneLoaded(prefetchSort);
        }
      })
      .onAnimationStart((_fromIdx: number, targetIdx: number) => {
        this.clearDragGuardTimer();
        this.swiperDragging = false;
        if (this.gestureSwipeActive) {
          this.lastSwipeEndAt = Date.now();
        }
        if (!shouldAcceptStoryCommentSortTarget(this.programmaticTargetIdx, targetIdx)) {
          this.resetSortDragProgress();
          return;
        }
        this.commitSortIndex(targetIdx, this.gestureSwipeActive);
        this.resetSortDragProgress();
      })
      .onAnimationEnd((idx: number) => {
        this.clearDragGuardTimer();
        this.swiperDragging = false;
        if (this.gestureSwipeActive) {
          this.lastSwipeEndAt = Date.now();
          this.gestureSwipeActive = false;
        }
        this.resetSortDragProgress();
        if (this.programmaticTargetIdx >= 0) {
          if (idx !== this.programmaticTargetIdx) {
            return;
          }
          this.programmaticTargetIdx = -1;
          this.clearProgrammaticTimer();
        }
        this.commitSortIndex(idx, false);
      })
      .onChange((idx: number) => {
        if (!shouldAcceptStoryCommentSortTarget(this.programmaticTargetIdx, idx)) {
          return;
        }
        if (idx === this.programmaticTargetIdx) {
          this.programmaticTargetIdx = -1;
          this.clearProgrammaticTimer();
        }
        this.commitSortIndex(idx, this.gestureSwipeActive);
      })
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          this.scheduleDragResetGuard();
        }
      })
      .layoutWeight(1)
      .width('100%')

      Column({ space: 6 }) {
        CommentPicStrip({
          pics: this.commentPics,
          uploading: this.commentUploading,
          onRemove: (idx: number) => {
            const next: UploadedDynPic[] = this.commentPics.slice();
            next.splice(idx, 1);
            this.commentPics = next;
          },
          onAddMore: () => {
            void this.pickCommentPics();
          }
        })
        if (this.isMainMentionPickerVisible()) {
          Column() {
            CommentMentionPickerBar({
              query: this.commentMentionQuery !== null ? this.commentMentionQuery.query : '',
              localCandidates: this.localMainMentionCandidates(),
              idPrefix: 'story_cmt_mention',
              forceGlass: this.hdsOn,
              onPick: (u: CommentMentionUser) => {
                this.handlePickMainMention(u);
              },
              onDismiss: () => {
                this.commentMentionDismissedStart = this.commentMentionQuery !== null ? this.commentMentionQuery.replaceStart : -1;
              }
            })
          }
          .width('100%')
          .transition(Motion.panelTransition(this.motionMode, this.animationSpeed))
        } else if (this.commentEmoteOpen) {
          Column() {
            EmotePickerBar({
              onPick: (token: string) => {
                this.commentInputCtrl.insertEmote(token);
              }
            })
          }
          .width('100%')
          .transition(Motion.panelTransition(this.motionMode, this.animationSpeed))
        }
        Row({ space: 6 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.picture_on_square'))
              .fontSize(17)
              .fontColor([(this.commentPics.length > 0 || this.commentUploading) ? this.pal.accent : this.dimColor()])
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(this.commentPics.length > 0 ? this.pal.accentSoft : this.ctrlBg())
          .border(this.commentPics.length > 0 ? { width: 0, color: Color.Transparent } : this.glassBorder())
          .onClick(() => {
            Haptics.tap();
            void this.pickCommentPics();
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.at'))
              .fontSize(16.5)
              .fontColor([this.isMainMentionPickerVisible() ? resolveCommentMentionColor(this.themeDark, this.pal.accent) : this.dimColor()])
          }
          .id('story_cmt_mention_btn')
          .accessibilityText('提及用户')
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(this.isMainMentionPickerVisible()
            ? resolveCommentMentionSoftColor(this.themeDark, this.pal.accentSoft)
            : this.ctrlBg())
          .border(this.isMainMentionPickerVisible() ? { width: 0, color: Color.Transparent } : this.glassBorder())
          .onClick(() => {
            this.handleMainMentionButtonTap();
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.face'))
              .fontSize(17)
              .fontColor([this.commentEmoteOpen ? this.pal.accent : this.dimColor()])
          }
          .id('story_cmt_emote_btn')
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(this.commentEmoteOpen ? this.pal.accentSoft : this.ctrlBg())
          .border(this.commentEmoteOpen ? { width: 0, color: Color.Transparent } : this.glassBorder())
          .onClick(() => {
            Haptics.tick();
            if (this.commentMentionQuery !== null) {
              this.commentMentionDismissedStart = this.commentMentionQuery.replaceStart;
            }
            if (!this.commentEmoteOpen) {
              this.commentInputCtrl.stopEditing();
            }
            this.animateReading(() => {
              this.commentEmoteOpen = !this.commentEmoteOpen;
            });
          })

          EmoteRichInput({
            text: this.commentDraft,
            placeholder: '发一条友善的评论...',
            inputId: 'story_cmt_input',
            minHeightVal: 38,
            maxHeightVal: 108,
            fontSizeVal: Tokens.fsBody,
            fontColorVal: this.pal.fg,
            placeholderColorVal: this.dim2Color(),
            bgColorVal: this.ctrlBg(),
            borderOpts: this.glassBorder(),
            borderRadiusVal: 19,
            padLeft: 14,
            padRight: 14,
            padTop: 9,
            padBottom: 9,
            enterKey: this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE,
            enableMentionHighlight: true,
            mentionNames: this.commentMentionNames,
            inputController: this.commentInputCtrl,
            onDraftChange: (v: string) => {
              this.commentMentionNames = syncDraftMentionNames(v, this.commentSelectedMentions, this.localMainMentionCandidates());
              this.commentDraft = v;
            },
            onInputFocus: () => {
              Motion.beginTransitionPriority('story_comment_ime', 420);
            },
            onInputBlur: () => {
              Motion.beginTransitionPriority('story_comment_ime', 320);
            },
            onMentionQueryChange: (q: ActiveMentionSpanQuery | null) => {
              this.commentMentionQuery = q;
              if (q === null) {
                this.commentMentionDismissedStart = -1;
              } else if (q.replaceStart !== this.commentMentionDismissedStart && this.commentEmoteOpen) {
                this.animateReading(() => {
                  this.commentEmoteOpen = false;
                });
              }
            },
            onSubmitInput: (enterKey: EnterKeyType) => {
              if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
                this.submitComment();
              }
            }
          })
            .layoutWeight(1)
          CommentSendGlassButton({
            hasContent: this.commentDraft.trim() !== '' || this.commentPics.length > 0,
            padH: 14,
            padV: 9,
            usePlayerGlassTier: true,
            onSend: () => {
              this.submitComment();
            }
          })
            .id('story_cmt_send_btn')
        }
        .width('100%')
        .alignItems(VerticalAlign.Bottom)
      }
      .width('100%')
      .padding({
        left: this.compact ? 12 : 14,
        right: this.compact ? 12 : 14,
        top: 6,
        bottom: this.compact ? 10 : 18
      })
      .border({ width: { top: 0.5 }, color: this.dividerColor() })
    }
    .width('100%')
    .height('100%')
    .translate({ x: this.subLayerStyle().mainTranslateX })
    .scale({
      x: this.subLayerStyle().mainScale,
      y: this.subLayerStyle().mainScale,
      centerX: '50%',
      centerY: '50%'
    })
    .opacity(this.subLayerStyle().mainOpacity)
    .hitTestBehavior(this.subPanelOpen ? HitTestMode.None : HitTestMode.Default)
    .enabled(!this.subPanelOpen)
  }

  build() {
    // 主评论层与楼中楼层通过 Stack 分层叠加，楼中楼进退由 subSlideProgress 驱动 120Hz 视差横推与渐隐，
    // 主评论层保持挂载不卸载，返回主评论区时平滑显形并原位恢复滚动位置，同时在玻璃态下零双层透字。
    Stack({ alignContent: Alignment.TopStart }) {
      Stack({ alignContent: Alignment.TopStart }) {
        this.mainCommentView()
        if (this.subRoot !== null) {
          this.subReplyView()
        }
      }
      .width('100%')
      .height('100%')
      .translate({
        y: this.sheetBodyEntered ? 0 : storySheetBodyStartOffsetVp(Motion.isFlagship(this.motionMode))
      })
      .opacity(this.sheetBodyEntered ? 1 : storySheetBodyStartOpacity(Motion.isFlagship(this.motionMode)))
    }
    .width('100%')
    .height('100%')
    .clip(true)
    .backgroundColor(this.sheetBg())
    .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
      const w: number = Number(n.width ?? 0);
      if (Number.isFinite(w) && w > 120 && Math.abs(w - this.sheetWidthVp) >= 1) {
        this.sheetWidthVp = w;
      }
    })
  }
}

/**
 * Story 主评论单排序页签视图（分别实例化为「按热度」与「按时间」两个 Swiper 子页）：
 * - 独立持有 `List` 与 `Scroller`，保留各自滚动锚点与分页游标；
 * - 融合四档评论信息框间距（`COMMENT_CARD_SPACING`）与时间点空降高亮同步（`externalActiveSec`）；
 * - 统一渲染加载态、空态、错误重试、筛选隐藏、AI 折叠、多图与时间轴空降、楼中楼预览卡。
 */
@Component
struct StoryCommentSortPane {
  @ObjectLink feed: StoryCommentSortFeedModel;
  @Prop @Watch('onSyncRowsDep') feedRev: number = 0;
  @Prop isActivePane: boolean = true;
  scroller: Scroller = new Scroller();
  scrollState: StoryCommentPaneScrollState = createStoryCommentPaneScrollState();
  getStack: () => NavPathStack = () => new NavPathStack();
  @Prop @Watch('onPaneOidChange') oid: string = '';
  @Prop @Watch('onSyncRowsDep') ownerMid: number = 0;
  @Prop maxTimestampSec: number = 0;
  @Prop compact: boolean = false;
  @Prop hdsOn: boolean = false;
  @Prop themeDark: boolean = true;
  @Prop commentServerTotal: number = 0;
  @Prop commentClosed: boolean = false;
  @Prop @Watch('onSyncRowsDep') expandedCommentIds: string[] = [];
  @Prop @Watch('onSyncRowsDep') unfoldedAiCommentIds: string[] = [];
  @Prop lastJumpedKey: string = '';
  @Prop lastJumpedSec: number = -1;

  isSwipeClickBlocked: () => boolean = () => false;
  isLinkTapRecent: () => boolean = () => false;
  onMarkLinkTap: () => void = () => {};
  onReload: () => void = () => {};
  onLoadMore: () => void = () => {};
  onOpenFilterSettings: () => void = () => {};
  onUnfoldAiComment: (key: string) => void = () => {};
  onBlockAiCommentUser: (c: CommentItem, forceAsk: boolean) => void = () => {};
  onToggleCommentExpanded: (key: string) => void = () => {};
  onToggleCommentLike: (c: CommentItem) => void = () => {};
  onToggleCommentDislike: (c: CommentItem) => void = () => {};
  onOpenSubReplies: (c: CommentItem, targetSub?: CommentItem) => void = () => {};
  onConfirmDeleteMainComment: (c: CommentItem) => void = () => {};
  onRequestClose: () => void = () => {};
  onTriggerTimestampJump: (key: string, sec: number, label: string) => void = () => {};
  onTextSelectionActiveChange: (active: boolean) => void = () => {};

  @StorageLink('aiCommentFilterMode') @Watch('onSyncRowsDep') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('aiCommentThreshold') @Watch('onSyncRowsDep') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink(StorageKeys.COMMENT_CARD_SPACING) commentCardSpacing: string = PrefsStore.settings().commentCardSpacing;
  @StorageLink(StorageKeys.COMMENT_COPY_MODE) commentCopyMode: string = PrefsStore.settings().commentCopyMode;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.PLAYER_WIN_WIDTH_VP) winWidthVp: number = Adaptive.currentWidthVp();

  private readonly copyTapGuard: CommentTapGuardState = createCommentTapGuardState();
  private readonly commentDataSource: ArrayDataSource<CommentItem> = new ArrayDataSource<CommentItem>();
  private scrollRestoreTimer: number = -1;
  private programmaticScrollUntilMs: number = 0;
  private disposed: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  private buildCommentItemKey(c: CommentItem): string {
    return c.oid + '_' + c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + (c.isDisliked === true ? '1' : '0') + '_' + c.likeCount + '_' + c.replyCount + '_' +
      (this.isCommentExpanded('sm_' + c.rpid) ? 'e' : 'c') + '_' +
      (this.isUpComment(c) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + (this.hasUpReplied(c) ? 'r' : '') +
      buildChargedCommentStateSig(c) + '_' + this.aiCommentFilterMode + '_' +
      (this.isAiFolded(c, 'sm_' + c.rpid)
        ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? ''))
        : (AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold)
          ? ('at' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0))
          : 'an')) + '_' +
      buildSubReplyPreviewStateSig(c.subReplies, this.aiCommentFilterMode, this.aiCommentThreshold);
  }

  private onSyncRowsDep(): void {
    if (this.disposed) {
      return;
    }
    this.syncCommentDataSource();
  }

  private syncCommentDataSource(): void {
    this.commentDataSource.sync(
      this.feed.comments,
      (c: CommentItem): string => this.buildCommentItemKey(c)
    );
  }

  aboutToAppear(): void {
    this.disposed = false;
    this.syncCommentDataSource();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearScrollRestoreTimer();
    this.scrollState.listViewportH = 0;
    resetCommentTapGuard(this.copyTapGuard);
    this.onTextSelectionActiveChange(false);
  }

  private clearScrollRestoreTimer(): void {
    if (this.scrollRestoreTimer >= 0) {
      clearTimeout(this.scrollRestoreTimer);
      this.scrollRestoreTimer = -1;
    }
  }

  private armProgrammaticScrollGuard(): void {
    this.programmaticScrollUntilMs = Date.now() + 80;
  }

  private cancelPendingScrollRestore(): void {
    this.clearScrollRestoreTimer();
    this.scrollState.pendingRestore = null;
  }

  private onPaneOidChange(): void {
    if (this.disposed) {
      return;
    }
    this.syncCommentDataSource();
    this.clearScrollRestoreTimer();
    if (this.scrollState.pendingRestore !== null && this.scrollState.listViewportH > 0) {
      this.scheduleScrollRestoreRetry(this.scrollState.listViewportH, 0);
    }
  }

  private handleOpenCommentLink(link: CommentJumpLink): void {
    if (this.isSwipeClickBlocked()) {
      return;
    }
    this.onMarkLinkTap();
    void BiliLinkNavigator.open({
      stack: this.getStack(),
      rawUrl: link.url !== '' ? link.url : link.key,
      titleHint: link.title,
      linkKind: link.kind,
      picUrls: link.picUrls,
      picRid: link.picRid,
      isPlayerOrStoryTop: true,
      onDecorateUpSpace: (up: UpSpaceRouteParam) => {
        const curAid: number = Number(this.oid);
        if (Number.isFinite(curAid) && curAid > 0 && (this.ownerMid <= 0 || up.mid === this.ownerMid)) {
          up.playingAid = Math.floor(curAid);
        }
      },
      onBeforeNavigate: () => {
        this.onRequestClose();
      }
    });
  }

  private resolveScrollRestoreTarget(): StoryCommentScrollRestoreTarget {
    return resolveStoryCommentScrollRestoreTarget(
      this.scrollState.pendingRestore,
      this.oid,
      this.feed.sortMode,
      this.feed.comments,
      true
    );
  }

  private resolveInitialListIndex(): number {
    const target: StoryCommentScrollRestoreTarget = this.resolveScrollRestoreTarget();
    return target.shouldRestore ? target.targetIndex : 0;
  }

  private scheduleScrollRestoreRetry(viewportH: number, attempt: number): void {
    this.clearScrollRestoreTimer();
    this.scrollRestoreTimer = setTimeout(() => {
      this.scrollRestoreTimer = -1;
      this.tryRestoreScroll(viewportH, attempt);
    }, 32);
  }

  private tryRestoreScroll(viewportH: number, attempt: number): void {
    if (this.disposed) {
      return;
    }
    const pending: StoryCommentScrollSnapshot | null = this.scrollState.pendingRestore;
    if (pending === null) {
      return;
    }
    const target: StoryCommentScrollRestoreTarget = this.resolveScrollRestoreTarget();
    if (!target.shouldRestore) {
      this.scrollState.pendingRestore = null;
      return;
    }
    let hasCurRect: boolean = false;
    let curTopY: number = 0;
    let curHeight: number = 0;
    try {
      const rect: RectResult = this.scroller.getItemRect(target.targetIndex);
      if (rect !== undefined && rect !== null && Number.isFinite(rect.height) && rect.height > 0 && Number.isFinite(rect.y)) {
        hasCurRect = true;
        curTopY = rect.y;
        curHeight = rect.height;
      }
    } catch (_e) {
    }
    const farOffTop: boolean = hasCurRect && target.targetIndex > 0 && target.hasItemTopY &&
      Math.abs(curTopY - target.itemTopY) > Math.max(curHeight, viewportH);
    if (!hasCurRect || farOffTop) {
      if (attempt < 3) {
        if (target.targetIndex > 0) {
          this.armProgrammaticScrollGuard();
          try {
            this.scroller.scrollToIndex(target.targetIndex, false, ScrollAlign.START);
          } catch (_se) {
          }
        }
        this.scheduleScrollRestoreRetry(viewportH, attempt + 1);
      } else {
        this.armProgrammaticScrollGuard();
        if (target.targetIndex > 0) {
          try {
            this.scroller.scrollToIndex(target.targetIndex, false, ScrollAlign.START);
          } catch (_se) {
          }
        } else if (target.fallbackYOffset > 1) {
          try {
            this.scroller.scrollTo({ xOffset: 0, yOffset: target.fallbackYOffset, animation: false });
          } catch (_se) {
          }
        }
        this.scrollState.liveStartIndex = target.targetIndex;
        this.scrollState.lastCaptured = cloneStoryCommentScrollSnapshot(pending);
        this.scrollState.pendingRestore = null;
      }
      return;
    }
    if (target.hasItemTopY) {
      const deltaVp: number = computeStoryCommentScrollRefineDeltaVp(curTopY, target.itemTopY, curHeight, viewportH);
      if (deltaVp !== 0) {
        this.armProgrammaticScrollGuard();
        try {
          this.scroller.scrollBy(0, deltaVp);
        } catch (_se) {
        }
      }
    } else if (target.targetIndex === 0 && target.fallbackYOffset > 1) {
      this.armProgrammaticScrollGuard();
      try {
        this.scroller.scrollTo({ xOffset: 0, yOffset: target.fallbackYOffset, animation: false });
      } catch (_se) {
      }
    }
    this.scrollState.liveStartIndex = target.targetIndex;
    this.scrollState.lastCaptured = cloneStoryCommentScrollSnapshot(pending);
    this.scrollState.pendingRestore = null;
  }

  private refreshLiveCapturedScroll(): void {
    if (this.disposed || this.scrollState.pendingRestore !== null || this.scrollState.listViewportH <= 0) {
      return;
    }
    if (this.oid === '' || this.feed.comments.length === 0) {
      this.scrollState.lastCaptured = null;
      return;
    }
    const startIdx: number = this.scrollState.liveStartIndex;
    let hasItemTopY: boolean = false;
    let itemTopY: number = 0;
    let yOffset: number = 0;
    try {
      const off = this.scroller.currentOffset();
      if (off !== undefined && off !== null && Number.isFinite(off.yOffset) && off.yOffset > 0) {
        yOffset = off.yOffset;
      }
    } catch (_e) {
    }
    try {
      const rect: RectResult = this.scroller.getItemRect(startIdx);
      if (rect !== undefined && rect !== null && Number.isFinite(rect.height) && rect.height > 0 && Number.isFinite(rect.y)) {
        hasItemTopY = true;
        itemTopY = rect.y;
      }
    } catch (_e) {
    }
    this.scrollState.lastCaptured = captureStoryCommentScrollSnapshot(
      this.oid,
      this.feed.sortMode,
      this.feed.comments,
      startIdx,
      hasItemTopY,
      itemTopY,
      yOffset
    );
  }

  private mainSpacing(): PlayerCommentBoxLayout {
    return resolvePlayerCommentBoxLayout(this.playerInfoBoxStyle, this.commentCardSpacing, false, this.compact, Tokens.pagePad);
  }

  private mainCardBg(): ResourceColor {
    if (!this.mainSpacing().showCardChrome) {
      return Color.Transparent;
    }
    return Mat.cardBg(this.hdsOn, this.pal);
  }

  private mainCardBorder(): BorderOptions {
    if (!this.mainSpacing().showCardChrome) {
      return {
        width: { bottom: 0.5 },
        color: this.rowDividerColor()
      };
    }
    return Mat.cardBorder(this.hdsOn, this.pal);
  }

  private cardDimColor(): string {
    return this.mainSpacing().showCardChrome ? this.pal.dim : this.dimColor();
  }

  private cardDim2Color(): string {
    return this.mainSpacing().showCardChrome ? this.pal.dim2 : this.dim2Color();
  }

  private rowDividerColor(): ResourceColor {
    if (!this.hdsOn) {
      return this.pal.lineSoft;
    }
    return this.themeDark ? '#26FFFFFF' : '#240F172A';
  }

  private dimColor(): string {
    if (!this.hdsOn) {
      return this.pal.dim;
    }
    return this.themeDark ? '#C8D0DE' : '#454C59';
  }

  private dim2Color(): string {
    if (!this.hdsOn) {
      return this.pal.dim2;
    }
    return this.themeDark ? '#B0BCCE' : '#555D6C';
  }

  private isAiUnfolded(key: string): boolean {
    return this.unfoldedAiCommentIds.indexOf(key) >= 0;
  }

  private isAiFolded(c: CommentItem, key: string): boolean {
    return AiCommentGuard.shouldFold(c, this.aiCommentFilterMode, this.aiCommentThreshold, this.isAiUnfolded(key));
  }

  private isCommentExpanded(key: string): boolean {
    return this.expandedCommentIds.indexOf(key) >= 0;
  }

  private isUpComment(c: CommentItem): boolean {
    return isCommentByOwner(c, this.ownerMid);
  }

  private hasUpReplied(c: CommentItem): boolean {
    return hasOwnerReplied(c, this.ownerMid);
  }

  private isClosedNow(): boolean {
    return this.commentClosed || this.feed.closed;
  }

  private isPendingInitialLoad(): boolean {
    if (this.feed.loading) {
      return true;
    }
    return this.oid !== '' && !this.feed.loaded && !this.isClosedNow() && this.feed.loadError === '';
  }

  private openMainCommentAuthorSpace(c: CommentItem): void {
    if (this.isSwipeClickBlocked()) {
      return;
    }
    const up: UpSpaceRouteParam | null = buildCommentUpSpaceRoute(c);
    if (up === null) {
      return;
    }
    const curAid: number = Number(this.oid);
    if (Number.isFinite(curAid) && curAid > 0 && (this.ownerMid <= 0 || up.mid === this.ownerMid)) {
      up.playingAid = Math.floor(curAid);
    }
    Haptics.tap();
    this.onRequestClose();
    this.getStack().pushPathByName('up_space', up);
  }

  build() {
    Column({ space: 0 }) {
      if (this.isPendingInitialLoad()) {
        Column() {
          LoadingProgress().width(28).height(28).color(this.pal.accent)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.feed.comments.length === 0) {
        Column({ space: 10 }) {
          if (this.isClosedNow()) {
            Text('该视频已关闭评论区').fontSize(Tokens.fsFoot).fontColor(this.dim2Color())
          } else if (this.feed.loadError !== '') {
            Text('评论加载失败：' + this.feed.loadError)
              .fontSize(Tokens.fsFoot)
              .fontColor(this.dimColor())
              .textAlign(TextAlign.Center)
              .padding({ left: 24, right: 24 })
            Text('重新加载')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accentInk)
              .padding({ left: 16, right: 16, top: 7, bottom: 7 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                Haptics.tap();
                this.onReload();
              })
          } else if (this.feed.filteredOutCount > 0) {
            Text('当前页 ' + this.feed.filteredOutCount + ' 条评论已被筛选规则隐藏')
              .fontSize(Tokens.fsFoot)
              .fontColor(this.dimColor())
              .textAlign(TextAlign.Center)
              .padding({ left: 24, right: 24 })
            Row({ space: 10 }) {
              if (this.feed.hasMore) {
                Text(this.feed.loadingMore ? '加载中...' : '加载下一页')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accentInk)
                  .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tap();
                    this.onLoadMore();
                  })
              }
              Text('调整筛选')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  this.onOpenFilterSettings();
                })
            }
          } else {
            Text('暂无评论，来抢个沙发').fontSize(Tokens.fsFoot).fontColor(this.dim2Color())
            if (this.commentServerTotal > 0) {
              Text('刷新评论')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  this.onReload();
                })
            }
          }
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        List({
          space: this.mainSpacing().listSpace,
          initialIndex: this.resolveInitialListIndex(),
          scroller: this.scroller
        }) {
          LazyForEach(this.commentDataSource, (c: CommentItem) => {
            ListItem() {
              if (this.isAiFolded(c, 'sm_' + c.rpid)) {
                Row() {
                  AiCommentFoldBar({
                    reason: c.aiBotReason ?? '',
                    score: c.aiBotScore ?? 0,
                    isRuleHit: c.aiBotRuleHit === true,
                    canBlock: c.mid > 0,
                    onExpand: () => { this.onUnfoldAiComment('sm_' + c.rpid); },
                    onBlock: () => { this.onBlockAiCommentUser(c, false); }
                  })
                }
                .width('100%')
                .padding({
                  left: this.mainSpacing().foldBarOuterPadH,
                  right: this.mainSpacing().foldBarOuterPadH,
                  top: this.mainSpacing().foldBarOuterPadV,
                  bottom: this.mainSpacing().foldBarOuterPadV
                })
                .border(this.mainSpacing().showBottomDivider
                  ? { width: { bottom: 0.5 }, color: this.rowDividerColor() }
                  : { width: 0, color: Color.Transparent })
              } else {
                Row({ space: this.mainSpacing().rowGap }) {
                  CachedAvatarImage({
                    srcUrl: c.avatar,
                    avatarSize: this.mainSpacing().avatarSize,
                    officialVerify: c.officialVerify ?? -1,
                    onTap: () => {
                      this.openMainCommentAuthorSpace(c);
                    }
                  })
                  Column({ space: this.mainSpacing().contentGap }) {
                    Row({ space: 6 }) {
                      Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                        Text(PrefsStore.formatUpName(c.mid, c.uname))
                          .fontSize(Tokens.fsCaption)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.cardDimColor())
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .flexShrink(1)
                          .onClick(() => {
                            this.openMainCommentAuthorSpace(c);
                          })
                        if (this.isUpComment(c)) {
                          Text('UP')
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.accent)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (c.level > 0) {
                          Text('LV' + c.level)
                            .fontSize(9.5)
                            .fontColor('#FFFFFF')
                            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.levelBg)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (c.isTop) {
                          Text('置顶')
                            .fontSize(9.5)
                            .fontColor(this.pal.accent)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.accentSoft)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (c.upLiked === true) {
                          Text('UP赞过')
                            .fontSize(9.5)
                            .fontColor(this.pal.accent)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.accentSoft)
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
                      Text(Format.relativeTime(c.ctime) + (c.location !== '' ? (' · ' + c.location.replace('IP属地：', '')) : ''))
                        .fontSize(10.5)
                        .fontColor(this.cardDim2Color())
                        .maxLines(1)
                        .flexShrink(0)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    if (isChargedComment(c)) {
                      ChargedCommentBadge({
                        label: resolveChargedCommentBadgeText(c, false),
                        toastHint: resolveChargedCommentToastText(c),
                        forceGlass: !this.mainSpacing().showCardChrome && this.hdsOn,
                        badgeId: (this.feed.sortMode === STORY_COMMENT_SORT_TIME
                          ? 'story_comment_time_charged_badge_'
                          : 'story_comment_charged_badge_') + c.rpid
                      })
                    }

                    FoldableCommentText({
                      content: c.content,
                      fontSizeVal: Tokens.fsBody,
                      fontColorVal: this.pal.fg,
                      lineHeightVal: 20,
                      enableLinks: true,
                      mentionColorVal: resolveCommentMentionColor(this.themeDark, this.pal.accent),
                      jumpLinks: c.jumpLinks ?? [],
                      enableTimestamps: true,
                      maxTimestampSec: this.maxTimestampSec,
                      copyable: shouldEnableCommentTextSelection(this.commentCopyMode),
                      expanded: this.isCommentExpanded('sm_' + c.rpid),
                      sceneKey: 'story_main',
                      toggleId: buildCommentExpandToggleId(
                        this.feed.sortMode === STORY_COMMENT_SORT_TIME ? 'story_main_time' : 'story_main',
                        c.rpid
                      ),
                      compactToggle: this.compact,
                      copyTapGuard: this.copyTapGuard,
                      shouldBlockToggle: () => this.isSwipeClickBlocked(),
                      onToggleExpanded: () => {
                        this.onToggleCommentExpanded('sm_' + c.rpid);
                      },
                      onSelectionActiveChange: (active: boolean) => {
                        markCommentTextSelectionChange(this.copyTapGuard, active, Date.now());
                        this.onTextSelectionActiveChange(active);
                      },
                      onCopyText: (_copied: string) => {
                        markCommentTextCopied(this.copyTapGuard, Date.now());
                        this.onTextSelectionActiveChange(false);
                      },
                      onLinkClick: (link: CommentJumpLink) => {
                        this.handleOpenCommentLink(link);
                      },
                      onTimestampClick: (sec: number, label: string) => {
                        this.onTriggerTimestampJump(this.oid + '_main_' + c.rpid, sec, label);
                      }
                    })

                    if (Format.extractTimestampSec(c.content, this.maxTimestampSec) >= 0) {
                      CommentTimestampBar({
                        content: c.content,
                        maxDurationSec: this.maxTimestampSec,
                        externalActiveSec: this.lastJumpedKey === (this.oid + '_main_' + c.rpid) ? this.lastJumpedSec : -1,
                        onJump: (sec: number, label: string) => {
                          this.onTriggerTimestampJump(this.oid + '_main_' + c.rpid, sec, label);
                        }
                      })
                    }

                    if (c.images !== undefined && c.images.length > 0) {
                      CommentImageStrip({
                        images: c.images,
                        thumbSize: this.compact ? 72 : 84,
                        keyPrefix: (this.feed.sortMode === STORY_COMMENT_SORT_TIME ? 'simg_t_' : 'simg_') + c.rpid
                      })
                    }

                    Row({ space: 2 }) {
                      if (PrefsStore.settings().swapCommentLikeDislike) {
                        Row() {
                          SymbolGlyph(c.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                            .fontSize(15.5)
                            .fontColor([c.isDisliked === true ? this.pal.accent : this.cardDim2Color()])
                        }
                        .id('story_comment_dislike_btn_' + (this.feed.sortMode === STORY_COMMENT_SORT_TIME ? 'time_' : '') + c.rpid)
                        .accessibilityText(c.isDisliked === true ? '取消点踩' : '点踩评论')
                        .constraintSize({ minWidth: 34, minHeight: this.mainSpacing().actionMinHeight })
                        .padding({ left: 7, right: 7, top: this.mainSpacing().actionPadV, bottom: this.mainSpacing().actionPadV })
                        .margin({ left: -8 })
                        .borderRadius(Tokens.rSm)
                        .justifyContent(FlexAlign.Center)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          if (!this.isSwipeClickBlocked()) {
                            this.onToggleCommentDislike(c);
                          }
                        })
                      }

                      Row({ space: 4 }) {
                        SymbolGlyph(c.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                          .fontSize(15.5)
                          .fontColor([c.isLiked ? this.pal.accent : this.cardDim2Color()])
                        Text(c.likeCount > 0 ? Format.count(c.likeCount) : '赞')
                          .fontSize(12)
                          .fontWeight(c.isLiked ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor(c.isLiked ? this.pal.accent : this.cardDim2Color())
                      }
                      .id('story_comment_like_btn_' + (this.feed.sortMode === STORY_COMMENT_SORT_TIME ? 'time_' : '') + c.rpid)
                      .accessibilityText(c.isLiked ? '取消点赞' : '点赞评论')
                      .constraintSize({ minWidth: 50, minHeight: this.mainSpacing().actionMinHeight })
                      .padding({ left: 8, right: 10, top: this.mainSpacing().actionPadV, bottom: this.mainSpacing().actionPadV })
                      .margin({ left: PrefsStore.settings().swapCommentLikeDislike ? 0 : -8 })
                      .borderRadius(Tokens.rSm)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        if (!this.isSwipeClickBlocked()) {
                          this.onToggleCommentLike(c);
                        }
                      })

                      if (!PrefsStore.settings().swapCommentLikeDislike) {
                        Row() {
                          SymbolGlyph(c.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                            .fontSize(15.5)
                            .fontColor([c.isDisliked === true ? this.pal.accent : this.cardDim2Color()])
                        }
                        .id('story_comment_dislike_btn_' + (this.feed.sortMode === STORY_COMMENT_SORT_TIME ? 'time_' : '') + c.rpid)
                        .accessibilityText(c.isDisliked === true ? '取消点踩' : '点踩评论')
                        .constraintSize({ minWidth: 34, minHeight: this.mainSpacing().actionMinHeight })
                        .padding({ left: 7, right: 7, top: this.mainSpacing().actionPadV, bottom: this.mainSpacing().actionPadV })
                        .borderRadius(Tokens.rSm)
                        .justifyContent(FlexAlign.Center)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          if (!this.isSwipeClickBlocked()) {
                            this.onToggleCommentDislike(c);
                          }
                        })
                      }

                      Row({ space: 4 }) {
                        SymbolGlyph($r('sys.symbol.message'))
                          .fontSize(14)
                          .fontColor([this.cardDim2Color()])
                        Text('回复')
                          .fontSize(12)
                          .fontColor(this.cardDim2Color())
                      }
                      .id('story_comment_reply_btn_' + (this.feed.sortMode === STORY_COMMENT_SORT_TIME ? 'time_' : '') + c.rpid)
                      .accessibilityText('回复该评论')
                      .constraintSize({ minWidth: 48, minHeight: this.mainSpacing().actionMinHeight })
                      .padding({ left: 6, right: 6, top: this.mainSpacing().actionPadV, bottom: this.mainSpacing().actionPadV })
                      .borderRadius(Tokens.rSm)
                      .justifyContent(FlexAlign.Center)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        if (!this.isSwipeClickBlocked()) {
                          this.onOpenSubReplies(c);
                        }
                      })

                      if ((c.mid > 0 && c.mid !== BiliHttp.cookieMid()) ||
                        BiliVideoApi.canDeleteComment(c, this.ownerMid)) {
                        Blank()
                      }

                      if (c.mid > 0 && c.mid !== BiliHttp.cookieMid()) {
                        Stack({ alignContent: Alignment.Center }) {
                          SymbolGlyph($r('sys.symbol.nosign'))
                            .fontSize(13.5)
                            .fontColor([this.cardDim2Color()])
                        }
                        .id('story_comment_block_btn_' + (this.feed.sortMode === STORY_COMMENT_SORT_TIME ? 'time_' : '') + c.rpid)
                        .accessibilityText('拉黑该用户')
                        .constraintSize({ minWidth: 28, minHeight: this.mainSpacing().actionMinHeight })
                        .padding({ left: 5, right: 4, top: this.mainSpacing().actionPadV, bottom: this.mainSpacing().actionPadV })
                        .borderRadius(Tokens.rSm)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          if (!this.isSwipeClickBlocked()) {
                            Haptics.tap();
                            this.onBlockAiCommentUser(c, true);
                          }
                        })
                      }

                      if (BiliVideoApi.canDeleteComment(c, this.ownerMid)) {
                        Row({ space: 3 }) {
                          SymbolGlyph($r('sys.symbol.trash'))
                            .fontSize(13)
                            .fontColor([this.cardDim2Color()])
                          Text('删除')
                            .fontSize(11.5)
                            .fontColor(this.cardDim2Color())
                        }
                        .constraintSize({ minHeight: this.mainSpacing().actionMinHeight })
                        .padding({ left: 8, right: 6, top: this.mainSpacing().actionPadV, bottom: this.mainSpacing().actionPadV })
                        .borderRadius(Tokens.rSm)
                        .alignItems(VerticalAlign.Center)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          if (!this.isSwipeClickBlocked()) {
                            this.onConfirmDeleteMainComment(c);
                          }
                        })
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    // 楼中楼预览卡片（统一复用 SubReplyPreviewCard，支持 0/2/3 条配置、UP 徽章、带图提示与 AI 折叠）
                    if (c.subReplies.length > 0 || c.replyCount > 0) {
                      SubReplyPreviewCard({
                        rootRpid: c.rpid,
                        subReplies: c.subReplies,
                        replyCount: c.replyCount,
                        upReplied: this.hasUpReplied(c),
                        ownerMid: this.ownerMid,
                        idPrefix: 'story_comment' + (this.feed.sortMode === STORY_COMMENT_SORT_TIME ? '_time' : ''),
                        compact: this.compact,
                        forceGlass: !this.mainSpacing().showCardChrome && this.hdsOn,
                        glassDark: this.themeDark,
                        onOpenSubReplies: (targetSub?: CommentItem) => {
                          if (!this.isSwipeClickBlocked() && !this.isLinkTapRecent()) {
                            this.onOpenSubReplies(c, targetSub);
                          }
                        },
                        onLinkClick: (link: CommentJumpLink) => {
                          this.handleOpenCommentLink(link);
                        }
                      })
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding({
                  left: this.mainSpacing().itemPadH,
                  right: this.mainSpacing().itemPadH,
                  top: this.mainSpacing().itemPadTop,
                  bottom: this.mainSpacing().itemPadBottom
                })
                .borderRadius(this.mainSpacing().itemRadius)
                .backgroundColor(this.mainCardBg())
                .border(this.mainCardBorder())
                .alignItems(VerticalAlign.Top)
                .onTouch((ev: TouchEvent) => {
                  if (ev.type === TouchType.Down) {
                    markCommentCardTouchDown(this.copyTapGuard);
                  } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
                    markCommentCardTouchFinish(this.copyTapGuard, Date.now());
                  }
                })
                .onClick(() => {
                  if (this.isSwipeClickBlocked() || this.isLinkTapRecent() || shouldBlockCommentCardTap(this.copyTapGuard, Date.now())) {
                    return;
                  }
                  this.onOpenSubReplies(c);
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
                      if (this.isSwipeClickBlocked() || !shouldEnableWholeCommentLongPress(this.commentCopyMode)) {
                        return;
                      }
                      markCommentLongPressStart(this.copyTapGuard, Date.now());
                      if (Format.copyText(c.content)) {
                        Haptics.success();
                        Toast.ok(resolveCommentCopyToastText('main'));
                      }
                    })
                    .onActionCancel(() => {
                      markCommentLongPressEnd(this.copyTapGuard, Date.now());
                    })
                )
              }
            }
          }, (c: CommentItem) => this.buildCommentItemKey(c))

          ListItem() {
            Row() {
              if (this.feed.loadingMore) {
                LoadingProgress().width(18).height(18).color(this.pal.accent)
              } else if (!this.feed.hasMore) {
                Text(!BiliHttp.hasLoginCookie() && this.feed.comments.length <= 5 && this.commentServerTotal > this.feed.comments.length
                  ? '登录后可查看更多评论'
                  : '已加载全部评论')
                  .fontSize(11)
                  .fontColor(this.dim2Color())
              } else {
                Text('上滑或点击加载更多评论')
                  .fontSize(11)
                  .fontColor(this.dim2Color())
                  .padding({ left: 12, right: 12, top: 4, bottom: 4 })
                  .onClick(() => {
                    this.onLoadMore();
                  })
              }
            }
            .width('100%')
            .height(40)
            .justifyContent(FlexAlign.Center)
          }
        }
        .id(this.feed.sortMode === STORY_COMMENT_SORT_TIME ? 'story_cmt_list_time' : 'story_cmt_list_hot')
        .cachedCount(storyResolveCommentPaneCachedCount(this.isActivePane))
        .layoutWeight(1)
        .width('100%')
        .padding({
          left: this.mainSpacing().listPadH,
          right: this.mainSpacing().listPadH,
          top: this.mainSpacing().listPadTop,
          bottom: this.compact ? 4 : 6
        })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
        .onWillScroll((_scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
          if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
            return { offsetRemain: 0 };
          }
          return undefined;
        })
        .onScrollIndex((start: number, _end: number) => {
          this.scrollState.liveStartIndex = start;
        })
        .onScrollStop(() => {
          this.refreshLiveCapturedScroll();
        })
        .onTouch((ev: TouchEvent) => {
          if (ev.type === TouchType.Down) {
            this.cancelPendingScrollRestore();
          }
        })
        .onScrollStart(() => {
          if (Date.now() > this.programmaticScrollUntilMs) {
            this.cancelPendingScrollRestore();
          }
        })
        .onSizeChange((_oldSize: SizeOptions, newSize: SizeOptions) => {
          const h: number = Number(newSize.height ?? 0);
          if (Number.isFinite(h) && h > 0) {
            this.scrollState.listViewportH = h;
            if (this.scrollState.pendingRestore !== null) {
              this.tryRestoreScroll(h, 0);
            }
          }
        })
        .onReachEnd(() => {
          this.onLoadMore();
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
