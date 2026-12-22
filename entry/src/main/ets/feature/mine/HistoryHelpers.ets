import { VideoCardItem } from '../../common/Types';

/** 登录态下首屏云端历史合并最近本机观看记录的时间窗（5 分钟），防止云端已删记录被本地陈旧缓存复活。 */
export const HISTORY_LOCAL_MERGE_WINDOW_SEC: number = 300;
/** 单条删除/一键清空后的本页防回弹保护窗（20 秒），避免云端读副本短暂延迟导致已删条目闪烁回弹。 */
export const HISTORY_DELETE_GUARD_MS: number = 20000;
/** 直播历史分栏返回页面时自动原地刷新开播状态的最小冷却间隔（15 秒）。 */
export const HISTORY_LIVE_AUTO_REFRESH_COOLDOWN_MS: number = 15000;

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
  'none' | 'clear_search' | 'disable_incognito' | 'open_login' | 'open_story_settings';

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

/** 按当前分栏、搜索词、无痕状态与登录态计算观看历史空态引导文案与直达动作。 */
export function resolveHistoryEmptyGuide(
  tab: string,
  totalCount: number,
  hasSearchQuery: boolean,
  incognitoMode: boolean,
  loggedIn: boolean
): HistoryEmptyGuide {
  if (totalCount > 0 && hasSearchQuery) {
    return {
      title: '没有匹配的历史记录',
      desc: '换个标题或 UP 主关键词试试',
      actionLabel: '清空搜索',
      actionKind: 'clear_search',
      secondaryLabel: '',
      secondaryKind: 'none',
      iconKind: 'search'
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
