import { Format } from '../../common/Format';
import { CommentItem } from '../../common/Types';

/**
 * Pure comment thread data transformations shared across PlayerPage, StoryCommentSheet,
 * DynamicDetailPage, and ArticleDetailPage.
 *
 * Zero HarmonyOS SDK imports so every invariant is directly verifiable in Node unit tests.
 */

export interface CommentMergeResult {
  merged: CommentItem[];
  added: number;
}

export interface CommentDeleteTarget {
  oid: string;
  type: number;
}

export interface CommentJumpMatch {
  matchedIdx: number;
  matchedSub: CommentItem | null;
}

export interface CommentLikeMutation {
  list: CommentItem[];
  found: boolean;
  nextLiked: boolean;
  prevLiked: boolean;
  prevLikeCount: number;
  prevDisliked: boolean;
}

export interface CommentDislikeMutation {
  list: CommentItem[];
  found: boolean;
  nextDisliked: boolean;
  prevDisliked: boolean;
  prevLiked: boolean;
  prevLikeCount: number;
}

/** Clone a CommentItem while preserving every optional metadata field (AI tags, links, images, dialog ids). */
export function cloneCommentWithUpdates(
  c: CommentItem,
  isLiked: boolean,
  likeCount: number,
  isDisliked: boolean | undefined,
  replyCount: number = c.replyCount
): CommentItem {
  return {
    rpid: c.rpid,
    oid: c.oid,
    type: c.type,
    mid: c.mid,
    uname: c.uname,
    avatar: c.avatar,
    level: c.level,
    content: c.content,
    likeCount: Math.max(0, likeCount),
    replyCount: Math.max(0, replyCount),
    isLiked: isLiked,
    ctime: c.ctime,
    location: c.location,
    isTop: c.isTop,
    isUpOwner: c.isUpOwner,
    subReplies: c.subReplies,
    isGoods: c.isGoods,
    images: c.images,
    jumpLinks: c.jumpLinks,
    isDisliked: isDisliked,
    upLiked: c.upLiked,
    upReplied: c.upReplied,
    sign: c.sign,
    vipStatus: c.vipStatus,
    officialVerify: c.officialVerify,
    aiBotScore: c.aiBotScore,
    aiBotReason: c.aiBotReason,
    aiBotRuleHit: c.aiBotRuleHit,
    rootRpid: c.rootRpid,
    parentRpid: c.parentRpid,
    dialogRpid: c.dialogRpid
  };
}

/** Merge paginated main comments or sub-replies while deduplicating by rpid and preserving order. */
export function mergeUniqueComments(existing: CommentItem[], incoming: CommentItem[]): CommentMergeResult {
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < existing.length; i++) {
    seen.add(existing[i].rpid);
  }
  const merged: CommentItem[] = existing.slice();
  let added: number = 0;
  for (let i = 0; i < incoming.length; i++) {
    const item: CommentItem = incoming[i];
    if (!seen.has(item.rpid)) {
      seen.add(item.rpid);
      merged.push(item);
      added += 1;
    }
  }
  return { merged, added };
}

/** Apply an optimistic like toggle to a comment list (also clears dislike when liking). */
export function applyOptimisticCommentLike(list: CommentItem[], rpid: string): CommentLikeMutation {
  for (let i = 0; i < list.length; i++) {
    const cur: CommentItem = list[i];
    if (cur.rpid === rpid) {
      const nextLiked: boolean = !cur.isLiked;
      const nextCount: number = Math.max(0, cur.likeCount + (nextLiked ? 1 : -1));
      const nextDisliked: boolean | undefined = nextLiked ? false : cur.isDisliked;
      const nextList: CommentItem[] = list.slice();
      nextList[i] = cloneCommentWithUpdates(cur, nextLiked, nextCount, nextDisliked);
      return {
        list: nextList,
        found: true,
        nextLiked: nextLiked,
        prevLiked: cur.isLiked,
        prevLikeCount: cur.likeCount,
        prevDisliked: cur.isDisliked === true
      };
    }
  }
  return {
    list: list,
    found: false,
    nextLiked: false,
    prevLiked: false,
    prevLikeCount: 0,
    prevDisliked: false
  };
}

