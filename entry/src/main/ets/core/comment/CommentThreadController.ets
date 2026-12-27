import { Haptics } from '../../common/Haptics';
import { Toast } from '../../common/Toast';
import { CommentItem, UploadedDynPic } from '../../common/Types';
import { BiliVideoApi } from '../api/BiliVideoApi';
import { AiCommentGuard } from '../filter/AiCommentGuard';
import { BlockUserCoordinator } from '../filter/BlockUserCoordinator';
import { HomeFilterEngine } from '../filter/HomeFilterEngine';
import { BiliHttp } from '../net/BiliHttp';
import { AvatarCache } from '../storage/AvatarCache';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';
import {
  applyOptimisticCommentDislike,
  applyOptimisticCommentLike,
  buildLocalBlocklistSnapshot,
  cloneCommentWithOwnerFlag,
  CommentDislikeMutation,
  CommentFetchMeta,
  CommentLikeMutation,
  diffLocalBlocklistSnapshots,
  isPostedCommentByOwner,
  LocalBlocklistDiff,
  LocalBlocklistSnapshot,
  MAIN_COMMENT_LOAD_MORE_ERR_COOLDOWN_MS,
  MAIN_COMMENT_LOAD_MORE_MAX_AUTO_SKIP,
  MainCommentLoadMoreStep,
  normalizeSubReplySortMode,
  resolveAnchoredSubReplySort,
  resolveCommentDeleteTarget,
  resolveEffectiveSubReplySort,
  resolveMainCommentLoadMoreStep,
  resolveSubReplyLoadMoreOutcome,
  resolveSubReplyLoadPrevOutcome,
  resolveSubReplyPostRefreshDecision,
  resolveSubReplyPostedRefreshList,
  revertOptimisticCommentDislike,
  revertOptimisticCommentLike,
  shouldReloadCommentsOnFilterChange,
  SUB_REPLY_SORT_DEFAULT,
  SubReplyLoadMoreOutcome,
  SubReplyLoadPrevOutcome,
  SubReplyPostRefreshDecision
} from './CommentThreadHelpers';

export interface CommentAiSyncResult {
  changed: boolean;
  needReload: boolean;
  nextMain: CommentItem[] | null;
  nextSub: CommentItem[] | null;
  blockOnlyChanged?: boolean;
  subRootBlocked?: boolean;
}

export interface SubReplyFirstPageOpts {
  root: CommentItem;
  fallbackUpMid: number;
  extraUpMids?: number[];
  preserveSort?: boolean;
  explicitSort?: number;
  anchorRpid?: string;
  getActiveRootRpid: () => string;
  onStart: (effectiveSort: number) => void;
  onResult: (items: CommentItem[], hasMore: boolean, effectiveSort: number, fetchOk?: boolean, hasPrev?: boolean) => void;
}

export interface SubReplySwitchSortOpts {
  root: CommentItem;
  nextMode: number;
  fallbackUpMid: number;
  extraUpMids?: number[];
  getActiveRootRpid: () => string;
  onStart: (effectiveSort: number) => void;
  onResult: (items: CommentItem[], hasMore: boolean, effectiveSort: number) => void;
}

export interface SubReplyLoadMoreOpts {
  root: CommentItem;
  fallbackUpMid: number;
  extraUpMids?: number[];
  getActiveRootRpid: () => string;
  getCurrentList: () => CommentItem[];
  onStart: () => void;
  onMerged: (nextList: CommentItem[], newlyFetched: CommentItem[], hasMore: boolean) => void;
  onFinish: () => void;
}

export interface SubReplyLoadPrevOpts {
  root: CommentItem;
  fallbackUpMid: number;
  extraUpMids?: number[];
  getActiveRootRpid: () => string;
  getCurrentList: () => CommentItem[];
  onStart: () => void;
  onPrepended: (nextList: CommentItem[], newlyFetched: CommentItem[], addedCount: number, hasPrev: boolean) => void;
  onFinish: () => void;
}

export interface MainCommentLoadMoreOpts {
  oid: string;
  type: number;
  sort: number;
  fallbackUpMid: number;
  extraUpMids?: number[];
  manual?: boolean;
  isStillValid: () => boolean;
  getCurrentList: () => CommentItem[];
  getFilteredOutCount: () => number;
  onStart: () => void;
  onStepApplied: (step: MainCommentLoadMoreStep, newlyFetched: CommentItem[]) => void;
  onError: (errorMsg: string) => void;
  onFinish: () => void;
}

