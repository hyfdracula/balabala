/**
 * 首页信息流（推荐 / 热门 / 番剧 / 直播）触底加载更多纯逻辑规则与状态机（零 HarmonyOS SDK 依赖，可直接单测）：
 * 1. 解决 120Hz 高刷大屏（如平板五列）在底部轻滑/短列表场景下的滚动触发盲区，并在异常/空结果后防 120Hz 重试风暴；
 * 2. 解决推荐流（rcmd）在多轮拉取中因单轮全过滤/全命中 excludeKeys 或游客降级而第 0 轮过早 break、
 *    Web 降级 mid=0 重试误用第 1 页参数覆盖分页响应、默认 Web 源失败无 App 跨源兜底以及 App 下行游标停滞死锁等问题；
 * 3. 解决分页频道（综合热门 / 直播 / 番剧）因服务端 no_more/has_next 缺失、缓存恢复 pageNum 停在 1、
 *    以及整页过滤或榜单漂移全重复导致 pageNum 停滞/闪一下菊花不新增的问题。
 */

export const HOME_LOAD_MORE_MAX_AUTO_ADVANCE_PAGES: number = 3;
export const HOME_LOAD_MORE_ERROR_COOLDOWN_MS: number = 1500;
export const HOME_LOAD_MORE_FRAME_MIN_OFFSET_VP: number = 2;
export const HOME_POOL_LOAD_MORE_BURST_GUARD_MS: number = 420;

export interface RcmdLoopDecisionInput {
  round: number;
  maxRounds: number;
  collectedCount: number;
  targetCount: number;
  minNeeded: number;
  emptyFreshStreak: number;
  sawDegradedRound: boolean;
  hasPersonalizedRound: boolean;
  degradedRounds: number;
}

export interface PagedLoadMoreStepInput {
  currentPageNum: number;
  rawCount: number;
  addedCount: number;
  noMore: boolean;
  error: string;
  consecutiveEmptyPages: number;
  maxAutoAdvancePages?: number;
}

export type PagedLoadMoreAction =
  | 'appended'
  | 'advance_next_page'
  | 'exhausted'
  | 'error'
  | 'retryable_empty';

export interface PagedLoadMoreStepDecision {
  action: PagedLoadMoreAction;
  nextPageNum: number;
  hasMore: boolean;
  nextConsecutiveEmptyPages: number;
}

export type FeedFooterKind = 'hidden' | 'loading' | 'idle' | 'retry' | 'exhausted';

export interface FeedFooterStateInput {
  supportsLoadMore: boolean;
  hasItems: boolean;
  loadingMore: boolean;
  hasMore: boolean;
  loadMoreError: string;
  isBangumi: boolean;
}

export interface FeedFooterState {
  kind: FeedFooterKind;
  text: string;
}

/**
 * 判断 `Scroll.onScrollFrameBegin` 是否应触发触底加载更多：
 * - 将单帧位移阈值从 6vp 降至 2vp，兼容 120Hz 高刷屏常规慢/中速上滑（每帧 2~5vp）；
 * - 覆盖短列表（大屏 5 列仅 15 条内容未满屏）以及已接近底部 180vp 内继续上滑过滚的场景。
 */
export function shouldTriggerFrameBeginLoadMore(
  offset: number,
  lastScrollY: number,
  viewportH: number,
  contentH: number
): boolean {
  if (!Number.isFinite(offset) || offset <= HOME_LOAD_MORE_FRAME_MIN_OFFSET_VP) {
    return false;
  }
  if (!Number.isFinite(viewportH) || !Number.isFinite(contentH) || viewportH <= 100 || contentH <= 100) {
    return false;
  }
  const safeY: number = Number.isFinite(lastScrollY) ? Math.max(0, lastScrollY) : 0;
  return contentH <= (viewportH + 60) || (safeY + viewportH) >= (contentH - 180);
}

/**
 * 判断 `onDidScroll` / `onScrollStop` 触底检测是否满足触发条件：
 * - 距底 <= 320vp，且已实际发生向下滚动（y > 4）或显式短列表触发（forceShortList）或内容总高度不足一屏（大屏多列首屏）；
 * - 避免在 5 列平板刚满一屏（y === 0）时永久无法通过触底回调拉取下一页。
 */
export function shouldTriggerBottomLoadMore(
  y: number,
  viewportH: number,
  contentH: number,
  forceShortList: boolean
): boolean {
  if (!Number.isFinite(viewportH) || !Number.isFinite(contentH) || viewportH <= 100 || contentH <= 100) {
    return false;
  }
  const safeY: number = Number.isFinite(y) ? Math.max(0, y) : 0;
  const remaining: number = contentH - (safeY + viewportH);
  if (remaining > 320) {
    return false;
  }
  const isShortContent: boolean = contentH <= (viewportH + 40);
  return safeY > 4 || forceShortList || isShortContent;
}

