import { VideoCardItem } from '../../common/Types';

/** 登录态下首屏云端历史合并最近本机观看记录的时间窗（5 分钟），防止云端已删记录被本地陈旧缓存复活。 */
export const HISTORY_LOCAL_MERGE_WINDOW_SEC: number = 300;
/** 单条删除/一键清空后的本页防回弹保护窗（20 秒），避免云端读副本短暂延迟导致已删条目闪烁回弹。 */
export const HISTORY_DELETE_GUARD_MS: number = 20000;
/** 直播历史分栏返回页面时自动原地刷新开播状态的最小冷却间隔（15 秒）。 */
export const HISTORY_LIVE_AUTO_REFRESH_COOLDOWN_MS: number = 15000;
/** 本机观看历史持久化上限（条数），供「仅查看本机记录」保留足够本地观看上下文。 */
export const LOCAL_HISTORY_MAX_ITEMS: number = 200;

export type HistoryReturnSyncAction = 'full_reload' | 'in_place_progress';

export interface HistoryReturnSyncInput {
  pendingAuthReload: boolean;
  pendingHistoryTick: boolean;
  activeTab: string;
  activeTabItemCount: number;
  clearedAllGuardActive: boolean;
  liveTabLoaded: boolean;
  liveItemCount: number;
  msSinceLastLiveRefresh: number;
}

export interface HistoryReturnSyncPlan {
  action: HistoryReturnSyncAction;
  refreshLiveStatuses: boolean;
  reloadEmptyLiveTab: boolean;
}

export type HistoryEmptyActionKind =
  'none' | 'clear_search' | 'retry_search' | 'disable_incognito' | 'open_login' | 'open_story_settings' | 'disable_local_only';

export type HistorySearchStrategy = 'none' | 'cloud' | 'local';

export interface HistorySearchPaginationInput {
  page: number;
  rawCount: number;
  hasMoreFlag?: boolean;
  pageSize?: number;
  totalCount?: number;
}

export interface HistoryMutationPlan {
  affectCloud: boolean;
  useCloudGuard: boolean;
  clearButtonLabel: string;
  clearAccessibilityText: string;
  deleteToast: string;
  clearToast: string;
}

interface IndexedLocalHistoryEntry {
  item: VideoCardItem;
  index: number;
  hasExplicitWatchTs: boolean;
  watchTs: number;
}

export interface HistoryEmptyGuide {
  title: string;
  desc: string;
  actionLabel: string;
  actionKind: HistoryEmptyActionKind;
  secondaryLabel: string;
  secondaryKind: HistoryEmptyActionKind;
  iconKind: 'play' | 'incognito' | 'search';
}

function normalizeHistoryBvid(raw: string): string {
  const clean: string = raw.trim();
  if (clean.length >= 3) {
    const p0: string = clean.charAt(0);
    const p1: string = clean.charAt(1);
    const p2: string = clean.charAt(2);
    if ((p0 === 'b' || p0 === 'B') && (p1 === 'v' || p1 === 'V') && p2 === '1') {
      return 'BV1' + clean.substring(3);
    }
  }
  return clean;
}

/** 统一计算观看历史条目的去重主键（直播按 roomId，番剧按 seasonId/epId，视频按规范化 BV 号或 aid）。 */
export function historyItemKey(it: VideoCardItem): string {
  if (it.isLive) {
    return 'live_' + String(it.roomId > 0 ? it.roomId : it.aid);
  }
  if (it.isBangumi === true && (it.seasonId ?? 0) > 0) {
    return 'pgc_' + String(it.seasonId);
  }
  const bv: string = normalizeHistoryBvid(it.bvid);
  if (bv !== '') {
    return 'v_' + bv;
  }
  if (it.isBangumi === true && (it.epId ?? 0) > 0) {
    return 'ep_' + String(it.epId);
  }
  return 'v_' + String(it.aid);
}