export interface SubReplyPostRefreshOpts {
  root: CommentItem;
  posted: CommentItem | null;
  /** 本次回复的具体子评论 rpid（直接回复楼主时留空或省略） */
  replyTargetRpid?: string;
  fallbackUpMid: number;
  extraUpMids?: number[];
  /** 当前列表是否处于锚定窗口（上方仍有未加载的更早回复） */
  currentHasPrev?: boolean;
  /** 当前列表底部是否还有更多未加载回复 */
  currentHasMore?: boolean;
  /** 直接回复楼主时，若处于列表深处且时间正序已无更多，是否追加至末尾避免顶偏视口 */
  appendToTailWhenNoTarget?: boolean;
  getActiveRootRpid: () => string;
  getCurrentList: () => CommentItem[];
  onResult: (nextList: CommentItem[], hasMore: boolean, preservePosition?: boolean, insertedIndex?: number) => void;
}

/**
 * Shared comment thread controller unifying AI filter sync, grey-zone avatar scanning,
 * optimistic like/dislike with rollback, comment posting, deletion, and scope cleanup across
 * PlayerPage, StoryCommentSheet, DynamicDetailPage, and ArticleDetailPage.
 */
export class CommentThreadController {
  readonly aiMainScopeKey: string;
  readonly aiSubScopeKey: string;

  private lastAiFilterMode: string;
  private lastAiConfigSig: string;
  private lastDropFilterSig: string;
  private lastBlocklistSnap: LocalBlocklistSnapshot;
  private disposed: boolean = false;
  private subReqSeq: number = 0;
  private subPage: number = 1;
  private subSortMode: number = SUB_REPLY_SORT_DEFAULT;
  private subEmptyStreak: number = 0;
  private subPrevEmptyStreak: number = 0;
  private mainPage: number = 1;
  private lastMainLoadMoreErrAt: number = 0;

  constructor(scopePrefix: string) {
    const stamp: string = String(Date.now()) + '_' + String(Math.floor(Math.random() * 10000));
    this.aiMainScopeKey = scopePrefix + '_main_' + stamp;
    this.aiSubScopeKey = scopePrefix + '_sub_' + stamp;
    const cfg: AppSettings = PrefsStore.settings();
    this.lastAiFilterMode = cfg.aiCommentFilterMode;
    this.lastAiConfigSig = AiCommentGuard.configSignature(cfg);
    this.lastDropFilterSig = AiCommentGuard.dropFilterSignature(cfg);
    this.lastBlocklistSnap = buildLocalBlocklistSnapshot(cfg.homeFilter.blockedUps, PrefsStore.loadBlockedMids());
  }

  isDisposed(): boolean {
    return this.disposed;
  }

  invalidateMainScope(): void {
    AiCommentGuard.invalidateScope(this.aiMainScopeKey);
  }

  invalidateSubScope(): void {
    AiCommentGuard.invalidateScope(this.aiSubScopeKey);
  }

  invalidateAllScopes(): void {
    AiCommentGuard.invalidateScope(this.aiMainScopeKey);
    AiCommentGuard.invalidateScope(this.aiSubScopeKey);
  }

  dispose(): void {
    this.disposed = true;
    this.subReqSeq += 1;
    this.invalidateAllScopes();
  }

  getSubSortMode(): number {
    return this.subSortMode;
  }

  getSubPage(): number {
    return this.subPage;
  }

  getMainPage(): number {
    return this.mainPage;
  }

  /** 重置主评论分页游标与错误退避冷却（首屏重载或切换热度/时间排序时调用）。 */
  resetMainPagination(): void {
    this.mainPage = 1;
    this.lastMainLoadMoreErrAt = 0;
  }

