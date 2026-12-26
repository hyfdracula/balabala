import { CommentItem } from '../../common/Types';
import {
  diffLocalBlocklistSnapshots,
  LocalBlocklistDiff,
  LocalBlocklistSnapshot,
  shouldReloadCommentsOnFilterChange
} from '../../core/comment/CommentThreadHelpers';
import {
  computeSubReplyScrollRefineDeltaVp,
  SUB_REPLY_SCROLL_MIN_EFFECTIVE_VP
} from '../../core/comment/SubReplyScrollRestore';
import {
  STORY_COMMENT_SORT_HOT,
  STORY_COMMENT_SORT_TIME,
  storyNormalizeCommentSortMode
} from './StoryCommentSortSwipe';

/**
 * 竖屏视频（Story）评论区跨抽屉收起/重开会话缓存与滚动位置恢复纯逻辑模块（零 HarmonyOS SDK 依赖，可 Node 秒级单测）：
 * - 解决 HarmonyOS `bindSheet` 收起销毁子组件 `StoryCommentSheetView`、重开新建实例导致的回顶与重复首屏拉取问题；
 * - 按 `oid` 维度以有界 LRU 缓存「按热度 / 按时间」双页签已加载分页数据、展开/AI 折叠态与语义+几何滚动锚点；
 * - 采用与 `SubReplyScrollRestore` 同源的三层锚点方案（首条可见评论 `rpid` + 列表下标降级 + `itemTopY` 相对偏移），
 *   配合 `List({ initialIndex })` 首帧直达与 `scrollBy` 像素微调，兼顾零闪顶、拉黑/删评回锚与多端/半屏铺满尺寸变化。
 */

export const STORY_COMMENT_CACHE_MAX_OIDS: number = 3;
export const STORY_COMMENT_SCROLL_MIN_EFFECTIVE_VP: number = SUB_REPLY_SCROLL_MIN_EFFECTIVE_VP;

export type StoryCommentScrollAnchorKind = 'comment' | 'footer';

export interface StoryCommentScrollSnapshot {
  /** 所属视频 oid，防止跨视频串台 */
  oid: string;
  /** 排序模式（3=按热度，2=按时间） */
  sortMode: number;
  /** 首条可见项类型（主评论项或底部页脚） */
  anchorKind: StoryCommentScrollAnchorKind;
  /** 当 anchorKind === 'comment' 时记录首条可见评论 rpid，免疫拉黑/删评/换行重排 */
  anchorRpid: string;
  /** 捕获时 List 首条可见下标（作为原评论被删除/拉黑时的安全降级下标） */
  listIndex: number;
  /** 捕获时是否成功测得该项相对 List 容器的顶部 Y 坐标 */
  hasItemTopY: boolean;
  /** 捕获时该项相对 List 容器的顶部 Y 坐标（vp） */
  itemTopY: number;
  /** 捕获时 Scroller.currentOffset().yOffset（vp），仅作 index === 0 且无 itemTopY 时的兜底 */
  yOffset: number;
}

export interface StoryCommentScrollRestoreTarget {
  /** 是否需要执行滚动恢复（原位置已在顶部或快照不匹配时返回 false） */
  shouldRestore: boolean;
  /** 供 List({ initialIndex }) 与 scrollToIndex 使用的安全目标下标 */
  targetIndex: number;
  /** 是否精准命中原锚点（降级到兜底下标时不复用旧项的 itemTopY 微调） */
  exactAnchorMatch: boolean;
  /** 是否携带可复用的原项相对顶部 Y 坐标 */
  hasItemTopY: boolean;
  /** 原项捕获时的相对顶部 Y 坐标（vp） */
  itemTopY: number;
  /** 无法取得 itemTopY 且目标为 0 号项时的兜底总偏移（vp） */
  fallbackYOffset: number;
}

