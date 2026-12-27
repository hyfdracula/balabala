import { CommentItem } from '../../common/Types';
import {
  diffLocalBlocklistSnapshots,
  LocalBlocklistDiff,
  LocalBlocklistSnapshot,
  shouldReloadCommentsOnFilterChange
} from '../../core/comment/CommentThreadHelpers';
import {
  computeSubReplyScrollRefineDeltaVp,
  SUB_REPLY_SCROLL_MIN_EFFECTIVE_VP,
  SubReplyScrollSnapshot,
  SubReplyScrollState
} from '../../core/comment/SubReplyScrollRestore';

/**
 * 播放页评论区跨页内视频切换（点击评论视频/番剧链接 -> 返回上一视频 `popVideoHistory`）
 * 的评论分页快照与三层语义滚动位置恢复纯逻辑模块（零 HarmonyOS SDK 依赖，可 Node 秒级单测）：
 * - 在 `captureCurrentVideoHistoryEntry()` 时捕获主评论分页、排序、展开/AI 折叠态、筛选上下文、
 *   语义+几何滚动锚点（首条可见评论 `rpid` + 列表下标降级 + 归一化 `itemTopY`）以及楼中楼/查看对话快照；
 * - 归一化 `itemTopY`（减去 `contentStartOffset`）与 `yOffset`（加上 `contentStartOffset`），
 *   天然兼容信息区沉浸光感模式（`contentStartOffset > 0`）、常规竖屏（`scrollableSortBar` 占 0 号前导项）、
 *   折叠屏/平板双栏与全屏侧边评论抽屉之间的无缝跨形态恢复；
 * - 返回时校验登录态、拉黑名单与 AI/过滤规则变更：无变更零成本秒还原，新增拉黑就地剔除并保留锚点，
 *   非破坏性 AI 展示模式变更就地重算并保留锚点，登录态变化或破坏性筛选/解拉黑时安全回退重拉。
 */

export const PLAYER_COMMENT_SCROLL_MIN_EFFECTIVE_VP: number = SUB_REPLY_SCROLL_MIN_EFFECTIVE_VP;

export type PlayerCommentScrollAnchorKind = 'leading' | 'comment' | 'footer';

export interface PlayerCommentScrollSnapshot {
  /** 所属评论区 oid，防止跨视频串台 */
  oid: string;
  /** 排序模式（3=按热度，2=按时间） */
  sortMode: number;
  /** 首条可见项类型：可滚动排序栏前导项、主评论项或底部页脚 */
  anchorKind: PlayerCommentScrollAnchorKind;
  /** 当 anchorKind === 'comment' 时记录首条可见主评论 rpid，免疫拉黑/删评/折叠屏换行重排 */
  anchorRpid: string;
  /** 捕获时 List 首条可见项下标（原评论被删除/拉黑时的安全降级下标） */
  listIndex: number;
  /** 捕获时是否成功测得该项相对内容起点（`rect.y - contentStartOffset`）的顶部 Y 坐标 */
  hasItemTopY: boolean;
  /** 捕获时该项相对 List 内容起点的归一化顶部 Y 坐标（vp，已消除 `contentStartOffset`） */
  itemTopY: number;
  /** 捕获时已消除 `contentStartOffset` 的距顶滚动距离（vp），仅作 index === 0 且无 itemTopY 时的兜底 */
  yOffset: number;
}

export interface PlayerCommentScrollRestoreTarget {
  /** 是否需要执行滚动恢复（原位置已在顶部或快照不匹配时返回 false） */
  shouldRestore: boolean;
  /** 供 List({ initialIndex }) 与 scrollToIndex 使用的安全目标下标（已含当前布局的 leadingCount） */
  targetIndex: number;
  /** 是否精准命中原锚点（降级到兜底下标时不复用旧项的 itemTopY 微调） */
  exactAnchorMatch: boolean;
  /** 是否携带可复用的归一化原项顶部 Y 坐标 */
  hasItemTopY: boolean;
  /** 归一化原项相对顶部 Y 坐标（vp） */
  itemTopY: number;
  /** 无法取得 itemTopY 且目标为 0 号项时的兜底距顶偏移（vp） */
  fallbackYOffset: number;
}

