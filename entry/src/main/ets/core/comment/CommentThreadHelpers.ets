import { computeVariableViewportWindow, ViewportWindowSlice } from '../../common/ArrayDataSource';
import { Format } from '../../common/Format';
import { CommentItem, UpSpaceRouteParam } from '../../common/Types';
import { isChargedComment } from './ChargedCommentRules';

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
    isCharged: c.isCharged,
    chargedDesc: c.chargedDesc,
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

/**
 * Prepend earlier chronological sub-replies ahead of an anchored window while deduplicating by rpid
 * and preserving the server chronological order of newly prepended items.
 */
export function prependUniqueComments(existing: CommentItem[], earlier: CommentItem[]): CommentMergeResult {
  const seenExisting: Set<string> = new Set<string>();
  for (let i = 0; i < existing.length; i++) {
    seenExisting.add(existing[i].rpid);
  }
  const fresh: CommentItem[] = [];
  const seenEarlier: Set<string> = new Set<string>();
  for (let i = 0; i < earlier.length; i++) {
    const item: CommentItem = earlier[i];
    if (!seenExisting.has(item.rpid) && !seenEarlier.has(item.rpid)) {
      seenEarlier.add(item.rpid);
      fresh.push(item);
    }
  }
  if (fresh.length === 0) {
    return { merged: existing, added: 0 };
  }
  return { merged: fresh.concat(existing), added: fresh.length };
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

/**
 * 计算目标楼中楼子回复在 `List` 容器中的精确滚动索引：
 * - 严格计入可选顶部「楼主原评论块」（`showRootBlock`）与可选「查看更早回复」横条（`showLoadPrevBar`），
 *   避免关闭「评论详情显示楼主原评论」开关或处于中段锚定态时发生 1~2 位错位；
 * - 未命中目标或目标为根评论自身时返回 -1。
 */
export function computeSubReplyTargetListIndex(
  replies: CommentItem[],
  rootRpid: string,
  targetRpid: string,
  showRootBlock: boolean,
  showLoadPrevBar: boolean = false
): number {
  const match: CommentJumpMatch = resolveCommentJumpMatch(replies, rootRpid, targetRpid);
  if (match.matchedIdx < 0) {
    return -1;
  }
  const leading: number = (showRootBlock ? 1 : 0) + (showLoadPrevBar ? 1 : 0);
  return leading + match.matchedIdx;
}

/**
 * 解析点击外层楼中楼摘要子回复进入锚定定位时应采用的楼中楼排序模式：
 * - B 站 `/x/v2/reply/detail?rpid=...` 与 gRPC `DetailList(rpid=...)` 仅在 `mode=2`（时间正序/默认）
 *   下生效锚定窗口，在热度（`mode=3`）与倒序尾页模式下服务端会忽略 `rpid`；
 * - 因此若用户默认排序本身为「按时间升序」则保留 `SUB_REPLY_SORT_TIME_ASC`，其余回退 `SUB_REPLY_SORT_DEFAULT`，
 *   确保排序胶囊高亮与列表实际顺序一致且目标回复必然命中锚定窗口。
 */
export function resolveAnchoredSubReplySort(storedMode: number, subReplyTimeAsc: boolean): number {
  const baseSort: number = resolveEffectiveSubReplySort(storedMode, subReplyTimeAsc);
  if (baseSort === SUB_REPLY_SORT_TIME_ASC) {
    return SUB_REPLY_SORT_TIME_ASC;
  }
  return SUB_REPLY_SORT_DEFAULT;
}

/** 计算锚定定位结果到达后应延迟多少毫秒再调用 `scrollToIndex`，兼顾抽屉首帧挂载与已有面板即时跳转。 */
export function computeSubReplyScrollDelayMs(wasSheetOpen: boolean, openedAtMs: number, nowMs: number): number {
  if (wasSheetOpen) {
    return 60;
  }
  const elapsed: number = Math.max(0, nowMs - openedAtMs);
  return Math.max(80, 180 - elapsed);
}

/**
 * Ensure all LazyForEach row keys in a batch are strictly unique without altering already-unique keys,
 * preventing ArkUI `AceLazyForEach: Use repeat key` warnings and broken item recycling.
 */
export function deduplicateRowKeys(rawKeys: string[]): string[] {
  const seen: Map<string, number> = new Map<string, number>();
  const out: string[] = new Array<string>(rawKeys.length);
  for (let i = 0; i < rawKeys.length; i++) {
    const base: string = rawKeys[i] !== '' ? rawKeys[i] : ('row_' + String(i));
    const count: number = seen.get(base) ?? 0;
    seen.set(base, count + 1);
    out[i] = count === 0 ? base : (base + '_d' + String(count));
  }
  return out;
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

export const COMMENT_FOLD_LINES_DEFAULT: number = 6;
export const COMMENT_FOLD_CHARS_PER_LINE_DEFAULT: number = 20;

export interface CommentFoldDecision {
  shouldFold: boolean;
  maxLines: number;
  showToggle: boolean;
}

/** Normalize persisted comment fold lines setting (0 = off, otherwise clamped to [1, 20]). */
export function normalizeCommentFoldLines(raw: number): number {
  if (!Number.isFinite(raw)) {
    return COMMENT_FOLD_LINES_DEFAULT;
  }
  const n: number = Math.floor(raw);
  if (n <= 0) {
    return 0;
  }
  return Math.min(20, n);
}

/**
 * Estimate full-width character capacity per line from available comment text width.
 * Applies a 0.90 wrap efficiency factor so CJK punctuation and word-wrap slack do not under-estimate lines.
 */
export function estimateCommentCharsPerLine(textAreaWidthVp: number, fontSizeFp: number = 14): number {
  const safeFont: number = Number.isFinite(fontSizeFp) && fontSizeFp > 0 ? fontSizeFp : 14;
  if (!Number.isFinite(textAreaWidthVp) || textAreaWidthVp <= 0) {
    return COMMENT_FOLD_CHARS_PER_LINE_DEFAULT;
  }
  const rawCap: number = Math.floor((textAreaWidthVp / safeFont) * 0.90);
  return Math.max(14, Math.min(48, rawCap));
}

/**
 * Estimate visual rendered line count of a comment body for folding checks:
 * - Normalizes CRLF/CR to LF and accumulates wrapped lines per paragraph;
 * - Counts Bilibili `[emote]` inline tokens by icon width (~1.55 CJK widths) instead of raw bracket string length;
 * - Counts UTF-16 surrogate pairs and BMP symbol/emoji ranges (`0x2600..0x27BF`) by graphic width (~1.15),
 *   skipping variation selectors (`0xFE0E`/`0xFE0F`) and ZWJ (`0x200D`);
 * - Counts ASCII half-width chars as ~0.55 and full-width/CJK chars as 1.0.
 */
export function estimateCommentVisualLines(content: string, charsPerLine: number = COMMENT_FOLD_CHARS_PER_LINE_DEFAULT): number {
  if (content === '') {
    return 0;
  }
  const safeCap: number = Number.isFinite(charsPerLine) && charsPerLine >= 8
    ? charsPerLine
    : COMMENT_FOLD_CHARS_PER_LINE_DEFAULT;
  const normalized: string = content.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
  const paras: string[] = normalized.split('\n');
  let totalLines: number = 0;
  for (let p = 0; p < paras.length; p++) {
    const line: string = paras[p];
    if (line.length === 0) {
      totalLines += 1;
      continue;
    }
    let widthUnits: number = 0;
    let i: number = 0;
    while (i < line.length) {
      const ch: number = line.charCodeAt(i);
      if (ch === 91) {
        const closeIdx: number = line.indexOf(']', i + 1);
        if (closeIdx > i + 1 && closeIdx - i <= 24) {
          const inner: string = line.substring(i + 1, closeIdx);
          if (inner.indexOf('[') < 0 && inner.indexOf(' ') < 0 && inner.indexOf('\t') < 0) {
            widthUnits += 1.55;
            i = closeIdx + 1;
            continue;
          }
        }
      }
      if (ch >= 0xD800 && ch <= 0xDBFF && i + 1 < line.length) {
        const low: number = line.charCodeAt(i + 1);
        if (low >= 0xDC00 && low <= 0xDFFF) {
          widthUnits += 1.15;
          i += 2;
          continue;
        }
      }
      if (ch === 0xFE0F || ch === 0xFE0E || ch === 0x200D) {
        i += 1;
        continue;
      }
      if (ch >= 0x2600 && ch <= 0x27BF) {
        widthUnits += 1.15;
        i += 1;
        continue;
      }
      widthUnits += ch <= 0x007F ? 0.55 : 1.0;
      i += 1;
    }
    totalLines += Math.max(1, Math.ceil(widthUnits / safeCap));
  }
  return totalLines;
}

/**
 * Resolve comment fold state for a given configured line limit, expanded flag, and line width capacity.
 */
export function resolveCommentFoldDecision(
  content: string,
  foldLinesRaw: number,
  expanded: boolean,
  charsPerLine: number = COMMENT_FOLD_CHARS_PER_LINE_DEFAULT
): CommentFoldDecision {
  const foldLines: number = normalizeCommentFoldLines(foldLinesRaw);
  if (foldLines <= 0) {
    return { shouldFold: false, maxLines: 0, showToggle: false };
  }
  const overflow: boolean = estimateCommentVisualLines(content, charsPerLine) > foldLines;
  const shouldFold: boolean = overflow && !expanded;
  return {
    shouldFold: shouldFold,
    maxLines: shouldFold ? foldLines : 0,
    showToggle: overflow
  };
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

export interface BlockedUserEntryLike {
  mid: number;
  name: string;
}

export interface LocalBlocklistSnapshot {
  mids: number[];
  names: string[];
  sig: string;
}

export type LocalBlocklistDiff = 'unchanged' | 'added_only' | 'removed';

/**
 * 构建规范化的本地黑名单快照（同时涵盖 `homeFilter.blockedUps` 与遗留 `blocked_mids`）：
 * - 对正整数 `mid` 与仅按昵称屏蔽条目（`mid <= 0`）去重并稳定排序；
 * - 供评论线程控制器区分「仅新增拉黑（原地零闪烁移除、不丢滚动位）」与「解除拉黑（需重载恢复）」。
 */
export function buildLocalBlocklistSnapshot(
  blockedUps: BlockedUserEntryLike[],
  legacyBlockedMids: number[]
): LocalBlocklistSnapshot {
  const midSet: Set<number> = new Set<number>();
  for (let i = 0; i < legacyBlockedMids.length; i++) {
    const m: number = Number(legacyBlockedMids[i]);
    if (Number.isFinite(m) && m > 0) {
      midSet.add(Math.floor(m));
    }
  }
  const nameSet: Set<string> = new Set<string>();
  for (let i = 0; i < blockedUps.length; i++) {
    const entry: BlockedUserEntryLike = blockedUps[i];
    const m: number = Number(entry.mid);
    if (Number.isFinite(m) && m > 0) {
      midSet.add(Math.floor(m));
    } else {
      const nm: string = (entry.name ?? '').trim().toLowerCase();
      if (nm !== '') {
        nameSet.add(nm);
      }
    }
  }
  const mids: number[] = Array.from(midSet).sort((a: number, b: number) => a - b);
  const names: string[] = Array.from(nameSet).sort();
  return {
    mids: mids,
    names: names,
    sig: mids.join(',') + '#' + names.join('\u0002')
  };
}

/** 比较前后两次本地黑名单快照的变更方向：无变化 / 单调新增 / 存在移除（解除拉黑）。 */
export function diffLocalBlocklistSnapshots(
  prev: LocalBlocklistSnapshot,
  next: LocalBlocklistSnapshot
): LocalBlocklistDiff {
  if (prev.sig === next.sig) {
    return 'unchanged';
  }
  const nextMidSet: Set<number> = new Set<number>(next.mids);
  for (let i = 0; i < prev.mids.length; i++) {
    if (!nextMidSet.has(prev.mids[i])) {
      return 'removed';
    }
  }
  const nextNameSet: Set<string> = new Set<string>(next.names);
  for (let i = 0; i < prev.names.length; i++) {
    if (!nextNameSet.has(prev.names[i])) {
      return 'removed';
    }
  }
  return 'added_only';
}

/** Decide whether a comment filter preference change requires a fresh network reload instead of local refilter. */
export function shouldReloadCommentsOnFilterChange(
  prevMode: string,
  prevDropSig: string,
  nextDropSig: string,
  loadedCount: number,
  filteredOutCount: number,
  loadError: string,
  blocklistDiff: LocalBlocklistDiff = 'unchanged'
): boolean {
  return prevMode === 'hide' ||
    prevDropSig !== nextDropSig ||
    blocklistDiff === 'removed' ||
    (loadedCount === 0 && (filteredOutCount > 0 || loadError !== ''));
}

// ============================================================================
// Sub-Reply (楼中楼) Sort Policy, Reverse-Pagination & Load-More Pure Helpers
// ============================================================================

/** 楼中楼排序模式常量（与 AppSettings.subReplySortMode 及 BiliCommentApi 统一） */
export const SUB_REPLY_SORT_DEFAULT: number = 0;   // 跟随默认（B 站原生顺序）
export const SUB_REPLY_SORT_TIME_ASC: number = 1;  // 按时间升序（最早回复置顶）
export const SUB_REPLY_SORT_TIME_DESC: number = 2; // 按时间降序（最新回复在前，保留历史值 2 语义）
export const SUB_REPLY_SORT_HOT: number = 3;       // 按热度优先（高赞回复在前）

export const MAX_CONSECUTIVE_EMPTY_SUB_PAGES: number = 2;

export interface SubReplyReversePagePlan {
  totalPages: number;
  targetPn: number;
  hasMore: boolean;
}

export interface SubReplyLoadMoreOutcome {
  merged: CommentItem[];
  added: number;
  advancePage: boolean;
  hasMore: boolean;
  nextEmptyStreak: number;
}

export interface SubReplyLoadPrevOutcome {
  merged: CommentItem[];
  added: number;
  hasPrev: boolean;
  nextEmptyStreak: number;
}

interface IndexedSubReply {
  item: CommentItem;
  index: number;
}

/** 将存储或外部传入的楼中楼排序模式归一化至合法枚举（0 | 1 | 2 | 3）。 */
export function normalizeSubReplySortMode(raw: number | undefined | null): number {
  if (raw === SUB_REPLY_SORT_TIME_ASC ||
    raw === SUB_REPLY_SORT_TIME_DESC ||
    raw === SUB_REPLY_SORT_HOT) {
    return raw;
  }
  return SUB_REPLY_SORT_DEFAULT;
}

/** 根据「按时间升序」设置开关解析用户点击「按时间」时默认进入的方向（默认关闭 -> 降序最新在前）。 */
export function resolvePreferredSubReplyTimeSort(subReplyTimeAsc: boolean): number {
  return subReplyTimeAsc ? SUB_REPLY_SORT_TIME_ASC : SUB_REPLY_SORT_TIME_DESC;
}

/**
 * 解析当前生效的楼中楼排序模式：
 * - 面板显式传入 `explicitOverride` 时直接以面板选择为准；
 * - 否则按全局 `subReplySortMode` + `subReplyTimeAsc` 结算（历史 `subReplySortMode === 2` 在开启升序开关时自动切为 `1`）。
 */
export function resolveEffectiveSubReplySort(
  storedMode: number,
  subReplyTimeAsc: boolean,
  explicitOverride?: number
): number {
  if (explicitOverride !== undefined) {
    return normalizeSubReplySortMode(explicitOverride);
  }
  const norm: number = normalizeSubReplySortMode(storedMode);
  if (norm === SUB_REPLY_SORT_HOT) {
    return SUB_REPLY_SORT_HOT;
  }
  if (norm === SUB_REPLY_SORT_TIME_ASC) {
    return SUB_REPLY_SORT_TIME_ASC;
  }
  if (norm === SUB_REPLY_SORT_TIME_DESC) {
    return subReplyTimeAsc ? SUB_REPLY_SORT_TIME_ASC : SUB_REPLY_SORT_TIME_DESC;
  }
  return SUB_REPLY_SORT_DEFAULT;
}

/**
 * 楼中楼面板内点击「按时间」按钮时的状态迁移：
 * - 当前非时间排序（默认/按热度）时：按 `subReplyTimeAsc` 开关进入默认时间方向（关=最新降序，开=最早升序）；
 * - 当前已是时间排序时：在升序（最早置顶）与降序（最新在前）之间即时翻转。
 */
export function toggleSubReplyTimeSort(currentMode: number, subReplyTimeAsc: boolean): number {
  if (currentMode === SUB_REPLY_SORT_TIME_DESC) {
    return SUB_REPLY_SORT_TIME_ASC;
  }
  if (currentMode === SUB_REPLY_SORT_TIME_ASC) {
    return SUB_REPLY_SORT_TIME_DESC;
  }
  return resolvePreferredSubReplyTimeSort(subReplyTimeAsc);
}

/** 对楼中楼单页回复进行稳定本地排序（不修改原数组）。 */
export function sortSubRepliesLocal(items: CommentItem[], effectiveSort: number): CommentItem[] {
  if (items.length <= 1 || effectiveSort === SUB_REPLY_SORT_DEFAULT) {
    return items.slice();
  }
  const wrapped: IndexedSubReply[] = [];
  for (let i = 0; i < items.length; i++) {
    wrapped.push({ item: items[i], index: i });
  }
  if (effectiveSort === SUB_REPLY_SORT_HOT) {
    wrapped.sort((a: IndexedSubReply, b: IndexedSubReply) => {
      if (b.item.likeCount !== a.item.likeCount) {
        return b.item.likeCount - a.item.likeCount;
      }
      if (a.item.ctime !== b.item.ctime) {
        return a.item.ctime - b.item.ctime;
      }
      return a.index - b.index;
    });
  } else if (effectiveSort === SUB_REPLY_SORT_TIME_DESC) {
    wrapped.sort((a: IndexedSubReply, b: IndexedSubReply) => {
      if (b.item.ctime !== a.item.ctime) {
        return b.item.ctime - a.item.ctime;
      }
      return b.index - a.index;
    });
  } else if (effectiveSort === SUB_REPLY_SORT_TIME_ASC) {
    wrapped.sort((a: IndexedSubReply, b: IndexedSubReply) => {
      if (a.item.ctime !== b.item.ctime) {
        return a.item.ctime - b.item.ctime;
      }
      return a.index - b.index;
    });
  }
  const out: CommentItem[] = [];
  for (let i = 0; i < wrapped.length; i++) {
    out.push(wrapped[i].item);
  }
  return out;
}

/**
 * 计算按时间降序（最新在前）逆序翻页计划：
 * B 站 `/x/v2/reply/reply` 服务端恒按时间正序分页（`pn=1` 最早、`pn=totalPages` 最新），
 * 因此降序第 `uiPage` 页需从尾页倒数拉取 `targetPn = totalPages - uiPage + 1`。
 */
export function computeReverseSubReplyPagePlan(
  totalCount: number,
  pageSize: number,
  uiPage: number
): SubReplyReversePagePlan {
  const safeSize: number = Math.max(1, Math.floor(pageSize));
  const safePage: number = Math.max(1, Math.floor(uiPage));
  const safeTotal: number = Math.max(0, Math.floor(totalCount));
  const totalPages: number = Math.max(1, Math.ceil(safeTotal / safeSize));
  const targetPn: number = totalPages - safePage + 1;
  if (targetPn < 1) {
    return { totalPages: totalPages, targetPn: 0, hasMore: false };
  }
  return {
    totalPages: totalPages,
    targetPn: targetPn,
    hasMore: targetPn > 1
  };
}

/**
 * 结算楼中楼翻页合并与 `hasMore`：
 * - 正常新增元素时重置空页计数，以服务端游标 `apiHasMore` 为准；
 * - 若整页被屏蔽词/大肥鱼隐藏过滤成 0 条（或全部重复），但服务端游标明确 `apiHasMore === true`，
 *   在连续空页上限内允许推进页码继续翻页，避免提前假性断页，同时防止无限空翻。
 */
export function resolveSubReplyLoadMoreOutcome(
  existing: CommentItem[],
  fetched: CommentItem[],
  apiHasMore: boolean,
  prevEmptyStreak: number = 0,
  maxEmptyStreak: number = MAX_CONSECUTIVE_EMPTY_SUB_PAGES
): SubReplyLoadMoreOutcome {
  if (fetched.length > 0) {
    const mergedRes: CommentMergeResult = mergeUniqueComments(existing, fetched);
    if (mergedRes.added > 0) {
      return {
        merged: mergedRes.merged,
        added: mergedRes.added,
        advancePage: true,
        hasMore: apiHasMore,
        nextEmptyStreak: 0
      };
    }
  }
  const safeMax: number = Math.max(1, Math.floor(maxEmptyStreak));
  const nextStreak: number = Math.max(0, Math.floor(prevEmptyStreak)) + 1;
  if (apiHasMore && nextStreak <= safeMax) {
    return {
      merged: existing,
      added: 0,
      advancePage: true,
      hasMore: true,
      nextEmptyStreak: nextStreak
    };
  }
  return {
    merged: existing,
    added: 0,
    advancePage: false,
    hasMore: false,
    nextEmptyStreak: nextStreak
  };
}

/**
 * 结算锚定楼中楼向上回拉「更早回复」的单次结果：
 * - 按时间正序去重前插至当前列表头部；
 * - 若整页被本地屏蔽/大肥鱼隐藏过滤为 0 条但服务端仍标明 `apiHasPrev === true`，
 *   在连续空页上限内保留 `hasPrev = true` 允许继续向前翻找，防止误断。
 */
export function resolveSubReplyLoadPrevOutcome(
  existing: CommentItem[],
  fetched: CommentItem[],
  apiHasPrev: boolean,
  prevEmptyStreak: number = 0,
  maxEmptyStreak: number = MAX_CONSECUTIVE_EMPTY_SUB_PAGES
): SubReplyLoadPrevOutcome {
  if (fetched.length > 0) {
    const prepended: CommentMergeResult = prependUniqueComments(existing, fetched);
    if (prepended.added > 0) {
      return {
        merged: prepended.merged,
        added: prepended.added,
        hasPrev: apiHasPrev,
        nextEmptyStreak: 0
      };
    }
  }
  const safeMax: number = Math.max(1, Math.floor(maxEmptyStreak));
  const nextStreak: number = Math.max(0, Math.floor(prevEmptyStreak)) + 1;
  if (apiHasPrev && nextStreak <= safeMax) {
    return {
      merged: existing,
      added: 0,
      hasPrev: true,
      nextEmptyStreak: nextStreak
    };
  }
  return {
    merged: existing,
    added: 0,
    hasPrev: false,
    nextEmptyStreak: nextStreak
  };
}

/** 发完楼中楼回复后合并首屏刷新结果：若刚发送的评论因索引延迟或升序位于尾页未出现在首屏，仍置顶即时回显。 */
export function resolveSubReplyPostedRefreshList(
  fetched: CommentItem[],
  fallbackExisting: CommentItem[],
  posted: CommentItem | null
): CommentItem[] {
  let nextList: CommentItem[] = fetched.length > 0 ? fetched.slice() : fallbackExisting.slice();
  if (posted !== null && posted.rpid !== '') {
    nextList = prependCommentIfMissing(nextList, posted);
  }
  return nextList;
}

export interface SubReplyPostedInsertResult {
  list: CommentItem[];
  insertedIndex: number;
  targetIndex: number;
  inserted: boolean;
  anchoredToTarget: boolean;
}

export type SubReplyPostRefreshMode = 'in_place' | 'refetch_first_page' | 'keep_existing';

export interface SubReplyPostRefreshDecision {
  mode: SubReplyPostRefreshMode;
  nextList: CommentItem[];
  insertedIndex: number;
  targetIndex: number;
  anchoredToTarget: boolean;
  preservePosition: boolean;
}

/** 克隆评论并覆写 UP 主归属标记（用于 `/x/v2/reply/add` 回包省略 UP 身份时的本地补齐）。 */
export function cloneCommentWithOwnerFlag(c: CommentItem, isUpOwner: boolean): CommentItem {
  if (c.isUpOwner === isUpOwner) {
    return c;
  }
  return {
    rpid: c.rpid,
    oid: c.oid,
    type: c.type,
    mid: c.mid,
    uname: c.uname,
    avatar: c.avatar,
    level: c.level,
    content: c.content,
    likeCount: c.likeCount,
    replyCount: c.replyCount,
    isLiked: c.isLiked,
    isDisliked: c.isDisliked,
    ctime: c.ctime,
    location: c.location,
    isTop: c.isTop,
    isUpOwner: isUpOwner,
    subReplies: c.subReplies,
    isGoods: c.isGoods,
    images: c.images,
    jumpLinks: c.jumpLinks,
    upLiked: c.upLiked,
    upReplied: c.upReplied,
    isCharged: c.isCharged,
    chargedDesc: c.chargedDesc,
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

/** 判断刚发出的评论作者是否属于当前稿件/动态 UP 主或联合投稿成员。 */
export function isPostedCommentByOwner(
  posted: CommentItem | null,
  fallbackUpMid: number,
  extraUpMids?: number[]
): boolean {
  if (posted === null) {
    return false;
  }
  if (posted.isUpOwner) {
    return true;
  }
  if (posted.mid <= 0) {
    return false;
  }
  if (fallbackUpMid > 0 && posted.mid === fallbackUpMid) {
    return true;
  }
  if (extraUpMids !== undefined) {
    for (let i = 0; i < extraUpMids.length; i++) {
      if (extraUpMids[i] > 0 && extraUpMids[i] === posted.mid) {
        return true;
      }
    }
  }
  return false;
}

/**
 * 发完楼中楼回复后原地插入刚发出的评论（零重拉第 1 页、零截断已翻分页、零破坏锚定窗口）：
 * - 回复具体某条子评论且目标在当前列表中时，紧跟所回复评论正下方（`targetIdx + 1`）原地插入，
 *   `0..targetIdx` 引用与 `ForEach` 键 100% 不变，列表稳停在所回复评论位置且新回复立即可见；
 * - 沙发回复（空列表）直接产出单元素列表；
 * - 直接回复楼主（无具体子回复目标）时，默认正序且已无更多且位于列表深处时追加至末尾，其余置于当前列表首部，
 *   全程保留已加载的全部后续分页与锚定前导状态，绝不回跳第 1 页第一条。
 */
export function insertPostedSubReplyInPlace(
  existing: CommentItem[],
  posted: CommentItem,
  replyTargetRpid: string,
  sortMode: number,
  hasMore: boolean,
  appendToTailWhenNoTarget: boolean = false
): SubReplyPostedInsertResult {
  if (posted.rpid === '') {
    return {
      list: existing,
      insertedIndex: -1,
      targetIndex: -1,
      inserted: false,
      anchoredToTarget: false
    };
  }
  for (let i = 0; i < existing.length; i++) {
    if (existing[i].rpid === posted.rpid) {
      return {
        list: existing,
        insertedIndex: i,
        targetIndex: -1,
        inserted: false,
        anchoredToTarget: false
      };
    }
  }
  const cleanTarget: string = replyTargetRpid.trim();
  if (cleanTarget !== '') {
    for (let i = 0; i < existing.length; i++) {
      if (existing[i].rpid === cleanTarget) {
        const next: CommentItem[] = existing.slice();
        const insertPos: number = i + 1;
        next.splice(insertPos, 0, posted);
        return {
          list: next,
          insertedIndex: insertPos,
          targetIndex: i,
          inserted: true,
          anchoredToTarget: true
        };
      }
    }
  }
  if (existing.length === 0) {
    return {
      list: [posted],
      insertedIndex: 0,
      targetIndex: -1,
      inserted: true,
      anchoredToTarget: false
    };
  }
  const isChronologicalAsc: boolean = sortMode === SUB_REPLY_SORT_DEFAULT || sortMode === SUB_REPLY_SORT_TIME_ASC;
  if (appendToTailWhenNoTarget && !hasMore && isChronologicalAsc) {
    return {
      list: existing.concat([posted]),
      insertedIndex: existing.length,
      targetIndex: -1,
      inserted: true,
      anchoredToTarget: false
    };
  }
  return {
    list: [posted].concat(existing),
    insertedIndex: 0,
    targetIndex: -1,
    inserted: true,
    anchoredToTarget: false
  };
}

/**
 * 决策发完楼中楼回复后的更新策略（供 `CommentThreadController.refreshSubRepliesAfterPost` 跨 5 端统一消费）：
 * - 只要拿到服务端回包的 `posted`（绝大多数正常发送），走 `in_place` 原地插入，完全免除重拉第 1 页及游标污染；
 * - 极少数回包缺少 `posted` 时：若已翻至第 2+ 页或处于锚定态（`hasPrev === true`），走 `keep_existing` 保护用户当前浏览位置，
 *   绝不倒退回第 1 页第一条；仅当处于首屏或空列表时走 `refetch_first_page` 兜底刷新。
 */
export function resolveSubReplyPostRefreshDecision(
  existing: CommentItem[],
  posted: CommentItem | null,
  replyTargetRpid: string,
  sortMode: number,
  currentPage: number,
  hasPrev: boolean,
  hasMore: boolean,
  appendToTailWhenNoTarget: boolean = false
): SubReplyPostRefreshDecision {
  if (posted !== null && posted.rpid !== '') {
    const res: SubReplyPostedInsertResult = insertPostedSubReplyInPlace(
      existing, posted, replyTargetRpid, sortMode, hasMore, appendToTailWhenNoTarget
    );
    return {
      mode: 'in_place',
      nextList: res.list,
      insertedIndex: res.insertedIndex,
      targetIndex: res.targetIndex,
      anchoredToTarget: res.anchoredToTarget,
      preservePosition: true
    };
  }
  if (existing.length > 0 && (currentPage > 1 || hasPrev)) {
    return {
      mode: 'keep_existing',
      nextList: existing,
      insertedIndex: -1,
      targetIndex: -1,
      anchoredToTarget: false,
      preservePosition: true
    };
  }
  return {
    mode: 'refetch_first_page',
    nextList: existing,
    insertedIndex: -1,
    targetIndex: -1,
    anchoredToTarget: false,
    preservePosition: false
  };
}

/**
 * 「查看对话」视图内发完回复后的原地插入策略（避免重拉 minFloor=0 截断长对话并跳回第 1 条）：
 * - 命中具体回复目标时插在目标正下方（`targetIdx + 1`），`0..targetIdx` 纹丝不动；
 * - 未指定目标时按对话时间正序追加在当前列表末尾，零影响上方滚动位置。
 */
export function insertPostedSubDialogReplyInPlace(
  existing: CommentItem[],
  posted: CommentItem,
  replyTargetRpid: string
): SubReplyPostedInsertResult {
  if (posted.rpid === '') {
    return {
      list: existing,
      insertedIndex: -1,
      targetIndex: -1,
      inserted: false,
      anchoredToTarget: false
    };
  }
  for (let i = 0; i < existing.length; i++) {
    if (existing[i].rpid === posted.rpid) {
      return {
        list: existing,
        insertedIndex: i,
        targetIndex: -1,
        inserted: false,
        anchoredToTarget: false
      };
    }
  }
  const cleanTarget: string = replyTargetRpid.trim();
  if (cleanTarget !== '') {
    for (let i = 0; i < existing.length; i++) {
      if (existing[i].rpid === cleanTarget) {
        const next: CommentItem[] = existing.slice();
        const insertPos: number = i + 1;
        next.splice(insertPos, 0, posted);
        return {
          list: next,
          insertedIndex: insertPos,
          targetIndex: i,
          inserted: true,
          anchoredToTarget: true
        };
      }
    }
  }
  return {
    list: existing.concat([posted]),
    insertedIndex: existing.length,
    targetIndex: -1,
    inserted: true,
    anchoredToTarget: false
  };
}

/**
 * 为主评论列表生成严格稳定的业务身份键（仅含 `oid + rpid` 且保证批内唯一，不含赞/踩/回复数/展开态等易变属性），
 * 供 `ArrayDataSource.sync(..., keyOf)` 使用，确保单条评论回复数变更、点赞或展开全文仅触发外科手术式
 * `onDataChange(idx)`，彻底杜绝退化为 `onDataReloaded()` 引发整表重载或滚动位跳顶。
 */
export function buildStableCommentRowIds(items: CommentItem[]): string[] {
  const raw: string[] = new Array<string>(items.length);
  for (let i = 0; i < items.length; i++) {
    const c: CommentItem = items[i];
    raw[i] = (c.oid !== '' ? (c.oid + '_') : '') + (c.rpid !== '' ? c.rpid : ('cmt_' + String(i)));
  }
  return deduplicateRowKeys(raw);
}

/** 楼中楼排序模式在面板内展示的简短状态提示文案。 */
export function subReplySortStatusLabel(effectiveSort: number): string {
  if (effectiveSort === SUB_REPLY_SORT_HOT) {
    return '按热度优先';
  }
  if (effectiveSort === SUB_REPLY_SORT_TIME_ASC) {
    return '最早置顶';
  }
  if (effectiveSort === SUB_REPLY_SORT_TIME_DESC) {
    return '最新在前';
  }
  return '默认排序';
}

/** 设置页「楼中楼默认排序」右侧当前值文案（与 subReplyTimeAsc 联动一致）。 */
export function subReplySortSettingValueText(storedMode: number, subReplyTimeAsc: boolean): string {
  const effective: number = resolveEffectiveSubReplySort(storedMode, subReplyTimeAsc);
  if (effective === SUB_REPLY_SORT_HOT) {
    return '按热度优先';
  }
  if (effective === SUB_REPLY_SORT_TIME_ASC) {
    return '按时间最早';
  }
  if (effective === SUB_REPLY_SORT_TIME_DESC) {
    return '按时间最新';
  }
  return '跟随默认';
}

// ============================================================================
// Outer-List Sub-Reply Preview (外层楼中楼摘要预览) Pure Helpers
// ============================================================================

/** 外层评论列表楼中楼预览条数常量（0 关闭仅入口 | 2 条默认 | 3 条） */
export const COMMENT_SUB_PREVIEW_OFF: number = 0;
export const COMMENT_SUB_PREVIEW_DEFAULT: number = 2;
export const COMMENT_SUB_PREVIEW_MAX: number = 3;

export interface SubReplyPreviewPlan {
  visible: boolean;
  totalCount: number;
  previewLimit: number;
  previewItems: CommentItem[];
  hasPreviewItems: boolean;
  showEntryLink: boolean;
  upReplied: boolean;
  entryLabel: string;
}

/** 将存储或外部传入的外层楼中楼预览条数归一化至合法档位（0 | 2 | 3），缺省或非法值回退 2。 */
export function normalizeCommentSubPreviewCount(raw: number | undefined | null): number {
  if (raw === undefined || raw === null || !Number.isFinite(raw)) {
    return COMMENT_SUB_PREVIEW_DEFAULT;
  }
  const n: number = Math.floor(raw);
  if (n <= 0) {
    return COMMENT_SUB_PREVIEW_OFF;
  }
  if (n >= COMMENT_SUB_PREVIEW_MAX) {
    return COMMENT_SUB_PREVIEW_MAX;
  }
  return COMMENT_SUB_PREVIEW_DEFAULT;
}

/** 设置页「楼中楼外层预览」右侧当前值文案。 */
export function commentSubPreviewSettingValueText(raw: number | undefined | null): string {
  const n: number = normalizeCommentSubPreviewCount(raw);
  if (n <= 0) {
    return '关闭';
  }
  return '预览 ' + String(n) + ' 条';
}

/** 格式化楼中楼底部/降级入口文案（保留「条回复」语义，兼顾 UP 主回复强调）。 */
export function formatSubReplyEntryLabel(totalCount: number, upReplied: boolean): string {
  const safeTotal: number = Number.isFinite(totalCount) ? Math.max(0, Math.floor(totalCount)) : 0;
  if (safeTotal <= 0) {
    return '';
  }
  if (upReplied) {
    return safeTotal > 1 ? ('UP主等人共 ' + String(safeTotal) + ' 条回复') : 'UP主共 1 条回复';
  }
  return '共 ' + String(safeTotal) + ' 条回复';
}

/** 规范化外层楼中楼单条摘要正文（折叠多换行防止撑空两行预览；带图追加 `[图片]` 提示）。 */
export function formatSubReplyPreviewBody(sr: CommentItem): string {
  const compactText: string = sr.content.replace(/[\r\n]+/g, ' ').trim();
  const hasImages: boolean = sr.images !== undefined && sr.images.length > 0;
  if (hasImages) {
    return compactText !== '' ? (compactText + ' [图片]') : '[图片]';
  }
  return compactText;
}

/** 判断外层预览中的单条楼中楼是否命中大肥鱼 / AI 折叠条件（纯逻辑，零 SDK 依赖）。 */
export function shouldFoldSubReplyPreview(sr: CommentItem, aiMode: string, aiThreshold: number): boolean {
  if (aiMode !== 'fold') {
    return false;
  }
  if (sr.aiBotRuleHit === true) {
    return true;
  }
  return sr.aiBotScore !== undefined && sr.aiBotScore >= aiThreshold;
}

/** 判断外层预览中的单条楼中楼是否处于「仅标 AI 标签」模式且命中提示。 */
export function shouldTagSubReplyPreview(sr: CommentItem, aiMode: string, aiThreshold: number): boolean {
  if (aiMode !== 'tag') {
    return false;
  }
  if (sr.aiBotRuleHit === true) {
    return true;
  }
  return sr.aiBotScore !== undefined && sr.aiBotScore >= aiThreshold;
}

/** 生成外层楼中楼单条 AI / 大肥鱼折叠提示文案。 */
export function formatSubReplyAiFoldText(sr: CommentItem): string {
  if (sr.aiBotRuleHit === true) {
    return '已折叠大肥鱼回复（' + (sr.aiBotReason ?? '命中大肥鱼规则') + '）';
  }
  return '已折叠疑似 AI 回复（' + (sr.aiBotReason ?? '疑似AI特征') + ' · ' + String(Math.round(sr.aiBotScore ?? 0)) + '%）';
}

/**
 * 结算外层评论卡片的楼中楼预览渲染计划：
 * - `totalCount === 0`（无回复且无预览子项）时隐藏整个预览区域；
 * - 按 `commentSubPreviewCount`（0 / 2 / 3）截取并按 rpid 去重前 N 条服务端精选预览；
 * - 仅当 `totalCount > previewItems.length`（仍有未展示的更多回复，或处于降级单行入口态）时展示
 *   底部「共 N 条回复」入口提示，避免全部楼中楼已直接展示时仍残留冗余提示；
 * - 当设置关闭（0）或 `subReplies` 为空但 `replyCount > 0` 时，平滑降级为单行回复入口，避免空盒。
 */
export function resolveSubReplyPreviewPlan(
  subReplies: CommentItem[],
  replyCount: number,
  previewLimit: number,
  upRepliedHint: boolean,
  ownerMid: number = 0
): SubReplyPreviewPlan {
  const safeReplyCount: number = Number.isFinite(replyCount) ? Math.max(0, Math.floor(replyCount)) : 0;
  const normLimit: number = normalizeCommentSubPreviewCount(previewLimit);
  const uniqueSubs: CommentItem[] = [];
  const seen: Set<string> = new Set<string>();
  let upReplied: boolean = upRepliedHint;
  for (let i = 0; i < subReplies.length; i++) {
    const sr: CommentItem = subReplies[i];
    if (!upReplied && isCommentByOwner(sr, ownerMid)) {
      upReplied = true;
    }
    const key: string = sr.rpid !== '' ? sr.rpid : ('idx_' + String(i));
    if (!seen.has(key)) {
      seen.add(key);
      uniqueSubs.push(sr);
    }
  }
  const totalCount: number = Math.max(safeReplyCount, uniqueSubs.length);
  if (totalCount <= 0) {
    return {
      visible: false,
      totalCount: 0,
      previewLimit: normLimit,
      previewItems: [],
      hasPreviewItems: false,
      showEntryLink: false,
      upReplied: false,
      entryLabel: ''
    };
  }
  const previewItems: CommentItem[] = (normLimit > 0 && uniqueSubs.length > 0)
    ? uniqueSubs.slice(0, normLimit)
    : [];
  const showEntryLink: boolean = totalCount > previewItems.length;
  return {
    visible: true,
    totalCount: totalCount,
    previewLimit: normLimit,
    previewItems: previewItems,
    hasPreviewItems: previewItems.length > 0,
    showEntryLink: showEntryLink,
    upReplied: upReplied,
    entryLabel: formatSubReplyEntryLabel(totalCount, upReplied)
  };
}

/**
 * 为外层评论列表 ForEach / LazyForEach 生成轻量级楼中楼预览状态签名：
 * 仅编码前 3 条预览子评论的 rpid、UP 标识与 AI 折叠/标签状态（不含动态点赞数/封面 URL），
 * 使灰区头像扫描命中、拉黑移除或删除子回复后立即精准刷新对应楼层而不触发无关重绘。
 */
export function buildSubReplyPreviewStateSig(
  subReplies: CommentItem[],
  aiMode: string,
  aiThreshold: number
): string {
  const cap: number = Math.min(subReplies.length, COMMENT_SUB_PREVIEW_MAX);
  if (cap <= 0) {
    return 'sp0';
  }
  let sig: string = 'sp' + String(cap);
  for (let i = 0; i < cap; i++) {
    const sr: CommentItem = subReplies[i];
    let flag: string = 'n';
    if (shouldFoldSubReplyPreview(sr, aiMode, aiThreshold)) {
      flag = 'f' + (sr.aiBotRuleHit === true ? 'r' : '') + String(Math.round(sr.aiBotScore ?? 0));
    } else if (shouldTagSubReplyPreview(sr, aiMode, aiThreshold)) {
      flag = 't' + (sr.aiBotRuleHit === true ? 'r' : '') + String(Math.round(sr.aiBotScore ?? 0));
    }
    sig += '.' + sr.rpid + (sr.isUpOwner ? 'u' : '') + (isChargedComment(sr) ? 'c' : '') + flag;
  }
  return sig;
}

export const SUB_REPLY_PREVIEW_LINK_GUARD_MS: number = 280;

/**
 * 判定外层楼中楼摘要预览卡片的展开动作是否应因刚点击过内联蓝色 `@提及` 而被拦截，
 * 避免 ArkUI `Span.onClick` 向父级 `Row`/`Column` 冒泡导致「跳转用户空间的同时又弹出楼中楼抽屉」。
 */
export function shouldIgnoreSubReplyPreviewOpenAfterLinkTap(
  lastLinkTapAtMs: number,
  nowMs: number,
  cooldownMs: number = SUB_REPLY_PREVIEW_LINK_GUARD_MS
): boolean {
  if (!Number.isFinite(lastLinkTapAtMs) || lastLinkTapAtMs <= 0) {
    return false;
  }
  if (!Number.isFinite(nowMs)) {
    return false;
  }
  const elapsed: number = nowMs - lastLinkTapAtMs;
  return elapsed >= 0 && elapsed < Math.max(0, cooldownMs);
}

// ============================================================================
// Main Comment Feed Pagination (主评论分页与滚动触底加载) Pure Helpers
// ============================================================================

export const MAIN_COMMENT_LOAD_MORE_MAX_AUTO_SKIP: number = 3;
export const MAIN_COMMENT_LOAD_MORE_ERR_COOLDOWN_MS: number = 1500;
export const MAIN_COMMENT_SCROLL_PRELOAD_VP: number = 360;

export interface CommentFetchMeta {
  ok: boolean;
  closed: boolean;
  errorCode: number;
  errorMsg: string;
  rawCount: number;
  filteredOutCount: number;
  hasMore: boolean;
  serverTotalCount: number;
}

export interface MainCommentFirstPageState {
  closed: boolean;
  loadError: string;
  filteredOutCount: number;
  hasMore: boolean;
  serverTotalCount: number;
}

export interface MainCommentLoadMoreStep {
  ok: boolean;
  merged: CommentItem[];
  added: number;
  hasMore: boolean;
  shouldAutoContinue: boolean;
  nextFilteredOutCount: number;
  serverTotalCount: number;
  errorMsg: string;
}

export type MainCommentFooterKind = 'loading_more' | 'error' | 'load_more' | 'login_for_more' | 'end' | 'none';

/**
 * 结算主评论首屏加载状态（共享给 DynamicDetailPage / ArticleDetailPage）：
 * 同步识别评论区关闭、接口失败、整页被本地筛选隐藏及 `hasMore` 游标状态。
 */
export function resolveMainCommentFirstPageState(
  list: CommentItem[],
  meta: CommentFetchMeta
): MainCommentFirstPageState {
  const closed: boolean = meta.closed === true;
  const loadError: string = (!closed && !meta.ok)
    ? (meta.errorMsg !== '' ? meta.errorMsg : '评论加载失败')
    : '';
  const filteredOutCount: number = (meta.ok && !closed && list.length === 0 && meta.rawCount > 0)
    ? Math.max(0, meta.filteredOutCount)
    : 0;
  const hasMore: boolean = meta.ok && !closed && meta.hasMore;
  const serverTotalCount: number = (!closed && meta.ok && meta.serverTotalCount > 0)
    ? Math.floor(meta.serverTotalCount)
    : 0;
  return {
    closed: closed,
    loadError: loadError,
    filteredOutCount: filteredOutCount,
    hasMore: hasMore,
    serverTotalCount: serverTotalCount
  };
}

/**
 * 结算主评论分页加载单步结果：
 * - 去重合并新增评论，保持原有顺序；
 * - 若当前页全部被本地过滤或与旧页完全重叠，且服务端仍标明 `meta.hasMore === true`，
 *   返回 `shouldAutoContinue = true` 供调用方在上限内自动续拉下一页，避免假性断页。
 */
export function resolveMainCommentLoadMoreStep(
  existing: CommentItem[],
  fetched: CommentItem[],
  meta: CommentFetchMeta,
  prevFilteredOut: number
): MainCommentLoadMoreStep {
  if (!meta.ok) {
    return {
      ok: false,
      merged: existing,
      added: 0,
      hasMore: true,
      shouldAutoContinue: false,
      nextFilteredOutCount: prevFilteredOut,
      serverTotalCount: 0,
      errorMsg: meta.errorMsg !== '' ? meta.errorMsg : '请稍后重试'
    };
  }
  const serverTotal: number = meta.serverTotalCount > 0 ? Math.floor(meta.serverTotalCount) : 0;
  if (fetched.length > 0) {
    const mergedRes: CommentMergeResult = mergeUniqueComments(existing, fetched);
    const hasMore: boolean = meta.hasMore;
    return {
      ok: true,
      merged: mergedRes.merged,
      added: mergedRes.added,
      hasMore: hasMore,
      shouldAutoContinue: mergedRes.added === 0 && hasMore,
      nextFilteredOutCount: mergedRes.merged.length > 0 ? 0 : prevFilteredOut,
      serverTotalCount: serverTotal,
      errorMsg: ''
    };
  }
  if (meta.hasMore) {
    const nextFiltered: number = existing.length === 0
      ? (Math.max(0, prevFilteredOut) + Math.max(0, meta.filteredOutCount))
      : 0;
    return {
      ok: true,
      merged: existing,
      added: 0,
      hasMore: true,
      shouldAutoContinue: true,
      nextFilteredOutCount: nextFiltered,
      serverTotalCount: serverTotal,
      errorMsg: ''
    };
  }
  return {
    ok: true,
    merged: existing,
    added: 0,
    hasMore: false,
    shouldAutoContinue: false,
    nextFilteredOutCount: prevFilteredOut,
    serverTotalCount: serverTotal,
    errorMsg: ''
  };
}

/**
 * 判断 `Scroll` 容器是否应触发主评论下一页预拉取：
 * - `forceAtEnd`（`onScrollEdge(Edge.Bottom)`）始终触发；
 * - 内容高于视口且用户已向下滚动（`yOffset > 4`），距底部不超过 `thresholdVp` 或 `isAtEnd` 时提前触发；
 * - 页面初始停留在顶部（`yOffset <= 4` 且未触底事件）不误触发多余请求。
 */
export function shouldTriggerScrollLoadMore(
  forceAtEnd: boolean,
  isAtEnd: boolean,
  yOffset: number,
  viewH: number,
  contentH: number,
  thresholdVp: number = MAIN_COMMENT_SCROLL_PRELOAD_VP
): boolean {
  if (forceAtEnd) {
    return true;
  }
  if (!Number.isFinite(yOffset) || !Number.isFinite(viewH) || !Number.isFinite(contentH)) {
    return false;
  }
  if (viewH <= 0 || contentH <= viewH + 16) {
    return false;
  }
  if (yOffset <= 4) {
    return false;
  }
  if (isAtEnd) {
    return true;
  }
  const safeThreshold: number = Math.max(40, thresholdVp);
  return (contentH - viewH - yOffset) <= safeThreshold;
}

/** 裁定主评论列表底部页脚展示形态（加载中 / 失败重试 / 点击加载更多 / 游客登录提示 / 全部加载完）。 */
export function resolveMainCommentFooterKind(
  loadingMore: boolean,
  loadMoreError: string,
  hasMore: boolean,
  loadedCount: number,
  totalCountHint: number,
  isLoggedIn: boolean
): MainCommentFooterKind {
  if (loadingMore) {
    return 'loading_more';
  }
  if (loadedCount <= 0) {
    return 'none';
  }
  if (loadMoreError !== '' && hasMore) {
    return 'error';
  }
  if (hasMore) {
    return 'load_more';
  }
  if (!isLoggedIn && loadedCount <= 5 && totalCountHint > loadedCount) {
    return 'login_for_more';
  }
  return 'end';
}

/**
 * 统一校验并构造评论/楼中楼作者主页跳转参数（供播放页、Story、动态、专栏与消息评论抽屉共享）：
 * 仅当 mid 为有限正整数时返回规范化路由参数，防止无效 mid 误触发跳转或各端重复手写漏绑。
 */
export function buildCommentUpSpaceRoute(
  c: CommentItem | null | undefined
): UpSpaceRouteParam | null {
  if (c === null || c === undefined) {
    return null;
  }
  if (!Number.isFinite(c.mid) || c.mid <= 0) {
    return null;
  }
  const safeMid: number = Math.floor(c.mid);
  if (safeMid <= 0) {
    return null;
  }
  return {
    mid: safeMid,
    name: c.uname,
    face: c.avatar
  };
}

/**
 * 克隆主评论并同步变更其楼中楼回复计数与外层预览子项（供播放页、Story、动态、专栏四端共享）：
 * - 删除子回复时同步扣减 `replyCount` 并从 `subReplies` 摘除已删 `rpid`，确保外层 `SubReplyPreviewCard`
 *   的 `showEntryLink`（`totalCount > previewItems.length`）与预览内容实时准确；
 * - 新增回复（`delta > 0`）且传入刚发出的 `appendSubPreview` 时，若现有外层预览不足 3 条且未重复，
 *   原地追加进 `subReplies` 预览，使主评论区不重载整表即可即刻展示新回复摘要。
 */
export function cloneCommentWithReplyDelta(
  cur: CommentItem,
  delta: number,
  removeSubRpid: string = '',
  markUpReplied: boolean = false,
  appendSubPreview?: CommentItem | null
): CommentItem {
  let nextSubs: CommentItem[] = removeSubRpid !== ''
    ? cur.subReplies.filter((sr: CommentItem) => sr.rpid !== removeSubRpid)
    : cur.subReplies;
  if (delta > 0 && appendSubPreview !== undefined && appendSubPreview !== null && appendSubPreview.rpid !== '') {
    let exists: boolean = false;
    for (let i = 0; i < nextSubs.length; i++) {
      if (nextSubs[i].rpid === appendSubPreview.rpid) {
        exists = true;
        break;
      }
    }
    if (!exists && nextSubs.length < COMMENT_SUB_PREVIEW_MAX) {
      nextSubs = nextSubs.concat([appendSubPreview]);
    }
  }
  const nextCount: number = Math.max(0, cur.replyCount + delta);
  return {
    rpid: cur.rpid,
    oid: cur.oid,
    type: cur.type,
    mid: cur.mid,
    uname: cur.uname,
    avatar: cur.avatar,
    level: cur.level,
    content: cur.content,
    likeCount: cur.likeCount,
    replyCount: nextCount,
    isLiked: cur.isLiked,
    isDisliked: cur.isDisliked,
    ctime: cur.ctime,
    location: cur.location,
    isTop: cur.isTop,
    isUpOwner: cur.isUpOwner,
    subReplies: nextSubs,
    isGoods: cur.isGoods,
    images: cur.images,
    jumpLinks: cur.jumpLinks,
    upLiked: cur.upLiked,
    upReplied: markUpReplied ? true : cur.upReplied,
    isCharged: cur.isCharged,
    chargedDesc: cur.chargedDesc,
    sign: cur.sign,
    vipStatus: cur.vipStatus,
    officialVerify: cur.officialVerify,
    aiBotScore: cur.aiBotScore,
    aiBotReason: cur.aiBotReason,
    aiBotRuleHit: cur.aiBotRuleHit,
    rootRpid: cur.rootRpid,
    parentRpid: cur.parentRpid,
    dialogRpid: cur.dialogRpid
  };
}

/** 按 rootRpid 更新主评论列表中对应项的楼中楼计数与外层预览（未命中时原样返回以规避无意义重绘）。 */
export function adjustCommentReplyCountInList(
  list: CommentItem[],
  rootRpid: string,
  delta: number,
  removeSubRpid: string = '',
  markUpReplied: boolean = false,
  appendSubPreview?: CommentItem | null
): CommentItem[] {
  if (rootRpid === '' || list.length === 0) {
    return list;
  }
  for (let i = 0; i < list.length; i++) {
    if (list[i].rpid === rootRpid) {
      const next: CommentItem[] = list.slice();
      next[i] = cloneCommentWithReplyDelta(list[i], delta, removeSubRpid, markUpReplied, appendSubPreview);
      return next;
    }
  }
  return list;
}

export interface SubDialogFirstPageOutcome {
  items: CommentItem[];
  useServerMeta: boolean;
}

export interface SubDialogMergeOutcome {
  merged: CommentItem[];
  added: number;
  nextMinFloor: number;
  nextOffset: string;
  hasMore: boolean;
}

/**
 * 基于当前已加载楼中楼列表构造「查看对话」本地乐观首屏种子（按时间正序、去重且始终包含锚点回复），
 * 让用户点击「查看对话」瞬间即有内容过渡，无需白屏等待接口返回。
 */
export function buildSubDialogLocalSeed(
  subReplies: CommentItem[],
  target: CommentItem,
  dialogId: string
): CommentItem[] {
  const cleanDlg: string = dialogId.trim();
  const seed: CommentItem[] = [];
  const seen: Set<string> = new Set<string>();
  if (cleanDlg !== '') {
    for (let i = 0; i < subReplies.length; i++) {
      const it: CommentItem = subReplies[i];
      if (it.rpid === cleanDlg || (it.dialogRpid ?? '') === cleanDlg || (it.parentRpid ?? '') === cleanDlg) {
        if (!seen.has(it.rpid)) {
          seen.add(it.rpid);
          seed.push(it);
        }
      }
    }
  }
  if (target.rpid !== '' && !seen.has(target.rpid)) {
    seen.add(target.rpid);
    seed.push(target);
  }
  seed.sort((a: CommentItem, b: CommentItem) => {
    if (a.ctime !== b.ctime) {
      return a.ctime - b.ctime;
    }
    return a.rpid < b.rpid ? -1 : (a.rpid > b.rpid ? 1 : 0);
  });
  return seed;
}

/**
 * 结算楼中楼「查看对话」首屏拉取结果：
 * - 服务端成功返回（或有数据）时采用服务端结果与游标；
 * - 弱网失败时保留已展示的本地乐观种子，若种子为空且锚点未被拉黑则兜底保留锚点本身。
 */
export function resolveSubDialogFirstPageOutcome(
  localSeed: CommentItem[],
  pageItems: CommentItem[],
  pageOk: boolean | undefined,
  target: CommentItem,
  isTargetBlocked: boolean
): SubDialogFirstPageOutcome {
  if (pageItems.length > 0 || pageOk === true) {
    return { items: pageItems, useServerMeta: true };
  }
  if (localSeed.length > 0) {
    return { items: localSeed, useServerMeta: false };
  }
  if (!isTargetBlocked && target.rpid !== '') {
    return { items: [target], useServerMeta: false };
  }
  return { items: [], useServerMeta: false };
}

/** 合并楼中楼「查看对话」下一页分页结果（按 rpid 去重保序、防 minFloor 倒退、防零新增死循环）。 */
export function mergeSubDialogRepliesPage(
  existing: CommentItem[],
  incoming: CommentItem[],
  prevMinFloor: number,
  pageNextMinFloor: number,
  pageNextOffset: string,
  pageHasMore: boolean
): SubDialogMergeOutcome {
  if (incoming.length === 0) {
    return {
      merged: existing,
      added: 0,
      nextMinFloor: prevMinFloor,
      nextOffset: pageNextOffset,
      hasMore: false
    };
  }
  const res: CommentMergeResult = mergeUniqueComments(existing, incoming);
  const nextMinFloor: number = pageNextMinFloor > prevMinFloor ? pageNextMinFloor : prevMinFloor;
  return {
    merged: res.merged,
    added: res.added,
    nextMinFloor: nextMinFloor,
    nextOffset: pageNextOffset,
    hasMore: res.added > 0 && pageHasMore
  };
}

/**
 * 计算「查看对话」首屏加载完成后是否需要自动滚动定位到用户点击的锚点回复：
 * - 当锚点位于列表第 minScrollIdx（默认 3）条及以后时，返回加上头部横幅偏移（headerOffset）后的目标 List 索引；
 * - 否则已在首屏可见区域内，返回 -1 不做额外跳动。
 */
export function findSubDialogAnchorScrollIndex(
  items: CommentItem[],
  anchorRpid: string,
  headerOffset: number = 1,
  minScrollIdx: number = 3
): number {
  const cleanAnchor: string = anchorRpid.trim();
  if (cleanAnchor === '') {
    return -1;
  }
  for (let i = 0; i < items.length; i++) {
    if (items[i].rpid === cleanAnchor) {
      return i >= minScrollIdx ? (i + Math.max(0, Math.floor(headerOffset))) : -1;
    }
  }
  return -1;
}

/** 格式化「查看对话」标题栏副标题文案。 */
export function formatSubDialogSubtitle(count: number, hasMore: boolean): string {
  const safeCount: number = Math.max(0, Math.floor(Number.isFinite(count) ? count : 0));
  if (safeCount > 0) {
    return '共 ' + safeCount + (hasMore ? '+' : '') + ' 条对话 · 按时间正序';
  }
  return '楼中楼完整对话';
}

/**
 * 估算单条主评论在详情页 Scroll 内的渲染高度（vp），供视窗虚拟化在首次测量回填前快速裁剪。
 */
export function estimateMainCommentHeightVp(c: CommentItem, isFolded: boolean = false): number {
  if (isFolded) {
    return 52;
  }
  const textLen: number = c.content !== undefined ? c.content.length : 0;
  const lines: number = Math.max(1, Math.min(8, Math.ceil(Math.max(1, textLen) / 20)));
  const picCount: number = c.images !== undefined ? c.images.length : 0;
  const picH: number = picCount > 0 ? 88 : 0;
  const subCount: number = c.subReplies !== undefined ? c.subReplies.length : 0;
  const subH: number = (c.replyCount > 0 || subCount > 0)
    ? (36 + Math.min(3, subCount) * 24)
    : 0;
  return 72 + lines * 20 + picH + subH;
}

/**
 * 合成详情页外层 `Scroll` 坐标系下的主评论列表真实顶部偏移（vp）：
 * - ArkUI `Area.position.y` 始终相对直接父容器，而非外层 `Scroll` 内容根节点；
 * - 评论区外层包装容器（`wrapperTopY`）为 `Scroll` 根 `Column` 的直接子节点，反映标题/作者/正文总高度；
 * - 评论列表内层容器（`listOffsetInWrapperY`）为评论区包装容器的直接子节点，反映「评论 N」标题栏与横幅高度；
 * - 仅当 `wrapperTopY > 0` 已测量时才累加两者，防止仅收到内层约 50vp 相对偏移时误把正文高度归零，
 *   导致长专栏下滑到评论区后 `resolveDetailCommentWindow` 误算巨大 `topSpacerVp` 将评论区整体推成空白。
 */
export function resolveDetailCommentSectionTopY(
  wrapperTopY: number,
  listOffsetInWrapperY: number,
  fallbackTopY: number = 420
): number {
  const safeWrapper: number = Number.isFinite(wrapperTopY) && wrapperTopY > 0 ? wrapperTopY : 0;
  const safeInner: number = Number.isFinite(listOffsetInWrapperY) && listOffsetInWrapperY > 0
    ? listOffsetInWrapperY
    : 0;
  if (safeWrapper > 0) {
    return safeWrapper + safeInner;
  }
  const safeFallback: number = Number.isFinite(fallbackTopY) && fallbackTopY > 0 ? fallbackTopY : 420;
  return Math.max(safeFallback, safeInner);
}

/**
 * 计算详情页主评论区在外层 Scroll 中的可见索引窗口：
 * - 评论列表 <= minVirtualizeCount（默认 6）时全量挂载零额外占位；
 * - 首屏停留在正文区时扣除正文高度（sectionTopY），仅挂载视口附近评论避免首屏/POP 过挂载；
 * - 若存在外部跳转定位的高亮主评论（highlightIdx），自动确保该条目保留在渲染窗口内。
 */
export function resolveDetailCommentWindow(
  heights: number[],
  itemGap: number,
  scrollY: number,
  sectionTopY: number,
  viewportH: number,
  highlightIdx: number = -1,
  minVirtualizeCount: number = 6
): ViewportWindowSlice {
  const n: number = heights.length;
  if (n === 0) {
    return { startIdx: 0, endIdx: 0, topSpacerVp: 0, bottomSpacerVp: 0 };
  }
  const safeMin: number = minVirtualizeCount > 2 ? Math.floor(minVirtualizeCount) : 6;
  if (n <= safeMin) {
    return { startIdx: 0, endIdx: n, topSpacerVp: 0, bottomSpacerVp: 0 };
  }
  const safeVh: number = Number.isFinite(viewportH) && viewportH > 120 ? viewportH : 844;
  const safeScrollY: number = Number.isFinite(scrollY) && scrollY > 0 ? scrollY : 0;
  const safeTop: number = Number.isFinite(sectionTopY) && sectionTopY > 0 ? sectionTopY : 0;
  const localY: number = Math.max(0, safeScrollY - safeTop);
  const visibleSectionOffset: number = safeScrollY < safeTop ? (safeTop - safeScrollY) : 0;
  const effectiveVh: number = Math.max(220, Math.round(safeVh - visibleSectionOffset));
  const overscanVp: number = Math.max(200, Math.round(safeVh * 0.30));
  const base: ViewportWindowSlice = computeVariableViewportWindow(
    heights,
    itemGap,
    localY,
    effectiveVh,
    overscanVp,
    safeMin
  );
  if (highlightIdx < 0 || highlightIdx >= n) {
    return base;
  }
  if (highlightIdx >= base.startIdx && highlightIdx < base.endIdx) {
    return base;
  }
  const gap: number = itemGap > 0 ? itemGap : 0;
  const startIdx: number = Math.min(base.startIdx, highlightIdx);
  const endIdx: number = Math.max(base.endIdx, highlightIdx + 1);
  let topH: number = 0;
  for (let i = 0; i < startIdx; i++) {
    topH += (heights[i] > 0 ? heights[i] : 120) + gap;
  }
  let botH: number = 0;
  for (let i = endIdx; i < n; i++) {
    botH += (heights[i] > 0 ? heights[i] : 120) + gap;
  }
  return {
    startIdx: startIdx,
    endIdx: endIdx,
    topSpacerVp: topH > gap ? (topH - gap) : 0,
    bottomSpacerVp: botH > gap ? (botH - gap) : 0
  };
}

// ============================================================================
// Main Comment Channel & Sub-Reply Preview Hydration Policy (#630)
// ============================================================================

/**
 * 判定主评论首屏是否应优先走 WBI 经典热度游标通道（`/x/v2/reply/wbi/main?next=0&ps=20&plat=1`）：
 * - B 站 `/x/v2/reply/wbi/main` 在 `mode=3`（按热度）携带 `pagination_str` 时会命中 Web 端探索/个性化流，
 *   导致约 50%~65% 的有回复主评论 `replies` 被服务端置 `null`（即使高赞热评也仅展示「共 x 条回复」），
 *   同时混入低赞冷启动探索评论；
 * - 改用同接口 WBI 签名经典 `next` 游标通道后，热度排序稳定且 96%~100% 保留服务端内嵌楼中楼预览；
 * - 游客全评 gRPC（`useGuestGrpc`）、按时间排序（`mode=2`）及评论直达定位（`seekRpid`）维持原通道不变。
 */
export function shouldPreferWbiCursorForMainComments(
  mode: number,
  seekRpid: string,
  useGuestGrpc: boolean
): boolean {
  return !useGuestGrpc && mode === 3 && seekRpid.trim() === '';
}

/**
 * 结算 `tryWbiCursorMain` 首屏成功后的后续翻页游标源：
 * - 若返回有效数字 `nextCursor > 0` 或无 `nextOffset`，保持 `'wbi_cursor'` 持续沿经典热度游标翻页；
 * - 若服务端未返回数字 `nextCursor` 但给出了 `nextOffset`，平滑切至 `'wbi_main'`，避免第 2 页误跌回老接口。
 */
export function resolveWbiCursorInitialSource(nextCursor: number, nextOffset: string): string {
  if (nextCursor > 0 || nextOffset.trim() === '') {
    return 'wbi_cursor';
  }
  return 'wbi_main';
}

/**
 * 检测按热度首屏是否存在服务端批量省略楼中楼预览的现象（降级走 `wbi_main` 时的第二道防线）：
 * 当本页至少 3 条主评论存在回复（`replyCount > 0`），且其中半数及以上 `subReplies` 为空时返回 `true`。
 */
export function isHotPageSubPreviewDepleted(items: CommentItem[]): boolean {
  let withReplies: number = 0;
  let missingPreview: number = 0;
  for (let i = 0; i < items.length; i++) {
    const c: CommentItem = items[i];
    if (c.replyCount > 0) {
      withReplies += 1;
      if (c.subReplies.length === 0) {
        missingPreview += 1;
      }
    }
  }
  return withReplies >= 3 && (missingPreview * 2) >= withReplies;
}

/**
 * 合并双通道主评论列表并按 `rpid` 去重：
 * - 置顶评论（`isTop`）始终保持在顶部；
 * - 同一 `rpid` 同时存在于主/副列表时，优先保留 `subReplies` 更完整的副本并合并 `isTop`/`upLiked`/`upReplied` 标记，
 *   避免 `pagination_str` 返回的 `replies: null` 副本覆盖经典热度游标返回的有效楼中楼预览。
 */
export function mergeCommentListsPreferringSubReplies(
  primary: CommentItem[],
  secondary: CommentItem[]
): CommentItem[] {
  const bestByRpid: Map<string, CommentItem> = new Map<string, CommentItem>();
  const register = (item: CommentItem): void => {
    const existing: CommentItem | undefined = bestByRpid.get(item.rpid);
    if (existing === undefined) {
      bestByRpid.set(item.rpid, item);
      return;
    }
    const mergedTop: boolean = existing.isTop || item.isTop;
    const mergedUpOwner: boolean = existing.isUpOwner || item.isUpOwner;
    const mergedUpLiked: boolean = existing.upLiked === true || item.upLiked === true;
    const mergedUpReplied: boolean = existing.upReplied === true || item.upReplied === true;
    const mergedCharged: boolean = isChargedComment(existing) || isChargedComment(item);
    const existingChargedDesc: string = (existing.chargedDesc ?? '').trim();
    const itemChargedDesc: string = (item.chargedDesc ?? '').trim();
    const mergedChargedDesc: string = existingChargedDesc !== '' ? existingChargedDesc : itemChargedDesc;
    const mergedReplyCount: number = Math.max(existing.replyCount, item.replyCount);
    const chosen: CommentItem = item.subReplies.length > existing.subReplies.length ? item : existing;
    const needsPatch: boolean =
      (mergedTop && !chosen.isTop) ||
      (mergedUpOwner && !chosen.isUpOwner) ||
      (mergedUpLiked && chosen.upLiked !== true) ||
      (mergedUpReplied && chosen.upReplied !== true) ||
      (mergedCharged && !isChargedComment(chosen)) ||
      (mergedChargedDesc !== '' && (chosen.chargedDesc ?? '').trim() === '') ||
      mergedReplyCount > chosen.replyCount;
    if (!needsPatch) {
      bestByRpid.set(item.rpid, chosen);
      return;
    }
    bestByRpid.set(item.rpid, {
      rpid: chosen.rpid,
      oid: chosen.oid,
      type: chosen.type,
      mid: chosen.mid,
      uname: chosen.uname,
      avatar: chosen.avatar,
      level: chosen.level,
      content: chosen.content,
      likeCount: chosen.likeCount,
      replyCount: mergedReplyCount,
      isLiked: chosen.isLiked,
      isDisliked: chosen.isDisliked,
      ctime: chosen.ctime,
      location: chosen.location,
      isTop: mergedTop,
      isUpOwner: mergedUpOwner,
      subReplies: chosen.subReplies,
      isGoods: chosen.isGoods,
      images: chosen.images,
      jumpLinks: chosen.jumpLinks,
      upLiked: mergedUpLiked,
      upReplied: mergedUpReplied,
      isCharged: mergedCharged ? true : chosen.isCharged,
      chargedDesc: mergedChargedDesc !== '' ? mergedChargedDesc : chosen.chargedDesc,
      sign: chosen.sign,
      vipStatus: chosen.vipStatus,
      officialVerify: chosen.officialVerify,
      aiBotScore: chosen.aiBotScore,
      aiBotReason: chosen.aiBotReason,
      aiBotRuleHit: chosen.aiBotRuleHit,
      rootRpid: chosen.rootRpid,
      parentRpid: chosen.parentRpid,
      dialogRpid: chosen.dialogRpid
    });
  };
  for (let i = 0; i < primary.length; i++) {
    register(primary[i]);
  }
  for (let i = 0; i < secondary.length; i++) {
    register(secondary[i]);
  }
  const out: CommentItem[] = [];
  const emitted: Set<string> = new Set<string>();
  const emitTops = (list: CommentItem[]): void => {
    for (let i = 0; i < list.length; i++) {
      const best: CommentItem | undefined = bestByRpid.get(list[i].rpid);
      if (best !== undefined && best.isTop && !emitted.has(best.rpid)) {
        emitted.add(best.rpid);
        out.push(best);
      }
    }
  };
  const emitNormals = (list: CommentItem[]): void => {
    for (let i = 0; i < list.length; i++) {
      const best: CommentItem | undefined = bestByRpid.get(list[i].rpid);
      if (best !== undefined && !emitted.has(best.rpid)) {
        emitted.add(best.rpid);
        out.push(best);
      }
    }
  };
  emitTops(primary);
  emitTops(secondary);
  emitNormals(primary);
  emitNormals(secondary);
  return out;
}