export interface StoryCommentPaneScrollState {
  /** 由 List.onScrollIndex 持续刷新的实时首条可见下标（普通对象，零 @State 重绘开销） */
  liveStartIndex: number;
  /** List 当前已测量视口高度（vp），> 0 表示该页签列表已完成布局并可安全读取 Scroller */
  listViewportH: number;
  /** 待恢复的滚动快照（供 initialIndex 与 onAreaChange 微调消费，恢复完成或用户触控后置空） */
  pendingRestore: StoryCommentScrollSnapshot | null;
  /** 最近一次在列表存活期间捕获的滚动快照（作为退场后或未渲染离屏页签的保底） */
  lastCaptured: StoryCommentScrollSnapshot | null;
}

export interface StoryCommentFeedCacheEntry {
  sortMode: number;
  comments: CommentItem[];
  page: number;
  hasMore: boolean;
  loaded: boolean;
  closed: boolean;
  loadError: string;
  filteredOutCount: number;
  scroll: StoryCommentScrollSnapshot | null;
}

export interface StoryCommentCacheFilterContext {
  loginCookieMid: number;
  aiFilterMode: string;
  aiConfigSig: string;
  dropFilterSig: string;
  blocklistSnap: LocalBlocklistSnapshot;
}

export interface StoryCommentOidSession {
  oid: string;
  hot: StoryCommentFeedCacheEntry;
  time: StoryCommentFeedCacheEntry;
  commentServerTotal: number;
  commentClosed: boolean;
  expandedCommentIds: string[];
  unfoldedAiCommentIds: string[];
  lastJumpedKey: string;
  lastJumpedSec: number;
  filterCtx: StoryCommentCacheFilterContext;
}

export type StoryCommentCacheValidationAction =
  'reuse' | 'filter_local_blocks' | 'reapply_ai_filter' | 'invalidate_reload';

export function createStoryCommentPaneScrollState(): StoryCommentPaneScrollState {
  return {
    liveStartIndex: 0,
    listViewportH: 0,
    pendingRestore: null,
    lastCaptured: null
  };
}

export function resetStoryCommentPaneScrollState(state: StoryCommentPaneScrollState): void {
  state.liveStartIndex = 0;
  state.listViewportH = 0;
  state.pendingRestore = null;
  state.lastCaptured = null;
}

export function clearStoryCommentPaneScrollAnchor(state: StoryCommentPaneScrollState): void {
  state.liveStartIndex = 0;
  state.pendingRestore = null;
  state.lastCaptured = null;
}

export function createEmptyStoryCommentFeedCache(sortMode: number): StoryCommentFeedCacheEntry {
  return {
    sortMode: storyNormalizeCommentSortMode(sortMode),
    comments: [],
    page: 1,
    hasMore: true,
    loaded: false,
    closed: false,
    loadError: '',
    filteredOutCount: 0,
    scroll: null
  };
}

