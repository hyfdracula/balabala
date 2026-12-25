import { storyNormalizeVideoKey } from '../story/StoryFeedRules';

/**
 * 首页推荐流个性化质量、防重、已看过滤与历史进度上报纯逻辑规则（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * 1. 为 Web 推荐接口 `/x/web-interface/wbi/index/top/feed/rcmd` 生成会话内稳定 13 位 `uniq_id`，
 *    严格区分下拉主动刷新（`fresh_type='3'`）与上滑加载更多（`fresh_type='4'`），
 *    并将「近期已看 aid + 近期曝光 aid」合并写入 `last_showlist` 供服务端主动去重；
 * 2. 规范化 `/x/v2/history/report` 的 `progress` 参数为非负整秒（完播传真实时长而非 `-1`），
 *    避免部分网关对 `progress=-1` 返回 `code=-400 请求错误` 导致服务端推荐系统长期收不到已看信号；
 * 3. 在冷启快照、会话恢复及「保留上次推荐」合并刷新路径统一剔除已看视频，并在登录态退化为访客流时
 *    决策是否展示登录失效提示条与会话内防重。
 */

export const WEB_RCMD_LAST_SHOWLIST_LIMIT: number = 30;
export const WEB_RCMD_WATCHED_PRIORITY_CAP: number = 14;

/** 生成 B 站 Web 推荐会话 `uniq_id`（13 位纯数字字符串，单次浏览会话内保持稳定）。 */
export function generateWebRcmdUniqId(
  nowMs: number = Date.now(),
  randFloat: number = Math.random()
): string {
  const safeNow: number = Number.isFinite(nowMs) && nowMs > 0 ? Math.floor(nowMs) : 1700000000000;
  const safeRand: number = Number.isFinite(randFloat) ? Math.min(0.999999, Math.max(0, randFloat)) : 0.5;
  const tail: number = Math.floor(safeRand * 1000000000000);
  const mixed: number = 1000000000000 + ((safeNow * 131 + tail) % 900000000000);
  return String(mixed);
}

/**
 * 解析 Web 推荐请求 `fresh_type`：
 * - 用户主动下拉刷新（`isRefresh === true`）或冷启首屏（`!webFeedStarted`）发送 `'3'`（换一换/主动刷新）；
 * - 触底上滑加载更多（`isRefresh === false && webFeedStarted`）发送 `'4'`（无限流追加翻页）。
 */
export function resolveWebRcmdFreshType(isRefresh: boolean, webFeedStarted: boolean): string {
  if (isRefresh || !webFeedStarted) {
    return '3';
  }
  return '4';
}

function normalizeAvTag(raw: string): string {
  const clean: string = raw.trim();
  if (clean === '') {
    return '';
  }
  if (clean.startsWith('av_')) {
    const numPart: string = clean.substring(3);
    const n: number = Number(numPart);
    return Number.isFinite(n) && n > 0 ? ('av_' + String(Math.floor(n))) : '';
  }
  const n: number = Number(clean);
  if (Number.isFinite(n) && n > 0) {
    return 'av_' + String(Math.floor(n));
  }
  return '';
}

/**
 * 组装 Web 推荐 `last_showlist`（逗号分隔 `av_<aid>`）：
 * - 优先纳入最近已看视频 aid（最多占 `watchedPriorityCap` 个名额，按最新优先），确保服务端第一时间感知已看并排除；
 * - 剩余名额由近期已曝光视频尾部补齐，总量不超过 `limit`，全量去重。
 */
export function buildWebLastShowlist(
  recentShownAids: string[],
  recentWatchedAids: string[],
  limit: number = WEB_RCMD_LAST_SHOWLIST_LIMIT,
  watchedPriorityCap: number = WEB_RCMD_WATCHED_PRIORITY_CAP
): string {
  const safeLimit: number = Number.isFinite(limit) && limit > 0 ? Math.floor(limit) : WEB_RCMD_LAST_SHOWLIST_LIMIT;
  const safeWatchCap: number = Math.min(
    safeLimit,
    Number.isFinite(watchedPriorityCap) && watchedPriorityCap > 0 ? Math.floor(watchedPriorityCap) : WEB_RCMD_WATCHED_PRIORITY_CAP
  );
  const picked: string[] = [];
  const seen: Set<string> = new Set<string>();

  for (let i = recentWatchedAids.length - 1; i >= 0 && picked.length < safeWatchCap; i--) {
    const tag: string = normalizeAvTag(recentWatchedAids[i]);
    if (tag !== '' && !seen.has(tag)) {
      seen.add(tag);
      picked.push(tag);
    }
  }
  for (let i = recentShownAids.length - 1; i >= 0 && picked.length < safeLimit; i--) {
    const tag: string = normalizeAvTag(recentShownAids[i]);
    if (tag !== '' && !seen.has(tag)) {
      seen.add(tag);
      picked.push(tag);
    }
  }
  return picked.join(',');
}