/** 读取历史条目用于排序的有效观看时间戳（秒）：优先使用本机落盘时间戳，兼容云端 view_at 写入的 pubdate。 */
export function historyEffectiveWatchTs(it: VideoCardItem): number {
  const localTs: number = it.localWatchedAtSec !== undefined &&
    Number.isFinite(it.localWatchedAtSec) &&
    it.localWatchedAtSec > 0
    ? Math.floor(it.localWatchedAtSec)
    : 0;
  const pubTs: number = Number.isFinite(it.pubdate) && it.pubdate > 0 ? Math.floor(it.pubdate) : 0;
  return localTs > pubTs ? localTs : pubTs;
}

function localWatchRecencyTs(it: VideoCardItem): number {
  if (it.localWatchedAtSec !== undefined && Number.isFinite(it.localWatchedAtSec) && it.localWatchedAtSec > 0) {
    return Math.floor(it.localWatchedAtSec);
  }
  return Number.isFinite(it.pubdate) && it.pubdate > 0 ? Math.floor(it.pubdate) : 0;
}

/** 判定观看历史页当前是否应仅从本机历史加载（开启「仅查看本机记录」或未登录时均不拉取云端历史）。 */
export function shouldUseLocalHistorySource(loggedIn: boolean, localOnly: boolean): boolean {
  return localOnly || !loggedIn;
}

/** 规范化观看历史搜索词：去除首尾空白并折叠连续空格。 */
export function normalizeHistorySearchQuery(raw: string): string {
  return raw.replace(/\s+/g, ' ').trim();
}

/** 裁定观看历史页当前搜索策略：空词无搜索，已登录且非仅本机走 B 站云端全量检索，否则走本机过滤。 */
export function resolveHistorySearchStrategy(
  loggedIn: boolean,
  localOnly: boolean,
  rawQuery: string
): HistorySearchStrategy {
  if (normalizeHistorySearchQuery(rawQuery) === '') {
    return 'none';
  }
  return shouldUseLocalHistorySource(loggedIn, localOnly) ? 'local' : 'cloud';
}

/** 将历史分栏映射为 `/x/web-interface/history/search` 的 `business` 参数。 */
export function resolveHistorySearchBusiness(tab: string): string {
  if (tab === 'archive') {
    return 'archive';
  }
  if (tab === 'live') {
    return 'live';
  }
  return 'all';
}

/**
 * 判定单条历史记录是否匹配搜索词（不区分大小写，支持空格多关键词与 BV 号匹配）：
 * - 匹配标题、UP 主昵称与规范化 BV 号；
 * - 空格分隔的多个词元须全部命中（AND 语义），兼容单短语与「UP主 + 标题」组合检索。
 */
export function matchesHistorySearchQuery(item: VideoCardItem, rawQuery: string): boolean {
  const q: string = normalizeHistorySearchQuery(rawQuery).toLowerCase();
  if (q === '') {
    return true;
  }
  const titleLow: string = item.title.toLowerCase();
  const ownerLow: string = item.ownerName.toLowerCase();
  const bvidLow: string = normalizeHistoryBvid(item.bvid).toLowerCase();
  const parts: string[] = q.split(' ');
  for (let i = 0; i < parts.length; i++) {
    const token: string = parts[i];
    if (token === '') {
      continue;
    }
    if (titleLow.indexOf(token) < 0 && ownerLow.indexOf(token) < 0 && bvidLow.indexOf(token) < 0) {
      return false;
    }
  }
  return true;
}

/** 按关键词过滤本地历史条目，保持原顺序。 */
export function filterHistoryItemsByQuery(items: VideoCardItem[], rawQuery: string): VideoCardItem[] {
  const q: string = normalizeHistorySearchQuery(rawQuery);
  if (q === '') {
    return items;
  }
  const out: VideoCardItem[] = [];
  for (let i = 0; i < items.length; i++) {
    if (matchesHistorySearchQuery(items[i], q)) {
      out.push(items[i]);
    }
  }
  return out;
}

/**
 * 判定 `/x/web-interface/history/search` 是否仍有下一页：
 * - 当 `rawCount <= 0`（如服务端返回 `list: null` 或空数组）时强制返回 false，彻底杜绝空页死循环；
 * - 优先采信服务端显式返回的 `has_more` 布尔标记；
 * - 其次依据 `page.total / page.count` 与页大小推算；
 * - 缺省元信息时按默认每页 20 条判断。
 */