  /**
   * 跨端统一主评论续拉执行器（供 DynamicDetailPage / ArticleDetailPage 共享）：
   * 内置错误退避冷却、连续跳过全本地过滤页上限、代次取消守卫及评论头像自动预取。
   */
  async loadMoreMainComments(opts: MainCommentLoadMoreOpts): Promise<void> {
    if (this.disposed) {
      return;
    }
    if (opts.manual !== true && this.lastMainLoadMoreErrAt > 0 &&
      (Date.now() - this.lastMainLoadMoreErrAt) < MAIN_COMMENT_LOAD_MORE_ERR_COOLDOWN_MS) {
      return;
    }
    const cleanOid: string = opts.oid.trim();
    if (cleanOid === '' || cleanOid === '0') {
      return;
    }
    opts.onStart();
    try {
      for (let attempt = 0; attempt < MAIN_COMMENT_LOAD_MORE_MAX_AUTO_SKIP; attempt++) {
        const nextPage: number = this.mainPage + 1;
        const more: CommentItem[] = await BiliVideoApi.fetchComments(
          cleanOid, opts.type, nextPage, opts.sort, opts.fallbackUpMid, opts.extraUpMids
        );
        if (this.disposed || !opts.isStillValid()) {
          return;
        }
        const meta: CommentFetchMeta = BiliVideoApi.getLastCommentFetchMeta(cleanOid, opts.type, opts.sort);
        const step: MainCommentLoadMoreStep = resolveMainCommentLoadMoreStep(
          opts.getCurrentList(), more, meta, opts.getFilteredOutCount()
        );
        if (!step.ok) {
          this.lastMainLoadMoreErrAt = Date.now();
          opts.onError(step.errorMsg);
          Toast.info('加载更多失败：' + step.errorMsg);
          return;
        }
        this.lastMainLoadMoreErrAt = 0;
        this.mainPage = nextPage;
        opts.onStepApplied(step, more);
        if (more.length > 0) {
          AvatarCache.prefetchComments(more, 24);
        }
        if (!step.shouldAutoContinue) {
          break;
        }
      }
      if (!this.disposed && opts.isStillValid()) {
        opts.onFinish();
      }
    } catch (_e) {
      if (!this.disposed && opts.isStillValid()) {
        this.lastMainLoadMoreErrAt = Date.now();
        opts.onError('网络异常，请点击重试');
      }
    }
  }

  /**
   * 绑定由外部直达接口（如通知跳转 `fetchCommentThread`）载入的楼中楼上下文：
   * 推进请求代次使此前在途异步请求失效，并锁定当前排序与起始页码。
   */
  bindExternalSubThread(sortMode: number = SUB_REPLY_SORT_DEFAULT, page: number = 1): number {
    const norm: number = normalizeSubReplySortMode(sortMode);
    this.subReqSeq += 1;
    this.subSortMode = norm;
    this.subPage = Math.max(1, Math.floor(page));
    this.subEmptyStreak = 0;
    this.subPrevEmptyStreak = 0;
    this.invalidateSubScope();
    return norm;
  }

  /** 使全部在途楼中楼请求失效并重置分页计数（供关抽屉或切换根评论调用）。 */
  invalidateSubSession(): void {
    this.subReqSeq += 1;
    this.subPage = 1;
    this.subEmptyStreak = 0;
    this.subPrevEmptyStreak = 0;
    this.invalidateSubScope();
  }

  /** 跨端统一拉取楼中楼首屏（支持读取全局默认排序、保留当前面板排序、显式指定排序或按子回复 rpid 锚定，内置代次防竞态）。 */
  loadSubRepliesFirstPage(opts: SubReplyFirstPageOpts): void {
    const cfg: AppSettings = PrefsStore.settings();
    const cleanAnchor: string = (opts.anchorRpid ?? '').trim();
    const useAnchor: boolean = cleanAnchor !== '' && cleanAnchor !== opts.root.rpid;
    let effectiveSort: number;
    if (opts.explicitSort !== undefined) {
      effectiveSort = normalizeSubReplySortMode(opts.explicitSort);
    } else if (useAnchor) {
      effectiveSort = resolveAnchoredSubReplySort(cfg.subReplySortMode, cfg.subReplyTimeAsc);
    } else if (opts.preserveSort === true) {
      effectiveSort = normalizeSubReplySortMode(this.subSortMode);
    } else {
      effectiveSort = resolveEffectiveSubReplySort(cfg.subReplySortMode, cfg.subReplyTimeAsc);
    }
    const seq: number = ++this.subReqSeq;
    const root: CommentItem = opts.root;
    this.subSortMode = effectiveSort;
    this.subPage = 1;
    this.subEmptyStreak = 0;
    this.subPrevEmptyStreak = 0;
    this.invalidateSubScope();
    opts.onStart(effectiveSort);
    void BiliVideoApi.fetchSubComments(
      root.oid, root.type, root.rpid, 1, opts.fallbackUpMid, opts.extraUpMids, effectiveSort, useAnchor ? cleanAnchor : ''
    ).then((list: CommentItem[]) => {
      if (this.disposed || seq !== this.subReqSeq ||
        opts.getActiveRootRpid() !== root.rpid || this.subSortMode !== effectiveSort) {
        return;
      }
      const hasMore: boolean = BiliVideoApi.getLastSubCommentsHasMore(root.oid, root.type, root.rpid, effectiveSort);
      const hasPrev: boolean = BiliVideoApi.getLastSubCommentsHasPrev(root.oid, root.type, root.rpid, effectiveSort);
      const fetchOk: boolean = BiliVideoApi.getLastSubCommentsOk(root.oid, root.type, root.rpid, effectiveSort);
      opts.onResult(list, hasMore, effectiveSort, fetchOk, hasPrev);
    });
  }