export interface PlayerCommentScrollState {
  /** 由 List.onScrollIndex 持续刷新的实时首条可见下标（普通非响应式对象，零 @State 重绘开销） */
  liveStartIndex: number;
  /** List 当前已测量视口高度（vp），> 0 表示列表已完成布局并可安全读取/调用 Scroller */
  listViewportH: number;
  /** 待恢复的滚动快照（供 initialIndex 与布局后微调消费，恢复完成或用户触控后置空） */
  pendingRestore: PlayerCommentScrollSnapshot | null;
  /** 最近一次在列表存活期间捕获的滚动快照（作为全屏/离屏页签退场前的可靠保底） */
  lastCaptured: PlayerCommentScrollSnapshot | null;
}

export interface PlayerCommentFilterContext {
  loginCookieMid: number;
  aiFilterMode: string;
  aiConfigSig: string;
  dropFilterSig: string;
  blocklistSnap: LocalBlocklistSnapshot;
}

export interface PlayerSubReplyHistorySnapshot {
  root: CommentItem;
  replies: CommentItem[];
  sortMode: number;
  page: number;
  hasMore: boolean;
  hasPrev: boolean;
  forceShowRoot: boolean;
  mainScroll: SubReplyScrollSnapshot | null;
  dialogOpen: boolean;
  dialogId: string;
  dialogAnchorRpid: string;
  dialogReplies: CommentItem[];
  dialogHasMore: boolean;
  dialogNextMinFloor: number;
  dialogNextOffset: string;
  dialogScroll: SubReplyScrollSnapshot | null;
}

export interface PlayerCommentHistorySnapshot {
  oid: string;
  sortMode: number;
  comments: CommentItem[];
  page: number;
  hasMore: boolean;
  closed: boolean;
  serverTotal: number;
  filteredOutCount: number;
  expandedCommentIds: string[];
  unfoldedAiCommentIds: string[];
  scroll: PlayerCommentScrollSnapshot | null;
  filterCtx: PlayerCommentFilterContext;
  subReply: PlayerSubReplyHistorySnapshot | null;
}

export type PlayerCommentHistoryValidationAction =
  'reuse' | 'filter_local_blocks' | 'reapply_ai_filter' | 'invalidate_reload';

export interface PlayerCommentHistoryAssembleInput {
  oid: string;
  commentsLoading: boolean;
  sortMode: number;
  comments: CommentItem[];
  page: number;
  hasMore: boolean;
  closed: boolean;
  serverTotal: number;
  filteredOutCount: number;
  expandedCommentIds: string[];
  unfoldedAiCommentIds: string[];
  scroll: PlayerCommentScrollSnapshot | null;
  filterCtx: PlayerCommentFilterContext;
  reopenSubSheetOnReturn: boolean;
  subRoot: CommentItem | null;
  subReplies: CommentItem[];
  subSortMode: number;
  subPage: number;
  subHasMore: boolean;
  subHasPrev: boolean;
  subForceShowRoot: boolean;
  subScrollState: SubReplyScrollState;
  subDialogOpen: boolean;
  subDialogId: string;
  subDialogAnchorRpid: string;
  subDialogReplies: CommentItem[];
  subDialogHasMore: boolean;
  subDialogNextMinFloor: number;
  subDialogNextOffset: string;
}

export function createPlayerCommentScrollState(): PlayerCommentScrollState {
  return {
    liveStartIndex: 0,
    listViewportH: 0,
    pendingRestore: null,
    lastCaptured: null
  };
}

/** 销毁或路由重绑时彻底重置全部游标、视口高度与待恢复快照。 */
export function resetPlayerCommentScrollState(state: PlayerCommentScrollState): void {
  state.liveStartIndex = 0;
  state.listViewportH = 0;
  state.pendingRestore = null;
  state.lastCaptured = null;
}

/**
 * 切排序/重拉/切视频时清空锚点游标与快照，但保留 `listViewportH`：
 * 若 List 组件未被销毁重建（例如复用现成列表），保留已测量的视口高度避免后续误判为未布局。
 */
export function clearPlayerCommentScrollAnchor(state: PlayerCommentScrollState): void {
  state.liveStartIndex = 0;
  state.pendingRestore = null;
  state.lastCaptured = null;
}