export function cloneStoryCommentScrollSnapshot(
  snap: StoryCommentScrollSnapshot | null
): StoryCommentScrollSnapshot | null {
  if (snap === null) {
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

/**
 * 捕获 Story 主评论列表的语义+几何滚动快照：
 * - 位于列表最顶部（`firstVisibleIndex === 0` 且无明显向下偏移）时返回 `null`，避免无意义滚动介入；
 * - 若首条可见项为主评论，记录其 `rpid` 以便重开时跨拉黑/删评/宽窄屏变化精准回锚。
 */
export function captureStoryCommentScrollSnapshot(
  oid: string,
  sortMode: number,
  comments: CommentItem[],
  firstVisibleIndex: number,
  hasItemTopY: boolean,
  itemTopY: number,
  yOffset: number
): StoryCommentScrollSnapshot | null {
  const cleanOid: string = oid.trim();
  if (cleanOid === '' || comments.length === 0) {
    return null;
  }
  const normSort: number = storyNormalizeCommentSortMode(sortMode);
  const safeStart: number = Number.isFinite(firstVisibleIndex) && firstVisibleIndex > 0
    ? Math.floor(firstVisibleIndex) : 0;
  const safeYOffset: number = Number.isFinite(yOffset) && yOffset > 0 ? yOffset : 0;
  const validTopY: boolean = hasItemTopY && Number.isFinite(itemTopY);
  const safeTopY: number = validTopY ? itemTopY : 0;

  if (safeStart === 0 && safeYOffset <= STORY_COMMENT_SCROLL_MIN_EFFECTIVE_VP &&
    (!validTopY || safeTopY >= -STORY_COMMENT_SCROLL_MIN_EFFECTIVE_VP)) {
    return null;
  }

  let anchorKind: StoryCommentScrollAnchorKind;
  let anchorRpid: string = '';
  if (safeStart < comments.length) {
    anchorKind = 'comment';
    anchorRpid = comments[safeStart].rpid;
  } else {
    anchorKind = 'footer';
  }

  return {
    oid: cleanOid,
    sortMode: normSort,
    anchorKind: anchorKind,
    anchorRpid: anchorRpid,
    listIndex: safeStart,
    hasItemTopY: validTopY,
    itemTopY: safeTopY,
    yOffset: safeYOffset
  };
}

/**
 * 结算重新挂载后的 Story 主评论 `List` 恢复目标：
 * - 严格校验 `oid` 与 `sortMode` 一致，杜绝跨视频或跨「按热度/按时间」页签串台；
 * - 优先按 `anchorRpid` 在当前评论数组中重定位下标；若原评论已被拉黑/删除，则降级钳制到安全有效下标并关闭 `exactAnchorMatch`。
 */
export function resolveStoryCommentScrollRestoreTarget(
  snapshot: StoryCommentScrollSnapshot | null,
  currentOid: string,
  currentSortMode: number,
  comments: CommentItem[],
  hasFooter: boolean = true
): StoryCommentScrollRestoreTarget {
  const emptyTarget: StoryCommentScrollRestoreTarget = {
    shouldRestore: false,
    targetIndex: 0,
    exactAnchorMatch: false,
    hasItemTopY: false,
    itemTopY: 0,
    fallbackYOffset: 0
  };
  if (snapshot === null || comments.length === 0) {
    return emptyTarget;
  }
  const cleanOid: string = currentOid.trim();
  const normSort: number = storyNormalizeCommentSortMode(currentSortMode);
  if (cleanOid === '' || snapshot.oid !== cleanOid || storyNormalizeCommentSortMode(snapshot.sortMode) !== normSort) {
    return emptyTarget;
  }
  const totalListItems: number = comments.length + (hasFooter ? 1 : 0);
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
      targetIndex = foundIdx;
      exactAnchorMatch = true;
    } else {
      targetIndex = Math.max(0, Math.min(totalListItems - 1, snapshot.listIndex));
      exactAnchorMatch = false;
    }
  } else {
    targetIndex = Math.max(0, totalListItems - 1);
    exactAnchorMatch = false;
  }

  const hasSubItemShift: boolean = exactAnchorMatch && (
    (snapshot.hasItemTopY && snapshot.itemTopY < -STORY_COMMENT_SCROLL_MIN_EFFECTIVE_VP) ||
    snapshot.yOffset > STORY_COMMENT_SCROLL_MIN_EFFECTIVE_VP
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
 * 计算 `List({ initialIndex })` 首帧对齐后的项内像素级微调位移 `dy`（供 `Scroller.scrollBy(0, dy)` 消费）：
 * 复用 `SubReplyScrollRestore` 同源算法，容器 `padding.top` 在差值中自动消去并按项高/视口安全钳制。
 */
export function computeStoryCommentScrollRefineDeltaVp(
  currentItemTopY: number,
  savedItemTopY: number,
  itemHeightVp: number,
  viewportHeightVp: number
): number {
  return computeSubReplyScrollRefineDeltaVp(currentItemTopY, savedItemTopY, itemHeightVp, viewportHeightVp);
}

/**
 * 决策在捕获滚动快照时该页签应采用的最终快照：
 * - 若 `pendingRestore` 尚未被该页签消费（例如快速连续开关抽屉，或另一排序页签从未滑过去完成布局），直接保留 `pendingRestore`，
 *   避免用未布局/未恢复的 `Scroller` 读出 `0` 覆盖真实记忆位置；
 * - 若允许实时读取（`canReadLiveScroller` 且该页签 `listViewportH > 0`），采用实时捕获结果（包含用户滚回顶部后得到的 `null`）；
 * - 若已进入组件卸载态或离屏页签尚未布局，保留 `lastCaptured` 作为可靠保底。
 */
export function selectStoryCommentScrollSnapshotForSave(
  state: StoryCommentPaneScrollState,
  canReadLiveScroller: boolean,
  liveCaptured: StoryCommentScrollSnapshot | null
): StoryCommentScrollSnapshot | null {
  if (state.pendingRestore !== null) {
    return cloneStoryCommentScrollSnapshot(state.pendingRestore);
  }
  if (canReadLiveScroller && state.listViewportH > 0) {
    return cloneStoryCommentScrollSnapshot(liveCaptured);
  }
  return cloneStoryCommentScrollSnapshot(state.lastCaptured);
}

/**
 * 校验缓存会话与当前登录态、AI 评论过滤与本地拉黑规则的一致性：
 * - 登录账号变化 -> 失效重拉；
 * - 过滤与拉黑无变化 -> 直接零成本复用；
 * - 仅单调新增拉黑用户 -> 就地剔除被拉黑评论并保留滚动锚点；
 * - 解除拉黑或变更破坏性筛选规则（`hide` 模式/丢弃规则变更等）-> 失效重拉；
 * - 仅非破坏性 AI 展示模式变更（如 `fold` <-> `tag`）-> 本地重算 AI 标记并保留滚动锚点。
 */
export function resolveStoryCommentCacheValidation(
  session: StoryCommentOidSession,
  currentCtx: StoryCommentCacheFilterContext
): StoryCommentCacheValidationAction {
  if (session.filterCtx.loginCookieMid !== currentCtx.loginCookieMid) {
    return 'invalidate_reload';
  }
  const blockDiff: LocalBlocklistDiff = diffLocalBlocklistSnapshots(
    session.filterCtx.blocklistSnap,
    currentCtx.blocklistSnap
  );
  const aiOrDropChanged: boolean =
    session.filterCtx.aiConfigSig !== currentCtx.aiConfigSig ||
    session.filterCtx.dropFilterSig !== currentCtx.dropFilterSig;
  if (!aiOrDropChanged && blockDiff === 'unchanged') {
    return 'reuse';
  }
  if (!aiOrDropChanged && blockDiff === 'added_only') {
    return 'filter_local_blocks';
  }
  if (blockDiff === 'removed') {
    return 'invalidate_reload';
  }
  const hotNeedReload: boolean = session.hot.loaded && shouldReloadCommentsOnFilterChange(
    session.filterCtx.aiFilterMode,
    session.filterCtx.dropFilterSig,
    currentCtx.dropFilterSig,
    session.hot.comments.length,
    session.hot.filteredOutCount,
    session.hot.loadError,
    blockDiff
  );
  const timeNeedReload: boolean = session.time.loaded && shouldReloadCommentsOnFilterChange(
    session.filterCtx.aiFilterMode,
    session.filterCtx.dropFilterSig,
    currentCtx.dropFilterSig,
    session.time.comments.length,
    session.time.filteredOutCount,
    session.time.loadError,
    blockDiff
  );
  if (hotNeedReload || timeNeedReload) {
    return 'invalidate_reload';
  }
  return 'reapply_ai_filter';
}

/**
 * Story 单页面会话内有界 LRU 评论缓存存储（默认最多保留最近 3 个视频的评论分页与滚动锚点）：
 * - 挂在宿主 `StoryCommentSheetController` 上，跨 `bindSheet` 销毁/重建存活，离页 `dispose()` 时全量释放；
 * - 按 `oid` 严格隔离，切视频天然开启新位置，滑回相邻视频仍可恢复原浏览位，且内存严格有界。
 */
export class StoryCommentSessionStore {
  private readonly maxOids: number;
  private entries: StoryCommentOidSession[] = [];

  constructor(maxOids: number = STORY_COMMENT_CACHE_MAX_OIDS) {
    this.maxOids = Number.isFinite(maxOids) && maxOids >= 1 ? Math.floor(maxOids) : STORY_COMMENT_CACHE_MAX_OIDS;
  }

  size(): number {
    return this.entries.length;
  }

  get(oid: string): StoryCommentOidSession | null {
    const cleanOid: string = oid.trim();
    if (cleanOid === '') {
      return null;
    }
    const idx: number = this.findIndex(cleanOid);
    if (idx < 0) {
      return null;
    }
    const found: StoryCommentOidSession = this.entries[idx];
    if (idx !== this.entries.length - 1) {
      this.entries.splice(idx, 1);
      this.entries.push(found);
    }
    return found;
  }

  put(session: StoryCommentOidSession): void {
    const cleanOid: string = session.oid.trim();
    if (cleanOid === '') {
      return;
    }
    const normalized: StoryCommentOidSession = {
      oid: cleanOid,
      hot: this.cloneFeedEntry(session.hot, STORY_COMMENT_SORT_HOT),
      time: this.cloneFeedEntry(session.time, STORY_COMMENT_SORT_TIME),
      commentServerTotal: Math.max(0, Math.floor(Number.isFinite(session.commentServerTotal) ? session.commentServerTotal : 0)),
      commentClosed: session.commentClosed === true,
      expandedCommentIds: session.expandedCommentIds.slice(),
      unfoldedAiCommentIds: session.unfoldedAiCommentIds.slice(),
      lastJumpedKey: session.lastJumpedKey,
      lastJumpedSec: session.lastJumpedSec,
      filterCtx: {
        loginCookieMid: session.filterCtx.loginCookieMid,
        aiFilterMode: session.filterCtx.aiFilterMode,
        aiConfigSig: session.filterCtx.aiConfigSig,
        dropFilterSig: session.filterCtx.dropFilterSig,
        blocklistSnap: {
          mids: session.filterCtx.blocklistSnap.mids.slice(),
          names: session.filterCtx.blocklistSnap.names.slice(),
          sig: session.filterCtx.blocklistSnap.sig
        }
      }
    };
    const idx: number = this.findIndex(cleanOid);
    if (idx >= 0) {
      this.entries.splice(idx, 1);
    }
    this.entries.push(normalized);
    while (this.entries.length > this.maxOids) {
      this.entries.shift();
    }
  }

  remove(oid: string): void {
    const cleanOid: string = oid.trim();
    if (cleanOid === '') {
      return;
    }
    const idx: number = this.findIndex(cleanOid);
    if (idx >= 0) {
      this.entries.splice(idx, 1);
    }
  }

  clear(): void {
    this.entries = [];
  }

  private findIndex(oid: string): number {
    for (let i = 0; i < this.entries.length; i++) {
      if (this.entries[i].oid === oid) {
        return i;
      }
    }
    return -1;
  }

  private cloneFeedEntry(src: StoryCommentFeedCacheEntry, fallbackSort: number): StoryCommentFeedCacheEntry {
    return {
      sortMode: storyNormalizeCommentSortMode(src.sortMode > 0 ? src.sortMode : fallbackSort),
      comments: src.comments.slice(),
      page: Number.isFinite(src.page) && src.page >= 1 ? Math.floor(src.page) : 1,
      hasMore: src.hasMore === true,
      loaded: src.loaded === true,
      closed: src.closed === true,
      loadError: src.loadError,
      filteredOutCount: Number.isFinite(src.filteredOutCount) && src.filteredOutCount > 0
        ? Math.floor(src.filteredOutCount) : 0,
      scroll: cloneStoryCommentScrollSnapshot(src.scroll)
    };
  }
}