export function resolveHistorySearchHasMore(input: HistorySearchPaginationInput): boolean {
  const rawCount: number = Number.isFinite(input.rawCount) ? Math.floor(input.rawCount) : 0;
  if (rawCount <= 0) {
    return false;
  }
  if (typeof input.hasMoreFlag === 'boolean') {
    return input.hasMoreFlag;
  }
  const safePage: number = Number.isFinite(input.page) && input.page > 0 ? Math.floor(input.page) : 1;
  const safePs: number = input.pageSize !== undefined && Number.isFinite(input.pageSize) && input.pageSize > 0
    ? Math.floor(input.pageSize)
    : 0;
  const safeTotal: number = input.totalCount !== undefined && Number.isFinite(input.totalCount) && input.totalCount > 0
    ? Math.floor(input.totalCount)
    : 0;
  if (safeTotal > 0) {
    const effectivePs: number = safePs > 0 ? safePs : rawCount;
    return effectivePs > 0 && (safePage * effectivePs) < safeTotal;
  }
  return rawCount >= (safePs > 0 ? safePs : 20);
}

/**
 * 合并云端历史搜索第 1 页结果、已加载的云端浏览列表匹配项与本机近期历史匹配项：
 * - 全清保护窗内直接返回空数组，已删保护窗内的条目严格剔除；
 * - 云端请求失败时自动回退至已加载浏览记录 + 本机历史的全量本地匹配，保证弱网/风控下不白屏；
 * - 云端请求成功时：
 *   1) 保留全部云端搜索命中结果；
 *   2) 补充已加载浏览列表中命中的条目（覆盖 BV 号检索或云端搜索索引短暂延迟，绝不含陈旧已删本地缓存）；
 *   3) 补充本机 5 分钟内新观看与本机直播匹配条目，消除刚看完尚无搜索索引的空窗。
 */
export function mergeCloudHistorySearchFirstPage(
  cloudItems: VideoCardItem[],
  localItemsForTab: VideoCardItem[],
  loadedBrowseItemsForTab: VideoCardItem[],
  rawQuery: string,
  nowSec: number,
  deletedKeys?: Set<string>,
  windowSec: number = HISTORY_LOCAL_MERGE_WINDOW_SEC,
  cloudRequestOk: boolean = true,
  clearedAllActive: boolean = false
): VideoCardItem[] {
  if (clearedAllActive) {
    return [];
  }
  const hasDeleted: boolean = deletedKeys !== undefined && deletedKeys.size > 0;
  const filteredCloud: VideoCardItem[] = [];
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < cloudItems.length; i++) {
    const item: VideoCardItem = cloudItems[i];
    const key: string = historyItemKey(item);
    if (hasDeleted && deletedKeys !== undefined && deletedKeys.has(key)) {
      continue;
    }
    if (!seen.has(key)) {
      seen.add(key);
      filteredCloud.push(item);
    }
  }

  if (!cloudRequestOk && filteredCloud.length === 0) {
    const fallback: VideoCardItem[] = [];
    for (let i = 0; i < loadedBrowseItemsForTab.length; i++) {
      const it: VideoCardItem = loadedBrowseItemsForTab[i];
      const key: string = historyItemKey(it);
      if (seen.has(key) || (hasDeleted && deletedKeys !== undefined && deletedKeys.has(key))) {
        continue;
      }
      if (matchesHistorySearchQuery(it, rawQuery)) {
        seen.add(key);
        fallback.push(it);
      }
    }
    for (let i = 0; i < localItemsForTab.length; i++) {
      const loc: VideoCardItem = localItemsForTab[i];
      const key: string = historyItemKey(loc);
      if (seen.has(key) || (hasDeleted && deletedKeys !== undefined && deletedKeys.has(key))) {
        continue;
      }
      if (matchesHistorySearchQuery(loc, rawQuery)) {
        seen.add(key);
        fallback.push(loc);
      }
    }
    if (fallback.length > 1) {
      fallback.sort((a: VideoCardItem, b: VideoCardItem) => {
        return historyEffectiveWatchTs(b) - historyEffectiveWatchTs(a);
      });
    }
    return fallback;
  }

  const extras: VideoCardItem[] = [];
  for (let i = 0; i < loadedBrowseItemsForTab.length; i++) {
    const it: VideoCardItem = loadedBrowseItemsForTab[i];
    const key: string = historyItemKey(it);
    if (seen.has(key) || (hasDeleted && deletedKeys !== undefined && deletedKeys.has(key))) {
      continue;
    }
    if (matchesHistorySearchQuery(it, rawQuery)) {
      seen.add(key);
      extras.push(it);
    }
  }

  const safeNow: number = Number.isFinite(nowSec) && nowSec > 0 ? Math.floor(nowSec) : 0;
  const safeWindow: number = Number.isFinite(windowSec) && windowSec > 0
    ? Math.floor(windowSec)
    : HISTORY_LOCAL_MERGE_WINDOW_SEC;
  for (let i = 0; i < localItemsForTab.length; i++) {
    const loc: VideoCardItem = localItemsForTab[i];
    const key: string = historyItemKey(loc);
    if (seen.has(key) || (hasDeleted && deletedKeys !== undefined && deletedKeys.has(key))) {
      continue;
    }
    if (!matchesHistorySearchQuery(loc, rawQuery)) {
      continue;
    }
    if (loc.isLive) {
      seen.add(key);
      extras.push(loc);
      continue;
    }
    const ts: number = localWatchRecencyTs(loc);
    if (ts > 0 && safeNow > 0 && (safeNow - ts) <= safeWindow && (ts - safeNow) <= 60) {
      seen.add(key);
      extras.push(loc);
    }
  }

  if (extras.length === 0) {
    return filteredCloud;
  }
  const combined: VideoCardItem[] = extras.concat(filteredCloud);
  combined.sort((a: VideoCardItem, b: VideoCardItem) => {
    return historyEffectiveWatchTs(b) - historyEffectiveWatchTs(a);
  });
  return combined;
}

