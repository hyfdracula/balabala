import { Haptics } from '../../common/Haptics';
import { Toast } from '../../common/Toast';
import { CommentItem, UploadedDynPic } from '../../common/Types';
import { BiliVideoApi } from '../api/BiliVideoApi';
import { AiCommentGuard } from '../filter/AiCommentGuard';
import { HomeFilterEngine } from '../filter/HomeFilterEngine';
import { BiliHttp } from '../net/BiliHttp';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';
import {
  applyOptimisticCommentDislike,
  applyOptimisticCommentLike,
  CommentDislikeMutation,
  CommentLikeMutation,
  resolveCommentDeleteTarget,
  revertOptimisticCommentDislike,
  revertOptimisticCommentLike,
  shouldReloadCommentsOnFilterChange
} from './CommentThreadHelpers';

export interface CommentAiSyncResult {
  changed: boolean;
  needReload: boolean;
  nextMain: CommentItem[] | null;
  nextSub: CommentItem[] | null;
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
  private disposed: boolean = false;

  constructor(scopePrefix: string) {
    const stamp: string = String(Date.now()) + '_' + String(Math.floor(Math.random() * 10000));
    this.aiMainScopeKey = scopePrefix + '_main_' + stamp;
    this.aiSubScopeKey = scopePrefix + '_sub_' + stamp;
    const cfg: AppSettings = PrefsStore.settings();
    this.lastAiFilterMode = cfg.aiCommentFilterMode;
    this.lastAiConfigSig = AiCommentGuard.configSignature(cfg);
    this.lastDropFilterSig = AiCommentGuard.dropFilterSignature(cfg);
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
    this.invalidateAllScopes();
  }

  /**
   * Synchronize AI comment guard and drop-filter preferences.
   * Returns `changed=false` when settings are unchanged, `needReload=true` when the caller must
   * re-fetch from network (e.g. leaving 'hide' mode or changing hard-drop keywords), or locally
   * refiltered arrays otherwise.
   */
  syncAiFilterPrefs(
    ownerMid: number,
    currentMain: CommentItem[],
    currentSub: CommentItem[],
    filteredOutCount: number = 0,
    loadError: string = ''
  ): CommentAiSyncResult {
    const cfg: AppSettings = PrefsStore.settings();
    const prevMode: string = this.lastAiFilterMode;
    const prevDropSig: string = this.lastDropFilterSig;
    const nextSig: string = AiCommentGuard.configSignature(cfg);
    const nextDropSig: string = AiCommentGuard.dropFilterSignature(cfg);
    if (nextSig === this.lastAiConfigSig && nextDropSig === prevDropSig) {
      return { changed: false, needReload: false, nextMain: null, nextSub: null };
    }
    this.lastAiFilterMode = cfg.aiCommentFilterMode;
    this.lastAiConfigSig = nextSig;
    this.lastDropFilterSig = nextDropSig;

    if (shouldReloadCommentsOnFilterChange(
      prevMode, prevDropSig, nextDropSig, currentMain.length, filteredOutCount, loadError
    )) {
      return { changed: true, needReload: true, nextMain: null, nextSub: null };
    }
    const nextMain: CommentItem[] | null = currentMain.length > 0
      ? HomeFilterEngine.reapplyCommentFilter(currentMain, ownerMid, false)
      : null;
    const nextSub: CommentItem[] | null = currentSub.length > 0
      ? HomeFilterEngine.reapplyCommentFilter(currentSub, ownerMid, true)
      : null;
    return { changed: true, needReload: false, nextMain: nextMain, nextSub: nextSub };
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
    onRemoveMid: (mid: number) => void
  ): void {
    if (c.mid <= 0) {
      return;
    }
    PrefsStore.addLocalBlockedUp(c.mid, c.uname);
    const target = resolveCommentDeleteTarget(c, fallbackOid, fallbackType);
    AiCommentGuard.notifyBlockedMidsInScope(target.oid, target.type, [c.mid]);
    onRemoveMid(c.mid);
    Toast.ok('已拉黑该用户并移除评论');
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
    onDone: (ok: boolean) => void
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
    void BiliVideoApi.postComment(oid, type, msg, rootRpid, parentRpid, pics).then((ok: boolean) => {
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