  /** 跨端统一在楼中楼面板内切换排序方式（若与当前排序一致则忽略）。 */
  switchSubReplySort(opts: SubReplySwitchSortOpts): boolean {
    const nextSort: number = normalizeSubReplySortMode(opts.nextMode);
    if (this.subSortMode === nextSort) {
      return false;
    }
    this.loadSubRepliesFirstPage({
      root: opts.root,
      fallbackUpMid: opts.fallbackUpMid,
      extraUpMids: opts.extraUpMids,
      explicitSort: nextSort,
      getActiveRootRpid: opts.getActiveRootRpid,
      onStart: opts.onStart,
      onResult: opts.onResult
    });
    return true;
  }

  /** 跨端统一楼中楼分页加载更多（自动去重、透传当前排序、代次防串台并防过滤空页误断）。 */
  async loadMoreSubReplies(opts: SubReplyLoadMoreOpts): Promise<void> {
    const root: CommentItem = opts.root;
    const seq: number = this.subReqSeq;
    const reqSort: number = this.subSortMode;
    const nextPage: number = this.subPage + 1;
    opts.onStart();
    try {
      const more: CommentItem[] = await BiliVideoApi.fetchSubComments(
        root.oid, root.type, root.rpid, nextPage, opts.fallbackUpMid, opts.extraUpMids, reqSort
      );
      if (!this.disposed && seq === this.subReqSeq &&
        opts.getActiveRootRpid() === root.rpid && this.subSortMode === reqSort) {
        const apiHasMore: boolean = BiliVideoApi.getLastSubCommentsHasMore(root.oid, root.type, root.rpid, reqSort);
        const outcome: SubReplyLoadMoreOutcome = resolveSubReplyLoadMoreOutcome(
          opts.getCurrentList(), more, apiHasMore, this.subEmptyStreak
        );
        if (outcome.advancePage) {
          this.subPage = nextPage;
        }
        this.subEmptyStreak = outcome.nextEmptyStreak;
        opts.onMerged(outcome.merged, more, outcome.hasMore);
      }
    } finally {
      if (!this.disposed && seq === this.subReqSeq) {
        opts.onFinish();
      }
    }
  }

  /** 跨端统一楼中楼锚定态向上回拉更早回复（去重前插、代次防串台，不干扰底部向下续翻游标）。 */
  async loadPrevSubReplies(opts: SubReplyLoadPrevOpts): Promise<void> {
    const root: CommentItem = opts.root;
    const seq: number = this.subReqSeq;
    const reqSort: number = this.subSortMode;
    opts.onStart();
    try {
      const earlier: CommentItem[] = await BiliVideoApi.fetchPrevSubComments(
        root.oid, root.type, root.rpid, opts.fallbackUpMid, opts.extraUpMids, reqSort
      );
      if (!this.disposed && seq === this.subReqSeq &&
        opts.getActiveRootRpid() === root.rpid && this.subSortMode === reqSort) {
        const apiHasPrev: boolean = BiliVideoApi.getLastSubCommentsHasPrev(root.oid, root.type, root.rpid, reqSort);
        const outcome: SubReplyLoadPrevOutcome = resolveSubReplyLoadPrevOutcome(
          opts.getCurrentList(), earlier, apiHasPrev, this.subPrevEmptyStreak
        );
        this.subPrevEmptyStreak = outcome.nextEmptyStreak;
        opts.onPrepended(outcome.merged, earlier, outcome.added, outcome.hasPrev);
      }
    } finally {
      if (!this.disposed && seq === this.subReqSeq) {
        opts.onFinish();
      }
    }
  }