/**
 * 自动滚动加载冷却判定：
 * - 加载失败或空结果后，对自动滚动触发施加短冷却（防 120Hz 逐帧重试风暴）；
 * - 用户主动点击底部胶囊（isManual === true）始终立即可重试，不受冷却阻塞。
 */
export function isLoadMoreAutoCooldownActive(
  nowMs: number,
  cooldownUntilMs: number,
  isManual: boolean
): boolean {
  if (isManual) {
    return false;
  }
  if (!Number.isFinite(nowMs) || !Number.isFinite(cooldownUntilMs) || cooldownUntilMs <= 0) {
    return false;
  }
  return nowMs < cooldownUntilMs;
}

/**
 * 推荐流同步命中本地预缓存池加载更多后的同帧防连发门控（#834）：
 * - 命中 `HomeRcmdCache` 池时同步追加并返回，未置位 `loadingMore`，且 `scrollContentH` 需等下一帧 `onSizeChange` 才更新；
 * - 防止 `onScrollFrameBegin`、`onDidScroll` 与 `onScrollEdge(Edge.Bottom)` 在数毫秒内连续二次掏空预缓存池。
 */
export function isPoolLoadMoreBurstGuarded(
  nowMs: number,
  lastPoolAppendAtMs: number,
  isManual: boolean,
  guardMs: number = HOME_POOL_LOAD_MORE_BURST_GUARD_MS
): boolean {
  if (isManual) {
    return false;
  }
  if (!Number.isFinite(nowMs) || !Number.isFinite(lastPoolAppendAtMs) || lastPoolAppendAtMs <= 0) {
    return false;
  }
  const safeGuard: number = Number.isFinite(guardMs) && guardMs > 0 ? guardMs : HOME_POOL_LOAD_MORE_BURST_GUARD_MS;
  return nowMs >= lastPoolAppendAtMs && (nowMs - lastPoolAppendAtMs) < safeGuard;
}

/**
 * 从内存共享缓存恢复分页频道（热门 / 直播 / 番剧）时计算下一页页码：
 * 避免 pageNum 停留在默认值 1，导致首次触底加载重拉第 1 页全重复卡片、白闪一次加载动画。
 */
export function resolveCachedPageNum(cachedCount: number, pageSize: number): number {
  if (!Number.isFinite(cachedCount) || cachedCount <= 0) {
    return 1;
  }
  const safePageSize: number = (Number.isFinite(pageSize) && pageSize > 0) ? Math.floor(pageSize) : 20;
  return Math.max(2, Math.floor(cachedCount / safePageSize) + 1);
}

/**
 * 判断 Web 推荐 `mid=0` 重试响应是否应当覆盖原响应：
 * - 重试成功恢复登录态（retryMid > 0）时始终采用；
 * - 原响应本身无任何条目（origRawCount <= 0）且重试拿到了条目时采用；
 * - 若原分页请求已返回条目而重试依然退化为 `mid <= 0`，严禁覆盖，避免把第 N 页有效新内容替换成重拉第 1 页的重复卡片。
 */
export function shouldAdoptWebMid0RetryResponse(
  origRawCount: number,
  retryOk: boolean,
  retryMid: number,
  retryRawCount: number
): boolean {
  if (!retryOk) {
    return false;
  }
  if (Number.isFinite(retryMid) && retryMid > 0) {
    return true;
  }
  return origRawCount <= 0 && retryRawCount > 0;
}

/**
 * 判定 App 推荐下行加载更多（`pull=false`）游标是否停滞：
 * - 当服务端未返回任何视频卡、未携带有效 `idx`，或返回的最小 `idx` 不再严格小于请求前的 `prevBottomIdx` 时，
 *   说明当前下行历史游标已触底/卡死，必须切换恢复路径而不能继续原地重发相同 `idx`。
 */
export function shouldRecoverStagnantAppLoadMoreCursor(
  prevBottomIdx: number,
  nextBoundsLastIdx: number,
  rawAvCount: number,
  isRefresh: boolean
): boolean {
  if (isRefresh || !Number.isFinite(prevBottomIdx) || prevBottomIdx <= 0) {
    return false;
  }
  if (rawAvCount <= 0 || !Number.isFinite(nextBoundsLastIdx) || nextBoundsLastIdx <= 0) {
    return true;
  }
  return Math.floor(nextBoundsLastIdx) >= Math.floor(prevBottomIdx);
}

/**
 * 推荐流多轮补齐循环续跑判定：
 * - 已凑齐 targetCount 或已跑满 maxRounds 时停止；
 * - 游客降级态（sawDegradedRound && !hasPersonalizedRound）不再于 collectedCount===0 时第 0 轮即刻 break，
 *   允许最多续跑 3 轮寻找非重复条目；一旦已拿到至少 minNeeded 条或已有条数且连续 2 轮降级即停；
 * - 正常态即使某轮全被筛选规则过滤或全命中 excludeKeys（fresh/reImpression/watched 全为 0），也不再第 0 轮直接 break，
 *   仅在连续无新条达到上限（collectedCount===0 时允许 3 轮，已有条目时 2 轮）后收束。
 */