export function clonePlayerCommentScrollSnapshot(
  snap: PlayerCommentScrollSnapshot | null | undefined
): PlayerCommentScrollSnapshot | null {
  if (snap === null || snap === undefined) {
    return null;
  }
  return {
    oid: snap.oid,
    sortMode: snap.sortMode,
    anchorKind: snap.anchorKind,
    anchorRpid: snap.anchorRpid,
    listIndex: snap.listIndex,
    hasItemTopY: snap.hasItemTopY,
    itemTopY: snap.itemTopY,
    yOffset: snap.yOffset
  };
}

export function cloneSubReplyScrollSnapshot(
  snap: SubReplyScrollSnapshot | null | undefined
): SubReplyScrollSnapshot | null {
  if (snap === null || snap === undefined) {
    return null;
  }
  return {
    rootRpid: snap.rootRpid,
    dialogId: snap.dialogId,
    anchorKind: snap.anchorKind,
    anchorRpid: snap.anchorRpid,
    listIndex: snap.listIndex,
    hasItemTopY: snap.hasItemTopY,
    itemTopY: snap.itemTopY,
    yOffset: snap.yOffset
  };
}

/**
 * 捕获播放页主评论区 / 全屏评论抽屉的语义+几何滚动快照：
 * - 自动对 `rawItemTopY` 与 `rawYOffset` 扣除/补齐 `contentStartOffset`，
 *   确保沉浸光感模式（`contentStartOffset > 0`）下位于顶部的列表返回 `null`，且轻微下滑也能被精准捕获；
 * - 正确扣除可滚动排序栏前导项 `leadingCount`（竖屏/短外屏为 1，双栏/全屏抽屉为 0），
 *   使 `anchorRpid` 严格对应真实可见主评论。
 */
export function capturePlayerCommentScrollSnapshot(
  oid: string,
  sortMode: number,
  comments: CommentItem[],
  leadingCount: number,
  firstVisibleIndex: number,
  hasItemTopY: boolean,
  rawItemTopY: number,
  rawYOffset: number,
  contentStartOffset: number = 0
): PlayerCommentScrollSnapshot | null {
  const cleanOid: string = oid.trim();
  if (cleanOid === '' || comments.length === 0) {
    return null;
  }
  const safeStartOffset: number = Number.isFinite(contentStartOffset) && contentStartOffset > 0
    ? contentStartOffset : 0;
  const safeLeading: number = Number.isFinite(leadingCount) && leadingCount > 0
    ? Math.floor(leadingCount) : 0;
  const safeStart: number = Number.isFinite(firstVisibleIndex) && firstVisibleIndex > 0
    ? Math.floor(firstVisibleIndex) : 0;
  const normYOffsetRaw: number = Number.isFinite(rawYOffset) ? (rawYOffset + safeStartOffset) : 0;
  const safeYOffset: number = normYOffsetRaw > 0 ? normYOffsetRaw : 0;
  const validTopY: boolean = hasItemTopY && Number.isFinite(rawItemTopY);
  const normTopY: number = validTopY ? (rawItemTopY - safeStartOffset) : 0;

  if (safeStart === 0 && safeYOffset <= PLAYER_COMMENT_SCROLL_MIN_EFFECTIVE_VP &&
    (!validTopY || normTopY >= -PLAYER_COMMENT_SCROLL_MIN_EFFECTIVE_VP)) {
    return null;
  }

  let anchorKind: PlayerCommentScrollAnchorKind;
  let anchorRpid: string = '';
  if (safeStart < safeLeading) {
    anchorKind = 'leading';
  } else if (safeStart < safeLeading + comments.length) {
    anchorKind = 'comment';
    anchorRpid = comments[safeStart - safeLeading].rpid;
  } else {
    anchorKind = 'footer';
  }

  return {
    oid: cleanOid,
    sortMode: sortMode === 2 ? 2 : 3,
    anchorKind: anchorKind,
    anchorRpid: anchorRpid,
    listIndex: safeStart,
    hasItemTopY: validTopY,
    itemTopY: normTopY,
    yOffset: safeYOffset
  };
}