/** 判定观看历史页单条删除与一键清空的作用域，确保「仅本机」模式绝不误删 B 站云端历史或污染云端保护窗。 */
export function resolveHistoryMutationPlan(loggedIn: boolean, localOnly: boolean): HistoryMutationPlan {
  if (localOnly) {
    return {
      affectCloud: false,
      useCloudGuard: false,
      clearButtonLabel: '清空本机',
      clearAccessibilityText: '清空本机观看记录',
      deleteToast: '已删除该条本机记录',
      clearToast: '已清空本机观看记录'
    };
  }
  return {
    affectCloud: loggedIn,
    useCloudGuard: true,
    clearButtonLabel: '清空',
    clearAccessibilityText: '清空观看历史',
    deleteToast: '已删除该条历史',
    clearToast: '已清空观看历史'
  };
}

/**
 * 按分栏（all / archive / live）筛选、去重并稳定排序本机观看历史：
 * - 具备显式本机观看时间戳 localWatchedAtSec 的条目优先按最近观看时间倒序排列（解决进度原地更新后顺序滞后）；
 * - 兼容早期未写 localWatchedAtSec 的遗留条目，按原 MRU 顺序紧随其后，不按视频投稿时间误排；
 * - 投影展示副本时完整保留离线缓存播放元数据（localFilePath / preferOffline / offlineQualityLabel），防止离线历史退化。
 */
