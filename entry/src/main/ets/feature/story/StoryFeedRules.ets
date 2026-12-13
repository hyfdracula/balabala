/**
 * Story 竖屏连刷推荐流规则纯函数（去重、入口锚点释放、空批重试、到底补拉），由单测锁死，
 * 防止“刷到重复视频 / 刷到底断流 / 一直困在入口视频的小推荐池”回归。
 */

/** 单次加载最多自动重试的轮数（空批或全被去重时）。 */
export const STORY_FEED_MAX_RETRY: number = 2;
/** 本批有效新条少于该数量且已接近末尾时自动补拉一轮。 */
export const STORY_FEED_TOP_UP_THRESHOLD: number = 3;

/**
 * 按规范化 key 从本批结果中挑出真正的新条目（与已有列表去重，同批内部也去重）。
 * 返回值保持接口返回顺序。
 */
export function storyPickFreshItems<T>(existing: T[], incoming: T[], keyOf: (item: T) => string): T[] {
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < existing.length; i++) {
    seen.add(keyOf(existing[i]));
  }
  const added: T[] = [];
  for (let i = 0; i < incoming.length; i++) {
    const k: string = keyOf(incoming[i]);
    if (!seen.has(k)) {
      seen.add(k);
      added.push(incoming[i]);
    }
  }
  return added;
}

/**
 * 入口锚点（从某个视频点进连刷时以它为种子拉相关推荐）何时释放：
 * 首批拿到新条后立即释放，或接口反馈的新鲜条目不足 3 条时提前释放，避免后续翻页长期锁死在单视频小池。
 */
export function storyShouldReleaseEntryAnchor(
  anchorAid: number,
  reqPage: number,
  addedCount: number,
  freshCount: number
): boolean {
  return anchorAid > 0 && ((reqPage >= 1 && addedCount > 0) || freshCount < 3);
}

/** 接口返回空批时：带锚点的请求改为不带锚点重试（最多 2 次）。 */
export function storyShouldRetryOnEmptyResponse(anchorAid: number, retryCount: number, pageActive: boolean): boolean {
  return anchorAid > 0 && retryCount < STORY_FEED_MAX_RETRY && pageActive;
}

/** 本批全部被去重过滤掉时：改为常规流重试（最多 2 次）。 */
export function storyShouldRetryOnAllDuplicates(retryCount: number, pageActive: boolean): boolean {
  return retryCount < STORY_FEED_MAX_RETRY && pageActive;
}

/** 本批有效新条偏少且已接近列表末尾时，自动补拉一轮常规流，避免滑到底断流（每次加载最多补一轮）。 */
export function storyShouldTopUpFeed(
  pageActive: boolean,
  addedCount: number,
  currentIndex: number,
  totalCount: number,
  retryCount: number
): boolean {
  return pageActive &&
    addedCount < STORY_FEED_TOP_UP_THRESHOLD &&
    currentIndex >= totalCount - STORY_FEED_TOP_UP_THRESHOLD &&
    retryCount < 1;
}

/** 追加新条后是否需要立即为下一条启动预加载（当前正停在旧批末尾时）。 */
export function storyNeedsPreloadAfterAppend(currentIndex: number, prevLen: number): boolean {
  return currentIndex + 1 >= prevLen;
}