/**
 * 结算返回上一视频后的主评论 `List` 恢复目标：
 * - 严格校验 `oid` 与 `sortMode` 一致，杜绝跨视频或跨热度/时间排序串台；
 * - 优先按 `anchorRpid` 重定位并加上当前布局的 `leadingCount`（自动适应竖屏 <-> 折叠屏双栏 <-> 全屏抽屉的 `scrollableSortBar` 变化）；
 * - 原评论被拉黑或删除时安全降级至有效下标，并关闭 `exactAnchorMatch` 避免复用旧项高度微调。
 */
export function resolvePlayerCommentScrollRestoreTarget(
  snapshot: PlayerCommentScrollSnapshot | null | undefined,
  currentOid: string,
  currentSortMode: number,
  comments: CommentItem[],
  leadingCount: number,
  hasFooter: boolean = true
): PlayerCommentScrollRestoreTarget {
  const emptyTarget: PlayerCommentScrollRestoreTarget = {
    shouldRestore: false,
    targetIndex: 0,
    exactAnchorMatch: false,
    hasItemTopY: false,
    itemTopY: 0,
    fallbackYOffset: 0
  };
  if (snapshot === null || snapshot === undefined || comments.length === 0) {
    return emptyTarget;
  }
  const cleanOid: string = currentOid.trim();
  const normCurSort: number = currentSortMode === 2 ? 2 : 3;
  const normSnapSort: number = snapshot.sortMode === 2 ? 2 : 3;
  if (cleanOid === '' || snapshot.oid !== cleanOid || normSnapSort !== normCurSort) {
    return emptyTarget;
  }
  const safeLeading: number = Number.isFinite(leadingCount) && leadingCount > 0
    ? Math.floor(leadingCount) : 0;
  const totalListItems: number = safeLeading + comments.length + (hasFooter ? 1 : 0);
  if (totalListItems <= 0) {
    return emptyTarget;
  }

  let targetIndex: number = 0;
  let exactAnchorMatch: boolean = false;
  if (snapshot.anchorKind === 'comment' && snapshot.anchorRpid !== '') {
    let foundIdx: number = -1;
    for (let i = 0; i < comments.length; i++) {
      if (comments[i].rpid === snapshot.anchorRpid) {
        foundIdx = i;
        break;
      }
    }
    if (foundIdx >= 0) {
      targetIndex = safeLeading + foundIdx;
      exactAnchorMatch = true;
    } else {
      targetIndex = Math.max(0, Math.min(totalListItems - 1, snapshot.listIndex));
      exactAnchorMatch = false;
    }
  } else if (snapshot.anchorKind === 'leading') {
    if (snapshot.listIndex >= 0 && snapshot.listIndex < safeLeading) {
      targetIndex = snapshot.listIndex;
      exactAnchorMatch = true;
    } else {
      targetIndex = Math.max(0, Math.min(totalListItems - 1, safeLeading));
      exactAnchorMatch = false;
    }
  } else {
    targetIndex = Math.max(0, totalListItems - 1);
    exactAnchorMatch = false;
  }

  const hasSubItemShift: boolean = exactAnchorMatch && (
    (snapshot.hasItemTopY && snapshot.itemTopY < -PLAYER_COMMENT_SCROLL_MIN_EFFECTIVE_VP) ||
    snapshot.yOffset > PLAYER_COMMENT_SCROLL_MIN_EFFECTIVE_VP
  );
  const shouldRestore: boolean = targetIndex > 0 || hasSubItemShift;
  if (!shouldRestore) {
    return emptyTarget;
  }

  return {
    shouldRestore: true,
    targetIndex: targetIndex,
    exactAnchorMatch: exactAnchorMatch,
    hasItemTopY: exactAnchorMatch && snapshot.hasItemTopY,
    itemTopY: snapshot.itemTopY,
    fallbackYOffset: exactAnchorMatch ? snapshot.yOffset : 0
  };
}

/**
 * 计算 `List` 粗定位后的项内像素级微调位移 `dy`（供 `Scroller.scrollBy(0, dy)` 消费）：
 * 将当前 `getItemRect(targetIndex).y` 减去 `currentContentStartOffset` 还原到与快照一致的归一化坐标系，
 * 即使离开与返回之间切换了沉浸光感模式或全屏/竖屏抽屉，依然实现像素级精准对齐。
 */