export function selectLocalHistoryForTab(
  localItems: VideoCardItem[],
  tab: string,
  deletedKeys?: Set<string>,
  clearedAllActive: boolean = false
): VideoCardItem[] {
  if (clearedAllActive || localItems.length === 0) {
    return [];
  }
  const hasDeleted: boolean = deletedKeys !== undefined && deletedKeys.size > 0;
  const seen: Set<string> = new Set<string>();
  const indexed: IndexedLocalHistoryEntry[] = [];
  for (let i = 0; i < localItems.length; i++) {
    const item: VideoCardItem = localItems[i];
    if (tab === 'live' && !item.isLive) {
      continue;
    }
    if (tab === 'archive' && item.isLive) {
      continue;
    }
    const key: string = historyItemKey(item);
    if (seen.has(key) || (hasDeleted && deletedKeys !== undefined && deletedKeys.has(key))) {
      continue;
    }
    seen.add(key);
    const explicitTs: number = item.localWatchedAtSec !== undefined &&
      Number.isFinite(item.localWatchedAtSec) &&
      item.localWatchedAtSec > 0
      ? Math.floor(item.localWatchedAtSec)
      : 0;
    indexed.push({
      item: item,
      index: i,
      hasExplicitWatchTs: explicitTs > 0,
      watchTs: explicitTs
    });
  }
  if (indexed.length > 1) {
    indexed.sort((a: IndexedLocalHistoryEntry, b: IndexedLocalHistoryEntry) => {
      if (a.hasExplicitWatchTs !== b.hasExplicitWatchTs) {
        return a.hasExplicitWatchTs ? -1 : 1;
      }
      if (a.hasExplicitWatchTs && b.hasExplicitWatchTs && a.watchTs !== b.watchTs) {
        return b.watchTs - a.watchTs;
      }
      return a.index - b.index;
    });
  }
  const out: VideoCardItem[] = [];
  for (let i = 0; i < indexed.length; i++) {
    const entry: IndexedLocalHistoryEntry = indexed[i];
    const cur: VideoCardItem = entry.item;
    if (entry.hasExplicitWatchTs && cur.pubdate !== entry.watchTs) {
      out.push({
        id: cur.id,
        bvid: cur.bvid,
        aid: cur.aid,
        cid: cur.cid,
        title: cur.title,
        cover: cur.cover,
        ownerName: cur.ownerName,
        ownerMid: cur.ownerMid,
        ownerFace: cur.ownerFace,
        viewCount: cur.viewCount,
        danmakuCount: cur.danmakuCount,
        likeCount: cur.likeCount,
        replyCount: cur.replyCount,
        favoriteCount: cur.favoriteCount,
        duration: cur.duration,
        pubdate: entry.watchTs,
        tname: cur.tname,
        badgeText: cur.badgeText,
        isLive: cur.isLive,
        roomId: cur.roomId,
        progressSec: cur.progressSec,
        width: cur.width,
        height: cur.height,
        isChargeOnly: cur.isChargeOnly,
        historyBusiness: cur.historyBusiness,
        liveStatus: cur.liveStatus,
        isBangumi: cur.isBangumi,
        seasonId: cur.seasonId,
        epId: cur.epId,
        tid: cur.tid,
        trackId: cur.trackId,
        is360: cur.is360,
        argueMsg: cur.argueMsg,
        argueLink: cur.argueLink,
        isAigc: cur.isAigc,
        isFollowed: cur.isFollowed,
        localWatchedAtSec: cur.localWatchedAtSec,
        localFilePath: cur.localFilePath,
        preferOffline: cur.preferOffline,
        offlineQualityLabel: cur.offlineQualityLabel
      });
    } else {
      out.push(cur);
    }
  }
  return out;
}

/**
 * 将云端首屏观看历史与本机近期历史合并：
 * - 若处于全清保护窗内（clearedAllActive），直接返回空列表防止云端未落盘前闪回；
 * - 始终剔除 deletedKeys 中的刚删条目；
 * - 云端请求失败（cloudRequestOk === false）时，以本机历史全量兜底避免断网白屏；
 * - 云端请求成功时：保留本地直播项（云端直播记录常有缺失），并仅合并 windowSec（默认 5 分钟）内本机新写入的非直播视频/番剧，
 *   消除刚退出竖向流或播放页时的云端同步空窗，同时绝不把早已被云端删除的陈旧本地缓存复活。
 */