  /**
   * 发完楼中楼回复后原地保位回显（仅在无服务端回包且处于首屏/空态时兜底重拉首屏）：
   * - 拿到服务端回包 `posted` 时原地插入（回复具体子评论时紧跟其正下方，零重置分页游标与 `subHasPrev`，
   *   绝不重拉第 1 页导致已翻页/锚定窗口跳回第一条）；
   * - 极少数回包缺失且已翻至第 2+ 页或处于锚定态时保留当前列表，绝不倒退回首屏。
   */
  refreshSubRepliesAfterPost(opts: SubReplyPostRefreshOpts): void {
    const root: CommentItem = opts.root;
    if (this.disposed || opts.getActiveRootRpid() !== root.rpid) {
      return;
    }
    const reqSort: number = this.subSortMode;
    const existing: CommentItem[] = opts.getCurrentList();
    let normalizedPosted: CommentItem | null = opts.posted;
    if (normalizedPosted !== null && normalizedPosted.rpid !== '' &&
      !normalizedPosted.isUpOwner &&
      isPostedCommentByOwner(normalizedPosted, opts.fallbackUpMid, opts.extraUpMids)) {
      normalizedPosted = cloneCommentWithOwnerFlag(normalizedPosted, true);
    }
    const currentHasMore: boolean = opts.currentHasMore !== undefined ? opts.currentHasMore : (existing.length > 0);
    const decision: SubReplyPostRefreshDecision = resolveSubReplyPostRefreshDecision(
      existing,
      normalizedPosted,
      opts.replyTargetRpid ?? '',
      reqSort,
      this.subPage,
      opts.currentHasPrev === true,
      currentHasMore,
      opts.appendToTailWhenNoTarget === true
    );
    if (decision.mode === 'in_place') {
      const nextHasMore: boolean = existing.length === 0 ? false : currentHasMore;
      opts.onResult(decision.nextList, nextHasMore, true, decision.insertedIndex);
      return;
    }
    if (decision.mode === 'keep_existing') {
      return;
    }
    const seq: number = ++this.subReqSeq;
    void BiliVideoApi.fetchSubComments(
      root.oid, root.type, root.rpid, 1, opts.fallbackUpMid, opts.extraUpMids, reqSort
    ).then((list: CommentItem[]) => {
      if (this.disposed || seq !== this.subReqSeq || opts.getActiveRootRpid() !== root.rpid) {
        return;
      }
      const nextList: CommentItem[] = resolveSubReplyPostedRefreshList(list, opts.getCurrentList(), normalizedPosted);
      this.subPage = 1;
      this.subEmptyStreak = 0;
      const hasMore: boolean = BiliVideoApi.getLastSubCommentsHasMore(root.oid, root.type, root.rpid, reqSort);
      opts.onResult(nextList, hasMore, false, -1);
    });
  }