export function shouldContinueRcmdLoop(input: RcmdLoopDecisionInput): boolean {
  if (input.round + 1 >= input.maxRounds) {
    return false;
  }
  if (input.collectedCount >= input.targetCount) {
    return false;
  }
  if (input.sawDegradedRound && !input.hasPersonalizedRound) {
    if (input.collectedCount >= input.minNeeded) {
      return false;
    }
    if (input.collectedCount > 0 && input.degradedRounds >= 2) {
      return false;
    }
    return input.degradedRounds < 3;
  }
  const streakLimit: number = input.collectedCount === 0 ? 3 : 2;
  return input.emptyFreshStreak < streakLimit;
}

/**
 * 推荐流主源失败或 0 有效结果时的跨源兜底路由：
 * - `'web'` 主源遇 -352/412/空响应/0 有效项 -> 对称回退 `'app'`；
 * - `'app'` 主源 0 有效项 -> 回退 `'web'`；
 * - `'merge'` 已并发拉取双源，不再重复回退。
 */
export function resolveRcmdFallbackSource(
  mode: string,
  collectedCount: number,
  reImpressionCount: number
): 'app' | 'web' | '' {
  if (collectedCount > 0 || reImpressionCount > 0) {
    return '';
  }
  if (mode === 'web') {
    return 'app';
  }
  if (mode === 'app') {
    return 'web';
  }
  return '';
}

/**
 * 分页频道（综合热门 / 直播 / 番剧）单步加载更多状态机决策：
 * - 请求出错：保持当前页码，允许后续重试；
 * - 服务端明确 `noMore` 或原始返回为空且本页未新增：标记彻底到底（`hasMore = false`）；
 * - 本页新增 > 0：正常推进 `pageNum + 1`，按 `!noMore` 更新 `hasMore`；
 * - 原始有数据且未到底，但经筛选或榜单位移去重后 `addedCount === 0`：
 *   必须推进 `pageNum + 1` 防止页码永久死锁，并在 `maxAutoAdvancePages` 上限内自动连翻下一页直接补出新视频。
 */
export function evaluatePagedLoadMoreStep(input: PagedLoadMoreStepInput): PagedLoadMoreStepDecision {
  const safePage: number = Number.isFinite(input.currentPageNum) && input.currentPageNum >= 1
    ? Math.floor(input.currentPageNum)
    : 1;
  const maxAuto: number = (input.maxAutoAdvancePages !== undefined && input.maxAutoAdvancePages > 0)
    ? Math.floor(input.maxAutoAdvancePages)
    : HOME_LOAD_MORE_MAX_AUTO_ADVANCE_PAGES;

  if (input.error !== '') {
    return {
      action: 'error',
      nextPageNum: safePage,
      hasMore: true,
      nextConsecutiveEmptyPages: input.consecutiveEmptyPages
    };
  }
  if (input.addedCount > 0) {
    return {
      action: 'appended',
      nextPageNum: safePage + 1,
      hasMore: !input.noMore,
      nextConsecutiveEmptyPages: 0
    };
  }
  if (input.noMore || input.rawCount <= 0) {
    return {
      action: 'exhausted',
      nextPageNum: safePage,
      hasMore: false,
      nextConsecutiveEmptyPages: 0
    };
  }
  const nextEmptyStreak: number = Math.max(0, Math.floor(input.consecutiveEmptyPages)) + 1;
  if (nextEmptyStreak < maxAuto) {
    return {
      action: 'advance_next_page',
      nextPageNum: safePage + 1,
      hasMore: true,
      nextConsecutiveEmptyPages: nextEmptyStreak
    };
  }
  return {
    action: 'retryable_empty',
    nextPageNum: safePage + 1,
    hasMore: true,
    nextConsecutiveEmptyPages: nextEmptyStreak
  };
}

/** 计算首页内容流底部加载胶囊状态与中文文案（全零 Emoji） */
export function resolveFeedFooterState(input: FeedFooterStateInput): FeedFooterState {
  if (!input.hasItems) {
    return { kind: 'hidden', text: '' };
  }
  if (input.loadingMore) {
    return {
      kind: 'loading',
      text: input.isBangumi ? '正在加载更多...' : '正在加载更多内容...'
    };
  }
  if (!input.supportsLoadMore) {
    return { kind: 'hidden', text: '' };
  }
  if (!input.hasMore) {
    return {
      kind: 'exhausted',
      text: input.isBangumi ? '已展示全部番剧' : '已经到底啦'
    };
  }
  if (input.loadMoreError !== '') {
    return {
      kind: 'retry',
      text: input.loadMoreError
    };
  }
  return {
    kind: 'idle',
    text: input.isBangumi ? '上滑触底自动加载更多番剧' : '上滑触底自动加载更多'
  };
}