export function computePlayerCommentScrollRefineDeltaVp(
  currentRawItemTopY: number,
  savedNormalizedItemTopY: number,
  itemHeightVp: number,
  viewportHeightVp: number,
  currentContentStartOffset: number = 0
): number {
  if (!Number.isFinite(currentRawItemTopY) || !Number.isFinite(savedNormalizedItemTopY)) {
    return 0;
  }
  const safeStartOffset: number = Number.isFinite(currentContentStartOffset) && currentContentStartOffset > 0
    ? currentContentStartOffset : 0;
  const currentNormalizedTopY: number = currentRawItemTopY - safeStartOffset;
  return computeSubReplyScrollRefineDeltaVp(
    currentNormalizedTopY,
    savedNormalizedItemTopY,
    itemHeightVp,
    viewportHeightVp
  );
}

/**
 * 决策在捕获当前视频历史条目时应保存的评论滚动快照：
 * - 若 `pendingRestore` 尚未被消费（例如连续快速跳转/返回、或评论页签离屏尚未完成布局），保留 `pendingRestore` 防止被 0 覆盖；
 * - 若允许实时读取且列表当前已完成布局（`listViewportH > 0`），采用实时捕获值（含用户滚回顶部得到的 `null`）；
 * - 否则回落到列表存活期间最近一次 `lastCaptured`。
 */
export function selectPlayerCommentScrollSnapshotForSave(
  state: PlayerCommentScrollState,
  canReadLiveScroller: boolean,
  liveCaptured: PlayerCommentScrollSnapshot | null
): PlayerCommentScrollSnapshot | null {
  if (state.pendingRestore !== null) {
    return clonePlayerCommentScrollSnapshot(state.pendingRestore);
  }
  if (canReadLiveScroller && state.listViewportH > 0) {
    return clonePlayerCommentScrollSnapshot(liveCaptured);
  }
  return clonePlayerCommentScrollSnapshot(state.lastCaptured);
}

/** 组装播放页历史栈条目的评论区完整快照（含主评论分页、滚动锚点、筛选上下文与楼中楼/查看对话快照）。 */
export function assemblePlayerCommentHistorySnapshot(
  input: PlayerCommentHistoryAssembleInput
): PlayerCommentHistorySnapshot | null {
  const cleanOid: string = input.oid.trim();
  if (cleanOid === '' || input.commentsLoading || input.comments.length === 0) {
    return null;
  }
  let subSnap: PlayerSubReplyHistorySnapshot | null = null;
  if (input.reopenSubSheetOnReturn && input.subRoot !== null) {
    subSnap = {
      root: input.subRoot,
      replies: input.subReplies.slice(),
      sortMode: input.subSortMode,
      page: input.subPage,
      hasMore: input.subHasMore,
      hasPrev: input.subHasPrev,
      forceShowRoot: input.subForceShowRoot,
      mainScroll: cloneSubReplyScrollSnapshot(input.subScrollState.pendingMainRestore),
      dialogOpen: input.subDialogOpen && input.subDialogId !== '',
      dialogId: input.subDialogId,
      dialogAnchorRpid: input.subDialogAnchorRpid,
      dialogReplies: input.subDialogReplies.slice(),
      dialogHasMore: input.subDialogHasMore,
      dialogNextMinFloor: input.subDialogNextMinFloor,
      dialogNextOffset: input.subDialogNextOffset,
      dialogScroll: cloneSubReplyScrollSnapshot(input.subScrollState.pendingDialogRestore)
    };
  }
  return {
    oid: cleanOid,
    sortMode: input.sortMode,
    comments: input.comments.slice(),
    page: input.page,
    hasMore: input.hasMore,
    closed: input.closed,
    serverTotal: input.serverTotal,
    filteredOutCount: input.filteredOutCount,
    expandedCommentIds: input.expandedCommentIds.slice(),
    unfoldedAiCommentIds: input.unfoldedAiCommentIds.slice(),
    scroll: clonePlayerCommentScrollSnapshot(input.scroll),
    filterCtx: input.filterCtx,
    subReply: subSnap
  };
}