  /**
   * Synchronize AI comment guard, drop-filter, and local user blocklist preferences.
   * - Unchanged preferences/blocklist -> `changed=false`;
   * - Monotonic local blocklist additions -> `needReload=false, blockOnlyChanged=true` (in-place removal preserving scroll);
   * - Leaving 'hide' mode, changing hard-drop rules, or removing a locally blocked user -> `needReload=true`.
   */
  syncAiFilterPrefs(
    ownerMid: number,
    currentMain: CommentItem[],
    currentSub: CommentItem[],
    filteredOutCount: number = 0,
    loadError: string = '',
    currentSubRoot: CommentItem | null = null
  ): CommentAiSyncResult {
    const cfg: AppSettings = PrefsStore.settings();
    const prevMode: string = this.lastAiFilterMode;
    const prevAiSig: string = this.lastAiConfigSig;
    const prevDropSig: string = this.lastDropFilterSig;
    const nextSig: string = AiCommentGuard.configSignature(cfg);
    const nextDropSig: string = AiCommentGuard.dropFilterSignature(cfg);
    const nextBlockSnap: LocalBlocklistSnapshot = buildLocalBlocklistSnapshot(
      cfg.homeFilter.blockedUps, PrefsStore.loadBlockedMids()
    );
    const blockDiff: LocalBlocklistDiff = diffLocalBlocklistSnapshots(this.lastBlocklistSnap, nextBlockSnap);
    if (nextSig === prevAiSig && nextDropSig === prevDropSig && blockDiff === 'unchanged') {
      return {
        changed: false,
        needReload: false,
        nextMain: null,
        nextSub: null,
        blockOnlyChanged: false,
        subRootBlocked: false
      };
    }
    this.lastAiFilterMode = cfg.aiCommentFilterMode;
    this.lastAiConfigSig = nextSig;
    this.lastDropFilterSig = nextDropSig;
    this.lastBlocklistSnap = nextBlockSnap;

    const aiOrDropChanged: boolean = nextSig !== prevAiSig || nextDropSig !== prevDropSig;
    const subRootBlocked: boolean = currentSubRoot !== null &&
      HomeFilterEngine.isCommentBlockedByLocalUser(currentSubRoot);

    const needReload: boolean = aiOrDropChanged
      ? shouldReloadCommentsOnFilterChange(
        prevMode, prevDropSig, nextDropSig, currentMain.length, filteredOutCount, loadError, blockDiff
      )
      : (blockDiff === 'removed' || (currentMain.length === 0 && (filteredOutCount > 0 || loadError !== '')));

    if (needReload) {
      return {
        changed: true,
        needReload: true,
        nextMain: null,
        nextSub: null,
        blockOnlyChanged: !aiOrDropChanged,
        subRootBlocked: subRootBlocked
      };
    }

    if (!aiOrDropChanged && blockDiff === 'added_only') {
      const nextMain: CommentItem[] | null = currentMain.length > 0
        ? HomeFilterEngine.filterLocalBlockedComments(currentMain)
        : null;
      const nextSub: CommentItem[] | null = currentSub.length > 0
        ? HomeFilterEngine.filterLocalBlockedComments(currentSub)
        : null;
      return {
        changed: true,
        needReload: false,
        nextMain: nextMain,
        nextSub: nextSub,
        blockOnlyChanged: true,
        subRootBlocked: subRootBlocked
      };
    }

    const nextMain: CommentItem[] | null = currentMain.length > 0
      ? HomeFilterEngine.reapplyCommentFilter(currentMain, ownerMid, false)
      : null;
    const nextSub: CommentItem[] | null = currentSub.length > 0
      ? HomeFilterEngine.reapplyCommentFilter(currentSub, ownerMid, true)
      : null;
    return {
      changed: true,
      needReload: false,
      nextMain: nextMain,
      nextSub: nextSub,
      blockOnlyChanged: false,
      subRootBlocked: subRootBlocked
    };
  }

  scheduleMainAvatarScan(
    list: CommentItem[],
    ownerMid: number,
    getCurrent: () => CommentItem[],
    applyNext: (next: CommentItem[]) => void,
    resetScope: boolean,
    isStillValid?: () => boolean
  ): void {
    AiCommentGuard.scheduleGreyZoneScan(
      this.aiMainScopeKey,
      list,
      ownerMid,
      (rpid: string, newScore: number, newReason: string, mode: string) => {
        if (this.disposed || (isStillValid !== undefined && !isStillValid())) {
          return;
        }
        const next: CommentItem[] | null = AiCommentGuard.applyAvatarHitToList(
          getCurrent(), rpid, newScore, newReason, mode
        );
        if (next !== null) {
          applyNext(next);
        }
      },
      resetScope
    );
  }

  scheduleSubAvatarScan(
    list: CommentItem[],
    ownerMid: number,
    getCurrent: () => CommentItem[],
    applyNext: (next: CommentItem[]) => void,
    resetScope: boolean,
    isStillValid?: () => boolean
  ): void {
    AiCommentGuard.scheduleGreyZoneScan(
      this.aiSubScopeKey,
      list,
      ownerMid,
      (rpid: string, newScore: number, newReason: string, mode: string) => {
        if (this.disposed || (isStillValid !== undefined && !isStillValid())) {
          return;
        }
        const next: CommentItem[] | null = AiCommentGuard.applyAvatarHitToList(
          getCurrent(), rpid, newScore, newReason, mode
        );
        if (next !== null) {
          applyNext(next);
        }
      },
      resetScope,
      true
    );
  }