export function mergeCloudHistoryWithRecentLocal(
  cloudItems: VideoCardItem[],
  localItems: VideoCardItem[],
  nowSec: number,
  deletedKeys?: Set<string>,
  windowSec: number = HISTORY_LOCAL_MERGE_WINDOW_SEC,
  cloudRequestOk: boolean = true,
  clearedAllActive: boolean = false
): VideoCardItem[] {
  if (clearedAllActive) {
    return [];
  }
  const hasDeleted: boolean = deletedKeys !== undefined && deletedKeys.size > 0;
  const filteredCloud: VideoCardItem[] = [];
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < cloudItems.length; i++) {
    const item: VideoCardItem = cloudItems[i];
    const key: string = historyItemKey(item);
    if (hasDeleted && deletedKeys !== undefined && deletedKeys.has(key)) {
      continue;
    }
    if (!seen.has(key)) {
      seen.add(key);
      filteredCloud.push(item);
    }
  }

  if (!cloudRequestOk && filteredCloud.length === 0) {
    const offlineFallback: VideoCardItem[] = [];
    for (let i = 0; i < localItems.length; i++) {
      const loc: VideoCardItem = localItems[i];
      const key: string = historyItemKey(loc);
      if (hasDeleted && deletedKeys !== undefined && deletedKeys.has(key)) {
        continue;
      }
      if (!seen.has(key)) {
        seen.add(key);
        offlineFallback.push(loc);
      }
    }
    return offlineFallback;
  }

  const safeNow: number = Number.isFinite(nowSec) && nowSec > 0 ? Math.floor(nowSec) : 0;
  const safeWindow: number = Number.isFinite(windowSec) && windowSec > 0
    ? Math.floor(windowSec)
    : HISTORY_LOCAL_MERGE_WINDOW_SEC;
  const recentLocal: VideoCardItem[] = [];

  for (let i = 0; i < localItems.length; i++) {
    const loc: VideoCardItem = localItems[i];
    const key: string = historyItemKey(loc);
    if (seen.has(key) || (hasDeleted && deletedKeys !== undefined && deletedKeys.has(key))) {
      continue;
    }
    if (loc.isLive) {
      seen.add(key);
      recentLocal.push(loc);
      continue;
    }
    const ts: number = localWatchRecencyTs(loc);
    if (ts > 0 && safeNow > 0 && (safeNow - ts) <= safeWindow && (ts - safeNow) <= 60) {
      seen.add(key);
      recentLocal.push(loc);
    }
  }

  if (recentLocal.length === 0) {
    return filteredCloud;
  }

  const combined: VideoCardItem[] = recentLocal.concat(filteredCloud);
  combined.sort((a: VideoCardItem, b: VideoCardItem) => {
    return historyEffectiveWatchTs(b) - historyEffectiveWatchTs(a);
  });
  return combined;
}