/** Revert a failed optimistic like toggle back to its prior snapshot. */
export function revertOptimisticCommentLike(
  list: CommentItem[],
  rpid: string,
  prevLiked: boolean,
  prevLikeCount: number,
  prevDisliked: boolean
): CommentItem[] {
  for (let i = 0; i < list.length; i++) {
    const cur: CommentItem = list[i];
    if (cur.rpid === rpid) {
      const nextList: CommentItem[] = list.slice();
      nextList[i] = cloneCommentWithUpdates(cur, prevLiked, prevLikeCount, prevDisliked);
      return nextList;
    }
  }
  return list;
}

/** Apply an optimistic dislike toggle (also clears like & decrements likeCount when disliking). */
export function applyOptimisticCommentDislike(list: CommentItem[], rpid: string): CommentDislikeMutation {
  for (let i = 0; i < list.length; i++) {
    const cur: CommentItem = list[i];
    if (cur.rpid === rpid) {
      const prevDisliked: boolean = cur.isDisliked === true;
      const nextDisliked: boolean = !prevDisliked;
      const nextLiked: boolean = nextDisliked ? false : cur.isLiked;
      const nextCount: number = (nextDisliked && cur.isLiked) ? Math.max(0, cur.likeCount - 1) : cur.likeCount;
      const nextList: CommentItem[] = list.slice();
      nextList[i] = cloneCommentWithUpdates(cur, nextLiked, nextCount, nextDisliked);
      return {
        list: nextList,
        found: true,
        nextDisliked: nextDisliked,
        prevDisliked: prevDisliked,
        prevLiked: cur.isLiked,
        prevLikeCount: cur.likeCount
      };
    }
  }
  return {
    list: list,
    found: false,
    nextDisliked: false,
    prevDisliked: false,
    prevLiked: false,
    prevLikeCount: 0
  };
}

/** Revert a failed optimistic dislike toggle back to its prior snapshot. */
export function revertOptimisticCommentDislike(
  list: CommentItem[],
  rpid: string,
  prevDisliked: boolean,
  prevLiked: boolean,
  prevLikeCount: number
): CommentItem[] {
  for (let i = 0; i < list.length; i++) {
    const cur: CommentItem = list[i];
    if (cur.rpid === rpid) {
      const nextList: CommentItem[] = list.slice();
      nextList[i] = cloneCommentWithUpdates(cur, prevLiked, prevLikeCount, prevDisliked);
      return nextList;
    }
  }
  return list;
}

/** Remove a comment with matching rpid from a list immutably. */
export function removeCommentByRpid(list: CommentItem[], rpid: string): CommentItem[] {
  const out: CommentItem[] = [];
  for (let i = 0; i < list.length; i++) {
    if (list[i].rpid !== rpid) {
      out.push(list[i]);
    }
  }
  return out;
}

/** Decrement replyCount on a root comment after one of its sub-replies is deleted. */
export function decrementSubReplyCount(list: CommentItem[], rootRpid: string): CommentItem[] {
  for (let i = 0; i < list.length; i++) {
    const cur: CommentItem = list[i];
    if (cur.rpid === rootRpid) {
      const nextList: CommentItem[] = list.slice();
      nextList[i] = cloneCommentWithUpdates(cur, cur.isLiked, cur.likeCount, cur.isDisliked, Math.max(0, cur.replyCount - 1));
      return nextList;
    }
  }
  return list;
}

/** Prepend a comment to the head of a list only if its rpid is not already present. */
export function prependCommentIfMissing(list: CommentItem[], item: CommentItem): CommentItem[] {
  for (let i = 0; i < list.length; i++) {
    if (list[i].rpid === item.rpid) {
      return list;
    }
  }
  return [item].concat(list);
}