  blockAiCommentUser(
    c: CommentItem,
    fallbackOid: string,
    fallbackType: number,
    onRemoveMid: (mid: number) => void,
    forceAsk: boolean = false
  ): void {
    if (c.mid <= 0) {
      return;
    }
    const target = resolveCommentDeleteTarget(c, fallbackOid, fallbackType);
    BlockUserCoordinator.requestBlockUser({
      mid: c.mid,
      uname: c.uname,
      reSrc: 15,
      forceAsk: forceAsk,
      localSuccessToast: '已拉黑该用户并移除评论',
      onLocalApplied: () => {
        AiCommentGuard.notifyBlockedMidsInScope(target.oid, target.type, [c.mid]);
        onRemoveMid(c.mid);
      }
    });
  }

  /** Optimistically toggle like on a comment list with automatic rollback on API failure. */
  toggleLikeInList(
    c: CommentItem,
    getList: () => CommentItem[],
    setList: (next: CommentItem[]) => void
  ): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞评论');
      return;
    }
    Haptics.tick();
    const mut: CommentLikeMutation = applyOptimisticCommentLike(getList(), c.rpid);
    if (!mut.found) {
      return;
    }
    setList(mut.list);
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, mut.nextLiked).then((ok: boolean) => {
      if (!ok && !this.disposed) {
        setList(revertOptimisticCommentLike(getList(), c.rpid, mut.prevLiked, mut.prevLikeCount, mut.prevDisliked));
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '点赞失败，请稍后重试');
      }
    });
  }

  /** Optimistically toggle dislike on a comment list with automatic rollback on API failure. */
  toggleDislikeInList(
    c: CommentItem,
    getList: () => CommentItem[],
    setList: (next: CommentItem[]) => void
  ): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可操作评论');
      return;
    }
    Haptics.tick();
    const mut: CommentDislikeMutation = applyOptimisticCommentDislike(getList(), c.rpid);
    if (!mut.found) {
      return;
    }
    setList(mut.list);
    void BiliVideoApi.dislikeComment(c.oid, c.type, c.rpid, mut.nextDisliked).then((ok: boolean) => {
      if (!ok && !this.disposed) {
        setList(revertOptimisticCommentDislike(getList(), c.rpid, mut.prevDisliked, mut.prevLiked, mut.prevLikeCount));
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '操作失败，请稍后重试');
      }
    });
  }

  /** Delete a comment via BiliVideoApi with consistent success/error feedback. */
  deleteComment(
    c: CommentItem,
    fallbackOid: string,
    fallbackType: number,
    onDeleted: () => void
  ): void {
    const target = resolveCommentDeleteTarget(c, fallbackOid, fallbackType);
    if (target.oid === '' || c.rpid === '') {
      return;
    }
    void BiliVideoApi.deleteComment(target.oid, target.type, c.rpid).then((ok: boolean) => {
      if (this.disposed) {
        return;
      }
      if (ok) {
        Haptics.success();
        Toast.ok('已删除评论');
        onDeleted();
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '删除评论失败');
      }
    });
  }

  /** Submit a main comment or sub-reply via BiliVideoApi with consistent login/error handling. */
  postComment(
    oid: string,
    type: number,
    msg: string,
    rootRpid: string,
    parentRpid: string,
    pics: UploadedDynPic[],
    onDone: (ok: boolean) => void,
    atNameToMid?: Record<string, number>
  ): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可发表评论');
      onDone(false);
      return;
    }
    if (oid === '' || (msg === '' && pics.length === 0)) {
      onDone(false);
      return;
    }
    void BiliVideoApi.postComment(oid, type, msg, rootRpid, parentRpid, pics, atNameToMid).then((ok: boolean) => {
      if (this.disposed) {
        return;
      }
      if (ok) {
        Haptics.success();
        Toast.ok(rootRpid !== '' ? '回复已发送' : '评论已发送');
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '发送失败，请稍后重试');
      }
      onDone(ok);
    });
  }
}
