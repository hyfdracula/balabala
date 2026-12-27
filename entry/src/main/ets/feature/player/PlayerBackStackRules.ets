/**
 * 播放页返回栈与一键回首页纯策略模块（零 UI / ArkUI 依赖，供单测直接覆盖）：
 * - 区分「手动点击推荐/评论/BGM 跳新视频」与「自动连播 / 外部队列连播 / 媒体键切集 / 不感兴趣跳过 / Story 跨视频返回同步」，
 *   避免连续播放无节制堆积 `videoHistoryStack`，同时保留耳机/播控中心「上一首」历史（`playedVideoHistory`）
 *   以及 #124 手动点击相关推荐后逐级回退体验；
 * - 统一半屏、全屏、收起视频顶栏及工具箱「返回首页 / 清理播放栈」的显隐、计数、底层路由索引清理与文案。
 */

export type PlayerVideoSwitchReason =
  | 'manual_related'
  | 'manual_comment_link'
  | 'manual_bgm_link'
  | 'auto_related'
  | 'auto_playlist'
  | 'manual_playlist_pick'
  | 'manual_playlist_step'
  | 'external_media_related_next'
  | 'external_media_playlist_next'
  | 'external_media_prev'
  | 'not_interested_next'
  | 'story_return_sync'
  | 'pip_return_sync';

export interface PlayerVideoSwitchHistoryPolicy {
  /** 是否压入页内返回栈（`videoHistoryStack`），影响侧滑/左上角返回键逐级回退 */
  pushBackStack: boolean;
  /** 是否记入媒体切歌历史（`playedVideoHistory`），供蓝牙耳机/AVSession/小窗「上一曲」使用 */
  recordMediaPrev: boolean;
}

/**
 * 判定页内切换视频时对「UI 返回栈」与「媒体上一曲历史」的写入策略：
 * - 自动连播相关推荐与外部播放列表连播/切集均不堆积 UI 返回栈，与分P / 合集 / 番剧连播行为一致；
 * - 自动连播相关推荐与媒体键切下一条相关推荐仍保留 `recordMediaPrev=true`，保证蓝牙/播控「上一首」可用；
 * - Story 跨视频返回原地同步（`story_return_sync`）不额外堆积返回栈；
 * - 手动点击相关推荐 / 评论视频链接 / BGM 卡片保持 `pushBackStack=true`（延续 #124 逐级返回体验）。
 */
export function resolvePlayerVideoSwitchHistoryPolicy(
  reason: PlayerVideoSwitchReason
): PlayerVideoSwitchHistoryPolicy {
  switch (reason) {
    case 'manual_related':
    case 'manual_comment_link':
    case 'manual_bgm_link':
      return { pushBackStack: true, recordMediaPrev: true };
    case 'auto_related':
    case 'external_media_related_next':
      return { pushBackStack: false, recordMediaPrev: true };
    case 'auto_playlist':
    case 'manual_playlist_pick':
    case 'manual_playlist_step':
    case 'external_media_playlist_next':
    case 'external_media_prev':
    case 'not_interested_next':
    case 'story_return_sync':
    case 'pip_return_sync':
    default:
      return { pushBackStack: false, recordMediaPrev: false };
  }
}

/** 计算当前播放页背后可一键清理的返回栈总层数（页内视频历史 + 底层前置路由页数） */
export function resolvePlayerStackClearableCount(
  videoHistoryDepth: number,
  navStackDepth: number
): number {
  const safeHist: number = Number.isFinite(videoHistoryDepth) && videoHistoryDepth > 0
    ? Math.floor(videoHistoryDepth)
    : 0;
  const safeNavExtra: number = Number.isFinite(navStackDepth) && navStackDepth > 1
    ? (Math.floor(navStackDepth) - 1)
    : 0;
  return safeHist + safeNavExtra;
}

/**
 * 播放页顶栏（半屏 / 全屏 / 收起顶栏）是否展示「返回首页」快捷圆钮：
 * - 只要存在页内返回历史或底层路由堆积（`clearableCount > 0`），无论半屏还是全屏均展示一键回首页入口；
 * - 单层直进首页视频（`clearableCount === 0`）保持原顶栏简洁，返回键本身即一步回首页。
 */
export function playerShouldShowTopHomeButton(
  videoHistoryDepth: number,
  navStackDepth: number
): boolean {
  return resolvePlayerStackClearableCount(videoHistoryDepth, navStackDepth) > 0;
}

/**
 * 计算调用 `NavPathStack.removeByIndexes(...)` 清理播放页底层堆积路由时的安全索引列表：
 * - 仅当路由栈深度 > 1 且栈顶路由确实为目标播放页（默认 `'player'`）时返回 `[0, 1, ..., topIdx - 1]`；
 * - 绝不包含栈顶当前播放页自身，防止误销毁正在播放的宿主页面。
 */
export function buildUnderlyingNavStackIndexesToClear(
  pathNames: string[],
  expectedTopName: string = 'player'
): number[] {
  if (!Array.isArray(pathNames) || pathNames.length <= 1) {
    return [];
  }
  const topIdx: number = pathNames.length - 1;
  if (expectedTopName !== '' && pathNames[topIdx] !== expectedTopName) {
    return [];
  }
  const indexes: number[] = [];
  for (let i = 0; i < topIdx; i++) {
    indexes.push(i);
  }
  return indexes;
}

export interface PlayerBackHomeNavPlan {
  shouldClearNavStack: boolean;
  shouldDisableHeroPip: boolean;
  shouldMarkSwitchedInPlace: boolean;
}

/** 解析一键返回首页时的栈清理、Hero 小窗禁动画与原地切换标记 */
export function resolvePlayerBackHomeNavPlan(
  stackSize: number,
  prevShellTab: number,
  wasFullscreen: boolean
): PlayerBackHomeNavPlan {
  const safeSize: number = Number.isFinite(stackSize) && stackSize > 0 ? Math.floor(stackSize) : 0;
  const needClear: boolean = safeSize > 1;
  const diffTab: boolean = prevShellTab !== 0;
  return {
    shouldClearNavStack: needClear,
    shouldDisableHeroPip: needClear || wasFullscreen || diffTab,
    shouldMarkSwitchedInPlace: needClear || diffTab || wasFullscreen
  };
}

/** 格式化播放工具箱「清理播放栈」磁贴短文案（控制在 6~7 字符宽以内，适配 4 列均分） */
export function formatClearPlayStackTileLabel(clearableCount: number): string {
  const safe: number = Number.isFinite(clearableCount) && clearableCount > 0 ? Math.floor(clearableCount) : 0;
  if (safe <= 0) {
    return '清理播放栈';
  }
  return safe > 99 ? '清栈(99+)' : ('清播放栈(' + String(safe) + ')');
}

/** 格式化清理播放栈后的轻提示文案 */
export function formatClearPlayStackToast(
  clearedHistoryCount: number,
  removedRouteCount: number
): string {
  const h: number = Number.isFinite(clearedHistoryCount) && clearedHistoryCount > 0 ? Math.floor(clearedHistoryCount) : 0;
  const r: number = Number.isFinite(removedRouteCount) && removedRouteCount > 0 ? Math.floor(removedRouteCount) : 0;
  const total: number = h + r;
  if (total <= 0) {
    return '当前播放返回栈已清空';
  }
  if (h > 0 && r > 0) {
    return '已清理 ' + String(total) + ' 层播放返回栈，返回将直达首页';
  }
  if (h > 0) {
    return '已清理 ' + String(h) + ' 条视频返回历史，返回将直达上一页';
  }
  return '已清理 ' + String(r) + ' 层前置页面栈，返回将直达首页';
}