/** 按当前分栏、搜索词、无痕状态、登录态、仅本机筛选与云端检索态计算观看历史空态引导文案与直达动作。 */
export function resolveHistoryEmptyGuide(
  tab: string,
  totalCount: number,
  hasSearchQuery: boolean,
  incognitoMode: boolean,
  loggedIn: boolean,
  localOnly: boolean = false,
  cloudSearchActive: boolean = false,
  cloudSearchFailed: boolean = false
): HistoryEmptyGuide {
  if (hasSearchQuery && (totalCount > 0 || cloudSearchActive)) {
    if (cloudSearchActive && cloudSearchFailed) {
      return {
        title: '历史搜索请求失败',
        desc: '未能连接 B 站历史搜索服务，且已加载记录中无匹配项，可点击重试',
        actionLabel: '重新搜索',
        actionKind: 'retry_search',
        secondaryLabel: '清空搜索',
        secondaryKind: 'clear_search',
        iconKind: 'search'
      };
    }
    return {
      title: localOnly ? '没有匹配的本机记录' : '没有匹配的历史记录',
      desc: '换个标题或 UP 主关键词试试',
      actionLabel: '清空搜索',
      actionKind: 'clear_search',
      secondaryLabel: localOnly && loggedIn ? '在全部历史中搜索' : '',
      secondaryKind: localOnly && loggedIn ? 'disable_local_only' : 'none',
      iconKind: 'search'
    };
  }

  if (localOnly) {
    const localEmptyTitle: string = tab === 'live'
      ? '暂无本机直播记录'
      : (tab === 'archive' ? '暂无本机视频记录' : '暂无本机观看记录');
    if (incognitoMode) {
      return {
        title: localEmptyTitle,
        desc: '当前已开启「无痕观看模式」，不会保存本机观看记录',
        actionLabel: '关闭无痕模式',
        actionKind: 'disable_incognito',
        secondaryLabel: loggedIn ? '查看云端全部历史' : '查看竖向流历史设置',
        secondaryKind: loggedIn ? 'disable_local_only' : 'open_story_settings',
        iconKind: 'incognito'
      };
    }
    if (loggedIn) {
      return {
        title: localEmptyTitle,
        desc: tab === 'live'
          ? '当前仅展示在本设备看过的直播；可切回查看账号云端全部历史'
          : '当前仅展示在本设备观看过的记录（普通视频与竖向流满 1 秒会自动保存）；可切回查看账号云端全部历史',
        actionLabel: '查看云端全部历史',
        actionKind: 'disable_local_only',
        secondaryLabel: '查看竖向流历史设置',
        secondaryKind: 'open_story_settings',
        iconKind: 'play'
      };
    }
    return {
      title: localEmptyTitle,
      desc: tab === 'live'
        ? '当前未登录且暂无本机直播记录；观看直播后会自动保存在本机'
        : '当前未登录且暂无本机观看记录（普通视频与竖向流满 1 秒会自动保存）；登录后可同步 B 站云端历史',
      actionLabel: '登录 B 站账号',
      actionKind: 'open_login',
      secondaryLabel: '查看竖向流历史设置',
      secondaryKind: 'open_story_settings',
      iconKind: 'play'
    };
  }

  const emptyTitle: string = tab === 'live'
    ? '暂无直播观看历史'
    : (tab === 'archive' ? '暂无视频观看历史' : '暂无观看历史');

  if (incognitoMode) {
    return {
      title: emptyTitle,
      desc: '当前已开启「无痕观看模式」，不会保存本机历史或上报 B 站观看进度',
      actionLabel: '关闭无痕模式',
      actionKind: 'disable_incognito',
      secondaryLabel: '查看竖向流历史设置',
      secondaryKind: 'open_story_settings',
      iconKind: 'incognito'
    };
  }

  if (!loggedIn) {
    return {
      title: emptyTitle,
      desc: tab === 'live'
        ? '当前未登录，仅展示本机看过的直播；登录 B 站账号后可同步云端历史'
        : '当前未登录，仅展示本机观看记录（竖向流看满 1 秒会自动保存）；登录后可同步 B 站云端历史',
      actionLabel: '登录 B 站账号',
      actionKind: 'open_login',
      secondaryLabel: '查看竖向流历史设置',
      secondaryKind: 'open_story_settings',
      iconKind: 'play'
    };
  }

  return {
    title: emptyTitle,
    desc: tab === 'live'
      ? '观看直播后会在这里展示；如确认已观看仍无记录，请检查无痕模式或稍后刷新'
      : '普通视频与竖向流观看满 1 秒默认保存历史；如需连 1 秒内快划也记入历史，可前往播放设置调整',
    actionLabel: '前往播放设置',
    actionKind: 'open_story_settings',
    secondaryLabel: '',
    secondaryKind: 'none',
    iconKind: 'play'
  };
}

/**
 * 为观看历史 LazyForEach 生成纯稳定媒体主键（绝不拼接列表下标、view_at、progressSec、liveStatus 或标题），
 * 防止任意进度更新、直播开播态补齐或单条位置变动触发全表 ListItem 销毁重建与封面闪烁。
 */
export function historyRowStableKey(tab: string, item: VideoCardItem): string {
  return tab + '_' + historyItemKey(item);
}

/**
 * 决策观看历史页从播放器/直播间/Story 返回（onShown）时的同步策略：
 * - 登录态切换（pendingAuthReload）必须全量重载对应账号的历史；
 * - 仅当当前分栏为空且未处于全清保护窗内时，才因外部 MINE_HISTORY_TICK 自动补拉首屏；
 * - 当前分栏已有已加载条目时，一律走原地进度同步（in_place_progress），绝不重置分页游标或退回第 1 页导致列表向上跳动；
 * - 直播开播态自动刷新仅在用户当前正停留在「直播」分栏且满足冷却间隔时触发，绝不在「全部」分栏返回时反复扰动主列表。
 */