/**
 * 校验历史条目中保存的评论快照与当前登录态、拉黑名单及 AI/过滤配置的一致性：
 * - 登录账号变更 -> 失效重拉；
 * - 筛选与拉黑均无变化 -> 直接零开销复用；
 * - 仅新增拉黑用户 -> 就地剔除被拉黑评论并保留语义滚动锚点；
 * - 解除拉黑或变更破坏性筛选规则（`hide` / 关键词丢弃规则）-> 失效重拉；
 * - 仅非破坏性 AI 展示模式变化（如 `fold` <-> `tag`）-> 就地重算 AI 标签并保留滚动锚点。
 */
export function resolvePlayerCommentHistoryValidation(
  snapshot: PlayerCommentHistorySnapshot | null | undefined,
  currentCtx: PlayerCommentFilterContext
): PlayerCommentHistoryValidationAction {
  if (snapshot === null || snapshot === undefined || snapshot.oid.trim() === '' || snapshot.comments.length === 0) {
    return 'invalidate_reload';
  }
  if (snapshot.filterCtx.loginCookieMid !== currentCtx.loginCookieMid) {
    return 'invalidate_reload';
  }
  const blockDiff: LocalBlocklistDiff = diffLocalBlocklistSnapshots(
    snapshot.filterCtx.blocklistSnap,
    currentCtx.blocklistSnap
  );
  const aiOrDropChanged: boolean =
    snapshot.filterCtx.aiConfigSig !== currentCtx.aiConfigSig ||
    snapshot.filterCtx.dropFilterSig !== currentCtx.dropFilterSig;
  if (!aiOrDropChanged && blockDiff === 'unchanged') {
    return 'reuse';
  }
  if (!aiOrDropChanged && blockDiff === 'added_only') {
    return 'filter_local_blocks';
  }
  if (blockDiff === 'removed') {
    return 'invalidate_reload';
  }
  const needReload: boolean = shouldReloadCommentsOnFilterChange(
    snapshot.filterCtx.aiFilterMode,
    snapshot.filterCtx.dropFilterSig,
    currentCtx.dropFilterSig,
    snapshot.comments.length,
    snapshot.filteredOutCount,
    '',
    blockDiff
  );
  if (needReload) {
    return 'invalidate_reload';
  }
  return 'reapply_ai_filter';
}

/**
 * 判定历史返回恢复评论后，会话加载阶段（`loadBangumiSession` / `triggerSecondaryLoads`）是否应跳过评论重拉：
 * 仅当已还原的 `loadedCommentOid` 与目标 `targetOid` 严格一致且具备有效列表（或显式关闭评论区）时跳过。
 */
export function shouldSkipCommentReloadForRestoredHistory(
  loadedCommentOid: string,
  targetOid: string,
  commentsCount: number,
  commentClosed: boolean
): boolean {
  const cleanLoaded: string = loadedCommentOid.trim();
  const cleanTarget: string = targetOid.trim();
  if (cleanLoaded === '' || cleanTarget === '' || cleanLoaded !== cleanTarget) {
    return false;
  }
  return commentsCount > 0 || commentClosed;
}

/** 统一武装播放页主评论与全屏评论抽屉的待恢复滚动锚点（先清旧锚点防跨视频串台）。 */
export function armPlayerCommentScrollStatesForRestore(
  mainState: PlayerCommentScrollState,
  fsState: PlayerCommentScrollState,
  scrollSnap: PlayerCommentScrollSnapshot | null | undefined,
  isFsDrawerOpen: boolean
): void {
  clearPlayerCommentScrollAnchor(mainState);
  clearPlayerCommentScrollAnchor(fsState);
  const restoredScroll: PlayerCommentScrollSnapshot | null = clonePlayerCommentScrollSnapshot(scrollSnap);
  mainState.pendingRestore = restoredScroll;
  mainState.lastCaptured = clonePlayerCommentScrollSnapshot(restoredScroll);
  if (isFsDrawerOpen) {
    fsState.pendingRestore = clonePlayerCommentScrollSnapshot(restoredScroll);
    fsState.lastCaptured = clonePlayerCommentScrollSnapshot(restoredScroll);
  }
}

export interface PlayerCommentHistoryRestorePlan {
  valid: boolean;
  action: PlayerCommentHistoryValidationAction;
  comments: CommentItem[];
  unfoldedAiCommentIds: string[];
  subReply: PlayerSubReplyHistorySnapshot | null;
}