/** Build the final sub-reply message text, automatically prefixing `回复 @uname : ` when targeting a non-root reply. */
export function formatSubReplyContent(draft: string, replyTarget: CommentItem | null): string {
  const trimmed: string = draft.trim();
  if (trimmed === '' || replyTarget === null || replyTarget.uname === '') {
    return trimmed;
  }
  return '回复 @' + replyTarget.uname + ' :' + trimmed;
}

/** Resolve the authoritative (oid, type) pair for deleting a comment. */
export function resolveCommentDeleteTarget(
  c: CommentItem,
  fallbackOid: string,
  fallbackType: number
): CommentDeleteTarget {
  const oid: string = c.oid !== '' ? c.oid : fallbackOid;
  const type: number = c.type > 0 ? c.type : (fallbackType > 0 ? fallbackType : 1);
  return { oid, type };
}

/** Determine whether a comment was authored by the content owner (UP). */
export function isCommentByOwner(c: CommentItem, ownerMid: number): boolean {
  if (c.isUpOwner) {
    return true;
  }
  return ownerMid > 0 && c.mid > 0 && c.mid === ownerMid;
}

/** Determine whether the content owner has replied under a top-level comment. */
export function hasOwnerReplied(c: CommentItem, ownerMid: number): boolean {
  if (c.upReplied === true) {
    return true;
  }
  for (let i = 0; i < c.subReplies.length; i++) {
    if (isCommentByOwner(c.subReplies[i], ownerMid)) {
      return true;
    }
  }
  return false;
}

/** Match a deep-link comment jump target within loaded sub-replies. */
export function resolveCommentJumpMatch(
  replies: CommentItem[],
  rootRpid: string,
  targetRpid: string
): CommentJumpMatch {
  if (targetRpid === '' || targetRpid === rootRpid) {
    return { matchedIdx: -1, matchedSub: null };
  }
  for (let i = 0; i < replies.length; i++) {
    if (replies[i].rpid === targetRpid) {
      return { matchedIdx: i, matchedSub: replies[i] };
    }
  }
  return { matchedIdx: -1, matchedSub: null };
}

/** Toggle a key in an immutable string array (used for comment expand/collapse). */
export function toggleIdInList(ids: string[], key: string): string[] {
  const idx: number = ids.indexOf(key);
  const next: string[] = ids.slice();
  if (idx >= 0) {
    next.splice(idx, 1);
  } else {
    next.push(key);
  }
  return next;
}

/** Append a key to an immutable string array only if not already present (used for unfolding AI comments). */
export function appendUniqueId(ids: string[], key: string): string[] {
  if (ids.indexOf(key) >= 0) {
    return ids;
  }
  return ids.concat([key]);
}

/** Check whether a comment text exceeds the collapsed display threshold. */
export function isLongCommentText(content: string): boolean {
  if (content.length > 135) {
    return true;
  }
  let lines: number = 1;
  for (let i = 0; i < content.length; i++) {
    if (content.charCodeAt(i) === 10) {
      lines += 1;
      if (lines > 5) {
        return true;
      }
    }
  }
  return false;
}

/** Format comment drawer header title with server total priority over loaded count. */
export function formatCommentHeaderTitle(serverTotal: number, loadedCount: number): string {
  if (serverTotal > 0) {
    return '评论 ' + Format.count(serverTotal);
  }
  if (loadedCount > 0) {
    return '评论 ' + String(loadedCount);
  }
  return '评论 ';
}

/** Decide whether a comment filter preference change requires a fresh network reload instead of local refilter. */
export function shouldReloadCommentsOnFilterChange(
  prevMode: string,
  prevDropSig: string,
  nextDropSig: string,
  loadedCount: number,
  filteredOutCount: number,
  loadError: string
): boolean {
  return prevMode === 'hide' ||
    prevDropSig !== nextDropSig ||
    (loadedCount === 0 && (filteredOutCount > 0 || loadError !== ''));
}