/**
 * 计算 `/x/v2/history/report` 合法的 `progress`（非负整数秒）：
 * - B 站 `/x/v2/history/report` 要求 `progress >= 0`（部分网关对 `-1` 直接返回 `-400 请求错误`）；
 * - 完播或接近片尾（`playedSec < 0` 或距片尾 <= 5s）时回传总时长 `durationSec`（若未知则回退已播秒数或 1），
 *   而 `/x/click-interface/web/heartbeat` 仍沿用 `played_time = -1` 标记完播。
 */
export function sanitizeHistoryReportProgress(playedSec: number, durationSec: number): number {
  const safeDur: number = Number.isFinite(durationSec) && durationSec > 0 ? Math.floor(durationSec) : 0;
  const rawPlayed: number = Number.isFinite(playedSec) ? Math.floor(playedSec) : 0;
  const isFinished: boolean = rawPlayed < 0 || (safeDur > 0 && (rawPlayed + 5) >= safeDur);
  if (isFinished) {
    if (safeDur > 0) {
      return safeDur;
    }
    return rawPlayed > 0 ? rawPlayed : 1;
  }
  if (safeDur > 0 && rawPlayed > safeDur) {
    return safeDur;
  }
  return Math.max(0, rawPlayed);
}

/** 当 `/x/v2/history/report` 明确返回 `-101`（账号未登录/SESSDATA 失效）时跳过无意义的二次心跳回退请求。 */
export function shouldSkipHeartbeatFallbackAfterReportError(code: number): boolean {
  return code === -101;
}

/**
 * 从推荐列表（快照 / 保留旧推荐尾部）剔除已观看视频：
 * - 按 `storyNormalizeVideoKey` 统一大小写规范化匹配；
 * - 若设定 `minKeep > 0` 且全剔后少于 `minKeep`（如极端冷启且全部已看），保留最早尾部防止白屏；
 * - 对「保留旧推荐尾部」场景传 `minKeep = 0` 实现已看视频 100% 剔除。
 */
export function filterOutWatchedFromRcmdList<T>(
  items: T[],
  watchedKeys: Set<string>,
  keyOf: (item: T) => string,
  minKeep: number = 0
): T[] {
  if (items.length === 0 || watchedKeys.size === 0) {
    return items.slice();
  }
  const normWatched: Set<string> = new Set<string>();
  watchedKeys.forEach((raw: string) => {
    const nk: string = storyNormalizeVideoKey(raw);
    if (nk !== '') {
      normWatched.add(nk);
    }
  });
  const kept: T[] = [];
  const dropped: T[] = [];
  for (let i = 0; i < items.length; i++) {
    const it: T = items[i];
    const k: string = storyNormalizeVideoKey(keyOf(it));
    if (k !== '' && normWatched.has(k)) {
      dropped.push(it);
    } else {
      kept.push(it);
    }
  }
  const safeMin: number = Number.isFinite(minKeep) && minKeep > 0 ? Math.floor(minKeep) : 0;
  if (safeMin > 0 && kept.length < safeMin && dropped.length > 0) {
    for (let i = 0; i < dropped.length && kept.length < safeMin; i++) {
      kept.push(dropped[i]);
    }
  }
  return kept;
}

/** 判定首页推荐页是否应展示「登录态可能失效 / 已退化为访客推荐」轻提示条。 */
export function shouldSurfaceRcmdDegradedBanner(
  tabId: string,
  hasLoginCookie: boolean,
  guestRcmdMode: boolean,
  degradedToGuest: boolean
): boolean {
  return tabId === 'rcmd' && hasLoginCookie && !guestRcmdMode && degradedToGuest;
}