/**
 * 结算历史评论快照的最终恢复计划（含主评论与楼中楼/查看对话按当前拉黑/AI 过滤策略的同步净化）：
 * - 任一环节被判定为 `invalidate_reload` 或净化后主评论为空（非关评态），返回 `valid: false` 退回常规网络重拉；
 * - 若楼中楼楼主在跳转期间被拉黑，仅放弃重开楼中楼并完整保留主评论区恢复。
 */
export function resolvePlayerCommentHistoryRestorePlan(
  snap: PlayerCommentHistorySnapshot | null | undefined,
  currentCtx: PlayerCommentFilterContext,
  filterBlocked: (list: CommentItem[]) => CommentItem[],
  reapplyAi: (list: CommentItem[]) => CommentItem[]
): PlayerCommentHistoryRestorePlan {
  const action: PlayerCommentHistoryValidationAction = resolvePlayerCommentHistoryValidation(snap, currentCtx);
  if (action === 'invalidate_reload' || snap === null || snap === undefined) {
    return { valid: false, action: action, comments: [], unfoldedAiCommentIds: [], subReply: null };
  }
  const transform = (list: CommentItem[]): CommentItem[] => {
    if (action === 'reuse') {
      return list.slice();
    }
    if (action === 'filter_local_blocks') {
      return filterBlocked(list);
    }
    return reapplyAi(list);
  };
  const nextComments: CommentItem[] = transform(snap.comments);
  if (nextComments.length === 0 && !snap.closed) {
    return { valid: false, action: action, comments: [], unfoldedAiCommentIds: [], subReply: null };
  }
  let nextSub: PlayerSubReplyHistorySnapshot | null = null;
  if (snap.subReply !== null) {
    const sub: PlayerSubReplyHistorySnapshot = snap.subReply;
    const rootAllowed: boolean = action !== 'filter_local_blocks' || filterBlocked([sub.root]).length > 0;
    if (rootAllowed) {
      nextSub = {
        root: sub.root,
        replies: transform(sub.replies),
        sortMode: sub.sortMode,
        page: sub.page,
        hasMore: sub.hasMore,
        hasPrev: sub.hasPrev,
        forceShowRoot: sub.forceShowRoot,
        mainScroll: cloneSubReplyScrollSnapshot(sub.mainScroll),
        dialogOpen: sub.dialogOpen && sub.dialogId !== '',
        dialogId: sub.dialogId,
        dialogAnchorRpid: sub.dialogAnchorRpid,
        dialogReplies: sub.dialogOpen && sub.dialogId !== '' ? transform(sub.dialogReplies) : [],
        dialogHasMore: sub.dialogHasMore,
        dialogNextMinFloor: sub.dialogNextMinFloor,
        dialogNextOffset: sub.dialogNextOffset,
        dialogScroll: cloneSubReplyScrollSnapshot(sub.dialogScroll)
      };
    }
  }
  return {
    valid: true,
    action: action,
    comments: nextComments,
    unfoldedAiCommentIds: action === 'reapply_ai_filter' ? [] : snap.unfoldedAiCommentIds.slice(),
    subReply: nextSub
  };
}

/** 将还原后的楼中楼/查看对话滚动快照装入 `SubReplyScrollState` 供 `PlayerSubReplySheetView` 消费。 */
export function applyRestoredSubReplyScrollState(
  subScrollState: SubReplyScrollState,
  subSnap: PlayerSubReplyHistorySnapshot
): void {
  if (subSnap.dialogOpen && subSnap.dialogId !== '') {
    subScrollState.savedMainBeforeDialog = cloneSubReplyScrollSnapshot(subSnap.mainScroll);
    subScrollState.pendingMainRestore = cloneSubReplyScrollSnapshot(subSnap.mainScroll);
    subScrollState.pendingDialogRestore = cloneSubReplyScrollSnapshot(subSnap.dialogScroll);
  } else {
    subScrollState.savedMainBeforeDialog = null;
    subScrollState.pendingMainRestore = cloneSubReplyScrollSnapshot(subSnap.mainScroll);
    subScrollState.pendingDialogRestore = null;
  }
}