export function resolveHistoryReturnSyncPlan(input: HistoryReturnSyncInput): HistoryReturnSyncPlan {
  if (input.pendingAuthReload) {
    return {
      action: 'full_reload',
      refreshLiveStatuses: false,
      reloadEmptyLiveTab: false
    };
  }
  if (input.pendingHistoryTick && input.activeTabItemCount === 0 && !input.clearedAllGuardActive) {
    return {
      action: 'full_reload',
      refreshLiveStatuses: false,
      reloadEmptyLiveTab: false
    };
  }
  const isLiveTab: boolean = input.activeTab === 'live';
  const liveCooldownElapsed: boolean = input.msSinceLastLiveRefresh < 0 ||
    input.msSinceLastLiveRefresh >= HISTORY_LIVE_AUTO_REFRESH_COOLDOWN_MS;
  const refreshLiveStatuses: boolean = isLiveTab &&
    input.liveTabLoaded &&
    input.liveItemCount > 0 &&
    liveCooldownElapsed;
  const reloadEmptyLiveTab: boolean = isLiveTab &&
    input.liveTabLoaded &&
    input.liveItemCount === 0 &&
    !input.clearedAllGuardActive;
  return {
    action: 'in_place_progress',
    refreshLiveStatuses: refreshLiveStatuses,
    reloadEmptyLiveTab: reloadEmptyLiveTab
  };
}

/**
 * 决策观看历史页处于可见态时收到外部 MINE_HISTORY_TICK（如播放页退出后异步心跳回调、后台听视频/小窗每 12 秒心跳）的动作：
 * - 已有列表条目时绝不整页重载重置分页，只原地刷新本地断点进度；
 * - 仅空列表（非全清保护窗）时自动拉取首屏补齐内容。
 */
export function resolveHistoryVisibleTickAction(
  activeTabItemCount: number,
  clearedAllGuardActive: boolean
): HistoryReturnSyncAction {
  if (activeTabItemCount === 0 && !clearedAllGuardActive) {
    return 'full_reload';
  }
  return 'in_place_progress';
}

/**
 * 判断两个历史卡片对象在展示与跳转/删除所需字段上是否完全一致；
 * 一致时跳过 @Observed 属性写入，避免触发冗余 @ObjectLink 刷新。
 */
export function sameHistoryCardRenderFields(a: VideoCardItem, b: VideoCardItem): boolean {
  if (a === b) {
    return true;
  }
  return a.bvid === b.bvid &&
    a.aid === b.aid &&
    a.cid === b.cid &&
    a.title === b.title &&
    a.cover === b.cover &&
    a.ownerName === b.ownerName &&
    a.ownerMid === b.ownerMid &&
    a.ownerFace === b.ownerFace &&
    a.viewCount === b.viewCount &&
    a.danmakuCount === b.danmakuCount &&
    a.duration === b.duration &&
    a.pubdate === b.pubdate &&
    a.tname === b.tname &&
    a.badgeText === b.badgeText &&
    a.isLive === b.isLive &&
    a.roomId === b.roomId &&
    a.progressSec === b.progressSec &&
    (a.liveStatus ?? -1) === (b.liveStatus ?? -1) &&
    (a.isChargeOnly === true) === (b.isChargeOnly === true) &&
    (a.isBangumi === true) === (b.isBangumi === true) &&
    (a.seasonId ?? 0) === (b.seasonId ?? 0) &&
    (a.epId ?? 0) === (b.epId ?? 0) &&
    (a.historyBusiness ?? '') === (b.historyBusiness ?? '') &&
    (a.isAigc === true) === (b.isAigc === true);
}

/**
 * 检测键数组是否严格只发生了单条删除（nextKeys.length === prevKeys.length - 1 且其余键顺序完全不变），
 * 返回被删下标供 ArrayDataSource.removeAt(idx) 精准触发 onDataDelete；否则返回 -1。
 */
export function findSingleDeletedKeyIndex(prevKeys: string[], nextKeys: string[]): number {
  const prevLen: number = prevKeys.length;
  const nextLen: number = nextKeys.length;
  if (prevLen <= 0 || nextLen !== prevLen - 1) {
    return -1;
  }
  let delIdx: number = -1;
  let pi: number = 0;
  let ni: number = 0;
  while (pi < prevLen && ni < nextLen) {
    if (prevKeys[pi] === nextKeys[ni]) {
      pi += 1;
      ni += 1;
      continue;
    }
    if (delIdx >= 0) {
      return -1;
    }
    delIdx = pi;
    pi += 1;
  }
  if (delIdx < 0) {
    return prevLen - 1;
  }
  return pi === prevLen && ni === nextLen ? delIdx : -1;
}
